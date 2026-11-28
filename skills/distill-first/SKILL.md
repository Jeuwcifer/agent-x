---
name: distill-first
description: Tool-result handling conventions for long sessions. Used by peruse-045 evaluation.
---

# distill-first

- Distill each tool result into the working note or call manifest the moment it arrives (the linked-turn-notes byproducts of ticket-runner, `DETAIL.md` "Linked turn notes (context folding)"): the note is the carried-forward representation, never the raw block.
- Recover an old fact through its note or record-file handle with one bounded read; never re-read message history to regenerate it.
