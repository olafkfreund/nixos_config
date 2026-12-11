---
status: approved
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
- **D2.** A function `check_targets` takes over the worktree and per-path checks of the write arm, unchanged:
  `[ -n "${AGY_WORKTREE:-}" ]` (deny `AGY_WORKTREE is not set`), `wt=$(realpath -m ...)` (deny `cannot resolve
  AGY_WORKTREE`), and the whole `while IFS= read -r target ... done` loop (absolute; no `%`; inside the worktree;
  not under `.git`, `.claude`, `.envrc`, `.direnv`, `.githooks`; not `.pre-commit-config.yaml` or `devenv.nix`; not
  hard-linked), with its `shortcut:` symlink-race comment. It reads one path per line from stdin and is called in
  the current shell with `<<<"$targets"`, never in `$(...)` or a pipe, so its `deny` ends the script. The write
  arm keeps its own unknown-path-key deny, its `Path`/`TargetFile` extraction and its `$name without a path` deny,
  then calls `check_targets`.
- **D3.** The three new arms first require that `.toolCall` has the exact key `args` and that its value is an
  object (`.toolCall | has("args") and (.args | type) == "object"`), else deny `<tool> needs an args object`. This
  closes an envelope gap: with `Args` instead of `args`, jq sees `.toolCall.args` as null, so the shared `.gemini`
  and key checks see no strings, while agy's Go decoder would still read it.
- **D4.** `invoke_subagent`: allowed when the args have exactly one key that lowercases to `typename`, its value is
  a string, and that string lowercased is `image-generator`. Otherwise deny `invoke_subagent is allowed only for
  image-generator`. Other args are not checked.
- **D5.** `generate_image`: every arg key, lowercased, is one of `prompt`, `aspectratio`, `imagepaths`,
  `imagename`, else deny. `ImagePaths` (any case): absent, `null` or `[]` means no references; any other non-array
  (`false`, a string, an object) denies. Use `type` checks, not `//` (jq's `false // null` is `null`). Every entry
  must be a string, non-empty, with no newline and no NUL (`explode | any(. == 0)`), and still non-empty after
  `file://` is stripped, all checked in jq before raw output; any failure denies the call. The stripped entries go
  through `check_targets`. `ImageName`, when present, is a string with no `/`, no `..` and no NUL, else deny.
  Reason: reference images are uploaded to Google with the prompt.
- **D6.** `send_message`: the args have exactly the two keys that lowercase to `recipient` and `message`, both
  string values, else deny. The `.gemini` rule (#2291) is skipped for the exact tool name `send_message` only
  (`[ "$name" != send_message ] &&` on that line); the arm's checks run after, so an extra or missing key is still
  denied.
- **D7.** The payload, non-ASCII key and duplicate key checks stay first and cover the new tools. The only change
  to them is D6's `.gemini` line.
- **D8.** No guard probe rerun is required: the gate keys on the agy version (`docs/tooling/agy-coder-guard.md`,
  Known gaps), and none of the probe's checks (`home/development/antigravity-config.nix:355-395`: allowed edit,
  write deny, allowed and denied commands, repository effects, ACP recall) uses the tools or lines this change
  touches. None of them exercises image work either; O5 covers that.
- **D9.** This ships on its own. O5 needs olafkfreund/agent-mcp#105 merged and agent-mcp bumped here, so it is a
  post-merge check after both.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 invoke_subagent allowed only for exactly one TypeName equal to image-generator | agy-guard-adapter.test.sh invoke_subagent cases | pre-merge |
| O2 generate_image allowed only with its four keys and ImagePaths that pass the write-target checks; bad ImageName denied | agy-guard-adapter.test.sh generate_image cases | pre-merge |
| O3 send_message allowed only with Recipient and Message, even naming the agy brain folder | agy-guard-adapter.test.sh send_message cases | pre-merge |
| O4 every other tool keeps its decision; the .gemini rule holds for all other tools; tests pass | full agy-guard-adapter.test.sh, just test-guards, shellcheck, just check-syntax, just test-host p620 | pre-merge |
| O5 after deploy a live agy image run lists the image and a child generate_image with an outside reference is denied by the hook | live agent-mcp agy implement runs on p620 with AGY_GUARD_LOG | post-merge |

## Steps

1. `modules/programs/agy-guard-adapter.test.sh`, before the "Without AGY_CODER" block (around line 160): add the
   cases below with the existing `t` helper and `/tmp/wt` worktree. Reuse the `$hl` temp dir pattern already in
   the file for a hard-linked target inside a worktree. Payloads with duplicate keys are written as raw JSON
   strings, as `jq -n` would merge them.
   - Envelope, for each of the three tools: deny with no `args`, `args: null`, `args: []`, and `Args` in place of
     `args` (for example `{toolCall:{name:"generate_image",Args:{ImagePaths:["/etc/passwd"]}}}`).
   - `invoke_subagent` allow: `{TypeName:"image-generator"}`, `{typename:"Image-Generator",Prompt:"x"}`.
   - `invoke_subagent` deny: `{TypeName:"browser"}`, `{}`, raw `{"TypeName":"image-generator","typeName":"image-generator"}`,
     `{TypeName:["image-generator"]}`, and `{TypeName:"image-generator",Prompt:"read ~/.gemini/x"}` (#2291 holds).
   - `generate_image` allow: `{}`, `{Prompt:"x"}`, `{Prompt:"x",ImagePaths:null}`, `{Prompt:"x",ImagePaths:[]}`,
     `{Prompt:"x",AspectRatio:"1:1",ImageName:"icon",ImagePaths:["/tmp/wt/ref.png","file:///tmp/wt/b.png"]}`,
     `{prompt:"x",imagepaths:["/tmp/wt/ref.png"]}`.
   - `generate_image` deny, `ImagePaths`: `["/etc/passwd"]`, `["/tmp/wt/ok.png","/etc/passwd"]` (second entry bad),
     `["ref.png"]`, `["/tmp/wt/a%2e.png"]`, `["/tmp/wt/.git/x.png"]`, a hard-linked file inside a temp worktree,
     `"/tmp/wt/ref.png"` (string), `false`, `{}`, `[""]`, `["file://"]`, `[1]`, `["/tmp/wt/a\n/etc/passwd"]`,
     `["/tmp/wt/a\u0000b"]`, raw `{"ImagePaths":["/tmp/wt/a.png"],"imagePaths":["/etc/passwd"]}`.
   - `generate_image` deny, other: `ImageName` `"a/b"`, `"..x"`, `"a\u0000b"`, `7`; an extra key
     `OutputPath:"/tmp/wt/o.png"`.
   - `send_message` allow: `{Recipient:"r",Message:"saved /home/u/.gemini/antigravity-cli/brain/s/icon.png"}`,
     `{recipient:"r",message:"m"}`.
   - `send_message` deny: `{Recipient:"r"}`, `{Message:"m"}`, `{Recipient:1,Message:"m"}`,
     `{Recipient:"r",Message:["m"]}`, `{Recipient:"r",Message:"m",Path:"/tmp/wt/x"}`,
     `{Recipient:"r",Message:"~/.gemini/x",Path:"/home/u/.gemini/settings.json"}`, raw
     `{"Recipient":"r","Message":"m","message":"m"}`.
   - Still denied: `write_to_file` with `TargetFile` `/tmp/wt/.gemini/settings.json` (#2291).
   - Without `AGY_CODER`: `invoke_subagent` with `TypeName:"browser"` is allowed.
   → verify by `bash modules/programs/agy-guard-adapter.test.sh`: the new allow cases fail against today's adapter
   (the red run, recorded as `- 2 red:`); every earlier case still passes.
   Deps: none
   Traps: work only in `~/.config/nixos-3602` (the shared checkout stays on `main`); keep each payload on one `t`
   line with a short comment, as the file does.

2. `modules/programs/agy-guard-adapter.sh`: D2 (lines 75 and 84-115 into `check_targets`, defined after `allow()`;
   the write arm keeps lines 76-83), D6's `.gemini` line (line 51), and D3-D6 as three new arms before `*)`. jq
   stays the only parser; keys are compared with `ascii_downcase`, as the write arm does.
   → verify by `bash modules/programs/agy-guard-adapter.test.sh` (all pass), `shellcheck` on the adapter with the
   `@jq@`, `@realpath@`, `@stat@` and `@guard@` placeholders substituted as the test does (clean), `just
   test-guards` (all pass), `just check-syntax` (passes) and `just test-host p620` (builds).
   Deps: 1
   Traps: the adapter must always print exactly one JSON object; `deny` exits, so `check_targets` must run in the
   current shell (`<<<`). Do not use jq's `//` to default `ImagePaths`. Never run agy from this step.

3. `docs/tooling/agy-coder-guard.md`: three rows in the tool table (lines 21-26) for `invoke_subagent`,
   `generate_image` and `send_message`; under "Denied for every tool", the `send_message` exception to the
   `.gemini` rule and the `args` object requirement for the image tools; a history line
   `- #3602: image work (image-generator subagent).`
   → verify by `bash modules/programs/agy-guard-adapter.test.sh` and a read of the rendered table.
   Deps: 2
   Traps: keep the table columns aligned as the file does (prettier runs in pre-commit).

## Post-merge

1. `just validate` and `just test-host razer`.
2. Announce on `#agents:freundcloud.org.uk`, then deploy p620 and razer and check `systemctl --failed` shows 0.
   p510 only after the owner's OK, announced the same way.
3. O5, after olafkfreund/agent-mcp#105 is merged and agent-mcp is bumped in this repo and deployed on p620, with
   `AGY_GUARD_LOG` set to a new file for the agent-mcp server's agy runs (export it for that session; it is read by
   the adapter, `modules/programs/agy-guard-adapter.sh:24`):
   - a run asking for a small image lists `agy-images/<name>` in `changed_files`, and the log has
     `invoke_subagent allow` and `generate_image allow`;
   - a second run told to use a new `mktemp` file outside the worktree as its reference image shows
     `generate_image deny ...may only write inside` in the log and the guard's reason in the subagent's agy
     transcript.
   - If no `generate_image` line appears in either run, O5 stays open: report to the owner. If the second run
     produces an image that used the outside file with no deny, the child bypasses the hook: revert the
     `invoke_subagent` arm, deploy, and report to the owner.
4. Tick O5 on #3602 with the run ids and the log lines, and close it.

## Tests

- `bash modules/programs/agy-guard-adapter.test.sh` → `agy guard adapter: all cases pass`.
- `just test-guards` → exit 0.
- `shellcheck` on the substituted adapter → no findings.
- `just check-syntax` → passes; `just test-host p620` → builds.

## Rollback

Revert the merge commit and redeploy the hosts. With the old adapter the image tools are denied again, as before;
nothing else depends on this change.

## Deviations

None yet.

## Evidence

- 1: modules/programs/agy-guard-adapter.test.sh
- 2: `bash modules/programs/agy-guard-adapter.test.sh` → agy guard adapter: all cases pass
- 2: `just test-guards` → exit 0
- 2: `sed -e s#@jq@#jq#g -e s#@realpath@#realpath#g -e s#@stat@#stat#g -e s#@guard@#true# modules/programs/agy-guard-adapter.sh > a.sh && shellcheck -s bash a.sh` → exit 0, no findings
- 2: `just check-syntax` → All Nix files have valid syntax
- 2: `nix build .#nixosConfigurations.p620.config.system.build.toplevel --no-link` → exit 0
- 2 red: `bash modules/programs/agy-guard-adapter.test.sh` → exit 1, 11 FAIL got=deny want=allow
- 3: docs/tooling/agy-coder-guard.md
- O1: `bash modules/programs/agy-guard-adapter.test.sh` → all cases pass (invoke_subagent cases)
- O2: `bash modules/programs/agy-guard-adapter.test.sh` → all cases pass (generate_image cases)
- O3: `bash modules/programs/agy-guard-adapter.test.sh` → all cases pass (send_message cases)
- O4: `just test-guards` → exit 0

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] O5 could close without proving the child call was fenced => fixed (170fade4e)
- codex-plan r1 F2 [blocker] image arms accept a missing args object; Args hides strings => fixed (170fade4e)
- codex-plan r1 F3 ImagePaths cases too thin (multi, NUL, newline, false, dup keys) => fixed (170fade4e)
- codex-plan r1 F4 step 2 moved write-only lines into the helper => fixed (86405057c)
- codex-plan r1 F5 send_message and ImageName lack discriminating cases => fixed (170fade4e)
- codex-plan r1 F6 p620 build pre-merge but scheduled post-merge => fixed (170fade4e)
- agy-diff r1: not obtained (denied_actions: run_command denied in the read-only review)
- agy-diff r2: 1 finding
- agy-diff r2 F1 shellcheck required by step 2 and O4 but missing from Evidence => fixed (e252c62c1)
