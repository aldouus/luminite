# Webhook authentication

The provider must send `x-imessage-webhook-secret` matching `IMESSAGE_WEBHOOK_SECRET`. A missing or wrong secret is rejected. If the operator never configured a secret, the endpoint fails closed with 500.

## Sub-features

- `auth-missing` returns 401 `unauthorized` when the header is absent.
- `auth-wrong` returns 401 `unauthorized` when the header does not match.
- `auth-unconfigured` returns 500 `webhook_secret_not_configured` when the process has no secret.

## How to get to it (user POV)

- POST `/webhooks/imessage` without the secret header.
- POST `/webhooks/imessage` with the wrong secret header.
- Run the service with `IMESSAGE_WEBHOOK_SECRET` unset/empty (operator misconfig).

## Driving it with verify-luminite

Preconditions:

- A normal instance is healthy at `http://127.0.0.1:4173` with secret `verify-webhook-secret`.
- `doctor.sh` reports `secret_configured=true` on that instance.

- **Missing header.** Run `.cursor/skills/verify-luminite/scripts/drive.sh unauthorized --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-auth-missing`. HTTP status is `401`. Body is `{"error":"unauthorized"}`.
- **Wrong secret.** Run `.cursor/skills/verify-luminite/scripts/drive.sh wrong-secret --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-auth-wrong`. HTTP status is `401`. Body is `{"error":"unauthorized"}`.
- **Unconfigured secret.** Launch a second instance: `LUMINITE_EMPTY_SECRET=1 LUMINITE_PORT=4175 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4175 .cursor/skills/verify-luminite/scripts/launch.sh`. POST a valid payload to port 4175 with any secret header. HTTP status is `500`. Body is `{"error":"webhook_secret_not_configured"}`. Tear down only that instance with `LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4175 .cursor/skills/verify-luminite/scripts/cleanup.sh`.
- **Proof.** Keep each curl transcript. A 401 or 500 with no outbound message on that chat is the side-effect check: the orchestrator must not start an agent.

## Gotchas

- The default launch helper fills `verify-webhook-secret` when the env var is unset. The 500 path requires `LUMINITE_EMPTY_SECRET=1` and its own port/run dir.
- Timing-safe compare still 401s on length mismatch. Do not expect a different error for short vs long secrets.
- A 401 after a previous 202 on the same port is not enough; capture the request headers that were sent.
