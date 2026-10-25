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
| `PORT` | no | HTTP listen port (default `4000`) |
| `IMESSAGE_WEBHOOK_SECRET` | yes (runtime) | Linq signing secret (`whsec_…` or raw). HMAC over the raw body |
| `LUMINITE_ALLOWED_SENDERS` | yes in prod | Comma-separated handles allowed to start an agent. Unset in prod denies every sender |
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

The process listens on `PORT` and routes `POST /webhooks/imessage` to the plug.

Headers (Standard Webhooks): `webhook-id`, `webhook-timestamp` (unix seconds, within 5 minutes), `webhook-signature` (`v1,<base64>`). Signed content is `{webhook-id}.{webhook-timestamp}.{raw body}`. A legacy `x-webhook-signature` (`sha256=<hex>` HMAC-SHA256 of the raw body) is also accepted. Missing or invalid signatures return `401`.

`message.received` envelopes (`webhook_version` `2026-02-03` and `2025-01-01`) are accepted. Other event types, outbound, and `is_from_me` are acknowledged and do not start an agent. A repeated event id or message id inside 30 minutes does not start a second agent.

Success for a new inbound message: `202` with `{id, thread_id, text, direction}`. Senders not listed in `LUMINITE_ALLOWED_SENDERS` get `403` and no agent.

## Domain

- `%Luminite.Message{}` — normalized inbound/outbound message
- `%Luminite.Session{}` — `thread_id` ↔ `cursor_agent_id`, status `:idle | :running | :awaiting_user`
- `%Luminite.AgentRun{}` — one Cursor run (`prompt`, status, `result_summary`)

Behaviours: `Luminite.Channel`, `Luminite.Cursor.Client`.
