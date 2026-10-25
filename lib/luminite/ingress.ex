defmodule Luminite.Ingress do
  @moduledoc false

  use Plug.Router

  plug(:match)
  plug(:dispatch)

  post "/webhooks/imessage" do
    Luminite.Channel.IMessage.Webhook.call(conn, Luminite.Channel.IMessage.Webhook.init([]))
  end

  match _ do
    send_resp(conn, 404, "")
  end
end
