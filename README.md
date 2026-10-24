# Luminite

Elixir OTP pilot: **iMessage in → Cursor cloud agent → iMessage out**.

No Slack, web chat, or Google/GitHub connectors. The coding loop is always Cursor Cloud Agents API v1.

## Loop

1. Provider POSTs Linq-class JSON to `Luminite.Channel.IMessage.Webhook`
2. `Luminite.Orchestrator` starts a Cursor agent (or sends a follow-up if the thread is already `:running`)
3. Orchestrator polls run status until terminal
4. Reply text is sent via the configured `Luminite.Channel` (`Fake` in tests; `Luminite.Channel.IMessage.Webhook` → Linq `POST /v3/chats/{chatId}/messages` in dev/prod)

## Setup

Requires Elixir ~> 1.15 (verified on 1.17.3 / OTP 27 via mise). Ubuntu apt’s 1.14 is too old for current `req`/`hpax`.

```bash
export PATH="$HOME/.local/bin:$PATH"
eval "$(mise activate bash)"   # if using mise
cd luminite
mix deps.get
mix test
```

## Environment

| Variable | Required | Purpose |
|---|---|---|
| `CURSOR_API_KEY` | yes (runtime) | Cursor user/service API key (Basic auth username) |
| `IMESSAGE_WEBHOOK_SECRET` | yes (runtime) | Shared secret; must match header `x-imessage-webhook-secret` |
| `LINQ_API_KEY` | yes (runtime send) | Linq bearer token for `POST /v3/chats/{chatId}/messages` |
| `CURSOR_REPO_URL` | no | Default repo for new agents (`https://github.com/org/repo`) |
| `CURSOR_REPO_REF` | no | Starting ref (default `main`) |
| `CURSOR_API_BASE` | no | Default `https://api.cursor.com` |
| `LINQ_API_BASE` | no | Default `https://api.linqapp.com/api/partner` |

Config is loaded from `config/runtime.exs` outside test. Tests use fakes (`Luminite.Channel.Fake`, `Luminite.Cursor.Fake`).

## Inbound webhook JSON

`POST` body (Linq-class, intentionally small):

```json
{
  "id": "msg_01",
  "chat_id": "chat_01",
  "from": "+15551234567",
  "text": "fix the flaky test",
  "timestamp": "2026-10-06T12:00:00Z",
  "attachments": [
    {"url": "https://cdn.example/a.png", "content_type": "image/png"}
  ]
}
```

Header: `x-imessage-webhook-secret: <IMESSAGE_WEBHOOK_SECRET>`

Success: `202` with `{id, thread_id, text, direction}`.

Mount the plug in your HTTP router (Bandit/Cowboy not bundled in this pilot):

```elixir
forward "/webhooks/imessage", to: Luminite.Channel.IMessage.Webhook
```

## Domain

- `%Luminite.Message{}` — normalized inbound/outbound message
- `%Luminite.Session{}` — `thread_id` ↔ `cursor_agent_id`, status `:idle | :running | :awaiting_user`
- `%Luminite.AgentRun{}` — one Cursor run (`prompt`, status, `result_summary`)

Behaviours: `Luminite.Channel`, `Luminite.Cursor.Client`.
