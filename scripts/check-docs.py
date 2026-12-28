#!/usr/bin/env python3
"""Offline checks for the project's bilingual Markdown files."""
import re
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
errors = []


def require(condition, path, message):
    if not condition:
        errors.append(f"{path.relative_to(ROOT)}: {message}")


def headings(text):
    return re.findall(r"^(#{1,6}) (.+)$", text, re.M)


def structure(text):
    return [(len(level), re.findall(r"\b\d+\.\d+\.\d+\b", title))
            for level, title in headings(text)]


def check_links(path, text):
    for link in re.findall(r"\]\(([^)]+)\)", text):
        url = urlsplit(link)
        if url.scheme or url.netloc:
            continue
        target = (path.parent / unquote(url.path)).resolve() if url.path else path
        if ROOT not in target.parents or not target.is_file():
            require(False, path, f"missing or out-of-tree link {link}")
        elif url.fragment and target.suffix == ".md":
            anchors = {re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-")
                       for _, title in headings(target.read_text(encoding="utf-8"))}
            require(unquote(url.fragment) in anchors, path, f"missing heading {link}")


def check_pair(en, ru):
    a, b = [p.read_text(encoding="utf-8") for p in (en, ru)]
    require(structure(a) == structure(b), ru, "heading levels or versions differ from English")
    if en.parent != ROOT and en.stem not in ("ARCHITECTURE", "CHANGELOG"):
        def sections(text):
            return re.findall(r"^<!-- section: ([a-z0-9-]+) -->\n##+ ", text, re.M)

        ids = sections(a)
        require(ids == sections(b) and len(ids) == len(set(ids)) == len(headings(a)) - 1,
                ru, "missing, duplicate or reordered section markers")
    for path, text in [(en, a), (ru, b)]:
        check_links(path, text)
        require(text.count("```") % 2 == 0, path, "unclosed code fence")
    if en.stem in ("ARCHITECTURE", "CHANGELOG"):
        versions = [tuple(map(int, v.split("."))) for v in
                    re.findall(r"^## (\d+\.\d+\.\d+)\b", a, re.M)]
        expected = sorted(set(versions), reverse=en.stem == "CHANGELOG")
        require(versions and versions == expected, en, "duplicate or out-of-order versions")
    if en.stem == "HOST_INTEGRATION":
        pattern = r"^\|[^|]+\|[^|]+\|[^|]+\|\s*([A-Z_]+)\s*\|"
        statuses = re.findall(pattern, a, re.M)
        require(statuses and statuses == re.findall(pattern, b, re.M), ru,
                "integration statuses differ")
    if en.stem == "MCP":
        def tools(text):
            return re.findall(r"`([a-z_]+)`", "\n".join(
                line for line in text.splitlines() if line.startswith("|")))
        require(tools(a) and tools(a) == tools(b), ru, "MCP tool lists differ")


en_dir, ru_dir = DOCS / "en", DOCS / "ru"
files = {p.name for d in (en_dir, ru_dir) for p in d.glob("*.md")}
for lang, other, home in [("en", "ru", "README.md"), ("ru", "en", "README.ru.md")]:
    folder = DOCS / lang
    index = folder / "README.md"
    toc = index.read_text(encoding="utf-8")
    for name in sorted(files):
        path = folder / name
        if not path.is_file():
            require(False, path, "missing translation")
            continue
        text = path.read_text(encoding="utf-8")
        require(f"](../{other}/{name})" in text, path, "missing language switch")
        require(f"](../../{home})" in text, path, "missing home link")
        if name != "README.md":
            require(f"]({name})" in toc, index, f"missing entry for {name}")
            require("](README.md)" in text, path, "missing contents link")
        if lang == "en" and (ru_dir / name).is_file():
            check_pair(path, ru_dir / name)

check_pair(ROOT / "README.md", ROOT / "README.ru.md")
for name in ["CONTRIBUTING.md", "SECURITY.md", "THIRD_PARTY_NOTICES.md"]:
    path = ROOT / name
    check_links(path, path.read_text(encoding="utf-8"))

if errors:
    raise SystemExit("\n".join(errors))
print(f"Verified {len(files)} documentation pairs, root guides and local links.")
