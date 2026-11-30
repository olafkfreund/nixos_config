---
status: approved
issue: 3310
spec: spec/2026-11-30-3310-agy-review-status.md
coders:
  1: "codex — implement the managed result contract"
  2: "codex — wire the package and fixture tests into the existing module"
  3: "codex — update the two managed review examples"
reviewers:
  - "agy (plan) — check invocation, result classification and test feasibility"
  - "agy (diff) — verify the packaged behavior against the approved contract"
files:
  - home/development/agy-review.sh
  - home/development/agy-review.test.sh
  - home/development/agent-run.nix
  - home/development/claude-code-skills/second-opinion/SKILL.md
  - plan/2026-11-30-3310-agy-review-status.md
dependencies: []
---

# Reliable managed Agy review results

One command runs normal and specialist Agy reviews with the existing
reviewer model, owner-approved plan mode and subscription login policy.
Stdout carries only a complete, successful review with zero denied
actions. Failures report their cause and retain private diagnostics.
Review remains advice at the artifact approval gates.

## Steps

1. **Implement the result contract.** Add `home/development/agy-review.sh`
   with usage `agy-review [--agent NAME] PROMPT_FILE LOG_DIR`.
   `PROMPT_FILE` is the path to a readable regular file containing the
   assembled review prompt. Check its byte size before reading it into
   the argument to Agy. Reject missing and blank files and files above
   100 KiB. Create a fresh `LOG_DIR` under umask 077
   and refuse an existing path. Capture raw stdout and stderr as
   `result.json` and `stderr.log`.

   Launch through `herdr-run agy timeout --kill-after=5s 11m agent-env agy`.
   Pass the managed reviewer selection, `--mode plan`,
   `--dangerously-skip-permissions`, `--output-format json`, and
   `--print-timeout 10m`. Append the optional `--agent` name before
   `-p` and the supplied reviewer-contract prompt. Close stdin.
   Preserve both logs on failure. Distinguish an outer timeout at
   exit 124, termination by SIGKILL at exit 137, other nonzero exits,
   and a provider status of `DEADLINE_EXCEEDED`.

   Require exactly one JSON object with string status. Accept
   `denied_actions` only when absent, null or an empty array. Reject
   non-array denial fields as malformed. A nonempty denial array
   fails even when the provider reports `SUCCESS` and supplies a
   nonblank response. Require `SUCCESS` and a nonblank string
   response. Treat a missing, null or whitespace-only response as
   empty and an unexpected response type as malformed. On failure,
   return nonzero and emit the reason and log path on stderr with
   empty stdout. Preserve provider diagnostic text in the log.
   Verify with `bash -n home/development/agy-review.sh`.
   Trap. In jq, `//` defaults `false` as well as null. Check types
   before defaulting optional values.
2. **Package and test the command.** In
   `home/development/agent-run.nix:4-18,64-98`, name the existing
   `agent-env` derivation locally and retain its checks and package
   entry. Add `agy-review` as a `writeShellApplication` using coreutils,
   jq, `herdr-run` and `agent-env`. Derive the reviewer selection from
   `modules/programs/agent-team.nix` while preserving the current
   Agy reviewer model and effort. Add it to `home.packages`. Run a
   fixture at `home/development/agy-review.test.sh` in the packaged
   shell syntax and ShellCheck check phase.

   Use a fake Agy with a private HOME and no pane environment.
   Verify normal and specialist success, closed stdin, fixed mode and
   prompt position, filtered API-key and `NIX_CONFIG` decoys, prompt
   cap, and exclusive private logs. Cover nonzero exit, exits 124 and 137,
   provider timeout with process exit zero, provider failure,
   malformed, empty and multiple JSON values, nonblank success with
   denied actions, malformed denial metadata, unexpected response
   types, and empty responses. Assert empty stdout, nonzero exit and
   retained logs for every post-launch failure. Simulate exits 124
   and 137. Have the headless fake Agy inspect `/proc/$PPID/cmdline`
   to check its real parent is `timeout` with `--kill-after=5s 11m`.
   This verifies the packaged wiring without replacing a command
   shadowed by Nix's runtime PATH.
   Trap. `agent-env` filters custom test variables. Select a fake
   case through its prompt or private HOME.
3. **Route the managed skill through the command.** In the Google,
   specialist and Failures sections of
   `home/development/claude-code-skills/second-opinion/SKILL.md`,
   replace both copied headless calls and result predicates.
   Pass the path to the existing prompt file and a fresh child of
   the review's temporary work directory for logs. Document the
   exit status and stdout contract and how to
   quote provider errors from the logs. Preserve parallel review,
   worktree status checks and the reviewer contract.
   Verify both examples use `agy-review` and `git diff --check` passes.
4. **Verify and land the packaged path.** Select the derivation named
   `agy-review` from
   `nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.packages`.
   Build it with `nix build --impure --no-link --print-out-paths --expr`
   against the task worktree. Run its absolute store executable for
   a real read-only review in a disposable tracked worktree. Verify
   its response, zero denials and unchanged git status. Run
   `just check-syntax` and the protected PR checks. Open a PR linking
   the approved artifacts with `Closes #3310`. The tested store
   executable is usable as soon as the package builds.

   Local p620 is the activation scope. Consider activation after the
   PR merges through the normal `main` deployment path. Show the
   configuration diff before a system rebuild and build-test with
   `just test-host p620`.
   Activate through NixOS only when the active-to-candidate diff is
   limited to the approved change and the shared-host agent bus is
   clear. Follow the repository's bus announcement procedure. Verify
   the installed command resolves to the tested package. If the host
   is busy or the diff includes unrelated changes, record the package
   evidence and defer activation to the next normal rebuild.
   Trap. Keep the shared config checkout out of branch work.

## Tests

Run the packaged fixture suite, `git diff --check`, `just check-syntax`,
and one genuine read-only review through the built command. Record the
store executable, fixture outcomes, real review status and any activation
evidence.

## Rollback

Revert the command, package and skill changes together. Apply the revert
through the normal NixOS rebuild or select the previous host generation
if the change was activated.

## Deviations

The build exposed an existing assertion in
`home/development/claude-code-skills/default.nix` that required the two
inline Agy commands removed by Step 3. Update it in the same change to
require the ordinary and specialist `agy-review` examples. The wrapper
selects the existing reviewer model from the team policy. The existing
Codex profile assertion remains in effect.
