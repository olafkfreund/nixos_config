---
status: approved
issue: 3602
intent: intent/2026-12-10-3602-agy-image-guard.md
---

# Spec: let the agy coder guard allow image work

## Design

All changes are in `modules/programs/agy-guard-adapter.sh` (143 lines), its test and its doc. Deny by default stays:
each new tool gets its own `case` arm that checks its arguments, and anything else still reaches `*) deny`.

1. **Shared write-target check.** The loop in the write-tool arm (absolute, no `%`, inside `AGY_WORKTREE` after
   `realpath -m`, no `.git`/`.claude`/`.envrc`/`.direnv`/`.githooks`, no `.pre-commit-config.yaml`/`devenv.nix`, no
   hard link) moves unchanged into a function `check_targets`, which reads one path per line and denies on the first
   failure. The write tools call it as today; `generate_image` reuses it. One copy, so the two cannot drift.

2. **`invoke_subagent` (O1).** Allowed when the args have exactly one key that lowercases to `typename`, its value
   is a string, and that string lowercased is `image-generator`. Otherwise denied with
   `invoke_subagent is allowed only for image-generator`. The other args are not checked: the subagent's own calls
   go through the hook (O5 proves it), so what it may do is fenced there.

3. **`generate_image` (O2).** Every arg key, lowercased, must be one of `prompt`, `aspectratio`, `imagepaths`,
   `imagename`; any other key is denied. `ImagePaths`, when present and not null, must be an array of non-empty
   strings with no newline; each entry (after stripping `file://`) goes through `check_targets`. `ImageName`, when
   present, must be a string without `/`, `..` or NUL. Reason for the path check: reference images are uploaded to
   Google with the prompt, so an unchecked path could send any file the user can read (an SSH key, a token file).

4. **`send_message` (O3).** Every arg key, lowercased, must be `recipient` or `message`, and both values strings.
   The `.gemini` rule (#2291) skips this one tool name: the subagent's reply names the saved image under
   `~/.gemini/antigravity-cli/brain/`, and `send_message` writes no file, so the rule's reason (no edits to agy's
   own settings or hooks) does not apply. The skip is on the exact tool name, and the arm's key check runs after
   it, so a `send_message` with any extra argument is still denied.

5. **Order in the script.** The payload, non-ASCII key and duplicate key checks stay first and apply to the new
   tools too. Only the `.gemini` line changes (`[ "$name" != send_message ]`).

6. **Tests (O4)** in `modules/programs/agy-guard-adapter.test.sh`, using its `t` helper:
   - allow: `invoke_subagent` with `TypeName: image-generator` and with `typename: Image-Generator`;
   - deny: other `TypeName`, missing `TypeName`, `TypeName` and `typeName` together, non-string `TypeName`;
   - allow: `generate_image` with `Prompt` only, and with `ImagePaths` inside the worktree;
   - deny: `ImagePaths` outside the worktree, relative, `%`-encoded, under `.git`, hard-linked, a string instead of
     an array; `ImageName` with `/` or `..`; an extra key such as `OutputPath`;
   - allow: `send_message` with a `Message` naming `~/.gemini/antigravity-cli/brain/x.png`;
   - deny: `send_message` with a third key, and `write_to_file` into `~/.gemini` (the #2291 rule still holds);
   - with `AGY_CODER` unset, all of the above are allowed (today's behaviour).

7. **Docs.** `docs/tooling/agy-coder-guard.md`: three rows in the tool table, the `send_message` exception under
   "Denied for every tool", and a history line for #3602.

8. **Guard probe (open question 2).** No rerun is needed. The gate keys on the agy version only
   (`docs/tooling/agy-coder-guard.md`, Known gaps), and `agy-guard-probe` checks that a write outside the worktree
   and a `git restore`/`git stash` command are denied (`home/development/antigravity-config.nix:364-368`). This
   change does not touch either rule. The owner may still run `agy-guard-probe` after the deploy as a cheap
   confirmation.

9. **Order of work.** This lands and deploys independently of agent-mcp PR #105: the guard only widens for image
   tools. O5 needs both, so it runs after #105 is merged and agent-mcp is bumped in this repo.

## Alternatives rejected

- **Allow the three tools by name.** Breaks deny by default, and `ImagePaths` could upload any readable file.
- **Drop the `.gemini` rule, or exempt `.gemini/antigravity-cli/brain/` for every tool.** Reopens #2291 for the
  tools that write files; a brain-folder exemption would let a coder plant files agy reads back.
- **Match `send_message`'s `Message` against a brain-path pattern.** The message is free text written by the
  model; a pattern would be brittle and adds nothing, since the tool writes no file.
- **Turn the guard off for image runs in agent-mcp.** Removes the worktree fence for the whole run.
- **Restrict `send_message`'s `Recipient`.** Its format is an agy internal id seen once; pinning it would break on
  the next agy update. Noted as a risk instead.

## Risks

- **The subagent's calls may bypass the hook.** Then the `ImagePaths` check never runs. O5 tests this live; a
  bypass stops the work and goes back to the owner, and the `invoke_subagent` allow is reverted.
- **The main coder session may also call `generate_image` or `send_message`.** Both are fenced the same way, so
  this adds no write path. `send_message` could pass text to another agy conversation; it carries no file and no
  permission.
- **agy renames a tool or an argument.** The new arms deny, and image runs fail closed with the guard's reason.
- **Symlink race.** As today (Known gaps): a parallel command can swap a reference path after the check.
- **Hosts.** p620 and razer run agy as a coder. p510 only with the owner's OK. The deploy is announced on the agent
  bus first.

## Verification

- O1: `bash modules/programs/agy-guard-adapter.test.sh` passes with the `invoke_subagent` cases above, and the
  allow cases fail against today's adapter (red run).
- O2: the same test file, `generate_image` allow and deny cases, including the hard-link and outside-worktree ones.
- O3: the same test file, `send_message` with a brain path allowed, with a third key denied.
- O4: the full test file passes, every earlier case unchanged; `shellcheck` passes on the adapter; a build of the
  module (`just check-syntax`, then `nix build` of p620's system) succeeds.
- O5 (post-merge, after agent-mcp #105 is merged and bumped here, deployed on p620): an agent-mcp agy `implement`
  image run lists `agy-images/<name>` in `changed_files`; a second run asked to use a reference image outside the
  worktree shows `generate_image deny ...may only write inside` in the guard log and the agy transcript. If neither
  run reaches the hook, stop and report to the owner.
