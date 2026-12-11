---
status: draft
issue: 3616
spec: spec/2026-12-11-3616-herdr-tui-parity.md
tiers:
  1: "standard — the attach actions, the plugin skeleton and its Nix packaging; fixture test.sh plus a live probe"
  2: "standard — the issues pane script with fzf; fixture test against a stub gh"
  3: "standard — the actions pane with its active-run cadence; fixture test against a stub gh"
  4: "standard — the reviewer pane (diff and staging); fixture test in a temp git repo"
  5: "standard — plan-progress follows the newest task on an unnumbered branch; its existing test.sh grows a case"
  6: "light — the gitlab pane, the issues pane's shape with glab; fixture test"
  7: "standard — the agent-plans pane, which finds its terminal through the TUI; fixture test"
  8: "light — two popup actions (markdown browser, lazygit); fixture test of the commands they open"
  9: "light — docs only; markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review; every step is the manager's, so a provider other than Claude"
files:
  - home/development/herdr-plugins/freund/herdr-plugin.toml
  - home/development/herdr-plugins/freund/lib.sh
  - home/development/herdr-plugins/freund/attach.sh
  - home/development/herdr-plugins/freund/attach-all.sh
  - home/development/herdr-plugins/freund/open.sh
  - home/development/herdr-plugins/freund/issues.sh
  - home/development/herdr-plugins/freund/actions.sh
  - home/development/herdr-plugins/freund/reviewer.sh
  - home/development/herdr-plugins/freund/gitlab.sh
  - home/development/herdr-plugins/freund/agent-plans.sh
  - home/development/herdr-plugins/freund/markdown.sh
  - home/development/herdr-plugins/freund/lazygit.sh
  - home/development/herdr-plugins/freund/test.sh
  - home/development/herdr-plugins/plan-progress/plan-pane.sh
  - home/development/herdr-plugins/plan-progress/test.sh
  - home/development/herdr.nix
  - docs/applications/herdr.md
  - plan/2026-12-11-3616-herdr-tui-parity.md
dependencies: []
---

# Plan: the herdr TUI with the same features as our herdr-app mods

The approved spec's decisions, carried over:

- **D1. Agents in the TUI.** The TUI's server and herdr-app's hc core hold separate terminals. A plugin action
  "hc: attach terminal" picks one hc terminal (fzf over `hc ls`: place, agent, status) and opens a TUI tab named
  after its place, whose pane runs `hc attach <address>`. "hc: attach all" opens one tab per live hc terminal not
  yet attached, one TUI workspace per herdr-app space. Closing a tab leaves the hc terminal running. Each attach pane
  reports its agent to the TUI (`pane.report_agent`), if the TUI honours that for such a pane (the main risk; step 1
  checks it first).
- **D2. Mod by mod** (all 16 mods in the owner's layout):

  | herdr-app mod | Decision | TUI counterpart |
  | --- | --- | --- |
  | spaces | built in | TUI workspaces; "hc: attach all" groups by space |
  | freund-tabs | built in | TUI tabs |
  | splits | built in plus installed plugin | TUI splits; herdr-splits for Neovim |
  | workspace-chrome | dropped (owner approved the spec) | app-only window chrome |
  | terminal-ids | built in plus installed plugin | TUI pane titles; auto-title |
  | freund-agents | installed plugin | herdr-radar, plus D1's agent status |
  | workspace-status | built in | the tab-bar command `home/development/herdr.nix` already sets |
  | herdr-nvim | built in plus installed plugin | Neovim in a pane; herdr-splits |
  | plan-progress | installed (ours) | `nixos.plan-progress`, plus the unnumbered-branch rule (step 5) |
  | gitview | installed plugin plus an action | herdr-file-viewer, plus "git: lazygit" popup (step 8) |
  | markdown-browser | rebuilt (small) | "markdown: browse" popup (step 8) |
  | issues | rebuilt | `issues` pane (step 2) |
  | actions | rebuilt | `actions` pane (step 3) |
  | reviewer | rebuilt (owner decision) | `reviewer` pane (step 4) |
  | gitlab | rebuilt | `gitlab` pane (step 6) |
  | agent-plans | rebuilt | `agent-plans` pane (step 7) |

- **D3. One new plugin, `nixos.freund`,** in `home/development/herdr-plugins/freund/`, packaged like plan-progress
  (`home/development/herdr.nix:39-53` and `:464`): `runCommand` copies the files, substitutes `@bash@` and `@path@`
  (its own `PATH`: herdr runs plugin commands with a minimal one), fails on a leftover `@name@`, and
  `xdg.configFile."herdr/plugins/nixos.freund"` links it when `programs.herdrSkill.enable`.
- **D4. Rebuilt panes:** each is a `[[panes]]` entry (placement `split`, opened to the right of the focused pane in
  its folder by `open.sh <entrypoint>`, the plan-progress `open.sh` pattern) plus an `[[actions]]` entry.
  - A pane works on the repository of the folder it opened in, not the focused pane.
  - Its shape is fzf: a list, a preview, the keys in the header, reloaded by a background timer through
    `fzf --listen` and by `ctrl-r`. Enter previews; `ctrl-o` opens the item in the browser; `ctrl-y` copies its link.
  - No loop faster than 5 s. A pane polls only while it is open.
- **D5. Shared code** in `lib.sh`: the repository and its host (`git remote get-url origin`, GitHub or GitLab), the
  fzf reload timer, the clipboard copy (`wl-copy`) and the browser opener (`xdg-open`). Each pane script sources it
  from `$HERDR_PLUGIN_ROOT`.

## Done when

| Outcome | Proven by | When |
| --- | --- | --- |
| O1 every mod in the owner's herdr-app layout has a recorded decision | step 9's docs table, all 16 mods, matching D2 | pre-merge |
| O2 each rebuilt mod works in the TUI on p620 with the same information and main actions | step 2-8 fixture tests pre-merge; Post-merge 2 live check with a screenshot each | post-merge |
| O3 the TUI plugins are installed by Home Manager on p620 and razer | `herdr plugin list` on both shows local Nix store paths | post-merge |
| O4 the owner can switch between herdr-app and the TUI the same day without losing terminals or agents | Post-merge 3: attach all, type in one, close the TUI, `hc ls` unchanged | post-merge |
| O5 the docs have the mod-to-TUI table | step 9, markdownlint | pre-merge |

## Steps

1. The plugin skeleton and the attach actions (D1, D3, D5).
   - `herdr-plugin.toml`: `id = "nixos.freund"`, `min_herdr_version = "0.9.0"`, `platforms = [ "linux" ]`; actions
     `attach` ("hc: attach terminal") and `attach-all` ("hc: attach all"), contexts `pane` and `workspace`.
   - `lib.sh`: D5's helpers.
   - `attach.sh`: `hc ls` → fzf rows `place · agent · status · address` (live terminals only, razer's included) →
     `herdr tab create` named after the place, in the workspace named after the space (create it if missing), with
     the command `hc attach <address>`. Then `herdr pane report_agent` for that pane with hc's agent and status.
   - `attach-all.sh`: the same for every live terminal that no TUI pane attaches yet: a pane's command line contains
     `hc attach <address>` (`herdr api snapshot`).
   - `test.sh`: stubs for `hc`, `herdr` and `fzf` on `PATH`, as plan-progress's `test.sh` does. It asserts the herdr
     calls for one pick, for attach-all with one terminal already attached (that one is skipped), and for a remote
     `razer/t3` address. Prints `ok`.
   - `home/development/herdr.nix`: `freundPlugin` and its link, per D3; `PATH` has coreutils, gnugrep, gnused, jq,
     fzf, curl, gh, glab, git, delta, glow, lazygit, wl-clipboard, xdg-utils, herdr and hc (`pkgs.customPkgs.hc`
     or whichever attribute ships `hc`: find it in `home/development/herdr-app.nix`).
   - Verify:
     - `bash home/development/herdr-plugins/freund/test.sh` → ok;
     - `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.activationPackage` builds;
     - **the risk probe, on p620 before any other step:** after linking the built plugin by hand into a scratch copy
       (`herdr plugin link <store path>`), run "hc: attach terminal" on one idle agent. Check that the pane shows the
       agent and that `herdr api snapshot` reports its agent status. Also check that the TUI's prefix keys still
       work inside `hc attach`, and that hc's detach key does not close the TUI pane. If the status is not honoured,
       stop and return to the owner with the fallback in the spec's Risks (a `hc: agents` pane).
   Deps: none
   Traps:
   - Never run bare `herdr` from inside a herdr-app pane (`docs/applications/herdr.md:375`). Do the live probe in a
     TUI launched in its own terminal window, and never `herdr server stop`.
   - Do not type into the owner's agents during the probe. Attach to an idle one, and detach without sending keys.
2. `issues.sh` and its `[[panes]]`/`[[actions]]` entries: `gh issue list --json number,title,state,author,updatedAt`
   rows; `alt-o` open (default), `alt-c` closed, `alt-m` mine (`--assignee @me`); preview `gh issue view <n>`;
   `ctrl-o` and `ctrl-y` per D4; reload every 60 s.
   - Verify: `test.sh` grows an issues case: a stub `gh` returns fixture JSON; `issues.sh --rows` (the list it would
     feed fzf) prints the expected rows, and `--rows --state closed` passes `--state closed` to `gh`.
   Deps: 1
   Traps: `gh` reads the repository from the folder; a non-GitHub folder shows one line saying so.
3. `actions.sh`: `gh run list --json databaseId,displayTitle,status,conclusion,headBranch,event,createdAt,url`,
   the current branch's runs first; preview `gh run view <id>`, plus `gh run view <id> --log-failed | tail -n 40`
   for a failed run. Reload every 10 s while any run is queued or in progress, else every 60 s: the timer reads
   `--rows`' first line, a `#active` marker.
   - Verify: `test.sh` grows an actions case: the order (own branch first), the marker for an active fixture, and
     no marker for an all-done fixture.
   Deps: 1
   Traps: none
4. `reviewer.sh`: rows are the files changed against the merge base with `origin/main` plus uncommitted ones, each
   marked staged, unstaged or committed; preview `git diff` (through `delta` when on `PATH`) for that file; `ctrl-s`
   stages or unstages it, then reloads. Agent turn snapshots are dropped (spec).
   - Verify: `test.sh` grows a reviewer case in a temp repository: one committed, one staged and one unstaged
     change give three rows with the right marks; `reviewer.sh --toggle <file>` stages an unstaged file.
   Deps: 1
   Traps: never stage from a reload; staging happens only on `ctrl-s`.
5. `home/development/herdr-plugins/plan-progress/plan-pane.sh`: on a branch with no number, follow the newest task
   across the repository's worktrees changed in the last 7 days, as the herdr-app mod does (`pickTask` in
   `home/development/herdr-app/mods/plan-progress/rows.js`): the worktree whose `intent/`, `spec/` or `plan/` file
   for its issue was modified most recently. Show `following <branch>` in the header.
   - Verify: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok, with a new case: `main` plus a
     worktree on `feat/43-x` with a fresh plan shows that plan and "following feat/43-x".
   Deps: none
   Traps: the plan-progress test runs the real `check_plan_evidence.py`; keep its fixtures valid.
6. `gitlab.sh`: issues and merge requests through `glab issue list` and `glab mr list` (`alt-i` and `alt-r` switch),
   preview `glab issue view` and `glab mr view`. A GitHub folder shows one line saying so.
   - Verify: `test.sh` grows a gitlab case with a stub `glab`.
   Deps: 1
   Traps: none
7. `agent-plans.sh`: the plan of the agent in the pane it opened beside. `open.sh` passes the focused pane's
   command line. When it is `hc attach <address>`, the address names the file
   `~/.config/herdr-app/data/agent-plans/<address>.json`, which the plan hook writes. The pane renders that file
   every 5 s: the plan's title, then its items marked done or open. No `hc attach`, or no file: one line saying so.
   - Verify: `test.sh` grows an agent-plans case: a fixture JSON renders its title and marks.
   Deps: 1
   Traps: read the hook's JSON shape from `~/.config/herdr-app/mods/agent-plans/hook/plan.py` before writing the
     renderer; never write to that folder.
8. Two popup actions: "markdown: browse" (`markdown.sh`: fzf over the repository's `*.md` files, preview
   `glow -s dark`, Enter opens the file in `glow -p` inside the popup) and "git: lazygit" (`lazygit.sh`: `lazygit`
   in the folder). Both are `[[panes]]` with placement `popup`.
   - Verify: `test.sh` grows a case that both scripts, with stub `glow` and `lazygit`, call them with the folder.
   Deps: 1
   Traps: none
9. `docs/applications/herdr.md`:
   - D2's table;
   - a "Use the TUI instead of herdr-app" section: start `herdr` in its own terminal window, then "hc: attach all";
   - the installed plugin list corrected to what `herdr plugin list` shows (15 on p620), with `nixos.freund` added.
   - Verify: `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues.
   Deps: 1-8
   Traps: line-initial issue numbers become headings; keep them mid-line.

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`), announcing on the agent bus first. p510 only
   with the owner's go.
2. O2 and O3: `herdr plugin list` on p620 and razer lists `nixos.freund` and `nixos.plan-progress` with Nix store
   paths. On p620, in a TUI in its own window: open each rebuilt pane beside an attached agent in this repository,
   with a screenshot each, and use its main key (Enter, `ctrl-o`).
3. O4: "hc: attach all" on p620; type a harmless character into a shell terminal (not an agent) and see it in
   herdr-app's view of the same terminal; close the TUI window; `hc ls` lists the same terminals as before.

## Tests

- `bash home/development/herdr-plugins/freund/test.sh` → ok
- `bash home/development/herdr-plugins/plan-progress/test.sh` → ok
- `nix build` of p620's and razer's toplevels
- `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues

## Rollback

Revert the merge. The TUI loses `nixos.freund`; hc terminals are untouched, since the plugin only attaches to them.

## Deviations

None yet.

## Evidence

## Review triage
