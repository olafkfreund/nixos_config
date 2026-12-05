---
status: approved
issue: 3463
intent: intent/2026-12-05-3463-nix-query-compact.md
---

# Spec: compact output for nix-query

## Design

The intent's open questions, decided with the owner's approval of the recommendations:

1. **Compact is the default.** `--full` prints today's output, unchanged.
2. **No declaring files in compact `where`.** `--full` still lists them.

Only the printing in `scripts/nix-query.py` changes. The Nix expressions, the three allowed command shapes, the Home
Manager rules, path shortening, truncation and `«nq: …»` markers all stay as they are.

### Compact `where`

One JSON line per host:

```text
{"v":true,"defs":["nixarchy:modules/nixos.nix"]}
{"v":true,"hm":1,"defs":["home/development/languages.nix","Users/olafkfreund/private.nix"]}
{"v":"p620","defs":["hosts/p620/configuration.nix"]}
```

- `v` is the resolved value.
- `defs` lists the effective definitions. A definition whose value equals `v` is just its file. Otherwise it is a
  `[file, value]` pair, so nothing that `--full` shows about a definition is lost. This happens for merged options,
  where each file adds part of a list or set.
- `hm: 1` appears only when the answer came from Home Manager. The absence of `hm` means NixOS.
- `"@host": "<name>"` comes first on each line only when more than one host is asked for.

### Compact `value`

One JSON line per host, with each attribute name as a key and its value as the value:

```text
{"networking.hostName":"p620","services.ollama.enable":true}
{"@host":"razer","services.openssh.enable":true,"networking.hostName":"razer"}
{"programs.btop.enable":true,"hm":["programs.btop.enable"]}
```

- `hm` lists the attributes answered from Home Manager, only when there are any.
- `@host` follows the same rule as for `where`.

The `@` and the reserved names `hm` and `error` cannot clash with an attribute: attribute segments allow only
`[A-Za-z0-9_+-]`, and a one-segment attribute named `hm` or `error` is rejected in compact mode with exit 2.

### What is never compacted

- **Errors** keep the full envelope `{"host", "attr", "error"}` on every failure line, as #3454's review required. For
  a `value` request where some attributes fail, the line keeps the successful values. The failing attributes become
  `{"error": ...}`, and the line also gets the top-level `attr` and `error` keys.
- **Truncated values** keep the `{"truncated": true, ...}` object.
- **`«nq: …»` markers** stay in place.

### Docs

- `docs/guides/plain-nix-commands.md`: the compact examples and `--full`.
- The AGENTS.md line gets `[--full]`.

## Alternatives rejected

- **Compact opt-in (`--compact`):** agents would have to remember a flag to get the cheaper output, so most calls would
  stay expensive.
- **Plain text instead of JSON:** shorter still, but harder to parse reliably, and values can contain any text.
- **Keep repository or input declarations in compact `where`:** of the 13 benchmark questions, none had a declaration
  in this repository. Inputs are mostly nixarchy plumbing. `--full` covers the rare case.
- **Dropping `defs` when there is one definition:** the defining file is the main point of `where`.

## Risks

- **Callers of the current JSON shape break:** none exist outside this repository yet, and nothing in the repository
  parses it except the test. `--full` restores the old shape.
- **Ambiguity between a value and an error line:** error lines always carry `attr` and a string `error`, plus `host`. A
  compact line never has those keys unless something failed.

## Verification

- **`scripts/test_nix_query.py`:**
  - every existing case runs in `--full` mode and keeps passing unchanged;
  - new compact cases cover: `defs` with a matching and a differing definition value, `hm: 1` present and absent,
    `@host` present only for several hosts, `value` `hm` list present and absent, error and truncation shapes unchanged,
    and the reserved one-segment names rejected with exit 2.
- **Live on p620:** the three `where` examples above and the `value` examples give those shapes.
- **Gate:** the #3454 13-question script, unchanged except that it parses the compact shape. nix-query must stay right
  on 13 of 13 and print fewer total bytes than the expert `nix eval` route (2268 in the last run, re-measured in the
  same run). If not, the PR is not merged and the result goes on #3463.
- `just test-guards`, `just validate`, and `npx --no-install markdownlint-cli2` on the changed docs.
