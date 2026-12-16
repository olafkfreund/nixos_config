---
status: approved
issue: 3768
spec: spec/2026-12-16-3768-deploy-hold-orphan.md
tiers:
  1: "heavy — deploy lock and concurrency (deploy-hold.sh runner)"
  2: "light — Justfile labels and one check in test-justfile-leases.py"
reviewers:
  - "codex (plan) — agent-team plan review (step 1 is heavy)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-16-3768-deploy-hold-orphan.md
  - scripts/deploy-hold.sh
  - scripts/test_guarded_upgrade.py
  - Justfile
  - scripts/test-justfile-leases.py
dependencies: []
---

# Plan: a deploy keeps its lease while it runs

**Runner.** `scripts/deploy-hold.sh` runs the command and the heartbeat loop in a
background runner, `run_held`, which is the command's parent. The runner:

- keeps the hold for as long as the command runs;
- releases the unit itself when the command ends;
- posts the end.

The wrapper only waits for the runner, and its interrupt trap tears the runner's
tree down as today.

Killing the wrapper alone leaves the runner, and the lease with it. Killing the
process group behaves as before. The runner never probes the wrapper's PID.

The lease is kept within the hold's existing limits: `RuntimeMaxSec=12h`, and a
reachable target.

**Labels.** Each direct `./scripts/deploy-hold.sh` line in the `Justfile` sets
`DEPLOY_HOLD_LABEL=<recipe>`, which covers both the posts and the holder file.

Rejected (spec):

- a separate watcher: it has a start race and relies on PID identity;
- pdeathsig and a systemd scope: both kill a running switch;
- a longer TTL: it only moves the window.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 wrapper-only kill keeps the lease while the command runs; a competing run refuses | new DeployHold test: SIGKILL the wrapper PID; after TTL + 3 s the lock is held and a second run exits 1 naming the first run's label | pre-merge |
| O2 the orphan's end releases the lease and its files | the same test: lock free within 3 s of the command's exit, no `.who` or `.beat`, exactly one end post | pre-merge |
| O3 normal, group-killed and interrupted runs behave as before | `cd scripts && python3 test_guarded_upgrade.py` (all DeployHold tests) | pre-merge |
| O4 every recipe's posts and holder file name the recipe | `python3 -I scripts/test-justfile-leases.py` fails without a label, passes on the Justfile | pre-merge |

## Steps

1. `scripts/deploy-hold.sh`, from `exec 3<&0` to the end (about lines 205 to
   235). Move the command start, the beat loop, `wait`, the end post and the
   exit into a function `run_held`. The wrapper then runs:

   ```bash
   bus_post "start: $label on $host"
   started=1
   export DEPLOY_HOLD_UNIT=$unit DEPLOY_HOLD_HOST=$host
   exec 3<&0
   run_held "$@" &
   child=$!
   rc=0
   wait "$child" || rc=$?
   child=
   started=
   exit "$rc"
   ```

   Inside `run_held`:
   - `local child`, and `trap 'stop_child; exit 143' TERM`. A background
     function's subshell starts with the traps reset, so it does not inherit
     the wrapper's EXIT trap.
   - Start `"$@" <&3 &`, then run today's loop unchanged.
   - On a lost lease: `stop_child`, post `end: $label on $host, stopped`,
     `exit 1`.
   - After `wait "$child"`:
     - `on_host "sudo systemctl stop $unit 2>/dev/null || ! systemctl
       is-active --quiet $unit"`, keeping the "could not release" message;
     - post `end: $label on $host, exit $rc`;
     - `exit "$rc"`.
   - The wrapper's `release()` is unchanged. On a normal end the unit has
     already stopped, which its `||` already tolerates, and `started` is clear,
     so it posts nothing. On INT, TERM or HUP its `stop_child` TERMs the
     runner's tree, and it posts "stopped" once.

   In `scripts/test_guarded_upgrade.py` DeployHold, add
   `test_wrapper_only_kill_keeps_the_lease`:
   1. The command writes `$M` and then waits for a finish file.
   2. `os.kill(proc.pid, SIGKILL)` on the wrapper only.
   3. Sleep TTL + 3 s (7 s). The lock is held; `self.start("true")` exits 1,
      and its stderr has `held by:` and `label=sh`.
   4. Create the finish file, wait for the command's PID to exit, then check:
      - the lock is free within 3 s;
      - no `.who` and no `.beat` remain;
      - the fake bus log has exactly one line starting `end: sh on testhost,
        exit 0`.

   Check: `cd scripts && python3 test_guarded_upgrade.py DeployHold`, all OK
   (the normal, interrupt, group-kill, posts, stdin and re-entry tests
   included). Red: the new test fails on the current script, where the lock
   frees after the TTL. Also `shellcheck scripts/deploy-hold.sh`.

   Deps: none.

   Traps:
   - Run the tests from `scripts/`.
   - Write commit bodies to files (the bus guard matches prose).
   - `set -euo pipefail` applies inside the runner too: keep `|| rc=$?`
     forms.

   Skills: none.
2. `Justfile`: on every line containing `./scripts/deploy-hold.sh` that is not
   a re-exec line, put `DEPLOY_HOLD_LABEL=<recipe>` directly before
   `./scripts/deploy-hold.sh`.
   - `scripts/test-justfile-leases.py`: for each such direct line, require
     `DEPLOY_HOLD_LABEL=<recipe name>`.
   - Check: `python3 -I scripts/test-justfile-leases.py` → ok, and
     `just --summary` parses.
   - Red: the new check fails on the current `Justfile`.

   Deps: none.

   Traps: Edit the `Justfile` only with the Edit tool (the media-server deploy
   guard matches recipe text in heredocs).

   Skills: none.

## Post-merge

1. Deploy p620 (`just p620`), razer (`just deploy-via-p620 razer`) and p510
   (owner OK given 2026-12-16), each through its lease.

## Tests

- `cd scripts && python3 test_guarded_upgrade.py` → OK
- `python3 -I scripts/test-justfile-leases.py` → ok
- `just test-guards` → rc 0
- `shellcheck scripts/deploy-hold.sh` → clean

## Rollback

Revert the PR. The runner changes only who runs the command and the loop; the
lock, the unit and the posts stay the same.

## Deviations

- Step 1 (codex-diff r1): the runner traps INT, TERM and HUP, and it alone posts
  the end, "stopped" included; `release()` no longer posts. A SIGKILL aimed at the
  internal runner alone is out of scope: nothing targets that subshell, and the
  case this issue fixes is the visible wrapper being killed. The new group-HUP
  test also passes on the previous commit, so it guards a regression rather than
  proving a fix.

## Evidence

- 1: `cd scripts && python3 test_guarded_upgrade.py DeployHold` → Ran 19 tests, OK
- 1 red: `python3 test_guarded_upgrade.py DeployHold` → old script: the lease expired under a running command
- 1: `shellcheck scripts/deploy-hold.sh` → clean
- 2: `python3 -I scripts/test-justfile-leases.py` → ok: 13 disruptive recipes each take one lease
- 2 red: `python3 -I scripts/test-justfile-leases.py` → old Justfile: FAIL, direct lease without its recipe label
- 2: `just --summary` → parses
- 1: `python3 test_guarded_upgrade.py DeployHold` → Ran 20 tests, OK (group-HUP case added)
- O1: `python3 test_guarded_upgrade.py DeployHold` → wrapper-only kill: lock held past the TTL, second run refused (label=sh)
- O2: `python3 test_guarded_upgrade.py DeployHold` → freed 3 s after exit, no .who or .beat, 1 end post
- O3: `python3 test_guarded_upgrade.py DeployHold` → normal, group-kill, interrupt, stdin, re-entry OK
- O4: `python3 -I scripts/test-justfile-leases.py` → every direct deploy-hold.sh call names its recipe

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] the watcher starts after the command, a window with no beat => fixed (spec/2026-12-16-3768-deploy-hold-orphan.md)
- codex-plan r1 F2 [blocker] kill -0 on wrapper or command PIDs is fooled by zombies and reuse => fixed (spec/2026-12-16-3768-deploy-hold-orphan.md)
- codex-plan r1 F3 watcher cancellation can abort release() under set -eu => fixed (spec/2026-12-16-3768-deploy-hold-orphan.md)
- codex-plan r1 F4 the test races its own command and checks the wrong deadline => fixed (spec/2026-12-16-3768-deploy-hold-orphan.md)
- codex-plan r1 F5 O1 overstates the guarantee: RuntimeMaxSec and unreachable hosts => fixed (spec/2026-12-16-3768-deploy-hold-orphan.md)
- codex-diff r1: 3 findings
- codex-diff r1 F1 [blocker] runner killed or hung up alone leaves the command => fixed (395a154b3)
- codex-diff r1 F2 wrapper and runner can both post an end => fixed (395a154b3)
- codex-diff r1 F3 the test checks files right after the lock frees => fixed (395a154b3)
