#!/usr/bin/env bash
set -euo pipefail

PORT="${LUMINITE_PORT:-4173}"
RUN_DIR="${LUMINITE_RUN_DIR:-/tmp/luminite-verify/run}"

if [[ ! -f "${RUN_DIR}/pid" ]]; then
  echo "doctor: no pid file in ${RUN_DIR}" >&2
  exit 1
fi

pid="$(cat "${RUN_DIR}/pid")"
if ! kill -0 "${pid}" 2>/dev/null; then
  echo "doctor: pid ${pid} is not running" >&2
  exit 1
fi

body="$(mktemp)"
trap 'rm -f "${body}"' EXIT

code="$(curl -sS -o "${body}" -w '%{http_code}' "http://127.0.0.1:${PORT}/verify/health" || true)"
if [[ "${code}" != "200" ]]; then
  echo "doctor: health HTTP ${code}" >&2
  cat "${body}" >&2 || true
  exit 1
fi

python3 - "${body}" "${pid}" <<'PY'
import json, sys
path, pid = sys.argv[1], sys.argv[2]
data = json.load(open(path))
errors = []
if data.get("ok") is not True:
    errors.append("ok is not true")
if not str(data.get("elixir", "")).startswith("1.17"):
    errors.append(f"elixir {data.get('elixir')!r} is not 1.17.x")
if data.get("channel") != "Luminite.Channel.Fake":
    errors.append(f"channel is {data.get('channel')!r}")
if data.get("cursor_client") != "Luminite.Cursor.Fake":
    errors.append(f"cursor_client is {data.get('cursor_client')!r}")
if data.get("orchestrator") is not True:
    errors.append("orchestrator is down")
if data.get("fake_channel") is not True:
    errors.append("fake channel is down")
if data.get("fake_cursor") is not True:
    errors.append("fake cursor is down")
if errors:
    print("doctor: " + "; ".join(errors), file=sys.stderr)
    sys.exit(1)
print(
    f"doctor ok pid={pid} elixir={data['elixir']} otp={data['otp']} "
    f"channel={data['channel']} cursor={data['cursor_client']} "
    f"secret_configured={data['secret_configured']}"
)
PY
