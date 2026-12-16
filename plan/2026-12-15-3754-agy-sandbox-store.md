---
status: draft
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
- **Rejected:** patching agy or wrapping its loader, binding `/nix` from outside, granting `/nix` or `/`, and
  `BypassSandbox`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 On p620, a sandboxed agy `run_command` exits 0, with no `exec /proc/self/exe` error | Post-merge step 2: `agy -p` sandboxed `touch` in a scratch repo, with only the merged settings plus `command(touch)` | post-merge |
| O2 agy's sandbox still can't write to `/nix/store` | Post-merge step 3: sandboxed `touch /nix/store/agy-write-test-3754` fails with `Read-only file system`, and the path is absent | post-merge |
| O3 Existing settings survive the activation, and only the new grant is added | Step 1 check: the built merge on a copy of the live `settings.json` keeps all existing entries and adds only `read_file(/nix/store)` | pre-merge |

## Steps

1. `home/development/antigravity-config.nix`:
   - After `readOnlyRemove` (line 158), add a binding with a one-line comment:

     ```nix
     # agy's sandbox omits its own /nix/store interpreter (antigravity-cli#1753); drop once upstream binds it.
     sandboxReadGrant = [ "read_file(/nix/store)" ];
     ```

   - On line 525, change `readOnlyAllow ++ lib.optional …` to `readOnlyAllow ++ sandboxReadGrant ++ lib.optional …`.
   - Change nothing else.

   **Check:** run `scripts/check-3754.sh`, the plan's test script (see Tests). Do not commit it.
   - It evaluates p620's `home-manager.users.olafkfreund.home.activation.antigravityReadOnlyAllow.data`.
   - It points the settings path at a copy of the live `settings.json`, runs the snippet with `DRY_RUN_CMD=` under
     bash, then diffs `permissions.allow` before and after.
   - Expected: exactly one line added, `read_file(/nix/store)`. Nothing else changes.
   - Red: the same check on `origin/main` adds nothing (empty diff).

   Also run `nix build` of p620's and razer's toplevels (exit 0).

   Deps: none
   Traps: never edit `~/.gemini` files by hand for the check (they sync across hosts), and work on a copy only. No
   `builtins.readFile` of secrets. Bus guard: put prose in files.
   Skills: none

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, then deploy p620 with `just p620` and razer with
   `just deploy-via-p620 razer`. p510 is not deployed without the owner's OK.
2. O1 on p620:
   - Back up `settings.json` and add only `command(touch)` to `permissions.allow`.
   - In a scratch git repo, run:

     ```bash
     agy -p "Run exactly this shell command with your run_command tool, in the sandbox \
     (do not bypass the sandbox): touch <scratch>/ok. Then print RESULT: followed by \
     the exit status or error text." </dev/null
     ```

   - Expected: `RESULT: 0` and the file exists.
   - Restore the backup, then `cmp` it against the live file.
3. O2 on p620, with the same setup: run a sandboxed `touch /nix/store/agy-write-test-3754`. Expected: `Read-only file
   system`, and the path does not exist. Restore and `cmp`.
4. O3 live on p620 and razer: `jq '.permissions.allow' ~/.gemini/antigravity-cli/settings.json` contains
   `read_file(/nix/store)` and every earlier entry.
5. Tick #3754's checklist. Tick #3746 O3, which is the same check as O1, and close both.

## Tests

- `scripts/check-3754.sh`, written in the scratchpad, never committed:
  - evaluate the activation snippet's `data` for p620;
  - `sed` the `settings.json` path to a temp copy;
  - run it under `bash` with `DRY_RUN_CMD=`;
  - `diff <(jq -r '.permissions.allow[]' before) <(jq -r '.permissions.allow[]' after)`.

  Expected: one added line, `read_file(/nix/store)`.
- `nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → exit 0.

## Rollback

Revert the commit and redeploy. The grant stays in the synced `settings.json`, because the merge never removes entries.
To remove it, either put `"read_file(/nix/store)"` in `readOnlyRemove` for one generation, or delete it with `jq` on
one host and let it sync.

## Deviations

None yet.

## Evidence

## Review triage
