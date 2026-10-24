# Agent follow-up

After `FINISHED`, the next text on that thread must reuse the same Cursor agent. A text during an active run must steer or queue. It must not start a new agent and must not surface `409 agent_busy` to the user.

Offline: Fake reuses `cursor_agent_id` after `:awaiting_user` and while `:running`. HTTP `send_followup/3` adds `delivery: "steer"` only while `:running`. Live follow-up / 409 still needs a `CURSOR_API_KEY`.

## Sub-features

- `follow-after-finished` reuses `cursor_agent_id` after a terminal run.
- `follow-while-running` steers the same agent (Fake new-run; live untested-needs-secret).
- `follow-no-409` never texts `409 agent_busy` (409 is swallowed / steered; Fake never 409s).

## How to get to it (user POV)

- Wait for a reply, then send another iMessage in the same chat.
- Send another iMessage while the agent is still working.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **After finished (T-28).** Run `script --status finished --result "first done"` then `webhook --id msg_a --chat chat_follow --text "start work"`. `wait-idle`. `session --chat chat_follow` — record `cursor_agent_id` (`bc-fake-1`). Run `webhook --id msg_b --chat chat_follow --text "also add logging" --evidence /tmp/luminite-verify/evidence/$RUN_ID/agent-followup-after-finish`. `wait-idle`. `session` is still `bc-fake-1`.
- **While running (Fake only).** `drive.sh reset`. `script --status running`. `webhook --id msg_c --chat chat_run --text "start work"`. `session` is `:running` / `bc-fake-1`. `script --status finished --result "followup complete"`. `webhook --id msg_d --chat chat_run --text "also add logging"`. `wait-idle`. Same `bc-fake-1`. This is Fake `send_followup`, not a live Cursor follow-up, and not a 409.
- **Live follow-up / 409.** Needs `CURSOR_API_KEY`. Closest offline drive is the two recipes above. Do not cite Fake reuse as proof the product continues a finished live agent.
- **Proof.** The pair of session ids after a finished run. Same `bc-fake-1` is the Fake-loop pass.

## Gotchas

- T-28: `dispatch/3` follows up whenever `cursor_agent_id` is set; `delivery: "steer"` only while `:running`. A stub `409 agent_busy` is not sent to the user.
- Fake never returns HTTP 409. A Fake success while `:running` is not "no 409 on live".
- Live `POST /v1/agents/{id}/runs` (with and without `delivery`) is untested-needs-secret.
