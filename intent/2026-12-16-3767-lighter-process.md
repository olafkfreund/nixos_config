---
status: approved
issue: 3767
author: olafkfreund
---

# Intent: one approval per task, and a host lease instead of the bus guard

## Problem

A 30-day retrospective (2026-11-16 to 2026-12-16; Fable and Codex reviewed
the same data independently) found two parts of our own process that cost
more than they return.

1. **Approval gates.** Every task that is tracked as an issue or touches more
   than one file gets three documents (intent, spec, plan). Each is committed
   as a draft and then approved in its own commit.
   - 643 of 1,753 commits on main (37%) are `docs(intent|spec|plan)` commits,
     and 222 of those are approval-only commits.
   - Artifact files are 40% of all added lines, more than the Nix
     configuration (22%).
   - 59 of 271 owner messages (22%) only approve, 14 of them the single word
     "approved". Memory records 8 blanket pre-approvals of all three gates.
   - The gates needed their own policing tooling: #3360, #3517 to #3521 and
     #3652.

   The gates mostly add delay and typing; they rarely change a decision.
2. **The bus-announce guard.** A PreToolUse hook
   (`modules/programs/claude-code-managed.nix`, about line 532) blocks any
   command whose text matches a deploy, garbage collection, restart or
   reboot pattern until the agent posts to `#agents:freundcloud.org.uk` and
   reruns the command with `AGENT_BUS_ANNOUNCED=1`.
   - Hook blocks are about a third of all session errors (about 240 of 722).
   - 71 of 110 sampled denials (65%) are this guard.
   - It matches text, so prose in commit messages and issue bodies trips it.
     New command forms slip past it (#3047, #3083).
   - Every agent repeats the announce, set-flag and retry sequence by hand.
     Nothing stops two deploys from overlapping, and a killed run leaves no
     record that it ended.

## Proposed outcome

- **O1.** A routine task (not `heavy`) needs one document and one owner
  approval before implementation, not three.
- **O2.** A `heavy` task (security, secrets, deploy or permission changes)
  still gets the separate intent, spec and plan approvals.
- **O3.** CI (`plan-gates.yml`) passes a routine task that has only the one
  approved document. The checks that remain catch a missing approval and
  code changed outside the approved file list.
- **O4.** The managed CLAUDE.md, `AGENTS.md`, the `artifact-workflow` skill
  and the docs all describe the same rule. Plans already approved under the
  old rule still pass CI.
- **O5.** Every disruptive `just` recipe (deploy, gc, update and the others
  the guard names today) takes a per-host lease and posts its start and end
  to the bus without the agent doing it. It refuses with the holder's name
  while another lease on that host is live. A lease left by a killed run
  expires on its own.
- **O6.** An agent running a disruptive `just` recipe is never blocked by
  the bus hook. Prose in commit messages, issue bodies and PR bodies never
  trips it.
- **O7.** p510 still needs the owner's OK before any build or deploy, and the
  checkout and branch guards keep working.

## Affected users and systems

- The owner, and every agent working this repo: Claude Code, Codex and agy.
- Process rules:
  - `/etc/claude-code/CLAUDE.md`, generated from
    `modules/programs/claude-code-managed-claude.md`
  - `AGENTS.md`
  - `home/development/claude-code-skills/artifact-workflow/`
- Plan-gate CI: `.github/workflows/plan-gates.yml`, `scripts/check_plan_evidence.py`
  and its tests.
- Bus guard: `modules/programs/claude-code-managed.nix`,
  `scripts/test-bus-guard.py` and `guard-tests.yml`.
- Deploy and maintenance recipes in `Justfile`.
- The managed config ships to all three hosts. Deploying it on p510 needs the
  owner's OK.

## Constraints

- Must not weaken the p510 build and deploy rule, the shared-checkout and
  branch guards, the coder guard, or the rule that secrets load only at
  runtime.
- Must keep a written record of what the owner approved, and that record must
  be checkable in CI.
- Must not break plans already approved and merged.
- The lease must not wedge a host. A crash or kill must not leave a lock
  without an expiry (#3516 left a stale lock for 12 hours).
- Raw `nixos-rebuild`, `systemctl restart` and `reboot` run outside `just`
  still need some coordination.

## Open questions

1. **Where does the one document live?** Choose one:
   - a single `plan/` file whose top half is the why and the what;
   - the issue body, with only `plan/` committed.
2. **Is a separate approval commit still needed for the one approval?** Or
   is the approval-gated `plan/` commit plus the PR approval enough?
3. **What about raw disruptive commands run outside `just`?** Choose one:
   - the hook keeps blocking them;
   - it only warns and posts to the bus itself;
   - it is removed, and the recipes are the only path.
4. **How long does a lease last?** Proposed: the recipe's runtime plus 15
   minutes, renewed while it runs.
5. **This task itself is `heavy` (deploy and guard changes).** Under today's
   rules it needs all three gates. Do you approve the intent, spec and plan
   one at a time, or pre-approve all three now and keep only the reviews?
