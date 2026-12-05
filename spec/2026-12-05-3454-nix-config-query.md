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
`scripts/*.py`. It has two read-only subcommands, and runs only `nix eval` and `nix flake metadata`. It never builds,
switches or uses sudo.

```text
nix-query where ATTR [--host H]...        which files declare and define ATTR, with each definition's value
nix-query value ATTR [ATTR...] [--host H]...   what each ATTR finally resolves to
```

- **Hosts:** `--host` takes p620, razer or p510 and can repeat. `--host all` means all three. The default is the
  current hostname. p510 is evaluated only, which the repository allows.
- **`where`:** evaluates `nixosConfigurations.<h>.options.<ATTR>` and returns:
  - `declarations`: the files that declare it;
  - `definitions`: `{file, value}` for each file that sets it, from the module system's own `definitionsWithLocations`.

  This was checked on p620: `services.openssh.enable` gives sshd.nix as the declaration and
  `modules/services/openssh/openssh.nix` as the definition, in about 4 s. Grep can't see definitions set through
  `mkDefault`, imports or the nixarchy input; this can.
- **Home Manager:** when `ATTR` is not a system option, the command retries under
  `options.home-manager.users.valueMeta.attrs.<user>.configuration.options.<ATTR>`. `--user` defaults to `olafkfreund`.
  The output says `hm: true`. This was checked on p620: `programs.git.enable` is defined in
  `home/development/languages.nix` and `Users/olafkfreund/private.nix`.
- **Paths are shortened:**
  - files in this flake's source (`nix flake metadata --json` `.path`) become repository-relative (`modules/...`);
  - files in an input become `<input>:<path>`, using the input paths that `nix flake archive --json --dry-run` lists;
  - anything else stays a store path.
- **`value`:** evaluates `nixosConfigurations.<h>.config.<ATTR>` for every attribute in one `nix eval` per host, and
  applies the same Home Manager retry.
- **Output:** one compact JSON object per host. A value over 2 KB is replaced by its type and length and the first
  part of it, with `truncated: true` and a hint to ask for a narrower attribute.
- **Errors:** an unknown attribute or host gives `{"error": ..., "attr": ...}` and exit 1, with Nix's first error line,
  not its full trace.
- **Secrets:** values come only from Nix evaluation. Agenix secrets are never read at evaluation time (AGENTS.md rule
  3), so decrypted contents cannot appear. Secret options show only their `/run/agenix` paths.

### How agents find it

- **`AGENTS.md`:** one line under "Commands". Claude Code, Codex and agy all read it in this repository.
- **`docs/guides/plain-nix-commands.md`:** a short section with both subcommands and an example of each. That page
  already covers one-off diagnostics.

There is no skill and no MCP registration: the command only makes sense in this repository, and AGENTS.md is where
agents look.

### Measurement gate: "makes us better"

The plan measures six fixed questions on the real flake. Three are `where` (one system option, one Home Manager option,
one set from the nixarchy input). Three are `value` (several attributes at once, one Home Manager option, the same
option on all three hosts).

- **Baseline:** what an agent does today, scripted as `grep -rn` plus one `nix eval` per attribute per host.
- **Measure:** bytes of output with `scripts/measure-bash-output.py`, the number of commands, and whether the answer is
  complete. Complete means it names every defining file and the resolved value.

It ships only if every question is answered at least as completely as the baseline, with fewer commands, and total
output is at least 50% smaller. If not, the PR is closed and the result recorded on #3454.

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

- **Unit test, `scripts/test_nix_query.py`:** a stub `nix` runner covers path shortening (repository, input, store),
  the Home Manager retry, the truncation, the error shape, and `--host all` expansion. It joins `just test-guards`. A red
  check: it fails before the script exists.
- **Live smoke on p620:** the two examples above return the files named there. `value` returns `true` for both, and
  `--host all` returns three hosts.
- **The measurement gate** above, recorded in the plan's Evidence.
- `npx --no-install markdownlint-cli2` on the changed docs, and `just validate`. No Nix files change, so no host build
  or deploy is needed. It takes effect on merge.
