# Gate for #3784: nix-gc and nix-generation-cleanup skip, without failing, while the deploy lease
# is held, and do their work once it is free. Runs in a disposable VM: never on a host.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "gc-lease";
  nodes.machine = { ... }: {
    imports = [ ../modules/nix/flake-settings.nix ../modules/storage/garbage-collection.nix ];
    storage.garbageCollection = { enable = true; keepGenerations = 10; };
    virtualisation.writableStore = true;
    # The test starts the units many times in seconds; hosts never do.
    systemd.services.nix-gc.unitConfig.StartLimitIntervalSec = 0;
    systemd.services.nix-generation-cleanup.unitConfig.StartLimitIntervalSec = 0;
  };
  testScript = ''
    lock = "/run/lock/nixos-deploy.lock"
    profile = "/nix/var/nix/profiles/system"
    units = ["nix-generation-cleanup", "nix-gc"]

    def gens():
        return len(machine.succeed(f"nix-env -p {profile} --list-generations").strip().splitlines())

    def fixture():
        # 12 generations of the disposable VM's system profile, the newest current.
        machine.succeed(f"nix-env -p {profile} --delete-generations old")
        for i in range(12):
            machine.succeed(f"nix-env -p {profile} --set $(nix-store --add $(echo gen{i} > /tmp/g; echo /tmp/g))")
        assert gens() >= 12, gens()
        return gens()

    def show(unit, prop):
        return machine.succeed(f"systemctl show {unit} -p {prop} --value").strip()

    machine.wait_for_unit("multi-user.target")

    with subtest("lease held: both units skip, succeed and keep every generation"):
        before = fixture()
        machine.succeed(f"systemd-run --unit=hold ${pkgs.util-linux}/bin/flock {lock} ${pkgs.coreutils}/bin/sleep infinity")
        machine.wait_until_fails(f"flock -n {lock} true")
        # Unrooted: only nix-gc can remove it.
        dead = machine.succeed("nix-store --add $(echo unrooted-3784 > /tmp/u; echo /tmp/u)").strip()
        machine.succeed("rm -f /var/log/nix-gc/summary.log")
        machine.succeed("systemctl start nix-gc.service")
        for u in units:
            assert show(u, "ExecMainStatus") == "75", (u, show(u, "ExecMainStatus"))
            assert show(u, "Result") == "success", (u, show(u, "Result"))
            machine.succeed(f"journalctl -u {u} -b | grep -F 'deploy lease held; skipping this run'")
        assert gens() == before, (gens(), before)
        # A skipped run writes no report (#3812): no stop hook, no file.
        assert show("nix-gc", "ExecStopPost") == "", show("nix-gc", "ExecStopPost")
        machine.fail("test -e /var/log/nix-gc/summary.log")
        machine.succeed(f"nix-store --check-validity {dead}")
        first = show("nix-gc", "InvocationID")

    with subtest("lease free: both units run and the cleanup keeps 10"):
        machine.succeed("systemctl stop hold")
        machine.succeed(f"flock -n {lock} true")
        machine.succeed("systemctl start nix-gc.service")
        for u in units:
            assert show(u, "ExecMainStatus") == "0", (u, show(u, "ExecMainStatus"))
            assert show(u, "Result") == "success", (u, show(u, "Result"))
        assert gens() == 10, gens()
        machine.fail(f"nix-store --check-validity {dead}")
        assert show("nix-gc", "InvocationID") != first

    # #3812: a host enabling the module has no /var/log/nix-gc, and the cleanup must not need it.
    with subtest("no log folder: both units run and make no folder"):
        machine.succeed("rm -rf /var/log/nix-gc")
        fixture()
        machine.succeed("systemctl start nix-gc.service")
        for u in units:
            assert show(u, "ExecMainStatus") == "0", (u, show(u, "ExecMainStatus"))
        assert gens() == 10, gens()
        machine.fail("test -e /var/log/nix-gc")

    with subtest("nix-gc-now: 75 naming the holder, then 0 with the freed line"):
        before = fixture()
        machine.succeed(f"systemd-run --unit=deploy-hold-t ${pkgs.util-linux}/bin/flock {lock} ${pkgs.coreutils}/bin/sleep infinity")
        machine.wait_until_fails(f"flock -n {lock} true")
        machine.succeed("echo 'user=vm agent=test label=t3812' > /run/lock/deploy-hold-t.who")
        rc, out = machine.execute("nix-gc-now 2>&1")
        assert rc == 75 and "label=t3812" in out, (rc, out)
        assert gens() == before, (gens(), before)
        machine.succeed("rm /run/lock/deploy-hold-t.who")
        rc, out = machine.execute("nix-gc-now 2>&1")
        assert rc == 75 and "writes no file" in out, (rc, out)
        machine.succeed("systemctl stop deploy-hold-t")
        machine.succeed(f"flock -n {lock} true")
        rc, out = machine.execute("nix-gc-now 2>&1")
        assert rc == 0 and "freed" in out, (rc, out)
        assert gens() == 10, gens()

    with subtest("nix-gc-now: a failed cleanup fails it"):
        fixture()
        d = "/run/systemd/system/nix-generation-cleanup.service.d"
        machine.succeed(f"mkdir -p {d} && printf '[Service]\\nExecStart=\\nExecStart=/bin/sh -c \"exit 1\"\\n' > {d}/fail.conf")
        machine.succeed("systemctl daemon-reload")
        rc, out = machine.execute("nix-gc-now 2>&1")
        assert rc == 1, (rc, out)
        machine.succeed(f"rm -r {d} && systemctl daemon-reload")

    # #3917: a forgotten /tmp result link must not pin its build for ever.
    with subtest("old /tmp roots are unpinned, every other root still protects"):
        auto = "/nix/var/nix/gcroots/auto"
        def pin(link, path):
            machine.succeed(f"nix-store --add-root {link} -r {path}")
        def age(link):
            machine.succeed(f"e=$(find {auto} -lname {link}); test -L \"$e\" && touch -h -d '11 days ago' \"$e\"")
        roots = {}
        for link in ["/tmp/old-root", "/tmp/again-root", "/root/outside-root"]:
            name = link.split("/")[-1]
            roots[link] = machine.succeed(f"nix-store --add $(echo {name}-3917 > /tmp/{name}.src; echo /tmp/{name}.src)").strip()
            pin(link, roots[link])
            age(link)
        pin("/tmp/again-root", roots["/tmp/again-root"])
        machine.succeed("systemctl start nix-gc.service")
        assert show("nix-gc", "ExecMainStatus") == "0", show("nix-gc", "ExecMainStatus")
        machine.succeed(f"nix-store --check-validity {roots['/tmp/again-root']}")
        machine.succeed(f"nix-store --check-validity {roots['/root/outside-root']}")
        machine.fail(f"nix-store --check-validity {roots['/tmp/old-root']}")
        # The link itself stays, dangling.
        assert machine.succeed("readlink /tmp/old-root").strip() == roots["/tmp/old-root"]

    with subtest("lock error: both units fail, and both skip only on a held lease"):
        machine.succeed(f"rm -f {lock} && mkdir {lock}")
        machine.fail("systemctl start nix-gc.service")
        for u in units:
            assert show(u, "Result") == "exit-code", (u, show(u, "Result"))
        machine.succeed(f"rmdir {lock}")
        # A non-contention flock failure cannot be caused from outside once the open succeeds: check the text.
        for u in units:
            script = machine.succeed(f"systemctl show -p ExecStart --value {u} | sed -E 's/.*path=([^ ;]+).*/\\1/'").strip()
            machine.succeed(f"grep -qF 'flock -n -E 200' {script}")
  '';
}
