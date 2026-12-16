# Guarded upgrade

The nightly `nixos-upgrade` timer runs `scripts/guarded_upgrade.py` (module `modules/nix/guarded-upgrade.nix`).
It switches a host only inside its window and only when nobody is using it. With a session open, that needs a
fresh idle report in `/run/guarded-upgrade-idle/<uid>` (nixarchy#1946).

## The idle report

- `guarded-idle-report` (user unit, graphical session) runs a second `hypridle` from the Nix store with one
  15-minute listener. On idle it starts `guarded-idle-beat`; on resume it stops it.
- `guarded-idle-beat` rewrites the report every 60 s. The gate refuses a report older than 120 s, so a beat
  that dies reads as not idle.
- App inhibitors (a video, a call) reach whoever owns `org.freedesktop.ScreenSaver`. That is the Omarchy
  shell's helper, `shell/plugins/services/idle/screensaver.py`. Our `hypridle` sets `ignore_dbus_inhibit`, so
  it never races the shell for the name; when it did and lost, for example after a switch restarted only our
  unit, the beat went silent until the next login (#3765). Its 15-minute timer still honours Wayland
  inhibitors.
- The beat reports idle only when the name's owner runs the helper from a `nixarchy-omarchy-tree` store path,
  and `omarchy-shell idle status` succeeds with an empty `appInhibitors` list. Any other owner, a failed
  query or unreadable output removes the report. A nixarchy update that renames the helper or drops the
  `idle status` IPC therefore defers upgrades rather than allowing them.
- The shell's stay-awake switch does not block the upgrade (owner decision, #3765).
- The gate reads only the file of the single live session's user, and only when that user owns it.

## The window

- Both hosts activate only between 04:00 and 07:00 local time.
- p620 starts at 04:00 (plus up to 45 minutes). nixarchy's nightly CI holds its runners until about 05:00, so
  p620 retries the runner check every minute until they are free, and gives up when the window closes. It never
  holds the deploy lock while it waits.
- razer starts at 06:00 (plus up to 15 minutes), so that it usually comes after p620 has staged and verified.
  That time is a chance, not a guarantee: the matching-SHA canary check decides, and razer defers when p620
  has not verified the same commit.
- Both timers are persistent: a run missed while the machine was off or asleep starts at the next boot or
  wake. Outside the window neither host activates, though p620 may still stage both closures when its runners
  are free. A razer catch-up inside the window still needs p620's canary for the same commit.

## Hardening exceptions

`guarded-idle-report` and `guarded-idle-beat` are user units. `DynamicUser` would write the report as a
different uid, which the gate rejects by design. `ProtectSystem = "strict"` and `ProtectHome` require mount
namespacing that user units lack. `NoNewPrivileges = true` is kept on both, because neither runs a setuid
program.

`guarded-upgrade-recover` (p620, at boot) runs as root without `DynamicUser`: it starts and inspects
the four runner units and owns their `drain/` directories, which a dynamic user cannot. It never
switches, so it runs with `ProtectSystem = "strict"`, `ProtectHome`, `PrivateTmp` and
`NoNewPrivileges`. Its only writable paths are its own state and cache directories and
`/var/lib/github-runner`, plus `/run/lock` for the deploy lock.

`nixos-upgrade` keeps only `NoNewPrivileges`. It runs `switch-to-configuration`, whose activation writes
`/root`, `/home` and `/etc` as root: under `ProtectHome` the `users` snippet's `install -m 0700 -d /root`
fails with "Read-only file system", so razer's first unattended switch (2026-11-29) and its rollback both
exited 2. The module asserts that `ProtectHome` and `ProtectSystem` stay off it. `NoNewPrivileges` is
safe there: razer's current generation re-activated cleanly under it (`systemd-run -p NoNewPrivileges=yes
switch-to-configuration test`, exit 0). `DynamicUser` cannot switch a system.
