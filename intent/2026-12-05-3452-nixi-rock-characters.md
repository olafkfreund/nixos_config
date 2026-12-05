---
status: draft
issue: 3452
author: olafkfreund
---

# Intent: Nixi rock frontman characters on every desktop host

## Problem

Three new Nixi characters were drawn and checked on 2026-12-05: Night Howler (gothic shock rock), Glam Star (arena-glam
face paint) and Masked Screamer (nu-metal mask). They are original art in the style of those genres, not copies of
any real performer, makeup design or mask. Today they exist only as loose folders
(`~/.local/share/nixi-companion/rock-faces-src/` on p620). A hand-copied folder plugin is per machine, goes stale on
deploys, and turns itself off when its files change. So the characters are not on razer, and they would not survive a
rebuilt machine.

## Proposed outcome

On every host that runs the Nixi companion, the three characters ship with the system. After a deploy, Settings →
Plugins lists Night Howler, Glam Star and Masked Screamer. Once switched on, each can be picked in Settings → Look →
Character. Nothing is copied by hand, and a fresh install of either host gets them too.

## Affected users and systems

- Hosts: razer and p620, the two hosts that import `hosts/common/nixos/omarchy-desktop.nix`, where
  `services.nixi.companion.plugins` is set. No server host runs the companion.
- Module: `hosts/common/nixos/omarchy-desktop.nix` (the plugin list) and a new folder for the art.
- User: olafkfreund's Nixi companion.

## Constraints

- Must use the companion's supported Nix route (`services.nixi.companion.plugins` with `mkCompanionPlugin`), so the
  build checks each manifest and SVG.
- The characters must not be `private`: a Nix build of a private plugin fails on purpose, and the art is not secret.
- Plugins stay off until switched on in Settings → Plugins (the companion's rule). Turning them on is one click per
  host, not something Nix sets.
- Deploys follow the usual rules: deploy from a clean worktree, and razer goes via p620.
- The art stays original. No real performer's likeness, band makeup or mask design.

## Open questions

1. Where the art lives: (a) in this repo, next to the module, built with `mkCompanionPlugin` (one repo and one PR,
   recommended), or (b) upstream in nixoarchy-snowflake as public examples (needs a release and a flake bump, and
   makes them part of the public product).
2. Is "all our hosts" razer and p620 only? Those are the only hosts with the companion today.
