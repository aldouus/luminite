# Start agent and reply

A first message in a thread starts a Cursor cloud agent. When that run reaches a terminal status, the reply text is sent on the same thread through the configured channel.

## Sub-features

- `start-new-thread` creates a session and starts an agent for a new `chat_id`.
- `start-poll-terminal` waits until the run is terminal (`finished` on Fake).
- `start-channel-reply` sends `result_summary` outbound on that thread.
- `start-awaiting-user` leaves the session `:awaiting_user` with a `cursor_agent_id`.

## How to get to it (user POV)

- Send a first iMessage in a chat that Luminite has not seen (or that is not `:running`).
- Wait for the agent to finish; the reply arrives as an outbound iMessage on the same chat.

## Driving it with verify-luminite

Preconditions:

- Luminite is healthy at `http://127.0.0.1:4173`.
- `doctor.sh` reports Fake channel and Fake cursor.
- `drive.sh reset` has been run.
- Fake default script is `finished` / `fake agent done` unless overridden.

- **Script the run (optional).** Run `.cursor/skills/verify-luminite/scripts/drive.sh script --status finished --result "patched the flaky test"`. Response `ok` is true.
- **Send the first inbound.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_01 --chat chat_01 --text "fix the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/start-and-reply-action`. HTTP status is `202`.
- **Wait until idle.** Run `.cursor/skills/verify-luminite/scripts/drive.sh wait-idle --chat chat_01 --evidence /tmp/luminite-verify/evidence/$RUN_ID/start-and-reply-idle`. HTTP status is `200`.
- **Read the channel.** Run `.cursor/skills/verify-luminite/scripts/drive.sh outbound --chat chat_01 --evidence /tmp/luminite-verify/evidence/$RUN_ID/start-and-reply-outbound`. Exactly one outbound message has `thread_id=chat_01`, `direction=outbound`, and text `patched the flaky test` (or `fake agent done` if the script step was skipped).
- **Read the session.** Run `.cursor/skills/verify-luminite/scripts/drive.sh session --chat chat_01 --evidence /tmp/luminite-verify/evidence/$RUN_ID/start-and-reply-session`. `status` is `awaiting_user` and `cursor_agent_id` is a non-empty `bc-fake-*` id.
- **Proof.** Keep the 202 body, the outbound JSON, and the session JSON together. Outbound alone is not enough without the inbound action that produced it.

## Gotchas

- Fake poll interval in test env is 5ms. `wait-idle` is the readiness signal; do not sleep a fixed 2s and assume completion.
- `reset` clears Fake scripts. Re-run `script` after every reset.
- Real Cursor HTTP is not used here. A passing Fake reply does not prove `Luminite.Cursor.HTTP`.
