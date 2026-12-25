#!/usr/bin/env python3
"""Build the ClaraOS website into a directory.

usage: python3 -I site/build.py [out-dir]      (default: build/site)
       python3 -I site/build.py --sessions <dir>

The pages are site/index.html, site/manual.html, the user manual, and
site/milestones.html, the list of every version, with their {{...}} marks
filled in from the repository, so that the site cannot fall behind it:

  {{version}}
      CLARA_VERSION in kernel/kernel.h
  {{done}} {{total}} {{latest}} {{roadmap}}
      from the milestone list in ROADMAP.md
  {{since}}
      from the list under "Infrastructure, done" there, which is the work
      beside the milestones and since the last of them
  {{screenshot}}
      the version that site/boot.png is a picture of, which is written in
      the picture itself (below)
  {{spleen:some text}}
      the text drawn with the console's font, fonts/spleen-8x16.bdf, one
      inline SVG per word
  {{style}}
      in the other two pages: the style sheet of site/index.html, which
      all three share

       python3 -I site/build.py --screenshot <png> <serial log>

The manual cannot fall behind either, in two ways. Every name that the
system gives a meaning, the special forms and the functions in C
(kernel/lisp/eval.c, builtin.c, symbol.c), what lisp/boot.lisp,
lisp/clos.lisp and lisp/pprint.lisp export,
and what the package of every other file in lisp/ exports, has to be in
one of the manual's lists of names, the elements of the class "names", and
nothing else may be in one: a function that is added without a word in the
manual stops the build, and so does a word about one that is gone. And
what the manual shows of the prompt is typed at a kernel:
--sessions writes the manual's transcripts, the <pre> elements of the
class "session", out as sessions for tools/boottest.sh, manual-first.txt
for a machine that has just started and manual-again.txt for the same
machine started again from the world that the first session saved (the
class "session again"), and `make test` boots both.

A page's links into itself are held as well: one that names an id which is
not there stops the build, and so does an id that is there twice, since a
browser goes to the first of the two and a link to the second lands in
another chapter. So does a link to a page that the site does not have.

And the versions: the two lists of ROADMAP.md say which piece of work each
version was, and the build stops when the kernel's version is in neither,
when two entries record one version, or when a number between two that are
recorded is missing. The page of the milestones shows what the lists say,
so a version cannot go by without a line there.

ROADMAP.md has only the head of each piece of work. The full text of each
is in docs/roadmap/, and the build stops when a head has no text there, or
when a text in the file of a month has no head.

Nor can the picture on the front page, site/boot.png, which is what a
screen showed at the end of `make test`. --screenshot makes it of such a
screenshot and writes into it, as a line of text that a PNG file can
carry, the version that the machine named in the first line of its report
on the serial port. The site is not built from a picture of another
version than the kernel's: `make test` and `make screenshot` go with
every change of version.

Run by `make site` and by .github/workflows/site.yml, which publishes the
result on GitHub Pages. Only the standard library is used.
"""
import glob
import html
import os
import re
import shutil
import struct
import sys
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(ROOT, "site")


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as f:
        return f.read()


def load_font(text):
    """A BDF font as {code point: [(x, y, run length), ...]}, y counted from the top of the cell."""
    glyphs, lines = {}, text.split("\n")
    ascent = code = box = None
    i = 0
    while i < len(lines):
        word = lines[i].split()
        if word[:1] == ["FONTBOUNDINGBOX"]:
            ascent = int(word[2]) + int(word[4])  # cell height plus the (negative) descent
        elif word[:1] == ["ENCODING"]:
            code = int(word[1])
        elif word[:1] == ["BBX"]:
            box = [int(n) for n in word[1:5]]  # width, height, x offset, y offset
        elif word[:1] == ["BITMAP"]:
            runs, top = [], ascent - (box[1] + box[3])
            for row in range(box[1]):
                i += 1
                digits = lines[i].strip()
                bits = bin(int(digits, 16))[2:].zfill(len(digits) * 4)[:box[0]]
                for run in re.finditer("1+", bits):
                    runs.append((box[2] + run.start(), top + row, len(run.group())))
            glyphs[code] = runs
        i += 1
    return glyphs


def spleen(text, font):
    """Inline SVG for text. Each word is its own drawing so that a line can break between words."""
    words = []
    for word in text.split():
        path = "".join(f"M{8 * n + x} {y}h{length}v1h-{length}z"
                       for n, char in enumerate(word) for x, y, length in font[ord(char)])
        words.append(f'<svg style="--n:{len(word)}" viewBox="0 0 {8 * len(word)} 16" aria-hidden="true">'
                     f'<path d="{path}"/></svg>')
    return f'<span class="spleen" role="img" aria-label="{html.escape(text, quote=True)}">{"".join(words)}</span>'


def defined():
    """The names that the system gives a meaning as it starts, by package:
    the special forms, the functions in C whose names do not begin with a
    %, the symbols that the substrate makes external by hand, what
    lisp/boot.lisp exports, and what the package of each other file in
    lisp/ does."""
    names = {"COMMON-LISP": {"NIL"}, "CLARA": set(), "CLARA.UNSAFE": set()}
    evaluator, builtins = read("kernel", "lisp", "eval.c"), read("kernel", "lisp", "builtin.c")
    for name in re.findall(r'^    \{ "([^"]+)"', evaluator + builtins, flags=re.M):
        package, _, own = name.rpartition(":")
        if not own.startswith("%") and own != "QUASIQUOTE":
            names[package or "COMMON-LISP"].add(own)
    for source in (evaluator, read("kernel", "lisp", "symbol.c")):
        names["COMMON-LISP"].update(re.findall(r'lisp_symbol_in\((?:cl|lisp_roots\.common_lisp), "([^"]+)", 1\)', source))
    boot = read("lisp", "boot.lisp")
    language, _, clara = boot.partition('(in-package "CLARA")')
    for package, text in (("COMMON-LISP", language), ("CLARA", clara)):
        exports = re.search(r"\(export '\((.*?)\)\)", text, flags=re.S)
        if not exports:
            sys.exit(f"site/build.py: lisp/boot.lisp no longer says what it exports from {package}")
        names[package].update(word.upper() for word in exports.group(1).split())
    # The object system and the pretty printer are files of their own, which export their names from
    # COMMON-LISP as boot.lisp does.
    for file in ("clos.lisp", "pprint.lisp"):
        exports = re.search(r"\(export '\((.*?)\)\)", read("lisp", file), flags=re.S)
        if not exports:
            sys.exit(f"site/build.py: lisp/{file} no longer says what it exports from COMMON-LISP")
        names["COMMON-LISP"].update(word.upper() for word in exports.group(1).split())
    for path in sorted(glob.glob(os.path.join(ROOT, "lisp", "*.lisp"))):
        with open(path, encoding="utf-8") as f:
            text = f.read()
        # A DEFPACKAGE goes on to the next line that begins at the margin: a file can make a second package,
        # which it never goes into (lisp/clos.lisp, CLARA.MOP).
        for package, options in re.findall(r'^\(defpackage "([^"]+)"(.*?)^(?=\S)', text, flags=re.M | re.S):
            exports = re.search(r"\(:export(.*?)\)\)", options, flags=re.S)
            names[package] = set(re.findall(r'"([^"]+)"', exports.group(1))) if exports else set()
    return names


def check_names(manual):
    """The manual's lists of names against what is defined: stops the build
    when a name is in one and not in the other."""
    listed = {}
    for package, block in re.findall(r'<p class="names"(?: data-package="([^"]+)")?>(.*?)</p>', manual, flags=re.S):
        package = package or "COMMON-LISP"
        for name in re.findall(r"<code>(.*?)</code>", block, flags=re.S):
            name = html.unescape(name).upper()
            if name.startswith(package + ":"):
                name = name[len(package) + 1:]
            listed.setdefault(package, set()).add(name)
    problems = []
    for package, names in sorted(defined().items()):
        missing, gone = names - listed.get(package, set()), listed.get(package, set()) - names
        if missing:
            problems.append(f"the manual has no word about {' '.join(sorted(missing))} of {package}")
        if gone:
            problems.append(f"the manual lists {' '.join(sorted(gone))} in {package}, and nothing defines that")
    if problems:
        sys.exit("site/build.py: site/manual.html is behind the kernel:\n  " + "\n  ".join(problems))


def check_anchors(name, page, pages):
    """A page's links into itself against its ids, and its links to other
    pages of the site against the pages there are: stops the build when a
    link names an id that is not there, an id is there twice, or a link
    names a page that is not built."""
    ids = re.findall(r'\sid="([^"]*)"', page)
    links = set(re.findall(r'\shref="#([^"]*)"', page))
    others = set(re.findall(r'\shref="([\w.-]+\.html)(?:#[^"]*)?"', page))
    problems = [f"the id {anchor} is there {ids.count(anchor)} times" for anchor in sorted(set(ids)) if ids.count(anchor) > 1]
    problems += [f"a link goes to #{anchor}, and nothing has that id" for anchor in sorted(links - set(ids))]
    problems += [f"a link goes to {other}, and the site has no such page" for other in sorted(others - set(pages))]
    if problems:
        sys.exit(f"site/build.py: site/{name} does not lead where it says:\n  " + "\n  ".join(problems))


PNG = b"\x89PNG\r\n\x1a\n"


def png_chunks(data, name):
    """The chunks of a PNG file as [(type, data), ...]."""
    if data[:8] != PNG:
        sys.exit(f"site/build.py: {name} is not a PNG file")
    chunks, at = [], 8
    while at + 12 <= len(data):
        length, kind = struct.unpack(">I4s", data[at:at + 8])
        chunks.append((kind, data[at + 8:at + 8 + length]))
        at += 12 + length
    return chunks


def pictured(data, name):
    """The version that a picture says it is of, or None when it says none."""
    for kind, text in png_chunks(data, name):
        key, _, value = text.partition(b"\0")
        if kind == b"tEXt" and key == b"ClaraOS":
            return value.decode("latin-1")
    return None


def screenshot(picture, log):
    """site/boot.png, made of a screenshot of the boot test and of what the
    same machine wrote to its serial port, whose first line names the
    version: the picture carries it from then on."""
    with open(picture, "rb") as f:
        data = f.read()
    with open(log, encoding="utf-8", errors="replace") as f:
        version = re.search(r"^ClaraOS ([\d.]+) on ", f.read(), flags=re.M)
    if not version:
        sys.exit(f"site/build.py: {log} does not say which version of ClaraOS started")
    chunks = [chunk for chunk in png_chunks(data, picture) if chunk[0] != b"tEXt"]
    chunks.insert(1, (b"tEXt", b"ClaraOS\0" + version.group(1).encode("ascii")))
    with open(os.path.join(SITE, "boot.png"), "wb") as f:
        f.write(PNG)
        for kind, text in chunks:
            f.write(struct.pack(">I", len(text)) + kind + text + struct.pack(">I", zlib.crc32(kind + text)))
    print(f"wrote site/boot.png: the screen of version {version.group(1)}")


def sessions(manual):
    """What the manual shows of the prompt, as two sessions for
    tools/boottest.sh: of a machine that has just started, and of the same
    machine started again. A line that is the key Ctrl-C is the boot
    test's own line for it, and so is what a line of the machine's ends
    with as an answer, which is typed where a form reads a line: the boot
    test's line for it stands before the line that the answer ends."""
    out = {"first": [], "again": []}
    for which, block in re.findall(r'<pre class="session( again)?">(.*?)</pre>', manual, flags=re.S):
        for line in block.strip("\n").split("\n"):
            if line.strip() == "<kbd>Ctrl-C</kbd>":
                out["again" if which else "first"].append("^C")
            else:
                answer = re.search(r'<kbd class="answer">(.*)</kbd>$', line)
                if answer:
                    out["again" if which else "first"].append(
                        ("^A " + html.unescape(re.sub(r"<[^>]+>", "", answer.group(1)))).rstrip())
                out["again" if which else "first"].append(html.unescape(re.sub(r"<[^>]+>", "", line)))
    return out


def milestones(roadmap):
    """The milestone list of ROADMAP.md as [(group, [(code, title, version or None), ...]), ...]."""
    groups, lines = [], roadmap.split("\n")
    for n, line in enumerate(lines):
        if line.startswith(("Later", "Infrastructure")):
            break
        item = re.match(r"- \[(x| )\] \*\*(M\w+) (.+?)\.?\*\*(.*)", line)
        if item:
            done, code, title, rest = item.groups()
            version = re.search(r"version ([\d.]+)", rest) if done == "x" else None
            groups[-1][1].append((code, title, version.group(1) if version else None))
        elif line.endswith(":") and n + 2 < len(lines) and lines[n + 2].startswith("- ["):
            groups.append((line[:-1], []))
    return groups


def pieces(roadmap):
    """What ROADMAP.md lists under "Infrastructure, done", the work beside
    the milestones and since the last of them, in the order of the file, as
    [(title, (year, month, day), version or None, [issue, ...]), ...]. An
    entry begins `- **Title** (2026-11-22, version 0.0.49).` or, when it
    left the system as it was, `- **Title** (2026-11-22, issue #39; ...)`,
    and either may go on to the next line."""
    lines, out = roadmap.split("\n"), []
    if "Infrastructure, done:" not in lines:
        return out
    n = lines.index("Infrastructure, done:") + 1
    while n < len(lines) and (not lines[n] or lines[n].startswith(("- ", "  "))):
        if lines[n].startswith("- "):
            head = " ".join(line.strip() for line in lines[n:n + 3])
            entry = re.match(r"- \*\*(.+?)\*\* \((\d{4})-(\d\d)-(\d\d), ([^)]*)\)", head)
            version = re.match(r"version (\d+(?:\.\d+)*)", entry.group(5)) if entry else None
            issues = re.findall(r"#(\d+)", entry.group(5).partition(";")[0]) if entry and not version else []
            if not version and not issues:
                sys.exit(f"site/build.py: ROADMAP.md, line {n + 1}: an entry under \"Infrastructure, done\" has to begin"
                         " `- **Title** (2026-11-22, version 0.0.49)`, or have `issue #39; ...` where the version is")
            out.append((entry.group(1), entry.group(2, 3, 4), version.group(1) if version else None, issues))
        n += 1
    return out


def check_versions(recorded, kernel):
    """The versions that ROADMAP.md records, as [(version, entry), ...],
    against each other and against the kernel's: stops the build when the
    kernel's version has no entry, when an entry is ahead of the kernel,
    when two entries record one version, or when a number between two that
    are recorded is recorded nowhere."""
    def number(version):
        return tuple(int(part) for part in version.split("."))

    def name(numbers):
        return ".".join(str(part) for part in numbers)

    entries = {}
    for version, entry in recorded:
        entries.setdefault(number(version), []).append(entry)
    problems = [f"version {name(version)} is recorded by {len(names)} entries: {', '.join(names)}"
                for version, names in sorted(entries.items()) if len(names) > 1]
    if number(kernel) not in entries:
        problems.append(f"no entry records version {kernel}, which is the kernel's")
    problems += [f"{names[0]} is recorded as version {name(version)}, and the kernel is at {kernel}"
                 for version, names in sorted(entries.items()) if version > number(kernel)]
    known = sorted(version for version in entries if version <= number(kernel))
    for before, after in zip(known, known[1:]):
        if before[:-1] == after[:-1]:
            problems += [f"no entry records version {name(before[:-1] + (patch,))}" for patch in range(before[-1] + 1, after[-1])]
    if problems:
        sys.exit("site/build.py: ROADMAP.md does not say which piece of work each version was:\n  " + "\n  ".join(problems))



def check_texts(groups, since, texts):
    """The heads of ROADMAP.md against docs/roadmap/, which has the full text
    of each piece of work, as {file name: text}: stops the build when a head
    has no text there, and when a text in the file of a month has no head."""
    codes, titles, dated = set(), set(), []
    for name, text in sorted(texts.items()):
        lines = text.split("\n")
        for n, line in enumerate(lines):
            code = re.match(r"- \[(?:x| )\] \*\*(M\w+) ", line)
            head = " ".join(part.strip() for part in lines[n:n + 3]) if line.startswith("- **") else ""
            entry = re.match(r"- \*\*(.+?)\*\*( \(\d{4}-\d\d-\d\d, )?", head)
            if code:
                codes.add(code.group(1))
            if entry:
                titles.add(entry.group(1))
                if entry.group(2) and re.fullmatch(r"\d{4}-\d\d\.md", name):
                    dated.append((name, entry.group(1)))
    heads = {title for title, *_ in since}
    problems = [f"the milestone {code} has no text in docs/roadmap/" for _, group in groups for code, *_ in group if code not in codes]
    problems += [f"\"{title}\" has no text in docs/roadmap/" for title in sorted(heads - titles)]
    problems += [f"docs/roadmap/{name}: \"{title}\" has no head in ROADMAP.md" for name, title in dated if title not in heads]
    if problems:
        sys.exit("site/build.py: ROADMAP.md and docs/roadmap/ do not have the same pieces of work:\n  " + "\n  ".join(problems))



def check_texts(groups, since, texts):
    """The heads of ROADMAP.md against docs/roadmap/, which has the full text
    of each piece of work, as {file name: text}: stops the build when a head
    has no text there, and when a text in the file of a month has no head."""
    codes, titles, dated = set(), set(), []
    for name, text in sorted(texts.items()):
        lines = text.split("\n")
        for n, line in enumerate(lines):
            code = re.match(r"- \[(?:x| )\] \*\*(M\w+) ", line)
            head = " ".join(part.strip() for part in lines[n:n + 3]) if line.startswith("- **") else ""
            entry = re.match(r"- \*\*(.+?)\*\*( \(\d{4}-\d\d-\d\d, )?", head)
            if code:
                codes.add(code.group(1))
            if entry:
                titles.add(entry.group(1))
                if entry.group(2) and re.fullmatch(r"\d{4}-\d\d\.md", name):
                    dated.append((name, entry.group(1)))
    heads = {title for title, *_ in since}
    problems = [f"the milestone {code} has no text in docs/roadmap/" for _, group in groups for code, *_ in group if code not in codes]
    problems += [f"\"{title}\" has no text in docs/roadmap/" for title in sorted(heads - titles)]
    problems += [f"docs/roadmap/{name}: \"{title}\" has no head in ROADMAP.md" for name, title in dated if title not in heads]
    if problems:
        sys.exit("site/build.py: ROADMAP.md and docs/roadmap/ do not have the same pieces of work:\n  " + "\n  ".join(problems))



def check_texts(groups, since, texts):
    """The heads of ROADMAP.md against docs/roadmap/, which has the full text
    of each piece of work, as {file name: text}: stops the build when a head
    has no text there, and when a text in the file of a month has no head."""
    codes, titles, dated = set(), set(), []
    for name, text in sorted(texts.items()):
        lines = text.split("\n")
        for n, line in enumerate(lines):
            code = re.match(r"- \[(?:x| )\] \*\*(M\w+) ", line)
            head = " ".join(part.strip() for part in lines[n:n + 3]) if line.startswith("- **") else ""
            entry = re.match(r"- \*\*(.+?)\*\*( \(\d{4}-\d\d-\d\d, )?", head)
            if code:
                codes.add(code.group(1))
            if entry:
                titles.add(entry.group(1))
                if entry.group(2) and re.fullmatch(r"\d{4}-\d\d\.md", name):
                    dated.append((name, entry.group(1)))
    heads = {title for title, *_ in since}
    problems = [f"the milestone {code} has no text in docs/roadmap/" for _, group in groups for code, *_ in group if code not in codes]
    problems += [f"\"{title}\" has no text in docs/roadmap/" for title in sorted(heads - titles)]
    problems += [f"docs/roadmap/{name}: \"{title}\" has no head in ROADMAP.md" for name, title in dated if title not in heads]
    if problems:
        sys.exit("site/build.py: ROADMAP.md and docs/roadmap/ do not have the same pieces of work:\n  " + "\n  ".join(problems))



def check_texts(groups, since, texts):
    """The heads of ROADMAP.md against docs/roadmap/, which has the full text
    of each piece of work, as {file name: text}: stops the build when a head
    has no text there, and when a text in the file of a month has no head."""
    codes, titles, dated = set(), set(), []
    for name, text in sorted(texts.items()):
        lines = text.split("\n")
        for n, line in enumerate(lines):
            code = re.match(r"- \[(?:x| )\] \*\*(M\w+) ", line)
            head = " ".join(part.strip() for part in lines[n:n + 3]) if line.startswith("- **") else ""
            entry = re.match(r"- \*\*(.+?)\*\*( \(\d{4}-\d\d-\d\d, )?", head)
            if code:
                codes.add(code.group(1))
            if entry:
                titles.add(entry.group(1))
                if entry.group(2) and re.fullmatch(r"\d{4}-\d\d\.md", name):
                    dated.append((name, entry.group(1)))
    heads = {title for title, *_ in since}
    problems = [f"the milestone {code} has no text in docs/roadmap/" for _, group in groups for code, *_ in group if code not in codes]
    problems += [f"\"{title}\" has no text in docs/roadmap/" for title in sorted(heads - titles)]
    problems += [f"docs/roadmap/{name}: \"{title}\" has no head in ROADMAP.md" for name, title in dated if title not in heads]
    if problems:
        sys.exit("site/build.py: ROADMAP.md and docs/roadmap/ do not have the same pieces of work:\n  " + "\n  ".join(problems))



def check_texts(groups, since, texts):
    """The heads of ROADMAP.md against docs/roadmap/, which has the full text
    of each piece of work, as {file name: text}: stops the build when a head
    has no text there, and when a text in the file of a month has no head."""
    codes, titles, dated = set(), set(), []
    for name, text in sorted(texts.items()):
        lines = text.split("\n")
        for n, line in enumerate(lines):
            code = re.match(r"- \[(?:x| )\] \*\*(M\w+) ", line)
            head = " ".join(part.strip() for part in lines[n:n + 3]) if line.startswith("- **") else ""
            entry = re.match(r"- \*\*(.+?)\*\*( \(\d{4}-\d\d-\d\d, )?", head)
            if code:
                codes.add(code.group(1))
            if entry:
                titles.add(entry.group(1))
                if entry.group(2) and re.fullmatch(r"\d{4}-\d\d\.md", name):
                    dated.append((name, entry.group(1)))
    heads = {title for title, *_ in since}
    problems = [f"the milestone {code} has no text in docs/roadmap/" for _, group in groups for code, *_ in group if code not in codes]
    problems += [f"\"{title}\" has no text in docs/roadmap/" for title in sorted(heads - titles)]
    problems += [f"docs/roadmap/{name}: \"{title}\" has no head in ROADMAP.md" for name, title in dated if title not in heads]
    if problems:
        sys.exit("site/build.py: ROADMAP.md and docs/roadmap/ do not have the same pieces of work:\n  " + "\n  ".join(problems))



def check_texts(groups, since, texts):
    """The heads of ROADMAP.md against docs/roadmap/, which has the full text
    of each piece of work, as {file name: text}: stops the build when a head
    has no text there, and when a text in the file of a month has no head."""
    codes, titles, dated = set(), set(), []
    for name, text in sorted(texts.items()):
        lines = text.split("\n")
        for n, line in enumerate(lines):
            code = re.match(r"- \[(?:x| )\] \*\*(M\w+) ", line)
            head = " ".join(part.strip() for part in lines[n:n + 3]) if line.startswith("- **") else ""
            entry = re.match(r"- \*\*(.+?)\*\*( \(\d{4}-\d\d-\d\d, )?", head)
            if code:
                codes.add(code.group(1))
            if entry:
                titles.add(entry.group(1))
                if entry.group(2) and re.fullmatch(r"\d{4}-\d\d\.md", name):
                    dated.append((name, entry.group(1)))
    heads = {title for title, *_ in since}
    problems = [f"the milestone {code} has no text in docs/roadmap/" for _, group in groups for code, *_ in group if code not in codes]
    problems += [f"\"{title}\" has no text in docs/roadmap/" for title in sorted(heads - titles)]
    problems += [f"docs/roadmap/{name}: \"{title}\" has no head in ROADMAP.md" for name, title in dated if title not in heads]
    if problems:
        sys.exit("site/build.py: ROADMAP.md and docs/roadmap/ do not have the same pieces of work:\n  " + "\n  ".join(problems))


MONTHS = ("January", "February", "March", "April", "May", "June",
          "July", "August", "September", "October", "November", "December")


def roadmap_html(groups):
    """The milestones, a group of the roadmap at a time. The spaces between
    the parts of a row are for what shows a page without its style sheet,
    Ares for one: a row is words there, and they must not run together."""
    out = ['<div class="roadmap">']
    for group, items in groups:
        out.append(f"<div><h3>{html.escape(group)}</h3><ol>")
        for code, title, version in items:
            state = ' class="done"' if version else ""
            stamp = f' <span class="version">{version}</span>' if version else ""
            out.append(f"<li{state}><span>{code}</span> <span>{html.escape(title)}</span>{stamp}</li>")
        out.append("</ol></div>")
    out.append("</div>")
    return "\n    ".join(out)


def pieces_html(items):
    """The work beside the milestones and since them, a day at a time. A
    piece that left the system as it was has no version, and shows the
    issue that it settled where the version would be."""
    out, day = ['<div class="roadmap since">'], None
    for title, date, version, issues in items:
        if date != day:
            if day:
                out.append("</ol></div>")
            day = date
            out.append(f'<div><h3><time datetime="{"-".join(date)}">{int(date[2])} {MONTHS[int(date[1]) - 1]} {date[0]}</time></h3><ol>')
        stamp = version or ", ".join(f'<a href="https://github.com/the-clara-os/clara-os/issues/{issue}">#{issue}</a>'
                                     for issue in issues)
        out.append(f'<li class="done"><span>{html.escape(title)}</span> <span class="version">{stamp}</span></li>')
    out.append("</ol></div>")
    out.append("</div>")
    return "\n    ".join(out)


def main():
    manual = read("site", "manual.html")
    if sys.argv[1:2] == ["--screenshot"] and len(sys.argv) == 4:
        screenshot(sys.argv[2], sys.argv[3])
        return
    if sys.argv[1:2] == ["--sessions"] and len(sys.argv) == 3:
        os.makedirs(sys.argv[2], exist_ok=True)
        for name, lines in sessions(manual).items():
            if not lines:
                sys.exit(f"site/build.py: the manual shows nothing of the prompt for the session {name}")
            with open(os.path.join(sys.argv[2], f"manual-{name}.txt"), "w", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")
        return
    check_names(manual)
    index = read("site", "index.html")
    pages = {"index.html": index, "manual.html": manual, "milestones.html": read("site", "milestones.html")}
    for name, page in pages.items():
        check_anchors(name, page, pages)
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "build", "site")
    roadmap = read("ROADMAP.md")
    groups, since = milestones(roadmap), pieces(roadmap)
    items = [item for _, group in groups for item in group]
    done = [item for item in items if item[2]]
    if len(items) < 10 or not done:
        sys.exit("site/build.py: could not find the milestone list in ROADMAP.md")
    if not since:
        sys.exit("site/build.py: could not find the list under \"Infrastructure, done\" in ROADMAP.md")
    texts = os.path.join(ROOT, "docs", "roadmap")
    check_texts(groups, since, {name: read("docs", "roadmap", name) for name in sorted(os.listdir(texts)) if name.endswith(".md")})
    texts = os.path.join(ROOT, "docs", "roadmap")
    check_texts(groups, since, {name: read("docs", "roadmap", name) for name in sorted(os.listdir(texts)) if name.endswith(".md")})
    texts = os.path.join(ROOT, "docs", "roadmap")
    check_texts(groups, since, {name: read("docs", "roadmap", name) for name in sorted(os.listdir(texts)) if name.endswith(".md")})
    texts = os.path.join(ROOT, "docs", "roadmap")
    check_texts(groups, since, {name: read("docs", "roadmap", name) for name in sorted(os.listdir(texts)) if name.endswith(".md")})
    texts = os.path.join(ROOT, "docs", "roadmap")
    check_texts(groups, since, {name: read("docs", "roadmap", name) for name in sorted(os.listdir(texts)) if name.endswith(".md")})
    texts = os.path.join(ROOT, "docs", "roadmap")
    check_texts(groups, since, {name: read("docs", "roadmap", name) for name in sorted(os.listdir(texts)) if name.endswith(".md")})
    font = load_font(read("fonts", "spleen-8x16.bdf"))

    version = re.search(r'#define CLARA_VERSION "([\d.]+)"', read("kernel", "kernel.h"))
    if not version:
        sys.exit("site/build.py: could not find CLARA_VERSION in kernel/kernel.h")
    check_versions([(item[2], f"{item[0]} {item[1]}") for item in done] + [(piece[2], piece[0]) for piece in since if piece[2]],
                   version.group(1))

    with open(os.path.join(SITE, "boot.png"), "rb") as f:
        shown = pictured(f.read(), "site/boot.png")
    if shown != version.group(1):
        sys.exit(f"site/build.py: site/boot.png is a picture of {'version ' + shown if shown else 'no version that it names'},"
                 f" and the kernel is version {version.group(1)}: run `make test`, then `make screenshot`")

    values = {
        "version": version.group(1),
        "screenshot": shown,
        "done": str(len(done)),
        "total": str(len(items)),
        "latest": f"{done[-1][0]}, {done[-1][1]}",
        "roadmap": roadmap_html(groups),
        "since": pieces_html(since),
    }
    values["style"] = re.search(r"<style>\n(.*?)</style>", index, flags=re.S).group(1)
    os.makedirs(out, exist_ok=True)
    for name, page in pages.items():
        page = re.sub(r"<!-- The source of the ClaraOS .*?-->\n", "", page, count=1, flags=re.S)
        page = re.sub(r"\{\{(\w+)\}\}", lambda m: values[m.group(1)], page)
        page = re.sub(r"\{\{spleen:(.*?)\}\}", lambda m: spleen(m.group(1), font), page)
        with open(os.path.join(out, name), "w", encoding="utf-8") as f:
            f.write(page)
    for name in ("sun.png", "boot.png"):
        shutil.copyfile(os.path.join(SITE, name), os.path.join(out, name))
    print(f"wrote {out}: version {values['version']}, {values['done']} of {values['total']} milestones done")


if __name__ == "__main__":
    main()
