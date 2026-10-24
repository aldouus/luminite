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

    case System.get_env("LUMINITE_CHANNEL", "fake") do
      "imessage" ->
        Application.put_env(:luminite, :channel, Webhook)
        Application.put_env(:luminite, :req_module, Luminite.Verify.StubReq)
        Application.put_env(:luminite, :linq_api_key, System.get_env("LINQ_API_KEY") || "verify-linq-key")

        Application.put_env(
          :luminite,
          :linq_api_base,
          System.get_env("LINQ_API_BASE") || "https://api.linqapp.com/api/partner"
        )

      _ ->
        Application.put_env(:luminite, :channel, FakeChannel)
    end

    case System.get_env("LUMINITE_CURSOR_CLIENT", "fake") do
      "http" -> Application.put_env(:luminite, :cursor_client, Luminite.Cursor.HTTP)
      _ -> Application.put_env(:luminite, :cursor_client, FakeCursor)
    end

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
    conn = %{Plug.Test.conn(:post, "/webhooks/imessage", body) | host: "127.0.0.1"}

    conn =
      Enum.reduce(headers, conn, fn {name, value}, acc ->
        if name in ["host", "content-length"] do
          acc
        else
          Plug.Conn.put_req_header(acc, name, value)
        end
      end)

    conn =
      if header(headers, "content-type") do
        conn
      else
        Plug.Conn.put_req_header(conn, "content-type", "application/json")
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
          cursor_agent_id: session.cursor_agent_id,
          current_run_id: session.current_run_id,
          queued: session.queued,
          pending_prompt: session.pending_prompt,
          pending_reply: session.pending_reply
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
    Application.put_env(:luminite, :verify_stub_http, nil)
    Application.put_env(:luminite, :verify_stub_last_req, nil)
    Application.put_env(:luminite, :verify_stub_linq_reqs, [])
    send_json(socket, 200, %{ok: true})
  end

  defp dispatch(socket, "POST", "/verify/followup-busy", _headers, _body) do
    :ok = FakeCursor.fail_next_followup({:http_error, 409, %{"code" => "agent_busy"}})
    send_json(socket, 200, %{ok: true})
  end

  defp dispatch(socket, "GET", "/verify/config", _headers, _body) do
    key = Application.get_env(:luminite, :cursor_api_key)
    secret = Application.get_env(:luminite, :imessage_webhook_secret)

    send_json(socket, 200, %{
      env: Mix.env(),
      cursor_api_key_set: is_binary(key) and key != "",
      webhook_secret_set: is_binary(secret) and secret != "",
      cursor_repo_url: Application.get_env(:luminite, :cursor_repo_url),
      cursor_repo_ref: Application.get_env(:luminite, :cursor_repo_ref),
      cursor_api_base: Application.get_env(:luminite, :cursor_api_base),
      channel: inspect(Application.get_env(:luminite, :channel)),
      cursor_client: inspect(Application.get_env(:luminite, :cursor_client)),
      linq_api_key_set:
        is_binary(Application.get_env(:luminite, :linq_api_key)) and
          Application.get_env(:luminite, :linq_api_key) != "",
      linq_api_base: Application.get_env(:luminite, :linq_api_base)
    })
  end

  defp dispatch(socket, "POST", "/verify/cursor-status", _headers, body) do
    with {:ok, payload} <- Jason.decode(body),
         status when is_binary(status) <- Map.get(payload, "status") do
      run =
        %{
          "id" => Map.get(payload, "id", "run-1"),
          "agentId" => Map.get(payload, "agentId", "bc-1"),
          "status" => status,
          "result" => Map.get(payload, "result", "done"),
          "prUrl" => Map.get(payload, "prUrl", "https://github.com/example/luminite-target/pull/9")
        }

      ensure_http_stub()
      Application.put_env(:luminite, :verify_stub_run, run)
      Application.put_env(:luminite, :verify_stub_http, nil)

      case Luminite.Cursor.HTTP.get_status(run["agentId"], run["id"]) do
        {:ok, mapped} ->
          send_json(socket, 200, %{
            status: mapped.status,
            result_summary: mapped.result_summary,
            terminal: Luminite.AgentRun.terminal?(mapped),
            dropped_pr_url: Map.get(run, "prUrl")
          })

        {:error, reason} ->
          send_json(socket, 500, %{error: inspect(reason)})
      end
    else
      _ -> send_json(socket, 422, %{error: "status_required"})
    end
  end

  defp dispatch(socket, "POST", "/verify/cursor-start", _headers, body) do
    payload =
      case Jason.decode(body) do
        {:ok, map} -> map
        _ -> %{}
      end

    ensure_http_stub()
    Application.put_env(:luminite, :verify_stub_http, nil)
    Application.put_env(:luminite, :verify_stub_run, %{
      "agent" => %{"id" => "bc-stub-1"},
      "run" => %{
        "id" => "run-stub-1",
        "agentId" => "bc-stub-1",
        "status" => "CREATING",
        "result" => nil
      }
    })

    opts = [
      prompt: Map.get(payload, "prompt", "fix the flaky test"),
      repo_url:
        Map.get(payload, "repo_url") ||
          Application.get_env(:luminite, :cursor_repo_url),
      repo_ref: Map.get(payload, "repo_ref") || Application.get_env(:luminite, :cursor_repo_ref, "main")
    ]

    case Luminite.Cursor.HTTP.start_agent(opts) do
      {:ok, %{agent_id: agent_id, run: run}} ->
        send_json(socket, 200, %{
          agent_id: agent_id,
          run_status: run.status,
          last_req: Application.get_env(:luminite, :verify_stub_last_req)
        })

      {:error, reason} ->
        send_json(socket, 500, %{
          error: inspect(reason),
          last_req: Application.get_env(:luminite, :verify_stub_last_req)
        })
    end
  end

  defp dispatch(socket, "POST", "/verify/stub-http", _headers, body) do
    with {:ok, payload} <- Jason.decode(body) do
      ensure_http_stub()
      Application.put_env(:luminite, :verify_stub_http, payload)
      send_json(socket, 200, %{ok: true})
    else
      _ -> send_json(socket, 422, %{error: "json_required"})
    end
  end

  defp dispatch(socket, "POST", "/verify/inject-poll", _headers, body) do
    with {:ok, payload} <- Jason.decode(body),
         thread_id when is_binary(thread_id) and thread_id != "" <- Map.get(payload, "thread_id"),
         run_id when is_binary(run_id) and run_id != "" <- Map.get(payload, "run_id"),
         agent_id when is_binary(agent_id) and agent_id != "" <- Map.get(payload, "agent_id") do
      send(Orchestrator, {:poll, thread_id, run_id, agent_id})
      send_json(socket, 200, %{ok: true, thread_id: thread_id, run_id: run_id, agent_id: agent_id})
    else
      _ -> send_json(socket, 422, %{error: "thread_id_run_id_agent_id_required"})
    end
  end

  defp dispatch(socket, "POST", "/verify/channel-send", _headers, body) do
    with {:ok, payload} <- Jason.decode(body),
         thread_id when is_binary(thread_id) and thread_id != "" <- Map.get(payload, "thread_id"),
         text when is_binary(text) and text != "" <- Map.get(payload, "text") do
      ensure_linq_stub()
      run_id = Map.get(payload, "run_id") || "run-verify"

      case Webhook.send_message(thread_id, text, run_id: run_id) do
        {:ok, message} ->
          send_json(socket, 200, %{
            ok: true,
            message: message_json(message),
            last_req: Application.get_env(:luminite, :verify_stub_last_req)
          })

        {:error, reason} ->
          send_json(socket, 502, %{
            error: inspect(reason),
            last_req: Application.get_env(:luminite, :verify_stub_last_req)
          })
      end
    else
      _ -> send_json(socket, 422, %{error: "thread_id_text_required"})
    end
  end

  defp dispatch(socket, "GET", "/verify/linq-last", _headers, _body) do
    reqs = Application.get_env(:luminite, :verify_stub_linq_reqs) || []

    case Application.get_env(:luminite, :verify_stub_last_req) do
      nil when reqs == [] ->
        send_json(socket, 404, %{error: "no_linq_request"})

      req ->
        send_json(socket, 200, %{last: req, reqs: reqs})
    end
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

  defp ensure_http_stub do
    Application.put_env(:luminite, :req_module, Luminite.Verify.StubReq)

    if is_nil(Application.get_env(:luminite, :cursor_api_key)) do
      Application.put_env(:luminite, :cursor_api_key, "verify-stub-key")
    end

    if is_nil(Application.get_env(:luminite, :cursor_api_base)) do
      Application.put_env(:luminite, :cursor_api_base, "https://api.cursor.com")
    end
  end

  defp ensure_linq_stub do
    Application.put_env(:luminite, :req_module, Luminite.Verify.StubReq)

    if Application.get_env(:luminite, :linq_api_key) in [nil, ""] do
      Application.put_env(:luminite, :linq_api_key, "verify-linq-key")
    end

    if is_nil(Application.get_env(:luminite, :linq_api_base)) do
      Application.put_env(:luminite, :linq_api_base, "https://api.linqapp.com/api/partner")
    end
  end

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
  defp reason_phrase(502), do: "Bad Gateway"
  defp reason_phrase(504), do: "Gateway Timeout"
  defp reason_phrase(_), do: "Unknown"
end

defmodule Luminite.Verify.StubReq do
  def request(opts) do
    recorded = %{
      method: Keyword.get(opts, :method),
      url: Keyword.get(opts, :url),
      json: Keyword.get(opts, :json),
      auth: auth_kind(Keyword.get(opts, :auth))
    }

    Application.put_env(:luminite, :verify_stub_last_req, recorded)

    url = opts |> Keyword.get(:url, "") |> to_string()

    if String.contains?(url, "/v3/chats/") do
      prev = Application.get_env(:luminite, :verify_stub_linq_reqs) || []
      Application.put_env(:luminite, :verify_stub_linq_reqs, prev ++ [recorded])
    end

    case Application.get_env(:luminite, :verify_stub_http) do
      %{"status" => status} = payload when is_integer(status) and status >= 400 ->
        {:ok, %{status: status, body: Map.get(payload, "body", %{"error" => "sk-test-secret"})}}

      _ ->
        cond do
          String.contains?(url, "/v3/chats/") and String.contains?(url, "/messages") ->
            {:ok, %{status: 202, body: %{"id" => "linq-msg-1"}}}

          String.contains?(url, "/v3/messages") ->
            {:ok, %{status: 404, body: %{"error" => "wrong_path"}}}

          true ->
            body =
              Application.get_env(:luminite, :verify_stub_run, %{
                "id" => "run-1",
                "agentId" => "bc-1",
                "status" => "FINISHED"
              })

            {:ok, %{status: 200, body: body}}
        end
    end
  end

  defp auth_kind({:bearer, _}), do: "bearer"
  defp auth_kind({:basic, _}), do: "basic"
  defp auth_kind(other), do: inspect(other)
end

port = String.to_integer(System.get_env("LUMINITE_PORT", "4173"))
Luminite.Verify.Http.boot(port)
