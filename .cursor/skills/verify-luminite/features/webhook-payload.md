# Webhook payload

The provider can POST the README sample (`id`, `chat_id`, `text`, optional `from` / `timestamp` / `attachments`) or a Linq `message.received` envelope (`data.chat.id`, `data.parts`). Non-message events should be acked. Outbound / `is_from_me` events should be ignored.

## Sub-features

- `payload-readme` returns 202 `{id,thread_id,text,direction}` for the README object.
- `payload-invalid-json` returns 400 `invalid_json`.
- `payload-missing-fields` returns 422 `invalid_payload` when README fields are missing.
- `payload-linq-envelope` accepts `message.received` (broken).
- `payload-non-message` acks non-message events without starting an agent (broken).
- `payload-from-me` ignores `is_from_me` / outbound (broken — treated as inbound).

## How to get to it (user POV)

- Configure Linq (or a tester) to POST either documented shape to `/webhooks/imessage`.
- Send an echo of the user's own outbound message (`is_from_me`).

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **README sample.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_01 --chat chat_01 --from +15551234567 --text "fix the flaky test" --timestamp 2026-10-06T12:00:00Z --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-payload-readme`. HTTP `202` with those identity fields and `direction=inbound`.
- **Bad JSON.** Run `.cursor/skills/verify-luminite/scripts/drive.sh invalid-json --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-payload-json`. HTTP `400`.
- **Missing chat_id.** Run `.cursor/skills/verify-luminite/scripts/drive.sh invalid-payload --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-payload-missing`. HTTP `422`.
- **Linq envelope.** Run `.cursor/skills/verify-luminite/scripts/drive.sh linq-envelope --id msg_linq --chat chat_linq --text "fix the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-payload-linq`. HTTP `422` with `{:missing, "id"}` (not 202).
- **Non-message event.** Run `.cursor/skills/verify-luminite/scripts/drive.sh linq-non-message --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-payload-delivered`. HTTP `422`, not an ack.
- **is_from_me.** Run `.cursor/skills/verify-luminite/scripts/drive.sh from-me --id msg_me --chat chat_me --text "my echo" --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-payload-from-me`. HTTP `202` and a session starts — outbound is not ignored.
- **Proof.** README 202 plus the 422 Linq transcript. Do not claim the Linq envelope works.

## Gotchas

- T-35: real Linq `message.received` payloads are rejected (`normalize/1` requires top-level `id` / `chat_id` / `text`).
- Empty body decodes as `{}` and is 422, not 400.
- A 202 on README JSON is not proof that Linq production webhooks work.
