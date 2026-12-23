#!/usr/bin/env python3
"""Put the latest release's key changelog notes at the top of CURSEFORGE.md.

CurseForge's API can upload files but can't edit a project description, so the
description lives in CURSEFORGE.md and is pasted into the project page on each
release. This script keeps its "What's new" block in sync with CHANGELOG.md:

  python3 tools/make_description.py

It reads the newest "## vX.Y.Z" section of CHANGELOG.md and writes a sectioned
summary (Fixes / Changes / New commands ...) between the WHATS-NEW markers at the
top of CURSEFORGE.md. Each note is cut to its first sentence and each section
to MAX_PER_SECTION notes, so the block stays short; the full text stays in the
changelog (CurseForge "Files" tab and the in-game changelog).
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHANGELOG = os.path.join(ROOT, "CHANGELOG.md")
DESCRIPTION = os.path.join(ROOT, "CURSEFORGE.md")
START, END = "<!-- WHATS-NEW:START -->", "<!-- WHATS-NEW:END -->"
MAX_PER_SECTION = 6

# A sentence ends at ". " (optionally after closing bold) followed by a capital,
# a bracket or a backtick, but not after common abbreviations.
SENTENCE_END = re.compile(r"(?<!\be\.g)(?<!\bi\.e)(?<!\betc)\.(\*\*)?\s+(?=[A-Z(`\[*])")


def latest_release(text):
    """Return (version, body lines) of the first '## v...' section."""
    lines = text.splitlines()
    start = next((i for i, l in enumerate(lines) if re.match(r"^##\s+v\S+", l)), None)
    if start is None:
        sys.exit("CHANGELOG.md has no '## vX.Y.Z' section")
    version = lines[start].split(None, 1)[1].strip()
    body = []
    for l in lines[start + 1:]:
        if l.startswith("## "):
            break
        body.append(l)
    return version, body


def first_sentence(note):
    m = SENTENCE_END.search(note)
    if not m:
        return note.strip()
    return note[:m.end(1) if m.group(1) else m.start() + 1].strip()


def sections(body):
    """Group bullets under their **Heading** lines (no heading -> 'Highlights')."""
    out, current = [], None
    for l in body:
        s = l.strip()
        head = re.fullmatch(r"\*\*(.+?)\*\*:?", s)
        if head:
            current = [head.group(1).rstrip(":"), []]
            out.append(current)
        elif s.startswith(("- ", "* ")):
            if current is None:
                current = ["Highlights", []]
                out.append(current)
            current[1].append(s[2:].strip())
        elif s and current and current[1]:
            current[1][-1] += " " + s  # wrapped bullet line
    return [c for c in out if c[1]]


def build_block(version, groups):
    lines = [START, f"## What's new in {version}", ""]
    for title, notes in groups:
        lines.append(f"### {title}")
        for n in notes[:MAX_PER_SECTION]:
            lines.append(f"- {first_sentence(n)}")
        extra = len(notes) - MAX_PER_SECTION
        if extra > 0:
            lines.append(f"- ...and {extra} more (full list in the changelog)")
        lines.append("")
    lines.append("*Full changelog: the Files tab here, or in game via the minimap button > What's new.*")
    lines.append("")
    lines.append("---")
    lines.append(END)
    return "\n".join(lines)


def main():
    with open(CHANGELOG, encoding="utf-8") as fh:
        version, body = latest_release(fh.read())
    block = build_block(version, sections(body))

    with open(DESCRIPTION, encoding="utf-8") as fh:
        desc = fh.read()
    if START in desc and END in desc:
        a, b = desc.index(START), desc.index(END) + len(END)
        desc = desc[:a] + block + desc[b:]
    else:
        # Insert after the draft-note title line so the block is the first thing pasted.
        head, sep, rest = desc.partition("\n")
        desc = head + sep + "\n" + block + "\n" + rest.lstrip("\n")
    with open(DESCRIPTION, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(desc)
    print(f"CURSEFORGE.md: What's new block updated for {version}")


if __name__ == "__main__":
    main()
