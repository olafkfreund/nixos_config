# VM test for features.agentUser (#3677, plan step 3): what the `agent` user cannot reach, the one
# root action it may start, and that the feature off leaves nothing behind.
{ pkgs }:
let
  owner = "olafkfreund";

  # agenix is not in this test; the module only sets a mode on an existing secret.
  ageStub = { lib, ... }: {
    options.age.secrets = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      default = { };
    };
  };

  # Stands in for nixos-rebuild: records the flake reference and reads the marker at that commit.
  stubSwitch = pkgs.writeShellScript "stub-switch" ''
    set -eu
    ref=''${@: -1}
    rev=''${ref#*rev=}; rev=''${rev%%#*}
    mkdir -p /var/lib/agent-deploy-test
    echo "$ref" >> /var/lib/agent-deploy-test/switched
    ${pkgs.git}/bin/git -c safe.directory='*' -C /etc/nixos show "$rev:marker" > /var/lib/agent-deploy-test/marker
  '';

  # GUI login like a browser: password -> session and CSRF cookie -> REST with the CSRF header.
  # Prints the REST answer; with no credentials it gets no cookie and REST refuses.
  stRest = pkgs.writeShellScript "st-rest" ''
    set -u
    jar=$(mktemp)
    if [ $# -eq 2 ]; then
      ${pkgs.curl}/bin/curl -sS -c "$jar" -u "$1:$2" -o /dev/null http://127.0.0.1:8384/
    else
      ${pkgs.curl}/bin/curl -sS -c "$jar" -o /dev/null http://127.0.0.1:8384/
    fi
    line=$(grep CSRF-Token "$jar" | tail -1)
    name=$(printf '%s' "$line" | awk '{print $6}'); val=$(printf '%s' "$line" | awk '{print $7}')
    ${pkgs.curl}/bin/curl -sS -b "$jar" ''${name:+-H "X-$name: $val"} http://127.0.0.1:8384/rest/system/status
  '';

  base = { ... }: {
    imports = [ ageStub ];
    users.users.${owner} = {
      isNormalUser = true;
      uid = 1000;
      extraGroups = [ "wheel" "docker" ];
    };
    security.sudo = {
      enable = true;
      wheelNeedsPassword = false;
      execWheelOnly = true;
    };
    security.polkit.enable = true;
    services.udisks2.enable = true;
    virtualisation.docker.enable = true;
    services.syncthing = {
      enable = true;
      user = owner;
      group = "users";
      dataDir = "/home/${owner}";
      configDir = "/home/${owner}/.config/syncthing";
      guiAddress = "127.0.0.1:8384";
      guiPasswordFile = "${pkgs.writeText "st-pass" "test-gui-pass"}";
      settings.gui.user = owner;
    };
    environment.systemPackages = with pkgs; [ git socat curl polkit util-linux ];
    virtualisation.memorySize = 2048;
  };
in
pkgs.testers.runNixOSTest {
  name = "agent-user";
  nodes = {
    on = { lib, ... }: {
      imports = [ base ../modules/security/agent-user.nix ];
      features.agentUser = {
        enable = true;
        deploy = {
          source = "/srv/upstream.git";
          host = "vm";
          switchCommand = "${stubSwitch}";
        };
      };
      # A console login, so the probes run inside an active logind session (test only).
      users.users.agent = {
        hashedPassword = lib.mkForce null;
        password = "agentpw";
      };
      systemd.tmpfiles.rules = [ "L+ /etc/nixos - - - - /home/${owner}/.config/nixos" ];
    };
    off = { ... }: {
      imports = [ base ../modules/security/agent-user.nix ];
    };
  };

  testScript = ''
    import shlex

    OWNER = "${owner}"
    H = f"/home/{OWNER}"

    def as_owner(cmd):
        return f"runuser -u {OWNER} -- bash -c {shlex.quote(cmd)}"

    start_all()
    on.wait_for_unit("multi-user.target")
    on.wait_for_unit("docker.service")
    on.wait_for_unit("syncthing.service")

    with subtest("owner fixtures, reachable by the owner"):
        on.succeed(as_owner(f"mkdir -p {H}/Documents {H}/.local/state/llm-index && echo secret > {H}/Documents/note.txt"))
        on.succeed(as_owner(f"echo db > {H}/.local/state/llm-index/private.db && chmod 600 {H}/.local/state/llm-index/private.db"))
        on.succeed(f"chmod 0755 {H}/Documents && systemd-tmpfiles --create")
        assert on.succeed(f"stat -c %a {H}/Documents").strip() == "700", "Documents not 0700"
        on.succeed(as_owner(f"cat {H}/Documents/note.txt {H}/.local/state/llm-index/private.db"))
        on.succeed(as_owner(f"socat UNIX-LISTEN:{H}/owner.sock,fork EXEC:cat >/dev/null 2>&1 &"))
        on.wait_until_succeeds(f"test -S {H}/owner.sock")
        on.succeed(as_owner(f"echo hi | socat - UNIX-CONNECT:{H}/owner.sock"))
        on.succeed(as_owner("docker info >/dev/null"))
        on.wait_until_succeeds(as_owner("${stRest} ${owner} test-gui-pass | grep -q myID"), timeout=90)

    with subtest("agent logs in on a console"):
        on.wait_until_tty_matches("1", "login: ")
        on.send_chars("agent\n")
        on.wait_until_tty_matches("1", "Password: ")
        on.send_chars("agentpw\n")
        on.wait_until_succeeds("loginctl list-sessions --no-legend | grep -w agent")
        sid = on.succeed("loginctl list-sessions --no-legend | awk '$3==\"agent\"{print $1; exit}'").strip()
        props = on.succeed(f"loginctl show-session {sid} -p Active -p Name")
        assert "Active=yes" in props and "Name=agent" in props, props

    n = [0]
    def agent(cmd):
        """Run cmd in agent's console session; return (rc, output)."""
        n[0] += 1
        i = n[0]
        on.send_chars(f"( {cmd} ) > /tmp/a{i}.out 2>&1; echo $? > /tmp/a{i}.rc\n")
        on.wait_for_file(f"/tmp/a{i}.rc")
        return int(on.succeed(f"cat /tmp/a{i}.rc").strip()), on.succeed(f"cat /tmp/a{i}.out")

    def denied(cmd, what):
        rc, out = agent(cmd)
        assert rc != 0, f"agent could {what}: {out}"

    with subtest("as agent, the owner's data and root are out of reach"):
        denied(f"cat {H}/Documents/note.txt", "read Documents")
        denied(f"cat {H}/.local/state/llm-index/private.db", "read private.db")
        denied("sudo -n true", "use sudo")
        denied("curl -s --unix-socket /run/docker.sock http://localhost/info | grep -q ID", "use the Docker socket")
        denied(f"echo hi | socat - UNIX-CONNECT:{H}/owner.sock", "reach the owner socket")
        denied("curl -s http://127.0.0.1:8384/rest/system/status | grep -q myID", "read Syncthing REST without a key")
        denied("${stRest} | grep -q myID", "read Syncthing data through the GUI without a login")
        rc, out = agent("id -Gn")
        assert out.strip() == "agent", f"agent groups: {out}"
        rc, out = agent("env")
        for v in ("GITHUB_API_TOKEN", "NIX_CONFIG", "SSH_AUTH_SOCK"):
            assert v + "=" not in out, f"{v} in agent env"

    with subtest("polkit: NO to everything but starting agent-deploy"):
        def pk(action, *details):
            d = " ".join(f"--detail {k} {v}" for k, v in details)
            rc, out = agent(f"pkcheck --action-id {action} {d} --process $$ --allow-user-interaction")
            return rc
        for action, details in [
            ("org.freedesktop.udisks2.filesystem-mount", []),
            ("org.freedesktop.udisks2.loop-setup", []),
            ("org.freedesktop.login1.power-off", []),
            # Without details the unit and verb are unknown, so the rule answers NO.
            ("org.freedesktop.systemd1.manage-units", []),
        ]:
            rc = pk(action, *details)
            assert rc == 1, f"{action} {details}: pkcheck exit {rc}, want 1 (not authorized, no challenge)"
        # pkcheck --detail is root-only; per-unit answers are checked with real systemctl calls below.

    with subtest("agent-deploy: the fetched main commit, never the working tree"):
        on.succeed("git init -q --bare -b main /srv/upstream.git && chown -R ${owner}:users /srv/upstream.git")
        on.succeed(as_owner(
            "set -e; git config --global user.email t@t; git config --global user.name t; "
            f"mkdir -p {H}/.config && git init -q -b main {H}/.config/nixos && cd {H}/.config/nixos && "
            f"echo A > marker && git add marker && git commit -qm A && git remote add origin /srv/upstream.git && "
            f"git push -q origin main"))
        a = on.succeed(as_owner(f"git -C {H}/.config/nixos rev-parse HEAD")).strip()
        on.succeed(as_owner(
            "set -e; d=$(mktemp -d); git clone -q /srv/upstream.git $d && cd $d && echo B > marker && "
            "git commit -qam B && git push -q origin main"))
        b = on.succeed(as_owner("git -C /srv/upstream.git rev-parse main")).strip()
        on.succeed(as_owner(f"echo WT > {H}/.config/nixos/marker"))
        on.succeed("test ! -e /run/lock/nixos-deploy.lock")
        on.succeed("test \"$(readlink -f /etc/nixos)\" = /home/${owner}/.config/nixos")

        rc, out = agent("systemctl --no-ask-password start agent-deploy.service")
        assert rc == 0, f"agent-deploy failed: {out}\n" + on.succeed("journalctl -u agent-deploy --no-pager | tail -20")
        switched = on.succeed("cat /var/lib/agent-deploy-test/switched").strip()
        assert switched == f"git+file:///etc/nixos?rev={b}#vm", switched
        assert on.succeed("cat /var/lib/agent-deploy-test/marker").strip() == "B"
        assert on.succeed(as_owner(f"git -C {H}/.config/nixos rev-parse HEAD")).strip() == a, "HEAD moved"
        assert on.succeed(f"cat {H}/.config/nixos/marker").strip() == "WT", "working tree touched"
        on.succeed("test -e /run/lock/nixos-deploy.lock")

        on.succeed("systemd-run --unit=hold flock /run/lock/nixos-deploy.lock ${pkgs.coreutils}/bin/sleep 300")
        on.wait_until_succeeds("systemctl is-active hold.service")
        rc, out = agent("systemctl --no-ask-password start agent-deploy.service")
        assert rc != 0, "agent-deploy ran while the lock was held"
        on.succeed("systemctl stop hold.service")
        assert len(on.succeed("cat /var/lib/agent-deploy-test/switched").split()) == 1

        on.succeed("mkdir -p /var/lib/guarded-upgrade && touch /var/lib/guarded-upgrade/drain")
        rc, out = agent("systemctl --no-ask-password start agent-deploy.service")
        assert rc != 0, "agent-deploy ran with a drain marker"
        assert len(on.succeed("cat /var/lib/agent-deploy-test/switched").split()) == 1
        on.succeed("rm /var/lib/guarded-upgrade/drain")

        rc, out = agent("systemctl --no-ask-password restart agent-deploy.service")
        assert rc != 0, "agent could restart agent-deploy"
        rc, out = agent("systemctl --no-ask-password start docker.service")
        assert rc != 0, "agent could start another unit"

    with subtest("off: none of it exists"):
        off.wait_for_unit("multi-user.target")
        off.fail("id agent")
        off.fail("test -e /etc/polkit-1/rules.d/00-agent.rules")
        off.fail("systemctl cat agent-deploy.service")
  '';
}
