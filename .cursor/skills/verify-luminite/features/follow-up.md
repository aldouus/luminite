# Follow up a running thread

A second inbound on a thread whose session is `:running` is sent as a Cursor follow-up on the same agent. It does not start a new agent id.

## Sub-features

- `follow-keep-running` leaves the first run non-terminal so the session stays `:running`.
- `follow-same-agent` reuses `cursor_agent_id` on the second inbound.
- `follow-reply` delivers the follow-up run's `result_summary` on the same chat.

## How to get to it (user POV)

- Send a first iMessage that starts an agent.
- While that agent is still working, send another iMessage in the same chat.
- When the follow-up run finishes, the reply arrives on that chat.

## Driving it with verify-luminite

Preconditions:

- Luminite is healthy at `http://127.0.0.1:4173`.
- `doctor.sh` reports Fake channel and Fake cursor.
- `drive.sh reset` has been run.

- **Hold the first run open.** Run `.cursor/skills/verify-luminite/scripts/drive.sh script --status running`. Response `ok` is true.
- **Start the thread.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_a --chat chat_follow --text "start work" --evidence /tmp/luminite-verify/evidence/$RUN_ID/follow-up-start`. HTTP status is `202`.
- **Confirm running.** Run `.cursor/skills/verify-luminite/scripts/drive.sh session --chat chat_follow --evidence /tmp/luminite-verify/evidence/$RUN_ID/follow-up-running`. `status` is `running` and `cursor_agent_id` is a non-empty `bc-fake-*` id. Record that id.
- **Script the follow-up finish.** Run `.cursor/skills/verify-luminite/scripts/drive.sh script --status finished --result "followup complete"`.
- **Send the follow-up inbound.** Run `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_b --chat chat_follow --text "also add logging" --evidence /tmp/luminite-verify/evidence/$RUN_ID/follow-up-action`. HTTP status is `202`.
- **Wait until idle.** Run `.cursor/skills/verify-luminite/scripts/drive.sh wait-idle --chat chat_follow`. HTTP status is `200`.
- **Confirm same agent and reply.** Run `.cursor/skills/verify-luminite/scripts/drive.sh session --chat chat_follow --evidence /tmp/luminite-verify/evidence/$RUN_ID/follow-up-session` and `.cursor/skills/verify-luminite/scripts/drive.sh outbound --evidence /tmp/luminite-verify/evidence/$RUN_ID/follow-up-outbound`. `cursor_agent_id` matches the id recorded while running. Outbound contains text `followup complete` on `chat_follow`.
- **Proof.** The pair of session captures (running vs awaiting_user) plus outbound text. A new `bc-fake-*` id on the second session read means follow-up failed and a new agent was started.

## Gotchas

- If the first script is `finished`, the session leaves `:running` before the second inbound and this feature is not exercised.
- `script` applies to the *next* start or follow-up, not to an already-polling run. Set `running` before the first webhook.
- Fake default follow-up text is `fake followup done` if you skip the second `script` call. Assert the text you scripted.
