---
status: approved
issue: 3769
intent: intent/2026-12-16-3769-approval-lanes.md
---

# Spec: two approval lanes, one session per batch, and hooks that log instead of failing closed on a timeout

Decided in the intent: when a task's tier is unclear, it takes the heavy
lane; a session covers one batch of work, and a day is the outer limit.

## Design

### 1. The single-file lane (O1, O2)

**The form.** A light or standard task writes one file,
`plan/<slug>.md`. It is the existing plan template plus three sections taken
from the intent and the spec, so nothing a reviewer reads today goes missing:

```markdown
---
status: approved
issue: <n>
lane: single          # new; absent means the three-file lane
tiers:
  1: "standard — …"
files: […]
dependencies: […]
# coders: / reviewers: as today
---

# Plan: <title>

## Problem            # from the intent: what is wrong, no solution
## Proposed outcome   # - **O1.** … numbered from 1, same grammar as an intent
## Design             # the chosen change, alternatives rejected in a line each, risks
## Done when          # one row per O<n>, as today
## Steps / Post-merge / Tests / Rollback / Deviations / Evidence / Review triage
```

There is no `spec:` field and there are no `intent/` or `spec/` files for the
slug. The draft is committed as `docs(plan): draft <slug> (#<n>)` and approved
by one commit, `docs(plan): approve <slug> (#<n>)`. That is the subject the
lock already looks for (`approval_commit`, `scripts/check_plan_evidence.py`
lines 123-132), so locking needs no change.

**Choosing the lane.** The lane follows from the tiers the draft gives its
steps, with the existing rubric (policy lines 61-68 of
`modules/programs/claude-code-managed-claude.md`). Every step light or
standard: single file. Any heavy step: three files. When the tier is unclear
before anything is written, the task starts in the heavy lane with an intent.
A heavy task can drop to the single lane once the intent's review shows it is
not heavy: the owner says so, and the single-file plan cites the intent.
Nothing moves the other way silently: a single-lane plan that gains a heavy
step fails CI (below) and goes back to an intent.

**The check.** `scripts/check_plan_evidence.py`:

- `intent_ids` (lines 348-372) reads the outcome ids from the intent named by
  the spec. Split its `## Proposed outcome` parser into
  `outcome_ids(text)`. For `lane: single`, call it on the plan's own source;
  otherwise keep the spec → intent lookup. A single-lane plan with no
  `## Proposed outcome`, or ids that are not O1..On, fails with the same
  messages as today.
- In `main` (around lines 799-806): when `lane: single`, require
  `## Problem` and `## Design`, refuse a `spec:` field, and refuse a heavy
  entry in `tiers:` with "a heavy step needs the intent, spec and plan lane".
  Any other `lane:` value fails.
- `render` (lines 597-604) links only `[Plan]` for a single-lane plan, so the
  PR-body block does not link two files that do not exist.
- The undeclared-files check already treats `intent/`, `spec/` and `plan/`
  for the slug as the task's own (lines 494-496); nothing changes there.

**Old plans stay valid.** A plan without `lane:` takes exactly today's path.
The new rule cannot reach an approved plan, because none has a `lane:` field.
The single lane applies to issues from 3769 on: a `lane:` field on a plan
with a lower issue number fails, which keeps old branches from switching
lanes after their approvals.

**The policy and the skill.**

- `modules/programs/claude-code-managed-claude.md`:
  - lines 3-31 ("Artifact workflow") gain the two lanes. Light and standard
    tasks: one file, one approval. Heavy tasks (security, secrets, money,
    migration, concurrency, deployment, CI gates, and any task whose tier is
    unclear): intent, spec and plan, as today. The exemption line and
    "never self-approve" are unchanged;
  - line 91 is unchanged: a plan review runs unless every step is `light`
    with a check, and a diff review always runs, so a standard single-lane
    task still gets the Codex or agy plan review;
  - "Intent and spec drafts get no external review" stays.
- `home/development/claude-code-skills/artifact-workflow/SKILL.md`: the
  Stages table and the rules (lines 18-30) describe both lanes, and a
  "Single-file plan template" follows the plan template (line 197). The
  Covered-plans list (lines 80-128) gains the `lane:` rules above.
- `home/development/agent-rules.nix` builds the Codex and agy rules from the
  same two files (lines 24-41). The edit keeps its two markers: the
  "## Claude Code mechanics (Claude Code only)" heading and the sentence "The
  procedure and templates are in the `artifact-workflow` skill. Load it
  before writing any of these files." Either one changing breaks that
  evaluation, which is the intended alarm.

### 2. One session per batch, with a handoff note (O3)

- The policy's Working style section says a session covers one batch of work:
  the tasks the owner started together, until they are merged or handed
  back. When the batch is done, or a day has passed, the session writes a
  handoff note and the owner starts a fresh session from it.
- A new skill, `session-note`, in
  `home/development/claude-code-skills/session-note/SKILL.md`, installed for
  every agent the way `artifact-workflow` is (`default.nix` line 85). It is
  not named `handoff`, which already means "delegate a plan step". It says
  what to write, in this order, at most 60 lines:
  - what merged, with PR numbers;
  - what is open, with each branch, worktree and the next gate (whose
    approval it waits on);
  - runs or watchers still going, by id;
  - decisions the owner made that are not yet in a committed file;
  - traps met that are not yet written back.

  It writes no secret values, no environment and no transcript excerpts.
- Where the note lives: `~/.local/state/session-notes/<repo>/<YYYY-MM-DD-HHMM>.md`,
  where `<repo>` is the basename of the git top level. It stays local and is
  never committed, because it names private paths and hosts.
- The existing `startup|resume` SessionStart hook
  (`modules/programs/claude-code-managed.nix` lines 819-823) gains a
  second command, `session-note latest "$CLAUDE_PROJECT_DIR"`. When a note
  newer than seven days exists for the repo, it prints one line with the
  note's path, and otherwise nothing. Its timeout is 5 s, and it fails open:
  a missing note must never stop a session.
- No hook counts a session's age or compactions. The outer limit of a day is
  policy, which the note makes cheap to follow.

### 3. Hook blocks are logged, and only guards on the fail-open list let a timeout through (O4)

**What blocks today.** Five shell guards are installed with `timeout = 5`
and `onFailure = "block"`, so a slow start on a loaded host denies the command
("timed out; blocking because onFailure is block"):

- in `guardOn` (`claude-code-managed.nix` lines 681-692): the bus-announce
  guard, the shared-checkout guard and the p510 deploy guard;
- the context-mode adapter (lines 696-710);
- for workers, the coder guard (`coderGuardScript`, lines 414-424, also the
  Codex and agy adapters). It does not go through `guardOn`, and the plan
  confirms its timeout and `onFailure` before wrapping it.

The fleet-guard plugin (`pkgs/claude-code-mods/fleet-guard`) runs in-process
and has no timeout.

**One wrapper.** A new `hook-log` script (`modules/programs/hook-log.sh`,
written with `writeShellScript` like its neighbours) runs a guard as
`hook-log <name> <mode> <guard>`, where `<mode>` is `closed` or `open`:

- It passes the payload to the guard under `timeout 8`. The guard keeps its
  exit status: 0 is allow, and 2 is deny with stderr passed through.
- A deny (exit 2) is logged and returned as a deny.
- A timeout (124), or any other status, is logged. In `closed` mode it is
  returned as a deny, with stderr `guard <name> timed out; blocked`. In
  `open` mode it is returned as an allow, with one stderr line saying the
  command ran unchecked.
- The hook's own `timeout` goes from 5 to 10, so the wrapper decides at 8 s
  and Claude Code's `onFailure = "block"` covers only the wrapper itself
  failing.

**Which guards stay closed.**

| Guard | Mode | Why |
|---|---|---|
| p510 deploy guard | closed | destructive: a bad switch takes the media server down |
| shared-checkout guard | closed | destructive: a switch in `~/.config/nixos` moves the owner's checkout |
| context-mode adapter | closed | it runs every host guard and the run-root check for `ctx_*` |
| coder guard (workers, Codex, agy) | closed | stops workers from committing, deploying and reading secrets |
| bus-announce guard | **open** | by its own comment (lines 532-552), "a prompt, not a wall" |

**The log.**

- Where: `${XDG_STATE_HOME:-$HOME/.local/state}/claude-hooks/blocks.jsonl`,
  appended under `flock`, mode 0600.
- One JSON object per line, written with `jq -nc`:
  `{ts, host, hook, mode, outcome: "deny"|"timeout"|"error", exit, ms, program, cmd_sha256, reason, project}`.
  - `program` is the command's first word;
  - `cmd_sha256` is a hash of the full command, which lets repeats be
    counted without storing the command;
  - `reason` is the guard's first stderr line, cut to 160 characters, with
    token shapes replaced by `[redacted]`. The shapes are `gh[pousr]_…`,
    `github_pat_…`, `sk-…`, `xox[abp]-…`, any run of 32 or more base64 or
    hex characters, and `NAME=value` where the name contains `TOKEN`,
    `SECRET`, `KEY`, `PASS` or `AUTH`;
  - `project` is the basename of `CLAUDE_PROJECT_DIR`.
- The command text and the environment are never written.
- The wrapper never fails a command because logging failed: an append error
  is ignored.

### 4. The one-week review (O5)

- `hook-log report [--since 7d]` prints counts by hook, outcome and reason,
  and the ten commands most often blocked by repeat count. It reads only the
  log.
- O5 is a post-merge outcome. Seven days after the deploy to p620 and razer,
  the manager runs the report on both hosts. Each rule that blocked a command
  the owner wanted gets a row in the issue: fix, remove, or keep, with the
  reason. The owner decides each row, and the fixes are a follow-up change
  under the lanes above.
- **The context-mode contradiction is fixed in this change, not after the
  week**, because it is known now. context-mode denies a large `Read` and
  says to use `ctx_execute` with `file` set. `ctx-guard-adapter.sh`
  (lines 21-30) refuses any `ctx_execute` that has a `file`, and any language
  but shell. The adapter will accept `file` when the path resolves inside the
  run root (it already resolves the run root, line 52). The shell-only rule
  stays: it is what lets the host guards check each unit. The managed rules
  say so in one line, so an agent stops trying Python.

## Alternatives rejected

- **Drop the intent gate for every task.** That loses the design review
  where it pays for itself: secrets, migrations, deployment and CI gates.
- **Two files (intent plus plan) for the light lane.** That keeps half the
  fixed cost for no extra review. The plan already restates the problem and
  the outcomes.
- **Choose the lane by changed lines or file count.** Size is not risk. The
  tier rubric already grades risk first, and reusing it means one rubric,
  not two.
- **`onFailure` removed (fail open) for every guard.** That would let a
  p510 switch or a checkout change through on a slow start, which is
  exactly what those guards exist to stop.
- **Raise the timeouts only.** That hides the slowness and leaves no record of
  which rule blocks what. The week of data in O5 would not exist.
- **A hook that ends sessions after a day or N compactions.** It cuts the
  owner off mid-task. The note makes the fresh start cheap, which is what
  the policy needs.
- **Commit the session note in the repo.** The note names private paths and
  hosts, and nixarchy's agent bus is public. A local state file is enough for
  one owner across sessions.

## Risks

- **A task wrongly tiered as standard skips its design review.** The plan review
  by the other provider still runs, and a heavy tier fails CI in the single
  lane. The owner sees `lane: single` in the draft and can send it back.
- **A slow bus-announce guard lets a disruptive command through unchecked.**
  The stderr line and the log record it, and the deploy guards that matter
  for p510 and the owner's checkout stay closed.
- **The redaction misses a secret shape in a guard's reason line.** The
  command itself is never stored, and only our own guards' first stderr line
  is. They print the refused subcommand, not values. The file is mode 0600.
- **The agent-rules markers change**, so Codex and agy get a stale policy or
  evaluation fails. The assert in `agent-rules.nix` fails loudly. The plan
  edits around the markers, not through them.
- **Hosts:** the deploy reaches p620 and razer, which need the runner queue
  checked and a bus announcement. p510 is not deployed without the owner's
  OK.

## Verification

- O1: `python3 -I scripts/test_check_plan_evidence.py` with new cases:
  - a single-lane plan with its own outcomes, Done when and evidence passes;
  - one with a heavy tier fails;
  - one with a `spec:` field fails;
  - one with no `## Proposed outcome` fails;
  - an existing three-file plan fixture is unchanged;
  - `--pr-body` on a single-lane plan links only the plan.

  Red: each new failing case is run against the unmodified script first
  and must pass there (wrongly), which shows the check could see nothing
  before.
- O2:
  - `nix eval .#nixosConfigurations.p620.config.environment.etc."claude-code/CLAUDE.md".text`
    contains the two lanes and still contains the diff-review rule;
  - the agent-rules text built for Codex contains the same lanes;
  - a heavy-tier fixture fails `check_plan_evidence.py`.
- O3:
  - the `session-note` skill is listed in `~/.claude/skills` after a
    `nix build` of the home configuration;
  - `session-note latest` prints a path with a note four days old, nothing
    with one eight days old, and nothing (exit 0) with none, in a temporary
    `XDG_STATE_HOME`.
- O4: a shell test (`hook-log.test.sh`, beside the other `*.test.sh`) drives
  the wrapper with stub guards:
  - allow (exit 0) writes no line;
  - deny (exit 2) writes a `deny` line and denies;
  - a `sleep 20` guard in `closed` mode denies, and in `open` mode allows,
    both after about 8 s and both with a `timeout` line;
  - a reason containing `ghp_` plus 36 characters is logged as
    `[redacted]`;
  - no line contains the command text.

  Red: with the redaction removed, the token test fails.
- O5:
  - Post-merge, after seven days: `hook-log report --since 7d` on p620 and
    razer; each blocking rule is decided in a comment on #3769.
  - Pre-merge, for the context-mode part: `ctx-guard-adapter.test.sh`
    accepts `file` inside the run root, and refuses `file` outside it and a
    `python` language. Red: the "inside the run root" case fails on today's
    adapter.

## Owner decisions (2026-12-16)

- A timed-out bus-announce guard lets the command through and logs it; the p510,
  shared-checkout, context-mode and coder guards stay fail-closed.
- The manager may propose dropping a heavy task to the single lane in its
  intent; only the owner decides it.

## Revision 2026-12-17 (after #3770)

PR 3770 (`b22297a33`, from #3767) merged first. It delivered the single-file lane (O1, O2) in its own form: a
routine plan carries `## Why`, `## Proposed outcome` and `## Design`, with no `lane:` field, and CI rejects a
single-file plan with a heavy tier. Section 1 above is superseded by that; the plan proves O1 and O2 by running
PR 3770's own fixtures and policy checks on the target revision. It also turned the bus-announce guard into a
host-lease check. The sections below change this spec; everything else stands.

- **Host-lease guard: closed (supersedes the first owner decision above).** The bus-announce guard was "a prompt,
  not a wall" when the owner chose `open`. Since #3770 the same script denies a raw disruptive command while
  another agent holds the host lease, so letting it through on a timeout would let a deploy run into another
  agent's. It is wired `closed` under the name `host-lease`. Tests cover a held lease (deny), a free lease (allow),
  a timeout (deny) and a guard error (deny), each logged.
- **Every coder-guard registration is wrapped, with budgets under each caller's deadline.**
  `/etc/claude-code/hooks/coder-guard` is run by herdr-team members and agent-mcp Claude workers, both with a
  5 s hook timeout and `onFailure = "block"`. It is wrapped too, with a 3 s guard limit, so the wrapper decides and
  logs before the 5 s deadline. The Claude coder agent's embedded hook (`claude-code-coder-agent.md`) gains
  `timeout: 10` and `onFailure: block`, which it lacks today.
- **The wrapper's own time is bounded.** hook-log waits at most 0.3 s for the log lock and then skips the line,
  kills a guard 0.5 s after its limit, and so returns within limit + 1 s. Every limit is chosen so that this, and
  for agy's host adapter all three guards in turn, fits inside the installer's deadline; the plan lists each.
- **A payload that cannot be read is a failure.** If hook-log cannot read the payload from stdin, it does not run
  the guard: it denies in `closed` mode and allows with a warning in `open` mode, and logs `error`.
- **`program` comes from a fixed vocabulary.** The log's `program` field is the command's first word only when that
  word is on a fixed list of known program names (git, gh, nix, nixos-rebuild, just, systemctl, ssh, sudo, rm and
  the like, kept in hook-log.sh); anything else is `?`. A caller-chosen first word, token-shaped or not, never
  reaches the log.
- **The session boundary is in the always-loaded policy.** The managed policy's Working style section gains the
  rule: a session covers one batch; when it is done, or a day has passed, write a note with `session-note` and
  start a fresh session from it.
- **Session notes are keyed on the common git dir**, so a note written from a worktree is found from the main
  checkout and other worktrees.
