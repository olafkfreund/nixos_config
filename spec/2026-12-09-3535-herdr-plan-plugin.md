---
status: approved
issue: 3535
intent: intent/2026-12-09-3535-herdr-plan-plugin.md
---

# Spec: herdr TUI plan-progress plugin with Ctrl+click on plan links

## Design

A herdr plugin, `nixos.plan-progress`, kept in the repository and installed by Home Manager like zoetrope. It is the
p620 prototype with absolute store paths and a test mode.

**Files** in `home/development/herdr-plugins/plan-progress/`:

- `herdr-plugin.toml`:
  - one pane entrypoint `pane` (placement `split`);
  - actions `open` ("plan-progress: open pane") and `open-plan` ("plan-progress: open the clicked plan");
  - one `[[link_handlers]]` entry `plan-link`, pattern `^file://[^?#]*/plan/\d{4}-\d{2}-\d{2}-\d+-[^/?#]+\.md$`,
    action `open-plan`.

  `min_herdr_version = "0.9.0"`, the first release where link handlers receive OSC 8 `file://` clicks (herdr #2941).
- `plan-pane.sh`: the pane. Every 5 s it clears the screen and prints:
  - the plan name and status, its steps (`✓` done, `·` not), and its Done-when outcomes (`✓` proven, `◷` post-merge,
    `·` open);
  - once every step is done, the last line of `plan-report`, the gap count;
  - each line clipped to the pane's width (`tput cols`).

  The plan is `$PLAN_FILE` when set. Otherwise it is the newest `plan/*-<n>-*.md` for the first number in the
  branch name, the herdr-app mod's rule (`home/development/herdr-app/mods/plan-progress/main.js`). Without one it
  prints `no plan (<branch>)` or `no plan (not a git repo)`. `plan-pane.sh --once` prints one frame without clearing
  and exits, for the test.
- `open.sh`: the `open` action. It reads the focused pane's folder from `HERDR_PLUGIN_CONTEXT_JSON`, falling back to
  `herdr pane current`. It then opens the pane: `herdr plugin pane open … --placement split --direction right --cwd`.
- `open-plan.sh`: the link action. It percent-decodes the path of `HERDR_PLUGIN_CLICKED_URL`, refuses a missing file,
  and opens the pane in the plan's repository (two folders up) with `--env PLAN_FILE=<path>`.
- `test.sh`: the fixture test, described under Verification.

**Commands:** `plan-status` and `plan-report` move from `let` bindings in `home/development/herdr-app.nix` to a small
`home/development/plan-commands.nix` (`{ pkgs }: { status; report; }`) that both modules import. Nothing is built
twice, and both keep the main-branch store copy of `scripts/check_plan_evidence.py`.

**Package:** in `home/development/herdr.nix`, a `pkgs.runCommand` copies the plugin folder into
`$out/share/herdr/plugins/nixos.plan-progress` and replaces `@jq@`, `@git@`, `@python3@`, `@herdr@`, `@planStatus@`,
`@planReport@` and `@ncurses@` (`tput`) with store paths. herdr runs plugin commands with a minimal `PATH`, so nothing
relies on lookup.

**Install** is a copy of zoetrope's block, gated like it on `programs.herdrSkill.enable`:

- `xdg.configFile."herdr/plugins/nixos.plan-progress".source` points at the package;
- a `home.activation.herdrPlanProgress` step runs `herdr plugin link` when the registered manifest path differs from
  the package's;
- the same step unlinks the prototype `local.plan-progress` if it is registered.

No key is bound (intent: open question answered "no key"). The actions are in the palette (prefix+shift+p).

## Alternatives rejected

- **A herdr TUI sidebar block, like the desktop mod.** herdr plugins cannot draw in the sidebar; panes, actions and
  link handlers are the extension points.
- **Rewriting the pane in Rust or Python.** The shell and `jq` prototype already does the job over `plan-status`
  JSON. A program adds a build and a second parser for no new behaviour.
- **Matching plain-text `plan/….md` paths in output.** herdr treats only OSC 8 links and visible `http(s)` URLs as
  clickable. Detecting bare paths would mean patching herdr.
- **Defining the commands a second time in `herdr.nix`.** Two copies of the same wrapper could drift; one shared file
  is smaller.
- **`herdr plugin install` from a GitHub repository.** That is imperative and per host, which the intent rules out.

## Risks

- **A herdr update changes the plugin API.** `min_herdr_version` makes herdr refuse the plugin loudly rather than
  break it quietly. herdr is 0.9.5 on p620 and razer.
- **The activation link step fails** when herdr's server is down. The zoetrope step has the same exposure and runs
  `herdr` without the socket variables. A failure leaves the plugin unlinked until the next switch, and the switch
  still completes.
- **`plan-commands.nix` breaks the herdr-app sidebar** if the move changes the commands. Checked by evaluating both
  hosts and by `plan-status` output on p620 after the deploy.
- **A Ctrl+click on another `file://` link** keeps its behaviour, because the pattern requires `/plan/<date>-<n>-` and
  `.md`. Checked by the pattern test.
- Hosts: p620 and razer. p510 is not built or deployed.

## Verification

- O1:
  - `test.sh` runs `plan-pane.sh --once` in a temporary git repository on branch `feat/42-x`, holding a fixture plan
    with two steps, one done. The output lists both steps with the right marks and the outcomes, and has no gap line.
    A second run, with every step done, ends with `Gaps:`.
  - After the deploy, on p620 and razer, the palette action opens the pane beside the focused pane.
- O2: on p620 after the deploy, edit a task plan's Evidence in a worktree and see the pane change within 10 s.
- O3: `test.sh` checks `no plan (main)` on a `main` branch and `no plan (not a git repo)` outside one.
- O4:
  - `test.sh` matches the manifest's pattern against plan, spec and `https` URLs, and runs `open-plan.sh` with a
    fake `herdr` on `PATH` to check the `--cwd` and `PLAN_FILE` it passes.
  - On p620 after the deploy, a Ctrl+click on an OSC 8 plan link opens the pane for that plan.
- O5:
  - `just test-host p620` and `just test-host razer` build.
  - After the deploy, `herdr plugin list` on both hosts shows `nixos.plan-progress` linked from the store, and not
    `local.plan-progress`.
  - On p620, `herdr plugin list` after a reboot still shows the plugin.
