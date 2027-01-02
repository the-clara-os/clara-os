# Rules: The reader and the printer

This part of ClaraOS has the reader, readtables, macro characters, the printer and its variables, the pretty
printer and FORMAT.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The reader and the printer" of `DESIGN.md` has the decisions.

## The pretty printer in lisp/pprint.lisp

The file has the package CLARA.PPRINT. Issue #201 is about it, and `DESIGN.md` has the decisions.

- **Change lisp/pprint.lisp only with SBCL's src/code/pprint.lisp beside it.** The file is SBCL's
  pprint.lisp in this Lisp, function for function.
- **SBCL's pretty printer is the second opinion, through the transcripts.** SBCL cannot load the file,
  because each name that it exports is SBCL's own. The file tools/language.txt checks the functions, and
  tools/format.txt the directives. lisp/format.lisp under SBCL calls SBCL's pretty printer.
- **An entry binds `*PRINT-PRETTY*` and `*PRINT-RIGHT-MARGIN*` itself.** SBCL starts with the first T, and
  ClaraOS starts with it NIL.
- **No entry has a list that begins with the name of a function or a macro.** SBCL lays out such a list as
  code, and ClaraOS does not (#558).
- **Show an answer with a line break as the list of its lines (`pp-lines`).** Both transcripts define
  `pp-lines`.
- **The self-test texts run before lisp/pprint.lisp loads.** They can say what lisp/boot.lisp does without
  it, and no more.
- **A manual session cannot show an answer line that begins with two blanks.** tools/boottest.sh takes such a
  line for more of the form before it. So no manual session shows what `~I` or PPRINT-INDENT does. The
  transcripts do.
- **A change to how an object is written must hold on both roads.** While `*PRINT-PRETTY*` is true, C does not
  do FORMAT (`%FORMAT`). PRIN1-TO-STRING in C then asks Lisp for the text (`%PRETTY-TEXT`).
- **Add a new world file in three places.** These are `world[]` in kernel/lisp/lisp.c, `files[]` in
  tools/host/ansi.c and `ANSI_LISP` in the Makefile. A file that exports from COMMON-LISP also goes into
  site/build.py. It also goes into `has` in lisp/host/tests.lisp ("What the files of the world call").

## Names between bars: `needs_bars`

Julio's issue #411 is about this part, and `DESIGN.md` has the decisions.

- **The printer puts bars around a name that the reader would not read back as that symbol.** It also puts
  bars around a name that could be a number to another Lisp (kernel/lisp/print.c, `needs_bars`).
- **Change `lisp_potential_number` and `lisp_number_syntax` together.** `lisp_potential_number` (read.c) is
  the standard's rule in base ten (2.3.1.1 of the HyperSpec). `lisp_number_syntax` says what a number is
  here. What the second calls a number, the first must call a potential number. A new kind of number, such as
  a ratio or another radix, changes both.
- **The reader's texts in lisp.c hold the edges of both.**
- **The rule is the standard's, not SBCL's routine.** SBCL puts bars around a few more names (issue #427).
  Compare a change with SBCL on random names. Those few names are the only difference.
- **`as_sbcl_counts` counts a letter, of ASCII or beyond, as a number marker.** SBCL takes a cased letter
  for a number marker in a name that could be a number, so `0Ñ` gets bars (issue #734). `cased_letters` is
  the table of letters beyond ASCII that have a case, 2,806 in 145 ranges, which `python3 -I tools/cased.py`
  makes from SBCL. A letter with no case, such as a Han character, is no marker there.
- **Compare a change to the bars of a number with `tools/bars.py`.** It asks `build/ansi/clara` and SBCL for
  `prin1-to-string` of `make-symbol` of random names, and says which differ. For issue #734, 90,000 names of
  2 to 5 characters over three seeds all read alike. Build the program first with `make build/ansi/clara`.
- **A name that NFKC changes gets bars, as SBCL's `normalized-p` says.** `nfkc_moves` decomposes each piece
  of the name and puts the marks in the order of their classes. Then it puts the parts together again as
  SBCL's `canonically-compose` does, and compares (issue #720). Keep it to SBCL's code, not to the text of
  the standard.
- **No table of pairs alone gives the answer of SBCL.** Two marks out of order change a name with no pair
  (X U+0301 U+0316). A mark can come together with a letter past another mark (A U+0323 U+0302).
- **The four tables of NFKC come from `python3 -I tools/nfkc.py`.** They are `nfkc_classes`, `nfkc_pairs`,
  `nfkc_joins` and `nfkc_changes`. Put them all in kernel/lisp/print.c as they come. The script asks SBCL,
  and it stops with a message when the pairs do not give SBCL's decomposition.
- **A piece of a name has 64 parts at most.** The parts go into a buffer on the stack, because the printer
  allocates nothing while it writes. A piece with more parts gets bars without the work, where SBCL can
  write none.
- **Compare a change to NFKC with SBCL on many names.** Print each name with `prin1-to-string` of
  `make-symbol` in both, and read it back. For issue #720, 15,554 chosen names and 60,000 random ones
  showed the difference, and each name read back as the same symbol.

## Readtables

Julio's issue #460 is about this part. `DESIGN.md` has the decisions, "Readtables: the object first".

- **READTABLE is a structure (lisp/boot.lisp, "Readtables").** kernel/lisp/read.c (`lisp_letters`) and
  kernel/lisp/print.c (`print_structure`) know it by its name and its slots. A new slot changes the three
  files.
- **The reader asks `*READTABLE*` once for each form (`lisp_read`).** The printer asks it once for each object
  with a name in it (`print_name`).
- **Other code that makes a symbol of a token calls `letters_as_asked` first.** Other code that writes a name
  goes through `print_name`.
- **WITH-STANDARD-IO-SYNTAX binds `*READTABLE*` to `%standard-readtable`.** READTABLE-CASE's SETF and
  COPY-READTABLE refuse to change that readtable.
- **A test that changes a readtable's case binds `*READTABLE*` to a copy first.** This holds for a self-test
  text, an entry of tools/language.txt and a host test. Each form that is read after it would use the change.

## Macro characters

Issue #507 is about this part since 0.0.215. `DESIGN.md` has the decisions, "Macro characters".

- **A readtable is a structure of two slots, the letters and `syntax`.** `syntax` is a table of what single
  characters mean. The comment over "Readtables" in lisp/boot.lisp gives the shape of an entry.
- **Change lisp/boot.lisp, read.c and print.c together.** kernel/lisp/read.c (`readtable`, `meaning_under`,
  `entry_of`) and kernel/lisp/print.c (`needs_bars`) know both slots and the shape of an entry.
- **Keep C able to take a readtable of one slot.** A world of an older kernel has one.
- **In read.c, ask `meaning_of`, `blank`, `escapes` or `ends_token` what a character is.** Each place does.
  A new comparison with `'('` or `';'` there is a mistake.
- **The reader calls `%READER-MACRO` for a Lisp function.** It takes back `(place labels)` or
  `(place labels value)`, the labels of the read that the function started (issue #611). Any other answer
  is for a text that stops short.
- **Nothing in lisp/boot.lisp keeps a closure that a DEFVAR made at load time.** The file loads two times, and
  the first time it is walked. `new_world` panics over a walked function that is left. This is why the eight
  standard macro characters have named functions (`%standard-macros`).
- **A test never counts the calls of a macro character's function.** The reader can call it more than once
  for one place in a text.

## The keyword `:||`

- **The keyword with an empty name is `:||` (kernel/lisp/read.c, issue #549, 0.0.187).** `read_token` notes
  a bar after the last colon in the token's `named`. `read_symbol` refuses a colon that no character or bar
  follows.
- **A row of `refused` that tests the bars before a colon names `|KEYWORD|:`.** That package takes any name.
  With another package, the reader refuses the row for the package. Then the row passes whatever the reader
  does with the bars.

## Backquote and vectors

- **A vector with a comma inside a backquote is `` `,(apply #'vector `(...)) `` since 0.0.217.** See issue
  #587 and `DESIGN.md`, "A vector inside a backquote".
- **Change the reader and both printers together.** The reader makes the form (`backquoted_vector`,
  kernel/lisp/read.c). Both printers write it back as a vector: `vector_in_backquote` in kernel/lisp/print.c
  and `vector-in-backquote` in lisp/pprint.lisp.

## The printer's variables and `*READ-BASE*`

Julio's issue #468 is about this part. `DESIGN.md` has the decisions, "The printer's variables and
`*READ-BASE*`".

- **Code that prints asks the nine variables once, with `lisp_print_how` (kernel/lisp/print.c).** It gives
  each round of the printer the same `struct lisp_print_how`. The substrate's own words go through
  `lisp_print` and `lisp_princ`, which ask no variable.
- **A tenth printer variable changes all these places together.** In C they are the structure in
  kernel/lisp/lisp.h, and `lisp_print_plainly`, `lisp_print_how` and `lisp_print_bind` in print.c. In Lisp
  they are `%plainly` and `%written` in lisp/boot.lisp, `plainly` in lisp/repl.lisp, and
  WITH-STANDARD-IO-SYNTAX.
- **A PRINT-OBJECT method sees the tenth variable only when `left_to_lisp` notes it too (`LISP_FOUND_...`).**
- **Lisp code that makes a condition's words wraps the FORMAT in `%plainly`.** The words keep the standard
  values of the nine.
- **lisp/system.lisp makes each text that it keeps or compares with `standard-text` or `as-text`.** Never use
  a bare `format nil` there. A `*PRINT-LEVEL*` of 1 makes one key of two methods.
- **The debugger writes its own lines inside `plainly`.** A form typed there prints by the variables.
- **A test binds a printer variable or `*READ-BASE*` with LET and never sets it.** This holds for a self-test
  text, an entry of tools/language.txt and a host test. Each form after a `setq` would be read or printed by
  it. The manual's session sets `*print-base*` and sets it back two lines later, to show what a prompt does.
- **A LET in a host test does not reach another thread.** The system loads a file of /home in its own thread.
  A test of what that thread writes sets the variable with `(setf (sb-ext:symbol-global-value ...))`. It sets
  it back after, as a `setq` at a prompt does.
- **Only a kernel shows whether the debugger names its thread while `*PRINT-READABLY*` is true.** The host's
  thread object writes itself by its own method (lisp/host/clara.lisp). tools/session.txt enters the debugger
  that way.

## WITH-STANDARD-IO-SYNTAX and `*READ-DEFAULT-FLOAT-FORMAT*`

- **WITH-STANDARD-IO-SYNTAX binds all twenty-one reader and printer variables of the standard (issue #395).**
  It is in lisp/boot.lisp. All twenty-one are there since 0.0.249, when `*READ-DEFAULT-FLOAT-FORMAT*` came
  (issue #408).
- **Bind a new reader or printer variable there in the same change.** Bind it to the standard's value. Add a
  form to tools/language.txt that binds it to another value around the macro.
- **Read `*READ-DEFAULT-FLOAT-FORMAT*` only in its two readers.** In C, `lisp_float_usual`
  (kernel/lisp/read.c) says if a number with no letter is a double float. The reader and the printer ask it.
  In Lisp, `~E` asks `marker-of` (lisp/format.lisp).
- **A value that is no float type means SINGLE-FLOAT.** Nothing signals an error for it.

## FORMAT directives in lisp/format.lisp

The file has the package CLARA.FORMAT. Julio's issues #56 and #81 are about it, and `DESIGN.md` has the
decisions.

- **The substrate does five directives: `~A ~S ~D ~%` and `~~`.** They have nothing between the tilde and
  the character (`format` in builtin.c).
- **Other control strings go to lisp/format.lisp.** For any other directive, `%FORMAT` gives a character in
  place of a string. FORMAT in lisp/boot.lisp then asks the function that the file handed over
  (`clara:provide-format`, `cl::%formatter`). That function does the whole control string, the five too.
- **Change the five in both places.** The same argument must give the same text, with or without a sixth
  directive in its control string.
- **A condition's words take the same way from C (`condition_of`, `format_in_lisp`).** It calls FORMAT itself.
- **A directive is a clause of `obey`.** A directive with an end is also in the letter strings of
  `read-pieces` and `read-clauses`.
- **Word an error of lisp/format.lisp with the five directives only.** The function must not need itself to
  say what is wrong.
- **Put back what a directive changes, after its CATCH or in an UNWIND-PROTECT.** An exit in the middle, such
  as `~^`, goes by THROW. Examples of such changes are another stream or another argument list.
- **A control string that runs while boot.lisp to lisp/clos.lisp load keeps to the five.** Those files load
  before lisp/format.lisp: boot.lisp, the compiler, lisp/native.lisp, the processors' files and
  lisp/clos.lisp. None of them calls a function that FORMATTER made. Each other file may use all directives.

## A function in place of a control string

Issue #204 is about this part, and `DESIGN.md` has the decisions.

- **FORMAT in lisp/boot.lisp calls such a function with the stream and the arguments.** FORMATTER there makes
  one of a control string (`%format-left`). It asks the file's function, whose second value is the arguments
  that the control string left. It writes the text and gives those arguments back.
- **In lisp/format.lisp, `call` calls a function that is the argument of `~?` or `~{~}`.** It gives the
  function its own string stream. The stream begins as far into a line as the job is.
- **`call-on` is for a directive that continues with what the function left.** These are `~@?` and a `~{~}`
  that is not a `~:{~}`. It takes the length of what was given back. It continues with that many of the job's
  own arguments.
- **The job's `rest` is a tail of its `all` at all times.** `~:*` and `~:P` find their place by that.
- **A directive that takes a control string from its arguments takes a function there too.**
- **A condition's control string cannot be a function (#469).** `condition_of` in C refuses a function for
  ERROR, SIGNAL and WARN. `%said` in lisp/boot.lisp has nothing to say for one.
- **FORMATTER pieces are reusable across calls.** `run` and `obey` read the directive structures and never
  mutate them, and `settle` makes a fresh list at each call. So one parse can feed every call of a
  FORMATTER function (issue #467).

## The tests of FORMAT

- **SBCL's FORMAT is the second opinion.** It is so for lisp/format.lisp as SBCL's object system is for
  lisp/clos.lisp.
- **tools/format.txt is a transcript with three answers.** The file under SBCL must answer it to the letter.
  SBCL's FORMAT must fail where the answer is an error, and give the same text otherwise. A kernel answers
  it in aarch64-format of `make test`.
- **Its forms are `(format nil ...)` and a FORMATTER function with its own string stream.** Nothing else
  writes to a stream. In the package that asks the file, FORMAT is a stand-in that makes a string. FORMATTER
  there does what lisp/boot.lisp's does (`our-formatter`). So each answer is text, or an error that the file
  words itself.
- **A new directive, or a new way to be wrong, gets forms in tools/format.txt.** Type the form and its
  expected answer. When it is wrong, the host tests say what each side answers.
- **A new directive gets a piece in `any-directive`, with exactly the arguments that it takes.** The random
  control strings come from `any-directive` and its callees in lisp/host/tests.lisp. A loop that takes nothing
  goes round for good on both sides. Then the run ends at its three minutes.
- **No piece is a `~W` or another pretty printer directive.** Common Lisp refuses one in a control string with
  a `~:;` between a `~<` and its `~>`, and both sides do.
- **A control string argument is sometimes a function (`string-or-function`).** It is the same function for
  both sides.
- **A function for `~@?` stands last in its own list, `~{~@?~}`.** SBCL 2.6.10 never comes back from a `~:*`
  or a `~:P` after a function's `~@?` among the same arguments. This includes its own FORMATTER's. The run
  would then end at its three minutes.
- **Ten thousand more control strings go to the two FORMATTER functions.** One stands for FORMATTER's, and
  SBCL's FORMATTER makes the other. They get too many arguments, and both must give the rest back.
- **Where the file differs from SBCL on purpose, the checks under that heading ask it alone.**
- **tools/session.txt has what only a kernel has, on all three machines.** This is a condition's text by
  way of C, and a `~&` on a stream in the middle of a line. It is also FORMAT and a FORMATTER function that
  write to the terminal. It is also a `~:P` and a `~:*` after a function's `~@?`, which no SBCL transcript can
  hold.
- **A FORMAT text of `evaluations` keeps to the five directives, or to an error that both word alike.** It
  calls no FORMATTER function. `(cl::%self-test)` is typed in a world that has the file (tools/resumed.txt).
  The texts first ran without it, so each must give one answer both times. A FORMATTER function has nothing
  to work with until the file loads.

## `~E` and `~G`: where FORMAT differs from SBCL

- **`~E` writes the next power of ten when the digits of a float round up to it (issue #635, 0.0.264).**
  `(format nil "~,2e" 9.996)` is `"1.00e+1"`, and SBCL writes `"10.00e+0"`.
- **`fraction-text` (lisp/format.lisp) gives a fifth value when the digits rounded up.** `exponential` gets
  the power and the room of the field after it has that value. `~G` does the same where it writes as `~E`
  does.
- **A directive that asks for no digit at all, `~,0,,0E`, stays as SBCL writes it.**
- **The digits of such a float begin with 95 or more.** No entry of tools/format.txt has such a float for
  `~E` or `~G`, because SBCL answers that file too. Random `~E` and `~G` pieces get no such float
  (`any-float-with-a-power`, lisp/host/tests.lisp).
- **The checks for these floats ask lisp/format.lisp alone.** Chance writes 4,000 floats near a power of ten.
  Each text must be SBCL's text for the float, or for the power of ten when the float rounds up.
  The file tools/session.txt has the entry for a kernel.
- **`~E` with a width and no digit count writes the digits of a float below 0.1 (issue #638, 0.0.333).** SBCL
  writes zeros there. The host tests hold such a float against its own value (`exact-of`). Random pieces keep
  floats below 0.1 out of `~E` with a width only. This is the second difference between FORMAT and SBCL,
  after #635.

## How an instance is written

- **The printer goes through an object two times and cannot call Lisp between them.** This is in
  kernel/lisp/print.c and builtin.c.
- **A structure with `cl::%printed` on its type name costs three passes.** So does a function that carries
  such a structure (see "A generic function is a function that carries a structure" in objects.md). The
  functions that make a string for Lisp first note those structures. Then they ask `cl::%object-text` for
  each. Then they make two passes with the texts in place (`ask_for_texts`).
- **What is on the value stack there stays on it while Lisp runs.**
- **`lisp_print` and `lisp_princ` ask nobody.** They write such a structure as its type and its address
  between `#<` and `>`: `#<STANDARD-OBJECT {40000012A458}>`. Substrate errors and the self-test texts show
  this form.
- **A text that gives `cl::%object-text` a function puts back the old value after.** It puts back `#'not`
  when nothing was there, never a function of its own. Such a function holds a symbol of the text's package.
  The package then stays in the heap, with all that the texts defined, until lisp/clos.lisp loads. Each
  collection of the GC stress boot up to there goes through it.
- **This showed when lisp/clos.lisp was left out of `world`.** The kernel stopped with "48 of its functions
  and macros are still the evaluator's to walk".
- **An identity goes right before `>`, nowhere else (issue #260).** `tools/boottest.sh` and the host tests
  blank an address only where it is the last thing before `>`. They match `{HEX}>`, not `{HEX})` or `{HEX}`
  inside other text. A nameless function's address once reached the debugger backtrace as `(LAMBDA NIL)
  {HEX})`. No test could strip it there, and the boot failed. Write an address with `put_identity` or
  `:identity`, so it always ends right before `>`.

## PRINT-UNREADABLE-OBJECT and `*print-readably*`

- **PRINT-UNREADABLE-OBJECT writes a space after the type and a space before the identity.** It does so also
  when its body writes nothing, as SBCL does.
- **An object with no address gets the space and no braces: `#<FOO >` (issue #657, 0.0.296).** Examples are a
  small integer or a character. SBCL writes `{0}`.
- **The printer writes the space character as `#\ ` (issues #653 to #655, 0.0.292 to 0.0.294).**
- **While `*print-readably*` is true, the printer writes a symbol for the standard readtable.** This is from
  issues #653 to #655 too. See `letters_of` in print.c. An array with a dimension of zero before a nonzero
  one is then a PRINT-NOT-READABLE.

## `*PRINT-CIRCLE*`

- **The C printer gives out the labels since 0.0.229 (issue #439).** See `met` and `rest_met` in
  kernel/lisp/print.c. Each round goes through the object two times. The first pass writes nothing
  (`p->noting`), and the second writes.
- **A change to what the printer enters, or where it stops, must hold for both passes.** If not, the labels
  are wrong. A new place where an object can stand goes through `print_nested`.
- **A part of an object's own text goes through `print_object` and gets no label.** Examples are a name or a
  namestring.
- **A test of a circular list under `*PRINT-PRETTY*` binds `*PRINT-LENGTH*` or `*PRINT-LEVEL*`.** Then a
  mistake ends.
- **One piece of output has one table of labels since 0.0.282 (issue #620).** The table is in a record that
  `CL::%CIRCLE` holds (`lisp_circle_record`, kernel/lisp/print.c).
- **The outermost call makes the record and runs two times.** This is `written` in kernel/lisp/builtin.c for
  the printer, and `as-a-piece` in lisp/pprint.lisp for a PPRINT-LOGICAL-BLOCK. The first run finds, and the
  second run writes.
- **An inner call finds `%CIRCLE` bound and uses the record.** Each call and each round of a call has a number
  (`lisp_circle_next`). `met_by_all` uses the two numbers to decide if a second look at an object is a second
  occurrence.
- **A PRINT-OBJECT method and the forms of a block run two times while `*PRINT-CIRCLE*` is true.** A test with
  a method that counts its calls must know this.
- **A new Lisp function that writes parts of an object calls `%CIRCLE-MET` and `%CIRCLE-REST`.** Without
  them the object gets no label there.
- **Keep `%CIRCLE` an internal symbol.** As an external symbol it fails
  NO-EXTRA-SYMBOLS-EXPORTED-FROM-COMMON-LISP of the ANSI suite.
