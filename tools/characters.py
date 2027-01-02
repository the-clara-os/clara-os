#!/usr/bin/env python3
"""The case, the letters and the digits of the characters beyond ASCII.

usage: tools/characters.py UnicodeData.txt > kernel/lisp/characters.h

It reads Unicode's UnicodeData.txt
(https://www.unicode.org/Public/17.0.0/ucd/UnicodeData.txt) and writes the
header kernel/lisp/characters.h, which kernel/lisp/builtin.c reads. The tree
keeps the header and no copy of UnicodeData.txt, as tools/emoji.py does for
the emoji. The header has four tables, all of the characters from U+0080 on,
because ASCII is handled in C by hand:

  lisp_upcase_runs / lisp_upcase_list    a small letter to its capital
  lisp_downcase_runs / lisp_downcase_list a capital to its small letter
  lisp_letter_ranges                     the letters (categories Lu Ll Lt Lm Lo)
  lisp_digit_blocks                      the decimal digits (category Nd)

A character has another case when its simple mapping goes there and back,
which is SBCL's rule for BOTH-CASE-P. So a character is a small letter when
its simple uppercase mapping exists and the uppercase's simple lowercase
mapping is the character again; and a capital the other way round. The few
titlecase characters (category Lt) round-trip through neither, so
CHAR-UPCASE and CHAR-DOWNCASE leave them as they are. A run says a first and
a last code and one distance, and the list holds a code and its distance for
each character that no run covers.

A decimal digit (category Nd) has a value from 0 to 9 in UnicodeData.txt, and
the ten of a script are ten codes in a row. A block says the code of the
zero, so the value of a code is the code less the zero's.
"""
import sys

ACROSS = 6
LETTER_CATEGORIES = {"Lu", "Ll", "Lt", "Lm", "Lo"}


def read_data(path):
    """Every assigned code with (category, upper, lower, decimal). A
    <..., First>/<..., Last> pair stands for each code between the two."""
    rows = {}
    pending = None
    with open(path, encoding="utf-8") as data:
        for line in data:
            field = line.rstrip("\n").split(";")
            code = int(field[0], 16)
            name, category = field[1], field[2]
            decimal = int(field[6]) if field[6] != "" and field[2] == "Nd" else None
            upper = int(field[12], 16) if field[12] else None
            lower = int(field[13], 16) if field[13] else None
            if name.endswith(", First>"):
                pending = (code, category)
                continue
            if name.endswith(", Last>") and pending:
                first, cat = pending
                for c in range(first, code + 1):
                    rows[c] = (cat, None, None, None)
                pending = None
                continue
            rows[code] = (category, upper, lower, decimal)
    return rows


def case_pairs(rows):
    """(small, its capital) and (capital, its small letter), each that
    round-trips, for the codes from U+0080 on."""
    up, down = [], []
    for code, (category, upper, lower, decimal) in rows.items():
        if code < 0x80:
            continue
        if upper is not None and upper != code and code in rows and rows[upper][2] == code:
            up.append((code, upper))
        if lower is not None and lower != code and code in rows and rows[lower][1] == code:
            down.append((code, lower))
    return sorted(up), sorted(down)


def runs_and_list(pairs):
    """Runs of codes in a row that share one distance, and a list of the
    distance of every other code."""
    runs, rest = [], []
    for code, target in pairs:
        delta = target - code
        if runs and runs[-1][1] == code - 1 and runs[-1][2] == delta:
            runs[-1][1] = code
        else:
            runs.append([code, code, delta])
    keep = []
    for run in runs:
        if run[1] > run[0]:
            keep.append(run)
        else:
            rest.append((run[0], run[2]))
    return keep, rest


def letter_ranges(rows):
    """Runs of codes from U+0080 on that are letters."""
    codes = sorted(c for c, (cat, *_) in rows.items() if c >= 0x80 and cat in LETTER_CATEGORIES)
    runs = []
    for code in codes:
        if runs and runs[-1][1] == code - 1:
            runs[-1][1] = code
        else:
            runs.append([code, code])
    return runs


def digit_blocks(rows):
    """The code of the zero of every ten decimal digits from U+0080 on."""
    zeros = set()
    for code, (cat, upper, lower, decimal) in rows.items():
        if code >= 0x80 and decimal is not None:
            zeros.add(code - decimal)
    return sorted(zeros)


def emit_runs(name, runs):
    print(f"static const struct lisp_case_run {name}[] = {{")
    for i in range(0, len(runs), ACROSS):
        row = "".join(f" {{0x{a:X},0x{b:X},{d}}}," for a, b, d in runs[i:i + ACROSS])
        print("   " + row)
    print("};")


def emit_list(name, rest):
    print(f"static const struct lisp_case_one {name}[] = {{")
    for i in range(0, len(rest), ACROSS):
        row = "".join(f" {{0x{a:X},{d}}}," for a, d in rest[i:i + ACROSS])
        print("   " + row)
    print("};")


def emit_ranges(name, ranges):
    print(f"static const struct lisp_code_range {name}[] = {{")
    for i in range(0, len(ranges), ACROSS):
        row = "".join(f" {{0x{a:X},0x{b:X}}}," for a, b in ranges[i:i + ACROSS])
        print("   " + row)
    print("};")


def emit_blocks(name, blocks):
    print(f"static const uint32_t {name}[] = {{")
    for i in range(0, len(blocks), ACROSS):
        row = "".join(f" 0x{a:X}," for a in blocks[i:i + ACROSS])
        print("   " + row)
    print("};")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    rows = read_data(sys.argv[1])
    up, down = case_pairs(rows)
    up_runs, up_rest = runs_and_list(up)
    down_runs, down_rest = runs_and_list(down)
    letters = letter_ranges(rows)
    blocks = digit_blocks(rows)

    print("/* The case, the letters and the digits of the characters beyond ASCII.")
    print(" * tools/characters.py writes this from UnicodeData.txt. Do not edit it by hand.")
    print(" * A run is a first code, a last code and the distance to the other case. The")
    print(" * list holds a code and its distance for each that no run covers. A range is a")
    print(" * first and a last code that are letters. A block is the code of a zero digit. */")
    print("struct lisp_case_run { uint32_t start, end; int32_t delta; };")
    print("struct lisp_case_one { uint32_t code; int32_t delta; };")
    print("struct lisp_code_range { uint32_t start, end; };")
    print()
    emit_runs("lisp_upcase_runs", up_runs)
    emit_list("lisp_upcase_list", up_rest)
    print()
    emit_runs("lisp_downcase_runs", down_runs)
    emit_list("lisp_downcase_list", down_rest)
    print()
    emit_ranges("lisp_letter_ranges", letters)
    print()
    emit_blocks("lisp_digit_blocks", blocks)
    print()
    print(f"#define LISP_UPCASE_RUNS {len(up_runs)}")
    print(f"#define LISP_UPCASE_LIST {len(up_rest)}")
    print(f"#define LISP_DOWNCASE_RUNS {len(down_runs)}")
    print(f"#define LISP_DOWNCASE_LIST {len(down_rest)}")
    print(f"#define LISP_LETTER_RANGES {len(letters)}")
    print(f"#define LISP_DIGIT_BLOCKS {len(blocks)}")


if __name__ == "__main__":
    main()
