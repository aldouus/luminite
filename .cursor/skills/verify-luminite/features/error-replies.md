# Error replies

When starting an agent or polling its run fails, Luminite sends the failure on the same chat as `luminite error: ...` or `luminite poll error: ...` instead of a successful agent summary.

## Sub-features

- `error-start` sends `luminite error: ` plus the inspected reason if `start_agent` fails.
- `error-poll` sends `luminite poll error: ` plus the inspected reason if `get_status` fails, and sets the session `:idle`.

## How to get to it (user POV)

- Send an iMessage that should start or follow an agent.
- If Cursor rejects the start or a later poll, the chat receives an error string rather than an agent result.

## Driving it with verify-luminite

Preconditions:

- Luminite is healthy at `http://127.0.0.1:4173`.
- `doctor.sh` reports Fake channel and Fake cursor.
- `drive.sh reset` has been run.
- Fake cursor must be able to fail the next `start_agent` or `get_status` call.

- **Inject a start failure.** There is no existing Fake API for this. The intended command is a script that makes the next `start_agent` return `{:error, :injected}`. That command does not exist on `Luminite.Cursor.Fake`.
- **Send inbound.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_err --chat chat_err --text "this should fail" --evidence /tmp/luminite-verify/evidence/$RUN_ID/error-replies-action`. HTTP status is `202` (accept is independent of Cursor).
- **Read the channel.** Run `.cursor/skills/verify-luminite/scripts/drive.sh wait-idle --chat chat_err` then `.cursor/skills/verify-luminite/scripts/drive.sh outbound --evidence /tmp/luminite-verify/evidence/$RUN_ID/error-replies-outbound`. The outbound text must start with `luminite error:` (start failure) or `luminite poll error:` (poll failure).
- **Proof.** The inbound 202 plus an outbound error string on `chat_err`. A successful `fake agent done` reply means the error path was not taken.

## Gotchas

- `Luminite.Cursor.Fake` always succeeds on `start_agent` / `send_followup` and only returns `{:error, :not_found}` for an unknown run id, which a webhook-started run never is. There is no `fail_next_*` hook.
- This journey therefore cannot be completed live against the existing Fake boundary. Do not replace it with a unit test or an IEx `handle_inbound` call and call the feature proven.
- Do not point `cursor_client` at `Luminite.Cursor.HTTP` to force a network error. That leaves the Fake production boundary this skill is required to use.
- Real iMessage egress of those error strings is also unproven: Fake records them in-process only.
