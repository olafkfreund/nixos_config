---
status: approved
issue: 3721
intent: intent/2026-12-15-3721-omamail-standalone.md
---

# Spec: remove Omamail from p620 and razer

## Design

Delete every flake reference to Omamail and bring back gog's new-mail
notification, since Omamail no longer shows one.

1. Delete `hosts/common/nixos/omarchy-omamail.nix`, which only declares the
   `omamail-no-restore` user unit. Remove its import from
   `hosts/p620/nixos/nixarchy.nix` and `hosts/razer/nixos/nixarchy.nix`.
   Home Manager removes the unit and its `graphical-session-pre.target.wants`
   link at the next switch.
2. Delete the `mailNotify = false` line in `Users/olafkfreund/p620_home.nix`
   and `Users/olafkfreund/razer_home.nix`. The option defaults to `true`
   (`home/shell/gogcli/default.nix`), so the `gog-mail-watch` timer comes
   back on both hosts. This takes the intent's proposed answer to the open
   question, which the owner approved without changing it.
3. In `home/shell/gogcli/default.nix`, the `mailNotify` description drops
   "(Omamail)". In `Users/olafkfreund/profile.nix`, the `libsecret` comment
   drops the Omamail sentence. The package stays.

## Alternatives rejected

- **Keeping `mailNotify = false`:** no mail client notifies once Omamail is
  gone, unless the Gmail PWA does, which is not set up in the flake.
  Turning it on is the intent's proposal. If the PWA notifies too, the
  owner can set it back to `false`.
- **Deleting the unit file by hand on each host:** the unit is managed by
  Home Manager, so the next switch would restore it, and a hand delete can
  clash with Home Manager's checks.

## Risks

- Every new mail shows two notifications, if the Gmail PWA also has
  notifications enabled in Chrome. One line sets it back.
- None for p510: it imports none of these files.

## Verification

- O1: `git grep -i omamail -- ':!intent' ':!spec' ':!plan'` prints nothing.
- O2: `just test-host p620` and `just test-host razer` pass. After the switch,
  `systemctl --user cat omamail-no-restore` fails with "No files found" on both.
- O3: after the switch, `systemctl --user is-active gog-mail-watch.timer`
  → `active` on both hosts. A single notification per new mail is confirmed
  by the owner.
