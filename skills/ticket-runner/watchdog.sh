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
# Runaway guard (agent-features-003): every cycle also measures each live
# Unity/editor run's log growth and kills runaway runs — see runaway_check.
#
# Usage: watchdog.sh            (scheduled run)
#        watchdog.sh --status   (print liveness and runaway facts and exit,
#                                never relaunch, never kill)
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

# --- Runaway guard (agent-features-003) ---
# Runs every watchdog cycle. Measures each live Unity/editor run's log growth
# and kills a run when EITHER the log grew >= 150MB since the previous cycle,
# OR the log matches the spam signature (same message line >= 1000 times per
# 100MB), OR the log exceeds 500MB absolute while its writer is live.
# Kill sequence: SIGTERM, wait 10s, SIGKILL if still alive, then an incident
# file per kill: Locks/incidents/runaway-kill-<timestamp>.md (class
# runaway-kill). Never deletes incident files. Per-pid size snapshots live in
# Locks/unity-log-size/<pid>; snapshots of dead pids are pruned each cycle.
# The watchdog is the LAST-RESORT kill authority and may kill any runaway run.
# No kill without measured evidence from a log file. --status reports facts
# only: it never kills and never writes snapshots.

runaway_check() {
  local SNAPDIR="$TICKETS/Locks/unity-log-size"
  local INCDIR="$TICKETS/Locks/incidents"
  local RATE_CAP=$((150 * 1024 * 1024))   # 150MB growth per cycle
  local ABS_CAP=$((500 * 1024 * 1024))    # 500MB absolute
  local SPAM_WIN=$((100 * 1024 * 1024))   # signature measured per 100MB
  local SPAM_MIN=1000                     # same line >= 1000 times
  local pid cmd log size prev growth window top_count kill_reason verdict

  mkdir -p "$SNAPDIR" "$INCDIR"

  # Prune snapshots for dead pids.
  local f base
  for f in "$SNAPDIR"/*; do
    [ -f "$f" ] || continue
    base=${f##*/}
    case "$base" in
      ''|*[!0-9]*) rm -f "$f" ;;
      *) [ -d "/proc/$base" ] || rm -f "$f" ;;
    esac
  done

  for pid in $(pgrep -f 'Unity.*batchmode|Editor/Unity' 2>/dev/null); do
    [ "$pid" = "$$" ] && continue
    [ -d "/proc/$pid" ] || continue
    cmd=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
    [ -n "$cmd" ] || continue

    # Log file: -logFile arg, else project Logs/Editor.log via -projectPath or cwd.
    log=""
    if [[ $cmd =~ -logFile=([^[:space:]]+) ]]; then
      log="${BASH_REMATCH[1]}"
    elif [[ $cmd =~ -logFile[[:space:]]+([^[:space:]]+) ]]; then
      log="${BASH_REMATCH[1]}"
    elif [[ $cmd =~ -projectPath=([^[:space:]]+) ]]; then
      log="${BASH_REMATCH[1]}/Logs/Editor.log"
    elif [[ $cmd =~ -projectPath[[:space:]]+([^[:space:]]+) ]]; then
      log="${BASH_REMATCH[1]}/Logs/Editor.log"
    else
      local cwd
      cwd=$(readlink "/proc/$pid/cwd" 2>/dev/null)
      [ -n "$cwd" ] && log="$cwd/Logs/Editor.log"
    fi
    [ -f "$log" ] || continue   # no log: no measurable evidence, never kill

    size=$(stat -c %s "$log" 2>/dev/null || echo 0)
    prev=""
    if [ -f "$SNAPDIR/$pid" ]; then
      local prev_size prev_log
      prev_size=$(sed -n 's/^size=//p' "$SNAPDIR/$pid" | tail -n 1)
      prev_log=$(sed -n 's/^log=//p' "$SNAPDIR/$pid" | tail -n 1)
      case "$prev_size" in ''|*[!0-9]*) prev_size="" ;; esac
      [ "$prev_log" = "$log" ] && [ -n "$prev_size" ] && prev=$prev_size
    fi
    growth=0
    if [ -n "$prev" ]; then
      growth=$(( size - prev ))
      [ "$growth" -lt 0 ] && growth=0
    fi

    # Spam signature: most frequent exact line in the last <= 100MB.
    window=$(( size < SPAM_WIN ? size : SPAM_WIN ))
    top_count=0
    if [ "$window" -gt 0 ]; then
      top_count=$(tail -c "$SPAM_WIN" "$log" | LC_ALL=C sort | uniq -c | LC_ALL=C sort -rn | head -n 1 | awk '{print $1}')
      case "$top_count" in ''|*[!0-9]*) top_count=0 ;; esac
    fi

    kill_reason=""
    if [ "$size" -gt "$ABS_CAP" ]; then
      kill_reason="cap"
    elif [ -n "$prev" ] && [ "$growth" -ge "$RATE_CAP" ]; then
      kill_reason="rate"
    elif [ "$top_count" -ge "$SPAM_MIN" ] && [ $(( top_count * SPAM_WIN )) -ge $(( SPAM_MIN * window )) ]; then
      kill_reason="spam"
    fi

    verdict="ok"
    [ -n "$kill_reason" ] && verdict="kill:$kill_reason"
    [ "$STATUS_ONLY" -eq 1 ] && [ -n "$kill_reason" ] && verdict="would-kill:$kill_reason"
    echo "runaway-check: pid=$pid log=$log size=$size prev=${prev:-none} growth=$growth spam_count=$top_count verdict=$verdict"

    if [ "$STATUS_ONLY" -eq 1 ]; then
      continue   # status mode: facts only, no kills, no snapshot writes
    fi

    if [ -n "$kill_reason" ]; then
      kill -TERM "$pid" 2>/dev/null
      local waited=0 killed_via=SIGTERM
      while [ "$waited" -lt 10 ] && kill -0 "$pid" 2>/dev/null; do
        sleep 1
        waited=$((waited + 1))
      done
      if kill -0 "$pid" 2>/dev/null; then
        kill -KILL "$pid" 2>/dev/null
        sleep 1
        killed_via=SIGKILL
      fi
      local inc ts line
      ts=$(date +%Y%m%d-%H%M%S%N)
      inc="$INCDIR/runaway-kill-$ts.md"
      {
        echo "=== Incident ==="
        echo "Date: $(date +%F)"
        echo "Ticket: none (watchdog runaway-kill of victim pid $pid)"
        echo "Class: runaway-kill"
        echo "Evidence: pid=$pid"
        echo "Evidence: cmd=$cmd"
        echo "Evidence: log=$log"
        echo "Evidence: size=$size bytes"
        echo "Evidence: growth=$growth bytes since previous cycle (prev=${prev:-none})"
        echo "Evidence: spam: top-line-count=$top_count window=$window bytes"
        echo "Evidence: trigger=$kill_reason"
        echo "Evidence: sample (tail 20):"
        tail -n 20 "$log" 2>/dev/null | while IFS= read -r line; do echo "Evidence:   $line"; done
        echo "Remedy: watchdog runaway guard: SIGTERM, wait 10s, SIGKILL if still alive"
        echo "Outcome: run killed via $killed_via"
        echo "=== End of incident ==="
      } > "$inc"
      echo "runaway-check: killed pid=$pid via $killed_via trigger=$kill_reason incident=$inc"
      rm -f "$SNAPDIR/$pid"
      continue
    fi

    # Snapshot for the next cycle's growth measurement.
    printf 'size=%s\nts=%s\nlog=%s\n' "$size" "$(date -Is)" "$log" > "$SNAPDIR/$pid"
  done
}

runaway_check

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

# Rate-limit cooldown: after any 429 (recorded centrally by pi-gate in
# Locks/last-429), give the gateway time to drain instead of relaunching into
# the same wall. pi-gate also enforces this on the relaunch path; this check
# just avoids pointless work. The marker covers every launcher (resume and
# peruse-poller alike), unlike the old newest-resume-log heuristic.
LAST429="$TICKETS/Locks/last-429"
if [ -f "$LAST429" ]; then
  last=$(cat "$LAST429" 2>/dev/null)
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  age=$(( now - last ))
  if [ "$age" -lt 600 ]; then
    echo "ticket-runner-watchdog: rate-limit cooldown active (${age}s since last 429); not relaunching this cycle."
    exit 0
  fi
fi

bash "$RESUME" --resident

# --- Log caps (agent-features-004) ---
# Runs every watchdog cycle. Archives compressed, never silently lost.
# Locks/incidents/ is never touched. A LIVE runaway Editor.log is
# agent-features-003's kill, not a rotation.

log_caps() {
  local LOGS="$TICKETS/Logs"
  local CAP_BYTES=$((500 * 1024 * 1024))   # 500MB
  local EDITOR_CAP=$((200 * 1024 * 1024))   # 200MB
  local DAY=86400

  # 1) Tickets/Logs/: gzip .log older than 24h
  find "$LOGS" -maxdepth 1 -name '*.log' -mmin +1440 -exec gzip -q {} \; 2>/dev/null

  # 2) Tickets/Logs/: delete .gz older than 7 days
  find "$LOGS" -maxdepth 1 -name '*.gz' -mtime +7 -delete 2>/dev/null

  # 3) Tickets/Logs/: enforce 500MB cap — gzip oldest uncompressed logs until under
  local dir_size
  dir_size=$(du -sb "$LOGS" 2>/dev/null | cut -f1)
  if [ "${dir_size:-0}" -gt "$CAP_BYTES" ]; then
    find "$LOGS" -maxdepth 1 -name '*.log' -printf '%T@ %p\n' | sort -n | while read -r ts path; do
      [ -f "$path" ] || continue
      gzip -q "$path" 2>/dev/null
      dir_size=$(du -sb "$LOGS" 2>/dev/null | cut -f1)
      [ "${dir_size:-0}" -le "$CAP_BYTES" ] && break
    done
  fi

  # 4) Project Editor.log cap: >200MB AND writer dead → archive
  for elog in /run/media/zwalaf/nvmeL/workspace/*/Logs/Editor.log; do
    [ -f "$elog" ] || continue
    local esize
    esize=$(stat -c %s "$elog" 2>/dev/null || echo 0)
    [ "$esize" -le "$EDITOR_CAP" ] && continue
    # Check if writer is alive: look for a Unity process with this log open
    local writer_alive=0
    if fuser "$elog" >/dev/null 2>&1; then
      writer_alive=1
    fi
    if [ "$writer_alive" -eq 0 ]; then
      local d
      d=$(date +%Y%m%d-%H%M%S)
      gzip -c "$elog" > "${elog%.log}-${d}.log.gz" 2>/dev/null && rm -f "$elog"
      echo "watchdog log-caps: archived $elog (${esize} bytes, writer dead)"
    fi
  done
}

log_caps
