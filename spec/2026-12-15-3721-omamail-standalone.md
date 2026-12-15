---
status: draft
issue: 3721
intent: intent/2026-12-15-3721-omamail-standalone.md
---

# Spec: run the standalone Omamail app on p620 and razer

## Design

Give nix-ld the libraries the Omamail release needs, in the file that p620 and
razer already import for Omamail, and keep upstream's installer and
self-updater for the app itself.

1. `hosts/common/nixos/omarchy-omamail.nix` (imported only by
   `hosts/p620/nixos/nixarchy.nix` and `hosts/razer/nixos/nixarchy.nix`)
   adds to `programs.nix-ld.libraries`:
   `gtk4 webkitgtk_6_0 graphene harfbuzz fontconfig pango cairo gdk-pixbuf
   libsoup_3 libsecret`. NixOS merges the list with the base set in
   `modules/programs/nix-ld.nix` (which already has `glib`). p510 and other
   nix-ld users are unchanged.
2. The same file drops the `omamail-no-restore` user unit. It rewrote
   `~/.config/omamail/window.json` for the old Qt panel. The new app does not
   read that file: it was not touched during a live run, and the string
   `windowOpen` does not appear in the app or its bundle. The new app keeps
   its state in `~/.local/share/dev.huacnlee.omamail`. The header comment
   changes to say what the file now does.
3. The app is installed once per host by hand, with upstream's `install.sh`.
   This was done on 2026-12-15: 0.15.2 into `~/.local/share/omamail/Omamail`,
   with `~/.local/bin/omamail-app` and `dev.huacnlee.omamail.desktop`. From
   then on, upstream's signed self-updater keeps it current. Nothing about the
   install is declared in Nix.

### Evidence gathered before this spec (p620, 2026-12-15)

- The release binary is a dynamically linked FHS ELF that uses nix-ld's
  `/lib64/ld-linux-x86-64.so.2`. Without the libraries it is missing 11
  sonames (GTK4, graphene, pango, cairo, harfbuzz, fontconfig, glib/gio).
- With the libraries above (from the flake's pinned nixpkgs) on
  `NIX_LD_LIBRARY_PATH`, `ldd` reports 0 missing. The app opened its window,
  kept both existing accounts and listed the inbox. The only error was
  "gmail.com: Gmail authorization expired. Sign in again." on one of the two
  mailboxes, which is an account state, not a library problem.

## Alternatives rejected

- **A login unit that runs the installer when the app is missing**: it
  runs downloaded code at every login where the app is absent, depends on the
  network at login, and duplicates the self-updater. A one-time install is
  simpler, and the plugin's bar icon already offers the install if the app
  is ever removed.
- **Adding the libraries to the shared `modules/programs/nix-ld.nix`**: it
  would put WebKitGTK into p510's closure for an app p510 does not run.
- **Pinning the old Qt plugin, or writing a Nix package**: both rejected by the
  owner in the intent.

## Risks

- **Closure size.** WebKitGTK 6.0 is large. It is in cache.nixos.org for the
  pinned nixpkgs: the live test fetched it rather than building it. razer still
  builds on p620 (`just deploy-via-p620 razer`).
- **Upstream raises its needs.** A self-update could need a library outside
  this list, and the app would then fail to start until the list is
  extended. `ldd ~/.local/share/omamail/Omamail/Omamail | grep 'not found'`
  shows what is missing.
- **Gmail sign-in.** One mailbox needs an interactive re-sign-in. Only the
  owner can do that (intent O4).
- **Removing the unit.** If the new app ever reopens itself at login, the
  owner will see it. Today nothing restores it: the Qt panel that did is gone.

## Verification

- O1: after the p620 switch, with a plain login environment (no extra
  `NIX_LD_LIBRARY_PATH`), `ldd ~/.local/share/omamail/Omamail/Omamail | grep -c 'not found'`
  → 0, and `omamail-app` maps a window of class `dev.huacnlee.omamail`
  (`hyprctl clients -j`).
- O2: the same two checks on razer after its deploy.
- O3: clicking the Omamail bar icon after a shell restart opens the app window
  and not the install notice. The owner checks this by hand on each host.
- O4: the app lists both mailboxes. The gmail.com mailbox shows no
  "authorization expired" banner once the owner has signed in again.
- O5: `systemctl --user cat omamail-no-restore` → not found on p620 and razer
  after the switch, and `nix build` of both hosts passes.
