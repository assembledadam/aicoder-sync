#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"
MARKER="# aicoder-sync"
SYNC_SCRIPT="$REPO_ROOT/aicoder-sync.sh"
LOG_FILE="$REPO_ROOT/logs/aicoder-sync.log"

# --remove: strip cron entry
if [[ "${1:-}" == "--remove" ]]; then
  crontab -l 2>/dev/null | grep -v "$MARKER" | crontab -
  echo "Removed aicoder-sync cron entry"
  exit 0
fi

# Read cron hour from .env (default 12)
CRON_HOUR=12
if [[ -f "$REPO_ROOT/.env" ]]; then
  CRON_HOUR=$(grep -E '^AICODER_CRON_HOUR=' "$REPO_ROOT/.env" | cut -d= -f2 || echo 12)
  CRON_HOUR="${CRON_HOUR:-12}"
fi

mkdir -p "$REPO_ROOT/logs"

# Idempotent: remove existing entry before adding
EXISTING=$(crontab -l 2>/dev/null || true)
NEW_CRON=$(echo "$EXISTING" | grep -v "$MARKER" || true)
CRON_LINE="0 $CRON_HOUR * * * PATH=/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin $SYNC_SCRIPT >> $LOG_FILE 2>&1 $MARKER"

echo "$NEW_CRON
$CRON_LINE" | crontab -

echo "Installed aicoder-sync cron (daily at ${CRON_HOUR}:00)"
echo "Logs: $LOG_FILE"
