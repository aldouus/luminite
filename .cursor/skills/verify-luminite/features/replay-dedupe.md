# Replay dedupe

The same provider event id must start one Cursor run. Replayed bodies with a valid signature must not start a second agent. Unsigned bodies must be rejected once HMAC lands (T-34).

## Sub-features

- `dedupe-same-id` starts one run when `id` is POSTed twice.
- `dedupe-stable-agent` keeps the same `cursor_agent_id` for that thread.
- `dedupe-unsigned` rejects a body without a valid signature (not implemented).

## How to get to it (user POV)

- The provider retries the same `message.received` (same id).
- An attacker replays a captured POST.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Replay the same README event.** Run `.cursor/skills/verify-luminite/scripts/drive.sh signed-replay --id msg_01 --chat chat_01 --text "fix the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/replay-dedupe`. Both POSTs are HTTP `202`. Dummy `x-webhook-signature` / `x-webhook-timestamp` are accepted.
- **Count runs.** Run `.cursor/skills/verify-luminite/scripts/drive.sh wait-idle --chat chat_01` then `.cursor/skills/verify-luminite/scripts/drive.sh outbound --evidence /tmp/luminite-verify/evidence/$RUN_ID/replay-dedupe-out`. More than one outbound (or a second Fake agent) means the replay started another run.
- **Proof.** Two 202s and the outbound list. One 202 only would be the intended end state; today both land.

## Gotchas

- T-34: replayed webhooks start another agent and bodies are unsigned. Signature headers are ignored.
- Fake `seq` increments per `start_agent`, so two replays on a new thread produce two agents unless the session is `:running` (then Fake `send_followup` — still a second run).
- Do not treat a single Fake reply after a slow second POST as dedupe; check both HTTP statuses.
