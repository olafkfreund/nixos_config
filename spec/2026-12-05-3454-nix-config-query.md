---
status: approved
issue: 3454
intent: intent/2026-12-05-3454-nix-config-query.md
---

# Spec: read-only flake queries for agents, taken from nix-agent

## Design

The intent's open questions, decided:

1. **How:** option C. We write our own small command and take only nix-agent's idea. No upstream code is copied and no
   input is added, so no activation code exists on any host.
2. **Build-log trimming:** out of scope (see Alternatives rejected).
3. **Rollout:** all three agents at once. A shell command needs no per-agent registration. It ships only if the
   measurement gate below shows it makes agents better.

### The command: `scripts/nix-query.py`

A Python standard-library script, run from the repository root as `python3 -I scripts/nix-query.py`, like the other
`scripts/*.py`. It has two read-only subcommands. It never builds, switches or uses sudo.

```text
nix-query where ATTR [--host H]...             which files declare ATTR, and which effective definitions set it
nix-query value ATTR [ATTR...] [--host H]...   what each ATTR finally resolves to
```

- **Exactly three command shapes,** with no other process started (revised after the plan review):
  - `nix eval --json --no-write-lock-file --option allow-import-from-derivation false <installable> --apply <expr>`,
    where the installable is `<flake>#nixosConfigurations.<h>.options` or `.config`;
  - `nix flake metadata --json --no-write-lock-file <flake>`;
  - `nix flake archive --json --dry-run --no-write-lock-file <flake>`.

  The lock file is never written, nothing is fetched into a build, and no derivation is built during evaluation.
- **Attribute names are data:** each `.`-separated segment must match `[A-Za-z0-9_+-]+`, or the command exits 2 without
  running Nix. The path is passed into the Nix expression as a JSON list, so nothing from the command line becomes Nix
  code.
- **Hosts:** `--host` takes p620, razer or p510 and can repeat. `--host all` means all three, in that order. The default
  is the current hostname. p510 is evaluated only, which the repository allows. An unknown host gives the error object
  and exit 1.
- **`where`:** evaluates `nixosConfigurations.<h>.options.<ATTR>` and returns:
  - `declarations`: the files that declare it;
  - `definitions`: `{file, value}` for each **effective** definition, from the module system's `definitionsWithLocations`.

  Definitions overridden by priority (`mkForce`, `mkDefault`, `mkOverride`) are not listed. That is what the module
  system keeps, and the output says `effective_only: true`. This was checked on p620: `services.openssh.enable` gives
  `modules/services/openssh/openssh.nix`, and `services.greetd.enable` gives nixarchy's `modules/nixos.nix`, which grep
  of the checkout cannot find.
- **Home Manager:**
  - **Fallback:** only when `ATTR` is absent from the system options does the command look under
    `home-manager.users.<user>`. It uses `options.home-manager.users.valueMeta.attrs.<user>.configuration.options` for
    `where`, and `config.home-manager.users.<user>` for `value`. Absence is a missing attribute path, never an
    evaluation failure: an existing system option that fails to evaluate gives the error object, not a fallback.
  - **Collisions:** some names exist in both, for example `programs.git` in NixOS and in Home Manager. The system option
    wins, and the output says `hm: false`. For the Home Manager one, ask for `home-manager.users.<user>.programs.git.enable`
    explicitly. The command strips the prefix, takes the user from it and gives `hm: true`, for both `where` and `value`.
  - `--user` defaults to `olafkfreund`, and an unknown user gives the error object.
  - This was checked on p620. `programs.kitty.enable` and `programs.btop.enable` are Home Manager only, defined in
    `home/desktop/terminals/default.nix` and `home/desktop/neofetch/default.nix`. Home Manager `programs.git.enable` is
    defined in `home/development/languages.nix` and `Users/olafkfreund/private.nix`.
- **Paths are shortened:**
  - files in this flake's source (`nix flake metadata` `.path`) become repository-relative (`modules/...`);
  - files in an input become `<input>:<path>`, using the input paths that `nix flake archive --json --dry-run` lists,
    nested inputs included;
  - when several input names share a store path (a `follows` alias), the top-level name wins, then the shortest
    `<parent>/<child>` name;
  - anything else stays a store path.
- **`value`:** evaluates every attribute for a host in one `nix eval`. Each attribute applies the same fallback and
  collision rules on its own, so a request can mix system and Home Manager attributes.
- **Output:** one compact JSON object per host. A value whose JSON is over 2 KB is replaced by its type, its length and
  the first 512 bytes, with `truncated: true` and a hint to ask for a narrower attribute.
- **Errors:** `{"host": ..., "attr": ..., "error": ...}` and exit 1. The message is the first non-empty diagnostic
  line: the text after the first `error:` that has text, or the line after a bare `error:`. Never the trace.
- **Secrets:** values come only from Nix evaluation. Agenix secrets are never read at evaluation time (AGENTS.md rule
  3), so decrypted contents cannot appear. Secret options show only their `/run/agenix` paths.

### How agents find it

- **`AGENTS.md`:** one line under "Commands". Claude Code, Codex and agy all read it in this repository.
- **`docs/guides/plain-nix-commands.md`:** a short section with both subcommands and an example of each. That page
  already covers one-off diagnostics.

There is no skill and no MCP registration: the command only makes sense in this repository, and AGENTS.md is where
agents look.

### Measurement gate: "makes us better"

Six questions, frozen here with their expected answers, run on p620 against the same checkout and a warm evaluation
cache for both sides (revised after the plan review):

| # | Question | Expected answer |
| --- | --- | --- |
| Q1 | `where services.openssh.enable` | `modules/services/openssh/openssh.nix`, `true` |
| Q2 | `where programs.kitty.enable` (Home Manager only) | `home/desktop/terminals/default.nix`, `true`, `hm: true` |
| Q3 | `where services.greetd.enable` (from the nixarchy input) | `nixarchy:modules/nixos.nix`, `true` |
| Q4 | `value networking.hostName services.ollama.enable boot.kernelPackages.kernel.version` | the three values from direct `nix eval` |
| Q5 | `value programs.btop.enable` (Home Manager only) | `true` |
| Q6 | `value services.openssh.enable --host all` | `true` on p620, razer and p510 |

- **Baseline, frozen in the plan before either side runs:** for a `where` question, `grep -rn '<last two path
  segments>' --include='*.nix' .` plus one plain `nix eval` of its value. For a `value` question, one plain `nix eval`
  per attribute per host, with the full Home Manager path where one is needed.
- **Complete:**
  - a `where` answer names exactly the expected effective definition files and the value;
  - a `value` answer gives the expected value.

  Each side is scored against the table, not against the other.
- **Measured:** raw stdout plus stderr bytes (`wc -c`) of each command, and the number of commands. Both are summed over
  all six questions.

It ships only if:

- every `nix-query` answer is complete;
- its total command count is lower than the baseline's;
- `2 × nix-query bytes ≤ baseline bytes`.

If not, the PR is closed and the result recorded on #3454.

## Alternatives rejected

- **A, upstream nix-agent as a flake input with `switch` and `generations` denied per agent:**
  - the activation code stays installed, and NOPASSWD sudo makes it work;
  - one missing deny in one agent's config exposes a host switch that skips the bus guard, the Justfile branch check,
    `deploy-via-p620` and the p510 ask-first rule;
  - it adds a flake input with its own nixpkgs.
- **B, copy nix-agent's read-only modules into our own MCP server:** about 100 KB of Python (`eval.py`, `locate.py`,
  `target.py`, `runner.py` and more) to maintain for two queries the module system already answers. It also needs an MCP
  registration in each of three agents.
- **`nixos-option --flake`:** it already ships, but it prints value, default, type and description, with no defining
  files. It also clones the checkout on every call: 12 s and about 20 KB of git progress output for one option.
- **Build-log trimming:** a failed `nix build` already prints only the last `log-lines` of the failing derivation, and
  `nix log <drv>` gives the rest. The cost upstream measured comes mostly from full `nixos-rebuild` output, which our
  Justfile recipes already filter. It can come back as its own issue if a measurement shows a need.
- **A skill:** adds a file in two skill trees for something one AGENTS.md line covers.

## Risks

- **`valueMeta` is a recent `lib.types` interface.** If nixpkgs or Home Manager changes it, Home Manager lookups fail.
  The live smoke check in the plan catches that, and the command then reports a clear error instead of wrong data.
  System-option lookups use the long-standing `definitionsWithLocations`.
- **Evaluation time** is about 4 s per host, and `--host all` is about 12 s. That's no worse than today's per-attribute
  `nix eval`.
- **Large values:** `where` on an option like `environment.systemPackages` can still be big. The 2 KB truncation bounds
  each value.
- **No host is changed:** the command only evaluates.

## Verification

- **Unit test, `scripts/test_nix_query.py`:** a stub `nix` runner covers:
  - path shortening (repository, input, nested input, follows alias, store);
  - the fallback only on absence, the collision and explicit prefix cases, an unknown user and a mixed `value` request;
  - the truncation, the error shape for an unknown attribute and an unknown host, and a bare `error:` line;
  - `--host all` expansion and rejected attribute names;
  - every recorded call matching one of the three allowed command shapes exactly. It joins `just test-guards`. A red
  check: it fails before the script exists.
- **Live smoke on p620:** the Q1-Q3 expected answers, the explicit Home Manager `programs.git.enable` collision case,
  and one real nested input path shortened to its label.
- **The measurement gate** above, recorded in the plan's Evidence.
- `npx --no-install markdownlint-cli2` on the changed docs, and `just validate`. No Nix files change, so no host build
  or deploy is needed. It takes effect on merge.
