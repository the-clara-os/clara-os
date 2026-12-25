#!/usr/bin/env python3
"""The characters above U+00FF that SBCL writes bars around, as kernel/lisp/print.c has them.

usage: python3 -I tools/nfkc.py > table.c

Asks SBCL (`sbcl` on the PATH) to print each name of one character from
U+0100 to U+2FFFF, and keeps the characters whose name it writes between
bars. SBCL's reader changes a name to the normal form NFKC, and its
printer writes bars around a name that NFKC would change. The small
letters that have a capital letter get bars in SBCL for another reason:
its reader would make capitals of them. Those are issue #205, and the
table leaves them out.

The table goes to standard output, as the ranges of `nfkc_changes` in
kernel/lisp/print.c: put it there in place of the old one. Standard error
says how many characters and ranges there are, and where Python's
unicodedata says something else of NFKC than SBCL does. SBCL is the one
that the printer follows.
"""
import os
import subprocess
import sys
import tempfile
import unicodedata

LOWEST, HIGHEST = 0x100, 0x2FFFF
ACROSS = 4

# For each name that SBCL writes between bars: the code, and 1 when the
# character is a small letter (LOWER-CASE-P, which SBCL says only of a small
# letter that has a capital), else 0.
ASK = """
(let ((*print-gensym* nil) (*print-escape* t) (*print-readably* nil) (*print-case* :upcase)
      (*readtable* (copy-readtable nil)))
  (loop for code from #x%X to #x%X
        for c = (code-char code)
        when (char= (char (prin1-to-string (make-symbol (string c))) 0) #\\|)
          do (format t "~X ~D~%%" code (if (lower-case-p c) 1 0))))
""" % (LOWEST, HIGHEST)


def ranges(codes):
    """The codes as runs: a list of [first, last]."""
    runs = []
    for code in sorted(codes):
        if runs and runs[-1][1] == code - 1:
            runs[-1][1] = code
        else:
            runs.append([code, code])
    return runs


def main():
    with tempfile.TemporaryDirectory() as box:
        program = os.path.join(box, "bars.lisp")
        with open(program, "w", encoding="utf-8") as f:
            f.write(ASK)
        went = subprocess.run(["sbcl", "--script", program], stdout=subprocess.PIPE, check=True)
    version = subprocess.run(["sbcl", "--version"], stdout=subprocess.PIPE, text=True, check=True).stdout.strip()
    barred, small = set(), set()
    for line in went.stdout.decode("ascii").split("\n"):
        if line:
            code, lower = line.split()
            barred.add(int(code, 16))
            if lower == "1":
                small.add(int(code, 16))
    table = barred - small
    runs = ranges(table)
    changed = {c for c in range(LOWEST, HIGHEST + 1)
               if not 0xD800 <= c <= 0xDFFF and unicodedata.normalize("NFKC", chr(c)) != chr(c)}

    say = sys.stderr
    print(f"{version}: {len(barred)} names of one character get bars, {len(small)} of them small letters with a"
          f" capital (issue #205); the table has the other {len(table)}, in {len(runs)} ranges", file=say)
    print(f"Python's unicodedata (Unicode {unicodedata.unidata_version}) says that NFKC changes {len(changed)} of"
          f" the characters from U+{LOWEST:04X} to U+{HIGHEST:04X}", file=say)
    for what, codes in (("in the table, and NFKC does not change them by Python", table - changed),
                        ("changed by NFKC by Python, and SBCL writes no bars", changed - barred),
                        ("changed by NFKC by Python, small letters with a capital: not in the table",
                         changed & small)):
        if codes:
            print(f"  {len(codes)} {what}:", file=say)
            for first, last in ranges(codes):
                kind = unicodedata.category(chr(first))
                print(f"    U+{first:04X}" + (f" to U+{last:04X}" if last != first else "")
                      + f" ({kind} to Python)", file=say)

    cells = ["{ 0x%X, 0x%X }," % (first, last) for first, last in runs]
    print(f"/* {len(table)} characters in {len(runs)} ranges, by tools/nfkc.py and {version} */")
    print("static const uint32_t nfkc_changes[][2] = {")
    for i in range(0, len(cells), ACROSS):
        print("    " + " ".join(cells[i:i + ACROSS]))
    print("};")


if __name__ == "__main__":
    main()
