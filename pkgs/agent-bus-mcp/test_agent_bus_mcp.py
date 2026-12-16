"""Self-check for the parts that are not one-liners.

Deliberately no network and no MCP harness -- the tools are thin wrappers over
httpx. What is checked here is the bookkeeping that would fail silently: a
cursor that re-reads a room from the beginning or skips messages, an identity
that collides with another agent's, and the alias qualification whose absence
made a bare room name unusable.
"""

import importlib.util
import json
import os
import stat
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    os.environ["AGENT_BUS_STATE"] = tmp
    os.environ["MATRIX_SERVER_NAME"] = "example.org"
    os.environ["AGENT_BUS_HOST"] = "testhost"
    os.environ["CLAUDE_CODE_SESSION_ID"] = "7f9c0ac4-4de6-4aa5-b8c8-f80947ec1906"
    os.environ.pop("AGENT_BUS_NAME", None)

    # In the nix build the test and the module are separate store paths, so
    # "next to me" is /nix/store and wrong; the derivation passes the real path.
    module = os.environ.get(
        "AGENT_BUS_MODULE",
        os.path.join(os.path.dirname(os.path.abspath(__file__)), "agent_bus_mcp.py"),
    )
    spec = importlib.util.spec_from_file_location("agent_bus_mcp", module)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)

    # --- identity ---------------------------------------------------------
    # A session's name is derived from its session id, not randomly, so that
    # resuming a session keeps its cursors and its history.
    assert m.SESSION_NAME == "testhost-7f9c0a", m.SESSION_NAME
    assert m._session_name() == m.SESSION_NAME

    # A subagent is namespaced beneath the session that spawned it, so the same
    # subagent type in two sessions is two identities rather than one shared.
    assert m._name_for(None) == "testhost-7f9c0a"
    assert m._name_for("debugger") == "testhost-7f9c0a.debugger"

    # Matrix localparts are a restricted grammar; anything else must be folded
    # away here or registration fails on a name that looked harmless.
    assert m._slug("Code Reviewer #2") == "code-reviewer--2", m._slug(
        "Code Reviewer #2"
    )
    assert m._slug("!!!") == "agent"
    assert m._slug("UPPER") == "upper"

    # An identity already in the table must be returned as-is: reaching the
    # network here would mean re-registering an agent on every single call.
    with m._db() as conn:
        conn.execute(
            "INSERT INTO identities (name, user_id, token) VALUES (?, ?, ?)",
            ("cached", "@agent-cached:example.org", "tok"),
        )
    assert m._identity("cached") == ("@agent-cached:example.org", "tok")

    # The database holds access tokens, so it must not be readable by anyone
    # else even if the enclosing directory is permissive.
    mode = stat.S_IMODE(os.stat(os.path.join(tmp, "bus.db")).st_mode)
    assert mode == 0o600, oct(mode)

    # --- room references --------------------------------------------------
    # The bug this replaced: a bare name became "#agents", which is not a legal
    # alias, so the server rejected it instead of looking it up.
    assert m._alias("agents") == "#agents:example.org"
    assert m._alias("#agents") == "#agents:example.org"
    assert m._alias("#agents:other.org") == "#agents:other.org"
    # A room id is already resolved and must be passed through untouched.
    assert m._alias("!abc") is None

    # --- cursors ----------------------------------------------------------
    assert m._get_cursor("agent-test", "!r:x") is None

    m._set_cursor("agent-test", "!r:x", "t1")
    assert m._get_cursor("agent-test", "!r:x") == "t1"

    # Advancing must overwrite, not accumulate: the PRIMARY KEY conflict clause
    # is what stops a second read inserting a duplicate row and the cursor
    # becoming ambiguous.
    m._set_cursor("agent-test", "!r:x", "t2")
    assert m._get_cursor("agent-test", "!r:x") == "t2"

    # Cursors are per agent and per room. Sharing one would make one agent's
    # read hide messages from another -- including a subagent hiding messages
    # from its own parent session.
    assert m._get_cursor("other-agent", "!r:x") is None
    assert m._get_cursor("agent-test", "!other:x") is None
    m._set_cursor(m._name_for(None), "!r:x", "parent-mark")
    m._set_cursor(m._name_for("debugger"), "!r:x", "child-mark")
    assert m._get_cursor(m._name_for(None), "!r:x") == "parent-mark"
    assert m._get_cursor(m._name_for("debugger"), "!r:x") == "child-mark"

    # --- event shaping ----------------------------------------------------
    threaded = m._format(
        {
            "sender": "@a:x",
            "origin_server_ts": 1,
            "event_id": "$e",
            "content": {
                "body": "hi",
                "m.relates_to": {"rel_type": "m.thread", "event_id": "$root"},
            },
        }
    )
    assert threaded == {
        "from": "@a:x",
        "at": 1,
        "text": "hi",
        "event_id": "$e",
        "thread": "$root",
    }, threaded

    plain = m._format(
        {
            "sender": "@b:x",
            "origin_server_ts": 2,
            "event_id": "$f",
            "content": {"body": "yo"},
        }
    )
    assert plain["thread"] is None and plain["text"] == "yo"

    # A malformed event must not take the whole read down.
    assert m._format({})["text"] == ""

    # An explicit name overrides the session derivation, for clients that have
    # no session id of their own to be derived from.
    os.environ["AGENT_BUS_NAME"] = "codex-p620"
    assert m._session_name() == "codex-p620"

    # --- read_new joins ---------------------------------------------------
    # The bug this guards: /messages answers a non-member with 200 and an empty
    # chunk, not 403, so a join that only reacts to 403 never happens and every
    # fresh session reads an empty room forever while the room is in fact busy.
    import httpx

    seen = []

    def handler(request):
        seen.append(request.url.path)
        if "/directory/room/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!r:example.org"})
        if "/join/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!r:example.org"})
        return httpx.Response(200, json={"chunk": [], "end": "t1"})

    m._client = lambda name: httpx.Client(
        base_url="http://x/_matrix/client/v3",
        transport=httpx.MockTransport(handler),
    )
    m.read_new("#agents:example.org")
    assert any("/join/" in path for path in seen), seen

    # --- peek -------------------------------------------------------------
    # What the Stop hook calls. Two things have to hold or waking an agent is
    # worse than not waking it: it must select only messages that actually name
    # this session, and it must not disturb read_new's mark.
    with m._db() as conn:
        conn.execute(
            "INSERT OR REPLACE INTO identities (name, user_id, token) VALUES (?, ?, ?)",
            (m.SESSION_NAME, f"@agent-{m.SESSION_NAME}:example.org", "tok"),
        )

    def ev(sender, body, eid):
        return {
            "sender": sender,
            "origin_server_ts": 1,
            "event_id": eid,
            "content": {"body": body},
        }

    chunk = [
        ev("@agent-other:example.org", "unrelated gotcha about tmpfs", "$a"),
        ev("@agent-other:example.org", f"@agent-{m.SESSION_NAME} can you check", "$b"),
        # Our own message naming ourselves: waking an agent with its own words
        # is a loop, and one it cannot tell from a real question.
        ev(f"@agent-{m.SESSION_NAME}:example.org", f"{m.SESSION_NAME} here", "$c"),
    ]

    def peek_handler(request):
        if "/directory/room/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!r:example.org"})
        if "/join/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!r:example.org"})
        # A first peek has no mark, so it reads backwards and keeps `start`, the
        # live end; a later one reads forwards and keeps `end` (#2315).
        return httpx.Response(
            200, json={"chunk": chunk, "start": "peek-mark", "end": "peek-mark"}
        )

    m._client = lambda name: httpx.Client(
        base_url="http://x/_matrix/client/v3",
        transport=httpx.MockTransport(peek_handler),
    )
    m._set_cursor(m.SESSION_NAME, "!r:example.org", "read-mark")

    hits = m.peek("#agents:example.org")
    assert [h["event_id"] for h in hits] == ["$b"], hits

    # The two cursors are separate rows. Sharing one would mean that waking an
    # agent silently ate the messages it was about to read.
    assert m._get_cursor(m.SESSION_NAME, "!r:example.org") == "read-mark"
    assert m._get_cursor(m.SESSION_NAME + "\0peek", "!r:example.org") == "peek-mark"

    # --- recent -----------------------------------------------------------
    # The fleet-guard band polls this every minute, so it must read backwards
    # from the newest message, hand them back oldest first, and leave both
    # cursors exactly where they were.
    asked = []

    def recent_handler(request):
        if "/directory/room/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!r:example.org"})
        if "/join/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!r:example.org"})
        asked.append(dict(request.url.params))
        return httpx.Response(
            200, json={"chunk": [ev("@a:x", "newest", "$n"), ev("@a:x", "older", "$o")]}
        )

    m._client = lambda name: httpx.Client(
        base_url="http://x/_matrix/client/v3",
        transport=httpx.MockTransport(recent_handler),
    )
    got = json.loads(m.recent("#agents:example.org", limit=2))
    assert [g["event_id"] for g in got] == ["$o", "$n"], got
    assert (
        asked[0]["dir"] == "b" and asked[0]["limit"] == "2" and "from" not in asked[0]
    ), asked
    assert m._get_cursor(m.SESSION_NAME, "!r:example.org") == "read-mark"
    assert m._get_cursor(m.SESSION_NAME + "\0peek", "!r:example.org") == "peek-mark"
    m._client = lambda name: httpx.Client(
        base_url="http://x/_matrix/client/v3",
        transport=httpx.MockTransport(peek_handler),
    )

    # Exit status is the hook's signal, and a homeserver that is down must not
    # stop an agent finishing its turn.
    assert m._peek_cli("#agents:example.org") == 1
    m._client = lambda name: (_ for _ in ()).throw(httpx.ConnectError("down"))
    assert m._peek_cli("#agents:example.org") == 0

    # --post is for scripts: 1 and a type-only message on failure, never a raise.
    sent = []
    real_post = m.post
    m.post = lambda room, text: sent.append((room, text))
    assert m._post_cli("#agents", "start: gc on p620") == 0
    assert sent == [("#agents", "start: gc on p620")], sent
    m.post = real_post
    assert m._post_cli("#agents", "x") == 1  # _client still raises ConnectError

    # --- a first read is the newest page ------------------------------------
    # With no cursor, /messages dir=f starts at the room's creation, so a fresh
    # session read six-week-old history as "recent" (#2315). The first read must
    # go backwards, hand the page back oldest first, and leave the live end as
    # the mark the next forward read starts from.
    first = []

    def first_handler(request):
        if "/directory/room/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!fresh:example.org"})
        if "/join/" in request.url.path:
            return httpx.Response(200, json={"room_id": "!fresh:example.org"})
        q = dict(request.url.params)
        first.append(q)
        if q.get("dir") == "b" and "from" not in q:
            return httpx.Response(
                200,
                json={
                    "chunk": [ev("@a:x", "m3", "$3"), ev("@a:x", "m2", "$2")],
                    "start": "s_live",
                    "end": "s_older",
                },
            )
        if q.get("dir") == "f" and q.get("from") == "s_live":
            return httpx.Response(
                200, json={"chunk": [ev("@a:x", "m4", "$4")], "end": "s_after"}
            )
        return httpx.Response(
            200,
            json={
                "chunk": [ev("@a:x", "m1", "$1"), ev("@a:x", "m2", "$2")],
                "end": "x",
            },
        )

    m._client = lambda name: httpx.Client(
        base_url="http://x/_matrix/client/v3",
        transport=httpx.MockTransport(first_handler),
    )
    got = [g["event_id"] for g in json.loads(m.read_new("#fresh:example.org", limit=2))]
    assert got == ["$2", "$3"], (got, first)
    got = [g["event_id"] for g in json.loads(m.read_new("#fresh:example.org", limit=2))]
    assert got == ["$4"], (got, first)

print("agent-bus-mcp self-check passed", file=sys.stderr)
