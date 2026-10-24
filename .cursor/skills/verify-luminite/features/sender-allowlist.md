# Sender allowlist

Only allowlisted iMessage handles may start a repo-writing Cursor agent. Unknown or missing `from` must fail closed in production.

## Sub-features

- `allow-known` accepts an allowlisted `from`.
- `deny-unknown` rejects `+19998887777` (or any handle not on the list).
- `deny-missing` rejects a payload with no `from`.
- `fail-closed-prod` denies when the allowlist env is unset in prod.

## How to get to it (user POV)

- Text the bridge from a permitted number.
- Text it from some other number.
- A provider omits `from`.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.
- No allowlist config exists in the repo.

- **Allowed-looking sender.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_a --chat chat_a --from +15551234567 --text "start" --evidence /tmp/luminite-verify/evidence/$RUN_ID/sender-allow-known`. HTTP `202`.
- **Second sender.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_b --chat chat_b --from +19998887777 --text "start" --evidence /tmp/luminite-verify/evidence/$RUN_ID/sender-allow-denied`. HTTP `202` (not 401/403). Both chats get a Fake agent.
- **Missing from.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_c --chat chat_c --from "" --text "start"` is the wrong shape (`drive.sh` always sends from). POST `{"id":"msg_c","chat_id":"chat_c","text":"start"}` with the secret. HTTP `202`; `from` is optional in `normalize/1`.
- **Proof.** Two 202s from two senders. That is the exposing result, not a pass.

## Gotchas

- T-33: any sender can launch a repo-writing agent. `from` is stored on `provider_refs` and never read.
- There is no allowlist env var to set. Do not invent one in the recipe.
- Fake 202 is not an authorization success.
