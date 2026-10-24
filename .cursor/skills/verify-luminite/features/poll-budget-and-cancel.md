# Poll budget and cancel

A run that never reaches a terminal status must stop polling after a budget, reply with a timeout, and back off. `/cancel` must call the Cursor cancel API and stop the local poll.

## Sub-features

- `budget-timeout` replies after N polls and stops `send_after`.
- `budget-backoff` grows the interval past 500 ms.
- `cancel-command` `/cancel` hits cancel and idles the session (missing).
- `cancel-api` `POST`/`DELETE` a Cursor cancel path (missing; needs secret to prove live).

## How to get to it (user POV)

- An agent that hangs should time out in chat instead of polling forever.
- The user texts `/cancel` and the run stops.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Held-open run (exposes T-40).** Run `.cursor/skills/verify-luminite/scripts/drive.sh script --status running` then `webhook --id msg_hang --chat chat_hang --text "hang please" --evidence /tmp/luminite-verify/evidence/$RUN_ID/poll-budget-start`. `wait-idle --chat chat_hang --timeout-ms 800` is HTTP `504`. `session` stays `running`. No timeout outbound. Poll interval stays 5 ms (test) / 500 ms (dev).
- **`/cancel` is a prompt.** Run `drive.sh reset` then `script --status finished --result "treated as prompt"`. `webhook --id msg_cancel --chat chat_cancel --text "/cancel" --evidence /tmp/luminite-verify/evidence/$RUN_ID/poll-budget-cancel`. HTTP `202`. `session` has a new Fake agent. Outbound is the scripted result, not a cancel ack.
- **Live cancel API.** Needs `CURSOR_API_KEY` and a cancel endpoint the product does not call. No closest Fake cancel hook exists.
- **Proof.** 504 + still-running session, plus `/cancel` starting an agent.

## Gotchas

- T-40: polling never times out and runs cannot be cancelled. `handle_info` reschedules forever.
- User-commands.md covers `/status` and `/new` the same way.
- Do not treat `wait-idle` 504 as a product timeout reply; that helper is scaffolding.
