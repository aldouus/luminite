# Toolchain and CI

A fresh machine must install the pinned Elixir/OTP, compile, and run tests. CI must format, compile with warnings as errors, test, and `mix hex.audit` clean.

## Sub-features

- `tool-pin` Elixir 1.17.3 / OTP 27 on Cloud Agent via `.cursor/install.sh` (this PR).
- `tool-fresh-readme` README still says `mix deps.get` with no installer (T-45 leftover).
- `ci-missing` no `.github` workflow (T-45).
- `ci-format` `mix format --check-formatted` exits 0 (broken — T-45).
- `ci-audit` `mix hex.audit` exits 0 (broken — `plug_crypto 2.2.0`, T-44).

## How to get to it (user POV)

- Clone on a Cloud Agent or CI runner and get a green build without hand-installing Elixir.

## Driving it with verify-luminite

Preconditions:

- Repo root. Elixir 1.17.x already on PATH in this environment.

- **Format (exposes T-45).** `.cursor/skills/verify-luminite/scripts/drive.sh format-check --evidence /tmp/luminite-verify/evidence/$RUN_ID/toolchain-format`. Exit 1 (`orchestrator.ex` extra blank line; a test line-length). Do not run `mix format` to "fix" it here.
- **Audit (exposes T-44).** `drive.sh hex-audit`. Exit 1 on `plug_crypto 2.2.0` (EEF-CVE-2026-105963). Do not bump the lock.
- **Install exists.** `bash -n .cursor/install.sh` and `jq . .cursor/environment.json`. This PR supplies the Cloud Agent pin; it does not add CI.
- **Tests.** `mix test` — 6 tests, 0 failures (pre-existing). No new tests in this PR.
- **Proof.** Nonzero format + audit exits. Do not treat `mix test` green as CI.

## Gotchas

- T-44: bump vulnerable `plug_crypto` 2.2.0 — out of scope for this PR.
- T-45: fresh machines cannot build (without this env) and there is no CI. The install script is the env half only.
- Product code stays unformatted on purpose here.
