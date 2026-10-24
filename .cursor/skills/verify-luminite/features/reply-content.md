# Reply content

A finished run's chat text must include the result plus branch / `prUrl`. Failures must be generic codes, not `inspect/1` of the raw reason (which can leak keys).

## Sub-features

- `content-result` sends `result_summary` (Fake does; live egress is T-30).
- `content-pr` appends branch / `prUrl` (broken — `to_run/2` drops `prUrl`).
- `content-generic-error` texts a stable code (broken — `inspect(reason)`).

## How to get to it (user POV)

- A successful agent replies with what changed and a PR link.
- A Cursor 401 replies with a short error, not a dumped tuple.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **prUrl dropped (exposes T-43).** Run `.cursor/skills/verify-luminite/scripts/drive.sh cursor-status --http-status FINISHED --pr-url https://github.com/example/luminite-target/pull/9 --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-content-pr`. `result_summary` is `result:run-1`. `dropped_pr_url` is the PR. The mapped run has no PR field. Fake outbound after a webhook is the result string only.
- **inspect error (exposes T-36).** `MIX_ENV=test LUMINITE_CURSOR_CLIENT=http LUMINITE_PORT=4176 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4176 .cursor/skills/verify-luminite/scripts/launch.sh` (doctor fails — expected). `drive.sh stub-http --fail-status 401` against that port. `webhook --id msg_err --chat chat_err --text "this should fail" --evidence /tmp/luminite-verify/evidence/$RUN_ID/reply-content-error`. `outbound` text is `luminite error: {:http_error, 401, %{"error" => "sk-test-secret"}}`. Cleanup 4176 only.
- **Fake success path.** Default Fake outbound is `fake agent done` / scripted result — not an error string. That path does not exercise T-36.
- **Proof.** cursor-status without PR in the mapped run, plus the inspect outbound on the HTTP-cursor launch.

## Gotchas

- T-43: replies drop the branch and PR link.
- T-36: raw error reasons are texted to the user.
- T-30: even a perfect string never leaves Fake.
- Do not use the Fake "fake agent done" path as an error-reply proof.
