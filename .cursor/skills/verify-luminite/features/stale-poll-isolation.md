# Stale poll isolation

Only the current run id may change a session. A late poll from a replaced run must not rewrite `cursor_agent_id` or send a second result. `await_idle/3` must mean "this thread's current run is done", not "status happens to be idle".

## Sub-features

- `isolate-run-id` ignores `{:poll, thread, old_run, old_agent}` after a newer run exists.
- `await-idle-current` waits for the current run; `:idle` after an error is not success for a later start.
- `no-stale-outbound` does not append the old `result_summary` after the new one.

## How to get to it (user POV)

- Send a second prompt that starts (or should continue) work.
- An old "agent finished" must not overwrite the new reply.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Stale poll overwrites (exposes T-31).** `script --status finished --result "result:run-1"` then `webhook --id msg_s1 --chat chat_stale --text "first"`. `wait-idle --chat chat_stale`. Session `bc-fake-1`. `script --status finished --result "result:run-2"` then `webhook --id msg_s2 --chat chat_stale --text "second"` (T-28 new agent). `wait-idle`. Session `bc-fake-2`. Run `.cursor/skills/verify-luminite/scripts/drive.sh inject-poll --chat chat_stale --run-id run-fake-1 --agent-id bc-fake-1 --evidence /tmp/luminite-verify/evidence/$RUN_ID/stale-poll-inject`. Sleep 50 ms. `session` is `bc-fake-1` again. `outbound` is `["result:run-1","result:run-2","result:run-1"]` (order may vary).
- **await_idle on idle.** After a poll error the session is `:idle` and `wait-idle` returns 200 immediately. That is not "the current run finished successfully".
- **Proof.** Session after inject-poll plus the outbound list. Do not stop at the second 202.

## Gotchas

- T-31: stale polls overwrite the current session. `Map.update!` does not compare `run_id` to the session.
- `inject-poll` is verify scaffolding that delivers the same `{:poll, ...}` message the orchestrator uses. It is not a product API.
- T-28 is what creates `bc-fake-2` on the same thread so the stale poll is visible.
