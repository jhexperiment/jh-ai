#!/bin/sh
# Collect a usage and model-routing report from a Hermes agent, to share for analysis.
# Read-only. Secrets are filtered out. The report is written to a folder on the Mac.
# Usage: pnpm hermes:usage:report [agent] [--days N] [--out folder]
set -eu
umask 077

die() {
  echo "$1" >&2
  exit 1
}

AGENT=hermes
DAYS=7
OUT="$HOME/hermes-usage-report"
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; continue ;;
    --days | --out)
      [ $# -ge 2 ] && [ -n "$2" ] || die "$1 needs a value."
      case "$1" in
        --days) DAYS=$2 ;;
        --out) OUT=$2 ;;
      esac
      shift 2
      ;;
    -*) die "Unknown option: $1" ;;
    *) AGENT=$1; shift ;;
  esac
done

case "$DAYS" in
  '' | *[!0-9]*) die "--days needs a whole number." ;;
esac

if [ "$AGENT" = hermes ]; then
  CONTAINER=hermes
else
  CONTAINER="hermes-$AGENT"
fi

docker ps --format '{{.Names}}' | grep -qx "$CONTAINER" ||
  die "Container $CONTAINER is not running. Start it first."

STAMP=$(date +%Y-%m-%d-%H%M%S)
DIR="$OUT/$AGENT-$STAMP"
mkdir -p "$DIR"
REPORT="$DIR/report.txt"

dexec() {
  docker exec -u hermes "$CONTAINER" "$@"
}

# run <title> <command...>: a failed command is noted in the report and the script continues.
run() {
  title=$1
  shift
  {
    echo "===== $title"
    echo "\$ $*"
    "$@" 2>&1 || echo "(command failed, exit $?)"
    echo
  } >> "$REPORT"
}

{
  echo "Hermes usage report"
  echo "Agent: $AGENT (container $CONTAINER)"
  echo "Created: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
  echo "Insights window: $DAYS days"
  echo
} > "$REPORT"

run "Hermes version" dexec hermes --version
run "Hermes CLI help (lists the commands this version supports)" dexec hermes --help

{
  echo "===== config.yaml (lines with key, token, secret, password or hash removed)"
  dexec cat /opt/data/config.yaml 2>&1 |
    grep -v -E '^[[:space:]]*#' |
    grep -v -i -E 'key|token|secret|password|hash' || echo "(config not readable)"
  echo
} >> "$REPORT"

run "Usage insights, last $DAYS days" dexec hermes insights --days "$DAYS"
run "Cron jobs" dexec hermes cron list
run "Kanban cards" dexec hermes kanban list

{
  echo "===== Log lines about models, fallbacks, billing, credits, quota, rate limits, usage, delegation, cron or kanban (last 2000 lines per log, secret-like lines removed)"
  dexec sh -c 'tail -n 2000 /opt/data/logs/*.log 2>/dev/null' |
    grep -i -E 'model|fallback|billing|credit|quota|rate.?limit|opus|usage|delegat|cron|kanban' |
    grep -v -i -E 'api[_-]?key|secret|password|bearer|sk-' || echo "(no matching log lines)"
  echo
} >> "$REPORT"

# Slack inlines text files up to about 100 KB, so split anything larger into parts under 90,000 bytes.
MAX=90000
SIZE=$(wc -c < "$REPORT" | tr -d ' ')
if [ "$SIZE" -le "$MAX" ]; then
  FILES="$REPORT"
else
  LC_ALL=C awk -v max="$MAX" -v base="$DIR/report-part" '
    BEGIN { part = 1; size = 0; f = sprintf("%s%02d.txt", base, part) }
    {
      len = length($0) + 1
      if (size > 0 && size + len > max) {
        close(f); part++; size = 0; f = sprintf("%s%02d.txt", base, part)
      }
      print > f
      size += len
    }
  ' "$REPORT"
  rm -f "$REPORT"
  FILES=$(ls "$DIR"/report-part*.txt)
fi

echo "Report written to:"
for f in $FILES; do
  echo "  $f"
done
echo "Review it before sharing. It includes model names, cron job names, and Kanban card titles."
