# `ssh <host> desktop-login`: start the owner's desktop when only the login screen runs (#4010).
# The design and its reasons: spec/2026-12-30-4010-desktop-login.md.
{ config, lib, pkgs, ... }:
let
  cfg = config.features.desktopLogin;
  inherit (config.services) greetd;
  owner = config.programs.nixarchy.user;
  toml = pkgs.formats.toml { };
  systemd = config.systemd.package;

  # nixarchy has no option for its session command: it is the third word of the greeter's command line.
  greeterWords = lib.splitString " " greetd.settings.default_session.command;
  sessionCommand = if builtins.length greeterWords > 2 then builtins.elemAt greeterWords 2 else "";

  normalConfig = toml.generate "greetd.toml" greetd.settings;
  onceConfig = toml.generate "greetd-once.toml" (lib.recursiveUpdate greetd.settings {
    general.runfile = "/run/desktop-login/greetd.run";
    initial_session = { command = sessionCommand; user = owner; };
  });

  start = pkgs.writeShellScript "greetd-start" ''
    PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.util-linux ]}
    dir=/run/desktop-login
    normal() { exec ${lib.getExe greetd.package} --config ${normalConfig}; }

    [ ! -L "$dir" ] && [ "$(stat -c '%F %u %a' "$dir" 2>/dev/null)" = "directory 0 700" ] || normal
    # Out of the way first, so that no later start can use it.
    mv -fT "$dir/ticket" "$dir/ticket.taken" 2>/dev/null || normal
    [ -f "$dir/ticket.taken" ] && [ ! -L "$dir/ticket.taken" ] || normal
    # The command holds this lock while it runs. 75 is the only answer that means "held".
    rc=0
    flock -n -E 75 "$dir/ticket.taken" true || rc=$?
    [ "$rc" = 75 ] || normal
    rm -f "$dir/greetd.run" || normal
    exec ${lib.getExe greetd.package} --config ${onceConfig}
  '';

  # Python, because it does not pass the lock's file descriptor on to the programs it starts.
  source = ''
    import fcntl
    import glob
    import json
    import os
    import pwd
    import subprocess
    import sys
    import time

    SYSTEMCTL = "${systemd}/bin/systemctl"
    LOGINCTL = "${systemd}/bin/loginctl"
    HYPRCTL = "${config.programs.hyprland.package}/bin/hyprctl"
    RUNUSER = "${pkgs.util-linux}/bin/runuser"
    ENV = "${pkgs.coreutils}/bin/env"
    START = "${start}"
    OWNER = "${toString owner}"
    LEASE = "/run/lock/nixos-deploy.lock"
    DIR = "/run/desktop-login"
    WAIT = 60


    def stop(message, code=1):
        print(f"desktop-login: {message}", file=sys.stderr)
        sys.exit(code)


    def run(*command):
        return subprocess.run(
            command, check=True, capture_output=True, text=True, timeout=5
        ).stdout


    def show(*command):
        lines = run(*command).splitlines()
        return dict(line.split("=", 1) for line in lines if "=" in line)


    def session(name):
        return show(LOGINCTL, "show-session", name)


    def seat_sessions():
        listed = json.loads(run(LOGINCTL, "list-sessions", "--json=short"))
        return {s["session"] for s in listed if s["seat"] == "seat0"}


    def login_screen():
        active = show(LOGINCTL, "show-seat", "seat0")["ActiveSession"]
        if not active:
            stop("no session on seat0, not even the login screen; nothing changed")
        found = session(active)
        wanted = {
            "Class": "greeter",
            "Service": "nixarchy-greetd-greeter",
            "Seat": "seat0",
            "Remote": "no",
        }
        if any(found[key] != value for key, value in wanted.items()):
            stop(f"{found['Name']} is logged in at the desktop; nothing changed")
        if seat_sessions() != {active}:
            stop("another session is on seat0; nothing changed")
        return {key: found[key] for key in ("Id", "Leader", "TimestampMonotonic")}


    def greetd():
        return show(
            SYSTEMCTL, "show", "greetd.service",
            "-p", "InvocationID", "-p", "MainPID", "-p", "ExecStart",
        )


    def hyprctl(*arguments):
        uid = pwd.getpwnam(OWNER).pw_uid
        return run(
            RUNUSER, "-u", OWNER, "--",
            ENV, f"XDG_RUNTIME_DIR=/run/user/{uid}", HYPRCTL, *arguments,
        )


    def desktops():
        try:
            return {i["instance"] for i in json.loads(hyprctl("instances", "-j"))}
        except (subprocess.SubprocessError, ValueError):
            return set()


    def answers(instance):
        try:
            return "Hyprland" in hyprctl("-i", instance, "version")
        except subprocess.SubprocessError:
            return False


    def our_session(main_pid):
        for name in seat_sessions():
            found = session(name)
            if found["Class"] != "user" or found["Name"] != OWNER:
                continue
            with open(f"/proc/{found['Leader']}/status") as status:
                if f"PPid:\t{main_pid}\n" in status:
                    return True
        return False


    def take_lease():
        lease = os.open(LEASE, os.O_RDWR | os.O_CREAT, 0o644)
        try:
            fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            holder = "unknown"
            for path in glob.glob("/run/lock/deploy-hold-*.who"):
                unit = os.path.basename(path).removesuffix(".who")
                if subprocess.run([SYSTEMCTL, "is-active", "--quiet", unit]).returncode:
                    continue
                with open(path) as who:
                    holder = " ".join(who.read().split())
            stop(f"an install holds the lease ({holder}); nothing changed", 75)
        return lease


    def write_ticket():
        os.makedirs(DIR, mode=0o700, exist_ok=True)
        for name in ("ticket", "ticket.taken", "ticket.new"):
            remove(name)
        ticket = os.open(f"{DIR}/ticket.new", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        # Locked before it gets its name, so that no unlocked ticket is ever visible.
        fcntl.flock(ticket, fcntl.LOCK_EX | fcntl.LOCK_NB)
        os.rename(f"{DIR}/ticket.new", f"{DIR}/ticket")
        return ticket


    def remove(name):
        try:
            os.unlink(f"{DIR}/{name}")
        except FileNotFoundError:
            pass


    def wait_for_desktop(before, old_desktops):
        missing = "greetd did not start again"
        for _ in range(WAIT):
            time.sleep(1)
            now = greetd()
            if now["InvocationID"] in ("", before["InvocationID"]):
                if our_session(before["MainPID"]):
                    stop("somebody logged in at the desktop at the same moment; their session runs")
                continue
            if not os.path.exists(f"{DIR}/ticket.taken"):
                missing = "greetd started without the ticket"
                continue
            if not our_session(now["MainPID"]):
                missing = "the session did not start"
                continue
            missing = "Hyprland does not answer"
            if any(answers(i) for i in desktops() - old_desktops):
                return
        stop(f"{missing}. The login screen asks for the password if no desktop runs.")


    def main():
        if os.geteuid() != 0:
            os.execv("/run/wrappers/bin/sudo", ["sudo", os.path.realpath(sys.argv[0])])
        _lease = take_lease()  # noqa: F841
        before = greetd()
        if START not in before["ExecStart"]:
            stop("greetd does not use desktop-login's start script; nothing changed")
        screen = login_screen()
        old_desktops = desktops()
        # hold: before-ticket
        _ticket = write_ticket()  # noqa: F841
        try:
            # hold: ticket
            if login_screen() != screen:
                stop("the login screen changed meanwhile; nothing changed")
            # hold: checked
            subprocess.run([LOGINCTL, "terminate-session", screen["Id"]], timeout=5)
            # hold: ended
            wait_for_desktop(before, old_desktops)
            # hold: started
        finally:
            for name in ("ticket", "ticket.taken"):
                remove(name)
        print("desktop-login: the desktop runs and is unlocked")


    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.SubprocessError) as error:
        stop(f"stopped: {error!r}")
  '';

  holds = [ "before-ticket" "ticket" "checked" "ended" "started" ];
  testSource =
    ''
      import os
      import time


      def hold(name):
          open(f"/run/hold-{name}.reached", "w").close()
          while os.path.exists(f"/run/hold-{name}"):
              time.sleep(0.1)


    '' + builtins.replaceStrings (map (h: "# hold: ${h}\n") holds) (map (h: "hold(\"${h}\")\n") holds) source;

  command = pkgs.writers.writePython3Bin "desktop-login"
    { flakeIgnore = [ "E501" "E402" "F811" "E303" "W391" ]; }
    (if cfg.testHolds then testSource else source);
in
{
  options.features.desktopLogin = {
    enable = lib.mkEnableOption "desktop-login, which starts the owner's desktop over SSH while the login screen runs";
    testHolds = lib.mkOption {
      type = lib.types.bool;
      default = false;
      internal = true;
      description = "Let the VM test hold the command at named points. Never on a real host.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = owner != null && lib.hasSuffix "-omarchy-session" sessionCommand;
        message = "features.desktopLogin: the third word of nixarchy's greeter command is not its session launcher any more.";
      }
      {
        assertion = !config.services.displayManager.autoLogin.enable;
        message = "features.desktopLogin and autologin both replace greetd's start command; use one of them.";
      }
    ];

    environment.systemPackages = [ command ];

    # restartIfChanged stays false (nixpkgs): an install must not end the desktop.
    systemd.services.greetd.serviceConfig = {
      ExecStart = lib.mkForce (toString start);
      Restart = lib.mkForce "always";
    };
  };
}
