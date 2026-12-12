---
status: approved
issue: 3634
spec: spec/2026-12-11-3634-herdr-visibility.md
tiers:
  1: "standard — a new buildGoModule package with a manifest patch and vendorHash; check is the build plus `herdr-plus version`"
  2: "standard — host option, plugin link step and one key in herdr.nix; check parses the built config for p620 and p510"
  3: "standard — new sync script with marker ownership and layout validation; check is a fixture test.sh"
  4: "standard — freund pane refresh: ETag probes for page one and active runs, 300 s reload; check is a stubbed-gh test"
  5: "heavy — concurrency: a detached per-server reporter with a lock and code handover; red test of two reporters running at once"
  6: "standard — a new Claude Code PostToolUse hook in the managed settings; check is a fixture test of the map file"
  7: "light — sidebar rows: one replaceStrings over radar's frozen block; check asserts the row in every rows list of the built TOML"
  8: "light — docs/applications/herdr.md section; check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review; the manager (Claude) implements every step"
files:
  - pkgs/herdr-plus/default.nix
  - pkgs/herdr-plus/manifest.patch
  - pkgs/default.nix
  - home/development/herdr.nix
  - home/development/herdr-plus-sync.sh
  - home/development/herdr-plus-sync.test.sh
  - home/development/herdr-plugins/freund/herdr-plugin.toml
  - home/development/herdr-plugins/freund/lib.sh
  - home/development/herdr-plugins/freund/actions.sh
  - home/development/herdr-plugins/freund/test.sh
  - home/development/herdr-plugins/plan-progress/herdr-plugin.toml
  - home/development/herdr-plugins/plan-progress/plan-sidebar.sh
  - home/development/herdr-plugins/plan-progress/test.sh
  - home/development/herdr-plan-task.sh
  - home/development/herdr-plan-task.test.sh
  - modules/programs/claude-code-managed.nix
  - Users/olafkfreund/p620_home.nix
  - Users/olafkfreund/razer_home.nix
  - docs/applications/herdr.md
  - plan/2026-12-11-3634-herdr-visibility.md
dependencies:
  - pkgs/herdr-plus/default.nix   # new Go module dependencies, pinned by vendorHash
---

# Plan: plan progress in the Agents sidebar, project layouts with issues and runs panes

Approved decisions, carried from the spec. Each step below can be done from this file alone.

- **D1–D4 (intent defaults).** No subagent or worker line. Projects are a list in `herdr.nix`. The layout reuses the
  freund issues and actions panes. No fourth sidebar row.
- **D5 (owner at spec review).** Every listed repo gets a central default layout. A repo that commits
  `.herdr-plus/layout.toml` (only `[[tabs]]`) overrides it. Only listed repos are read.

**Hosts (spec B5).** `programs.herdrSkill.visibility.enable` (default `false`) gates the reporter, the hook, the rows,
herdr-plus, the sync and `prefix+alt+o`. It is set `true` in `Users/olafkfreund/p620_home.nix` and `razer_home.nix`.
p510 imports the same `Users/olafkfreund/herdr.nix` and stays as it is. The refresh change lives in the freund plugin
and reaches every host.

**Sidebar (spec A).**

- **The token.** `nixos.plan-progress` reports `herdr pane report-metadata --source plugin:nixos.plan-progress
  --token plan=<text> <pane_id>`. An empty value clears it. Never `report-agent`.
- **The text.** It comes from the task's newest `plan/`, `spec/` or `intent/` file for `*-<n>-*.md` in the task's
  worktree root:

  | Files | Text |
  | --- | --- |
  | Plan approved | `#<n> plan <done>/<total> · next: <k> <first words of step k>` |
  | Plan approved, all steps done | `#<n> plan <t>/<t> ✓` |
  | Plan draft | `#<n> plan draft` |
  | Spec only | `#<n> spec <status>` |
  | Intent only | `#<n> intent <status>` |
  | None | no token |

  The text is cut at 80 characters, with control characters stripped, and counts come from `plan-status` JSON.
- **The task.** First the hook map `$XDG_STATE_HOME/herdr-plan-task/<sha256 of HERDR_SOCKET_PATH, 12 hex>/<pane_id>`,
  holding `<root>\t<n>`, if it is under 12 h old. Else the pane's `foreground_cwd` git root and the first number in its
  branch. There is no "follow the newest" fallback.
- **The hook.** A `PostToolUse` hook (`Edit|Write|MultiEdit|Bash`) runs only with `HERDR_PANE_ID` set:
  - a numbered branch at the touched path's git root (`tool_input.file_path`'s directory, else `cwd`) writes the map;
  - an unnumbered git root deletes the map;
  - a path outside git leaves it alone.
- **The reporter.** `plan-sidebar.sh`, one per Herdr server:
  - **Start:** a `[[startup]]` hook and a `sidebar` action. The launcher runs
    `setsid -f bash plan-sidebar.sh --loop </dev/null >>"$HERDR_PLUGIN_STATE_DIR/sidebar.log" 2>&1`, because Herdr
    0.9.5 waits for a plugin command's stdout and stderr to close.
  - **Lock:** `flock` on `$HERDR_PLUGIN_STATE_DIR/sidebar-<socket hash>.lock`, and the holder's PID and plugin root
    in `sidebar-<hash>.pid`. A newer `HERDR_PLUGIN_ROOT` sends `TERM` to the holder, then takes the lock.
  - **Loop:** every 10 s it reports changed tokens only, with the text cached on task-file mtimes. It exits when the
    server is gone.
- **The rows.** A `lib.replaceStrings` in `herdr.nix` inserts
  `[{ token = "$plan", fg = "#95bba2", bold = false, dim = false }]` before the trailing `["$gap"]` of `rows` and each
  `rows_by_agent` entry. Radar's frozen block itself stays as it is.

**Layouts (spec B).**

- **The package.** `pkgs/herdr-plus` is `buildGoModule` of cloudmanic/herdr-plus at
  `f38df3570bea8f7ca71dc1ba11bce3b123d14402` (MIT, go 1.26.2). A manifest patch drops the `[[build]]` steps and the
  Windows entries, and runs the store binary.
- **The install.** It is linked like plan-progress, and `prefix+alt+o` → `cloudmanic.herdr-plus.projects`.
- **The project list.** `herdrPlusProjects` in `herdr.nix` holds entries `{ name; dir; repo; agent ? "claude"; }`. It
  goes to the store as JSON, with the default tab.
- **The default tab.** Three panes:
  - the agent;
  - `split = "down"`, `ratio = 0.3`, running `<store bash> <freund>/issues.sh`;
  - `split = "right"`, running `<store bash> <freund>/actions.sh`.

  The scripts are mode `444`, so the command always names the bash binary.
- **The sync.** `herdr-plus-sync` writes `projects/nix-<slug>.toml` (`name`, `working_dir` and the tabs) and
  `worktrees/nix-<slug>.toml` (`repo` and the tabs) into the dir that `herdr plugin config-dir cloudmanic.herdr-plus`
  prints:
  - **Marker:** every file starts with `# managed-by: herdr-plus-sync`. Only marked files are overwritten or deleted.
    An unmarked file at a target name means that project is skipped with a warning.
  - **Overrides:** an override is used only when it passes the layout rules, which are:
    - it parses;
    - its only top-level key is `tabs`, a non-empty list;
    - tab keys are `name`, `command`, `working_dir` and `panes`, with `command` xor `panes`;
    - there are at most 4 panes, with pane keys `command`, `working_dir`, `split` and `ratio`;
    - `split` is `down` or `right`, and `0 < ratio < 1`.

    Anything else falls back to the default with a warning.
  - **When it runs:** at the Home Manager switch, from a freund `[[startup]]` hook, and from the action
    `nixos.freund.layouts-sync`.

**Refresh (spec C).** The freund `pane_timer` runs a probe every 60 s. Every request is a conditional
`gh api -i -H 'If-None-Match: <etag>'`:

- **issues:** `repos/{o}/{r}/issues?state=all&sort=updated&direction=desc&per_page=20`
- **runs:** `repos/{o}/{r}/actions/runs?per_page=20`, plus `repos/{o}/{r}/actions/runs/<id>` for each run that was not
  `completed` at the last reload

How the probe behaves:

- **Change:** any changed ETag triggers the existing fzf `ctrl-r` reload.
- **Fallback:** a full reload runs every 300 s anyway, replacing today's 60 s and 10 s.
- **Status:** it comes from the `-i` status line, not the exit code. Errors fall back to the 300 s reload.
- **Repo:** `owner/repo` is resolved once per pane.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 each agent row has a task line with the stage, or steps done/total and next step | `test.sh` A2 fixtures; on the p620 branch build, `herdr pane get` shows `tokens.plan` and a sidebar screenshot shows the line | pre-merge |
| O2 an agent with no task shows no extra line | `test.sh` fixtures: no task, a map cleared by main-branch work, two sockets with one pane ID | pre-merge |
| O3 the line updates within 30 s of a task-file change | `test.sh` timed fixture: an Evidence append is reported within 30 s | pre-merge |
| O4 herdr-plus is installed through the flake on p620 and razer, and its picker lists the projects | `herdr plugin list` and the picker's names vs `herdrPlusProjects` on p620 and razer; p510 `nix eval` shows none of it | post-merge |
| O5 every project opens agent on top and issues plus runs side by side below | `herdr-plus-sync.test.sh` fixtures; then the picker and Herdr's worktree UI each open the layout | post-merge |
| O6 both panes refresh every 5 min and within 2 min of an issue or run change | freund `test.sh` probe fixtures; then a measured reload under 2 min after opening and closing a test issue | post-merge |
| O7 the herdr doc describes the sidebar line, herdr-plus, the layout and adding a project | markdownlint on `docs/applications/herdr.md` | pre-merge |

## Steps

1. `pkgs/herdr-plus/default.nix` (new), `pkgs/herdr-plus/manifest.patch` (new), `pkgs/default.nix:142` (after
   `zoetrope`): `buildGoModule` with `vendorHash`, `GOTOOLCHAIN=local` and `ldflags = [ "-s" "-w" ]`. Install
   `bin/herdr-plus`, plus `share/herdr/plugins/cloudmanic.herdr-plus/herdr-plugin.toml` with the patch applied: the
   `[[build]]` and `*-windows` entries removed, and `./bin/herdr-plus` pointed at `$out/bin/herdr-plus` by
   `substituteInPlace`. Keep `doCheck` on, and skip a test only by name when it needs network or a TTY. Read
   `config.go` and `worktree.go` at the pin to confirm two things: `configBaseDir` prefers `HERDR_PLUGIN_CONFIG_DIR`,
   and worktree files sit in `<config>/worktrees` and match on `repo`. Record what you find in the step's Evidence.
   → verify by `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-plus` and
   `result/bin/herdr-plus version`. Then `python3 -I -c` with `tomllib` on the installed manifest: no `build` key,
   and no command with `powershell`.
   Deps: none
   Traps: graphify hook denies the first Read of indexed files; Go builds offline, so a wrong `vendorHash` shows as a
   hash mismatch, to fix from the error.
2. `home/development/herdr.nix`:
   - **Option.** Declare `programs.herdrSkill.visibility.enable` (`mkEnableOption`), and set it `true` in
     `Users/olafkfreund/p620_home.nix` and `razer_home.nix`.
   - **Link.** Under `mkIf (cfg.enable && cfg.visibility.enable)`, add a `herdrPlusPlugin` path and `xdg.configFile`
     (next to `freundPlugin`, lines 53–90 and 549–560). Then a `home.activation.herdrPlus` step copied from the
     freund link step: it runs `env -u HERDR_SOCKET_PATH -u HERDR_SESSION herdr plugin link` when the manifest path
     differs, and only warns on failure.
   - **Key.** Add `[[keys.command]]` `prefix+alt+o` → `cloudmanic.herdr-plus.projects` (`description = "projects"`)
     next to the #3630 keys. It goes in only with the option, as a separate string spliced into the config text.

   → verify by `just test-host p620`, then parse the built `hm_herdrconfig.toml` with `tomllib` and assert the key.
   `herdr --default-config` must not bind `prefix+alt+o`. For p510, run `nix eval` on its home `xdg.configFile` names
   and check that none is `herdr/plugins/cloudmanic.herdr-plus`. This is an evaluation only, never a p510 build.
   Deps: 1
   Traps: `config.toml` is a store symlink; the bus guard matches words in command text, so write commit bodies to a
   file; never build p510.
3. `home/development/herdr-plus-sync.sh` and `herdr-plus-sync.test.sh` (new). Build them in `herdr.nix` as a
   `writeShellApplication` with `python3`, `git` and `coreutils`, gated by the option:
   - **Inputs:** the store JSON of `herdrPlusProjects` and the default tab, whose pane commands are the store `bash`
     plus the freund scripts' store paths.
   - **Target:** `herdr plugin config-dir cloudmanic.herdr-plus`, falling back to
     `~/.config/herdr/plugins/config/cloudmanic.herdr-plus`.
   - **Output:** for each project, the tabs (the override when it passes the layout rules) written as two
     `nix-<slug>.toml` files, each starting with the marker line, through a temp file and `mv`.
   - **Ownership:** only marked files are overwritten or deleted, and an unmarked target means a skip with a warning.

   The script goes on `home.packages`, and an activation step runs it after `herdrPlus`. Add a freund `[[startup]]`
   hook (`herdr-plugin.toml`) that runs it, and an action `layouts-sync`. Both are no-ops when `herdr-plus-sync` is not
   on `PATH`, as on p510. Seed `herdrPlusProjects` from `herdr workspace list` dirs that have a `github.com` origin.
   → verify by `bash home/development/herdr-plus-sync.test.sh`, with these cases:
   - no override gives the default (three panes, `down` then `right`, commands = bash + freund script);
   - a valid override is used;
   - a parseable override that breaks a layout rule (`command` with `panes`, 5 panes, `split = "left"`) falls back
     with a warning, while a healthy project beside it is written;
   - a removed project's marked file is deleted;
   - an unmarked `nix-mine.toml` and an unmarked file at a generated name are untouched;
   - every output parses with `tomllib`;
   - the two pane commands, run in a fixture repo with a stub `gh` on `PATH`, start and print rows.

   Then `just test-host p620`.
   Deps: 2
   Traps: `writeShellApplication`'s bash lacks `compgen`; never `readDir`; slugs are lowercase `[a-z0-9-]`.
4. `home/development/herdr-plugins/freund/lib.sh:63–95` (`freund_rows`, `pane_timer`) and `actions.sh`:
   - **Cadence.** The default `delay` becomes 300, and the `#active` 10 s case goes. `actions.sh --rows` still emits
     `#active` first when runs are active. `freund_rows` now writes the active run IDs, taken from the rows' first
     field where the state is not completed, to `$FREUND_PANE_DIR/active`.
   - **Repo.** Resolve `owner/repo` once at pane start with `gh repo view --json nameWithOwner`, into
     `$FREUND_PANE_DIR/repo`.
   - **Probe.** `pane_timer` runs a `probe` every 60 s. It makes the conditional `gh api -i` for the pane's endpoint,
     chosen from `$FREUND_PANE_SCRIPT`'s name. On the runs pane it also calls `actions/runs/<id>` for each active ID.
     Each ETag is stored in `$FREUND_PANE_DIR/etag-<key>`, and the status comes from the first line.
   - **Reload.** Any `200` with a changed ETag triggers `ctrl-r` through the existing curl to the fzf socket. A `304`
     or an error does nothing. GitLab panes skip the probe.

   → verify by `bash home/development/herdr-plugins/freund/test.sh` with new cases:
   - a stub `gh` answering `304`, then `200` with a new ETag, causes exactly one reload;
   - an active run whose own GET changes causes one reload while page one stays `304`;
   - an error causes none;
   - `gh repo view` is called once over several probes;
   - the 300 s cadence is written.

   Deps: none
   Traps: timers ≥ 1–2 s (#3606); `writeShellApplication`'s minimal bash; `gh` may exit non-zero on `304`, so parse the
   status line.
5. `home/development/herdr-plugins/plan-progress/plan-sidebar.sh` (new), plus a `[[startup]]` and an action `sidebar`
   in its `herdr-plugin.toml`. Both run `bash plan-sidebar.sh --start`, which detaches the `--loop` with `setsid -f`,
   stdin from `/dev/null`, and stdout and stderr to `$HERDR_PLUGIN_STATE_DIR/sidebar.log`. In the `herdr.nix`
   packaging (`planProgressPlugin`, lines 24–50), the new script gets `@path@` substitution, and `util-linux` (for
   `flock` and `setsid`) joins `planPluginPath`. The activation step `herdrPlanProgress` invokes the `sidebar` action
   after the link, only with the option set. `--loop` also exits at once when `herdr-plan-task` is not on `PATH`, as on
   p510, so the startup hook is a no-op there.
   - **Lock and handover:** as in the summary.
   - **Each pass:** `herdr agent list`, task resolution in the summary's order, then the text from the summary table,
     cached on mtimes.
   - **Reporting:** `herdr pane report-metadata` only on a change.
   - **Exit:** when `herdr` reports the server gone.

   → verify by `bash home/development/herdr-plugins/plan-progress/test.sh` with new cases:
   - one fixture per table row;
   - a no-task pane;
   - a hook-map pane;
   - a stale (>12 h) map;
   - a timed Evidence append, reported within 30 s;
   - `--start` returns within 2 s while the loop keeps running, with its stdout and stderr not inherited;
   - the concurrency case: two reporters on one socket leave one running, and one with a new root replaces the old.

   Deps: none
   Traps: the red line comes from the concurrency case before the lock exists; never call `report-agent`; strip control
   characters and keep the text ≤ 80.
6. `home/development/herdr-plan-task.sh` and `herdr-plan-task.test.sh` (new). In
   `modules/programs/claude-code-managed.nix`, add a `planTaskHooks` to the hook list at line 883, next to
   `agentPlansHooks` (line 803): `PostToolUse`, matcher `Edit|Write|MultiEdit|Bash`, timeout 5. The hook command is
   `command -v herdr-plan-task >/dev/null && herdr-plan-task || true`, so it is a no-op where the option is off. The
   script:
   - exits 0 at once without `HERDR_PANE_ID` or `HERDR_SOCKET_PATH`;
   - reads the hook JSON from stdin with `jq`, and resolves the git root of `tool_input.file_path`'s directory, else of
     `cwd`, with one `git` call;
   - writes, deletes or leaves the map at `$XDG_STATE_HOME/herdr-plan-task/<socket hash>/<pane id>`, per the summary;
     a write is atomic (temp file + `mv`);
   - always exits 0.

   It goes on `home.packages` with the option. → verify by `bash home/development/herdr-plan-task.test.sh`:
   - a numbered worktree writes the map;
   - main-branch work after it deletes the map;
   - a path outside git leaves it;
   - no `HERDR_PANE_ID` writes nothing;
   - the same pane ID under two sockets gives two files;
   - a real-shaped Bash payload (`tool_input.command`, no `file_path`) uses `cwd`;
   - bad JSON exits 0.

   Then `just test-host p620`.
   Deps: none
   Traps: the hook reads its own JSON stdin, which is fine (the Bash-tool stdin socket trap is about tool commands);
   keep it under 5 s; it reaches every Claude session on the host, so it must never fail or print.
7. `home/development/herdr.nix` radar sidebar block (lines 299–318): with the option, wrap the frozen text in a `let`
   with `lib.replaceStrings`, mapping `["$gap"]]` to the `$plan` row from the summary followed by `["$gap"]]`. Leave
   the radar markers. → verify by `just test-host p620`. Then a `tomllib` check of the built config: every list in
   `ui.sidebar.agents.rows` and `rows_by_agent` contains a `$plan` token.
   Deps: 2
   Traps: radar regeneration drops the row; that check catches it.
8. `docs/applications/herdr.md`: a section "Plan progress in the sidebar and project layouts" covering:
   - the `$plan` line, the hook, and the reporter;
   - herdr-plus, `prefix+alt+o`, and the layout;
   - the host option and how to add a project to `herdrPlusProjects`;
   - the `.herdr-plus/layout.toml` override, its rules, and `layouts-sync`;
   - the refresh rule.

   → verify by `markdownlint docs/applications/herdr.md` (pre-push lints whole files, 120 columns).
   Deps: 2, 3, 4, 5, 6, 7
   Traps: nav is unchanged, so `mkdocs.yml` and `mkdocs-full.yml` stay as they are.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, deploy p620, then razer with `just deploy-via-p620 razer`. p510 is not
   included.
2. On each host: `herdr server reload-config`, then check `herdr plugin list` shows `cloudmanic.herdr-plus` enabled
   from the store, and that the picker's names match `herdrPlusProjects` (O4).
3. Open `NixOS` from the picker, and open a worktree of a listed repo with Herdr's worktree UI. Both give the layout
   (O5).
4. Open and close a test issue in a listed repo, and time the issues pane's reload for each: under 2 minutes (O6).

## Tests

```bash
bash home/development/herdr-plugins/plan-progress/test.sh
bash home/development/herdr-plugins/freund/test.sh
bash home/development/herdr-plus-sync.test.sh
bash home/development/herdr-plan-task.test.sh
just test-host p620
just test-host razer
```

Each script prints `ok` and exits 0. The host builds exit 0. p510 is checked by `nix eval` only.

## Rollback

Revert the PR and deploy. Then on each host run `herdr plugin unlink cloudmanic.herdr-plus` and delete only the files
in `~/.config/herdr/plugins/config/cloudmanic.herdr-plus/{projects,worktrees}/` whose first line is
`# managed-by: herdr-plus-sync`. Pane tokens are not restored after a Herdr restart, so the sidebar line disappears
with the reporter.

## Deviations

- Step 1 skips two upstream tests by name that need neither network nor a TTY: `TestManifestWindowsCoverage`
  asserts the Windows entries `manifest.patch` removes, and `TestIsInsideGitWorkTree` fails in the sandbox build
  dir. The package sits after `herdr-github` in `pkgs/default.nix`, because #3629 removes `zoetrope`.
- Step 3 seeds `herdrPlusProjects` from local GitHub clones with a `github.com` origin (nixos_config, Factory,
  agent-mcp, AIFactory, CFactory, nixarchy, ai-mirror), because `herdr workspace list` held only `~`. The freund
  startup hook and action run a new `layouts-sync.sh`, which looks for `herdr-plus-sync` on the profile paths,
  because herdr gives plugin commands a minimal `PATH`.
- codex-diff r1: the task-file glob is `YYYY-MM-DD-<n>-*.md`, not `*-<n>-*.md`, which matched December dates (F8); the
  first probe reloads too, so a change before it is not lost (F3); a reporter hands over only to the currently linked
  plugin root (F4); the worktree selector is the checkout's directory name, as herdr names it (F2).
- O1's live check (`herdr pane get` shows `tokens.plan`, sidebar screenshot) runs on p620 after the merge and switch;
  the pre-merge evidence is the fixture suite plus the built script run with an empty inherited `PATH`.
- Codex PR review (P2): only an edited `file_path` on an unnumbered branch deletes the pane's map; a Bash call whose
  cwd is the main checkout keeps it, so a manager in `~/.config/nixos` driving a worktree keeps its task line.
- Post-merge (p620): named herdr sessions (`herdr --session`) are servers of their own, and the switch reached only the
  default one. The activation now reloads each `sessions/*/herdr.sock` server's config and starts its reporter too.

## Evidence

- 1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-plus` → jmcp2955…-herdr-plus-0.1.24
- 1: `result/bin/herdr-plus version` → herdr-plus 0.1.24
- 1: `python3 -I -c 'tomllib …' herdr-plugin.toml # installed` → no build key, no powershell, store binary only
- 1: `sed -n 96,99p config.go # at the pin` → configBaseDir returns HERDR_PLUGIN_CONFIG_DIR first
- 1: `sed -n 28,35p,86,91p worktree.go # at the pin` → `<config>/worktrees`, matched on `repo` (basename)
- 2: `nix eval --raw …p620…xdg.configFile."herdr/config.toml".text | tomllib` → prefix+alt+o → cloudmanic.herdr-plus.projects
- 2: `nix eval --raw …p510…xdg.configFile."herdr/config.toml".text | tomllib` → no prefix+alt+o
- 2: `nix eval --json .#nixosConfigurations.p510…xdg.configFile # names matching herdr-plus` → []
- 2: `herdr --default-config | grep -c 'prefix+alt+o'` → 0
- 3: `bash home/development/herdr-plus-sync.test.sh` → ok (default, override, 3 rule breaks, ownership, parse, panes)
- 3: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 3: `HERDR_PLUS_CONFIG_DIR=<tmp> <p620 home-path>/bin/herdr-plus-sync` → 7 projects and 7 worktree files, marked
- 4: `bash home/development/herdr-plugins/freund/test.sh` → ok (304 then new ETag, active run, error, repo once, 300 s)
- 5: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok (table rows, no task, map, stale, 30 s, start, lock)
- 5 red: `bash test.sh # plan-sidebar.sh with flock -n replaced by false` → FAIL: sidebar: two reporters on one socket
- 5: `nix build …p620…home-manager.users.olafkfreund.home.activationPackage` → plan-sidebar.sh, [[startup]], sidebar action
- 6: `bash home/development/herdr-plan-task.test.sh` → ok (write, outside git, main clears, Bash cwd, 2 sockets, bad JSON)
- 6: `herdr-plan-task.test.sh # against the built writeShellApplication` → ok
- 6: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → p620 built, hook in managed settings
- 7: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → jcgfi5c2…-nixos-system-p620 built
- 7: `tomllib on the built hm_herdrconfig.toml # rows + rows_by_agent` → 10 of 10 lists carry `$plan`
- 7: `diff of the p510 [ui.sidebar.agents] block, this branch vs main` → byte-identical
- 2: `tomllib on the built p620 hm_herdrconfig.toml` → prefix+alt+o bound
- 8: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors
- O7: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors; section "Plan progress in the sidebar and project layouts"
- O1: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok (one fixture per table row)
- O2: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok (no task, cleared map, two sockets in plan-task test)
- O3: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok (Evidence append reported within 30 s)
- 5: `env -i PATH=/var/empty bash -c "source <built script>; task_text . 3634"` → #3634 plan 8/8 ✓
- 3: `bash home/development/herdr-plus-sync.test.sh # after codex-diff r1` → ok (checkout name, collision, non-UTF-8)
- 4: `bash home/development/herdr-plugins/freund/test.sh # after codex-diff r1` → ok
- 5: `bash home/development/herdr-plugins/plan-progress/test.sh # after codex-diff r1` → ok (#12 vs December, handover)
- 6: `bash home/development/herdr-plan-task.test.sh # after the codex PR review` → ok (main-checkout Bash keeps the map)
- O1: `HERDR_SOCKET_PATH=<Devlopment-Local sock> herdr pane get w1K:pE5 # after a worktree edit` → tokens.plan set
- 5: `grep -n herdr/sessions <built p620 activate>; bash -n` → session loop present, syntax ok

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] layout runs the 444 freund scripts directly => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-plan r1 F2 [blocker] runs page-one ETag misses old runs finishing => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-plan r1 F3 [blocker] hook map keyed by pane ID only, never cleared => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-plan r1 F4 setsid keeps Herdr's output pipes open => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-plan r1 F5 tomllib parse does not prove herdr-plus loads it => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-plan r1 F6 Done-when checks can pass unobserved => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-plan r1 F7 sync ownership inferred from the nix- prefix => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-plan r1 F8 p510 imports the same herdr config => fixed (spec/2026-12-11-3634-herdr-visibility.md)
- codex-diff r1: 9 findings
- codex-diff r1 F1 [blocker] packaged reporter lacks sed => fixed (home/development/herdr.nix)
- codex-diff r1 F2 [blocker] worktree selector uses the remote name => fixed (home/development/herdr-plus-sync.sh)
- codex-diff r1 F3 [blocker] first probe hides early changes => fixed (home/development/herdr-plugins/freund/lib.sh)
- codex-diff r1 F4 [blocker] handover can signal a stale PID => fixed (home/development/herdr-plugins/plan-progress/plan-sidebar.sh)
- codex-diff r1 F5 non-UTF-8 override stops the sync => fixed (home/development/herdr-plus-sync.sh)
- codex-diff r1 F6 collision skips only half a project => fixed (home/development/herdr-plus-sync.test.sh)
- codex-diff r1 F7 whole-second cache key => fixed (home/development/herdr-plugins/plan-progress/plan-sidebar.sh)
- codex-diff r1 F8 task glob matches dates => fixed (home/development/herdr-plugins/plan-progress/test.sh)
- codex-diff r1 F9 [blocker] O1 live evidence missing => fixed (plan/2026-12-11-3634-herdr-visibility.md)
- codex-diff r2: 1 finding
- codex-diff r2 F1 session reload-config failure passed silently => fixed (home/development/herdr.nix)
