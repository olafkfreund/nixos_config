---
status: approved
issue: 3601
intent: intent/2026-12-10-3601-herdr-app-github-actions.md
---

# Spec: follow GitHub Actions workflow runs in the Herdr app

## Decisions

- **D1.** The mod lives in this repository, in `home/development/herdr-app/mods/actions/`, and ships through `ours`
  in `home/development/herdr-app.nix`, like `plan-progress` (owner, 2026-12-10).
- **D2.** herdr-app reaches p510 through a new shared Home Manager file, `Users/olafkfreund/herdr.nix`, imported by
  `p620_home.nix`, `razer_home.nix` and `p510_home.nix`. It holds what moves out of `profile.nix`:
  `programs.herdrSkill.enable = true` and the packages `pkgs.herdr`, `pkgs.customPkgs.herdr-app`,
  `pkgs.customPkgs.herdr-core`, plus bun, which the herdr plugins need (owner, 2026-12-10).
- **D3.** Read-only: the mod reads through `gh` and `git` and changes nothing on GitHub.

## Design

### The mod: `home/development/herdr-app/mods/actions/`

The files follow `plan-progress`: `mod.json` (`{ "place": "none", "title": "Actions" }`), `main.js` (the view, the
commands and the timer), `rows.js` (pure functions from command output to rows, tested by Node), `test.mjs` and
`NIXOS.md`.

- **Which repository.** The focused pane's folder and machine come from the same `location()` code as
  `plan-progress`. For a remote pane the panel shows `no runs (remote pane)`. For a local pane:
  - `git rev-parse --show-toplevel` and `git branch --show-current` (with the read-only flags `plan-progress`
    uses), run in that folder;
  - `git remote get-url origin`: if the URL is not on `github.com`, the panel says `not a GitHub repository`.
- **What it reads.** These run with `cwd` set to the repository root, in parallel:
  - **this branch:** `gh run list --branch <branch> --limit 5 --json
    databaseId,workflowName,displayTitle,headBranch,status,conclusion,createdAt,startedAt,updatedAt,url,event`;
  - **recent:** the same with `--limit 10` and no branch.
  - **jobs:** for each run that is queued or in progress (at most 3, newest first), `gh run view <id> --json
    jobs`. That gives each job's name, status and conclusion, and its steps' status, so the row can show
    `steps 4/9`.
- **Rows.**
  - Sections: **This branch** (its runs) and **Recent** (runs on other branches, no duplicates).
  - Each run row: a mark (`●` running, `◌` queued or waiting, `✓` success, `✗` failure, timed out or startup
    failure, `⊘` cancelled, `·` skipped or neutral), then the workflow name, the title clipped, the branch (Recent
    only) and the age (`3m`, `2h`, `5d`).
  - A running run shows its jobs indented, each with its mark and, while running, `steps n/m`.
- **Actions.**
  - A click on a run opens its `url` in the browser (`cx.open_url`).
  - A failed run has a `log` link that runs `gh run view <id> --log-failed` and opens its last 40 lines in an
    overlay, the way `plan-progress` opens the plan report (`openOverlay` and `closeOverlay`).
- **Polling.** A 1 s timer checks the focus key, as `plan-progress` does: a new repository or branch refreshes at
  once. Otherwise the panel refreshes:
  - every 10 s while a run on screen is queued or in progress;
  - every 60 s while none is;
  - every 300 s while the panel is hidden, using the same visibility test as `gitlab` (the side panel shown with
    the `actions` block active).

  A `seq` guard drops a refresh that finishes after the focus moved, and rows are cached per repository and branch.
- **Notification.** For each run it has seen, the mod keeps the last status by run id. A run on the focused branch
  that goes from queued or in progress to completed calls `notify({ title, body, level, timeout: 8000 })`:
  - title: `✓ <workflow> passed` or `✗ <workflow> failed`;
  - body: branch and title;
  - level: `info` on success, `error` otherwise.

  The first time a run is seen never notifies.
- **Messages (O6).** Each takes the panel's single line; a raw `gh` error is never shown alone.
  - `no runs (remote pane)`;
  - `not a git repository`;
  - `not a GitHub repository`;
  - `gh is not logged in — run gh auth login` when `gh` exits with its auth message;
  - `no workflow runs` when both lists are empty;
  - otherwise `gh: <first line of stderr>`.
- **Layout and button.** A block `{ "id": "actions", "type": "block", "content": { "mod": "actions" } }` goes in
  the side panel of `home/development/herdr-app/layouts/freund.json`, after `gitlab`. An `Actions` button goes in
  `home/development/herdr-app/mods/freund-tabs/main.js` beside the GitLab one, and `actions` joins the panel ids a
  space restores (`syncPanel`), so the panel can be opened and comes back after a space switch.
- **Branch changes.** The focus key (machine and folder, app state only) is checked every 1 s. The branch is read
  with `git branch --show-current` every 5 s: a checkout in the same folder refreshes at once. Results are cached
  and shown, and notifications fire, only for the key (machine, folder, branch) they were read for. A detached
  HEAD (empty branch) shows only Recent.
- **Docs.** The mod's `NIXOS.md`, a row in the mod table and a paragraph in `docs/applications/herdr.md`, whose
  "On p620 and razer the desktop app runs" line names p510 too.

### p510: `Users/olafkfreund/herdr.nix`

The four package lines and `programs.herdrSkill.enable` move out of `Users/olafkfreund/profile.nix` (lines 163 and
208-221) into the new file. The bun comment moves with them. The file goes into the `imports` of
`p620_home.nix`, `razer_home.nix` and `p510_home.nix`. p620 and razer get the same closure as before, because
they import both files; p510 gains herdr, herdr-app, herdr-core, bun, the herdr skill, the `hc-core-ensure` user
unit and the herdr-app mod sync.

## Alternatives rejected

- **`gh run watch`.** It is blocking and prints for a terminal; the panel needs data.
- **The GitHub GraphQL API (`gh api graphql`).** Its `checkSuites` path is more complicated than `gh run list` and
  gives no extra field this panel uses.
- **A mod in `olafkfreund/herdr-mods` beside `gitlab`.** D1.
- **Importing all of `profile.nix` on p510.** It would bring the rest of the workstation profile onto the media
  server (D2).
- **Re-run and cancel buttons.** The intent keeps this task read-only (D3).

## Risks

- **API rate.** `gh` is limited to 5000 requests an hour. In the worst case, a run in progress with the panel
  open, a refresh costs 2 lists plus up to 3 job reads every 10 s, about 1800 an hour. A hidden panel or idle
  runs cost far less.
- **p510 deploy.** It builds herdr-app (Rust, gpui) for p510, which p620's cache serves. `hc-core-ensure` starts a
  user unit on p510. The Justfile's p510 recipe first runs `p510-clear-sessions`, which ends the owner's leftover
  desktop sessions there. p510 is test-built and deployed only with the owner's go at that time, after being told
  that; its end state is checked with `readlink -f /run/current-system` and `systemctl --failed`.
- **Moving the package lines.** If an import is missed, p620 or razer lose herdr-app. The test builds and a
  comparison of the package list catch it (Verification O5).

## Verification

- O1: `node home/development/herdr-app/mods/actions/test.mjs`, with fixtures of `gh run list` output, checks:
  sections, marks, workflow, title, branch and age, and no duplicates between sections. `herdr-app check
  home/development/herdr-app/mods/actions` passes. After the deploy, a `herdr-app shot` of the panel on this
  repository's space shows its runs.
- O2: `test.mjs` turns a `gh run view --json jobs` fixture into job rows with `steps n/m`, and the interval is 10 s
  with a run in progress, 60 s without and 300 s hidden. After the deploy, a shot while this repository's CI is
  running shows its jobs.
- O3: `test.mjs` checks that a run going from in progress to completed on the focused branch gives one
  notification with the right title and level, a first sighting gives none, and another branch gives none. After
  the deploy, the owner sees the notification when a PR's CI on their branch ends.
- O4: the run's `url` is opened by `cx.open_url`. `test.mjs` checks that the log overlay keeps the last 40 lines.
  After the deploy, a click on a run opens that run's URL in the browser, and separately the `log` link on a
  failed run opens its failed-step log.
- O5:
  - `just test-host p620`, `just test-host razer` and `just test-host p510` succeed;
  - `nix eval` of `home.packages` names on p620 and razer gives the same list before and after the move;
  - after the deploys (p510 with the owner's go), the Actions panel on each host, opened on this repository,
    shows a known run (that host's `gh` login reads it).
- O6: `test.mjs` checks each message: remote pane, not a git repository, not GitHub, `gh` not logged in, no runs,
  and another `gh` error. None of them returns a raw error alone.
