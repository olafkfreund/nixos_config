---
status: approved
issue: 3454
spec: spec/2026-12-05-3454-nix-config-query.md
tiers:
  1: "standard — new local logic (path mapping, HM fallback, command allow-list) in one read-only script, with a stub-runner regression test; red check: the test fails before the script exists"
  2: "light — one AGENTS.md line and one docs section, checked by markdownlint"
  3: "light — measurement only, no repo file changes except this plan's Evidence"
reviewers:
  - codex (plan)  # step 1 is standard, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-05-3454-nix-config-query.md
  - scripts/nix-query.py
  - scripts/test_nix_query.py
  - Justfile  # the test joins test-guards
  - AGENTS.md
  - docs/guides/plain-nix-commands.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: read-only flake queries for agents

The manager does all three steps in order, in one session. They are small and sequential, so nothing is handed off and `coders:` is empty.

## Approved decisions (from the revised spec)

- **Our own command, `scripts/nix-query.py`.** Python standard library, run as `python3 -I scripts/nix-query.py` from the repository root. No nix-agent code is copied, no flake input is added, and nothing is packaged or deployed.
- **Exactly three command shapes,** and no other process:
  - `nix eval --json --no-write-lock-file --option allow-import-from-derivation false <flake>#nixosConfigurations.<h>.options|config --apply <expr>`;
  - `nix flake metadata --json --no-write-lock-file <flake>`;
  - `nix flake archive --json --dry-run --no-write-lock-file <flake>`.

  Never a build, switch, rollback or sudo.
- **Attribute names are data:**
  - each `.`-separated segment must match `[A-Za-z0-9_+-]+`, or exit 2 before Nix runs;
  - the path enters the Nix expression as a JSON string decoded with `builtins.fromJSON`.
- **Hosts:**
  - `--host` repeats;
  - `all` means p620, razer, p510, in that order;
  - the default is the current hostname;
  - an unknown host gives the error object and exit 1.
- **`where`:**
  - `declarations` (files);
  - `definitions` (`{file, value}` from `definitionsWithLocations`), which are the effective definitions only, with `effective_only: true`.
- **`value`:** every attribute for a host in one `nix eval`, each with the same Home Manager rules.
- **Home Manager:**
  - **Fallback:** only when the path is absent from the system options (`lib.hasAttrByPath`), never on an evaluation failure. Look under `options.home-manager.users.valueMeta.attrs.<user>.configuration.options` for `where`, and `config.home-manager.users.<user>` for `value`.
  - **Collision:** the system option wins, with `hm: false`.
  - **Explicit prefix:** an explicit `home-manager.users.<user>.<rest>` is split into user and rest, and resolved the same way with `hm: true`.
  - **User:** `--user` defaults to `olafkfreund`. An unknown user gives the error object.
- **Path shortening:**
  - flake source (`nix flake metadata` `.path`) → repository-relative;
  - input → `<input>:<path>`, from `nix flake archive` input paths with nested inputs walked recursively;
  - when names share a store path, the top-level name wins, then the shortest `<parent>/<child>`;
  - anything else stays a store path.
- **Output:** one compact JSON line per host. A value whose JSON is over 2048 bytes becomes `{"truncated": true, "type": ..., "length": ..., "head": <first 512 bytes>, "hint": "ask for a narrower attribute"}`.
- **Errors:**
  - the object is `{"host": ..., "attr": ..., "error": ...}`, with exit 1;
  - the message is the first non-empty diagnostic: the text after the first `error:` that has text, or else the next non-empty line after a bare `error:`;
  - never the trace.
- **Secrets:** values come only from evaluation, and agenix contents are never read then (AGENTS.md rule 3).
- **Discovery:** one AGENTS.md line and one docs section. No skill, no MCP registration.
- **Ship gate:** the spec's frozen table:

  | # | Question | Expected |
  | --- | --- | --- |
  | Q1 | `where services.openssh.enable` | `modules/services/openssh/openssh.nix`, `true` |
  | Q2 | `where programs.kitty.enable` | `home/desktop/terminals/default.nix`, `true`, `hm: true` |
  | Q3 | `where services.greetd.enable` | `nixarchy:modules/nixos.nix`, `true` |
  | Q4 | `value networking.hostName services.ollama.enable boot.kernelPackages.kernel.version` | the values a direct `nix eval` gives |
  | Q5 | `value programs.btop.enable` | `true` |
  | Q6 | `value services.openssh.enable --host all` | `true` × 3 |

  Every answer must be complete, the total command count must be lower, and `2 × nix-query bytes ≤ baseline bytes`. Otherwise the PR is closed and the result recorded on #3454.
- **Measurement tool:** `wc -c` of each command's raw stdout and stderr. `scripts/measure-bash-output.py` reads Claude transcripts, not single commands.

## Steps

1. **Script and test.**
   - **New `scripts/nix-query.py`:**
     - `argparse` subcommands `where` and `value`, with the decisions above;
     - one `run(argv) -> (rc, stdout, stderr)` function wraps `subprocess.run` (no shell), so the test can stub it;
     - flake source and input paths are read once per run.
   - **New `scripts/test_nix_query.py`.** `unittest`, importing the script with `importlib`, with `run` stubbed. Cases:
     - **Shortening:** repository, input, nested input, a follows alias (top-level name wins) and an unknown store path.
     - **Namespaces:**
       - a system option gives `hm: false`;
       - an absent path falls back and gives `hm: true`, with files, value and flag asserted;
       - a collision (`programs.git.enable`) gives `hm: false`;
       - an explicit `home-manager.users.olafkfreund.programs.git.enable` gives `hm: true`, with files and value asserted, for both `where` and `value`;
       - a system option whose eval fails gives the error object, not a fallback;
       - an unknown user gives the error object.
     - **`value` mixing** a system and a Home Manager attribute makes one `nix eval` call per host.
     - **Truncation:** a 3 KB value is truncated with the hint; a 1 KB one is not.
     - **Errors:**
       - an unknown attribute or an unknown host gives the error object and exit 1;
       - a stderr whose first line is a bare `error:` reports the next non-empty line.
     - **Hosts:** `--host all` gives p620, razer, p510 in order.
     - **Attribute names:** `a.b;c`, `a.${x}` and `a."b"` are rejected with exit 2, and no `run` call is made.
     - **Allow-list:** every recorded `run` argv in every case matches one of the three allowed shapes exactly, including `--dry-run`, `--no-write-lock-file` and `allow-import-from-derivation false`. The attribute path appears only inside the JSON string.
   - **`Justfile` `test-guards`:** add `@python3 -I ./scripts/test_nix_query.py`.
   - **Checks:**
     - The test passes. Red: it fails before the script exists.
     - Live on p620:
       - the Q1, Q2 and Q3 expected answers;
       - the explicit Home Manager `programs.git.enable` collision case gives `home/development/languages.nix` and `Users/olafkfreund/private.nix`;
       - one real nested input file is shortened to its label (found by `where` on an option nixarchy's own inputs define, recorded in Evidence).
     - `just validate` passes.
   - **Traps:**
     - Pre-commit formats Python. Re-add and amend the unpushed commit; never amend a pushed one.
     - Run Python with `-I`.
     - New files must be tracked (`git add -N`) before a flake eval of the worktree sees them.
2. **Docs.**
   - AGENTS.md "Commands": add one line after the `just test-host` line:
     `` - `python3 -I scripts/nix-query.py where|value ATTR [--host H|all]` — which files set an option, and what it resolves to (read-only, #3454). ``
   - `docs/guides/plain-nix-commands.md`: a section "Where an option is set, and its value". It covers:
     - one example per subcommand;
     - the Home Manager fallback and the explicit prefix for collisions;
     - that only effective definitions are listed;
     - the read-only note.
   - Check: `npx --no-install markdownlint-cli2 AGENTS.md docs/guides/plain-nix-commands.md` → 0 issues.
3. **Measurement gate.** Same checkout, p620, with the evaluation cache warmed first by one untimed run of each side. Baseline commands, frozen here:
   - **Q1:** `grep -rn 'openssh.enable' --include='*.nix' .`; `nix eval .#nixosConfigurations.p620.config.services.openssh.enable`
   - **Q2:** `grep -rn 'kitty.enable' --include='*.nix' .`; `nix eval .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.programs.kitty.enable`
   - **Q3:** `grep -rn 'greetd.enable' --include='*.nix' .`; `nix eval .#nixosConfigurations.p620.config.services.greetd.enable`
   - **Q4:** three `nix eval .#nixosConfigurations.p620.config.<attr>`
   - **Q5:** `nix eval .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.programs.btop.enable`
   - **Q6:** `nix eval .#nixosConfigurations.<h>.config.services.openssh.enable` for p620, razer, p510

   Record a table in Evidence with each question's commands, bytes and completeness against the frozen expected answers, for each side, and the totals.
   - **Pass:** go on to the PR.
   - **Fail:** stop. Comment the table on #3454, close the PR unmerged, and tell the owner.

## Tests

- `python3 -I scripts/test_nix_query.py` and `just test-guards` pass.
- The live checks in step 1 and the measurement table in step 3.
- `just validate`. No Nix file changes, so no host build or deploy is needed. The command works from the checkout once merged.

## Rollback

Revert the merge. Nothing is installed, so nothing else needs undoing.

## Deviations

- **Step 3, ship gate:** the gate failed on output bytes only. nix-query used 1218 bytes against the baseline's 1011, so `2 × 1218 ≤ 1011` is false. Every nix-query answer was complete (6 of 6, against the baseline's 3 of 6), with 6 commands against 13. The plan said to close the PR. On 2026-12-05 the owner chose to merge anyway, overriding the byte criterion. The table is on #3454, and below:

  | Q | baseline cmds | baseline bytes | baseline complete | nix-query cmds | nix-query bytes | nix-query complete |
  | --- | --- | --- | --- | --- | --- | --- |
  | Q1 | 2 | 671 | no | 1 | 246 | yes |
  | Q2 | 2 | 295 | no | 1 | 226 | yes |
  | Q3 | 2 | 5 | no | 1 | 239 | yes |
  | Q4 | 3 | 20 | yes | 1 | 194 | yes |
  | Q5 | 1 | 5 | yes | 1 | 75 | yes |
  | Q6 | 3 | 15 | yes | 1 | 238 | yes |
  | total | 13 | 1011 | 3 of 6 | 6 | 1218 | 6 of 6 |

- **Step 1, error message (Codex diff review r1):** the message is the last `error: <text>` line, not the first non-empty line after a bare `error:`. On real Nix output, that next line is a trace step (`… while evaluating list element at index 0`), and the actual message (`boom`, `opening lock file …`) comes last. The test uses that real shape.
- **Step 1, values (Codex diff review r1):**
  - `value` no longer wraps attributes in `tryEval`. A failing value fails that host's evaluation and keeps Nix's diagnostic, and still never falls back to Home Manager.
  - Placeholders for what JSON can't hold are marked `«nq: …»`.
  - The depth limit is 16.
- **Step 1, size limit (Codex diff review r2, after merge):** the 2 KB limit and the 512-byte preview are counted in UTF-8 bytes of the emitted JSON, not in characters. A preview is cut at a valid UTF-8 boundary. Fixed in a follow-up PR.

## Evidence

- 1 red: `python3 -I scripts/test_nix_query.py before the script existed` → FileNotFoundError for scripts/nix-query.py, exit 1
- 1: d9c10ce91
- 1: `python3 -I scripts/test_nix_query.py` → Ran 16 tests, OK (including real nix eval of the generated expressions on fake trees)
- 1: `live where on p620 for services.openssh.enable, programs.kitty.enable, services.greetd.enable, the explicit HM programs.git.enable` → the frozen expected files and values; HM git gives home/development/languages.nix and Users/olafkfreund/private.nix
- 1: `live where services.flatpak.packages --host p620` → nixarchy/nix-flatpak:modules/nixos.nix (nested input label)
- 1: `live value checks, --host all, environment.systemPackages, nope.x` → expected values; three hosts; truncated with hint; error object, exit 1
- 1: `just test-guards and just validate` → OK, all checks passed
- 2: f476aeb37
- 2: `npx --no-install markdownlint-cli2 AGENTS.md docs/guides/plain-nix-commands.md` → 0 issues
- 1: `python3 -I scripts/test_nix_query.py after the Codex diff review fixes` → Ran 22 tests, OK
- 1: `live: value boot.nope.x networking.hostName; where --user nobody; where services.greetd.enable` → per-attr error with the envelope; unknown user error; nixarchy:modules/nixos.nix
- 3: `python3 -I gate3454.py (scratchpad), frozen questions and baselines` → complete 6/6 vs 3/6, cmds 6 vs 13, bytes 1218 vs 1011: GATE FAIL; owner override to merge (Deviations)

## Review triage

- codex-plan r1: 7 findings
- codex-plan r1 F1 [blocker] programs.git.enable is also a NixOS option, so the HM fallback example was wrong => fixed (spec/2026-12-05-3454-nix-config-query.md)
- codex-plan r1 F2 [blocker] explicit HM paths, mixed value requests, unknown user and eval-failure fallback unspecified => fixed (spec/2026-12-05-3454-nix-config-query.md)
- codex-plan r1 F3 [blocker] read-only test used forbidden words, not exact command shapes; IFD and lock writes open => fixed (spec/2026-12-05-3454-nix-config-query.md)
- codex-plan r1 F4 [blocker] ship gate not decidable per question; overridden definitions unspecified => fixed (spec/2026-12-05-3454-nix-config-query.md)
- codex-plan r1 F5 Q3 and baselines chosen during measurement => fixed (plan/2026-12-05-3454-nix-config-query.md)
- codex-plan r1 F6 error message could be a bare error: line; unknown host untested => fixed (plan/2026-12-05-3454-nix-config-query.md)
- codex-plan r1 F7 nested input and follows-alias labels had no rule or live check => fixed (plan/2026-12-05-3454-nix-config-query.md)
- codex-diff r1: 7 findings
- codex-diff r1 F1 depth cap replaced small nested values with an unmarked placeholder => fixed (scripts/nix-query.py)
- codex-diff r1 F2 error lines had different shapes for unknown host and failed value attributes => fixed (scripts/nix-query.py)
- codex-diff r1 F3 tryEval swallowed the Nix diagnostic of a failing value => fixed (scripts/nix-query.py)
- codex-diff r1 F4 an unknown --user passed when the system lookup succeeded => fixed (scripts/nix-query.py)
- codex-diff r1 F5 truncation measured spaced JSON, not the compact JSON emitted => fixed (scripts/nix-query.py)
- codex-diff r1 F6 nested follows aliases preferred depth over the shortest name => fixed (scripts/nix-query.py)
- codex-diff r1 F7 per-question measurement table missing from the plan => fixed (plan/2026-12-05-3454-nix-config-query.md)
- codex-diff r2: 1 findings
- codex-diff r2 F1 size limit counted characters, so multibyte text passed 2 KB and previews exceeded 512 bytes => fixed (scripts/nix-query.py)
