#!/usr/bin/env bash
# Light concurrency check against a running vLLM endpoint, directly or through
# an OpenAI-compatible LLM gateway (for example agentgateway).
# Run from any machine that can reach the endpoint. Start with N=1 for a
# baseline, then raise N to see how throughput holds up with many agents.
#
# Each request is sent as its own agent: header `x-agent-name: <AGENT_PREFIX>-<i>`
# (and `x-app-name: <APP_NAME>`), so a gateway that labels metrics by agent
# counts N agents. vLLM ignores these headers when called directly.
#
# Environment:
#   URL            chat completions endpoint (default: vLLM on localhost)
#   MODEL          model name (default: Qwen4-35B-A3B)
#   N              concurrent requests / agents (default: 8)
#   PROMPT         user prompt
#   MAX_TOKENS     optional max_tokens per request
#   STREAM         true (default) streams the response, so proxies such as
#                  Cloudflare (100 s idle limit) do not time out long requests
#   AGENT_PREFIX   agent name prefix (default: bench)
#   APP_NAME       app name header (default: bench)
#   TOKEN          bearer token for the gateway, or get one with:
#   TOKEN_URL, CLIENT_ID, CLIENT_SECRET
#                  OAuth2 client_credentials grant (optional SCOPE)
set -euo pipefail

URL="${URL:-http://localhost:8000/v1/chat/completions}"
MODEL="${MODEL:-Qwen4-35B-A3B}"
N="${N:-8}"
PROMPT="${PROMPT:-Say hello and describe the 192 GB Ryzen AI Halo developer platform.}"
MAX_TOKENS="${MAX_TOKENS:-}"
STREAM="${STREAM:-true}"
AGENT_PREFIX="${AGENT_PREFIX:-bench}"
APP_NAME="${APP_NAME:-bench}"

now() {
  local t
  t="$(date +%s.%N)"
  case "$t" in
    *N) perl -MTime::HiRes=time -e 'printf "%.3f\n", time' ;;  # BSD/macOS date has no %N
    *) echo "$t" ;;
  esac
}

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

# Keep the token out of the process list: curl reads headers from a 0600 file.
AUTH="$OUT/auth.hdr"
(umask 077; : > "$AUTH")
if [[ -z "${TOKEN:-}" && -n "${TOKEN_URL:-}" ]]; then
  : "${CLIENT_ID:?CLIENT_ID is required with TOKEN_URL}"
  : "${CLIENT_SECRET:?CLIENT_SECRET is required with TOKEN_URL}"
  (umask 077; printf 'user = "%s:%s"\n' "$CLIENT_ID" "$CLIENT_SECRET" > "$OUT/client.cfg")
  TOKEN="$(curl -sf -K "$OUT/client.cfg" -d grant_type=client_credentials \
    ${SCOPE:+-d "scope=$SCOPE"} "$TOKEN_URL" \
    | grep -o '"access_token":"[^"]*"' | cut -d'"' -f4)" \
    || { echo "token request to $TOKEN_URL failed" >&2; exit 1; }
  rm -f "$OUT/client.cfg"
fi
if [[ -n "${TOKEN:-}" ]]; then
  printf 'Authorization: Bearer %s\n' "$TOKEN" > "$AUTH"
fi

BODY="{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"$PROMPT\"}]${MAX_TOKENS:+,\"max_tokens\":$MAX_TOKENS}"
if [[ "$STREAM" == true ]]; then
  BODY="$BODY,\"stream\":true,\"stream_options\":{\"include_usage\":true}"
fi
BODY="$BODY}"

echo "Running $N concurrent requests against $URL (agents ${AGENT_PREFIX}-1..${AGENT_PREFIX}-$N)"
START_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
T0=$(now)
for i in $(seq 1 "$N"); do
  curl -s "$URL" -H @"$AUTH" -H 'Content-Type: application/json' \
    -H "x-agent-name: ${AGENT_PREFIX}-$i" -H "x-app-name: $APP_NAME" \
    -w '%{http_code}' -o "$OUT/$i.json" -d "$BODY" \
    > "$OUT/$i.code" &
done
wait
T1=$(now)
END_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
ELAPSED=$(echo "$T1 - $T0" | bc)

TOTAL=0
FAILED=0
echo
for i in $(seq 1 "$N"); do
  code="$(cat "$OUT/$i.code")"
  t=$(grep -o '"completion_tokens":[0-9]*' "$OUT/$i.json" | tail -1 | cut -d: -f2 || true)
  if [[ "$code" != 200 || -z "$t" ]]; then
    FAILED=$((FAILED + 1))
    echo "  ${AGENT_PREFIX}-$i: HTTP $code $(head -c 200 "$OUT/$i.json")"
    continue
  fi
  echo "  ${AGENT_PREFIX}-$i: completion_tokens=$t"
  TOTAL=$((TOTAL + t))
done
echo
echo "$N requests ($FAILED failed), $TOTAL completion tokens in ${ELAPSED}s"
echo "Aggregate: $(echo "scale=1; $TOTAL / $ELAPSED" | bc) tok/s"
echo "Window: $START_UTC to $END_UTC (UTC)"
