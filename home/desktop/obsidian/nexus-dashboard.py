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
        '"' + re.sub(r"[^A-Za-z0-9 ._/-]", "_", str(x))[:40] + '"' for x in labels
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
                stderr=subprocess.DEVNULL,
                timeout=120,
            )
        except subprocess.TimeoutExpired:
            raise Fail("gh-timeout") from None
        except OSError:
            raise Fail("gh-failed") from None
        if done.returncode != 0:
            raise Fail("gh-failed")
        return done.stdout.decode("utf-8", "replace")

    return gh


def gh_json(env, *args):
    env.queries += 1
    try:
        return json.loads(env.gh(*args))
    except ValueError:
        raise Fail("bad-json") from None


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
    """Open issues or pull requests. Exactly 1,000 results is the cap: ask again per repository."""
    tail = ("--limit", "1000", "--json", "repository,title,labels,createdAt,url")
    found = gh_json(env, "search", what, *flags, *tail)
    if len(found) == 1000:
        login, listed = repos(env)
        found = []
        for repo in listed:
            env.sleep(2)  # GitHub search allows 30 requests a minute
            found += gh_json(
                env, "search", what, *flags, "--repo", f"{login}/{repo['name']}", *tail
            )
    return found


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
    issues = sorted(
        (item_row(env, i) for i in search(env, "issues", *flags)), key=lambda r: r[3]
    )
    prs = sorted(
        (item_row(env, i) for i in search(env, "prs", *flags)), key=lambda r: r[3]
    )
    per_repo = collections.Counter(row[0] for row in issues)
    most = top(per_repo, 15)
    body = [
        f"{len(issues)} open issues and {len(prs)} open pull requests in non-archived repositories,"
        f" from {env.queries - before} GitHub queries.",
        "",
        "## Open issues per repository",
        "",
        *chart(
            "bar",
            [k for k, _ in most],
            [[v for _, v in most]],
            ["Repository", "Open issues"],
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
    return {"open_issues": len(issues), "open_prs": len(prs)}, body


def commits(env):
    """([(day, repo)], {capped week}) over the six displayed weeks."""

    def pages(query):
        items, total = [], 0
        for page in range(1, 11):  # the search API stops at 1,000 results
            if page > 1:
                env.sleep(2)
            data = gh_json(
                env, "api", "-X", "GET", "search/commits", "-f", f"q={query}",
                "-f", "sort=committer-date", "-f", "order=desc", "-f", "per_page=100", "-f", f"page={page}",
            )  # fmt: skip
            total = data["total_count"]
            items += data["items"]
            if len(data["items"]) < 100:
                break
        return total, items

    def load():
        login, _ = repos(env)
        total, items = pages(f"author:{login} committer-date:>={env.weeks[0]}")
        capped = set()
        if total > 1000:  # one query per week, so each week is complete up to 1,000
            items = []
            for monday in env.weeks:
                env.sleep(2)
                sunday = monday + dt.timedelta(days=6)
                total, found = pages(
                    f"author:{login} committer-date:{monday}..{sunday}"
                )
                items += found
                if total > 1000:
                    capped.add(monday)
        days = [
            (
                parse_time(i["commit"]["committer"]["date"]).astimezone().date(),
                i["repository"]["name"],
            )
            for i in items
        ]
        return days, capped

    return memo(env, "commits", load)


def github_activity(env):
    days = [env.today - dt.timedelta(days=i) for i in range(29, -1, -1)]
    since = days[0].isoformat()
    login, listed = repos(env)
    body, counters, codes = ["The last 30 days.", ""], {}, []

    def closed(*args):
        found = gh_json(
            env, "search", *args, "--json", "closedAt,repository", "--limit", "1000"
        )
        return [parse_time(item["closedAt"]).astimezone().date() for item in found]

    for title, key, load in (
        ("Commits", "commits_30d", lambda: [day for day, _ in commits(env)[0]]),
        ("Merged pull requests", "merged_prs_30d",
         lambda: closed("prs", "--author", login, "--merged-at", f">={since}")),
        ("Closed issues", "closed_issues_30d",
         lambda: closed("issues", "--owner", login, "--closed", f">={since}")),
    ):  # fmt: skip
        body += [f"## {title} per day", ""]
        found, code = attempt(env, title, load)
        if code:
            codes.append(code)
            body += [warn(title, code), ""]
            continue
        count = collections.Counter(found)
        values = [count[day] for day in days]
        counters[key] = sum(values)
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


def sessions(env):
    # shortcut: every run parses all logs in the window again (6 GB took about a
    # minute on p620), cache the totals per file by mtime and size if that hurts.
    out = collections.Counter()
    oldest = time.mktime(env.weeks[0].timetuple())
    home = glob.escape(env.home)
    files = glob.glob(os.path.join(home, ".claude/projects/*/*.jsonl"))
    files += glob.glob(os.path.join(home, ".codex/sessions/**/*.jsonl"), recursive=True)
    for path in sorted(files):
        try:
            if os.stat(path).st_mtime >= oldest:
                session_time(path, out)
        except OSError:
            continue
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

        def __init__(self, fail=(), big=False):
            self.fail, self.big, self.calls = fail, big, []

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
                if self.big and "--repo" not in args:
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
                return json.dumps(
                    [{"closedAt": at(days=1), "repository": {"name": "active"}}]
                )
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

        # Every note failing: exit 1, and only fixed codes in the notes and the log.
        def broken(env):
            raise RuntimeError(f"boom {key}")

        code, out, env = go(Stub(), [(title, broken) for title, _ in NOTES])
        assert code == 1 and all(
            "unavailable: parse-error" in text for text in out.values()
        ), out
        assert run(Env(home, os.path.join(tmp, "missing"), Stub(), now)) == 0
        assert not os.path.exists(os.path.join(tmp, "missing"))
    print("selftest ok")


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
