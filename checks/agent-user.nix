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

  # Stub real CLIs (#3677 step 4): each records who ran it, its cwd, its arguments, stdin and the guard flags, then
  # (with STUB_CHILD=1) starts `codex` from PATH, which must meet the guard again.
  stub = cli: pkgs.writeShellScriptBin cli ''
    m=/tmp/marker-${cli}-$(id -un)
    {
      echo "cwd=$PWD"
      echo "owner=''${AGENT_GUARD_OWNER-unset} via=''${AGENT_GUARD_VIA-unset}"
      printf 'arg=[%s]\n' "$@"
      [ -t 0 ] || echo "stdin=$(cat)"
    } >"$m"
    if [ "''${STUB_CHILD:-}" = 1 ]; then
      /run/current-system/sw/bin/codex; echo "child=$?" >>"$m"
    fi
    echo "${cli} ran"
  '';
  stubs = _final: prev: {
    claude-code-native = stub "claude";
    codex = stub "codex";
    customPkgs = (prev.customPkgs or { }) // { antigravity-cli = stub "agy"; };
  };

  testImage = pkgs.dockerTools.buildImage {
    name = "agent-test";
    tag = "1";
    copyToRoot = [ (pkgs.writeScriptBin "hello" "#!${pkgs.busybox}/bin/sh\necho hello from rootless\n") pkgs.busybox ];
  };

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
    environment.systemPackages = with pkgs; [ git socat curl polkit util-linux sqlite python3 ];
    virtualisation.memorySize = 2048;
  };
in
pkgs.testers.runNixOSTest {
  name = "agent-user";
  node.pkgsReadOnly = false; # the nodes add overlays: stub CLIs and the guard
  nodes = {
    on = { config, lib, pkgs, ... }: {
      imports = [ base ../modules/security/agent-user.nix ];
      nixpkgs.overlays = [ stubs ];
      environment.systemPackages = [ pkgs.claude-code-native pkgs.codex pkgs.customPkgs.antigravity-cli ];
      # As Home Manager installs them on p620: the owner's profile comes before the system's.
      users.users.${owner}.packages = with config.features.agentUser.launch; [ (lib.hiPrio wrappers) ownerCmds ];
      environment.etc."agent-test/allowed".source = config.features.agentUser.launch.allowed;
      environment.etc."agent-test/path-check".source = "${config.features.agentUser.launch.pathCheck}/bin/agent-path-check";
      environment.etc."agent-test/nixi-claude".source = "${pkgs.nixi-claude}/bin/claude";
      # An unknown store script shadowing codex fails the path check; Omarchy's dispatcher location passes.
      environment.etc."agent-test/store-codex".source = pkgs.writeShellScript "codex" "exec true";
      environment.etc."agent-test/dispatch".source = pkgs.writeTextFile {
        name = "dispatch";
        destination = "/share/omarchy/agent-dispatch/codex";
        executable = true;
        text = "#!/bin/sh\nexec codex \"$@\"\n";
      };
      # The owner's ~/bin and ~/.cargo/bin are on an interactive PATH, as on p620.
      # A store shim first on PATH that finds the CLI by name, like Omarchy's agent-dispatch.
      programs.bash.interactiveShellInit =
        let
          shim = pkgs.writeTextFile {
            name = "agent-dispatch";
            destination = "/share/omarchy/agent-dispatch/claude";
            executable = true;
            text = ''
              #!${pkgs.runtimeShell}
              d=$(dirname "$0"); PATH=''${PATH//"$d:"/}
              exec claude "$@"
            '';
          };
        in
        ''PATH=$HOME/bin:$HOME/.cargo/bin:${shim}/share/omarchy/agent-dispatch:$PATH'';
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
        initialPassword = "agentpw";
      };
      systemd.tmpfiles.rules = [ "L+ /etc/nixos - - - - /home/${owner}/.config/nixos" ];
    };
    off = { pkgs, ... }: {
      imports = [ base ../modules/security/agent-user.nix ];
      nixpkgs.overlays = [ stubs ];
      environment.systemPackages = [ pkgs.claude-code-native ];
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

    def owner_run(cmd):
        """As the owner in a login shell, from the owner's home; return (rc, output)."""
        sw = "/run/current-system/sw/bin"
        login = f"{sw}/env -i HOME={H} USER={OWNER} LOGNAME={OWNER} TERM=dumb {sw}/setsid -w {sw}/bash -lic"
        return on.execute(as_owner(f"cd {H} && {login} {shlex.quote(cmd)} </dev/null 2>&1"), timeout=120)

    def marker(cli, user):
        return on.succeed(f"cat /tmp/marker-{cli}-{user} 2>/dev/null || echo NONE")

    def clear():
        on.succeed("rm -f /tmp/marker-*")

    with subtest("guard: the owner and root are refused by every route; claude-owner and agent run"):
        for cli in ["claude", "codex", "agy"]:
            store = on.succeed(f"readlink -f /run/current-system/sw/bin/{cli}").strip()
            helper = f"/tmp/helper-{cli}"
            on.succeed(f"printf '#!/bin/sh\\nexec {store} \"$@\"\\n' > {helper}; chmod 755 {helper}")
            for who, run in [("owner", lambda c: on.execute(as_owner(c))), ("root", on.execute)]:
                for route in [f"/run/current-system/sw/bin/{cli}", f"$(type -P {cli})", store, helper]:
                    clear()
                    rc, out = run(f"{route} --version </dev/null 2>&1")
                    assert rc == 126, f"{who} {route}: exit {rc}, want 126: {out}"
                    assert "agent-as" in out and f"{cli}-owner" in out, out
                    assert marker(cli, OWNER if who == "owner" else "root") == "NONE\n", f"{who} {route} ran the real {cli}"
            clear()
            rc, out = owner_run(f"{cli}-owner --version")
            assert rc == 0 and f"{cli} ran" in out, out
            assert "owner=unset via=unset" in marker(cli, OWNER), marker(cli, OWNER)
            clear()
            rc, out = agent(f"{store} --version")
            assert rc == 0 and f"{cli} ran" in out, out
            assert "owner=unset" in marker(cli, "agent"), marker(cli, "agent")

    with subtest("guard: the escape does not reach children, and each start is logged with its route"):
        since = on.succeed("date +%s").strip()
        on.succeed("sleep 1")
        for cmd, via in [("claude-owner", "owner"), ("/etc/agent-test/nixi-claude", "nixi")]:
            clear()
            rc, out = owner_run(f"STUB_CHILD=1 {cmd} hi")
            assert rc == 0, out
            m = marker("claude", OWNER)
            assert "owner=unset via=unset" in m and "child=126" in m, m
            assert marker("codex", OWNER) == "NONE\n", "the child codex ran"
            on.wait_until_succeeds(f"journalctl -t agent-guard --since @{since} | grep -q 'claude allowed euid=1000 .*via={via}'")
        glog = on.succeed(f"journalctl -t agent-guard --since @{since} -o cat")
        assert "codex refused euid=1000" in glog, glog
        assert all("allowed euid=1000" not in l or "via=" in l and not l.endswith("via=") for l in glog.splitlines()), glog

    with subtest("agent-as: identity, directory, name mapping and argument boundaries"):
        on.succeed("install -d -o agent -g users /home/agent/src && runuser -u agent -- git init -q /home/agent/src/nixos_config")
        on.succeed("runuser -u agent -- git -C /home/agent/src/nixos_config remote add origin https://github.com/olafkfreund/nixos_config.git")
        on.succeed(as_owner(f"git init -q {H}/work/any-dir && git -C {H}/work/any-dir remote add origin git@github.com:olafkfreund/nixos_config.git"))
        clear()
        rc, out = owner_run("cd ~/work/any-dir && printf piped | claude '$HOME' \"\" 'two words'")
        assert rc == 0, out
        m = marker("claude", "agent")
        assert "cwd=/home/agent/src/nixos_config" in m, m
        assert "arg=[$HOME]" in m and "arg=[]" in m and "arg=[two words]" in m and "stdin=piped" in m, m
        assert "owner=unset" in m, m
        # a nested owner directory under a 0700 ancestor, with no checkout: the agent starts in its home
        on.succeed(as_owner(f"mkdir -p {H}/private/deep && chmod 700 {H}/private"))
        clear()
        rc, out = owner_run("cd ~/private/deep && codex x")
        assert rc == 0 and "cwd=/home/agent" in marker("codex", "agent"), out + marker("codex", "agent")
        for bad in ["'../x'", "'a b'", "nosuch"]:
            rc, out = owner_run(f"agent-as {bad} true")
            assert rc == 2 and "nixos_config" in out and "claude-owner" in out, f"{bad}: {rc} {out}"
        on.succeed("ln -s /tmp /home/agent/src/escape")
        rc, out = owner_run("agent-as escape true")
        assert rc == 2 and "outside /home/agent/src" in out, out
        rc, out = owner_run("AGENT_GUARD_OWNER=1 agent-as - env")
        assert rc == 0 and "AGENT_GUARD_OWNER" not in out, out
        # step 3's probes, through the wrapper from the owner's session
        for probe in [f"cat {H}/Documents/note.txt", "sudo -n true", f"cat {H}/.local/state/llm-index/private.db"]:
            rc, out = owner_run(f"agent-as - {probe}")
            assert rc != 0, f"through agent-as: {probe}: {out}"

    with subtest("rootless Docker: the agent's own daemon, through the owner's wrapper"):
        on.wait_until_succeeds("systemctl --user -M agent@ is-active docker.service", timeout=120)
        rc, out = owner_run("env")
        assert "DOCKER_HOST" not in out, out
        rc, out = owner_run("agent-as - docker info --format '{{.SecurityOptions}} {{.DockerRootDir}}'")
        assert rc == 0 and "rootless" in out and "/home/agent" in out, out
        rc, out = owner_run("agent-as - docker load -i ${testImage}")
        assert rc == 0, out
        rc, out = owner_run("agent-as - docker run --rm agent-test:1 /bin/hello")
        assert rc == 0 and "hello from rootless" in out, out
        # the owner's rootful daemon still answers the owner, and has no agent images
        out = on.succeed(as_owner("docker images --format '{{.Repository}}'"))
        assert "agent-test" not in out, out

    with subtest("llm-index: public snapshot for the agent, refreshed under a reader"):
        db = f"{H}/.local/state/llm-index/public.db"
        on.succeed(as_owner(f"sqlite3 {db} 'PRAGMA journal_mode=WAL; CREATE TABLE t(v); INSERT INTO t VALUES (1);'"))
        copy = "/home/agent/.local/state/llm-index/public.db"
        on.succeed("systemctl start llm-index-public-snapshot.service")
        on.wait_until_succeeds(f"test -s {copy}")
        assert on.succeed("stat -c '%U:%G %a' /var/lib/llm-index-public").strip() == f"{OWNER}:agent 2750"
        on.fail("ls /var/lib/llm-index-public/private.db* /home/agent/.local/state/llm-index/private.db*")
        # an agent reader keeps the copy open (no transaction) across two refreshes
        on.succeed(f"runuser -u agent -- python3 -c 'import sqlite3,time; c=sqlite3.connect(\"{copy}\"); c.execute(\"select 1\"); time.sleep(40)' >/dev/null 2>&1 &")
        for v in (2, 3):
            on.succeed(as_owner(f"sqlite3 {db} 'INSERT INTO t VALUES ({v});'"))
            on.succeed("systemctl start llm-index-public-snapshot.service")
            on.wait_until_succeeds(f"runuser -u agent -- sqlite3 {copy} 'select max(v) from t' | grep -qx {v}", timeout=60)
        assert on.succeed(f"runuser -u agent -- sqlite3 {copy} 'PRAGMA integrity_check'").strip() == "ok"
        on.fail(as_owner(f"cat {copy}"))

    with subtest("path check: clean passes; ~/.local/share/claude and shadow CLIs fail"):
        on.succeed(as_owner("setsid -w /etc/agent-test/path-check </dev/null"))
        for setup, undo in [
            (f"mkdir -p {H}/.local/share/claude", f"rm -r {H}/.local/share/claude"),
            (f"mkdir -p {H}/bin && printf '#!/bin/sh\\n' > {H}/bin/codex && chmod +x {H}/bin/codex", f"rm {H}/bin/codex"),
            (f"mkdir -p {H}/.cargo/bin && printf '#!/bin/sh\\n' > {H}/.cargo/bin/agy && chmod +x {H}/.cargo/bin/agy", f"rm {H}/.cargo/bin/agy"),
        ]:
            on.succeed(as_owner(setup))
            on.fail(as_owner("setsid -w /etc/agent-test/path-check </dev/null"))
            on.succeed(as_owner(undo))
        on.succeed(as_owner("setsid -w /etc/agent-test/path-check </dev/null"))
        on.succeed(as_owner(f"mkdir -p {H}/bin && ln -sfn /etc/agent-test/store-codex {H}/bin/codex"))
        on.fail(as_owner("setsid -w /etc/agent-test/path-check </dev/null"))
        on.succeed(as_owner(f"ln -sfn /etc/agent-test/dispatch/share/omarchy/agent-dispatch/codex {H}/bin/codex"))
        on.succeed(as_owner("setsid -w /etc/agent-test/path-check </dev/null"))
        on.succeed(as_owner(f"rm {H}/bin/codex"))

    with subtest("off: none of it exists"):
        off.wait_for_unit("multi-user.target")
        off.fail("id agent")
        off.fail("test -e /etc/polkit-1/rules.d/00-agent.rules")
        off.fail("systemctl cat agent-deploy.service")
        off.fail("command -v agent-as || command -v claude-owner")
        off.succeed("runuser -u ${owner} -- claude --version </dev/null | grep -q 'claude ran'")
        off.succeed("test -s /tmp/marker-claude-${owner}")
  '';
}
