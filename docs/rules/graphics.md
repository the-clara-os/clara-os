# Rules: Drawing and fonts

This file has the rules for work on this part of ClaraOS: surfaces and drawing, bitmap and outline fonts, emoji.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Drawing and fonts" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- kernel/font.c is generated. Change tools/bdf2c.py or the font and run
  `make font`; never edit it by hand.
- The console in Lisp (lisp/console.lisp) and the substrate's (fbcon.c)
  draw the same cells with the same glyphs, kernel/font.c and
  lisp/font.lisp, both from `make font`. A change to one grid or one
  colour is a change to both. The screen changes hands by
  `clara.unsafe:take-screen` and `give-screen`; a fault report takes it
  back and clears it, which `SESSION=` with a form that writes into the
  kernel's code shows.
- Drawing (lisp/draw.lisp, the package CLARA.DRAW). A surface is where
  some pixels are and how they are laid out; the pixels are page frames,
  or the framebuffer. Whatever draws asks `inside` first, which cuts a
  rectangle to what can be drawn on and refuses a surface that was freed
  or that is of another boot (`*machine*`, made anew by START); hands the
  substrate a rectangle that lies wholly within the surface; and ends with
  `drawn`, which keeps the damage and is the T that it gives back. The
  loops over pixels are in C (unsafe.c: FILL-RECTANGLE-32,
  COPY-RECTANGLE-32, EXPAND-BITS-32), which looks whether every pixel it
  is to touch is mapped and no further: a wrong rectangle from Lisp lands
  in somebody's memory. The host tests hold each operation against a rule
  that is written out there (`expected`), at every place on a surface and
  around it (`sweep`), and say which one failed by its name: a new
  operation gets a sweep, and a new way of joining damage a look at the
  test that draws at random and wants every pixel that changed inside the
  damage. A picture of a surface there is its rows as strings, a character
  to the pixel. tools/session.txt defines `picture`, and tools/resumed.txt
  ends by drawing it in a window: that screen is the picture on the
  website, so the last forms of that session, and what it types into the
  REPL's window, are what the front page shows. The console does not draw with this file, and writes over what is
  shown.
- Fonts of outlines (lisp/type.lisp, the package CLARA.TYPE; DESIGN.md has
  what was decided). A font is a TrueType file at a size. Every byte of a
  file is asked for by its place, through `u8` and `u16`, which hold the
  place against the file's length: nothing there reads memory by an
  address of its own making, since a file is somebody else's. A file that
  is no font is refused when a font is first made of it (`read-tables`
  holds every table against the file), and a glyph that cannot be read
  shows nothing and is no error (`shape`), so that a window keeps its
  other letters. Places are whole numbers of 256ths of a pixel; `nearest`
  rounds a half upwards, and the tests round the same way (`nearest-of`).
  Where a piece of an outline leaves a row or a pixel (`cover`, `across`)
  is worked out from the piece's two ends each time and never from the
  cut before it: that is what makes the parts add up to the whole, and a
  sum that is off by one is a streak across the row. A change to how a
  place is rounded, or to how fine a curve is cut (the 16 in `bend`), is
  a change to `at-size` and `pieces-of` of the tests in the same commit.
  The loops there call nothing but the twenty functions that have an
  instruction of their own (`+`, `-`, `*`, the comparisons, `svref`):
  `abs`, `min`, `max` and `zerop` are calls, and are written out.
- START is called at every boot, by `lisp_main`, before the window
  manager's RESUME, which writes its letters in a font: it forgets where
  the files were. A font that came back with a world that was saved finds
  its file again when it is next used (`live`), and makes its glyphs
  again. What is read and made for a font is kept beside it and not in it
  (`*made*`, a `kept` for each font that was used): a structure prints
  with all that it holds, and a font that held the pictures of its glyphs
  filled the REPL's window when it was the value of a form. The
  fonts that come with the system are `fonts/*.ttf`, which the
  Makefile puts into the system's directory (`FONTS`, and so into
  `SYSTEM_SRCS`) and the handoff reads into memory with the system's Lisp
  files; `clara.unsafe:system-file` gives the place of one. A font that
  is added gets its license beside it, its family in
  `clara.type::*families*`, and its row in `*font-facts*` of
  lisp/host/tests.lisp, which fail when a file of fonts/ has none.
- The tests of the fonts (lisp/host/tests.lisp, "Fonts of outlines").
  What a shape covers of a pixel is worked out there with fractions
  (`covered-of`, `shade-of`), and `furthest` says by how many shades a
  picture is off: 0 for straight edges on whole pixels, 1 at the most
  otherwise. `font-file` puts a font file together, with `plain-glyph`
  and `joined-glyph` for its glyphs, and with options for what is wrong
  with it; `*made-outlines*` says what each glyph of the tests' own font
  is, and a glyph that is added there is added to both lists.
  `put-watched` puts a file among the system's with a device behind its
  last byte that fails the run when it is read: a test of a file that is
  cut short uses it. `*font-facts*` is what FreeType says of each file of
  fonts/, units, lines and three sums over every character, advance and
  point; `label-rule` is what a string of the window manager's shows, in
  either kind of letters, and `new-desk :letters t` a desk whose letters
  are outlines.
- tools/fontcheck.c is FreeType's word on a font file, the one piece of
  those tests that nobody here wrote. It is built by hand, on a computer
  that has FreeType, and is no part of `make test`:
  `cc -o build/fontcheck tools/fontcheck.c -I/opt/homebrew/opt/freetype/include/freetype2 -L/opt/homebrew/opt/freetype/lib -lfreetype`.
  `build/fontcheck facts fonts/*.ttf` prints the rows of `*font-facts*`.
  After a change to the reader, hold it against FreeType on fonts that
  have what the Go fonts lack, glyphs of parts above all: `fontcheck
  points <file>` prints a sum for each glyph, the same sums are a dozen
  lines of Lisp over `clara.type::outline`, and macOS has such fonts in
  /System/Library/Fonts/Supplemental (Arial, Times New Roman). That is how
  two rules were found that no test of ours had asked for: where a
  glyph's left edge lies, and which part a glyph of parts takes its place
  from. After a change to the pictures, `fontcheck shades` prints
  FreeType's, to hold these against pixel by pixel; ROADMAP.md has the
  figures to expect. Finer pieces of a curve make the difference from
  FreeType larger, not smaller: FreeType's are the coarser.
- `clara.unsafe:blend-shades-32` (unsafe.c) lays a colour over pixels by
  their shades. The numbers in its texts of the self-test, and in the host
  test that draws on a screen of five, six and five bits, were worked out
  by a script from the rule, each part to the nearest: they are the same
  numbers in both places, so the function in C and its stand-in in
  lisp/host/clara.lisp are held to one answer. tools/session.txt counts
  the pixels of two letters, `(130 156)`: a change to the pictures that
  is meant changes that line on all three machines, and the same form
  under SBCL has to give the same.
- Emoji (lisp/draw.lisp, lisp/type.lisp, lisp/terminal.lisp, Julio's issue
  #62; DESIGN.md has what was decided). Which characters are emoji is the
  table `clara.draw::*emoji*`, which `python3 -I tools/emoji.py
  emoji-data.txt` prints from Unicode's file
  (https://www.unicode.org/Public/17.0.0/ucd/emoji/emoji-data.txt): it is
  pasted and never typed, and a table of another Unicode changes the
  count that the host tests and the manual say, 1,424. It says how many
  cells a character takes, so it does not follow the font. The pictures
  are the family Emoji, fonts/Twemoji.Mozilla.ttf, and one rule says
  which font a character of a text is drawn in, written twice:
  `next-glyph` for a text in a font and `next-letter` for one in the
  console's letters (lisp/type.lisp). A change to one is a change to the
  other, and to the rules that the tests hold every pixel against
  (`row-pixel`, `cells-pixel`, `glyph-over`). A string with no character
  from the code 8192 on never comes there (`clara.draw::plain-p`): it is
  drawn the way it always was, so what is changed of that way is tried
  with both kinds of string. A font file of pictures that is added, or
  put in the place of this one, gets its rows in `*font-facts*` and
  `*font-colours*` (`build/fontcheck facts` and `colours`), and its
  sequences are held against HarfBuzz: the sample in the host tests, each
  line of it from `hb-shape --no-glyph-names --no-positions --no-clusters
  --preserve-default-ignorables -u 1F1FA,1F1F8 <file>`, and by hand every
  sequence of Unicode's emoji-test.txt, with `--text-file` and a cut copy
  of the host tests that writes what `clara.type::joined` and `index`
  come to for the same lines (ROADMAP.md, "Emoji", has what came of it).
  A string that stands in cells has `clara.draw:+taken+` after each
  emoji, and `clara.draw:draw-cells` draws a picture only for an emoji
  that has it: a window of cells takes part by making its rows with
  `clara.draw:in-cells` and by giving text back through `from-cells`,
  and one that does neither shows a box, as it did. In the terminal,
  whatever writes a row goes through `put`, which blanks the half of an
  emoji that is left when the other is written over; whatever may come
  to the last cell of a row with an emoji asks `make-room` first; and
  whatever takes cells for text asks `whole`, so that half an emoji is
  never highlighted or copied. In the tests `cells-show-p` and
  `pair-shows-p` are what a row with emoji is held against, the first
  with SHORT for a row that has the cursor in it; `new-pictures` is a
  machine with a made-up font of pictures under the family's file name,
  and `picture-font` that file, right or wrong in the ways its options
  say. Making a picture under SBCL takes milliseconds, and the host
  tests' seconds are counted (issue #122): a test that wants to know
  whether the font has a picture asks `clara.type::layers-of`, and makes
  the few that it looks at. tools/resumed.txt counts the pixels of a
  face, `(856 492)`, and the host tests ask the same form: a change to
  the pictures that is meant changes that line on all three machines.
  Its last form opens the window of emoji that the picture on the
  website shows, so what it writes there is in the `alt` of
  site/index.html. A function there cannot be called ROOM, which is
  Common Lisp's, and a session cannot call MAP, which the kernel's Lisp
  has not.
