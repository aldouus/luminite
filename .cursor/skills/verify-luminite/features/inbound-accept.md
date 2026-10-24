# Accept inbound webhook

A provider POSTs Linq-class JSON to the iMessage webhook and immediately gets `202` with the normalized message identity. The request is accepted before the Cursor run finishes.

## Sub-features

- `accept-202` returns HTTP 202 for a valid payload and matching secret.
- `accept-body` echoes `id`, `thread_id`, `text`, and `direction` (`inbound`).
- `accept-async` does not wait for the agent; 202 arrives before outbound exists.

## How to get to it (user POV)

- The iMessage/Linq provider POSTs to `/webhooks/imessage` with header `x-imessage-webhook-secret`.
- Body fields: required `id`, `chat_id`, `text`; optional `from`, `timestamp`, `attachments`.

## Driving it with verify-luminite

Preconditions:

- Luminite is healthy at `http://127.0.0.1:4173`.
- `doctor.sh` reports Fake channel, Fake cursor, and `secret_configured=true`.
- `drive.sh reset` has been run.

- **Post a valid message.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_01 --chat chat_01 --from +15551234567 --text "fix the flaky test" --timestamp 2026-10-06T12:00:00Z --evidence /tmp/luminite-verify/evidence/$RUN_ID/inbound-accept`. HTTP status is `202`. Response JSON has `id=msg_01`, `thread_id=chat_01`, `text=fix the flaky test`, `direction=inbound`.
- **Confirm it was accepted, not completed.** Run `.cursor/skills/verify-luminite/scripts/drive.sh last-inbound --evidence /tmp/luminite-verify/evidence/$RUN_ID/inbound-accept-state`. The stored inbound id is `msg_01` and `thread_id` is `chat_01`.
- **Proof.** Keep the webhook `response.body` and `meta.txt`. The 202 body is the user-visible ack. Do not treat outbound text as proof of this feature.

## Gotchas

- 202 means accepted, not that the agent finished. Use `start-and-reply` for the channel reply.
- `chat_id` in the JSON becomes `thread_id` in the 202 body. Assert both names as documented.
- An empty `attachments` array is valid and must still 202.
