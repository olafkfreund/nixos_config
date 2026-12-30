# #4010: `desktop-login` starts the desktop once, never ends a session at the desk, and leaves nothing behind.
# Real greetd, PAM and logind; the login screen, the desktop and hyprctl are stand-ins the test steers.
{ pkgs }:
let
  # /var/lib/desk/session is the desktop. The test takes it away to see a session that cannot start.
  session = pkgs.runCommand "stub-omarchy-session" { } "ln -s /var/lib/desk/session $out";
  # Like the real one, the compositor runs in session.slice and not in the login session's own scope.
  desktop = pkgs.writeShellScript "stub-desktop" ''
    PATH=/run/current-system/sw/bin
    echo "''${1:-once}" >> /var/lib/desk/sessions
    [ "$(cat /var/lib/desk/mode)" = short ] && exit 0
    exec systemd-run --user --quiet --wait --collect --slice=session.slice --unit=stub-compositor ${compositor}
  '';
  compositor = pkgs.writeShellScript "stub-compositor" ''
    PATH=/run/current-system/sw/bin
    mode=$(cat /var/lib/desk/mode)
    mkdir -p "$XDG_RUNTIME_DIR/stub"
    me=$XDG_RUNTIME_DIR/stub/$(date +%s%N)
    echo "$mode $$" > "$me"
    trap 'rm -f "$me"' EXIT
    trap 'exit 0' TERM HUP
    n=0
    while [ ! -e /run/ctl/logout ]; do
      sleep 0.1
      n=$((n + 1))
      [ "$mode" = late ] && [ $n -gt 100 ] && exit 0
    done
    rm -f /run/ctl/logout
  '';
  otherHyprland = pkgs.writeShellScript "other-hyprland" ''
    PATH=/run/current-system/sw/bin
    mkdir -p /run/user/1000/stub
    echo "normal $$" > "/run/user/1000/stub/$1"
    exec sleep infinity
  '';
  # Prints only the closing bracket when there is no instance, as Hyprland 0.57's hyprctl does.
  # Its store path has a "=", as the real one: env read that as a variable (#4010).
  hyprctl = pkgs.writeTextFile {
    name = "hyprland+date=2026-11-04";
    destination = "/bin/hyprctl";
    executable = true;
    text = ''
      #!${pkgs.runtimeShell}
      PATH=/run/current-system/sw/bin
      cd "$XDG_RUNTIME_DIR/stub" 2>/dev/null || { echo "]"; exit 0; }
      if [ "$1" = instances ]; then
        [ -e /run/ctl/hyprctl-fails ] && exit 1
        [ -n "$(ls)" ] || { echo "]"; exit 0; }
        for i in *; do read -r _ pid < "$i"; echo "{\"instance\": \"$i\", \"pid\": $pid}"; done | jq -s .
      else
        grep -q "^normal " "$2" && echo "Hyprland stub"
      fi
    '';
  };

  test = part: cases: pkgs.testers.runNixOSTest {
    name = "desktop-login-${part}";
    nodes.machine = { lib, ... }: {
      imports = [ ../modules/desktop/desktop-login.nix ];
      options.programs.nixarchy.user = lib.mkOption { type = lib.types.str; };
      config = {
        features.desktopLogin = { enable = true; testHolds = true; };
        programs.nixarchy.user = "olaf";
        programs.hyprland.package = lib.makeOverridable (_: hyprctl) { }; # nixpkgs calls .override on it
        environment.systemPackages = [ pkgs.jq ];
        users.users = {
          olaf = { isNormalUser = true; uid = 1000; password = "nixos"; extraGroups = [ "wheel" ]; };
          bob.isNormalUser = true;
        };
        security.sudo.wheelNeedsPassword = false;
        services.greetd = {
          enable = true;
          settings = {
            general = { service = "nixarchy-greetd"; source_profile = false; };
            default_session = {
              user = "greeter";
              service = "nixarchy-greetd-greeter";
              command = "${pkgs.writeShellScript "greeter" ''
              exec ${pkgs.python3}/bin/python3 ${./desktop-login-greeter.py} "$1" "$2"
            ''} olaf ${session} gb";
            };
          };
        };
        security.pam.services = {
          nixarchy-greetd.startSession = true;
          nixarchy-greetd-greeter.startSession = true;
        };
        systemd.tmpfiles.rules = [ "d /run/ctl 0777 root root" "d /var/lib/desk 0777 root root" ];
        # greetd starts many times in a row here.
        systemd.services.greetd = {
          startLimitIntervalSec = lib.mkForce 0;
          # The test can hold a start of greetd before the start script looks for a ticket.
          serviceConfig.ExecStartPre = "${pkgs.writeShellScript "hold-greetd" ''
          while [ -e /run/greetd-waits ]; do /run/current-system/sw/bin/sleep 0.1; done
        ''}";
        };
      };
    };

    testScript = common + cases;
  };

  common = ''
    expected = []
    never_ran = 0  # logins whose desktop could not be started
    before_boot = 0

    def call(user):
        # Without a terminal, so that sudo cannot wait for a password.
        return machine.execute(
            f"systemd-run -q --wait --pipe --uid={user} /run/current-system/sw/bin/desktop-login 2>&1 < /dev/null")

    def ctl(name, text=""):
        machine.succeed(f"printf %s '{text}' > /run/ctl/{name}.new && mv /run/ctl/{name}.new /run/ctl/{name}")

    def mode(name):
        machine.succeed(f"echo {name} > /var/lib/desk/mode")

    def sessions():
        # What the desktop itself saw, and every login PAM opened for the owner in this boot.
        got = machine.succeed("cat /var/lib/desk/sessions").split()
        assert got == expected, f"sessions {got}, expected {expected}"
        opened = int(machine.succeed(
            "journalctl --sync; journalctl -b -o cat"
            " | grep -c 'pam_unix(nixarchy-greetd:session): session opened for user olaf' || true"))
        assert opened == len(expected) - before_boot + never_ran, (
            f"{opened} logins, expected {expected} less {before_boot}, plus {never_ran}")

    def screen_ready():
        # The state names a login screen that still runs, and it holds the seat.
        machine.wait_until_succeeds(
            "read -r s pid < /run/ctl/state && [ $s = waiting ] && kill -0 $pid"
            " && loginctl show-session $(loginctl show-seat seat0 -p ActiveSession --value) | grep -qx Class=greeter",
            timeout=60)

    def invocation():
        return machine.succeed("systemctl show greetd -p InvocationID --value").strip()

    def desk(password, hold="none"):
        ctl("login", f"{password} {hold}")

    def state(name):
        machine.wait_until_succeeds(f"grep -q '^{name} ' /run/ctl/state", timeout=30)

    def password_asked():
        screen_ready()
        desk("wrong")
        state("refused")
        sessions()
        desk("nixos")
        expected.append("desk")
        machine.wait_until_succeeds("ls /run/user/1000/stub | grep -q .", timeout=30)
        sessions()
        logout()

    def logout():
        ctl("logout")
        machine.wait_until_fails("test -e /run/ctl/logout", timeout=30)
        screen_ready()

    def begin(*holds):
        machine.succeed("rm -f /run/hold-* /run/ctl/go; systemctl reset-failed dl 2>/dev/null || true")
        for name in holds:
            machine.succeed(f"touch /run/hold-{name}")
        machine.succeed("systemd-run --unit=dl -p RemainAfterExit=yes /run/current-system/sw/bin/desktop-login")

    def reached(name):
        machine.wait_for_file(f"/run/hold-{name}.reached", timeout=60)

    def go(name):
        machine.succeed(f"rm /run/hold-{name}")

    def ended(code):
        machine.wait_until_succeeds("[ $(systemctl show dl -p ExecMainExitTimestampMonotonic --value) != 0 ]", timeout=120)
        got = machine.succeed("systemctl show dl -p ExecMainStatus --value").strip()
        log = machine.succeed("journalctl -u dl --no-pager -o cat | tail -5")
        machine.succeed("systemctl stop dl; systemctl reset-failed dl 2>/dev/null || true")
        assert got == str(code), f"exit {got}, expected {code}: {log}"
        machine.fail("ls /run/desktop-login/ticket /run/desktop-login/ticket.taken 2>/dev/null | grep .")
        return log

    machine.start()
    machine.wait_for_unit("greetd.service")
    machine.succeed("ln -s ${desktop} /var/lib/desk/session; : > /var/lib/desk/sessions; chmod 666 /var/lib/desk/sessions")
    mode("normal")
    screen_ready()
    before = invocation()
  '';
in
# Four machines, so that nix runs the cases side by side.
pkgs.linkFarm "desktop-login" {
  use = test "use" ''
    with subtest("O5: no sudo, no login"):
        code, out = call("bob")
        assert code != 0, out
        machine.fail("test -e /run/desktop-login")
        assert invocation() == before
        sessions()

    with subtest("O6: a held lease is respected"):
        machine.succeed("echo label=p620 > /run/lock/deploy-hold-1.who; echo label=old > /run/lock/deploy-hold-2.who")
        machine.succeed("systemd-run --unit=deploy-hold-1 flock /run/lock/nixos-deploy.lock /run/current-system/sw/bin/sleep infinity")
        machine.wait_until_fails("flock -n /run/lock/nixos-deploy.lock true")
        code, out = call("olaf")
        assert code == 75 and "label=p620" in out and "label=old" not in out, (code, out)
        assert invocation() == before
        machine.succeed("systemctl stop deploy-hold-1; rm /run/lock/deploy-hold-*.who")
        screen_ready()
        sessions()

    with subtest("O1, O3: one login, then the password is asked for"):
        code, out = call("olaf")
        assert code == 0 and "unlocked" in out, (code, out)
        expected.append("once")
        sessions()
        assert invocation() != before

    with subtest("O2: refused while somebody is logged in"):
        now = invocation()
        code, out = call("olaf")
        assert code == 1 and "is logged in at the desktop" in out, (code, out)
        assert invocation() == now
        sessions()
        logout()
        password_asked()

    with subtest("O2: refused when logind does not answer"):
        now = invocation()
        machine.succeed("systemctl kill -s STOP systemd-logind")
        code, out = machine.execute("/run/current-system/sw/bin/desktop-login 2>&1")
        machine.succeed("systemctl kill -s CONT systemd-logind")
        assert code == 1 and invocation() == now, (code, out)
        screen_ready()
        sessions()

    with subtest("O1: no login when the list of desktops cannot be read"):
        machine.succeed("mkdir -p /run/user/1000/stub; touch /run/ctl/hyprctl-fails")
        now = invocation()
        code, out = call("olaf")
        machine.succeed("rm /run/ctl/hyprctl-fails")
        assert code == 1 and invocation() == now, (code, out)
        sessions()

    with subtest("O3: the password after a reboot"):
        code, out = call("olaf")
        assert code == 0, out
        expected.append("once")
        sessions()
        machine.shutdown()
        before_boot = len(expected)
        machine.start()
        machine.wait_for_unit("greetd.service")
        password_asked()
  '';

  desk = test "desk" ''
    with subtest("O2: a desk session that has been asked for stays"):
        now = invocation()
        begin("checked")
        reached("checked")
        desk("nixos", "scheduled")
        state("scheduled")
        go("checked")
        expected.append("desk")
        assert "their session runs" in ended(1)
        sessions()
        assert invocation() == now
        logout()

    with subtest("O2: a desk session that has just started stays"):
        now = invocation()
        begin("checked")
        reached("checked")
        desk("nixos")
        expected.append("desk")
        machine.wait_until_succeeds("ls /run/user/1000/stub | grep -q .", timeout=30)
        go("checked")
        assert "their session runs" in ended(1)
        sessions()
        assert invocation() == now
        logout()

    with subtest("O2: a login screen that changed meanwhile is left alone"):
        begin("ticket")
        reached("ticket")
        desk("nixos")
        expected.append("desk")
        machine.wait_until_succeeds("ls /run/user/1000/stub | grep -q .", timeout=30)
        go("ticket")
        assert "nothing changed" in ended(1)
        sessions()
        logout()

  '';

  killed = test "killed" ''
    with subtest("O3: greetd starts again before the ticket is armed"):
        begin("ticket")
        reached("ticket")
        machine.succeed("systemctl restart greetd")
        screen_ready()
        go("ticket")
        assert "nothing changed" in ended(1)
        sessions()
        password_asked()

    with subtest("O3: the login screen cannot be ended"):
        begin("checked")
        reached("checked")
        now = invocation()
        machine.succeed("systemctl kill -s STOP systemd-logind")
        go("checked")
        ended(1)
        assert invocation() == now
        machine.succeed("systemctl kill -s CONT systemd-logind; systemctl restart greetd")
        screen_ready()
        sessions()

    with subtest("O3: killed after the login screen ended, before greetd looks for a ticket"):
        machine.succeed("touch /run/greetd-waits")
        begin("ended")
        reached("ended")
        machine.wait_until_succeeds("systemctl show greetd -p SubState --value | grep -qx start-pre", timeout=30)
        machine.succeed("systemctl kill -s KILL dl; systemctl stop dl; systemctl reset-failed dl 2>/dev/null || true")
        machine.succeed("test -e /run/desktop-login/ticket; rm /run/greetd-waits")
        screen_ready()
        sessions()
        password_asked()

    for point in ["before-ticket", "ticket", "checked"]:
        with subtest(f"O3: killed at {point}, and greetd starts again at once"):
            begin(point)
            reached(point)
            machine.succeed("systemctl kill -s KILL dl; systemctl restart greetd")
            machine.succeed("systemctl stop dl; systemctl reset-failed dl 2>/dev/null || true")
            screen_ready()
            sessions()
            password_asked()

    for point in ["started"]:
        with subtest(f"O3: killed at {point}, after the login"):
            begin(point)
            reached(point)
            expected.append("once")
            machine.wait_until_succeeds("ls /run/user/1000/stub | grep -q .", timeout=60)
            machine.succeed("systemctl kill -s KILL dl; systemctl stop dl; systemctl reset-failed dl 2>/dev/null || true")
            sessions()
            logout()
            machine.succeed("systemctl restart greetd")
            password_asked()

    with subtest("O3: a ticket nobody holds is worthless"):
        for make in [
            "touch /run/desktop-login/ticket",
            "echo 99999999999 > /run/desktop-login/ticket",
            "ln -s /run/lock/nixos-deploy.lock /run/desktop-login/ticket",
        ]:
            machine.succeed(f"rm -rf /run/desktop-login; mkdir -m 700 /run/desktop-login; {make}")
            machine.succeed("flock /run/lock/nixos-deploy.lock systemctl restart greetd")
            screen_ready()
            sessions()
        machine.succeed("rm -rf /run/desktop-login")

  '';

  broken = test "broken" ''
    with subtest("O4: the login screen comes back when the desktop cannot start"):
        machine.succeed("rm /var/lib/desk/session")
        begin()
        never_ran += 1
        ended(1)
        sessions()
        machine.succeed("ln -s ${desktop} /var/lib/desk/session")
        password_asked()

    for name in ["short", "late"]:
        with subtest(f"O4: and when the desktop ends by itself, {name}"):
            mode(name)
            begin()
            expected.append("once")
            ended(1)
            mode("normal")
            password_asked()

    with subtest("O1: a desk login after a failed one-time login is no success"):
        mode("short")
        begin("ended")
        reached("ended")
        expected.append("once")
        machine.wait_until_succeeds("test -e /run/desktop-login/used", timeout=30)
        screen_ready()
        mode("normal")
        desk("nixos")
        expected.append("desk")
        machine.wait_until_succeeds("ls /run/user/1000/stub | grep -q .", timeout=30)
        go("ended")
        assert "not the one-time login" in ended(1)
        sessions()
        logout()

    with subtest("O1: only the desktop's own Hyprland counts"):
        # An older one and a new one outside the desktop, and both answer.
        other = "systemd-run --uid=olaf --unit={0} ${otherHyprland} {0}"
        machine.succeed("loginctl enable-linger olaf")
        machine.wait_until_succeeds("test -d /run/user/1000", timeout=30)
        ask = "su - olaf -c 'XDG_RUNTIME_DIR=/run/user/1000 ${hyprctl}/bin/hyprctl -i {} version'"
        machine.succeed(other.format("old"))
        machine.wait_until_succeeds(ask.format("old"), timeout=30)
        mode("mute")
        begin("ended")
        reached("ended")
        machine.succeed(other.format("new"))
        machine.wait_until_succeeds(ask.format("new"), timeout=30)
        go("ended")
        expected.append("once")
        assert "does not answer" in ended(1)
        sessions()
        machine.succeed("systemctl stop old new; rm -f /run/user/1000/stub/old /run/user/1000/stub/new")
        logout()
  '';
}
