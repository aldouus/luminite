import Config

config :luminite,
  cursor_api_base: "https://api.cursor.com",
  cursor_repo_url: "https://github.com/example/luminite-target",
  cursor_repo_ref: "main",
  poll_interval_ms: 500,
  channel: Luminite.Channel.Fake,
  cursor_client: Luminite.Cursor.HTTP

import_config "#{config_env()}.exs"
