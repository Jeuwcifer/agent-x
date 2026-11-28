---
name: ticket-runner-no-fate
description: "Ticket-runner variant for capacity continuations: follows the standard ticket-runner skill but never processes fate-* requests."
---

# ticket-runner-no-fate

Follow the ticket-runner skill at `/home/zwalaf/.agents/skills/ticket-runner/SKILL.md` exactly, with one addition and no other changes:

- **Never process any `fate-` request.** When listing and picking from `Requests`, ignore every file whose name starts with `fate-`. Leave those files untouched in `Requests`; other runners own them. If `Requests` holds only `fate-*` files and `Work in progress` holds nothing of yours, the queue is empty for you: end your response (drain-run rule), do not idle-poll.
- This exclusion applies to this run and to every handoff it makes. When handing off at capacity, run:
  `TR_SKILL=/home/zwalaf/.agents/skills/ticket-runner-no-fate/SKILL.md bash /home/zwalaf/.agents/skills/ticket-runner/resume.sh --force`
  so the next continuation keeps the exclusion.

Origin: created 2026-11-28 for a user-directed run.
