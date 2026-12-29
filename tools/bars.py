#!/usr/bin/env python3
"""Compare the printer's bars with SBCL on random names (issue #734).

usage: python3 -I tools/bars.py <clara> <count> <seed>... -- <lisp files>

It makes COUNT random names of 2 to 5 characters for each SEED, out of
digits, the signs, the point, the slash, the extension characters, a few
letters of ASCII and a spread of capital letters above U+00FF. Then it
asks two printers for PRIN1-TO-STRING of MAKE-SYMBOL of each name: SBCL
(`sbcl` on the PATH, 2.6.10 here) and the world as a program on this
computer, which `make build/ansi/clara` builds. It prints how many names
the two printers write alike, how many differ, and the first few that do.

The world as a program answers a file of records, where a record is a
line with a number and a count of bytes, then that many bytes of a form,
and a newline (tools/host/ansi.c). Each form writes PRIN1-TO-STRING of a
name between two markers, and the output between the markers is the
answer. SBCL answers the same forms.
"""
import os
import random
import re
import subprocess
import sys

# The alphabet. The letters above U+00FF are capitals that read back as
# themselves, so a name of them alone needs no bars on either printer, and
# the only names that differ are the ones that could be a number.
ASCII = "012+-./^_EX*"
ABOVE = "ÑȂḆĀƵǍȞȺΑΔΩŽĜ"
ALPHABET = ASCII + ABOVE
MARK1, MARK2 = ">>>", "<<<"

# The form that writes PRIN1-TO-STRING of MAKE-SYMBOL of a name, with the
# reader and printer variables that both printers start from.
FORM = ('(let ((*print-gensym* nil) (*print-escape* t) (*print-readably* nil)'
        ' (*print-case* :upcase) (*readtable* (copy-readtable nil)))'
        ' (write-string "%s") (write-string (prin1-to-string (make-symbol "%s")))'
        ' (write-string "%s"))')


def names(count, seed):
    r = random.Random(seed)
    return [''.join(r.choice(ALPHABET) for _ in range(r.randint(2, 5))) for _ in range(count)]


def answers(text):
    return re.findall(re.escape(MARK1) + '(.*?)' + re.escape(MARK2), text, re.S)


def from_clara(clara, lisp, forms):
    records = []
    for i, form in enumerate(forms):
        body = form.encode("utf-8")
        records.append(b"%d %d\n" % (i, len(body)) + body + b"\n")
    path = "/tmp/claude-pk/bars-records.txt"
    open(path, "wb").write(b"".join(records))
    run = subprocess.run([clara] + lisp, env=dict(os.environ, ANSI_RECORDS=path),
                         capture_output=True)
    return answers(run.stdout.decode("utf-8", "replace"))


def from_sbcl(forms):
    path = "/tmp/claude-pk/bars-sbcl.lisp"
    open(path, "w", encoding="utf-8").write("\n".join(forms) + "\n")
    run = subprocess.run(["sbcl", "--non-interactive", "--load", path],
                         capture_output=True, text=True)
    return answers(run.stdout)


def main():
    clara = sys.argv[1]
    count = int(sys.argv[2])
    rest = sys.argv[3:]
    seeds = [int(s) for s in rest[:rest.index("--")]]
    lisp = rest[rest.index("--") + 1:]
    bad = 0
    for seed in seeds:
        each = names(count, seed)
        forms = [FORM % (MARK1, n.replace("\\", "\\\\").replace('"', '\\"'), MARK2) for n in each]
        here = from_clara(clara, lisp, forms)
        there = from_sbcl(forms)
        if len(here) != count or len(there) != count:
            print("seed %d: got %d from clara and %d from sbcl, wanted %d" % (seed, len(here), len(there), count))
            sys.exit(2)
        differ = [(n, h, t) for n, h, t in zip(each, here, there) if h != t]
        bad += len(differ)
        print("seed %d: %d names, %d differ" % (seed, count, len(differ)))
        for n, h, t in differ[:12]:
            print("  %-8r clara=%-12r sbcl=%r" % (n, h, t))
    print("%d names in all, %d differ" % (count * len(seeds), bad))
    sys.exit(1 if bad else 0)


main()
