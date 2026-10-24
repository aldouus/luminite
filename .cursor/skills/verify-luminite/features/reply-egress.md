# Reply egress

Terminal results and errors must reach iMessage through a real provider send (Linq `POST /v3/chats/{chatId}/messages`). Failures must be visible. Channel selection must be real in prod/dev, not `Luminite.Channel.Fake`.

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
- **Stubbed send.** `channel-send --chat chat_01 --text "patched the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-egress-send`. `last_req` is `POST …/v3/chats/chat_01/messages` with bearer (not the key), `message.parts[0].value` the result text, and `idempotency_key` derived from the run id. No `chat_id` in the body. The stub 404s `POST /v3/messages`.
- **Failed send is held and retried.** `stub-http --fail-status 503` then a finished webhook on `LUMINITE_CHANNEL=imessage`. Session is `:idle` with `pending_reply`. A later inbound retries the same body / idempotency key.
- **Finished run → one outbound HTTP request.** `LUMINITE_CHANNEL=imessage LUMINITE_PORT=4177 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4177` launch (doctor fails — expected). `script` / `webhook` / `wait-idle` / `linq-last`. Exactly one stubbed `POST /v3/chats/{chatId}/messages`. Cleanup 4177 only.
- **Live Linq send.** Needs provider credentials. Do not mark Fake outbound or the Req stub as `POST` to production Linq.
- **Proof.** runtime-config channel + stubbed `last_req` + the imessage-channel loop. Fake outbound is not this feature.

## Gotchas

- T-30: replies use `Luminite.Channel.IMessage.Webhook.send_message/2` → Linq `POST /v3/chats/{chatId}/messages`.
- `launch.sh` still defaults to Fake channel. That is scaffolding.
- A 5xx send is logged as an HTTP status only, keeps `{run_id, text}`, and retries the same idempotency key.
