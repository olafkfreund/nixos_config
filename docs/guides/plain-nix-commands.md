# Plain nix commands

The Justfile keeps the recipes the daily workflow uses (#2950). One-off diagnostics that used to be recipes are
single `nix` commands; run them from the repo root. Replace `HOST` with `p620`, `razer` or `p510`.

`just --list` shows what is left, grouped as deploy, update, test, maintenance, secrets, lint and docs.

## Inspect a host's system

| Question | Command |
| --- | --- |
| Closure size of a host | `nix path-info -rsSh .#nixosConfigurations.HOST.config.system.build.toplevel \| tail -1` |
| Largest dependencies | `nix path-info -rsSh .#nixosConfigurations.HOST.config.system.build.toplevel \| sort -k2 -h \| tail -10` |
| What would be built | `nix build .#nixosConfigurations.HOST.config.system.build.toplevel --dry-run` |
| Derivation of a package | `nix derivation show nixpkgs#PACKAGE` |
| Value of an option | `nix eval .#nixosConfigurations.HOST.config.OPTION --show-trace` |
| Difference between two hosts | `nix store diff-closures $(nix build --no-link --print-out-paths .#nixosConfigurations.HOST1.config.system.build.toplevel) $(nix build --no-link --print-out-paths .#nixosConfigurations.HOST2.config.system.build.toplevel)` |

## Where an option is set, and its value

`scripts/nix-query.py` answers both questions in one read-only call per host (#3454). It prints one compact JSON line
per host.

```bash
python3 -I scripts/nix-query.py where services.greetd.enable --host p620
python3 -I scripts/nix-query.py value networking.hostName services.ollama.enable --host all
python3 -I scripts/nix-query.py where home-manager.users.olafkfreund.programs.git.enable
```

The output is compact (#3463):

```text
{"v":true,"defs":["nixarchy:modules/nixos.nix"]}
{"@host":"razer","services.openssh.enable":true,"networking.hostName":"razer"}
{"programs.btop.enable":true,"hm":["programs.btop.enable"]}
```

- **`where`** gives the value `v` and the effective definitions `defs`. A definition whose own value differs from `v`,
  as in a merged list, is a `[file, value]` pair.
- **`value`** maps each attribute to its value.
- **`@host`** appears only when several hosts are asked for.
- **Errors** keep the full `{"host", "attr", "error"}` line.
- **`--full`** prints the long form instead: host, attribute, declaring files, definitions and flags. In compact
  output, `hm` and `error` are reserved, so ask for an attribute with those names with `--full`.

- **`where`:** lists the definitions that take effect (and, with `--full`, the declaring files). A definition that
  `mkForce` or `mkDefault` overrode is not listed. Files are shown relative to the repository, or as `<input>:<path>`
  for an input, such as `nixarchy:modules/nixos.nix` or `nixarchy/nix-flatpak:modules/nixos.nix`.
  Grep can't find those.
- **`value`:** gives what each option resolves to. Several attributes take one evaluation per host.
- **Home Manager:** an option NixOS doesn't have is looked up for `--user` (default `olafkfreund`), and the output says
  so with `hm`. Some names exist in both, such as `programs.git`. For those the NixOS option wins, so ask for
  `home-manager.users.<user>.<option>` to get the Home Manager one.
- **Read-only:** it runs only `nix eval`, `nix flake metadata` and `nix flake archive --dry-run`. It never writes the
  lock file, builds or switches. The default host is the one you are on, and `--host all` means p620, razer and p510.
  Values over 2 KB are cut, with a hint to ask for a narrower attribute.
- **Markers:** a value JSON can't hold shows as a `«nq: …»` string: a function, a derivation (by name), or a nested set
  past 16 levels.

## Flake

| Question | Command |
| --- | --- |
| Outputs | `nix flake show` |
| Inputs and revisions | `nix flake metadata` |
| Update one input | `nix flake update INPUT` (then deploy with `nhs`) |
| Interactive evaluation | `nix repl` then `:lf .` |
| Evaluation time | `time nix eval .#nixosConfigurations.HOST.config.system.build.toplevel.drvPath` |

## The running system

| Question | Command |
| --- | --- |
| Generations | `nixos-rebuild list-generations` |
| What changed in the last switch | `nvd diff /run/booted-system /run/current-system` |
| Store garbage and optimisation | `just cleanup` (announce on the agent bus first) |

## Proving a refactor changes nothing

`scripts/config-snapshot.sh` records each host's revision-pinned system derivation and compares two trees. See
`scripts/README.md`.
