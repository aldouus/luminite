# Webhook ingress

A provider reaches Luminite on a bound HTTP port (`PORT`) at `/webhooks/imessage`. The OTP application is supposed to listen with Bandit or Cowboy and forward that path to `Luminite.Channel.IMessage.Webhook`.

## Sub-features

- `ingress-listen` binds the configured `PORT` when the product starts.
- `ingress-route` serves `POST /webhooks/imessage` on that listener.
- `ingress-no-adapter` is the current tree: no HTTP server dependency, `listening=[]`.

## How to get to it (user POV)

- Run the Luminite application (`mix run --no-halt` / release).
- Point the Linq (or other) webhook URL at `http://<host>:<PORT>/webhooks/imessage`.

## Driving it with verify-luminite

Preconditions:

- Verify `launch.sh` is **not** running on `LUMINITE_PORT` (that process is skill scaffolding, not the product).
- Repo root, Elixir 1.17.x on PATH.

- **Product boot has no listener.** Run `.cursor/skills/verify-luminite/scripts/drive.sh product-listen --evidence /tmp/luminite-verify/evidence/$RUN_ID/webhook-ingress`. `mix run --no-halt` starts `Luminite.Application` only. curl to `http://127.0.0.1:4173/webhooks/imessage` fails (connection refused / curl_exit nonzero).
- **Do not cite launch.sh as this feature.** `launch.sh` starts `.cursor/skills/verify-luminite/scripts/server.exs`, a gen_tcp adapter that is not in `mix.exs` or `application.ex`.
- **Proof.** The product-listen curl error plus `mix.exs` deps (`req`, `plug`, `jason` only). A 202 from `launch.sh` is not ingress proof.

## Gotchas

- T-32: the app never listens for webhooks. README "Mount the plug in your HTTP router (Bandit/Cowboy not bundled)" is the current contract.
- Never report the verify port as the product listener.
- After `product-listen` the short-lived `mix run` is killed by the helper; do not leave it up.
