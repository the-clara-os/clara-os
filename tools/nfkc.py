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

SBCL also writes bars around a name in which two characters come
together under NFKC, as an E and the mark U+0301 for its accent (issue
#700). The script asks SBCL for each character that is the second, third
or later part of a character that NFKC composes, and asks it to print each
such character after the first part of that composed character. Those
characters are the second table, `nfkc_joins`: the printer writes bars
around a name that has one of them after its first character.

The two tables go to standard output, as the ranges of `nfkc_changes` and
`nfkc_joins` in kernel/lisp/print.c: put them there in place of the old
ones. Standard error says how many characters and ranges there are, and
where Python's unicodedata says something else of NFKC than SBCL does.
SBCL is the one that the printer follows.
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

# For each character that NFKC composes from parts, from U+0000 to the
# highest: the code of each part after the first, and 1 when SBCL writes
# between bars the name of that part after what the parts before it
# compose to, else 0.
JOINS = """
(let ((*print-gensym* nil) (*print-escape* t) (*print-readably* nil) (*print-case* :upcase)
      (*readtable* (copy-readtable nil)))
  (loop for code from 0 to #x%X
        for c = (code-char code)
        for parts = (and (not (<= #xD800 code #xDFFF)) (sb-unicode:normalize-string (string c) :nfd))
        when (and parts (> (length parts) 1) (string= (sb-unicode:normalize-string parts :nfc) (string c)))
          do (loop for i from 1 below (length parts)
                   for two = (concatenate 'string (sb-unicode:normalize-string (subseq parts 0 i) :nfc)
                                          (string (char parts i)))
                   do (format t "~X ~D~%%" (char-code (char parts i))
                              (if (char= (char (prin1-to-string (make-symbol two)) 0) #\\|) 1 0)))))
""" % HIGHEST


def ranges(codes):
    """The codes as runs: a list of [first, last]."""
    runs = []
    for code in sorted(codes):
        if runs and runs[-1][1] == code - 1:
            runs[-1][1] = code
        else:
            runs.append([code, code])
    return runs


def sbcl(program_text):
    """What SBCL writes when it runs the text as a script."""
    with tempfile.TemporaryDirectory() as box:
        program = os.path.join(box, "ask.lisp")
        with open(program, "w", encoding="utf-8") as f:
            f.write(program_text)
        return subprocess.run(["sbcl", "--script", program], stdout=subprocess.PIPE, check=True).stdout


def table_text(name, codes, version):
    """The C of one table of ranges."""
    runs = ranges(codes)
    cells = ["{ 0x%X, 0x%X }," % (first, last) for first, last in runs]
    lines = [f"/* {len(codes)} characters in {len(runs)} ranges, by tools/nfkc.py and {version} */",
             f"static const uint32_t {name}[][2] = {{"]
    for i in range(0, len(cells), ACROSS):
        lines.append("    " + " ".join(cells[i:i + ACROSS]))
    lines.append("};")
    return "\n".join(lines)


def main():
    went = sbcl(ASK)
    version = subprocess.run(["sbcl", "--version"], stdout=subprocess.PIPE, text=True, check=True).stdout.strip()
    barred, small = set(), set()
    for line in went.decode("ascii").split("\n"):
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

    joins, plain = set(), set()
    for line in sbcl(JOINS).decode("ascii").split("\n"):
        if line:
            code, bars = line.split()
            (joins if bars == "1" else plain).add(int(code, 16))
    print(f"{version}: {len(joins)} characters come together under NFKC with the character before them;"
          f" the second table has them, in {len(ranges(joins))} ranges", file=say)
    if plain - joins:
        print(f"  {len(plain - joins)} characters are parts of a composed character, and SBCL writes no bars"
              " around them after the parts before them: not in the table", file=say)
        for first, last in ranges(plain - joins):
            print(f"    U+{first:04X}" + (f" to U+{last:04X}" if last != first else ""), file=say)

    print(table_text("nfkc_changes", table, version))
    print()
    print(table_text("nfkc_joins", joins, version))


if __name__ == "__main__":
    main()
