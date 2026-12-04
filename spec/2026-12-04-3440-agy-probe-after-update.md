---
status: approved
issue: 3440
intent: intent/2026-12-04-3440-agy-probe-after-update.md
---

<!-- markdownlint-disable MD013 -->

# Spec: run the agy guard probe automatically after an agy update

## Design

Everything lives in `home/development/antigravity-config.nix`, inside the `bridge` block (line 440 onwards). That is where `agy-guard-probe` is already installed (`home.packages = [ agyGuardProbe ]`), and it applies wherever agy is enabled.

### 1. A user unit, `agy-guard-probe-auto.service`

A oneshot user unit that does what the owner does by hand:

1. Read the installed agy version (`agy --version`).
   - If the stamp `~/.cache/agy-implement/probed` already says `<version> acp2`, exit 0. It is already probed, for example by hand.
2. Write `<version>` to `~/.cache/agy-implement/auto-attempted` **before** probing. This keeps it to one try per version: a failure is never repeated by later activations.
3. Run `agy-guard-probe`, the same script as the manual run.
   - On failure it exits 1, which fails the unit. The probe files its own issue, as today.
4. Only where agent-mcp is installed (`dev.enable && dev.agentMcp`), run `agent-mcp doctor --probe --backend agy`.
   - Its exit status decides the unit's result. A `fail` line counts as a failure, because `doctor` may exit 0 with failed lines; to be verified in the plan.

The unit runs only when started. It has no `WantedBy` and no timer.

**How it is written:** with `writeShellApplication`. `PATH` covers the user profile (`agy`, `gh`, `agent-mcp`), because `agy-guard-probe` calls `agy` and `gh` by name.

**Hardening.** It must act as the owner with the owner's agy and gh logins in `$HOME`, so it gets:

- `NoNewPrivileges`, `PrivateTmp` and `ProtectSystem = "strict"`;
- `ReadWritePaths = [ "%h" "%t" ]` for the agy state, the cache stamps, the gh token refresh and the agent-mcp probe record;
- no `DynamicUser` and no `ProtectHome`.

This exception is recorded in AGENTS.md rule 2 and the docs, like the other owner user units.

**Time limit:** `TimeoutStartSec = 15min`. The probe runs two agy sessions over scratch repos and normally takes a minute or two.

### 2. An activation entry that starts it

`home.activation.agyGuardProbeAuto = lib.hm.dag.entryAfter [ "reloadSystemd" ]`, so the new unit file is loaded first. HM's own entry is `reloadSystemd` (`modules/systemd.nix:490`).

1. Read the installed version: the profile's `agy --version`, with a 10 s timeout.
2. If it is empty, equals the version in `probed`, or equals `auto-attempted`, do nothing.
3. Otherwise run `$DRY_RUN_CMD systemctl --user start --no-block agy-guard-probe-auto.service`.
   - `--no-block`: activation never waits for the probe.
   - The command ends in `|| true`: a missing user bus never fails a switch.
   - It prints one line saying the probe was started for `<version>`.

### Docs

- `docs/tooling/agy-coder-guard.md` "Version checks":
  - the probe now runs by itself after an update;
  - `journalctl --user -u agy-guard-probe-auto` shows the result;
  - the manual `agy-guard-probe` stays the fallback;
  - deleting `~/.cache/agy-implement/auto-attempted` allows one more automatic try.
- `docs/ai/agy.md:35` and `:61`: the same, briefly.
- AGENTS.md rule 2: add `agy-guard-probe-auto` to the list of owner user units, with a link to `docs/tooling/agy-coder-guard.md`.

## Alternatives rejected

- **Run the probe inside the activation script.** That would block the switch for minutes, and a failure would fail the deploy. The intent forbids both.
- **A timer that retries until it passes.** The owner chose no retry loop, so as not to burn quota.
- **A path unit on the agy binary.** The agy path is a store path that changes with every profile generation, so the trigger would be the profile link, which is noisier than a version comparison. Activation is the moment the version changes anyway.
- **Have the agy auto-update workflow run the probe.** CI has no owner login, and the probe has to run on each host.
- **Drop the probe gate for agy.** That would weaken #2453. Out of scope.

## Risks

- **Quota and cost:** a few agy model turns per new version per host. The `auto-attempted` stamp prevents repeats.
- **Deploy while offline or logged out:** the unit fails once and the probe may file an issue. The fix is to run `agy-guard-probe` by hand later, as today.
- **Hosts:** p620 and razer, where agy is on.
  - razer is deployed via p620. The unit starts on razer's own activation, as the owner, with razer's own agy login.
  - p510: only if its profile enables agy. It is evaluated only, never built or deployed without the owner's OK.
- **An activation without a user session** (for example a boot-time HM activation before login) can't start the unit. The `|| true` keeps the switch green. The next activation after login starts it, because `auto-attempted` was never written.

## Verification

- **Build:** `just validate`, `just test-host p620` and `just test-host razer`, plus an eval of p510.
- **Static checks:**
  - The generated activation script contains the `entryAfter [ "reloadSystemd" ]` entry and `--no-block`.
  - The unit has the hardening above.
  - `shellcheck` passes on the unit script, via `writeShellApplication`.
- **Unit logic with a fake `agy` on `PATH`** (a script printing a fixed version), a temporary `XDG_CACHE_HOME`, and `agy-guard-probe` and `agent-mcp` replaced by stubs that log calls:
  - stamp equals the version: no probe call;
  - `auto-attempted` equals the version: the activation logic does not start the unit;
  - a new version: `auto-attempted` is written before the probe is called;
  - the probe fails: exit 1, and `doctor` is not called;
  - the probe passes: `doctor` is called.
- **Runtime, after deploying p620:**
  1. Back up the stamp, then set `probed` to an older version so the next activation sees a change.
  2. Activate and check the unit ran: `systemctl --user status agy-guard-probe-auto` and its journal.
  3. Check that `probed` holds the installed version again, and that `doctor` passed.
  4. A second activation must not start it again.
