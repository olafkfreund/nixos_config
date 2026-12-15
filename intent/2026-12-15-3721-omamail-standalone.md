---
status: approved
issue: 3721
author: olafkfreund
---

# Intent: remove Omamail from p620 and razer

## Problem

Omamail 0.13 and later replaced its Omarchy mail panel with a standalone
GTK4/WebKitGTK app. An earlier version of this intent, approved on
2026-12-15, planned to run that app through nix-ld. The owner has since
decided to drop Omamail entirely and read Google mail in the Gmail PWA.

On 2026-12-15 the owner's user state was removed by hand on both hosts: the
plugin, the app, `~/.config/omamail`, `~/.local/share/omamail`, the cache,
the desktop entries and the two `service=omamail` keyring entries. The flake
still refers to Omamail:

- `hosts/common/nixos/omarchy-omamail.nix` declares the
  `omamail-no-restore` user unit, which edits a file that no longer exists.
  p620 and razer import it from `hosts/*/nixos/nixarchy.nix`.
- `programs.gogDashboard.mailNotify = false` on p620 and razer, because
  Omamail already showed a notification for each new mail.
- Comments in `Users/olafkfreund/profile.nix` and
  `home/shell/gogcli/default.nix` name Omamail as the reason for a package or
  option.

## Proposed outcome

- **O1.** No file in the repo outside `intent/`, `spec/` and `plan/` names
  Omamail (`git grep -i omamail`).
- **O2.** p620 and razer build, and after the switch no `omamail-no-restore`
  user unit exists on either host.
- **O3.** New Gmail mail on p620 and razer raises a notification just once
  (from gog or the PWA, as the owner decides), never twice and never not at
  all.

## Affected users and systems

- Hosts: p620 and razer. p510 does not import Omamail.
- Files: `hosts/common/nixos/omarchy-omamail.nix` (deleted),
  `hosts/p620/nixos/nixarchy.nix`, `hosts/razer/nixos/nixarchy.nix`,
  `Users/olafkfreund/p620_home.nix`, `Users/olafkfreund/razer_home.nix`,
  `Users/olafkfreund/profile.nix` (comment only),
  `home/shell/gogcli/default.nix` (description only).

## Constraints

- `libsecret` stays installed: other tools use `secret-tool` too. Only its
  comment changes.
- Deploys follow the bus rule. razer builds on p620. p510 is untouched.

## Open questions

- With Omamail gone, should `gogDashboard.mailNotify` go back on, so gog
  notifies for new mail? Or does the Gmail PWA's own notification take
  that job, so it stays off? The proposal is to turn it back on.
