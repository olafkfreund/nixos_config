---
status: draft
issue: 3646
spec: spec/2026-12-12-3646-herdr-app-idle-timers.md
coders:
  2: "codex — the owner asked for Codex to code; steps 2-4 are independent JS edits with their own checks"
  3: "codex — same handoff as step 2"
  4: "codex — same handoff as step 2"
tiers:
  1: "light — one substituteInPlace in a package's postInstall; check greps the built mod"
  2: "standard — timer cadence and a notify-on-change guard; check is the existing test.mjs"
  3: "light — one interval constant; check is herdr-app check"
  4: "standard — a visibility gate with a catch-up refresh; check is herdr-app check plus a grep"
  5: "light — delete one JSON block; check is jq"
  6: "light — documentation; check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review; Codex implements steps 2-4, so its review is of the whole diff by a fresh run"
files:
  - pkgs/herdr-gitview/default.nix
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/test.mjs
  - home/development/herdr-app/mods/freund-agents/main.js
  - home/development/herdr-app/mods/reviewer/main.js
  - home/development/herdr-app/layouts/freund.json
  - docs/applications/herdr.md
  - plan/2026-12-12-3646-herdr-app-idle-timers.md
dependencies: []
---

# Plan: herdr-app idle mod timers

Cut idle timer work on herdr-app's UI thread in the `freund` layout, keeping every view the owner uses up to date.
Approved decisions (spec): gitview drops its 100 ms follow timer (the 300 ms `stale()` already checks follow);
plan-progress falls back to 30 s with unchanged focus and notifies only on changed rows; freund-agents redraws every
30 s; the reviewer panel skips timer refreshes while hidden and catches up when shown; the `gitlab` block leaves the
`freund` layout; the 250 ms spaces scan (inside the herdr-app binary) goes upstream as a drafted report.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the UI thread does less idle work than 171 wakeups/s and 13% CPU | the same 10 s main-thread measurement on p620 after the switch | post-merge |
| O2 nothing the owner sees stops updating | test.mjs, herdr-app check on each changed mod, the built gitview grep; the owner's look | pre-merge |
| O3 the owner no longer notices typing lag | the owner's report | post-merge |

## Steps

1. `pkgs/herdr-gitview/default.nix` postInstall: after the `cp`, `substituteInPlace
   $out/share/herdr-gitview/herdr-app/mods/gitview/main.js --replace-fail` the block that starts
   `if (this.follow) cx.timer.every(100, (cx) => {` and its four following lines (through `});`) with nothing.
   → verify: build `.#nixosConfigurations.p620.pkgs.customPkgs.herdr-gitview`; `grep -c 'every(100'` on the built
   `main.js` → 0, and `every(300` still present.
   Deps: none
   Traps: `--replace-fail` must match the text exactly, so a package bump that changes it fails the build loudly.
2. `home/development/herdr-app/mods/plan-progress/main.js:37-46`: `onTick` refreshes on a focus change or every 12th
   tick (30 s) instead of every 2nd; update its comment. `show()` stores and notifies only when the new rows differ
   from `this.byLoc.get(key)` (compare `JSON.stringify`), and always for the first rows of a key.
   → verify: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok (update any fixture that expects
   the 5 s cadence); `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed.
   Deps: none
   Traps: render() shows only the focused key's rows; a first visit must still render.
3. `home/development/herdr-app/mods/freund-agents/main.js:105`: `cx.timer.every(5000, …)` → `30000`, with a one-line
   comment why (#3646).
   → verify: `herdr-app check home/development/herdr-app/mods/freund-agents` → check passed.
   Deps: none
   Traps: none
4. `home/development/herdr-app/mods/reviewer/main.js:164`: the 10 s timer calls `this.refresh(cx)` only when the
   panel is visible: add a `visible()` like the gitlab mod's (layout `panel`/`panel-body`, `!panel.hidden &&
   body.active === "review"`, true when the reviewer is not in a panel). When it skips, set `this.behind = true`;
   in `render`, when visible and `this.behind`, clear it and start one refresh. The turn tracker (`initTracker`), the
   dialog copy and explicit commands are unchanged.
   → verify: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed; `grep -n 'behind'` shows the
   gate and the catch-up.
   Deps: none
   Traps: render must not refresh on every frame: only when `behind` is set.
5. `home/development/herdr-app/layouts/freund.json`: delete the `{ "id": "gitlab", "type": "block", "content": {
   "mod": "gitlab" } }` element from the panel body list.
   → verify: `jq empty` on the file passes and `jq '[..|objects|select(.mod?=="gitlab")]|length'` → 0.
   Deps: none
   Traps: keep `gitlab` in herdr-app.nix's `mods` list; other layouts may use it.
6. `docs/applications/herdr.md`, herdr-app section: a short "Idle cost" note listing the cadences above and that
   spaces' 250 ms scan is upstream.
   → verify: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors.
   Deps: 1-5

## Post-merge

1. Announce on the bus, then `just p620` and `just deploy-via-p620 razer`. p510 only with the owner's OK.
2. herdr-app reloads mods on sync; reopen the window if a mod shows the old code (owner's choice).
3. O1: measure the UI thread for 10 s (`voluntary_ctxt_switches`, main-thread `utime+stime`), compare with 171/s, 13%.
4. Draft the spaces report with `herdr-app feedback "spaces mod: checkNew runs every 250 ms …"` for the owner.
5. O3: ask the owner.

## Tests

- `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- `herdr-app check` on plan-progress, freund-agents and reviewer → check passed
- p620 toplevel build succeeds

## Rollback

Revert the merge commit and switch; herdr-app-sync restores the previous mods and layout.

## Deviations

None yet.

## Evidence

## Review triage
