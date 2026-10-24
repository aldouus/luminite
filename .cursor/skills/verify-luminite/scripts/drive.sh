#!/usr/bin/env bash
set -euo pipefail

PORT="${LUMINITE_PORT:-4173}"
SECRET="${IMESSAGE_WEBHOOK_SECRET:-verify-webhook-secret}"
BASE="http://127.0.0.1:${PORT}"

usage() {
  cat <<'EOF'
Usage: drive.sh <command> [flags]

Commands:
  webhook         POST /webhooks/imessage (real user path)
  unauthorized    POST webhook with no secret header
  wrong-secret    POST webhook with a bad secret
  invalid-json    POST webhook with a truncated body
  invalid-payload POST webhook missing chat_id
  script          POST /verify/script (Fake cursor poll outcomes)
  wait-idle       POST /verify/wait-idle
  outbound        GET  /verify/outbound
  session         GET  /verify/session/<chat>
  last-inbound    GET  /verify/last-inbound
  reset           POST /verify/reset

Webhook flags: --id --chat --from --text --timestamp --attachment-url --attachment-type --secret --evidence
Script flags:  --status --result (repeat --status for a poll sequence) --evidence
Wait flags:    --chat --timeout-ms --evidence
Read flags:    --chat --evidence
EOF
}

cmd="${1:-}"
if [[ -z "${cmd}" || "${cmd}" == "-h" || "${cmd}" == "--help" ]]; then
  usage
  exit 0
fi
shift

id="msg_01"
chat="chat_01"
from="+15551234567"
text="fix the flaky test"
timestamp="2026-10-06T12:00:00Z"
attachment_url=""
attachment_type="image/png"
secret="${SECRET}"
evidence=""
timeout_ms="2000"
statuses=()
results=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --id) id="$2"; shift 2 ;;
    --chat) chat="$2"; shift 2 ;;
    --from) from="$2"; shift 2 ;;
    --text) text="$2"; shift 2 ;;
    --timestamp) timestamp="$2"; shift 2 ;;
    --attachment-url) attachment_url="$2"; shift 2 ;;
    --attachment-type) attachment_type="$2"; shift 2 ;;
    --secret) secret="$2"; shift 2 ;;
    --evidence) evidence="$2"; shift 2 ;;
    --timeout-ms) timeout_ms="$2"; shift 2 ;;
    --status) statuses+=("$2"); shift 2 ;;
    --result) results+=("$2"); shift 2 ;;
    *) echo "unknown flag: $1" >&2; usage >&2; exit 2 ;;
  esac
done

record() {
  local method="$1" url="$2" req_body="$3" extra_headers="$4"
  local body_file meta_file
  body_file="$(mktemp)"
  meta_file="$(mktemp)"
  local header_args=(-H "content-type: application/json")
  if [[ -n "${extra_headers}" ]]; then
    header_args+=(-H "${extra_headers}")
  fi
  local code
  if [[ "${method}" == "GET" ]]; then
    code="$(curl -sS -D "${meta_file}" -o "${body_file}" -w '%{http_code}' "${url}")"
  else
    code="$(curl -sS -D "${meta_file}" -o "${body_file}" -w '%{http_code}' \
      -X "${method}" "${header_args[@]}" --data "${req_body}" "${url}")"
  fi
  if [[ -n "${evidence}" ]]; then
    mkdir -p "${evidence}"
    printf '%s\n' "${method} ${url}" > "${evidence}/request.meta.txt"
    printf '%s\n' "${req_body}" > "${evidence}/request.body"
    if [[ -n "${extra_headers}" ]]; then
      printf '%s\n' "${extra_headers}" > "${evidence}/request.headers"
    fi
    cp "${meta_file}" "${evidence}/response.headers"
    cp "${body_file}" "${evidence}/response.body"
    printf 'http_status=%s\n' "${code}" > "${evidence}/meta.txt"
  fi
  echo "HTTP ${code}"
  cat "${body_file}"
  echo
  rm -f "${body_file}" "${meta_file}"
}

sample_payload() {
  python3 - "${id}" "${chat}" "${from}" "${text}" "${timestamp}" "${attachment_url}" "${attachment_type}" <<'PY'
import json, sys
id, chat, frm, text, ts, url, ctype = sys.argv[1:8]
payload = {
    "id": id,
    "chat_id": chat,
    "from": frm,
    "text": text,
    "timestamp": ts,
    "attachments": [],
}
if url:
    payload["attachments"] = [{"url": url, "content_type": ctype}]
print(json.dumps(payload))
PY
}

case "${cmd}" in
  webhook)
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" "x-imessage-webhook-secret: ${secret}"
    ;;
  unauthorized)
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" ""
    ;;
  wrong-secret)
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" "x-imessage-webhook-secret: not-the-secret"
    ;;
  invalid-json)
    record POST "${BASE}/webhooks/imessage" '{' "x-imessage-webhook-secret: ${secret}"
    ;;
  invalid-payload)
    record POST "${BASE}/webhooks/imessage" '{"id":"msg_x","text":"missing chat"}' "x-imessage-webhook-secret: ${secret}"
    ;;
  script)
    if [[ ${#statuses[@]} -eq 0 ]]; then
      statuses=(finished)
    fi
    status_csv="$(IFS=,; echo "${statuses[*]}")"
    result_csv="$(IFS=,; echo "${results[*]-}")"
    payload="$(python3 -c 'import json,sys
statuses=[s for s in sys.argv[1].split(",") if s]
results=[r for r in sys.argv[2].split(",") if r]
items=[]
for i,status in enumerate(statuses):
    item={"status": status}
    if i < len(results):
        item["result"]=results[i]
    items.append(item)
print(json.dumps({"statuses": items}))' "${status_csv}" "${result_csv}")"
    record POST "${BASE}/verify/script" "${payload}" ""
    ;;
  wait-idle)
    record POST "${BASE}/verify/wait-idle" "$(python3 -c 'import json,sys; print(json.dumps({"thread_id":sys.argv[1],"timeout_ms":int(sys.argv[2])}))' "${chat}" "${timeout_ms}")" ""
    ;;
  outbound)
    record GET "${BASE}/verify/outbound" "" ""
    ;;
  session)
    record GET "${BASE}/verify/session/${chat}" "" ""
    ;;
  last-inbound)
    record GET "${BASE}/verify/last-inbound" "" ""
    ;;
  reset)
    record POST "${BASE}/verify/reset" "{}" ""
    ;;
  *)
    echo "unknown command: ${cmd}" >&2
    usage >&2
    exit 2
    ;;
esac
