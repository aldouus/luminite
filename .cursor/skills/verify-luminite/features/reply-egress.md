# Reply egress

Terminal results and errors must reach iMessage through a real provider send (Linq `POST /v3/messages`). Failures must be visible. Channel selection must be real in prod/dev, not `Luminite.Channel.Fake`.

## Sub-features

- `egress-linq` POSTs to the provider (missing).
- `egress-error` surfaces send failure instead of ignoring it.
- `egress-env` prod/dev use the iMessage channel, not Fake.
- `egress-fake-capture` records outbound in-process (works; not egress).

## How to get to it (user POV)

- Wait for the agent. The reply arrives as an iMessage in the same chat.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Fake capture is not egress.** `script --status finished --result "patched the flaky test"` then `webhook --id msg_01 --chat chat_01 --text "fix the flaky test"`. `wait-idle`. `outbound --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-egress-fake`. One in-process Fake message. That is not Linq.
- **Product channel + send.** Run `.cursor/skills/verify-luminite/scripts/drive.sh runtime-config --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-egress-config`. `channel=Luminite.Channel.Fake` in dev. `Luminite.Channel.IMessage.Webhook.send_message/2` is `{:error, :egress_not_configured}`. Orchestrator ignores the send result (`_ = state.channel.send_message(...)`).
- **No listener to send from.** `product-listen` (T-32) — there is no product HTTP server and no Linq client call to observe.
- **Live Linq send.** Needs provider credentials. No closest Fake drive is a substitute. Do not mark Fake outbound as `POST /v3/messages`.
- **Proof.** runtime-config `channel=Fake` plus the hardcoded `{:error, :egress_not_configured}`. Fake outbound is the opposite of this feature.

## Gotchas

- T-30: replies never reach iMessage.
- Default `config.exs` sets `channel: Luminite.Channel.Fake` for every env.
- `launch.sh` also forces Fake channel. That is scaffolding.
