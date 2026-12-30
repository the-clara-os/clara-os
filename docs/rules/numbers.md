# Rules: Numbers

This part of ClaraOS has fixnums, integers of any length, ratios, floats, complex numbers, random numbers,
rounding and the math functions.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Numbers" of `DESIGN.md` has the decisions.

## Floats in kernel/lisp/float.c

Julio's issue #280 is about this part, and `DESIGN.md` has the decisions.

- **Know the two float formats.** A single float is 32 bits in the upper half of an immediate word
  (`LISP_SINGLE`, lisp.h). A double float is an object of the type `LISP_DOUBLE`. Its one word after the
  header is 64 bits and no Lisp value.
- **Only kernel/lisp/float.c touches the bits, and it uses integers.** The kernels are built with
  `-mgeneral-regs-only`. No handler saves a floating-point register, and no thread switch moves one. So no
  declaration or constant in the kernel says `float` or `double`.
- **Write a new float function from `unpack` and `pack`.** float.c takes a number apart (`unpack`), works on
  it, and puts it together (`pack`). `pack` is the one place that rounds. A step that lost bits says so in the
  lowest bit of its fraction.
- **Give what SBCL gives, to the bit.** SBCL's answer can have several rounded steps, as FLOOR's has. Then
  use SBCL's steps and not better arithmetic. src/compiler/float-tran.lisp of the SBCL sources says which.
- **An SBCL error is an error here, by what the function returns (`enum lisp_float_error`).** No function
  makes an infinity or a "not a number", so nothing else has to know of them.
- **EQL is not EQ.** Two double floats of the same bits are two objects. Code that compares numbers or keys
  uses `eql` (builtin.c), as EQUAL does.
- **A C function that takes a number says `NUMBER(x)`.** It takes a float too. A function that counts or
  indexes keeps `INTEGER(x)`.
- **After a change to float.c, or to its use in builtin.c, compare with SBCL by hand.** Build the evaluator as
  a program. Give it and SBCL random forms with numbers at the edges of both formats. Add tokens of many
  digits and each kind of error by its type. Run it with and without the GC stress boot's collections, and
  with the sanitizers. ROADMAP.md says how, and what counts as agreement. Issue #413 is about a check at each
  run.
- **Know where the float tests are.** The evaluator's texts hold the edges on both processors at each boot,
  and are few on purpose. The reader's and the printer's texts have the forms of a float.
- **The sessions use floats too.** At each first prompt, tools/session.txt types a few, also through native
  code. That code leaves a float to the C functions. tools/resumed.txt asks for a double float that the first
  session left in the world.
- **In lisp/boot.lisp the line `;;; Numbers` is where the host tests stop.** That is the end of the sequences
  part. ABS is in C. EXPT gives a power with a float in it to the substrate (see "Roots, powers and angles").
- **In lisp/clos.lisp the floats of a type are the form `vague`.** It is a class and a range as written.
  `form-set` counts it out as spans since 0.0.257.
- **`class-set` knows the float classes that no list of classes says.** REAL is RATIONAL and the two float
  kinds. FLOAT is those two. RATIONAL is the integers and the ratios.
- **The host tests give random SUBTYPEP and TYPEP calls the float type names.** They give no MEMBER of a
  float. A float is one object of endlessly many alike, for a set.

## Roots, powers and angles

Julio's issue #281 is about this part, and `DESIGN.md` has the decisions.

- **The math functions are in the second half of kernel/lisp/float.c.** They are `lisp_float_function` and
  `lisp_float_power`. They work out SQRT, EXP, LOG, SIN, COS, TAN and a power with a float in it. Since
  0.0.182 they also do the arcs and the hyperbolic functions (Julio's issue #415). Each works on a double
  float and gives the nearest double float.
- **A number in progress is a `struct great`, 192 bits and a power of two.** Its products and quotients cut
  off and never round. `great_pack` is the one way out, to pack. Names that begin with `big_` belong to the
  kernel (kernel/bignum.c).
- **The steps around a function are in builtin.c and are SBCL's.** They come from src/code/irrat.lisp of the
  SBCL sources. Read that file before you change a step.
- **Know which steps come from irrat.lisp.** They say what an integer becomes first: a single float for EXP,
  SIN, COS and TAN, and a double float for SQRT and LOG. They say which logarithm is divided by which. The
  answer becomes a single float at the end, unless the argument was a double float.
- **A new function gets its steps from irrat.lisp in the same way.** ASIN, ACOS, ATAN and the six hyperbolic
  functions did.
- **Complex answers follow SBCL.** The functions are COMPLEX-ASIN, COMPLEX-ATANH, COMPLEX-TANH and their kin.
  This is also true for a real argument with a complex answer. builtin.c writes them out (`complex_arcsine`,
  `complex_arctanh`, `complex_tanh`). Their single floats are SBCL's bit for bit, so keep each sum in SBCL's
  kind.
- **`arc_of_quotient` is the one place where a division by a float zero continues.** It gives half of pi.
- **Never read a result in the argument list of the call that fills it.** An example is
  `made(f(x, &bits), bits)`. The kernels' targets evaluate arguments from the right and the Mac's from the
  left. So the program of `make sanitize` passed and both kernels answered 0.0.
- **After a change to these functions, compare with SBCL on random calls.** ROADMAP.md says how. A single
  float that differs is a mistake.
- **A double float can differ because SBCL's C library can give the neighbour of the nearest float.** Ask
  exact arithmetic which of the two is the nearest, never SBCL.
- **Four evaluator texts are such answers on purpose, and they are right.** They are `(sin 4.0d0)`,
  `(expt 3.0d0 34)`, `(acos 0.5d0)` and `(asinh 1.0d300)`.
- **Put `(atanh 1)` and a too large SINH in the evaluator's texts, not in tools/language.txt.** SBCL 2.6.0 in
  CI's container does not stop there. SBCL 2.6.10 on the Mac and a kernel do.
- **DEFCONSTANT compares with EQL (`lisp_eql`, lisp.h).** It does so in the evaluator and in vm.c. The reason
  is that `pi` is a double float and boot.lisp loads two times.

## Random numbers

Julio's issue #283 is about this part, and `DESIGN.md` has the decisions.

- **RANDOM, MAKE-RANDOM-STATE, RANDOM-STATE-P and `*RANDOM-STATE*` are in lisp/boot.lisp.** They are under
  "Numbers by chance". That part comes after the conditions, because its DEFVAR makes a state while the file
  loads.
- **A state is a RANDOM-STATE structure with eight slots.** The slots are the halves of four 64-bit words. The
  draw is in C: `%RANDOM` and `%RANDOM-SEED` (builtin.c, xoshiro256** and SplitMix64).
- **Use `(cl::%begun-random-state 1 nil)` for a test.** It draws the same numbers on each machine. The
  evaluator's text has its first numbers, and each other xoshiro256** gives them too.
- **Show no other drawn number in a session, the manual or a text.** Ask whether it is below its limit.
- **`(make-random-state t)` asks lisp/random.lisp for 256 bits.** They come through what CLARA:PROVIDE-ENTROPY
  was given. When that is nothing or fails, it uses the clock. lisp/host/clara.lisp has the stand-in, and
  RANDOM under SBCL is SBCL's own.
- **Never make a key with RANDOM.** A state comes back with a saved world. Use `clara.random:below` for keys.

## Division by zero

- **A division by zero says who divided since 0.0.223 (issue #523).** A dividing C function calls
  `lisp_dividing(a, b)` with the program's two numbers before it starts. The code that finds the zero calls
  `lisp_division_by_zero()` (kernel/lisp/eval.c). It fills OPERATION and OPERANDS when the record is the
  running primitive's.
- **A new dividing primitive does the same.** A Lisp function makes the condition itself, as EXPT does
  (lisp/boot.lisp).
- **ARITHMETIC-ERROR's two readers are written by hand.** The substrate makes an overflow with no slots, and
  the readers answer NIL for it.

## Rounding: `quotient_and_remainder`

- **FLOOR, CEILING, TRUNCATE, ROUND, their F forms, MOD and REM are one function in builtin.c.** It is
  `quotient_and_remainder`. You tell it the way to round (`enum lisp_rounding`) and what to give.
- **For floats, `lisp_float_whole` rounds the quotient.** The remainder is the number less the divisor times
  that quotient, as in SBCL.
- **Compare a change with SBCL on random forms, and look at the sign of a zero.**

## GCD, LCM and bits

- **GCD, LCM and the bit functions on integers are Lisp in lisp/boot.lisp ("Numbers").** They use LOGAND,
  LOGIOR, LOGXOR, LOGNOT, ASH, REM and two primitives (kernel/lisp/integer.c). The primitives are `%GCD` of
  two integers and INTEGER-LENGTH.
- **`%integer` refuses a non-integer in the name of the function that got it.**
- **No answer is too large for an integer.** An answer that no fixnum holds is a bignum.

## Integers of any length

No issue is about this part. Julio asked for bignums on 2026-12-13. `DESIGN.md` has the decisions, "Integers
of any length".

- **An integer is a fixnum when 62 bits and a sign hold it.** Otherwise it is a bignum. A bignum is an object
  of the type `LISP_BIGNUM`. An integer is never both. Each function in kernel/lisp/integer.c gives its answer
  in that one form (`made`). EQL, EQUAL, EQUALP, the hash tables and CASE rely on it.
- **Do not compare integers with `==`.** Two bignums of the same number are two objects. EQL says they are the
  same (`lisp_eql`), and EQ does not. `==` is right for fixnums only.
- **Know the integer tests in C.** `lisp_is_integer` takes both kinds, and `lisp_is_fixnum` takes one.
  `lisp_fixnum_value` is for a word that you saw is a fixnum.
- **`INTEGER(x)` is for a count, an index or a code.** In builtin.c it takes fixnums only and refuses the rest
  (`no_fixnum`). No object is that large. A function of numbers uses `ANY_INTEGER(x)`, which takes each
  integer.
- **A function of integer.c returns NIL after it fails, with the error under way.** It takes integers of
  either kind. The error is DIVISION-BY-ZERO, or a STORAGE-CONDITION when the heap has no room (`room_for`).
  `lisp_integer_divide` says 0 instead. Check each result before the next step, as `sum_of` in builtin.c does.
- **Make a result as long as it can be, and cut it with `lisp_shorten`.**
- **Keep full safe points out of integer.c.** Nothing there collects of its own, so it holds on to nothing.
  The long product and division reach a break point that may call Lisp (CONTINUE), but only after they put
  their objects on the value stack where the collector finds them (issue #742). Add such a point only after
  you make each pointer in the loop safe that way.

## Integers: threads during a long sum

- **Other threads run during a long sum since 0.0.291 (issue #533).** A long loop comes to `lisp_break_point`
  (eval.c) one time for each row. There a thread that waits for the runtime gets it if a tick went by
  (`lisp_thread_turn`, thread.c).
- **The collector does not run of its own during a sum (`lisp_heap_hold`, heap.c).** A sum away in another
  thread has objects in C variables, so the other threads do not collect. The long product and the long
  division put their objects on the value stack, so a collection in their own thread, after a Ctrl-C calls
  Lisp, is safe (issue #742).
- **A sum must not read data that another thread can change.** Keep the value of a variable that all threads
  share across the turn. `lisp_break_point` does this for `g_division`.
- **A thread waits for the sum only after it made two times the bytes for a collection.** See
  `lisp_heap_safe_point`. A function that asks for a collection during the sum gets it after the sum, and
  continues. Examples are `(cl::%collect)`, the listener before a prompt, and the exit of a STORAGE-CONDITION.
- **Do not stop each thread after a collection request.** The serial listener asks before each prompt. Then
  the window thread waits, and Ctrl-C in a window does not stop a sum.
- **To test threads during a sum, type the sum in a window.** The threads of a real machine are there. The
  thread tests of the session did not find this stop. The entry that types `(sum)` in a window did.

## Integers: Ctrl-C and long loops

- **A long loop of integer.c asks `given_up(ask)` once a row.** These loops go through one integer for each
  piece of another: `lisp_integer_multiply`, `divide_sizes`, `lisp_integer_read` and `digits_of`. A new loop
  of that kind asks too.
- **ASK 1 only where the loop put its objects on the value stack (issue #742).** The long product and the
  long division push their two integers and their result or scratch, so Ctrl-C there calls Lisp and the
  debugger offers CONTINUE. No object moves, so the pieces stay put across a collection. The reader
  (`lisp_integer_read`) and the printer (`digits_of`) hold their objects in C only, so they pass ASK 0 and
  offer ABORT only. A loop that roots its objects must guard the push: before the value stack is set up,
  early in the start, `lisp_stack()` is NULL and there is nothing to root.
- **When `given_up()` says yes, return as after a failure.** A stop, or Ctrl-C where ASK is 0, sends the
  thread on its way out (`lisp_break_point` in eval.c). Ctrl-C where ASK is 1 may instead go on (CONTINUE),
  and the loop keeps its row. A thread on its way out gets a yes at once, because the printer goes through an
  object two times.
- **A function that makes megabytes before its loop asks first.** `digits_of` asks before it makes room.
  Nothing is collected inside a primitive, and the printer continues to the next integer of a list after one
  gave up. A list of a hundred long integers left hundreds of megabytes, and x86_64 could not save its world.
- **A C function gives back an object that it made for itself.** Use `lisp_give_back` (heap.c, issue #535).
  Do this when the object can be long and one primitive can call the function many times.
  `lisp_integer_put` and `lisp_integer_digits` give back the digit string and the copy of the integer.
- **Give back only an object that nothing else saw.** No pointer to it may be on the value stack, in another
  object, or in a variable that the function uses later. Give the objects back in the opposite order of
  their creation, so that their free block is one block again.
- **tools/session.txt types Ctrl-C into a sum of each kind.** Each sum sets `*sum*` if it comes to an end, and
  it must not.

## Integers: the compiler, the reader, the printer and the image

- **kernel/lisp/vm.c and lisp/native.lisp add, subtract and compare fixnums themselves.** They call the
  primitive for anything else, an overflow too.
- **The compiler knows nothing of the two integer kinds.** It folds no constants and rewrites no EQL into EQ.
  `word-of` in lisp/native.lisp takes integers of up to 60 bits.
- **The reader takes an integer of any length from the text (`read_long_number` in read.c).** It reads a long
  ratio there too. It reads each part of a complex number as any other number.
- **A token keeps 255 characters in the reader (`LISP_TOKEN_MAX`).** Since 0.0.284 it continues in the heap
  (`longer`, issue #520). So a name and a float can have any length. A float keeps 768 digits and a mark for a
  nonzero digit after them (kernel/lisp/float.c).
- **The printer gets the digits from `lisp_integer_digits`.** It writes the sign itself. FORMAT's `~D`, `~B`,
  `~O`, `~X` and `~R` go through the printer, so they take any integer.
- **A new object type is a new `FORMAT` in kernel/lisp/image.c.**

## Integers: tests

- **`integer_selftest` in kernel/lisp/lisp.c makes 470 pairs of integers by a fixed chance.** It holds each
  sum on them against the others by rules (`integer_rules`). It runs at each boot, in the ANSI program and
  under the sanitizers.
- **Know the other integer tests.** lisp.c has rows of `forms` and `refused` for the reader. It has rows of
  `evaluations` at the ends of the fixnums, and six of `compilations`. tools/language.txt types 56 forms at a
  kernel, with SBCL's answers.
- **A new function of integer.c gets a rule in `integer_rules`.** Of 55 mistakes planted in integer.c, the
  rules found the 53 that change an answer.

## Ratios in kernel/lisp/rational.c

Issue #282 is about this part. `DESIGN.md` has the decisions, "Ratios".

- **A ratio is a `LISP_RATIO` object of two integers in lowest terms.** The two have no common divisor. The
  lower one is 2 or more, and the upper one has the sign. A result with 1 below is the integer, so no rational
  has two forms. EQL, EQUAL, the hash tables and CASE rely on that.
- **Make a ratio only with `lisp_rational(top, bottom)`.** It makes a rational of any two integers, the lower
  one not zero. Nothing else outside kernel/lisp/rational.c makes a ratio.
- **`lisp_is_rational` takes integers and ratios, and `lisp_is_integer` takes integers only.** Code that takes
  each non-float for an integer is wrong since 0.0.159.
- **The reader's `lisp_number_syntax` gives the `enum lisp_number` of a token.** That is no number, an
  integer, a ratio or a float.
- **A function of rational.c returns NIL after it fails, with the error under way.** It takes rationals of
  either kind. `lisp_rational_compare` says 0 then, and so do `lisp_rational_divide_whole` and
  `lisp_ratio_float`. Check each result before the next step.
- **A C loop over many ratios collects where it holds on to nothing.** Nothing in rational.c reaches a safe
  point. A greatest common divisor makes an integer at each step, so a sum of long ratios leaves tens of
  kilobytes. `rational_selftest` collects. Without that the self-test grew the heap to 15 MiB, and the first
  session's saved world did not fit its disk.
- **A ratio and a float: `float_bits` makes the nearest float.** `order` compares the two as the rationals
  that they are. EQUALP and its hash use `lisp_ratio_double`. It says whether a ratio is a double float
  exactly, and it makes nothing in the heap.
- **LOG and RATIONALIZE follow SBCL 2.6.10's steps, so the answers are SBCL's.** LOG is in
  src/code/irrat.lisp, and RATIONALIZE in src/code/target-float.lisp. The source is on the Mac under
  /opt/homebrew/Cellar/sbcl. float.c has `LISP_FLOAT_LOG1P` for LOG.
- **Read the SBCL source before you change LOG or RATIONALIZE.** An older LOG from memory differed in the last
  digit of a double float.
- **The reader makes a ratio in `read_ratio`.** It makes a longer one in `read_long_number`. As in SBCL, a
  symbol comes from a sign under the line, a second slash or a point. The printer writes such a name between
  bars. `print_rational` writes both kinds of rational.
- **In lisp/clos.lisp RATIO is a row of the classes.** `class-set` knows the ratios as a set of their own.
  `bound` takes a ratio for the end of a range of RATIONAL, REAL or FLOAT.
- **lisp/clos.lisp does not export `rational`.** The kernel has the function, and the host tests refuse a name
  that is exported two times.
- **The image knows the ratio type (kernel/lisp/image.c).** `FORMAT` became 13 for it.

## Ratios: tests

- **`rational_selftest` in kernel/lisp/lisp.c holds 405 pairs against `rational_rules`.** It runs at each
  boot, in the ANSI program and under the sanitizers.
- **Know the other ratio tests.** lisp.c has rows of `forms` and `refused`. It has three rows of
  `evaluations` and six of `compilations`. tools/language.txt types 215 forms at a kernel.
- **The ANSI program runs the reader's rows and the two C self-tests.** It does not run `evaluations` or
  `compilations`. `make sanitize` and a boot run those.
- **`chance_integer` takes `INTEGER_PIECES` pieces at most.** One more wrote past its buffer, and only the
  stack protector of the host program found it.
- **Ask for a LOG or a power in double floats too.** A single float hides a lost digit. Of 68 planted
  mistakes, the self-tests stopped 40, `evaluations` and `compilations` 25, and three changed no answer.
- **The first planted round let four through, where the rows were thin.** The gaps were EQUALP of a ratio and
  a float that are not the same number, and LOG of a ratio close to 1.

## Complex numbers

Issue #437 is about this part. `DESIGN.md` has the decisions, "Complex numbers".

- **A complex number is a `LISP_COMPLEX` object of two reals of one kind.** The kinds are two rationals, two
  single floats or two double floats.
- **Make one only with `lisp_complex(real, imaginary)` in builtin.c.** It follows COMPLEX's rule for any two
  reals. For two rationals with no imaginary part it gives the rational. So no complex number is a rational,
  and EQL, EQUAL, the hash tables and CASE rely on that.
- **`lisp_complex` returns NIL when a part is NIL.** So the steps before it need no check of their own.
- **`lisp_is_real` takes integers, ratios and floats.** `is_number` in builtin.c takes those and complex
  numbers.
- **A function that orders numbers, or takes one apart, uses `REAL`.** `NUMBER(x)` lets a complex number in,
  and `REAL(x)` does not. A function that used `NUMBER` and then took its argument for a float or a rational
  is wrong since 0.0.160.
- **`sum_of` sends a sum with a complex number to `complex_sum`.** Its steps are SBCL's TWO-ARG-+, -, * and /
  in src/code/numbers.lisp of SBCL 2.6.10.
- **Do not use `sum_after` or `float_function_after` on an argument from Lisp.** `sum_after` is `sum_of` for
  numbers that an earlier step may have failed to make. NIL from Lisp would pass without an error.
- **SQRT, LOG, EXP, ABS, PHASE and a power follow SBCL's steps in src/code/irrat.lisp.** These are
  COMPLEX-SQRT, COMPLEX-LOG, CSSQS, REAL-EXPT and the cases of EXPT. The EXPT cases are in lisp/boot.lisp as
  `%complex-power`.
- **Read the source before you change one.** The case that a pair of numbers takes decides the last digit of
  a float.
- **float.c has `lisp_float_arctangent` and `lisp_float_hypotenuse`.** The first is the arc tangent of two
  numbers, and the second the root of a sum of two squares. Each gives the nearest double float. ATAN is a
  function since 0.0.182 (issue #415), and calls the first.
- **The reader makes a complex number of `#C` and a list of two reals (`read_sharp` in read.c).** The printer
  writes each part through `print_object`.
- **In lisp/clos.lisp COMPLEX is a row of the classes.** A set of types has an eighth part for the complex
  numbers, of three bits. The bit 1 is for rational parts, 2 for single floats and 4 for double floats.
- **`complex-kinds` makes those bits from the type of the parts.** The form `(complex bits)` is the type.
  lisp/clos.lisp does not export `complex`, because the kernel has the function.
- **The image knows the complex type (kernel/lisp/image.c).** `FORMAT` became 14 for it.

## Complex numbers: tests

- **Know the complex tests.** The file lisp.c has 20 rows of `evaluations`, 12 reader rows and seven rows that
  the reader refuses. There are 20 entries in tools/language.txt and ten checks in lisp/host/tests.lisp.
- **A row's answer is under 511 characters (`struct text`, lisp.c).**
- **In a row of `evaluations`, ask for `(symbol-name (type-error-expected-type c))`.** The rows run before
  lisp/clos.lisp loads. There the name of a type that C made prints with its package.
- **Ask tools/language.txt for no double float of ABS, EXP, LOG, EXPT, CIS or PHASE.** SBCL has the C
  library's answer there. Its last digit can differ.
- **tools/language.txt does not ask for `(imagpart -0.0)`.** SBCL 2.6.0 and 2.6.10 answer it differently.
- **An entry's answer is one line.** A newline in a printed string breaks the tool's count of answers.
- **Know where 76 planted mistakes were stopped.** The self-test stopped 50 and tools/language.txt 12. The 12
  include each mistake of lisp/clos.lisp, because the rows of `evaluations` run before that file loads. Three
  change no answer.
- **14 passed at first, where the rows were thin.** The gaps were EQUALP of two complex numbers and its
  table, and the sign of a zero. Others were a single float beside a double float, and double floats near
  1d300 and 1d-200, whose squares are too large or too small. Five rows ask for those now.
