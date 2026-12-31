#!/usr/bin/env python3
"""The characters that are emoji or silent, as lisp/draw.lisp has them.

usage: tools/emoji.py emoji-data.txt
       tools/emoji.py --text emoji-data.txt
       tools/emoji.py --silent DerivedCoreProperties.txt

The first form reads Unicode's emoji-data.txt
(https://www.unicode.org/Public/17.0.0/ucd/emoji/emoji-data.txt) and prints
the table *EMOJI* of lisp/draw.lisp: the first and the last code of every run
of characters that have the property Emoji, from U+2000 on. The ones below
that are the digits, # and *, which are emoji only as the first of a
sequence, and the signs for a copyright and a registered mark, which every
font of letters has.

The second form reads the same file and prints the table *TEXT-DEFAULT* of
lisp/draw.lisp: every run of characters that have the property Emoji but not
the property Emoji_Presentation, from U+2000 on. These are the emoji that a
font of letters draws as a letter, one cell, until U+FE0F tells them to be
the picture (issues #254 and #257). It is a part of the Emoji set.

The third form reads Unicode's DerivedCoreProperties.txt and prints the
table *SILENT*: every run of characters that have the property
Default_Ignorable_Code_Point, the characters that a system passes over
(issue #258). U+20E3, the frame of a key, shows nothing by itself too but is
no such character, so lisp/draw.lisp adds it by hand in SILENT-P.
"""
import sys

ACROSS = 8


def runs_of(codes):
    runs = []
    for code in sorted(codes):
        if runs and runs[-1][1] == code - 1:
            runs[-1][1] = code
        else:
            runs.append([code, code])
    return runs


def property_codes(path, wanted, lowest=0):
    version = None
    codes = set()
    with open(path, encoding="utf-8") as data:
        for line in data:
            if line.startswith("# Version:"):
                version = line.split(":")[1].strip()
            line = line.split("#")[0].strip()
            if not line:
                continue
            fields, name = [part.strip() for part in line.split(";")[:2]]
            if name != wanted:
                continue
            first, _, last = fields.partition("..")
            codes.update(c for c in range(int(first, 16), int(last or first, 16) + 1) if c >= lowest)
    return version, codes


def emit(name, version, runs):
    count = sum(last - first + 1 for first, last in runs)
    print(f";; Unicode {version}: {count} characters in {len(runs)} runs. Made by tools/emoji.py, and not by hand.")
    print(f"(defvar {name}")
    print("  #(", end="")
    for i, (first, last) in enumerate(runs):
        if i and i % ACROSS == 0:
            print("\n    ", end="")
        elif i:
            print(" ", end="")
        print(f"#x{first:X} #x{last:X}", end="")
    print("))")


def main(args):
    if len(args) == 2 and args[0] == "--silent":
        version, codes = property_codes(args[1], "Default_Ignorable_Code_Point")
        emit("*silent*", version, runs_of(codes))
    elif len(args) == 2 and args[0] == "--text":
        version, emoji = property_codes(args[1], "Emoji", lowest=0x2000)
        _, presentation = property_codes(args[1], "Emoji_Presentation", lowest=0x2000)
        emit("*text-default*", version, runs_of(emoji - presentation))
    elif len(args) == 1:
        version, codes = property_codes(args[0], "Emoji", lowest=0x2000)
        emit("*emoji*", version, runs_of(codes))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
