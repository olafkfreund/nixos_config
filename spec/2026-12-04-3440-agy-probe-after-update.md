---
status: approved
issue: 3440
intent: intent/2026-12-04-3440-agy-probe-after-update.md
---

<!-- markdownlint-disable MD013 -->

# Spec: run the agy guard probe automatically after an agy update

## Design

Everything lives in `home/development/antigravity-config.nix`, inside the `bridge` block (line 440 onwards). That is where `agy-guard-probe` is already installed (`home.packages = [ agyGuardProbe ]`), and it applies wherever agy is enabled.

### What the gate is, and what this changes

agy implement runs depend on two existing checks, unchanged by this work:

- **The guard stamp:** `~/.cache/agy-implement/probed` must equal `<version> acp2` exactly. `agy-guard-probe` writes it.
- **agent-mcp's own per-version record:** `agent-mcp doctor --probe --backend agy` writes it.

The unit runs those two commands in the same order the owner runs them by hand. Whatever state they leave behind is exactly the state a manual run would leave:

- if the guard probe fails, the stamp is not written and the gate stays closed;
- if `doctor` fails on an unrelated check after the guard passed, the result is the same as a manual run that hit that failure.

The unit changes only when the checks run and how a failure is reported. "Fails visibly" means the unit fails, shows in `systemctl --user --failed`, and records why in its journal. A GitHub issue is filed only by the guard probe's existing reporting, which is best effort: it needs gh and a network.

### 1. A user unit, `agy-guard-probe-auto.service`

A oneshot user unit. Its script, `run`, works in this order:

1. **Read the installed agy version** (`agy --version`). If it is empty, fail.
2. **Stop if this version was already tried.** `~/.cache/agy-implement/auto-attempted` is a list of the versions tried, one per line. If the version is in it, exit 0 with "already attempted", so quota is never spent twice.
   - The same check runs inside `run`, not only in activation. A delayed or repeated start can't retry.
   - A rollback to an earlier version that was already tried doesn't retry.
3. **Append the version** to `auto-attempted`.
4. **Run the guard probe,** unless the stamp already equals `<version> acp2` exactly. In that case skip to step 5.
   - The probe is `agy-guard-probe`, the same script as the manual run.
   - If it fails, exit 1 and skip `doctor`.
5. **Run `doctor`,** only where agent-mcp is installed (`dev.enable && dev.agentMcp`): `agent-mcp doctor --probe --backend agy`.
   - It exits 1 when any check fails (`dist/commands.js:68`, confirmed), and the unit exits with its status.

The unit runs only when started. It has no `WantedBy` and no timer.

**Recovery, per stage (in the docs):**

- **The guard probe failed:** run `agy-guard-probe` by hand, then `agent-mcp doctor --probe --backend agy`.
- **Only `doctor` failed:** run `agent-mcp doctor --probe --backend agy` by hand.
- **For one more automatic try:** remove the version's line from `auto-attempted`, then run `systemctl --user start agy-guard-probe-auto`.

**How it is written:** with `writeShellApplication`. `PATH` is the user profile plus `/run/current-system/sw/bin` (`agy`, `agy-guard-probe`, `agent-mcp`, `git`). The probe calls `gh` by its store path.

**Hardening.** It must act as the owner with the owner's agy and gh logins in `$HOME`, so it gets:

- `NoNewPrivileges`, `PrivateTmp` and `ProtectSystem = "strict"`;
- `ReadWritePaths = [ "%h" "%t" ]` for the agy state, the cache stamps, the gh token refresh and the agent-mcp probe record;
- no `DynamicUser` and no `ProtectHome`.

This exception is recorded in AGENTS.md rule 2 and the docs, like the other owner user units.

**Time limit:** `TimeoutStartSec = "30min"`, the sum of the stages with room to spare:

| Stage | Allowance |
| --- | --- |
| first agy session | 300 s |
| second agy session | 600 s |
| `doctor` | up to 180 s |
| issue reporting | the rest |

A timeout still fails the unit visibly.

### 2. An activation entry that starts it

`home.activation.agyGuardProbeAuto = lib.hm.dag.entryAfter [ "reloadSystemd" ]`, so the new unit file is loaded first. HM's own entry is `reloadSystemd` (`modules/systemd.nix:490`).

1. **Decide:** `check` prints `start` only when the installed version (with a 10 s timeout) is non-empty, is not in `auto-attempted`, and the stamp is not exactly `<version> acp2`.
2. **Start it:** set `XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"` (the same fallback HM's `reloadSystemd` uses at `modules/systemd.nix:512`), then run `systemctl --user start --no-block agy-guard-probe-auto.service`.
3. **Report:**
   - On success it prints "agy guard probe queued for `<version>`".
   - On failure it prints "agy guard probe NOT queued for `<version>`: run agy-guard-probe by hand" and still returns 0. The switch stays green, and nothing is written to `auto-attempted`, so the next activation tries again.

### Docs

- **`docs/tooling/agy-coder-guard.md`, "Version checks":** the automatic run, `journalctl --user -u agy-guard-probe-auto`, and the recovery for each stage above.
- **`docs/ai/agy.md:35` and `:61`:** the same, briefly.
- **AGENTS.md rule 2:** add `agy-guard-probe-auto` to the list of owner user units, with a link to `docs/tooling/agy-coder-guard.md`.

## Alternatives rejected

- **Run the probe inside the activation script.** That would block the switch for minutes, and a failure would fail the deploy. The intent forbids both.
- **A timer that retries until it passes.** The owner chose no retry loop, so as not to burn quota.
- **A path unit on the agy binary.** The agy path is a store path that changes with every profile generation, so the trigger would be the profile link, which is noisier than a version comparison. Activation is the moment the version changes anyway.
- **Have the agy auto-update workflow run the probe.** CI has no owner login, and the probe has to run on each host.
- **Drop the probe gate for agy.** That would weaken #2453. Out of scope.

## Risks

- **Quota and cost:** a few agy model turns per new version per host. The `auto-attempted` list, checked inside `run`, prevents repeats, rollbacks included.
- **Deploy while offline or logged out:** the unit fails once and the probe may file an issue. The fix is to run `agy-guard-probe` by hand later, as today.
- **Hosts:** p620 and razer, where agy is on.
  - razer is deployed via p620. The unit starts on razer's own activation, as the owner, with razer's own agy login.
  - p510: only if its profile enables agy. It is evaluated only, never built or deployed without the owner's OK.
- **An activation without a user session** (for example a boot-time HM activation before login) can't start the unit. The `|| true` keeps the switch green. The next activation after login starts it, because `auto-attempted` was never written.

## Verification

- **Build:** `just validate`, `just test-host p620` and `just test-host razer`.
  - p510 is evaluated only, and the eval asserts the unit exists with the doctor stage on (p510 enables agy and agent-mcp).
- **Static checks** on the built p620 home generation:
  - the `agyGuardProbeAuto` entry comes after `reloadSystemd` in the activation script, with `--no-block` and the runtime-dir fallback;
  - the unit file has the hardening keys and `TimeoutStartSec`;
  - `writeShellApplication` runs shellcheck.
- **Unit logic test.** A fake `agy` prints a fixed version; `agy-guard-probe`, `agent-mcp` and `systemctl` are stubs that log calls; `XDG_CACHE_HOME` is temporary. Cases:
  - **`check`:**
    - the stamp is exactly `<v> acp2`: skip;
    - the stamp is the bare `<v>` or an old suffix: start;
    - `<v>` is in `auto-attempted`: skip;
    - empty version: skip.
  - **`run`:**
    - a new version: `<v>` is appended to `auto-attempted` before the probe stub runs, and the file's contents are checked;
    - a second `run` after a failure: no probe call;
    - A → B → A: the second A makes no probe call;
    - the probe fails: exit 1, no `doctor`;
    - the probe passes: `doctor` runs, and its exit 1 is the unit's exit 1;
    - the stamp is already current: no probe, but `doctor` runs.
  - **The activation start:**
    - with `XDG_RUNTIME_DIR` unset, the stub `systemctl` sees the `/run/user/<uid>` fallback;
    - when the stub fails, the "NOT queued" line prints and the status is still 0.
- **Runtime, after deploying p620.** A real Home Manager activation, not a stub:
  1. Remove `auto-attempted` and set `probed` to `0.0.0 acp2`. Don't restore it afterwards: a failed probe must leave the gate closed, and the recovery is the manual probe.
  2. Restart `home-manager-olafkfreund.service`, which forces a real activation. This needs a bus announcement first.
  3. Follow `journalctl --user -u agy-guard-probe-auto -f` until a new invocation ends. Expect: `Result=success`, `probed` holds the installed version, `doctor` passed, and `auto-attempted` lists the version.
  4. Restart `home-manager-olafkfreund.service` again. The journal must show no new invocation.
