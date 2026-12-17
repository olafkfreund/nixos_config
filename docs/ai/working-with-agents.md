# Working with agents

This page describes the daily workflow as the managed policy states it. The policy is
[`claude-code-managed-claude.md`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed-claude.md),
deployed as `/etc/claude-code/CLAUDE.md`; where this page and the policy differ, the policy is right. The skills it
relies on are
[`artifact-workflow`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-skills/artifact-workflow/SKILL.md),
[`handoff`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-skills/handoff/SKILL.md)
and
[`second-opinion`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-skills/second-opinion/SKILL.md).

## The artifact workflow

A task that is tracked as an issue, or touches more than one file, goes through the artifact workflow. Typos, a flake
lock bump and a one-line config change are exempt.

Routine work: one single-file plan and one approval. Heavy work (a heavy tier): intent, spec and plan, each approved.

A task is heavy when any step's tier is `heavy`: security, secrets, money, migration, concurrency or deployment, or no
reliable check of a critical invariant. CI rejects a single-file plan with a heavy tier (#3767).

| File | Answers | Holds |
| ---- | ------- | ----- |
| `plan/<slug>.md` | how (single-file: also why and what) | decisions, ordered steps, tests, rollback; self-contained. A single-file plan also holds `## Why`, `## Proposed outcome` and `## Design`, and has no `spec:` field |
| `intent/<slug>.md` | why, heavy work only | problem, outcome, affected systems, constraints, open questions |
| `spec/<slug>.md` | what, heavy work only | design, alternatives rejected, risks, verification |

The slug is `YYYY-MM-DD-<issue>-<slug>`. Each file has `status: draft` or `status: approved`. The gates never move and
an agent never approves its own work:

```mermaid
flowchart TD
    A[New task] --> T{Any heavy tier?}
    T -- no --> P1[Write single-file plan, commit as draft]
    P1 --> G1{Owner approves plan?}
    G1 -- changes requested --> P1
    G1 -- yes --> H[Implement the plan steps]
    T -- yes --> B[Write intent, commit as draft]
    B --> C{Owner approves intent?}
    C -- changes requested --> B
    C -- yes --> D[Write spec, commit as draft]
    D --> E{Owner approves spec?}
    E -- changes requested --> D
    E -- yes --> F[Write plan carrying every spec decision]
    F --> G{Owner approves plan?}
    G -- changes requested --> F
    G -- yes --> H
    H --> I[Review the diff against the plan]
```

Each approval is its own commit, for example `docs(plan): approve <slug> (#123)`. No implementation edit is made until
`plan/` is `status: approved`. While implementing, an agent names the plan step it is executing, and a deviation is
recorded in the plan in the same commit as the code. From #3767 on, CI also fails a changed file that the plan's
`files:` does not cover. The pull request links the task's artifacts.

## Roles and models

One manager owns a task: the session the owner drives, whichever tool it is. It writes the plan (and, for heavy
work, the intent and spec), reviews, commits and deploys. Workers implement the steps of an approved plan.
Explorers only read. The models come from
[`modules/programs/agent-team.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-team.nix),
and the policy and agent-mcp's configuration are generated from it.

| Role | Claude Code | Codex | agy |
| ---- | ----------- | ----- | --- |
| manager | `opus` (high) | `gpt-6.2-astra` (high) | `gemini-4-neon-high` |
| reviewer | `opus` (medium) | `gpt-6.2-astra` (medium) | `gemini-4-neon-medium` |
| worker | `sonnet` (medium) | `gpt-6.2-sol` (medium) | `gemini-4-hydrogen-medium` |
| explorer | `haiku` (low) | `gpt-6-luna` (low) | `gemini-4-hydrogen-low` |

The role table always lists agy. `agyTarget` decides the rest. While it is `true`, the worker tiers include agy
models and agent-mcp offers the agy backend, but the routing text never picks agy by default: agy runs only when the
owner asks for it or a plan's `coders:` or `reviewers:` names it (#3378). With it `false`, the tiers drop agy and
agent-mcp disables the backend.

A plan names who implements each handed-off step (`coders:`) and which extra read-only reviewers run
(`reviewers:`). It records a
starting tier for every implementation step (`tiers:`), including the steps the manager does itself. The tier is graded
by risk before size:

| Tier | Models | Use it for |
| ---- | ------ | ---------- |
| `light` | the explorer model | mechanical edits or documentation: at most two code or config files and about 40 changed lines, with an existing check |
| `standard` | the worker model | local new logic or a routine change outside that size, with a regression check |
| `heavy` | the manager model | security, secrets, money, migration, concurrency or deployment changes, or no reliable check of a critical invariant, whatever the size |

A manager hands a step to a worker only when one of these holds, because a fresh agent re-reads the repository
(0.2-1M tokens):

- the step is independent: the steps its `Deps:` line names are done, and it can pass its own check while other work
  runs;
- it is `heavy` and long enough that a fresh read (about 1M tokens) costs less than carrying it in the manager's
  context;
- the plan's `coders:` names another provider for it.

Sequential steps stay with the manager in one session, and `coders:` lists only handed-off steps, each with its
condition as the reason. A step with an open question does not get a higher tier: the plan goes back to the spec or
the owner. The default routing sends large mechanical edits to the manager's own worker or Codex, small tricky logic
to Codex, and everything else to the manager's own worker. Research questions and explorer scouts go to Codex, with
the manager's own Claude agent as the fallback when Codex fails. Builds, reviews, deploys and commits stay with the
manager.

## Handoff and second opinion

Both skills run on agent-mcp, the local MCP server through which the agents start each other. A run has a kind, a
backend (`claude`, `codex` or `agy`) and a role.

| Skill | Run kind | Role | Writes files? |
| ----- | -------- | ---- | ------------- |
| `handoff` | `implement` | `worker` | yes, in the task's linked worktree only |
| `second-opinion` | `review` for a diff, `ask` for a plan or question | `reviewer` | no; through agent-mcp a run that changes the repository fails |

Inside herdr, Codex reviews go through `herdr-team ask` instead of agent-mcp. Those team members run unrestricted,
so the manager checks `git status --porcelain` before and after each review itself.

`handoff` hands one step of an approved plan to another agent. It refuses the shared checkout, `main`, a detached
HEAD and a staged index. A tiered step that touches at least three files, about 100 lines or several components
first gets a read-only scout (`ask`, role `explorer`). After the run, the manager reviews the diff, reruns the step's
checks itself, writes the evidence and commits. A tiered step gets one retry at the next tier on the same backend only
when the workspace was verified, the index is clean and either the verdict was `empty_diff` for a step that should
edit files, or the approved check failed after a `succeeded` verdict and fails again on a rerun. A heavy step, a
second failure and every other outcome return to the manager. The prompt it sends tells the worker never to stage,
commit, push, deploy, restart or reboot.

`second-opinion` asks another provider than the author for an independent, read-only review. The prompt carries the
reviewer contract verbatim, the plan path and the exact scope. The manager checks each claim against the code and
records every round and finding in the plan's `## Review triage`. A review is advice: it never approves an intent, a
spec or a plan.

Some refusals are recoverable. On `backend_unverified` (and, for a handoff, `guard_unprobed`) the manager runs
`agent-mcp doctor --probe --backend <x>` once and retries once; preflight refusals such as `staged_changes` or
`protected_path` are fixed and rerun. A run that still fails, or an authentication or quota error, means the review or
handoff was not obtained: the manager reports the reason verbatim and carries on without it, without swapping in
another provider. Research questions and explorer scouts are the exception: when Codex fails, the manager's own
Claude agent takes them.

## Agent-team mode

When agent-team mode is on (`agent-team status` prints `agent-team: on`), each task under the artifact workflow gets
a diff review, and a plan review unless every step of its plan is `light` and has a check:

1. **The plan draft.** One read-only `second-opinion` review by the plan reviewer, started as soon as the draft is
   written. Its findings are shown with the draft as confirmed, refuted or unverified. Intent and spec drafts get no
   external review unless the owner asks.
2. **The diff.** After the last step, one read-only review by the diff reviewer. It starts fresh and gets only the plan
   path, the diff and the reviewer contract, so it does not share the implementer's blind spots. The diff reviewer is a
   provider other than the one that implemented the steps.

More reviewers run only when the plan's `reviewers:` lists them or the owner asks. A draft plan fills `coders:` for
its handed-off steps and `reviewers:` with the reviews it gets, one reason per entry, and the owner opts out by
deleting entries before approving. With agent-team mode off, one fresh agent on the manager's reviewer model reviews
the diff instead.

## Guards

Through agent-mcp, reviews and asks are read-only. A worker's permissions are per-user options
(`features.development.agentMcpClaudeWorker`, `agentMcpCodexWorker` and `agentMcpAgyWorker`); this repository's owner
sets them to unrestricted (Issue #2812), and herdr team members and the fallback commands also run unrestricted. For
those agents the rules below are instructions, backed by the guards on the [Claude Code
page](claude-code.md#what-it-is).

- **Bus announcement.** Before a deploy, garbage collection, store optimise, service restart or reboot, read the
  `#agents` room on the [agent bus](../applications/agent-bus.md), post what is about to happen and roughly how long
  it takes, then rerun the command marked as announced. If the bus says someone else is mid-flight, wait or ask.
- **Worktrees only.** Branch work happens in a task worktree, never on `main` and never in the shared checkout, which
  is the checkout every deploy builds.
- **p510.** Never build or deploy on p510 without the owner's approval.
- **Never stage or commit** from a worker or reviewer; the manager does that. Agent output is advice, never approval.
- **Secrets.** Never read or print decrypted secrets, and never use an API key: login is by subscription only.
- **The graphify read gate.** Where graphify is installed and `graphify-out/graph.json` exists, run
  `graphify query "<question>"` before grepping or reading source. The first read of an indexed file in a session is
  denied unless a query ran in the last half hour, and a plain `cat`, `head`, `tail` or `sed -n` of an indexed file is
  held to the same rule. Exporting `GRAPHIFY_HOOK_STRICT=0` before starting Claude Code keeps the nudges and drops the
  denial.

## Token budget and usage review

Every line a command prints costs tokens, so agents read a range rather than a whole file, use `git status -s` and
`git diff --stat` before a full diff, and filter `gh` output with `--json` and `--jq`. The measurements, the three
settings that keep output small and the reasons a command-output compressor was rejected are on
[Token budget](../tooling/token-budget.md).

The weekly usage review is `agent-usage` (`features.agent-usage`). `agent-usage --stdout` prints the review without
writing anything. A normal run saves a snapshot and a report of the top signals and the change since the last one.
A mistake a hook can detect gets a hook, a repeated sequence of commands gets a command or recipe, and a judgment call
gets a skill.
