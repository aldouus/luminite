defmodule Luminite.Channel.IMessage.Webhook do
  @moduledoc """
  Plug endpoint for Linq-class iMessage inbound webhooks.

  Expects header `x-imessage-webhook-secret` matching `IMESSAGE_WEBHOOK_SECRET`.
  """

  @behaviour Plug
  @behaviour Luminite.Channel

  import Plug.Conn

  alias Luminite.Message
  alias Luminite.Orchestrator

  @secret_header "x-imessage-webhook-secret"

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

  @doc """
  Normalize Linq-class webhook JSON into `%Luminite.Message{}`.

  Accepted shape:

      %{
        "id" => "msg_...",
        "chat_id" => "chat_...",
        "text" => "hello",
        "from" => "+15551234567",          # optional
        "timestamp" => "2026-10-06T12:00:00Z",  # optional ISO8601
        "attachments" => [                 # optional
          %{"url" => "https://...", "content_type" => "image/png"}
        ]
      }
  """
  @spec normalize(map()) :: {:ok, Message.t()} | {:error, term()}
  def normalize(payload) when is_map(payload) do
    with {:ok, id} <- fetch_string(payload, "id"),
         {:ok, thread_id} <- fetch_string(payload, "chat_id"),
         {:ok, text} <- fetch_string(payload, "text") do
      {:ok,
       Message.new(
         id: id,
         direction: :inbound,
         thread_id: thread_id,
         text: text,
         media: normalize_media(Map.get(payload, "attachments", [])),
         provider_refs: provider_refs(payload),
         inserted_at: parse_timestamp(Map.get(payload, "timestamp"))
       )}
    end
  end

  def normalize(_), do: {:error, :invalid_payload}

  defp verify_and_handle(conn, secret, orchestrator) do
    provided = conn |> get_req_header(@secret_header) |> List.first()

    cond do
      is_nil(secret) or secret == "" ->
        send_json(conn, 500, %{error: "webhook_secret_not_configured"})

      not secure_compare(provided, secret) ->
        send_json(conn, 401, %{error: "unauthorized"})

      true ->
        handle_body(conn, orchestrator)
    end
  end

  defp handle_body(conn, orchestrator) do
    case read_json_body(conn) do
      {:ok, body, conn} ->
        case normalize(body) do
          {:ok, message} ->
            :ok = orchestrator.handle_inbound(message)

            send_json(conn, 202, %{
              id: message.id,
              thread_id: message.thread_id,
              text: message.text,
              direction: message.direction
            })

          {:error, reason} ->
            send_json(conn, 422, %{error: "invalid_payload", reason: inspect(reason)})
        end

      {:error, _reason, conn} ->
        send_json(conn, 400, %{error: "invalid_json"})
    end
  end

  defp read_json_body(conn) do
    case Plug.Conn.read_body(conn) do
      {:ok, raw, conn} when raw == "" ->
        {:ok, %{}, conn}

      {:ok, raw, conn} ->
        case Jason.decode(raw) do
          {:ok, map} when is_map(map) -> {:ok, map, conn}
          _ -> {:error, :invalid_json, conn}
        end

      {:more, _, conn} ->
        {:error, :too_large, conn}

      {:error, reason} ->
        {:error, reason, conn}
    end
  end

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

  defp provider_refs(payload) do
    %{}
    |> maybe_put(:from, Map.get(payload, "from"))
    |> maybe_put(:provider_message_id, Map.get(payload, "id"))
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

  defp secure_compare(nil, _), do: false

  defp secure_compare(a, b) when is_binary(a) and is_binary(b) do
    Plug.Crypto.secure_compare(a, b)
  end
end
