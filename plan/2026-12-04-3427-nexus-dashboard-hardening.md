---
status: approved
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
   - **`gh_runner` (line ~189):**
     - Capture stderr (`stderr=subprocess.PIPE`). It is bytes, so decode it with `.decode("utf-8", "replace")` before matching.
     - On a non-zero exit, raise `Fail("gh-rate-limited")` when it matches `re.compile(r"rate limit|HTTP 403|HTTP 429", re.I)`, else `Fail("gh-failed")`.
     - stderr is never logged, printed or stored.
   - **`Env`:** add `self.next_search = 0.0` and `self.clock = time.monotonic`, both injectable like `self.sleep`.
   - **Pacing per request, not per `gh` call** (refines the spec's "2.2 s between searches" to keep its stated goal of about 27 search requests a minute; review finding 3):
     - A call is a search when `args[0] == "search"` or any argument starts with `search/`.
     - Its request count is `ceil(limit / 100)` for `gh search … --limit N` (gh pages internally, 100 per request) and 1 for `gh api search/…`.
     - Before the call, `gh_json` sleeps `next_search - clock()` when that is positive.
     - After the call, it sets `next_search = clock() + 2.2 * requests`.
   - **Retry:** on `Fail("gh-rate-limited")` from a search, sleep 61 s, set `next_search = clock()`, and retry once. A second failure propagates. `env.queries` counts each attempt.
   - **Remove** the `env.sleep(2)` calls in `search()` (line ~264) and `commits()` (in `pages` and the week loop).
   - **Early stop for the probe only:**
     - `pages(query, probe=False)`. With `probe=True` it returns `(total, items)` after page 1 when `total > 1000`.
     - The weekly fetches keep full pagination: up to ten pages, so a busy week still yields its 1,000 records.
   - **Cap boundary:** a week counts as capped when `total >= 1000` (today `> 1000`, which misses exactly 1,000).
   - **Week cache in `commits().load`:**
     - **Past weeks** are those whose Sunday is earlier than `env.today`, so on Monday the week that ended yesterday is included.
     - **Read:** a past week reuses `~/.cache/obsidian-dashboard/commits-<monday>.json` when `env.now` minus the file mtime is under 7 days and the file parses as `{"days": [[iso_day, repo], …], "capped": bool}`, with `iso_day` a valid date and `repo` matching `NAME`.
     - **Write:** otherwise the week is fetched and the file written with `put(path, json.dumps(...), 0o600)`.
     - **The current week** is always fetched.
     - **The probe** runs only when at least one past week is a cache miss; otherwise the run goes straight to the per-week path.

   Check: `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest` passes, with new cases. Each simulated run uses a fresh `Env`, so the in-memory `memo` cannot hide a disk-cache miss, and fixture cache mtimes are set with `os.utime` relative to `env.now`.

   - (a) **Pacing:** with a fake clock and a recording `sleep`, two `gh search … --limit 1000` calls are spaced at least 22 s apart, and two `gh api search/commits` calls at least 2.2 s apart.
   - (b) **Classification:** `gh_runner` on a fake binary (a temp shell script) that prints `HTTP 403: API rate limit exceeded` to stderr and exits 1 raises `gh-rate-limited`. One that prints `boom` raises `gh-failed`. Neither text appears in `env.logs` or any note.
   - (c) **One retry:** a stub that fails once with `gh-rate-limited` succeeds after exactly one 61 s sleep. One that fails twice puts a `gh-rate-limited` warning in the note.
   - (d) **Busy week:** the probe stub returns a full first page of 100 items with `total_count: 5716`.
     - Exactly one probe call is made.
     - A busy week (`total_count: 1500`, 100 items per page) makes ten weekly calls and keeps 1,000 records.
     - A week with `total_count: 1000` is marked capped.
   - (e) **Cache hit:** a second run with the same `home` makes no `search/commits` call for past weeks, and no probe.
   - (f) **Expiry:** a cache file older than 7 days is refetched.
   - (g) **Monday:** with `now` on a Monday, the week ending the day before is cached.
   - (h) **Bad cache:** a cache file holding valid JSON with a bad date is a miss and is rewritten.

   Traps:

   - `put` writes 0444 by default, so pass 0o600. It replaces through rename either way.
   - Patch `env.clock` as well as `env.sleep`, or the selftest runs slowly.

2. **Capped counts** (`nexus-dashboard.py`):
   - **`search()`:**
     - Return `(found, capped)`, where `capped` is the set of repository names whose per-repo query returned exactly 1,000.
     - When the first (unsplit) query is under 1,000, `capped` is empty.
     - Update both callers in `github_work`, lines ~285 to 292.
   - **`github_work`:**
     - **Table:** a capped repo's count shows `≥1000`.
     - **Chart:** the label sanitizer at line ~156 turns `≥` into `_`, so the label becomes `<repo> (capped)` while the bar stays numeric at 1,000.
     - **Front-matter:** add `open_issues_capped: true` or `open_prs_capped: true` when any repo was capped.
     - **Summary sentence:** it says "at least N open issues" when capped.
   - **`github_activity`:**
     - **Merged pull requests and closed issues:** `closed()` returns `(days, len(found) == 1000)`.
     - **Commits:** capped only when a capped week overlaps the 30-day window. That means a capped Monday `m` with `m + 6 days >= days[0]`, not any capped week in the six-week list.
     - **A capped source:**
       - its heading gets " (capped at 1,000)";
       - its visible total line reads `Total: ≥N`;
       - front-matter adds `<key>_capped: true` (for example `merged_prs_30d_capped`);
       - the numeric `<key>` value stays a number.
   - **Unchanged:** the Time note's existing `≥1000 (capped)` handling, apart from the `>=` boundary from step 1.

   Check: selftest passes, with new cases:

   - (a) **New per-repo-cap fixture** (`Stub(repo_cap=True)`): the unsplit search returns 1,000 items and the `active` repo's query returns 1,000.
     - The table shows `≥1000`.
     - The chart label is `active (capped)`.
     - The front-matter has `open_issues_capped: true`.
   - (b) **Existing `big=True` fixture:** it still yields `open_issues: 1` and no `_capped` key.
   - (c) **Closed issues:** a stub returning 1,000 gives `closed_issues_30d_capped: true` and `Total: ≥1000`.
   - (d) **Commits window:**
     - A capped week entirely before the 30-day window leaves `commits_30d` without `_capped`.
     - A capped week inside it sets the flag.

   Traps: front-matter is written from the counters dict in `run()`. Read that writer before adding keys, and keep the values plain `true`.

3. **Session-log cache** (`nexus-dashboard.py`, `sessions()` at line ~596):
   - **Load** `~/.cache/obsidian-dashboard/sessions.json`. Start from `{}` on `OSError` or `ValueError`, or when the top level is not a dict.
   - **Validate each entry on read:**
     - Keys are exactly `mtime` (number), `size` (int) and `seconds` (a list of 3-item lists).
     - In each row, item 0 parses with `dt.date.fromisoformat`, item 1 is a `str` of at most 200 characters with no newline, and item 2 is a non-negative number.
     - An entry that fails is dropped, and its file is reparsed.
   - **For each file in the window:**
     - Same `st_mtime` and `st_size` as a valid entry: add its rows.
     - Otherwise: run `session_time` into a fresh per-file `Counter`, add it, and build a new entry.
   - **Write:** only the entries for files seen this run, rebuilt field by field (never copied wholesale), with `put(path, json.dumps(...), 0o600)`.
   - **Remove** the `shortcut:` comment.

   Check: selftest passes, with new cases:

   - (a) **Warm run:** with unchanged files, a second `sessions(env)` does not call `session_time` (patch it to count calls).
   - (b) **Changed file:** appending a line to one log reparses only that file.
   - (c) **Broken caches are rebuilt:**
     - a cache file holding `not json`;
     - a cache file with valid JSON but the row `["bad-date", "p", 1]`;
     - an entry with an extra key `"note": "SECRET-PROMPT"`.

     Each yields the right totals, and the rewritten file has neither the bad row nor the extra key.
   - (d) **Red check:**
     - After a cold run and again after a warm run, the cache file exists, parses, has mode 600 and holds the expected `[day, project, seconds]` rows.
     - Only then: its text does not contain `SECRET-PROMPT`, the sentinel the selftest logs already carry.

   Traps: `session_time` adds into the counter it is passed, so use a per-file `Counter` and then merge. Day keys are `date` objects: serialise them with `.isoformat()`.

4. **Codex: remove a stale `obsidian-rest`** (`home/development/codex-cli.nix`, after `codexObsidianMcp` at line ~102):
   - Add `codexObsidianMcpRemove = lib.mkIf (!obsidianActive) (lib.hm.dag.entryAfter [ "codexNixdMcp" "codexAgentMcp" ] ''…'')`.
   - It reads `cur` the same way as `codexObsidianMcp`, and runs `$DRY_RUN_CMD "${bin}/codex" mcp remove obsidian-rest` only when `cur` equals `${bin}/obsidian-rest-mcp`.
   - Guard it on `[ -x "${bin}/codex" ]`, with no `exit`.

   Check:

   - `nix eval` of razer's `home-manager.users.olafkfreund.home.activation.codexObsidianMcpRemove.data` contains `mcp remove obsidian-rest`.
   - p620 has no such attribute.
   - The entry's logic runs against two throwaway `CODEX_HOME` directories: (i) the wrapper-path entry is removed; (ii) another command stays.

   Traps: never `exit` in an activation entry, because the entries are concatenated (see the comment in the same file).

5. **agy: a per-host MCP config** (`home/syncthing-stignore.nix`, `home/development/antigravity-config.nix`):
   - **`syncthing-stignore.nix` `geminiIgnores`:** add `config/mcp_config.json` under "Per-machine state", before `!config/**`, because the first match wins.
   - **`antigravity-config.nix`:**
     - Add `obsidianWrapper = "${config.home.profileDirectory}/bin/obsidian-rest-mcp";`.
     - **Ordering (review finding 1):** `antigravityMcpSync` becomes `lib.hm.dag.entryAfter [ "writeBoundary" "syncthingIgnores" ]`, so on each host the new ignore file is written before the MCP file is touched.
     - **Removal:** when `!obsidianActive`, the merged or seeded JSON goes through `jq --arg w "$wrapper" 'if .mcpServers["obsidian-rest"].command == $w then del(.mcpServers["obsidian-rest"]) else . end'` before it is written, in both the seed and the merge branch.
   - **Rollout order:**
     1. Deploy p620.
     2. Confirm p620's running Syncthing has loaded the rule: through its REST API on 127.0.0.1, with the key read in the same command and never printed, `GET /rest/db/ignores?folder=gemini-config` lists `config/mcp_config.json`.
     3. Only then deploy razer.
     4. Wait for a Syncthing scan (`rescanIntervalS` is 60): check `/rest/db/status?folder=gemini-config` shows `idle` on both hosts and at least two minutes have passed, then compare the two files.

   Check:

   - **Red, before the fix** (it must fail on the current code and pass after it):
     - `nix eval` of razer's `home.activation.antigravityMcpSync.after` contains `syncthingIgnores`;
     - the generated gemini `.stignore` text has `config/mcp_config.json` on a line before `!config/**`.
   - **The jq filter on sample JSON:**
     - with the wrapper command, the entry is gone;
     - with another command, it stays;
     - with no `obsidian-rest`, the file is unchanged.
   - **After rollout step 4:**
     - p620's `~/.gemini/config/mcp_config.json` still has `obsidian-rest`;
     - razer's does not;
     - neither folder has a `*sync-conflict*` copy of the file.

   Traps:

   - `~/.gemini` is Syncthing-synced. Never delete or rewrite p620's file by hand.
   - The ignore line must match only that one path, so `config/skills` keeps syncing.

6. **Docs** (`docs/applications/obsidian-nexus.md`): add a "Caches" section and an "agy on razer" line.
   - **Caches:** list the two cache files and their exact contents:
     - commit weeks: day and repository name;
     - sessions: log path, mtime, size, and day, project name and seconds.

     Message text is never stored, deleting either file is safe, and the next run rebuilds it.
   - **agy on razer:** `mcp_config.json` has been per host since #3427.

   Check:

   - `npx --no-install markdownlint-cli2 docs/applications/obsidian-nexus.md` passes.
   - The described fields match the writers in steps 1 and 3, checked by eye against the code.

## Tests

- `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest` → `selftest ok`.
- `just validate`, `just test-host p620` and `just test-host razer`. p510 is evaluated only (its toplevel `drvPath`).
- **After the p620 deploy:**
  - Delete both cache kinds first, so the run starts cold.
  - Start `obsidian-dashboard` twice. The journal has no `gh-failed` or `gh-rate-limited`.
  - The second run's `Consumed … CPU time` is clearly lower than the cold run's.
  - GitHub Activity has charts for commits, merged pull requests and closed issues.
  - `grep -c SECRET ~/.cache/obsidian-dashboard/sessions.json` → 0, and `stat -c %a` on both cache kinds → 600.
- **Codex:** on razer, `codex mcp list` has no `obsidian-rest`. On p620 it is unchanged.
- **agy:** the step 5 rollout checks.

## Rollback

- **The code:** revert the merge and switch p620, then razer.
- **The caches:** delete `~/.cache/obsidian-dashboard/commits-*.json` and `sessions.json`.
- **agy:** razer's entry comes back by copying p620's `mcp_config.json` entry by hand. Once the ignore is reverted, Syncthing syncs the file again, and p620's copy wins only if it is newer, so re-save it on p620 after the revert.

## Deviations

- **Step 2:** the chart label sanitizer (`chart()`) also allows `(` and `)`, so the capped label reads `active (capped)` as the plan says instead of `active _capped_`. Mermaid takes them inside quoted labels.
- **Step 1, after the diff review:**
  - Pacing charges the pages a `gh search` actually fetched (`len(result) // 100 + 1`, capped at the limit's pages), not the requested limit. A failed search is charged one request.
  - The retry starts right after the 61 s cooldown.
  - A complete six-week probe is split by week, and every past week is cached. A week holding 1,000 commits is flagged capped.
  - `pages()` reports whether an answer is complete (no `incomplete_results`, all of `min(total, 1000)` received), and only complete weekly answers are cached.
  - The existing big-run selftest clears the commit caches first, because earlier runs in that home now cache past weeks.
- **Step 3, after the diff review:** `cached_rows` rejects a `seconds` value that is not a list of three-item lists.

## Evidence

- 1: 0188f12a6
- 1: `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest (selftest_search cases a-h)` → selftest ok
- 2: 2bf080c68
- 2: `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest (repo_cap, closed_cap, commit window)` → selftest ok
- 3: bcf588aea
- 3: `python3 -I home/desktop/obsidian/nexus-dashboard.py selftest (selftest_sessions)` → selftest ok
- 3 red: `selftest_sessions against sessions() before the cache` → FileNotFoundError: no sessions.json
- 4: 7a70bff71
- 4: `generated codexObsidianMcpRemove against throwaway CODEX_HOME` → wrapper entry removed, /usr/bin/true entry kept
- 5: f14b8ced8
- 5: `scratchpad red5.sh (antigravityMcpSync.after and the gemini .stignore order)` → PASS
- 5: `jq drop filter on sample configs` → wrapper entry dropped, other command kept, no entry unchanged, invalid JSON exit 5
- 5 red: `scratchpad red5.sh before the change` → FAIL: after=["writeBoundary"], no ignore line
- 6: fe25dd61c
- 6: `npx --no-install markdownlint-cli2 docs/applications/obsidian-nexus.md` → 0 issues

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] agy merge not ordered after the ignore file; no proof p620 loaded the rule => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-plan r1 F2 [blocker] early stop would also cut busy weekly fetches; stub hides it => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-plan r1 F3 pacing per gh call misses gh search internal paging => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-plan r1 F4 Activity commit cap window, visible lower bound, chart sanitizer, conflicting fixture => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-plan r1 F5 session cache row validation and wholesale copy => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-plan r1 F6 stderr is bytes; retry test bypassed the runner => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-plan r1 F7 Monday cutoff and fixture clocks => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-plan r1 F8 checks.sh is not in the repo; docs said numbers only => fixed (plan/2026-12-04-3427-nexus-dashboard-hardening.md)
- codex-diff r1: 6 findings
- codex-diff r1 F1 complete probe skipped every cache write => fixed (home/desktop/obsidian/nexus-dashboard.py)
- codex-diff r1 F2 a week of exactly 1,000 in the probe was not flagged => fixed (home/desktop/obsidian/nexus-dashboard.py)
- codex-diff r1 F3 incomplete or short weekly answers were cached => fixed (home/desktop/obsidian/nexus-dashboard.py)
- codex-diff r1 F4 non-list session rows accepted as an empty hit => fixed (home/desktop/obsidian/nexus-dashboard.py)
- codex-diff r1 F5 pacing charged the requested limit, not pages fetched => fixed (home/desktop/obsidian/nexus-dashboard.py)
- codex-diff r1 F6 an extra pacing wait after the rate-limit cooldown => fixed (home/desktop/obsidian/nexus-dashboard.py)
