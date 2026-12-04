#!/usr/bin/env python3
"""Stage a repository's README and docs for the Nexus vault (#3425).

    nexus-frontmatter.py stage <repo-dir> <stage-dir> <repo> <url>
    nexus-frontmatter.py selftest

Standard library only; run with `python3 -I`.
"""

import datetime
import json
import os
import re
import shutil
import stat
import sys
import tempfile
import urllib.parse

MAX_BYTES = 5 * 1024 * 1024
IMAGES = {".png", ".jpg", ".jpeg", ".gif", ".svg", ".webp"}
MD_IMAGE = re.compile(r"!\[[^\]]*\]\(\s*(?:<([^>\n]+)>|([^)\s]+))")
HTML_IMAGE = re.compile(r"<img\b[^>]*?\bsrc\s*=\s*[\"']([^\"']+)[\"']", re.I)
KEY = re.compile(r"^[\"']?([A-Za-z0-9_-]+)[\"']?\s*:")
SCHEME = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")


def small_file(path):
    """A regular file (lstat, so never a symlink) under the size limit."""
    try:
        st = os.lstat(path)
    except OSError:
        return False
    return stat.S_ISREG(st.st_mode) and st.st_size < MAX_BYTES


def notes(repo):
    out = []
    if small_file(os.path.join(repo, "README.md")):
        out.append("README.md")
    docs = os.path.join(repo, "docs")
    if os.path.isdir(docs) and not os.path.islink(docs):
        # os.walk does not descend into symlinked directories.
        for root, dirs, files in os.walk(docs):
            dirs.sort()
            for name in sorted(files):
                path = os.path.join(root, name)
                if name.lower().endswith(".md") and small_file(path):
                    out.append(os.path.relpath(path, repo))
    return out


def with_front_matter(text, ours):
    """Add our keys. An existing key wins; ours then goes under github_<key>."""
    lines = text.split("\n")
    end = None
    if lines[0].strip() == "---":
        for i in range(1, len(lines)):
            if lines[i].strip() == "---":
                end = i
                break
    have = set()
    if end is not None:
        for line in lines[1:end]:
            match = KEY.match(line)
            if match:
                have.add(match.group(1).lower())
    add = []
    for key, value in ours.items():
        for name in (key, "github_" + key):
            if name not in have:
                add.append(f"{name}: {value}")
                have.add(name)
                break
    if end is None:
        return "---\n" + "\n".join(add) + "\n---\n" + text
    return "\n".join(lines[:end] + add + lines[end:])


def linked_images(text, note, repo):
    """Repo-relative paths of the images a note links to, inside the repo only."""
    found = [a or b for a, b in MD_IMAGE.findall(text)] + HTML_IMAGE.findall(text)
    for link in found:
        link = urllib.parse.unquote(link.split("#")[0].split("?")[0])
        if not link or link.startswith("/") or SCHEME.match(link):
            continue
        if os.path.splitext(link)[1].lower() not in IMAGES:
            continue
        rel = os.path.normpath(os.path.join(os.path.dirname(note), link))
        if rel == ".." or rel.startswith("../") or os.path.isabs(rel):
            continue
        src = os.path.join(repo, rel)
        # realpath differs when a parent folder is a symlink.
        if small_file(src) and os.path.realpath(src) == src:
            yield rel


def stage(repo, out, name, url):
    repo = os.path.realpath(repo)
    for rel in notes(repo):
        src = os.path.join(repo, rel)
        with open(src, encoding="utf-8-sig", errors="replace", newline="") as f:
            text = f.read()
        # The file's own mtime, not today: an unchanged note stays byte-identical,
        # so rsync and Obsidian leave it alone.
        mtime = os.stat(src).st_mtime
        staged = with_front_matter(
            text,
            {
                "type": "github-doc",
                "repo": json.dumps(name),
                "path": json.dumps(rel, ensure_ascii=False),
                "source_url": json.dumps(f"{url}/blob/HEAD/{urllib.parse.quote(rel)}"),
                "synced": datetime.date.fromtimestamp(mtime).isoformat(),
            },
        )
        dst = os.path.join(out, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "w", encoding="utf-8", newline="") as f:
            f.write(staged)
        os.utime(dst, (mtime, mtime))
        for image in linked_images(text, rel, repo):
            target = os.path.join(out, image)
            if not os.path.exists(target):
                os.makedirs(os.path.dirname(target), exist_ok=True)
                shutil.copy2(os.path.join(repo, image), target)


def selftest():
    def write(path, data):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data if isinstance(data, bytes) else data.encode())

    def tree(root):
        return sorted(
            os.path.relpath(os.path.join(d, f), root)
            for d, _, files in os.walk(root)
            for f in files
        )

    with tempfile.TemporaryDirectory() as tmp:
        repo = os.path.join(tmp, "work", "repo")
        write(
            os.path.join(repo, "README.md"),
            "---\ntype: readme\ntitle: Demo\n---\n# Demo\n"
            "![logo](assets/logo.png)\n<img alt='x' src=\"assets/two.svg\">\n"
            "![spaced](<assets/one two.png>)\n"
            "![remote](https://example.org/a.png)\n![root](/assets/logo.png)\n"
            "![viadir](linkdir/in.png)\n",
        )
        write(
            os.path.join(repo, "docs", "guide.md"),
            "# Guide\n![up](../assets/logo.png)\n![escape](../../outside.png)\n",
        )
        write(os.path.join(repo, "assets", "logo.png"), b"png")
        write(os.path.join(repo, "assets", "two.svg"), b"<svg/>")
        write(os.path.join(repo, "assets", "one two.png"), b"png")
        write(os.path.join(repo, "docs", "big.png"), b"unlinked")
        write(os.path.join(repo, "docs", "huge.md"), b"x" * (6 * 1024 * 1024))
        os.symlink("../README.md", os.path.join(repo, "docs", "link.md"))
        write(os.path.join(tmp, "work", "outside.png"), b"outside")
        write(os.path.join(tmp, "work", "outdir", "in.png"), b"outside")
        os.symlink(os.path.join(tmp, "work", "outdir"), os.path.join(repo, "linkdir"))
        os.utime(os.path.join(repo, "README.md"), (86400 * 365, 86400 * 365))

        out = os.path.join(tmp, "stage")
        stage(repo, out, "repo", "https://github.com/o/repo")
        want = [
            "README.md",
            "assets/logo.png",
            "assets/one two.png",
            "assets/two.svg",
            "docs/guide.md",
        ]
        assert tree(out) == want, tree(out)

        readme = open(os.path.join(out, "README.md")).read()
        keys = [
            KEY.match(line).group(1)
            for line in readme.split("\n---\n")[0].split("\n")[1:]
        ]
        assert len(keys) == len(set(keys)), keys
        assert keys == [
            "type",
            "title",
            "github_type",
            "repo",
            "path",
            "source_url",
            "synced",
        ], keys
        assert "type: readme\n" in readme and "github_type: github-doc\n" in readme
        assert 'source_url: "https://github.com/o/repo/blob/HEAD/README.md"\n' in readme
        assert "synced: 1971-01-01\n" in readme
        assert readme.endswith("![viadir](linkdir/in.png)\n")
        assert os.stat(os.path.join(out, "README.md")).st_mtime == 86400 * 365

        guide = open(os.path.join(out, "docs", "guide.md")).read()
        assert guide.startswith(
            '---\ntype: github-doc\nrepo: "repo"\npath: "docs/guide.md"\n'
        ), guide
        assert guide.count("\n---\n") == 1 and guide.endswith("outside.png)\n")

        # Existing github_ keys win too, and a second run changes nothing.
        twice = with_front_matter("---\ntype: a\ngithub_type: b\n---\nx", {"type": "c"})
        assert twice == "---\ntype: a\ngithub_type: b\n---\nx", twice
        again = os.path.join(tmp, "again")
        stage(repo, again, "repo", "https://github.com/o/repo")
        for rel in want:
            a, b = os.path.join(out, rel), os.path.join(again, rel)
            assert open(a, "rb").read() == open(b, "rb").read(), rel
            assert os.stat(a).st_mtime == os.stat(b).st_mtime, rel
    print("selftest ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["selftest"]:
        selftest()
    elif len(sys.argv) == 6 and sys.argv[1] == "stage":
        stage(*sys.argv[2:])
    else:
        sys.exit(__doc__)
