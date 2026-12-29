#!/usr/bin/env python3
"""The table of cased letters that kernel/lisp/print.c has, from SBCL.

usage: python3 -I tools/cased.py > table.c

Asks SBCL (`sbcl` on the PATH) which characters from U+00A0 up have an
upper or a lower case (UPPER-CASE-P or LOWER-CASE-P), and writes them as
ranges from the first to the last. SBCL counts such a letter as a number
marker in a name that could be a number, so it writes bars around |0Ñ|,
where the printer here wrote none (issue #734). A letter with no case,
such as a Han character, is no marker to SBCL, and 0中 keeps no bars.

That is the table cased_letters. The output goes to standard output, as
kernel/lisp/print.c has it: put it there in place of the old one.
Standard error says how many characters and ranges there are. SBCL is the
one that the printer follows, as for the NFKC tables of tools/nfkc.py.
"""
import re
import subprocess
import sys

LOWEST, HIGHEST, ACROSS = 0xA0, 0x10FFFF, 4

ASK = """
(loop for code from #x%X to #x%X
      for c = (code-char code)
      when (and c (or (upper-case-p c) (lower-case-p c)))
        do (format t "~X~%%" code))
""" % (LOWEST, HIGHEST)


def ranges(codes):
    out, start, prev = [], None, None
    for code in codes:
        if start is None:
            start = prev = code
        elif code == prev + 1:
            prev = code
        else:
            out.append((start, prev))
            start = prev = code
    if start is not None:
        out.append((start, prev))
    return out


def main():
    run = subprocess.run(["sbcl", "--non-interactive", "--eval", "(progn %s (sb-ext:exit))" % ASK],
                         capture_output=True, text=True)
    codes = [int(line, 16) for line in run.stdout.split() if re.fullmatch("[0-9A-F]+", line)]
    rs = ranges(codes)
    pairs = ["{ 0x%X, 0x%X }" % (lo, hi) for lo, hi in rs]
    print("/* %d cased letters beyond ASCII in %d ranges, by tools/cased.py and SBCL 2.6.10 */"
          % (len(codes), len(rs)))
    print("static const uint32_t cased_letters[][2] = {")
    for i in range(0, len(pairs), ACROSS):
        print("    " + ", ".join(pairs[i:i + ACROSS]) + ",")
    print("};")
    sys.stderr.write("%d characters, %d ranges\n" % (len(codes), len(rs)))


main()
