---
status: draft
issue: 3427
spec: spec/2026-12-04-3427-nexus-dashboard-hardening.md
tiers:
  1: "standard — new pacing, retry and a week cache in one script, checked by new selftest cases on a fake clock"
  2: "standard — capped flags through existing tables, charts and front-matter, checked by selftest cases"
  3: "heavy — caches numbers derived from private session logs; red check: a SECRET-PROMPT sentinel never reaches the cache file"
  4: "light — one activation entry in one file (about 15 lines), checked against a throwaway CODEX_HOME"
  5: "heavy — changes what syncs between hosts; a wrong order deletes p620's working entry. Red check: razer's removal cannot reach p620"
  6: "light — one docs page, checked by markdownlint"
reviewers:
  - codex (plan)  # steps 1, 2, 3 and 5 are not light, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-04-3427-nexus-dashboard-hardening.md
  - home/desktop/obsidian/nexus-dashboard.py
  - home/development/codex-cli.nix
  - home/development/antigravity-config.nix
  - home/syncthing-stignore.nix
  - docs/applications/obsidian-nexus.md  # the cache files and the per-host agy config
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: Nexus dashboard — reliable GitHub numbers, cheaper runs, clean agent registrations

All five steps are done by the manager, in this order, in one session. Steps 1 to 3 change the same file, and each
is small. No step is handed off, so `coders:` is empty.

## Approved decisions (from the spec)

- **Search pacing:** every GitHub search is spaced at least 2.2 s apart (about 27 a minute). A rate-limited call waits 61 s and retries once, then fails as `gh-rate-limited`.
- **Commit search:** it returns after page 1 when `total_count > 1000`, and past weeks are cached for 7 days in `~/.cache/obsidian-dashboard/commits-<monday>.json` (0600, `[day, repo]` pairs and a capped flag).
- **Capped counts:** exactly 1,000 results means capped. Capped values show `≥1000`, and front-matter adds `<name>_capped: true` only when capped. The numbers stay numeric.
- **Session cache:** `~/.cache/obsidian-dashboard/sessions.json` (0600) maps path to `{mtime, size, seconds: [[day, project, s]]}`. It never holds message text, and a broken cache is rebuilt.
- **Codex:** remove `obsidian-rest` where Obsidian is off, only when its command is this repo's wrapper path.
- **agy:**
  - `config/mcp_config.json` stops syncing, so each host keeps its own.
  - Where Obsidian is off, the merge drops an `obsidian-rest` entry whose command is the profile wrapper path.
  - The agy merge is chosen over a stub wrapper on razer.
- **Unchanged:** the unit hardening from #3428 and #3429. `~/.cache` is already writable for the units.

## Steps

1. **GitHub search pacing, retry, early stop and week cache** (`home/desktop/obsidian/nexus-dashboard.py`):
   - **`gh_runner` (about line 189):**
     - Capture stderr (`stderr=subprocess.PIPE`). On a non-zero exit, raise `Fail("gh-rate-limited")` if it matches `re.compile(r"rate limit|HTTP 403|HTTP 429", re.I)`, else `Fail("gh-failed")`.
     - stderr is never logged, printed or stored.
   - **`Env`:** add `self.last_search = None` and `self.clock = time.monotonic` (injectable, like `self.sleep`).
   - **`gh_json` (about line 210):**
     - It treats a call as a search when `args[0] == "search"` or any argument starts with `search/`.
     - Before a search it sleeps `2.2 - (clock() - last_search)` when that is positive, then sets `last_search`.
     - On `Fail("gh-rate-limited")` it sleeps 61 s, resets `last_search` and retries once. A second failure propagates.
     - `env.queries` counts each attempt.
   - **Remove** the `env.sleep(2)` calls in `search()` (line ~264) and in `commits()` (`pages`, and the week loop).
   - **`commits().pages`:** after the first page, return `(total, items)` straight away when `total > 1000`, so the caller splits.
   - **Week cache in `commits().load`:**
     - **Which weeks:** a week whose Sunday is earlier than `env.today - 1 day`.
     - **Read:** reuse `~/.cache/obsidian-dashboard/commits-<monday>.json` when it is younger than 7 days (`env.now` against the file's mtime). It holds `{"days": [[iso_day, repo], …], "capped": bool}`.
     - **Write:** otherwise fetch the week and write that file with `put(path, json.dumps(...), 0o600)`.
     - The current week is always fetched.
     - The unsplit query still runs first, but a cache hit for every past week skips it: the split path runs directly when all past weeks are cached.
     - A cache file that does not parse is treated as a miss.

   Check: `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest` passes, with new cases:

   - (a) Two searches on the fake clock are spaced at least 2.2 s apart (record the `sleep` arguments).
   - (b) A stub that fails once with `rate limit` succeeds after a 61 s sleep.
   - (c) A stub that fails twice yields `gh-rate-limited` in the note's warning.
   - (d) With `big=True`, the unsplit query makes exactly one `search/commits` call.
   - (e) A second run with the same `home` makes no `search/commits` call for past weeks.
   - (f) A cache file older than 7 days is refetched.

   Traps:

   - The selftest patches `env.sleep`; patch `env.clock` too, or the run is slow.
   - `put` writes 0444 by default; pass 0o600 so the next run can replace the file (it replaces through rename).

2. **Capped counts** (`nexus-dashboard.py`):
   - **`search()`:**
     - Return `(found, capped)`, where `capped` is the set of repository names whose per-repo query returned exactly 1,000.
     - When the first (unsplit) query is under 1,000, `capped` is empty.
     - Update both callers in `github_work`.
   - **`github_work`:**
     - In the per-repo issue chart and table, label a capped repo's count `≥1000`. The `table()` cell can be a string.
     - Front-matter: add `open_issues_capped: true` or `open_prs_capped: true` when any repo was capped.
     - The sentence "N open issues…" says "at least N" when capped.
   - **`github_activity`:**
     - `closed()` returns `(days, len(found) == 1000)`.
     - Commits use `bool(commits(env)[1])`.
     - For a capped source: the section heading gets " (capped at 1,000)", and the front-matter adds `<key>_capped: true` (for example `merged_prs_30d_capped`).
   - **Unchanged:** the Time note's existing `≥1000 (capped)` handling.

   Check: selftest passes, with new cases:

   - With `big=True`, GitHub Work front-matter has `open_issues_capped: true`, and the per-repo table shows `≥1000` for a repo whose stub returns 1,000.
   - A closed-issues stub returning 1,000 items gives `closed_issues_30d_capped: true`.
   - The existing big-run assertions still hold.

   Traps: front-matter keys are written by the note writer. Read how `run()` turns the counters dict into front-matter before adding keys, and keep the values plain `true`.

3. **Session-log cache** (`nexus-dashboard.py`, `sessions()` at line ~596):
   - **Load:** `~/.cache/obsidian-dashboard/sessions.json`.
     - On `OSError`, `ValueError`, or the wrong shape (not a dict, or an entry missing `mtime`, `size` or `seconds`), start from `{}`.
   - **For each file in the window:**
     - Same `st_mtime` and `st_size` as the cache: add its cached `seconds` rows.
     - Otherwise: run `session_time` into a fresh `Counter` for that file, store its rows, and add them.
   - **Write back** only the entries for files seen this run, with `put(path, json.dumps(...), 0o600)`.
   - **Remove** the `shortcut:` comment.
   - **Cache rows** are `[iso_day, project, seconds]`. `project` comes from `project_of` (a directory base name), and no other text is stored.

   Check: selftest passes, with new cases:

   - (a) A second `sessions(env)` with unchanged files does not call `session_time` (patch it to count calls).
   - (b) Appending a line to one log reparses only that file.
   - (c) A cache file containing `not json` is rebuilt.
   - (d) Red: the cache file never contains `SECRET-PROMPT` (the selftest logs already carry that sentinel).

   Traps:

   - `session_time` adds into the counter it is passed: use a per-file `Counter`, then merge.
   - Day keys are `date` objects; serialise them with `.isoformat()` and parse back with `dt.date.fromisoformat`.

4. **Codex: remove a stale `obsidian-rest`** (`home/development/codex-cli.nix`, after `codexObsidianMcp` at line ~102):
   - Add `codexObsidianMcpRemove = lib.mkIf (!obsidianActive) (lib.hm.dag.entryAfter [ "codexNixdMcp" "codexAgentMcp" ] ''…'')`.
   - **What it does:**
     - Read `cur` exactly as `codexObsidianMcp` does.
     - When `cur` equals `${bin}/obsidian-rest-mcp`, run `$DRY_RUN_CMD "${bin}/codex" mcp remove obsidian-rest`.
     - Otherwise do nothing.
   - **Shape:** guard on `[ -x "${bin}/codex" ]`, and no `exit`.

   Check:

   - `nix eval` of razer's `home-manager.users.olafkfreund.home.activation.codexObsidianMcpRemove.data` contains `mcp remove obsidian-rest`, and p620 has no such attribute.
   - Run the generated snippet's logic against a throwaway `CODEX_HOME` holding (i) an entry with the wrapper path, which is removed, and (ii) an entry with another command, which stays.

   Traps: never `exit` in an activation entry, because the entries are concatenated (comment in the same file).

5. **agy: a per-host MCP config** (`home/syncthing-stignore.nix`, `home/development/antigravity-config.nix`):
   - **`syncthing-stignore.nix` `geminiIgnores`:** add `config/mcp_config.json` under "Per-machine state". It must come before `!config/**`, since the first match wins.
   - **`antigravity-config.nix`:**
     - Add `obsidianWrapper = "${config.home.profileDirectory}/bin/obsidian-rest-mcp";`.
     - In `antigravityMcpSync`, when `!obsidianActive`, pipe the merged JSON through `jq --arg w "$wrapper" 'if .mcpServers["obsidian-rest"].command == $w then del(.mcpServers["obsidian-rest"]) else . end'` before writing.
     - Apply it to both the seed branch and the merge branch.
   - **Ordering:**
     - `syncthingIgnores` runs between `linkGeneration` and `writeBoundary`. `antigravityMcpSync` runs after `writeBoundary`, so on each host the ignore is in place before the entry is touched. Keep that.
     - Deploy p620 before razer, so p620 refuses razer's change even if razer's Syncthing sends one before rescanning its ignores.

   Check:

   - `nix eval` of the gemini `.stignore` text shows `config/mcp_config.json` before `!config/**`.
   - Run the jq filter on a sample JSON:
     - with the wrapper command, the entry is gone;
     - with another command, it stays;
     - a file with no `obsidian-rest` is unchanged.

   Red: after the deploys, p620's `~/.gemini/config/mcp_config.json` still has `obsidian-rest`, and razer's does not.

   Traps:
   - `~/.gemini` is Syncthing-synced (memory `project_claude_gemini_syncthing_managed`). Never delete or rewrite p620's file by hand.
   - The ignore line must not stop `config/skills` from syncing, so match only that one path.

6. **Docs** (`docs/applications/obsidian-nexus.md`): add a "Caches" section and an "agy on razer" line.
   - **Caches:** the two cache files, what they hold (numbers only) and that deleting them is safe.
   - **agy on razer:** `mcp_config.json` is per host since #3427.

   Check: `npx --no-install markdownlint-cli2 docs/applications/obsidian-nexus.md`.

## Tests

- `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest` → `selftest ok`.
- `just validate`, then `just test-host p620` and `just test-host razer` (through `scratchpad/checks.sh`), and the p510 drvPath eval only.
- **After the deploy on p620:**
  - Start `obsidian-dashboard` twice. The journal shows no `gh-failed` or `gh-rate-limited`, and the second run's CPU time is lower than the first.
  - GitHub Activity has commits, merged pull requests and closed issues charts.
  - `grep -c SECRET ~/.cache/obsidian-dashboard/sessions.json` → 0.
  - `stat -c %a` on both cache files → 600.
- **Codex:** on razer, `codex mcp list` has no `obsidian-rest` (if Codex had it). On p620 it is unchanged.
- **agy:** the step 5 red check on both hosts.

## Rollback

- **The code:** revert the merge and switch p620, then razer.
- **The caches:** delete `~/.cache/obsidian-dashboard/commits-*.json` and `sessions.json`.
- **agy:** razer's entry comes back by copying p620's `mcp_config.json` entry by hand. Once the ignore is reverted, Syncthing syncs the file again, and p620's copy wins only if it is newer, so re-save it on p620 after the revert.

## Deviations

None yet.

## Evidence

## Review triage
