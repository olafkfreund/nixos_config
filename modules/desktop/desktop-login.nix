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

  # Names its session, so that the command can tell the one-time login from a later one with the password.
  onceCommand = pkgs.writeShellScript "desktop-login-session" ''
    echo "$XDG_SESSION_ID" > "$XDG_RUNTIME_DIR/desktop-login"
    exec ${sessionCommand}
  '';

  normalConfig = toml.generate "greetd.toml" greetd.settings;
  onceConfig = toml.generate "greetd-once.toml" (lib.recursiveUpdate greetd.settings {
    general.runfile = "/run/desktop-login/greetd.run";
    initial_session = { command = "${onceCommand}"; user = owner; };
  });

  start = pkgs.writeShellScript "greetd-start" ''
    # Full paths, so that greetd gets the PATH of its unit, as without this script.
    dir=/run/desktop-login
    normal() { exec ${lib.getExe greetd.package} --config ${normalConfig}; }

    [ ! -L "$dir" ] && [ "$(${pkgs.coreutils}/bin/stat -c '%F %u %a' "$dir" 2>/dev/null)" = "directory 0 700" ] || normal
    # Out of the way first, so that no later start can use it.
    ${pkgs.coreutils}/bin/mv -fT "$dir/ticket" "$dir/ticket.taken" 2>/dev/null || normal
    [ -f "$dir/ticket.taken" ] && [ ! -L "$dir/ticket.taken" ] || normal
    # The command holds this lock while it runs. 75 is the only answer that means "held".
    rc=0
    ${pkgs.util-linux}/bin/flock -n -E 75 "$dir/ticket.taken" ${pkgs.coreutils}/bin/true || rc=$?
    [ "$rc" = 75 ] || normal
    ${pkgs.coreutils}/bin/rm -f "$dir/greetd.run" || normal
    echo "$INVOCATION_ID" > "$dir/used" || normal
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
    CAT = "${pkgs.coreutils}/bin/cat"
    START = "${start}"
    OWNER = "${toString owner}"
    LEASE = "/run/lock/nixos-deploy.lock"
    DIR = "/run/desktop-login"
    WAIT = 60
    deadline = float("inf")


    def stop(message, code=1):
        print(f"desktop-login: {message}", file=sys.stderr)
        sys.exit(code)


    def run(*command):
        left = max(0.1, min(5, deadline - time.monotonic()))
        return subprocess.run(
            command, check=True, capture_output=True, text=True, timeout=left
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


    def as_owner(*command):
        return run(RUNUSER, "-u", OWNER, "--", *command)


    def runtime_dir():
        return f"/run/user/{pwd.getpwnam(OWNER).pw_uid}"


    def hyprctl(*arguments):
        # Not through env: Hyprland's store path has a "=", which env reads as a variable.
        os.environ["XDG_RUNTIME_DIR"] = runtime_dir()
        return as_owner(HYPRCTL, *arguments)


    def desktops():
        listed = hyprctl("instances", "-j").strip()
        # Without any instance, hyprctl prints only the closing bracket.
        return [] if listed == "]" else json.loads(listed)


    def desktop_answers(instance):
        # The seat's Hyprland is in session.slice; one started from a terminal or over SSH is not.
        try:
            with open(f"/proc/{instance['pid']}/cgroup") as group:
                if "/session.slice/" not in group.read():
                    return False
            return "Hyprland" in hyprctl("-i", instance["instance"], "version")
        except (OSError, subprocess.SubprocessError):
            return False


    def our_session(main_pid):
        for name in seat_sessions():
            found = session(name)
            if found["Class"] != "user" or found["Name"] != OWNER:
                continue
            with open(f"/proc/{found['Leader']}/status") as status:
                if f"PPid:\t{main_pid}\n" in status:
                    return name
        return None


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
        clean_up()
        ticket = os.open(f"{DIR}/ticket.new", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        fcntl.flock(ticket, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return ticket


    def clean_up():
        for name in ("ticket", "ticket.taken", "ticket.new", "used"):
            try:
                os.unlink(f"{DIR}/{name}")
            except FileNotFoundError:
                pass


    def used_by():
        try:
            with open(f"{DIR}/used") as used:
                return used.read().strip()
        except FileNotFoundError:
            return ""


    def look(before, screen, old):
        """One look: what is still missing, or None when the desktop runs."""
        now = greetd()
        if now["InvocationID"] in ("", before["InvocationID"]):
            if our_session(before["MainPID"]):
                stop("somebody logged in at the desktop at the same moment; their session runs")
            return "greetd did not start again"
        if used_by() != now["InvocationID"]:
            if used_by():
                stop("the one-time login ended; the login screen asks for the password")
            return "greetd did not use the ticket"
        others = seat_sessions() - {screen}
        if any(session(name)["Class"] == "greeter" for name in others):
            stop("the desktop did not stay; the login screen asks for the password")
        found = our_session(now["MainPID"])
        if not found:
            return "the session did not start"
        if as_owner(CAT, f"{runtime_dir()}/desktop-login").strip() != found:
            return "the session at the desktop is not the one-time login"
        for instance in desktops():
            if instance["instance"] not in old and desktop_answers(instance):
                return None
        return "Hyprland does not answer"


    def wait_for_desktop(before, screen, old):
        global deadline
        deadline = time.monotonic() + WAIT
        missing = "greetd did not start again"
        while time.monotonic() < deadline:
            time.sleep(0.5)
            try:
                missing = look(before, screen, old)
            except (OSError, KeyError, ValueError, subprocess.SubprocessError):
                continue  # sessions and processes come and go while greetd starts again
            if missing is None:
                return
        stop(f"{missing}. If no desktop runs, the login screen asks for the password.")


    def main():
        if os.geteuid() != 0:
            os.execv("/run/wrappers/bin/sudo", ["sudo", os.path.realpath(sys.argv[0])])
        _lease = take_lease()  # noqa: F841
        before = greetd()
        if START not in before["ExecStart"]:
            stop("greetd does not use desktop-login's start script; nothing changed")
        screen = login_screen()
        old = {instance["instance"] for instance in desktops()}
        # hold: before-ticket
        _ticket = write_ticket()  # noqa: F841
        try:
            # hold: ticket
            if login_screen() != screen:
                stop("the login screen changed meanwhile; nothing changed")
            # Only now can greetd use it.
            os.rename(f"{DIR}/ticket.new", f"{DIR}/ticket")
            # hold: checked
            try:
                run(LOGINCTL, "terminate-session", screen["Id"])
            except subprocess.SubprocessError:
                clean_up()  # before anything else, so that no later start of greetd can use the ticket
                if our_session(before["MainPID"]):
                    stop("somebody logged in at the desktop at the same moment; their session runs")
                raise
            # hold: ended
            wait_for_desktop(before, screen["Id"], old)
            # hold: started
        finally:
            clean_up()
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
