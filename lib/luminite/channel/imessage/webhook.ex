defmodule Luminite.Channel.IMessage.Webhook do
  @moduledoc """
  Plug endpoint for Linq iMessage inbound webhooks.

  Verifies a Linq signature over the raw body with `IMESSAGE_WEBHOOK_SECRET`.
  """

  @behaviour Plug
  @behaviour Luminite.Channel

  import Plug.Conn

  require Logger

  alias Luminite.Channel.IMessage.Signature
  alias Luminite.Ingress.Seen
  alias Luminite.Message
  alias Luminite.Orchestrator

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    orchestrator = Keyword.get(opts, :orchestrator, Orchestrator)
    secret = Keyword.get_lazy(opts, :secret, &configured_secret/0)

    conn
    |> put_resp_content_type("application/json")
    |> verify_and_handle(secret, orchestrator)
  end

  @impl Luminite.Channel
  def send_message(thread_id, text, opts \\ [])
      when is_binary(thread_id) and is_binary(text) do
    run_id = Keyword.get(opts, :run_id)

    body = %{
      message: %{
        parts: [%{type: "text", value: text}],
        idempotency_key: idempotency_key(run_id)
      }
    }

    path = "/v3/chats/#{URI.encode(thread_id)}/messages"

    case request(:post, path, json: body) do
      {:ok, _response} ->
        {:ok,
         Message.new(
           id: "out-" <> Integer.to_string(System.unique_integer([:positive])),
           direction: :outbound,
           thread_id: thread_id,
           text: text,
           inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
         )}

      {:error, _} = error ->
        error
    end
  end

  @impl Luminite.Channel
  def parse_inbound(payload), do: normalize(payload)

  @spec normalize(map()) :: {:ok, Message.t()} | {:ignore, atom()} | {:error, term()}
  def normalize(payload) when is_map(payload) do
    cond do
      is_binary(payload["event_type"]) -> normalize_event(payload)
      payload["is_from_me"] == true -> {:ignore, :outbound}
      true -> normalize_readme(payload)
    end
  end

  def normalize(_), do: {:error, :invalid_payload}

  defp verify_and_handle(conn, secret, orchestrator) do
    cond do
      is_nil(secret) or secret == "" ->
        send_json(conn, 500, %{error: "webhook_secret_not_configured"})

      true ->
        case read_raw(conn) do
          {:ok, raw, conn} ->
            if Signature.verify(raw, conn.req_headers, secret) == :ok do
              handle_raw(conn, raw, orchestrator)
            else
              send_json(conn, 401, %{error: "unauthorized"})
            end

          {:error, _reason, conn} ->
            send_json(conn, 400, %{error: "invalid_json"})
        end
    end
  end

  defp handle_raw(conn, raw, orchestrator) do
    case decode_body(raw) do
      {:ok, body} ->
        case normalize(body) do
          {:ok, message} ->
            accept(conn, body, message, orchestrator)

          {:ignore, _} ->
            send_json(conn, 200, %{status: "ignored"})

          {:error, reason} ->
            send_json(conn, 422, %{error: "invalid_payload", reason: inspect(reason)})
        end

      :error ->
        send_json(conn, 400, %{error: "invalid_json"})
    end
  end

  defp accept(conn, body, message, orchestrator) do
    case permit(message) do
      :ok ->
        case Seen.claim_all(dedupe_ids(conn, body, message)) do
          :new ->
            :ok = orchestrator.handle_inbound(message)
            Logger.info("ingress accepted id=#{message.id}")

            send_json(conn, 202, %{
              id: message.id,
              thread_id: message.thread_id,
              text: message.text,
              direction: message.direction
            })

          :duplicate ->
            Logger.info("ingress duplicate id=#{message.id}")
            send_json(conn, 200, %{status: "duplicate"})
        end

      :deny ->
        Logger.info("ingress denied")
        send_json(conn, 403, %{error: "forbidden"})
    end
  end

  defp permit(message) do
    from = message.provider_refs[:from]

    case Application.get_env(:luminite, :allowed_senders, :closed) do
      :open ->
        :ok

      :closed ->
        :deny

      list when is_list(list) ->
        if is_binary(from) and from in list, do: :ok, else: :deny
    end
  end

  defp dedupe_ids(conn, body, message) do
    [
      header(conn, "webhook-id"),
      body["event_id"],
      message.id
    ]
  end

  defp read_raw(conn) do
    case Plug.Conn.read_body(conn) do
      {:ok, raw, conn} -> {:ok, raw, conn}
      {:more, _, conn} -> {:error, :too_large, conn}
      {:error, reason} -> {:error, reason, conn}
    end
  end

  defp decode_body(""), do: {:ok, %{}}

  defp decode_body(raw) do
    case Jason.decode(raw) do
      {:ok, map} when is_map(map) -> {:ok, map}
      _ -> :error
    end
  end

  defp normalize_readme(payload) do
    with {:ok, id} <- fetch_string(payload, "id"),
         {:ok, thread_id} <- fetch_string(payload, "chat_id"),
         {:ok, text} <- fetch_string(payload, "text") do
      {:ok,
       message(
         id,
         thread_id,
         text,
         Map.get(payload, "from"),
         normalize_media(Map.get(payload, "attachments", [])),
         Map.get(payload, "timestamp")
       )}
    end
  end

  defp normalize_event(%{"event_type" => "message.received", "data" => data}) when is_map(data) do
    if outbound?(data) do
      {:ignore, :outbound}
    else
      build_received(data)
    end
  end

  defp normalize_event(%{"event_type" => type}) when is_binary(type), do: {:ignore, :not_inbound}
  defp normalize_event(_), do: {:error, :invalid_payload}

  defp build_received(data) do
    cond do
      is_map(data["chat"]) and is_list(data["parts"]) ->
        with {:ok, id} <- fetch_string(data, "id"),
             {:ok, thread_id} <- fetch_string(data["chat"], "id"),
             {:ok, text} <- text_parts(data["parts"]) do
          {:ok,
           message(
             id,
             thread_id,
             text,
             get_in(data, ["sender_handle", "handle"]),
             media_parts(data["parts"]),
             data["sent_at"]
           )}
        end

      is_map(data["message"]) ->
        message_body = data["message"]

        with {:ok, id} <- fetch_string(message_body, "id"),
             {:ok, thread_id} <- fetch_string(data, "chat_id"),
             {:ok, text} <- text_parts(Map.get(message_body, "parts", [])) do
          {:ok,
           message(
             id,
             thread_id,
             text,
             Map.get(data, "from") || get_in(data, ["from_handle", "handle"]),
             media_parts(Map.get(message_body, "parts", [])),
             message_body["sent_at"]
           )}
        end

      true ->
        {:error, :invalid_payload}
    end
  end

  defp outbound?(data) do
    data["direction"] == "outbound" or data["is_from_me"] == true or
      get_in(data, ["sender_handle", "is_me"]) == true
  end

  defp message(id, thread_id, text, from, media, timestamp) do
    Message.new(
      id: id,
      direction: :inbound,
      thread_id: thread_id,
      text: text,
      media: media,
      provider_refs: provider_refs(from, id),
      inserted_at: parse_timestamp(timestamp)
    )
  end

  defp text_parts(parts) when is_list(parts) do
    text =
      parts
      |> Enum.flat_map(fn
        %{"type" => "text", "value" => value} when is_binary(value) and value != "" -> [value]
        _ -> []
      end)
      |> Enum.join("\n")

    if text == "", do: {:error, {:missing, "text"}}, else: {:ok, text}
  end

  defp text_parts(_), do: {:error, {:missing, "text"}}

  defp media_parts(parts) when is_list(parts) do
    Enum.flat_map(parts, fn
      %{"type" => "media", "url" => url} = item when is_binary(url) ->
        [%{url: url, content_type: Map.get(item, "mime_type")}]

      _ ->
        []
    end)
  end

  defp media_parts(_), do: []

  defp send_json(conn, status, body) do
    conn
    |> put_status(status)
    |> send_resp(status, Jason.encode!(body))
  end

  defp fetch_string(map, key) do
    case Map.get(map, key) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _ -> {:error, {:missing, key}}
    end
  end

  defp normalize_media(list) when is_list(list) do
    Enum.flat_map(list, fn
      %{"url" => url} = item when is_binary(url) ->
        [%{url: url, content_type: Map.get(item, "content_type")}]

      _ ->
        []
    end)
  end

  defp normalize_media(_), do: []

  defp provider_refs(from, id) do
    %{}
    |> maybe_put(:from, from)
    |> maybe_put(:provider_message_id, id)
  end

  defp header(conn, name) do
    conn |> get_req_header(name) |> List.first()
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, _key, ""), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp parse_timestamp(nil), do: DateTime.utc_now() |> DateTime.truncate(:second)

  defp parse_timestamp(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _} -> DateTime.truncate(dt, :second)
      _ -> DateTime.utc_now() |> DateTime.truncate(:second)
    end
  end

  defp parse_timestamp(_), do: DateTime.utc_now() |> DateTime.truncate(:second)

  defp idempotency_key(run_id) when is_binary(run_id) and run_id != "", do: run_id
  defp idempotency_key(_), do: "luminite"

  defp request(method, path, opts) do
    api_key = Application.get_env(:luminite, :linq_api_key)

    if is_binary(api_key) and api_key != "" do
      base = Application.get_env(:luminite, :linq_api_base, "https://api.linqapp.com/api/partner")
      req = Application.get_env(:luminite, :req_module, Req)

      case req.request(
             [
               method: method,
               url: base <> path,
               auth: {:bearer, api_key}
             ] ++ opts
           ) do
        {:ok, %{status: status, body: body}} when status in 200..299 ->
          {:ok, body}

        {:ok, %{status: status, body: body}} ->
          {:error, {:http_error, status, body}}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:error, :linq_api_key_missing}
    end
  end

  defp configured_secret do
    Application.get_env(:luminite, :imessage_webhook_secret)
  end
end
