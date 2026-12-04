---
status: approved
issue: 3425
spec: spec/2026-12-04-3425-obsidian-nexus.md
coders:
  1: claude  # Fable through agent-mcp: the owner asked for Fable to implement (2026-12-04)
  2: claude  # same worker, follow-up turn
  3: claude  # same worker, follow-up turn
  4: claude  # same worker, follow-up turn
  5: claude  # Fable through agent-mcp, same worker (owner asked for Fable)
  6: claude  # Fable through agent-mcp, same worker
tiers:
  1: "heavy — recursive rsync --delete into a user folder; red checks: symlinked target refused, outside sentinel untouched, failed fetch keeps the copy"
  2: "standard — five existing files across hosts and shells, with an eval check per file"
  3: "heavy — changes the wrapper that carries the REST key path; red checks: loopback-only HTTP, escaped key path, no store path in synced configs, stale entries replaced"
  4: "light — a pinned fetch in the skills registry and one SKILL.md rewrite, checked by the built skill directories"
  5: "heavy — reads private session logs and a credential file; red check: an exception-text leak of a sentinel key fails the selftest"
  6: "heavy — new system service, a new agenix secret and a listening port; eval checks of bind address, hardening and firewall"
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
  - home/desktop/obsidian/nexus-dashboard.py
  - modules/services/wakapi.nix
  - hosts/p620/configuration.nix
  - secrets.nix
  - secrets/wakapi-salt.age  # created by the owner
  - home/development/wakatime.nix
  - home/development/default.nix
  - home/development/vscode.nix
  - home/development/zed-editor.nix
dependencies:
  - home/development/claude-code-skills/default.nix  # new pinned fetchFromGitHub source (obsidianmd/obsidian-skills)
---

<!-- markdownlint-disable MD013 -->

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
- **NixOS update report:** read from today's Gmail draft `NixOS updates ready — <date>` with `gog` in read-only mode.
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

5. **Dashboard feed** (`home/desktop/obsidian/nexus-dashboard.py`, new; `home/desktop/obsidian/nexus.nix`):
   Deps: 1 (the `put` rule, gate and stub variables in `nexus.nix`)
   - **Script:** Python, standard library only. It runs as `python3 -I` from a `writeShellApplication` named
     `obsidian-dashboard`, with `runtimeInputs = [ gh python3 ]`.
     - It honours `VAULT`, `NEXUS_GH` and `HOME`, like the step 1 feeds.
     - It writes four notes into `$VAULT/60 Reports/Dashboard/` through the same atomic `put` rule as step 1: a hidden
       temp file in the destination folder, mode 0444, then a rename.
     - Each note has front-matter `type: dashboard`, `generated` (ISO time) and its own counters.
     - It exits 0 when the vault is missing.
   - **Units:** `obsidian-dashboard.service` (oneshot) and `.timer` (`OnCalendar=hourly`, `Persistent=true`), under the
     same gate as the step 1 units (`cfg.enable && cfg.obsidian`).
   - **Failure (no free-form error text):**
     - Each of the four notes is built in its own `try`.
     - A failing source writes `> [!warning] <source> unavailable: <code>`. `<code>` is one of a fixed set:
       `gh-failed`, `gh-timeout`, `bad-json`, `not-set-up`, `connection-refused`, `http-<status>` or `parse-error`.
     - Exception messages, command output and file contents are never written or logged.
     - The other notes still update. The script exits non-zero only if all four fail.
   - **Charts:** Mermaid `xychart-beta`, with quoted `x-axis [..]` labels and at most 15 bars. Every chart is followed
     by a markdown table with the same numbers.
   - **Repo list:**
     - Produced by this script: `gh repo list <login> --no-archived --limit 1000 --json name,pushedAt`.
     - Cached for 24 h in `~/.cache/obsidian-dashboard/repos.json`, written atomically.
     - The login comes from `gh api user --jq .login`.
   - **GitHub Work.md:**
     - Open issues: `gh search issues --owner <login> --state open --archived=false --limit 1000 --json
       repository,title,labels,createdAt,url`.
     - Open PRs: `gh search prs --owner <login> --state open --archived=false --limit 1000 --json
       repository,title,labels,createdAt,url`.
     - If a search returns exactly 1,000 results, the script repeats it once per repo from the repo list
       (`--repo <login>/<name>`) and merges the results, so no item is dropped. The note states how many queries ran.
     - Output:
       - a bar chart of open issues per repo (top 15);
       - a table of open PRs (repo, title, labels, age in days, link);
       - one `###` table of issues per repo (title, labels, age, link);
       - front-matter `open_issues` and `open_prs`.
   - **GitHub Activity.md** (last 30 days for the charts; the commit query covers 6 ISO weeks for `Time.md`):
     - **Commits:** `gh api -X GET search/commits -f q="author:<login> committer-date:>=<start of the oldest ISO week>"
       -f sort=committer-date -f order=desc -f per_page=100`, paged until empty.
       - The search API stops at 1,000 results. When `total_count` is over 1,000, the query is split by week (one query
         per ISO week, each paged), so every week is complete up to 1,000 commits.
       - A week still over 1,000 is marked `≥1000 (capped)` in its table cell.
     - **Merged PRs:** `gh search prs --author <login> --merged-at ">=<date>" --json closedAt,repository --limit 1000`.
     - **Closed issues:** `gh search issues --owner <login> --closed ">=<date>" --json closedAt,repository --limit 1000`.
     - **CI failures:** `gh run list -R <login>/<name> --status failure --created ">=<date>" --json databaseId --limit
       1000`, only for repos whose `pushedAt` is within 30 days.
     - Output: three line charts (commits, merged PRs, closed issues per day) and a bar chart of CI failures per repo.
   - **Agent Work.md** (last 14 days):
     - **Source:** `~/.local/state/agent-mcp/runs/*/meta.json`.
       - The script reads only `request.backend`, `request.kind`, `state`, `model`, `created_at` and `finished_at`
         (epoch ms), plus `result.usage.{input_tokens,output_tokens}` when present.
       - It never accesses `request.prompt` or `result.final_text`.
     - **Output:**
       - runs per day per backend;
       - success rate per backend (succeeded ÷ final);
       - tokens per day (input and output);
       - a table of backend × kind × state counts.
     - **Weekly usage:** the newest `~/.local/state/agent-usage/<date>.json` adds a "weekly usage" table. The script
       reads only its numeric fields and its backend, kind and model labels; free text is skipped.
   - **Time.md** (the current and the 5 previous ISO weeks, plus a 7-day table):
     - **Agent sessions:** `~/.claude/projects/*/*.jsonl` and `~/.codex/sessions/**/*.jsonl` whose mtime is within the
       window.
       - Each file is streamed line by line, with `json.loads` per line, keeping only the `timestamp` and `cwd` keys
         (Codex: `payload.timestamp` and `payload.cwd` when the top-level keys are missing). Lines that fail to parse
         are skipped.
       - **The cwd carries forward:** an event without a cwd belongs to the last cwd seen in that file, and events
         before the first cwd count under `unknown`.
       - Active time is the sum of the gaps between consecutive events in one file, counting only gaps of 15 minutes
         or less.
       - The project is `basename(cwd)` with a `-<digits>` or `-<digits>-<word>` suffix stripped (`nixos-3425` →
         `nixos`, `agent-mcp-6-impl` → `agent-mcp`).
     - **Commits:** the per-repo counts from the 6-week commit query, shown as **commits, not hours**, in their own
       table and chart.
     - **Meetings:** front-matter `date` and `duration` (`HH:MM:SS`) of `$VAULT/30 Meetings/*/notes.md`.
       - The project is the first client folder name under `$VAULT/20 Work/Clients/` that appears, case-insensitively,
         in the meeting title.
       - Otherwise it is `meetings`.
     - **Editor:**
       - Read `api_key` from `~/.wakatime.cfg` (configparser, section `[settings]`).
       - Any parse error maps to the fixed code `not-set-up`; parser text is never kept.
       - The request always goes to `http://127.0.0.1:<port>/api/compat/wakatime/v1/users/current/summaries?start=<oldest
         week start>&end=<today>`, with header `Authorization: Basic base64(api_key)`. `<port>` is `NEXUS_WAKAPI_PORT`,
         default 3456. `api_url` in the file is ignored.
       - The request uses `urllib`, a 10 s timeout and redirects disabled (a handler that raises on any 3xx).
       - Hours per project per day come from `data[].projects[]`.
       - A missing file or a refused connection shows "Wakapi not set up". The key is never logged or written.
     - **Output:**
       - one bar chart per hour source (agents, meetings, editor) of hours per project for the current week (top 10);
       - the commit chart, labelled as counts;
       - one table per source of project × week;
       - a 7-day table with one column per source, never summed.

       `Time.md` states that the sources overlap.
   - **`selftest` subcommand** (run in the derivation's `checkPhase`, as in step 1). Fixtures and exact assertions:
     - **Claude JSONL:** events at 0, 5 and 25 minutes give 5.0 minutes. A user line holding `SECRET-PROMPT` is never
       output.
     - **Codex JSONL:** the first line has `payload.cwd=/x/nixos-3425`, then three timed lines without a cwd. All count
       to `nixos`.
     - **agent-mcp:** two `meta.json` files, one with usage (100 in, 20 out) and one without. The table cells are exactly
       `2` runs and `100` / `20` tokens. A `final_text` holding `SECRET-ANSWER` never appears.
     - **agent-usage:** one `<date>.json` with a numeric total, which appears in the weekly table.
     - **Meetings:** one note titled after a fixture client folder (`ClientA`), duration `01:02:03`, which counts 1.03 h
       to `ClientA`. One unmatched note counts to `meetings`.
     - **GitHub:** stub `gh` JSON for one issue, one PR (with labels) and two repos, one archived (excluded). One run
       failure counts to the active repo.
     - **Wakapi:** a summary JSON with one project of 3600 s, which shows `1.0`.
     - **Credentials:** a malformed `~/.wakatime.cfg` whose bad line holds `SECRET-KEY-SENTINEL`, and a valid one with
       `api_key = SECRET-KEY-SENTINEL` and `api_url = http://evil.invalid`. No note contains the sentinel. No request goes
       to any host but `127.0.0.1`: urllib is patched to record the URLs.
     - **Charts:** each chart line matches `^(x-axis \[.*\]|bar \[[0-9., ]*\]|line \[[0-9., ]*\])$`, and every note has
       `type: dashboard`.
   - **Start page:** `~/Documents/Nexus/00 Home/Home.md` is vault content, not repo content. After merge, the manager
     adds a "Dashboard" panel row that embeds `![[60 Reports/Dashboard/GitHub Work]]`, `GitHub Activity`, `Agent Work`
     and `Time`. T3 checks it.
   - **The `obsidian` skill** (`home/development/claude-code-skills/obsidian/SKILL.md`):
     - It adds `60 Reports/Dashboard/` to the generated, read-only folders.
     - It gives the owner's `~/.wakatime.cfg` content:

       ```ini
       [settings]
       api_url = http://127.0.0.1:3456/api
       api_key = <key from Wakapi>
       ```

   - **Verify:**
     - the T2 build with the selftest;
     - T2b-dash;
     - the T1 unit checks (in Tests).
   - **Red check (heavy):** the selftest is first run against a version that writes `str(exception)` into the warning.
     It must fail on `SECRET-KEY-SENTINEL`, then pass with the fixed codes.
   - **Traps:**
     - `writeShellApplication` puts `gh` ahead of `PATH`, so stubs go in through `NEXUS_GH`.
     - Session logs are large: stream them, never `read()` a whole file.
     - GitHub search allows 30 requests a minute. An hourly run makes about 8 to 15 calls, and per-repo fallbacks
       sleep 2 s between calls.

6. **Wakapi and the editor clients:**
   Deps: none (independent of 5; `secrets/wakapi-salt.age` is already committed, `5fac89b1a`)
   - **`modules/services/wakapi.nix` (new):**
     - Options: `features.wakapi.enable` (`mkEnableOption`) and `features.wakapi.port` (default `3456`).
     - Under `mkIf cfg.enable`, it sets `services.wakapi`:
       - `enable = true`;
       - `settings.db.dialect = "sqlite3"`. This is what reaches Wakapi's config file. `database.dialect` only orders
         the PostgreSQL units.
       - `settings.server = { listen_ipv4 = "127.0.0.1"; listen_ipv6 = "-"; port = cfg.port; public_url =
         "http://127.0.0.1:${toString cfg.port}"; }`;
       - `settings.security.allow_signup = true`, turned off in a later issue after the owner signs up;
       - `settings.app.leaderboard_enabled = false`;
       - `environmentFiles = [ config.age.secrets.wakapi-salt.path ]`.
     - `age.secrets.wakapi-salt = { file = ../../secrets/wakapi-salt.age; mode = "0400"; owner = "root"; }`, declared
       inside the same `mkIf`.
     - `systemd.services.wakapi.serviceConfig.ProtectSystem = lib.mkForce "strict"`. Upstream sets `"full"` at normal
       priority. `DynamicUser`, `NoNewPrivileges` and `ProtectHome` are already `true` upstream; the eval asserts them.
     - No `networking.firewall` change. The p620 firewall is off (`hosts/p620/configuration.nix:108`), so loopback-only
       binding is the only guard.
   - **`hosts/p620/configuration.nix`:** import `../../modules/services/wakapi.nix` and set `features.wakapi.enable =
     true;` next to the other `features.*` services.
   - **`secrets.nix` and `secrets/wakapi-salt.age`:** already done by the manager and the owner (`e7d651dde`,
     `5fac89b1a`). The worker never creates, reads or edits the secret.
   - **`home/development/wakatime.nix` (new):**
     - It is imported from `home/development/default.nix`.
     - Arguments: `{ lib, pkgs, osConfig ? null, ... }`.
     - It uses the guard `wakapiOn = osConfig != null && (osConfig.features.wakapi.enable or false);`.
     - Under `mkIf wakapiOn`:
       - `home.packages = [ pkgs.wakatime-cli ]`;
       - `home.file.".config/nvim/lua/plugins/wakatime.lua".text = ''return { { "wakatime/vim-wakatime", lazy = false
         } }''`, the same pattern as `home/shell/lazyvim/default.nix:20`. LazyVim installs the plugin; Nix does not. This
         is placed here instead of the spec's `home/development/nvim.nix`, because LazyVim owns the plugin list.
   - **`home/development/vscode.nix`:**
     - Add `osConfig ? null` to its arguments, with the same `wakapiOn` guard.
     - Append `++ lib.optional wakapiOn wakatime.vscode-wakatime` to the `extensions` list (`:105`).
   - **`home/development/zed-editor.nix`:**
     - Add `osConfig ? null` and the guard.
     - Append `++ lib.optional wakapiOn "wakatime"` to `extensions` (`:32`). The extension is listed in
       `zed-industries/extensions` `extensions.toml` at version 0.1.10.
   - **Verify (T1-wakapi), `nix eval`:**
     - **On p620:**
       - `listen_ipv4 == "127.0.0.1"`, `listen_ipv6 == "-"` and `port == 3456`;
       - `settings.db.dialect == "sqlite3"`;
       - the final `systemd.services.wakapi.serviceConfig` has `ProtectSystem == "strict"` and `DynamicUser`,
         `NoNewPrivileges` and `ProtectHome` all true;
       - `EnvironmentFile` contains the agenix path;
       - the HM files show `wakatime-cli` in `home.packages`, `.config/nvim/lua/plugins/wakatime.lua`, the VS Code
         extension in `programs.vscode` extensions, and `"wakatime"` in Zed's `auto_install_extensions`.
     - **On razer and p510:** `services.wakapi.enable == false`, no `systemd.services.wakapi`, and none of the four
       client entries.
     - `just test-host p620`.
   - **Red check (heavy):** the same eval with `ProtectSystem = lib.mkDefault "strict"` (the old plan) must show
     `"full"`, then `"strict"` with `mkForce`.
   - **Traps:**
     - agenix fails evaluation if the `.age` file is untracked in git. It is committed.
     - `osConfig` is missing in a standalone Home Manager evaluation. `osConfig ? null` plus the `!= null` guard keeps
       it from throwing.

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

- **T2b-dash:** run the built `obsidian-dashboard` with `VAULT` set to a temp vault, `NEXUS_GH` set to a stub, and `HOME` set to a fixture home (Claude and Codex JSONL, agent-mcp `meta.json`, an agent-usage JSON, no `~/.wakatime.cfg`). Expect four notes with mode 0444, "Wakapi not set up" in `Time.md`, and no fixture prompt, answer or key text in any note. Then make the stub fail only `search issues`: `GitHub Work.md` shows `gh-failed` and `GitHub Activity.md` still updates, which proves the notes fail independently. Also eval the units: `OnCalendar=hourly` and `Persistent=true` on p620, and both units absent with `features.desktop.obsidian = false`.
- **T1-wakapi:** the step 6 eval checks on p620, razer and p510.
- **T3 additions (after the switch, p620):**
  - `systemctl --user start obsidian-dashboard` writes the four notes.
  - `curl -s 127.0.0.1:3456/api/health` returns `app=1` and `db=1`.
  - After the owner signs up and writes `~/.wakatime.cfg`, one edit each in VS Code, Neovim and Zed shows as a heartbeat in Wakapi, and a manual dashboard run lists the project in `Time.md`.
  - Home embeds the four dashboard notes, and the Mermaid charts draw in Obsidian.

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

Steps 5–6 (Fable worker through agent-mcp, `claude`/`fable`, tier heavy; verdict `denied_actions` only because the
coder guard refused `git add -N`; the manager staged and re-ran every check):

- **Wakapi recipients early:** `secrets.nix` got the `wakapi-salt` recipient rule (`e7d651dde`) before plan approval,
  because the owner's `manage-secrets.sh create` needs it; the owner then created the ciphertext (`5fac89b1a`).
- **Per-source isolation inside notes:** Activity and Time also fail per source, not only per note.
- **Charts:** no `title` or `y-axis` lines, so every chart line matches the selftest regex; headings carry titles.
- **Meetings:** matched on front-matter `title` plus the meeting folder name.
- **Weekly usage:** only the snapshot's `runs` object (labels and numbers).
- **Added:** urllib proxies disabled for the Wakapi request; a shared `checked` helper in `nexus.nix`; the dashboard
  unit runs with `Nice=19` and `IOSchedulingClass=idle` (manager), because one run parses about 6 GB of session logs.
- **Diff review fixes (manager):** per-note write failures are isolated; the morning report is staged before it
  replaces the last one; the dashboard gets `features.wakapi.port`; angle-bracket image paths with spaces are kept
  (selftest case added); Time fails as a whole when all four sources fail. Deferred findings: #3427.
- **Lint:** the spec and plan disable MD013 (as other plans do) and quote two placeholders; no content change.

\n- **Feed unit hardening (owner decision after the Codex PR review):** the four `obsidian-*` user units get
  `NoNewPrivileges`, `PrivateTmp`, `ProtectSystem = "strict"` and `ProtectHome = "read-only"` with write access to the
  vault, `~/.cache` and the gh/gog state folders. They are listed as an AGENTS.md rule 2 exception, with the reason in
  the new `docs/applications/obsidian-nexus.md` (nav in both mkdocs files). Checked: the dashboard ran under these
  settings, against a temp vault.
\n## Evidence

- 1: a0b150e62
- 1: `t2b.sh (stub gh/gog, bare git fixture, temp vault)` → 48 of 48 pass
- 1 red: `t2b.sh with a symlinked 70 GitHub/<repo> and an outside sentinel` → symlink refused, sentinel untouched
- 2: a0b150e62
- 2: `nix eval of the five Nexus paths on p620` → all name Nexus, no Caliti
- 3: a0b150e62
- 3: `t1-step3.sh (gate fixtures, wrapper red checks)` → 26 of 26 pass
- 3 red: `wrapper with a null vault path` → refuses to evaluate
- 4: a0b150e62
- 4: `ls .claude/skills .agents/skills in the built p620 home` → obsidian-markdown, obsidian-bases, json-canvas present
- 5: `nix build of obsidian-dashboard (selftest in checkPhase)` → selftest ok
- 5: `T2b-dash (stub gh, fixture HOME, temp VAULT)` → four 0444 notes, gh-failed isolated to GitHub Work, no fixture secret text
- 5 red: `selftest against a str(exception) warning` → AssertionError: Time leaks a fixture secret
- 6: `nix eval p620 systemd.services.wakapi.serviceConfig` → ProtectSystem strict, DynamicUser/NoNewPrivileges/ProtectHome true
- 6: `nix eval p620 services.wakapi.settings.server` → 127.0.0.1, -, 3456; razer services.wakapi.enable false
- 6 red: `same eval with ProtectSystem = lib.mkDefault "strict"` → "full"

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
- codex-plan r2: 9 findings
- codex-plan r2 F1 [blocker] exception text could leak the Wakapi key; endpoint taken from the file => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F2 [blocker] mkDefault loses to upstream ProtectSystem "full" => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F3 [blocker] steps numbered 1./2. fail check_plan_evidence => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F4 [high] repo list limit 30, no pushedAt, search caps, PR labels, cache not shared => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F5 [high] 6-week tables fed by 7/30-day queries; commits not hours => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F6 [high] meeting client grouping and agent-usage JSON dropped => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F7 [high] weak assertions; Codex cwd sparse; isolation; units => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F8 [high] T1/T3 isolation, IPv6, editors, health db=1, cfg header => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-plan r2 F9 [medium] ciphertext must be tracked before the build => fixed (5fac89b1a)
- agy-plan r2: 10 findings
- agy-plan r2 F1 [blocker] step numbering => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F2 [blocker] ProtectSystem mkDefault => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F3 [blocker] repo list limit and pushedAt => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F4 [blocker] 6-week windows; commit search sort => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F5 [major] meeting grouping => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F6 [major] database.dialect does not reach the config => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F7 [major] osConfig not in vscode/zed args; null guard => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F8 [minor] heavy step 6 needs a red check; firewall off on p620 => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F9 [minor] agent-usage JSON vs report md => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- agy-plan r2 F10 [minor] skill must carry the wakatime.cfg lines => fixed (plan/2026-12-04-3425-obsidian-nexus.md)
- codex-diff r1: 10 findings
- codex-diff r1 F1 [blocker] one failed note write stops the remaining notes => fixed (home/desktop/obsidian/nexus-dashboard.py)
- codex-diff r1 F2 per-repo fallback can still hit the 1000 cap => deferred: #3427
- codex-diff r1 F3 capped activity counts shown as exact => deferred: #3427
- codex-diff r1 F4 synced agy entry outlives the wrapper on razer => deferred: #3427
- codex-diff r1 F5 Codex registration not retired when Obsidian is disabled => deferred: #3427
- codex-diff r1 F6 a failed producer can replace the last good morning report => fixed (home/desktop/obsidian/nexus.nix)
- codex-diff r1 F7 feed user units have no hardening or documented exception => deferred: #3427
- codex-diff r1 F8 dashboard ignores features.wakapi.port => fixed (home/desktop/obsidian/nexus.nix)
- codex-diff r1 F9 image destinations with spaces are dropped => fixed (home/desktop/obsidian/nexus-frontmatter.py)
- codex-diff r1 F10 intent and spec are not in files: => rejected: they are the task's workflow artifacts, not implementation files
- agy-diff r1: 2 findings
- agy-diff r1 F1 the commit search pages before splitting by week => deferred: #3427
- agy-diff r1 F2 Time counts as written when all four sources fail => fixed (home/desktop/obsidian/nexus-dashboard.py)

- codex-pr r1: 3 findings
- codex-pr r1 F1 [blocker] feed services lack hardening or a documented exception => fixed (docs/applications/obsidian-nexus.md)
- codex-pr r1 F2 truncated activity results reported as exact => deferred: #3427
- codex-pr r1 F3 synced Obsidian registration survives on razer => deferred: #3427
