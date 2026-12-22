---
status: approved
issue: 3886
tiers:
  1: "light — two package lists, checked by running az"
  2: "light — one condition on an existing launcher entry, checked by evaluation"
  3: "light — documentation only"
reviewers:
  - codex (diff) # the managed policy asks for a diff review by another provider
files:
  - modules/cloud/packages.nix
  - hosts/p620/nixarchy/apps.nix # a second, plain az would hide the one with extensions
  - home/desktop/com.nix
  - modules/ai/providers/README.md
  - plan/2026-12-22-3886-small-config-fixes.md
dependencies: []
---

# Plan: three small fixes (Azure extensions, Obsidian launcher, AI README)

One PR for issues 3886, 3880 and 3881. Each is a few lines and none depends on another.

## Why

- **3886:** `az` on p620 loads none of its three extensions, because they are installed beside it instead of into it.
- **3880:** p510 shows an Obsidian launcher entry that opens nothing.
- **3881:** the AI provider README teaches shell helpers that do not exist in bash.

## Proposed outcome

- **O1.** On p620, `az version` lists `fzf`, `k8s-extension` and `bastion` under `extensions`.
- **O2.** p510 has no Obsidian launcher entry; p620 and razer keep theirs.
- **O3.** Every command in the README exists.

## Design

- Use nixpkgs' own `azure-cli.withExtensions`. p620 also lists a plain `azure-cli` in its nixarchy package list; two
  packages would then provide `bin/az` and either could win, so the plain one goes. Dropping the extensions instead was
  rejected: the owner wants nothing removed that may be in use.
- Gate the launcher entry on `osConfig.features.programs.obsidian`, as `home/development/productivity.nix` does.
- README: replace the helper examples with the `ai-cli` flags they wrapped, and drop those with no replacement.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the extensions load | the new package's `az extension list` before the merge, `az version` on p620 after | pre-merge |
| O2 the launcher entry follows the app | evaluating the entry on p510 and on p620 | pre-merge |
| O3 the README names real commands | a search for the removed names finds nothing | pre-merge |

## Steps

1. modules/cloud/packages.nix:29 and :85-88, hosts/p620/nixarchy/apps.nix:101: `azure-cli.withExtensions` with the
   three extensions; remove them as separate packages and remove the plain `azure-cli` → verify by building the
   package and running `az extension list`
   Deps: none
   Traps: the package list between the `#@pkgs` markers is edited by a tool; remove only the one line.
   Skills: none
2. home/desktop/com.nix:41: put the `obsidian` entry behind the option → verify by evaluating p510 and p620
   Deps: none
   Traps: evaluate p510 only, do not build it for this check.
   Skills: none
3. modules/ai/providers/README.md:88-145: real commands only → verify by searching for the removed names
   Deps: none
   Traps: none
   Skills: none

## Post-merge

1. Deploy with the batch and run `az version` on p620.

## Tests

`just check-syntax`, `just test-host p620`, and the checks named in the steps.

## Rollback

Revert the commit and deploy.

## Deviations

- The README also promised things `ai-cli` does not do (cost-based choice, switching, Ollama). Those lines are gone;
  the client itself is issue 3891.

## Evidence

- 1: 0662309610
- 2: 0662309610
- 3: 190e955517
- 3: 0662309610
- O1: `<built package>/bin/az version` → `bastion` 1.4.3, `fzf` 1.0.2, `k8s-extension` 1.7.0
- O2: `nix eval ...xdg.desktopEntries --apply 'e: e ? obsidian'` → p510 false, p620 true
- O3: `grep -nE <removed helper names> modules/ai/providers/README.md` → none left

## Review triage

- codex-diff r1: 5 findings
- codex-diff r1 F1 a bare `ai` example was left => fixed (190e955517)
- codex-diff r1 F2 `-p ollama` cannot complete a request => fixed (190e955517)
- codex-diff r1 F3 `--cost-optimize` does nothing => fixed (190e955517)
- codex-diff r1 F4 no provider means highest priority, not the default => fixed (190e955517)
- codex-diff r1 F5 the formatter reflowed the tool-edited app list => fixed (190e955517)
