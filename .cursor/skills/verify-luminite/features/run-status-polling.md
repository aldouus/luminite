# Run status polling

Every documented Cursor v1 run status must map to an `AgentRun` atom with a correct terminal flag. Unknown statuses must not be treated as a finished error. Live poll of a real agent needs a `CURSOR_API_KEY`.

## Sub-features

- `poll-known` maps `CREATING` / `RUNNING` / `FINISHED` / `ERROR` / `CANCELLED` / `EXPIRED`.
- `poll-waiting` maps `WAITING_FOR_BACKGROUND_WORK` as non-terminal (broken — `:error`, terminal).
- `poll-idle-unknown` maps `IDLE` and any other string without finishing the run (broken — `:error`).
- `poll-live` `GET /v1/agents/:id/runs/:run` (needs secret).

## How to get to it (user POV)

- After a start, the bridge polls until the run is actually done (or waiting for the user / background work).
- A wait-for-background status must not look like a crash.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy (mapper uses the in-process Req stub; doctor Fake is fine).

- **FINISHED.** Run `.cursor/skills/verify-luminite/scripts/drive.sh cursor-status --http-status FINISHED --pr-url https://github.com/example/luminite-target/pull/9 --evidence /tmp/luminite-verify/evidence/$RUN_ID/run-status-finished`. `status=finished`, `terminal=true`, `dropped_pr_url` still set (T-43).
- **RUNNING.** `cursor-status --http-status RUNNING`. `status=running`, `terminal=false`.
- **WAITING_FOR_BACKGROUND_WORK (exposes T-29).** `cursor-status --http-status WAITING_FOR_BACKGROUND_WORK --evidence /tmp/luminite-verify/evidence/$RUN_ID/run-status-waiting`. `status=error`, `terminal=true`. That is the failure.
- **IDLE / unknown.** `cursor-status --http-status IDLE` and `--http-status NOT_A_STATUS`. Both `status=error`, `terminal=true`.
- **Live poll.** Needs `CURSOR_API_KEY`. Closest offline drive is `cursor-status` (real `Luminite.Cursor.HTTP.to_run/2` + existing `req_module` hook).
- **Proof.** The WAITING transcript (`error` + terminal). Do not mark FINISHED-only as full mapping.

## Gotchas

- T-29: `status_atom/1` falls through `_other` to `:error`. `:error` is terminal in `AgentRun`.
- `cursor-status` is `/verify` scaffolding that calls the real mapper. It is not a live agent poll.
- Fake script atoms (`finished`, `running`) skip `status_atom/1` entirely.
