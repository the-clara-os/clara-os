# Rules: Drawing and fonts

This part of ClaraOS has surfaces and drawing, bitmap and outline fonts, and emoji.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Drawing and fonts" of `DESIGN.md` has the decisions.

## The bitmap font and the console

- **kernel/font.c is generated.** Change tools/bdf2c.py or the font, then run `make font`. Never edit
  kernel/font.c by hand.
- **The two consoles share one grid.** The Lisp console (lisp/console.lisp) and the substrate console
  (fbcon.c) draw the same cells with the same glyphs. The glyphs are kernel/font.c and lisp/font.lisp, both
  from `make font`. A change to one grid or one colour is a change to both.
- **The screen changes hands by `clara.unsafe:take-screen` and `give-screen`.** A
  fault report takes the screen back and clears it. You can see this with `SESSION=` and a form that writes
  into the code of the kernel.

## Drawing (lisp/draw.lisp, CLARA.DRAW)

- **A surface is a place of pixels and their layout.** The pixels are page frames or the
  framebuffer.
- **Each drawing operation starts with `inside` and ends with `drawn`.** `inside` cuts a rectangle to the
  area that you can draw on. It refuses a surface that was freed or that is of another boot (`*machine*`,
  which START makes anew). Give the substrate only a rectangle that is fully inside the surface. `drawn`
  keeps the damage and is the T that the operation returns.
- **The pixel loops in C do not check bounds for you.** FILL-RECTANGLE-32, COPY-RECTANGLE-32 and
  EXPAND-BITS-32 are in unsafe.c. They check only that each pixel they touch is mapped. A wrong rectangle
  from Lisp writes into the memory of something else.
- **Each operation has a host test with a sweep.** The host tests hold each operation against a rule that
  they write out (`expected`), at each place on a surface and around it (`sweep`). A failure names the
  operation. Give a new operation a sweep. For a new way to join damage, look at the test that draws at
  random and wants each changed pixel inside the damage.
- **A picture of a surface in the tests is its rows as strings.** Each has one character for each pixel.
- **The front page shows the end of tools/resumed.txt.** tools/session.txt defines `picture`, and
  tools/resumed.txt ends when it draws it in a window. That screen is the picture on the website. Thus the
  last forms of that session, and what it types into the REPL window, are what the front page shows.
- **The console does not use draw.lisp.** It writes over what the screen shows.

## Outline fonts (lisp/type.lisp, CLARA.TYPE)

`DESIGN.md` has the decisions. A font is a TrueType file at a size.

- **Read each byte of a font file through `u8` and `u16`.** They hold the place against the length of the
  file. Nothing in type.lisp reads memory at an address of its own. The reason: a font file comes from
  somebody else.
- **A bad file fails once, a bad glyph shows nothing.** `read-tables` holds each table against the file, so
  a file that is not a font is refused when you first make a font of it. A glyph that you cannot read shows
  nothing and is not an error (`shape`). Thus a window keeps its other letters.
- **Places are whole numbers of 256ths of a pixel.** `nearest` rounds a half up, and the tests round the
  same way (`nearest-of`).
- **Compute each crossing from the two ends of the piece.** `cover` and `across` find where a piece of an
  outline leaves a row or a pixel. Compute this from the two ends of the piece each time, never from the
  cut before it. Then the parts add up to the whole. A sum that is off by one is a streak across the row.
- **Rounding and curve cuts change the tests in the same commit.** This holds for how a place is rounded
  and for how fine a curve is cut (the 16 in `bend`). Change `at-size` and `pieces-of` of the tests.
- **The loops call only the twenty functions with their own instruction.** These are `+`, `-`, `*`, the
  comparisons and `svref`. `abs`, `min`, `max` and `zerop` are calls, so write them out.
- **START forgets the files at each boot.** `lisp_main` calls START at each boot, before the RESUME of the
  window manager, which writes its letters in a font. A font that came back with a saved world finds its
  file again at its next use (`live`), and makes its glyphs again.
- **Keep the made data beside the font, not in it.** It is in `*made*`, a `kept` for each font that was
  used. The reason: a structure prints with all that it holds. A font that held the pictures of its glyphs
  filled the REPL window when it was the value of a form.
- **The system fonts are `fonts/*.ttf`.** The Makefile puts them into the system directory (`FONTS`, and
  so into `SYSTEM_SRCS`). The handoff reads them into memory with the Lisp files of the system.
  `clara.unsafe:system-file` gives the place of one.
- **A new font needs three things.** Put its license beside it, its family in `clara.type::*families*`, and
  its row in `*font-facts*` of lisp/host/tests.lisp. The tests fail when a file of fonts/ has no row.
- **The host-test cell helpers assume each cell shows only its own glyph, clipped (issue #178, open).**
  `cell-pixel`, `cells-wrong`, `cell-shows-p`, `wrong-cells` and `editor-wrong` hold this. A letter that
  leans into the cell beside it (issue #178) needs the host-test helpers rewritten to compose a
  neighbour's lean. It also needs the six cell-windows, terminal, Emma, Jaid, Parker, Settings and Sara,
  to draw a row the same way.
- **`one-width-p` tells whether a font fits a grid of cells.** It asks whether every printable glyph (space
  to tilde) moves on by the width of a cell, cached per font in `kept-even`. Mono and the console's letters
  (NIL) are of one width. Sans and Serif are not. Jaid, Parker and Settings ask it. When it says no, they
  write a row as a line of text instead, with `clara.draw:draw-text` and `from-cells`. So the words are not
  spaced (issue #179).
- **A letter that leans out of its cell is still cut at the edge (#178, open).** `draw-cells` clips every
  glyph to its own cell, so a leaning letter loses its tip. A second try clips a whole row at once and lets
  the lean through. It fails `make host-test`: 23 of the existing cell checks, because the host cell model
  reads each cell alone and does not compose a neighbour's lean. The try is reverted. The fix needs one way
  for all six cell-windows to draw a row: the terminal, Emma, Jaid, Parker, Settings and Sara. It also needs
  the host model rewritten to compose a neighbour, in one session that owns all six windows.

## The font tests (lisp/host/tests.lisp, "Fonts of outlines")

- **`covered-of` and `shade-of` compute with fractions what a shape covers of a pixel.** `furthest` says by how many shades a picture is off. It is 0 for straight edges on whole pixels,
  and 1 at most for all else.
- **`font-file` builds a test font.** Use `plain-glyph` and `joined-glyph` for its glyphs, and its options
  for what is wrong with the file. `*made-outlines*` says what each glyph of the test font is. When you add
  a glyph there, add it to both lists.
- **`put-watched` catches a read past the end.** It puts a file among the system files, with a device after
  its last byte that fails the run when something reads it. Use it in a test of a file that is cut short.
- **`*font-facts*` is what FreeType says.** For each file of fonts/ it has the units, the lines, and three
  sums over all characters: advance and point.
- **Other helpers.** `label-rule` is what a string of the window manager shows, in each kind of letters.
  `new-desk :letters t` makes a desk whose letters are outlines.

## tools/fontcheck.c (FreeType)

- **fontcheck is the one piece of the tests that we did not write.** It gives the word of FreeType on a font
  file. Build it by hand on a computer with FreeType. It is not part of `make test`:
  `cc -o build/fontcheck tools/fontcheck.c -I/opt/homebrew/opt/freetype/include/freetype2 -L/opt/homebrew/opt/freetype/lib -lfreetype`.
- **`build/fontcheck facts fonts/*.ttf` prints the rows of `*font-facts*`.**
- **After a change to the reader, compare with FreeType on other fonts.** Use fonts that have what the Go
  fonts do not have, above all glyphs of parts. `fontcheck
  points <file>` prints a sum for each glyph. The same sums are a dozen lines of Lisp over
  `clara.type::outline`. macOS has such fonts in /System/Library/Fonts/Supplemental (Arial, Times New Roman).
  This found two rules that no test of ours asked for. One is the place of the left edge of a glyph. The
  other is the part from which a glyph of parts takes its place.
- **After a change to the pictures, compare pixel by pixel.** `fontcheck shades` prints the pictures of
  FreeType. ROADMAP.md has the figures to expect. Finer pieces of a curve make the difference from FreeType
  larger, not smaller, because the pieces of FreeType are the coarser ones.

## Blending (`clara.unsafe:blend-shades-32`)

- **The function lays a colour over pixels by their shades.** It is in unsafe.c. A script computed
  the numbers in its self-test texts, and in the host test that draws on a screen of five, six and five
  bits. It took each part to the nearest from the rule. The numbers are the same in both places. Thus the C
  function and its stand-in in lisp/host/clara.lisp have one answer.
- **tools/session.txt counts the pixels of two letters, `(130 156)`.** A change to the pictures that you
  intend changes that line on all three machines. The same form under SBCL must give the same result.

## Emoji (lisp/draw.lisp, lisp/type.lisp, lisp/terminal.lisp, issue #62)

Issue #62 is Julio's. `DESIGN.md` has the decisions.

- **The emoji table is `clara.draw::*emoji*`. Paste it, never type it.** `python3 -I tools/emoji.py
  emoji-data.txt` prints it from the Unicode file
  (https://www.unicode.org/Public/17.0.0/ucd/emoji/emoji-data.txt). A table of another Unicode changes the
  count in the host tests and the manual, 1,424. The table says how many cells a character takes, so it
  does not follow the font.
- **The pictures are the family Emoji, fonts/Twemoji.Mozilla.ttf.**
- **One rule picks the font of a character, written two times.** `next-glyph` is for a text in a font, and
  `next-letter` for a text in the console letters (lisp/type.lisp). A change to one is a change to the
  other. It is also a change to the rules that the tests hold each pixel against (`row-pixel`,
  `cells-pixel`, `glyph-over`).
- **Plain strings take the old path.** A string with no character from the code 8192 up never comes there
  (`clara.draw::plain-p`). It is drawn the old way. Thus try a change to that way with both kinds of string.
- **Default_Ignorable is the silent set.** `silent-p` is Unicode's Default_Ignorable_Code_Point set
  (`*silent*`, 4,174 codes in 17 runs) plus U+20E3. `plain-p` keeps a string with U+00AD or another
  sub-U+2000 silent character off the fast path, so it shows nothing inside a line too. ASCII never calls
  `silent-p` from `plain-p` (the gate is `(>= code #x00AD)`), so the GC stress boot is unchanged.
- **A new or other picture font needs its facts and a HarfBuzz check.** Give it rows in `*font-facts*` and
  `*font-colours*` (`build/fontcheck facts` and `colours`). Hold its sequences against HarfBuzz in two ways.
  First, the sample in the host tests: each line comes from `hb-shape --no-glyph-names --no-positions --no-clusters
  --preserve-default-ignorables -u 1F1FA,1F1F8 <file>`. Second, by hand, each sequence of the Unicode
  emoji-test.txt with `--text-file`. Use a cut copy of the host tests that writes the values of
  `clara.type::joined` and `index` for the same lines. ROADMAP.md, "Emoji", has the results.
- **A row that joins nothing is tried once more with U+FE0F.** `joined` falls back to `joined-told` when a
  row joins nothing. `joined-told` spells the row again with a U+FE0F after each text-default emoji, up to
  `+joined+` (16) characters. It runs the ligature lookup, and maps the count back by leaving out the
  inserted selectors. Of Unicode 17's 5,225 sequences, 1,272 are such short spellings. HarfBuzz leaves them
  separate. ClaraOS joins them (#257).
- **A text-default emoji takes one cell in cells.** In `in-cells`, an emoji that is Emoji and not
  Emoji_Presentation takes one cell. It takes two only when U+FE0F follows it, or a `+taken+` already
  does, for idempotence. `clara.draw::*text-default*` holds those runs, made by `tools/emoji.py --text
  emoji-data.txt`: 205 codes, 114 runs, from U+2000 on. Reason: Mono has letters for them (#254).
- **Cells: `clara.draw:+taken+` follows each emoji.** `clara.draw:draw-cells` draws a picture only for an
  emoji that has one. A window of cells takes part when it makes its rows with `clara.draw:in-cells` and
  gives text back through `from-cells`. A window that does neither shows a box, as before.
- **Emma counts an emoji as two cells too, through `clara.draw:in-cells`.** A place in Emma's line and the
  cell it stands in are joined by the width of the characters before the place: one cell for most, two for
  an emoji, none for a character that shows nothing. So the cursor counts an emoji as two cells. A click
  lands on the character a pixel is on. A highlight holds the two cells of an emoji together (issue #249).
- **`in-cells` is the identity on a plain string, and idempotent on a cell string.** An application can
  route its rows through `in-cells` with no change to a plain name, and Settings can run `fit` on a row
  already built of `fit` segments. A cut to a width in cells must not split an emoji: cut where the next
  cell is not `+taken+`.
- **The terminal: `put`, `make-room` and `whole`.** Each write of a row goes through `put`, which blanks the
  half of an emoji that is left when you write over the other half. Code that can reach the last cell of a
  row with an emoji asks `make-room` first. Code that takes cells for text asks `whole`, so that you never
  highlight or copy half an emoji.
- **Emoji test helpers.** `cells-show-p` and `pair-shows-p` check a row with emoji. The first takes SHORT
  for a row with the cursor in it. `new-pictures` is a machine with a made-up picture font under the file
  name of the family. `picture-font` is that file, right or wrong in the ways its options say.
- **Do not make pictures you do not look at in the host tests.** A picture takes milliseconds under SBCL,
  and the seconds of the host tests count (issue #122). A test that asks whether the font has a picture asks
  `clara.type::layers-of`, and makes only the few that it looks at.
- **tools/resumed.txt counts the pixels of a face, `(856 492)`.** The host tests ask the same form. A change
  to the pictures that you intend changes that line on all three machines.
- **The last form of tools/resumed.txt opens the emoji window of the website picture.** Thus what it writes
  there is in the `alt` of site/index.html.
- **Two names you cannot use.** A function there cannot be called ROOM, which is a Common Lisp name. A
  session cannot call MAP, which the Lisp of the kernel does not have.
- **A terminal keeps the characters that join a cell, so a copy gives the text as it was written.** A
  row is a string with one character for each cell. A cell also notes the characters that show nothing of
  their own and join it: the joiner `U+200D` and the "as a picture" `U+FE0F`. It keeps them in
  `notes`/`noted` beside the colour. The display is unchanged: a flag is still two letters. A copy gives
  back the flag's two letters and a heart's `U+FE0F`.
