defmodule Luminite.Channel.IMessage.WebhookTest do
  use ExUnit.Case, async: false
  import Plug.Test
  import Plug.Conn

  alias Luminite.Channel.Fake, as: FakeChannel
  alias Luminite.Cursor.Fake, as: FakeCursor
  alias Luminite.Channel.IMessage.Webhook
  alias Luminite.Orchestrator

  @opts Webhook.init(
          secret: "test-webhook-secret",
          orchestrator: Orchestrator
        )

  setup do
    FakeChannel.reset()
    FakeCursor.reset()

    FakeCursor.script_next_run([{:finished, "webhook-driven result"}])
    :ok
  end

  test "accepts a sample payload, normalizes message, and enqueues orchestrator" do
    payload = %{
      "id" => "msg_abc",
      "chat_id" => "chat_xyz",
      "from" => "+15551234567",
      "text" => "ship the pilot",
      "timestamp" => "2026-10-06T12:00:00Z",
      "attachments" => []
    }

    conn =
      :post
      |> conn("/webhooks/imessage", Jason.encode!(payload))
      |> put_req_header("content-type", "application/json")
      |> put_req_header("x-imessage-webhook-secret", "test-webhook-secret")
      |> Webhook.call(@opts)

    assert conn.status == 202
    body = Jason.decode!(conn.resp_body)
    assert body["id"] == "msg_abc"
    assert body["thread_id"] == "chat_xyz"
    assert body["text"] == "ship the pilot"
    assert body["direction"] == "inbound"

    assert :ok = Orchestrator.await_idle("chat_xyz", 2_000)
    assert Enum.any?(FakeChannel.outbound(), &(&1.text == "webhook-driven result"))
  end

  test "rejects missing webhook secret" do
    conn =
      :post
      |> conn(
        "/webhooks/imessage",
        Jason.encode!(%{"id" => "1", "chat_id" => "c", "text" => "x"})
      )
      |> put_req_header("content-type", "application/json")
      |> Webhook.call(@opts)

    assert conn.status == 401
  end

  test "normalize/1 maps Linq-class JSON into Message" do
    assert {:ok, message} =
             Webhook.normalize(%{
               "id" => "msg_1",
               "chat_id" => "chat_1",
               "text" => "hi",
               "attachments" => [
                 %{"url" => "https://cdn.example/a.png", "content_type" => "image/png"}
               ]
             })

    assert message.id == "msg_1"
    assert message.thread_id == "chat_1"
    assert message.direction == :inbound
    assert message.media == [%{url: "https://cdn.example/a.png", content_type: "image/png"}]
  end
end
