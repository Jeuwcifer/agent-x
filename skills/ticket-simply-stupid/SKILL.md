---
name: ticket-simply-stupid
description: "Ticket-runner companion of simply-stupid: loads the base simply-stupid skill and adds tandem-operation rules for concurrent agents. Use when processing ticket-runner work requests that make engineering, code, or architecture changes. Loaded automatically when ticket-runner starts."
---

# ticket-simply-stupid

Thin wrapper. Base rules live in one place only, so they never drift.

## Base skill

Read `/home/zwalaf/.agents/skills/simply-stupid/SKILL.md` and apply it to all ticket work. The base skill governs; this wrapper adds only the tandem rules below. If the base file cannot be read, record the failure in the ticket report and continue with the tandem rules.

## Tandem operation

When work arrives through ticket-runner, other agents run in tandem on their own tickets. Additional rules:

1. **Smallest Shared Surface**: The smallest viable change also touches the fewest files other agents can collide with. Edit only what the ticket work requires.
2. **Respect Concurrent Claims**: Never edit files under another agent's active claim. On a conflict with concurrent work, record it in the ticket report instead of editing over it.
