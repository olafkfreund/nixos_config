#!/usr/bin/env python3
"""Write the four dashboard notes of the Nexus vault (#3425).

    nexus-dashboard.py            write the notes into $VAULT/60 Reports/Dashboard
    nexus-dashboard.py selftest

Environment: VAULT, HOME, NEXUS_GH (the gh binary) and NEXUS_WAKAPI_PORT.
Standard library only; run with `python3 -I`.

A failure reaches a note or the log only as a fixed code (gh-failed, gh-timeout,
bad-json, not-set-up, connection-refused, http-<status>, parse-error). Exception
text, command output and file content are never written: they can hold a key or
a prompt.
"""

import base64
import collections
import configparser
import datetime as dt
import glob
import io
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

GAP = 15 * 60  # a longer silence in a session is a break
NAME = re.compile(r"[A-Za-z0-9._-]+")
LABEL = re.compile(r"[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*")
URL = re.compile(r"https://github\.com/[A-Za-z0-9._/#-]+")
SUFFIX = re.compile(r"-\d+(-\w+)?$")  # nixos-3425, agent-mcp-6-impl
DURATION = re.compile(r"(\d+):(\d\d):(\d\d)")
CHART_LINE = re.compile(r"^(x-axis \[.*\]|bar \[[0-9., ]*\]|line \[[0-9., ]*\])$")
RATE_LIMIT = re.compile(r"rate limit|HTTP 403|HTTP 429", re.I)
SEARCH_GAP = 2.2  # seconds per search request: GitHub allows 30 a minute
CAP = 1000  # the search API returns at most this many results
BAD = object()  # a gh answer that is not JSON
USAGE_FIELDS = ("runs", "failed", "timed_out", "cancelled", "tokens", "minutes")


class Fail(Exception):
    """A source failed. It carries one of the fixed codes and nothing else."""

    def __init__(self, code):
        super().__init__(code)
        self.code = code


def code_of(exc):
    """The fixed code for an exception, never its text."""
    return exc.code if isinstance(exc, Fail) else "parse-error"


class Env:
    def __init__(self, home, vault, gh, now, port=3456):
        self.home, self.vault, self.gh, self.now, self.port = home, vault, gh, now, port
        self.today = now.astimezone().date()
        monday = self.today - dt.timedelta(days=self.today.weekday())
        # The current ISO week and the five before it, oldest first.
        self.weeks = [monday - dt.timedelta(weeks=i) for i in range(5, -1, -1)]
        self.sleep = time.sleep
        self.clock = time.monotonic
        self.next_search = 0.0
        self.queries = 0
        self.cache = {}
        self.logs = []

    def log(self, text):
        self.logs.append(text)
        print(text, flush=True)


def attempt(env, source, load):
    """(value, None), or (None, code) when the source fails. Only the code is logged."""
    try:
        return load(), None
    except Exception as exc:  # the exception text is dropped on purpose
        code = code_of(exc)
        env.log(f"{source} unavailable: {code}")
        return None, code


def memo(env, key, load):
    """One result per run for a source that two notes share; a failure is shared too."""
    if key not in env.cache:
        try:
            env.cache[key] = (load(), None)
        except Exception as exc:
            env.cache[key] = (None, code_of(exc))
    value, code = env.cache[key]
    if code:
        raise Fail(code)
    return value


def put(path, text, mode=0o444):
    """Atomic: a hidden temp file in the destination folder, then a rename."""
    folder = os.path.dirname(path)
    os.makedirs(folder, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".tmp.", dir=folder)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


# --- markdown ---------------------------------------------------------------


class Raw(str):
    """Markdown that a table cell takes as it is."""


def number(value):
    return type(value) in (int, float)


def num(value):
    return str(round(value, 2)) if isinstance(value, float) else str(value)


def hours(seconds):
    return seconds / 3600


def cell(value):
    if isinstance(value, Raw):
        return value
    text = re.sub(r"\s+", " ", num(value)).strip()
    for old, new in (("\\", "\\\\"), ("|", "\\|"), ("[", "\\["), ("<", "&lt;")):
        text = text.replace(old, new)
    return text


def table(headers, rows):
    out = ["| " + " | ".join(headers) + " |", "|" + " --- |" * len(headers)]
    out += ["| " + " | ".join(cell(c) for c in row) + " |" for row in rows]
    return out + [""]


def warn(source, code):
    return f"> [!warning] {source} unavailable: {code}"


def chart(kind, labels, series, headers, rows=None):
    """A Mermaid xychart and, below it, a table with the same numbers."""
    if not labels:
        return ["No data.", ""]
    quoted = ", ".join(
        '"' + re.sub(r"[^A-Za-z0-9 ._/()-]", "_", str(x))[:40] + '"' for x in labels
    )
    out = ["```mermaid", "xychart-beta", f"x-axis [{quoted}]"]
    out += [f"{kind} [" + ", ".join(num(v) for v in values) + "]" for values in series]
    if rows is None:
        rows = [[x, *(values[i] for values in series)] for i, x in enumerate(labels)]
    return out + ["```", ""] + table(headers, rows)


def top(counts, limit):
    return sorted(
        ((k, v) for k, v in counts.items() if v), key=lambda kv: (-kv[1], kv[0])
    )[:limit]


def parse_time(value):
    if not isinstance(value, str):
        return None
    try:
        when = dt.datetime.fromisoformat(value)
    except ValueError:
        return None
    return when if when.tzinfo else when.replace(tzinfo=dt.timezone.utc)


def week_label(monday):
    return "%d-W%02d" % monday.isocalendar()[:2]


# --- GitHub -----------------------------------------------------------------


def gh_runner(binary):
    def gh(*args):
        try:
            done = subprocess.run(
                [binary, *args],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                timeout=120,
            )
        except subprocess.TimeoutExpired:
            raise Fail("gh-timeout") from None
        except OSError:
            raise Fail("gh-failed") from None
        if done.returncode != 0:  # stderr is only classified, never kept
            limited = RATE_LIMIT.search(done.stderr.decode("utf-8", "replace"))
            raise Fail("gh-rate-limited" if limited else "gh-failed")
        return done.stdout.decode("utf-8", "replace")

    return gh


def search_requests(args, found=None):
    """GitHub search requests one gh call made: gh search pages 100 at a time and
    stops at a short page, so the result length tells how many pages it fetched."""
    if args and args[0] == "search":
        limit = int(args[args.index("--limit") + 1]) if "--limit" in args else 30
        most = max(1, -(-limit // 100))
        if isinstance(found, list):
            return min(most, len(found) // 100 + 1)
        return most
    return 1 if any(str(a).startswith("search/") for a in args) else 0


def gh_json(env, *args):
    """gh's JSON. Searches are paced to about 27 requests a minute, and a
    rate-limited search waits a minute and is tried once more."""
    searching = search_requests(args) > 0
    for retry in (False, True):
        if searching:
            wait = env.next_search - env.clock()
            if wait > 0:
                env.sleep(wait)
        env.queries += 1
        try:
            text = env.gh(*args)
        except Fail as exc:
            if searching:
                env.next_search = env.clock() + SEARCH_GAP
            if not searching or retry or exc.code != "gh-rate-limited":
                raise
            env.sleep(61)
            env.next_search = env.clock()  # the cooldown is the wait
            continue
        try:
            found = json.loads(text)
        except ValueError:
            found = BAD
        if searching:
            env.next_search = env.clock() + SEARCH_GAP * search_requests(args, found)
        if found is BAD:
            raise Fail("bad-json")
        return found


def repos(env):
    """(login, [{name, pushedAt}]) of the non-archived repositories, cached for a day."""

    def load():
        path = os.path.join(env.home, ".cache/obsidian-dashboard/repos.json")
        try:
            if 0 <= env.now.timestamp() - os.stat(path).st_mtime < 86400:
                with open(path, encoding="utf-8") as f:
                    data = json.load(f)
                return data["login"], data["repos"]
        except (OSError, ValueError, KeyError, TypeError):
            pass
        env.queries += 1
        login = env.gh("api", "user", "--jq", ".login").strip()
        if not NAME.fullmatch(login):
            raise Fail("bad-json")
        listed = gh_json(
            env,
            "repo",
            "list",
            login,
            "--no-archived",
            "--limit",
            "1000",
            "--json",
            "name,pushedAt",
        )
        found = [
            {"name": r["name"], "pushedAt": r.get("pushedAt")}
            for r in listed
            if NAME.fullmatch(str(r["name"]))
        ]
        put(path, json.dumps({"login": login, "repos": found}), 0o600)
        return login, found

    return memo(env, "repos", load)


def search(env, what, *flags):
    """(open issues or pull requests, {capped repository}).

    Exactly 1,000 results is the cap: ask again per repository, and a repository
    that still returns 1,000 is capped.
    """
    tail = ("--limit", str(CAP), "--json", "repository,title,labels,createdAt,url")
    found = gh_json(env, "search", what, *flags, *tail)
    capped = set()
    if len(found) == CAP:
        login, listed = repos(env)
        found = []
        for repo in listed:
            more = gh_json(
                env, "search", what, *flags, "--repo", f"{login}/{repo['name']}", *tail
            )
            if len(more) == CAP:
                capped.add(repo["name"])
            found += more
    return found, capped


def item_row(env, item):
    url = str(item.get("url", ""))
    return (
        item["repository"]["name"],
        item["title"],
        ", ".join(label["name"] for label in item.get("labels") or []),
        (env.now - parse_time(item["createdAt"])).days,
        Raw(f"[link]({url})") if URL.fullmatch(url) else "",
    )


def github_work(env):
    before = env.queries
    login, _ = repos(env)
    flags = ("--owner", login, "--state", "open", "--archived=false")
    found, issues_capped = search(env, "issues", *flags)
    issues = sorted((item_row(env, i) for i in found), key=lambda r: r[3])
    found, prs_capped = search(env, "prs", *flags)
    prs = sorted((item_row(env, i) for i in found), key=lambda r: r[3])
    per_repo = collections.Counter(row[0] for row in issues)
    most = top(per_repo, 15)

    def least(n, capped):
        return f"at least {n}" if capped else str(n)

    body = [
        f"{least(len(issues), issues_capped)} open issues and {least(len(prs), prs_capped)}"
        f" open pull requests in non-archived repositories, from {env.queries - before} GitHub queries.",
        "",
        "## Open issues per repository",
        "",
        *chart(
            "bar",
            [f"{k} (capped)" if k in issues_capped else k for k, _ in most],
            [[v for _, v in most]],
            ["Repository", "Open issues"],
            [[k, f"≥{CAP}" if k in issues_capped else v] for k, v in most],
        ),
        "## Open pull requests",
        "",
        *table(["Repository", "Title", "Labels", "Age (days)", "Link"], prs),
        "## Open issues",
        "",
    ]
    for repo in sorted(per_repo):
        rows = [row[1:] for row in issues if row[0] == repo]
        body += [
            f"### {cell(repo)}",
            "",
            *table(["Title", "Labels", "Age (days)", "Link"], rows),
        ]
    counters = {"open_issues": len(issues), "open_prs": len(prs)}
    if issues_capped:
        counters["open_issues_capped"] = "true"
    if prs_capped:
        counters["open_prs_capped"] = "true"
    return counters, body


def commits(env):
    """([(day, repo)], {capped week}) over the six displayed weeks.

    Past weeks are cached on disk for a week; the current week is always fetched.
    """

    def pages(query, probe=False):
        """(total, items, complete). Complete: GitHub said so and every result it
        can give (up to 1,000) arrived."""
        items, total, partial = [], 0, False
        for page in range(1, 11):  # the search API stops at 1,000 results
            data = gh_json(
                env, "api", "-X", "GET", "search/commits", "-f", f"q={query}",
                "-f", "sort=committer-date", "-f", "order=desc", "-f", "per_page=100", "-f", f"page={page}",
            )  # fmt: skip
            total = data["total_count"]
            items += data["items"]
            partial = partial or data.get("incomplete_results") is True
            if (probe and total > CAP) or len(data["items"]) < 100:
                break
        return total, items, not partial and len(items) >= min(total, CAP)

    def days_of(items):
        return [
            (
                parse_time(i["commit"]["committer"]["date"]).astimezone().date(),
                i["repository"]["name"],
            )
            for i in items
        ]

    def cache_path(monday):
        return os.path.join(
            env.home, f".cache/obsidian-dashboard/commits-{monday.isoformat()}.json"
        )

    def cached(monday):
        """(days, capped) from a fresh, well-formed cache file, else None."""
        path = cache_path(monday)
        try:
            if env.now.timestamp() - os.stat(path).st_mtime >= 7 * 86400:
                return None
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            capped = data["capped"]
            days = [
                (dt.date.fromisoformat(day), repo)
                for day, repo in data["days"]
                if isinstance(repo, str) and NAME.fullmatch(repo)
            ]
            if not isinstance(capped, bool) or len(days) != len(data["days"]):
                return None
            return days, capped
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            return None

    def store(monday, found):
        put(
            cache_path(monday),
            json.dumps(
                {"days": [[d.isoformat(), r] for d, r in found[0]], "capped": found[1]}
            ),
            0o600,
        )

    def load():
        login, _ = repos(env)
        past = [m for m in env.weeks if m + dt.timedelta(days=6) < env.today]
        hits = {m: cached(m) for m in past}
        complete = False
        if not all(hits.values()):  # else only the current week is unknown
            total, items, complete = pages(
                f"author:{login} committer-date:>={env.weeks[0]}", probe=True
            )
            complete = complete and total <= CAP
        weeks = {}
        if complete:  # the whole window in one query: split it by week
            every = days_of(items)
            for monday in env.weeks:
                sunday = monday + dt.timedelta(days=6)
                found = [(d, r) for d, r in every if monday <= d <= sunday]
                weeks[monday] = (found, len(found) >= CAP)
                if monday in hits and hits[monday] is None:
                    store(monday, weeks[monday])
        for monday in env.weeks:
            if monday in weeks:
                continue
            if hits.get(monday):
                weeks[monday] = hits[monday]
                continue
            sunday = monday + dt.timedelta(days=6)
            total, items, whole = pages(
                f"author:{login} committer-date:{monday}..{sunday}"
            )
            weeks[monday] = (days_of(items), total >= CAP)
            if monday in hits and whole:  # never cache a short answer
                store(monday, weeks[monday])
        days = [pair for monday in env.weeks for pair in weeks[monday][0]]
        return days, {monday for monday in env.weeks if weeks[monday][1]}

    return memo(env, "commits", load)


def github_activity(env):
    days = [env.today - dt.timedelta(days=i) for i in range(29, -1, -1)]
    since = days[0].isoformat()
    login, listed = repos(env)
    body, counters, codes = ["The last 30 days.", ""], {}, []

    def closed(*args):
        found = gh_json(
            env, "search", *args, "--json", "closedAt,repository", "--limit", str(CAP)
        )
        days = [parse_time(item["closedAt"]).astimezone().date() for item in found]
        return days, len(found) == CAP

    def commit_days():
        found, capped = commits(env)
        # Only a capped week that overlaps the 30 days caps this total.
        hit = any(m + dt.timedelta(days=6) >= days[0] for m in capped)
        return [day for day, _ in found], hit

    for title, key, load in (
        ("Commits", "commits_30d", commit_days),
        ("Merged pull requests", "merged_prs_30d",
         lambda: closed("prs", "--author", login, "--merged-at", f">={since}")),
        ("Closed issues", "closed_issues_30d",
         lambda: closed("issues", "--owner", login, "--closed", f">={since}")),
    ):  # fmt: skip
        found, code = attempt(env, title, load)
        if code:
            codes.append(code)
            body += [f"## {title} per day", "", warn(title, code), ""]
            continue
        found, capped = found
        note = f" (capped at {CAP:,})" if capped else ""
        body += [f"## {title} per day{note}", ""]
        count = collections.Counter(found)
        values = [count[day] for day in days]
        counters[key] = sum(values)
        if capped:
            counters[f"{key}_capped"] = "true"
        body += [f"Total: {'≥' if capped else ''}{sum(values)}", ""]
        rows = [[day.isoformat(), value] for day, value in zip(days, values)]
        body += chart(
            "line", [day.strftime("%d") for day in days], [values], ["Day", title], rows
        )

    def failures():
        cutoff = env.now - dt.timedelta(days=30)
        active = [
            r["name"]
            for r in listed
            if (parse_time(r.get("pushedAt")) or cutoff) > cutoff
        ]
        count, unread = {}, []
        for name in active:
            try:
                count[name] = len(gh_json(
                    env, "run", "list", "-R", f"{login}/{name}", "--status", "failure",
                    "--created", f">={since}", "--json", "databaseId", "--limit", "1000",
                ))  # fmt: skip
            except Fail as exc:
                unread.append(exc.code)
        if active and len(unread) == len(active):
            raise Fail(unread[0])
        return count, len(unread)

    body += ["## CI failures per repository", ""]
    found, code = attempt(env, "CI failures", failures)
    if code:
        codes.append(code)
        body += [warn("CI failures", code), ""]
    else:
        count, unread = found
        most = top(count, 15)
        counters["ci_failures_30d"] = sum(count.values())
        body += chart(
            "bar",
            [k for k, _ in most],
            [[v for _, v in most]],
            ["Repository", "Failed runs"],
        )
        if unread:
            body += [f"{unread} repositories could not be read.", ""]
    if len(codes) == 4:
        raise Fail(codes[0])
    return counters, body


# --- agents -----------------------------------------------------------------


def name_of(value):
    return value if isinstance(value, str) and NAME.fullmatch(value) else "other"


def weekly_usage(env):
    """The newest agent-usage snapshot: labels and numbers only, never its free text."""
    pattern = os.path.join(
        glob.escape(env.home), ".local/state/agent-usage", "[0-9]" * 4 + "-??-??.json"
    )
    files = sorted(glob.glob(pattern))
    if not files:
        return ["No weekly usage snapshot.", ""]
    try:
        with open(files[-1], encoding="utf-8") as f:
            runs = json.load(f)["runs"]
    except ValueError:
        raise Fail("bad-json") from None
    rows = [
        [label, *(num(row[k]) if number(row.get(k)) else "" for k in USAGE_FIELDS)]
        for label, row in sorted(runs.items())
        if LABEL.fullmatch(label) and isinstance(row, dict)
    ]
    day = os.path.basename(files[-1])[:10]
    return [f"Snapshot of {day}.", "", *table(["Backend/kind", *USAGE_FIELDS], rows)]


def agent_work(env):
    days = [env.today - dt.timedelta(days=i) for i in range(13, -1, -1)]
    runs, states = collections.Counter(), collections.Counter()
    finished, good = collections.Counter(), collections.Counter()
    tokens = {day: [0, 0] for day in days}
    usage_seen = False
    pattern = os.path.join(
        glob.escape(env.home), ".local/state/agent-mcp/runs/*/meta.json"
    )
    for path in sorted(glob.glob(pattern)):
        # Only request.backend, request.kind, state, created_at, finished_at and
        # result.usage are looked at. The prompt and the answer are never touched.
        try:
            with open(path, encoding="utf-8") as f:
                meta = json.load(f)
            day = dt.datetime.fromtimestamp(meta["created_at"] / 1000).date()
        except (OSError, ValueError, KeyError, TypeError, OverflowError):
            continue
        if day not in tokens:
            continue
        request = meta.get("request") if isinstance(meta.get("request"), dict) else {}
        backend, kind = name_of(request.get("backend")), name_of(request.get("kind"))
        state = name_of(meta.get("state"))
        runs[day, backend] += 1
        states[backend, kind, state] += 1
        if number(meta.get("finished_at")):
            finished[backend] += 1
            good[backend] += state == "succeeded"
        result = meta.get("result") if isinstance(meta.get("result"), dict) else {}
        usage = result.get("usage") if isinstance(result.get("usage"), dict) else {}
        for index, key in enumerate(("input_tokens", "output_tokens")):
            if number(usage.get(key)):
                tokens[day][index] += usage[key]
                usage_seen = True

    short = [day.strftime("%d") for day in days]
    backends = sorted({backend for _, backend in runs})
    total = sum(runs.values())
    body = [
        f"{total} agent-mcp runs in the last 14 days. Prompts and answers are never read.",
        "",
    ]
    body += ["## Runs per day", ""]
    for backend in backends:
        values = [runs[day, backend] for day in days]
        rows = [[day.isoformat(), value] for day, value in zip(days, values)]
        body += [
            f"### {backend}",
            "",
            *chart("bar", short, [values], ["Day", "Runs"], rows),
        ]
    if not backends:
        body += ["No runs.", ""]

    done = [backend for backend in backends if finished[backend]]
    rates = [round(100 * good[b] / finished[b], 1) for b in done]
    rows = [[b, good[b], finished[b], rate] for b, rate in zip(done, rates)]
    body += ["## Success rate per backend", ""]
    body += chart(
        "bar", done, [rates], ["Backend", "Succeeded", "Finished", "Success %"], rows
    )

    body += ["## Tokens per day", ""]
    if usage_seen:
        series = [[tokens[day][i] for day in days] for i in (0, 1)]
        rows = [[day.isoformat(), *tokens[day]] for day in days]
        body += chart("line", short, series, ["Day", "Input", "Output"], rows)
    else:
        body += ["No usage recorded.", ""]

    body += ["## Runs by backend, kind and state", ""]
    body += table(
        ["Backend", "Kind", "State", "Runs"],
        [[*key, n] for key, n in sorted(states.items())],
    )
    body += ["## Weekly usage", ""]
    found, code = attempt(env, "Weekly usage", lambda: weekly_usage(env))
    body += [warn("Weekly usage", code), ""] if code else found
    counters = {
        "runs_14d": total,
        "input_tokens_14d": sum(t[0] for t in tokens.values()),
    }
    counters["output_tokens_14d"] = sum(t[1] for t in tokens.values())
    return counters, body


# --- time -------------------------------------------------------------------


def project_of(cwd):
    base = os.path.basename(cwd.rstrip("/")) if cwd else ""
    return SUFFIX.sub("", base) or base or "unknown"


def session_time(path, out):
    """Add a session log's active seconds to out[day, project].

    The file is streamed. Of each line only the timestamp and the cwd are kept;
    the message text is dropped with the line.
    """
    last, cwd = None, None
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            if not isinstance(event, dict):
                continue
            payload = (
                event.get("payload") if isinstance(event.get("payload"), dict) else {}
            )
            where = event.get("cwd") or payload.get("cwd")
            if isinstance(where, str) and where:
                cwd = where  # carries forward to the events without one
            when = parse_time(event.get("timestamp") or payload.get("timestamp"))
            if when is None:
                continue
            if last is not None and 0 < (when - last).total_seconds() <= GAP:
                out[when.astimezone().date(), project_of(cwd)] += (
                    when - last
                ).total_seconds()
            last = when


def cached_rows(entry):
    """[(date, project, seconds)] of a well-formed cache entry, else None."""
    try:
        if sorted(entry) != ["mtime", "seconds", "size"] or not number(entry["mtime"]):
            return None
        if type(entry["size"]) is not int or not isinstance(entry["seconds"], list):
            return None
        rows = []
        for row in entry["seconds"]:
            if not isinstance(row, list) or len(row) != 3:
                return None
            day, project, seconds = row
            ok = (
                isinstance(project, str)
                and len(project) <= 200
                and "\n" not in project
                and number(seconds)
                and seconds >= 0
            )
            if not ok:
                return None
            rows.append((dt.date.fromisoformat(day), project, seconds))
        return rows
    except (TypeError, ValueError, AttributeError):
        return None


def sessions(env):
    """Active seconds per (day, project). A log whose mtime and size are unchanged
    reuses its totals from ~/.cache; only day, project and seconds are cached."""
    path = os.path.join(env.home, ".cache/obsidian-dashboard/sessions.json")
    try:
        with open(path, encoding="utf-8") as f:
            cache = json.load(f)
        if not isinstance(cache, dict):
            cache = {}
    except (OSError, ValueError):
        cache = {}
    out, kept = collections.Counter(), {}
    oldest = time.mktime(env.weeks[0].timetuple())
    home = glob.escape(env.home)
    files = glob.glob(os.path.join(home, ".claude/projects/*/*.jsonl"))
    files += glob.glob(os.path.join(home, ".codex/sessions/**/*.jsonl"), recursive=True)
    for log in sorted(files):
        try:
            info = os.stat(log)
            if info.st_mtime < oldest:
                continue
            entry = cache.get(log)
            rows = cached_rows(entry) if isinstance(entry, dict) else None
            if (
                rows is None
                or entry["mtime"] != info.st_mtime
                or entry["size"] != info.st_size
            ):
                one = collections.Counter()
                session_time(log, one)
                rows = [(day, project, s) for (day, project), s in one.items()]
        except OSError:
            continue
        for day, project, seconds in rows:
            out[day, project] += seconds
        kept[log] = {
            "mtime": info.st_mtime,
            "size": info.st_size,
            "seconds": [
                [day.isoformat(), project, seconds] for day, project, seconds in rows
            ],
        }
    try:
        put(path, json.dumps(kept), 0o600)
    except OSError:
        pass  # the totals are still right; the next run parses again
    return out


def front_matter(path):
    out = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        if f.readline().strip() != "---":
            return out
        for _ in range(200):
            line = f.readline()
            if not line or line.strip() == "---":
                break
            key, colon, value = line.partition(":")
            if colon:
                out[key.strip().lower()] = value.strip().strip("\"'")
    return out


def meetings(env):
    out = collections.Counter()
    folder = os.path.join(env.vault, "20 Work/Clients")
    try:
        clients = sorted(
            c for c in os.listdir(folder) if os.path.isdir(os.path.join(folder, c))
        )
    except OSError:
        clients = []
    for path in sorted(
        glob.glob(os.path.join(glob.escape(env.vault), "30 Meetings/*/notes.md"))
    ):
        try:
            meta = front_matter(path)
            day = dt.date.fromisoformat(meta.get("date", "")[:10])
        except (OSError, ValueError):
            continue
        length = DURATION.fullmatch(meta.get("duration", ""))
        if not length:
            continue
        title = (
            meta.get("title", "") + " " + os.path.basename(os.path.dirname(path))
        ).lower()
        project = next((c for c in clients if c.lower() in title), "meetings")
        h, m, s = map(int, length.groups())
        out[day, project] += h * 3600 + m * 60 + s
    return out


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(
            req.full_url, code, "redirect refused", headers, fp
        )


def editor(env):
    parser = configparser.ConfigParser(interpolation=None)
    try:
        with open(os.path.join(env.home, ".wakatime.cfg"), encoding="utf-8") as f:
            parser.read_file(f)
        key = parser.get("settings", "api_key").strip()
    except (OSError, UnicodeError, configparser.Error):
        raise Fail("not-set-up") from None
    if not key:
        raise Fail("not-set-up")
    # Always loopback. api_url in the file is ignored, redirects are refused and no
    # proxy is used, so the key cannot be sent anywhere else.
    url = (
        f"http://127.0.0.1:{int(env.port)}/api/compat/wakatime/v1/users/current/summaries"
        f"?start={env.weeks[0]}&end={env.today}"
    )
    auth = "Basic " + base64.b64encode(key.encode()).decode()
    request = urllib.request.Request(url, headers={"Authorization": auth})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)
    try:
        with opener.open(request, timeout=10) as response:
            body = response.read(8 * 1024 * 1024)
    except urllib.error.HTTPError as exc:
        raise Fail(f"http-{int(exc.code)}") from None
    except OSError:
        raise Fail("connection-refused") from None
    out = collections.Counter()
    try:
        for day in json.loads(body)["data"]:
            date = dt.date.fromisoformat(
                str(day["range"].get("date") or day["range"]["start"])[:10]
            )
            for project in day.get("projects") or []:
                out[date, str(project["name"])] += float(project["total_seconds"])
    except (ValueError, KeyError, TypeError, AttributeError):
        raise Fail("bad-json") from None
    return out


def time_note(env):
    days = [env.today - dt.timedelta(days=i) for i in range(6, -1, -1)]
    labels = [week_label(monday) for monday in env.weeks]
    blocks, columns, counters = [], [], {}
    for name, key, unit, scale, load in (
        ("Agent sessions", "agent_hours_week", "Hours", hours, lambda: sessions(env)),
        ("Meetings", "meeting_hours_week", "Hours", hours, lambda: meetings(env)),
        ("Editor", "editor_hours_week", "Hours", hours, lambda: editor(env)),
        ("Commits (counts, not hours)", "commits_week", "Commits", int,
         lambda: collections.Counter(commits(env)[0])),
    ):  # fmt: skip
        blocks += [f"## {name}", ""]
        data, code = attempt(env, name, load)
        if code:
            columns.append(None)
            blocks += [warn(name, code)]
            if name == "Editor" and code in ("not-set-up", "connection-refused"):
                blocks += ["> Wakapi not set up."]
            blocks += [""]
            continue
        weeks = {}
        for (day, project), value in data.items():
            index = (day - env.weeks[0]).days // 7
            if 0 <= index < len(env.weeks):
                weeks.setdefault(project, [0] * len(env.weeks))[index] += value
        columns.append(
            [scale(sum(v for (d, _), v in data.items() if d == day)) for day in days]
        )
        now = top({project: scale(row[-1]) for project, row in weeks.items()}, 10)
        counters[key] = num(scale(sum(row[-1] for row in weeks.values())))
        blocks += [f"### Week {labels[-1]}", ""]
        blocks += chart(
            "bar", [k for k, _ in now], [[v for _, v in now]], ["Project", unit]
        )
        rows = [
            [p, *(scale(v) for v in weeks[p])]
            for p in sorted(weeks, key=lambda p: (-sum(weeks[p]), p))
        ]
        if unit == "Commits":
            capped = commits(env)[1]
            sums = [
                sum(row[i] for row in weeks.values()) for i in range(len(env.weeks))
            ]
            rows.append(
                [
                    "Total",
                    *(
                        "≥1000 (capped)" if m in capped else s
                        for m, s in zip(env.weeks, sums)
                    ),
                ]
            )
        blocks += ["### Per week", "", *table(["Project", *labels], rows)]
    week = [
        [
            day.isoformat(),
            *("n/a" if column is None else column[i] for column in columns),
        ]
        for i, day in enumerate(days)
    ]
    body = [
        "The sources overlap (an agent session inside an editor session counts in both),"
        " so they are shown side by side and never summed.",
        "",
        "## Last 7 days",
        "",
        *table(
            [
                "Day",
                "Agent sessions (h)",
                "Meetings (h)",
                "Editor (h)",
                "Commits (count)",
            ],
            week,
        ),
    ]
    if all(column is None for column in columns):
        raise Fail("all-sources-failed")
    return counters, body + blocks


# --- run --------------------------------------------------------------------

NOTES = (
    ("GitHub Work", github_work),
    ("GitHub Activity", github_activity),
    ("Agent Work", agent_work),
    ("Time", time_note),
)


def run(env, notes=NOTES):
    if not os.path.isdir(env.vault):
        env.log(f"no vault at {env.vault}")
        return 0
    written = 0
    for title, build in notes:
        found, code = attempt(env, title, lambda: build(env))
        counters, body = ({}, [warn(title, code)]) if code else found
        head = [
            "---",
            "type: dashboard",
            f"generated: {env.now.astimezone().isoformat(timespec='seconds')}",
        ]
        head += [f"{key}: {value}" for key, value in counters.items()] + ["---", ""]
        text = "\n".join(head + body).rstrip("\n") + "\n"
        try:
            put(os.path.join(env.vault, "60 Reports/Dashboard", title + ".md"), text)
        except OSError:
            env.log(f"{title}: write-failed")
            continue
        written += not code
    env.log(f"{written} of {len(notes)} dashboard notes written without a failure")
    return 0 if written else 1


def main():
    home = os.environ.get("HOME", "")
    try:
        port = int(os.environ.get("NEXUS_WAKAPI_PORT", "3456"))
    except ValueError:
        port = 3456
    return run(
        Env(
            home,
            os.environ.get("VAULT") or os.path.join(home, "Documents/Nexus"),
            gh_runner(os.environ.get("NEXUS_GH") or "gh"),
            dt.datetime.now(dt.timezone.utc),
            port,
        )
    )


# --- selftest ---------------------------------------------------------------


def selftest():
    os.environ["TZ"] = "UTC"
    time.tzset()
    now = dt.datetime(2026, 12, 2, 12, 0, tzinfo=dt.timezone.utc)  # a Wednesday
    key = "SECRET-KEY-SENTINEL"

    def at(**delta):
        return (now - dt.timedelta(**delta)).isoformat().replace("+00:00", "Z")

    def write(path, text):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)

    def jsonl(path, *events):
        write(path, "".join(json.dumps(e) + "\n" for e in events) + "not json\n")

    class Stub:
        """gh. It honours the flags that exclude archived repositories."""

        def __init__(self, fail=(), big=False, repo_cap=False, closed_cap=False):
            self.fail, self.big, self.calls = fail, big, []
            self.repo_cap, self.closed_cap = repo_cap, closed_cap

        def __call__(self, *args):
            self.calls.append(args)
            if args[:2] in self.fail:
                raise Fail("gh-failed")
            item = {"repository": {"name": "active"}, "createdAt": at(days=3)}
            issue = dict(
                item,
                title="Fix | pipe",
                labels=[{"name": "bug"}],
                url="https://github.com/owner/active/issues/1",
            )
            if args[:2] == ("api", "user"):
                return "owner\n"
            if args[:2] == ("repo", "list"):
                found = [{"name": "active", "pushedAt": at(days=1)}]
                if "--no-archived" not in args:
                    found.append({"name": "retired", "pushedAt": at(days=1)})
                return json.dumps(found)
            if args[:2] == ("search", "issues") and "--state" in args:
                if (self.big and "--repo" not in args) or self.repo_cap:
                    return json.dumps([issue] * 1000)
                found = [issue]
                if "--archived=false" not in args:
                    found.append(dict(issue, repository={"name": "retired"}))
                return json.dumps(found)
            if args[:2] == ("search", "prs") and "--state" in args:
                pr = dict(
                    item,
                    title="Add thing",
                    labels=[{"name": "enhancement"}],
                    url="https://github.com/owner/active/pull/2",
                )
                return json.dumps([pr])
            if args[0] == "search":
                one = {"closedAt": at(days=1), "repository": {"name": "active"}}
                return json.dumps([one] * (1000 if self.closed_cap else 1))
            if args[0] == "api":
                query = next(a for a in args if a.startswith("q="))
                commit = {
                    "commit": {"committer": {"date": at(days=1)}},
                    "repository": {"name": "active"},
                }
                if not self.big:
                    return json.dumps({"total_count": 2, "items": [commit, commit]})
                total = (
                    1500
                    if ".." not in query
                    or str(now.date() - dt.timedelta(days=2)) in query
                    else 1
                )
                return json.dumps({"total_count": total, "items": [commit]})
            if args[:2] == ("run", "list"):
                assert "owner/active" in args, args
                return json.dumps([{"databaseId": 1}])
            raise AssertionError(args)

    requested = []

    def fake_open(self, request, data=None, timeout=None):
        requested.append((request.full_url, request.get_header("Authorization")))
        if fake_open.answer is None:
            raise OSError(f"cannot connect with {key}")
        return io.BytesIO(json.dumps(fake_open.answer).encode())

    summary = {
        "data": [
            {
                "range": {"date": "2026-12-02"},
                "projects": [{"name": "nixos", "total_seconds": 3600}],
            }
        ]
    }
    fake_open.answer = summary
    urllib.request.OpenerDirector.open = fake_open

    with tempfile.TemporaryDirectory() as tmp:
        home, vault = os.path.join(tmp, "home"), os.path.join(tmp, "vault")
        claude = os.path.join(home, ".claude/projects/-x-nixos/a.jsonl")
        jsonl(
            claude,
            {
                "type": "user",
                "timestamp": at(minutes=180),
                "cwd": "/x/nixos",
                "message": {"content": "SECRET-PROMPT"},
            },
            {"timestamp": at(minutes=175), "cwd": "/x/nixos"},
            {"timestamp": at(minutes=155), "cwd": "/x/nixos"},
        )
        codex = os.path.join(home, ".codex/sessions/2026/12/02/r.jsonl")
        jsonl(
            codex,
            {
                "type": "session_meta",
                "payload": {"cwd": "/x/nixos-3425", "instructions": "SECRET-PROMPT"},
            },
            {"payload": {"timestamp": at(minutes=60)}},
            {"timestamp": at(minutes=50)},
            {"timestamp": at(minutes=40)},
        )
        created = int((now - dt.timedelta(hours=2)).timestamp() * 1000)
        request = {"backend": "codex", "kind": "ask", "prompt": "SECRET-PROMPT"}
        runs = os.path.join(home, ".local/state/agent-mcp/runs")
        usage = {"input_tokens": 100, "output_tokens": 20}
        meta = {
            "request": request,
            "model": "m",
            "created_at": created,
            "finished_at": created + 9,
        }
        write(
            runs + "/r1/meta.json",
            json.dumps(
                dict(
                    meta,
                    state="succeeded",
                    result={"final_text": "SECRET-ANSWER", "usage": usage},
                )
            ),
        )
        write(
            runs + "/r2/meta.json",
            json.dumps(
                dict(meta, state="failed", result={"final_text": "SECRET-ANSWER"})
            ),
        )
        write(
            os.path.join(home, ".local/state/agent-usage/2026-12-01.json"),
            json.dumps(
                {
                    "runs": {"codex/ask": {"runs": 7, "tokens": 12345}},
                    "errors": {"Bash: SECRET-PROMPT": [1]},
                }
            ),
        )
        os.makedirs(os.path.join(vault, "20 Work/Clients/ClientA"))
        write(
            os.path.join(vault, "30 Meetings/m1/notes.md"),
            "---\ntitle: weekly with clientA\ndate: 2026-12-01\nduration: 01:02:03\n---\nSECRET-PROMPT\n",
        )
        write(
            os.path.join(vault, "30 Meetings/m2/notes.md"),
            "---\ntitle: Standup\ndate: 2026-12-02\nduration: 00:30:00\n---\n",
        )
        config = os.path.join(home, ".wakatime.cfg")
        cache = os.path.join(home, ".cache/obsidian-dashboard/repos.json")
        today = now.date()

        def go(gh, notes=NOTES):
            """One run; the four notes, each checked for leaks, mode and chart syntax."""
            if os.path.exists(cache):
                os.unlink(cache)
            env = Env(home, vault, gh, now)
            env.sleep = lambda seconds: env.logs.append("slept")
            code = run(env, notes)
            folder = os.path.join(vault, "60 Reports/Dashboard")
            assert sorted(os.listdir(folder)) == sorted(
                title + ".md" for title, _ in NOTES
            ), os.listdir(folder)
            out = {}
            for title, _ in NOTES:
                path = os.path.join(folder, title + ".md")
                assert stat.S_IMODE(os.stat(path).st_mode) == 0o444, title
                text = out[title] = open(path, encoding="utf-8").read()
                assert text.startswith(
                    "---\ntype: dashboard\ngenerated: 2026-12-02T12:00:00+00:00\n"
                ), text
                assert "SECRET-" not in text, f"{title} leaks a fixture secret"
                inside = False
                for line in text.split("\n"):
                    if line.startswith("```"):
                        inside = line == "```mermaid"
                    elif inside and line != "xychart-beta":
                        assert CHART_LINE.match(line), line
            assert not any("SECRET-" in line for line in env.logs), (
                "the log leaks a fixture secret"
            )
            assert all(
                url.startswith("http://127.0.0.1:3456/") for url, _ in requested
            ), requested
            return code, out, env

        # Sessions: 0, 5 and 25 minutes is 5.0 minutes; a sparse Codex cwd carries forward.
        one = collections.Counter()
        session_time(claude, one)
        assert {k: v / 60 for k, v in one.items()} == {(today, "nixos"): 5.0}, one
        one = collections.Counter()
        session_time(codex, one)
        assert one == {(today, "nixos"): 1200.0}, one
        assert [project_of(p) for p in ("/x/nixos-3425", "/x/agent-mcp-6-impl", "/x/nixos", None)] == [
            "nixos", "agent-mcp", "nixos", "unknown",
        ]  # fmt: skip

        # A valid key file whose api_url points elsewhere: the request still goes to loopback.
        write(config, f"[settings]\napi_url = http://evil.invalid\napi_key = {key}\n")
        gh = Stub()
        code, out, env = go(gh)
        assert code == 0
        basic = "Basic " + base64.b64encode(key.encode()).decode()
        assert requested == [
            (
                "http://127.0.0.1:3456/api/compat/wakatime/v1/users/current/summaries?start=2026-10-26&end=2026-12-02",
                basic,
            )
        ], requested
        work = out["GitHub Work"]
        assert (
            "open_issues: 1\nopen_prs: 1\n" in work and "from 4 GitHub queries" in work
        ), work
        assert 'x-axis ["active"]\nbar [1]\n' in work and "| active | 1 |" in work, work
        assert (
            "| active | Add thing | enhancement | 3 | [link](https://github.com/owner/active/pull/2) |"
            in work
        ), work
        assert (
            "### active\n" in work and "| Fix \\| pipe | bug | 3 | [link](" in work
        ), work
        assert "retired" not in "".join(out.values())
        activity = out["GitHub Activity"]
        assert (
            "commits_30d: 2\nmerged_prs_30d: 1\nclosed_issues_30d: 1\nci_failures_30d: 1\n"
            in activity
        ), activity
        assert "| 2026-12-01 | 2 |" in activity and activity.count("\nline [") == 3, (
            activity
        )
        assert (
            'x-axis ["active"]\nbar [1]\n' in activity and "| active | 1 |" in activity
        ), activity
        agents = out["Agent Work"]
        assert (
            "runs_14d: 2\ninput_tokens_14d: 100\noutput_tokens_14d: 20\n" in agents
        ), agents
        assert "### codex\n" in agents and "| 2026-12-02 | 2 |" in agents, agents
        assert (
            "| 2026-12-02 | 100 | 20 |" in agents
            and "| codex | 1 | 2 | 50.0 |" in agents
        ), agents
        assert (
            "| codex | ask | failed | 1 |" in agents
            and "| codex | ask | succeeded | 1 |" in agents
        ), agents
        assert "| codex/ask | 7 |  |  |  | 12345 |  |" in agents, agents
        spent = out["Time"]
        assert (
            "agent_hours_week: 0.42\nmeeting_hours_week: 1.53\neditor_hours_week: 1.0\ncommits_week: 2\n"
            in spent
        ), spent
        assert "| ClientA | 1.03 |" in spent and "| meetings | 0.5 |" in spent, spent
        assert (
            "| nixos | 1.0 |" in spent
            and "| nixos | 0.42 |" in spent
            and "| active | 2 |" in spent
        ), spent
        assert (
            "| 2026-12-02 | 0.42 | 0.5 | 1.0 | 0 |" in spent
            and "| 2026-12-01 | 0.0 | 1.03 | 0.0 | 2 |" in spent
        ), spent
        assert (
            "never summed" in spent and "| Total | 0 | 0 | 0 | 0 | 0 | 2 |" in spent
        ), spent

        # A malformed key file: its text never reaches a note, and nothing is requested.
        del requested[:]
        write(config, f"[settings]\n{key} this line is broken\n")
        code, out, env = go(gh)
        assert code == 0 and requested == [], requested
        assert (
            "> [!warning] Editor unavailable: not-set-up\n> Wakapi not set up."
            in out["Time"]
        ), out["Time"]
        assert "Editor unavailable: not-set-up" in env.logs, env.logs
        assert "| 2026-12-02 | 0.42 | 0.5 | n/a | 0 |" in out["Time"], out["Time"]
        os.unlink(config)
        code, out, env = go(gh)
        assert "Editor unavailable: not-set-up" in out["Time"] and requested == []

        # A valid key and a failing connection, a bad status and a redirect.
        write(config, f"[settings]\napi_key = {key}\n")
        fake_open.answer = None
        code, out, env = go(gh)
        assert (
            "Editor unavailable: connection-refused\n> Wakapi not set up."
            in out["Time"]
        ), out["Time"]
        fake_open.answer = {"unexpected": key}
        assert "Editor unavailable: bad-json" in go(gh)[1]["Time"]
        try:
            NoRedirect().redirect_request(
                urllib.request.Request("http://127.0.0.1:3456/"),
                None,
                302,
                "",
                {},
                "http://evil.invalid/",
            )
            raise AssertionError("the redirect was followed")
        except urllib.error.HTTPError as exc:
            assert code_of(Fail(f"http-{int(exc.code)}")) == "http-302"
        fake_open.answer = summary

        # One failing source leaves the other notes alone.
        code, out, env = go(Stub(fail=[("search", "issues")]))
        assert code == 0 and out["GitHub Work"].endswith(
            "---\n\n> [!warning] GitHub Work unavailable: gh-failed\n"
        ), out["GitHub Work"]
        assert (
            "> [!warning] Closed issues unavailable: gh-failed"
            in out["GitHub Activity"]
        ), out["GitHub Activity"]
        assert (
            "commits_30d: 2\nmerged_prs_30d: 1\nci_failures_30d: 1\n"
            in out["GitHub Activity"]
        )
        assert (
            "runs_14d: 2" in out["Agent Work"]
            and "editor_hours_week: 1.0" in out["Time"]
        )

        # The search caps: per-repository issue queries, and one commit query per week.
        # Earlier runs cached the past weeks from a complete probe; start cold.
        for old in glob.glob(
            os.path.join(home, ".cache/obsidian-dashboard/commits-*.json")
        ):
            os.unlink(old)
        gh = Stub(big=True)
        code, out, env = go(gh)
        assert (
            "open_issues: 1\n" in out["GitHub Work"]
            and "from 5 GitHub queries" in out["GitHub Work"]
        ), out["GitHub Work"]
        assert (
            sum(1 for call in gh.calls if "--repo" in call) == 1 and "slept" in env.logs
        ), gh.calls
        assert (
            sum(1 for call in gh.calls if call[0] == "api" and call[1] == "-X") == 7
        ), gh.calls
        assert "| Total | 0 | 0 | 0 | 0 | 0 | ≥1000 (capped) |" in out["Time"], out[
            "Time"
        ]

        assert "_capped" not in out["GitHub Work"], out["GitHub Work"]

        # A repository still at 1,000 after the per-repository fallback is capped (#3427).
        code, out, env = go(Stub(repo_cap=True))
        work = out["GitHub Work"]
        assert (
            "open_issues_capped: true\n" in work
            and "| active | ≥1000 |" in work
            and 'x-axis ["active (capped)"]' in work
            and "at least 1000 open issues" in work
        ), work

        # 1,000 closed issues are capped; a capped commit week only counts inside the 30 days.
        code, out, env = go(Stub(closed_cap=True))
        activity = out["GitHub Activity"]
        assert (
            "closed_issues_30d_capped: true\n" in activity
            and "## Closed issues per day (capped at 1,000)" in activity
            and "Total: ≥1000" in activity
            and "commits_30d_capped" not in activity
        ), activity
        for monday, expect in ((env.weeks[0], False), (env.weeks[5], True)):
            env = Env(home, vault, Stub(), now)
            env.sleep = lambda seconds: None
            env.cache["commits"] = (([(today, "active")], {monday}), None)
            counters, _ = github_activity(env)
            assert ("commits_30d_capped" in counters) is expect, (monday, counters)

        # Every note failing: exit 1, and only fixed codes in the notes and the log.
        def broken(env):
            raise RuntimeError(f"boom {key}")

        code, out, env = go(Stub(), [(title, broken) for title, _ in NOTES])
        assert code == 1 and all(
            "unavailable: parse-error" in text for text in out.values()
        ), out
        assert run(Env(home, os.path.join(tmp, "missing"), Stub(), now)) == 0
        assert not os.path.exists(os.path.join(tmp, "missing"))
    selftest_search()
    selftest_sessions()
    print("selftest ok")


def selftest_sessions():
    """The session-log cache holds day, project and seconds, and never message text (#3427)."""
    global session_time
    now = dt.datetime(2026, 12, 2, 12, 0, tzinfo=dt.timezone.utc)
    real, parsed = session_time, []

    def counting(path, out):
        parsed.append(os.path.basename(path))
        real(path, out)

    def line(minutes, **extra):
        stamp = (now - dt.timedelta(minutes=minutes)).isoformat().replace("+00:00", "Z")
        return json.dumps({"timestamp": stamp, "cwd": "/x/nixos", **extra}) + "\n"

    with tempfile.TemporaryDirectory() as home:
        logs = os.path.join(home, ".claude/projects/-x-nixos")
        os.makedirs(logs)
        for name in ("a.jsonl", "b.jsonl"):
            with open(os.path.join(logs, name), "w", encoding="utf-8") as f:
                f.write(
                    line(30, message={"content": "SECRET-PROMPT"}) + line(25) + line(20)
                )
        cache = os.path.join(home, ".cache/obsidian-dashboard/sessions.json")
        env = Env(home, os.path.join(home, "vault"), None, now)
        session_time = counting
        try:

            def check():
                assert stat.S_IMODE(os.stat(cache).st_mode) == 0o600
                with open(cache, encoding="utf-8") as f:
                    text = f.read()
                data = json.loads(text)
                for entry in data.values():
                    assert sorted(entry) == ["mtime", "seconds", "size"], entry
                    assert entry["seconds"] == [["2026-12-02", "nixos", 600.0]], entry
                assert "SECRET" not in text and "note" not in text, text

            cold = sessions(env)
            assert sorted(parsed) == ["a.jsonl", "b.jsonl"], parsed
            check()
            # (a) unchanged files are not parsed again.
            parsed.clear()
            assert sessions(env) == cold and parsed == [], parsed
            check()
            # (b) a changed file is parsed again, alone.
            with open(os.path.join(logs, "a.jsonl"), "a", encoding="utf-8") as f:
                f.write(line(15))
            parsed.clear()
            warm = sessions(env)
            assert parsed == ["a.jsonl"] and sum(warm.values()) == 1500.0, (
                parsed,
                warm,
            )
            check_a = dict(json.load(open(cache, encoding="utf-8")))
            # (c) broken caches are rebuilt: not JSON, a bad row, an extra key.
            for broken in (
                "not json",
                json.dumps(
                    {
                        p: dict(e, seconds=[["bad-date", "p", 1]])
                        for p, e in check_a.items()
                    }
                ),
                json.dumps(
                    {p: dict(e, note="SECRET-PROMPT") for p, e in check_a.items()}
                ),
                json.dumps({p: dict(e, seconds={}) for p, e in check_a.items()}),
                json.dumps({p: dict(e, seconds="") for p, e in check_a.items()}),
            ):
                os.chmod(cache, 0o600)
                with open(cache, "w", encoding="utf-8") as f:
                    f.write(broken)
                parsed.clear()
                assert sessions(env) == warm, broken
                assert sorted(parsed) == ["a.jsonl", "b.jsonl"], (broken, parsed)
                with open(cache, encoding="utf-8") as f:
                    text = f.read()
                assert (
                    "SECRET" not in text
                    and "bad-date" not in text
                    and "note" not in text
                )
        finally:
            session_time = real


def selftest_search():
    """Search pacing, the rate-limit retry, and the commit probe and week cache (#3427)."""

    class Clock:
        def __init__(self):
            self.t, self.slept = 1000.0, []

        def __call__(self):
            return self.t

        def sleep(self, seconds):
            self.slept.append(round(seconds, 2))
            self.t += seconds

    def fresh(home, gh, now):
        env = Env(home, os.path.join(home, "vault"), gh, now)
        env.clock = Clock()
        env.sleep = env.clock.sleep
        env.log = env.logs.append
        return env

    now = dt.datetime(2026, 12, 2, 12, 0, tzinfo=dt.timezone.utc)  # a Wednesday
    with tempfile.TemporaryDirectory() as tmp:
        # (a) pacing counts the requests made: 250 results took gh search three pages.
        answers = iter([json.dumps([{}] * 250), "[]", "{}", "{}", "{}"])
        env = fresh(tmp, lambda *a: next(answers), now)
        for args in (
            ("search", "issues", "--limit", "1000"),
            ("search", "prs", "--limit", "1000"),
            ("api", "-X", "GET", "search/commits"),
            ("api", "-X", "GET", "search/commits"),
            ("api", "user"),
        ):
            gh_json(env, *args)
        assert env.clock.slept == [6.6, 2.2, 2.2], env.clock.slept
        assert (
            search_requests(("search", "issues", "--limit", "1000"), [{}] * 1000) == 10
        )

        # (b) gh_runner classifies stderr and keeps none of it.
        for text, code in (
            ("HTTP 403: API rate limit exceeded", "gh-rate-limited"),
            ("boom", "gh-failed"),
        ):
            fake = os.path.join(tmp, f"gh-{code}")
            put(fake, f"#!/bin/sh\necho '{text}' >&2\nexit 1\n", 0o755)
            try:
                gh_runner(fake)("search", "issues")
                raise AssertionError("no failure")
            except Fail as exc:
                assert exc.code == code and str(exc) == code, exc

        # (c) one retry after a minute; a second limit is reported as such.
        calls = []

        def flaky(times):
            def gh(*args):
                calls.append(args)
                if len(calls) <= times:
                    raise Fail("gh-rate-limited")
                return "[]"

            return gh

        env = fresh(tmp, flaky(1), now)
        assert gh_json(env, "search", "issues", "--limit", "100") == []
        assert env.clock.slept == [61] and len(calls) == 2, (
            env.clock.slept,
            calls,
        )
        calls.clear()
        env = fresh(tmp, flaky(2), now)
        found, code = attempt(
            env, "Open issues", lambda: gh_json(env, "search", "issues")
        )
        assert code == "gh-rate-limited" and len(calls) == 2, (code, calls)
        assert "Open issues unavailable: gh-rate-limited" in env.logs, env.logs

        # (d)-(h) the commit probe, busy weeks and the week cache.
        def commit(day):
            return {
                "commit": {"committer": {"date": f"{day}T12:00:00Z"}},
                "repository": {"name": "active"},
            }

        class Commits:
            """search/commits: one busy week (1,500), one of exactly 1,000, the rest small."""

            def __init__(self, busy, exact):
                self.busy, self.exact, self.calls = busy, exact, []

            def __call__(self, *args):
                if args[:2] == ("api", "user"):
                    return "owner\n"
                if args[:2] == ("repo", "list"):
                    return json.dumps([{"name": "active", "pushedAt": None}])
                query = next(a[2:] for a in args if a.startswith("q="))
                page = int(next(a[5:] for a in args if a.startswith("page=")))
                self.calls.append(query)
                if ".." not in query:  # the six-week probe
                    return json.dumps(
                        {"total_count": 5716, "items": [commit(self.busy)] * 100}
                    )
                monday = query.split("committer-date:")[1].split("..")[0]
                total = {self.busy: 1500, self.exact: 1000}.get(monday, 3)
                shown = min(total, CAP) - 100 * (page - 1)
                return json.dumps(
                    {
                        "total_count": total,
                        "items": [commit(monday)] * max(0, min(100, shown)),
                    }
                )

        home = os.path.join(tmp, "home")
        weeks = [
            str(m) for m in Env(home, "", None, now).weeks
        ]  # Monday 2026-10-26 .. 11-30
        gh = Commits(busy=weeks[2], exact=weeks[3])
        env = fresh(home, gh, now)
        days, capped = commits(env)
        probes = [q for q in gh.calls if ".." not in q]
        busy = [q for q in gh.calls if weeks[2] in q]
        assert len(probes) == 1 and len(busy) == 10, gh.calls
        assert sum(1 for d, _ in days if str(d) == weeks[2]) == 1000, len(days)
        assert {str(m) for m in capped} == {weeks[2], weeks[3]}, capped
        cache_dir = os.path.join(home, ".cache/obsidian-dashboard")
        files = sorted(f for f in os.listdir(cache_dir) if f.startswith("commits-"))
        assert files == [f"commits-{w}.json" for w in weeks[:5]], files
        assert all(
            stat.S_IMODE(os.stat(os.path.join(cache_dir, f)).st_mode) == 0o600
            for f in files
        )
        for f in files:  # the files are younger than a week on the fixture clock
            os.utime(os.path.join(cache_dir, f), (now.timestamp(), now.timestamp()))

        # (e) a second run fetches only the current week, with no probe.
        gh.calls.clear()
        days2, capped2 = commits(fresh(home, gh, now))
        assert gh.calls and all(weeks[5] in q for q in gh.calls), gh.calls
        assert sorted(days2) == sorted(days) and capped2 == capped

        # (f) a cache file older than a week, and (h) a malformed one, are refetched.
        old = now.timestamp() - 8 * 86400
        os.utime(os.path.join(cache_dir, f"commits-{weeks[0]}.json"), (old, old))
        bad = os.path.join(cache_dir, f"commits-{weeks[1]}.json")
        os.chmod(bad, 0o600)
        with open(bad, "w", encoding="utf-8") as f:
            json.dump({"days": [["not-a-date", "active"]], "capped": False}, f)
        os.utime(bad, (now.timestamp(), now.timestamp()))
        gh.calls.clear()
        commits(fresh(home, gh, now))
        fetched = {q.split("committer-date:")[1][:10] for q in gh.calls if ".." in q}
        assert fetched == {weeks[0], weeks[1], weeks[5]}, gh.calls
        with open(bad, encoding="utf-8") as f:
            assert json.load(f)["days"][0][0] == weeks[1]

        # A complete probe caches every past week and flags a week of 1,000; a short
        # or incomplete weekly answer is never cached (#3427 diff review).
        class Small:
            def __init__(self, per_week, incomplete=False):
                self.per_week, self.incomplete, self.calls = per_week, incomplete, []

            def __call__(self, *args):
                if args[:2] == ("api", "user"):
                    return "owner\n"
                if args[:2] == ("repo", "list"):
                    return json.dumps([{"name": "active", "pushedAt": None}])
                query = next(a[2:] for a in args if a.startswith("q="))
                page = int(next(a[5:] for a in args if a.startswith("page=")))
                self.calls.append(query)
                items = [commit(m) for m, n in self.per_week.items() for _ in range(n)]
                if ".." in query:
                    monday = query.split("committer-date:")[1].split("..")[0]
                    items = [
                        i for i in items
                        if i["commit"]["committer"]["date"].startswith(monday)
                    ]  # fmt: skip
                total = len(items)
                if self.incomplete:
                    items = items[:1]
                shown = items[100 * (page - 1) : 100 * page]
                return json.dumps(
                    {
                        "total_count": total,
                        "items": shown,
                        "incomplete_results": self.incomplete,
                    }
                )

        def cached_files(home):
            folder = os.path.join(home, ".cache/obsidian-dashboard")
            return sorted(f for f in os.listdir(folder) if f.startswith("commits-"))

        home = os.path.join(tmp, "probe")
        gh = Small({weeks[1]: 1000})
        days, capped = commits(fresh(home, gh, now))
        assert {str(m) for m in capped} == {weeks[1]} and len(days) == 1000, capped
        assert not any(".." in q for q in gh.calls), gh.calls
        assert cached_files(home) == [f"commits-{w}.json" for w in weeks[:5]]

        home = os.path.join(tmp, "incomplete")
        commits(fresh(home, Small({weeks[1]: 5, weeks[2]: 2000}, incomplete=True), now))
        assert cached_files(home) == [], cached_files(home)

        # (g) on a Monday, the week that ended yesterday is cached.
        monday = dt.datetime(2026, 11, 30, 12, 0, tzinfo=dt.timezone.utc)
        home = os.path.join(tmp, "monday")
        commits(fresh(home, Commits(busy="", exact=""), monday))
        assert os.path.exists(
            os.path.join(home, ".cache/obsidian-dashboard/commits-2026-11-23.json")
        )


if __name__ == "__main__":
    if sys.argv[1:] == ["selftest"]:
        selftest()
    elif len(sys.argv) == 1:
        try:
            status = main()
        except Exception:  # never a traceback: its text can hold a key or a prompt
            print("dashboard failed: parse-error")
            status = 1
        sys.exit(status)
    else:
        sys.exit(__doc__)
