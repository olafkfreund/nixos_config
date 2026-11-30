---
status: approved
issue: 3310
intent: intent/2026-11-30-3310-agy-review-status.md
---

# Managed headless Agy reviews

## Design

Add one `agy-review [--agent NAME] PROMPT LOG_DIR` command to the existing
Home Manager tooling in `home/development/agent-run.nix`. Replace both
copied headless Agy invocations in the managed second-opinion skill with
this command. Retain the existing review model, `--mode plan`, and the
owner's approved headless permission policy from #2812. Use `herdr-run`
for existing terminal integration and `agent-env` to filter the
reviewer's environment in both interactive and headless callers. Pass
the supplied reviewer-contract prompt as the final Agy argument and
close stdin. The optional specialist name passes only through
`--agent`. Review advice and artifact approval remain distinct.

Keep Agy's 10-minute print limit and enforce an outer deadline that
allows it to finish reporting its own timeout. Check the prompt before
launch and give an actionable error when it exceeds the existing
100 KiB argument recommendation. Create a fresh private log directory
at `LOG_DIR` for the raw JSON and stderr. Emit the response on stdout only
when the process exits zero and the output is one JSON object with
`status: SUCCESS`, a string containing non-whitespace text, and no
denied actions. A missing or null `denied_actions` field and an empty
array each mean zero denials. An unexpected field type is a malformed
result.

On failure, return nonzero, leave stdout empty, and identify the cause
and log directory on stderr. Distinguish process failure, timeout,
invalid response format, provider failure, denied actions, and blank
responses. Preserve the provider's diagnostic text in the logs so
callers can report it verbatim. Callers continue to check worktree
status before and after a review.

## Alternatives rejected

- More allowed shell patterns would make each review depend on
  predicting the commands Agy chooses. The managed command applies the
  existing owner-approved policy consistently.
- The implementation launcher requires a changed worktree and is the
  wrong entry point for read-only reviews.
- Updating the two result predicates independently would leave the
  duplicated launch and timeout handling that caused the invocation
  drift.

## Risks

Agy can change its JSON envelope or report a timeout with an exit code
of zero. Treat unexpected output as incomplete and retain the raw
result for diagnosis. Partial responses and denied commands must never
reach stdout as verdicts. A longer outer deadline must still be
bounded. Review logs can contain repository context, so create them in
a private directory and preserve the existing no-secrets prompt rule.

## Verification

- Run scripted cases for plain and specialist success, process failure,
  outer and provider timeouts, malformed or multiple JSON values,
  provider failure, a nonblank response with denied actions, invalid
  denial metadata, and blank responses. Verify failures emit no
  verdict, retain diagnostics, and exit nonzero.
- Check the actual invocation, filtered environment, argument size,
  closed stdin, and exclusive private log directory with a fake Agy.
- Build the packaged command through the existing Home Manager module,
  check both managed skill examples use it, and run a real review in a
  disposable tracked worktree. Verify the returned verdict, status,
  denial count, and unchanged worktree.
