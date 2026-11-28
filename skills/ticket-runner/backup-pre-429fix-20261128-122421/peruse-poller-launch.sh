#!/usr/bin/env bash
# Peruse-only ticket-runner poller launcher.
#
# Spawns ONE detached `pi` that polls the queue every 30 seconds and processes
# ONLY peruse-*.md work requests. It never touches fate-arpg-* or pi-* tickets.
# At capacity it self-chains by re-running THIS script (which preserves the
# peruse-only filter). It does NOT use resume.sh: resume.sh's generic prompt
# would let a continuation start processing fate- tickets.
#
# Usage:
#   peruse-poller-launch.sh            spawn one peruse-only poller (if work remains)
#   peruse-poller-launch.sh --force    spawn regardless of the guard
set -uo pipefail

TICKETS="${TR_TICKETS:-/run/media/zwalaf/nvmeL/Tickets}"
SKILL="/home/zwalaf/.agents/skills/ticket-runner/SKILL.md"
PI="${TR_PI:-$(command -v pi || echo /usr/bin/pi)}"
SELF="$TICKETS/Logs/peruse-poller-launch.sh"
LOGDIR="$TICKETS/Logs"
mkdir -p "$LOGDIR"
LOG="$LOGDIR/peruse-poller-$(date +%Y%m%d-%H%M%S)-$$.log"

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

# Guard: only hand off when peruse work remains to process or poll for.
peruse_requests=$(find "$TICKETS/Requests" -maxdepth 1 -type f -name 'peruse-*' 2>/dev/null | wc -l)
if [ "$FORCE" -eq 0 ] && [ "$peruse_requests" -eq 0 ]; then
  echo "peruse-poller: no peruse work queued and not forced; nothing to launch."
  exit 0
fi

PROMPT="You are a peruse-only ticket-runner poller. CRITICAL SCOPE FILTER: process ONLY work-request files whose names begin with 'peruse-'. NEVER process, move, edit, rename, or touch any 'fate-arpg-*' or 'pi-*' request file — leave those in Requests untouched. This filter overrides any generic queue-processing instruction. Load and follow the ticket-runner skill at $SKILL and its companion skills (ticket-mr-code, ticket-simply-stupid, ticket-gamedev-modular). For every peruse-* request ALSO load /home/zwalaf/.agents/skills/ticket-eval/SKILL.md and follow its evaluation protocol (state method first, measure a baseline, apply the idea as a single variable in the smallest viable form, time-box to one session, give ONE honest verdict word holds/disproven/inapplicable/undetermined from real numbers — never fabricate measurements; a disproven or undetermined idea is a completed ticket).

Loop: every 30 seconds, list peruse-* files in $TICKETS/Requests (oldest by mtime first, ties alphabetical). If a claimable peruse- request exists, claim it atomically (mv it to $TICKETS/'Work in progress', then write $TICKETS/Locks/claims/<file>.claim with owner/pid/claimed/heartbeat). Read it and do the work. Never touch a file in 'Work in progress' that another agent moved there. Prepend a ticket-runner work report block to the top of the file (keep the original request text intact below it), then mv it to $TICKETS/Done and remove the claim record. Then wait 30 seconds and check again. If no claimable peruse- request exists, wait 30 seconds and check again. Skip all fate-arpg-* and pi-* files entirely.

This is a RESIDENT peruse poller: the mandate is 'check every 30 seconds for a new one'. Keep checking every 30 seconds for new peruse- requests even when the queue is momentarily empty; do not stop just because it is empty right now. Process any peruse- request the moment it appears. When your response is about to reach its capacity, hand off so the 30s polling continues across responses by running: bash $SELF --force  — then end your response. Do NOT use resume.sh (its generic prompt would let a continuation process fate- tickets). Never touch fate-arpg-* or pi-* tickets at any time."

setsid nohup "$PI" --no-session --skill "$SKILL" -p "$PROMPT" >"$LOG" 2>&1 < /dev/null &
child=$!
disown "$child" 2>/dev/null || true

echo "peruse-poller: launched detached poller pid=$child log=$LOG"
echo "peruse-poller: polls every 30s, peruse-only (never fate-/pi-), self-chains via $SELF"
