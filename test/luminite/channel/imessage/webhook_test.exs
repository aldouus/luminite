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
    Luminite.Ingress.Seen.reset()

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

    body = Jason.encode!(payload)
    ts = Integer.to_string(System.system_time(:second))

    conn =
      :post
      |> conn("/webhooks/imessage", body)
      |> put_req_header("content-type", "application/json")
      |> sign(body, "msg_abc", ts)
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

  test "replay of the same body does not start another agent" do
    payload = %{
      "id" => "msg_replay",
      "chat_id" => "chat_replay",
      "from" => "+15551234567",
      "text" => "once"
    }

    body = Jason.encode!(payload)
    ts = Integer.to_string(System.system_time(:second))

    post = fn ->
      :post
      |> conn("/webhooks/imessage", body)
      |> put_req_header("content-type", "application/json")
      |> sign(body, "evt_replay", ts)
      |> Webhook.call(@opts)
    end

    first = post.()
    assert first.status == 202
    assert :ok = Orchestrator.await_idle("chat_replay", 2_000)
    assert length(FakeChannel.outbound()) == 1

    second = post.()
    assert second.status == 200
    assert second.resp_body =~ "duplicate"
    Process.sleep(30)
    assert length(FakeChannel.outbound()) == 1
  end

  defp sign(conn, body, id, ts) do
    mac =
      :crypto.mac(:hmac, :sha256, "test-webhook-secret", id <> "." <> ts <> "." <> body)
      |> Base.encode64()

    conn
    |> put_req_header("webhook-id", id)
    |> put_req_header("webhook-timestamp", ts)
    |> put_req_header("webhook-signature", "v1," <> mac)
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
