defmodule Luminite.Channel.IMessage.SignatureTest do
  use ExUnit.Case, async: false

  alias Luminite.Channel.IMessage.Signature
  alias Luminite.Ingress.Seen

  @secret "test-webhook-secret"
  @raw ~s({"id":"msg_01","text":"hi"})

  test "accepts a standard webhooks signature over the raw body" do
    now = 1_700_000_000
    id = "msg_01"
    ts = Integer.to_string(now)
    mac = :crypto.mac(:hmac, :sha256, @secret, id <> "." <> ts <> "." <> @raw) |> Base.encode64()

    assert :ok ==
             Signature.verify(
               @raw,
               [
                 {"webhook-id", id},
                 {"webhook-timestamp", ts},
                 {"webhook-signature", "v1," <> mac}
               ],
               @secret,
               now
             )
  end

  test "rejects a missing signature, a bad signature, and a stale timestamp" do
    now = 1_700_000_000
    ts = Integer.to_string(now)

    assert :error == Signature.verify(@raw, [{"webhook-timestamp", ts}], @secret, now)

    assert :error ==
             Signature.verify(
               @raw,
               [
                 {"webhook-id", "msg_01"},
                 {"webhook-timestamp", ts},
                 {"webhook-signature", "v1,bm90LXRoZS1zaWc="}
               ],
               @secret,
               now
             )

    old = Integer.to_string(now - 301)

    mac =
      :crypto.mac(:hmac, :sha256, @secret, "msg_01." <> old <> "." <> @raw) |> Base.encode64()

    assert :error ==
             Signature.verify(
               @raw,
               [
                 {"webhook-id", "msg_01"},
                 {"webhook-timestamp", old},
                 {"webhook-signature", "v1," <> mac}
               ],
               @secret,
               now
             )
  end

  test "accepts a legacy hmac of the raw body" do
    now = 1_700_000_000
    ts = Integer.to_string(now)
    hex = :crypto.mac(:hmac, :sha256, @secret, @raw) |> Base.encode16(case: :lower)

    assert :ok ==
             Signature.verify(
               @raw,
               [{"webhook-timestamp", ts}, {"x-webhook-signature", "sha256=" <> hex}],
               @secret,
               now
             )
  end

  test "claim_all dedupes an id until it expires" do
    name = :"seen_#{System.unique_integer([:positive])}"
    start_supervised!({Seen, name: name, ttl_ms: 50})

    assert :new == Seen.claim_all(["evt_1"], name)
    assert :duplicate == Seen.claim_all(["evt_1"], name)
    Process.sleep(60)
    assert :new == Seen.claim_all(["evt_1"], name)
  end
end
