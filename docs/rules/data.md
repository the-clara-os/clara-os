# Rules: Data

This file has the rules for work on this part of ClaraOS: lists, sequences, strings, characters, arrays, bit vectors, hash tables, symbols, Lisp packages (DEFPACKAGE, IMPORT), LOOP.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Data" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- Sequences (lisp/boot.lisp, "Sequences"; Julio's issues #82, #83 and
  #84; DESIGN.md has what was decided). What takes a sequence takes a
  list, a string or a vector and has both ways written out: a list is
  walked, a string or a vector is read by its places with AREF, and
  anything else is refused in the function's own name (`%by-kind`).
  FIND, POSITION and COUNT, each with its -IF and its -IF-NOT, are one
  function, `%seek`, which is told what is asked for and whether an
  element passes when the test says yes or when it says no; the test is
  a macro in its loops (`%passes`), which calls nothing but what it was
  given, not EQ and not NOT either. What makes a sequence makes one of
  the kind it was given (`%like`), and SORT and NREVERSE change a string
  or a vector where it is. What takes elements out or puts others in
  their place looks at the sequence by its places, a list copied into a
  vector first, and marks what goes (`%without-some` for REMOVE and
  DELETE, `%substitute`, `%once` for the duplicates, `%kept`; issue
  #332): a part has to be there for those, in a list too. A REMOVE or
  a DELETE of the whole sequence with no :COUNT, which is what the
  files of the world call, goes through it once and makes no vector
  of a list (`%without`): a call of REMOVE on a list costs a twentieth
  more than before the keywords, and with a vector for every list each
  DEFSTRUCT was 90 collections more in the boot that collects. DELETE and
  DELETE-DUPLICATES leave what they are given alone; NSUBSTITUTE, FILL
  and REPLACE change it where it is.
  Every function on sequences refuses what is no sequence with a
  TYPE-ERROR in its own name. Call `%none` for that: `%by-kind` and
  `%sequence` do, and since issue #473 so do `%seek`, `%vector-of`,
  `%map` and SUBSEQ. A wrong `:start` or `:end` is still a plain error
  (issue #488).
  Make a TYPE-ERROR that has words with `%type-error`, here and
  wherever this file refuses an argument. Don't write `(error
  'simple-type-error ...)`: MAKE-CONDITION looks through the slots of
  the type for every argument. In the GC stress boot that costs some
  470 collections for each refusal that a text of the self-test asks
  for, and `%type-error` costs a twentieth of that. One place, `%kind`,
  says which types name a kind of sequence for MAKE-SEQUENCE, MERGE, MAP
  and CONCATENATE; a size of NIL asks it about the type alone, before
  the size is known, which is how MAP refuses a type before it calls
  its function.
  `%kind` knows the names by sight. For each other type it asks
  `%kind-asked` (lisp/clos.lisp), after that file loads (issues #501
  and #614, since 0.0.252). SUBTYPEP says which kind the type is
  (`sequence-kind`). A type with two kinds of vector is a TYPE-ERROR
  (`several-kinds-p`), and COERCE asks the same function. Do not add a
  name to `%kind` for a type that SUBTYPEP knows.
  A list is never asked for its length where a
  walk will do: that it has not got a part shows when the walk comes to
  its end first, so `%part-end`, which measures, is for strings and
  vectors. SBCL never loads this file and is the second opinion on
  these functions all the same: the host tests read the part of the
  file from the line `;;; Sequences` to the line `;;; Numbers`, and
  SUBSEQ, into a package where the names are other symbols, and give
  both the same 30,000 calls that chance makes (lisp/host/tests.lisp,
  "Sequences"). So a function on sequences belongs in that part of the
  file; a new one goes into the `:shadow` list there and into
  `call-at-random`, the test says how many functions were asked
  (`(check 45 (length asked))`), and a function of the substrate that
  the part calls gets a stand-in beside the five that are there;
  `%type-error`, which is this file's own from before that part, has
  one too. What
  DELETE and DELETE-DUPLICATES give is held against SBCL's, and not
  what they leave of their argument. What the
  functions refuse and SBCL takes is left out of what chance makes, and
  what an error says is not compared: the evaluator's texts have the
  words, and one form or two for each function on a list and on a
  vector, with SBCL's answers. Those texts are few on purpose. The boot
  that collects at every safe point has the evaluator walk boot.lisp,
  where every call, of a function in C too, and every turn of a loop is
  a collection, some seven for an element of a sequence, and every
  collection there goes through the whole of boot.lisp, so that a
  tenth more of the file is a tenth more for each of them. Time that
  boot on main's build and on the branch's after a change to this file
  (`NO_HVF=1`, where CI is: the Mac's own processor hides it), and
  when it is slower, see first which part of the boot it is, with the
  lines of an accelerated boot stamped as they arrive: the evaluator's
  pass is from the heap's line to "a collection at every safe point".
  With issue #332 the file's heap grew by a seventh, 671 KiB for 586,
  and that pass took a fifth more for a twenty-eighth more
  collections, while the session that is typed afterwards took what it
  did: what a collection costs there, and not how many there are. The
  count is the second thing to look at, the collections of each text
  on both builds (the program of `make sanitize` with a line in
  `eval_texts` that writes how many a text took). There the same
  change had a REMOVE that made a vector of every list and a refusal
  that made its condition the long way, 6,500 collections in texts
  that were there before, and taking them out was worth a hundredth of
  the boot.
- Lists (lisp/boot.lisp, "Lists"; issue #459; DESIGN.md has what I
  decided). Every function of the standard's chapter on conses is there
  but LIST-LENGTH (#428, there since 0.0.198). Keep these in mind when you change that part:
  - The host tests read it into a package of their own and give each
    function and SBCL's the same 30,000 calls that chance makes. A new
    function there needs a call in `list-call-at-random`
    (lisp/host/tests.lisp), and the check at the end counts the
    functions: 72.
  - The part borrows `%passes`, `%test` and `%size` from Sequences and
    `%known` and `%place` from Places. The host tests read those five by
    name, and make `%local-in` themselves. Tell them when the part needs
    another.
  - A set function's answer is held as a set, because Common Lisp
    promises no order. Give chance only tests that are equivalences
    there (EQL, EQUAL, `=`).
  - `(butlast '(1 2 . 3) 0)` is `(1 2)` here and `(1 2 . 3)` in SBCL.
    Chance never asks for it.
  - A tree function walks along the CDRs in a loop and calls itself only
    for a CAR. tools/session.txt hands each a list of 20,000 elements.
  - MEMBER and ASSOC keep loops of their own. The system calls them
    often, and a call costs a collection in the GC stress boot's first
    pass.
- APROPOS and APROPOS-LIST (lisp/boot.lisp; Julio's issue #432) are
  Lisp: they upcase every name and call SEARCH. That is thousands of
  calls for a whole world, so a text of the self-test asks about a
  package of its own with five symbols. tools/session.txt asks about
  the whole world once, where the functions are compiled.
- Arrays (kernel/lisp/builtin.c, lisp/boot.lisp, "Arrays"; issues #424
  and #433; DESIGN.md has what I decided). A simple vector and a simple
  string are objects of their own. Every other array is a structure of
  the type %ARRAY beside its elements: one with a fill pointer, one that
  can grow, one of bits, one with more or fewer dimensions than one, one
  that is displaced.
  - builtin.c names the seven slots, and lisp/boot.lisp makes the
    structure (`%array`). Change both together, and raise `FORMAT` in
    image.c.
  - C reads every array through `lisp_array`, which gives the storage,
    the first element's place, the total and the fill pointer. It trusts
    no slot: Lisp can put anything into a structure, so it cuts an array
    down to what its storage has. A new function in C that takes a
    vector or an array calls it.
  - There are four kinds of element: T, CHARACTER, BIT, and NIL for an
    array that can hold nothing. The storage is a simple string for
    CHARACTER and a simple vector for the others. A vector of bits keeps
    each bit as a fixnum.
  - A function in C that takes a string calls `lisp_plain` on its
    argument first. A string with a fill pointer, or a displaced one,
    becomes a simple string with the characters that count. Without it
    the function refuses such a string as no string at all.
  - The reader makes `#*` and `#nA` in C (`read_bits`, `read_array`,
    `lisp_make_array`). The type of the structure is the value of
    %ARRAY, and whichever of C and lisp/boot.lisp comes first makes that
    list.
  - AREF with two arguments is the machine's instruction, with a quick
    path for a simple vector. Any other count of subscripts is a call
    of the function in C.
  - UPGRADED-ARRAY-ELEMENT-TYPE knows BIT, CHARACTER, BASE-CHAR and
    STANDARD-CHAR by name and asks SUBTYPEP for anything else. Before
    lisp/clos.lisp is loaded there is no SUBTYPEP, and any other type is
    T: a text of the self-test names its element types by those four.
    lisp/boot.lisp exports those names, or a program's `'base-char`
    would be another symbol than the file's.
  - The commonest types of numbers are known by name too
    (`%number-type-p` in lisp/boot.lisp, `number-type-p` in
    lisp/clos.lisp, which hold the same list): FIXNUM, SINGLE-FLOAT,
    `(unsigned-byte 8)`. SUBTYPEP takes about 20 microseconds, and
    MAKE-ARRAY asked it three times: 57 microseconds for an array of
    FIXNUMs, against 0.3 by name. tools/session.txt asks what each
    upgrades to at every kernel. Change the two lists together.
  - The type algebra in lisp/clos.lisp has six kinds of array: strings,
    vectors of anything and vectors of bits, each simple or not. It
    knows a vector by its length and any other array by its number of
    dimensions. A type that names a length inside a shape, `(array t (2
    3))`, is exact for TYPEP and a guess for SUBTYPEP.
  - The ANSI harness compares arrays as the suite's own RT does (`same`
    in tools/ansi/rt.lisp): a vector by its elements up to the fill
    pointer, any other array by its dimensions and its elements.
  - Ask both SBCLs before a form goes into tools/language.txt: the one
    on the Mac and the one in CI's container. They answered three forms
    of UNION differently (issue #459), and each was right.
  - No form of tools/language.txt may come to a float that is too large
    for its kind. SBCL signals a FLOATING-POINT-OVERFLOW where the
    processor stops for one, on the Mac and on CI's runners. CI's
    container on a Mac is ARM Linux, where the processor does not stop,
    and SBCL answers with an infinity: `(sqrt (expt 10 100))` and `(expt
    2.0 (expt 2 70))` did. Such a form goes into the evaluator's texts
    (kernel/lisp/lisp.c), where the answer is this Lisp's own.
  - The same goes for what the two SBCLs answer differently, the Mac's
    2.6.10 and the container's 2.6.0. I found these with the ratios:
    - a float divided by zero, `(/ 1/2 0.0)`, which does not stop the
      processor there either;
    - a float smaller than the usual ones: SBCL 2.6.0 reads `1e-45` as 0
      and writes such a float another way;
    - a LOG or a power that is a double float, whose last digit is the C
      library's: `(log 1/3 2d0)` differs between the two;
    - `0/0`, which SBCL 2.6.0 reads as 0, and `(/ 0 1/2 0)`, which is 0
      there;
    - `(float 33554435/2)`, which SBCL 2.6.0 rounds the wrong way.
    Ask both SBCLs for a new entry before it goes in, and the kernel
    compiled and walked. An entry's answer has one line for each value,
    and a string with a line break in it has two.
- The ends of a string, and what kind of character a character is
  (Julio's issues #197 and #334; DESIGN.md has what was decided).
  STRING-TRIM and its two relations are one function, `%trim`, in
  lisp/boot.lisp under "Characters, strings and vectors", and SBCL's own
  are the second opinion on them as on the sequences: the host tests
  read the file from the line `(defun %trim ` to the empty line after
  `(defun string-right-trim ` into a package of their own and give both
  sides the same 5,000 calls that chance makes (lisp/host/tests.lisp,
  "The ends of a string"). So the four definitions stay together, with
  no empty line among the last three, and a function of the substrate
  that `%trim` comes to call gets a stand-in there, as `%substring` has.
  A call of FIND is some forty collections in the boot that collects,
  which is why the evaluator's texts trim short strings. The functions
  that say what kind of character a character is are in C
  (kernel/lisp/builtin.c, `CHARACTER_PREDICATE` and the two for digits),
  where SBCL cannot be asked at every run: after a change there, build
  the evaluator as a program (`make sanitize` builds one) and hold it
  against SBCL for every character of ASCII and every radix, as
  ROADMAP.md says it was done. The evaluator's texts have the edges, the
  characters that stand beside the letters and beside the digits.
  `capital` and `small` ask `lower` and `upper`, the two functions that
  change a letter's case, and have no table of their own: whoever
  teaches those two more letters (issue #205) has taught the five
  predicates that ask about letters as well, and the text that says that
  a letter beyond ASCII is none changes with it. DIGIT-CHAR-P does not
  go by them: a digit is one of ASCII's, whatever the letters are.
- The comparisons of strings (Julio's issue #232; DESIGN.md has what was
  decided). STRING= and its eleven relations are one routine in C,
  `compare_strings` in kernel/lisp/builtin.c, and each of the twelve is a
  line of `COMPARISON` that says which outcomes are a yes (`LESS`, `SAME`,
  `MORE`), whether a capital and its small letter are one character
  (`FOLD`), and whether the answer is T or the place where the strings
  differ (`TRUTH`). The routine reads the keywords itself, from the
  arguments after the two strings, so a row of `lisp_primitives` for one
  of them takes two arguments or more (`LISP_MANY`), and a call with two
  strings looks at no keyword. What it refuses it refuses in the words
  that the evaluator has for a function in Lisp and that `%part-end` has
  for a part: keep the three in step. SBCL cannot be asked at every run:
  after a change there, build the program that answers forms
  (`make build/ansi/clara`) and hold it against SBCL with forms that
  chance writes, as ROADMAP.md says it was done, and plant mistakes for
  the evaluator's texts to notice. Those texts have one form for each
  outcome of each function, the six characters between ASCII's two
  alphabets, which is where going by the small letter and going by the
  capital differ, and an index that is counted from the start of the
  string and not of the part. The six with a word for a name fold with
  `lower`: whoever teaches `lower` and `upper` more letters (issue #205)
  has taught these as well.
- What a small language model asked for (Julio's issues #200, #284 to
  #288, #290 to #293 and #295; DESIGN.md has what was decided). Eleven
  pieces of the language, and what holds for whoever changes one:
  - A hash table is a structure that C knows by the name of its type,
    HASH-TABLE (kernel/lisp/builtin.c, `hash_table`), and lisp/boot.lisp
    makes it. Both files name the order of its slots, so change both
    together. The collector and the image know nothing of it. An array
    that is no simple vector or string is such a structure too, and has
    a rule of its own below (Arrays). The number of a key for EQ and
    EQL is where the object lies, which holds because nothing in the
    heap moves and an image is read back to its addresses: a collector
    that moves objects, or an image that is read to another place, has
    to make every table's places again.
  - The number of a key for EQUAL and EQUALP (`hash`) has to be the same
    for two keys that the test takes for one, so whatever `equalp` in
    that file is taught, `hash` is taught too: it looks at a number's
    worth, at letters without their case, and at no more of a list
    than its first elements, which is allowed.
  - LOOP with a word among its forms is lisp/loop.lisp's, loaded after
    lisp/format.lisp. The files before it in `world` (kernel/lisp/lisp.c),
    and lisp/boot.lisp itself, keep to the plain LOOP, DO, DOLIST and
    DOTIMES, as they keep to the five directives of FORMAT; a loop with
    keywords there is an error at the boot, which is how it is
    noticed. The file loads under SBCL and uses only what loads there;
    its own loops are plain. A new clause goes into `expand` and what
    it calls, into the comment at the top of the file, into the
    manual's table, and gets forms in tools/language.txt, where SBCL's
    LOOP answers them and so does what the file makes of them, run by
    SBCL. LOOP rejects a loop that is not possible through `refuse`,
    with a PROGRAM-ERROR when it expands the loop (issue #596), and not
    with a plain ERROR. An entry of tools/language.txt that starts with
    `error: LOOP ` has the text, and the file in SBCL must give the same
    text, character by character. The tags of the TAGBODY are symbols of
    CLARA.LOOP, and
    LOOP-FINISH in lisp/boot.lisp is a GO to one of them, `end`.
  - tools/language.txt is a transcript like tools/format.txt, typed at a
    kernel after it and answered by SBCL in the host tests
    (lisp/host/tests.lisp, "The language, where SBCL is the second
    opinion"). A form there is one whose answer SBCL prints the same
    way, to the character, or refuses where the kernel refuses; what
    the two put differently is not for that file (the order of a
    table's keys, a pathname, the value of PROCLAIM), and goes into a
    text of the evaluator or a session. Its forms run one after the
    other in one world, on both sides, so a structure that one form
    defines is there for the next. The host tests ask SBCL for a form
    more than once, so a form that makes a package deletes it before it
    ends, the package that uses another first, and no form counts on a
    package of the form before it. A form with DECLAIM changes SBCL
    itself for the rest of the run unless it is undone: the tests bind
    SBCL's policy around the file, and a new kind of declaration there
    wants the same care. A new form: type it and what should come
    back, and the host tests and the boot say what each side answers.
  - The evaluator's texts (kernel/lisp/lisp.c) run first in a world that
    has lisp/boot.lisp and nothing else: no TYPEP, no object system, no
    FORMAT beyond the five and no LOOP with keywords. A text for one of
    these pieces keeps to that, which is why the print options of
    DEFSTRUCT and every loop are in tools/language.txt.
  - DEFSTRUCT keeps what a type is made of on the property list of its
    name (`%STRUCTURE`, `%SLOTS`, `%INCLUDES`), and four places walk
    `%INCLUDES`: `%structure-p` in C (`included`), the printer's look
    for what writes a structure (kernel/lisp/print.c), `implied-class`
    in lisp/clos.lisp, and DEFSTRUCT itself. An option that is not
    done is refused by its name, not passed over. A structure with a
    `:type` is a list or a vector and has none of the three: its
    layout is under `%TYPED`, and no place but DEFSTRUCT reads it.
  - A constructor of DEFSTRUCT binds a slot under the slot's own
    name. Only a name that CLARA:VARIABLE-KIND calls a constant or
    special gets a new symbol: one for every slot cost the GC stress
    boot 2,260 collections for lisp/boot.lisp alone (#421).
  - MAP, MAP-INTO and REDUCE stand in the part of lisp/boot.lisp that is
    headed Sequences, which the host tests read into a package of
    their own and hold against SBCL's with calls that chance writes: a
    function of the substrate that one of them comes to call gets a
    stand-in there (lisp/host/tests.lisp, "Sequences"), and a new
    keyword gets its chances in `call-at-random`.
  - `~F`, `~E`, `~G` and `~$` are SBCL's functions, step for step
    (lisp/format.lisp, "Numbers with a fraction", after SBCL's
    `src/code/target-format.lisp` and the FLONUM-TO-STRING of its
    `print.lisp`), on the digits that CLARA:FLOAT-TO-DIGITS gives,
    which is SBCL's FLONUM-TO-DIGITS in C (`lisp_float_digits` in
    kernel/lisp/float.c, the printer's own routine with a place to stop
    at). Under SBCL the stand-in for that function is SBCL's
    (lisp/host/clara.lisp), so the host tests hold the Lisp against
    SBCL at every run, with the forms of tools/format.txt and with
    control strings that chance writes (`any-float` and
    `float-parameters`), and they do not hold the C: after a change to
    `lisp_float_digits`, build the program that answers forms and give
    it and SBCL's function the same floats and places, the denormals
    and four hundred places among them, as ROADMAP.md says it was
    done. The printer's digits come from the same routine with no
    place, so a mistake there shows in every float that is printed.
  - Since 0.0.177 a file's name is a pathname as well as a string
    ("Pathnames", below): MERGE-PATHNAMES and TRUENAME give pathnames,
    and NAMESTRING gives the string.
- A deleted package (issue #622, 0.0.332). `live` (builtin.c) signals
  the PACKAGE-ERROR for the functions that change a package or find a
  name in it. A function that only reads a package answers as for an
  empty one. The reader refuses to read a name into a deleted
  `*package*` and sets the variable to COMMON-LISP-USER (read.c). A
  text or an entry that asks FIND-SYMBOL of a deleted package gets the
  error.
- A wrong `:start` or `:end` is a TYPE-ERROR since 0.0.225 (issue
  #488). A function in Lisp that refuses a bound calls `%no-part`, or
  `%wrong-bound` when it has words of its own (lisp/boot.lisp); one in
  C calls `no_part` (kernel/lisp/builtin.c). Never `error` or
  `lisp_fail` for a bound. The datum is the bound that is wrong and
  the type the integers it could have been.
- A vector of the element type NIL is a string since 0.0.248 (issue
  #613). Its storage is a string of NUL characters (`string_of_nothing`,
  kernel/lisp/builtin.c). STRINGP, TYPEP, TYPE-OF, the printer and the
  string functions know it as a string. In the canonical form of
  lisp/clos.lisp, STRING and SIMPLE-STRING are an OR of the characters
  and `no-element`. BASE-STRING is the characters only. A write is an
  error, and CHAR refuses such a vector (`no_characters`). A read of
  an element with AREF, ROW-MAJOR-AREF or ELT is a TYPE-ERROR since
  0.0.279 (`nothing_to_read`, issue #630). The functions that read all
  of a string, and the printer, read the storage.
  - The text of an error must not show such a vector. The printer
    writes its NUL characters, and the log of the boot becomes a binary
    file. tools/boottest.sh then stops with `file: unbound variable`,
    because its `grep` answers "Binary file".
- A package can be deleted (`delete-package`): it leaves the list that
  names are looked up in, and its symbols and what they hold go when
  nothing points to them any more. The five that the substrate holds in
  `lisp_roots` are refused, and so is one that another package uses. An
  object of a deleted package is still a package, so whatever has one in a
  variable can ask about it. It has
  no name and no nicknames from 0.0.238. PACKAGE-NAME gives NIL, and a
  program can use that as the indication. The symbols that had their
  home there have no home package (`lisp_disown`, symbol.c), and the
  printer writes `#<PACKAGE (deleted)>`. From 0.0.332 (issue #622), the
  functions that change a package or find a name in it refuse it, and
  the reader reads no name into it: a thread whose `*package*` it is
  gets a READER-ERROR, and COMMON-LISP-USER for its package.
- MAKE-PACKAGE and DELETE-PACKAGE are functions of lisp/boot.lisp that
  call the primitives `%make-package` and `%delete-package`. Each gives
  a CONTINUE restart with its PACKAGE-ERROR (issue #605). DEFPACKAGE
  gives one for a symbol that is not there (`%symbol-in`). Each CONTINUE
  does what SBCL does, and tools/language.txt has the answers. A restart
  in lisp/boot.lisp gets the type of its condition from the substrate
  (`%package-error-p`: `%of-type` of `%condition-type`). It must not
  call TYPEP, which comes with lisp/clos.lisp. The self-test texts run
  before that file loads, and one of them stopped the first boot because
  of this. `:test` in RESTART-CASE wants the name of a function, not
  `#'name`. DEFPACKAGE examines all its options before it makes the
  package (`%defpackage`, `%apart`), and an error there is a
  PROGRAM-ERROR (`%wrong-package`, issue #603).
- A package uses another after it is made (`use-package`,
  `unuse-package`, builtin.c). USE-PACKAGE refuses a package that offers
  a name which the using package has for another symbol, before it
  changes anything. It takes a list one package at a
  time, and refuses KEYWORD. A name conflict is a `clara:name-conflict`
  since 0.0.285 (issue #532): the functions in C are `%USE-PACKAGE`,
  `%IMPORT` and `%UNINTERN`, and USE-PACKAGE, IMPORT and UNINTERN of
  lisp/boot.lisp call them in a RESTART-CASE with the restart
  `clara:resolve-conflict`. The condition is defined in the part of
  lisp/boot.lisp for CLARA, and the two names are also in the export
  list of lisp/host/clara.lisp: the host tests compare the two lists.
  What is wrong with a package is a
  PACKAGE-ERROR, from C with `lisp_fail_as("PACKAGE-ERROR", "PACKAGE",
  package, ...)` and from Lisp with `%package` in lisp/boot.lisp: the
  ANSI suite handles it by name.
- What changes the symbols of a package is in C as well (`p_import`,
  `p_shadow`, `p_shadowing_import`, `p_unexport` and `p_unintern` in
  builtin.c, on `lisp_import`, `lisp_unintern`, `lisp_unexport` and
  `lisp_intern_own` in symbol.c). What only reads is Lisp in
  lisp/boot.lisp, over `%PACKAGE-PART`. A package keeps its shadowing
  symbols in `shadowing`, which the image holds: `shadows` asks, and a
  check for two symbols of one name passes over a symbol that is on
  the list. IMPORT and UNINTERN refuse such a pair before they change
  anything. `may_lose` keeps the symbols of COMMON-LISP, CLARA and
  CLARA.UNSAFE, and `may_take` keeps a stranger out of KEYWORD: a new
  function that takes a symbol out of a package, or puts one in, asks
  them first. EXPORT looks at the packages that use the
  package (issue #534, 0.0.310), and the files of the world must make
  no conflict. lisp/clos.lisp exports names from COMMON-LISP after
  the world loads other files. A file that comes before lisp/clos.lisp
  does not use one of those names, not for a variable either:
  lisp/compiler.lisp had `number` and `keyword`. The kernel stops with
  the conflict when a file does. EXPORT looks at each symbol of a list
  before it exports one, so a list that it refuses changes nothing. DEFPACKAGE looks up what its
  options name in other packages before it makes the package.
- The comparisons of characters, CHARACTER, CHAR-INT, CHAR-NAME and
  NAME-CHAR are in C (builtin.c): `compare_characters` is one loop for
  the twelve. CHAR-NAME and NAME-CHAR go by `lisp_character_names`
  (read.c), the reader's and the printer's table. A new name goes
  there, once. The 94 graphic characters of ASCII have the names of
  Unicode since 0.0.268 (`lisp_graphic_names`, issue #642). The ANSI
  suite makes names of tests from CHAR-NAME, and they must be the names
  that SBCL makes.
- The six functions on the case of a string are Lisp (lisp/boot.lisp,
  `%recase`; issue #551, 0.0.190). The two functions in C are
  `%string-upcase` and `%string-downcase`, for a call that names no
  part. A text of the self-test that needs a function in C to fail
  inside a function of Lisp uses CHAR-UPCASE (`CALLS_NAMED` in
  kernel/lisp/lisp.c): STRING-UPCASE fails two functions further down
  now.
- MAKUNBOUND is in C beside BOUNDP (kernel/lisp/builtin.c, issue #554).
  A form `(makunbound 'name)` at a prompt takes the DEFVAR and the
  DEFPARAMETER of that name out of /home/defined.lisp (`taken-back`,
  lisp/system.lisp), as `(fmakunbound 'name)` takes a DEFUN out.
- LOOP's clause for the symbols of a package (lisp/loop.lisp,
  `for-symbols`; issue #422) calls nothing that SBCL has not: the host
  tests run every entry of tools/language.txt through that file under
  SBCL. A text of `compilations` cannot test LOOP, which loads later.
- A hash table is a structure of three slots, which kernel/lisp/builtin.c
  asks for by that number (`HASH_SLOTS`). HASH-TABLE-SIZE is twice the
  places (issue #425, 0.0.196). A fourth slot needs the change in C.
