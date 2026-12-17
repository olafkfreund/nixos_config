{ config
, lib
, pkgs
, inputs
, ...
}:
let
  inherit (lib) mkIf mkEnableOption;
  cfg = config.programs.claude-code-skills;
  dev = config.features.development;

  reviewSkill = builtins.readFile ./second-opinion/SKILL.md;
  handoffSkill = builtins.readFile ./handoff/SKILL.md;

  agentMcpSkills = "${pkgs.agent-mcp}/lib/node_modules/@olafkfreund/agent-mcp/skills";

  graphifySkill = variant: md: pkgs.runCommand "skill-graphify-${variant}" { } ''
    g=${pkgs.customPkgs.graphify}/${pkgs.python3.sitePackages}/graphify
    test -e $g/${md} && test -d $g/skills/${variant}/references
    mkdir -p $out
    ln -s $g/${md} $out/SKILL.md
    ln -s $g/skills/${variant}/references $out/references
  '';

  # Upstream's own NotebookLM skill ships inside the package. python3.sitePackages
  # rather than a hard-coded python3.14, so a default-Python bump does not
  # silently break the links.
  nlmData = "${pkgs.customPkgs.notebooklm-mcp-cli}/${pkgs.python3.sitePackages}/notebooklm_tools/data";

  # Our notebooklm playbook plus upstream's skill as a supporting reference, not
  # a second skill: as a separate `nlm-skill` its near-identical triggers loaded
  # two overlapping playbooks per request. Linked from the store rather than
  # copied into this repo, so the ~1000-line reference follows the nightly bump.
  notebooklmTree = pkgs.runCommand "skill-notebooklm" { } ''
    cp -r ${./notebooklm} $out
    chmod u+w $out
    ln -s ${nlmData}/SKILL.md $out/reference.md
    ln -s ${nlmData}/references $out/references
  '';

  # Where each agent reads skills; the only place these paths are written.
  # Codex 0.155 and Antigravity 1.2 both read ~/.agents/skills. Nothing
  # installed reads ~/.gemini/skills or Pi's directory -- add a row when one does.
  agentDirs = {
    claude = ".claude/skills";
    agents = ".agents/skills"; # Codex and Antigravity
    codex = ".codex/skills"; # Codex only
  };

  # Third-party (obsidianmd/obsidian-skills, MIT): Obsidian's own syntax skills (#3425).
  obsidianSkills = pkgs.fetchFromGitHub {
    owner = "obsidianmd";
    repo = "obsidian-skills";
    rev = "9c9560a870fd490b0e1a847f2c8401a50e2d931d";
    hash = "sha256-OBqGXILvtpMiwe7ErNVeY71j2FCO2mSwNomu0T+4ngU=";
  };

  # Third-party (blader/humanizer v5.0.0, MIT): prose rewriting skill (#3682). Only the
  # skill's own files; the repo root also holds its README, tests and scripts.
  humanizerSrc = pkgs.fetchFromGitHub {
    owner = "blader";
    repo = "humanizer";
    rev = "a7d8ee075f06e624024beac0d4485b179a5e16ab";
    hash = "sha256-68wIor6AOHc5s49HX4872VFlnTpNkgplGIlDMzSQqjg=";
  };
  humanizerTree = pkgs.runCommand "skill-humanizer" { } ''
    s=${humanizerSrc}
    # one test per line: set -e ignores a failure before the last command of an && chain
    test -e $s/SKILL.md
    test -e $s/LICENSE
    test -e $s/agents/openai.yaml
    mkdir -p $out/agents
    ln -s $s/SKILL.md $s/LICENSE $out/
    ln -s $s/agents/openai.yaml $out/agents/
  '';

  # Every skill written in this repo, and the agents it goes to.
  everyAgent = [ "claude" "agents" ];
  localSkills = lib.genAttrs [ "obsidian-markdown" "obsidian-bases" "json-canvas" ]
    (name: { src = "${obsidianSkills}/plugins/obsidian/skills/${name}"; to = everyAgent; })
  // {
    gog = { src = ./gog; to = everyAgent; };
    humanizer = { src = humanizerTree; to = everyAgent; };
    notebooklm = { src = notebooklmTree; to = everyAgent; };
    artifact-workflow = { src = ./artifact-workflow; to = everyAgent; }; # #1832
    session-note = { src = ./session-note; to = everyAgent; }; # #3769
    dns = { src = ./dns; to = everyAgent; };
    obsidian = { src = ./obsidian; to = everyAgent; };
    "1password" = { src = ./1password; to = everyAgent; };
    nixos-standards = { src = ./nixos-standards; to = everyAgent; };
    fides = { src = ./fides; to = everyAgent; };
    backstage-patterns = { src = ./backstage-patterns; to = everyAgent; };
    linkedin-post = { src = ./linkedin-post; to = everyAgent; };
    reddit-post = { src = ./reddit-post; to = everyAgent; };
    cosmic-ui-design-skill = { src = ./cosmic-ui-design-skill; to = everyAgent; };
    # Third-party (benjitaylor/skills, MIT). Read-only in the store: copy an example out before `npm install`.
    stageshow = {
      src = "${pkgs.fetchFromGitHub {
        owner = "benjitaylor";
        repo = "skills";
        rev = "299140fafd08df55a9c234e610c3f64af3f45531";
        hash = "sha256-23vysV6e5emspdlr4lOfaKc205ZTbFr8SKICwT6hLyY=";
      }}/stageshow";
      to = everyAgent;
    };
    # Its MCP server is configured for Claude and Codex, not Antigravity.
    agent-bus = { src = ./agent-bus; to = [ "claude" "codex" ]; };
    # Every agent (#3316). The #1831 and #2291 risks (reviewers delegating, agents
    # handing work to each other) are covered by agent-mcp: children get no
    # agent-mcp server (no role sets allow_delegate), the depth limit applies, and
    # implement refuses main, protected paths, a detached HEAD and a staged index.
    second-opinion = { src = ./second-opinion; to = everyAgent; };
    handoff = { src = ./handoff; to = everyAgent; };
    # Claude only: the cloud model drafts; it does not review or commit (#1928, #1929).
    ask-ollama-cloud = { src = ./ask-ollama-cloud; to = [ "claude" ]; };
  }
  # Shipped by the package (#3316).
  // lib.optionalAttrs (dev.enable && dev.agentMcp)
    (lib.genAttrs [ "agent-mcp-delegate" "agent-mcp-review" "agent-mcp-configure" ]
      (name: { src = "${agentMcpSkills}/${name}"; to = everyAgent; }));
  # Not here on purpose: parr-run and run-aws-demo describe private
  # infrastructure (this repo is public), and the `skills` CLI owns its own.
in
assert lib.assertMsg
  (lib.hasInfix "run_start" reviewSkill && lib.hasInfix "kind: review" reviewSkill)
  "second-opinion/SKILL.md: reviews go through run_start with kind: review";
assert lib.assertMsg
  (lib.hasInfix "run_start" handoffSkill && lib.hasInfix "kind: implement" handoffSkill)
  "handoff/SKILL.md: handoffs go through run_start with kind: implement";
{
  imports = [ inputs.nix-skills.homeManagerModules.default ];

  options.programs.claude-code-skills = {
    enable = mkEnableOption ''
      Declarative Claude Code skill catalogue (borghei).

      Symlinks selected skill subdirectories from the
      `claude-skills-borghei` flake input into ~/.claude/skills/ so
      Claude Code picks them up on launch. The other ~18 imperatively
      installed skills under that directory (managed via the `skills`
      CLI) are untouched.
    '';
  };

  config = mkIf cfg.enable {
    # Our nix-skills collection (#1958), for three agents at once. Left out:
    # devenv-project overlaps nixarchy's machine-specific `devenv` skill, and
    # nixos-wiki is a snapshot of what the mcp-nixos server searches live.
    # No "antigravity": nix-skills puts "codex" in ~/.agents/skills, which
    # Antigravity reads as well as ~/.gemini/config/skills, so both entries
    # listed every skill twice there.
    programs.nix-skills = {
      enable = true;
      agents = [ "claude" "codex" ];
      skills = [ "nix-language" "nixpkgs-development" "microvm-nix" "home-manager" ];
    };

    home.file = lib.mkMerge ([
      # Vendor link to the borghei/Claude-Skills repo. Bump with:
      #   nix flake update claude-skills-borghei
      # then test-build and deploy.
      {
        ".claude/skills/claude-code-mastery".source =
          "${inputs.claude-skills-borghei}/engineering/claude-code-mastery";
      }
    ] ++ lib.mapAttrsToList
      (name: skill: lib.genAttrs' skill.to (agent:
        lib.nameValuePair "${agentDirs.${agent}}/${name}" {
          source = skill.src;
          # Per-file links inside a real directory: the directories also hold
          # nixarchy's and nix-skills' links, so owning them would fight both.
          recursive = true;
          # Replaces the regular files these skills were before they moved here.
          force = true;
        }))
      localSkills
    ++ [
      (lib.optionalAttrs (dev.enable && dev.graphify) {
        "${agentDirs.claude}/graphify" = { source = graphifySkill "claude" "skill.md"; recursive = true; force = true; };
        "${agentDirs.agents}/graphify" = { source = graphifySkill "agents" "skill-agents.md"; recursive = true; force = true; };
      })
    ]);
  };
}
