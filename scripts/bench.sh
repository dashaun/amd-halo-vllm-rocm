#!/usr/bin/env bash
# Light concurrency check against a running vLLM endpoint.
# Run from any machine that can reach the endpoint. Start with N=1 for a
# baseline, then raise N to see how throughput holds up with many agents.
set -euo pipefail

URL="${URL:-http://localhost:8000/v1/chat/completions}"
MODEL="${MODEL:-Qwen4-35B-A3B}"
N="${N:-8}"
PROMPT="${PROMPT:-Say hello and describe the 192 GB Ryzen AI Halo developer platform.}"

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

echo "Running $N concurrent requests against $URL"
T0=$(date +%s.%N)
for i in $(seq 1 "$N"); do
  curl -s "$URL" -H 'Content-Type: application/json' \
    -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"$PROMPT\"}]}" \
    > "$OUT/$i.json" &
done
wait
T1=$(date +%s.%N)
ELAPSED=$(echo "$T1 - $T0" | bc)

TOTAL=0
echo
for i in $(seq 1 "$N"); do
  t=$(grep -o '"completion_tokens":[0-9]*' "$OUT/$i.json" | cut -d: -f2 || true)
  echo "  request $i: completion_tokens=${t:-?}"
  TOTAL=$((TOTAL + ${t:-0}))
done
echo
echo "$N requests, $TOTAL completion tokens in ${ELAPSED}s"
echo "Aggregate: $(echo "scale=1; $TOTAL / $ELAPSED" | bc) tok/s"
