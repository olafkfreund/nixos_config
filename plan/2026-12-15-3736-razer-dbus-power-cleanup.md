---
status: approved
issue: 3736
spec: spec/2026-12-15-3736-razer-dbus-power-cleanup.md
tiers:
  1: "light — one always-on block in one module, about 10 lines, checked by eval and the built drop-ins"
  2: "light — delete one list entry and its comment in one file, checked against the built session-bus config"
  3: "standard — about 60 deleted lines across two host files (over the light size), mechanical, checked by nix-query and the razer build"
reviewers:
  - codex       # agent-team plan review: not every step is light
  - codex-diff  # agent-team diff review; Codex, since the manager (Claude) implements every step
files:
  - modules/system/logging.nix
  - modules/services/gnome/gnome-services.nix
  - hosts/razer/nixos/cpu.nix
  - hosts/razer/nixos/power.nix
  - plan/2026-12-15-3736-razer-dbus-power-cleanup.md
dependencies: []
---

# Plan: razer: remove duplicate D-Bus service registrations and dead power config

## Summary

**D-Bus noise, every host.** Most "Ignoring duplicate name" errors come from
upstream NixOS:

- `nixos/modules/services/system/dbus.nix` adds `config.system.path` to
  `services.dbus.packages`, on top of each module's own package.
- The user bus also reads `XDG_DATA_DIRS`.
- The copies resolve to the same file, and dbus-broker logs each one at `err` on
  every reload. It has no option to stop that.

So we silence the message instead of fighting upstream:

- **System bus:** `LogFilterPatterns = "~^Ignoring duplicate name"` on
  `systemd.services.dbus-broker`.
- **User bus:** the same pattern on the system unit `systemd.services."user@"`.
  - `LogFilterPatterns` is ignored on per-user units (`systemd.exec(5)`, and a
    transient-unit test on razer).
  - journald reads it from the message's first system unit (`cg_path_get_unit_path`
    in `journald-client.c`, v262), so a user unit's messages use the filter on
    `user@<uid>.service`.
  - The filter is written when `user@1000.service` starts. Razer lingers the owner
    (`hosts/razer/configuration.nix:311`), so the user-bus half takes effect only
    after a **reboot**.
- Both go in the always-on block of `modules/system/logging.nix`, which
  `modules/core.nix` imports on every host. They are not behind `enableFiltering`.

We also remove the repo's own redundant registration: `gcr_3` in
`modules/services/gnome/gnome-services.nix`. The upstream
`services.gnome.gnome-keyring` module, enabled in the same file, already registers
it (`pkgs.gcr_3`).

**Razer power has one owner: power-profiles-daemon.**

- Delete `powerManagement.cpuFreqGovernor` and `powertop.enable` from `cpu.nix` and
  `power.nix`.
- Delete the disabled `services.tlp` block (`cpu.nix`) and the disabled
  `services.auto-cpufreq` block (`power.nix`).
- Remove `cpu.nix`'s now-redundant `powerManagement.enable = true`. `power.nix`
  keeps it.
- Fix the TLP mention in `power.nix`'s PPD comment.

What this changes at runtime:

- `"ondemand"` does not exist under intel_pstate, and `cpufreq.service` failed every
  boot trying to set it. With no governor, NixOS drops that unit, and intel_pstate
  keeps its default, `powersave`, which is what runs today.
- The `powertop.enable` default is `false`, so powertop stays off.
- `usbcore.autosuspend=-1`, the sleep targets, `fix-suspend-issues`, thermald and
  upower are unchanged.

**Out of scope:** the NVIDIA PRIME mode, hibernate, the openrazer greeter failure,
and other hosts' power config.

**p510:**

- `just validate` (`nix flake check`) evaluates every host's config, p510's
  included, on the machine running it. Nothing is built on p510 or deployed to it.
- p510 is never built or deployed in this task.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no dbus-broker "Ignoring duplicate name" lines on user or system bus after deploy | pre-merge: the built razer toplevel has the filter line in `user@.service.d/overrides.conf` and `dbus-broker.service.d/overrides.conf`, and the base units keep `ExecStart`. post-merge on razer after the deploy and a reboot: capture a cursor, reload both brokers (both succeed), and `journalctl --after-cursor` for `-u dbus-broker` and `--user -u dbus-broker` with `-g 'Ignoring duplicate'` reports no entries | post-merge |
| O2 razer config states one CPU power owner, no governor, powertop, tlp or auto-cpufreq | `nix-query.py where` shows no `hosts/razer` definition of the governor. `value` gives `null` for the governor and `false` for powertop. The case-insensitive grep in step 3 finds only the PPD note | pre-merge |
| O3 runtime unchanged: governor powersave, PPD switches, D-Bus services activate, powertop off | post-merge on razer: `scaling_governor` is powersave. PPD is active, and a switch to another profile round-trips and is restored. `cpufreq.service` is not found. `StartServiceByName` replies 1 or 2 for secrets, portal Desktop and IBus. `upower -e` lists the battery. powertop is inactive | post-merge |

## Steps

1. `modules/system/logging.nix:16-31` (the first, always-on attrset of `mkMerge`):
   after the `systemd.coredump.settings.Coredump` block, add the filter on both
   units, with a comment of at most two lines on why it sits on `user@` and not
   the user unit:

   ```nix
   systemd.services = {
     dbus-broker.serviceConfig.LogFilterPatterns = "~^Ignoring duplicate name";
     "user@".serviceConfig.LogFilterPatterns = "~^Ignoring duplicate name";
   };
   ```

   → verify by:
   - `nix eval '.#nixosConfigurations.razer.config.systemd.services."user@".serviceConfig.LogFilterPatterns'`
     and the same for `dbus-broker`, each printing the pattern; repeat both for p620.
   - After `just test-host razer` (step 3), in `result/etc/systemd/system/`:
     - `grep -x 'LogFilterPatterns=~^Ignoring duplicate name' 'user@.service.d/overrides.conf' dbus-broker.service.d/overrides.conf`
       matches in both files;
     - `grep -c '^ExecStart=' user@.service dbus-broker.service` is at least 1 for
       each, so the upstream base units are still intact.

   Deps: none.
   Traps:
   - Quote the whole installable: bash strips inner quotes, and the dot in
     `user@.service` then splits the attribute path.
   - Only the assembled `overrides.conf` in the built toplevel proves the drop-in.
     The `.unit` fragment does not.
   - Do not touch `enableFiltering`.
   - The bus hook matches words in command text. Write commit bodies to a file
     and pass them with `-F`.

   Skills: nixos-services.
2. `modules/services/gnome/gnome-services.nix:3-9`: remove `gcr_3` and its 3-line
   comment from `services.dbus.packages`, leaving `gnome-settings-daemon`
   → verify on the built razer toplevel (step 3) that the session bus still
   provides the gcr prompters:

   ```bash
   grep -ohE '<servicedir>[^<]+' result/etc/dbus-1/session.conf | sed 's/<servicedir>//' \
     | xargs -I{} grep -lx 'Name=org.gnome.keyring.SystemPrompter' {}/org.gnome.keyring.SystemPrompter.service 2>/dev/null
   ```

   It prints at least one path, under `gcr-3.41.2`. Repeat for
   `org.gnome.keyring.PrivatePrompter`.
   Deps: none.
   Traps: `result/etc/dbus-1` may be a symlink into the store. Follow it, and do
   not read the running `/etc`.
   Skills: none.
3. Razer power cleanup:
   - `hosts/razer/nixos/cpu.nix`: delete lines 5-10 (the `powerManagement` block)
     and lines 14-44 (the TLP comment and the `services.tlp` block). Keep the
     microcode and `services.thermald` lines.
   - `hosts/razer/nixos/power.nix`:
     - lines 23-25: drop "Replaces TLP (cpu.nix) + system76-power." from the PPD
       comment and say instead that PPD is the single CPU power owner;
     - delete lines 33-50 (the `auto-cpufreq` comment and block);
     - delete the stale lines 53-55 ("moved to …" and "removed - moved below");
     - in `powerManagement` (lines 57-62), delete the `cpuFreqGovernor` and
       `powertop.enable` lines, keep `enable = true`, and replace the "Set CPU
       governor on boot" comment with one line: intel_pstate defaults to powersave,
       and PPD sets the EPP;
     - drop `lib` from the argument set if nothing else uses it (only lines 60-61
       do today).

   → verify by:
   - `python3 -I scripts/nix-query.py where powerManagement.cpuFreqGovernor --host razer`:
     the `defs` list holds no `hosts/razer/` path;
   - `python3 -I scripts/nix-query.py value powerManagement.cpuFreqGovernor --host razer`
     prints `{"powerManagement.cpuFreqGovernor":null}`;
   - `... value powerManagement.powertop.enable --host razer` prints
     `{"powerManagement.powertop.enable":false}`;
   - `grep -niE 'tlp|auto-cpufreq|cpufreqgovernor|powertop' hosts/razer/nixos/cpu.nix hosts/razer/nixos/power.nix`
     finds nothing;
   - `nix eval .#nixosConfigurations.razer.config.systemd.services --apply 'builtins.hasAttr "cpufreq"'`
     prints `false`;
   - `just check-syntax`, then `just test-host razer` (which builds `result` for
     steps 1-2), then `just validate`.

   Deps: none.
   Traps:
   - `power.nix:60`'s comment claims `powersave` caused input-device problems. The
     `ondemand` it set never applied (cpupower fails), so razer has run `powersave`
     all along. The input fix that works is `usbcore.autosuspend=-1`, which stays.
   - deadnix fails on an unused `lib`.
   - Never `home-manager switch`.
   - `just validate` evaluates p510 locally. That is allowed; building or
     deploying p510 is not.

   Skills: none.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, then deploy razer from main with
   `just deploy-via-p620 razer`. p620 picks up the logging change at its next
   normal deploy. Do not touch p510.
2. Ask the owner to reboot razer. Razer lingers the user, so a re-login does not
   restart `user@1000.service`. After the reboot, confirm the invocation ID of
   `user@1000.service` changed (`systemctl show -p InvocationID user@1000.service`).
3. O1:
   - `c=$(journalctl -n0 --show-cursor | sed -n 's/^-- cursor: //p')`
     (and `cu=` with `--user`);
   - `sudo systemctl reload dbus-broker.service && systemctl --user reload dbus-broker.service`
     must succeed;
   - `journalctl --after-cursor="$c" -u dbus-broker -g 'Ignoring duplicate'` and
     `journalctl --user --after-cursor="$cu" -u dbus-broker -g 'Ignoring duplicate'`
     report no entries.
4. O3:
   - `cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor` prints `powersave`;
   - `systemctl is-active power-profiles-daemon` prints `active`;
   - `o=$(powerprofilesctl get)`, `powerprofilesctl set <another supported profile>`,
     and `get` shows it; then `powerprofilesctl set "$o"`;
   - `systemctl status cpufreq.service` reports not found;
   - for each of `org.freedesktop.secrets`, `org.freedesktop.portal.Desktop` and
     `org.freedesktop.IBus`, `busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus StartServiceByName su <name> 0`
     replies `u 1` or `u 2`;
   - `upower -e` lists a battery;
   - `systemctl is-active powertop` prints `inactive`.
5. Tick O1 and O3 on issue #3736 with the commands and results, then close it.

## Tests

- Steps 1–3 checks above: each prints the expected value.
- `just check-syntax`, `just test-host razer` and `just validate`: pass.
- Debug command for real collisions, since the filter hides them. Run it on a
  host when a D-Bus service misbehaves; it is not a gate:

  ```bash
  dirs_of() { grep -ohE '<servicedir>[^<]+' "$1" | sed 's/<servicedir>//'
    [ "$1" = /etc/dbus-1/session.conf ] && tr ':' '\n' <<<"$XDG_DATA_DIRS" | sed 's#$#/dbus-1/services#'; }
  for conf in /etc/dbus-1/session.conf /etc/dbus-1/system.conf; do
    dirs_of "$conf" | while read -r d; do
      for f in "$d"/*.service; do [ -e "$f" ] && printf '%s %s\n' "$(sed -n 's/^Name=//p' "$f")" "$(readlink -f "$f")"; done
    done | sort -u | awk '{c[$1]++; p[$1]=p[$1]" "$2} END {for (n in c) if (c[n] > 1) print n ":" p[n]}'
  done
  ```

  This prints each D-Bus name that is backed by more than one distinct real file.
  The user bus also reads `XDG_DATA_DIRS`, hence `dirs_of`. On razer, 2026-12-15,
  it printed `org.razer` (two openrazer builds) and
  `org.freedesktop.FileManager1` (folio and nautilus). Both are out of scope.

## Rollback

Revert the merge commit and redeploy razer. The user-bus filter goes away at the
next reboot. Nothing is stateful.

## Deviations

- Step 3 / O2 (owner decision, 2026-12-15): razer also inherits
  `powerManagement.cpuFreqGovernor = lib.mkDefault "powersave"` from the laptop
  branch of `hosts/templates/desktop.nix:63`, which the old `mkForce "ondemand"`
  hid. The owner chose to keep it.
  - The O2 check becomes: no definition under `hosts/razer/nixos/`;
    `nix-query.py where` points only at the template (reported as
    `hosts/razer/configuration.nix`, which imports it); and `value` is
    `"powersave"`.
  - `cpufreq.service` therefore stays, and now sets a valid governor and succeeds,
    instead of being removed.
  - The O3 post-merge check becomes "`systemctl is-active cpufreq.service` prints
    `active` and exits 0" (a oneshot with RemainAfterExit) rather than "not found".
  - Runtime is unchanged: `powersave`, as before.
- Step 3 / `just validate`: `nix flake check` fails before and after this change.
  The `agent-user-nixi` check (`checks/agent-user-closure.nix:133`) references a
  missing `pkgs.nixi-claude`, and it fails the same way on origin/main 40cd15c89.
  That is unrelated to this task and is filed as #3737. Every other gate here
  passed.

## Evidence

- 1: `nix eval --raw '.#nixosConfigurations.razer.config.systemd.services."user@".serviceConfig.LogFilterPatterns'` → `~^Ignoring duplicate name`
- 1: `nix eval --raw '.#nixosConfigurations.razer.config.systemd.services.dbus-broker.serviceConfig.LogFilterPatterns'` → `~^Ignoring duplicate name`
- 1: `nix eval --raw '.#nixosConfigurations.p620.config.systemd.services."user@".serviceConfig.LogFilterPatterns'` → `~^Ignoring duplicate name`
- 1: `nix eval --raw '.#nixosConfigurations.p620.config.systemd.services.dbus-broker.serviceConfig.LogFilterPatterns'` → `~^Ignoring duplicate name`
- 1: `grep -Hx 'LogFilterPatterns=~^Ignoring duplicate name' 'user@.service.d/overrides.conf' dbus-broker.service.d/overrides.conf` → matches in both (built razer toplevel `etc/systemd/system`)
- 1: `grep -c '^ExecStart=' user@.service dbus-broker.service` → 1 and 1 (built razer toplevel `etc/systemd/system`)
- 2: `grep -ohE '<servicedir>[^<]+' etc/dbus-1/session.conf | sed 's/<servicedir>//' | xargs -I{} grep -lx 'Name=org.gnome.keyring.SystemPrompter' {}/org.gnome.keyring.SystemPrompter.service` → `gcr-3.41.2/share/dbus-1/services/org.gnome.keyring.SystemPrompter.service` (built razer toplevel; same for PrivatePrompter)
- 3: `python3 -I scripts/nix-query.py value powerManagement.powertop.enable --host razer` → `{"powerManagement.powertop.enable":false}`
- 3: `grep -niE 'tlp|auto-cpufreq|cpufreqgovernor|powertop' hosts/razer/nixos/cpu.nix hosts/razer/nixos/power.nix` → no matches
- 3: `just check-syntax` → All Nix files have valid syntax
- 3: `just test-host razer` → built nixos-system-razer-27.05.20261209.a349d4b
- 3: `just validate` → fails only on pre-existing `checks.agent-user-nixi` (`attribute 'nixi-claude' missing`, same on origin/main 40cd15c89, #3737)
- 3: `nix eval --raw .#nixosConfigurations.p620.config.system.build.toplevel.drvPath` → `nixos-system-p620-27.05.20261209.a349d4b.drv`
- 3: `nix eval --raw .#nixosConfigurations.p510.config.system.build.toplevel.drvPath` → `nixos-system-p510-27.05.20261209.a349d4b.drv` (eval only, nothing built for p510)
- O2: `python3 -I scripts/nix-query.py where powerManagement.cpuFreqGovernor --host razer` → defs only `hosts/razer/configuration.nix` (the laptop template's mkDefault, see Deviations); `value` → `"powersave"`
- O2: `grep -h ExecStart etc/systemd/system/cpufreq.service` → `cpupower frequency-set --governor powersave` (built razer toplevel)

## Review triage

- codex r1: 5 findings
- codex r1 F1 [blocker] Lingering keeps user@1000 across re-login, daemon-reload does not reload the brokers, and a whole-boot query sees pre-switch lines => fixed (68f258eae)
- codex r1 F2 [blocker] The unquoted installable splits `user@.service`, and the `.unit` fragment does not prove the assembled overrides.conf => fixed (68f258eae)
- codex r1 F3 Counting gcr in the package list does not prove SystemPrompter is registered; `busctl status` does not activate; the PPD check needs a real switch and a restore => fixed (68f258eae)
- codex r1 F4 Step 3 omits the approved `where` check, `value` prints a JSON object, and `just validate` is missing => fixed (68f258eae)
- codex r1 F5 power.nix:25 still says "Replaces TLP", the grep is case-sensitive, and the debug one-liner was prose => fixed (68f258eae)
- codex-diff r1: 5 findings
- codex-diff r1 F1 Step 2 evidence line was not in the accepted command → result form => fixed (feb33d0c6)
- codex-diff r1 F2 Plan-review triage outcomes described the fix in prose instead of citing a commit => fixed (feb33d0c6)
- codex-diff r1 F3 Evidence commands with quoted or unquoted brace groups could not produce the reported values => fixed (feb33d0c6)
- codex-diff r1 F4 Deviation used `systemctl is-failed`, which inverts the success condition for cpufreq => fixed (feb33d0c6)
- codex-diff r1 F5 power.nix comment said no governor is set although the laptop template sets powersave => fixed (feb33d0c6)
