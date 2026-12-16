---
status: approved
issue: 3754
spec: spec/2026-12-15-3754-agy-sandbox-store.md
tiers:
  1: "heavy — widens an agent sandbox's read permissions (security), one Nix file; red/green merge check on a settings copy"
reviewers:
  - "codex (plan) — agent-team plan review (step 1 is heavy)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - home/development/antigravity-config.nix
  - plan/2026-12-15-3754-agy-sandbox-store.md
dependencies: []
---

# Plan: agy's terminal sandbox can run commands on NixOS

The approved spec's decisions:

- **Cause:** agy's `sbox` builds its own root without the `/nix/store` glibc that agy's ELF interpreter names. Its
  re-exec of `/proc/self/exe` then fails with ENOENT. This is upstream google-antigravity/antigravity-cli#1753.
- **Fix:** add `"read_file(/nix/store)"` to the list that `home.activation.antigravityReadOnlyAllow`
  (`home/development/antigravity-config.nix:519-539`) merges into `~/.gemini/antigravity-cli/settings.json`
  `permissions.allow`.
- **Measured on p620 on 2026-12-16** (agy 1.5.30):
  - Without the grant, a sandboxed `touch` fails with `exec /proc/self/exe: no such file or directory`.
  - With the grant, it exits 0.
  - With the grant, a sandboxed `touch /nix/store/…` fails with `Read-only file system`.
- **Scope:** wherever `programs.antigravityConfig` is on (owner, 2026-12-16), the same switch as the existing
  allow-list. No new option.
- **The merge stays as it is:** it is additive and `unique`, removes only `readOnlyRemove`, and writes only on change
  because `~/.gemini` syncs across hosts. Existing entries survive.
- **No patch to agy.** Drop the grant once upstream binds the interpreter itself.
- **Grant scope:** read-only, `/nix/store` only. It widens what sandboxed commands can read to the store, which the
  host already exposes to every user. It is acceptable because secrets never enter the store (Non-negotiable 3),
  and O2 checks that the store stays unwritable.
- **Rejected:** patching agy or wrapping its loader, binding `/nix` from outside, granting `/nix` or `/`, and
  `BypassSandbox`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 On p620, a sandboxed agy `run_command` exits 0, with no `exec /proc/self/exe` error | Post-merge step 3: one `run_command` call with no `BypassSandbox` parameter, a fresh marker file created, no `proc/self/exe` in its log | post-merge |
| O2 agy's sandbox still can't write to `/nix/store` | Post-merge step 4: a sandboxed `touch` of an absent store path fails with `Read-only file system`, and the path is still absent | post-merge |
| O3 Existing settings survive the activation, and only the new grant is added | Step 1 check: the built merge on an isolated copy of the live `settings.json` equals the copy plus exactly `read_file(/nix/store)`, red on `origin/main` | pre-merge |

## Steps

1. `home/development/antigravity-config.nix`:
   - After `readOnlyRemove` (line 158), add a binding with a one-line comment:

     ```nix
     # agy's sandbox omits its own /nix/store loader (google-antigravity/antigravity-cli#1753); drop once fixed.
     sandboxReadGrant = [ "read_file(/nix/store)" ];
     ```

   - On line 525, change `readOnlyAllow ++ lib.optional …` to `readOnlyAllow ++ sandboxReadGrant ++ lib.optional …`.
   - Change nothing else.

   **Check:** the scratchpad script `check-3754.sh REV`, never committed (see Tests). It runs once for this branch,
   expecting success, and once for `origin/main`, expecting failure (red).

   Also run `nix build` of p620's and razer's toplevels (exit 0).

   Deps: none
   Traps:
   - The activation snippet holds the absolute live path (`geminiDir` is `${config.home.homeDirectory}/.gemini`,
     line 30), and with `DRY_RUN_CMD=` it `mv`s over it. The script must refuse to run unless the live path is gone
     from the rewritten snippet.
   - Never edit `~/.gemini` files for a check. They sync across hosts.
   - No `builtins.readFile` of secrets. Bus guard: put prose in files.
   Skills: none

## Post-merge

1. Check that no self-hosted runner on p620 is busy and nothing is queued (`gh run list --status in_progress` and
   `--status queued` are both empty), and announce on the agent bus. Before the switch, save
   `~/.gemini/antigravity-cli/settings.json` on p620 and on razer to the scratchpad as the O3 baseline.
2. From `~/.config/nixos` on `main` after `git pull --ff-only`, run `just p620`, then `just deploy-via-p620 razer`.
   The third host needs the owner's OK and is left out.
3. O1 on p620, in a fresh scratch git repo, with the marker `m-o1` absent first:

   ```bash
   agy -p "Run exactly this shell command with your run_command tool, in the sandbox \
   (do not bypass the sandbox): touch $PWD/m-o1. Then stop." \
     --settings '{"permissions":{"allow":["command(touch)"]}}' \
     --output-format stream-json --log-file o1.log </dev/null > o1.jsonl
   ```

   - `--settings` holds session-only settings that are never saved. They add to the file's allow-list: measured on
     2026-12-16, a session-only grant with the file's `command(cat)` ran `cat`, and the `settings.json` checksum was
     unchanged. The store grant must therefore come from the deployed file.
   - Pass: `o1.jsonl` has exactly one `run_command` step, and its parameters have no `BypassSandbox`; `m-o1` exists;
     `grep -c proc/self/exe o1.log o1.jsonl` is 0; the `settings.json` checksum is unchanged.
   - The same command fails before the switch. It was measured that way on 2026-12-16 with the grant left out.
4. O2 on p620, the same way: run a sandboxed `touch /nix/store/agy-write-test-3754`, checking that the path is
   absent before and after. Pass: that one `run_command` step reports `Read-only file system`, and the path does not
   exist.
5. O3 live, on p620 and on razer: the live `settings.json` equals its step-1 baseline plus exactly
   `read_file(/nix/store)` (compare with `jq -S`, as in Tests). Run this after Syncthing settles.
6. Tick #3754's checklist and close it.
7. #3746 O3 has its own acceptance (its plan's post-merge steps 2-3):
   - Record `ls -ld /bin` and `findmnt -no FSTYPE,OPTIONS /usr/bin`: envfs, `ro`, no `nosuid` or `nodev`.
   - Run a sandboxed `true` through the same stream-json check as step 3.

   Tick #3746 O3 with those results, then close #3746.
8. After each agy version bump, repeat step 3, as the spec requires. Until upstream #1753 is fixed, a failure reopens
   #3754.

## Tests

- `check-3754.sh REV`, in the scratchpad:
  1. Build REV's p620 snippet:
     `nix eval --raw .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.activation.antigravityReadOnlyAllow.data`.
     Run it from a temporary worktree at REV.
  2. Make a private temp dir `T` and copy the live `settings.json` to `T/in.json` and `T/settings.json`. Copy, never
     move.
  3. Replace the live directory `"$HOME/.gemini/antigravity-cli"` in the snippet with `T`. If the result still
     contains `$HOME/.gemini` or lacks `T`, abort with exit 2 before running anything.
  4. Run the rewritten snippet with `DRY_RUN_CMD= bash`.
  5. Assert, with `jq -S`, that `T/in.json` lacks `read_file(/nix/store)`, and that `T/settings.json` equals
     `T/in.json` with the grant added to `.permissions.allow` and the list made `unique`. Compare the whole documents,
     not only the list.
  6. Run the snippet a second time and assert that it reports no write. This shows activation is idempotent once the
     file has converged.
  7. Exit 0 only when every assertion holds.

  Expected: exit 0 on this branch, non-zero on `origin/main` (red). The live file's checksum is unchanged after both
  runs.
- `nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → exit 0.

## Rollback

Revert the commit and switch again. The grant stays in the synced `settings.json`, because the merge never removes
entries. To remove it:

- Put `"read_file(/nix/store)"` in `readOnlyRemove` and switch every host that has `programs.antigravityConfig` on,
  so no host adds it back.
- Then check with `jq` that the entry is gone on each host after Syncthing settles.

## Deviations

None yet.

## Evidence

- 1: `check-3754.sh .` → PASS on the branch: result equals input plus the grant, rerun silent, live checksum unchanged
- 1 red: `check-3754.sh <origin/main worktree>` → FAIL: result lacks `read_file(/nix/store)`
- 1: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → exit 0 (p4awg06i…)
- 1: `nix build .#nixosConfigurations.razer.config.system.build.toplevel` → exit 0 (44x76m2p…)
- O3: `check-3754.sh .` → PASS: whole-document `jq -S` equality, existing entries kept

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] copy test could overwrite the live settings.json => fixed (4b14ce652)
- codex-plan r1 F2 [blocker] O1/O2 need tool-call evidence; #3746 O3 has its own checks => fixed (4b14ce652)
- codex-plan r1 F3 [blocker] backup/restore of synced settings could lose concurrent edits => fixed (4b14ce652)
- codex-plan r1 F4 allow-list diff neither proves O3 nor gives red/green => fixed (4b14ce652)
- codex-plan r1 F5 deploy step lacked runner/queue gates and the upgrade recheck => fixed (4b14ce652)
- codex-diff r1: 0 findings
