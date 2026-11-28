#!/usr/bin/env bash
# ticket-runner auto-resume.
#
# Launches a detached, headless `pi` continuation that keeps draining the
# work-request queue with a fresh response budget. A ticket-runner run calls
# this when its own response is about to reach capacity, so the queue keeps
# moving after that response ends. The continuation runs the same skill and, if
# it too runs out of budget while work remains, hands off again (self-chaining).
#
# Usage:
#   resume.sh                       hand off if queued or in-flight work remains
#   resume.sh --force               hand off regardless of the guard
#   resume.sh --parked <file>       hand off and name the in-flight request file
#                                   (in Work in progress) the continuation must
#                                   finish first
#   resume.sh --one                 continuation processes exactly one request,
#                                   then hands off again (fresh session per
#                                   ticket, per the auto-reload skill)
#   resume.sh --resident            continuation becomes the resident poller;
#                                   launches even when the queue is empty
#                                   (idle refresh)
set -uo pipefail

TICKETS="${TR_TICKETS:-/run/media/zwalaf/nvmeL/Tickets}"
SKILL="${TR_SKILL:-/home/zwalaf/.agents/skills/ticket-runner/SKILL.md}"
RESUME="/home/zwalaf/.agents/skills/ticket-runner/resume.sh"
PI="${TR_PI:-$(command -v pi || echo /usr/bin/pi)}"
LOGDIR="$TICKETS/Logs"
mkdir -p "$LOGDIR"
LOG="$LOGDIR/resume-$(date +%Y%m%d-%H%M%S)-$$.log"

FORCE=0
PARKED=""
ONE=0
RESIDENT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --force) FORCE=1; shift ;;
    --parked) PARKED="${2:-}"; shift 2 ;;
    --one) ONE=1; shift ;;
    --resident) RESIDENT=1; shift ;;
    *) echo "resume.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done

# Guard: only hand off when there is queued or in-flight work to continue.
requests=$(find "$TICKETS/Requests" -maxdepth 1 -type f 2>/dev/null | wc -l)
wip=$(find "$TICKETS/Work in progress" -maxdepth 1 -type f 2>/dev/null | wc -l)
if [ "$FORCE" -eq 0 ] && [ "$RESIDENT" -eq 0 ] && [ "$requests" -eq 0 ] && [ "$wip" -eq 0 ]; then
  echo "ticket-runner-resume: no queued or in-flight work; nothing to continue."
  exit 0
fi

PARKED_NOTE=""
if [ -n "$PARKED" ]; then
  PARKED_NOTE=" First finish the in-flight request you inherited in Work in progress, file name: $PARKED (it is yours; complete and report it before picking any new request)."
fi

if [ "$RESIDENT" -eq 1 ]; then
  PROMPT="You are the resident ticket-runner. Load and follow the ticket-runner skill at $SKILL and its companion skills. Poll the work-request queue in $TICKETS every 15 seconds and process requests one at a time (oldest first). Never stop because the queue is empty — keep polling. When your own response approaches capacity while work remains, run 'bash $RESUME --one' once to hand off to a fresh session, then end your response."
elif [ "$ONE" -eq 1 ]; then
  PROMPT="Continue the ticket-runner loop now. Load and follow the ticket-runner skill at $SKILL and its companion skills. Process exactly one work request from $TICKETS (oldest first): do the work, file the report, move it to Done.$PARKED_NOTE Then, if requests remain in the queue, run 'bash $RESUME --one' once and end your response (fresh session per ticket, per the auto-reload skill). If no requests remain, return to the resident main loop: poll every 15 seconds, never stop because the queue is empty, and hand off at capacity with 'bash $RESUME --one' per the skill."
else
  PROMPT="Continue the ticket-runner loop now. Load and follow the ticket-runner skill at $SKILL and its companion skills. Process the work-request queue in $TICKETS: pick one request at a time (oldest first), do the work, file the report, move it to Done.$PARKED_NOTE This is a capacity continuation (a drain-run): keep working while queued work remains, and if your own response is about to reach its capacity while work still remains, run 'bash $RESUME --force' once to hand off to a fresh continuation, then end your response. When the queue holds no work you can finish, end your response; do not idle-poll an empty queue."
fi

# Detached launch: a new session so this survives the caller's response ending.
# Non-interactive by contract: no pager, no credential prompt may ever block the loop.
PAGER=cat GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 setsid nohup "$PI" --no-session --skill "$SKILL" -p "$PROMPT" >"$LOG" 2>&1 < /dev/null &
child=$!
disown "$child" 2>/dev/null || true
mkdir -p "$TICKETS/Locks"
echo "$child" > "$TICKETS/Locks/runner.pid"

# Console view: open a GUI terminal tailing the session log so the new pi is
# visible in the linux GUI. The window is a view only — pi stays detached and
# survives the window closing. No GUI or no terminal: silent headless.
# Watchdog/systemd callers have no GUI env: borrow DISPLAY/XAUTHORITY from the
# desktop shell. Konsole 26 needs `-e sh -c` (plain `-e tail` opens a bare shell).
if [ -z "${DISPLAY:-}" ]; then
  for p in $(pgrep -u "$(id -u)" -x plasmashell 2>/dev/null; pgrep -u "$(id -u)" -x gnome-shell 2>/dev/null); do
    dsp=$(tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | sed -n 's/^DISPLAY=//p' | head -1)
    xau=$(tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | sed -n 's/^XAUTHORITY=//p' | head -1)
    if [ -n "$dsp" ]; then
      export DISPLAY="$dsp"
      [ -n "$xau" ] && export XAUTHORITY="$xau"
      break
    fi
  done
fi
if [ -n "${DISPLAY:-}" ]; then
  title="pi ${LOG##*/}"
  for TERM_CMD in konsole gnome-terminal xfce4-terminal x-terminal-emulator xterm; do
    if command -v "$TERM_CMD" >/dev/null 2>&1; then
      case "$TERM_CMD" in
        gnome-terminal) setsid "$TERM_CMD" -- sh -c 'exec tail -f "$0"' "$LOG" >/dev/null 2>&1 < /dev/null & ;;
        *)              setsid "$TERM_CMD" -e sh -c 'echo "=== $0 (view only: pi survives this window) ==="; exec tail -f "$0"' "$LOG" >/dev/null 2>&1 < /dev/null & ;;
      esac
      echo "ticket-runner-resume: console window '$title' opened via $TERM_CMD (view only; pi survives it)."
      break
    fi
  done
fi

echo "ticket-runner-resume: launched detached continuation pid=$child log=$LOG"
echo "ticket-runner-resume: hands off again at capacity; ends when the queue is drained."
