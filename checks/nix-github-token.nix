# Gate for #3954: Nix gets the GitHub token from a private file, and NIX_CONFIG only names that file.
# Imports the real module with a stand-in for agenix. The decoy is made at runtime. Disposable VM: never on a host.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "nix-github-token";
  # The module reads hosts/<hostName>/variables.nix, so the node carries a real host's name.
  nodes.p620 = { lib, ... }: {
    imports = [ ../modules/secrets/api-keys.nix ];
    options.age = lib.mkOption { type = lib.types.attrsOf lib.types.anything; };
    config = {
      secrets.apiKeys = { enable = true; enableUserEnvironment = true; };
      nix.settings.experimental-features = [ "nix-command" ];
      users.users.olafkfreund.isNormalUser = true;
      users.users.bob.isNormalUser = true;
      system.activationScripts.agenixChown = {
        deps = [ "users" "groups" ];
        text = ''
          rm -rf /run/agenix
          mkdir -p /run/agenix
          if [ -e /var/lib/decoy ]; then
            install -m 0600 -o olafkfreund -g users /var/lib/decoy /run/agenix/api-github-token
          fi
        '';
      };
    };
  };
  testScript = ''
    conf = "/run/nix-github-token.conf"
    show = f"NIX_CONFIG='!include {conf}' nix config show access-tokens"

    def activate(token):
        if token:
            p620.succeed(f"echo {token} > /var/lib/decoy")
        else:
            p620.succeed("rm -f /var/lib/decoy")
        out = p620.succeed("/run/current-system/activate 2>&1")
        assert not token or token not in out, "the activation printed the token"

    def as_user(user, command):
        return p620.succeed(f"runuser -u {user} -- env -u NIX_CONFIG HOME=/home/{user} {command}").strip()

    def shell_value():
        return as_user("olafkfreund", "bash -ic 'printf %s \"$NIX_CONFIG\"' 2>/dev/null")

    p620.wait_for_unit("multi-user.target")

    with subtest("(g) without the file a shell gets no NIX_CONFIG"):
        assert shell_value() == ""

    activate("decoyone")
    with subtest("(a) only the user and root can read the file"):
        assert p620.succeed(f"stat -c '%a %U' {conf}").strip() == "600 olafkfreund"
        p620.fail("ls /run/nix-github-token.conf.*")

    with subtest("(b) the user and root get the token through Nix, another user does not"):
        assert "github.com=decoyone" in as_user("olafkfreund", f"bash -c \"{show}\"")
        assert "github.com=decoyone" in p620.succeed(show)
        assert "decoyone" not in as_user("bob", f"bash -c \"{show}\"")

    with subtest("(f) a login shell's NIX_CONFIG names the file and holds no token"):
        assert shell_value() == f"!include {conf}", "NIX_CONFIG is not the include line"

    with subtest("(c) a changed secret updates the file"):
        activate("decoytwo")
        assert p620.succeed(f"cat {conf}").strip() == "access-tokens = github.com=decoytwo"

    with subtest("(e) the token is not in the system's store closure"):
        def search(pattern):
            return p620.execute(f"grep -rqsE '{pattern}' $(nix-store -qR /run/current-system)", timeout=300)[0]
        assert search("export NIX_CONFIG=.!include") == 0, "the search does not reach the module's own script"
        assert search("decoy(one|two)") == 1, "the token is in the store, or the search failed"

    with subtest("(d) without the secret the activation still succeeds and the file is gone"):
        activate(None)
        p620.fail(f"test -e {conf}")
  '';
}
