---
name: version-control
description: "Enforces git version control for every other skill: a skill that creates or modifies files must record the change as a commit tagged with its skill name, never commit secrets, and never push without an explicit user request. Use for \"version control\", \"commit my changes\", \"git discipline\", \"commit after editing\", or any request to track skill-driven file changes."
---

# Version Control

Binding rule for all skills that touch files: every created, modified, or
deleted file is a git commit before the task is reported done. Uncommitted
work is unfinished work.

## Rules

1. **Commit after change.** When a skill creates or modifies files in a git
   repository, run `git add` on exactly the touched paths and commit before
   finishing. Do not batch unrelated changes into one commit.
2. **Tagged message format.** `<skill-name>: <what changed>`, imperative,
   under 72 characters. Example: `gamedev-modular: add save-slot serializer`.
   The skill name is the name from the acting skill's frontmatter.
3. **Never commit secrets.** No tokens, keys, passwords, `.env` files, or
   credential stores. If a tracked file gains a secret, remove it and rotate
   the secret; history rewriting needs explicit user approval first.
4. **Never push by default.** Commit locally. Push only on an explicit user
   request that names the push. Never force-push or rewrite history.
5. **Not a repository.** If the target directory is not inside a git repo, say
   so and ask before `git init`. Do not create repositories silently.
6. **Failures surface.** If `git` errors (identity unset, conflict, lock,
   auth), report the exact error and stop. Never skip the commit quietly.

## Commit checklist

- Only paths this task touched are staged (`git status` before `git add`).
- Message follows `<skill-name>: <what changed>`.
- `git log -1 --stat` shows the expected files.
- No secret patterns staged (scan diffs: `git diff --cached | grep -iE 'token|key|password|secret'`).
