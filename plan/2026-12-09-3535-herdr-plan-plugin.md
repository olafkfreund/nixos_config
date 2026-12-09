---
status: draft
issue: 3535
spec: spec/2026-12-09-3535-herdr-plan-plugin.md
tiers:
  1: "light — moves two existing wrappers into one shared file; checked by evaluation and a host build"
  2: "standard — new shell logic for the pane, the actions and the link pattern, with a fixture test"
  3: "standard — a package and an activation step copied from the zoetrope pattern; checked by host builds"
  4: "light — documentation only"
reviewers:
  - codex # plan review: not every step is light
  - codex-diff # diff review by a provider other than the implementer (Claude)
files:
  - home/development/plan-commands.nix # new: the shared plan-status and plan-report wrappers
  - home/development/herdr-app.nix # imports plan-commands.nix instead of defining them
  - home/development/herdr-plugins/plan-progress/** # new: the plugin
  - home/development/herdr.nix # package, install and activation
  - docs/applications/herdr.md # installed plugins and how to open the pane
  - plan/2026-12-09-3535-herdr-plan-plugin.md
dependencies: []
---

# Plan: herdr TUI plan-progress plugin with Ctrl+click on plan links

Make the p620 prototype permanent as the herdr plugin `nixos.plan-progress`:

- **Source:** the plugin lives in `home/development/herdr-plugins/plan-progress/`.
- **Install:** it is packaged with absolute store paths and installed by Home Manager on every host with
  `programs.herdrSkill.enable` (p620, razer), the way zoetrope is in `home/development/herdr.nix`.
- **Pane:** it shows a task plan's steps, Done-when outcomes and, once every step is done, the report's gap line. It
  refreshes every 5 s and clips each line to the pane's width.
- **Choosing the plan:** `$PLAN_FILE` when set. Otherwise the newest `plan/*-<n>-*.md` for the first number in the
  branch name. Otherwise `no plan (<branch>)`, or `no plan (not a git repo)` outside a repository.
- **Actions:**
  - `open` opens the pane beside the focused pane;
  - `open-plan` is called by the link handler `plan-link`, pattern
    `^file://[^?#]*/plan/\d{4}-\d{2}-\d{2}-\d+-[^/?#]+\.md$`, on a Ctrl+click of an OSC 8 `file://` link. It opens
    that plan with `PLAN_FILE` set.
- **Commands:** `plan-status` and `plan-report` move to `home/development/plan-commands.nix`, which both modules import,
  so the pane and the herdr-app sidebar use the same main-branch store copy of `scripts/check_plan_evidence.py`.
- **No key** is bound: the pane opens from the palette (prefix+shift+p) and by Ctrl+click.
- **p510** is not built or deployed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the palette action opens a split pane showing the folder's plan: steps, outcomes and the gap count | `bash home/development/herdr-plugins/plan-progress/test.sh` passes (fixture frames), then the palette check on p620 and razer | pre-merge |
| O2 the pane updates within 10 seconds of an Evidence change | edit a task plan's Evidence on p620 and watch the pane | post-merge |
| O3 a folder without a task plan says no plan and why | `test.sh` checks `no plan (main)` and `no plan (not a git repo)` | pre-merge |
| O4 Ctrl+click on a file:// plan link opens that plan's pane; other links unchanged | `test.sh` pattern and fake-herdr checks, then a real Ctrl+click on p620 | post-merge |
| O5 installed by Home Manager on p620 and razer, survives a reboot, prototype unlinked | `herdr plugin list` on both hosts after the deploy, and on p620 after a reboot | post-merge |

## Steps

1. `home/development/plan-commands.nix` (new) and `home/development/herdr-app.nix:67-73`: move the `planStatus` and
   `planReport` wrappers into `plan-commands.nix` as `{ pkgs }: { status = …; report = …; }`. The script path becomes
   `../../scripts/check_plan_evidence.py` relative to the new file, which is in the same folder, so it stays the same.
   `herdr-app.nix` then uses `planCommands = import ./plan-commands.nix { inherit pkgs; };` and puts
   `planCommands.status` and `planCommands.report` in `home.packages`.
   → verify by `just check-syntax` and by checking that
   `nix eval --raw .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.path` builds unchanged
   in `just test-host p620`.
   Deps: none
   Traps: explicit imports only (an `import` of a path, no `readDir`); keep the comment that says why the store copy
   is used.
2. `home/development/herdr-plugins/plan-progress/` (new): write the plugin.
   - `herdr-plugin.toml`: id `nixos.plan-progress`, `min_herdr_version = "0.9.0"`, `platforms = ["linux"]`. It has
     pane `pane` (split, command `@bash@ $HERDR_PLUGIN_ROOT/plan-pane.sh`), actions `open` and `open-plan`, and link
     handler `plan-link` with the pattern above.
   - `plan-pane.sh`: the prototype's loop. Tools are `@jq@`, `@git@`, `@tput@`, `@planStatus@` and `@planReport@`;
     `--once` prints one frame without clearing the screen.
   - `open.sh`: reads the focused pane's `cwd` from `HERDR_PLUGIN_CONTEXT_JSON`, falling back to `@herdr@ pane current`,
     then runs `@herdr@ plugin pane open --plugin nixos.plan-progress --entrypoint pane --placement split --direction
     right --cwd <dir>`.
   - `open-plan.sh`: percent-decodes `HERDR_PLUGIN_CLICKED_URL` with `@python3@ -I`, exits 1 with a message if the
     file is missing, then opens the pane with `--cwd <repo> --env PLAN_FILE=<path>`.
   - `test.sh`: runs on the unsubstituted sources, with each `@tool@` replaced by its `PATH` name. It uses fake
     `plan-status` and `plan-report` that run `scripts/check_plan_evidence.py` and a fake `herdr` that logs its
     arguments. It checks:
     - **fixture plan:** a temporary repository on branch `feat/42-x` with a plan of two steps, one done. The frame
       shows `✓ 1.` and `· 2.` and the outcomes, and no `Gaps:` line. With both steps done, the last line is
       `Gaps: <n>`.
     - **no plan:** `no plan (main)` on `main`, and `no plan (not a git repo)` in an empty temporary folder.
     - **link pattern:** it matches a plan `file://` URL, including one with a host, and does not match a `spec/`
       URL or an `https` plan URL.
     - **click action:** `open-plan.sh` passes `--cwd <repo>` and `--env PLAN_FILE=<path>` to the fake `herdr`, and
       exits 1 for a missing file.

   → verify by `bash home/development/herdr-plugins/plan-progress/test.sh` → `ok`, and `shellcheck` on the four scripts.
   Deps: none
   Traps: herdr runs plugin commands with a minimal `PATH`, so every tool is an `@placeholder@` replaced in step 3;
   the pane must never write to a plan.
3. `home/development/herdr.nix`: add the package and the install.
   - A `planProgressPlugin = pkgs.runCommand "herdr-plan-progress" { } ''…''` copies the plugin folder (without
     `test.sh`) to `$out/share/herdr/plugins/nixos.plan-progress` and runs `substituteInPlace` for every placeholder.
     Each placeholder becomes a store path: bash, jq, git, ncurses `tput`, python3, herdr, and the
     `plan-commands.nix` wrappers' `bin/` paths. The build fails if any `@…@` is left (`! grep -r '@[a-zA-Z]*@'`).
   - `xdg.configFile."herdr/plugins/nixos.plan-progress".source` points at it.
   - A `home.activation.herdrPlanProgress` step, after `linkGeneration`, copies the zoetrope block (`herdr.nix:398-412`):
     it runs `plugin link` when the registered manifest path is not the package's. It also runs
     `plugin unlink local.plan-progress` when that prototype is registered.
   - All of it sits under `lib.mkIf cfg.enable`.

   → verify by `just test-host p620` and `just test-host razer`, and by
   `nix build` of the package then `grep -r '@[a-z]' result/` → no output.
   Deps: 1, 2
   Traps: home-manager is a flake module, never `home-manager switch`; the activation must not fail the switch, so it
   keeps zoetrope's `run` and env handling; p510 is not built.
4. `docs/applications/herdr.md`: in `## Installed plugins`, add `nixos.plan-progress` to the table and note that it
   is installed by Home Manager like zoetrope. Add a short `### Plan progress (nixos.plan-progress)` section: open it
   from the palette or by Ctrl+click on a plan link; the plan rule; it reuses `plan-status` and `plan-report`.
   → verify by `npx --no-install markdownlint-cli2 docs/applications/herdr.md` → 0 issues.
   Deps: 3
   Traps: lines of at most 120 characters; no nav change, so `mkdocs.yml` and `mkdocs-full.yml` stay untouched.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, pull `main` into `~/.config/nixos`, run `just p620`, then
   `just deploy-via-p620 razer`.
2. On both hosts: `herdr plugin list | grep plan-progress` shows `nixos.plan-progress` from the store, and no
   `local.plan-progress`.
3. On p620:
   - O1: open the palette action in a task worktree.
   - O2: edit a test worktree plan's Evidence and watch the pane within 10 s.
   - O4: Ctrl+click an OSC 8 plan link.
   - O5: check `herdr plugin list` again after the next reboot.
4. On razer, O1: run the palette action.
5. Tick each outcome on #3535 with its command and result; close the issue when all are ticked. Remove the scratch
   prototype directory and the test worktree `~/.config/nixos-plan-pane`.

## Tests

- `bash home/development/herdr-plugins/plan-progress/test.sh` → `ok`
- `shellcheck home/development/herdr-plugins/plan-progress/*.sh` → no findings
- `just check-syntax` → valid
- `just test-host p620` and `just test-host razer` → built

## Rollback

Revert the PR and deploy. The activation step only links. A plugin left linked to a store path that no longer exists
is removed with `herdr plugin unlink nixos.plan-progress`. The herdr-app sidebar keeps working, because step 1 only
moves the two wrappers.

## Deviations

None yet.

## Evidence

## Review triage
