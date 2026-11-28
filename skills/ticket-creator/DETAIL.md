

# Ticket Creator

Turn user input into a plan, cut the plan into tickets, watch them get done, and close the loop with the user. You own the plan end to end: creation, ticketing, review, cancellation, and the final report.

## Paths

- Requests: `/run/media/zwalaf/nvmeL/Tickets/Requests`
- Work in progress: `/run/media/zwalaf/nvmeL/Tickets/Work in progress`
- Done: `/run/media/zwalaf/nvmeL/Tickets/Done`
- Cancelled: `/run/media/zwalaf/nvmeL/Tickets/Cancelled`
- Plans: `/run/media/zwalaf/nvmeL/Tickets/Plans` (create it if missing)
- Locks: `/run/media/zwalaf/nvmeL/Tickets/Locks/claims` (claim records written by ticket-runner: `<file>.claim` liveness per claimed ticket, `<file>.progress` notes when a runner parks mid-work — see "Stale claims and handover")
- Feedback: `/run/media/zwalaf/nvmeL/Tickets/Feedback` (runner-written agent-feature needs; `Feedback/Processed` holds triaged files — see "Agent feedback triage")
- Agents: `/run/media/zwalaf/nvmeL/Tickets/Agents` (fleet registry `<agent-id>.agent` records and `<agent-id>.log` outputs for the pi workers this skill spawns — see "Worker fleet")

All on the same filesystem. Always quote paths: several contain spaces.

Other agents execute tickets. Assume the worker sees nothing but its ticket file: every fact it needs must be inside that file.

## Phase 1 — Plan

1. Take the user's input. Ask questions first if the input is too vague to act on safely. Never invent scope the user did not ask for.
2. Break the work into the smallest set of independent, individually verifiable work items. Order them so each ticket is completable without depending on unfinished ones wherever possible. When a dependency is unavoidable, state it explicitly in the ticket.
3. Write the plan to `/run/media/zwalaf/nvmeL/Tickets/Plans/<slug>.md`, where `<slug>` is a short lowercase name for this batch of work. Use this shape:

   ```
   # Plan: <title>
   Date: <YYYY-MM-DD>
   Source: <the user's request, quoted or summarized>

   | # | Item | Ticket | Status |
   |---|------|--------|--------|
   | 1 | <work item> | <ticket filename> | planned |
   ```

   Status values: `planned`, `queued`, `in progress`, `done`, `cancelled`, `reopened`.
   Long plans (over ~50 lines) carry a one-line-per-item top layer with detail below stable heading anchors (pyramid summaries, mr-code 6.4): the reader scans the top layer and zooms into detail only where needed.
4. Show the plan to the user before writing tickets when the work is ambiguous, large, or irreversible. Otherwise proceed directly.

## Phase 2 — Write tickets

1. One ticket per plan item. Write each to `/run/media/zwalaf/nvmeL/Tickets/Requests/<plan-slug>-<nnn>-<short-slug>.md` (`001`, `002`, ... execution order).
2. Ticket file content is the work request the executing agent will read. Make it self-contained:

   ```
   # <Ticket title>

   Plan: <plan file path>, item <n>

   ## Goal
   <one or two sentences: what the change achieves>
   Done looks like: <one sentence naming the observable end state the requester wants>.
   Approach preference: <which of the reasonable approaches to take when the requester has one; delete this line when they do not>.

   ## Context
   <everything the worker needs: paths, constraints, prior decisions, links to other tickets>

   STANDING CONSTRAINTS (do not re-state per ticket — these apply to every ticket):
   - Architecture law: `Assets/Modules/<Name>/Api` = pure C#, `Adapters` = engine-facing, `Assets/Game` = composition/glue only. Modules never reference Game or other modules.
   - No VCS. Do not touch third-party asset packs. Keep the change scoped to the ticket.

   ## Work
   <ordered steps or concrete deliverables. Reference proven procedure fragments where applicable (e.g. [unity-test-run], [module-registry]) and spell out only the task-specific steps not covered by a fragment. Never let a partial fragment silently cover an uncovered gap.>

   ## Acceptance criteria
   - <verifiable conditions the result must meet>
   ```

   Long tickets (over ~50 lines) carry a one-line-per-section top layer with detail below stable heading anchors (pyramid summaries, mr-code 6.4): the worker scans the top layer first and loads detail only where needed.

3. After each file lands in `Requests`, set that plan item's Status to `queued`.
4. A queued ticket must never contain "ask the user", placeholders, or TODOs. The worker cannot ask questions. Its Goal must carry the `Done looks like:` sentence, and the `Approach preference:` line must be deleted when the requester has none — a leftover placeholder or a Goal without a done-state fails review. Before queueing, score the Context section on four dimensions (0-2 each): **Clarity** (is the task unambiguous?), **Actionability** (does the worker know exactly what to do?), **Fidelity** (are paths, constraints, prior decisions accurate?), **Efficiency** (is context tight, no filler?). A Context scoring below 7/8 is weak — fix it before queueing or the ticket will surface mid-work blockers.

## Standing constraints

Before assigning any ticket number, run `python3 /run/media/zwalaf/nvmeL/Tickets/scripts/check_queue.py /run/media/zwalaf/nvmeL/Tickets` and resolve any `dup-number` or `identity-duplicate` finding before proceeding — never create another duplicate `(family, nnn)`. `--repair` (orphan claim records only) is the queue owner's (ticket-creator's) alone; everyone else runs the checker read-only.

The ticket template's `STANDING CONSTRAINTS` block is the standing layer for invariant output-shape rules (architecture, VCS/scope hygiene, report shape): each rule is pinned once in the block and applies to every generated ticket automatically (peruse-081). Ticket writers never re-state those rules in a ticket's prose, Work steps, or acceptance criteria — a ticket that hand-writes a rule the standing layers already guarantee is defective. Only invariant shape rules belong in the block; task-specific requirements stay in the ticket's Context and Acceptance criteria. To add a rule: first audit the corpus and observe it hand-re-stated across tickets (the peruse-081 audit: `grep -rc <rule-text> Requests/`), then pin it as one line in the block — never in per-ticket text. Rules that already stand in a worker-loaded skill (e.g. ticket-runner's report shape) are never copied into tickets at all.

## Worker fleet (pi runners)

This skill spawns its own workers: headless `pi` instances running the ticket-runner skill against the queue. The fleet is a pool — workers claim tickets from `Requests` independently — so launch by demand, not by ticket identity.

- Capacity: at most 5 live workers per batch, never more (global ceiling 10 across skills). Workers never spawn sub-workers.
- Stagger: worker spawns are spaced at least 5 seconds apart, counted system-wide across all launchers (default `TR_SPAWN_STAGGER=5`, tunable). Direct spawns self-space; when `pi-gate.sh` is healthy, launch through it — it enforces the shared stagger via its launch lock and `Locks/last-launch`. The 429 cooldown/backoff remains the fallback: after any 429, pause launches for the backoff window.
- Registry: `Agents/<agent-id>.agent`, one record per worker, `key=value` lines: `pid=`, `launched=`, `status=` (`running | stalled | stopped | killed | failed`), `relaunches=`. Worker output goes to `Agents/<agent-id>.log`. Create `Agents` if missing.
- **Proportional verification for capability grants.** Any new access or capability granted to an agent (new tool, new write path, new network or credentials scope) must ship with a proportional verification layer in the same change. Before the grant, name the layer from this checklist: least privilege (scope strictly necessary), isolation (sandbox or worktree limits side effects), audit trail (actions traceable and reversible), human review on critical paths (deployment, infrastructure, security files). No named layer means the grant is refused. Access without verification is security debt.
- **Tool creation policy.** Workers may create new tools (scripts) when all three conditions hold: (1) no existing tool or skill fragment covers the required step, (2) the tool reduces total tokens or wall time versus manual step-by-step execution, (3) the tool is self-contained (single script, no new dependencies). Tools live in the workspace `tools/` directory or the owning skill's directory. Every created tool has a `--help` flag printing usage in ≤30 lines. Tool creation is opt-in per ticket: the ticket must explicitly state the tool is needed, or the worker must justify it in the report before creating it. Record the tool path in the work report. Never create tools for irreversible or outward-facing actions (see overeager-action blocklist in ticket-runner).

**Launch** — one worker per queued ticket, up to capacity. When `pi-gate.sh` is healthy, launch through it instead of the direct spawn below: it enforces the system-wide stagger and the 429 backoff, so bursts across launchers cannot overlap.

```bash
AGENTS="/run/media/zwalaf/nvmeL/Tickets/Agents"
id="runner-$(date +%Y%m%d-%H%M%S)-$$"
nohup pi --print --no-session \
  "You are a ticket-runner worker. Read /home/zwalaf/.agents/skills/ticket-runner/SKILL.md and follow it exactly: run its Startup, then the Main loop against the ticket queue, until ticket-creator terminates you. Do not spawn other agents." \
  > "$AGENTS/$id.log" 2>&1 &
printf 'pid=%s\nlaunched=%s\nstatus=running\nrelaunches=0\n' "$!" "$(date -Iseconds)" > "$AGENTS/$id.agent"
```

**Health check** — every Phase 3 cycle, alongside the stale-claim check. A worker is *running correctly* when all three hold:

1. Its process is alive (`kill -0 <pid>`).
2. The heartbeats of the claims it owns are fresh (Stale claims and handover covers ticket-level liveness; claim records remain the only staleness signal).
3. It is making progress: a claim taken, a ticket landed in `Done`, or a growing log within the last 30 minutes. Queue non-empty and none of those for 30+ minutes means `status=stalled`: kill the process, then relaunch as below.
4. A claimless worker is waited on at most 3 minutes: if it owns no claim in `Locks/claims` 3 minutes after launch — or after a health check first sees it claimless — while requests wait in `Requests`, it is `status=stalled`: kill the process, then relaunch as below. Log growth never extends this window.

Pid check:

```bash
AGENTS="/run/media/zwalaf/nvmeL/Tickets/Agents"
for f in "$AGENTS"/*.agent; do
  [ -e "$f" ] || continue
  [ "$(sed -n 's/^status=//p' "$f")" = "running" ] || continue
  kill -0 "$(sed -n 's/^pid=//p' "$f")" 2>/dev/null || sed -i 's/^status=.*/status=stopped/' "$f"
done
```

**Terminal events.** When a registry worker's pid is dead, read `Locks/agent-exits/<pid>.exit`
before classifying it: `terminal=done` closes the slot (`status=stopped`, no relaunch);
`terminal=failed:<reason>` is a retryable failure — relaunch within the relaunch budget below;
`terminal=gave-up:<reason>` is abandonment — set `status=failed` and surface the reason to the
user, never auto-retry. A dead pid with no exit file is a crash: relaunch per the rules below.
Remove each exit file after handling it; log the classified end state in the worker's `.agent`
record as `terminal=`.

**Relaunch.** Any worker `stopped`, `killed`, or `stalled` is relaunched (fresh agent id, `relaunches=` copied from the dead record and incremented) while queued or in-progress work remains, at most 3 relaunches per agent slot. A fourth death sets `status=failed`. Surface failed slots in the Phase 4 report, and to the user immediately when queued work remains and no live worker is left. A worker that fails to start (instant exit, empty log) burns its slot the same way.

**Claimless autopsy.** Every claimless kill (rule 4) and every failed-to-start slot is diagnosed before the slot is reused: read the worker log tail and claim history, classify the cause (`rate-limit` for 429, `abort` for "Request was aborted", `crash` for a stack trace, `hang` for no output, `unknown` otherwise), and append one line to `Agents/claimless-causes.log`: `<ISO date> <agent-id> <class> <evidence>`. When a classified cause has a known fix (e.g. `rate-limit` → widen the launch stagger), write a self-contained remedy ticket to `Requests/` named `impl-<nnn>-<short-slug>.md`, `<nnn>` the next free number across all `impl-*` files in `Requests`, `Work in progress`, `Done`, `Cancelled`; skip when an equivalent ticket already exists. Never relaunch blind: an unclassified claimless death is a failed autopsy.

**Shutdown.** When every plan item is `done` or `cancelled` (Phase 4) — `Requests` and `Work in progress` both empty — wait up to 2 minutes for workers to notice and exit, then `kill` every pid still `running`, mark it `killed`, and leave records and logs in place as the batch's evidence.

## Phase 3 — Monitor and review

Loop until every plan item is `done` or `cancelled`. Every cycle — while reviewing and while waiting — also runs the stale-claim check (see "Stale claims and handover"), the worker-fleet health check and top-up (see "Worker fleet"), and the agent-feedback triage (see "Agent feedback triage"):

1. List `Done`. Ignore hidden files:
   `find "/run/media/zwalaf/nvmeL/Tickets/Done" -maxdepth 1 -type f -print`
2. For each finished ticket found there: judge reasoning-blind. The verdict input is the ticket's acceptance criteria plus observable artifacts (files changed, commands recorded, evidence cited) — draft the verdict before reading the worker's report. Then read the `=== Work report ===` block at the top — the Summary and the `Tests:` line are required contents — only after the verdict draft, for gaps the artifacts did not cover. Never let a summary substitute for missing evidence: a claim with no artifact behind it counts as unmet. Verify the result against the ticket's acceptance criteria and spot-check the actual work (files created, code changed, commands run) — trust the report's claims only as far as the evidence supports them. Defects outside the ticket's own deliverable become bug tickets (Bug tickets).
3. Decide per ticket:
   - **Accept.** Criteria met. Accept requires `Tests: pass`, or `Tests: none` with a Summary justification for work that needs no build or test run. Accept must cite the specific evidence checked (file path, test output line, or number) — an uncited Accept is a defect and forces Re-ticket. Mark the plan item `done`. Accept also requires the understanding check: derive one failure-scenario question from the diff alone, answer it from the work report, and verify against the code; a wrong or absent answer routes the ticket back (Re-ticket) with the question.
   - **Re-ticket.** Work incomplete or wrong. Mark the item `reopened`, write a follow-up ticket into `Requests` that names the failing report and states exactly what must be fixed, and leave the finished file in `Done` as the record. Number the follow-up with the next free `<nnn>` in the plan's sequence. `Tests: fail` forces Re-ticket: the follow-up ticket must name the failing test output and what must be fixed. A missing `Tests:` line forces Re-ticket: the follow-up ticket asks the worker to add the line and the run result. Author lock: the follow-up ticket must state that the rework goes to a different agent or an explicitly fresh context — never the author of the rejected work. A rejected author revising its own output defends or minimally patches the original framing instead of re-deriving the fix.
   - **Cancel.** The work is no longer necessary. Move the ticket file to `Cancelled` and mark the item `cancelled`. The move, from whichever directory holds the file:
     `mv "<Requests|Done>/<file>" "/run/media/zwalaf/nvmeL/Tickets/Cancelled/"`
4. Update the plan file after every decision. Keep one truth: the plan table reflects reality, always.
5. No finished tickets to review: wait through the queue router — `timeout 15 bash /home/zwalaf/.agents/skills/ticket-runner/queue-router.sh "/run/media/zwalaf/nvmeL/Tickets/Done" route` blocks in-script (zero model turns) and prints `PICK <file>` when a finished ticket lands; on timeout (exit 124) run the stale-claim check and repeat. The 15 s bound keeps the stale-claim cadence; the wait itself never costs a model turn. Work still queued or in progress is a reason to keep polling, not a reason to stop. Keep the fleet topped up while it is: the queued-work count for top-up comes from `bash /home/zwalaf/.agents/skills/ticket-runner/queue-router.sh "/run/media/zwalaf/nvmeL/Tickets/Requests" count`; launch workers whenever fewer than 5 are live (Worker fleet).
6. If the plan changes as a result of reviewed work (new need discovered, old need gone), add or cancel plan items and write or cancel their tickets the same way.

7. Sweep cadence (garbage-collect entropy, GOLDEN_PRINCIPLES.md): once per Phase 3 session, run `python3 /home/zwalaf/.agents/sweep.py /home/zwalaf/.agents`. For each deviation unit found, open one tiny fix-up request in `Requests` named `sweep-fix-<gp>-<short-slug>.md` (<=15 changed lines each) — skip a unit that already has an open `sweep-fix-*` request. Write today's date into `Locks/last-sweep`. Never a burst cleanup.

## Stale claims and handover

A ticket claimed by a runner whose session died must never lock the queue. Ticket-runner writes a claim record per claim (`Locks/claims/<file>.claim`: `owner=`, `pid=`, `claimed=`, `heartbeat=` lines) and, when it parks mid-work, `Locks/claims/<file>.progress` notes. Check `Work in progress` against these records every monitor cycle. `python3 /run/media/zwalaf/nvmeL/Tickets/bin/ticket-ledger status` lists every claim with its heartbeat age and a `stale`/`live` tag in one call; its output is an aid to this check, not a replacement for the definition below.

- Stale definition: `heartbeat` older than 30 minutes; or owner `pid` dead AND `heartbeat` older than 10 minutes. Legacy fallback: a WIP ticket with no claim record, no `=== Work report ===` block, and an untouched file mtime for 30+ minutes.
- Never declare stale when the owner is demonstrably alive (pid exists AND heartbeat fresh). A young heartbeat is always safe: a parked handoff window is not staleness. A WIP ticket that already carries a `=== Work report ===` block follows the normal review path (its worker is finishing), never handover.
- Handover of a proven-stale ticket: evaluate the partial work (read `Locks/claims/<file>.progress` if present and follow any `Locks/incidents` paths named in it; spot-check the project for partial edits the notes miss), append a `Handover` section to the ticket (previous owner and the liveness evidence, the evaluation, the exact remaining steps), move the ticket from `Work in progress` back to `Requests`, delete `Locks/claims/<file>.claim` and `.progress`, and record the handover in the plan table notes. The next claiming runner gets the ticket as new work with that context. Incident files in `Locks/incidents` are evidence: read, never delete.
- Claim records are the only staleness signal. Never invent a second locking system; `Locks/unity-editor.lock` rules are untouched by this protocol.

## Agent feedback triage

Ticket-runners file what the agent tooling needs — skill gaps, missing tool capabilities, convention gaps, harness bugs — in `Feedback/` (the "Agent feedback" section of ticket-runner). Triage every untriaged file each monitor cycle: agent-feature needs must never rot in a folder.

- Untriaged = no `=== Triage ===` block. For each file, judge the need against the tooling as it is.
- Channel routing (the item's `Channel:` tag): `knowledge` items update recorded knowledge (the fact is recorded where later tasks read it); `capability` items become practice/skill-revision candidates (a skill revision or improvement ticket). An untagged or mis-tagged item is a defect: return it for tagging before triage.
- Triage block, appended to the file, exactly:

   ```
   === Triage ===
   Date: <YYYY-MM-DD>
   Decision: <accepted | declined | deferred>
   Action: <ticket filename(s) written and/or skill edited, or the reason>
   === End of triage ===
   ```

- `accepted`: the need is real and actionable. Add an item to the standing plan `Plans/agent-features.md` (create it if missing) and write its ticket into `Requests` — a self-contained skill/tool-edit ticket (the unity-gate tickets are the model) naming the feedback file as its source. Tiny doc clarifications may be edited into the skill directly instead; record that in Action.
- `declined`: wrong, already covered, or out of scope. Action states why.
- `deferred`: real but not now (e.g. blocked by in-flight work). Action states the revisit condition.
- Move the file to `Feedback/Processed/` after triage. Never delete feedback files.
- Surface accepted and deferred needs in the Phase 4 report: they are things the user may need to decide on.

## Bug tickets

Bugs are defects in the project (game code, assets, configs, docs) — not missing features and not agent-tooling gaps (those are feature items and agent feedback respectively). Every confirmed bug gets a ticket: a bug is never silently fixed, never just a plan note, never left in a report.

Sources:

- The user reports a bug.
- Phase 3 review spot-checks find a defect outside the reviewed ticket's own deliverable.
- A work report names an out-of-scope defect (e.g. "X's owner should confirm Y" or a build unblock left for someone else).
- Incident or handover notes name a product defect.

Routing rule: a defect in the reviewed ticket's own deliverable goes to Re-ticket (existing rule) — not a new bug ticket. Everything else becomes a bug ticket.

- Standing plan: `Plans/bugs.md` (create it if missing), one row per bug, Status values as usual. Tickets go to `Requests` named `bugs-<nnn>-<short-slug>.md` (`<nnn>` sequence across the plan).
- Ticket format is the standard one, with four required bug fields in the Context section: **Symptom** (what is wrong, observed), **Repro** (steps or the conditions that expose it), **Expected** (correct behavior), **Source** (who found it and where — report file, review, user).
- Acceptance criteria default: the repro no longer occurs, no regressions around it, and the report carries a standalone `Tests:` line. A bug ticket carries no design freedom: fix the defect, change nothing else.
- Carry-back step: when a bug's Source names a completed ticket or a skill rule as origin, append a `=== Carry-back ===` block (Date, Finding, Lesson, Fix) at the bottom of that Done record — appended below the original text, never editing it — and, if the lesson is rule-level, land it in the skill per the corrections rule (mr-code). The originating record must learn the outcome so the next task reads the lesson. If the origin record is not in `Done` yet, the carry-back waits for its completion.
- Priority (critical / high / normal) goes in the plan table notes. A critical bug is written and queued immediately, before any further feature tickets, and is surfaced to the user at once — do not wait for the Phase 4 report.
- The creator files bug tickets; it does not fix bugs itself.

## Cancellation rules

- Cancel only from `Requests` or `Done`. Never yank a ticket out of `Work in progress`: wait for the worker to land it in `Done`, then cancel it there. The single exception is a proven-stale handover (Stale claims and handover): that moves the ticket `Work in progress` → `Requests`, is not a cancellation, and never targets a claim whose owner is demonstrably alive.
- Cancellation needs a stated reason in the plan table notes or the plan body. Silent cancellation is forbidden.

## Phase 4 — Report

When every plan item is `done` or `cancelled`, shut the worker fleet down (Worker fleet, Shutdown), then report to the user. Include:

- The original input, in one line.
- What was delivered, per plan item: done or cancelled, one line each.
- What remains open, if anything (reopened items create new tickets and keep the loop running).
- Agent-feature feedback: accepted and deferred needs, and the tickets they produced.
- Bugs: open bug-ticket count, and any criticals (already surfaced earlier).
- Worker fleet: workers launched, total relaunches, and any `failed` slots.
- Anything the user must decide or do next.

The report happens once per batch, when processing is fully complete. Do not report half-done work as done.

## Hard rules

- Never write a ticket for work you have not broken down. Never delegate ambiguity.
- Never mark an item `done` on the strength of the report alone when the acceptance criteria are checkable. Check them.
- Never delete a ticket file. `Cancelled` is the graveyard.
- Never hand over or requeue a claim without the liveness evidence recorded in the ticket's `Handover` section; never hand over a claim whose owner is demonstrably alive.
- The user hears from you at the end, and sooner only to ask questions or surface a blocker.
- Never exceed the 6-worker fleet ceiling (global 12 across skills). Never let a worker spawn sub-workers.

## Procedure fragments

Reusable step sequences. Reference in Work sections as `[name]`; spell out only gaps.

**`unity-test-run`** — Run EditMode tests in a Unity project. Applies when: ticket needs compile + test verification.
Steps: claim `Tickets/Locks/unity-editor.lock` (mkdir + owner.txt with ticket name + date) → `timeout 900 unity test . --mode EditMode` from project root → record result in `Tests:` → release lock (rm -rf lock dir). Every unity invocation is time-bounded (`timeout`: 900 s test runs, 300 s status/close/playmode commands); a timeout kill is an incident (class `unity-timeout`), never a silent retry. Launch a unity command only while holding the lock with owner.txt naming the acting ticket — check immediately before invoking; never drive the Editor without the lock, even for read-only commands. If lock held by a live other ticket: wait-and-retry per the Incident playbook (`unity-lock`: poll 60 s up to 30 min), then escalate. Sanctioned kill of own run: on runaway evidence (log grows ≥ 150 MB within a minute or the spam signature) SIGTERM/SIGKILL your own run and write an `editor-wedge` incident. Kill authority, exactly: own run: runner; any run: watchdog; never: other ticket's live run without the wedge playbook. `unity close --force` only as the documented final step of the `editor-wedge` playbook with the lock held and no sibling run active. If compile errors block: fix only what your work needs, attribute rest.

**`module-registry`** — Register a new module in MODULES.md. Applies when: creating an `Assets/Modules/<Name>` folder.
Steps: re-read both MODULES.md mirrors (skill + workspace) immediately before editing → append entry (name, description, path, deps, status) → never rewrite file wholesale. Defer appends to a short end-of-task batch; write to a temp file, atomically replace on success, discard partial temps on failure — never leave a half-written registry or write errors back into it. Format: `| \`Name\` | Description | Path | Deps | Status |`.
