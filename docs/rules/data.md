# Rules: Data

This part of ClaraOS has lists, sequences, strings, characters, arrays, bit vectors, hash tables, symbols,
Lisp packages (DEFPACKAGE, IMPORT) and LOOP.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Data" of `DESIGN.md` has the decisions.

## Sequences in lisp/boot.lisp

Julio's issues #82, #83 and #84 asked for this part. `DESIGN.md` has the decisions.

- **Write both ways out.** A function that takes a sequence takes a list, a string or a vector. It walks a
  list, and it reads a string or a vector by its places with AREF. It refuses anything else in its own name
  (`%by-kind`).
- **FIND, POSITION and COUNT are one function, `%seek`.** This covers each of them with its -IF and its
  -IF-NOT. You tell `%seek` what to look for, and whether an element passes when the test says yes or no.
  The test is a macro in its loops (`%passes`). It calls only what it was given, not EQ and not NOT.
- **A new sequence has the kind of the argument (`%like`).** SORT and NREVERSE change a string or a vector
  in place.
- **Removal and substitution work by places.** These functions copy a list into a vector first, and mark
  what goes: `%without-some` for REMOVE and DELETE, `%substitute`, `%once` for the duplicates, and `%kept`
  (issue #332). They need a part, in a list too.
- **A REMOVE or a DELETE of the whole sequence with no :COUNT goes through `%without`.** The files of the
  world call this form. It goes through the sequence once and makes no vector of a list. A call of REMOVE on a
  list costs a twentieth more than before the keywords. With a vector for each list, each DEFSTRUCT cost 90
  more collections in the GC stress boot.
- **Know which functions change their argument.** DELETE and DELETE-DUPLICATES leave their argument alone.
  NSUBSTITUTE, FILL and REPLACE change it in place.
- **Refuse a non-sequence with a TYPE-ERROR in the function's own name.** Call `%none` for that. `%by-kind`
  and `%sequence` do, and since issue #473 so do `%seek`, `%vector-of`, `%map` and SUBSEQ.
- **Make a TYPE-ERROR with words through `%type-error`.** Do this here and at each refusal of an argument in
  this file. Do not write `(error 'simple-type-error ...)`, because MAKE-CONDITION looks through the slots of
  the type for each argument. In the GC stress boot that costs some 470 collections for each refusal that a
  self-test text asks for. `%type-error` costs a twentieth of that.
- **`%kind` says which types name a kind of sequence.** MAKE-SEQUENCE, MERGE, MAP and CONCATENATE ask it. A
  size of NIL asks about the type alone, before the size is known. This is how MAP refuses a type before it
  calls its function.
- **`%kind` asks `%kind-asked` for a name that it does not know.** `%kind` knows some names by sight.
  `%kind-asked` is in lisp/clos.lisp and works after that file loads (issues #501 and #614, since 0.0.252).
  SUBTYPEP says which kind the type is (`sequence-kind`). A type with two kinds of vector is a TYPE-ERROR
  (`several-kinds-p`), and COERCE asks the same function. Do not add a name to `%kind` for a type that
  SUBTYPEP knows.
- **Do not ask a list for its length when a walk will do.** A missing part shows when the walk comes to the
  end first. `%part-end` measures, so use it only for strings and vectors.

## Sequences: the host tests and SBCL

- **SBCL is the second opinion on the sequence functions.** SBCL never loads lisp/boot.lisp. The host tests
  read the file from the line `;;; Sequences` to the line `;;; Numbers`, and SUBSEQ, into a package of other
  symbols. They give both sides the same 30,000 random calls (lisp/host/tests.lisp, "Sequences").
- **Put a sequence function in that part of the file.** A new function goes into the `:shadow` list there and
  into `call-at-random`. Raise the count in `(check 45 (length asked))`. A substrate function that the part
  calls gets a stand-in beside the five there. `%type-error` is older than the part and has a stand-in too.
- **MAP, MAP-INTO and REDUCE are in the same part.** A substrate function that one of them comes to call gets
  a stand-in there. A new keyword gets its chances in `call-at-random`.
- **Know what the host tests compare.** They hold the result of DELETE and DELETE-DUPLICATES against SBCL,
  not what is left of the argument. Random calls leave out what the functions refuse and SBCL takes. The
  tests do not compare error texts.
- **Keep the evaluator's texts for sequences few.** They have the error words and SBCL's answers. They have
  one or two forms for each function on a list and on a vector. The GC stress boot has the evaluator walk
  boot.lisp. There each call, also of a C function, and each turn of a loop is a collection, some seven for
  each element. Each collection goes through all of boot.lisp, so a tenth more file is a tenth more for each
  collection.

## Sequences: the time of the GC stress boot

- **After a change to lisp/boot.lisp, time the GC stress boot on main and on the branch.** Use `NO_HVF=1`,
  as CI does. The Mac's own processor hides the difference.
- **When it is slower, first find which part of the boot it is.** Stamp the lines of an accelerated boot as
  they arrive. The evaluator's pass is from the heap's line to "a collection at every safe point".
- **Look at the cost of a collection first.** With issue #332 the heap grew by a seventh, 671 KiB for 586.
  The evaluator's pass took a fifth more time for a twenty-eighth more collections. The typed session took
  the same time as before. So the cost of each collection grew, not their count.
- **Look at the count of collections second.** Compare the collections of each text on both builds. Use the
  program of `make sanitize` with a line in `eval_texts` that writes the count for each text. In issue #332
  this found 6,500 collections in old texts. A REMOVE made a vector of each list, and a refusal made its
  condition the long way. Their removal was worth a hundredth of the boot.

## Bounds (:start and :end)

- **A wrong `:start` or `:end` is a TYPE-ERROR since 0.0.225 (issue #488).** In Lisp, call `%no-part`.
  Call `%wrong-bound` when you have your own words (lisp/boot.lisp). A C function calls `no_part`
  (kernel/lisp/builtin.c). Never use `error` or `lisp_fail` for a bound. The datum is the wrong bound, and the
  type is the integers that it could have been.

## Lists in lisp/boot.lisp

Issue #459 is about this part, and `DESIGN.md` has the decisions. The part has each function of the
standard's chapter on conses. LIST-LENGTH is there since 0.0.198 (#428).

- **A new list function needs a call in `list-call-at-random`.** The host tests read the part into its own
  package. They give each function and SBCL's the same 30,000 random calls (lisp/host/tests.lisp). The check
  at the end counts the functions: 72.
- **Tell the host tests when the part borrows another function.** It borrows `%passes`, `%test` and `%size`
  from Sequences, and `%known` and `%place` from Places. The host tests read those five by name and make
  `%local-in` themselves.
- **Random calls of set functions get only equivalence tests (EQL, EQUAL, `=`).** The tests hold a set
  function's answer as a set, because Common Lisp promises no order.
- **Random calls never ask for `(butlast '(1 2 . 3) 0)`.** It is `(1 2)` here and `(1 2 . 3)` in SBCL.
- **A tree function loops along the CDRs and recurses only for a CAR.** tools/session.txt gives each a list
  of 20,000 elements.
- **MEMBER and ASSOC keep their own loops.** The system calls them often. Each call costs a collection in
  the first pass of the GC stress boot.

## APROPOS

- **APROPOS and APROPOS-LIST are Lisp in lisp/boot.lisp (Julio's issue #432).** They upcase each name and
  call SEARCH, so a whole world costs thousands of calls. A self-test text asks about its own package with
  five symbols. tools/session.txt asks about the whole world once, where the functions are compiled.

## Arrays in kernel/lisp/builtin.c and lisp/boot.lisp

Issues #424 and #433 are about this part, and `DESIGN.md` has the decisions. A simple vector and a simple
string are objects of their own. Each other array is a structure of the type %ARRAY beside its elements.
Examples are an array with a fill pointer, an adjustable array, a bit array and a displaced array. An array
that does not have one dimension is also such a structure.

- **Change the `%array` slots in builtin.c and lisp/boot.lisp together.** builtin.c names the seven slots,
  and lisp/boot.lisp makes the structure. Also raise `FORMAT` in image.c.
- **A new C function that takes a vector or an array calls `lisp_array`.** It gives the storage, the place of
  the first element, the total and the fill pointer. It trusts no slot and cuts an array down to its storage,
  because Lisp can put anything into a structure.
- **There are four element kinds: T, CHARACTER, BIT, and NIL.** NIL is for an array that can hold nothing.
  The storage is a simple string for CHARACTER and a simple vector for the others. A bit vector keeps each bit
  as a fixnum.
- **A C function calls `lisp_plain` on a string first.** A string with a fill pointer, or a displaced
  string, becomes a simple string with only the characters that count. Without it, the function
  refuses such a string as no string.
- **The reader makes `#*` and `#nA` in C (`read_bits`, `read_array`, `lisp_make_array`).** The structure's
  type is the value of %ARRAY. C or lisp/boot.lisp makes that list, whichever comes first.
- **AREF with two arguments is a machine instruction.** It has a quick path for a simple vector. Another
  count of subscripts calls the C function.
- **UPGRADED-ARRAY-ELEMENT-TYPE knows BIT, CHARACTER, BASE-CHAR and STANDARD-CHAR by name.** It asks SUBTYPEP
  for other types. Before lisp/clos.lisp loads there is no SUBTYPEP, and each other type is T. So a self-test
  text names its element types with those four. lisp/boot.lisp exports those names, or a program's
  `'base-char` is another symbol than the file's.
- **Change the two lists of number types together.** `%number-type-p` in lisp/boot.lisp and `number-type-p`
  in lisp/clos.lisp hold the same list: FIXNUM, SINGLE-FLOAT, `(unsigned-byte 8)`. SUBTYPEP takes about 20
  microseconds, and MAKE-ARRAY asked it three times. An array of FIXNUMs took 57 microseconds, against 0.3 by
  name. tools/session.txt asks what each type upgrades to at each kernel.
- **The type algebra in lisp/clos.lisp has six kinds of array.** They are strings, general vectors and bit
  vectors, each simple or not. It knows a vector by its length and another array by its count of dimensions.
  A type with a length inside a shape, `(array t (2 3))`, is exact for TYPEP and a guess for SUBTYPEP.
- **The ANSI harness compares arrays as the suite's RT does (`same` in tools/ansi/rt.lisp).** It compares a
  vector by its elements up to the fill pointer. It compares another array by its dimensions and elements.

## tools/language.txt and the two SBCLs

- **Ask both SBCLs and the kernel, compiled and walked, before a form goes into tools/language.txt.** One
  SBCL is on the Mac and one is in CI's container. They answered three forms of UNION differently (issue
  #459), and each was right.
- **No form may come to a float that is too large for its kind.** The processor stops for an overflow on the
  Mac and on CI's runners. There SBCL signals a FLOATING-POINT-OVERFLOW. CI's container on a Mac is ARM Linux,
  where the processor does not stop, and SBCL answers with an infinity. `(sqrt (expt 10 100))` and `(expt 2.0
  (expt 2 70))` did. Put such a form in the evaluator's texts (kernel/lisp/lisp.c), where the answer is
  ClaraOS's own.
- **Do the same for what the Mac's SBCL 2.6.10 and the container's 2.6.0 answer differently.** The ratios
  found these:
  - A float divided by zero, `(/ 1/2 0.0)`. It does not stop the processor in the container either.
  - A float smaller than the normal ones. SBCL 2.6.0 reads `1e-45` as 0 and writes such a float another way.
  - A LOG or a power that is a double float. Its last digit comes from the C library, and `(log 1/3 2d0)`
    differs.
  - `0/0`, which SBCL 2.6.0 reads as 0. Also `(/ 0 1/2 0)`, which is 0 there.
  - `(float 33554435/2)`, which SBCL 2.6.0 rounds the wrong way.
- **An answer has one line for each value.** A string with a line break in it takes two lines.
- **tools/language.txt is a transcript like tools/format.txt.** It is typed at a kernel after
  tools/format.txt, and SBCL answers it in the host tests (lisp/host/tests.lisp, "The language, where SBCL is
  the second opinion").
- **Put a form there only when SBCL prints its answer the same way, to the character.** A form that both
  sides refuse is also good. Forms that the two print differently go into an evaluator text or a session.
  Examples are the order of a table's keys, a pathname, and the value of PROCLAIM.
- **The forms run in order in one world, on both sides.** A structure that one form defines is there for the
  next.
- **A form that makes a package deletes it before the form ends.** The host tests ask SBCL for a form more
  than once. Delete the package that uses another first. No form counts on a package of an earlier form.
- **Undo a DECLAIM.** A form with DECLAIM changes SBCL for the rest of the run. The tests bind SBCL's policy
  around the file. A new kind of declaration there needs the same care.
- **To add a form, type it and its expected answer.** The host tests and the boot say what each side answers.

## Strings: the ends of a string and kinds of character

Julio's issues #197 and #334 are about this part, and `DESIGN.md` has the decisions.

- **STRING-TRIM and its two relations are one function, `%trim`.** It is in lisp/boot.lisp under
  "Characters, strings and vectors". SBCL's functions are the second opinion. The host tests read the file
  from the line `(defun %trim ` to the empty line after `(defun string-right-trim ` into their own package.
  They give both sides the same 5,000 random calls (lisp/host/tests.lisp, "The ends of a string").
- **Keep the four definitions together.** Put no empty line among the last three. A substrate function that
  `%trim` comes to call gets a stand-in there, as `%substring` has.
- **The evaluator's texts trim short strings.** A call of FIND costs some forty collections in the GC stress
  boot.
- **Check a change to the character predicates against SBCL by hand.** SBCL cannot answer them at each run.
  They are in C (kernel/lisp/builtin.c, `CHARACTER_PREDICATE` and the two for digits). Build the evaluator as
  a program (`make sanitize` builds one). Compare it with SBCL for each ASCII character and each radix, as
  ROADMAP.md says. The evaluator's texts have the edges: the characters beside the letters and beside the
  digits.
- **`capital` and `small` have no table.** They ask `lower` and `upper`, which fold through
  `kernel/lisp/characters.h` beyond ASCII (issue #205). ALPHA-CHAR-P and ALPHANUMERICP ask `is_letter`
  instead, not `capital` and `small` (issue #382), because a letter need have no case. DIGIT-CHAR-P does
  not use `capital` or `small` either, but it is no longer an ASCII-only digit: `digit_value` also takes a
  decimal digit of another script, for a radix up to 10.

## Strings: comparisons in `compare_strings`

Julio's issue #232 is about this part, and `DESIGN.md` has the decisions.

- **STRING= and its eleven relations are one C routine, `compare_strings` in kernel/lisp/builtin.c.** Each of
  the twelve is a line of `COMPARISON`. The line says which outcomes are a yes (`LESS`, `SAME`, `MORE`). It
  says whether a capital and its small letter are one character (`FOLD`). It says whether the answer is T or
  the place where the strings differ (`TRUTH`).
- **Their rows of `lisp_primitives` take two arguments or more (`LISP_MANY`).** The routine reads the keywords
  itself, after the two strings. A call with two strings looks at no keyword.
- **Keep three error texts in step.** The routine uses the words of the evaluator for a Lisp function. It
  uses the words of `%part-end` for a part.
- **Check a change against SBCL by hand.** SBCL cannot answer at each run. Build `make build/ansi/clara`, the
  program that answers forms, and compare it with SBCL on random forms, as ROADMAP.md says. Plant mistakes and
  see that the evaluator's texts find them.
- **Know what the evaluator's texts hold.** They have one form for each outcome of each function. They have
  the six characters between the two ASCII alphabets, where a comparison by small letter and by capital
  differ. They have an index from the start of the string, not of the part.
- **The six with a word for a name fold with `lower`.** When you teach `lower` and `upper` more letters
  (issue #205), you also teach these.

## Strings: case

- **The six case functions on a string are Lisp (lisp/boot.lisp, `%recase`).** This is so since issue #551,
  0.0.190. The two C functions are `%string-upcase` and `%string-downcase`, for a call that names no part.
- **A self-test text that needs a C function to fail inside a Lisp function uses CHAR-UPCASE.** See
  `CALLS_NAMED` in kernel/lisp/lisp.c. STRING-UPCASE now fails two functions further down.

## Characters

- **The character comparisons, CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR are in C (builtin.c).**
  `compare_characters` is one loop for the twelve comparisons.
- **Add a character name once, in `lisp_character_names` (read.c).** CHAR-NAME, NAME-CHAR, the reader and the
  printer use this table. The 94 graphic ASCII characters have their Unicode names since 0.0.268
  (`lisp_graphic_names`, issue #642). The ANSI suite makes test names from CHAR-NAME, and they must be the
  names that SBCL makes.

## Vectors of element type NIL

- **A vector of element type NIL is a string since 0.0.248 (issue #613).** Its storage is a string of NUL
  characters (`string_of_nothing`, kernel/lisp/builtin.c). STRINGP, TYPEP, TYPE-OF, the printer and the
  string functions know it as a string.
- **In the canonical form of lisp/clos.lisp, STRING and SIMPLE-STRING are an OR.** The OR is of the characters
  and `no-element`. BASE-STRING is the characters only.
- **A write is an error, and so is a read of an element.** CHAR refuses such a vector (`no_characters`). A
  read with AREF, ROW-MAJOR-AREF or ELT is a TYPE-ERROR since 0.0.279 (`nothing_to_read`, issue #630). The
  functions that read the whole string, and the printer, read the storage.
- **An error text must not show such a vector.** The printer writes its NUL characters, and the boot log
  becomes a binary file. Then tools/boottest.sh stops with `file: unbound variable`, because its `grep`
  answers "Binary file".

## Hash tables

Julio's issues #200, #284 to #288, #290 to #293 and #295 came from a small language model. `DESIGN.md` has
the decisions. Other sections have their rules too: tools/language.txt, LOOP, the evaluator's texts,
DEFSTRUCT, FORMAT directives for floats, Pathnames, and MAP under the sequence host tests.

- **A hash table is a structure of three slots, of the type HASH-TABLE.** C knows it by that type name
  (kernel/lisp/builtin.c, `hash_table`) and asks for the slots by count (`HASH_SLOTS`). lisp/boot.lisp makes
  it. Both files name the order of the slots, so change both together. A fourth slot needs the change in C.
  The collector and the image know nothing of it.
- **HASH-TABLE-SIZE is twice the places (issue #425, 0.0.196).**
- **The EQ and EQL hash of a key is its address.** Nothing in the heap moves, and an image loads back to its
  addresses. A moving collector, or an image that loads to another place, must rebuild each
  table.
- **Teach `hash` what you teach `equalp`.** The EQUAL and EQUALP hash (`hash`) must be the same for two keys
  that the test takes as one. It looks at a number's value, at letters without their case, and at only the
  first elements of a list, which is allowed.

## LOOP in lisp/loop.lisp

- **LOOP with keywords is in lisp/loop.lisp, which loads after lisp/format.lisp.** The files before it in
  `world` (kernel/lisp/lisp.c), and lisp/boot.lisp, use only the plain LOOP, DO, DOLIST and DOTIMES. They
  also use only the five FORMAT directives. A keyword loop there is an error at the boot, so you see it.
- **lisp/loop.lisp loads under SBCL and uses only what loads there.** Its own loops are plain.
- **A new clause goes into four places.** Put it into `expand` and what it calls. Put it into the comment at
  the top of the file and into the manual's table. Give it forms in tools/language.txt. There SBCL's LOOP
  answers them, and so does the expansion of lisp/loop.lisp, run by SBCL.
- **LOOP refuses an impossible loop through `refuse`.** This signals a PROGRAM-ERROR when it expands the loop
  (issue #596), not a plain ERROR. An entry of tools/language.txt that starts with `error: LOOP ` has the
  text. The file in SBCL must give the same text, character by character.
- **The TAGBODY tags are symbols of CLARA.LOOP.** LOOP-FINISH in lisp/boot.lisp is a GO to one of them, `end`.
- **The clause for package symbols calls only what SBCL has.** This is `for-symbols` (issue #422). The host
  tests run each entry of tools/language.txt through lisp/loop.lisp under SBCL. A text of `compilations`
  cannot test LOOP, which loads later.

## The evaluator's texts

- **The evaluator's texts (kernel/lisp/lisp.c) run first, in a world with only lisp/boot.lisp.** There is no
  TYPEP and no object system. There is no FORMAT beyond the five directives, and no keyword LOOP. A text for
  these pieces keeps to that. This is why the DEFSTRUCT print options and each loop are in tools/language.txt.

## DEFSTRUCT

- **DEFSTRUCT keeps a type's parts on the property list of its name (`%STRUCTURE`, `%SLOTS`, `%INCLUDES`).**
  Four places walk `%INCLUDES`. They are `%structure-p` in C (`included`), the printer's look for a structure
  writer (kernel/lisp/print.c), `implied-class` in lisp/clos.lisp, and DEFSTRUCT.
- **Refuse an option that is not done by its name.** Do not pass over it.
- **A structure with a `:type` has none of the three properties.** It is a list or a vector. Its layout is
  under `%TYPED`, and only DEFSTRUCT reads it.
- **A DEFSTRUCT constructor binds a slot under the slot's own name.** Only a name that CLARA:VARIABLE-KIND
  calls constant or special gets a new symbol. One for each slot cost the GC stress boot 2,260 collections
  for lisp/boot.lisp alone (#421).
- **A typed slot is checked at the constructor and the writer, not the reader (issue #420).** A slot with a
  `:type` other than T signals a TYPE-ERROR for a wrong value, once lisp/clos.lisp has loaded TYPEP. A
  structure that the system defines before then holds no check, or the build does not come up. An untyped
  slot costs nothing.
- **A BOA constructor leaves an `&aux` slot with no value form unset (issue #420).** A bare `&aux` variable
  with no `(name form)` is not set, not defaulted and not type-checked by the constructor (`%aux-unset`,
  lisp/boot.lisp). An `&optional` or `&key` slot with no value still takes the slot's default, which is
  checked, and the slot writer always checks. `tools/resumed.txt` shows `make-boa-aux`. A kernel-only check:
  DEFSTRUCT under SBCL is SBCL's own.

## FORMAT directives for floats

- **`~F`, `~E`, `~G` and `~$` are SBCL's functions, step for step.** They are in lisp/format.lisp, "Numbers
  with a fraction", after SBCL's `src/code/target-format.lisp` and the FLONUM-TO-STRING of its `print.lisp`.
  They use the digits of CLARA:FLOAT-TO-DIGITS. That is SBCL's FLONUM-TO-DIGITS in C (`lisp_float_digits` in
  kernel/lisp/float.c), the printer's routine with a place to stop at.
- **The host tests check the Lisp, not the C.** Under SBCL the stand-in for CLARA:FLOAT-TO-DIGITS is SBCL's
  own (lisp/host/clara.lisp). The tests use the forms of tools/format.txt and random control strings
  (`any-float` and `float-parameters`).
- **Check a change to `lisp_float_digits` by hand.** Build the program that answers forms. Give it and SBCL's
  function the same floats and places, with the denormals and four hundred places among them, as ROADMAP.md
  says. The printer gets its digits from the same routine with no place, so a mistake shows in each printed
  float.

## Pathnames

- **A file name is a pathname as well as a string since 0.0.177.** MERGE-PATHNAMES and TRUENAME give
  pathnames, and NAMESTRING gives the string. See the "Pathnames" rules in files.md.

## Packages: deletion

- **DELETE-PACKAGE takes a package out of the lookup list.** Its symbols and their contents go when nothing
  points to them. It refuses the five packages that the substrate holds in `lisp_roots`, and a package that
  another package uses.
- **A deleted package is still a package.** A variable that holds one can ask about it. From 0.0.238 it has no
  name and no nicknames. PACKAGE-NAME gives NIL, and a program can use that as the sign.
- **The symbols whose home it was have no home package (`lisp_disown`, symbol.c).** The printer writes
  `#<PACKAGE (deleted)>`.
- **Since 0.0.332 (issue #622), `live` (builtin.c) signals the PACKAGE-ERROR.** It does so for the functions
  that change a package or find a name in it. A function that only reads a package answers as for an empty
  one. A text or an entry that asks FIND-SYMBOL of a deleted package gets the error.
- **The reader reads no name into a deleted `*package*` (read.c).** The thread gets a READER-ERROR, and the
  reader sets the variable to COMMON-LISP-USER.

## Packages: MAKE-PACKAGE, DELETE-PACKAGE and DEFPACKAGE

- **MAKE-PACKAGE and DELETE-PACKAGE are Lisp in lisp/boot.lisp.** They call the primitives `%make-package` and
  `%delete-package`. Each gives a CONTINUE restart with its PACKAGE-ERROR (issue #605). DEFPACKAGE gives one
  for a missing symbol (`%symbol-in`). Each CONTINUE does what SBCL does, and tools/language.txt has the
  answers.
- **A restart in lisp/boot.lisp gets its condition type from the substrate.** Use `%package-error-p`, which is
  `%of-type` of `%condition-type`. Do not call TYPEP, which comes with lisp/clos.lisp. The self-test texts run
  before that file loads.
- **`:test` in RESTART-CASE takes the name of a function, not `#'name`.**
- **DEFPACKAGE checks all its options before it makes the package (`%defpackage`, `%apart`).** It looks up
  the names in other packages first. An error there is a PROGRAM-ERROR (`%wrong-package`, issue #603).

## Packages: USE-PACKAGE, IMPORT, EXPORT and conflicts

- **USE-PACKAGE refuses a conflict before it changes anything (`use-package`, `unuse-package`, builtin.c).** A
  package uses another after it is made. USE-PACKAGE refuses a package that offers a name that the using
  package has for another symbol. It takes a list one package at a time, and refuses KEYWORD.
- **A name conflict is a `clara:name-conflict` since 0.0.285 (issue #532).** The C functions are
  `%USE-PACKAGE`, `%IMPORT` and `%UNINTERN`. USE-PACKAGE, IMPORT and UNINTERN of lisp/boot.lisp call them in a
  RESTART-CASE with the restart `clara:resolve-conflict`.
- **Put the two names in the export list of lisp/host/clara.lisp too.** The condition is defined in the CLARA
  part of lisp/boot.lisp. The host tests compare the two export lists.
- **A package problem is a PACKAGE-ERROR.** The ANSI suite handles it by name. From Lisp use `%package` in
  lisp/boot.lisp. From C use `lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package, ...)`.
- **The functions that change a package's symbols are in C.** They are `p_import`, `p_shadow`,
  `p_shadowing_import`, `p_unexport` and `p_unintern` in builtin.c. They use `lisp_import`, `lisp_unintern`,
  `lisp_unexport` and `lisp_intern_own` in symbol.c. The read-only functions are Lisp in lisp/boot.lisp, over
  `%PACKAGE-PART`.
- **A package keeps its shadowing symbols in `shadowing`, which the image holds.** `shadows` asks. A check for
  two symbols of one name passes over a symbol on that list. IMPORT and UNINTERN refuse such a pair before
  they change anything.
- **A new function that adds or removes a symbol asks `may_lose` and `may_take` first.** `may_lose` keeps the
  symbols of COMMON-LISP, CLARA and CLARA.UNSAFE. `may_take` keeps a stranger out of KEYWORD.
- **EXPORT looks at the packages that use the package (issue #534, 0.0.310).** It checks each symbol of a list
  before it exports one. So a refused list changes nothing.
- **The files of the world must make no conflict.** lisp/clos.lisp exports names from COMMON-LISP after the
  world loads other files. A file before lisp/clos.lisp must not use one of those names, also not for a
  variable. lisp/compiler.lisp had `number` and `keyword`. The kernel stops with the conflict when a file
  does.

## Symbols: MAKUNBOUND

- **MAKUNBOUND is in C beside BOUNDP (kernel/lisp/builtin.c, issue #554).** Type `(makunbound 'name)` at a
  prompt. It takes the DEFVAR and the DEFPARAMETER of that name out of /home/defined.lisp (`taken-back`,
  lisp/system.lisp). `(fmakunbound 'name)` takes a DEFUN out in the same way.
