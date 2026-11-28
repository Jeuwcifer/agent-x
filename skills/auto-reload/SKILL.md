---
name: auto-reload
description: Keeps long-running agent sessions fresh so context limits or response caps never silence them. Refreshes the agent at safe points only — after a ticket completes, or when idle past a 10-minute interval — by starting a fresh session first and ending the old one, carrying state through claim records and progress files. Use for "auto reload", "refresh the agent", "keep agents alive", "restart the session", or any request to stop agents being silenced or stopped by context or response limits.
---

# Auto Reload

A session that keeps working accumulates context until a limit kills it mid-sentence. That is the failure this skill forbids. Refresh instead: at a safe point, start the fresh session first, then end the old one. A refreshed agent is maintenance; a silenced agent is a bug.

## When to refresh

- **Ticket boundary:** whenever a ticket lands in `Done` and more work remains in `Requests`. This is the preferred point: one ticket per session, zero context carry-over.
- **Interval:** 10 minutes of session age. The timer never forces a refresh; it makes the next safe point one. Idle sessions refresh freely (a safe point by definition when nothing is claimed).
- **Capacity:** when the response cap nears, existing capacity-handoff rules win (ticket-runner, "Capacity and auto-resume").

## Safe point — all must hold

- No ticket claimed and unfinished. A parked ticket is acceptable only with `Locks/claims/<file>.progress` written and its heartbeat refreshed.
- No half-written report.
- No held Unity editor lock (`Locks/unity-editor.lock`): release it first.

## How

1. Host supports `/reload` or `/new`: use it at the safe point.
2. Otherwise, fresh detached session via ticket-runner's launcher:
   - ticket boundary with work remaining: `bash /home/zwalaf/.agents/skills/ticket-runner/resume.sh --one`
     (the continuation finishes exactly one request, then hands off again).
   - idle refresh (queue empty, a poller must stay alive): `bash /home/zwalaf/.agents/skills/ticket-runner/resume.sh --resident`
     (the continuation becomes the resident poller).
   The launcher stays headless: no console window is opened. Follow the session log manually if you need to watch a session.
3. End the old response only after the new session is launched.

## Hard rules

- Never refresh mid-ticket, mid-report, or with the Unity lock held.
- Never lose claimed work: the claim record, heartbeat, and `.progress` file are the continuity contract; the continuation finishes parked work first.
- One chain only: do not launch a second continuation while your last launched pid (`resume.sh` prints it) is still alive (`kill -0 <pid>`).
- If every fresh-session mechanism fails, file `Tickets/Feedback/feedback-<nnn>-session-refresh.md` and keep working in the current session. Degraded beats silent.
