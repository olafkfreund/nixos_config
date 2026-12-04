---
status: approved
issue: 3427
intent: intent/2026-12-04-3427-nexus-dashboard-hardening.md
---

<!-- markdownlint-disable MD013 -->

# Spec: Nexus dashboard — reliable GitHub numbers, cheaper runs, clean agent registrations

## Design

### 1. GitHub search: pace, stop early, retry on the rate limit (`home/desktop/obsidian/nexus-dashboard.py`)

- **One pacer for every search call.**
  - `gh_json` learns which calls are searches: `gh search …` and `gh api … search/…`.
  - Before each search it waits until at least 2.2 s have passed since the previous one, so a run makes at most about 27 a minute.
  - The scattered `env.sleep(2)` calls in `search()` and `commits()` go.
  - `env.sleep` stays injectable, so the selftest runs instantly.
- **Retry once on a rate limit.**
  - `gh_runner` keeps stderr, which it now discards, but only to classify it. It is never logged or written.
  - When stderr mentions a rate limit (`rate limit`, `HTTP 403`, `HTTP 429`), the call raises `Fail("gh-rate-limited")`.
  - `gh_json` waits 61 s on that and retries once. A second failure raises `gh-rate-limited`, so the note shows a clearer reason than `gh-failed`.
- **Stop after page 1.** In `commits().pages()`, when page 1 reports `total_count > 1000`, return straight away and let the caller split by week. Today it fetches up to nine more pages first.
- **Cache past commit weeks.**
  - Each week that ended at least one day ago is stored in `~/.cache/obsidian-dashboard/commits-<monday>.json` (mode 0600).
  - Only `[day, repo]` pairs and the capped flag are stored, and the file is reused for 7 days.
  - The current week is always fetched. A normal hourly run then makes about 4 to 12 search calls instead of about 65.

### 2. Capped counts (`nexus-dashboard.py`)

GitHub search returns at most 1,000 results, so any result list of exactly 1,000 is treated as capped.

| Where | Today | After |
| --- | --- | --- |
| `search()` per-repo fallback | a repo with 1,000 results counts as 1,000 | the repo is marked capped: its table and chart label show `≥1000` |
| GitHub Work front-matter | `open_issues: 480` | unchanged number, plus `open_issues_capped: true` or `open_prs_capped: true` only when capped |
| GitHub Activity (merged pull requests, closed issues, commits) | the totals are exact-looking | a capped source adds `≥` to its total and a `<source>_capped: true` key; the chart title notes "capped at 1,000" |

The Time note already handles capped commit weeks and keeps doing so.

### 3. Session-log cache (`nexus-dashboard.py`, `sessions()`)

- **The cache file:** `~/.cache/obsidian-dashboard/sessions.json` (0600). It maps each log path to `{mtime, size, seconds: [[day, project, s], …]}`.
- **Reading it:**
  - A file whose mtime and size are unchanged reuses its totals; only changed or new files are parsed.
  - Entries for deleted files, or files older than the window, are dropped on write.
- **Privacy:** the cache holds only what `session_time` already derives (day, project name, seconds), never message text.
- **A broken cache** (bad JSON or the wrong shape) is ignored and rebuilt, never fatal.
- The `shortcut:` comment in `sessions()` goes.

### 4. Codex: remove `obsidian-rest` where Obsidian is off (`home/development/codex-cli.nix`)

- A `codexObsidianMcpRemove` activation entry runs when `!obsidianActive`, ordered after `codexAgentMcp` like the existing one.
- It removes the entry only if its command is this repo's wrapper path (`${bin}/obsidian-rest-mcp`). An entry the owner added by hand stays.

### 5. agy: one MCP config per host (`home/syncthing-stignore.nix`, `home/development/antigravity-config.nix`)

- `~/.gemini/config/mcp_config.json` syncs today, because `config/**` is allowlisted. So razer and p620 share a single list.
- **The change:**
  - Ignore `config/mcp_config.json` in the gemini `.stignore`, so each host keeps its own file.
  - Each host's activation already seeds the managed servers (shared, secure GitHub, and `obsidian-rest` where active).
  - Where `!obsidianActive`, the agy merge drops an `obsidian-rest` entry whose command is the profile wrapper path.
- **Result:** p620 keeps `obsidian-rest`, razer loses it, and neither change travels to the other host.

## Alternatives rejected

- **A bigger sleep between searches with no retry:** still fails when another tool on the account uses search in the same minute.
- **Count-only commit queries per day (`per_page=1`, 42 calls):** would lose the per-repo split that the Time note uses, and still costs 42 calls an hour.
- **A stub `obsidian-rest-mcp` on razer that explains Obsidian runs on p620:** agy would still show a server that never starts. The owner chose to drop it on razer.
- **Removing the entry on razer while the file still syncs:** the removal would reach p620 and delete its working entry. That is the constraint in the intent.
- **Syncing manual agy MCP entries some other way:** not needed. The managed entries are rebuilt on every host, and hand-added entries are rare. If one is wanted on both hosts, it is added on each.

## Risks

- **A dashboard run takes longer** when the cache is cold: about 65 paced calls, roughly 2.5 min, at `Nice=19` and idle I/O. Later runs are short. The unit has no `TimeoutStartSec` tighter than that.
- **A stale commit-week cache** misses commits pushed late into a past week, for up to 7 days. These are counts on a dashboard, not records.
- **An unsynced agy MCP config** means an entry added by hand on one host no longer appears on the other.
- **Stderr classification** depends on gh's wording. If it changes, a rate limit shows as `gh-failed` again, with no data loss.
- **Hosts:** the dashboard runs on p620 only. The Codex and agy changes reach p620 and razer. p510 is evaluated only, never built or deployed without the owner's OK.

## Verification

- **Selftest:** `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest` gains cases for:
  - the pacer (searches spaced at least 2.2 s on the fake clock);
  - a rate-limit retry that succeeds, and one that fails with `gh-rate-limited`;
  - page 1 returning when `total_count > 1000`;
  - the commit-week cache (hit, miss, expiry);
  - capped flags in front-matter and `≥` labels;
  - the session cache: a hit skips parsing, a changed size reparses, and a bad cache rebuilds.
- **Builds:** `just validate`, `just test-host p620`, `just test-host razer`; p510 evaluated only.
- **p620 runtime:**
  - Two `obsidian-dashboard` runs in a row: GitHub Activity shows commits, merged pull requests and closed issues with no `gh-failed`.
  - The second run's `CPU` figure in the journal is well below the cold run's.
  - `~/.cache/obsidian-dashboard/sessions.json` holds no message text: a `grep` for known prompt words finds nothing.
- **Codex:** a throwaway `CODEX_HOME` with an `obsidian-rest` entry pointing at the wrapper path, run through the activation with `obsidianActive` false, loses the entry. An entry with a different command stays.
- **agy:**
  - After the deploy, razer's `mcp_config.json` has no `obsidian-rest` and p620's still has it.
  - `~/.gemini/.stignore` on both hosts lists `config/mcp_config.json`.
