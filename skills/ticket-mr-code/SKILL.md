---
name: ticket-mr-code
description: "Ticket-runner companion of mr-code: loads the base mr-code skill and adds tandem-operation rules for concurrent agents. Use when processing ticket-runner work requests that plan, write, test, review, or commit software changes. Loaded automatically when ticket-runner starts."
---

# ticket-mr-code

Thin wrapper. Base rules live in one place only, so they never drift.

## Base skill

Read `/home/zwalaf/.agents/skills/mr-code/SKILL.md` and apply it to all ticket work. The base skill governs; this wrapper adds only the tandem rules below. If the base file cannot be read, record the failure in the ticket report and continue with the tandem rules.

## Tandem operation

When work arrives through ticket-runner, other agents run in tandem on their own tickets. Additional rules:

1. **Commits Stay Scoped to the Claimed Ticket**: Never commit files the ticket work does not require. Parallel agents' commits must interleave cleanly: one logical change per commit, tests bundled with the code they verify.
2. **Respect Concurrent Claims**: Never edit, revert, or refactor files under another agent's active claim. On a conflict with concurrent work, record it in the ticket report instead of editing over it.
