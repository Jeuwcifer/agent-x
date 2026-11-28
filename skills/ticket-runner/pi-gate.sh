#!/usr/bin/env bash
# pi-gate.sh — shared, rate-limit-aware launch gate for detached `pi` agents.
#
# Every detached launcher (resume.sh, peruse-poller-launch.sh) spawns its `pi`
# through this gate instead of calling `setsid nohup pi ...` directly. The gate
# makes a rate-limit (HTTP 429) a survivable, self-limiting event instead of a
# mass-shutdown trigger:
#
#   1. Cooldown   — after any 429 anywhere, ALL launches pause for an
#                   exponentially-growing window (so we stop hammering a
#                   saturated gateway and let the limit drain). A 429 marker is
#                   shared across every launcher via Locks/last-429.
#   2. Cap        — bound the fleet: a global live-worker count across every
#                   source (gate registry, ticket-creator agent records,
#                   pgrep-visible pi processes) with a per-skill/launcher cap,
#                   so no launcher combination can sum past the cap.
#   3. Stagger    — every spawn start is TR_SPAWN_STAGGER seconds after the
#                   previous one, system-wide (Locks/last-launch), so launches
#                   never burst into 429s.
#   4. Detection  — a short-lived watcher reads the child's log; on a 429 it
#                   sets the shared marker + bumps the backoff, on a clean start
#                   it resets the backoff. It also cleans up the runner's pid
#                   record when the child exits.
#
# Exit codes: 0 = spawned, 3 = deferred (cooldown), 4 = deferred (cap).
#
# Usage: pi-gate.sh --log <logfile> -- <pi command and args...>
set -uo pipefail

TICKETS="${TR_TICKETS:-/run/media/zwalaf/nvmeL/Tickets}"
LOCKDIR="$TICKETS/Locks"
RUNDIR="$LOCKDIR/runners"
LAST429="$LOCKDIR/last-429"
BACKOFF="$LOCKDIR/429-backoff.count"
mkdir -p "$RUNDIR"

GLOBAL_CAP="${TR_GLOBAL_MAX_WORKERS:-12}"         # max live queue workers across ALL sources
PER_SOURCE_CAP="${TR_PER_SOURCE_MAX_WORKERS:-6}" # max live workers per skill/launcher source
STAGGER="${TR_SPAWN_STAGGER:-5}"                 # min seconds between spawn starts, system-wide
BASE_COOLDOWN="${TR_PI_COOLDOWN:-60}"    # seconds; doubles per consecutive 429
MAX_COOLDOWN="${TR_PI_COOLDOWN_MAX:-600}"

LOG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --log) LOG="${2:-}"; shift 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
[ -n "$LOG" ] || { echo "pi-gate: --log <file> is required" >&2; exit 2; }
[ $# -gt 0 ] || { echo "pi-gate: a command is required after --" >&2; exit 2; }

# Serialize launches so the cooldown/cap decisions below cannot race.
exec 9>"$LOCKDIR/pi-launch.lock"
flock 9

now=$(date +%s)

# --- Count all live queue workers across every source (dedupe by pid). -----
# Sources: gate spawns (Locks/runners/), ticket-creator records
# (Tickets/Agents/*.agent with status=running and live pids), and
# pgrep-visible pi processes. Registry entries carry skill=<name>; a pid
# already counted by an earlier source is never counted twice.
declare -A src=()
for f in "$RUNDIR"/*; do
  [ -e "$f" ] || continue
  rpid="${f##*/}"
  case "$rpid" in ''|*[!0-9]*) rm -f "$f"; continue ;; esac
  kill -0 "$rpid" 2>/dev/null || { rm -f "$f"; continue; }
  s=$(sed -n 's/^skill=//p' "$f" 2>/dev/null | head -n 1)
  [ -n "$s" ] || s=other
  src[$rpid]="$s"
done
for f in "$TICKETS/Agents"/*.agent; do
  [ -e "$f" ] || continue
  apid=$(sed -n 's/^pid=//p' "$f" 2>/dev/null | head -n 1)
  astatus=$(sed -n 's/^status=//p' "$f" 2>/dev/null | head -n 1)
  case "$apid" in ''|*[!0-9]*) continue ;; esac
  [ "$astatus" = running ] || continue
  kill -0 "$apid" 2>/dev/null || continue
  [ -n "${src[$apid]:-}" ] || src[$apid]=ticket-creator
done
for gpid in $(pgrep -x pi 2>/dev/null || true); do
  [ -n "${src[$gpid]:-}" ] || src[$gpid]=external
done
live=${#src[@]}

# Bucket of the spawn about to happen: the skill named on its command line
# (per-skill cap), other when the command names no skill.
bucket=other
prev=""
for a in "$@"; do
  if [ "$prev" = --skill ]; then
    bucket=$(basename "$(dirname "$a")")
    break
  fi
  prev="$a"
done
declare -A cnt=()
for s in "${src[@]}"; do cnt[$s]=$(( ${cnt[$s]:-0} + 1 )); done

# --- Cooldown gate: honor a recent rate limit from ANY launcher. -----------
step=0
[ -f "$BACKOFF" ] && step=$(cat "$BACKOFF" 2>/dev/null || echo 0)
case "$step" in ''|*[!0-9]*) step=0 ;; esac
[ "$step" -gt 6 ] && step=6
cooldown=$(( BASE_COOLDOWN * (2 ** step) ))
[ "$cooldown" -gt "$MAX_COOLDOWN" ] && cooldown=$MAX_COOLDOWN

if [ -f "$LAST429" ]; then
  last=$(cat "$LAST429" 2>/dev/null)
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  age=$(( now - last ))
  if [ "$age" -lt "$cooldown" ]; then
    echo "pi-gate: rate-limit cooldown active (${age}s < ${cooldown}s, backoff step ${step}); deferring launch. Watchdog will retry."
    exit 3
  fi
fi

# --- Concurrency caps: global fleet, then the spawning source. -------------
if [ "$live" -ge "$GLOBAL_CAP" ]; then
  echo "pi-gate: $live live workers across all sources (global cap $GLOBAL_CAP); deferring launch."
  exit 4
fi
bcount=${cnt[$bucket]:-0}
if [ "$bcount" -ge "$PER_SOURCE_CAP" ]; then
  echo "pi-gate: source '$bucket' has $bcount live workers (per-source cap $PER_SOURCE_CAP); deferring launch."
  exit 4
fi

# --- Stagger: space every spawn start >= STAGGER system-wide. --------------
# The launch lock (fd 9) is already held, so the sleep cannot race another
# launcher; Locks/last-launch is written right after the spawn below.
last_launch=0
[ -f "$LOCKDIR/last-launch" ] && last_launch=$(cat "$LOCKDIR/last-launch" 2>/dev/null)
case "$last_launch" in ''|*[!0-9]*) last_launch=0 ;; esac
waited=$(( STAGGER - ( $(date +%s) - last_launch ) ))
[ "$waited" -gt 0 ] && sleep "$waited"

# --- Spawn. ---------------------------------------------------------------
: >"$LOG"
# 9>&- keeps the launch lock out of the child: flock lives on the open file
# description, so an inherited fd 9 would hold the lock for the child's lifetime.
setsid nohup "$@" >"$LOG" 2>&1 < /dev/null 9>&- &
child=$!
disown "$child" 2>/dev/null || true
echo "$child" > "$LOCKDIR/runner.pid"
printf 'skill=%s\n' "$bucket" > "$RUNDIR/$child"
date +%s > "$LOCKDIR/last-launch"

# --- Watcher: detect a 429 in the child log; tidy the registry on exit. ----
(
  # The watcher must not inherit the gate's launch lock either; it takes the
  # same lock on its own fd (8) only for its short marker-update sections.
  exec 9>&-
  exec 8>"$LOCKDIR/pi-launch.lock"
  for _ in $(seq 1 45); do
    sleep 2
    if grep -qE '"code":"429"|Too many requests|"type":"limitation"|Request was aborted' "$LOG" 2>/dev/null; then
      flock 8
      date +%s > "$LAST429"
      n=$(cat "$BACKOFF" 2>/dev/null || echo 0)
      case "$n" in ''|*[!0-9]*) n=0 ;; esac
      echo $(( n + 1 )) > "$BACKOFF"
      rm -f "$RUNDIR/$child"
      echo "pi-gate: rate limit detected in $LOG; cooldown marker set, backoff step $(( n + 1 ))."
      exit 0
    fi
    kill -0 "$child" 2>/dev/null || break
  done
  # Child survived the watch window without a rate limit: reset the backoff.
  flock 8
  rm -f "$RUNDIR/$child"
  [ -f "$BACKOFF" ] && rm -f "$BACKOFF"
) >/dev/null 2>&1 &

echo "pi-gate: launched detached pi pid=$child log=$LOG"
exit 0
