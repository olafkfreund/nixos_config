---
status: draft
issue: 3294
spec: spec/2026-11-30-3294-reviewer-contract.md
coders:
  1: lead  # byte-for-byte copy fetched with gh api; no judgement involved
  2: coder  # three prose edits in one skill, around two eval assertions
  3: coder  # two bullets in the managed rules
  4: coder  # three prose edits plus the plan template
reviewers:
  - codex  # plan review (agent-team default)
  - codex  # diff review: a provider other than the implementer (coder = Claude)
files:
  - home/development/claude-code-skills/second-opinion/reviewer-contract.md
  - home/development/claude-code-skills/second-opinion/SKILL.md
  - modules/programs/claude-code-managed-claude.md
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - plan/2026-11-30-3294-reviewer-contract.md
dependencies: []
---

# Plan: reviewer contract, digest approvals and declared plan scope in the agent config

The approved spec decisions, in full:

- **Reviewer contract.** A byte-for-byte copy of `olafkfreund/Factory standards/reviewer-contract.md` becomes
  `home/development/claude-code-skills/second-opinion/reviewer-contract.md`.
  - The copy has no header, so it can be pasted with `cat` and checked with `diff`.
  - `second-opinion/SKILL.md` names its source and gives the drift check.
- **Review prompts.** Every plan review, diff review and second opinion starts with that contract.
  - A branch diff under the contract goes through `herdr-team ask` inside herdr, or otherwise through the
    `codex exec` prose path, with `git diff "$base"...HEAD` appended to the prompt.
  - `codex review --base` can't take a prompt, so it is kept only for a quick look outside the contract.
- **Handling the result.** The manager reports the reviewer's verdict and its "Claims checked" list as written,
  then its own check of each claim. A READY verdict is advice, never approval.
- **Managed `CLAUDE.md`.** Both diff-review bullets say "given only the plan path, `git diff` and the reviewer
  contract". The first one also names the contract's path.
- **`artifact-workflow` skill.**
  - Where the repo has `scripts/check_artifact_approvals.py`, approve with
    `python3 -I scripts/check_artifact_approvals.py --approve <file>`, after running its check mode
    (`--slug <slug>`). Otherwise flip `status: approved` by hand.
  - A deviation is recorded under `## Deviations` at the end of the plan. The digest ignores that section.
  - The plan template gains `files:` and `dependencies:` frontmatter in Factory's format, and a closing
    `## Deviations` heading.
- **Out of scope.** Docs only: no service, package or host change. Vendoring the approval script is out of scope.
  The owner merges and rebuilds.

## Steps

1. **`home/development/claude-code-skills/second-opinion/reviewer-contract.md` (new).** Write Factory's file
   byte-for-byte:

   ```bash
   gh api repos/olafkfreund/Factory/contents/standards/reviewer-contract.md --jq .content | base64 -d \
     > home/development/claude-code-skills/second-opinion/reviewer-contract.md
   ```

   Verify: the same command piped into `diff - <file>` prints nothing.

   Traps:
   - Don't let a formatter reflow it: the pre-commit hooks only format Nix, shell, Lua, TOML, JSON and Python.
   - markdownlint may flag Factory's style. If it does, record that under `## Deviations` and leave the text
     verbatim.

2. **`home/development/claude-code-skills/second-opinion/SKILL.md`.** Three edits.
   - **`:59-84`, "Build the prompt".**
     - Insert a new first item: for every plan review, diff review and second opinion, start the prompt file
       with the contract verbatim:
       `cat ~/.claude/skills/second-opinion/reviewer-contract.md > "$prompt"`, then append. Move that command to
       after the `work=`/`prompt=` block.
     - Add one sentence naming the source and the drift check:
       `gh api repos/olafkfreund/Factory/contents/standards/reviewer-contract.md --jq .content | base64 -d | diff - ~/.claude/skills/second-opinion/reviewer-contract.md`.
     - Change item 3's instruction to: "Answer in the reviewer contract's output shape. Read only the files named
       above. Do not modify anything."
   - **`:120-158`, "Codex `review`".**
     - Open the section with a short paragraph:
       - `review` can't carry the contract (trap 1);
       - a review under the contract uses `herdr-team ask` inside herdr, or the prose path below, with
         `git diff "$base"...HEAD` appended to the prompt after the contract;
       - `review --base` is for a quick look outside the contract.
     - Change the opening "Preferred for anything already in git." to fit that.
   - **`:289-300`, "Handle the result".**
     - Add a bullet after "Provenance": report the reviewer's verdict and its "Claims checked" list as written.
       Then give your own status for each claim (confirmed, refuted or unverified) with the observation. A READY
       verdict is advice, never approval.

   Verify: `grep -c -- '-p review' <file>` still prints at least 2. The agy model string occurs at least twice.
   Both are checked by the assertion at `home/development/claude-code-skills/default.nix:86-88`.

   Traps:
   - Never put decrypted secrets in an example.
   - Keep `</dev/null` on every Codex command.
   - Don't add a `codex exec` command for edits (AGENTS.md).

3. **`modules/programs/claude-code-managed-claude.md:66-69` and `:77-79`.**
   - In the agent-team bullet, change "given only the plan path and `git diff`" to "given only the plan path,
     `git diff` and the reviewer contract (`~/.claude/skills/second-opinion/reviewer-contract.md`)".
   - In the `agent-team: off` bullet, change "given only the plan path and `git diff`" to "given only the plan
     path, `git diff` and the reviewer contract".
   - Re-wrap to the file's width, about 70 columns.

   Verify: `grep -c 'the reviewer contract' <file>` prints 2.

   Traps:
   - Don't touch the `## Claude Code mechanics (Claude Code only)` heading or the sentence
     "The procedure and templates are in the `artifact-workflow` skill. Load it\nbefore writing any of these
     files." `agent-rules.nix:16-31` splits and replaces on them exactly.

4. **`home/development/claude-code-skills/artifact-workflow/SKILL.md`.** Three edits.
   - **`:30-31`.** Replace the rule with: "On approval, commit the approval alone:
     `docs(<stage>): approve <slug> (#<issue>)`."
     - Where the repo has `scripts/check_artifact_approvals.py`, run
       `python3 -I scripts/check_artifact_approvals.py --approve <file>`. It sets `status: approved` and writes
       the digests.
     - Run its check mode, `python3 -I scripts/check_artifact_approvals.py --slug <slug>`, before asking for
       approval. It must pass.
     - Without the script, flip `status: approved` by hand.
   - **`:37-38`.** Change the deviation rule to: "A deviation is recorded under a `## Deviations` section at the
     end of the plan, in the same commit as the code. The approval digest ignores that section. Any other edit to
     an approved plan needs re-approval."
   - **`:111-138`, the plan template.**
     - After the `reviewers:` comment lines, add:

       ```yaml
       # files:        # paths or globs this plan may change
       #   - path/to/file
       # dependencies: # files whose change adds or bumps a dependency (lockfiles, flake.nix, uses: lines); [] if none
       #   - flake.lock
       ```

     - After the `## Rollback` section, add `## Deviations` with the body "None yet."

   Verify:
   - The `agent-rules.nix` assertions pass (Tests).
   - The built `~/.codex/AGENTS.md` contains all four strings and is under 32768 bytes.

   Traps:
   - Keep the YAML frontmatter at the top of the file unchanged. `agent-rules.nix:24-25` strips it on the first
     `\n---\n`, and the template's own `---` lines sit inside a fenced block after it.
   - Don't write "Load it" anywhere.

## Tests

- `diff` of the step 1 command against the file prints nothing.
- `just check-syntax` passes.
- `just test-host p620` and `just test-host razer` build. p510 is checked by evaluating its toplevel `drvPath`
  only (no build or deploy on p510).
- In the p620 build:
  - `etc/claude-code/CLAUDE.md` has 2 matches for `the reviewer contract`;
  - the Home Manager files have `.codex/AGENTS.md` under 32768 bytes, with `check_artifact_approvals.py`,
    `## Deviations`, `# files:` and `# dependencies:`;
  - `.claude/skills/second-opinion/reviewer-contract.md` is present.
- The pre-commit hooks (markdownlint, whitespace) pass on commit.

## Rollback

`git revert` the implementation commit. Every change is Markdown read by agents. No host state depends on it.

## Deviations

None yet.
