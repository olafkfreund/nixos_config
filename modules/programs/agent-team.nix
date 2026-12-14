# One role map for Claude Code, Codex and agy (#3263).
let
  roles = {
    manager = {
      claude = { model = "opus"; effort = "high"; };
      codex = { model = "gpt-6.2-astra"; effort = "high"; };
      agy = { model = "gemini-4-neon"; effort = "high"; };
    };
    reviewer = {
      claude = { model = "opus"; effort = "medium"; };
      codex = { model = "gpt-6.2-astra"; effort = "medium"; };
      agy = { model = "gemini-4-neon"; effort = "medium"; };
    };
    worker = {
      claude = { model = "sonnet"; effort = "medium"; };
      codex = { model = "gpt-6.2-sol"; effort = "medium"; };
      agy = { model = "gemini-4-hydrogen"; effort = "medium"; };
    };
    explorer = {
      claude = { model = "haiku"; effort = "low"; };
      codex = { model = "gpt-6-luna"; effort = "low"; };
      agy = { model = "gemini-4-hydrogen"; effort = "low"; };
    };
  };
  # Google permits calling the official, unmodified agy CLI from another harness.
  agyTarget = true;
  tiers = builtins.mapAttrs (_: role: if agyTarget then role else builtins.removeAttrs role [ "agy" ]) {
    light = roles.explorer;
    standard = roles.worker;
    heavy = roles.manager;
  };
  # agent-mcp's cheapest-first ladder (#3697): one rung per role pair, cheapest first.
  # agy model names carry the effort, as in home/development/agent-mcp.nix.
  rungPairs = r: {
    claude = { inherit (r.claude) model effort; };
    codex = { inherit (r.codex) model effort; };
  } // (if agyTarget then { agy.model = "${r.agy.model}-${r.agy.effort}"; } else { });
  ladderRoles = [ roles.explorer roles.worker roles.reviewer roles.manager ];
  ladderList = builtins.genList (i: { id = "r${toString i}"; } // rungPairs (builtins.elemAt ladderRoles i))
    (builtins.length ladderRoles);
  # Two rungs with one pair would stall the climb, so refuse them at evaluation.
  distinctPairs = backend:
    let pairs = map (rung: builtins.toJSON rung.${backend}) ladderList;
    in builtins.length pairs == builtins.length (builtins.attrNames (builtins.listToAttrs
      (map (p: { name = p; value = true; }) pairs)));
  ladder =
    assert builtins.all distinctPairs (builtins.attrNames (rungPairs roles.worker));
    ladderList;
  # Who implements and reviews; fills @agent_routing@ in the managed policy.
  routingText =
    if agyTarget then ''
      - Default routing: large mechanical edits → the manager's own worker or
        Codex (`handoff`); small tricky logic → Codex (`handoff`); the rest → the
        manager's own worker; builds, reviews, deploys and commits stay with the
        manager. Plan reviewer: Codex (Claude Code when Codex is the manager).
        Diff reviewer: a provider other than the one that implemented the steps.
        agy runs only when the owner asks for it or a plan's `coders:` or
        `reviewers:` names it.''
    else ''
      - Default routing: large mechanical edits → the manager's own worker or
        Codex (`handoff`); small tricky logic → Codex (`handoff`); the rest → the
        manager's own worker; builds, reviews, deploys and commits stay with the
        manager. Plan reviewer: Codex (Claude Code when Codex is the manager).
        Diff reviewer: whichever of Claude Code and Codex didn't implement the
        steps.'';
  row = name: r:
    "| ${name} | `${r.claude.model}` (${r.claude.effort}) | `${r.codex.model}` (${r.codex.effort}) |"
    + (if r ? agy then " `${r.agy.model}-${r.agy.effort}` |" else "");
in
{
  inherit roles tiers agyTarget routingText ladder;
  limits = { subagents = 4; depth = 1; };
  table = ''
    | Role | Claude Code | Codex | agy |
    | ---- | ----------- | ----- | --- |
    ${row "manager" roles.manager}
    ${row "reviewer" roles.reviewer}
    ${row "worker" roles.worker}
    ${row "explorer" roles.explorer}

    **Worker tiers**

    | Tier | Claude Code | Codex |${if agyTarget then " agy |" else ""}
    | ---- | ----------- | ----- |${if agyTarget then " --- |" else ""}
    ${row "light" tiers.light}
    ${row "standard" tiers.standard}
    ${row "heavy" tiers.heavy}'';
}
