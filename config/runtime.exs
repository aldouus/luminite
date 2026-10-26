import Config

http_port = fn
  nil ->
    4000

  value ->
    case Integer.parse(value) do
      {port, ""} when port > 0 and port < 65536 -> port
      _ -> 4000
    end
end

allowed_senders = fn raw, env ->
  senders =
    case raw do
      nil -> []
      "" -> []
      csv -> csv |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
    end

  case senders do
    [] -> if env == :prod, do: :closed, else: :open
    list -> list
  end
end

if config_env() != :test do
  config :luminite,
    cursor_api_key: System.get_env("CURSOR_API_KEY"),
    imessage_webhook_secret: System.get_env("IMESSAGE_WEBHOOK_SECRET"),
    cursor_repo_url:
      System.get_env("CURSOR_REPO_URL") || "https://github.com/example/luminite-target",
    cursor_repo_ref: System.get_env("CURSOR_REPO_REF") || "main",
    cursor_api_base: System.get_env("CURSOR_API_BASE") || "https://api.cursor.com",
    linq_api_key: System.get_env("LINQ_API_KEY"),
    linq_api_base: System.get_env("LINQ_API_BASE") || "https://api.linqapp.com/api/partner",
    allowed_senders: allowed_senders.(System.get_env("LUMINITE_ALLOWED_SENDERS"), config_env()),
    http: [port: http_port.(System.get_env("PORT"))]
end
