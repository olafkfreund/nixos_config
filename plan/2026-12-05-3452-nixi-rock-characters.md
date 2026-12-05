---
status: approved
issue: 3452
spec: spec/2026-12-05-3452-nixi-rock-characters.md
tiers:
  1: "light — copies nine finished files unchanged; checked by the companion's plugin builder (step 3)"
  2: "light — one config file, about 6 changed lines; checked by nix eval and the host builds"
  3: "light — builds and evals only, no edits; the checks are the commands themselves"
reviewers:
  - codex (diff)  # a different provider from the implementer (Claude, the manager); every step is light with a check, so no plan review
files:
  - plan/2026-12-05-3452-nixi-rock-characters.md
  - hosts/common/nixos/nixi-characters/**  # the three plugin folders
  - hosts/common/nixos/omarchy-desktop.nix  # the plugin list
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: Nixi rock frontman characters on every desktop host

The manager does all three steps, in order, in one session. They are small and sequential, so nothing is handed off
and `coders:` is empty.

## Approved decisions (from the intent and spec)

- **Three characters:** Night Howler, Glam Star and Masked Screamer. All three are original art: no real performer's
  likeness, band makeup or mask design.
- **The art:** ships in this repo at `hosts/common/nixos/nixi-characters/<id>/`. Each folder has `plugin.json`,
  `back.svg` and `front.svg`, copied unchanged from `~/.local/share/nixi-companion/rock-faces-src/<id>/` on p620.
  They are `api: 1` round-template characters and are not `private`.
- **The build:** each folder is built with `inputs.nixi-companion.lib.${pkgs.stdenv.hostPlatform.system}.mkCompanionPlugin { src; pname; }`,
  which exists in the current lock, so there is no flake bump. The three are appended to the existing
  `services.nixi.companion.plugins` list in `hosts/common/nixos/omarchy-desktop.nix`.
- **Hosts:** razer and p620, the only importers of `omarchy-desktop.nix` and the only hosts that run the companion.
- **No runtime changes:** plugins stay off until switched on in Settings → Plugins. Nix does not change runtime state.

## Steps

1. **Copy the art.** `hosts/common/nixos/nixi-characters/{night-howler,glam-star,masked-screamer}/`: copy each
   folder's `plugin.json`, `back.svg` and `front.svg` from `~/.local/share/nixi-companion/rock-faces-src/`, without
   changing them. Leave `preview.png` out.
   - **Verify:** `diff -r` against the source shows no difference for the nine files, and `git status` shows exactly
     nine new files.
   - Deps: none
   - Traps: pre-commit formats JSON. If it rewrites `plugin.json`, keep its formatting: it's still the same JSON, and
     step 3 builds it.
2. **Add them to the plugin list.** `hosts/common/nixos/omarchy-desktop.nix:46-51`: after the closing `]` of the
   `services.nixi.companion.plugins` list, append the three characters, then close with `;`:
   - `++ map (n: inputs.nixi-companion.lib.${pkgs.stdenv.hostPlatform.system}.mkCompanionPlugin { src = ./nixi-characters + "/${n}"; pname = n; }) [ "night-howler" "glam-star" "masked-screamer" ]`
   - **Verify:** `nix eval .#nixosConfigurations.<host>.config.home-manager.users.olafkfreund.services.nixi.companion.plugins --apply 'ps: map (p: p.name) ps'`
     on p620 and razer lists the three next to the existing plugins.
   - Deps: 1
   - Traps: the art isn't copied into the store unless `src` is a path. Use `./nixi-characters + "/${n}"`, not a
     string. The file is a function of `inputs`, so check that `inputs` is in its argument set before using it (it
     is: the list already uses `inputs.nixi-companion`). Run the nixpkgs-fmt pre-commit hook.
3. **Build the plugins and both hosts.** No edits in this step.
   - Build the three plugin derivations through the p620 config: `nix build --no-link` on each element of the
     `plugins` list, filtered to the three names. This runs `mkCompanionPlugin`'s manifest and SVG check.
   - Build both systems: `nix build --no-link .#nixosConfigurations.p620.config.system.build.toplevel`, then the same
     for `razer`.
   - **Verify:** all three commands exit 0.
   - Deps: 2
   - Traps: build in this worktree, never in `~/.config/nixos`, whose dirty tree changes the result. Builds only: no
     `switch` in this step.

## Post-merge

1. **Deploy p620** from a clean worktree of `main` (not `~/.config/nixos`). Copy in the uncommitted
   `nixarchy-theme.nix` first, or the theme changes. Then restart the companion with the live Hyprland signature from
   `/run/user/1000/hypr`.
2. **Deploy razer** with the deploy-via-p620 recipe.
3. **Check each host:** Settings → Plugins lists the three. Switch one on, pick it in Look → Character, and confirm
   the face shows with his eyes visible.

## Tests

- **The art copied unchanged:**

  ```bash
  diff -r -x preview.png ~/.local/share/nixi-companion/rock-faces-src hosts/common/nixos/nixi-characters
  ```

  Expected: no output.
- **Both hosts list the three:** the `nix eval` in step 2, for p620 and razer.
- **Everything builds:** the `nix build` commands in step 3 exit 0.
- **Formatting:** the pre-commit hooks pass on commit.

## Rollback

Revert the merge commit and redeploy both hosts. The plugins disappear from Settings → Plugins. If one was the chosen
character, the companion falls back to the default character.

## Deviations

None yet.

## Evidence

- 1: 98ab2c1f7
- 1: `diff -r -x preview.png ~/.local/share/nixi-companion/rock-faces-src hosts/common/nixos/nixi-characters` → SVGs identical; pre-commit reformatted two plugin.json files, json.load equal for all three
- 2: hosts/common/nixos/omarchy-desktop.nix
- 2: `nix eval .#nixosConfigurations.{p620,razer}.config.home-manager.users.olafkfreund.services.nixi.companion.plugins --apply 'ps: map (p: p.name) ps'` → both list night-howler-0 glam-star-0 masked-screamer-0 after the existing eight
- 3: `nix build --no-link` → exit 0 for the three mkCompanionPlugin outputs
- 3: `nix build --no-link .#nixosConfigurations.p620.config.system.build.toplevel` → exit 0 at 98ab2c1f7, nixos-system-p620-27.05.20261201.c555305
- 3: `nix build --no-link .#nixosConfigurations.razer.config.system.build.toplevel` → exit 0 at 98ab2c1f7, nixos-system-razer-27.05.20261201.c555305

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 [blocker] no evidence that both host systems build at the reviewed commit => fixed (plan/2026-12-05-3452-nixi-rock-characters.md)
- codex-diff r1 F2 [blocker] the Evidence and Review triage sections were empty => fixed (plan/2026-12-05-3452-nixi-rock-characters.md)
