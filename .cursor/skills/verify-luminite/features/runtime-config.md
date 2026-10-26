# Runtime config

Boot must require `CURSOR_API_KEY`, `IMESSAGE_WEBHOOK_SECRET`, and `CURSOR_REPO_URL`. There is no placeholder repo. `CURSOR_API_BASE` and `CURSOR_REPO_REF` must override when set.

## Sub-features

- `config-required` refuses to boot when required env is missing (broken — all optional).
- `config-no-placeholder` has no `github.com/example/luminite-target` default (broken).
- `config-overrides` honors `CURSOR_API_BASE` / `CURSOR_REPO_REF`.
- `config-test` test env still injects Fake doubles.

## How to get to it (user POV)

- Export the documented env and start the app.
- A missing key must fail loud at boot, not at the first webhook.

## Driving it with verify-luminite

Preconditions:

- Repo root, Elixir 1.17.x. Do not launch the Fake loop first for `runtime-config` (it does not need the port).

- **Dev defaults (exposes T-37).** Run `.cursor/skills/verify-luminite/scripts/drive.sh runtime-config --evidence /tmp/luminite-verify/evidence/$RUN_ID/runtime-config-dev`. Expect `cursor_api_key=nil`, `imessage_webhook_secret=nil` (or `set` only if you exported them), `cursor_repo_url="https://github.com/example/luminite-target"`, `cursor_repo_ref="main"`, `cursor_api_base="https://api.cursor.com"`, `channel=Luminite.Channel.Fake`.
- **Running Fake instance.** After `launch.sh`, `drive.sh config` shows test key/secret set and the same placeholder repo.
- **Override.** `CURSOR_REPO_REF=dev CURSOR_API_BASE=https://example.invalid MIX_ENV=dev mix run --no-start -e 'IO.puts(Application.get_env(:luminite, :cursor_repo_ref)); IO.puts(Application.get_env(:luminite, :cursor_api_base))'` prints `dev` and the override. Repo still placeholders if `CURSOR_REPO_URL` is unset.
- **Proof.** The printed nils + placeholder URL. Do not treat `launch.sh` filling `verify-webhook-secret` as product validation.

## Gotchas

- T-37: required env is optional and the repo defaults to a placeholder.
- `runtime.exs` only applies when `config_env() != :test`. `MIX_ENV=test` uses `config/test.exs`.
- Secret values are printed as `set` / `nil`, never the raw key.
