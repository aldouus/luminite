# Run status polling

Every documented Cursor v1 run status must map to an `AgentRun` atom with a correct terminal flag. Unknown statuses must not be treated as a finished error. Live poll of a real agent needs a `CURSOR_API_KEY`.

## Sub-features

- `poll-known` maps `CREATING` / `RUNNING` / `FINISHED` / `ERROR` / `CANCELLED` / `EXPIRED`.
- `poll-waiting` maps `WAITING_FOR_BACKGROUND_WORK` as non-terminal.
- `poll-idle-unknown` maps `IDLE` and any other string without finishing the run.
- `poll-live` `GET /v1/agents/:id/runs/:run` (needs secret).

## How to get to it (user POV)

- After a start, the bridge polls until the run is actually done (or waiting for the user / background work).
- A wait-for-background status must not look like a crash.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy (mapper uses the in-process Req stub; doctor Fake is fine).

- **FINISHED.** Run `.cursor/skills/verify-luminite/scripts/drive.sh cursor-status --http-status FINISHED --pr-url https://github.com/example/luminite-target/pull/9 --evidence /tmp/luminite-verify/evidence/$RUN_ID/run-status-finished`. `status=finished`, `terminal=true`, `dropped_pr_url` still set (T-43).
- **RUNNING.** `cursor-status --http-status RUNNING`. `status=running`, `terminal=false`.
- **WAITING_FOR_BACKGROUND_WORK (T-29).** `cursor-status --http-status WAITING_FOR_BACKGROUND_WORK --evidence /tmp/luminite-verify/evidence/$RUN_ID/run-status-waiting`. `status=waiting_for_background_work`, `terminal=false`.
- **IDLE / unknown.** `cursor-status --http-status IDLE` → `status=idle`, `terminal=false`. `--http-status NOT_A_STATUS` → `status=unknown`, `terminal=false`.
- **Waiting then finished (Fake loop).** `script --status waiting_for_background_work --status finished --result "kept polling"` then `webhook` / `wait-idle` / `outbound`. Text is `kept polling`, not `agent finished with status error`.
- **Live poll.** Needs `CURSOR_API_KEY`. Closest offline drive is `cursor-status` (real `Luminite.Cursor.HTTP` mapper + existing `req_module` hook).
- **Proof.** The WAITING transcript (`waiting_for_background_work` + not terminal) plus the Fake waiting-then-finished outbound.

## Gotchas

- T-29: only `FINISHED` / `ERROR` / `CANCELLED` / `EXPIRED` are terminal. Unknown strings are logged and polled again (poll budget is T-40).
- `cursor-status` is `/verify` scaffolding that calls the real mapper. It is not a live agent poll.
- Fake script atoms skip `status_atom/1` unless the HTTP mapper drive is used.
