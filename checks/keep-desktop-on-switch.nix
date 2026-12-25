# Gate for #3951: a switch that changes the desktop's user service leaves it running.
# `restartIfChanged` is p620's real value. Runs in a disposable VM: never on a host.
{ pkgs, restartIfChanged }:
pkgs.testers.runNixOSTest {
  name = "keep-desktop-on-switch";
  nodes.machine = { lib, ... }:
    let
      changed = version: {
        systemd.user.services.omarchy-hyprland = {
          inherit restartIfChanged;
          environment.VERSION = lib.mkForce version;
        };
      };
    in
    {
      users.users.alice = { isNormalUser = true; linger = true; };
      # Like the real one: a packaged unit plus a drop-in from NixOS.
      systemd.packages = [
        (pkgs.writeTextDir "lib/systemd/user/omarchy-hyprland.service" ''
          [Service]
          ExecStart=${pkgs.coreutils}/bin/sleep infinity
        '')
      ];
      systemd.user.services.omarchy-hyprland = {
        overrideStrategy = "asDropin";
        wantedBy = [ "default.target" ];
        environment.VERSION = "1";
      };
      specialisation.first.configuration = changed "2";
      specialisation.second.configuration = changed "3";
    };
  testScript = ''
    unit = "omarchy-hyprland.service"
    user = "systemctl --user --machine=alice@.host"

    def show(name):
        return machine.succeed(f"{user} show {unit} -p {name} --value").strip()

    machine.wait_for_unit("multi-user.target")
    machine.wait_until_succeeds(f"{user} is-active {unit}", timeout=60)
    pid = show("MainPID")
    system = machine.succeed("readlink -f /run/current-system").strip()

    for name, version in [("first", "2"), ("second", "3")]:
        with subtest(f"{name} switch keeps the desktop"):
            output = machine.succeed(f"{system}/specialisation/{name}/bin/switch-to-configuration test 2>&1")
            assert f"VERSION={version}" in show("Environment"), "the switch did not change the service"
            assert show("MainPID") == pid, f"the switch restarted the desktop:\n{output}"
            assert any("NOT restarting" in line and unit in line for line in output.splitlines()), output
  '';
}
