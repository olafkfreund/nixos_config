---
status: approved
issue: 3629
intent: intent/2026-12-11-3629-remove-zoetrope.md
---

# Spec: remove zoetrope

## Design

Delete every zoetrope path in the flake; nothing replaces it.

- `pkgs/zoetrope/` (package, patch, smoke test) is deleted, with its `pkgs/default.nix` line 143.
- `home/development/herdr.nix`: drop the `zoetropePlugin` binding (line 23), the two key blocks and their comment
  (lines 426-436), the `xdg.configFile` link and the `home.activation.herdrZoetrope` step (lines 507-521). The
  plan-progress comment on line 523 that refers to "zoetrope's step" is reworded to stand alone.
- `home/development/herdr-app.nix`: drop the `ctrl-shift-y` and `ctrl-alt-shift-y` bindings (lines 133-134). Both
  keys become unbound; nothing else takes them.
- `home/development/herdr-app/mods/freund-agents/main.js`: the "Task subagents: N" row keeps the count and loses the
  "Graph" button (lines 323-327). `cwd` (line 319) is then unused and goes too. (Open question 2: keep the count.)
- `docs/applications/herdr.md`: remove the two plugin rows (lines 38-39), the zoetrope parts of the install notes
  (lines 63-69, keeping reviewr's sentence), the "Read the session graph (zoetrope)" section (lines 135-151), the
  `ctrl+shift+y` key row (577), "zoetrope" in the hintr gap row (638), the zoetrope mentions on lines 22 and 88, and
  the "Open the graph…" sentence (133). No other page links to the removed section (grep of `docs/` and both mkdocs
  files), so O4's links are the page's own anchors, which `mkdocs build --strict` checks.

Unlinking from herdr's registry stays manual (open question 1, default): after the switch, on p620 and razer,
`herdr plugin unlink nixarchy.zoetrope`, then `rm ~/.cargo/bin/zoe` on p620. p510 imports `herdr.nix` too, so it loses
the link at its next owner-approved deploy and gets the same unlink then; this task does not deploy p510.

## Alternatives rejected

- A temporary activation step that unlinks the plugin: new code to delete again later, for two hosts and one command.
- Keeping the package but unbinding it: the owner asked for removal, and it still builds a Rust crate on every bump.

## Risks

- The herdr registry keeps a dangling `nixarchy.zoetrope` entry until it is unlinked by hand; herdr lists it as
  broken but keeps running (p620, razer).
- A removed herdr key line left half-deleted would break the TOML; the build parses it (step 2 check).

## Verification

- O1: after the switch, `herdr plugin list` on p620 and razer has no `zoetrope` row (after the manual unlink).
- O2: `grep -rniI 'zoetrope\|\bzoe\b' --exclude-dir={.git,intent,spec,plan,graphify-out} .` prints nothing, and
  `nix eval .#nixosConfigurations.p620.pkgs.customPkgs.zoetrope` fails with a missing attribute.
- O3: the built herdr `config.toml` and herdr-app `keys.json` contain no `zoe`; the freund-agents mod passes
  `herdr-app check`.
- O4: `just docs-check` or markdownlint on `docs/applications/herdr.md` passes and the page's anchors resolve.
- O5: `test ! -e ~/.cargo/bin/zoe` on p620.
