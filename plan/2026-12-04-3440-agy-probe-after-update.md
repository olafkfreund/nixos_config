---
status: approved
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
  - spec/2026-12-04-3440-agy-probe-after-update.md  # revised after the plan review r1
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

## Approved decisions (from the intent and the revised spec)

- **The gate is unchanged.** agy implement runs need the stamp `~/.cache/agy-implement/probed` to equal `<version> acp2` exactly (written by `agy-guard-probe`), plus agent-mcp's per-version record (written by `agent-mcp doctor --probe --backend agy`). The unit runs those two commands in the manual order, so it leaves the same state a manual run would.
- **The unit:** `agy-guard-probe-auto.service`, a oneshot with no `WantedBy` and no timer. Its `run` works in this order:
  1. Read the version. Fail if it is empty.
  2. If the version is in `auto-attempted` (one version per line), exit 0 with "already attempted".
  3. Append the version to `auto-attempted`.
  4. Unless the stamp is exactly `<version> acp2`, run `agy-guard-probe`. If it fails, exit 1 and skip `doctor`.
  5. Where agent-mcp is installed (`AGY_PROBE_DOCTOR=1`, from `dev.enable && dev.agentMcp`), run `doctor`. It exits 1 on any failed check (`dist/commands.js:68`), and the unit exits with its status.
- **The activation entry** sits after `reloadSystemd`.
  - `check` prints `start` only when the version is non-empty, is not in `auto-attempted`, and the stamp is not exactly `<version> acp2`.
  - It sets `XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"`, then runs `systemctl --user start --no-block agy-guard-probe-auto.service`.
  - It prints "queued" or "NOT queued … run agy-guard-probe by hand", and always returns 0.
- **Recovery, per stage:**
  - a guard failure: `agy-guard-probe`, then `doctor`, by hand;
  - a `doctor`-only failure: `doctor` by hand;
  - one more automatic try: remove the version's line from `auto-attempted`, then start the unit.
- **Hardening:** `NoNewPrivileges`, `PrivateTmp`, `ProtectSystem = "strict"`, `ReadWritePaths = [ "%h" "%t" ]` and `TimeoutStartSec = "30min"` (300 s + 600 s of agy sessions + 180 s of `doctor` + reporting). There is no `DynamicUser` and no `ProtectHome`. This exception is recorded in AGENTS.md rule 2.
- **No API key** (#1831), no retry loop, and a deploy never waits for or fails on the probe.

## Steps

1. **Script, test, unit and activation.**
   - **New `home/development/agy-guard-probe-auto.sh`:**
     - modes `check`, `run` and `queue`. `queue` is the activation's start, with the runtime-dir fallback and the queued/NOT-queued lines, returning 0;
     - it calls `agy`, `agy-guard-probe`, `agent-mcp` and `systemctl` by name;
     - `XDG_CACHE_HOME` defaults to `$HOME/.cache`.
   - **New `home/development/agy-guard-probe-auto.test.sh`.** Stubs on a temporary `PATH`, and a temporary `XDG_CACHE_HOME`, covering every case in the spec's "Unit logic test":
     - `check`: an exact stamp, a bare or old-suffix stamp, attempted, an empty version;
     - `run`:
       - append before the probe, checked by file contents;
       - no second try after a failure;
       - A → B → A;
       - a probe failure skips `doctor`;
       - `doctor`'s exit 1 propagates;
       - a current stamp runs `doctor` only;
     - `queue`: the runtime-dir fallback with `XDG_RUNTIME_DIR` unset, and the NOT-queued line with exit 0.
   - **`home/development/antigravity-config.nix`, in `bridge`:**
     - `autoProbe = pkgs.writeShellApplication { name = "agy-guard-probe-auto"; runtimeInputs = [ pkgs.coreutils pkgs.gnugrep ]; text = builtins.readFile ./agy-guard-probe-auto.sh; }`;
     - `systemd.user.services.agy-guard-probe-auto`:
       - `Type = "oneshot"`;
       - `ExecStart = "${autoProbe}/bin/agy-guard-probe-auto run"`;
       - `Environment`: `PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin`, and `AGY_PROBE_DOCTOR` from `dev.enable && dev.agentMcp`;
       - the hardening above;
     - `home.activation.agyGuardProbeAuto = lib.hm.dag.entryAfter [ "reloadSystemd" ]`. It runs `check` with that `PATH`, then `$DRY_RUN_CMD …/agy-guard-probe-auto queue` on `start`.
   - **`Justfile` `test-guards`:** add `@bash ./home/development/agy-guard-probe-auto.test.sh`.
   - **Checks:**
     - The test passes every case. Red: the test fails before the script exists.
     - `just validate`, `just test-host p620` and `just test-host razer` pass.
     - p510's eval of `home-manager.users.olafkfreund.systemd.user.services.agy-guard-probe-auto.Service.Environment` contains `AGY_PROBE_DOCTOR=1`.
     - In the built p620 home generation, `grep -n` on `activate` shows `agyGuardProbeAuto` after the `reloadSystemd` block. The unit file has the hardening keys and `TimeoutStartSec=30min`.
   - **Traps:**
     - `writeShellApplication` runs shellcheck at build time.
     - The unit reads no agenix file.
     - Prose naming host operations goes through files, because the bus guard matches command text.
2. **Docs.**
   - `docs/tooling/agy-coder-guard.md` "Version checks": the automatic run, `journalctl --user -u agy-guard-probe-auto`, and the per-stage recovery.
   - `docs/ai/agy.md:35` and `:61`: one line each.
   - AGENTS.md rule 2: add "the `agy-guard-probe-auto` user unit, which runs the owner's agy guard probe after an agy update, see `docs/tooling/agy-coder-guard.md`".
   - Check: `npx --no-install markdownlint-cli2` over the three files → 0 issues.

## Tests

- `bash home/development/agy-guard-probe-auto.test.sh` and `just test-guards` pass.
- The builds and static checks above pass.
- **Runtime, after deploying p620:** the spec's runtime check.
  1. Remove `auto-attempted` and set `probed` to `0.0.0 acp2`. Don't restore it afterwards.
  2. Announce on the bus, then restart `home-manager-olafkfreund.service`.
  3. Follow the unit's journal until a new invocation ends. Expect: `Result=success`, `probed` = `<installed> acp2`, `doctor` passed, and `auto-attempted` lists the version.
  4. A second restart shows no new invocation.

## Rollback

Revert the merge and switch. Without the unit, the manual `agy-guard-probe` works as before, and the stamp files are harmless.

## Deviations

- **Step 1, activation order:** the activation entry is `entryAfter [ "reloadSystemd" "antigravityCoderGuardHook" ]`, not only `reloadSystemd`. On a first activation, or one that changes the hook registration, the probe could otherwise run before `hooks.json` holds the guard, fail, and use up the version's one try (Codex diff review r1).
- **Step 1, the `doctor` failure exit:** the unit exits with `doctor`'s own status, not always 1, so systemd records the real cause (127 if missing, for example). The test checks an exit of 3.

## Evidence

- 1 red: `bash home/development/agy-guard-probe-auto.test.sh before the script existed` → FAIL: script missing, exit 1
- 1: efcd3668c
- 1: `bash home/development/agy-guard-probe-auto.test.sh` → all 15 cases pass, also under bash -e
- 1: `grep the built p620 home generation activate and unit file` → agyGuardProbeAuto after reloadSystemd and antigravityCoderGuardHook; hardening keys and TimeoutStartSec=30min
- 1: `nix eval p510 agy-guard-probe-auto Service.Environment` → AGY_PROBE_DOCTOR=1
- 2: 9d6cebfdf
- 2: `npx --no-install markdownlint-cli2 docs/tooling/agy-coder-guard.md docs/ai/agy.md AGENTS.md` → 0 issues

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] a late doctor failure vs "gate stays closed" => fixed (spec/2026-12-04-3440-agy-probe-after-update.md)
- codex-plan r1 F2 [blocker] per-stage reporting and recovery unspecified => fixed (spec/2026-12-04-3440-agy-probe-after-update.md)
- codex-plan r1 F3 one attempted file breaks on rollback; run did not check it => fixed (spec/2026-12-04-3440-agy-probe-after-update.md)
- codex-plan r1 F4 activation lacked the runtime-dir fallback and queued/not-queued report => fixed (spec/2026-12-04-3440-agy-probe-after-update.md)
- codex-plan r1 F5 a 15-minute timeout below the stage sum => fixed (spec/2026-12-04-3440-agy-probe-after-update.md)
- codex-plan r1 F6 stamp compare, file-content asserts and the runtime check method => fixed (plan/2026-12-04-3440-agy-probe-after-update.md)
- codex-diff r1: 5 findings
- codex-diff r1 F1 [blocker] test ran cases against the host when the stub tree could not be made => fixed (home/development/agy-guard-probe-auto.test.sh)
- codex-diff r1 F2 probe queued before the guard hook registration => fixed (home/development/antigravity-config.nix)
- codex-diff r1 F3 doctor exit status collapsed to 1 => fixed (home/development/agy-guard-probe-auto.sh)
- codex-diff r1 F4 guard-failure case did not enable doctor => fixed (home/development/agy-guard-probe-auto.test.sh)
- codex-diff r1 F5 docs omitted the private writable tmp => fixed (docs/tooling/agy-coder-guard.md)
