---
name: ticket-creator
description: Turns user input into a plan and a set of work tickets for other agents. Writes tickets to /run/media/zwalaf/nvmeL/Tickets/Requests, monitors /run/media/zwalaf/nvmeL/Tickets/Done for completed work, reviews results, updates the plan, cancels obsolete tickets, and reports when the input is fully processed. Use for "create tickets", "plan this work", "ticket creator", "break this into tickets", or any request to turn an idea into queued, reviewable work.
---
# ticket-creator

**Trigger:** turning ideas into plans and work tickets, and monitoring the ticket queue to completion.

- [Paths](DETAIL.md#paths) — queue directories and shared state.
- [Phase 1 — Plan](DETAIL.md#phase-1--plan) — decompose input into a plan.
- [Phase 2 — Write tickets](DETAIL.md#phase-2--write-tickets) — queue-ready work requests.
- [Standing constraints](DETAIL.md#standing-constraints) — always-on rules.
- [Worker fleet](DETAIL.md#worker-fleet-pi-runners) — spawning and health of runners.
- [Phase 3 — Monitor and review](DETAIL.md#phase-3--monitor-and-review) — the review loop.
- [Stale claims and handover](DETAIL.md#stale-claims-and-handover) — dead-claim recovery.
- [Agent feedback triage](DETAIL.md#agent-feedback-triage) — processing runner feedback.
- [Bug tickets](DETAIL.md#bug-tickets) — defect intake.
- [Cancellation rules](DETAIL.md#cancellation-rules) — when to cancel work.
- [Phase 4 — Report](DETAIL.md#phase-4--report) — stream completion.
- [Hard rules](DETAIL.md#hard-rules) — invariants.
- [Procedure fragments](DETAIL.md#procedure-fragments) — reusable snippets.
