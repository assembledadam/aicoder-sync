#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"

# Load AICODER_ vars from .env
if [[ -f "$REPO_ROOT/.env" ]]; then
  while IFS='=' read -r key value; do
    export "$key=$value"
  done < <(grep -E '^AICODER_' "$REPO_ROOT/.env")
fi

if [[ -z "${AICODER_API_KEY:-}" ]]; then
  echo "ERROR: AICODER_API_KEY not set in .env" >&2
  exit 1
fi

INGESTION_URL="${AICODER_INGESTION_URL:-https://europe-west2-aicoder-guru.cloudfunctions.net/ingestUsageFileViaApi}"
SINCE="${AICODER_CCUSAGE_SINCE:-20260101}"
SOURCE_LABEL="${AICODER_SOURCE_LABEL:-ccusage-cron}"
TODAY=$(date +%Y-%m-%d)

TMPFILE=$(mktemp)
trap 'rm -f "$TMPFILE"' EXIT

echo "Running ccusage since $SINCE..."
npx ccusage@latest daily --json --breakdown --since "$SINCE" > "$TMPFILE"

if [[ ! -s "$TMPFILE" ]]; then
  echo "ERROR: ccusage produced empty output" >&2
  exit 1
fi

echo "Uploading to aicoder.guru..."
MAX_ATTEMPTS=3
BACKOFF=5

for attempt in $(seq 1 $MAX_ATTEMPTS); do
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$INGESTION_URL" \
    -H "Authorization: Bearer $AICODER_API_KEY" \
    -F "file=@$TMPFILE" \
    -F "sourceLabel=$SOURCE_LABEL" \
    -F "idempotencyKey=ccusage-daily-$TODAY")

  if [[ "$HTTP_CODE" == "200" || "$HTTP_CODE" == "201" ]]; then
    echo "Upload succeeded (HTTP $HTTP_CODE)"
    exit 0
  elif [[ "$HTTP_CODE" == "409" ]]; then
    echo "Already uploaded today (HTTP 409), treating as success"
    exit 0
  elif [[ "$HTTP_CODE" == "429" || "$HTTP_CODE" -ge 500 ]]; then
    if [[ $attempt -lt $MAX_ATTEMPTS ]]; then
      echo "HTTP $HTTP_CODE — retrying in ${BACKOFF}s (attempt $attempt/$MAX_ATTEMPTS)"
      sleep $BACKOFF
      BACKOFF=$((BACKOFF * 2))
    else
      echo "ERROR: Failed after $MAX_ATTEMPTS attempts (HTTP $HTTP_CODE)" >&2
      exit 1
    fi
  else
    echo "ERROR: Upload failed (HTTP $HTTP_CODE)" >&2
    exit 1
  fi
done
