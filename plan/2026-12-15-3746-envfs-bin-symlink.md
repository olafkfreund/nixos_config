---
status: draft
issue: 3746
spec: spec/2026-12-15-3746-envfs-bin-symlink.md
tiers:
  1: "heavy — a setuid/device mount option on a system path and a deploy-blocking evaluation; red/green eval checks"
reviewers:
  - "codex (plan) — agent-team plan review (step 1 is heavy)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - modules/programs/claude-code-managed.nix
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
  - On old nixpkgs both are byte-for-byte today's lines.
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
| O2 No /bin mount option or /bin remount is declared once nixpkgs' envfs no longer mounts /bin, and an older nixpkgs is unchanged | on 39b5f66, `fileSystems ? "/bin"` is false and /usr/bin's options hold suid and dev; on a349d4b, both toplevels' drvPaths equal the unmodified module's, evaluated in the same tree | pre-merge |
| O3 agy's terminal sandbox works on p620 after the switch | findmnt shows /usr/bin without nosuid,nodev; a sandboxed agy run_command of true completes with no EPERM or connection reset; a failure goes to #3746 with mountinfo | post-merge |

## Steps

1. `modules/programs/claude-code-managed.nix:1311-1327`: replace the block as decided above.
   - In the `let` at the top of the module's `config`, or inline in the block, bind `binIsLink` and `suidMount`.
   - Rewrite the comment (two layouts, the marker, why `/usr/bin`) in at most five lines.
   - Keep the unit's name, `description` (with "envfs" in place of "envfs /bin"), `after`, `wantedBy` and
     `serviceConfig`, changing only `/bin` to `${suidMount}` in `ExecStart` and the condition.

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
   - **O2, old layout:**
     - Copy the unmodified module out of `origin/main` beside the edited one
       (`git show origin/main:modules/programs/claude-code-managed.nix > /mnt/data/vmtest/ccm-old.nix`).
     - Evaluate p620's and razer's toplevel `drvPath` with
       `--override-input nixpkgs github:nixos/nixpkgs/a349d4b3ce421fa2a68b233bf13609665ebf0884` and nixarchy
       db2ece4d, once with each module. Swap the file in place, staged; the flake sees only tracked files.
     - The two pairs must be equal.
   - The repository's own checks: `nix fmt` on the file, `statix`, `deadnix` and the pre-commit hooks pass.

   Deps: none.
   Traps:
   - A flake sees only tracked and staged files: `git add` before every evaluation.
   - `git checkout -- <path>` restores the index, not the commit: restore the module with
     `git checkout HEAD -- <path>`, or from a copy.
   - `--impure` honours `NIXPKGS_ALLOW_UNFREE`; these evaluations are pure, keep them so.
   - Don't edit tracked files while an evaluation or build runs: it aborts the batch.
   - p510 is not built or deployed.

   Skills: nixos-standards.

## Post-merge

1. Check that no self-hosted runner is busy and nothing is queued, and announce on the agent bus. Then
   `cd ~/.config/nixos && git pull --ff-only && AGENT_BUS_ANNOUNCED=1 just update-commit-deploy p620 nixarchy`
   (O1).
2. On p620, without rebooting:
   - `findmnt -no OPTIONS /usr/bin` shows no `nosuid` or `nodev`;
   - `ls -ld /bin` shows the symlink, or the old mount until the next boot;
   - `systemctl is-active envfs-bin-suid` is `active`, and if not, `systemctl start envfs-bin-suid`.

   Then a sandboxed agy `run_command` of `true` in a scratch directory completes with no `EPERM` and no
   "connection reset by peer" (O3). On failure, post the error and `/proc/self/mountinfo`'s `/bin` and `/usr/bin`
   lines on #3746, and add no workaround.
3. `just update-commit-deploy razer nixarchy` exits 0 (O1).
4. Tick O1 and O3 on #3746 with the command results, then close it.

## Tests

The step's verification list above. Expected: red then green on 39b5f66, equal `drvPath`s on a349d4b, and the
`fileSystems` assertions as listed.

## Rollback

Revert the commit. On p620, `sudo nixos-rebuild switch --rollback`, or pick the previous generation at boot. Not
verified: whether the old generation's `/bin` bind mount comes back over a `/bin` that the new generation already
replaced with a symlink. After a rollback, check `findmnt /bin`. If `/bin` is still a symlink, replace it with an
empty directory and start `bin.mount` before relying on the old generation.

## Deviations

None yet.

## Evidence

## Review triage
