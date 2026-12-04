---
status: draft
issue: 3440
spec: spec/2026-12-04-3440-agy-probe-after-update.md
tiers:
  1: "heavy — automates a security gate (#2453) and adds an activation step on every host deploy; red check: the logic test fails before the script exists"
  2: "light — docs and one AGENTS.md list entry, checked by markdownlint"
reviewers:
  - codex (plan)  # step 1 is heavy, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-04-3440-agy-probe-after-update.md
  - home/development/agy-guard-probe-auto.sh  # the unit and activation logic, testable alone
  - home/development/agy-guard-probe-auto.test.sh  # logic test with stubs
  - home/development/antigravity-config.nix
  - Justfile  # the test joins test-guards
  - docs/tooling/agy-coder-guard.md
  - docs/ai/agy.md
  - AGENTS.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: run the agy guard probe automatically after an agy update

The manager does both steps, in order, in one session. They are small, so nothing is handed off and `coders:` is empty.

## Approved decisions (from the intent and spec)

- **The probe and its gate are unchanged.** `agy-guard-probe` runs as it does by hand. Only the trigger is new.
- **A user unit runs it,** `agy-guard-probe-auto.service`. It is a oneshot with no `WantedBy` and no timer, so it runs only when started.
- **When a deploy activates,** a Home Manager entry placed after `reloadSystemd` starts it with `systemctl --user start --no-block`. It ends in `|| true`, and does so only when the installed agy version differs from both the probed stamp and the attempted stamp.
- **One try per version:** the unit writes `~/.cache/agy-implement/auto-attempted` before probing. A failure is never retried automatically. The manual `agy-guard-probe` stays as the fallback, and deleting `auto-attempted` allows one more automatic try.
- **After the probe passes,** `agent-mcp doctor --probe --backend agy` runs. This happens only where agent-mcp is installed (`dev.enable && dev.agentMcp`). `doctor` exits 1 when any check fails (`commands.js:68`), so its exit status decides the unit's result.
- **Hardening:** `NoNewPrivileges`, `PrivateTmp`, `ProtectSystem = "strict"`, `ReadWritePaths = [ "%h" "%t" ]` and `TimeoutStartSec = "15min"`. There is no `DynamicUser` and no `ProtectHome`: the unit uses the owner's agy and gh logins in `$HOME`. This exception is recorded in AGENTS.md rule 2.
- **No API key** (#1831), no retry loop, and a deploy never waits for or fails on the probe.

## Steps

1. **Script, unit and activation.**
   - **New `home/development/agy-guard-probe-auto.sh`,** with one argument:
     - `check`: print `start` if `agy --version` (10 s timeout) is non-empty and differs from the version in `$XDG_CACHE_HOME/agy-implement/probed` (stripped of `acp2`) and from `auto-attempted`. Otherwise print `skip`.
     - `run`:
       - exit 0 if already probed;
       - otherwise write `auto-attempted` and run `agy-guard-probe` (exit 1 if it fails);
       - then, if `AGY_PROBE_DOCTOR=1`, run `agent-mcp doctor --probe --backend agy` and exit with its status.
     - It calls `agy`, `agy-guard-probe` and `agent-mcp` by name, so the test can stub them on `PATH`.
     - `XDG_CACHE_HOME` defaults to `$HOME/.cache`.
   - **New `home/development/agy-guard-probe-auto.test.sh`.** Stubs on a temporary `PATH`, and a temporary `XDG_CACHE_HOME`. Cases:
     1. stamp equals the version: `check` prints `skip`, and `run` calls nothing;
     2. `auto-attempted` equals the version: `check` prints `skip`;
     3. a new version: `check` prints `start`;
     4. `run` with a new version: `auto-attempted` is written before the probe stub runs (the stub records whether the file exists);
     5. the probe fails: `run` exits 1 and `doctor` is not called;
     6. the probe passes with `AGY_PROBE_DOCTOR=1`: `doctor` is called and its exit 1 becomes `run`'s exit 1;
     7. empty `agy --version`: `check` prints `skip`.
   - **`home/development/antigravity-config.nix`, in `bridge`:**
     - `autoProbe = pkgs.writeShellApplication { name = "agy-guard-probe-auto"; runtimeInputs = [ pkgs.coreutils ]; text = builtins.readFile ./agy-guard-probe-auto.sh; }`;
     - `systemd.user.services.agy-guard-probe-auto`:
       - `Type = "oneshot"`;
       - `ExecStart = "${autoProbe}/bin/agy-guard-probe-auto run"`;
       - `Environment` sets `PATH` to `${config.home.profileDirectory}/bin:/run/current-system/sw/bin` and `AGY_PROBE_DOCTOR` to `"1"` or `"0"` from `dev.enable && dev.agentMcp`;
       - the hardening above;
     - `home.activation.agyGuardProbeAuto = lib.hm.dag.entryAfter [ "reloadSystemd" ]`. It runs the same `check` with that `PATH`; on `start` it runs `$DRY_RUN_CMD systemctl --user start --no-block agy-guard-probe-auto.service || true` and prints one line.
   - **`Justfile` `test-guards`:** add `@bash ./home/development/agy-guard-probe-auto.test.sh`.
   - **Checks:**
     - `bash home/development/agy-guard-probe-auto.test.sh` passes all 7 cases.
     - Red: run before the script exists, the test fails.
     - `just validate`, `just test-host p620` and `just test-host razer` pass, and p510 evaluates.
     - The built home generation for p620 contains the unit with the hardening keys and `run`, and its activation script contains `agyGuardProbeAuto`, `--no-block` and `|| true`. Check with grep on `home-manager-generation/activate` and the unit file.
   - **Traps:**
     - `writeShellApplication` runs shellcheck at build time.
     - The secret rule: the unit reads no agenix file, and its logs hold only the probe's PASS/FAIL report.
     - Never `builtins.readFile` a secret. This is a script, not a secret.
2. **Docs.**
   - `docs/tooling/agy-coder-guard.md` "Version checks":
     - the automatic run after an update;
     - `journalctl --user -u agy-guard-probe-auto`;
     - the manual fallback;
     - deleting `auto-attempted` for one more try.
   - `docs/ai/agy.md:35` and `:61`: one line each.
   - AGENTS.md rule 2: add "the `agy-guard-probe-auto` user unit, which runs the owner's agy guard probe, see `docs/tooling/agy-coder-guard.md`".
   - Check: `npx --no-install markdownlint-cli2` over the three files → 0 issues.

## Tests

- `bash home/development/agy-guard-probe-auto.test.sh` and `just test-guards` pass.
- The builds above pass.
- **Runtime, after deploying p620:**
  1. Back up `~/.cache/agy-implement/probed`.
  2. Write `0.0.0 acp2` to it and remove `auto-attempted`.
  3. Run `just p620` again, or re-run the generation's activation.
  4. Expect `systemctl --user show -p Result agy-guard-probe-auto` = `success`, `probed` = the installed version, and `doctor` passing in the journal.
  5. A second activation must not start it again: the unit's `InvocationID` is unchanged.
  6. Restore the backup if the run failed.

## Rollback

Revert the merge and switch. Without the unit, the manual `agy-guard-probe` works as before, and the stamp files are harmless.

## Deviations

None yet.

## Evidence

## Review triage
