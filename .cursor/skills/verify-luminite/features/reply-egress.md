# Reply egress

Terminal results and errors must reach iMessage through a real provider send (Linq `POST /v3/messages`). Failures must be visible. Channel selection must be real in prod/dev, not `Luminite.Channel.Fake`.

## Sub-features

- `egress-linq` POSTs to the provider (stubbed offline; live needs `LINQ_API_KEY`).
- `egress-error` surfaces send failure instead of ignoring it.
- `egress-env` prod/dev use the iMessage channel, not Fake.
- `egress-fake-capture` records outbound in-process (works; not egress).

## How to get to it (user POV)

- Wait for the agent. The reply arrives as an iMessage in the same chat.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Fake capture is not egress.** `script --status finished --result "patched the flaky test"` then `webhook --id msg_01 --chat chat_01 --text "fix the flaky test"`. `wait-idle`. `outbound --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-egress-fake`. One in-process Fake message. That is not Linq.
- **Product channel.** Run `.cursor/skills/verify-luminite/scripts/drive.sh runtime-config --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-egress-config`. `channel=Luminite.Channel.IMessage.Webhook` in dev/prod. Test still uses Fake.
- **Stubbed send (T-30).** `channel-send --chat chat_01 --text "patched the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-egress-send`. `last_req` is `POST …/v3/messages` with bearer (not the key), `chat_id=chat_01`, and `message.parts[0].value` the result text.
- **Failed send is retryable.** `stub-http --fail-status 503` then `channel-send`. Error is logged without the API key. On an `LUMINITE_CHANNEL=imessage` launch, a finished webhook + 503 send leaves `session.status=idle`, not `:awaiting_user`.
- **Finished run → one outbound HTTP request.** `LUMINITE_CHANNEL=imessage LUMINITE_PORT=4177 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4177` launch (doctor fails — expected). `script` / `webhook` / `wait-idle` / `linq-last`. Exactly one stubbed `POST /v3/messages` whose body has the result and thread id. Cleanup 4177 only.
- **Live Linq send.** Needs provider credentials. Do not mark Fake outbound or the Req stub as `POST` to production Linq.
- **Proof.** runtime-config channel + stubbed `last_req` + the imessage-channel loop. Fake outbound is not this feature.

## Gotchas

- T-30: replies use `Luminite.Channel.IMessage.Webhook.send_message/2` → Linq `POST /v3/messages`.
- `launch.sh` still defaults to Fake channel. That is scaffolding.
- A non-2xx send is logged without the API key and leaves the session `:idle` (retryable).
