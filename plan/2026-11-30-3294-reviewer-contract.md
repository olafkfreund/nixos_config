---
status: approved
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
  - The plan template gains `files:` and `dependencies:` as real (uncommented) frontmatter keys in Factory's
    format, and a closing `## Deviations` heading.
- **Out of scope.** Docs only: no service, package or host change. Vendoring the approval script is out of scope.
  The owner merges and rebuilds.

## Steps

1. **`home/development/claude-code-skills/second-opinion/reviewer-contract.md` (new).** Write Factory's file
   byte-for-byte, pinned to Factory commit `e3364f948c961fe0d1c090ff26c31e4f5481fd4f`. That is the last commit to
   touch the file as of 2026-11-30, so it is the spec's "Factory `main` on 2026-11-30".

   ```bash
   set -o pipefail
   ref=e3364f948c961fe0d1c090ff26c31e4f5481fd4f
   f=home/development/claude-code-skills/second-opinion/reviewer-contract.md
   gh api "repos/olafkfreund/Factory/contents/standards/reviewer-contract.md?ref=$ref" --jq .content \
     | base64 -d > "$f" && test -s "$f"
   ```

   Verify, all of these:
   - the pipeline exits 0;
   - the file is 2015 bytes and starts with `# Reviewer contract`;
   - the same pinned fetch piped into `diff - "$f"` prints nothing, and that pipeline also exits 0.

   The skill's drift check (step 2) fetches the live default branch instead. That is for future drift, not this
   copy.

   Traps:
   - Don't let a formatter reflow it: the pre-commit hooks only format Nix, shell, Lua, TOML, JSON and Python.
   - markdownlint passes on these exact bytes with the repo's `.markdownlint.json`: `markdownlint-cli2` reported
     0 errors during planning. If it fails at commit time, stop and ask. Don't edit the text and don't carry on.

2. **`home/development/claude-code-skills/second-opinion/SKILL.md`.** Four edits.
   - **`:46-57`, "Which path to use" (the table and the paragraph below it).**
     - The "A diff, branch or commit" row becomes: under the contract, `herdr-team ask` inside herdr, else the
       prose path with the diff appended; a quick look outside the contract may still use Codex `review`.
     - Rewrite the paragraph's "If there is a diff, prefer `codex review`" to match.
     - Keep the agy `--agent` and consensus rows as they are.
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
       - `review --base` can't carry the contract (trap 1; `--uncommitted` does take a prompt, but a branch diff
         needs `--base`);
       - a review under the contract uses `herdr-team ask` inside herdr, or the prose path below, with
         `git diff "$base"...HEAD` appended to the prompt after the contract;
       - `review --base` is for a quick look outside the contract.
     - Change the opening "Preferred for anything already in git." to fit that.
   - **`:289-300`, "Handle the result".**
     - Add a bullet after "Provenance": report the reviewer's verdict and its "Claims checked" list as written.
       Then give your own status for each claim (confirmed, refuted or unverified) with the observation. A READY
       verdict is advice, never approval.

   Verify, all of these:
   - The assertion at `home/development/claude-code-skills/default.nix:86-88` still holds. It only counts
     substrings across the whole file, so it is not enough on its own.
   - Read every executable command block in the file after the edit:
     - each Codex command still has the root options before its subcommand (`-p review review` or
       `-p review exec`);
     - each agy command still has `--mode plan --model <reviewer model>`.
   - `grep -n 'prefer .codex review.' <file>` prints nothing.

   Traps:
   - Never put decrypted secrets in an example.
   - Keep each command's existing stdin redirect exactly as it is: `< /dev/null` on `codex review` and on agy,
     `- < "$prompt"` on `codex exec`. A `</dev/null` on the exec path would drop the prompt.
   - The appended diff goes into `$prompt` before the exec runs, after the contract:
     `git diff "$base"...HEAD >> "$prompt"`.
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
     - After the `reviewers:` comment lines, add these as real keys, not comments, in Factory's format: one path
       per item, with an optional `# reason`.

       ```yaml
       files:         # every path or glob this plan may change, the plan file included
         - <path>     # optional reason
       dependencies:  # files whose change adds or bumps a dependency (lockfiles, flake.nix, uses: lines)
         - <path>     # write `dependencies: []` when there are none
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
  - the Home Manager files have `.codex/AGENTS.md` under 32768 bytes, with `check_artifact_approvals.py` and
    `## Deviations`;
  - the plan template's frontmatter has `files:` and `dependencies:` as keys, not comments. Check: extract the
    fenced template from `artifact-workflow/SKILL.md`, take the text between its first two `---` lines, and parse
    it with `yq -e 'has("files") and has("dependencies")'` (yq is on PATH from the user profile; the system
    `python3` has no PyYAML), with the `<path>` placeholders quoted first;
  - `.claude/skills/second-opinion/reviewer-contract.md` is present.
- The pre-commit hooks (markdownlint, whitespace) pass on commit.

## Rollback

`git revert` the implementation commit. Every change is Markdown read by agents. No host state depends on it.

## Deviations

- Step 2: two more edits in `second-opinion/SKILL.md` that the plan didn't list, so the file stays
  consistent with the new routing:
  - the "Codex `review`" heading reads "a quick look at a diff" in place of "when there is a diff";
  - the prose-path intro also names "a diff review under the reviewer contract".

  The coder flagged both; the lead made them. No spec decision changed.
- Step 2: the plan said "`--uncommitted` does take a prompt", following the skill's old trap 1. The Codex diff
  review refuted that, and the lead reproduced it with codex-cli 0.172.0: `--base`, `--uncommitted` and
  `--commit` each exit 2 with "cannot be used with '[PROMPT]'". The section intro and trap 1 now say that no
  selector takes a prompt, and that anything needing one goes through the prose path. The spec's decision
  (contract reviews never use `codex review`) is unchanged and is now stated more strongly.
