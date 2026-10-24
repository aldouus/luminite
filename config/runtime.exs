import Config

if config_env() != :test do
  config :luminite,
    cursor_api_key: System.get_env("CURSOR_API_KEY"),
    imessage_webhook_secret: System.get_env("IMESSAGE_WEBHOOK_SECRET"),
    cursor_repo_url:
      System.get_env("CURSOR_REPO_URL") || "https://github.com/example/luminite-target",
    cursor_repo_ref: System.get_env("CURSOR_REPO_REF") || "main",
    cursor_api_base: System.get_env("CURSOR_API_BASE") || "https://api.cursor.com",
    linq_api_key: System.get_env("LINQ_API_KEY"),
    linq_api_base: System.get_env("LINQ_API_BASE") || "https://api.linqapp.com/api/partner"
end
