# Session persistence

The thread → agent map and in-flight run ids must survive an OTP restart. A user who texts after a deploy must continue the same Cursor agent.

## Sub-features

- `persist-map` reloads `sessions` after boot (missing — `%{}` in process state).
- `persist-inflight` reschedules polls for non-terminal runs (missing).
- `persist-restart` same `cursor_agent_id` after `cleanup` + `launch` (broken).

## How to get to it (user POV)

- The service restarts.
- The next iMessage in an old chat continues the same agent.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Lost on restart (exposes T-39).** `script --status finished --result "patched the flaky test"` then `webhook --id msg_01 --chat chat_persist --text "fix the flaky test"`. `wait-idle`. `session --chat chat_persist` is `bc-fake-1` / `awaiting_user`. `.cursor/skills/verify-luminite/scripts/cleanup.sh` then `.cursor/skills/verify-luminite/scripts/launch.sh`. `doctor.sh`. `session --chat chat_persist --evidence /tmp/luminite-verify/evidence/$RUN_ID/session-persist-after`. HTTP `404` `no_session`. The next webhook starts `bc-fake-1` again (seq reset), which is a new Fake agent, not a restore.
- **Proof.** Session 200 before cleanup, 404 after relaunch. Do not treat a new `bc-fake-1` as the same agent.

## Gotchas

- T-39: thread to agent mapping is lost on restart. `init/1` sets `sessions: %{}`.
- `cleanup.sh` + `launch.sh` is an OTP restart of the verify VM, not a product release — enough to expose in-memory state.
- Fake `reset` also wipes seq; do not reset between the two session reads, only restart.
