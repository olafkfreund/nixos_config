---
status: draft
issue: 3634
spec: spec/2026-12-11-3634-herdr-visibility.md
tiers:
  1: "standard — a new buildGoModule package with a manifest patch and vendorHash; check is the build plus `herdr-plus version`"
  2: "standard — plugin link step and one key in herdr.nix, the plan-progress pattern; check parses the built config and manifest"
  3: "standard — new sync script with file ownership and override fallback rules; check is a fixture test.sh"
  4: "standard — freund pane refresh: ETag probe and a 300 s reload; check is a stubbed-gh test"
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
  - home/development/herdr-plugins/freund/test.sh
  - home/development/herdr-plugins/plan-progress/herdr-plugin.toml
  - home/development/herdr-plugins/plan-progress/plan-sidebar.sh
  - home/development/herdr-plugins/plan-progress/test.sh
  - home/development/herdr-plan-task.sh
  - home/development/herdr-plan-task.test.sh
  - modules/programs/claude-code-managed.nix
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

  The text is cut at 80 characters, and counts come from `plan-status` JSON.
- **The task.** First the hook map file `$XDG_STATE_HOME/herdr-plan-task/<pane_id>`, holding `<root>\t<n>`, if it is
  under 12 h old. Else the pane's `foreground_cwd` git root and the first number in its branch. There is no "follow the
  newest" fallback.
- **The reporter.** `plan-sidebar.sh`, one per Herdr server:
  - It is started by a `[[startup]]` hook and a `sidebar` action, and is detached with `setsid`.
  - It holds `flock` on `$HERDR_PLUGIN_STATE_DIR/sidebar-<hash of HERDR_SOCKET_PATH>.lock`.
  - A newer `HERDR_PLUGIN_ROOT` sends `TERM` to the holder, then takes the lock.
  - Every 10 s it reports changed tokens only. It caches the text on task-file mtimes and exits when the server is
    gone.
- **The rows.** A `lib.replaceStrings` in `herdr.nix` inserts
  `[{ token = "$plan", fg = "#95bba2", bold = false, dim = false }]` before the trailing `["$gap"]` of `rows` and each
  `rows_by_agent` entry. Radar's frozen block itself stays as it is.

**Layouts (spec B).**

- **The package.** `pkgs/herdr-plus` is `buildGoModule` of cloudmanic/herdr-plus at
  `f38df3570bea8f7ca71dc1ba11bce3b123d14402` (MIT, go 1.26.2). A manifest patch drops the `[[build]]` steps and the
  Windows entries, and runs the store binary.
- **The install.** It is linked like plan-progress, and `prefix+alt+o` → `cloudmanic.herdr-plus.projects`.
- **The project list.** `herdrPlusProjects` in `herdr.nix` holds entries `{ name; dir; repo; agent ? "claude"; }` and
  starts with the current workspace dirs that are GitHub repos. It goes to the store as JSON, with the default tab.
- **The default tab.** Three panes: `claude`, then `split = "down"`, `ratio = 0.3` running the freund `issues.sh` by
  store path, then `split = "right"` running `actions.sh`.
- **The sync.** `herdr-plus-sync` writes `projects/nix-<slug>.toml` (`name`, `working_dir` and the tabs) and
  `worktrees/nix-<slug>.toml` (`repo` and the tabs) into herdr-plus's config dir:
  - It uses the override when that file parses with `tomllib` and has `[[tabs]]`, else the default with a warning.
  - It deletes stale `nix-*.toml` and never touches other files.
  - It runs at the Home Manager switch, from a freund `[[startup]]` hook, and from the action
    `nixos.freund.layouts-sync`.

**Refresh (spec C).** The freund `pane_timer` probes every 60 s with a conditional
`gh api -i -H 'If-None-Match: <etag>'`:

- **issues:** `repos/{o}/{r}/issues?state=all&sort=updated&direction=desc&per_page=20`
- **runs:** `repos/{o}/{r}/actions/runs?per_page=20`

A changed ETag triggers the existing fzf `ctrl-r` reload. A full reload runs every 300 s anyway, replacing today's 60 s
and 10 s. The status comes from the `-i` status line, not the exit code. Errors fall back to the 300 s reload.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 each agent row has a task line with the stage, or steps done/total and next step | plan-progress `test.sh` A2-table fixtures; `herdr pane get` shows `tokens.plan` on this pane | pre-merge |
| O2 an agent with no task shows no extra line | `test.sh` no-task fixture asserts no `--token plan=` call | pre-merge |
| O3 the line updates within 30 s of a task-file change | `test.sh` Evidence-append fixture reports the new count on the next pass | pre-merge |
| O4 herdr-plus is installed through the flake on p620 and razer, and its picker lists the projects | `herdr plugin list` on p620 and razer after the deploy | post-merge |
| O5 every project opens agent on top and issues plus runs side by side below | `herdr-plus-sync.test.sh` fixtures; picker opens `NixOS` with the layout | pre-merge |
| O6 both panes refresh every 5 min and within 2 min of an issue or run change | freund `test.sh` 304-then-200 stub asserts one reload; live issue open/close | pre-merge |
| O7 the herdr doc describes the sidebar line, herdr-plus, the layout and adding a project | markdownlint on `docs/applications/herdr.md` | pre-merge |

## Steps

1. `pkgs/herdr-plus/default.nix` (new), `pkgs/herdr-plus/manifest.patch` (new), `pkgs/default.nix:142` (after
   `zoetrope`): `buildGoModule` with `vendorHash`, `GOTOOLCHAIN=local` and `ldflags = [ "-s" "-w" ]`. Install
   `bin/herdr-plus`, plus `share/herdr/plugins/cloudmanic.herdr-plus/herdr-plugin.toml` with the patch applied: the
   `[[build]]` and `*-windows` entries removed, and `./bin/herdr-plus` pointed at `$out/bin/herdr-plus` by
   `substituteInPlace`. Keep `doCheck` on, and skip a test only by name when it needs network or a TTY.
   → verify by `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-plus` and
   `result/bin/herdr-plus version`. Then `python3 -I -c` with `tomllib` on the installed manifest: no `build` key,
   and no command with `powershell`.
   Deps: none
   Traps: graphify hook denies the first Read of indexed files; Go builds offline, so a wrong `vendorHash` shows as a
   hash mismatch, to fix from the error.
2. `home/development/herdr.nix`: a `herdrPlusPlugin` path and `xdg.configFile` (next to `freundPlugin`, lines 53–90
   and 549–560). Then a `home.activation.herdrPlus` step copied from the freund link step:
   - it runs `env -u HERDR_SOCKET_PATH -u HERDR_SESSION herdr plugin link` when the manifest path differs;
   - it only warns on failure.

   Add a `[[keys.command]]` `prefix+alt+o` → `cloudmanic.herdr-plus.projects` (`description = "projects"`) next to
   the #3630 keys. → verify by `just test-host p620`, then parse the built `hm_herdrconfig.toml` with `tomllib` and
   assert the key. `herdr --default-config` must not bind `prefix+alt+o`.
   Deps: 1
   Traps: `config.toml` is a store symlink; the bus guard matches words in command text, so write commit bodies to a
   file.
3. `home/development/herdr-plus-sync.sh` and `herdr-plus-sync.test.sh` (new). Build them in `herdr.nix` as a
   `writeShellApplication` with `python3`, `git` and `coreutils`:
   - **Inputs:** the store JSON of `herdrPlusProjects` and the default tab.
   - **Target:** `herdr plugin config-dir cloudmanic.herdr-plus`, falling back to
     `~/.config/herdr/plugins/config/cloudmanic.herdr-plus`.
   - **Output:** for each project, the tabs (the override when valid) written as two `nix-<slug>.toml` files through a
     temp file and `mv`.
   - **Cleanup:** stale `nix-*.toml` deleted.

   The script goes on `home.packages`, and an activation step runs it after `herdrPlus`. Add a freund `[[startup]]`
   hook (`herdr-plugin.toml`) that runs it, and an action `layouts-sync`. Before writing, confirm which dir the binary
   reads (`config.go` `configBaseDir`: `HERDR_PLUGIN_CONFIG_DIR` first). Seed `herdrPlusProjects` from
   `herdr workspace list` dirs that have a `github.com` origin. → verify by `bash home/development/herdr-plus-sync.test.sh`,
   with these cases:
   - no override gives the default (three panes: `down` then `right`, freund scripts);
   - a valid override is used;
   - a broken override falls back to the default with a warning;
   - a removed project's file is deleted;
   - a hand-made file is untouched;
   - every output parses with `tomllib`.

   Then `just test-host p620`.
   Deps: 2
   Traps: `writeShellApplication`'s bash lacks `compgen`; never `readDir`; slugs are lowercase `[a-z0-9-]`.
4. `home/development/herdr-plugins/freund/lib.sh:63–95` (`freund_rows`, `pane_timer`): set the default `delay=300`
   and drop the `#active` 10 s case. In `pane_timer`, every 60 s, run a `probe` function. It calls
   `gh api -i -H "If-None-Match: $etag" <endpoint>`, with the issues or runs endpoint chosen from
   `$FREUND_PANE_SCRIPT`'s name and the repo from `gh repo view --json nameWithOwner`, and reads the status line. On
   a `200` with a new `ETag`, it saves the ETag in `$FREUND_PANE_DIR/etag` and triggers `ctrl-r` through the existing
   curl to the fzf socket. On a `304` or an error, it does nothing. GitLab panes skip the probe.
   → verify by `bash home/development/herdr-plugins/freund/test.sh` with new cases:
   - a stub `gh` that answers `304`, then `200` with a new ETag, causes exactly one reload;
   - an error answer causes none;
   - the 300 s cadence is written.
   Deps: none
   Traps: timers ≥ 1–2 s (#3606); `writeShellApplication`'s minimal bash; `gh` may exit non-zero on `304`.
5. `home/development/herdr-plugins/plan-progress/plan-sidebar.sh` (new), `herdr-plugin.toml` (a `[[startup]]` and an
   action `sidebar`, both `setsid -f bash plan-sidebar.sh`), and the `herdr.nix` packaging (`planProgressPlugin`,
   lines 24–50: the new script gets `@path@` substitution, with `util-linux` for `flock`/`setsid` added to
   `planPluginPath`). The activation step `herdrPlanProgress` invokes the `sidebar` action after the link.
   - **Lock and handover:** as in the summary.
   - **Each pass:** `herdr agent list`, task resolution in the summary's order, then the text from the summary table,
     cached on mtimes.
   - **Reporting:** `herdr pane report-metadata` only on a change.
   - **Exit:** when `herdr` reports the server gone.

   → verify by `bash home/development/herdr-plugins/plan-progress/test.sh` with new cases: one fixture per table row,
   a no-task pane, a hook-map pane, a stale (>12 h) map, and an Evidence append changing the count on the next pass.
   The concurrency case starts two reporters on one socket and asserts one keeps running, then starts one with a new
   root and asserts it replaces the old.
   Deps: none
   Traps: the red line comes from the concurrency case before the lock exists; the reporter must never call
   `report-agent`; strip control characters and keep text ≤ 80.
6. `home/development/herdr-plan-task.sh` and `herdr-plan-task.test.sh` (new). In
   `modules/programs/claude-code-managed.nix`, add a `planTaskHooks` (`PostToolUse`, matcher
   `Edit|Write|MultiEdit|Bash`, timeout 5) to the hook list at line 883, next to `agentPlansHooks` (line 803). The
   script:
   - exits 0 at once without `HERDR_PANE_ID`;
   - reads the hook JSON from stdin with `jq` and resolves the git root of `tool_input.file_path`'s directory, else of
     `cwd`, with one `git` call;
   - when the branch has a number, writes `<root>\t<n>` atomically to `$XDG_STATE_HOME/herdr-plan-task/<pane id>`;
   - always exits 0.

   → verify by `bash home/development/herdr-plan-task.test.sh`: a numbered worktree writes the map; a main-branch
   file writes nothing; no `HERDR_PANE_ID` writes nothing; bad JSON exits 0. Then `just test-host p620`.
   Deps: none
   Traps: the hook reads its own JSON stdin, which is fine (the Bash-tool stdin socket trap is about tool commands); keep
   it under 5 s.
7. `home/development/herdr.nix` radar sidebar block (lines 299–318): wrap the frozen text in a `let` with
   `lib.replaceStrings`, mapping `["$gap"]]` to the `$plan` row from the summary followed by `["$gap"]]`.
   Leave the radar markers. → verify by `just test-host p620`. Then a `tomllib` check of the built config: every list
   in `ui.sidebar.agents.rows` and `rows_by_agent` contains a `$plan` token.
   Deps: none
   Traps: radar regeneration drops the row; that check catches it.
8. `docs/applications/herdr.md`: a section "Plan progress in the sidebar and project layouts" covering:
   - the `$plan` line, the hook, and the reporter;
   - herdr-plus, `prefix+alt+o`, and the layout;
   - how to add a project to `herdrPlusProjects`;
   - the `.herdr-plus/layout.toml` override and `layouts-sync`;
   - the refresh rule.

   → verify by `markdownlint docs/applications/herdr.md` (pre-push lints whole files, 120 columns).
   Deps: 2, 3, 4, 5, 6, 7
   Traps: nav is unchanged, so `mkdocs.yml` and `mkdocs-full.yml` stay as they are.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, deploy p620, then razer with `just deploy-via-p620 razer`. p510 is not
   included.
2. On each host: `herdr server reload-config`, then `herdr plugin list` shows `cloudmanic.herdr-plus` enabled from the
   store (O4). `herdr pane get <pane>` shows `tokens.plan` for an agent on a numbered task.
3. Open and close a test issue in a listed repo, and confirm the issues pane reloads within 2 minutes (O6 live).

## Tests

```bash
bash home/development/herdr-plugins/plan-progress/test.sh
bash home/development/herdr-plugins/freund/test.sh
bash home/development/herdr-plus-sync.test.sh
bash home/development/herdr-plan-task.test.sh
just test-host p620
just test-host razer
```

Each script prints `ok` and exits 0. The host builds exit 0.

## Rollback

Revert the PR and deploy. Then on each host run `herdr plugin unlink cloudmanic.herdr-plus` and delete
`~/.config/herdr/plugins/config/cloudmanic.herdr-plus/{projects,worktrees}/nix-*.toml`. Pane tokens are not restored
after a Herdr restart, so the sidebar line disappears with the reporter.

## Deviations

None yet.

## Evidence

## Review triage
