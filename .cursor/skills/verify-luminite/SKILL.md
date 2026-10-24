---
name: verify-luminite
description: Drive Luminite's iMessage webhook HTTP surface (POST /webhooks/imessage) the way a provider does, with Fake channel and Fake cursor at the production boundary. Use to prove inbound accept, auth, payload errors, agent start/reply, and follow-up after a code change.
---

# Verify Luminite

Luminite is an HTTP service from a provider's point of view: Linq-class JSON is POSTed to the iMessage webhook plug. This skill launches the OTP app, mounts that plug on a local port, and drives it with curl. Cursor Cloud Agents and iMessage egress stay behind the repo's existing fakes (`Luminite.Cursor.Fake`, `Luminite.Channel.Fake`) — the same production boundary the test env already uses.

Do not start a second copy on a port you did not launch. Two BEAM VMs can run side by side on different `LUMINITE_PORT` values; a shared instance must be refused.

## Launch

Exact command (from the repo root):

```bash
.cursor/skills/verify-luminite/scripts/launch.sh
```

Defaults: `LUMINITE_PORT=4173`, `IMESSAGE_WEBHOOK_SECRET=verify-webhook-secret`, `LUMINITE_RUN_DIR=/tmp/luminite-verify/run`, `MIX_ENV=test` (wires Fake channel + Fake cursor).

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

**Ready** when stdout prints `luminite verify ready on 127.0.0.1:4173` and `GET /verify/health` returns `{"ok":true,...}`. The server log line `luminite verify listening on 127.0.0.1:<port>` is written first; do not treat listen-only as ready until health is ok.

**Teardown:** `.cursor/skills/verify-luminite/scripts/cleanup.sh` (same `LUMINITE_RUN_DIR`). Kills only the PID in that run dir.

## Doctor

Read-only. Does not POST the webhook or reset fakes.

```bash
.cursor/skills/verify-luminite/scripts/doctor.sh
```

Worth driving only when it exits 0: the recorded PID is alive, it owns `LUMINITE_PORT`, health is ok, Elixir is 1.17.x, channel is `Luminite.Channel.Fake`, cursor is `Luminite.Cursor.Fake`, and the webhook secret is configured unless `LUMINITE_EMPTY_SECRET=1`.

## Drive

Harness is curl against the launched port, plus the helpers below. The only user path is `POST /webhooks/imessage` with header `x-imessage-webhook-secret` and Linq-class JSON (`id`, `chat_id`, `text`, optional `from`, `timestamp`, `attachments`).

```bash
.cursor/skills/verify-luminite/scripts/drive.sh webhook \
  --id msg_01 --chat chat_01 --from +15551234567 \
  --text "fix the flaky test" --timestamp 2026-10-06T12:00:00Z
```

```bash
.cursor/skills/verify-luminite/scripts/drive.sh unauthorized
.cursor/skills/verify-luminite/scripts/drive.sh wrong-secret
.cursor/skills/verify-luminite/scripts/drive.sh invalid-json
.cursor/skills/verify-luminite/scripts/drive.sh invalid-payload
.cursor/skills/verify-luminite/scripts/drive.sh script --status finished --result "patched the flaky test"
.cursor/skills/verify-luminite/scripts/drive.sh wait-idle --chat chat_01
.cursor/skills/verify-luminite/scripts/drive.sh outbound --chat chat_01
.cursor/skills/verify-luminite/scripts/drive.sh session --chat chat_01
.cursor/skills/verify-luminite/scripts/drive.sh last-inbound
.cursor/skills/verify-luminite/scripts/drive.sh reset
```

Pass `--evidence DIR` on any drive command to write `request.*` / `response.*` / `meta.txt` under that directory. Recipes live in `features/`.

`/verify/*` routes are verification scaffolding (health, fake-cursor scripts, session/outbound inspect). They are not user paths. Do not treat a `/verify` 200 as proof of the webhook.

## Evidence

Write proofs under `/tmp/luminite-verify/evidence/<run-id>/<feature-id>/`. That directory is outside the repo and is not deleted by cleanup.

Proof standards:

- Exercise `POST /webhooks/imessage` (the real provider path). Do not call `Orchestrator.handle_inbound/1` from IEx as a substitute.
- Capture the curl action (request headers + body + status) and the resulting state (response body, then session and Fake outbound).
- Verify side effects: after a successful start, `wait-idle` then `outbound` must show the agent reply text on that `chat_id`. After follow-up, `session.cursor_agent_id` must be unchanged.
- Mocks only at the existing production boundary: `Luminite.Cursor.Fake` and `Luminite.Channel.Fake`. Do not stub the webhook plug or the orchestrator.

Unproven live (no keys, and real egress is not implemented):

- Real Cursor Cloud Agents API (`Luminite.Cursor.HTTP` against `api.cursor.com`)
- Real iMessage/Linq provider ingress
- Real iMessage egress (`Luminite.Channel.IMessage.Webhook.send_message/2` returns `{:error, :egress_not_configured}`)
- Cursor start/poll failures: Fake has no error-injection API, so the `"luminite error:"` / `"luminite poll error:"` channel strings cannot be produced through the webhook

## Cleanup

```bash
.cursor/skills/verify-luminite/scripts/cleanup.sh
```

Kills only the PID recorded by `launch.sh` in `LUMINITE_RUN_DIR`. Removes that run dir's pid/ready/log scratch. Does not delete `/tmp/luminite-verify/evidence`.

## Helpers

All helpers are executable. Invoke from the repo root. They read `LUMINITE_PORT` and `LUMINITE_RUN_DIR`.

| Helper | Invocation |
|---|---|
| Launch | `.cursor/skills/verify-luminite/scripts/launch.sh` |
| Doctor | `.cursor/skills/verify-luminite/scripts/doctor.sh` |
| Drive | `.cursor/skills/verify-luminite/scripts/drive.sh <command> [flags]` |
| Cleanup | `.cursor/skills/verify-luminite/scripts/cleanup.sh` |
| Server (used by launch) | `MIX_ENV=test mix run --no-halt .cursor/skills/verify-luminite/scripts/server.exs` |
