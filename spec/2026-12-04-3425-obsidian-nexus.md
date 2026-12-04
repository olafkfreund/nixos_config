---
status: approved
issue: 3425
intent: intent/2026-12-04-3425-obsidian-nexus.md
---

# Spec: feed the Nexus vault and give every agent the same Obsidian tools

## Design

### 1. Feeds: `home/desktop/obsidian/nexus.nix`

This is a new Home Manager module, imported from `home/desktop/obsidian/default.nix`. It is gated on
`features.desktop.obsidian`, which is true only on p620 (`Users/olafkfreund/p620_home.nix:20`). One `let` binding,
`vault = "${config.home.homeDirectory}/Documents/Nexus"`, is the only place the path is written in this module.

Each feed is a `writeShellApplication` with its `runtimeInputs` declared, run by a user unit, and shares three rules:

- **Read-only:** every generated file is set to mode `0444`.
- **Atomic writes:** a note is written to a hidden temp file (`.tmp.*`) in its destination folder, set to `0444`,
  then renamed over the target. A rename on the same filesystem is atomic, and Obsidian ignores dotfiles, so it never
  sees half a note. (`$XDG_RUNTIME_DIR` is tmpfs and `/home` is ext4, so a move from there would be a copy.)
- **Missing vault:** if the vault directory does not exist, the feed exits 0 with a log line and writes nothing.

| Unit | Trigger | Does |
| ---- | ------- | ---- |
| `obsidian-github-docs` | timer, daily 06:30, `Persistent=true` | Lists the owner's non-archived repos. Shallow-fetches each into `~/.cache/obsidian-github-docs/<repo>`. Copies `README.md`, `docs/**/*.md` and the images those notes link to into `70 GitHub/<repo>/`. Writes `70 GitHub/GitHub MOC.md`. |
| `obsidian-report-nixos-updates` | timer, daily `07:45 UTC` (the draft is written at 07:00 UTC), `Persistent=true` | Reads today's Gmail draft "NixOS updates ready — <date>". Converts its HTML to markdown. Writes `60 Reports/NixOS-Updates/<YYYY>/<YYYY-MM-DD>.md`. |
| `obsidian-report-morning` | path unit, `PathChanged=` on `~/.cache/oma-morning-repo/summary.txt` | Renders `rows.tsv` (repo, kind, ref, title, state, when, author) into `60 Reports/Morning-Repo/<YYYY>/<YYYY-MM-DD>.md`: one table per repo, with the one-line summary at the top. |

#### GitHub docs feed

- **Listing:** `gh repo list <owner> --no-archived --limit 500`. The owner comes from `gh api user`, so no name is
  hard-coded.
- **Fetching:** each repo is shallow-cloned at depth 1 with `--filter=blob:limit=5m`, then fetched and reset to the
  fetched commit of the default branch.
  - Copied: `README.md`, `docs/**/*.md`, and every image (`png jpg jpeg gif svg webp`) that one of those notes links to
    with a relative path that stays inside the repo, wherever it lives (for example `assets/logo.png`).
  - Files over 5 MB, symlinks and anything else are skipped.
  - The mirror is per repo: `rsync --delete` runs inside `70 GitHub/<repo>/` only.
    - The script refuses to run if any component of that path is a symlink.
    - Files are mode `0444` and directories `0755`, set by rsync (`--chmod=F444,D755`), so unchanged repos are not
      touched.
  - A repo whose fetch fails keeps its last copy.
- **Each note** gets front-matter for Bases: `type: github-doc`, `repo`, `path`, `source_url` and `synced`.
  - Existing front-matter is kept. Where an existing key clashes, the existing value wins and ours goes under a
    `github_` prefix, so the YAML never has duplicate keys.
  - Dates are ISO `YYYY-MM-DD`.
  - The block is added through a small `python3` helper with its own unit test.
- **`GitHub MOC.md`** links each repo's README by its full path (`70 GitHub/<repo>/README`), so the repos show in the graph. Repos without a README are listed without a link.
- **What is copied:** text documents and their images only. Archives, binaries and anything over 5 MB are skipped.

#### NixOS update report feed

- **Fetching:** the profile's wrapped `gog`, which unlocks the file keyring for non-interactive use, lists all drafts
  read-only and takes the newest whose subject starts with "NixOS updates ready" and whose date is today.
  - It runs with the configured account, after `gog-token-import.service`.
  - A failing `gog` call exits non-zero. It is told apart from "no draft today", which exits 0.
- **Converting:** `pandoc -f html -t gfm`.
- **Front-matter:** `type: report`, `source: nixos-update-check` and `report_date`.
- **Idempotent:** the same date overwrites the same note.
- **No draft today:** nothing is written. That is the normal case on days with no updates.

#### Morning report feed

- **Front-matter:** `type: report`, `source: morning-repo` and `report_date`.
- **Same day twice:** a second run that day replaces the note.

### 2. Paths now point at Nexus

- **meetingai:** `settings.exportFolder` → `/home/olafkfreund/Documents/Nexus/30 Meetings`
  (`hosts/common/nixos/omarchy-meetingai.nix:25`).
- **`OBSIDIAN_VAULT_PATH`:** `$HOME/Documents/Nexus` in `Users/common/base-home.nix:21`, `home/shell/bash.nix:144` and
  `home/shell/zsh.nix:184`.
- **MCP vault path:** `ai.mcp.obsidian.vaultPath` → `/home/olafkfreund/Documents/Nexus`
  (`hosts/common/nixos/dev-workstation.nix:64-68`). The REST implementation ignores it; it matters only if someone
  switches to the zero-dependency server.

### 3. One `obsidian-rest` for all three agents

- **The wrapper:** it moves out of `home/development/claude-code-mcp.nix:146-153` into a package,
  `obsidian-rest-mcp`, made with `writeShellScriptBin` with the same body.
  - It is installed with `home.packages` where `obsidianActive` holds.
  - It is defined in one shared file, so all three agents use the same build.
  - In the zero-dependency mode, the vault path goes through `lib.escapeShellArg`, and the wrapper refuses a null path.
- **The gate everywhere:** `obsidianActive` is `ai.mcp.enable && ai.mcp.obsidian.enable && features.desktop.obsidian`.
- **Claude Code** keeps the `obsidian-rest` entry and its gating from #3406. The command becomes the profile path
  `${config.home.profileDirectory}/bin/obsidian-rest-mcp`.
- **agy:** `home/development/antigravity-config.nix` puts `obsidian-rest` in the override set (`overrideMcpServers`),
  under the same gate and with the profile path. That set wins over an existing entry, so a stale hand-made
  `obsidian-rest` is replaced. `~/.gemini` syncs between hosts, so the entry must not name a store path.
- **Codex:** `home/development/codex-cli.nix` gains an activation entry, ordered after `codexAgentMcp` like the
  existing ones.
  - It reads the current `obsidian-rest` command with `codex mcp get --json`.
  - If the entry is missing, it adds it; if its command differs from `<profile>/bin/obsidian-rest-mcp`, it removes and
    re-adds it.
- **Verified per agent:** each agent's actual `obsidian-rest` command and arguments are checked, not only its name.
- **The key** stays at the agenix runtime path inside the wrapper. No config file holds it.

### 4. Skills

- **Obsidian's format skills:** `home/development/claude-code-skills/default.nix` adds `obsidian-markdown`,
  `obsidian-bases` and `json-canvas` to `everyAgent`.
  - They come from `obsidianmd/obsidian-skills` (MIT) at rev `9c9560a870fd490b0e1a847f2c8401a50e2d931d`, with
    `fetchFromGitHub` and paths `plugins/obsidian/skills/<name>`, following the `stageshow` entry.
  - `obsidian-cli`, `obsidian-headless`, `defuddle` and `knap` are left out: the official CLI does not start on NixOS,
    and the other three have no use here yet.
- **The `obsidian` skill** (`home/development/claude-code-skills/obsidian/SKILL.md`) is rewritten for Nexus:
  - the path and the folder layout;
  - generated folders (`60 Reports`, `70 GitHub`) are read-only, and agents never edit them;
  - every new note links up to its area's map of content (MOC);
  - moves and renames go through `notesmd-cli move`, so links stay intact;
  - credential-named notes are never opened, read or quoted (the filename patterns are listed);
  - `obsidian-rest` is used when the app is open, file tools otherwise.

  The repo is public, so the skill names folder levels only, not client names or note titles.

## Alternatives rejected

- **Local REST API for writing the feeds:** it needs the app running, and the feeds must run when Obsidian is closed.
- **Home Manager `programs.obsidian` for settings and plugins:** it links files from the Nix store, which Obsidian
  cannot write. The settings and plugins are managed by the app and tracked in the vault's own git.
- **A read-only bind mount for `70 GitHub`:** it needs a system mount for a user folder. File mode `0444` plus the
  skill rule is enough for one user on one host.
- **The filesystem MCP (`@bitbonsai/mcpvault`) for Codex and agy:** a second server, with delete tools. One shared
  server is simpler to secure.
- **Changing the cloud routine to deliver the report:** declined at intent approval in favour of `gog`.
- **All of `obsidianmd/obsidian-skills`:** the four skills left out are listed above with the reason.

## Risks

- **The vault must exist before the switch.**
  - If p620 switches before Nexus exists, meetingai's next export has no target folder. Whether it creates the folder
    is unverified, so the deploy waits for the vault.
  - The feeds exit cleanly without a vault.
- **GitHub API and disk use:** about 100 repos fetched daily at depth 1 with sparse checkout. The cache is in `~/.cache`
  and can be deleted.
- **A `gog` login or flag change:** the NixOS report feed logs and exits non-zero, and nothing in the vault breaks.
- **agy on razer:**
  - `~/.gemini` syncs, so razer's agy sees the `obsidian-rest` entry, but razer has no wrapper (the app is off there).
  - The server then fails to start on razer, as `graphify` does on hosts without it. That is accepted, matching the
    existing pattern.
- **Codex `config.toml`:** the new activation edits the same file as `codexAgentMcp`. It runs after it, as #3316
  requires.

## Verification

- **Eval and build:**
  - `just validate`, `just test-host p620` and `just test-host razer`.
  - `nix eval` of p510's drvPath.
  - On razer, the feeds and the `obsidian-rest` package are absent.
- **Fixtures (`extendModules`):**
  - with `features.desktop.obsidian = false`, no feed units are generated and no `obsidian-rest` entry for agy or
    Codex;
  - with `true`, all three units are generated, and each script passes `shellcheck` (through
    `writeShellApplication`).
- **After the switch on p620, with Nexus built:**
  - `systemctl --user start obsidian-github-docs` writes `70 GitHub/<repo>/README.md` files with mode `0444` and
    front-matter, and `GitHub MOC.md`.
  - `systemctl --user start obsidian-report-nixos-updates` writes today's note if a draft exists. Otherwise the journal
    says there is no draft.
  - `touch ~/.cache/oma-morning-repo/summary.txt` triggers the morning note.
  - `claude mcp list`, `codex mcp list` and agy's `mcp_config.json` all show `obsidian-rest`, and one read-only list
    call returns Nexus files.
  - `ls ~/.claude/skills ~/.agents/skills` shows the three new skills.
  - meetingai's settings name `Nexus/30 Meetings`.
