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

  test "rejects a legacy body-only hmac" do
    now = 1_700_000_000
    ts = Integer.to_string(now)
    hex = :crypto.mac(:hmac, :sha256, @secret, @raw) |> Base.encode16(case: :lower)

    assert :error ==
             Signature.verify(
               @raw,
               [{"webhook-timestamp", ts}, {"x-webhook-signature", "sha256=" <> hex}],
               @secret,
               now
             )
  end

  test "a claimed id is still a duplicate after the store restarts" do
    path =
      Path.join(System.tmp_dir!(), "luminite-seen-#{System.unique_integer([:positive])}.dets")

    name = :"seen_#{System.unique_integer([:positive])}"
    opts = [name: name, path: path, table: name, ttl_ms: 60_000]

    start_supervised!({Seen, opts})
    assert :new == Seen.claim_all(["evt_restart"], name)
    stop_supervised!(Seen)

    start_supervised!({Seen, opts})
    assert :duplicate == Seen.claim_all(["evt_restart"], name)
    File.rm(path)
  end
end
