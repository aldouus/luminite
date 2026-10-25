import Config

senders =
  case System.get_env("LUMINITE_ALLOWED_SENDERS") do
    nil ->
      :open

    "" ->
      :open

    csv ->
      csv
      |> String.split(",")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
  end

http =
  case System.get_env("LUMINITE_HTTP_PORT") do
    nil -> :disabled
    "" -> :disabled
    port -> [port: String.to_integer(port)]
  end

config :luminite,
  cursor_api_key: "test-cursor-key",
  imessage_webhook_secret: System.get_env("IMESSAGE_WEBHOOK_SECRET") || "test-webhook-secret",
  cursor_repo_url: "https://github.com/example/luminite-target",
  cursor_repo_ref: "main",
  poll_interval_ms: 5,
  channel: Luminite.Channel.Fake,
  cursor_client: Luminite.Cursor.Fake,
  allowed_senders: senders,
  http: http
