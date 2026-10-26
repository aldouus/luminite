# Webhook authentication

The provider must send `x-imessage-webhook-secret` matching `IMESSAGE_WEBHOOK_SECRET`. A later contract is HMAC + timestamp skew on the Linq signature headers. Shared-secret 401/500 paths work on the plug. Signature headers are ignored (T-34).

## Sub-features

- `auth-missing` returns 401 `unauthorized` when the secret header is absent.
- `auth-wrong` returns 401 when the header does not match.
- `auth-unconfigured` returns 500 `webhook_secret_not_configured` when the process has no secret.
- `auth-hmac` rejects a bad HMAC / stale timestamp (not implemented).

## How to get to it (user POV)

- POST `/webhooks/imessage` without the secret, with the wrong secret, or with Linq signature headers.
- Run the service with `IMESSAGE_WEBHOOK_SECRET` empty.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy at `http://127.0.0.1:4173` with secret `verify-webhook-secret` (`doctor.sh` ok).

- **Missing header.** Run `.cursor/skills/verify-luminite/scripts/drive.sh unauthorized --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-auth-missing`. HTTP `401`, `{"error":"unauthorized"}`.
- **Wrong secret.** Run `.cursor/skills/verify-luminite/scripts/drive.sh wrong-secret --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-auth-wrong`. HTTP `401`.
- **Unconfigured secret.** `LUMINITE_EMPTY_SECRET=1 LUMINITE_PORT=4175 LUMINITE_RUN_DIR=/tmp/luminite-verify/run-4175 .cursor/skills/verify-luminite/scripts/launch.sh`. POST a valid payload to 4175. HTTP `500`, `{"error":"webhook_secret_not_configured"}`. Cleanup that run dir only.
- **Dummy HMAC still accepted or rejected only by JSON shape.** Run `.cursor/skills/verify-luminite/scripts/drive.sh linq-envelope --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-auth-hmac`. Headers include `x-webhook-signature` and `x-webhook-timestamp`. Status is `422` from missing README fields, not `401` from a bad HMAC.
- **Proof.** 401/500 transcripts for the shared secret. HMAC is unproven and unimplemented.

## Gotchas

- T-34: Linq signature headers are ignored. A 422 on `linq-envelope` is payload rejection (T-35), not signature failure.
- Default `launch.sh` fills `verify-webhook-secret` when the env var is unset. The 500 path needs `LUMINITE_EMPTY_SECRET=1`.
- Shared-secret 401/500 is not proof of HMAC auth.
