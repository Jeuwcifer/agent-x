---
name: ticket-gamedev-modular
description: >
  Ticket-runner companion of gamedev-modular: loads the base gamedev-modular
  skill and adds tandem-operation rules for concurrent agents. Use when
  processing ticket-runner work requests that build, modify, or refactor
  game code. Loaded automatically when ticket-runner starts.
---

# ticket-gamedev-modular

Thin wrapper. Base rules live in one place only, so they never drift.

## Base skill

Read `/home/zwalaf/.agents/skills/gamedev-modular/SKILL.md` and apply it to all ticket work. The base skill governs; this wrapper adds only the tandem rules below. If the base file cannot be read, record the failure in the ticket report and continue with the tandem rules.

## Tandem operation

When work arrives through ticket-runner, other agents run in tandem on their own tickets. Additional rules:

1. A module is an ownership boundary: one agent works on one module at a time. Never edit module internals another agent has claimed.
2. `MODULES.md` is shared. Re-read it immediately before adding or updating an entry: another agent may have appended since your last read. Append your entry; never rewrite the file wholesale.
3. Keep each change to one module plus its registry entry so parallel changes interleave without conflict. On a conflict with concurrent work, record it in the ticket report instead of editing over it.
4. **Failure Localization**: When parallel tickets fail through one suspected shared cause, run a component-subset differential: isolate which component(s) cause the failure (run most components via known-good reference, one subset via the failing code). Assign each worker a disjoint failing subset so fixes don't collide. Record the assignment in the work report.
