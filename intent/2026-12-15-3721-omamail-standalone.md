---
status: approved
issue: 3721
author: olafkfreund
---

# Intent: run the standalone Omamail app on p620 and razer

## Problem

Omamail 0.13 and later is no longer an Omarchy shell panel with a separate
Rust backend. It is a standalone native app (NSH: GTK 4.14+, WebKitGTK 6.0,
glibc 2.39+). Upstream installs it per user into `~/.local` with `install.sh`,
and it then updates itself. The Omarchy plugin is now only a bar icon
that opens the app, or offers to install it when it is missing.

On 2026-12-15 the owner had the plugins updated on p620 and razer. Both now
carry plugin 0.15.1. The old panel and backend files are gone from the
checkout, so neither host has a mail UI, and the bar entry offers an install.

The prebuilt Linux release cannot run on these hosts as they are: it is a
dynamically linked FHS binary, and `programs.nix-ld` provides neither GTK 4
nor WebKitGTK 6.0. The owner chose to make it run through nix-ld and to use
upstream's own installer and self-updater. Pinning the old Qt plugin and
writing a Nix package were both rejected.

## Proposed outcome

- **O1.** On p620, `omamail-app` (installed by upstream's installer into
  `~/.local`) starts and shows its window with no missing-library error.
- **O2.** On razer, the same holds.
- **O3.** The Omamail bar entry on both hosts opens the app instead of
  offering to install it.
- **O4.** The p620 account (signed in today) is visible in the new app
  without signing in again, or, if upstream requires a new sign-in, that is
  recorded and the owner has done it.
- **O5.** The existing `omamail-no-restore` login unit
  (`hosts/common/nixos/omarchy-omamail.nix`) either still does its job with
  the new app or is removed or updated to match.

## Affected users and systems

- Hosts: p620 and razer (both import `hosts/common/nixos/omarchy-omamail.nix`).
  Not p510.
- Modules: the nix-ld library set, `hosts/common/nixos/omarchy-omamail.nix`.
- User state outside the flake: `~/.local/share/omamail`, `~/.local/bin`,
  `~/.config/omamail` and the keyring token.

## Constraints

- No secrets in the store. The account token stays in the keyring.
- Library additions go into the shared nix-ld list. Adding them must not
  break other nix-ld users, or pull large uncached rebuilds onto razer (build
  razer with `just deploy-via-p620 razer`).
- The installer is upstream's script. It verifies `SHA256SUMS` and writes
  only under `~/.local`. Running a downloaded installer is acceptable to the
  owner for this app.
- Deploys follow the bus rule, and p510 is untouched.

## Open questions

- Should the app be installed by hand once per host (and then update itself),
  or by a declared user unit that runs the installer when the app is missing?
  The spec proposes one.
