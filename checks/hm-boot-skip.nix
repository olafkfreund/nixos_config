# Gate for #3888: at boot, Home Manager skips an unchanged, complete generation, and only that.
# Runs in a disposable VM: never on a host.
{ pkgs, home-manager }:
pkgs.testers.runNixOSTest {
  name = "hm-boot-skip";
  nodes.machine = { lib, ... }:
    let
      generation = name: {
        environment.etc."hm-test-system".text = lib.mkForce name;
        home-manager.users.alice = { lib, ... }: {
          home.file.managed.text = lib.mkForce name;
          home.activation.testFailure = lib.mkIf (name != "second")
            (lib.hm.dag.entryAfter [ "testWork" ] "exit 1");
        };
      };
    in
    {
      imports = [ home-manager.nixosModules.home-manager ../modules/system/home-manager-boot.nix ];
      virtualisation.writableStore = true;
      services.timesyncd.enable = false;
      users.users.alice = { isNormalUser = true; linger = true; };
      environment.etc."hm-test-system".text = "default";
      home-manager.useGlobalPkgs = true;
      home-manager.useUserPackages = true;
      home-manager.users.alice = { lib, ... }: {
        home.stateVersion = "25.11";
        home.file.managed = { text = "default"; force = true; };
        home.activation.testWork = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
          echo run >> "$HOME/count"
          test ! -e /run/hm-test/fail
          while test -e /run/hm-test/hang; do sleep 1; done
        '';
      };
      specialisation.second.configuration = generation "second";
      specialisation.broken.configuration = generation "broken";
      specialisation.legacy.configuration = {
        imports = [ (generation "legacy") ];
        systemd.services.home-manager-alice.serviceConfig = {
          RuntimeDirectory = lib.mkForce [ ];
          RuntimeDirectoryPreserve = lib.mkForce "no";
          ExecStartPre = lib.mkForce [ ];
          ExecStartPost = lib.mkForce [ ];
        };
      };
      systemd.services.home-manager-alice.unitConfig.StartLimitIntervalSec = 0;
      systemd.services.hm-test-observe = {
        wantedBy = [ "multi-user.target" ];
        before = [ "home-manager-alice.service" ];
        serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
        script = ''
          mkdir -p /run/hm-test
          if test -e /home/alice/managed; then cat /home/alice/managed > /run/hm-test/before; fi
        '';
      };
      systemd.services.hm-test-slow = {
        wantedBy = [ "multi-user.target" ];
        unitConfig.ConditionPathExists = "/var/lib/hm-test-slow";
        serviceConfig.Type = "oneshot";
        script = "while test -e /var/lib/hm-test-slow; do sleep 1; done";
      };
    };
  testScript = ''
    unit = "home-manager-alice.service"
    home = "/home/alice"
    roots = f"{home}/.local/state/home-manager/gcroots"
    record = f"{home}/.local/state/home-manager/last-complete"

    def read(command):
        return machine.succeed(command).strip()

    def prop(name):
        return read(f"systemctl show {unit} -p {name} --value")

    def state(failed=False):
        assert prop("ActiveState") == ("failed" if failed else "active")
        assert prop("Result") == ("exit-code" if failed else "success")
        assert (int(prop("ExecMainStatus")) != 0) == failed

    def count():
        return int(read(f"wc -l < {home}/count"))

    def clean():
        assert read("cat /etc/hm-test-system") == "default"
        state()
        assert read(f"cat {home}/managed") == "default"

    def boot():
        machine.start()
        machine.wait_for_unit(unit)
        clean()

    def reboot():
        machine.shutdown()
        boot()

    with subtest("(a) first boot activates default"):
        boot()
        assert count() == 1

    with subtest("(b) unchanged boot skips"):
        clean()
        before = count()
        reboot()
        assert count() == before, "unchanged boot ran Home Manager"
        log = read(f"journalctl -b -u {unit} -o cat")
        assert "skipped at boot" in log, log
        assert "Starting Home Manager activation" not in log, "the skip came after Home Manager's own Nix commands"

    def ran_once(before, content="default"):
        assert count() == before + 1, f"expected one run after {before}, got {count()}"
        assert read(f"cat {home}/managed") == content

    def damage():
        machine.succeed(f"rm {home}/managed && echo damaged > {home}/managed")
        assert read(f"cat {home}/managed") == "damaged"

    def repaired_by_boot():
        before = count()
        reboot()
        ran_once(before)

    def skipped_boot():
        before = count()
        reboot()
        assert count() == before, "expected this boot to skip"

    def switch(name):
        return f"/run/current-system/specialisation/{name}/bin/switch-to-configuration test"

    with subtest("(c) a restart and a run by hand after a skipped boot do the work"):
        before = count()
        damage()
        machine.succeed(f"systemctl restart {unit}")
        ran_once(before)
        skipped_boot()
        damage()
        before = count()
        machine.succeed(
            "su - alice -c 'XDG_RUNTIME_DIR=/run/user/$(id -u) "
            f"$(readlink {roots}/current-home)/activate --driver-version 1'"
        )
        ran_once(before)
        repaired_by_boot()

    with subtest("(c2) a restart while the boot is unfinished does the work"):
        machine.succeed("touch /var/lib/hm-test-slow")
        skipped_boot()
        assert machine.execute("systemctl is-system-running")[1].strip() == "starting"
        before = count()
        damage()
        machine.succeed(f"systemctl restart {unit}")
        ran_once(before)
        machine.succeed("rm /var/lib/hm-test-slow")

    with subtest("(d) a switch directly after a skipped boot activates"):
        skipped_boot()
        before = count()
        machine.succeed(switch("second"))
        state()
        ran_once(before, "second")

    with subtest("(e) a boot into another generation finishes before login"):
        repaired_by_boot()
        machine.wait_for_unit("systemd-user-sessions.service")
        done = int(prop("ActiveEnterTimestampMonotonic"))
        login = int(read("systemctl show systemd-user-sessions.service -p InactiveExitTimestampMonotonic --value"))
        assert 0 < done <= login, f"{done} {login}"

    with subtest("(f) a failed step runs again"):
        machine.succeed("touch /run/hm-test/fail")
        machine.fail(f"systemctl restart {unit}")
        state(failed=True)
        damage()
        repaired_by_boot()

    with subtest("(f2) a failure before the script runs again"):
        before = count()
        machine.succeed(f"echo exit 1 > {home}/.bash_profile")
        machine.fail(f"systemctl restart {unit}")
        state(failed=True)
        assert count() == before
        machine.succeed(f"rm {home}/.bash_profile")
        damage()
        repaired_by_boot()

    with subtest("(f3) a failure after current-home runs again"):
        before = count()
        legacy_root = "/nix/var/nix/gcroots/per-user/alice"
        machine.succeed(f"rm -rf {legacy_root} && mkdir -p {legacy_root} && touch {legacy_root}/current-home")
        machine.fail(f"systemctl restart {unit}")
        state(failed=True)
        assert count() == before + 1
        machine.succeed(f"rm {legacy_root}/current-home")
        damage()
        repaired_by_boot()

    def fail_halfway(name):
        default = read(f"readlink {roots}/current-home")
        machine.fail(switch(name))
        state(failed=True)
        assert read(f"cat {home}/managed") == name
        # So only the record or the folder's change time can tell the next boot about this run.
        assert read(f"readlink {roots}/current-home") == default
        machine.fail(f"test -L {roots}/new-home")

    with subtest("(g) a newer generation that failed halfway"):
        fail_halfway("broken")
        repaired_by_boot()

    with subtest("(h) a generation without the check that failed halfway"):
        fail_halfway("legacy")
        machine.succeed(f"test -e {record}")
        repaired_by_boot()

    with subtest("(i) a crash halfway"):
        before = count()
        machine.succeed("touch /run/hm-test/hang")
        machine.succeed(f"systemd-run --unit=hm-test-switch {switch('second')}")
        machine.wait_until_succeeds(f"test $(wc -l < {home}/count) -gt {before}")
        assert read(f"cat {home}/managed") == "second"
        # No sync: the file system's own interval must be enough to have the change on disk.
        machine.sleep(15)
        machine.crash()
        boot()
        assert read("cat /run/hm-test/before") == "second", "the crash lost the change, so this proves nothing"
        # boot() saw "default" again, so the work ran. The counter may have lost its last line in the crash.

    with subtest("(j) the clock set back"):
        machine.succeed("date -s '-1 hour'")
        fail_halfway("legacy")
        machine.succeed(f"test -e {record}")
        repaired_by_boot()

    with subtest("(k) a leftover new-home link"):
        machine.succeed(f"su - alice -c 'ln -s $(readlink {roots}/current-home) {roots}/new-home'")
        # Making the link changed the folder's time: put that in the record, so only the link itself is left to notice.
        machine.succeed(f"sed -i \"2s/.*/$(stat -c '%z %i' {roots})/\" {record}")
        damage()
        repaired_by_boot()

    with subtest("after all of this an unchanged boot still skips"):
        skipped_boot()
  '';
}
