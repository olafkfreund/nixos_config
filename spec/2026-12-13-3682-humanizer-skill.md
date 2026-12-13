---
status: approved
issue: 3682
intent: intent/2026-12-13-3682-humanizer-skill.md
---

# Spec: humanizer skill for Claude, Codex and agy on all hosts

## Design

`home/development/claude-code-skills/default.nix` gets the skill the same way
as obsidian-skills (#3425):

- `humanizerSrc = pkgs.fetchFromGitHub { owner = "blader"; repo = "humanizer";
  rev = "a7d8ee075f06e624024beac0d4485b179a5e16ab"; hash = "sha256-68wIor6AOHc5s49HX4872VFlnTpNkgplGIlDMzSQqjg="; }`.
  This is v5.0.0, MIT.
- The skill is upstream's root `SKILL.md`, with its frontmatter `name: humanizer`.
  A small `runCommand` tree links in only the files a skill uses:
  - `SKILL.md`;
  - `LICENSE`;
  - `agents/openai.yaml`, the Codex skill metadata.

  Upstream's README, tests, scripts and assets stay out of the agents' skill
  folders.
- The new entry `humanizer = { src = humanizerTree; to = everyAgent; };` sits
  in the module's skill set. `everyAgent` writes it to `~/.claude/skills` and
  `~/.agents/skills`, and Codex and agy both read the second.
- Every host that imports `home/development/default.nix` gets it:
  - p620 and razer, through `Users/common/imports.nix`;
  - p510, through `Users/olafkfreund/p510_home.nix`.

  `programs.claude-code-skills.enable` is already true there.

Upstream changes reach the hosts only by bumping `rev` and `hash` here (O3).

## Alternatives rejected

- **`npx skills add` or the plugin marketplace:** these are runtime installs
  outside Nix, with unpinned versions.
- **Linking the whole repo root as the skill folder:** that puts README,
  tests and scripts in every agent's skills list for no benefit.

## Risks

- **A name clash.** The existing plugin skills are `humanize:*`, under a
  different name and plugin namespace. There is no clash with `humanizer`.
- **Behaviour.** v5 can add facts that are not in the draft, according to its
  README. This is a usage caveat for the owner, not a config risk.

## Verification

- O1: build the p620 and p510 home generations. `home-files/.claude/skills/humanizer/SKILL.md`
  and `home-files/.agents/skills/humanizer/SKILL.md` resolve to the pinned
  store source.
- O2: after deploy, a Claude session lists `humanizer` among its skills. On
  Codex and agy, the skill folder exists under `~/.agents/skills`.
- O3: the source is a pinned `fetchFromGitHub` (rev and hash). No runtime
  installer is configured.
