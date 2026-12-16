---
status: draft
issue: 3768
spec: spec/2026-12-16-3768-deploy-hold-orphan.md
tiers:
  1: "heavy — deploy lock and concurrency (deploy-hold.sh watcher)"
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

**Watcher.** After the wrapped command starts, `scripts/deploy-hold.sh`
starts a background watcher.

- While the wrapper (`$$`) lives, the watcher does nothing.
- Once the wrapper is gone but the command lives, it refreshes the hold with
  `hold_state` each tick.
- When the command ends, it stops the hold unit (which removes `.who` and the
  beat) and posts `end: <label> on <host>, wrapper gone`.
- `release()` kills the watcher first. A killed process group takes the watcher
  with it, and the TTL frees the lock as today.
- A lost hold ends the watcher; it never kills the command.

**Labels.** Each `Justfile` line that calls `./scripts/deploy-hold.sh` directly
sets `DEPLOY_HOLD_LABEL=<recipe>`, and the lease test checks this.

Rejected (spec): pdeathsig and a systemd scope, because both kill a running
switch; a longer TTL, because it only moves the window.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 wrapper-only kill keeps the lease while the command runs; a competing run refuses | new DeployHold test: SIGKILL the wrapper PID, lock held after TTL + 3 s, second run exits 1 | pre-merge |
| O2 the orphan's end releases the lease and its files | the same test: lock free within 2 ticks of the command ending, no `.who` or `.beat` | pre-merge |
| O3 normal, group-killed and interrupted runs behave as before | `cd scripts && python3 test_guarded_upgrade.py` (all DeployHold tests) | pre-merge |
| O4 every recipe's posts name the recipe | `python3 -I scripts/test-justfile-leases.py` fails without a label, passes on the Justfile | pre-merge |

## Steps

1. `scripts/deploy-hold.sh`, after `child=$!` (about line 205):
   - Start `watch_orphan &`, with `watcher=$!`. The new function:

     ```bash
     wrapper=$$
     while kill -0 "$child"; do
       sleep "$tick"
       kill -0 "$wrapper" && continue
       hold_state || [ $? = 2 ] || exit 0
     done
     kill -0 "$wrapper" || {
       on_host "sudo systemctl stop $unit"
       bus_post "end: $label on $host, wrapper gone"
     }
     ```

     Inside the subshell, `$$` is still the wrapper's PID; take it before
     forking anyway, as `wrapper=$$` in the parent.
   - In `release()` and after the normal `wait`, run
     `kill "$watcher" 2>/dev/null` before anything else.
   - In `scripts/test_guarded_upgrade.py` DeployHold, add
     `test_wrapper_only_kill_keeps_the_lease`:
     1. Start a command that runs `sleep 9` (TTL 4).
     2. `os.kill(proc.pid, SIGKILL)` on the wrapper only.
     3. After 7 s, the lock is still held, and `self.start("true")` exits 1
        with "held by".
     4. After the command ends, the lock is free within 3 s, and there is no
        `.who` and no `.beat`.

   Check: `cd scripts && python3 test_guarded_upgrade.py DeployHold`, all OK.
   Red: the new test fails on the current script, where the lock frees after
   the TTL.

   Deps: none.

   Traps:
   - The tests import from `scripts/`, so run them from there.
   - The bus guard matches prose, so write commit bodies to files.
   - Keep `shellcheck` clean.

   Skills: none.
2. `Justfile`: on every line containing `./scripts/deploy-hold.sh` that is not
   a re-exec line, prefix `DEPLOY_HOLD_LABEL=<recipe>`. Use `env` when the line
   starts with `if` or `then`, or put the assignment directly before the
   command.
   - `scripts/test-justfile-leases.py`: for each such direct line, require
     `DEPLOY_HOLD_LABEL=<recipe name>` on it.
   - Check: `python3 -I scripts/test-justfile-leases.py` → ok, and
     `just --summary` parses.
   - Red: the new check fails on the current `Justfile`.

   Deps: none.

   Traps: Edit the `Justfile` only with the Edit tool (the media-server deploy
   guard matches recipe text in heredocs).

   Skills: none.

## Post-merge

1. Announce on the bus, then deploy p620 (`just p620`), razer
   (`just deploy-via-p620 razer`) and p510 (owner OK given 2026-12-16).

## Tests

- `cd scripts && python3 test_guarded_upgrade.py` → OK
- `python3 -I scripts/test-justfile-leases.py` → ok
- `just test-guards` → rc 0
- `shellcheck scripts/deploy-hold.sh` → clean

## Rollback

Revert the PR. The watcher only adds behaviour after a wrapper-only kill, and the
labels only change post text.

## Deviations

None yet.

## Evidence

## Review triage
