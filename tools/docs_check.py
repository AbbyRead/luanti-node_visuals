#!/usr/bin/env python3
"""Check the docs: relative links and anchors, ASCII-only text, mod.conf vs README.

Usage: docs_check.py [MOD_DIR]   (default: parent of tools/)
Exit 1 on any problem. Stdlib only.
"""
import re
import sys
from pathlib import Path

mod = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
problems = []


def fail(where, msg):
    problems.append(f"{where}: {msg}")


def rel(path):
    return str(path.relative_to(mod))


def md_files():
    return [mod / "README.md"] + sorted((mod / "docs").glob("*.md"))


def strip_fences(text):
    """Blank out fenced code blocks, keeping line numbers."""
    out, fence = [], None
    for line in text.split("\n"):
        m = re.match(r"\s*(`{3,}|~{3,})", line)
        if fence is None and m:
            fence = m.group(1)[0]
            out.append("")
        elif fence and m and m.group(1)[0] == fence:
            fence = None
            out.append("")
        else:
            out.append("" if fence else line)
    return out


def slug(title):
    """GitHub-style heading anchor."""
    title = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", title)
    title = title.replace("`", "").strip().lower()
    title = re.sub(r"[^\w\- ]", "", title)
    return title.replace(" ", "-")


_anchor_cache = {}


def anchors(path):
    if path not in _anchor_cache:
        seen, found = {}, set()
        for line in strip_fences(path.read_text(encoding="utf-8")):
            m = re.match(r"#{1,6}\s+(.*?)\s*#*\s*$", line)
            if m:
                s = slug(m.group(1))
                n = seen.get(s, 0)
                seen[s] = n + 1
                found.add(s if n == 0 else f"{s}-{n}")
        _anchor_cache[path] = found
    return _anchor_cache[path]


LINK = re.compile(r"(?<!!)\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")


def check_links():
    count = 0
    for path in md_files():
        for no, line in enumerate(strip_fences(path.read_text(encoding="utf-8")), 1):
            line = re.sub(r"`[^`]*`", "", line)  # ignore inline code
            for target in LINK.findall(line):
                if re.match(r"[a-z][a-z0-9+.-]*:", target):
                    continue  # http, mailto, ...
                count += 1
                file_part, _, frag = target.partition("#")
                dest = (path.parent / file_part).resolve() if file_part else path
                where = f"{rel(path)}:{no}"
                if not dest.exists():
                    fail(where, f"missing file: {target}")
                elif frag and dest.suffix == ".md" and frag not in anchors(dest):
                    fail(where, f"missing anchor: {target}")
    return count


def check_ascii():
    files = [p for p in mod.rglob("*") if p.is_file() and ".git" not in p.parts
             and p.suffix in {".md", ".py", ".sh", ".lua", ".json", ".txt", ".conf", ""}
             and p.name != "node_visuals.zip"]
    for path in sorted(files):
        for no, line in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
            for col, ch in enumerate(line, 1):
                if ord(ch) > 126 or (ord(ch) < 32 and ch != "\t"):
                    fail(f"{rel(path)}:{no}:{col}", f"non-ASCII character U+{ord(ch):04X}")
                    break
    return len(files)


def parse_conf(path):
    conf = {}
    for line in path.read_text(encoding="utf-8").split("\n"):
        m = re.match(r"\s*([\w]+)\s*=\s*(.*?)\s*$", line)
        if m and not line.lstrip().startswith("#"):
            conf[m.group(1)] = m.group(2)
    return conf


def names(value):
    return {n.strip().rstrip("?") for n in value.split(",") if n.strip()}


def check_conf():
    conf = parse_conf(mod / "mod.conf")
    readme = (mod / "README.md").read_text(encoding="utf-8")
    where = "README.md"

    first = readme.split("\n", 1)[0]
    if first != f"# {conf.get('name')}":
        fail(where, f"title {first!r} does not match mod.conf name {conf.get('name')!r}")

    m = re.search(r"^## Requirements\n(.*?)(?=^## |\Z)", readme, re.M | re.S)
    if not m:
        fail(where, "no '## Requirements' section")
        return
    section = m.group(1)

    ver = conf.get("min_minetest_version")
    stated = re.search(r"Luanti (\d+(?:\.\d+)*) or newer", section)
    if not stated:
        fail(where, "Requirements does not state 'Luanti X or newer'")
    elif ver and stated.group(1) != ver:
        fail(where, f"Requirements says Luanti {stated.group(1)}, mod.conf says {ver}")

    required, optional = set(), set()
    for bullet in re.findall(r"^- (.*)$", section, re.M):
        found = set(re.findall(r"`([\w]+)`", bullet))
        if bullet.startswith("Optional"):
            optional |= found
        elif not bullet.startswith("Luanti"):
            required |= found
    if required != names(conf.get("depends", "")):
        fail(where, f"required mods {sorted(required)} differ from mod.conf depends")
    if optional != names(conf.get("optional_depends", "")):
        fail(where, f"optional mods {sorted(optional)} differ from mod.conf optional_depends")

    # Other docs: any version or dependency statement must agree too.
    for path in md_files()[1:]:
        text = path.read_text(encoding="utf-8")
        for v in re.findall(r"Luanti\s+(\d+\.\d+(?:\.\d+)?)", text):
            if v != ver:
                fail(rel(path), f"mentions Luanti {v}, mod.conf says {ver}")


links = check_links()
ascii_files = check_ascii()
check_conf()
for p in problems:
    print(p)
print(f"{links} links, {ascii_files} files ASCII-checked, {len(problems)} problems")
sys.exit(1 if problems else 0)
