---
name: session-note
description: >-
  Write the handoff note that lets the next session pick up this one's work. Use when the batch of tasks the owner started together is merged or handed back, or when a day has passed. Not for delegating a plan step (that is `handoff`).
---

# Session note

A session covers the tasks the owner started together, until they are merged or
handed back, with a day as the outer limit. Write the note then.

Get the path from `session-note path`, run from the directory the session
started in (not a task worktree: the folder is named after it), and write the
note to that path. The next session there is shown the path for seven days.

At most 60 lines, in this order:

1. What merged (PR numbers).
2. What is open: branch, worktree, next gate and whose approval it waits on.
3. Runs and watchers still going, by id.
4. Owner decisions not yet in a committed file.
5. Traps not yet written back.

Never write secret values, environment variables or transcript excerpts. Never
commit the note.
