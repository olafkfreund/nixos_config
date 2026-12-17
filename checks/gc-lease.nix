# Gate for #3784: nix-gc and nix-generation-cleanup skip, without failing, while the deploy lease
# is held, and do their work once it is free. Runs in a disposable VM: never on a host.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "gc-lease";
  nodes.machine = { ... }: {
    imports = [ ../modules/nix/flake-settings.nix ../modules/storage/garbage-collection.nix ];
    storage.garbageCollection = { enable = true; keepGenerations = 10; };
    virtualisation.writableStore = true;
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
        machine.succeed("systemctl start nix-gc.service")
        for u in units:
            assert show(u, "ExecMainStatus") == "75", (u, show(u, "ExecMainStatus"))
            assert show(u, "Result") == "success", (u, show(u, "Result"))
            machine.succeed(f"journalctl -u {u} -b | grep -F 'deploy lease held; skipping this run'")
        assert gens() == before, (gens(), before)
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
  '';
}
