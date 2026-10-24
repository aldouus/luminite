# Luminite

Elixir/OTP iMessage webhook → Cursor Cloud Agents bridge. Pin is Elixir 1.17.3 / OTP 27.

## Commands

- **Build:** `mix deps.get` then `mix compile`. Also `MIX_ENV=test mix compile`.
- **Run (verify):** `.cursor/skills/verify-luminite/scripts/launch.sh` — HTTP webhook on `127.0.0.1:4173` with Fake channel + Fake cursor.
- **Lint / format:** `mix format --check-formatted`. Fix with `mix format`.
- **Type-check / vet:** `mix compile --warnings-as-errors`. No Dialyzer/Credo in this repo.
- **Test:** `mix test`.

## Proof

Use `.cursor/skills/verify-luminite/SKILL.md`. Drive `POST /webhooks/imessage` with curl. The default launch is Fake channel + Fake cursor — that loop is not proof of live Cursor or iMessage. Broken journeys stay in `features/` with the exposing drive and Linear id (T-28..T-45).
