defmodule Luminite.Verify.Http do
  @moduledoc false

  alias Luminite.Channel.Fake, as: FakeChannel
  alias Luminite.Channel.IMessage.Webhook
  alias Luminite.Cursor.Fake, as: FakeCursor
  alias Luminite.Orchestrator

  def boot(port) do
    secret = System.get_env("IMESSAGE_WEBHOOK_SECRET")

    if not is_nil(secret) do
      Application.put_env(:luminite, :imessage_webhook_secret, secret)
    end

    Application.put_env(:luminite, :channel, FakeChannel)
    Application.put_env(:luminite, :cursor_client, FakeCursor)

    {:ok, _} = Agent.start_link(fn -> nil end, name: __MODULE__.Inbox)

    {:ok, listen} =
      :gen_tcp.listen(port, [
        :binary,
        packet: :raw,
        active: false,
        reuseaddr: true,
        ip: {127, 0, 0, 1}
      ])

    ready = System.get_env("LUMINITE_READY_FILE")
    IO.puts("luminite verify listening on 127.0.0.1:#{port}")

    if is_binary(ready) and ready != "" do
      File.write!(ready, "ready\n")
    end

    accept_loop(listen)
  end

  defp accept_loop(listen) do
    case :gen_tcp.accept(listen) do
      {:ok, socket} ->
        spawn(fn -> serve(socket) end)
        accept_loop(listen)

      {:error, :closed} ->
        :ok
    end
  end

  defp serve(socket) do
    result =
      try do
        handle(socket)
      rescue
        error -> {:error, Exception.message(error)}
      end

    case result do
      :ok -> :ok
      {:error, reason} -> send_raw(socket, 400, Jason.encode!(%{error: "bad_request", reason: inspect(reason)}))
    end

    :gen_tcp.close(socket)
  end

  defp handle(socket) do
    with {:ok, method, path, headers, body} <- recv_http(socket) do
      dispatch(socket, method, path, headers, body)
      :ok
    end
  end

  defp dispatch(socket, "POST", "/webhooks/imessage", headers, body) do
    secret = header(headers, "x-imessage-webhook-secret")

    conn =
      :post
      |> Plug.Test.conn("/webhooks/imessage", body)
      |> Plug.Conn.put_req_header("content-type", "application/json")

    conn =
      if is_binary(secret) do
        Plug.Conn.put_req_header(conn, "x-imessage-webhook-secret", secret)
      else
        conn
      end

    opts = Webhook.init([])
    conn = Webhook.call(conn, opts)

    if conn.status == 202 do
      case Jason.decode(body) do
        {:ok, payload} ->
          case Webhook.normalize(payload) do
            {:ok, message} -> Agent.update(__MODULE__.Inbox, fn _ -> message end)
            _ -> :ok
          end

        _ ->
          :ok
      end
    end

    send_raw(socket, conn.status, conn.resp_body)
  end

  defp dispatch(socket, "GET", "/verify/health", _headers, _body) do
    elixir = System.version()
    otp = :erlang.system_info(:otp_release) |> List.to_string()
    secret = Application.get_env(:luminite, :imessage_webhook_secret)

    send_json(socket, 200, %{
      ok: true,
      app: "luminite",
      env: Mix.env(),
      elixir: elixir,
      otp: otp,
      channel: inspect(Application.get_env(:luminite, :channel)),
      cursor_client: inspect(Application.get_env(:luminite, :cursor_client)),
      secret_configured: is_binary(secret) and secret != "",
      orchestrator: is_pid(Process.whereis(Orchestrator)),
      fake_channel: is_pid(Process.whereis(FakeChannel)),
      fake_cursor: is_pid(Process.whereis(FakeCursor))
    })
  end

  defp dispatch(socket, "GET", "/verify/outbound", _headers, _body) do
    send_json(socket, 200, %{messages: Enum.map(FakeChannel.outbound(), &message_json/1)})
  end

  defp dispatch(socket, "GET", "/verify/last-inbound", _headers, _body) do
    case Agent.get(__MODULE__.Inbox, & &1) do
      nil -> send_json(socket, 404, %{error: "no_inbound"})
      message -> send_json(socket, 200, message_json(message))
    end
  end

  defp dispatch(socket, "GET", "/verify/session/" <> thread_id, _headers, _body) do
    case Orchestrator.get_session(thread_id) do
      nil ->
        send_json(socket, 404, %{error: "no_session", thread_id: thread_id})

      session ->
        send_json(socket, 200, %{
          thread_id: session.thread_id,
          status: session.status,
          cursor_agent_id: session.cursor_agent_id
        })
    end
  end

  defp dispatch(socket, "POST", "/verify/script", _headers, body) do
    with {:ok, payload} <- Jason.decode(body),
         statuses when is_list(statuses) and statuses != [] <- Map.get(payload, "statuses") do
      script =
        Enum.map(statuses, fn item ->
          status = item |> Map.fetch!("status") |> String.to_existing_atom()
          {status, Map.get(item, "result")}
        end)

      :ok = FakeCursor.script_next_run(script)
      send_json(socket, 200, %{ok: true, statuses: Enum.map(script, fn {s, r} -> %{status: s, result: r} end)})
    else
      _ -> send_json(socket, 422, %{error: "invalid_script"})
    end
  end

  defp dispatch(socket, "POST", "/verify/reset", _headers, _body) do
    FakeChannel.reset()
    FakeCursor.reset()
    Agent.update(__MODULE__.Inbox, fn _ -> nil end)
    send_json(socket, 200, %{ok: true})
  end

  defp dispatch(socket, "POST", "/verify/wait-idle", _headers, body) do
    with {:ok, payload} <- Jason.decode(body),
         thread_id when is_binary(thread_id) and thread_id != "" <- Map.get(payload, "thread_id") do
      timeout = Map.get(payload, "timeout_ms", 2_000)

      case Orchestrator.await_idle(thread_id, timeout) do
        :ok -> send_json(socket, 200, %{ok: true, thread_id: thread_id})
        {:error, :timeout} -> send_json(socket, 504, %{error: "timeout", thread_id: thread_id})
      end
    else
      _ -> send_json(socket, 422, %{error: "thread_id_required"})
    end
  end

  defp dispatch(socket, _method, _path, _headers, _body) do
    send_json(socket, 404, %{error: "not_found"})
  end

  defp recv_http(socket), do: recv_headers(socket, <<>>)

  defp recv_headers(socket, acc) when byte_size(acc) > 1_000_000, do: {:error, :headers_too_large}

  defp recv_headers(socket, acc) do
    case :binary.match(acc, "\r\n\r\n") do
      {idx, 4} ->
        header_bin = binary_part(acc, 0, idx)
        rest = binary_part(acc, idx + 4, byte_size(acc) - idx - 4)
        {method, path, headers} = parse_head(header_bin)
        recv_body(socket, method, path, headers, rest, content_length(headers))

      :nomatch ->
        case :gen_tcp.recv(socket, 0, 5_000) do
          {:ok, data} -> recv_headers(socket, acc <> data)
          {:error, reason} -> {:error, reason}
        end
    end
  end

  defp recv_body(_socket, method, path, headers, acc, 0), do: {:ok, method, path, headers, acc}

  defp recv_body(socket, method, path, headers, acc, len) when byte_size(acc) >= len do
    {:ok, method, path, headers, binary_part(acc, 0, len)}
  end

  defp recv_body(socket, method, path, headers, acc, len) do
    case :gen_tcp.recv(socket, len - byte_size(acc), 5_000) do
      {:ok, data} -> recv_body(socket, method, path, headers, acc <> data, len)
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_head(header_bin) do
    [request_line | header_lines] = String.split(header_bin, "\r\n")
    [method, path | _] = String.split(request_line, " ")

    headers =
      Enum.reduce(header_lines, %{}, fn
        "", acc ->
          acc

        line, acc ->
          case String.split(line, ":", parts: 2) do
            [name, value] -> Map.put(acc, String.downcase(String.trim(name)), String.trim(value))
            _ -> acc
          end
      end)

    {method, path, headers}
  end

  defp content_length(headers) do
    case Map.get(headers, "content-length") do
      nil -> 0
      value -> String.to_integer(value)
    end
  end

  defp header(headers, name), do: Map.get(headers, name)

  defp message_json(message) do
    %{
      id: message.id,
      direction: message.direction,
      thread_id: message.thread_id,
      text: message.text,
      media: message.media,
      provider_refs: message.provider_refs
    }
  end

  defp send_json(socket, status, body), do: send_raw(socket, status, Jason.encode!(body))

  defp send_raw(socket, status, body) when is_binary(body) do
    reason = reason_phrase(status)

    response = [
      "HTTP/1.1 #{status} #{reason}\r\n",
      "content-type: application/json\r\n",
      "content-length: #{byte_size(body)}\r\n",
      "connection: close\r\n",
      "\r\n",
      body
    ]

    :gen_tcp.send(socket, response)
  end

  defp reason_phrase(200), do: "OK"
  defp reason_phrase(202), do: "Accepted"
  defp reason_phrase(400), do: "Bad Request"
  defp reason_phrase(401), do: "Unauthorized"
  defp reason_phrase(404), do: "Not Found"
  defp reason_phrase(422), do: "Unprocessable Entity"
  defp reason_phrase(500), do: "Internal Server Error"
  defp reason_phrase(504), do: "Gateway Timeout"
  defp reason_phrase(_), do: "Unknown"
end

port = String.to_integer(System.get_env("LUMINITE_PORT", "4173"))
Luminite.Verify.Http.boot(port)
