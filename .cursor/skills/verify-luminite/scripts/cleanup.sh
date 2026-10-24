#!/usr/bin/env bash
set -euo pipefail

RUN_DIR="${LUMINITE_RUN_DIR:-/tmp/luminite-verify/run}"

if [[ ! -f "${RUN_DIR}/pid" ]]; then
  echo "cleanup: nothing to kill (no ${RUN_DIR}/pid)"
  exit 0
fi

pid="$(cat "${RUN_DIR}/pid")"
if kill -0 "${pid}" 2>/dev/null; then
  kill "${pid}"
  for _ in $(seq 1 30); do
    if ! kill -0 "${pid}" 2>/dev/null; then
      break
    fi
    sleep 0.1
  done
  if kill -0 "${pid}" 2>/dev/null; then
    kill -9 "${pid}" || true
  fi
  echo "cleanup: killed ${pid}"
else
  echo "cleanup: pid ${pid} already gone"
fi

rm -f "${RUN_DIR}/pid" "${RUN_DIR}/ready" "${RUN_DIR}/port" "${RUN_DIR}/secret"
echo "cleanup: scratch removed; evidence under /tmp/luminite-verify/evidence is untouched"
