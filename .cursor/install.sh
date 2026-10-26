#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# README-verified pin: Elixir 1.17.3 / OTP 27 (Ubuntu apt 1.14 is too old for req/hpax).
ELIXIR_VERSION="1.17.3"
OTP_VERSION="27.3.4"
OTP_MAJOR="${OTP_VERSION%%.*}"

if ! command -v unzip >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y --no-install-recommends unzip
fi

OTP_BIN="${HOME}/.elixir-install/installs/otp/${OTP_VERSION}/bin"
ELIXIR_BIN="${HOME}/.elixir-install/installs/elixir/${ELIXIR_VERSION}-otp-${OTP_MAJOR}/bin"

need_toolchain=0
if [[ ! -x "${ELIXIR_BIN}/elixir" || ! -x "${OTP_BIN}/erl" ]]; then
  need_toolchain=1
fi

if [[ "${need_toolchain}" -eq 1 ]]; then
  curl -fsS https://elixir-lang.org/install.sh -o /tmp/elixir-lang-install.sh
  sh /tmp/elixir-lang-install.sh "elixir@${ELIXIR_VERSION}" "otp@${OTP_VERSION}"
fi

if [[ ! -x "${ELIXIR_BIN}/elixir" || ! -x "${OTP_BIN}/erl" ]]; then
  echo "elixir/otp install missing under ${HOME}/.elixir-install" >&2
  exit 1
fi

link_bin() {
  local src="$1"
  if [[ -x "${src}" ]]; then
    sudo ln -sfn "${src}" "/usr/local/bin/$(basename "${src}")"
  fi
}

link_bin "${OTP_BIN}/erl"
link_bin "${OTP_BIN}/erlc"
link_bin "${OTP_BIN}/escript"
link_bin "${ELIXIR_BIN}/elixir"
link_bin "${ELIXIR_BIN}/elixirc"
link_bin "${ELIXIR_BIN}/iex"
link_bin "${ELIXIR_BIN}/mix"

hash -r || true

elixir --version
erl -noshell -eval 'io:format("OTP ~s~n", [erlang:system_info(otp_release)]), halt().'

mix local.hex --force
mix local.rebar --force
mix deps.get
mix compile
MIX_ENV=test mix compile
