---
status: approved
issue: 3629
spec: spec/2026-12-11-3629-remove-zoetrope.md
tiers:
  1: "light — delete one package directory and one pkgs/default.nix line; check is eval"
  2: "light — deletions in herdr.nix only; check is the p620 build and a TOML parse"
  3: "light — two key lines and one button in two files; check is herdr-app check plus the build"
  4: "light — documentation deletions; check is markdownlint"
reviewers:
  - "codex (diff) — agent-team diff review; every step is light with a check, so no plan review"
files:
  - pkgs/zoetrope/default.nix
  - pkgs/zoetrope/herdr-plugin.patch
  - pkgs/zoetrope/tests/smoke.sh
  - pkgs/default.nix
  - home/development/herdr.nix
  - home/development/herdr-app.nix
  - home/development/herdr-app/mods/freund-agents/main.js
  - docs/applications/herdr.md
  - plan/2026-12-11-3629-remove-zoetrope.md
dependencies: []
---

# Plan: remove zoetrope

Remove zoetrope from the flake. Approved decisions: no replacement; unlink from herdr's registry by hand after the
switch (no activation step); keep the "Task subagents: N" count in freund-agents, drop only its Graph button; p510
(which imports `herdr.nix`) is not switched by this task.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no zoetrope in `herdr plugin list` on p620 and razer | `herdr plugin list` after the switch and manual unlink | post-merge |
| O2 no flake file mentions zoetrope or zoe, `customPkgs.zoetrope` gone | the grep and the failing `nix eval` | pre-merge |
| O3 no herdr or herdr-app key or button opens zoetrope; the count stays | grep of built config.toml and keys.json; herdr-app check | pre-merge |
| O4 herdr.md no longer lists zoetrope and its links resolve | markdownlint and the docs build | pre-merge |
| O5 `~/.cargo/bin/zoe` gone on p620 | `test ! -e ~/.cargo/bin/zoe` | post-merge |

## Steps

1. `pkgs/zoetrope/` (all files): delete; `pkgs/default.nix:143`: delete the `zoetrope = …` line → verify
   `nix eval .#nixosConfigurations.p620.pkgs.customPkgs.zoetrope.name` fails with a missing attribute (run after
   step 2, which removes the users).
   Deps: none. Traps: explicit imports only; nothing else references the package (grep).
2. `home/development/herdr.nix`: delete line 23 (`zoetropePlugin`), lines 426-436 (comment and both key blocks), lines
   507-521 (`xdg.configFile` link and `home.activation.herdrZoetrope`); reword line 523's comment to drop "unlike
   zoetrope's step" → verify `just test-host p620` builds and the built `hm_herdrconfig.toml` parses with Python
   `tomllib` and has no `zoetrope`.
   Deps: 1. Traps: keep the surrounding `[[keys.command]]` blocks intact.
3. `home/development/herdr-app.nix:133-134`: delete both `zoe` bindings; `freund-agents/main.js:319-327`: drop the
   `cwd` const and the Graph child, keep the `Task subagents: N` row → verify `herdr-app check` on the mod directory
   passes and the built herdr-app keys contain no `zoe`.
   Deps: none. Traps: the mod loads only at window launch.
4. `docs/applications/herdr.md`: remove lines 38-39, the zoetrope parts of 63-69, 133's last sentence, the section at
   135-151, the 577 key row, "zoetrope" in 638, and the mentions on 22 and 88 → verify
   `markdownlint-cli2 docs/applications/herdr.md` passes and the grep from O2 prints nothing.
   Deps: none. Traps: pre-push markdownlint lints whole files.

## Post-merge

1. Announce on the bus, then switch p620 (`just p620`) and razer (`just deploy-via-p620 razer`).
2. On p620 and razer: `herdr plugin unlink nixarchy.zoetrope`; then `herdr plugin list` shows no zoetrope (O1).
3. On p620: `rm ~/.cargo/bin/zoe`; `test ! -e ~/.cargo/bin/zoe` (O5).

## Tests

- `just test-host p620` and `just test-host razer` build.
- The O2 grep prints nothing.

## Rollback

Revert the merge commit and switch again; the activation step relinks the plugin.

## Deviations

None yet.

## Evidence

- 1: `nix eval .#nixosConfigurations.p620.pkgs.customPkgs.zoetrope.name` → does not provide attribute (control: herdr-github.name → herdr-github-0.11.0)
- 2: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → nixos-system-p620 built; its hm_herdrconfig.toml parses with tomllib, 16 key commands, 0 zoe matches
- 3: `herdr-app check .` (freund-agents) → check passed; built keys.json has 0 "zoe" entries
- 4: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors
- O2: `grep -rniI 'zoetrope\|\bzoe\b' --exclude-dir={.git,intent,spec,plan,graphify-out} .` → no output (rc 1)
- O3: `nix-store -qR <p620 toplevel> | grep -ci zoetrope` → 0; keys.json and hm_herdrconfig.toml have no zoe
- O4: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors; no other page or mkdocs nav links the removed section

## Review triage
