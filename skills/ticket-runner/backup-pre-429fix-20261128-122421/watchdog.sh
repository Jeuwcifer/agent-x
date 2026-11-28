#!/usr/bin/env bash
# ticket-runner watchdog — out-of-band guard for the runner chain.
#
# Runs on a timer (systemd user timer ticket-runner-watchdog.timer, every 2 min).
# If no live runner process exists AND no claim heartbeat is fresh, the chain is
# considered dead: relaunch the resident runner via resume.sh --resident.
# Relaunch only fires when both signals are stale (double-launch safety).
#
# Liveness signals:
#   1. Locks/runner.pid — pid of the last continuation resume.sh launched.
#   2. pgrep for any process running the ticket-runner skill.
#   3. heartbeat= lines in Locks/claims/*.claim (fresh = younger than STALE_MIN).
#
# Usage: watchdog.sh            (scheduled run)
#        watchdog.sh --status   (print liveness facts and exit, never relaunch)
set -uo pipefail

TICKETS="${TR_TICKETS:-/run/media/zwalaf/nvmeL/Tickets}"
RESUME="${TR_RESUME:-/home/zwalaf/.agents/skills/ticket-runner/resume.sh}"
PIDFILE="$TICKETS/Locks/runner.pid"
STALE_MIN=10

STATUS_ONLY=0
[ "${1:-}" = "--status" ] && STATUS_ONLY=1

# Never overlap watchdog runs.
exec 9>"$TICKETS/Locks/watchdog.lock"
flock -n 9 || exit 0

# Signal 1: last launched runner pid.
alive=0
if [ -f "$PIDFILE" ]; then
  pid=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    alive=1
  fi
fi
# Signal 2: any process driving the ticket-runner skill (never our own shell).
if [ "$alive" -eq 0 ] && pgrep -f "ticket-runner/SKILL.md" | grep -vw "$$" | grep -vw "$PPID" >/dev/null 2>&1; then
  alive=1
fi

# Signal 3: claim heartbeats.
fresh=0
newest=0
now=$(date +%s)
for f in "$TICKETS/Locks/claims/"*.claim; do
  [ -f "$f" ] || continue
  hb=$(sed -n 's/^heartbeat=//p' "$f" | tail -n 1)
  [ -n "$hb" ] || continue
  hb_s=$(date -d "$hb" +%s 2>/dev/null) || continue
  [ "$hb_s" -gt "$newest" ] && newest=$hb_s
  [ $((now - hb_s)) -lt $((STALE_MIN * 60)) ] && fresh=1
done

echo "ticket-runner-watchdog $(date -Is): alive=$alive fresh_heartbeat=$fresh"

if [ "$STATUS_ONLY" -eq 1 ]; then
  exit 0
fi

if [ "$alive" -eq 1 ]; then
  echo "ticket-runner-watchdog: runner alive; nothing to do."
  exit 0
fi
if [ "$fresh" -eq 1 ]; then
  echo "ticket-runner-watchdog: no live pid but heartbeat fresh (<${STALE_MIN}m); waiting one cycle."
  exit 0
fi

echo "ticket-runner-watchdog: chain dead (no live pid, stale heartbeat); relaunching resident runner."

# Rate-limit cooldown: a launch that died of 429 needs time, not another kick.
last_log=$(ls -t "$TICKETS"/Logs/resume-*.log 2>/dev/null | head -1)
if [ -n "$last_log" ] && [ "$(stat -c %s "$last_log" 2>/dev/null)" -lt 500 ] \
   && grep -q '429' "$last_log" 2>/dev/null; then
  age=$(( now - $(stat -c %Y "$last_log") ))
  if [ "$age" -lt 600 ]; then
    echo "ticket-runner-watchdog: newest launch died of a rate limit ${age}s ago; cooling down (no relaunch)."
    exit 0
  fi
fi

bash "$RESUME" --resident
