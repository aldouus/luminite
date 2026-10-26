# Agent start

A first inbound text is supposed to `POST /v1/agents` with repo, ref, prompt text, and images. Fake `start_agent` is the only working end-to-end path today. Live create needs a `CURSOR_API_KEY`. A nil key crashes the orchestrator (T-38). Images are dropped (T-42).

## Sub-features

- `start-fake` starts a Fake agent and leaves a session `cursor_agent_id`.
- `start-http-body` builds `prompt.text` + `repos[].url/startingRef` (no `images`).
- `start-live` `POST https://api.cursor.com/v1/agents` (needs secret).
- `start-nil-key` raises when `cursor_api_key` is nil (T-38).

## How to get to it (user POV)

- Send a first iMessage on a new chat.
- The bridge should create one Cursor agent on the configured repo/ref.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Fake start (not live proof).** Run `.cursor/skills/verify-luminite/scripts/drive.sh script --status finished --result "patched the flaky test"` then `.cursor/skills/verify-luminite/scripts/drive.sh webhook --id msg_01 --chat chat_01 --text "fix the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/agent-start-fake`. HTTP `202`. Then `wait-idle` and `session --chat chat_01`. `cursor_agent_id` is `bc-fake-*`. Outbound is Fake only.
- **HTTP create body (Req stub).** Run `.cursor/skills/verify-luminite/scripts/drive.sh cursor-start --text "fix the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/agent-start-http`. `last_req.json.prompt` has `text` only. `repos[0].url` is the placeholder unless env overrides. No `images` key.
- **Nil key crash.** `MIX_ENV=dev LUMINITE_CURSOR_CLIENT=http LUMINITE_PORT=4176 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4176 .cursor/skills/verify-luminite/scripts/launch.sh`. POST a valid webhook to 4176. HTTP `202`; then `session` is 404 or the orchestrator restarts empty (T-38). Cleanup that run dir only.
- **Live create.** Needs `CURSOR_API_KEY`. Closest offline drive is `cursor-start`. Do not treat Fake outbound as `POST /v1/agents`.
- **Proof.** Fake session id plus the stubbed `last_req`. A Fake `bc-fake-*` is not a live agent.

## Gotchas

- T-38: nil `CURSOR_API_KEY` is `ArgumentError` in `http.ex` (`api_key <> ":"`).
- T-37: repo defaults to `github.com/example/luminite-target`.
- T-42: orchestrator passes only `message.text`; see attachments.
- Fake prompt is stored on the AgentRun; it is not the HTTP body.
