# Gate for #3879: nix-cache-prune prunes >2000 packs, keeps <=2000, handles missing/symlinked
# caches and leftover folders, enforces root/user sandboxes, and triggers via timer.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "nix-cache-prune";
  nodes.machine = { ... }: {
    imports = [ ../modules/storage/garbage-collection.nix ];
    storage.garbageCollection.enable = true;
    users.users.alice = {
      isNormalUser = true;
      uid = 1000;
      linger = true;
    };
    # The test starts the units many times in seconds; hosts never do.
    systemd.services.nix-cache-prune.unitConfig.StartLimitIntervalSec = 0;
    systemd.user.services.nix-cache-prune.unitConfig.StartLimitIntervalSec = 0;
  };
  testScript = ''
    def populate(base, count):
        pack_dir = f"{base}/tarball-cache-v2/objects/pack"
        machine.succeed(
            f"${pkgs.python3}/bin/python3 -c 'import pathlib; d=pathlib.Path(\"{pack_dir}\"); "
            f"d.mkdir(parents=True, exist_ok=True); "
            f"[(d / f\"p{{i}}.pack\").touch() for i in range({count})]'"
        )

    def populate_alice(count):
        populate("/home/alice/.cache/nix", count)
        machine.succeed("chown -R alice:users /home/alice/.cache")

    def show_root(prop):
        return machine.succeed(f"systemctl show nix-cache-prune.service -p {prop} --value").strip()

    def show_alice(prop):
        return machine.succeed(
            f"systemctl --user -M alice@ show nix-cache-prune.service -p {prop} --value"
        ).strip()

    def start_root():
        machine.succeed("systemctl start nix-cache-prune.service")
        assert show_root("Result") == "success", show_root("Result")

    def start_alice():
        machine.succeed("systemctl --user -M alice@ start nix-cache-prune.service")
        assert show_alice("Result") == "success", show_alice("Result")

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("user@1000.service")

    with subtest("timers are active with a next run set"):
        out_root = machine.succeed("systemctl list-timers nix-cache-prune.timer --no-pager")
        assert "nix-cache-prune.timer" in out_root, out_root
        out_alice = machine.succeed(
            "systemctl --user -M alice@ list-timers nix-cache-prune.timer --no-pager"
        )
        assert "nix-cache-prune.timer" in out_alice, out_alice

    with subtest("missing ~/.cache succeeds without 226/NAMESPACE"):
        machine.succeed("rm -rf /root/.cache /home/alice/.cache")
        start_root()
        start_alice()

    with subtest("2000 packs kept, 2001 packs pruned for root and user"):
        populate("/root/.cache/nix", 2000)
        populate_alice(2000)
        start_root()
        start_alice()
        assert machine.succeed("ls /root/.cache/nix/tarball-cache-v2/objects/pack | wc -l").strip() == "2000"
        assert machine.succeed("ls /home/alice/.cache/nix/tarball-cache-v2/objects/pack | wc -l").strip() == "2000"

        machine.succeed("touch /root/.cache/nix/tarball-cache-v2/objects/pack/extra.pack")
        machine.succeed("touch /home/alice/.cache/nix/tarball-cache-v2/objects/pack/extra.pack")
        machine.succeed("chown alice:users /home/alice/.cache/nix/tarball-cache-v2/objects/pack/extra.pack")
        start_root()
        start_alice()
        machine.fail("test -e /root/.cache/nix/tarball-cache-v2")
        machine.fail("test -e /home/alice/.cache/nix/tarball-cache-v2")

    with subtest("a leftover renamed folder is removed, other names are kept"):
        machine.succeed("mkdir -p /root/.cache/nix/tarball-cache-v2.pruning")
        machine.succeed("touch /root/.cache/nix/tarball-cache-v2.pruning/stale")
        machine.succeed("mkdir -p /root/.cache/nix/tarball-cache-v2.backup")
        machine.succeed("mkdir -p /home/alice/.cache/nix/tarball-cache-v2.pruning")
        machine.succeed("touch /home/alice/.cache/nix/tarball-cache-v2.pruning/stale")
        machine.succeed("chown -R alice:users /home/alice/.cache")
        start_root()
        start_alice()
        machine.fail("test -e /root/.cache/nix/tarball-cache-v2.pruning")
        machine.succeed("test -d /root/.cache/nix/tarball-cache-v2.backup")
        machine.fail("test -e /home/alice/.cache/nix/tarball-cache-v2.pruning")

    with subtest("symlinked tarball-cache-v2 is not followed or removed"):
        # Inside the bound folder: /tmp is private to the unit, so a target there would test nothing.
        populate("/root/.cache/nix/target", 2005)
        machine.succeed("ln -s /root/.cache/nix/target/tarball-cache-v2 /root/.cache/nix/tarball-cache-v2")
        populate("/home/alice/user-target", 2005)
        machine.succeed("chown -R alice:users /home/alice/user-target")
        machine.succeed("ln -s /home/alice/user-target/tarball-cache-v2 /home/alice/.cache/nix/tarball-cache-v2")
        start_root()
        start_alice()
        machine.succeed("test -L /root/.cache/nix/tarball-cache-v2")
        assert machine.succeed("ls /root/.cache/nix/target/tarball-cache-v2/objects/pack | wc -l").strip() == "2005"
        machine.succeed("test -L /home/alice/.cache/nix/tarball-cache-v2")
        assert machine.succeed("ls /home/alice/user-target/tarball-cache-v2/objects/pack | wc -l").strip() == "2005"
        machine.succeed("rm -rf /root/.cache/nix/tarball-cache-v2 /root/.cache/nix/target /home/alice/.cache/nix/tarball-cache-v2 /home/alice/user-target")

    with subtest("a linked objects folder is not counted"):
        machine.succeed("rm -rf /root/.cache/nix && mkdir -p /root/.cache/nix/tarball-cache-v2")
        populate("/root/.cache/nix/target", 2005)
        machine.succeed(
            "ln -s /root/.cache/nix/target/tarball-cache-v2/objects /root/.cache/nix/tarball-cache-v2/objects"
        )
        start_root()
        machine.succeed("test -L /root/.cache/nix/tarball-cache-v2/objects")
        machine.succeed("rm -rf /root/.cache/nix")

    with subtest("sandboxes: root cannot see user cache; user cannot write beside cache"):
        populate("/root/.cache/nix", 2001)
        populate_alice(2001)

        d_root = "/run/systemd/system/nix-cache-prune.service.d"
        machine.succeed(
            f"mkdir -p {d_root} && printf '[Service]\\nExecStartPost=/bin/sh -c \"if test -e /home/alice/.cache/nix/tarball-cache-v2; then exit 99; fi\"\\n' > {d_root}/probe.conf"
        )
        machine.succeed("systemctl daemon-reload")
        start_root()
        machine.fail("test -e /root/.cache/nix/tarball-cache-v2")
        assert machine.succeed("ls /home/alice/.cache/nix/tarball-cache-v2/objects/pack | wc -l").strip() == "2001"
        machine.succeed(f"rm -r {d_root} && systemctl daemon-reload")

        d_alice = "/run/systemd/user/nix-cache-prune.service.d"
        machine.succeed(
            f"mkdir -p {d_alice} && printf '[Service]\\nExecStartPost=/bin/sh -c \"if touch /home/alice/.cache/sandbox-probe 2>/dev/null; then exit 99; fi\"\\n' > {d_alice}/probe.conf"
        )
        machine.succeed("systemctl --user -M alice@ daemon-reload")
        start_alice()
        machine.fail("test -e /home/alice/.cache/nix/tarball-cache-v2")
        machine.fail("test -e /home/alice/.cache/sandbox-probe")
        machine.succeed(f"rm -r {d_alice} && systemctl --user -M alice@ daemon-reload")

    with subtest("timer triggers nix-cache-prune.service"):
        populate("/root/.cache/nix", 2001)
        t_root = "/run/systemd/system/nix-cache-prune.timer.d"
        machine.succeed(
            f"mkdir -p {t_root} && printf '[Timer]\\nOnCalendar=\\nOnActiveSec=1s\\nRandomizedDelaySec=0\\nAccuracySec=100ms\\n' > {t_root}/now.conf"
        )
        machine.succeed("systemctl daemon-reload && systemctl restart nix-cache-prune.timer")
        machine.wait_until_fails("test -e /root/.cache/nix/tarball-cache-v2")
        assert show_root("Result") == "success", show_root("Result")
        machine.succeed(f"rm -r {t_root} && systemctl daemon-reload")
  '';
}
