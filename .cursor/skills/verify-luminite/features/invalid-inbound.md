# Invalid inbound

The webhook rejects bodies it cannot parse or normalize. The provider sees 400 for invalid JSON and 422 for a JSON object missing required fields.

## Sub-features

- `invalid-json` returns 400 `invalid_json` for a body that is not a JSON object.
- `invalid-payload` returns 422 `invalid_payload` when `id`, `chat_id`, or `text` is missing or empty.

## How to get to it (user POV)

- POST `/webhooks/imessage` with a valid secret and a truncated or non-object body.
- POST `/webhooks/imessage` with a valid secret and JSON that omits `chat_id` (or `id` / `text`).

## Driving it with verify-luminite

Preconditions:

- Luminite is healthy at `http://127.0.0.1:4173`.
- `doctor.sh` reports `secret_configured=true`.
- `drive.sh reset` has been run.

- **Truncated JSON.** Run `.cursor/skills/verify-luminite/scripts/drive.sh invalid-json --evidence /tmp/luminite-verify/evidence/$RUN_ID/invalid-json`. HTTP status is `400`. Body contains `"error":"invalid_json"`.
- **Missing chat_id.** Run `.cursor/skills/verify-luminite/scripts/drive.sh invalid-payload --evidence /tmp/luminite-verify/evidence/$RUN_ID/invalid-payload`. HTTP status is `422`. Body contains `"error":"invalid_payload"`.
- **Proof.** `drive.sh outbound` is `{"messages":[]}`. No session exists for `chat_01`.

## Gotchas

- An empty body is decoded as `{}` and becomes 422 (missing fields), not 400.
- 422 includes a `reason` string from `inspect/1`. Assert the error key, not the exact reason formatting.
- Do not use Plug.Test in IEx as a substitute for these HTTP statuses.
