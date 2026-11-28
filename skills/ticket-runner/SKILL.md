---
name: ticket-runner
description: Runs the work-request queue in /run/media/zwalaf/nvmeL/Tickets. Picks requests one at a time, completes the work, files a short report, and keeps polling until the queue stays empty. Use for "process tickets", "run the request queue", "work requests", "ticket runner", "check the Requests folder", or any request to pick up and complete queued work.
---
# ticket-runner

**Trigger:** processing the work-request queue — pick, complete, file, repeat.

- [Paths](DETAIL.md#paths) — queue directories and shared state.
- [Startup](DETAIL.md#startup) — companion skills and first steps.
- [Main loop](DETAIL.md#main-loop) — pick and process.
- [Per-request work](DETAIL.md#per-request-work) — claim, do, report, file.
- [Code without the Editor](DETAIL.md#code-without-the-editor) — write code, verify later.
- [Isolated clone, diff-based integration](DETAIL.md#isolated-clone-diff-based-integration) — land changes as reviewed diffs.
- [Least powerful executor](DETAIL.md#least-powerful-executor) — dispatch each step to the cheapest reliable tier.
- [Claim records](DETAIL.md#claim-records) — liveness bookkeeping.
- [Unity access](DETAIL.md#unity-access) — the Editor mutex.
- [Failure handling](DETAIL.md#failure-handling) — failed work still files.
- [Incident protocol](DETAIL.md#incident-protocol) — interruptions and playbooks.
- [Tandem failure localization](DETAIL.md#tandem-failure-localization) — splitting shared faults.
- [Agent feedback](DETAIL.md#agent-feedback) — filing tooling gaps.
- [Linked turn notes](DETAIL.md#linked-turn-notes-context-folding) — cheap context folding.
- [Capacity and auto-resume](DETAIL.md#capacity-and-auto-resume) — handoff at the cliff.
- [Terminal event](DETAIL.md#terminal-event-fail-loudly) — typed end states for the supervisor.
- [Hard rules](DETAIL.md#hard-rules) — invariants.
