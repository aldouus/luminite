import Config

config :luminite,
  cursor_api_base: "https://api.cursor.com",
  cursor_repo_url: "https://github.com/example/luminite-target",
  cursor_repo_ref: "main",
  poll_interval_ms: 500,
  channel: Luminite.Channel.IMessage.Webhook,
  cursor_client: Luminite.Cursor.HTTP,
  linq_api_base: "https://api.linqapp.com/api/partner"

import_config "#{config_env()}.exs"
