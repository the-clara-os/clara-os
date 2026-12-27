#!/usr/bin/env python3
"""The tables of NFKC that kernel/lisp/print.c has, from SBCL.

usage: python3 -I tools/nfkc.py > table.c

Asks SBCL (`sbcl` on the PATH) to print each name of one character from
U+0100 to U+2FFFF, and keeps the characters whose name it writes between
bars. SBCL's reader changes a name to the normal form NFKC, and its
printer writes bars around a name that NFKC would change. The small
letters that have a capital letter get bars in SBCL for another reason:
its reader would make capitals of them. Those are issue #205, and the
table leaves them out. That is the first table, `nfkc_changes`.

SBCL also writes bars around a name in which characters come together or
change places under NFKC, as an E and the mark U+0301 for its accent
(issues #700 and #720). The printer works that out as SBCL's
SB-UNICODE:NORMALIZED-P does, from three more tables that the script asks
SBCL for:

- `nfkc_classes`: the class of combining of each character that has one
  (SB-UNICODE:COMBINING-CLASS), in runs of one class.
- `nfkc_pairs`: each pair of characters that SBCL puts together into one
  (its PRIMARY-COMPOSITION), found by asking it of each character and each
  character that comes after another in a decomposition or has a class.
  Hangul is not in it: SBCL and the printer work Hangul out by its numbers.
- `nfkc_joins`: the characters of class 0 that can come together with the
  character before them: the second of a pair, the vowels and the last
  consonants of Hangul, and each character whose decomposition begins with
  such a character.

The script checks that the pairs, taken apart again and put in order by
their classes, give SBCL's decomposition (:NFD) of each character that a
pair makes. The four tables go to standard output, as kernel/lisp/print.c
has them: put them there in place of the old ones. Standard error says
how many characters, ranges and pairs there are, and where Python's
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

# The class of each character that has one (K), the decomposition of each
# character that has one of more than one character (D), and then each pair
# that SBCL puts together into one character (P: what it makes, the first
# and the second). The second of a pair is asked from each character that
# has a class or comes after the first character of a decomposition.
NORMAL = """
(let ((seconds (make-hash-table)))
  (loop for code from 0 to #x%X
        for c = (and (not (<= #xD800 code #xDFFF)) (code-char code))
        when c
          do (let ((class (sb-unicode:combining-class c))
                   (parts (sb-unicode:normalize-string (string c) :nfd)))
               (when (/= class 0)
                 (setf (gethash code seconds) t)
                 (format t "K ~X ~D~%%" code class))
               (when (> (length parts) 1)
                 (format t "D ~X~{ ~X~}~%%" code (map 'list #'char-code parts))
                 (loop for i from 1 below (length parts)
                       do (setf (gethash (char-code (char parts i)) seconds) t)))))
  (let ((seconds (sort (loop for code being the hash-keys of seconds collect code) #'<)))
    (loop for code from 0 to #x%X
          for c = (and (not (<= #xD800 code #xDFFF)) (code-char code))
          when c
            do (dolist (second seconds)
                 (let ((made (sb-unicode::primary-composition c (code-char second))))
                   (when made
                     (format t "P ~X ~X ~X~%%" (char-code made) code second)))))))
""" % (HIGHEST, HIGHEST)

HANGUL = (0xAC00, 0xD7A3)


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

    classes, parts, pairs = {}, {}, []
    for line in sbcl(NORMAL).decode("ascii").split("\n"):
        if not line:
            continue
        kind, *fields = line.split()
        if kind == "K":
            classes[int(fields[0], 16)] = int(fields[1])
        elif kind == "D":
            parts[int(fields[0], 16)] = [int(field, 16) for field in fields[1:]]
        else:
            pairs.append(tuple(int(field, 16) for field in fields))
    hangul = [pair for pair in pairs if HANGUL[0] <= pair[0] <= HANGUL[1]]
    pairs = sorted(pair for pair in pairs if not HANGUL[0] <= pair[0] <= HANGUL[1])
    made = {pair[0]: pair[1:] for pair in pairs}
    if len(made) != len(pairs):
        sys.exit("SBCL puts two pairs together into the same character")
    for whole, first, second in hangul:
        s = whole - HANGUL[0]
        if (first, second) not in ((0x1100 + s // 588, 0x1161 + s % 588 // 28), (whole - s % 28, 0x11A7 + s % 28)):
            sys.exit(f"SBCL puts U+{first:04X} and U+{second:04X} together into U+{whole:04X}, not as the numbers of Hangul do")

    def apart(code):
        """The characters of CODE, taken apart by the pairs and put in order by their classes, as the printer does."""
        if HANGUL[0] <= code <= HANGUL[1]:
            s = code - HANGUL[0]
            return [0x1100 + s // 588, 0x1161 + s % 588 // 28] + ([0x11A7 + s % 28] if s % 28 else [])
        if code not in made:
            return [code]
        out = []
        for part in apart(made[code][0]) + apart(made[code][1]):
            at = len(out)
            while classes.get(part, 0) and at > 0 and classes.get(out[at - 1], 0) > classes.get(part, 0):
                at -= 1
            out.insert(at, part)
        return out
    wrong = [code for code in made if apart(code) != parts.get(code)]
    if wrong:
        sys.exit(f"{len(wrong)} characters that a pair makes come apart otherwise than SBCL's decomposition, as U+{wrong[0]:04X}")

    joins = {second for whole, first, second in pairs if not classes.get(second)}
    joins |= set(range(0x1161, 0x1176)) | set(range(0x11A8, 0x11C3))
    while True:
        more = {code for code, those in parts.items()
                if not classes.get(code) and (classes.get(those[0]) or those[0] in joins)} - joins
        if not more:
            break
        joins |= more
    runs = []
    for code in sorted(classes):
        if runs and runs[-1][1] == code - 1 and runs[-1][2] == classes[code] and code - runs[-1][0] < 64:
            runs[-1][1] = code
        else:
            runs.append([code, code, classes[code]])
    print(f"{version}: {len(classes)} characters have a class of combining, in {len(runs)} runs; SBCL puts"
          f" {len(pairs)} pairs together, and Hangul by its numbers; {len(joins)} characters of class 0 can come"
          f" together with the one before them, in {len(ranges(joins))} ranges", file=say)

    print(table_text("nfkc_changes", table, version))
    print()
    cells = ["0x%08X," % (first << 14 | (last - first) << 8 | kind) for first, last, kind in runs]
    print(f"/* {len(classes)} characters in {len(runs)} runs, by tools/nfkc.py and {version} */")
    print("static const uint32_t nfkc_classes[] = {")
    for i in range(0, len(cells), 6):
        print("    " + " ".join(cells[i:i + 6]))
    print("};")
    print()
    cells = ["0x%016XULL," % (whole << 42 | first << 21 | second) for whole, first, second in pairs]
    print(f"/* {len(pairs)} pairs, by tools/nfkc.py and {version} */")
    print("static const uint64_t nfkc_pairs[] = {")
    for i in range(0, len(cells), 3):
        print("    " + " ".join(cells[i:i + 3]))
    print("};")
    print()
    print(table_text("nfkc_joins", joins, version))


if __name__ == "__main__":
    main()
