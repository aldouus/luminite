# Fake doubles

`Luminite.Channel.Fake` and `Luminite.Cursor.Fake` are the production-boundary test doubles. They are the only working end-to-end loop today (`MIX_ENV=test`). They are not Linq and not `Luminite.Cursor.HTTP`.

## Sub-features

- `fake-channel-outbound` records `send_message/2` in-process.
- `fake-cursor-script` scripts poll statuses for the next start or follow-up.
- `fake-reset` clears outbound, runs, and seq.
- `fake-not-live` never calls `api.cursor.com` or Linq.

## How to get to it (user POV)

- A developer runs the verify skill without provider secrets.

## Driving it with verify-luminite

Preconditions:

- `launch.sh` defaults (`MIX_ENV=test`, Fake channel + Fake cursor).
- `doctor.sh` exits 0.

- **Happy Fake loop.** `reset`. `script --status finished --result "patched the flaky test"`. `webhook --id msg_01 --chat chat_01 --text "fix the flaky test" --evidence /tmp/luminite-verify/evidence/$RUN_ID/fake-doubles-in`. `wait-idle --chat chat_01`. `outbound` and `session --chat chat_01 --evidence /tmp/luminite-verify/evidence/$RUN_ID/fake-doubles-out`. One outbound, `awaiting_user`, `bc-fake-1`.
- **Doctor boundary.** `doctor.sh` requires both Fakes. An HTTP-cursor launch is expected to fail doctor.
- **Proof.** 202 + Fake outbound + Fake agent id. State explicitly: this is not live Cursor or iMessage.

## Gotchas

- This file is the working offline path. Every other feature that only works here must say so.
- Unused Fake `:scripts` key is an accepted nit.
- `launch.sh` forcing Fake is scaffolding, not product env selection.
