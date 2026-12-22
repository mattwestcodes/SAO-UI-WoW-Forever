#!/usr/bin/env python3
"""Turn CHANGELOG.md into SAOChangelog.lua (the in-game "What's new" text).

Run from the repo root after editing CHANGELOG.md:  python3 tools/make_changelog.py
Keeps the newest MAX_VERSIONS versions. Markdown is converted to WoW color codes.
"""
import re

MAX_VERSIONS = 8
ACCENT = "ff66d9ff"   # version headers
LABEL = "ffffffff"    # **Fixes** / **Changes** labels
CODE = "ffffd27f"     # `commands`

def inline(s):
    s = s.replace("|", "||")
    s = re.sub(r"`([^`]+)`", lambda m: "|c%s%s|r" % (CODE, m.group(1)), s)
    s = re.sub(r"\*\*([^*]+)\*\*", lambda m: "|c%s%s|r" % (LABEL, m.group(1)), s)
    return s

def convert(md):
    out, versions = [], 0
    for raw in md.splitlines():
        line = raw.rstrip()
        if line.startswith("# "):
            continue
        m = re.match(r"^##\s+(.*)", line)
        if m:
            versions += 1
            if versions > MAX_VERSIONS:
                break
            if out:
                out.append("")
            out.append("|c%s%s|r" % (ACCENT, inline(m.group(1).strip())))
            continue
        m = re.match(r"^\*\*([^*]+)\*\*\s*$", line)
        if m:
            out.append("|c%s%s|r" % (LABEL, m.group(1).upper().replace("|", "||")))
            continue
        m = re.match(r"^\s*[-*]\s+(.*)", line)
        if m:
            out.append("  \u2022 " + inline(m.group(1)))
            continue
        if line.strip():
            out.append(inline(line.strip()))
    return "\n".join(out)

def lua_long_string(s):
    level = 0
    while ("]" + "=" * level + "]") in s:
        level += 1
    eq = "=" * level
    return "[" + eq + "[\n" + s + "\n]" + eq + "]"

def main():
    md = open("CHANGELOG.md", encoding="utf-8").read()
    text = convert(md)
    lua = ("-- Generated from CHANGELOG.md by tools/make_changelog.py - do not edit by hand.\n"
           "local _, ns = ...\n"
           "ns.CHANGELOG_TEXT = " + lua_long_string(text) + "\n")
    open("SAOChangelog.lua", "w", encoding="utf-8").write(lua)
    print("SAOChangelog.lua: %d lines" % (text.count("\n") + 1))

if __name__ == "__main__":
    main()
