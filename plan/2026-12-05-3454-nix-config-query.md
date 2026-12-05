---
status: draft
issue: 3454
spec: spec/2026-12-05-3454-nix-config-query.md
tiers:
  1: "standard — new local logic (path mapping, HM retry, truncation) in one read-only script, with a stub-runner regression test; red check: the test fails before the script exists"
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

## Approved decisions (from the spec)

- **Our own command, `scripts/nix-query.py`.** Python standard library, run as `python3 -I scripts/nix-query.py` from the repository root. No nix-agent code is copied, no flake input is added, and nothing is packaged or deployed.
- **Read-only.** It runs only `nix eval`, `nix flake metadata` and `nix flake archive --dry-run`. It never builds, switches, rolls back or uses sudo.
- **`where ATTR [--host H]...`:**
  - evaluates `nixosConfigurations.<h>.options.<ATTR>`;
  - returns `declarations` (files) and `definitions` (`{file, value}` from `definitionsWithLocations`).
- **`value ATTR [ATTR...] [--host H]...`:** evaluates `nixosConfigurations.<h>.config.<ATTR>`, all attributes in one `nix eval` per host.
- **Hosts:** `--host` repeats. `all` means p620, razer and p510. The default is the current hostname. p510 is evaluated only.
- **Home Manager:**
  - When `ATTR` is not a system option, retry under `options.home-manager.users.valueMeta.attrs.<user>.configuration.options.<ATTR>`, or for `value` under `config.home-manager.users.<user>.<ATTR>`.
  - `--user` defaults to `olafkfreund`, and the output marks `hm: true`.
  - An `ATTR` that already starts with `home-manager.users.<user>.` is used as given.
- **Path shortening:**
  - a file in the flake's source (`nix flake metadata --json` `.path`) becomes repository-relative;
  - a file in an input becomes `<input>:<relative path>`, using the input paths `nix flake archive --json --dry-run` lists, nested inputs included as `<parent>/<child>`;
  - anything else stays a store path.
- **Output:** one compact JSON line per host (`{"host": ..., "attr": ..., ...}`). A value whose JSON is over 2048 bytes becomes `{"truncated": true, "type": ..., "length": ..., "head": <first 512 bytes>, "hint": "ask for a narrower attribute"}`.
- **Errors:** `{"host": ..., "attr": ..., "error": <Nix's first "error:" line>}` and exit 1. The trace is never printed.
- **Secrets:** values come only from evaluation. Agenix contents are never read at evaluation time (AGENTS.md rule 3), so only `/run/agenix` paths can appear.
- **Discovery:** one AGENTS.md line and one docs section. No skill, no MCP registration.
- **Ship gate:** six questions measured against today's method (step 3). Every answer must be at least as complete, with fewer commands and at least 50% less output in total. Otherwise the PR is closed and the result recorded on #3454.
- **Correction to the spec:** output bytes are counted with `wc -c` on each command's stdout and stderr. `scripts/measure-bash-output.py` measures Claude transcripts, not single commands.

## Steps

1. **Script and test.**
   - **New `scripts/nix-query.py`:**
     - `argparse` subcommands `where` and `value`, with the decisions above;
     - one `run(argv) -> (rc, stdout, stderr)` function wraps `subprocess.run`, so the test can stub it;
     - the Nix expressions are passed to `nix eval --json <flakeref> --apply '<expr>'`, with the attribute path split on `.` and quoted segment by segment (attribute names like `"1password"` must survive);
     - the flake source and input paths are read once per run.
   - **New `scripts/test_nix_query.py`.** `unittest`, importing the script with `importlib`, with `run` stubbed. Cases:
     - a repository path, an input path, a nested input path and an unknown store path are shortened correctly;
     - a system option returns `hm: false`;
     - a non-system option triggers the Home Manager retry and returns `hm: true`;
     - an attribute already prefixed with `home-manager.users.` is not retried;
     - a 3 KB value is truncated with the hint, and a 1 KB one is not;
     - an unknown attribute gives the error object and exit 1, with only the first `error:` line;
     - `--host all` produces three hosts in order p620, razer, p510;
     - `value` with three attributes makes one `nix eval` call per host;
     - no `run` call ever has `nixos-rebuild`, `switch`, `sudo` or `build` in its argv. This is asserted over every recorded call in every case.
   - **`Justfile` `test-guards`:** add `@python3 -I ./scripts/test_nix_query.py`.
   - **Checks:**
     - The test passes. Red: it fails before the script exists.
     - Live on p620:
       - `where services.openssh.enable` names `modules/services/openssh/openssh.nix`;
       - `where programs.git.enable` names `home/development/languages.nix` and `Users/olafkfreund/private.nix` with `hm: true`;
       - `value services.openssh.enable --host all` gives three `true` lines.
     - `just validate` passes.
   - **Traps:**
     - Pre-commit formats Python. Re-add and amend the unpushed commit; never amend a pushed one.
     - Run Python with `-I`.
     - A `nix eval` of the worktree needs the new files tracked (`git add -N`) for flake evaluation. The script itself only reads the flake.
2. **Docs.**
   - AGENTS.md "Commands": add one line after the `just test-host` line:
     `` - `python3 -I scripts/nix-query.py where|value ATTR [--host H|all]` — which files set an option, and what it resolves to (read-only, #3454). ``
   - `docs/guides/plain-nix-commands.md`: a section "Where an option is set, and its value". It has one example per subcommand, a Home Manager example, and the read-only note.
   - Check: `npx --no-install markdownlint-cli2 AGENTS.md docs/guides/plain-nix-commands.md` → 0 issues.
3. **Measurement gate.** The questions run against the merged-to-branch flake on p620. Each question's baseline is scripted as the commands an agent runs today:
   - **Q1, `where services.openssh.enable`:** baseline `grep -rn 'openssh' --include=*.nix .` and `nix eval .#nixosConfigurations.p620.config.services.openssh.enable`.
   - **Q2, `where programs.git.enable` (Home Manager):** baseline `grep -rn 'programs.git' --include=*.nix .` and `nix eval .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.programs.git.enable`.
   - **Q3, `where` for an option set by the nixarchy input:** chosen in this step as a p620 option whose `definitions` include a `nixarchy:` file, and recorded in Evidence. Baseline: a grep for its last attribute segment, plus its `nix eval`.
   - **Q4, `value networking.hostName services.ollama.enable boot.kernelPackages.kernel.version`:** baseline three `nix eval`s.
   - **Q5, `value programs.git.enable`:** baseline one `nix eval` with the Home Manager path.
   - **Q6, `value services.openssh.enable --host all`:** baseline three `nix eval`s, one per host.

   For each question, record the commands, `wc -c` of stdout and stderr, and whether the answer is complete (every defining file, and the resolved value). Record totals in Evidence with the pass or fail of the gate.
   - **Pass:** go on to the PR.
   - **Fail:** stop. Comment the table on #3454, close the PR unmerged, and tell the owner.

## Tests

- `python3 -I scripts/test_nix_query.py` and `just test-guards` pass.
- The live checks in step 1 and the measurement table in step 3.
- `just validate`. No Nix file changes, so no host build or deploy is needed. The command works from the checkout once merged.

## Rollback

Revert the merge. Nothing is installed, so nothing else needs undoing.

## Deviations

None yet.

## Evidence

## Review triage
