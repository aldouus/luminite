# Orchestrator resilience

A bad Cursor payload or nil key must not crash the orchestrator. If the orchestrator is down, the webhook must 503, not 202 a message that will never run.

## Sub-features

- `resilient-nil-key` returns an error tuple instead of `ArgumentError`.
- `resilient-non-map` handles a non-map Cursor body (`CaseClauseError` today).
- `resilient-unknown-thread-poll` does not `Map.update!` a missing thread (`KeyError`).
- `webhook-503` when `Process.whereis(Orchestrator)` is nil.

## How to get to it (user POV)

- A single bad Cursor response must not take down every chat.
- If the bridge is unhealthy, the provider should retry (503), not see 202.

## Driving it with verify-luminite

Preconditions:

- Stop any process on 4176 first.

- **Nil key crash, webhook still 202 (exposes T-38).** `MIX_ENV=dev LUMINITE_CURSOR_CLIENT=http LUMINITE_PORT=4176 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4176 .cursor/skills/verify-luminite/scripts/launch.sh`. POST README JSON with the verify secret. HTTP `202` (cast already accepted). Orchestrator hits `nil <> ":"`. Supervisor restarts an empty process. `session --chat chat_01` is 404. Cleanup 4176 only.
- **Stale poll KeyError.** On the default Fake loop, `inject-poll --chat chat_missing --run-id run-x --agent-id bc-x` after reset. No session for `chat_missing`. The poll `Map.update!` raises. Webhook on another chat still 202.
- **503 is missing.** Kill is not required: `Webhook.call` always 202 after `handle_inbound`. There is no `whereis` check.
- **Proof.** 202 plus a missing session after the HTTP-cursor nil-key launch. Do not call that a handled error.

## Gotchas

- T-38: one bad call crashes the orchestrator while the webhook keeps returning 202.
- `handle_inbound` is `cast`. The plug cannot see the crash.
- Fake `start_agent` never takes this path.
