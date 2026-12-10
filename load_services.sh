#!/usr/bin/env bash
set -euo pipefail

HOST="${HOST:-localhost}"
ENDPOINT="${ENDPOINT:-/}"
ITERATIONS="${ITERATIONS:-1000}"
SLEEP_SECONDS="${SLEEP_SECONDS:-0}"

declare -A SERVICES=(
  ["dotnet"]="8080"
  ["go"]="8081"
  ["nodejs"]="8082"
  ["python"]="8083"
)

echo "Sending $ITERATIONS round(s) to $ENDPOINT on $HOST (sleep: ${SLEEP_SECONDS}s)..."

for ((i = 1; i <= ITERATIONS; i++)); do
  echo "--- Round $i/$ITERATIONS ---"
  for name in dotnet go nodejs python; do
    port="${SERVICES[$name]}"
    url="http://${HOST}:${port}${ENDPOINT}"
    code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$url" || echo "ERR")
    printf "  %-8s (%s) -> HTTP %s\n" "$name" "$url" "$code"
  done

  if (( i < ITERATIONS )); then
    sleep "$SLEEP_SECONDS"
  fi
done
