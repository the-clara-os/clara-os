# Rules: The reader and the printer

This file has the rules for work on this part of ClaraOS: the reader, readtables, macro characters, the printer and its variables, the pretty printer, FORMAT.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The reader and the printer" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- The pretty printer (lisp/pprint.lisp, the package CLARA.PPRINT, issue
  #201; DESIGN.md has what was decided). It is SBCL's
  src/code/pprint.lisp in this Lisp, function for function: change a
  function there only with SBCL's beside it.
  - SBCL cannot load the file, since every name that it exports is
    SBCL's own. Its second opinion is SBCL's pretty printer, through
    the transcripts: tools/language.txt for the functions and
    tools/format.txt for the directives. lisp/format.lisp under SBCL
    calls SBCL's pretty printer.
  - An entry binds `*PRINT-PRETTY*` and `*PRINT-RIGHT-MARGIN*` itself.
    SBCL starts the first T and ClaraOS NIL.
  - No entry has a list that begins with a function's or a macro's
    name. SBCL lays such a list out as code, and ClaraOS does not
    (#558).
  - An answer with a new line in it is shown as the list of its lines
    (`pp-lines`, which both transcripts define).
  - The self-tests run before lisp/pprint.lisp is loaded. Their texts
    can say what lisp/boot.lisp does without it, and no more.
  - A session of the manual cannot show an answer with a line that
    begins with two blanks: tools/boottest.sh takes such a line for
    more of the form before it. So no session there shows what
    `~I` or PPRINT-INDENT does, and the transcripts do.
  - While `*PRINT-PRETTY*` is true, FORMAT is not done in C
    (`%FORMAT`), and PRIN1-TO-STRING in C asks Lisp for the text
    (`%PRETTY-TEXT`). A change to how an object is written has to hold
    on both roads.
  - A new file of the world goes into `world[]` in kernel/lisp/lisp.c,
    `files[]` in tools/host/ansi.c and `ANSI_LISP` in the Makefile.
    One that exports from COMMON-LISP also goes into site/build.py and
    into `has` in lisp/host/tests.lisp ("What the files of the world
    call").
- A name between bars (kernel/lisp/print.c, `needs_bars`; Julio's issue
  #411; DESIGN.md has what was decided). The printer puts bars around a
  name that the reader would not read back as that symbol, and around
  one that could be a number to another Lisp. `lisp_potential_number`
  (read.c) is the standard's rule for that (2.3.1.1 of the HyperSpec),
  in base ten, and stands beside `lisp_number_syntax`, which says what a
  number is here. Whatever the one calls a number the other has to call
  a potential number: a new kind of number, a ratio or another radix,
  changes both, and the reader's texts in lisp.c hold the edges of
  both. The rule is the standard's and not SBCL's own routine, which
  puts bars around a few names more (issue #427): a change is held
  against SBCL with names that chance writes, and those few are what
  differs.
- Readtables (Julio's issue #460; DESIGN.md has what was decided,
  "Readtables: the object first").
  - READTABLE is a structure of one slot (lisp/boot.lisp, "Readtables").
    kernel/lisp/read.c (`lisp_letters`) and kernel/lisp/print.c
    (`print_structure`) know it by its name and that slot. A slot more
    changes the three.
  - The reader asks `*READTABLE*` once for each form (`lisp_read`), and
    the printer once for each object that has a name in it
    (`print_name`). Whatever else makes a symbol of a token calls
    `letters_as_asked` first, and whatever else writes a name goes
    through `print_name`.
  - WITH-STANDARD-IO-SYNTAX binds `*READTABLE*` to
    `%standard-readtable`. READTABLE-CASE's SETF and COPY-READTABLE
    refuse to change that one.
  - A text of the self-test, an entry of tools/language.txt or a test
    that changes a readtable's case binds `*READTABLE*` to a copy first.
    Every form that is read after it would be read by the change.
- The printer's variables and `*READ-BASE*` (Julio's issue #468;
  DESIGN.md has what was decided, "The printer's variables and
  `*READ-BASE*`").
  - Whatever prints asks the nine once, with `lisp_print_how`
    (kernel/lisp/print.c), and gives every round of the printer the same
    `struct lisp_print_how`. The substrate's own words go through
    `lisp_print` and `lisp_princ`, which ask no variable.
  - A tenth variable of the printer changes all of these together: the
    structure in kernel/lisp/lisp.h, `lisp_print_plainly`,
    `lisp_print_how` and `lisp_print_bind` in print.c, `%plainly` and
    `%written` in lisp/boot.lisp, `plainly` in lisp/listener.lisp, and
    WITH-STANDARD-IO-SYNTAX. A method of PRINT-OBJECT sees it when
    `left_to_lisp` notes it too (`LISP_FOUND_...`).
  - Lisp that makes the words of a condition wraps the FORMAT in
    `%plainly`. The words keep the standard's values of the nine.
  - lisp/system.lisp makes every text that it keeps or compares with
    `standard-text` or `as-text`, never with a bare `format nil`. A
    `*PRINT-LEVEL*` of 1 makes one key of two methods.
  - The debugger writes its own lines inside `plainly`. A form that is
    typed there prints by the variables.
  - A text of the self-test, an entry of tools/language.txt or a test
    binds a variable of the printer or `*READ-BASE*` with LET, and never
    sets it. Every form after a `setq` would be read or printed by it.
    The manual's session sets `*print-base*` and sets it back two lines
    later, to show what a prompt does.
  - A LET in a host test does not reach another thread. The system
    loads a file of /home in a thread of its own: a test of what that
    thread writes sets the variable with
    `(setf (sb-ext:symbol-global-value ...))` and sets it back, as a
    `setq` at a prompt does.
  - The host's thread object writes itself by a method of its own
    (lisp/host/clara.lisp). So only a kernel shows whether the debugger
    names its thread while `*PRINT-READABLY*` is true: tools/session.txt
    enters the debugger that way.
- The directives of FORMAT (lisp/format.lisp, the package CLARA.FORMAT,
  Julio's issues #56 and #81; DESIGN.md has what was decided). The
  substrate does five, `~A ~S ~D ~%` and `~~` with nothing between the
  tilde and the character (`format` in builtin.c), and `%FORMAT` gives a
  character in place of a string when a control string has anything
  else: FORMAT in lisp/boot.lisp then asks the function that the file
  handed over (`clara:provide-format`, `cl::%formatter`), which does the
  whole control string, the five too. So the five are in two places, and
  a change to what one of them writes is a change to both: the same
  argument has to come to the same text whether its control string has a
  sixth directive or not. What a condition says takes the same way from
  C (`condition_of`, `format_in_lisp`), which calls FORMAT itself. A
  directive is a clause of `obey`; one that has an end is also in the
  strings of letters in `read-pieces` and `read-clauses`. An error there
  is worded with the five and nothing else: the function must not need
  itself to say what is wrong. Whatever leaves in the middle, a `~^`, goes
  by THROW, so what a directive has put in the job for a while, another
  stream, another list of arguments, it puts back after its CATCH or in
  an UNWIND-PROTECT. boot.lisp, the compiler, lisp/native.lisp, the
  processors' files and lisp/clos.lisp are loaded before the file, so a
  control string that runs while those load keeps to the five, and none
  of them calls a function that FORMATTER made; any other file may use
  them all.
- A function where a control string goes (issue #204; DESIGN.md has
  what was decided). FORMAT in lisp/boot.lisp calls one with the stream
  and the arguments, and FORMATTER there makes one of a control string
  (`%format-left`): it asks the file's function, whose second value is
  the arguments that the control string left, writes the text, and
  gives those back. In lisp/format.lisp a function that is the argument
  of a `~?` or a `~{~}` is called by `call`, with a string stream of
  its own that begins as far into a line as the job is. Where the
  directive goes on with what the function left, a `~@?` and a `~{~}`
  that is not a `~:{~}`, it is `call-on`, which takes from what was
  given back how long it is and goes on with so many of the job's own
  arguments: the job's `rest` is a tail of its `all` at all times, and
  `~:*` and `~:P` find their place by that. A directive that takes a
  control string from its arguments takes a function there too. What
  makes a condition of a control string does not: `condition_of` in C
  refuses a function for ERROR, SIGNAL and WARN, and `%said` in
  lisp/boot.lisp has nothing to say for one (#469).
- The tests of FORMAT. SBCL's own FORMAT is the second opinion, as its
  object system is for lisp/clos.lisp. tools/format.txt is a transcript
  that is answered three times: by the file under SBCL, to the letter;
  by SBCL's FORMAT, which has to fail where the answer is an error and
  to give the same text otherwise; and by a kernel, aarch64-format of
  `make test`. Its forms are `(format nil ...)`, and a function of
  FORMATTER's that is called with a string stream of the form's own;
  nothing else writes to a stream, since FORMAT in the package that
  asks the file is a stand-in that makes a string, and FORMATTER there
  one that does what lisp/boot.lisp's does (`our-formatter`). So every
  answer is text, or an error that the file words itself. A new
  directive, or another way for one to be wrong,
  gets its forms there: type the form and what should come back, and the
  host tests say what each side answers when that is not it. The control
  strings that chance writes (`any-directive` and what it calls in
  lisp/host/tests.lisp) are given to both sides with arguments that fit:
  a new directive gets a piece there, with exactly the arguments that it
  takes, since a loop that takes nothing goes round for good on both
  sides and the run then ends at its three minutes. No piece is a `~W` or
  another directive of the pretty printer's: Common Lisp refuses one in
  a control string that has a `~:;` anywhere between a `~<` and its
  `~>`, and both sides do. A control string that is an argument is now and
  then a function that does what it says (`string-or-function`), the
  same one for both sides; one for a `~@?` stands last in a list of its
  own, `~{~@?~}`, because SBCL never comes back from a `~:*` or a `~:P`
  that follows a function's `~@?` among the same arguments, its own
  FORMATTER's included (2.6.10), and the run would end at its three
  minutes. Ten thousand control strings more are given to the function
  that stands for FORMATTER's and to the one that SBCL's FORMATTER
  makes, with arguments too many, and both have to give those back.
  Where the file is not SBCL on purpose it is asked
  alone, in the checks under that heading. What only a kernel has is in
  tools/session.txt, on all three machines: a condition's text by way of
  C, a `~&` on a stream that is in the middle of a line, FORMAT and
  a function of FORMATTER's that write to the terminal, and a `~:P` and
  a `~:*` after a function's `~@?`, which no transcript that SBCL
  answers can hold. And
  `(cl::%self-test)` is typed in a world that has the file
  (tools/resumed.txt), where the texts of `evaluations` were first run
  without it: a text there about FORMAT gives one answer both times, so
  it keeps to the five, or to an error that both word alike, and it
  calls no function of FORMATTER's, which has nothing to work with
  until the file is loaded.
- WITH-STANDARD-IO-SYNTAX (lisp/boot.lisp, issue #395) binds the
  variables of the reader and the printer: all twenty-one of the
  standard's since 0.0.249, when `*READ-DEFAULT-FLOAT-FORMAT*` came
  (issue #408). A variable of either that is added is bound
  there to the value that the standard gives it, in the same change,
  with a form in tools/language.txt that binds it otherwise around the
  macro.
- `*READ-DEFAULT-FLOAT-FORMAT*` has one reader in C and one in Lisp.
  `lisp_float_usual` (kernel/lisp/read.c) says if a number with no
  letter is a double float. The reader and the printer ask it. `~E`
  asks `marker-of` (lisp/format.lisp). Do not read the variable at a
  third place. A value that is no float type means SINGLE-FLOAT, and
  nothing signals an error for it.
- `~E` writes the subsequent power of ten when the digits of a float round
  up to it (issue #635, 0.0.264). `(format nil "~,2e" 9.996)` is
  `"1.00e+1"`, and SBCL writes `"10.00e+0"`. `fraction-text`
  (lisp/format.lisp) gives a fifth value when the digits rounded up.
  `exponential` gets the power and the room of the field after it has that
  value. `~G` does the same where it writes as `~E` does. A directive that
  asks for no digit at all, `~,0,,0E`, stays as SBCL writes it.
  - The digits of such a float begin with 95 or more. An entry of
    tools/format.txt has no such float for `~E` or `~G`, because SBCL
    answers that file too. Chance gives the `~E` and `~G` pieces no such
    float (`any-float-with-a-power`, lisp/host/tests.lisp).
  - The checks for these floats ask lisp/format.lisp alone. Chance writes
    4,000 floats near a power of ten. Each text must be the text of SBCL for
    the float, or for the power of ten when the float rounds up.
    tools/session.txt has the entry for a kernel.
- How an instance is written (kernel/lisp/print.c, builtin.c). The printer
  goes through an object twice and cannot call Lisp in between, so the
  functions that make a string for Lisp go through it three times when
  it comes to a structure whose type's name has `cl::%printed` on its
  property list, or to a function that carries one (above): once to
  note those structures, then
  `cl::%object-text` is asked for each, and twice with the texts in place
  (`ask_for_texts`). What is on the value stack there stays on it while
  Lisp runs. `lisp_print` and `lisp_princ` ask nobody and write such a
  structure as its type and its address between `#<` and `>`,
  `#<STANDARD-OBJECT {40000012A458}>`: that is what an error of
  the substrate's shows, and what the texts of the self-test see. A text
  that gives `cl::%object-text` a function puts back what was there, and
  `#'not` when nothing was, never a function of its own: such a function
  holds a symbol of the text's package, the package stayed in the heap
  with all that the texts had defined until lisp/clos.lisp was loaded,
  and every collection of the stress boot up to there went through it.
  (What showed it: with lisp/clos.lisp left out of `world`, the kernel
  stops with "48 of its functions and macros are still the evaluator's to
  walk".)
- PRINT-UNREADABLE-OBJECT writes a space after the type and a space
  before the identity, also when its body writes nothing, as SBCL
  does. An object with no address, such as a small integer or a
  character, gets the space and no braces: `#<FOO >`, where SBCL
  writes `{0}` (issue #657, 0.0.296).
- The printer and `*print-readably*` (issues #653 to #655, 0.0.292 to
  0.0.294). The printer writes the space as `#\ `. While
  `*print-readably*` is true, it writes a symbol for the standard
  readtable (`letters_of`, print.c). An array with a dimension of zero
  before one that is not zero is then a PRINT-NOT-READABLE.
- `~E` with a width and no number of digits writes the digits of a
  float below 0.1, where SBCL writes zeros (issue #638, 0.0.333). The
  host tests hold such a float against its own value (`exact-of`). The
  pieces that chance writes keep floats below 0.1 out of `~E` with a
  width only. It is the second place where FORMAT and SBCL differ,
  after #635.
- `*PRINT-CIRCLE*` since 0.0.229 (issue #439). The printer in C gives
  out the labels (`met` and `rest_met` in kernel/lisp/print.c): every
  round goes through the object twice, once with nothing written
  (`p->noting`) and once to write. A change to what the printer goes
  into, or to where it stops, holds for both passes or the labels are
  wrong; a new place where an object may stand goes through
  `print_nested`. A part of an object's own text, a name or a
  namestring, goes through `print_object` and gets no label. A
  test of a list that leads back into itself under `*PRINT-PRETTY*`
  binds `*PRINT-LENGTH*` or `*PRINT-LEVEL*`, so that a mistake ends.
- One piece of output has one table of labels since 0.0.282 (issue
  #620). The table is in a record that `CL::%CIRCLE` holds
  (`lisp_circle_record`, kernel/lisp/print.c).
  - The outermost call makes the record and runs two times: `written`
    in kernel/lisp/builtin.c for the printer, and `as-a-piece` in
    lisp/pprint.lisp for a PPRINT-LOGICAL-BLOCK. The first run finds,
    and the second run writes.
  - A call inside finds `%CIRCLE` bound and uses the record. Each call
    has a number, and each round of a call has a number
    (`lisp_circle_next`). `met_by_all` decides with the two numbers if
    a second look at an object is a second occurrence.
  - A method of PRINT-OBJECT and the forms of a block run two times
    while `*PRINT-CIRCLE*` is true. A test with a method that counts
    its calls must know this.
  - Lisp asks with `%CIRCLE-MET` and `%CIRCLE-REST`. A new function
    that writes parts of an object calls them, or the object gets no
    label there.
  - `%CIRCLE` is an internal symbol. As an external symbol it fails
    NO-EXTRA-SYMBOLS-EXPORTED-FROM-COMMON-LISP of the ANSI suite.
- A vector with a comma in it inside a backquote is
  `` `,(apply #'vector `(...)) `` since 0.0.217 (issue #587; DESIGN.md,
  "A vector inside a backquote"). The reader makes the form
  (`backquoted_vector`, kernel/lisp/read.c) and both printers write it
  back as a vector (`vector_in_backquote` in kernel/lisp/print.c,
  `vector-in-backquote` in lisp/pprint.lisp): change the three together.
- Macro characters since 0.0.215 (issue #507; DESIGN.md, "Macro
  characters"). A readtable is a structure of two slots, the letters and
  `syntax`, a table of what single characters mean; kernel/lisp/read.c
  (`readtable`, `meaning_under`, `entry_of`) and kernel/lisp/print.c
  (`needs_bars`) know both slots and the shape of an entry, which the
  comment over "Readtables" in lisp/boot.lisp spells out: change the
  three together, and keep C taking a readtable of one slot, which a
  world of an older kernel has. Every place of read.c that asks what a
  character is asks `meaning_of` or one of `blank`, `escapes` and
  `ends_token`: a new comparison with `'('` or `';'` there is a mistake.
  The reader calls `%READER-MACRO` for a function of Lisp's and takes
  `(place)` or `(place value)` back, or anything else for a text that
  stops short. Nothing in lisp/boot.lisp keeps a closure that a DEFVAR
  made at load time: the file is loaded twice, the first time walked, and
  `new_world` panics over a walked function that is left. That is why
  the eight standard macro characters have functions with names
  (`%standard-macros`). A function of a macro character may be called
  more than once for one place in a text, so a test never counts its
  calls.
- The keyword with an empty name is `:||` (kernel/lisp/read.c; issue
  #549, 0.0.187). `read_token` notes a bar after the last colon in the
  token's `named`, and `read_symbol` refuses a colon that neither a
  character nor a bar follows. A row of `refused` that tests the bars
  before a colon names a package that takes any name: `|KEYWORD|:`.
  With another package the row is refused for the package's sake, and
  passes whatever the reader does with the bars.
