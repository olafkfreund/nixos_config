---
status: approved
issue: 3746
spec: spec/2026-12-15-3746-envfs-bin-symlink.md
tiers:
  1: "heavy — a setuid/device mount option on a system path and a deploy-blocking evaluation; red/green eval checks"
  2: "light — three deleted list entries in two files, checked by evaluating both hosts"
coders:
  2: "codex — the owner asked for codex and agy on this task (2026-12-15); step 2 is independent of step 1's checks"
reviewers:
  - "codex (plan) — agent-team plan review (step 1 is heavy)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
  - "agy (diff) — the owner asked for agy on this task; a second provider's read of the same diff"
files:
  - modules/programs/claude-code-managed.nix
  - home/development/vscode.nix  # step 2: github.copilot and github.copilot-chat, removed in nixpkgs 39b5f66
  - home/desktop/gnome/default.nix  # step 2: gnome-screenshot, removed in nixpkgs 39b5f66
  - plan/2026-12-15-3746-envfs-bin-symlink.md
dependencies: []
---

# Plan: p620 and razer evaluate again now that envfs makes /bin a symlink

The approved spec's decisions:

- **What changes:** one edit, to the #2298 block in `modules/programs/claude-code-managed.nix:1311-1327`.
- **The marker:**
  `binIsLink = (config.systemd.tmpfiles.settings."50-envfs" or { }) ? "/bin"`. It is true only for nixpkgs' new
  envfs module (39b5f66 and later), which makes `/bin` a tmpfiles symlink to `usr/bin` and mounts only `/usr/bin`.
  Measured on p620 on 2026-12-15: `false` on a349d4b, `true` on 39b5f66, with no recursion.
- **The target:** `suidMount = if binIsLink then "/usr/bin" else "/bin"`.
  - `fileSystems.${suidMount}.options` gets `[ "suid" "dev" ]` when envfs is on.
  - The `envfs-bin-suid` oneshot (same name) remounts `${suidMount}`, with
    `ConditionPathIsMountPoint = suidMount`.
  - Its description is `"Remount envfs ${suidMount} without nosuid,nodev for agy's sandbox (#2298)"`, so on old
    nixpkgs it reads exactly as today.
  - On old nixpkgs, the option and the unit are byte-for-byte today's.
- **Why `/usr/bin` on the new layout:** agy's sandbox bind-mounts `/bin`, and mount(2) follows the symlink to
  `/usr/bin`. That mount carries FUSE's locked `nosuid,nodev`, the EPERM of #2298. #2298 tested `suid,dev` on both
  paths, and the sandbox then ran. Harmless: envfs serves symlinks, so suid and dev follow each target's own mount.
- **The comment** above the block explains the two layouts and the marker.
- **Rejected:**
  - deleting the block, which breaks agy's sandbox on the new layout;
  - holding nixpkgs back;
  - a version comparison, which a backport would fool;
  - remounting both paths, which would remount `/usr/bin` twice;
  - changing nixarchy, which sets nothing under `/bin`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 p620 and razer evaluate and build on nixpkgs 39b5f66 or newer, with nixarchy's edge, and just update-commit-deploy succeeds for both | step 1's evaluations and builds of both toplevels on 39b5f66 with nixarchy db2ece4d (red before the edit); the two deploys after merge | post-merge |
| O2 No /bin mount option or /bin remount is declared once nixpkgs' envfs no longer mounts /bin, and an older nixpkgs is unchanged | on 39b5f66, `fileSystems ? "/bin"` is false and /usr/bin's options hold suid and dev; on a349d4b, the unit's drvPath and the /bin and /usr/bin fileSystems entries equal the unmodified module's, for both hosts | pre-merge |
| O3 agy's terminal sandbox works on p620 after the switch | with /bin the symlink (after the switch, or after the next boot if the old mount survives it), /usr/bin is envfs, ro, without nosuid,nodev; a sandboxed agy run_command of true completes with no EPERM or connection reset, and its log shows no BypassSandbox retry; a failure goes to #3746 with mountinfo and O3 stays open | post-merge |

## Steps

1. `modules/programs/claude-code-managed.nix:1311-1327`: replace the block as decided above.
   - In the `let` at the top of the module's `config`, or inline in the block, bind `binIsLink` and `suidMount`.
   - Rewrite the comment (two layouts, the marker, why `/usr/bin`) in at most five lines.
   - Keep the unit's name, `after`, `wantedBy` and `serviceConfig`. In `description`, `ExecStart` and the
     condition, change only the literal `/bin` to `${suidMount}`, so the old layout renders the same text.

   Verify, in this order:
   - **Red** (before the edit): with
     `--override-input nixpkgs github:nixos/nixpkgs/39b5f66b5e5b20ccd09f8bb68dfb44126068fe94` and
     `--override-input nixarchy github:olafkfreund/nixarchy/db2ece4d9612cda28f148ffa88447936141a10fe`, the p620 and
     razer toplevel `drvPath`s fail with the `fileSystems."/bin".fsType` error.
   - **Green:** the same two evaluations print a path. `nix build` both toplevels, with the same overrides,
     `--no-link`.
   - **O2, new layout:** with the same overrides, evaluate p620's `config.fileSystems`:
     - `? "/bin"` is false;
     - `."/usr/bin".options` contains `suid` and `dev`;
     - the unit's `ExecStart` names `/usr/bin`.
   - **O2, old layout:** with
     `--override-input nixpkgs github:nixos/nixpkgs/a349d4b3ce421fa2a68b233bf13609665ebf0884` and nixarchy db2ece4d,
     evaluate for p620 and razer:
     - `config.systemd.units."envfs-bin-suid.service".unit.drvPath`;
     - `builtins.toJSON { inherit (config.fileSystems) "/bin" "/usr/bin"; }`.

     Do it once with the unmodified module (`git show HEAD:modules/programs/claude-code-managed.nix`, copied into
     place) and once with the edited one (kept as `/mnt/data/vmtest/ccm-new.nix` and copied back). Both pairs must be
     equal. Whole toplevels are not compared: `system.configurationRevision` comes from `self.rev` or `self.dirtyRev`
     (`flake.nix:485`), so they differ by the revision alone.
   - The repository's own checks: `nix fmt` on the file, `statix`, `deadnix` and the pre-commit hooks pass.

   Deps: none.
   Traps:
   - The module is tracked, so evaluation sees its working-tree edits with no staging. Keep the edited version in
     `/mnt/data/vmtest/ccm-new.nix` while the unmodified one is in place, and diff it back afterwards.
   - `git checkout -- <path>` restores the index, not the commit: use `git checkout HEAD -- <path>`, or a copy.
   - `--impure` honours `NIXPKGS_ALLOW_UNFREE`; these evaluations are pure, keep them so.
   - Don't edit tracked files while an evaluation or build runs: it aborts the batch.
   - p510 is not built or deployed.

   Skills: nixos-standards.

2. Delete three entries nixpkgs 39b5f66 removed (owner's decision, 2026-12-15):
   - `home/development/vscode.nix:116-117`: `github.copilot` (removed upstream as deprecated) and
     `github.copilot-chat` (nixpkgs: "moved to be part of VS Code"). Copilot then comes from VS Code's built-in chat.
   - `home/desktop/gnome/default.nix:88`: `gnome-screenshot` (nixpkgs: removed in favour of GNOME Shell's own
     screenshots).

   Verify by:
   - before the deletion, with step 1 applied, the p620 and razer toplevels on 39b5f66 fail on `github.copilot` and,
     with that gone, on `gnome-screenshot`;
   - after it, both evaluate on 39b5f66 and on a349d4b, and `nix build` both toplevels on 39b5f66.

   Deps: 1.
   Traps: none beyond step 1's.
   Skills: none.

## Post-merge

1. Check that no self-hosted runner is busy and nothing is queued, and announce on the agent bus. Then
   `cd ~/.config/nixos && git pull --ff-only && AGENT_BUS_ANNOUNCED=1 just update-commit-deploy p620 nixarchy`
   (O1).
2. On p620, without rebooting, record the live layout:
   - `ls -ld /bin` and `findmnt /bin`;
   - `findmnt -no FSTYPE,OPTIONS /usr/bin` must show envfs (FUSE), `ro`, and no `nosuid` or `nodev`.

   The unit already exists and has `RemainAfterExit`, so `active` does not show which path it last remounted. If
   `/usr/bin`'s flags are wrong, run the oneshot again (`systemctl restart envfs-bin-suid`) and check the mount again,
   whatever its state.

   If `/bin` is still the old mount, the live switch did not replace it: record that on #3746. O3 then waits for the
   next boot, with the owner's OK for a p620 reboot, and step 3 below is repeated after it.
3. With `/bin` the symlink: a sandboxed agy `run_command` of `true` in a scratch directory completes with no `EPERM`
   and no "connection reset by peer". agy's log for that run must show the command running in the sandbox, and no
   `BypassSandbox: true` retry (the coder-guard denies one, #2298). On failure, post the error and
   `/proc/self/mountinfo`'s `/bin` and `/usr/bin` lines on #3746, leave O3 open, and add no workaround.
4. `just update-commit-deploy razer nixarchy` exits 0 (O1).
5. Tick O1 and O3 on #3746 with the command results, then close it.

## Tests

The step's verification list above. Expected: red then green on 39b5f66, equal `drvPath`s on a349d4b, and the
`fileSystems` assertions as listed.

## Rollback

Two different things:

- **Source:** reverting the commit alone does not help while the new nixpkgs pin stays, because the original
  evaluation error comes back. A source rollback means reverting this commit *and* the nixpkgs bump in `flake.lock`.
- **The running system:** switch to the previous generation (`sudo nixos-rebuild switch --rollback`, or pick it at
  boot). On the old pin, nixpkgs warns that generating fstab while `/bin` is already a symlink gives a duplicate
  `usr-bin.mount` (old envfs module, line 97). So after the rollback:
  1. If `/bin` is a symlink: remove it, create an empty `/bin` directory, then `systemctl daemon-reload` so the
     fstab generator writes `bin.mount` again.
  2. Start `bin.mount`.
  3. Check that `systemctl cat bin.mount` exists, that `/proc/self/mountinfo` has the `/bin` mount, and that
     `/bin/sh` runs.

## Deviations

- Step 2 was added after approval. Step 1's green evaluation on 39b5f66 then stopped on two more removals in the same
  nixpkgs: `github.copilot`/`github.copilot-chat`, then `gnome-screenshot`. With all three dropped (a probe, restored
  afterwards), both hosts evaluate. The owner chose to fix them in this PR. This changed plan is re-approved before
  the code is committed.

## Evidence

- 1 red: `nix eval` p620, razer toplevels on 39b5f66 → both: `fileSystems."/bin".fsType' … has no value defined`
- 1: with the edit, the same evaluations pass the /bin error (next stop: `github.copilot`, step 2)
- 1: on a349d4b, p620 and razer toplevels evaluate with the edit
- O2: on 39b5f66, `fileSystems ? "/bin"` false, `/usr/bin` has `suid`,`dev`, the oneshot remounts `/usr/bin`
- O2: a349d4b: the envfs-bin-suid unit drvPath and the /bin and /usr/bin entries equal main's module, p620 and razer
- 1: deadnix → 0; statix → only `repeated_keys` on `environment`, also on origin/main's file
- 2: codex run 5535a0b0 (light); diff is the three planned deletions, two files
- 2: p620 and razer toplevels evaluate on 39b5f66 and on a349d4b

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] old-layout comparison could not hold => fixed (description via suidMount; unit compared)
- codex-plan r1 F2 O3 could pass on the old /bin mount or a bypass retry => fixed (needs the symlink; agy log read)
- codex-plan r1 F3 rollback left bin.mount ungenerated => fixed (Rollback: daemon-reload, bin.mount, /bin/sh)
- codex-plan r1 F4 an active unit does not show which path it remounted => fixed (exact /usr/bin flags checked)
- codex-plan r1 F5 staging is unnecessary for a tracked file => fixed (trap rewritten)
