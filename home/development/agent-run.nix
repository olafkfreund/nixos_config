{ pkgs, lib, ... }:
let
  agyMember = true;
  team = import ../../modules/programs/agent-team.nix;
  agyReviewer = team.roles.reviewer.agy;
  agyReviewerModel = "${agyReviewer.model}-${agyReviewer.effort}";
  sandbox = import ./agent-sandbox-pkgs.nix { inherit pkgs lib; };
  testPath = lib.makeBinPath (with pkgs; [ bash coreutils util-linux procps jq socat gnugrep gnused gawk findutils diffutils git python3 ]);
  herdr-run = pkgs.writeShellApplication {
    name = "herdr-run";
    runtimeInputs = with pkgs; [ jq socat coreutils util-linux procps gawk gnused ];
    text = builtins.readFile ./agent-env.sh + builtins.readFile ./herdr-run.sh;
    checkPhase = ''
      runHook preCheck
      ${pkgs.stdenv.shellDryRun} "$target"
      ${lib.getExe pkgs.shellcheck-minimal} "$target"
      PATH=${testPath}:$PATH bash ${./herdr-run-test.sh} "$target" < /dev/null
      runHook postCheck
    '';
  };
  herdr-team = pkgs.writeShellApplication {
    name = "herdr-team";
    runtimeInputs = with pkgs; [ jq coreutils util-linux procps git gnugrep gnused gawk findutils systemd ];
    text = ''
      agy_member=${lib.boolToString agyMember}
      sink_path=${sandbox.herdr-team-sink}/bin/herdr-team-sink
      review_model=${team.roles.reviewer.codex.model}
      review_effort=${team.roles.reviewer.codex.effort}
      claude_sink=${herdr-team-claude-sink}/bin/herdr-team-claude-sink
      claude_guard=/etc/claude-code/hooks/coder-guard
      claude_review_model=${team.roles.reviewer.claude.model}
      claude_review_effort=${team.roles.reviewer.claude.effort}
      claude_worker_model=${team.roles.worker.claude.model}
      claude_worker_effort=${team.roles.worker.claude.effort}
    '' + builtins.readFile ./herdr-team.sh;
    checkPhase = ''
      runHook preCheck
      ${pkgs.stdenv.shellDryRun} "$target"
      ${lib.getExe pkgs.shellcheck-minimal} --exclude=SC2016 "$target" # jq filters are single-quoted on purpose
      AGY_ACP_MEMBER_PY=${./agy-acp-member.py} PATH=${testPath}:$PATH bash ${./herdr-team-test.sh} "$target" < /dev/null
      runHook postCheck
    '';
  };
  herdr-team-claude-sink = pkgs.writeShellApplication {
    name = "herdr-team-claude-sink";
    runtimeInputs = [ pkgs.python3 ];
    text = ''exec python3 ${./claude-sink.py} "$@"'';
    checkPhase = ''
      runHook preCheck
      ${lib.getExe pkgs.python3} ${./claude-sink-test.py} "$target"
      runHook postCheck
    '';
  };
  agy-acp-member = pkgs.writeShellApplication {
    name = "agy-acp-member";
    runtimeInputs = [ pkgs.python3 ];
    text = ''exec python3 ${./agy-acp-member.py} "$@"'';
    checkPhase = ''
      runHook preCheck
      ${lib.getExe pkgs.python3} ${./agy-acp-member-test.py} "$target"
      runHook postCheck
    '';
  };
  agent-env = pkgs.writeShellApplication {
    name = "agent-env";
    text = builtins.readFile ./agent-env.sh + ''
      args=()
      while IFS= read -r -d "" name; do args+=("$name=''${!name}"); done < <(agent_env_exported)
      exec env -i "''${args[@]}" "$@"
    '';
    checkPhase = ''
      runHook preCheck
      ${pkgs.stdenv.shellDryRun} "$target"
      ${lib.getExe pkgs.shellcheck-minimal} "$target"
      names=$(AGENT_ENV_DECOY=1 NIX_CONFIG='access-tokens = github.com=decoy' HOME=/homeless \
        "$target" ${pkgs.coreutils}/bin/env -0 </dev/null | tr '\0' '\n' | cut -d= -f1)
      if grep -qx AGENT_ENV_DECOY <<<"$names"; then exit 1; fi
      if grep -qx NIX_CONFIG <<<"$names"; then exit 1; fi
      grep -qx HOME <<<"$names" || exit 1
      grep -qx PATH <<<"$names" || exit 1
      code=0; "$target" ${pkgs.bash}/bin/bash -c 'exit 7' </dev/null || code=$?
      [ "$code" = 7 ] || exit 1
      runHook postCheck
    '';
  };
  agy-review = pkgs.writeShellApplication {
    name = "agy-review";
    runtimeInputs = [ pkgs.coreutils pkgs.jq herdr-run agent-env ];
    text = ''
      review_model=${lib.escapeShellArg agyReviewerModel}
    '' + builtins.readFile ./agy-review.sh;
    checkPhase = ''
      runHook preCheck
      ${pkgs.stdenv.shellDryRun} "$target"
      ${lib.getExe pkgs.shellcheck-minimal} "$target" ${./agy-review.test.sh}
      PATH=${testPath}:$PATH bash ${./agy-review.test.sh} "$target" ${lib.escapeShellArg agyReviewerModel} < /dev/null
      runHook postCheck
    '';
  };
in
{
  home.packages = [
    herdr-run
    herdr-team
    herdr-team-claude-sink
    agy-acp-member
    agy-review
    (pkgs.writeShellApplication {
      name = "agent-run";
      runtimeInputs = with pkgs; [ git jq coreutils gnugrep herdr-run ];
      text = builtins.readFile ./agent-run.sh;
    })
    sandbox.agent-review
    sandbox.herdr-team-sink
    agent-env
    sandbox.agent-implement
  ];
}
