---
status: approved
issue: 3602
author: olafkfreund
---

# Intent: let the agy coder guard allow image work

## Problem

olafkfreund/agent-mcp#104 hands image work to agy as a coder. agy's built-in `image-generator` subagent makes the
image with `generate_image` on `gemini-nano-banana-3`, using the owner's subscription. agent-mcp then copies it into
the worktree (agent-mcp PR #105).

When agent-mcp runs agy as a coder (`AGY_CODER=1`), `modules/programs/agy-guard-adapter.sh` denies every tool outside
its read/edit allowlist. An image request fails at the first step:

```text
tool call denied by pre-tool hook: tool invoke_subagent is not allowed under Antigravity implementation
```

A live `ask` run on 2026-12-10 (guard not active) recorded the subagent's own calls in its agy transcript:

- `generate_image` with `Prompt`, `AspectRatio`, `ImageName` (here `banana_icon`) and, when references are given,
  `ImagePaths`;
- `send_message` with `Recipient` (the parent session) and `Message`. The `Message` holds the saved image's path,
  which is under `~/.gemini/antigravity-cli/brain/`.

That last point matters: the adapter's `.gemini` rule (#2291) runs before any tool check and denies any argument
containing `.gemini`. Allowing the tool names alone would still deny the subagent's reply.

## Proposed outcome

- **O1.** With `AGY_CODER=1`, `invoke_subagent` is allowed only when it has exactly one `TypeName` key (any case) whose
  value, case-folded, is `image-generator`. A missing, duplicate or other `TypeName` is denied.
- **O2.** `generate_image` is allowed only with the argument keys `Prompt`, `AspectRatio`, `ImagePaths` and
  `ImageName`. Every `ImagePaths` entry passes the same checks as a write target: absolute, not `%`-encoded, inside
  `AGY_WORKTREE`, not under a protected path (`.git`, `.claude`, `.envrc`, `.direnv`, `.githooks`), and not
  hard-linked. An `ImageName` containing `/`, `..` or NUL is denied.
- **O3.** `send_message` is allowed only with the argument keys `Recipient` and `Message`, even when `Message` names
  the agy brain folder. It writes no file.
- **O4.** Every other tool keeps today's decision, and the `.gemini` rule still applies to every tool except
  `send_message`. `modules/programs/agy-guard-adapter.test.sh` has a positive and a negative case for each rule above,
  and it passes.
- **O5.** After deploy, a live agent-mcp agy `implement` image run puts the image in `changed_files`. A run whose
  `ImagePaths` points outside the worktree is denied by the hook, and the subagent's agy transcript shows the
  guard's reason. If the subagent's calls do not pass through the hook, the work stops and goes back to the owner.

## Affected users and systems

- `modules/programs/agy-guard-adapter.sh` and its test; installed at `/etc/antigravity/hooks/coder-guard` through
  `modules/programs/claude-code-managed.nix`.
- Hosts that run agy as a coder through agent-mcp: p620 and razer. p510 only with the owner's OK.
- The owner's agy guard probe (`agy-guard-probe`), which agent-mcp requires for the installed agy version.

## Constraints

- Deny by default stays: no tool is allowed by name alone.
- The `.gemini` exemption covers `send_message` only, and only with its two known argument keys.
- No change when `AGY_CODER` is unset (everything allowed, as today).
- p510: no build or deploy without the owner's OK. Announce on the agent bus before a deploy.

## Open questions

- Do the subagent's own tool calls pass through this hook with `AGY_CODER=1`? The adapter cannot know; O5's live
  check settles it, and a bypass returns the work to the owner.
- Does the guard probe need a rerun after this change for agy 1.5.27? To be checked in the spec against
  `docs/tooling/agy-coder-guard.md`.
