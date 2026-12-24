---
status: approved
issue: 3888
tiers:
  1: "standard — one new assertion in an existing VM test"
  2: "standard — moves an existing check to an earlier line; the VM test covers every case where a skip would be wrong"
reviewers:
  - codex # plan review
  - codex (diff) # fresh diff review; the manager (Claude Code) implements
files:
  - modules/system/home-manager-boot.nix
  - checks/hm-boot-skip.nix
  - plan/2026-12-24-3888-skip-before-nix-checks.md
dependencies: []
---

# Plan: skip Home Manager at boot before its own Nix checks

## Why

The first change for this issue made Home Manager skip its work at boot when nothing changed. On p620's boot of
2026-12-24 01:01 the skip worked, but login was still allowed only at 19.5 s (target 12 s, 31.2 s before).

The service took 12.1 s of that. Its journal shows where:

- 0 to 1.0 s: the service's own first steps and a login shell.
- 1.0 to 12.1 s: Home Manager's own start-up, which runs `nix-build --expr '{}'`, `nix-env -q` and
  `nix-store --realise` before any activation step. The Nix daemon answers slowly while everything else is starting:
  it logged this service's connections 5 s and 11 s in. The same `nix-build` takes 0.04 s on the running machine.
- 12.1 s: our check runs as an activation step and skips within 5 ms.

## Proposed outcome

- **O1.** After a reboot with nothing changed, p620 allows login within 12 s.
- **O2.** A skipped boot does not start Home Manager's activation, so it runs none of its Nix commands.
- **O3.** Every case that must do the full work still does it: a new generation, a failed or interrupted run, a restart,
  and a run by hand.

## Design

The same check moves from an activation step to the first lines of the generation's `activate` script.

- `home.activation.skipUnchangedAtBoot` is removed. `home.extraBuilderCommands`, a Home Manager option that adds
  commands to the build of the generation, inserts the check directly after the script's first line (`#!`).
- The condition, the message and `exit 0` stay the same: skip only if `INVOCATION_ID` is set and equals the content of
  `$RUNTIME_DIRECTORY/skip`.
- Unchanged: `ExecStartPre` (decides whether to skip), `ExecStartPost` (writes the record), Home Manager's `ExecStart`,
  and the service's place before login. systemd still sees a successful run, which the guarded upgrade needs.

What a skipped boot no longer runs, and why that is safe:

- The three Nix commands, and moving old profile files (`migrateProfile`). They ran in the last complete run of this
  same generation. The skip also requires that `gcroots/current-home` still points to it.
- Activation steps that happened to be ordered before our check. On p620 today that is only
  `nixarchyVoxtypeUnitMigration`, which also ran in that last complete run.

Expected result: about 8.5 s on p620 (the service starts at 7.4 s and the first part takes about 1 s). This is an
estimate from one boot; only a reboot proves it.

Rejected:

- **Our own `ExecStart`.** It would copy Home Manager's private start script, which could then change without us.
- **`ExecCondition`.** Rejected in the first spec: the guarded upgrade would roll back.
- **Letting login start before Home Manager.** Rejected in the first spec: a new generation must finish before login.
- **Making the Nix daemon start faster.** Its slowness comes from everything starting at once, and a skipped boot does
  not need it.

Risk: a mistake here could skip work that is needed, so files in the home directory would stay old. The existing VM test
covers those cases and must pass unchanged apart from the lines named in step 1. A restart of the service always does
the full work.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 After a reboot with nothing changed, p620 allows login within 12 s | `systemd-analyze critical-chain systemd-user-sessions.service` on p620 after a deploy and two reboots, the second with nothing changed | post-merge |
| O2 A skipped boot does not start Home Manager's activation | VM test case (b), new assertion | pre-merge |
| O3 Every case that must do the full work still does it | VM test cases (a) and (c) to the last one | pre-merge |

## Steps

1. `checks/hm-boot-skip.nix`: in case (b), after the unchanged boot, assert that `journalctl -b -u
   home-manager-alice.service` contains `skipped at boot` and does not contain `Starting Home Manager activation`. In
   the `legacy` specialisation, remove the `skipUnchangedAtBoot` override in step 2, because the step no longer exists;
   without its runtime directory that generation can never skip. → verify by
   `nix build .#checks.x86_64-linux.hm-boot-skip`, which must fail in case (b) before step 2.
   Deps: none
   Traps: the test runs only in a disposable VM, never on a host.
   Skills: none
2. `modules/system/home-manager-boot.nix:38-51`: replace the activation step with `home.extraBuilderCommands` that
   inserts the check after line 1 of `$out/activate`, and fails the build if line 1 is not a `#!` line. Update the
   comment. → verify by the same build passing, `bash -n` on p620's generated `activate`, and full builds of p620 and
   razer.
   Deps: 1
   Traps: other Home Manager modules add lines to the same option, so never override it with `mkForce`; p510 is not
   built without the owner's OK.
   Skills: none

## Post-merge

1. Deploy p620 with `just p620`, and razer with `just deploy-via-p620 razer`.
2. The owner reboots p620 twice. The first boot may do the full work; the second must skip. Then run:
   `systemd-analyze critical-chain systemd-user-sessions.service` and
   `journalctl -b -u home-manager-olafkfreund.service | grep skipped`.
3. Record the result on issue 3888 and close it if O1 holds.

## Tests

- `nix build .#checks.x86_64-linux.hm-boot-skip`: passes.
- `just test-host p620` and `just test-host razer`: pass.
- `statix check` and `deadnix` on the two changed files: clean.

## Rollback

Revert the pull request and deploy. The record file keeps its format, so old and new generations understand each other.

## Deviations

- `statix check checks/hm-boot-skip.nix` is not clean: it reports the repeated-keys warning (W20) that is already on
  `main`. Left alone, because this change does not add to it.

## Evidence

- 1: `nix build .#checks.x86_64-linux.hm-boot-skip` → before step 2: exit 1 in case (b), "the skip came after Home Manager's own Nix commands"
- 2: `nix build .#checks.x86_64-linux.hm-boot-skip` → exit 0, all 15 subtests finished
- 2: `bash -n activate` → generated scripts of p620 and razer: exit 0, mode 555, check directly below the `#!` line
- 2: `nix build .#nixosConfigurations.<host>.config.system.build.toplevel` → exit 0 for p620 and razer
- O2: `nix build .#checks.x86_64-linux.hm-boot-skip` → case (b) passes with the new assertion
- O3: `nix build .#checks.x86_64-linux.hm-boot-skip` → case (a) and cases (c) to the last one pass

## Review triage

- codex r1: not obtained (quota_exhausted)
- codex-diff r1: not obtained (quota_exhausted)
