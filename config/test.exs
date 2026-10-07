import Config

config :luminite,
  cursor_api_key: "test-cursor-key",
  imessage_webhook_secret: "test-webhook-secret",
  cursor_repo_url: "https://github.com/example/luminite-target",
  cursor_repo_ref: "main",
  poll_interval_ms: 5,
  channel: Luminite.Channel.Fake,
  cursor_client: Luminite.Cursor.Fake
