---
status: approved
issue: 3425
spec: spec/2026-12-04-3425-obsidian-nexus.md
coders:
  1: claude  # Fable through agent-mcp: the owner asked for Fable to implement (2026-12-04)
  2: claude  # same worker, follow-up turn
  3: claude  # same worker, follow-up turn
  4: claude  # same worker, follow-up turn
tiers:
  1: "heavy — recursive rsync --delete into a user folder; red checks: symlinked target refused, outside sentinel untouched, failed fetch keeps the copy"
  2: "standard — five existing files across hosts and shells, with an eval check per file"
  3: "heavy — changes the wrapper that carries the REST key path; red checks: loopback-only HTTP, escaped key path, no store path in synced configs, stale entries replaced"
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
dependencies:
  - home/development/claude-code-skills/default.nix  # new pinned fetchFromGitHub source (obsidianmd/obsidian-skills)
---

# Plan: feed the Nexus vault and give every agent the same Obsidian tools

Implements the approved spec. Decisions carried over:

- **Vault:** `~/Documents/Nexus`.
  - The vault itself is built outside the repo.
  - p620 gets the feeds and the MCP registrations; razer gets the skills and the path changes; p510 is not built or
    switched.
- **Feeds** are user units running `writeShellApplication` scripts:
  - generated files are mode `0444` and written atomically: a hidden `.tmp.*` file in the destination folder, then
    `chmod 0444` and `mv -f` (same filesystem, so the rename is atomic);
  - each feed exits 0 with a log line when the vault does not exist;
  - no secret goes into the Nix store: `gh` and `gog` use the owner's login.
- **GitHub docs:** every non-archived repo of the owner, from `gh api user`.
  - Copies `README.md`, `docs/**/*.md` and every image those notes link to inside the repo (any folder), each under
    5 MB, to `70 GitHub/<repo>/`, with Bases front-matter (existing keys win, ours get a `github_` prefix on a clash).
  - Regenerates `70 GitHub/GitHub MOC.md`.
  - Daily at 06:30, `Persistent=true`.
- **NixOS update report:** read from today's Gmail draft "NixOS updates ready — <date>" with `gog` in read-only mode.
  - Its HTML part becomes markdown through `pandoc -f html -t gfm`.
  - Written to `60 Reports/NixOS-Updates/<YYYY>/<YYYY-MM-DD>.md`, daily at `07:45 UTC`, `Persistent=true`.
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
   - **Module shape:** `config = lib.mkIf (cfg.enable && cfg.obsidian) { ... }`, the same gate as
     `home/desktop/obsidian/default.nix:11`, with `let vault = "${config.home.homeDirectory}/Documents/Nexus";`.
   - **Shared shell helper `put`** (a bash function in each script):
     - writes stdin to `mktemp "$dir/.tmp.XXXXXX"` in the destination folder;
     - `chmod 0444`, then `mv -f` over the target;
     - `mkdir -p` makes the folder first.
   - **Every script** starts with `[ -d "$VAULT" ] || { echo "no vault at $VAULT"; exit 0; }`.
   - **`obsidian-github-docs`:** a oneshot service plus a timer (`OnCalendar=*-*-* 06:30`, `Persistent=true`).
     - `runtimeInputs`: `gh`, `git`, `rsync`, `jq`, `python3`, `coreutils`, `findutils`.
     - **Listing:**
       - `owner=$(gh api user --jq .login)`;
       - `gh repo list "$owner" --no-archived --limit 500 --json name,url,description,defaultBranchRef`.
     - **Cache:** `~/.cache/obsidian-github-docs/<repo>`.
       - The first run: `git clone --depth 1 --filter=blob:limit=5m --branch <default> <url>`.
       - Later runs: `git fetch --depth 1 origin <default>` then `git reset --hard FETCH_HEAD`.
       - A failure is logged and counted, the repo is skipped, and its last copy stays. The unit exits non-zero only if
         every repo failed.
     - **Staging:** per repo, a directory under `$XDG_RUNTIME_DIR`, filled by `nexus-frontmatter.py stage <repo-dir> <stage-dir> <repo> <url>`.
       - It copies `README.md` and `docs/**/*.md` (regular files under 5 MB, not symlinks).
       - It adds front-matter: `type: github-doc`, `repo`, `path`, `source_url`, `synced` (ISO date). Existing keys
         win; a clashing key of ours is written as `github_<key>`.
       - It copies every image (`png jpg jpeg gif svg webp`) that a copied note links to with a relative path resolving
         inside the repo (markdown `![](x)` and `<img src>`), keeping the relative path. Regular files under 5 MB only.
     - **Publish:**
       - The script refuses (logs, skips the repo) if `$VAULT/70 GitHub` or `$VAULT/70 GitHub/<repo>` is a symlink, or
         resolves outside `$VAULT/70 GitHub` (`realpath` check).
       - Then `rsync -rt --delete --chmod=F444,D755 "$stage/" "$VAULT/70 GitHub/<repo>/"`.
     - **`GitHub MOC.md`:** written with `put`. One bullet per repo, `[[70 GitHub/<repo>/README|<repo>]] — <description>`,
       or the plain name when there is no README.
   - **`obsidian-report-nixos-updates`:** a oneshot service plus a timer (`OnCalendar=*-*-* 07:45 UTC`, `Persistent=true`).
     - `Unit.After` and `Wants` are `gog-token-import.service`.
     - `runtimeInputs`: `jq`, `pandoc`, `coreutils`.
     - `gog` is called as `${config.home.profileDirectory}/bin/gog`, the wrapped binary from
       `home/shell/gogcli/default.nix:29`, with `--account ${lib.escapeShellArg config.programs.gogDashboard.account}`,
       `--readonly`, `--no-input`, `-j` and `--results-only`.
     - **Listing and picking:**
       - `gmail drafts list --all` gives the ids. Each `gmail drafts get "$id"` gives `message.payload`.
       - It keeps drafts whose `Subject` header starts with `NixOS updates ready` and whose `internalDate` (ms) falls on
         today's UTC date, and takes the highest `internalDate`.
     - **Converting:**
       - The HTML body is the first `mimeType == "text/html"` node, searched recursively (the root payload or any nested
         `parts`).
       - `body.data` is decoded base64url: `tr '_-' '/+'`, padded to a multiple of 4, then `base64 -d`.
       - Then `pandoc -f html -t gfm`.
     - The note gets front-matter `type: report`, `source: nixos-update-check`, `report_date: <YYYY-MM-DD>`, and is
       written with `put`.
     - **Exit codes:** any failing `gog`, `jq` or `pandoc` call exits non-zero (`set -e`). "no draft today" exits 0.
   - **`obsidian-report-morning`:** a path unit (`PathChanged=%h/.cache/oma-morning-repo/summary.txt`) plus a oneshot
     service.
     - It reads `rows.tsv` (repo, kind, ref, title, state, when, author) and `summary.txt`.
     - It writes `60 Reports/Morning-Repo/<YYYY>/<YYYY-MM-DD>.md` with `put`:
       - front-matter `type: report`, `source: morning-repo`, `report_date`;
       - the summary line;
       - per repo, a `###` heading and a table with `|` escaped as `\|`.
   - **`home/desktop/obsidian/nexus-frontmatter.py`:**
     - standard library only, run with `python3 -I`;
     - also holds `selftest` (`python3 -I nexus-frontmatter.py selftest`), which `checkPhase` runs (T2). Its fixtures:
       - existing front-matter with a `type:` key (no duplicate keys after);
       - a README linking `assets/logo.png` (copied);
       - an unlinked `docs/big.png` (not copied);
       - a link escaping with `../../` (refused);
       - a 6 MB markdown file (skipped);
       - a symlinked note (skipped).

   → verify by T1, T2 and T2b.

   Deps: none

   Traps:
   - `writeShellApplication` sets `errexit`, `nounset` and `pipefail`.
   - Home Manager units go under `systemd.user.services`, `.timers` and `.paths`, with
     `Install.WantedBy = [ "timers.target" ]` or `[ "paths.target" ]`.
   - No `builtins.readFile` of anything secret.
   - The unwrapped `pkgs.gogcli` cannot open the keyring without a TTY, so always use the profile `gog`.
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
     - A function `{ lib, pkgs, mcpCfg }` that returns `pkgs.writeShellScriptBin "obsidian-rest-mcp"`.
     - Its `rest-api` body is the existing wrapper body (`claude-code-mcp.nix:146-153`), unchanged.
     - Its `zero-dependency` body is `exec ${pkgs.customPkgs.obsidian-mcp}/bin/obsidian-mcp ${lib.escapeShellArg vaultPath} "$@"`,
       behind an `assert` that `vaultPath != null`.
   - **The gate:** `obsidianActive = (mcpCfg.enable or false) && (mcpCfg.obsidian.enable or false) && (config.features.desktop.obsidian or false)`.
     It is defined the same way in `claude-code-mcp.nix`, `antigravity-config.nix` and `codex-cli.nix`. Add
     `osConfig ? null` to `codex-cli.nix`'s arguments, with `mcpCfg = if osConfig == null then { } else osConfig.features.ai.mcp or { }`.
   - **`home/development/claude-code-mcp.nix`:**
     - import the new file;
     - add `home.packages = lib.optional obsidianActive obsidianRestMcp;`;
     - set the `obsidian-rest` entry to `{ type = "stdio"; command = "${config.home.profileDirectory}/bin/obsidian-rest-mcp"; args = [ ]; }`;
     - keep the retire list.
   - **`home/development/antigravity-config.nix`:** add `// lib.optionalAttrs obsidianActive { obsidian-rest = { command = "<profile>/bin/obsidian-rest-mcp"; args = [ ]; }; }`
     to `overrideMcpServers`, so it wins over any existing entry.
   - **`home/development/codex-cli.nix`:** add `codexObsidianMcp = lib.mkIf obsidianActive (lib.hm.dag.entryAfter [ "codexAgentMcp" ] ...)`.
     - `cur=$(codex mcp get obsidian-rest --json 2>/dev/null | jq -r '.transport.command // empty')`.
     - If `cur` is empty, `codex mcp add obsidian-rest -- <profile>/bin/obsidian-rest-mcp`.
     - If `cur` differs, `codex mcp remove obsidian-rest` first.
     - `$DRY_RUN_CMD` on writes, and never `exit`.

   → verify by T1, T2 and T3.

   Deps: none

   Traps:
   - The loopback-only HTTP rule and `lib.escapeShellArg` on the key path and host stay (#3406).
   - `mcpRetireTest` must still pass.
   - Codex activation entries never overlap (#3316).

4. **Skills:**
   - **`home/development/claude-code-skills/default.nix`:**
     - a `let` binding `obsidianSkills = pkgs.fetchFromGitHub { owner = "obsidianmd"; repo = "obsidian-skills"; rev = "9c9560a870fd490b0e1a847f2c8401a50e2d931d"; hash = <prefetched>; };`;
     - `localSkills` entries `obsidian-markdown`, `obsidian-bases` and `json-canvas`, each
       `{ src = "${obsidianSkills}/plugins/obsidian/skills/<name>"; to = everyAgent; }`, with a comment naming the source
       and the MIT licence.
   - **Rewrite `home/development/claude-code-skills/obsidian/SKILL.md`:**
     - frontmatter `name: obsidian` and a `description` that triggers on notes, vault, Obsidian and Nexus;
     - **the vault:** `~/Documents/Nexus`, with this top-level layout (and no client or note names):
       - `00 Home` (start page, MOCs);
       - `10 Inbox`;
       - `20 Work` (`Synechron`, `Clients/<client>`);
       - `30 Meetings` (meetingai output);
       - `40 Knowledge` (`NixOS`, `Linux`, `Kubernetes`, `Cloud`, `Terraform`, `AI`, `DevOps-Wiki`);
       - `50 Personal`;
       - `60 Reports` (generated);
       - `70 GitHub` (generated, read-only);
       - `80 Templates`;
       - `90 Archive`.
     - **Rules:**
       - Never edit `60 Reports` or `70 GitHub`.
       - A new note goes in the right area and links up to that area's map of content, `<Area> MOC.md`.
       - Keep the link style of the note being edited.
       - Move or rename only with `notesmd-cli move` (`ob`), so links are updated.
       - Never open, read, grep or quote a note whose filename matches (case-insensitive) `key`, `token`, `password`,
         `passwd`, `login`, `credential`, `secret`, `oauth`, `ssh keys`, `api` as a word, or `NI Number`. If unsure, ask
         the owner. Those notes are also in the vault's `.gitignore` and in Obsidian's excluded files.
       - Use `obsidian-rest` when Obsidian is open, file tools otherwise.
       - For Obsidian syntax, use the `obsidian-markdown`, `obsidian-bases` and `json-canvas` skills.
       - Never edit `.obsidian/`.

   → verify by T1 and T2.

   Deps: none

   Traps:
   - The repo is public: folder names only.
   - Get the hash with a fake-hash build or `nix-prefetch-github`. Never guess it.

## Tests

- **T1 (eval and fixtures on p620,** through `extendModules`**):**
  - **As configured:**
    - The `obsidian-github-docs` and `obsidian-report-nixos-updates` timers exist. The second has
      `OnCalendar = "*-*-* 07:45 UTC"` and `After` contains `gog-token-import.service`.
    - The `obsidian-report-morning` path unit exists.
    - `obsidian-rest-mcp` is in `home.packages`.
    - The `obsidian-rest` entry is checked, command and arguments, in two places: the Claude desired JSON and the agy
      override JSON. Both name `<profileDirectory>/bin/obsidian-rest-mcp` with `args []`, not a store path.
    - The Codex activation text contains `codex mcp get obsidian-rest --json` and the remove/add logic.
    - These settings name Nexus: meetingai's `exportFolder`, `home.sessionVariables.OBSIDIAN_VAULT_PATH`, the bash and
      zsh init text, and `osConfig.features.ai.mcp.obsidian.vaultPath`.
  - **With `features.desktop.obsidian = false`:** none of the three units, no `obsidian-rest-mcp`, no `obsidian-rest`
    in the Claude or agy sets, and no `codexObsidianMcp` activation.
  - **With `ai.mcp.enable = false`:** no `obsidian-rest` anywhere.
  - **razer as configured:** no feed units, no `obsidian-rest-mcp`.
  - **Built wrapper (red checks):**
    - `OBSIDIAN_PROTOCOL=http` with host `localhost`, and `https` with a fixture host `nas.example`;
    - an escaped key path;
    - no `cat` and no `VERIFY_SSL`;
    - a zero-dependency fixture with a vault path containing a space produces a single quoted argument.
- **T2 (build):**
  - `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` exit 0;
  - p510's drvPath evaluates;
  - shellcheck runs on the three scripts;
  - `nexus-frontmatter.py selftest` passes in the build;
  - `mcpRetireTest` passes;
  - each of the three new skills' `SKILL.md` exists in the built home files with the expected `name:`;
  - the rewritten `obsidian/SKILL.md` contains the generated-folder rule and the credential filename patterns.
- **T2b (feed behaviour before the deploy, red checks):** run the built scripts with `VAULT` pointed at a temp vault
  under the scratchpad.
  - **GitHub feed:** a local bare git fixture repo stands in for GitHub (the owner and the list are faked with a `gh`
    stub on `PATH`).
    - Revision 1 is mirrored, then revision 2 (changed README) replaces it, and the files are `0444` with directories
      `0755`.
    - A sentinel file outside `70 GitHub/<repo>` is untouched after `--delete`.
    - A symlinked `70 GitHub/<repo>` is refused.
    - A failing fetch keeps revision 2's copy.
  - **NixOS report:** with a `gog` stub returning a multipart draft (HTML nested two levels, unpadded base64url),
    today's note has the converted text and front-matter, and is `0444`.
    - A second run the same day replaces it.
    - A stub returning no matching draft exits 0 and writes nothing.
    - A stub that fails exits non-zero.
  - **Morning report:** a fixture `rows.tsv` with a `|` in a title renders the escaped table.
  - **Missing vault:** every script exits 0 and writes nothing.
- **T3 (after the switch on p620, once Nexus exists):**
  - **GitHub docs:** `systemctl --user start obsidian-github-docs` writes `70 GitHub/nixos_config/README.md` (`0444`,
    with front-matter) and `GitHub MOC.md`, and the journal names any failed repos.
  - **NixOS report:** `systemctl --user start obsidian-report-nixos-updates` writes today's note, or logs
    "no draft today" and exits 0.
  - **Morning report:** `touch ~/.cache/oma-morning-repo/summary.txt` gives a morning note whose mtime is newer than
    the touch.
  - **MCP:** each agent's `obsidian-rest` command is the profile wrapper:
    - `codex mcp get obsidian-rest --json`;
    - `jq '.mcpServers["obsidian-rest"]'` on `~/.gemini/config/mcp_config.json`;
    - `jq '.mcpServers["obsidian-rest"]'` on `~/.claude.json`.

    With Obsidian open on Nexus, one list-files call returns Nexus files.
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

Steps 1–4 (Fable worker, native `coder` agent: agent-mcp refused the Claude backend with `backend_unverified` until the
client was reconnected):

- **Stubs:** T2b injects fake `gh`/`gog` through `NEXUS_GH`, `NEXUS_GOG` and `VAULT` (defaults unchanged), because
  `writeShellApplication` puts the real `gh` ahead of `PATH` and `gog` is called by absolute profile path.
- **`synced`:** the cached file's modification date, not today's, so unchanged notes stay byte-identical and rsync
  skips them.
- **`source_url`:** `<url>/blob/HEAD/<path>`; GitHub resolves `HEAD` to the default branch.
- **Symlinked `70 GitHub` root:** the run stops with exit 1; a symlinked repo folder is still refused per repo.
- **Repos without documents:** no folder, listed by name in the MOC; folders emptied by `--delete` are removed.
- **Private repos:** `gh auth git-credential` per git call, `GIT_TERMINAL_PROMPT=0`.
- **`codexObsidianMcp`:** ordered after `codexNixdMcp` and `codexAgentMcp`; the `codex mcp get` lookup ends in
  `|| true` so a missing entry does not abort activation.
- **Skill entries:** `lib.genAttrs` for the three upstream skills.
- **Added:** repo names outside `[A-Za-z0-9._-]` are skipped; `git remote set-url` before each fetch; the morning feed
  exits 0 without input; the NixOS feed exits 1 for a draft with no HTML part.

## Evidence

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] the move from $XDG_RUNTIME_DIR crosses filesystems, so it is not atomic => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r1 F2 [blocker] the mirror had no symlink boundary and wrong file and directory modes => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r1 F3 the 07:45 local timer runs before the 07:00 UTC draft in summer => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r1 F4 the unwrapped gog cannot open the keyring, and the draft list was one page => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r1 F5 reset --hard kept the old commit, and linked images outside docs/ were missed => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r1 F6 stale agy and Codex entries would survive, and the vault path was not escaped => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r1 F7 the tests left feed behaviour and several settings unchecked => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r1 F8 the tiers understated the risk, and dependencies missed the new pinned source => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r1: 7 findings
- agy-plan r1 F1 [blocker] runtimeInputs named a missing gog package, the unwrapped binary and no token ordering => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r1 F2 [blocker] the temp file under $XDG_RUNTIME_DIR made the move non-atomic => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r1 F3 [blocker] step 4 lacked the folder layout and the credential filename patterns => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r1 F4 reset --hard reset to the stale HEAD => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r1 F5 duplicate front-matter keys, non-ISO dates, recursive chmod churn and ambiguous MOC links => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r1 F6 the sparse checkout missed README images outside docs/ => fixed (spec/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r1 F7 the gates lacked ai.mcp.enable and desktop.enable, codex-cli.nix lacked osConfig, and the vault path was unescaped => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
