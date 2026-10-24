# Health endpoint

A product readiness probe (optional in review b) should answer whether the orchestrator is up and required env is present. `/verify/health` is skill scaffolding, not that probe.

## Sub-features

- `health-listen` serves `GET /health` (or `/ready`) on the product listener (missing).
- `health-orchestrator` fails if Orchestrator is down.
- `health-verify` `GET /verify/health` on `launch.sh` (scaffolding only).

## How to get to it (user POV)

- A load balancer or Cloud Agent doctor hits `/health` on `PORT`.

## Driving it with verify-luminite

Preconditions:

- Verify `launch.sh` is **not** bound on `LUMINITE_PORT` for the product check.

- **Product has no probe.** `drive.sh product-listen --evidence /tmp/luminite-verify/evidence/$RUN_ID/health-product`. curl to `/health` or `/webhooks/imessage` fails (T-32). There is no second route to try.
- **Scaffolding health.** After `launch.sh`, `curl -sf http://127.0.0.1:4173/verify/health`. `ok=true`. That is not the product endpoint. `doctor.sh` uses it.
- **Proof.** product-listen failure. Do not cite `/verify/health` 200 as readiness.

## Gotchas

- The plug is webhook-only. Review b called this optional; it stays in the map as missing.
- T-32 is the blocker for any product route.
