# User commands

`/cancel`, `/status`, and `/new` are first-class inbound commands. They are not prompts. `/cancel` is part of T-40.

## Sub-features

- `cmd-cancel` stops the current run and acks (missing).
- `cmd-status` replies with session / run status without starting work (missing).
- `cmd-new` forgets the thread mapping and starts a fresh agent (missing).
- `cmd-unknown` non-command text is still a prompt.

## How to get to it (user POV)

- Text `/status` to see whether the agent is running.
- Text `/cancel` to stop it.
- Text `/new` to start over.

## Driving it with verify-luminite

Preconditions:

- Fake-loop instance healthy; `drive.sh reset` done.

- **Each command is a prompt (exposes T-40).** For each of `/cancel`, `/status`, `/new`: `reset`, `script --status finished --result "treated as prompt"`, `webhook --id msg_cmd --chat chat_cmd --text "/cancel"` (then the others on new chats). HTTP `202`. `session` has a Fake agent. Outbound is `treated as prompt`.
- **Proof.** Three 202s that start agents. There is no command parser to wait for.

## Gotchas

- T-40 covers cancel. `/status` and `/new` have no Linear of their own; they are missing the same way.
- Leading `/` is not special-cased in `normalize/1` or `dispatch/3`.
- Do not invent command responses in the recipe.
