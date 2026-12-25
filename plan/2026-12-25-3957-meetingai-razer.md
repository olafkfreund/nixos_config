---
status: approved
issue: 3957
tiers:
  1: "standard — moves settings between three host files; evaluation and builds check it"
  2: "light — documentation"
reviewers:
  - codex (plan) # agent-team is on and step 1 is standard
  - codex (diff) # fresh diff review; the manager (Claude Code) implements
files:
  - hosts/common/nixos/omarchy-meetingai.nix
  - hosts/p620/nixos/nixarchy.nix
  - hosts/razer/nixos/nixarchy.nix
  - docs/architecture/desktop.md
  - plan/2026-12-25-3957-meetingai-razer.md
dependencies: []
---

# Plan: nixarchy-meetingai on razer

## Why

Only p620 has the meeting copilot, because only `hosts/p620/nixos/nixarchy.nix` imports
`hosts/common/nixos/omarchy-meetingai.nix`. The owner travels with razer and wants it there too.

## Proposed outcome

- **O1.** razer's system contains the meetingai daemon, plugin, speech model and key bindings.
- **O2.** p620 keeps the same meetingai setup and the same keys.
- **O3.** On razer the daemon runs, the six keys are bound, and the bar widget is on.

## Design

razer imports the shared module p620 already uses. The two key settings that only p620 has now (the fragment
`hypr.meetingai-binds` and the six `external` entries) move into that module, so both hosts get the same keys from one
place.

Checked on 2026-12-25, before any edit:

- razer's system builds with the module added (a trial build through `extendModules`).
- The keys do not collide: none of the six chords is bound on razer.
- `api-deepgram` and `api-ollama` are already readable by the owner on razer. No secret changes.
- razer has 62 GB of memory. Local speech-to-text (Parakeet) runs on the CPU and needs about 1.1 GB while loaded.

What the owner should know:

- **Meetings are not shared between the machines.** Each has its own library, settings and saved provider keys. razer
  starts empty.
- **Finished meetings are exported** to `Documents/Nexus/30 Meetings` on razer, as on p620.
- **Call audio** is transcribed locally by default. Deepgram is only used if chosen in the settings.
- **The microphone on razer is at 0 % volume now.** It has to be turned up before a test call. The deploy does not
  change it.
- **Oma** (voice control) records from the default microphone, which the module does not change. The echo canceller
  adds a second, separate microphone.

Rejected: copying the key settings into razer's file (two lists that can drift apart); sharing the library between
the machines (not asked for, and two daemons on one database is unsafe).

Risks: the echo canceller needs a new login (or a PipeWire restart) before it works; until then the plain microphone
is recorded. Speech-to-text may be slower on the laptop's CPU; a test call shows it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 razer has the daemon, plugin, model and keys | full razer build; the unit and binds file are in it | pre-merge |
| O2 p620 keeps its setup and keys | same set of fragments and keys before and after; the build differs only in their order | pre-merge |
| O3 it runs on razer | service active, `hypr-keys-check` shows no meetingai problem, widget on | post-merge |

## Steps

1. `hosts/common/nixos/omarchy-meetingai.nix`: add `local.omarchy.keys.fragments` and the six `external` entries, and
   correct the header comment about `bindings.lua` (the fragment loads the keys now). Remove them from
   `hosts/p620/nixos/nixarchy.nix` (near line 286). Import the module in `hosts/razer/nixos/nixarchy.nix`.
   → verify by `nix eval` of `local.omarchy.keys` on p620 before and after, and full builds of p620 and razer.
   Deps: none
   Traps: p510 is not built. List order may change on p620; the set must not.
   Skills: none
2. `docs/architecture/desktop.md` lines 164 and 195: Meeting AI keys are on p620 and razer, Govee stays p620 only.
   → verify by reading it next to `repo-keys.json`.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. Preview the switch on razer, then deploy from razer itself: `just deploy-via-p620 razer`. Compare the desktop's
   `MainPID` before and after.
2. On razer, once: `omarchy plugin enable nixarchy.meetingai --section right`.
3. The owner logs out and in when it suits them, for the echo canceller, and turns the microphone up.
4. The owner makes the test call for nixarchy-meetingai #232, #128 and #187 on razer.

## Tests

- `nix build .#nixosConfigurations.{razer,p620}.config.system.build.toplevel`: exit 0.
- `statix check` and `deadnix` on the changed files: no new findings.

## Rollback

Revert the commit and deploy razer. The local library in `~/.local/share/nixarchy-meetingai` stays.

## Deviations

- The module binds twelve keys, not six: the other six are its own defaults, on p620 too, and are not in `external`.
  All twelve are free on razer (`hyprctl binds`, 2026-12-25).

## Evidence

- 1: `nix eval .#nixosConfigurations.p620.config.local.omarchy.keys` → same sorted fragments and external keys as main
- 1: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → exit 0; only the key order moved
- 1: `nix build .#nixosConfigurations.razer.config.system.build.toplevel` → exit 0
- 1: `statix check` and `deadnix --fail` → no findings
- 2: docs/architecture/desktop.md
- O1: `nix build .#nixosConfigurations.razer.config.system.build.toplevel` → has the daemon, binds, echo canceller, model
- O2: `nix eval .#nixosConfigurations.p620.config.local.omarchy.keys` → same set before and after, only the order differs

## Review triage

- codex-plan r1: not obtained (quota_exhausted)
- codex-diff r1: not obtained (quota_exhausted)
