---
status: draft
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

- **O1.** On battery the panel does not run `nvidia-smi`; with the charger connected it does.
- **O2.** `herdr-gpu auto`, `on` and `off` set this by hand, and `herdr-gpu` alone shows the current mode.
- **O3.** A machine without a battery, such as p620, still shows its GPU.
- **O4.** On razer, on battery with Herdr as the active window, the GPU stays asleep.

## Design

The panel runs one shell script on every machine it shows, on that machine. A patch to the `machine-stats` mod adds a
check before `nvidia-smi`:

1. Read `~/.local/state/herdr-gpu`. `on` always reads the GPU, `off` never does. Anything else, or no file, means auto.
2. In auto, skip the GPU when a system battery reports `Discharging`. Batteries with the scope `Device`, such as a
   wireless mouse, do not count.

`Discharging` is used rather than the charger's own state, because it also covers charging over USB-C.

`herdr-gpu` writes that file. It controls only Herdr's reading, not the GPU's power, and it sets the mode for the machine
it runs on.

Rejected: a longer refresh interval (still wakes the GPU every time), hiding the whole panel (loses the CPU, memory, disk
and temperature stats), and reading only when the GPU is already awake (each read then keeps it awake).

Risk: a later upstream version may move the script, and the patch then fails the build instead of passing silently.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 GPU read follows the power source | build-time test with a fake battery and a fake nvidia-smi | pre-merge |
| O2 manual modes | build-time test for on and off, and a run of the command for each argument | pre-merge |
| O3 no battery means GPU stats | build-time test without a battery | pre-merge |
| O4 GPU sleeps on razer with Herdr active | runtime_suspended_time over 60 seconds on battery after the deploy | post-merge |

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
2. Reopen the Herdr window if the old panel is still running, then check O4 on battery.

## Tests

- Build `herdr-powertools`: the new test and the mod's own tests pass.
- `just test-host razer`: passes.

## Rollback

Revert the PR and redeploy. `~/.local/state/herdr-gpu` can stay; nothing else reads it.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
