"""Check plan structure, implementation evidence and its copy in a PR body."""

import argparse
import fnmatch
from collections import Counter, defaultdict
import json
import os
from pathlib import Path, PurePosixPath
import re
import shlex
import signal
import subprocess
import sys


NAME = re.compile(r"plan/\d{4}-\d{2}-\d{2}-(\d+)-[a-z0-9-]+\.md")
PLAN = re.compile(r"plan/[^/]*\.md")
COMMAND = re.compile(r"`([^\n]+)` → (.+)")
MARKER = re.compile(r"<!-- plan-gate:(start|end) (\S+) -->")
DONE_WHEN_FROM = 3517  # plans from this issue on carry a checked Done when table
LOCKED_FROM = 3522
SINGLE_FROM = 3767  # routine plans may stand alone (no intent/spec); files: is enforced
CHECK = re.compile(r"`cmd(?:@([A-Za-z0-9][A-Za-z0-9._-]*))?: ([^`]+)`")
POST_MERGE_TIMEOUT = 300  # seconds per row


def git(*args, check=True):
    return subprocess.run(["git", *args], capture_output=True, check=check)


def revision(rev):
    return (
        git("rev-parse", "--verify", "--end-of-options", rev + "^{commit}")
        .stdout.decode()
        .strip()
    )


def selection(base, head, branch, paths):
    fields = iter(
        os.fsdecode(
            git("diff", "--name-status", "-z", "-M", base + "..." + head, "--").stdout
        ).split("\0")[:-1]
    )
    changed, plans, removed = set(), set(), set()
    for status in fields:
        path = next(fields)
        changed.add(path)
        if status.startswith("R"):
            old, path = path, next(fields)
            changed.add(path)
            if covered(old) and not covered(path):
                removed.add(old)
        if status == "D":
            if covered(path):
                removed.add(path)
        elif PLAN.fullmatch(path):
            plans.add(path)
    if not paths and (match := re.fullmatch(r"[^/]+/(\d+)-.+", branch)):
        number = match[1]
        names = os.fsdecode(
            git("ls-tree", "-z", "--name-only", head + ":plan", check=False).stdout
        )
        branch_plans = {
            "plan/" + p
            for p in names.split("\0")
            if re.fullmatch(rf"\d{{4}}-\d\d-\d\d-{number}-[^/]*\.md", p)
        }
        plans.update(branch_plans)
        if not branch_plans and int(number) >= 3360:
            print(f"no plan for #{number}", file=sys.stderr)
    implementing = any(not p.startswith(("intent/", "spec/", "plan/")) for p in changed)
    if paths:
        removed.intersection_update(paths)
        plans = set(paths) - removed
    return sorted(plans), removed, implementing


def covered(path):
    match = NAME.fullmatch(path)
    return bool(match and int(match[1]) >= 3360)


def scalar(raw):
    raw = raw.strip()
    if raw.startswith(('"', "'")):
        value, closed, comment = raw[1:].partition(raw[0])
        if not closed or (comment.strip() and not comment.lstrip().startswith("#")):
            raise ValueError("invalid quoted frontmatter value")
        return value.strip()
    return raw.partition("#")[0].strip()


def plan_lines(lines):
    fence = ""
    for line in lines:
        if fence:
            yield line, True
            if re.fullmatch(r" *" + fence[0] + "{" + str(len(fence)) + r",}\s*", line):
                fence = ""
        elif match := re.match(r" *(`{3,}|~{3,})", line):
            fence = match[1]
            yield line, True
        else:
            yield line, False


def canonical(source):
    lines = source.splitlines()
    start = (
        lines.index("---", 1) + 1 if lines[:1] == ["---"] and "---" in lines[1:] else 0
    )
    lines = source.splitlines(keepends=True)
    kept = lines[:start]
    record = False
    for line, fenced in plan_lines(lines[start:]):
        if not fenced and line.startswith("## "):
            record = line[3:].strip() in {"Evidence", "Deviations", "Review triage"}
        if not record:
            kept.append(line)
    return "".join(kept)


def approval_commit(path, slug, head):
    """Return the plan's Git object name at the newest approval commit."""
    subject = re.compile(rf"docs\(plan\): approve {re.escape(slug)} \(#\d+\)")
    history = git("log", "--format=%H %s", head).stdout.decode(errors="surrogateescape")
    for line in history.split("\n"):
        commit, _, message = line.partition(" ")
        if subject.fullmatch(message):
            return f"{commit}:{path}"
    return None


def skip_field(skipped, field):
    if skipped is not None and field not in skipped:
        skipped.append(field)


def loose_steps(lines, skipped):
    explicit = re.compile(
        r"^(?:(?:###\s+Step\s+(?=\d+\s*[:.(])|(?:- )?\*\*Step\s+)"
        r"(\d+)(?=[:.(]|\s|\*\*|$)\s*(?:\([^)]*\))?\.?|###\s+(\d+)\.)(.*)"
    )
    matches = [match for line in lines if (match := explicit.match(line))]
    if matches:
        entries = (
            (
                int(match[1] or match[2]),
                match[3].replace("**", "").strip().removeprefix(":").strip(),
            )
            for match in matches
        )
    else:
        entries = (
            (int(match[1]), match[2].rstrip())
            for line in lines
            if (match := re.match(r"^(\d+)\.\s*(.*)", line))
        )
    steps = {}
    for n, text in entries:
        if n in steps:
            skip_field(skipped, "steps")
            break
        steps[n] = f"{n}. {text}"
    return steps


def parse_plan(source, strict=True, skipped=None):
    lines = source.splitlines()
    if not lines or lines[0] != "---" or "---" not in lines[1:]:
        raise ValueError("missing frontmatter")
    end = lines.index("---", 1)
    fields, tiers, reviewers = {}, {}, Counter()
    key = None
    unkeyed_tier = False
    for line in lines[1:end]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if match := re.match(r"^([\w-]+):(.*)$", line):
            key = match[1]
            fields[key] = match[2]
        elif key == "tiers":
            match = re.fullmatch(r"\s+(\d+):\s*(.*)", line)
            try:
                if not match or int(match[1]) in tiers:
                    raise ValueError("invalid tier entry")
                words = scalar(match[2]).split()
                word = words[0] if words else ""
                if not strict:
                    word = word.rstrip(":,—")
                if word not in {"light", "standard", "heavy"}:
                    raise ValueError("invalid tier word")
                tiers[int(match[1])] = word
            except ValueError:
                if strict:
                    raise
                skip_field(skipped, "tiers")
                if match:
                    tiers[int(match[1])] = None
                else:
                    unkeyed_tier = True
        elif key == "reviewers":
            match = re.fullmatch(r"\s*-\s+(.+)", line)
            try:
                entry = scalar(match[1]) if match else ""
                review = re.match(r"([\w-]+)(?:\s+\(([\w-]+)\))?(?=\s|$)", entry)
                if not review:
                    raise ValueError("invalid reviewer")
            except ValueError:
                if strict:
                    raise
                skip_field(skipped, "reviewers")
                continue
            reviewers["-".join(s for s in review.groups() if s)] += 1

    sections = defaultdict(list)
    section = ""
    for line, fenced in plan_lines(lines[end + 1 :]):
        if fenced:
            continue
        if line.startswith("## "):
            section = line[3:].strip()
            if not strict and section == "Evidence":
                sections.setdefault(section, [])
        elif line.strip():
            sections[section].append(line)
    if not strict:
        numbered = loose_steps(sections["Steps"], skipped)
        if "tiers" in fields and (unkeyed_tier or set(tiers) != set(numbered)):
            skip_field(skipped, "tiers")
            tiers.clear()
        return fields, list(numbered.values()), tiers, reviewers, sections
    steps = []
    for line in sections["Steps"]:
        if match := re.match(r"^(\d+)\.\s*(.*)", line):
            if int(match[1]) != len(steps) + 1:
                raise ValueError("unsupported step format")
            steps.append(line.rstrip())
        elif re.match(r"^(?:###\s+\d+\.|- \*\*Step \d+:)", line):
            raise ValueError("unsupported step format")
    if not steps:
        raise ValueError("unsupported step format")
    if "tiers" in fields and set(tiers) != set(range(1, len(steps) + 1)):
        raise ValueError("tier keys do not match steps")
    return fields, steps, tiers, reviewers, sections


def done_when(sections, strict=True, skipped=None):
    """The plan's Done when table as [(id, text, when)], in order."""
    rows = []
    for line in sections.get("Done when", []):
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if not line.lstrip().startswith("|") or set(cells[0]) <= set("-: "):
            continue
        if cells[0] == "Outcome":
            continue
        match = re.fullmatch(r"(O\d+)\s+(.*)", cells[0])
        if not match or len(cells) != 3 or cells[-1] not in {"pre-merge", "post-merge"}:
            if strict:
                raise ValueError("invalid Done when row")
            skip_field(skipped, "done-when")
            return []
        rows.append((match[1], match[2].strip(), cells[-1]))
    return rows


def post_merge(source, timeout=POST_MERGE_TIMEOUT):
    """Run the plan's post-merge checks: (checklist lines, whether every post-merge row passed)."""
    sections = parse_plan(source, strict=False)[4]
    done_when(sections)  # a malformed table raises before any command runs
    lines, passed = [], True
    for line in sections.get("Done when", []):
        if not line.lstrip().startswith(
            "|"
        ):  # done_when() skips these too; never run a row it did not check
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        match = re.fullmatch(r"(O\d+)\s+(.*)", cells[0])
        if not match or len(cells) != 3 or cells[-1] != "post-merge":
            continue
        head = f"- [ ] {match[1]} {match[2].strip()} — "
        check = CHECK.search(cells[1])
        if not check:
            lines.append(head + "manual: " + cells[1])
            passed = False
            continue
        host, cmd = check[1], check[2].strip()
        argv = ["bash", "-c", cmd]
        if host:
            argv = [
                "ssh",
                "-o",
                "BatchMode=yes",
                "--",
                host,
                "bash",
                "-c",
                shlex.quote(cmd),
            ]
        shown = f"`{cmd}`" + (f" on {host}" if host else "")
        # Its own process group, so a timeout stops the check's children too.
        child = subprocess.Popen(
            argv,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            start_new_session=True,
        )
        try:
            out, err = child.communicate(timeout=timeout)
            run = subprocess.CompletedProcess(argv, child.returncode, out, err)
        except subprocess.TimeoutExpired:
            os.killpg(child.pid, signal.SIGKILL)
            child.communicate()
            lines.append(f"{head}{shown} → unknown (timeout)")
            passed = False
            continue
        if run.returncode == 75:
            lines.append(f"{head}{shown} → unknown (exit 75)")
            passed = False
            continue
        last = next(
            (
                x.strip()
                for x in reversed((run.stdout or run.stderr).splitlines())
                if x.strip()
            ),
            "",
        )[:120]
        if run.returncode == 0:
            head = head.replace("[ ]", "[x]", 1)
        else:
            passed = False
        lines.append(f"{head}{shown} → exit {run.returncode}: {last}")
    return lines, passed


def frontmatter_field(source, name):
    lines = source.splitlines()
    if lines and lines[0] == "---" and "---" in lines[1:]:
        for line in lines[1 : lines.index("---", 1)]:
            if match := re.match(rf"^{name}:(.*)$", line):
                return scalar(match[1])
    raise ValueError(f"missing {name}: field")


def outcome_ids(lines):
    """The O1..On ids of Proposed outcome bullets, which must all have one."""
    ids = []
    for line in lines:
        if re.match(r" {0,3}[-*+]\s", line):
            match = re.match(r"- \*\*O(\d+)\.\*\*\s+\S", line)
            if not match:
                raise ValueError("intent outcome without an id")
            ids.append(f"O{match[1]}")
    if ids != [f"O{n}" for n in range(1, len(ids) + 1)] or not ids:
        raise ValueError("intent outcome ids are not O1..On")
    return ids


def intent_ids(fields, head, sections=None):
    """The intent's outcome ids; a single-file plan (no spec:) carries its own."""
    spec = scalar(fields.get("spec", ""))
    if not spec:
        if sections is None:
            raise ValueError("missing spec: field")
        return outcome_ids(sections["Proposed outcome"])
    intent = frontmatter_field(git("show", f"{head}:{spec}").stdout.decode(), "intent")
    lines, section, fence = [], "", ""
    for line in git("show", f"{head}:{intent}").stdout.decode().splitlines():
        if fence:
            if line.strip().startswith(fence):
                fence = ""
        elif match := re.match(r" *(`{3,}|~{3,})", line):
            fence = match[1]
        elif line.startswith("## "):
            section = line[3:].strip()
        elif section == "Proposed outcome":
            lines.append(line)
    return outcome_ids(lines)


def plan_status(path, loose=False):
    """The plan's state from the working tree, for --status-json; runs no git command."""
    source = Path(path).read_text()
    skipped = []
    fields, steps, tiers, _, sections = parse_plan(
        source, strict=not loose, skipped=skipped
    )
    unknown = loose and "Evidence" not in sections
    items = defaultdict(list)
    for line in sections.get("Evidence", []):
        if match := re.fullmatch(r"- (\d+|O\d+)( red)?:\s*(.*)", line.rstrip()):
            key = match[1] if match[1][0] == "O" else str(int(match[1]))
            items[key, bool(match[2])].append(match[3].strip())
        elif loose and (
            # Only the opening matters: agent-mcp wraps long parentheses onto the next line.
            match := re.match(
                r"- (\d+) (?:green:|\((?:not needed|passed|done)\b)\s*(.*)",
                line.rstrip(),
            )
        ):
            rest = match[2].partition("):")[2] if "):" in match[2] else match[2]
            items[str(int(match[1])), False].append(rest.strip(" ,") or match[0])
    rows, seen = [], False
    for n, line in enumerate(steps, 1):
        if loose:
            n = int(line.partition(".")[0])
        done = bool(items[str(n), False])
        state = "done" if done else "left" if seen else "in-progress"
        seen = seen or not done
        rows.append(
            {
                "n": n,
                "text": re.sub(r"^\d+\.\s*", "", line),
                "tier": tiers.get(n),
                "state": "unknown" if unknown else state,
                "evidence": items[str(n), False],
                "red": items[str(n), True],
            }
        )
    match = NAME.fullmatch("plan/" + Path(path).name)
    status = scalar(fields.get("status", ""))
    outcomes = done_when(sections, strict=not loose, skipped=skipped)
    data = {
        "plan": path,
        "issue": int(match[1]) if match else None,
        "status": status,
        "steps": rows or None,
        "outcomes": None
        if "done-when" in skipped
        else [
            {"id": o, "text": text, "when": when, "evidence": items[o, False]}
            for o, text, when in outcomes
        ],
        "deviations": sections["Deviations"],
        "triage": sections["Review triage"],
    }
    if loose:
        try:
            done_when(parse_plan(source)[4])
        except ValueError:
            data["strict"] = False
        else:
            data["strict"] = True
        data["skipped"] = skipped
    return data


def declared_files(source):
    """The plan's `files:` frontmatter entries, as written."""
    entries, inside = [], False
    for line in source.splitlines()[1:]:
        if line == "---":
            break
        if re.match(r"^[\w-]+:", line):
            inside = line.startswith("files:")
        elif inside and (match := re.fullmatch(r"\s+-\s+(.+)", line)):
            entries.append(scalar(match[1]))
    return entries


def changed_files(base, head="HEAD"):
    """Paths changed on the branch since its merge base with base."""
    out = git(
        "diff", "--name-only", "--no-renames", "-z", f"{base}...{head}"
    ).stdout.decode()
    return [f for f in out.split("\0") if f]


def report(path, base):
    """A Markdown report of the plan against the diff since base, ending in a gap count."""
    data = plan_status(path)
    cell = lambda items: "; ".join(items).replace("|", "\\|")  # noqa: E731
    sha = re.compile(r"[0-9a-f]{7,40}")
    lines = [
        f"# Report: {Path(path).stem} (base {base})",
        "",
        "## Steps",
        "",
        "| Step | Tier | State | Evidence | Red | Commits |",
        "|---|---|---|---|---|---|",
    ]
    for step in data["steps"]:
        commits = [i for i in step["evidence"] if sha.fullmatch(i)]
        other = [i for i in step["evidence"] if i not in commits]
        lines.append(
            f"| {step['n']} | {step['tier'] or ''} | {step['state']} | {cell(other)} "
            f"| {cell(step['red'])} | {cell(commits)} |"
        )
    open_outcomes = 0
    lines += ["", "## Done when", ""]
    if not data["outcomes"]:
        lines.append("None (no Done when table).")
    else:
        lines += ["| Outcome | State |", "|---|---|"]
        for o in data["outcomes"]:
            if o["when"] == "post-merge":
                state = "after merge"
            else:
                state = "proven" if o["evidence"] else "open"
                open_outcomes += not o["evidence"]
            lines.append(f"| {o['id']} {o['text']} | {state} |")
    changed = changed_files(base)
    declared = declared_files(Path(path).read_text())
    own = {
        f"{d}/{Path(path).name}" for d in ("intent", "spec", "plan")
    }  # the task's own artifacts
    undeclared = [
        f
        for f in changed
        if f not in own and not any(fnmatch.fnmatchcase(f, d) for d in declared)
    ]
    unused = [
        d for d in declared if not any(fnmatch.fnmatchcase(f, d) for f in changed)
    ]
    lines += ["", "## Files", ""]
    lines += [f"- not declared: `{f}`" for f in undeclared]
    lines += [f"- declared, unchanged: `{d}`" for d in unused]
    lines += [] if undeclared or unused else ["- every changed file is declared"]
    lines += ["", "## Deviations", "", *(data["deviations"] or ["None."])]
    findings = [t for t in data["triage"] if re.search(r"=> (rejected|deferred):", t)]
    lines += ["", "## Findings not fixed", "", *(findings or ["None."])]
    deferred = sum("=> deferred:" in t for t in findings)
    left = sum(step["state"] != "done" for step in data["steps"])
    lines += ["", f"Gaps: {len(undeclared) + open_outcomes + left + deferred}"]
    return "\n".join(lines)


def valid_item(item, head):
    if match := COMMAND.fullmatch(item):
        return bool(match[1].strip() and match[2].strip())
    if re.fullmatch(r"[0-9a-fA-F]{7,40}", item):
        return git("cat-file", "-t", item, check=False).stdout == b"commit\n"
    path = PurePosixPath(item)
    return bool(
        item
        and not path.is_absolute()
        and ".." not in path.parts
        and git("cat-file", "-e", head + ":" + item, check=False).returncode == 0
    )


def evidence(lines, steps, tiers, head, errors, outcomes=()):
    items = defaultdict(list)
    for line in lines:
        if match := re.fullmatch(r"- (O\d+):\s*(.*)", line.rstrip()):
            if match[1] not in outcomes:
                errors.append("invalid evidence line")
                continue
            items[match[1], False].append(match[2].strip())
            if not valid_item(match[2].strip(), head):
                errors.append(f"invalid evidence for outcome {match[1]}")
            continue
        match = re.fullmatch(r"- (\d+)( red)?:\s*(.*)", line.rstrip())
        if not match or not 1 <= int(match[1]) <= len(steps):
            errors.append("invalid evidence line")
            continue
        n, red, item = int(match[1]), bool(match[2]), match[3].strip()
        items[n, red].append(item)
        if not valid_item(item, head) or (red and not COMMAND.fullmatch(item)):
            errors.append(f"invalid evidence for step {n}")
    for n in range(1, len(steps) + 1):
        if not items[n, False]:  # a red run alone proves nothing passed
            errors.append(f"missing evidence for step {n}")
        if tiers.get(n) == "heavy" and not items[n, True]:
            errors.append(f"missing red evidence for step {n}")
    return items


def triage(lines, reviewers, head, errors):
    rounds, findings = {}, defaultdict(list)
    prefix = r"- ([\w-]+) r(\d+)"
    for line in lines:
        if match := re.fullmatch(
            prefix + r": (?:(\d+) findings?|not obtained \((.*\S.*)\))", line.rstrip()
        ):
            key = match[1], int(match[2])
            if key in rounds:
                errors.append("duplicate review round")
            rounds[key] = int(match[3] or 0)
            continue
        match = re.fullmatch(prefix + r" F(\d+) (.+)", line.rstrip())
        if not match:
            errors.append("invalid triage line")
            continue
        findings[match[1], int(match[2])].append(int(match[3]))
        description, separator, outcome = match[4].rpartition("=>")
        description, outcome = description.strip(), outcome.strip()
        blocker = description.startswith("[blocker]")
        if not separator or not description.removeprefix("[blocker]").strip():
            errors.append("incomplete finding")
        elif fixed := re.fullmatch(r"fixed \((.+)\)", outcome):
            if not valid_item(fixed[1], head):
                errors.append("invalid fixed evidence")
        elif not (
            re.fullmatch(r"rejected: \S.*", outcome)
            or (not blocker and re.fullmatch(r"deferred: #\d+", outcome))
        ):
            errors.append("invalid finding outcome")
    for key in reviewers - Counter(provider for provider, _ in rounds):
        errors.append(f"missing round for {key}")
    for key in findings.keys() | rounds.keys():
        ids = sorted(findings[key])
        if len(ids) != rounds.get(key) or any(i != n for n, i in enumerate(ids, 1)):
            errors.append(f"invalid findings for {key[0]} r{key[1]}")


def render(
    path, repo, branch, steps, items, lines, rows=(), kinds=("intent", "spec", "plan")
):
    slug = Path(path).stem
    base = f"https://github.com/{repo}/blob/{branch}"
    links = " · ".join(f"[{kind.title()}]({base}/{kind}/{slug}.md)" for kind in kinds)
    summary = [f"<!-- plan-gate:start {slug} -->", links, "Steps:"]
    for n, step in enumerate(steps, 1):
        summary.append(
            f"{step} — evidence: {', '.join(items[n, False])}; red: {', '.join(items[n, True])}".rstrip()
        )
    if rows:
        summary.append("Done when:")
        summary += [
            f"{o} {text} — evidence: {', '.join(items[o, False])}"
            for o, text, when in rows
            if when == "pre-merge"
        ]
        summary += [
            f"- [ ] {o} {text} — after merge"
            for o, text, when in rows
            if when == "post-merge"
        ]
    return "\n".join(
        [*summary, "Review triage:", *lines, f"<!-- plan-gate:end {slug} -->"]
    )


def check_body(body, blocks, errors):
    seen = Counter()
    start = None
    lines = [line.rstrip() for line in body.replace("\r\n", "\n").split("\n")]
    for i, line in enumerate(lines):
        if not (match := MARKER.fullmatch(line)):
            continue
        kind, slug = match.groups()
        if kind == "start":
            if start is not None:
                errors.append("overlapping block")
            start = i
            seen[slug] += 1
            if slug not in blocks:
                errors.append(f"unknown block: {slug}")
        else:
            if start is None or "\n".join(lines[start : i + 1]) != blocks.get(slug):
                errors.append(f"stale block: {slug}")
            start = None
    if start is not None:
        errors.append("unterminated block")
    for slug in blocks:
        if seen[slug] != 1:
            errors.append(f"{'duplicated' if seen[slug] else 'missing'} block: {slug}")


def origin():
    url = (
        git("remote", "get-url", "origin").stdout.decode().strip().removesuffix(".git")
    )
    match = re.search(r"github\.com[/:]([^/]+/[^/]+)$", url)
    if not match:
        raise ValueError("use --repo to specify the GitHub repository")
    return match[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in (
        "event",
        "body-file",
        "pr-body",
        "base",
        "head",
        "branch",
        "repo",
        "status-json",
        "report",
        "post-merge",
        "tick",
    ):
        parser.add_argument("--" + option)
    parser.add_argument("plans", nargs="*")
    args = parser.parse_args()
    if args.post_merge:
        # The plan as merged, never the working tree: only reviewed commands run.
        try:
            source = git(
                "show", f"{args.base or 'origin/main'}:{args.post_merge}"
            ).stdout.decode()
            lines, passed = post_merge(source)
        except (ValueError, subprocess.CalledProcessError) as error:
            print(f"post-merge: {error}", file=sys.stderr)
            return 2
        text = "".join(line + "\n" for line in lines)
        print(text, end="")
        if args.tick:
            if subprocess.run(
                ["gh", "issue", "comment", args.tick, "--body-file", "-"],
                input=text,
                text=True,
            ).returncode:
                print("post-merge: gh issue comment failed", file=sys.stderr)
                return 2
        return 0 if passed else 1
    if args.report:
        try:
            print(report(args.report, args.base or "origin/main"))
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            print(f"report: {error}", file=sys.stderr)
            return 2
        return 0
    if args.status_json:
        try:
            print(
                json.dumps(
                    plan_status(args.status_json, loose=True), ensure_ascii=False
                )
            )
        except (OSError, ValueError) as error:
            print(json.dumps({"plan": args.status_json, "error": str(error)}))
            return 2
        return 0
    base, head, branch, repo = args.base, args.head, args.branch, args.repo
    body = None
    if args.event:
        event = json.loads(Path(args.event).read_text())
        pr = event["pull_request"]
        base, head, branch = pr["base"]["sha"], pr["head"]["sha"], pr["head"]["ref"]
        body = "" if pr["body"] is None else pr["body"]
        repo = event["repository"]["full_name"]
        if not all(isinstance(x, str) for x in (base, head, branch, repo, body)):
            raise ValueError("invalid event fields")
    elif args.body_file:
        body = Path(args.body_file).read_text()
    if branch is None:
        ref = (
            git(
                "rev-parse",
                "--symbolic-full-name",
                "--verify",
                "--end-of-options",
                head or "HEAD",
            )
            .stdout.decode()
            .strip()
        )
        branch = (
            ref.removeprefix("refs/heads/")
            if ref
            else git("rev-parse", "--abbrev-ref", "HEAD").stdout.decode().strip()
        )
    head = revision(head or "HEAD")
    errors = []
    if args.pr_body:
        paths, implementing = [args.pr_body], True
    else:
        if not base or not (args.head or args.event):
            parser.error("supply --base and --head or --event")
        paths, removed, implementing = selection(
            revision(base), head, branch, args.plans
        )
        if implementing:
            errors.extend(f"removed covered plan: {p}" for p in sorted(removed))
        if body is None:
            print("body check skipped (no --body-file)")
    blocks = {}
    malformed = False
    scope, scoped = [], []  # files: of every plan the PR carries (#3767)
    for path in paths:
        try:
            if not (match := NAME.fullmatch(path)):
                raise ValueError("malformed plan name")
            if not args.pr_body:
                print(f"{'covered' if covered(path) else 'skipped'}: {path}")
            if not covered(path):
                continue
            source = git("show", head + ":" + path).stdout.decode()
            fields, steps, tiers, reviewers, sections = parse_plan(source)
            issue_value = re.split(
                r"\s+#", fields.get("issue", "").strip(), maxsplit=1
            )[0]
            issue = re.search(r"(\d+)$", issue_value.strip("\"'"))
            if not issue or int(issue[1]) != int(match[1]):
                raise ValueError("issue does not match name")
            status = scalar(fields.get("status", ""))
            if status not in {"draft", "approved"}:
                raise ValueError("invalid status")
            if (
                not args.pr_body
                and int(match[1]) >= LOCKED_FROM
                and status == "approved"
            ):
                approved = approval_commit(path, Path(path).stem, head)
                if approved is None:
                    errors.append(f"approved without an approval commit: {path}")
                else:
                    snapshot = git("show", approved, check=False)
                    if snapshot.returncode or canonical(
                        snapshot.stdout.decode()
                    ) != canonical(source):
                        errors.append(
                            f"plan changed after approval: {path}; re-approve"
                        )
            if "tiers" not in fields:
                errors.append("missing tiers")
            single = int(match[1]) >= SINGLE_FROM and not scalar(fields.get("spec", ""))
            if single:
                if "heavy" in tiers.values():
                    errors.append("heavy plan needs intent and spec")
                if not {"Why", "Proposed outcome", "Design"} <= set(sections):
                    errors.append(
                        "single-file plan needs ## Why, ## Proposed outcome and ## Design"
                    )
            rows = []
            if int(match[1]) >= DONE_WHEN_FROM:
                if "Done when" not in sections:
                    errors.append("missing Done when")
                rows = done_when(sections)
                if [o for o, _, _ in rows] != intent_ids(
                    fields, head, sections if single else None
                ):
                    errors.append("Done when ids do not match the intent")
            if implementing and not args.pr_body and int(match[1]) >= SINGLE_FROM:
                scope += [f"{d}/{Path(path).name}" for d in ("intent", "spec", "plan")]
                scope += declared_files(source)
                scoped.append(path)
            outcomes = [o for o, _, _ in rows]
            if implementing:
                if status == "draft":
                    errors.append("implementation with a draft plan")
                items = evidence(
                    sections["Evidence"], steps, tiers, head, errors, outcomes
                )
                for o, _, when in rows:
                    if when == "pre-merge" and not items[o, False]:
                        errors.append(f"missing evidence for outcome {o}")
                lines = sections["Review triage"]
                triage(lines, reviewers, head, errors)
                if args.pr_body or body is not None:
                    block = render(
                        path,
                        repo or origin(),
                        branch,
                        steps,
                        items,
                        lines,
                        rows,
                        ("plan",) if single else ("intent", "spec", "plan"),
                    )
                    blocks[Path(path).stem] = "\n".join(
                        line.rstrip() for line in block.split("\n")
                    )
                    if args.pr_body:
                        print(block)
        except ValueError as exc:
            errors.append(f"{path}: {exc}")
            malformed = True
    if scoped:
        for f in changed_files(revision(base), head):
            if not any(fnmatch.fnmatchcase(f, d) for d in scope):
                errors.append(f"not declared in files: {f} ({', '.join(scoped)})")
    if implementing and body is not None and not args.pr_body:
        check_body(body, blocks, errors)
    for error in errors:
        print(error, file=sys.stderr)
    return 2 if malformed else int(bool(errors))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (
        ValueError,
        OSError,
        KeyError,
        TypeError,
        subprocess.CalledProcessError,
    ) as exc:
        print(exc, file=sys.stderr)
        sys.exit(2)
