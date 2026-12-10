---
status: draft
issue: 3606
spec: spec/2026-12-10-3606-herdr-app-growth.md
tiers:
  1: "light — one manual step, the upstream report draft as an issue comment; no file change"
  2: "light — reviewer's tracker interval 250 → 1000 ms, one line, herdr-app check"
  3: "standard — plan-progress and actions ticks to 2 s with time-based 5 s checks; tests and herdr-app check"
  4: "heavy — a user timer that restarts the owner's app unattended; guards are the critical invariant"
  5: "light — docs: herdr.md section and the AGENTS.md unit exception"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review, a provider other than Claude, which implements every step"
files:
  - home/development/herdr-app/mods/reviewer/main.js
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/NIXOS.md
  - home/development/herdr-app/mods/actions/main.js
  - home/development/herdr-app/mods/actions/NIXOS.md
  - home/development/herdr-app.nix
  - docs/applications/herdr.md
  - AGENTS.md
  - plan/2026-12-10-3606-herdr-app-growth.md
dependencies: []
---

# Plan: stop herdr-app slowing down as it runs

Approved decisions, carried from the spec:

- **D1. Cause (O1).** herdr-app 0.1.21's script timer runtime leaks. A bare 250 ms `cx.timer.every` that only counts
  grows a window about 15 MB a minute at about 6% CPU. With no timer mods, a window stays flat at about 2% CPU. A mod
  hot reload also strands old timers (`herdr-app check` warns of it). Upstream mods are not edited.
- **D2. Upstream report.** A draft report goes on the issue as a comment:
  - the two probe `main.js` files;
  - the layout change that loads the probe;
  - the measurement table;
  - the version;
  - the stranded-timer warning.

  The owner sends it with `herdr-app feedback` and discards the stray `--help` draft.
- **D3. Fewer ticks in our mods.**
  - `reviewer`'s turn tracker: 250 → 1000 ms.
  - `plan-progress` and `actions`: their 1 s ticks become 2 s. Their checks stay at the same times, measured in
    milliseconds instead of tick counts:
    - plan-progress: a refresh every 5 s, and a focus change caught within 2 s;
    - actions: a branch read every 5 s, the 10, 60 and 300 s intervals unchanged, and focus and opening caught
      within 2 s.
- **D4. Guarded restart (the stopgap).**
  - The option is `programs.herdrApp.trim` in `home/development/herdr-app.nix`:
    - `enable`, default true, applied only where `programs.herdrSkill.enable` is set;
    - `maxRssMB`, default 400;
    - `interval`, default `"15min"`.
  - A oneshot user service `herdr-app-trim` runs a `writeShellApplication` script on a timer
    (`OnBootSec` and `OnUnitActiveSec` = `interval`).
  - The script restarts only when every guard holds, else it logs one line naming the failed guard and exits 0:
    - **The owner's window is found:** the pid listening on `$HOME/.config/herdr-app/herdr-app.sock`, from `ss -xlpH`.
      Not found: `skip: no herdr-app window`.
    - **Its RSS is over `maxRssMB`** (`/proc/<pid>/status` VmRSS). Otherwise: `skip: rss <n> MB`.
    - **The session is idle:** `systemctl --user is-active --quiet guarded-idle-beat.service`. That unit runs only
      after 15 minutes without input (`modules/nix/guarded-upgrade.nix`), which satisfies "at least 10 minutes".
      Not active, or not installed (p510): `skip: not idle`.
    - **No overlay is open:** `herdr-app status | jq '.overlays | length' == 0`. Otherwise: `skip: overlay open`.
  - When all hold, it logs `restart: rss <n> MB` and runs `herdr-app do app.restart`; terminals keep running.
  - With `--dry-run` it prints the decision without restarting.
  - The option description says it is a stopgap until upstream fixes the timer leak, and names #3606.
- **D5. Limit, stated in the docs.** Long active use with no 15-minute idle gap can pass 400 MB. Only the upstream fix
  removes that case.
- **D6. Unit exception.** `herdr-app-trim` is a user unit that must act on the owner's own app, like
  `hc-core-ensure`. AGENTS.md rule 2 gets it in the exception list, pointing at `docs/applications/herdr.md`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the code that makes herdr-app grow is identified, with measurements per mod | step 1 issue comment with the table and probe | pre-merge |
| O2 under 20% CPU and 400 MB after 2 hours of normal use, no steady upward trend | 2 h of 10-minute samples on p620 plus trim journal | post-merge |
| O3 no noticeable typing lag after 2 hours (owner's check) | the owner's report | post-merge |
| O4 the fix is on p620 and razer, and on p510 with the owner's go | builds, deploys, list-timers per host | post-merge |

## Steps

1. Issue #3606 comment: the D2 report draft, with the probe sources and the measurement table, written to a file and
   posted with `gh issue comment 3606 --body-file`. No repo file changes.
   - Verify: `gh issue view 3606 --json comments --jq '.comments[-1].url'` → the comment URL.
   Deps: none
   Traps: the bus guard matches prose, so post with `--body-file`.
2. `home/development/herdr-app/mods/reviewer/main.js:181`: `cx.timer.every(250, …)` becomes `cx.timer.every(1000, …)`.
   The comment above it says why (#3606).
   - Verify: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed.
   Deps: none
   Traps: the turn edge tracker only compares states between ticks, so no other change is needed.
3. Slower ticks in plan-progress and actions:
   - `plan-progress/main.js:24-30`: tick every 2000 ms. `onTick` refreshes when the focus key changed, or when
     `Date.now() - this.at >= 5000`; `refresh` sets `this.at = Date.now()`. Drop `this.tick`, update the comment, and
     state the 2 s tick in `plan-progress/NIXOS.md`.
   - `actions/main.js:37-48`: tick every 2000 ms. The branch check runs when `Date.now() - this.branchAt >= 5000` and
     sets `this.branchAt`. Drop `this.tick` and its resets. Update the comment and the polling text in
     `actions/NIXOS.md` (focus caught within 2 s).
   - Verify:
     - `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok;
     - `node home/development/herdr-app/mods/actions/test.mjs` → ok;
     - `herdr-app check` on both mod folders → check passed.
   Deps: none
   Traps:
   - #3605 also edits `actions/main.js` (init and render). Whichever merges second resolves the conflict by keeping
     both changes.
   - `refresh` in actions already sets `this.at` for the interval; use a separate `branchAt`.
4. `home/development/herdr-app.nix`: the `programs.herdrApp.trim` options and, inside the existing
   `lib.mkIf cfg.enable`, a nested `lib.mkIf trim.enable` with the following.
   - The `herdr-app-trim` script (`pkgs.writeShellApplication`), per D4. Its `runtimeInputs` are `iproute2`, `jq`,
     `procps`, `systemd`, `coreutils`, `gnugrep` and `pkgs.customPkgs.herdr-app`.
   - `systemd.user.services.herdr-app-trim`: `Type = "oneshot"`, `ExecStart` the script.
   - `systemd.user.timers.herdr-app-trim`: `OnBootSec` and `OnUnitActiveSec` = `interval`,
     `wantedBy = [ "timers.target" ]`.
   - The script itself in `home.packages`, so `herdr-app-trim --dry-run` can be run by hand.
   - Verify:
     - `nix build .#nixosConfigurations.p620.config.system.build.toplevel --no-link` succeeds, and the same for razer;
     - `python3 -I scripts/nix-query.py value home-manager.users.olafkfreund.systemd.user.timers.herdr-app-trim --host p620`
       shows the timer;
     - the built script's `--dry-run`, run against the live window, prints a `skip:` line naming a guard (for
       example `skip: not idle` while the owner works), and never restarts;
     - the same script with `maxRssMB` forced to 100000 prints `skip: rss`.
   - Red: before the change, `systemctl --user cat herdr-app-trim.timer` fails with "No files found".
   Deps: none
   Traps:
   - Home Manager is a flake module: no `home-manager switch`.
   - Never run the script without `--dry-run` during the test.
   - `writeShellApplication` runs shellcheck and has no `compgen`.
   - The guard order is window, RSS, idle, overlay, so the cheap checks run first.
5. Docs:
   - `docs/applications/herdr.md`: a "#### Memory growth and herdr-app-trim" paragraph after the Actions panel
     paragraph. It covers the D1 cause in one sentence, the trim and its guards, the options, the D5 limit, and the
     dry run.
   - `AGENTS.md` rule 2: add "the `herdr-app-trim` user unit, which restarts the owner's own herdr-app window when it
     has grown, see `docs/applications/herdr.md`" after the `hc-core-ensure` entry.
   - Verify: `npx -y markdownlint-cli2 docs/applications/herdr.md AGENTS.md` → 0 issues.
   Deps: 4
   Traps: line-initial `#3606` turns into a heading in Markdown; keep issue numbers mid-line.

## Post-merge

1. Deploy p620 and razer after a bus announcement (`just p620`, `just deploy-via-p620 razer`). On each, check that
   `systemctl --user list-timers herdr-app-trim.timer` shows the timer (O4).
2. O2: on p620, sample the owner's window's RSS and CPU every 10 minutes for 2 hours, with
   `journalctl --user -u herdr-app-trim`. Pass per the spec's O2 rule; report a no-idle-gap overrun as the D5 limit.
3. O3: ask the owner after 2 hours.
4. p510: only with the owner's go. The trim logs `skip: not idle` there (no guarded upgrade), so it never restarts.

## Tests

- `node home/development/herdr-app/mods/plan-progress/test.mjs` and `.../actions/test.mjs` → ok
- `herdr-app check` on reviewer, plan-progress and actions → check passed
- p620 and razer toplevel builds succeed
- `herdr-app-trim --dry-run` → one `skip:` or `would restart:` line, no restart

## Rollback

Set `programs.herdrApp.trim.enable = false`, or revert the merge commit, and deploy. The tick changes revert with
the merge commit.

## Deviations

None yet.

## Evidence

## Review triage
