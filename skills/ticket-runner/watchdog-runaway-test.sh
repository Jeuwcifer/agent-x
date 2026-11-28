#!/usr/bin/env bash
# Acceptance tests for the watchdog runaway guard (ticket agent-features-003).
#
# Verifies Work 4 of the ticket:
#   a) a fake runaway is killed within one watchdog cycle, with an incident file
#   b) a benign writer is NOT killed (fail-safe: no kill without measured evidence)
#   c) watchdog.sh --status prints the runaway-check facts (and never kills)
#   d) existing liveness/relaunch behavior is unchanged (liveness output format
#      intact; full diff review is the companion evidence)
#
# Each case runs the watchdog under a private TR_TICKETS tree so production
# snapshots, incidents, claims, and the relaunch path are never touched. The
# relaunch path is kept dormant by a live fake runner pid in Locks/runner.pid.
#
# Usage: watchdog-runaway-test.sh [path-to-watchdog.sh]
#        TR_TEST_SCRATCH=/tmp/wd-runaway-test watchdog-runaway-test.sh
set -u

WD="${1:-$(cd "$(dirname "$0")" && pwd)/watchdog.sh}"
SCRATCH="${TR_TEST_SCRATCH:-/tmp/wd-runaway-test}"
TICKETS="$SCRATCH/tickets"
FAKES="$SCRATCH/fakes"
LOGS="$SCRATCH/logs"
PASS=0
FAIL=0

say()  { printf '%s\n' "$*"; }
ok()   { PASS=$((PASS+1)); say "PASS: $*"; }
bad()  { FAIL=$((FAIL+1)); say "FAIL: $*"; }

[ -f "$WD" ] || { say "FAIL: watchdog not found: $WD"; exit 2; }
bash -n "$WD" || { say "FAIL: watchdog has syntax errors"; exit 2; }

rm -rf "$SCRATCH"
mkdir -p "$TICKETS/Locks" "$FAKES" "$LOGS"
export TR_TICKETS="$TICKETS"

# Keep the watchdog's relaunch path dormant: a live pid in runner.pid makes
# liveness signal 1 true, so a normal run reaches the runaway check and then
# exits "runner alive".
sleep 600 &
SLEEPER=$!
echo "$SLEEPER" > "$TICKETS/Locks/runner.pid"
cleanup() {
  for pfile in "$FAKES"/*.pid; do
    [ -f "$pfile" ] || continue
    kill "$(cat "$pfile")" 2>/dev/null
  done
  kill "$SLEEPER" 2>/dev/null
  rm -f "$FAKES"/*.pid
}
trap cleanup EXIT

# --- fake runs ---------------------------------------------------------------
# Fakes are single-process shells whose command line matches the watchdog's
# pgrep pattern ('Unity.*batchmode') via their script path. They accept
# -logFile <path> like a Unity run, so log resolution matches production.

cat > "$FAKES/fake-Unity-batchmode-spam.sh" <<'EOF'
#!/usr/bin/env bash
log="$2"
: > "$log"
line='Debug.Log: runaway loop iteration'
while :; do
  i=0
  while [ "$i" -lt 500 ]; do echo "$line"; i=$((i+1)); done
done >> "$log"
EOF

cat > "$FAKES/fake-Unity-batchmode-rate.sh" <<'EOF'
#!/usr/bin/env bash
# Writes ~270MB of unique lines fast, then idles: rate trigger, no spam.
log="$2"
awk 'BEGIN{for(i=0;i<6000000;i++) print "unique pad line number " i " xxxxxxxxxxxxxxxxxxxxxx"}' > "$log"
touch "${log}.ready"
while :; do sleep 30; done
EOF

cat > "$FAKES/fake-Unity-batchmode-cap.sh" <<'EOF'
#!/usr/bin/env bash
# Writes ~590MB of unique lines, then idles: absolute-cap trigger, no spam.
log="$2"
awk 'BEGIN{for(i=0;i<13500000;i++) print "unique pad line number " i " xxxxxxxxxxxxxxxxxxxxxx"}' > "$log"
touch "${log}.ready"
while :; do sleep 30; done
EOF

cat > "$FAKES/fake-Unity-batchmode-benign.sh" <<'EOF'
#!/usr/bin/env bash
log="$2"
: > "$log"
n=0
while :; do echo "benign tick $n" >> "$log"; n=$((n+1)); sleep 2; done
EOF

start_fake() {
  # start_fake <script> <logfile> -> prints pid
  # The fake must not hold the command-substitution pipe or $() blocks forever.
  bash "$FAKES/$1" -logFile "$2" >/dev/null 2>&1 &
  echo $!
}

seed_snapshot() {
  # seed_snapshot <pid> <size> <logpath>
  mkdir -p "$TICKETS/Locks/unity-log-size"
  printf 'size=%s\nts=%s\nlog=%s\n' "$2" "$(date -Is)" "$3" \
    > "$TICKETS/Locks/unity-log-size/$1"
}

run_watchdog() {
  bash "$WD" > "$SCRATCH/last-run.out" 2>&1
}

# --- a) spam runaway killed within one cycle ---------------------------------
say "== case a: spam runaway killed within one cycle =="
SPAMLOG="$LOGS/spam.log"
SPAM=$(start_fake fake-Unity-batchmode-spam.sh "$SPAMLOG")
sleep 2
if kill -0 "$SPAM" 2>/dev/null; then
  ok "spam fake alive before watchdog run (pid $SPAM)"
else
  bad "spam fake died before watchdog run"
fi
run_watchdog
if kill -0 "$SPAM" 2>/dev/null; then
  bad "spam fake survived watchdog run (pid $SPAM)"
  kill -9 "$SPAM" 2>/dev/null
else
  ok "spam fake killed within one watchdog cycle"
fi
INC_SPAM=$(grep -l "pid=$SPAM" "$TICKETS/Locks/incidents"/runaway-kill-*.md 2>/dev/null | head -n 1)
if [ -n "$INC_SPAM" ] && [ -f "$INC_SPAM" ]; then
  ok "incident written: $INC_SPAM"
  grep -q '^Class: runaway-kill$' "$INC_SPAM" && ok "incident class runaway-kill" || bad "incident class wrong in $INC_SPAM"
  grep -q "log=$SPAMLOG" "$INC_SPAM" && ok "incident records log path" || bad "incident missing log path in $INC_SPAM"
  grep -q 'spam:' "$INC_SPAM" && ok "incident records spam evidence" || bad "incident missing spam evidence in $INC_SPAM"
  [ "$(grep -c '^Evidence:   ' "$INC_SPAM")" -le 20 ] && ok "spam sample <= 20 lines" || bad "spam sample > 20 lines in $INC_SPAM"
else
  bad "no incident file naming pid $SPAM"
fi

# --- b) rate runaway killed within one cycle ---------------------------------
say "== case b: rate runaway killed within one cycle =="
RATELOG="$LOGS/rate.log"
RATE=$(start_fake fake-Unity-batchmode-rate.sh "$RATELOG")
for _ in $(seq 1 60); do [ -f "${RATELOG}.ready" ] && break; sleep 1; done
if [ -f "${RATELOG}.ready" ]; then
  ok "rate fake wrote its log (pid $RATE)"
else
  bad "rate fake did not finish writing"
fi
seed_snapshot "$RATE" 0 "$RATELOG"   # previous cycle saw size 0
run_watchdog
if kill -0 "$RATE" 2>/dev/null; then
  bad "rate fake survived watchdog run (pid $RATE)"
  kill -9 "$RATE" 2>/dev/null
else
  ok "rate fake killed within one watchdog cycle"
fi
INC_RATE=$(grep -l "pid=$RATE" "$TICKETS/Locks/incidents"/runaway-kill-*.md 2>/dev/null | head -n 1)
if [ -n "$INC_RATE" ] && [ -f "$INC_RATE" ]; then
  ok "incident written: $INC_RATE"
  grep -q 'growth=' "$INC_RATE" && ok "incident records measured growth" || bad "incident missing growth in $INC_RATE"
else
  bad "no incident file naming pid $RATE"
fi

# --- c) absolute-cap runaway killed ------------------------------------------
say "== case c: absolute-cap runaway killed within one cycle =="
CAPLOG="$LOGS/cap.log"
CAP=$(start_fake fake-Unity-batchmode-cap.sh "$CAPLOG")
for _ in $(seq 1 120); do [ -f "${CAPLOG}.ready" ] && break; sleep 1; done
if [ -f "${CAPLOG}.ready" ]; then
  ok "cap fake wrote its log (pid $CAP)"
else
  bad "cap fake did not finish writing"
fi
CAPSIZE=$(stat -c %s "$CAPLOG" 2>/dev/null || echo 0)
seed_snapshot "$CAP" "$CAPSIZE" "$CAPLOG"   # stable across cycles: growth 0
run_watchdog
if kill -0 "$CAP" 2>/dev/null; then
  bad "cap fake survived watchdog run (pid $CAP)"
  kill -9 "$CAP" 2>/dev/null
else
  ok "cap fake killed within one watchdog cycle"
fi
INC_CAP=$(grep -l "pid=$CAP" "$TICKETS/Locks/incidents"/runaway-kill-*.md 2>/dev/null | head -n 1)
if [ -n "$INC_CAP" ] && [ -f "$INC_CAP" ]; then
  ok "incident written: $INC_CAP"
else
  bad "no incident file naming pid $CAP"
fi

# --- d) benign writer never killed ------------------------------------------
say "== case d: benign writer not killed (fail-safe) =="
BENIGNLOG="$LOGS/benign.log"
BENIGN=$(start_fake fake-Unity-batchmode-benign.sh "$BENIGNLOG")
seed_snapshot "$BENIGN" 0 "$BENIGNLOG"
run_watchdog
run_watchdog
if kill -0 "$BENIGN" 2>/dev/null; then
  ok "benign fake alive after two watchdog cycles (pid $BENIGN)"
else
  bad "benign fake was killed without evidence"
fi
kill "$BENIGN" 2>/dev/null

# --- e) --status prints runaway facts and never kills ------------------------
say "== case e: --status prints runaway facts, never kills =="
STATUSLOG="$LOGS/status.log"
STATUS=$(start_fake fake-Unity-batchmode-benign.sh "$STATUSLOG")
sleep 3
TR_TICKETS="$TICKETS" bash "$WD" --status > "$SCRATCH/status.out" 2>&1
grep -q "runaway-check: pid=$STATUS" "$SCRATCH/status.out" \
  && ok "--status prints facts for pid $STATUS" \
  || bad "--status missing runaway facts (see $SCRATCH/status.out)"
if kill -0 "$STATUS" 2>/dev/null; then
  ok "--status did not kill the live fake"
else
  bad "--status killed pid $STATUS"
fi
kill "$STATUS" 2>/dev/null

# --- f) liveness output format unchanged -------------------------------------
say "== case f: liveness output format unchanged =="
grep -qE '^ticket-runner-watchdog .*: alive=[01] fresh_heartbeat=[01]$' "$SCRATCH/status.out" \
  && ok "liveness line format intact" \
  || bad "liveness line format changed (see $SCRATCH/status.out)"
grep -q "runner alive; nothing to do." "$SCRATCH/last-run.out" \
  && ok "existing relaunch-path short-circuit intact" \
  || bad "liveness/relaunch output changed (see $SCRATCH/last-run.out)"

say "== result: $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ]
