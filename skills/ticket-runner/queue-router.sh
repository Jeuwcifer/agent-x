#!/usr/bin/env bash
# queue-router.sh — deterministic queue routing (zero-token flow control).
#
# Executes the fixed-structure count/poll/route cycle for the Tickets queues so the
# model reasons only about work, never about queue mechanics (peruse-032, verdict holds:
# 4 ms per cycle, zero model turns, 5/5 decision fidelity vs the skill spec).
#
# Usage: queue-router.sh <queue-dir> <command> [name-glob]
#   count [glob]  print the number of regular files (optionally matching glob)
#   pick  [glob]  print the oldest request by file mtime, ties alphabetical
#   route [glob]  block until work exists (15 s in-script polls), print "PICK <file>"
#
# The pick rule is normative in ticket-runner ("oldest request by file modification
# time, break ties alphabetically"); this script is its single executable form.
set -u

QUEUE="${1:?usage: queue-router.sh <queue-dir> <count|pick|route> [name-glob]}"
CMD="${2:-route}"
GLOB="${3:-}"

files() {
  if [ -n "$GLOB" ]; then
    find "$QUEUE" -maxdepth 1 -type f -name "$GLOB" -printf '%T@ %f\n'
  else
    find "$QUEUE" -maxdepth 1 -type f -printf '%T@ %f\n'
  fi
}

count() { files | wc -l; }

pick() { files | sort -k1,1n -k2 | head -n 1 | cut -d' ' -f2-; }

case "$CMD" in
  count) count ;;
  pick)  pick ;;
  route)
    while :; do
      n=$(count)
      if [ "$n" -gt 0 ]; then
        echo "PICK $(pick)"
        exit 0
      fi
      sleep 15
    done ;;
  *) echo "queue-router: unknown command '$CMD'" >&2; exit 2 ;;
esac
