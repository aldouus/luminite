#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
cd "$ROOT"

PORT="${LUMINITE_PORT:-4173}"
RUN_DIR="${LUMINITE_RUN_DIR:-/tmp/luminite-verify/run}"
if [[ "${LUMINITE_EMPTY_SECRET:-}" == "1" ]]; then
  SECRET=""
else
  SECRET="${IMESSAGE_WEBHOOK_SECRET:-verify-webhook-secret}"
fi

mkdir -p "${RUN_DIR}"

if [[ -f "${RUN_DIR}/pid" ]]; then
  old_pid="$(cat "${RUN_DIR}/pid")"
  if kill -0 "${old_pid}" 2>/dev/null; then
    echo "refusing to double-launch: pid ${old_pid} already recorded in ${RUN_DIR}" >&2
    exit 1
  fi
fi

if python3 -c "import socket,sys
s=socket.socket(); s.settimeout(0.2)
bound = s.connect_ex(('127.0.0.1', int(sys.argv[1]))) == 0
s.close()
raise SystemExit(0 if bound else 1)" "${PORT}"; then
  echo "refusing to launch: port ${PORT} is already bound" >&2
  exit 1
fi

: > "${RUN_DIR}/server.log"
rm -f "${RUN_DIR}/ready"

export MIX_ENV="${MIX_ENV:-test}"
export IMESSAGE_WEBHOOK_SECRET="${SECRET}"
export LUMINITE_PORT="${PORT}"
export LUMINITE_READY_FILE="${RUN_DIR}/ready"
export LUMINITE_CURSOR_CLIENT="${LUMINITE_CURSOR_CLIENT:-fake}"
export LUMINITE_CHANNEL="${LUMINITE_CHANNEL:-fake}"

setsid nohup mix run --no-halt .cursor/skills/verify-luminite/scripts/server.exs \
  >>"${RUN_DIR}/server.log" 2>&1 < /dev/null &
echo $! > "${RUN_DIR}/pid"
echo "${PORT}" > "${RUN_DIR}/port"
printf '%s' "${SECRET}" > "${RUN_DIR}/secret"

for _ in $(seq 1 80); do
  if [[ -f "${RUN_DIR}/ready" ]] && curl -sf "http://127.0.0.1:${PORT}/verify/health" >/dev/null; then
    echo "luminite verify ready on 127.0.0.1:${PORT}"
    exit 0
  fi
  if ! kill -0 "$(cat "${RUN_DIR}/pid")" 2>/dev/null; then
    echo "luminite verify exited during launch; log:" >&2
    cat "${RUN_DIR}/server.log" >&2 || true
    exit 1
  fi
  sleep 0.1
done

echo "luminite verify did not become ready; log:" >&2
cat "${RUN_DIR}/server.log" >&2 || true
exit 1
