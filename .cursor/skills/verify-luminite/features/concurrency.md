# Concurrency

A slow Cursor HTTP call on one thread must not block `get_session` or inbound on another thread. Start / poll / follow-up must not run inside the orchestrator GenServer call/info that other chats wait on.

## Sub-features

- `nonblock-get` `get_session/2` on thread B returns while thread A is in a slow `GET`.
- `nonblock-inbound` a second chat 202s and starts without waiting for A's HTTP.
- `async-cursor` Cursor work is a Task (or similar), not `handle_info`/`handle_cast` inline.

## How to get to it (user POV)

- Two people text at once. One slow agent must not stall the other chat.

## Driving it with verify-luminite

Preconditions:

- No Fake delay hook exists. Default Fake `start_agent` / `get_status` are in-process and fast.

- **Documented block (exposes T-41).** `handle_cast({:inbound, ...})` and `handle_info({:poll, ...})` call `state.cursor.*` synchronously. A 400 ms `GET` held `get_session/2` for ~381 ms in the review probe. This skill does not add a sleep to the product or a new test.
- **Closest Fake drive (does not prove the fix).** On the default loop, `webhook` chat A and immediately `session` chat B. Both return quickly because Fake is instant. That is not a pass.
- **Live slow call.** Needs `CURSOR_API_KEY` and a slow/waiting agent, or an external delay stub. No closest offline drive reproduces the 381 ms hold without changing product code.
- **Proof.** Report the commands and the unmet delay precondition. Do not mark a fast Fake pair as concurrent.

## Gotchas

- T-41: Cursor HTTP calls block every thread.
- Adding a `Process.sleep` to Fake or a product test would be a product/test change — out of scope.
- `inject-poll` is also synchronous on the GenServer once delivered.
