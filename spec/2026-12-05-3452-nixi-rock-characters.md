---
status: approved
issue: 3452
intent: intent/2026-12-05-3452-nixi-rock-characters.md
---

# Spec: Nixi rock frontman characters on every desktop host

## Design

**The art goes into this repo** at `hosts/common/nixos/nixi-characters/`, one folder per character, copied unchanged
from `~/.local/share/nixi-companion/rock-faces-src/`:

```text
hosts/common/nixos/nixi-characters/
  night-howler/     plugin.json  back.svg  front.svg
  glam-star/        plugin.json  back.svg  front.svg
  masked-screamer/  plugin.json  back.svg  front.svg
```

Each `plugin.json` is `api: 1` and has one `character`:

- `template: "round"`, a flat `fill` colour, `back.svg` and `front.svg`, and a `fits` list of the skins that look right
  on it.
- No `private` key.
- The SVGs use only the elements and flat colours the companion's sanitizer allows. All three already pass the
  companion's own `plugins._check`.

**The plugin list grows by three.** In `hosts/common/nixos/omarchy-desktop.nix`, the existing
`services.nixi.companion.plugins` list (now `pirate-quips`, `element-chat`, `party-hat-plus`) gets the three
characters, each built with the companion flake's own builder:

```nix
++ map (n: inputs.nixi-companion.lib.${pkgs.stdenv.hostPlatform.system}.mkCompanionPlugin {
  src = ./nixi-characters/${n};
  pname = n;
}) [ "night-howler" "glam-star" "masked-screamer" ]
```

- **Where the builder comes from:** `inputs.nixi-companion.lib.x86_64-linux.mkCompanionPlugin` exists in the current
  lock. I checked it with `nix eval`, so no flake bump is needed.
- **It checks each plugin:** it validates the manifest and art at build time, so a bad SVG fails the build rather than
  failing quietly at runtime.
- **Which hosts:** `omarchy-desktop.nix` is imported by razer and p620 only, which is exactly the set the intent
  settled on. The option is a list, so it merges with the plugins other modules already add (p620 also lists `news`,
  `nix-status`, `rss-headlines`, `ci-watch` and `night-shift`).

**After a deploy:** the companion links the plugins into its package, Settings → Plugins lists the three (off), and
once switched on each appears in Settings → Look → Character.

## Alternatives rejected

- **Upstream examples in nixoarchy-snowflake:** this needs a release and a flake bump, and makes personal art part of
  the public product. The owner chose this repo.
- **A hand-copied folder in `~/.local/share/nixi-companion/plugins/`:** it is per machine, misses razer and fresh
  installs, and turns off whenever its files change (the "folder plugins go stale" problem). This is what the intent
  set out to replace.
- **A new module only for these plugins:** it would mean an extra file and an extra import in two hosts, for three
  list entries. The existing list is the one place plugins are declared.
- **`private: true`:** a Nix build of a private character fails by design, and the art is not secret.

## Risks

- **Build failure on both hosts:** if an SVG trips a build-time check the Python checker missed, razer and p620 both
  fail to build. The plan builds the three derivations first, before any host build.
- **Path literals:** `./nixi-characters/${n}` must be a path, not a string, or the folder isn't copied into the store.
  The eval in Verification catches this.
- **A copy left over from the preview:** if anyone copied the scratch folders into `~/.local/share/nixi-companion/plugins/`
  with the same ids, the two copies clash. As far as I know no one did; the plan checks the folder before deploy.
- **Look in the running app:** the preview used stand-in eyes. The real eyes may sit a little differently under the
  glasses and mask. That's cosmetic and fixed by editing the SVGs; it doesn't block this change.
- **Deploys:** p620 deploys from a clean worktree. razer deploys via p620. Neither restarts the session; the companion
  picks the new plugins up when it restarts.

## Verification

- **Each plugin builds:** `nix build` of the three `mkCompanionPlugin` outputs succeeds, which runs the builder's
  manifest and SVG check.
- **Both hosts list them:** evaluating `services.nixi.companion.plugins` names on p620 and razer lists
  `night-howler`, `glam-star` and `masked-screamer` next to the existing plugins.
- **Both systems build:** `nixos-rebuild build` (or the repo's `just` build recipe) for p620 and razer succeeds.
- **Formatting and checks:** the repo's pre-commit hooks pass (Nix and JSON formatting).
- **On each host after deploy:** Settings → Plugins shows the three. Switching one on and picking it in Look →
  Character shows the new face.
