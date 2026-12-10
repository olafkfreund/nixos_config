---
status: approved
issue: 3601
spec: spec/2026-12-10-3601-herdr-app-github-actions.md
coders:
  1: codex   # another provider named: the owner asked for Codex and agy to implement (2026-12-10); small tricky logic
  3: agy     # another provider named (same request); runs after step 2, its Deps
tiers:
  1: "standard — new pure logic in rows.js with a Node fixture test, test.mjs"
  2: "standard — the view, commands and timer in main.js plus mod.json and NIXOS.md; check is herdr-app check"
  3: "standard — three config and code files (ours, layout, freund-tabs button) and docs; checks jq, build, lint"
  4: "heavy — a Home Manager move that changes three hosts' closures and deploys herdr-app to p510"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "agy (plan) — the owner asked for agy reviews on these tasks"
  - "claude (diff) — agent-team diff review of the Codex and agy steps (1, 3) by a fresh Claude"
  - "codex (diff) — agent-team diff review of the manager's steps (2, 4), a provider other than Claude"
files:
  - home/development/herdr-app/mods/actions/mod.json
  - home/development/herdr-app/mods/actions/main.js
  - home/development/herdr-app/mods/actions/rows.js
  - home/development/herdr-app/mods/actions/test.mjs
  - home/development/herdr-app/mods/actions/NIXOS.md
  - home/development/herdr-app.nix
  - home/development/herdr-app/layouts/freund.json
  - home/development/herdr-app/mods/freund-tabs/main.js
  - docs/applications/herdr.md
  - Users/olafkfreund/herdr.nix
  - Users/olafkfreund/profile.nix
  - Users/olafkfreund/p620_home.nix
  - Users/olafkfreund/razer_home.nix
  - Users/olafkfreund/p510_home.nix
  - plan/2026-12-10-3601-herdr-app-github-actions.md
dependencies: []
---

# Plan: follow GitHub Actions workflow runs in the Herdr app

Approved decisions, carried from the spec:

- **D1.** The mod is ours: `home/development/herdr-app/mods/actions/`, shipped by `ours` in
  `home/development/herdr-app.nix`, built like `plan-progress` (`mod.json`, `main.js`, pure `rows.js`, Node
  `test.mjs`, `NIXOS.md`).
- **D2.** A new `Users/olafkfreund/herdr.nix` takes `programs.herdrSkill.enable = true` and the packages
  `pkgs.herdr`, `pkgs.customPkgs.herdr-app`, `pkgs.customPkgs.herdr-core` and `pkgs.bun` (with their comments)
  out of `Users/olafkfreund/profile.nix`; `p620_home.nix`, `razer_home.nix` and `p510_home.nix` import it.
- **D3.** Read-only: `gh` and `git` reads only; no re-run, cancel or approve.
- Repository: `location()` as in `plan-progress`; a remote pane shows `no runs (remote pane)`. Local: `git
  rev-parse --show-toplevel`, `git branch --show-current` and `git remote get-url origin` with `plan-progress`'s
  read-only git flags; an origin not on `github.com` shows `not a GitHub repository`.
- Reads, with `cwd` the repository root, in parallel: `gh run list --branch <branch> --limit 5 --json
  databaseId,workflowName,displayTitle,headBranch,status,conclusion,createdAt,startedAt,updatedAt,url,event`, the same
  with `--limit 10` and no branch, and `gh run view <id> --json jobs` for at most 3 queued or in-progress runs, newest
  first.
- Rows: sections **This branch** and **Recent** (other branches, no duplicates). A run row: mark (`●` in progress,
  `◌` queued, waiting, requested or pending, `✓` success, `✗` failure, timed out or startup failure, `⊘` cancelled,
  `·` skipped, neutral or stale), workflow name, clipped title, branch (Recent only), age (`3m`, `2h`, `5d`). A
  running run lists its jobs indented, each with a mark and, while running, `steps n/m`.
- A click on a run opens its `url` (`cx.open_url`). A failed run has a `log` link: `gh run view <id> --log-failed`,
  the last 40 lines in an overlay (`openOverlay` / `closeOverlay`, as `plan-progress` shows its report).
- Polling: the focus key (machine and folder, app state only) is checked every 1 s; the branch is read with `git
  branch --show-current` every 5 s; either changing refreshes at once. Otherwise every 10 s while a shown run is
  queued or in progress, 60 s when none is, 300 s while the panel is hidden (the `gitlab` visibility test: side panel
  shown and the `actions` block active). Rows are cached per (machine, folder, branch); a refresh's result is shown,
  and its notifications fire, only when its key still matches. A detached HEAD (empty branch) shows only Recent.
- Notification: the last status per run id. A run on the focused branch that goes from queued or in progress to
  completed calls `notify({ title, body, level, timeout: 8000 })`: `✓ <workflow> passed` (level `info`) or
  `✗ <workflow> failed` (level `error`, any conclusion but success), body branch and title. A first sighting never
  notifies.
- Messages, one line each, never a raw error alone: `no runs (remote pane)`, `not a git repository`, `not a GitHub
  repository`, `gh is not logged in — run gh auth login` (gh's auth message), `no workflow runs`, otherwise
  `gh: <first stderr line>`.
- Layout: `{ "id": "actions", "type": "block", "content": { "mod": "actions" } }` in the side panel of
  `home/development/herdr-app/layouts/freund.json`, after `gitlab`; an `Actions` button beside GitLab in
  `freund-tabs/main.js`, and `actions` in the ids `syncPanel` restores.
- p510 is test-built and deployed only with the owner's go at that time; before the go, the owner is told that the
  p510 recipe runs `p510-clear-sessions`, which ends leftover desktop sessions there. Its end state is checked with
  `readlink -f /run/current-system` against the built generation and `systemctl --failed`.
- Rejected: `gh run watch`, GraphQL `checkSuites`, a mod in `herdr-mods`, importing all of `profile.nix` on p510,
  re-run and cancel buttons.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a GitHub panel lists this branch's latest runs and recent runs with name, branch, status and age | test.mjs fixtures; after the deploy, a shot of the panel | post-merge |
| O2 a running workflow shows its jobs and their state, updated while it runs | test.mjs jobs and intervals; after the deploy, a shot during CI | post-merge |
| O3 a run on the owner's branch that finishes shows a notification with its result | test.mjs transition cases; after the deploy, a PR's CI ending | post-merge |
| O4 a run opens in the browser and a failed job's log tail shows in the app | test.mjs log tail; after the deploy, a run click and a log link | post-merge |
| O5 the mod is installed and works on p620, razer and p510, herdr-app included on p510 | test builds, package parity; after the deploys, a known run on each host | post-merge |
| O6 the panel says plainly when there is nothing to show, never a raw error alone | test.mjs message cases | pre-merge |

## Steps

1. `home/development/herdr-app/mods/actions/rows.js` and `test.mjs` (new): the pure functions, no herdr or Node
   imports in `rows.js`:
   - `ghTarget(originUrl)` → `{ owner, repo }` or null for a URL not on `github.com` (https and `git@` forms);
   - `markOf(status, conclusion)` per the marks above; `ageOf(iso, now)` → `3m` / `2h` / `5d`;
   - `runRows({ branchRuns, recentRuns, jobs, branch, now })` → the two sections' rows (`kind` `section`, `run`,
     `job`), Recent without any run whose `headBranch` is the focused branch (not only ids already shown), and with
     no This branch section when `branch` is empty; job rows with `steps n/m` (steps completed / total) while
     the job runs;
   - `active(runs)` → the queued or in-progress runs, newest first, at most 3;
   - `intervalOf({ anyActive, hidden })` → 10000, 60000 or 300000 ms;
   - `finished(seen, runs, branch)` → `{ seen, notes }`: the new status map and the notifications per the rule above;
   - `logTail(text, n = 40)`; `messageOf({ remote, gitError, notGitHub, ghStderr, empty })` → the message line or null;
   - `test.mjs`: fixtures in `gh` JSON shape for every function above, including duplicates between sections, each
     mark, a first sighting, another branch, success and failure transitions, a 100-line log, and every message;
     a sixth run on the focused branch beside a run on another branch, an empty branch, and every message;
     it prints `ok`.
   - Verify: `node home/development/herdr-app/mods/actions/test.mjs` → ok.
   Deps: none
   Traps: the mod runtime has no Node APIs, so `rows.js` stays pure; `test.mjs` alone imports `node:` modules.
2. `home/development/herdr-app/mods/actions/main.js`, `mod.json` and `NIXOS.md` (new):
   - `mod.json`: `{ "place": "none", "title": "Actions" }`;
   - `main.js`: a `View` built on `plan-progress/main.js`'s `location()`, `locKey`, `seq` guard, per-key cache and
     1 s timer, with the refresh interval from `intervalOf` and the visibility test copied from the `gitlab` mod
     (`layout()`, `find(root, "panel")`, `find(body, "actions")`, `panel.hidden`, `body.active`). It runs the git and
     `gh` commands above through `exec`, passes their output to `rows.js`, renders the rows (a run row clickable to
     `cx.open_url(url)`, a `log` link on failed runs opening an overlay with `logTail`), and calls `notify` for each
     note `finished` returns. Under `checking()` it skips refresh, as `plan-progress` does; an overlay copy
     (`props()?.log`) returns from `init` before any timer, as `plan-progress` does for `props()?.report`. Branch
     reads, keys and the stale-result rule follow the Polling decision above.
   - `NIXOS.md`: what the mod reads, the polling, the notification and the messages, in the shape of
     `plan-progress/NIXOS.md`.
   - Verify: `herdr-app check home/development/herdr-app/mods/actions` → check passed; `node .../test.mjs` → ok.
   Deps: 1
   Traps: mods import only `gpui-kit`, `gpui-base` and `herdr`; `exec` with `{ cwd }` for repository commands.
3. `home/development/herdr-app.nix` line 96 (`ours`): add `"actions"`. `home/development/herdr-app/layouts/freund.json`
   (after the `gitlab` block, about line 227): the `actions` block. `home/development/herdr-app/mods/freund-tabs/main.js`
   (lines 161-163 and 181-184): `"actions"` in the list passed to `syncPanel`, and a `panelButton("actions",
   "Actions", …)` beside GitLab, with an icon shipped in `mods/actions/`. `docs/applications/herdr.md`: line 387
   names p510 with p620 and razer; a row
   `| \`actions\` | ours: GitHub Actions runs for the focused repository, jobs while running, a notification when one
   on your branch ends | — |` after the `plan-progress` row (line 408), and one paragraph after the `plan-progress`
   paragraph saying what the panel shows and that it reads through `gh`.
   - Verify: `jq -e '.. | objects | select(.id? == "actions") | .content.mod == "actions"'
     home/development/herdr-app/layouts/freund.json` → true; after step 2, the `linkFarm` `herdr-app-sync-source`
     in `herdr-app.nix` (built by `just test-host p620`) contains `mods/actions/main.js`;
     `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues.
   - Verify also: `herdr-app check home/development/herdr-app/mods/freund-tabs` → check passed.
   Deps: 2 (the link farm needs `mods/actions/`)
   Traps: the layout and the docs nav are hand-synced files; no `mkdocs*.yml` change is needed (no new page).
4. `Users/olafkfreund/herdr.nix` (new), `Users/olafkfreund/profile.nix` (line 163, lines 208-221),
   `p620_home.nix`, `razer_home.nix` and `p510_home.nix` (their `imports`):
   - move `programs.herdrSkill.enable = true;` and the `pkgs.herdr`, `pkgs.customPkgs.herdr-app`,
     `pkgs.customPkgs.herdr-core` and `pkgs.bun` lines, with their comments, into the new file as
     `{ pkgs, ... }: { programs.herdrSkill.enable = true; home.packages = [ … ]; }`; import it from the three host
     home files.
   - Red, before the move: `nix eval .#nixosConfigurations.p510.config.home-manager.users.olafkfreund.programs.herdrSkill.enable`
     → false.
   - Verify: the same eval → true; `just test-host p620` and `just test-host razer` succeed; the p510 test build
     only after the owner's go for p510 (ask then), and it succeeds;
     `nix eval --json …home.packages --apply 'map (p: p.name)'` sorted for p620 and for razer is identical on
     `origin/main` and on this branch.
   Deps: none
   Traps: p510's test build runs on p620 (`just test-host p510` evaluates and builds locally; never build or deploy
   on p510 itself without the owner's OK); `home.packages` lists merge across files, so no `mkForce`; explicit
   imports only.

## Post-merge

1. `just validate`; `just test-host p620` and `razer`; announce on `#agents:freundcloud.org.uk`; deploy p620 and
   razer (via p620).
2. Ask the owner for the p510 go; then announce on the bus, run the Justfile's p510 recipe, and check 0 failed
   units in one ssh call.
3. O5: on each host, the Actions panel opened on this repository shows a known run (that host's `gh` login).
4. O1, O2: `herdr-app shot` of the panel on this repository's space, once idle and once while a PR's CI runs.
5. O3, O4: the owner sees the notification when a PR's CI on their branch ends; a click on a run opens its URL;
   the `log` link on a failed run opens its failed-step log.

## Tests

- `node home/development/herdr-app/mods/actions/test.mjs` → ok
- `herdr-app check home/development/herdr-app/mods/actions` → check passed
- `just test-host p620`, `just test-host razer` → build; the p510 test build after the owner's go → build
- package-list parity for p620 and razer → identical

## Rollback

Revert the merge and redeploy the three hosts. p510 loses herdr-app again; nothing else stores state (the mod keeps
its seen-run map in memory only).

## Deviations

- Step 3: the Actions button uses the icon the pinned gitlab mod already ships (`mods/gitlab/icons/pipeline.svg`)
  instead of a new icon in `mods/actions/`, so no file outside `files:` is added.

## Evidence

- O6: `node home/development/herdr-app/mods/actions/test.mjs` → ok (every messageOf case)
- 1: aa4c35495
- 1: `node home/development/herdr-app/mods/actions/test.mjs` → ok
- 2: home/development/herdr-app/mods/actions/main.js
- 2: `herdr-app check home/development/herdr-app/mods/actions` → check passed
- 3: `jq -e '.. | objects | select(.id? == "actions") | .content.mod' <freund.json>` → "actions", exit 0
- 3: `herdr-app check home/development/herdr-app/mods/freund-tabs` → check passed
- 3: `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues
- 3: `nix-store -qR <p620 toplevel> | grep herdr-app-sync-source` → its mods/actions holds main.js, rows.js, mod.json
- 4: Users/olafkfreund/herdr.nix
- 4 red: `nix eval .#nixosConfigurations.p510.config.home-manager.users.olafkfreund.programs.herdrSkill.enable` → false
- 4: `nix eval .#nixosConfigurations.p510.config.home-manager.users.olafkfreund.programs.herdrSkill.enable` → true
- 4: `just test-host p620` → exit 0
- 4: `just test-host razer` → exit 0
- 4: `nix build .#nixosConfigurations.p510.config.system.build.toplevel --no-link` → exit 0, after the owner's go
- 4: `sorted home.packages names of p620 and razer, HEAD vs branch` → p620 589 = 589, razer 567 = 567, 0 diffs

## Review triage

- codex-plan r1: not obtained (server_exited: the agent-mcp server restarted mid-run; retried as r2)
- agy-plan r1: not obtained (server_exited, as above)
- codex-plan r2: 8 findings
- codex-plan r2 F1 a p510 test build is scheduled before the owner's go => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-plan r2 F2 the p510 recipe ends desktop sessions; check the generation too => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-plan r2 F3 no Actions button or space restore in freund-tabs => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-plan r2 F4 the focus key has no branch, so a checkout is missed => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-plan r2 F5 Recent must exclude every run on the focused branch => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-plan r2 F6 O4's run click is never checked => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-plan r2 F7 O5 checks a folder, not that the mod reads runs => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-plan r2 F8 step 3 depends on step 2 and is not light => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- agy-plan r2: 6 findings
- agy-plan r2 F1 no Actions button or space restore => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- agy-plan r2 F2 step 3 depends on step 2 => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- agy-plan r2 F3 O1 and O2 need their post-deploy shots => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- agy-plan r2 F4 a detached HEAD passes an empty branch => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- agy-plan r2 F5 a log overlay copy would start its own timer => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- agy-plan r2 F6 docs line 387 names only p620 and razer => fixed (plan/2026-12-10-3601-herdr-app-github-actions.md)
- codex-diff r1: 5 findings
- codex-diff r1 F1 [blocker] a result can notify after focus left its folder => fixed (9123f6242)
- codex-diff r1 F2 an uncached new branch keeps the old branch's rows => fixed (9123f6242)
- codex-diff r1 F3 gh reads ignore the origin's owner/repo (forks) => fixed (9123f6242)
- codex-diff r1 F4 hidden runs take job reads and set the 10 s pace => fixed (9123f6242)
- codex-diff r1 F5 the Actions paragraph sits in the TUI section => fixed (9123f6242)
- claude-diff r1: 6 findings
- claude-diff r1 F1 [blocker] show() repaints on the outer cx after awaits => rejected: plan-progress/main.js:35 does the same and works deployed
- claude-diff r1 F2 busy stays set when a newer refresh returns early => fixed (9123f6242)
- claude-diff r1 F3 a run left in progress notifies when its branch is next focused => rejected: the plan's focused-branch rule; watched in the O3 check
- claude-diff r1 F4 the Actions paragraph sits in the TUI section => fixed (9123f6242)
- claude-diff r1 F5 ghTarget rejects ssh:// and user@ GitHub origins => fixed (9123f6242)
- claude-diff r1 F6 summary that steps 1-4 match the plan => rejected: not a defect
