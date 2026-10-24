# Luminite verification map

This directory is the maintained source for verifying the user-facing behavior of Luminite. Read the index before driving the app, then use the matching feature file as the recipe.

## Baseline preconditions

- Launch with `.cursor/skills/verify-luminite/scripts/launch.sh` so the webhook is at `http://127.0.0.1:4173`.
- `MIX_ENV=test` is required: it is the repo's existing production boundary (`Luminite.Channel.Fake`, `Luminite.Cursor.Fake`).
- Default secret is `verify-webhook-secret` (header `x-imessage-webhook-secret`).
- Run `.cursor/skills/verify-luminite/scripts/doctor.sh` and require Fake channel, Fake cursor, and Elixir 1.17.x.
- Never drive an instance that was not started by this verification run.
- Concurrent runs must set a unique `LUMINITE_PORT` and `LUMINITE_RUN_DIR`.

## Driving conventions

- Start every recipe with `drive.sh reset` unless the feature is auth-without-secret (separate launch).
- Treat every command as literal. Keep header names and JSON keys unchanged.
- The user path is always `POST /webhooks/imessage`. `/verify/*` is inspect/script scaffolding only.
- Capture `--evidence /tmp/luminite-verify/evidence/<run-id>/<feature-id>` on the action and the resulting state.
- Cleanup kills the launched PID only. Evidence stays on disk.

## Proof and skip reporting

- Capture the webhook request and the HTTP status/body, not only the final outbound text.
- Mutation proof includes session status and Fake outbound for that `chat_id`.
- Record the feature ID and entry point with every artifact.
- Report an unreachable path with the attempted command and the unmet precondition.
- Do not report a skipped entry point as verified through a different path.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with verify-luminite` starts with `Preconditions:` and uses labeled bullets that pair each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

## Features

- [Accept inbound webhook](./inbound-accept.md) covers the provider POST and 202 ack.
- [Webhook authentication](./webhook-auth.md) covers missing secret, wrong secret, and unconfigured secret.
- [Invalid inbound](./invalid-inbound.md) covers malformed JSON and missing required fields.
- [Start agent and reply](./start-and-reply.md) covers a new thread starting a Cursor agent and the channel reply.
- [Follow up a running thread](./follow-up.md) covers a second inbound on a `:running` session.
- [Inbound attachments](./attachments.md) covers Linq-class media on the inbound payload.
- [Error replies](./error-replies.md) covers channel error text when start or poll fails.
