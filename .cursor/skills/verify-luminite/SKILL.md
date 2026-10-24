---
name: verify-luminite
description: Drive Luminite's iMessage webhook plug (POST /webhooks/imessage) with curl. Use to prove or expose inbound auth, payload shapes, Fake-loop start/reply, and the documented product gaps (no listener, no egress, follow-up, Linq envelope). Fake channel/cursor are test doubles, not proof of live Cursor or iMessage.
---

# Verify Luminite

Luminite's user-facing surface is a Linq-class iMessage webhook plug. This skill mounts that plug on a local port (verification scaffolding — the OTP app itself has no HTTP listener; T-32) and drives it with curl. `Luminite.Cursor.Fake` and `Luminite.Channel.Fake` are the repo's existing test doubles. A Fake outbound is not proof that iMessage or Cursor HTTP works.

Do not start a second copy on a port you did not launch. Two BEAM VMs can run side by side on different `LUMINITE_PORT` values; a shared instance must be refused.

## Launch

Exact command (from the repo root):

```bash
.cursor/skills/verify-luminite/scripts/launch.sh
```

Defaults: `LUMINITE_PORT=4173`, `IMESSAGE_WEBHOOK_SECRET=verify-webhook-secret`, `LUMINITE_RUN_DIR=/tmp/luminite-verify/run`, `MIX_ENV=test` (Fake channel + Fake cursor). This is scaffolding. `mix run --no-halt` without `server.exs` does not bind a port.

Isolation:

```bash
LUMINITE_PORT=4174 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4174 \
  .cursor/skills/verify-luminite/scripts/launch.sh
```

Empty secret (auth 500 path):

```bash
LUMINITE_EMPTY_SECRET=1 LUMINITE_PORT=4175 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4175 \
  .cursor/skills/verify-luminite/scripts/launch.sh
```

HTTP cursor / nil key (resilience; T-38):

```bash
MIX_ENV=dev LUMINITE_CURSOR_CLIENT=http LUMINITE_PORT=4176 \
  LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4176 \
  .cursor/skills/verify-luminite/scripts/launch.sh
```

**Ready** when stdout prints `luminite verify ready on 127.0.0.1:4173` and `GET /verify/health` returns `{"ok":true,...}`.

**Teardown:** `.cursor/skills/verify-luminite/scripts/cleanup.sh` (same `LUMINITE_RUN_DIR`). Kills only the PID in that run dir.

## Doctor

Read-only. Does not POST the webhook or reset fakes.

```bash
.cursor/skills/verify-luminite/scripts/doctor.sh
```

Worth driving the Fake loop only when it exits 0: recorded PID alive, port owned, Elixir 1.17.x, Fake channel + Fake cursor. HTTP-cursor launches are expected to fail doctor; that is not a skip of the Fake recipes.

## Drive

Harness is curl plus the helpers. The provider path is `POST /webhooks/imessage`. `/verify/*` is scaffolding (health, Fake scripts, session/outbound, HTTP-mapper stub). Do not treat a `/verify` 200 as proof of the webhook or of live Cursor.

```bash
.cursor/skills/verify-luminite/scripts/drive.sh webhook \
  --id msg_01 --chat chat_01 --from +15551234567 \
  --text "fix the flaky test" --timestamp 2026-10-06T12:00:00Z
```

```bash
.cursor/skills/verify-luminite/scripts/drive.sh linq-envelope
.cursor/skills/verify-luminite/scripts/drive.sh signed-replay
.cursor/skills/verify-luminite/scripts/drive.sh product-listen
.cursor/skills/verify-luminite/scripts/drive.sh cursor-status --http-status WAITING_FOR_BACKGROUND_WORK
.cursor/skills/verify-luminite/scripts/drive.sh cursor-start
.cursor/skills/verify-luminite/scripts/drive.sh inject-poll --chat chat_stale --run-id run-fake-1 --agent-id bc-fake-1
.cursor/skills/verify-luminite/scripts/drive.sh runtime-config
.cursor/skills/verify-luminite/scripts/drive.sh unauthorized
.cursor/skills/verify-luminite/scripts/drive.sh script --status finished --result "patched the flaky test"
.cursor/skills/verify-luminite/scripts/drive.sh wait-idle --chat chat_01
.cursor/skills/verify-luminite/scripts/drive.sh outbound --chat chat_01
.cursor/skills/verify-luminite/scripts/drive.sh session --chat chat_01
.cursor/skills/verify-luminite/scripts/drive.sh reset
```

Pass `--evidence DIR` to write `request.*` / `response.*` / `meta.txt`. Recipes: `features/`.

## Evidence

Write proofs under `/tmp/luminite-verify/evidence/<run-id>/<feature-id>/`. Cleanup does not delete that tree.

Proof standards:

- Exercise `POST /webhooks/imessage` for inbound features. Do not call `Orchestrator.handle_inbound/1` from IEx as a substitute.
- Capture the curl action and the resulting state (status/body, then session and Fake outbound where they apply).
- Mocks only at the existing production boundary (`Luminite.Cursor.Fake`, `Luminite.Channel.Fake`, or the Req stub already used by `Luminite.Cursor.HTTP` tests).
- A Fake outbound is proof of the Fake loop only. It is not proof of Linq egress or `POST /v1/agents`.
- Broken product paths stay in the map with the drive that exposes them and the Linear id (T-28..T-45). Do not rewrite a journey so a Fake success counts as the real flow.

Needs a live `CURSOR_API_KEY` (untested-needs-secret): real `POST/GET /v1/agents`, live follow-up/409, live poll statuses, live cancel. Closest offline drives are Fake or the Req stub; each feature file says which.

## Cleanup

```bash
.cursor/skills/verify-luminite/scripts/cleanup.sh
```

Kills only the PID in `LUMINITE_RUN_DIR`. Evidence survives.

## Helpers

| Helper | Invocation |
|---|---|
| Launch | `.cursor/skills/verify-luminite/scripts/launch.sh` |
| Doctor | `.cursor/skills/verify-luminite/scripts/doctor.sh` |
| Drive | `.cursor/skills/verify-luminite/scripts/drive.sh <command> [flags]` |
| Cleanup | `.cursor/skills/verify-luminite/scripts/cleanup.sh` |
| Server (scaffolding) | `MIX_ENV=test mix run --no-halt .cursor/skills/verify-luminite/scripts/server.exs` |
