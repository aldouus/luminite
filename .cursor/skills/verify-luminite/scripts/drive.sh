#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
PORT="${LUMINITE_PORT:-4173}"
SECRET="${IMESSAGE_WEBHOOK_SECRET:-verify-webhook-secret}"
BASE="http://127.0.0.1:${PORT}"

usage() {
  cat <<'EOF'
Usage: drive.sh <command> [flags]

Webhook (user path):
  webhook           POST /webhooks/imessage (README JSON)
  linq-envelope     POST Linq message.received envelope
  linq-non-message  POST a non-message Linq event
  from-me           POST README JSON with is_from_me true
  unauthorized      POST webhook with no secret header
  wrong-secret      POST webhook with a bad secret
  signed-replay     POST the same README JSON twice with dummy signature headers
  invalid-json      POST truncated JSON
  invalid-payload   POST JSON missing chat_id

Inspect / Fake control:
  script            POST /verify/script
  wait-idle         POST /verify/wait-idle
  outbound          GET  /verify/outbound
  session           GET  /verify/session/<chat>
  last-inbound      GET  /verify/last-inbound
  config            GET  /verify/config (running instance)
  cursor-status     POST /verify/cursor-status (real HTTP mapper + Req stub)
  cursor-start      POST /verify/cursor-start (real HTTP start_agent + Req stub)
  stub-http         POST /verify/stub-http (next HTTP response, for T-36)
  inject-poll       POST /verify/inject-poll (stale run id, for T-31)
  followup-busy     POST /verify/followup-busy (next Fake follow-up is 409)
  channel-send      POST /verify/channel-send (real Webhook.send_message + Req stub)
  linq-last         GET  /verify/linq-last (last stubbed HTTP request)
  reset             POST /verify/reset

Offline / product:
  product-listen    boot Application with no HTTP adapter; curl must fail
  runtime-config    print MIX_ENV=dev runtime env (no secret values)
  format-check      mix format --check-formatted
  hex-audit         mix hex.audit

Flags: --id --chat --from --text --timestamp --attachment-url --attachment-type
       --secret --evidence --timeout-ms --status --result --http-status --pr-url
       --run-id --agent-id --fail-status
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
http_status="WAITING_FOR_BACKGROUND_WORK"
pr_url="https://github.com/example/luminite-target/pull/9"
run_id="run-fake-1"
agent_id="bc-fake-1"
fail_status="401"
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
    --http-status) http_status="$2"; shift 2 ;;
    --pr-url) pr_url="$2"; shift 2 ;;
    --run-id) run_id="$2"; shift 2 ;;
    --agent-id) agent_id="$2"; shift 2 ;;
    --fail-status) fail_status="$2"; shift 2 ;;
    *) echo "unknown flag: $1" >&2; usage >&2; exit 2 ;;
  esac
done

record() {
  local method="$1" url="$2" req_body="$3" extra_headers="$4"
  local body_file meta_file
  body_file="$(mktemp)"
  meta_file="$(mktemp)"
  local curl_args=(-sS -D "${meta_file}" -o "${body_file}" -w '%{http_code}')
  local header_args=(-H "content-type: application/json")
  if [[ -n "${extra_headers}" ]]; then
    while IFS= read -r line; do
      [[ -n "${line}" ]] && header_args+=(-H "${line}")
    done <<< "${extra_headers}"
  fi
  local code
  if [[ "${method}" == "GET" ]]; then
    code="$(curl "${curl_args[@]}" "${url}" || echo 000)"
  else
    code="$(curl "${curl_args[@]}" -X "${method}" "${header_args[@]}" --data "${req_body}" "${url}" || echo 000)"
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

linq_envelope() {
  python3 - "${id}" "${chat}" "${from}" "${text}" <<'PY'
import json, sys
print(json.dumps({
    "type": "message.received",
    "data": {
        "id": sys.argv[1],
        "chat": {"id": sys.argv[2]},
        "from": sys.argv[3],
        "parts": [{"type": "text", "value": sys.argv[4]}],
    },
}))
PY
}

sig_headers() {
  printf '%s\n' \
    "x-imessage-webhook-secret: ${secret}" \
    "x-webhook-signature: sha256=deadbeef" \
    "x-webhook-timestamp: ${timestamp}"
}

case "${cmd}" in
  webhook)
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" "x-imessage-webhook-secret: ${secret}"
    ;;
  linq-envelope)
    record POST "${BASE}/webhooks/imessage" "$(linq_envelope)" "$(sig_headers)"
    ;;
  linq-non-message)
    record POST "${BASE}/webhooks/imessage" '{"type":"message.delivered","data":{}}' "$(sig_headers)"
    ;;
  from-me)
    record POST "${BASE}/webhooks/imessage" "$(python3 -c 'import json,sys; print(json.dumps({"id":sys.argv[1],"chat_id":sys.argv[2],"text":sys.argv[3],"from":sys.argv[4],"is_from_me":True}))' "${id}" "${chat}" "${text}" "${from}")" "x-imessage-webhook-secret: ${secret}"
    ;;
  unauthorized)
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" ""
    ;;
  wrong-secret)
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" "x-imessage-webhook-secret: not-the-secret"
    ;;
  signed-replay)
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" "$(sig_headers)"
    record POST "${BASE}/webhooks/imessage" "$(sample_payload)" "$(sig_headers)"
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
  config)
    record GET "${BASE}/verify/config" "" ""
    ;;
  cursor-status)
    record POST "${BASE}/verify/cursor-status" "$(python3 -c 'import json,sys; print(json.dumps({"status":sys.argv[1],"prUrl":sys.argv[2],"result":"result:run-1"}))' "${http_status}" "${pr_url}")" ""
    ;;
  cursor-start)
    record POST "${BASE}/verify/cursor-start" "$(python3 -c 'import json,sys; print(json.dumps({"prompt":sys.argv[1]}))' "${text}")" ""
    ;;
  stub-http)
    record POST "${BASE}/verify/stub-http" "$(python3 -c 'import json,sys; print(json.dumps({"status":int(sys.argv[1]),"body":{"error":"sk-test-secret"}}))' "${fail_status}")" ""
    ;;
  inject-poll)
    record POST "${BASE}/verify/inject-poll" "$(python3 -c 'import json,sys; print(json.dumps({"thread_id":sys.argv[1],"run_id":sys.argv[2],"agent_id":sys.argv[3]}))' "${chat}" "${run_id}" "${agent_id}")" ""
    ;;
  followup-busy)
    record POST "${BASE}/verify/followup-busy" "{}" ""
    ;;
  channel-send)
    record POST "${BASE}/verify/channel-send" "$(python3 -c 'import json,sys; print(json.dumps({"thread_id":sys.argv[1],"text":sys.argv[2]}))' "${chat}" "${text}")" ""
    ;;
  linq-last)
    record GET "${BASE}/verify/linq-last" "" ""
    ;;
  reset)
    record POST "${BASE}/verify/reset" "{}" ""
    ;;
  product-listen)
    cd "${ROOT}"
    if python3 -c "import socket,sys
s=socket.socket(); s.settimeout(0.2)
bound = s.connect_ex(('127.0.0.1', int(sys.argv[1]))) == 0
s.close()
raise SystemExit(0 if bound else 1)" "${PORT}"; then
      echo "product-listen: port ${PORT} is bound; stop the verify launch first" >&2
      exit 1
    fi
    mkdir -p "${evidence:-/tmp/luminite-verify/evidence/product-listen}"
    ev="${evidence:-/tmp/luminite-verify/evidence/product-listen}"
    MIX_ENV="${MIX_ENV:-dev}" mix run --no-halt >"${ev}/product.log" 2>&1 &
    prod_pid=$!
    sleep 0.4
    set +e
    curl -sS -m 1 -o "${ev}/response.body" -w 'http_status=%{http_code}\n' \
      -X POST "http://127.0.0.1:${PORT}/webhooks/imessage" \
      -H 'content-type: application/json' \
      --data '{"id":"msg_01","chat_id":"chat_01","text":"hi"}' \
      >"${ev}/meta.txt" 2>"${ev}/curl.err"
    curl_exit=$?
    set -e
    kill "${prod_pid}" 2>/dev/null || true
    wait "${prod_pid}" 2>/dev/null || true
    echo "product-listen curl_exit=${curl_exit} (nonzero means the product did not listen)"
    cat "${ev}/curl.err" || true
    cat "${ev}/meta.txt" || true
    ;;
  runtime-config)
    cd "${ROOT}"
    MIX_ENV="${MIX_ENV:-dev}" mix run --no-start -e '
      keys = [:cursor_api_key, :imessage_webhook_secret, :cursor_repo_url, :cursor_repo_ref, :cursor_api_base, :channel, :cursor_client, :linq_api_key, :linq_api_base]
      Enum.each(keys, fn key ->
        value = Application.get_env(:luminite, key)
        shown =
          cond do
            key in [:cursor_api_key, :imessage_webhook_secret, :linq_api_key] ->
              if is_binary(value) and value != "", do: "set", else: inspect(value)
            true ->
              inspect(value)
          end
        IO.puts("#{key}=#{shown}")
      end)
    '
    ;;
  format-check)
    cd "${ROOT}"
    set +e
    mix format --check-formatted
    echo "format_exit=$?"
    set -e
    ;;
  hex-audit)
    cd "${ROOT}"
    set +e
    mix hex.audit
    echo "hex_audit_exit=$?"
    set -e
    ;;
  *)
    echo "unknown command: ${cmd}" >&2
    usage >&2
    exit 2
    ;;
esac
