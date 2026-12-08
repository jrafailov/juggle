#!/bin/bash
# Measures Juggle's resource use and switcher speed.
# Usage: ./scripts/bench.sh [seconds]   (default 20; Juggle should be running)
#   1. Idle cost of the running Juggle: CPU, wakeups, energy, memory (compared with similar apps if running)
#   2. Switcher speed: launches a second, benchmark-only Juggle that times gathering the window list
set -euo pipefail
cd "$(dirname "$0")/.."
SECS=${1:-20}
APP="$HOME/Applications/Juggle.app"
[ -d "$APP" ] || APP=build/Juggle.app

sample() { # name pid -> one table row averaged over $SECS
  local name=$1 pid=$2
  local t0 t1
  t0=$(ps -o cputime= -p "$pid" | awk -F'[:.]' '{ n=NF; s=$(n-1)+$(n-2)*60+(n>=4?$(n-3)*3600:0); print s + ("0." $n) }')
  local row
  row=$(top -l 2 -s "$SECS" -pid "$pid" -stats pid,cpu,idlew,power,mem,threads 2>/dev/null | tail -1)
  t1=$(ps -o cputime= -p "$pid" | awk -F'[:.]' '{ n=NF; s=$(n-1)+$(n-2)*60+(n>=4?$(n-3)*3600:0); print s + ("0." $n) }')
  local rss; rss=$(ps -o rss= -p "$pid" | awk '{ printf "%.0f", $1/1024 }')
  echo "$row" | awk -v n="$name" -v secs="$SECS" -v t0="$t0" -v t1="$t1" -v rss="$rss" '{
    gsub(/\+|-/, "", $3)
    printf "%-12s %9.2f%% %11.1f/s %9s %9s MB %8s\n", n, (t1-t0)/secs*100, $3/secs, $4, rss, $6 }'
}

echo "== Idle cost over ${SECS}s (don't touch the keyboard) =="
printf "%-12s %10s %13s %9s %12s %8s\n" "App" "CPU" "Wakeups" "Energy" "Memory" "Threads"
found=0
for name in Juggle Contexts Rectangle AltTab Witch; do
  for pid in $(pgrep -x "$name" || true); do
    found=1
    sample "$name" "$pid" &
  done
done
wait
[ $found = 1 ] || echo "(nothing running; start Juggle first)"

echo
echo "== Switcher speed =="
OUT=$(mktemp -t juggle-bench)
open -n -W "$APP" --args --bench "$OUT"
cat "$OUT"
rm -f "$OUT"
