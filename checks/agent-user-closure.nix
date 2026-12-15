# No unguarded claude, codex or agy on the owner's side of p620 (#3677), plus fixtures proving the checker.
# Every store path with bin/claude, bin/codex or bin/agy must resolve (realpath) to an allowed executable or to
# the raw binary a guarded copy wraps, and a raw package may be referenced only by its guarded copy.
{ pkgs, nixos }:
let
  inherit (pkgs) lib;
  checker = pkgs.writeText "agent-closure-check.py" ''
    import os, sys
    closure, allowed_file, pairs_file, roots_file = sys.argv[1:5]
    allowed = set(open(allowed_file).read().split())
    pairs = [l.split() for l in open(pairs_file) if l.strip()]  # raw guarded
    paths = open(os.path.join(closure, "store-paths")).read().split()
    refs = {}
    lines = open(os.path.join(closure, "registration")).read().split("\n")
    i = 0
    while i < len(lines) and lines[i]:
        p, n = lines[i], int(lines[i + 4])
        refs[p] = set(lines[i + 5:i + 5 + n])
        i += 5 + n
    # A microVM guest (its toplevel, or its runner, which also holds the guest's closure-info) runs inside its VM,
    # not on the owner's side: walk from the roots and stop there, so only paths the host itself reaches are checked
    # (owner decision 2026-12-14, #3677).
    roots = open(roots_file).read().split()
    seen, todo = set(), list(roots)
    while todo:
        q = todo.pop()
        if q in seen or (q not in roots and ("-nixos-system-" in q or "-microvm-" in q)):
            continue
        seen.add(q)
        todo.extend(refs.get(q, ()))
    paths = [q for q in paths if q in seen]
    refs = {q: r & seen for q, r in refs.items() if q in seen}
    raw_pkgs = {raw for raw, _ in pairs}

    def is_script(f):
        with open(f, "rb") as h:
            return h.read(2) == b"#!"

    raw_exes = set()
    for raw, _ in pairs:
        b = os.path.join(raw, "bin")
        for e in os.listdir(b) if os.path.isdir(b) else []:
            raw_exes.add(os.path.realpath(os.path.join(b, e)))
    bad = []
    clis = ("claude", "codex", "agy")
    for p in paths:
        for cli in clis:
            f = os.path.join(p, "bin", cli)
            if not os.path.lexists(f):
                continue
            r = os.path.realpath(f)
            if r not in allowed and r not in raw_exes:
                bad.append(f"{p}: bin/{cli} resolves to {r}, which is neither allowed nor a guarded copy's raw binary")
        # a copy bundled outside bin/ (an SDK's own claude, say)
        # a raw package's own files are reached only through its guarded copy (referrers are checked below)
        if os.path.isdir(p) and not os.path.islink(p) and p not in raw_pkgs:
            for d, _, files in os.walk(p):
                if d == os.path.join(p, "bin"):
                    continue
                for n in files:
                    f = os.path.join(d, n)
                    # a script finds the CLI on PATH, so it meets the guard; one naming a raw path fails below
                    if n in clis and not os.path.islink(f) and os.access(f, os.X_OK) and not is_script(f) and os.path.realpath(f) not in allowed | raw_exes:
                        bad.append(f"{p}: {f} is an executable {n} outside bin/")
    for raw, guarded in pairs:
        for p in paths:
            if p not in (raw, guarded) and raw in refs.get(p, ()):
                bad.append(f"{p}: references the unguarded {raw}")
    for b in bad:
        print(b)
    sys.exit(1 if bad else 0)
  '';
  pairsOf = guardedPkgs: pkgs.writeText "agent-guard-pairs"
    (lib.concatMapStrings (g: "${g.passthru.unguarded} ${g}\n") guardedPkgs);
  # expect: "pass", or the name a failure must mention
  run = name: { roots, allowed, guardedPkgs, expect ? "pass" }:
    pkgs.runCommand "agent-user-closure-${name}" { nativeBuildInputs = [ pkgs.python3 ]; } ''
      code=0
      python3 -I ${checker} ${pkgs.closureInfo { rootPaths = roots; }} ${allowed} ${pairsOf guardedPkgs} \
        ${pkgs.writeText "agent-closure-roots" (lib.concatMapStrings (r: "${r}\n") roots)} >out || code=$?
      cat out
      ${if expect == "pass" then ''
        [ "$code" = 0 ] || { echo "expected a pass"; exit 1; }
      '' else ''
        [ "$code" = 1 ] || { echo "expected a failure, got exit $code"; exit 1; }
        grep -qF ${lib.escapeShellArg expect} out || { echo "the failure does not name ${expect}"; exit 1; }
      ''}
      touch $out
    '';

  # Fixtures: stub CLIs through the real guard overlay.
  stub = cli: pkgs.writeShellScriptBin cli "echo ${cli}";
  g = import ../overlays/agent-guard.nix pkgs {
    claude-code-native = stub "claude";
    codex = stub "codex";
    customPkgs.antigravity-cli = stub "agy";
  };
  gs = [ g.claude-code-native g.codex g.customPkgs.antigravity-cli ];
  agyWrapper = pkgs.writeShellScriptBin "agy" ''exec ${g.customPkgs.antigravity-cli}/bin/agy "$@"'';
  allowedOf = extra: pkgs.runCommand "fixture-allowed" { } ''
    for f in ${lib.concatMapStringsSep " " (p: "${p}/bin/*") (gs ++ extra)}; do realpath -e "$f"; done >$out
  '';
  homeFile = name: drv: pkgs.linkFarm "home-files-${name}" [{ name = ".local/bin/codex"; path = "${drv}/bin/codex"; }];
  secondCodex = pkgs.writeShellScriptBin "codex" "echo second codex";
  libexecCodex = pkgs.runCommand "libexec-codex" { } ''
    mkdir -p $out/bin $out/libexec
    printf '#!/bin/sh\necho libexec\n' >$out/libexec/codex
    chmod +x $out/libexec/codex
    ln -s ../libexec/codex $out/bin/codex
  '';
  nestedClaude = pkgs.runCommand "nested-claude" { } ''
    mkdir -p $out/lib/sdk
    cp ${pkgs.coreutils}/bin/coreutils $out/lib/sdk/claude # a binary, like an SDK's bundled CLI
  '';
  rawHelper = pkgs.writeShellScriptBin "helper" ''exec ${g.claude-code-native.passthru.unguarded}/bin/claude "$@"'';
  fixture = { roots, expect ? "pass", extra ? [ ] }: run "fixture" {
    inherit roots expect;
    allowed = allowedOf extra;
    guardedPkgs = gs;
  };
  p620 = nixos.config;
  ownerFiles = p620.home-manager.users.olafkfreund.xdg.configFile;
  nixiPlugin = ownerFiles.${lib.findFirst (n: lib.hasPrefix "omarchy/plugins/" n && lib.hasInfix "nixi" n)
    (throw "no Nixi plugin in the owner's xdg.configFile")
    (builtins.attrNames ownerFiles)}.source;
in
# The two p620 checks need the agent user on; the owner turned it off (#3714), so they wait for it (#3737).
lib.optionalAttrs p620.features.agentUser.enable
  {
    # The installed card pins nixi-claude, and its adapter uses nixi-claude and bundles no claude (#3677).
    agent-user-nixi = pkgs.runCommand "agent-user-nixi" { } ''
      node=${nixiPlugin}/bridge/nixi-node
      acp=$(grep -o '/nix/store/[^"]*/bin/claude-agent-acp' "$node" | head -1)
      [ -n "$acp" ] || { echo "nixi-node pins no Claude adapter"; exit 1; }
      grep -q 'CLAUDE_CODE_EXECUTABLE.*${nixos.pkgs.nixi-claude}/bin/claude' "$acp" \
        || { echo "$acp does not set nixi-claude"; exit 1; }
      grep -q "^export CLAUDE_CODE_EXECUTABLE='${nixos.pkgs.nixi-claude}/bin/claude'" "$acp" \
        || { echo "$acp does not force nixi-claude over the bridge's value"; exit 1; }
      found=$(find "''${acp%/bin/claude-agent-acp}" -type f -name claude)
      [ -z "$found" ] || { echo "the adapter bundles: $found"; exit 1; }
      touch $out
    '';

    agent-user-closure = run "p620" {
      roots = [ p620.system.build.toplevel p620.home-manager.users.olafkfreund.home.activationPackage ];
      allowed = p620.features.agentUser.launch.allowed;
      guardedPkgs = with nixos.pkgs; [ claude-code-native codex customPkgs.antigravity-cli ];
    };
  }
  // {
  agent-user-closure-profile-ok = fixture {
    roots = [ (pkgs.buildEnv { name = "guarded-env"; paths = gs; }) agyWrapper ];
    extra = [ agyWrapper ];
  };
  agent-user-closure-raw-ref = fixture { roots = gs ++ [ rawHelper ]; expect = "${rawHelper}"; };
  agent-user-closure-second-cli = fixture { roots = gs ++ [ (homeFile "second" secondCodex) ]; expect = "${secondCodex}"; };
  # a guest's system and runner holding a second codex are exempt; the same codex reached from the host still fails
  # (second-cli)
  agent-user-closure-guest =
    let
      guestSystem = pkgs.runCommand "nixos-system-guest" { } "mkdir $out; ln -s ${secondCodex} $out/sw";
      guestRunner = pkgs.runCommand "microvm-guest-run" { } "mkdir $out; ln -s ${secondCodex} $out/store";
    in
    fixture {
      roots = gs ++ [ (pkgs.runCommand "host-vm" { } "mkdir $out; ln -s ${guestSystem} $out/a; ln -s ${guestRunner} $out/b") ];
    };
  agent-user-closure-nested = fixture { roots = gs ++ [ nestedClaude ]; expect = "${nestedClaude}"; };
  agent-user-closure-libexec = fixture { roots = gs ++ [ (homeFile "libexec" libexecCodex) ]; expect = "${libexecCodex}"; };
}
