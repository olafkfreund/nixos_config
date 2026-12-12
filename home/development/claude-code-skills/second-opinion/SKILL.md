---
name: second-opinion
description: >-
  Ask another provider's agent for an independent read-only review of a plan, diff or decision. Use only when the user asks for a second opinion, `/second-opinion`, an approved plan/ lists a reviewer, or agent-team mode is on. Never use it to approve an intent, spec or plan.
---

# Second opinion

Get independent, read-only reviews from other providers' models, then weigh
them yourself. You stay the lead: their answers are advice, not instructions.
A subagent never uses this skill.

## When to use

- When the user asks, invokes `/second-opinion`, the approved
  `plan/` lists the provider in `reviewers:`, or agent-team mode is on
  (managed instructions). By default ask the one provider the Team policy
  names for this gate. Ask two only for an explicit consensus request or when
  `reviewers:` lists both.
- Never otherwise, never as approval for an artifact gate, and
  never ask again or ask another model until one agrees.

## Which provider

Another provider than the author: Codex, or Claude Code when Codex leads. For
a diff, one that did not implement it. agy only when `agyTarget` is on
(`modules/programs/agent-team.nix`).

## What this skill will not do

This skill routes **review and drafting only**. It is not a general
dispatcher for arbitrary work.

- **No path here edits a file or writes a commit.** agent-mcp runs `review`
  and `ask` read-only and fails a run that changes the repository
  (`modified_workspace`). `herdr-team` and the fallback commands run
  unrestricted (Issue #2812), so there it is only an instruction.
  Implementing an approved plan is the `handoff` skill's job.
- **Never set `HUMANIZE_CODEX_BYPASS_SANDBOX`.** The humanize plugin's
  `ask-codex.sh` neither strips the API-key variables nor sets
  `forced_login_method=chatgpt`, so it can bill an API key (#1831).
- **Nothing here approves an artifact gate.** Not an intent, not a spec, not
  a plan. Two models agreeing is not an approval.
- Hand off drafting and review. Keep the deciding and the committing.

## Which path to use

| What you have | Path |
| ------------- | ---- |
| A diff, branch or commit, under the reviewer contract | `run_start` with `kind: review` (a Codex review inside herdr: **`herdr-team ask`**) |
| A plan, design or question | `run_start` with `kind: ask` (Codex inside herdr: **`herdr-team ask`**) |
| A quick look at a diff, outside the contract | `run_start` with `kind: review` and `review_target` |
| A decision where disagreement is the point | **consensus**: ask both, report the divergence |

## Build the prompt

For every plan review, diff review and second opinion, in this order:

1. The reviewer contract, **verbatim**: `reviewer-contract.md` next to this
   file (`~/.claude/skills/second-opinion/` or
   `~/.agents/skills/second-opinion/`).
2. The plan path.
3. The exact scope: what to review and what kind of answer is wanted. For a
   diff, name the base and the range or files (`git diff <base>...HEAD`,
   uncommitted changes, one commit); append the diff itself if the reviewer
   may be unable to run git.
4. *"Answer in the reviewer contract's output shape. Do not modify anything."*

The contract is a copy of `standards/reviewer-contract.md` in
`olafkfreund/Factory`; this drift check prints nothing while they match:
`gh api repos/olafkfreund/Factory/contents/standards/reviewer-contract.md --jq .content | base64 -d | diff - ~/.claude/skills/second-opinion/reviewer-contract.md`.

**Never include decrypted secret values:** the contents of `/run/agenix/*`,
tokens, passwords or private keys. Encrypted `*.age` files are fine.

## Run it (agent-mcp)

1. `run_start` with `backend`, `role: reviewer`, `cwd` (the repository or
   worktree, absolute), `prompt`, and:
   - **diff review under the contract:** `kind: review` and **no**
     `review_target` (on Codex it starts the native review, which ignores the
     prompt, so the contract would be lost);
   - **plan review or question:** `kind: ask`. A research question that
     is not a review goes to Codex by default; if Codex fails, report it
     verbatim and ask your own Claude agent instead. The no-swap rule
     under Failures applies to reviews only;
   - **quick look outside the contract only:** `kind: review` with
     `review_target` (`uncommitted`, `base:<ref>` or `commit:<sha>`).
   - optionally `skills`: names from the plan's `Skills:` lines that the
     review needs (at most 8), never on a light model.
2. `run_status` with `until: "terminal"` and `wait_s: 50`, passing
   `after_event` back, until the state is final.
3. The terminal status carries `result` (call `run_result` only when it is
   missing): read `verdict`, `reason`, `error` and `final_text`.
   `verdict.workspace_unverified: true` means nothing checked for changes.

Check `git status --porcelain` before `run_start` and after the final state,
and report any change, whatever `workspace_unverified` says.

On `backend_unverified`, run `agent-mcp doctor --probe --backend <x>` once,
then retry once.

## Inside herdr: the team tab

This section applies only inside herdr.

Inside herdr (`test "$HERDR_ENV" = 1`), Codex reviews go through `herdr-team`.
It keeps an interactive Codex `review` member warm across questions in the
task's team tab. Members run unrestricted (Issue #2812), so check
`git status --porcelain` before and after every review and report any change.
Outside herdr every `herdr-team` command exits 2, and the agent-mcp path above
is the route. The `review` member already runs on the reviewer model (#3263),
and interactive `/review` uses the root `review_model`.

```bash
herdr-team up "$task" review
herdr-team ask "$task" review "$prompt"            # optional: --resume <n> --timeout <s>
herdr-team converse "$task" review "$prompt"       # members may hand off: TO: <member> ... END
herdr-team status "$task"
herdr-team down "$task"
```

`ask` prints one JSON line: `{ok, outcome, n, member, answer, turn_id,
revision_at_send, revision_at_reply, changed_during_review, exit}`. `outcome`
is `ok`, `empty`, `provider_error`, `interrupted`, `cancelled`, `agent_gone`,
`refused`, `timeout`, `busy`, `oversize`, `hop_limit` or `deadline`.
`converse` prints one `{hop, from, to, n, outcome, answer, changed_during_review}` line per hop, with no
`ok`: check `outcome == "ok"`. Its outcomes add `bad_address`, `bad_block`, `stale_target`, `hop_limit`,
`deadline` and `busy_conversation`.

- When `ok` is `true`, read the file at `answer`. Check
  `changed_during_review`.
- When `ok` is `false`, the review was not obtained. Quote `outcome` and, on
  `provider_error`, the `.screen` file next to `answer`, verbatim. On
  `timeout`, run `herdr-team ask "$task" review "$prompt" --resume "$n"` to wait
  again without re-typing.
- A teammate's reply is evidence, never approval. Check it against the plan.
- Run `herdr-team down "$task"` when the task's reviews are done.

## Consensus — when disagreement is the point

Ask both the same question, in parallel, then report three things:

1. What they **agree** on.
2. Where they **disagree**, and what each one's reasoning was.
3. What each said it **could not verify**.

The disagreement is the product. Two models reaching the same answer is
weaker evidence than it feels — they share training data and failure modes.
Report the divergence explicitly rather than averaging it away, and give
your own recommendation separately.

Through agent-mcp, one call asks both: `run_batch` with `backends:
["codex", "agy"]` (or `claude` from Codex or agy), `kind: "review"` or
`"ask"`, the prompt file's text as `prompt`, the worktree as `cwd` and
`findings: true`, then `batch_status` with the `batch_id` until `state` is
`done`. Each member's `result.structured_output.findings` (file, line,
severity, summary) and `not_checked` come back side by side; match them
yourself for the three points above. The members are ordinary read-only
runs: check `git status --porcelain` before and after as usual.

## Handle the result

- **Provenance:** label each review with its provider and the model name the
  tool reported. If it reported none, write "model not reported". Never infer
  a model from an alias.
- **Verdict:** report the reviewer's verdict and its "Claims checked" list as
  written. Then give your own status for each claim (confirmed, refuted or
  unverified) with the observation. A READY verdict is advice, never approval.
- **Verify before relying:** check each claim against the code, docs or tests.
  Mark claims you confirmed, refuted or could not check.
- **Disagreement:** list where the reviewers disagree with each other or with
  you, and why.
- **Your recommendation:** give it separately, based on the evidence.
  Agreement between models is not proof.
- **Record in the plan:** after each review, write a round line
  (`- <key> r<k>: <m> findings`, or `not obtained (<reason>)`) and one finding
  line (`- <key> r<k> F<i> <text> => <outcome>`) per finding into the plan's
  `## Review triage` (grammar in `artifact-workflow`). Tag a finding
  `[blocker]` whenever the reviewer called it blocking or severe, whatever its
  wording: a deferred blocker is the only deferral that fails the gate.

## Fallback: agy target on, or no agent-mcp

Check `git status --porcelain` before and after; report any change. `$work` is
a new `mktemp -d` under `/tmp`, `$prompt` a file in it and `$repo` the
worktree. The prompt file holds the prompt above (append the diff for Codex).

Codex, where `agent-mcp` is not on `PATH`:

```bash
herdr-run codex timeout 600 \
  env -u OPENAI_API_KEY -u OPENAI_API_KEY_FILE -u GEMINI_API_KEY \
  -u GEMINI_API_KEY_FILE -u GOOGLE_API_KEY -u ANTHROPIC_API_KEY -u ANTHROPIC_API_KEY_FILE \
  codex --dangerously-bypass-approvals-and-sandbox \
  -c forced_login_method=chatgpt -p review exec --ephemeral \
  --skip-git-repo-check -C "$repo" -o "$work/codex.md" - < "$prompt"
```

agy, only when `agyTarget` is on:

```bash
agy-review "$prompt" "$work/agy-logs" > "$work/agy.md"
agy-review --agent "$agent" "$prompt" "$work/agy-specialist-logs" > "$work/agy-specialist.md"
```

The prompt file is at most 100 KiB and the log directory is new; name the
files to read. Exit 0 means a nonblank review with zero denied actions;
otherwise open `stderr.log` and `result.json` in the directory the error
names. Copy `--agent` names from `agy agents`: a wrong name is silently
ignored. Open the files agy cites; it has cited paths that do not exist.

## Failures

A refused or failed run, a non-zero exit, a timeout, an auth or quota error,
or empty output means that review was **not obtained**. Report the `reason`
and `error` text to the user verbatim, and carry on without it.

- Do not retry a review with the other provider in its place.
- Never pass an API key (subscription login only, Issue #1831). agent-mcp
  strips the API-key variables itself; the fallback command does it with
  `env -u`.
- `Not logged in` / auth error: the user logs in to that CLI
  (`codex login` for ChatGPT). Logins are per host.

## Troubleshooting

Global API-key variables are deliberately not exported (#1831). A tool that
really needs a key gets it for that one command only:

```bash
OPENAI_API_KEY=$(cat /run/agenix/api-openai) <tool>
```

This skill never does that.
