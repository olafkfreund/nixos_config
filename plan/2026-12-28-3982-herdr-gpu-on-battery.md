---
status: approved
issue: 3982
tiers:
  1: "standard — a small power check in one shell script, with a new build-time test for every mode"
  2: "light — one small command and documentation; the build runs shellcheck"
reviewers:
  - codex (plan) # agent-team is on and step 1 is standard
  - codex (diff) # fresh diff review; the manager (Claude Code) implements
files:
  - pkgs/herdr-powertools/default.nix
  - pkgs/herdr-powertools/gpu-on-battery.patch
  - pkgs/herdr-powertools/gpu-on-battery.test.mjs
  - home/development/herdr-app.nix
  - docs/applications/herdr.md
  - plan/2026-12-28-3982-herdr-gpu-on-battery.md
dependencies: []
---

# Plan: Herdr leaves the GPU alone on battery

## Why

While Herdr is the active window, its Machine stats panel runs `nvidia-smi` about every 10 seconds. On razer each run
wakes the RTX 3080, which stays awake for about 10 more seconds, so on battery it hardly sleeps. In a short sample the
laptop drew about 37.6 W with the GPU awake and 30.5 W with it asleep.

## Proposed outcome

- **O1.** While the battery discharges the panel does not run `nvidia-smi`; otherwise it does.
- **O2.** `herdr-gpu auto`, `on` and `off` set this by hand, and `herdr-gpu` alone shows the current mode.
- **O3.** A machine without a battery behaves as before: an NVIDIA GPU is still read. (p620 has an AMD GPU, which this
  panel never showed.)
- **O4.** On razer, on battery with Herdr as the active window, the GPU stays asleep.

## Design

The panel runs one shell script on every machine it shows, on that machine. A patch to the `machine-stats` mod adds a
check before `nvidia-smi`:

1. Read `~/.local/state/herdr-gpu`. `on` always reads the GPU, `off` never does. Anything else, or no file, means auto.
2. In auto, skip the GPU when a system battery reports `Discharging`. Batteries with the scope `Device`, such as a
   wireless mouse, do not count.

The battery's state decides, not the charger's. That also covers charging over USB-C, and a charger too weak to stop the
drain counts as battery. An unknown battery status reads the GPU, as before.

`herdr-gpu` writes that file. It controls only Herdr's reading, not the GPU's power, and it sets the mode for the machine
it runs on.

Rejected: a longer refresh interval (still wakes the GPU every time), hiding the whole panel (loses the CPU, memory, disk
and temperature stats), and reading only when the GPU is already awake (each read then keeps it awake).

Risk: a later upstream version may move the script, and the patch then fails the build instead of passing silently.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 GPU read follows the battery state | build-time test with a fake battery and a fake nvidia-smi, including a charger that disagrees | pre-merge |
| O2 manual modes | build-time test for on and off, and a run of the command for each argument | pre-merge |
| O3 no battery behaves as before | build-time test without a battery | pre-merge |
| O4 GPU sleeps on razer with Herdr active | runtime_suspended_time grows by at least 54000 ms in 60 seconds: on battery, no external monitor, Herdr focused, Machine stats shown, mode auto | post-merge |

## Steps

1. `pkgs/herdr-powertools/`: add `gpu-on-battery.patch` for `packages/machine-stats/mods/machine-stats/parse.js`, and a
   test that runs the patched script with a fake power directory, home and `nvidia-smi` → verify by building the package,
   which also runs the mod's own tests.
   Deps: none
   Traps: the script is a JavaScript template string, so it must not contain a dollar sign followed by a brace.
   Skills: none
2. `home/development/herdr-app.nix`, `docs/applications/herdr.md`: add the `herdr-gpu` command to `home.packages` and
   describe it with the other Power Tools patches → verify by building razer and running the command for each argument.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. Deploy to razer with `just deploy-via-p620 razer`, together with the runtime power fix from #3970.
2. Check that the installed `parse.js` is the patched one, reopen the Herdr window, then check O4 on battery.

## Tests

- Build `herdr-powertools`: the new test and the mod's own tests pass.
- `just test-host razer`: passes.

## Rollback

Revert the PR and redeploy. `~/.local/state/herdr-gpu` can stay; nothing else reads it.

## Deviations

None yet.

## Evidence

- 1: 43c3c9b75
- 1: `nix build .#nixosConfigurations.razer.pkgs.customPkgs.herdr-powertools` → 32 of the mod's own tests and 12 new tests pass
- 2: 43c3c9b75
- 2: `just test-host razer` → exit 0
- O1: `node --test gpu-on-battery.test.mjs` → not read while discharging, also with a charger attached; read when charging or full
- O2: `herdr-gpu` with no argument, off, on, auto and an invalid word → auto, off, on, auto, and usage with exit 2
- O3: `node --test gpu-on-battery.test.mjs` → read without a battery and with only a wireless mouse

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] O3 says p620 shows its GPU, but p620 has an AMD GPU => fixed (plan/2026-12-28-3982-herdr-gpu-on-battery.md)
- codex-plan r1 F2 [blocker] O1 does not say whether battery or charger state decides => fixed (pkgs/herdr-powertools/gpu-on-battery.test.mjs)
- codex-plan r1 F3 O4 has no threshold or conditions => fixed (plan/2026-12-28-3982-herdr-gpu-on-battery.md)
- codex-plan r1 F4 the Linux-only test would fail a Darwin build => fixed (pkgs/herdr-powertools/default.nix)
- codex-plan r1 F5 herdr-gpu could print a mode that is not in effect => fixed (home/development/herdr-app.nix)
- codex-diff r1: 1 finding
- codex-diff r1 F1 the docs do not say the rule is for Linux machines only => fixed (docs/applications/herdr.md)
