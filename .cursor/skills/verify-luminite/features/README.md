# Luminite verification map

Maintained source for verifying Luminite. Read this index, then the feature file. Several user-facing paths are broken; those files keep the journey and record the exposing drive plus the Linear id in Gotchas.

## Baseline preconditions

- Default Fake loop: `.cursor/skills/verify-luminite/scripts/launch.sh` at `http://127.0.0.1:4173`. That listener is skill scaffolding (T-32). It is not the product HTTP server.
- `MIX_ENV=test` wires `Luminite.Channel.Fake` and `Luminite.Cursor.Fake`.
- Secret `verify-webhook-secret` unless a recipe says otherwise.
- `doctor.sh` for Fake-loop recipes only.
- Unique `LUMINITE_PORT` + `LUMINITE_RUN_DIR` per instance.
- Never treat Fake outbound as Linq egress or as `Luminite.Cursor.HTTP`.

## Driving conventions

- `drive.sh reset` before Fake-loop mutations unless the recipe is a second launch.
- Literal commands. Provider path is `POST /webhooks/imessage`.
- `--evidence /tmp/luminite-verify/evidence/<run-id>/<feature-id>`.
- Cleanup kills the launched PID only.

## Proof and skip reporting

- Capture action + resulting state.
- Report an unreachable path with the command and the unmet precondition.
- Do not mark a Fake-only success as the real Cursor or iMessage flow.
- Broken journeys stay; the failure and T-N go in Gotchas.

## Feature entry contract

H1 + one paragraph, then exactly `Sub-features`, `How to get to it (user POV)`, `Driving it with verify-luminite`, `Gotchas`.

## Features

- [Webhook ingress](./webhook-ingress.md) — product HTTP listener and `/webhooks/imessage` routing (T-32).
- [Webhook authentication](./webhook-auth.md) — shared secret; HMAC/timestamp later (T-34).
- [Webhook payload](./webhook-payload.md) — README JSON vs Linq `message.received` (T-35).
- [Sender allowlist](./sender-allowlist.md) — allowed vs denied `from` (T-33).
- [Replay dedupe](./replay-dedupe.md) — one run per event id; signed bodies (T-34).
- [Agent start](./agent-start.md) — first text → `POST /v1/agents` with repo, ref, images (T-38 live).
- [Agent follow-up](./agent-followup.md) — reuse after `FINISHED`; no `409` while running (T-28).
- [Run status polling](./run-status-polling.md) — every v1 status, including `WAITING_FOR_BACKGROUND_WORK` (T-29).
- [Poll budget and cancel](./poll-budget-and-cancel.md) — timeout, backoff, `/cancel` (T-40).
- [Stale poll isolation](./stale-poll-isolation.md) — only the current run may finish a session (T-31).
- [Reply egress](./reply-egress.md) — Linq `POST /v3/messages` (T-30).
- [Reply content](./reply-content.md) — result + branch/`prUrl`; no `inspect/1` (T-36, T-43).
- [Attachments](./attachments.md) — image `prompt.images` (T-42).
- [Runtime config](./runtime-config.md) — required env, no placeholder repo (T-37).
- [Orchestrator resilience](./orchestrator-resilience.md) — no crash; webhook 503 if down (T-38).
- [Session persistence](./session-persistence.md) — thread→agent survives restart (T-39).
- [Concurrency](./concurrency.md) — slow Cursor call does not block other threads (T-41).
- [Fake doubles](./fake-doubles.md) — offline Fake loop (not live proof).
- [User commands](./user-commands.md) — `/cancel`, `/status`, `/new` (T-40).
- [Health endpoint](./health-endpoint.md) — product readiness probe.
- [Toolchain and CI](./toolchain-and-ci.md) — pin, install, format, `mix hex.audit` (T-44, T-45).
