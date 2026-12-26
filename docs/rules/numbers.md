# Rules: Numbers

This file has the rules for work on this part of ClaraOS: fixnums, integers of any length, ratios, floats, complex numbers, random numbers, rounding, the math functions.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Numbers" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- Floats (Julio's issue #280; DESIGN.md has what was decided). A float
  is a single one, 32 bits in the upper half of an immediate word
  (`LISP_SINGLE`, lisp.h), or a double one, an object of the type
  `LISP_DOUBLE` whose one word after the header is 64 bits and no Lisp
  value. kernel/lisp/float.c is the one place that does anything with
  the bits, and it does it in integers: the kernels are built with
  `-mgeneral-regs-only`, no handler saves a floating-point register and
  no thread switch moves one, so nothing in the kernel says `float` or
  `double`, in a declaration or in a constant. A number is taken apart
  there (`unpack`), worked on, and put together (`pack`), which is the
  one place that rounds; whatever lost bits on the way says so in the
  lowest bit of its fraction. A new function on floats is written from
  those, and gives what SBCL gives to the bit: where SBCL's answer is
  several rounded steps, as FLOOR's is, the steps are SBCL's
  (src/compiler/float-tran.lisp of its sources says which), and not the
  better arithmetic. What SBCL makes an error of is one here, by what
  the function returns (`enum lisp_float_error`), so no function makes
  an infinity or a "not a number", and nothing else has to know of them.
  EQL is not EQ: two double floats of the same bits are two objects, and
  what compares numbers or keys compares them with `eql` (builtin.c), as
  EQUAL does. The functions in C that take a number take a float as well
  and say `NUMBER(x)`; the ones that count or index go on saying
  `INTEGER(x)`. After a change to float.c, or to how builtin.c uses it,
  build the evaluator as a program and hold it against SBCL with forms
  that chance writes, numbers at the edges of both formats among them,
  tokens of many digits, and every kind of error by its type, with and
  without a collection at every safe point and with the sanitizers:
  ROADMAP.md says how it was done and what counts as agreeing, since
  SBCL had integers and ratios that were not here then (issue #413 is
  about having that done at every run). The evaluator's texts hold the
  edges on both processors at every boot, and are few on purpose; the
  reader's and the printer's texts have the forms of a float;
  tools/session.txt types a few at every first prompt, through code for
  the processor too, which leaves a float to the functions in C; and
  tools/resumed.txt asks for a double float that the first session left
  in the world. In lisp/boot.lisp the line `;;; Numbers` is where the
  host tests stop reading the sequences; ABS is in C, and EXPT hands a
  power with a float in it to the substrate (below). In lisp/clos.lisp the
  floats of a type are the form `vague`, a class and a range as it was
  written, which `form-set` counts out as spans since 0.0.257, and
  `class-set` says that REAL is RATIONAL and the two kinds
  of float, that FLOAT is those two and that RATIONAL is the integers
  and the ratios, which no list of classes says;
  the names of the float types are among what chance writes for
  SUBTYPEP and TYPEP in the host tests, and a MEMBER of a float is not,
  being one object of endlessly many alike to a set.
- Roots, powers and angles (Julio's issue #281; DESIGN.md has what was
  decided). SQRT, EXP, LOG, SIN, COS, TAN, a power with a float in it,
  and since 0.0.182 the arcs and the hyperbolic functions (Julio's issue
  #415) are worked out in the second half of kernel/lisp/float.c, for a
  double float and as the nearest double float: `lisp_float_function`
  and `lisp_float_power`. A number in the making there is a `struct great`,
  192 bits and a power of two, whose products and quotients cut off and
  never round; `great_pack` is the one way out, to pack. The names that
  begin with `big_` are the kernel's own (kernel/bignum.c). The steps
  around a function are in builtin.c and are SBCL's, from
  src/code/irrat.lisp of its sources, read before anything there is
  changed: what an integer is made first (a single float for EXP, SIN,
  COS and TAN, a double one for SQRT and LOG), which logarithm is
  divided by which, and that an answer is made a single float at the
  end unless a double float was given. A function that is added gets
  its steps from that file in the same way, as ASIN, ACOS, ATAN and the
  six hyperbolic ones did. What they do with a complex number, and with
  a real one whose answer is complex, is SBCL's COMPLEX-ASIN,
  COMPLEX-ATANH, COMPLEX-TANH and their kin, written out in builtin.c
  (`complex_arcsine`, `complex_arctanh`, `complex_tanh`): a single
  float of theirs is SBCL's bit for bit, so a sum in them stays of the
  kind that SBCL does it in, and `arc_of_quotient` is the one place
  where a division by a float zero goes on, as half of pi. Never read a
  result in the argument list of the call that fills it,
  `made(f(x, &bits), bits)`: the kernels' targets evaluate arguments
  from the right and the Mac's from the left, so the program of `make
  sanitize` passed and both kernels answered 0.0 (it happened). After a
  change to these functions, hold the evaluator as a program against
  SBCL with calls that chance writes, as ROADMAP.md says it was done: a
  single float that differs is a mistake; a double float differs where
  SBCL's C library gave the float beside the nearest, and which of two
  is the nearest is asked of exact arithmetic, never of SBCL. Four of
  the evaluator's texts are such answers on purpose, `(sin 4.0d0)`,
  `(expt 3.0d0 34)`, `(acos 0.5d0)` and `(asinh 1.0d300)`: they are
  right as they stand. SBCL 2.6.0 in CI's container does not stop at
  `(atanh 1)` or at a SINH that is too large, where SBCL 2.6.10 on the
  Mac and a kernel do: such a form goes into the evaluator's texts and
  not into tools/language.txt. DEFCONSTANT compares
  with EQL (`lisp_eql`, lisp.h), in the evaluator and in vm.c, because
  `pi` is a double float and boot.lisp is loaded twice.
- Numbers by chance (Julio's issue #283; DESIGN.md has what was
  decided). RANDOM, MAKE-RANDOM-STATE, RANDOM-STATE-P and
  `*RANDOM-STATE*` are in lisp/boot.lisp under "Numbers by chance", which
  stands after the conditions because its DEFVAR makes a state while the
  file loads. A state is a structure of the type RANDOM-STATE with eight
  slots, the halves of four words of 64 bits, and the rule that draws is
  in C: `%RANDOM` and `%RANDOM-SEED` (builtin.c, xoshiro256** and
  SplitMix64). `(cl::%begun-random-state 1 nil)` is a state that draws
  the same numbers on every machine, for a test: the evaluator's text
  has its first numbers, which a xoshiro256** written anywhere else
  gives as well. Nothing else that a session, the manual or a text
  shows may be a number that was drawn: ask whether it is below its
  limit. `(make-random-state t)` asks lisp/random.lisp for 256 bits
  through what CLARA:PROVIDE-ENTROPY was given, and goes by the clock
  where that is nothing or fails; lisp/host/clara.lisp has the stand-in,
  and RANDOM under SBCL is SBCL's own. A key is never made with RANDOM:
  a state comes back with a saved world (`clara.random:below` is for
  keys).
- A division by zero says who divided since 0.0.223 (issue #523). A
  function in C that divides calls `lisp_dividing(a, b)` with the two
  numbers the program gave before it begins, and the code that finds
  the zero calls `lisp_division_by_zero()` (kernel/lisp/eval.c), which
  fills OPERATION and OPERANDS when the record is the running
  primitive's. A new dividing primitive does the same; a function in
  Lisp makes the condition itself, as EXPT does (lisp/boot.lisp).
  ARITHMETIC-ERROR's two readers are written by hand: the substrate
  makes an overflow with no slots, and they answer NIL for it.
- FLOOR, CEILING, TRUNCATE and ROUND, the four with an F before them,
  MOD and REM are one function in builtin.c (`quotient_and_remainder`),
  which is told the way to round (`enum lisp_rounding`) and what to
  give. For floats, `lisp_float_whole` rounds the quotient, and what is
  left over is the number less the divisor times that, as in SBCL. Hold
  a change there against SBCL with forms that chance writes, and look
  at the sign of a zero.
- GCD, LCM and the functions on an integer's bits are Lisp in
  lisp/boot.lisp ("Numbers"), on LOGAND, LOGIOR, LOGXOR, LOGNOT, ASH,
  REM and two primitives, `%GCD` of two integers and INTEGER-LENGTH
  (kernel/lisp/integer.c). `%integer` refuses an argument that is no
  integer in the name of the function that got it. No answer is too
  large for an integer: one that no fixnum holds is a bignum.
- Integers of any length (no issue; Julio asked for bignums on
  2026-12-13; DESIGN.md has what I decided, "Integers of any length").
  - An integer is a fixnum when 62 bits and a sign hold it, and
    otherwise a bignum, an object of the type `LISP_BIGNUM`: never both.
    Everything in kernel/lisp/integer.c gives its answer in that one
    form (`made`), and EQL, EQUAL, EQUALP, the hash tables and CASE rely
    on it. Two bignums that are the same number are two objects: EQL
    says they are the same (`lisp_eql`), EQ does not. Code that asks
    `==` of two integers is right for fixnums only.
  - `lisp_is_integer` takes both kinds and `lisp_is_fixnum` one.
    `lisp_fixnum_value` is for a word that was seen to be a fixnum. In
    builtin.c `INTEGER(x)` takes fixnums only and refuses the rest
    (`no_fixnum`): it is for a count, an index, a code, where no object
    is that large. `ANY_INTEGER(x)` takes every integer, and is what a
    function of numbers wants.
  - A function of integer.c takes integers of either kind and returns
    NIL after failing, with the error under way: DIVISION-BY-ZERO, or
    the STORAGE-CONDITION of an integer that the heap has no room for
    (`room_for`). `lisp_integer_divide` says 0 instead. Check every
    result before the next step, as `sum_of` in builtin.c does.
  - A result is made as long as it can come out and cut with
    `lisp_shorten`. Nothing in integer.c reaches a safe point, so it
    holds on to nothing. Keep a safe point out of that file unless
    every pointer in it is made safe first.
  - The other threads run during a long sum, from 0.0.291 (issue
    #533). A long loop comes to `lisp_break_point` (eval.c) one time
    for each row. There, a thread that waits for the runtime gets it
    if a tick went by (`lisp_thread_turn`, thread.c). The collector
    does not run while a sum is away (`lisp_heap_hold`, heap.c),
    because the sum has objects in variables of C.
  - A sum must not read data that a different thread can change. If
    all threads share one variable, keep its value across the turn.
    `lisp_break_point` does this for `g_division`.
  - A thread waits for the sum only after it made two times the bytes
    for a collection (`lisp_heap_safe_point`). A function that asks
    for a collection during the sum gets it after the sum, and
    continues. Examples are `(cl::%collect)`, the listener before a
    prompt, and the exit of a STORAGE-CONDITION.
  - My first version stopped each thread after such a request. The
    listener at the serial port asks before each prompt. Then the
    thread of the windows waited, and Ctrl-C in a window did not stop
    a sum. The tests with threads of the session did not find this.
    The entry that types `(sum)` in a window found it. To test the
    threads during a sum, type the sum in a window: the threads of a
    real machine are there.
  - The loops of integer.c that go through one integer for every piece
    of another, in `lisp_integer_multiply`, `divide_sizes`,
    `lisp_integer_read` and `digits_of`, ask `given_up()` once
    a row. When it says yes they return as after any failure: Ctrl-C at
    the console, or a stop, has the thread on its way out
    (`lisp_break_point`, eval.c, which is no safe point). A new loop of
    that kind asks too. A thread that is on its way out gets a yes at
    once, because the printer goes through an object twice.
    `digits_of` asks before it makes room as well. Nothing is
    collected inside a primitive, and the printer goes on to the next
    integer of a list after one gave up: a list of a hundred long
    integers left hundreds of megabytes, and x86_64 could not save its
    world after it. A function that makes megabytes before its loop
    asks first.
  - A function in C gives back an object that it made for itself
    (`lisp_give_back`, heap.c, issue #535). Do this when the object
    can be long and one primitive can call the function many times.
    `lisp_integer_put` and `lisp_integer_digits` give back the string
    of digits and the copy of the integer. Give back only an object
    that nothing else saw. No pointer to it can be on the value stack,
    in a different object, or in a variable that the function uses
    afterwards. Give the objects back in the opposite order of their
    creation. Then the free block that they came from is one block
    again.
    tools/session.txt types Ctrl-C into a sum of each kind. Each sets
    `*sum*` if it comes to an end, and it must not.
  - The instructions of kernel/lisp/vm.c and the code for the processor
    (lisp/native.lisp) add, subtract and compare fixnums themselves and
    call the primitive for anything else, an overflow included. The
    compiler folds no constants and rewrites no EQL into EQ, so it knows
    nothing of the two kinds. `word-of` in lisp/native.lisp takes
    integers of up to 60 bits.
  - The reader takes an integer of any number of digits from the text
    itself (`read_long_number` in read.c). A ratio that long is read
    there too, and each part of a complex number is read as any other
    number. A token keeps 255 characters in the reader
    (`LISP_TOKEN_MAX`) and continues in the heap since 0.0.284
    (`longer`, issue #520): a name and a float can have any length. A
    float keeps 768 digits and a mark for a digit after them that is
    not zero (kernel/lisp/float.c).
  - The printer asks `lisp_integer_digits` for the digits and writes the
    sign itself. FORMAT's `~D`, `~B`, `~O`, `~X` and `~R` go through
    the printer, so they take any integer.
  - An image (kernel/lisp/image.c) knows the type: a new type of object
    is a new `FORMAT` there.
  - Where the tests are: kernel/lisp/lisp.c has `integer_selftest`,
    which makes 470 pairs of integers by a fixed chance and holds every
    sum on them against the others by rules (`integer_rules`), at every
    boot, in the ANSI program and under the sanitizers; rows of `forms`
    and `refused` for the reader; rows of `evaluations` at the ends of
    the fixnums, and six of `compilations`. tools/language.txt types 56
    forms at a kernel, with answers that are SBCL's. A new function of
    integer.c gets a rule in `integer_rules`: I planted 55 mistakes in
    integer.c and the rules noticed the 53 that change an answer.
- Ratios (issue #282; DESIGN.md has what I decided, "Ratios").
  - A ratio is an object of the type `LISP_RATIO` that holds two
    integers: no divisor in common, the lower one 2 or more, the sign on
    the upper one. What comes out with 1 below is the integer, so no
    rational has two forms, and EQL, EQUAL, the hash tables and CASE
    rely on that. `lisp_rational(top, bottom)` makes a rational of any
    two integers, the lower one not zero. Nothing else outside
    kernel/lisp/rational.c makes a ratio.
  - `lisp_is_rational` takes integers and ratios, `lisp_is_integer`
    integers alone. Code that takes whatever is no float for an integer
    is wrong since 0.0.159. The reader's `lisp_number_syntax` says
    which of `enum lisp_number` a token is: no number, an integer, a
    ratio or a float.
  - A function of rational.c takes rationals of either kind and returns
    NIL after failing, with the error under way.
    `lisp_rational_compare` says 0 then, and
    `lisp_rational_divide_whole` and `lisp_ratio_float` say 0. Check
    every result before the next step.
  - Nothing in rational.c reaches a safe point. A greatest common
    divisor makes an integer at every step, so a sum of long ratios
    leaves tens of kilobytes behind. A loop in C over many of them has
    to collect where it holds on to nothing, as `rational_selftest`
    does: without that the self-test grew the heap to 15 MiB, and the
    first session's saved world no longer fit its disk.
  - A ratio and a float: `float_bits` makes the nearest float, and
    `order` compares the two as the rationals that they are. EQUALP and
    its hash go by `lisp_ratio_double`, which says whether a ratio is a
    double float exactly and makes nothing in the heap.
  - LOG and RATIONALIZE follow SBCL's steps, so that the answers are
    SBCL's: LOG in src/code/irrat.lisp and RATIONALIZE in
    src/code/target-float.lisp of SBCL 2.6.10. The source is on the Mac
    under /opt/homebrew/Cellar/sbcl. Read it before changing either: I
    followed an older LOG from memory first, and it differed in the last
    digit of a double float. float.c has `LISP_FLOAT_LOG1P` for LOG.
  - The reader makes a ratio of a token in `read_ratio`, and of a longer
    one in `read_long_number`. A sign under the line, a second slash
    and a point make a symbol, as in SBCL, and the printer writes such a
    name between bars. `print_rational` writes both kinds of rational.
  - In lisp/clos.lisp RATIO is a row of the classes, `class-set` knows
    the ratios as a set of their own, and `bound` takes a ratio for the
    end of a range of RATIONAL, REAL or FLOAT. `rational` is not among
    the names that the file exports: the kernel has the function, and
    the host tests refuse a name that is exported twice.
  - An image (kernel/lisp/image.c) knows the type: `FORMAT` is 13.
  - Where the tests are: kernel/lisp/lisp.c has `rational_selftest`,
    405 pairs held against `rational_rules`, at every boot, in the ANSI
    program and under the sanitizers; rows of `forms` and `refused`;
    three rows of `evaluations` and six of `compilations`.
    tools/language.txt types 215 forms at a kernel. The ANSI program
    runs the reader's rows and the two self-tests in C, and not
    `evaluations` or `compilations`: `make sanitize` and a boot run
    those. `chance_integer` takes `INTEGER_PIECES` pieces at the most:
    one more wrote past its buffer, and only the stack protector of the
    host program said so.
  - Planted mistakes: 68, one at a time, with a scratch tool. The
    self-tests at the start stop 40, `evaluations` and `compilations`
    25, and three change no answer. The first round let four through,
    which says where the rows were thin: EQUALP of a ratio and a float
    that are not the same number, and LOG of a ratio close to 1. A row
    that asks for a LOG or a power asks in double floats too: a single
    float hides a lost digit.
- Complex numbers (issue #437; DESIGN.md has what I decided, "Complex
  numbers").
  - A complex number is an object of the type `LISP_COMPLEX` that holds
    two real numbers of a kind: two rationals, two single floats or two
    double floats. `lisp_complex(real, imaginary)` in builtin.c makes one
    of any two real numbers, by COMPLEX's rule, and gives the rational
    itself for two rationals with nothing imaginary. Nothing else makes
    one, so no complex number is a rational, and EQL, EQUAL, the hash
    tables and CASE rely on that. It returns NIL when a part is NIL, so
    the steps before it need no check of their own.
  - `lisp_is_real` takes integers, ratios and floats, and `is_number` in
    builtin.c those and complex numbers. `NUMBER(x)` lets a complex
    number in and `REAL(x)` does not: a function that puts numbers in an
    order, or takes one apart, wants `REAL`. A function that used
    `NUMBER` and then took its argument for a float or a rational is
    wrong since 0.0.160.
  - `sum_of` sends a sum with a complex number in it to `complex_sum`,
    whose steps are SBCL's (TWO-ARG-+, -, * and / in src/code/numbers.lisp
    of SBCL 2.6.10). `sum_after` is `sum_of` for numbers that a step
    before may have failed to make. Do not use it, or
    `float_function_after`, on an argument that Lisp handed in: NIL would
    pass without an error.
  - SQRT, LOG, EXP, ABS, PHASE and a power follow SBCL's steps in
    src/code/irrat.lisp (COMPLEX-SQRT, COMPLEX-LOG, CSSQS, REAL-EXPT, and
    the cases of EXPT, which are in lisp/boot.lisp as `%complex-power`).
    Read the source before changing one: which case a pair of numbers
    takes decides the last digit of a float.
  - float.c has the arc tangent of two numbers
    (`lisp_float_arctangent`) and the root of a sum of two squares
    (`lisp_float_hypotenuse`), each to the nearest double float. ATAN is
    a function since 0.0.182 (issue #415), and calls the first.
  - The reader makes a complex number of `#C` and a list of two real
    numbers (`read_sharp` in read.c), and the printer writes each part
    through `print_object`.
  - In lisp/clos.lisp COMPLEX is a row of the classes. A set of types
    has an eighth part for the complex numbers, three bits: 1 for
    rational parts, 2 for single floats, 4 for double ones.
    `complex-kinds` makes those bits of the type of the parts, and the
    form `(complex bits)` is the type. `complex` is not among the names
    that the file exports: the kernel has the function.
  - An image (kernel/lisp/image.c) knows the type: `FORMAT` is 14.
  - The tests: 20 rows of `evaluations` in lisp.c, 12 rows of the
    reader's and seven that it refuses, 20 entries of
    tools/language.txt and ten checks in lisp/host/tests.lisp.
    - A row's answer is under 511 characters (`struct text`, lisp.c).
    - A row of `evaluations` runs before lisp/clos.lisp is loaded,
      where the name of a type that C made prints with its package:
      ask for `(symbol-name (type-error-expected-type c))`.
    - tools/language.txt asks for no double float of ABS, EXP, LOG,
      EXPT, CIS or PHASE: SBCL has the C library's answer there, and
      the last digit can differ. It does not ask for `(imagpart
      -0.0)`, which SBCL 2.6.0 and 2.6.10 answer differently.
    - An entry's answer is one line. A newline in a printed string
      breaks the tool's count of answers.
  - Planting: 76 mistakes, one at a time. The self-test stopped 50 and
    tools/language.txt 12, all of lisp/clos.lisp's among them, since
    the rows of `evaluations` run before that file is loaded. 14
    passed at first, which says where the rows were thin: EQUALP of
    two complex numbers and its table, the sign of a zero, a single
    float beside a double one, and double floats near 1d300 and
    1d-200, whose squares are too large or too small. Five rows ask
    for those now. Three change no answer.
