# Agent follow-up

After `FINISHED`, the next text on that thread must reuse the same Cursor agent. A text during an active run must steer or queue. It must not start a new agent and must not surface `409 agent_busy` to the user.

Today: after `:awaiting_user` the next inbound always `start_agent` (new id). Follow-up is only attempted while `:running`. Fake `send_followup` while running is not live 409 proof.

## Sub-features

- `follow-after-finished` reuses `cursor_agent_id` after a terminal run (broken — new agent).
- `follow-while-running` steers the same agent (Fake only; live untested-needs-secret).
- `follow-no-409` never texts `409 agent_busy` (broken on live; Fake never 409s).

## How to get to it (user POV)

- Wait for a reply, then send another iMessage in the same chat.
- Send another iMessage while the agent is still working.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **After finished (exposes T-28).** Run `script --status finished --result "first done"` then `webhook --id msg_a --chat chat_follow --text "start work"`. `wait-idle`. `session --chat chat_follow` — record `cursor_agent_id` (`bc-fake-1`). Run `webhook --id msg_b --chat chat_follow --text "also add logging" --evidence /tmp/luminite-verify/evidence/$RUN_ID/agent-followup-after-finish`. `wait-idle`. `session` is a **new** `bc-fake-2`. That is the failure, not a pass.
- **While running (Fake only).** `drive.sh reset`. `script --status running`. `webhook --id msg_c --chat chat_run --text "start work"`. `session` is `:running` / `bc-fake-1`. `script --status finished --result "followup complete"`. `webhook --id msg_d --chat chat_run --text "also add logging"`. `wait-idle`. Same `bc-fake-1`. This is Fake `send_followup`, not a live Cursor follow-up, and not a 409.
- **Live follow-up / 409.** Needs `CURSOR_API_KEY`. Closest offline drive is the two recipes above. Do not cite Fake reuse as proof the product continues a finished agent.
- **Proof.** The pair of session ids after a finished run. `bc-fake-1` then `bc-fake-2` exposes T-28.

## Gotchas

- T-28: follow-ups start a new agent instead of continuing the old one. `dispatch/3` only calls `send_followup` when `status == :running`.
- Fake never returns HTTP 409. A Fake success while `:running` is not "no 409 on live".
- Reworded from "follow up a running thread": that title described only the Fake `:running` path and hid the finished-run bug.
