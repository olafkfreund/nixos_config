---
status: approved
issue: 3294
intent: intent/2026-11-30-3294-reviewer-contract.md
---

# Spec: reviewer contract, digest approvals and declared plan scope in the agent config

## Design

### 1. Reviewer contract in the `second-opinion` skill (Factory#3952)

- **New file `home/development/claude-code-skills/second-opinion/reviewer-contract.md`.** It is a byte-for-byte
  copy of `olafkfreund/Factory standards/reviewer-contract.md` at Factory `main` on 2026-11-30. The skill directory
  is installed whole (`claude-code-skills/default.nix:77`, `src = ./second-opinion`), so the file lands at
  `~/.claude/skills/second-opinion/reviewer-contract.md`.
  - The copy carries no header of its own, so it can be pasted with `cat`, and `diff` against Factory shows drift
    directly.
  - The source and the drift check live in `SKILL.md`.
- **"Build the prompt" (`second-opinion/SKILL.md:59-84`).**
  - A new first item: for every plan review, diff review and second opinion, the prompt file starts with the
    contract, verbatim (`cat ~/.claude/skills/second-opinion/reviewer-contract.md > "$prompt"`).
  - A note names the source and gives the drift check:
    `gh api repos/olafkfreund/Factory/contents/standards/reviewer-contract.md --jq .content | base64 -d | diff - <file>`.
  - The closing instruction keeps "Read only the files named above. Do not modify anything." It now asks for
    output in the contract's shape, in place of "findings ranked by severity".
- **Branch diffs (`second-opinion/SKILL.md:120-158`, "Codex `review`").**
  - `codex review --base` rejects a custom prompt (trap 1, already documented there), so a review under the
    contract never uses it.
  - Any review under the contract takes one of two paths:
    - inside herdr, `herdr-team ask` with the contract prompt;
    - otherwise the prose path (`codex exec`, `SKILL.md:184-202`), with `git diff "$base"...HEAD` appended to the
      prompt after the contract.
  - `codex review` stays documented for a quick look outside the contract. The section says so first.
  - Both Codex commands keep `-p review`, so the eval assertion at `default.nix:86-88` still holds.
- **"Handle the result" (`SKILL.md:289-300`).**
  - Report the reviewer's verdict and its "Claims checked" list as the reviewer wrote them.
  - Then give the manager's own check of each claim: confirmed, refuted or unverified, with the observation.
  - A READY verdict is advice and never an approval.

### 2. Managed `CLAUDE.md` (Factory#3952)

`modules/programs/claude-code-managed-claude.md` has two diff-review bullets: agent-team on (`:66-69`) and off
(`:77-79`).

- Both now read "given only the plan path, `git diff` and the reviewer contract".
- The first one also names where the contract is: `~/.claude/skills/second-opinion/reviewer-contract.md`.
- Both bullets sit above the "Claude Code mechanics" heading, so Codex and agy receive the wording through
  `agent-rules.nix` too.
- The file is on disk for them, under `~/.claude/skills`.

### 3. `artifact-workflow` skill (Factory#3948, Factory#3950)

`home/development/claude-code-skills/artifact-workflow/SKILL.md` changes in three places.

- **Approval (the "On approval, flip `status: approved`" rule, `:30`).**
  - Where the repo has `scripts/check_artifact_approvals.py`:
    - approve with `python3 -I scripts/check_artifact_approvals.py --approve <file>`, which writes the status and
      the digests;
    - run its check mode (`python3 -I scripts/check_artifact_approvals.py --slug <slug>`) before asking for
      approval.
  - Where the repo has no such script (this one, for now), flip `status: approved` by hand as before.
  - Either way, the approval is committed alone with the same message format.
- **Deviations (the "A deviation updates `plan/` in the same commit as the code" rule).**
  - The deviation goes under a `## Deviations` section at the end of the plan.
  - The digest ignores that section, so recording a deviation doesn't void the approval.
  - Any other edit to an approved plan needs re-approval.
- **Plan template (`:109-138`).**
  - The frontmatter gains `files:` (paths or globs the plan may change) and `dependencies:` (files whose change
    adds or bumps a dependency: lockfiles, `flake.nix`, `uses:` lines). They follow Factory's
    `plan/2026-11-29-3949-artifact-pr-gate.md`: one list item per path, an optional `# reason` comment, and an
    empty list allowed.
  - The template ends with a `## Deviations` heading.

The skill body is inlined into `~/.codex/AGENTS.md` and `~/.gemini/AGENTS.md` (`agent-rules.nix:24-31`).

- It has no frontmatter edits and no "Load it" text, so the `agent-rules.nix` assertions are unaffected.
- `~/.codex/AGENTS.md` is 14 KiB today. The additions are under 2 KiB, well within the 32 KiB cap.

## Alternatives rejected

- **Paste the contract inline in `SKILL.md`.** A copy embedded in prose can't be checked with `diff` and can't be
  pasted mechanically. It is also easy to reword by accident.
- **Generate the contract at build time from the Factory repo** (a flake input or a fetch). That adds an input for
  one 50-line file, and it fails evaluation when GitHub is unreachable. A verbatim copy with a drift check is
  enough.
- **Keep `codex review --base` and pass the contract some other way.** There is no other way:
  `review --base [PROMPT]` is refused, and `review` has no file option.
- **Vendor `check_artifact_approvals.py` into this repo.** Issue #3294 only asks for the agent config, and the
  script needs its `selftest_report` helper and tests. That can be a later issue. The skill wording covers repos
  without the script.
- **Make the digest script mandatory in the skill.** That would break every repo that lacks it, this one included.

## Risks

- **Contract drift.** Factory edits its contract and our copy goes stale.
  - Mitigation: the drift check is in the skill, and the source is named.
  - A failing review is still a review. Drift doesn't break builds.
- **Eval assertions.** Editing `second-opinion/SKILL.md` could drop a `-p review` occurrence, or editing the
  managed file could move the mechanics heading.
  - Effect: evaluation fails on every host that installs the skills (p620, razer, p510).
  - Caught by the host builds in Verification.
- **Size.** `AGENTS.md` grows by under 2 KiB, against a 32 KiB cap. The assertion catches an overrun.
- **Behaviour.** Docs only: no service, package or unit changes on any host.

## Verification

- `diff` of the new `reviewer-contract.md` against Factory's file is empty.
- Eval and build of the Home Manager activation, and the `/etc/claude-code/CLAUDE.md` file, for p620 and razer:
  `just test-host p620` and `just test-host razer`. p510 is evaluated only, with no build on p510 itself.
  This proves that all `agent-rules.nix` and `claude-code-skills/default.nix` assertions hold.
- Read the built outputs:
  - `/etc/claude-code/CLAUDE.md` contains "the reviewer contract" in both bullets;
  - the built `~/.codex/AGENTS.md` contains `check_artifact_approvals.py`, `## Deviations`, `files:` and
    `dependencies:`, and stays under 32768 bytes;
  - the built `second-opinion` skill directory contains `reviewer-contract.md`.
- `markdownlint` on the changed Markdown, through the repo's pre-commit hooks.
