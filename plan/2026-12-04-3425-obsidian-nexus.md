---
status: draft
issue: 3425
spec: spec/2026-12-04-3425-obsidian-nexus.md
coders:
  1: claude  # Fable through agent-mcp: the owner asked for Fable to implement (2026-12-04)
  2: claude  # same worker, follow-up turn
  3: claude  # same worker, follow-up turn
  4: claude  # same worker, follow-up turn
tiers:
  1: "standard — new module with three scripts, checked by eval fixtures, shellcheck and a manual run"
  2: "light — four path strings with an eval check"
  3: "standard — moves an existing wrapper into a shared package and registers it for two more clients; regression check on the Claude entry"
  4: "light — a pinned fetch in the skills registry and one SKILL.md rewrite, checked by the built skill directories"
reviewers:
  - codex (plan)  # the steps are standard, so the plan review runs
  - agy (plan)    # the owner asked for agy as a team member on this task
  - codex (diff)  # a different provider from the Fable implementer
files:
  - plan/2026-12-04-3425-obsidian-nexus.md
  - home/desktop/obsidian/default.nix
  - home/desktop/obsidian/nexus.nix
  - home/desktop/obsidian/nexus-frontmatter.py
  - hosts/common/nixos/omarchy-meetingai.nix
  - hosts/common/nixos/dev-workstation.nix
  - Users/common/base-home.nix
  - home/shell/bash.nix
  - home/shell/zsh.nix
  - home/development/obsidian-rest-mcp.nix
  - home/development/claude-code-mcp.nix
  - home/development/antigravity-config.nix
  - home/development/codex-cli.nix
  - home/development/claude-code-skills/default.nix
  - home/development/claude-code-skills/obsidian/SKILL.md
dependencies: []
---

# Plan: feed the Nexus vault and give every agent the same Obsidian tools

Implements the approved spec. Decisions carried over:

- **Vault:** `~/Documents/Nexus`.
  - The vault itself is built outside the repo.
  - p620 gets the feeds and the MCP registrations; razer gets the skills and the path changes; p510 is not built or
    switched.
- **Feeds** are user units running `writeShellApplication` scripts:
  - generated files are mode `0444` and written atomically (a temp file under `$XDG_RUNTIME_DIR`, then `mv`);
  - each feed exits 0 with a log line when the vault does not exist;
  - no secret goes into the Nix store: `gh` and `gog` use the owner's login.
- **GitHub docs:** every non-archived repo of the owner, from `gh api user`.
  - Copies `README.md`, `docs/**/*.md` and their linked images (under 5 MB each) to `70 GitHub/<repo>/`, with Bases
    front-matter.
  - Regenerates `70 GitHub/GitHub MOC.md`.
  - Daily at 06:30, `Persistent=true`.
- **NixOS update report:** read from today's Gmail draft "NixOS updates ready — <date>" with `gog` in read-only mode.
  - Its HTML part becomes markdown through `pandoc -f html -t gfm`.
  - Written to `60 Reports/NixOS-Updates/<YYYY>/<YYYY-MM-DD>.md`, daily at 07:45, `Persistent=true`.
  - No draft means no note.
- **Morning report:** a path unit on `~/.cache/oma-morning-repo/summary.txt` renders `rows.tsv` into
  `60 Reports/Morning-Repo/<YYYY>/<YYYY-MM-DD>.md`.
- **Paths:** meetingai exports to `Nexus/30 Meetings`, `OBSIDIAN_VAULT_PATH` becomes `$HOME/Documents/Nexus`, and
  `ai.mcp.obsidian.vaultPath` names Nexus.
- **One `obsidian-rest` for all three agents:**
  - The REST wrapper becomes the package `obsidian-rest-mcp`, installed where `obsidianActive` holds.
  - Claude Code, agy and Codex all call it through the profile path, never a store path, because `~/.gemini` syncs
    between hosts.
  - The key stays at its agenix runtime path.
- **Skills:**
  - Add `obsidian-markdown`, `obsidian-bases` and `json-canvas` from `obsidianmd/obsidian-skills` (MIT) at
    `9c9560a870fd490b0e1a847f2c8401a50e2d931d`, under `plugins/obsidian/skills/<name>`, for every agent.
  - Rewrite the `obsidian` skill for Nexus.

## Steps

1. **Feeds:** create `home/desktop/obsidian/nexus.nix` and import it from `home/desktop/obsidian/default.nix`.
   - **Module shape:** `config = lib.mkIf (config.features.desktop.obsidian or false) { ... }`, with
     `let vault = "${config.home.homeDirectory}/Documents/Nexus";`.
   - **`obsidian-github-docs`:** a service (`Type=oneshot`) plus a timer (`OnCalendar=*-*-* 06:30`, `Persistent=true`).
     - Script `runtimeInputs`: `gh`, `git`, `rsync`, `jq`, `python3`, `coreutils`, `findutils`.
     - The owner comes from `gh api user --jq .login`, and the repos from
       `gh repo list "$owner" --no-archived --limit 500 --json name,url,description,defaultBranchRef`.
     - Each repo gets a sparse, depth-1 fetch into `~/.cache/obsidian-github-docs/<repo>`:
       `git clone --depth 1 --filter=blob:none --sparse`, then `git sparse-checkout set --no-cone /README.md /docs/`.
       A repo that already has a cache gets `git fetch --depth 1` plus `reset --hard`.
     - A failed repo is logged and skipped, and its last copy stays.
     - Files go into a staging directory under `$XDG_RUNTIME_DIR`:
       - markdown, plus images (`png jpg jpeg gif svg webp`) under 5 MB;
       - front-matter is added by `home/desktop/obsidian/nexus-frontmatter.py` (`python3 -I`), which keeps the existing
         front-matter and adds `type: github-doc`, `repo`, `path`, `source_url` and `synced`.
     - Then the vault copy is refreshed one repo at a time:
       - `rsync -a --delete` into `70 GitHub/<repo>/`, after `chmod -R u+w` on that folder only;
       - then `chmod -R a-w` on that folder.
     - Finally `GitHub MOC.md` is written atomically: one line per repo, linking its README, with the description.
   - **`obsidian-report-nixos-updates`:** a service plus a timer (`OnCalendar=*-*-* 07:45`, `Persistent=true`).
     - `runtimeInputs`: `gog`, `jq`, `pandoc`, `coreutils`.
     - `gog --readonly -j --results-only gmail drafts list --max 20` gives the ids.
     - For each id, `gog --readonly -j --results-only gmail drafts get "$id"` gives the message.
     - The newest message whose `Subject` header starts with `NixOS updates ready` and whose `internalDate` is today is
       picked.
     - The `text/html` part's `body.data` is base64url-decoded with `jq` `@base64d`, after mapping `-_` to `+/` and
       padding.
     - Then `pandoc -f html -t gfm`, front-matter `type: report`, `source: nixos-update-check`, `report_date`, and the
       atomic write.
     - Exits 0 with "no draft today" when none matches.
   - **`obsidian-report-morning`:** a path unit (`PathChanged=%h/.cache/oma-morning-repo/summary.txt`) plus a oneshot
     service.
     - It reads `rows.tsv` (repo, kind, ref, title, state, when, author) and `summary.txt`.
     - It writes a note with front-matter `type: report`, `source: morning-repo` and `report_date`. Under the summary
       line, each repo gets a `###` heading and a table.
     - Table cells escape `|`.
   - Every script starts with a vault check: `[ -d "$VAULT" ] || { echo "no vault at $VAULT"; exit 0; }`.

   → verify by T1 and T2.

   Deps: none

   Traps:
   - Bash recipes need `pipefail`; `writeShellApplication` sets it.
   - Home Manager user units go under `systemd.user.services`, `.timers` and `.paths`, with
     `Install.WantedBy = [ "timers.target" ]` or `[ "paths.target" ]`.
   - No `builtins.readFile` of anything secret.
   - `gog --readonly` blocks writes to the mailbox.
   - The bus guard matches words in command text, so write prose with the file tools.

2. **Paths:**
   - `hosts/common/nixos/omarchy-meetingai.nix:25`: `settings.exportFolder` →
     `"/home/olafkfreund/Documents/Nexus/30 Meetings"`.
   - `Users/common/base-home.nix:21`, `home/shell/bash.nix:144` and `home/shell/zsh.nix:184`: `Caliti` → `Nexus`.
   - `hosts/common/nixos/dev-workstation.nix:64-68`: add `vaultPath = "/home/olafkfreund/Documents/Nexus";`.

   → verify by T1.

   Deps: none

   Traps:
   - Keep each file's quoting style (`\${HOME}` in `base-home.nix`, `$HOME` in the shell files).

3. **One `obsidian-rest` for every agent:**
   - **New file `home/development/obsidian-rest-mcp.nix`:**
     - a function `{ lib, pkgs, mcpCfg }` that returns the package
       `pkgs.writeShellScriptBin "obsidian-rest-mcp" <the existing wrapper body from claude-code-mcp.nix:146-153>`;
     - for `zero-dependency`, the body is `exec ${pkgs.customPkgs.obsidian-mcp}/bin/obsidian-mcp ${vaultPath} "$@"`, so
       both implementations sit behind one command.
   - **`home/development/claude-code-mcp.nix`:**
     - import the new file;
     - add `home.packages = lib.optional obsidianActive obsidianRestMcp;`;
     - set the `obsidian-rest` entry to `command = "${config.home.profileDirectory}/bin/obsidian-rest-mcp"`,
       `args = [ ]`;
     - keep the gate and the retire list.
   - **`home/development/antigravity-config.nix` `sharedMcpServers`:** add
     `// lib.optionalAttrs obsidianActive { obsidian-rest = { command = "${config.home.profileDirectory}/bin/obsidian-rest-mcp"; args = [ ]; }; }`,
     with `obsidianActive` defined from `osConfig` the same way as in `claude-code-mcp.nix:20-24`.
   - **`home/development/codex-cli.nix`:** add `codexObsidianMcp`, ordered after `codexAgentMcp`, gated
     `lib.mkIf obsidianActive`:
     - if `codex mcp get obsidian-rest` fails, run `codex mcp add obsidian-rest -- <profile>/bin/obsidian-rest-mcp`;
     - never `exit`.

   → verify by T1, T2 and T3.

   Deps: none

   Traps:
   - The wrapper keeps the loopback-only HTTP rule and `lib.escapeShellArg` on the key path and host (#3406).
   - The Claude reconcile test (`mcpRetireTest`) must still pass.
   - Codex activation entries must not run at the same time (#3316).

4. **Skills:**
   - **`home/development/claude-code-skills/default.nix` `localSkills`:**
     - a `let` binding `obsidianSkills = pkgs.fetchFromGitHub { owner = "obsidianmd"; repo = "obsidian-skills"; rev = "9c9560a870fd490b0e1a847f2c8401a50e2d931d"; hash = <prefetched>; };`;
     - entries `obsidian-markdown`, `obsidian-bases` and `json-canvas`, each with
       `src = "${obsidianSkills}/plugins/obsidian/skills/<name>"` and `to = everyAgent`, with a comment naming the
       source and licence, like `stageshow`.
   - **Rewrite `home/development/claude-code-skills/obsidian/SKILL.md`:**
     - frontmatter `name` and `description` (triggers: notes, vault, Obsidian, Nexus);
     - the Nexus path and top-level layout (folder numbers and names only, no client names);
     - generated folders `60 Reports` and `70 GitHub`, which agents never edit;
     - new notes link up to their area's map of content (MOC);
     - moves and renames go through `notesmd-cli move` (`ob`);
     - credential-named notes are never opened, read, grepped or quoted, with the filename patterns listed;
     - prefer `obsidian-rest` when Obsidian is open, file tools otherwise;
     - point at the three format skills for Obsidian markdown, Bases and Canvas.

   → verify by T1 and T2.

   Deps: none

   Traps:
   - The repo is public, so no client or note names.
   - Get the hash with `nix-prefetch-github` or a fake-hash build. Never guess it.

## Tests

- **T1 (eval and fixtures on p620,** through `extendModules`**):**
  - **As configured:**
    - `systemd.user.timers` has `obsidian-github-docs` and `obsidian-report-nixos-updates`, and `systemd.user.paths`
      has `obsidian-report-morning`;
    - `home.packages` names include `obsidian-rest-mcp`;
    - the agy shared MCP file and the Claude shared MCP JSON both point `obsidian-rest` at
      `/etc/profiles/per-user/olafkfreund/bin/obsidian-rest-mcp` (or the profile directory);
    - meetingai's `exportFolder` and `sessionVariables.OBSIDIAN_VAULT_PATH` name Nexus.
  - **With `features.desktop.obsidian = false`:** none of the three units, no `obsidian-rest-mcp` package, and no
    `obsidian-rest` in the agy or Claude desired sets.
  - **razer as configured:** no feed units and no `obsidian-rest-mcp`. The three skills are linked under
    `.claude/skills` and `.agents/skills`.
  - **Wrapper body:** contains `OBSIDIAN_PROTOCOL=http` for `localhost` and the escaped key path, with no `cat` and no
    `VERIFY_SSL`.
- **T2 (build):**
  - `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` exit 0;
  - p510's drvPath evaluates;
  - the `writeShellApplication` builds run shellcheck.
- **T3 (after the switch on p620, once Nexus exists):**
  - **GitHub docs:** `systemctl --user start obsidian-github-docs` leads to:
    - `70 GitHub/nixos_config/README.md` exists with mode `0444` and front-matter;
    - `GitHub MOC.md` lists the repos;
    - the journal names any failed repos.
  - **NixOS report:** `systemctl --user start obsidian-report-nixos-updates` leads to either today's note or
    "no draft today".
  - **Morning report:** `touch ~/.cache/oma-morning-repo/summary.txt` leads to today's morning note.
  - **MCP:** `claude mcp list`, `codex mcp list` and `jq '.mcpServers|has("obsidian-rest")'` on agy's config show
    `obsidian-rest`. With Obsidian open on Nexus, one list-files call returns Nexus files.
  - **Skills:** `ls ~/.claude/skills ~/.agents/skills` shows the three new skills and the rewritten `obsidian` skill.

## Post-merge

- Deploy only after `~/Documents/Nexus` exists (the vault work outside the repo).
- Announce on the bus, then switch p620 (`just p620`) and razer (`just deploy-via-p620 razer`) from `main`, then run
  T3 on p620.

## Rollback

- Revert the merge and switch both hosts again.
- Then by hand:
  - `codex mcp remove obsidian-rest`;
  - delete the `obsidian-rest` key in `~/.gemini/config/mcp_config.json`;
  - `rm -rf ~/.cache/obsidian-github-docs`.
- The generated vault folders can stay or be deleted.

## Deviations

None yet.

## Evidence

## Review triage
