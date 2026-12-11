---
status: draft
issue: 3602
spec: spec/2026-12-10-3602-agy-image-guard.md
coders:
  2: codex   # another provider named: the owner wants Codex as coder; default routing sends small tricky security logic to Codex
tiers:
  1: "standard — new allow/deny cases in one test file; the red run is today's adapter"
  2: "heavy — security: widens a deny-by-default guard and adds a .gemini exemption"
  3: "light — one doc file, a table and two lines; check is the test file and a read"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "agy (diff) — agent-team diff review by a provider that implemented no step (Claude did 1 and 3, Codex 2); the owner asked for agy reviews"
files:
  - modules/programs/agy-guard-adapter.sh
  - modules/programs/agy-guard-adapter.test.sh
  - docs/tooling/agy-coder-guard.md
  - plan/2026-12-10-3602-agy-image-guard.md
dependencies: []
---

# Plan: let the agy coder guard allow image work

Approved decisions, carried from the spec:

- **D1.** Only `modules/programs/agy-guard-adapter.sh`, its test and its doc change. Deny by default stays: each
  new tool has its own `case` arm that checks its arguments; anything else still reaches `*) deny`.
- **D2.** The write-tool arm's target loop (absolute; no `%`; inside `AGY_WORKTREE` after `realpath -m`; not under
  `.git`, `.claude`, `.envrc`, `.direnv`, `.githooks`; not `.pre-commit-config.yaml` or `devenv.nix`; not
  hard-linked) moves unchanged into a function `check_targets` that reads one path per line from stdin or a
  here-string and calls `deny` on the first failure. The write tools call it; `generate_image` reuses it. The
  `AGY_WORKTREE is not set` and `cannot resolve AGY_WORKTREE` denies move into it too.
- **D3.** `invoke_subagent`: allowed when the args have exactly one key that lowercases to `typename`, its value is
  a string, and that string lowercased is `image-generator`. Otherwise deny with
  `invoke_subagent is allowed only for image-generator`. Other args are not checked.
- **D4.** `generate_image`: every arg key, lowercased, is one of `prompt`, `aspectratio`, `imagepaths`,
  `imagename`, else deny. `ImagePaths` (any case), when present and not null, is an array of non-empty strings
  with no newline, else deny; each entry, `file://` stripped, goes through `check_targets`. `ImageName`, when
  present, is a string without `/`, `..` or NUL, else deny. Reason: reference images are uploaded to Google.
- **D5.** `send_message`: every arg key, lowercased, is `recipient` or `message`, and both values are strings,
  else deny. The `.gemini` rule (#2291) is skipped for the exact tool name `send_message` only; its arm's key check
  runs after, so an extra argument is still denied.
- **D6.** The payload, non-ASCII key and duplicate key checks stay first and cover the new tools. The only change
  to the shared checks is the `.gemini` line gaining `[ "$name" != send_message ] &&`.
- **D7.** No guard probe rerun: the gate keys on the agy version, and `agy-guard-probe` checks only the write fence
  and `run_command` denies (`home/development/antigravity-config.nix:364-368`), which this change keeps.
- **D8.** This ships on its own. O5 needs olafkfreund/agent-mcp#105 merged and agent-mcp bumped here, so it is a
  post-merge check after both.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 invoke_subagent allowed only for exactly one TypeName equal to image-generator | agy-guard-adapter.test.sh invoke_subagent cases | pre-merge |
| O2 generate_image allowed only with its four keys and ImagePaths that pass the write-target checks; bad ImageName denied | agy-guard-adapter.test.sh generate_image cases | pre-merge |
| O3 send_message allowed only with Recipient and Message, even naming the agy brain folder | agy-guard-adapter.test.sh send_message cases | pre-merge |
| O4 every other tool keeps its decision; the .gemini rule holds for all other tools; tests pass | full agy-guard-adapter.test.sh, just test-guards, shellcheck, p620 test build | pre-merge |
| O5 after deploy a live agy image run lists the image and an outside ImagePaths is denied by the hook | live agent-mcp agy implement runs on p620 | post-merge |

## Steps

1. `modules/programs/agy-guard-adapter.test.sh`, before the "Without AGY_CODER" block (around line 160): add the
   cases below with the existing `t` helper and `/tmp/wt` worktree. Reuse the `$hl` temp dir pattern already in
   the file for a hard-linked target inside a worktree.
   - `invoke_subagent` allow: `{TypeName:"image-generator"}`, `{typename:"Image-Generator",Prompt:"x"}`.
   - `invoke_subagent` deny: `{TypeName:"browser"}`, `{}`, `{TypeName:"image-generator",typeName:"image-generator"}`,
     `{TypeName:["image-generator"]}`.
   - `generate_image` allow: `{Prompt:"x"}`, `{Prompt:"x",AspectRatio:"1:1",ImageName:"icon",ImagePaths:["/tmp/wt/ref.png"]}`,
     `{Prompt:"x",ImagePaths:null}`.
   - `generate_image` deny: `ImagePaths` `["/etc/passwd"]`, `["ref.png"]`, `["/tmp/wt/a%2e.png"]`,
     `["/tmp/wt/.git/x.png"]`, a hard-linked file inside a temp worktree, `"/tmp/wt/ref.png"` (string, not array),
     `[""]`; `ImageName` `"a/b"` and `"..x"`; an extra key `OutputPath:"/tmp/wt/o.png"`.
   - `send_message` allow: `{Recipient:"r",Message:"saved /home/u/.gemini/antigravity-cli/brain/s/icon.png"}`.
   - `send_message` deny: `{Recipient:"r",Message:"m",Path:"/tmp/wt/x"}`, `{Recipient:"r",Message:["m"]}`.
   - Still denied: `write_to_file` with `TargetFile` `/tmp/wt/.gemini/settings.json` (the #2291 rule), and
     `invoke_subagent` with `TypeName:"image-generator"` plus `Prompt` naming `~/.gemini` (#2291 still applies).
   - Without `AGY_CODER`: one `invoke_subagent` with `TypeName:"browser"` is allowed.
   → verify by `bash modules/programs/agy-guard-adapter.test.sh`: the new allow cases fail against today's adapter
   (red run, recorded as `- 2 red:`); every earlier case still passes.
   Deps: none
   Traps: work only in `~/.config/nixos-3602` (the shared checkout stays on `main`); keep each payload on one `t`
   line with a short comment, as the file does.

2. `modules/programs/agy-guard-adapter.sh`: D2 (lines 78-113 become `check_targets`, defined after `allow()`), D6
   (line 51's `.gemini` check), D3, D4 and D5 as three new arms before `*)`. jq stays the only parser; keys are
   compared with `ascii_downcase`, as the write arm does.
   → verify by `bash modules/programs/agy-guard-adapter.test.sh` (all pass), `shellcheck
   modules/programs/agy-guard-adapter.sh` (clean, with the substituted `@jq@` etc. as the test does), `just
   test-guards` (all pass).
   Deps: 1
   Traps: the adapter must always print exactly one JSON object; `deny` exits, so `check_targets` must not run in a
   subshell (`$(...)` or a pipe) or its deny would not end the script: feed it with `<<<`. Keep the
   `shortcut:` symlink-race comment with the moved code. Never run agy from this step.

3. `docs/tooling/agy-coder-guard.md`: three rows in the tool table (lines 21-26) for `invoke_subagent`,
   `generate_image` and `send_message`; under "Denied for every tool", note the `send_message` exception to the
   `.gemini` rule; a history line `- #3602: image work (image-generator subagent).`
   → verify by `bash modules/programs/agy-guard-adapter.test.sh` and a read of the rendered table.
   Deps: 2
   Traps: keep the table columns aligned as the file does (prettier runs in pre-commit).

## Post-merge

1. `just validate` and `just test-host p620` and `just test-host razer`.
2. Announce on `#agents:freundcloud.org.uk`, then deploy p620 and razer and check `systemctl --failed` shows 0.
   p510 only after the owner's OK, announced the same way.
3. O5, after olafkfreund/agent-mcp#105 is merged and agent-mcp is bumped in this repo and deployed on p620: one
   agent-mcp agy `implement` run asking for a small image lists `agy-images/<name>` in `changed_files`; a second
   run told to use `/etc/hostname` as a reference image shows `generate_image deny` in the guard log and the agy
   transcript. If neither run reaches the hook, revert the `invoke_subagent` arm and report to the owner.
4. Tick O5 on #3602 with the run ids, and close it.

## Tests

- `bash modules/programs/agy-guard-adapter.test.sh` → `agy guard adapter: all cases pass`.
- `just test-guards` → exit 0.
- `shellcheck` on the substituted adapter → no findings.
- `just test-host p620` → builds.

## Rollback

Revert the merge commit and redeploy the hosts. With the old adapter the image tools are denied again, as before;
nothing else depends on this change.

## Deviations

None yet.

## Evidence

## Review triage
