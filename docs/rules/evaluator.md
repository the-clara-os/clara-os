# Rules: The evaluator and the compiler

This file has the rules for work on this part of ClaraOS: the evaluator, special forms, safe points, the compiler, the virtual machine, code for the processor, environments, macros, declarations, the self-test.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The evaluator and the compiler" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- The compiler (lisp/compiler.lisp) and its machine (kernel/lisp/vm.c).
  A compiled function means what the evaluator makes of its forms, and
  that is tested, not hoped: `compiler_selftest` (lisp.c) has every text
  of `evaluations` compiled and run at every boot from the files, and what
  comes back has to be the evaluator's answer. So a change to the
  evaluator, to builtin.c or to boot.lisp that gets a row in `evaluations`
  is tried compiled by that row; a text that has to differ once it is
  compiled goes into `compiled`, with what it gives then; and what only
  makes sense with a compiler, COMPILE and its kin, a function of one kind
  calling one of the other, goes into `compilations`, which the evaluator
  is given once the compiler is loaded. A new special form in eval.c gets
  a converter in `*special-forms*` and a generator, with the same count of
  parts: the host tests hold the two tables against each other. The texts
  are gone through four times at such a boot: by the evaluator; compiled
  by the compiler while the evaluator still walks it; compiled by the
  compiler once it has compiled itself and boot.lisp (`new_world`); and
  compiled and then translated, so that the processor runs them itself
  (`native_selftest`), with `compilations` in the last three. A text of
  `compilations` whose answer is another once it is translated, a listing,
  has a row in `translated`. So a text leaves nothing behind that
  the next round trips over: one that gives a function of the system's
  another meaning puts the old one back in an UNWIND-PROTECT.
- A compiled world. Once lisp/compiler.lisp has said that it is there
  (`clara:provide-compiler`), EVAL compiles the form it is given and LOAD
  every form that it reads (`lisp_eval_form`, eval.c), so whatever is
  typed or loaded is the machine's. `lisp_evaluate` in C is still the
  evaluator: the texts of the self-test go to it, so `(defun ...)` in a
  text of `compilations` makes a function that is walked, and `(eval
  '(defun ...))` a compiled one. lisp/boot.lisp and lisp/compiler.lisp are
  loaded twice when a machine starts from the files, walked and then
  compiled, the compiler first, so every form at the top of those two
  bears being evaluated twice: what lasts is in a DEFVAR, and nothing
  there adds to what the first load made, a PUSH onto a list, a counter.
  While compiler.lisp is loaded the second time the compiler is partly
  walked and partly compiled, and each definition has to work with either
  kind of every other. A file of the world is never walked: it is
  compiled a form at a time as it is loaded, so a macro stands before the
  first function that uses it, as in any file that is compiled. When the
  world is loaded, `new_world` goes through the heap and panics if a
  function or a macro is left that the evaluator would walk
  (`lisp_heap_functions`): something that the first load of one of the
  two files put into a table and the second did not replace, or something
  that is held from outside the heap, on the value stack, in the bindings,
  in `lisp_values` or in `g_unwind`. An exit that is over leaves nothing
  in `g_unwind`: the collector looks there, and a clause that stayed held
  on to its function and to all that the function's symbols lead to.
- EVAL and LOAD take the forms at the top level one at a time since 0.0.265
  (issue #627). These are the forms of a PROGN, an EVAL-WHEN with
  `:execute`, a LOCALLY, a MACROLET and a SYMBOL-MACROLET, and the expansion
  of a macro. `evaluate` in lisp/compiler.lisp does it for the two, and
  `top-level-parts` says which forms a form holds.
  - `evaluate` compiles each form inside its MACROLET, SYMBOL-MACROLET and
    LOCALLY forms again (`wrapped`). A form of the four types that is not
    correct goes to the compiler whole, and fails in its usual words.
  - `evaluate` itself calls the code of a form. A function between the two
    puts a frame into each backtrace, and the debugger entries of
    tools/session.txt count the frames.
  - `%compile-top-level` in lisp/boot.lisp has the same steps for
    COMPILE-FILE. A change to the steps of one is a change to the two.
  - The entries for EVAL are in tools/language.txt, which SBCL also answers.
    The entry for LOAD is in tools/session.txt, after the entry for a
    compiled file of form 1. It loads a source, the same source with
    `:print`, and its compiled file.
- A macro that compiled code makes is a function of the kind LISP_MACRO
  whose code is a compiled function of the whole form and of the
  environment that the form stands in (`convert-expander` in
  lisp/compiler.lisp, `expand` in eval.c); the evaluator's own has a
  lambda list and a body there. The compiled one takes its form apart
  with `destructure-bindings`, which is told who is doing it, for what an
  error says: the words are the ones of `bind` in eval.c, and the texts of
  `evaluations` about macros hold the two to one answer.
- MACRO-FUNCTION (lisp/boot.lisp) gives a function of a form and an
  environment. A macro that compiled code made is one, and so is one
  that `(setf (macro-function name) function)` made: the function is the
  macro's code, with T where the evaluator's own macro has its
  environment (`lisp_make_macro` in eval.c, `OP_DEFMACRO` in vm.c).
  `expand` calls such a macro with the form and the environment of the
  form, and MACRO-FUNCTION gives the same function back
  (`lisp_macro_function`). For a macro that the evaluator made it makes
  a closure that calls `%expand`, a new one at every call. Do not keep
  that closure where a world holds on to it, on a property list or in a
  table: the self-test makes macros while the evaluator still walks
  functions, and `new_world` panics over a walked function that is left.
- An environment, what a macro gets after `&ENVIRONMENT`, is a structure
  of two lists in the shape that the compiler keeps them
  (`lisp_make_environment` in eval.c, `environment` in
  lisp/compiler.lisp): the functions, `(name :MACRO . function)` or a
  function of FLET's, and the variables, `(name :SYMBOL-MACRO . form)`
  or a variable. `lisp_macroexpand_1`, `lisp_macro_in` and
  `lisp_environment` read those lists, so a change to what the compiler
  keeps in `env-functions` or `env-variables` changes the three with
  it. A walked macro finds its environment under its arguments: `expand`
  puts it there and `bind` reads `argv[-1]`, so a new caller of
  `apply_closure` for a macro puts one there too. SETF and RESTART-CASE
  ask for their environment: a macro in lisp/boot.lisp that expands a
  form of its caller's hands MACROEXPAND the environment. What SETF
  knows of a name (`%writer`, `%inside`) holds only where no function
  of FLET or LABELS and no macro of MACROLET has the name: ask `%known`
  and not the property list.
- `(declare (special name))` is in the evaluator an entry of a frame of
  variables whose value is `LISP_UNBOUND`: `lookup_variable` gives NULL
  for it, and the caller goes to the symbol. A special form that binds
  asks `special_declarations` of its body once and hands that to
  `bind_variable`; one that only has a body calls `declarations(body,
  &env)`. A new form that binds does both. In the compiler it is
  `(name . :special)` among `env-variables`, and `bind-name` takes the
  names of `body-specials`. A macro in lisp/boot.lisp that binds a
  variable around a body puts the body's declarations at the binding
  (`%split-body`), as DOLIST, DOTIMES and DO do: the suite asks that a
  declaration there is about the loop's variable.
- `bind` in eval.c takes eight arguments, which is what the registers of
  AArch64 hold. With a ninth the frame of `apply_closure` was 112 bytes
  for 96, and a walked function called itself 3272 deep where it had
  3454 (0.0.157). What `bind` can work out itself, as the list that a
  macro's arguments were spread from, it is not handed.
- Nine names that the standard calls macros are special forms here:
  DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER, DEFCONSTANT, LAMBDA,
  MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and HANDLER-CASE. The standard
  wants a macro definition for each, so the last field of a row of
  `specials` says what MACROEXPAND-1 makes of a form: `AS_ITSELF`
  nothing, `AS_FUNCTION` `(function form)`, which is LAMBDA's, and
  `AS_TWIN` the same form under a second name, the name after a `%`,
  internal in COMMON-LISP. The second name has a row of its own at the
  end of the table, with the same C function and `AS_ITSELF`: give it
  the first name's function object, and MACROEXPAND never ends.
  lisp/compiler.lisp adds the second names to `*special-forms*` where
  the substrate made their symbols, and the host tests hold a second
  name's row against its first name's. A new special form that the
  standard calls a macro gets `AS_TWIN`, a second row, and its name in
  the compiler's list of eight.
- The machine's instructions are a table in vm.c, with the enum above it
  in the same order, and a list in lisp/compiler.lisp, `*operations*`,
  which says for each what it does to the depth of the stack and what its
  operands are; lisp/host/vm.lisp is the same machine a second time, in
  Lisp. A new instruction goes into all of them in the same change, at the
  end, and raises `FORMAT` in image.c: a world that was saved holds its
  code. Code for the processor leaves a new instruction to the machine
  without being told (below), unless it makes a record or binds a special
  variable: then its name goes into `plain-p` of lisp/native.lisp. `check` in vm.c looks at every operand of code before it is made a
  function, by the kinds that the table gives them; it looks at an
  instruction's number before it uses it for anything.
- The instructions from `OP_CAR` on stand for a function in C, each under
  that function's name. One more of them is a row in both tables, a line
  `ONE` or `TWO` in vm.c, the name in the list of lisp/compiler.lisp that
  gives the symbols their `instruction`, and a place in the manual's
  sentence that names them. The line in vm.c says which arguments the
  instruction takes for itself and what it gives for them, which has to
  be what the function in builtin.c gives; anything else it leaves to the
  function (`known:`), which says what is wrong in its own words. It does
  its work only while its bit of `g_original` is set, and
  `lisp_set_function` is what keeps those bits: nothing else gives a
  symbol its function once the evaluator has started, and the host tests
  count the places in the sources that do.
- vm.c keeps what it holds on the value stack, like eval.c, which it
  shares its state with through eval.h: across `lisp_apply` and
  `safe_point` nothing that the collector has to find is in a C variable
  alone. The stress boot has the collector run at every safe point of
  compiled code, so that whatever does is found. A record on the stack is six words that
  the collector takes for values, so an address in one is a multiple of
  eight.
- Code for the processor (lisp/native.lisp, kernel/lisp/native.c, the two
  routines at the end of each entry.S). Translating is the rule
  (`clara.native:*translate*` is true): whatever the compiler makes is
  translated before it is run, and a world is the processor's through and
  through. lisp/native.lisp and the processor's file are loaded right
  after the compiler has compiled itself, as code for the machine; then
  `clara.native:translate-all` goes through the heap for every function
  that the machine still runs (`clara.unsafe:untranslated-code`),
  translates it, its own first, and has every function entered by the
  processor (`clara.unsafe:native-functions`). Nothing has to be done for a
  new file of the world: it is translated a form at a time as it is
  compiled. What must not be is a compiled function in the heap that the
  machine runs once the world is loaded: `new_world` panics at that, as
  it does at one that the evaluator would walk. The machine of vm.c stays:
  it does the instructions that this code leaves to it, it runs what is
  compiled while the variable is NIL, and the texts are run on it twice
  before the translator is loaded.
- What the compiler made is translated an instruction at a time, and an
  instruction is the machine's unless `instruction` or `known` in
  lisp/native.lisp writes it out: `(flush)` and `machine-step` have vm.c
  do that one instruction (`lisp_native_step`), by the piece of code that
  every function has for that behind it (`step-piece`). So a new
  instruction is right there without a line, and gets one only to be
  quick. What is written out does what the case in vm.c does, to the
  word: the same test of the arguments, the same count of values, the
  stack as deep afterwards. Where it finds arguments that it cannot do, it
  goes to the machine (`to-machine`) with the arguments on the stack as
  the machine would have found them, so nothing is changed before the
  last test has passed, and a sum that did not fit is taken back first.
  Every word of the kernel's is reached through :RT, by a number from
  `where`, and never by an address: a saved world's code has to be good
  for a kernel that lies somewhere else.
- A value that the machine would push is not pushed until it has to be
  (`*pending*`): `(:local n)`, `(:const n)` and `(:closed n)` are still to
  be fetched, and `(:reg)`, always the oldest, is in :A and nowhere else.
  An instruction that is written out takes its arguments with
  `arguments`, which brings them into :A and :B and pushes the rest, and
  says `result` when what it made is in :A. Everything else begins with
  `(flush)`. Nothing is pending where two ways through the code meet,
  which is at the instructions that `targets` finds, at a call, at a jump,
  or anywhere that the collector can look: nothing that it has to find is
  in a register across `:call-lisp`, a jump backwards or an instruction of
  the machine's, and :A to :F mean nothing after `:call-lisp`. The three
  functions in C that make an object (`:cons`, `:cell`, `:closure`) are
  no safe point and are called with what is in the registers. A
  comparison whose value only the next instruction wants, a JUMP-IF-NIL
  that nothing else jumps to, is written with it as one (`jump-after`,
  `*taken*`); and an instruction that stands for a function in C does not
  write that it made one value when the next one takes the value off the
  stack for itself (`value-made`): an instruction that reads the count of
  values, or leaves the value where it is, must not be put on that list.
- `machine` in vm.c is the machine three ways: a call from its arguments
  to its return (CALL), and for a call that the processor is in the
  middle of one instruction (STEP) or the way out when an exit is under
  way (UNWIND), each of which says where the code goes on. The place that
  a record names, `pad`, is the number of an instruction to the machine
  and a count of bytes into the code to the processor, which
  lisp/native.lisp writes into the instruction's word (`:word`); wherever
  the machine sets `pc` to one, it sets `landed`. A call of the
  processor's keeps the innermost record and the count of bindings in two
  words after its local variables, when its code makes either, and has
  no such words otherwise (`hidden`, `LISP_NATIVE_HIDDEN`): whoever makes
  such a call's variables, `machine` for a call from C, the code itself
  for a function of required parameters, `lisp_native_arguments` for any
  other, makes those two.
- `struct lisp_machine` (lisp.h) is all that such code knows of the
  kernel. `g_sp`, `g_unwind`, `g_bound`, `lisp_values`, `lisp_attention`
  and `g_original` are words of it under the names they always had. A
  word that the code is to read goes there, into the table of
  NATIVE-LAYOUT in native.c and into the stand-in of lisp/host/vm.lisp
  with the same number: the host tests hold the names of the two against
  each other. The two routines in entry.S take their few numbers from
  machine.h, which native.c holds against the structs.
- The code lies outside the heap (native.c): pieces in a region that is
  mapped to be run, written only by `put`, through the address that a
  page frame has as RAM. The heap's object for a piece is a LISP_NATIVE,
  and the collector's sweep frees the piece with it. What is written is
  followed by `arch_code_written`, or AArch64 goes on running what was
  there before.
- The two processors (lisp/arm64.lisp, lisp/x86-64.lisp) write the
  instructions of the processor that lisp/native.lisp makes up and lists
  at its top. A new one of those is written in both files, and gets a row
  in the host tests with the bytes that LLVM's assembler writes for it,
  for both: `echo 'add x9, x20, #32' | llvm-mc -triple=aarch64
  -show-encoding`, and `-triple=x86_64` with `leaq 32(%rbx), %r10`. How
  long an instruction is must not depend on where a label lies, and the
  first twenty bytes of a function's code are the same count on both
  (`NATIVE_LEAVE`, `NATIVE_FAST`). `sh tools/processor-code.sh arm64
  '(lambda (n) (+ n 1))'` shows what is made of a form, read back by
  LLVM.
- The processor's self-test is `native_selftest` (lisp.c), which runs
  when the language, the compiler and the translator are translated and
  before the rest of the world is loaded: the texts once more, which has
  to make code and has to send the processor into it; a function that
  calls itself and a loop that adds, of which next to nothing may be left
  to C (the answers are right, too, when every call and every instruction
  goes the long way, and then it is no quicker than the machine);
  functions of the machine's and of the processor's that call each other,
  with exits through both, and one of the machine's made the processor's
  with a closure that was made of it before; a loop and a function that
  calls itself, which have to stop for the collector; and at the end as
  many pieces of code in use as before the texts. On the stress boot
  there is a collection before the first fifty safe points that such code
  comes to after a function has been made of what the compiler made
  (`lisp_native_watched`, `lisp_p_make_compiled_function`): the compiler
  is such code too, and would use them up before a text had run. A loop
  without a call has to have one at each of its first fifty turns. A new
  place where code for the processor comes to a safe point gets a
  `watched_native()`. What that boot costs was guessed wrongly three
  times before it was measured (ROADMAP.md, "What a translated world costs
  CI"): to see where its time goes, start it with `NO_HVF=1` and print the
  time whenever build/boot-<name>.log has a new line. A form that is
  typed with a collection at every safe point is translated with one at
  every call of the translator's, which is seconds: tools/stress.txt
  types one translation and compiles its other forms for the machine.
- The way to the machine of an instruction that is written out, when its
  name was given another function, comes back with a value: for a
  comparison that was written with its jump, the jump is made there
  (`to-machine`). Only a text that gives such a name another function
  comes that way, since a comparison of what are no numbers is an error:
  `compilations` has one, which puts the names right with
  `cl::%set-symbol-function` and not with SETF, which is Lisp and
  compares while it expands.
  Under SBCL nothing of it runs: the tests there translate every function
  that the compiler's forms make, for both processors, and look at what
  can be seen without running it.
- A fault in such code says "code that the Lisp world made for the
  processor" where the kernel's would name a place in the image. On
  AArch64 x19 is `lisp_machine`, x20 the top of the value stack, x21 the
  call's local variables, with the function itself in the word under
  them, x22 its constants and x23 NIL; on x86_64 those are r15, rbx, rsi,
  r14 and rdi.
- Four things of the kernel's Lisp that lisp/native.lisp ran into. A file
  of the world is compiled a form at a time, so a DEFVAR has to stand
  before the first function that binds the variable, or the function
  binds a variable of its own and nobody sees the value. A call takes a
  word of the stack for each argument: `(apply #'vector items)` is not
  how a vector of thousands is made. `make-array` fills a vector with 0,
  here and under SBCL, and 0 is true: a vector of flags is made with
  `:initial-element nil`. (Without it every instruction counted as one
  that something jumps to, nothing stayed pending, the code was as long
  as before and every test passed: the host tests now hold the code of
  `fib` to a length.) And a variable that the compiler or the translator
  looks at counts when a form is compiled, which for a form that is typed
  is before any of it runs: `(let ((clara.native:*translate* nil)) (defun
  ...))` translates the function, and a SETQ on a line of its own, or the
  LET around a COMPILE or a LOAD, does not.
- The compiler counts the stack: every `emit` moves `*depth*` by what the
  table says, and `gen` puts it right after a form, whichever way the
  form's branches went. What code says it needs of stack is the deepest
  that got. The kernel's machine believes that; the one under SBCL counts
  the words and fails the run when code needs more, so a new generator is
  tried there first. Where the depth is not known as the code is written,
  the values of a form on the stack, no jump may leave: the forms there
  are converted behind a barrier (`behind`), and an exit from them goes by
  a tag and a record.
- compiler.lisp is in the world, so it is written in what the evaluator
  has, loads under SBCL as it stands, and names nothing of the substrate's
  that begins with a %, but for `cl::%setf-name` in `known-as` and
  `cl::%environment` in `environment`, under `#+clara` (below, under a
  function that SETF writes with; an environment is the substrate's to
  make): what
  compiled code needs done is an instruction, or a function of the
  compiler's own package (`key-tail`). What the
  compiler has to write into a form that it rewrites are three forms of
  its own, `%call`, `%fail` and `%raise`. Under SBCL a macro is expanded by
  SBCL, so the forms of the host tests keep to the special forms, to
  functions, and to the macros whose expansions are plain: WHEN, UNLESS,
  AND, OR, COND, DOLIST, DOTIMES, RETURN, and INCF and PUSH of a variable.
  SETF of anything else, CASE and LOOP with keywords are SBCL's own
  business there. A form in `same` is evaluated by SBCL too, so it cannot
  bind a name of Common Lisp's as a function.
- What DISASSEMBLE writes is in a session and in the manual, and a line
  of a session that begins with two spaces is one that is typed: a line of
  a listing begins with its number.
- lisp/boot.lisp is the part of the language written in Lisp, on top of
  the special forms (eval.c) and the functions in C (builtin.c). It is
  read in COMMON-LISP: a new definition there also goes into the `export`
  list at the top of the file, or no other package can call it, and a
  helper that nothing else should use has a name that begins with %. A
  macro's body runs when the macro is first used, so the order of the
  file matters only for what runs while it loads, DEFSETF for one. That
  is so the first time, when the evaluator walks the file; it is loaded a
  second time, compiled, once there is a compiler (a compiled world,
  above). Its last two parts are read in CLARA and in CLARA.UNSAFE. The host tests
  read the file as text and hold its names against SBCL's: keep a
  definition's `(defun ` and its like at the start of a line. CASE there
  compares a key that is a symbol or an integer with EQ, which compiled
  code does without a call; what a macro of this file expands into is
  what every file of the world runs, so it is worth a look at the
  instructions (`disassemble`).
- Counts (lisp/boot.lisp; Julio's issue #410; DESIGN.md has what was
  decided). DOTIMES hands a count that is not written out as an integer
  through %TIMES when the loop begins, a function in C (builtin.c) that
  gives an integer back and refuses anything else. What stands in that
  macro is what every loop of the world compiles and runs. A function
  in Lisp in that place, and the same look written out into the loop,
  each cost the boot that collects at every safe point 2%: the first is
  a safe point at the start of every loop that runs, and the second is
  four forms more that the session of that boot compiles and translates
  for each of its two loops. Measure that boot, four at once, before
  anything is added to the macro. NTH, NTHCDR and the place that SETF
  writes walk with %NTHCDR, which refuses a count that is no integer,
  or is below zero, under the name that it was called by, and is
  written without a macro, which the evaluator would work out again at
  every call. What they and %TIMES refuse is a TYPE-ERROR with the
  count for its datum, as it is in SBCL. The evaluator's texts hold what
  DOTIMES says, and tools/language.txt what NTH and NTHCDR say: a text
  that ends in an error is the dearest kind for that boot, and one more
  of them is not put there for words that the transcript holds.
- A text of the self-test (`evaluations`, kernel/lisp/lisp.c) has two
  rules since 0.0.256.
  - It gives the same answer in a world with lisp/boot.lisp only and in
    a full world. The first boot runs it in the first, and
    `(cl::%self-test)` runs it in the second (tools/resumed.txt).
    `(make-sequence '(array t (*)) 2)` was an error in the first and a
    vector in the second, and the resumed boot stopped.
  - It does not read the name of a type that COMMON-LISP does not
    export at that time. `%TYPE-OF` exports INTEGER the first time that
    it answers with it. A text that reads `integer` before that makes
    a second symbol, and each later text prints `COMMON-LISP:INTEGER`.
    Every first boot then stops. FUNCTION is external from the start.
- The self-test's own package is the system's (`CLARA.SELF-TEST`), so a
  name that a text defines there is a name of the system's. TRACE
  refuses a function of the system's, and DEFUN refuses `(setf name)`
  for a place of the system's (issues #577 and #277). A text that
  needs a name of a program's own writes it in no package: one time
  with a label of the reader, `#1=#:name`, and then as `#1#`. Such a
  text does not put its names into COMMON-LISP-USER. A function that
  stays there
  is one that the evaluator walks, and the boot stops with "functions
  and macros are still the evaluator's to walk".
- A function `(setf name)` for a place of the system's is refused
  (issue #277, 0.0.324). `%own-place-p` (lisp/boot.lisp) is the one
  test. The evaluator asks it in `define` and `local_functions`
  (`place_of_its_own`, eval.c), the compiler in `function-name`, and
  the object system in `refuse-function`. `%system-name-p` stands
  before it in the file, because the evaluator calls it at the first
  `(defun (setf ...))` of lisp/boot.lisp. A place that no function
  writes says "the function (SETF NAME) is not defined", an
  UNDEFINED-FUNCTION (issue #276, 0.0.323).
- What the compiler does at a DEFUN, the evaluator does too. The
  program that answers the ANSI suite walks a DEFUN that is typed at
  it, and a kernel compiles one. A DEFUN of a traced name calls
  `%retraced` from `define` (eval.c) and from the form that `c-defun`
  makes (issue #577, 0.0.331). The check of a clause of HANDLER-CASE is
  in `sf_handler_case` and in `c-handler-case`, with the same words
  (issue #465, 0.0.328).
- A function that SETF writes with, `(setf name)`, lives in a symbol that
  the name keeps under `cl::%setf`, and that keeps the name under
  `cl::%setf-of` (Julio's issue #70; DESIGN.md has what was decided).
  `lisp_setf_symbol` in eval.c is the one place that makes that symbol,
  and `cl::%setf-name` is the same in Lisp. Whatever takes the name of a
  function takes `(setf name)` through it: `define`, `sf_function` and
  `local_functions` in eval.c, `p_fboundp`, `c-defun`, `c-function`,
  `c-flet` and `c-labels` (`known-as`, lisp/compiler.lisp), COMPILE and
  DISASSEMBLE (`%function-symbol`, lisp/boot.lisp), and lisp/clos.lisp
  (`function-symbol`). A new form or function that takes such a name
  goes the same way, and gets a row in `evaluations` beside the others.
  The function has the name as it was written, a list: `fn->name` and
  the name of code are a symbol, `(setf symbol)` or NIL, so what reads
  either looks before it takes it for a symbol (`translate-all`,
  lisp/native.lisp, did not, and no boot from the files noticed: what
  the texts of the self-test define is gone before anything is
  translated, so tools/resumed.txt types such a function while nothing
  is translated, and has everything translated after it). An error
  names the function by that list
  too, `undefined_function` in eval.c, which is given the symbol. `%setf`
  calls the symbol when the name has one as the form is expanded, also
  when it has no function yet, so that a function of FLET's is called;
  and has `%setf-function` look for it when the form runs otherwise,
  with the error of a call of a function that is not defined. The two
  paths say the same from 0.0.323 (issue #276): "the function (SETF
  NAME) is not defined", an UNDEFINED-FUNCTION with that name.
  FBOUNDP makes no symbol. DEFSETF comes first:
  a reader with a writer of that kind never gets as far. After it comes
  the table of the places that are the car or the cdr of what another
  reader gives (`%inside`, lisp/boot.lisp): the names from CAAR to
  CDDDDR that have no writer of their own, and FOURTH (Julio's issue
  #339). `(setf (cddr l) v)` is `(%set-cdr (cdr l) v)`, so a place of
  that kind is a line of the table and no function. Under SBCL the
  compiler knows such a function by its name, which SBCL's FDEFINITION
  takes and SBCL's SETF asks for.
- FDEFINITION (lisp/boot.lisp, Julio's issue #275, 0.0.186) is the way
  from a name of either kind, a symbol or (SETF symbol), to its
  function, for a file of the world too: lisp/native.lisp asks it and
  names nothing that begins with a %. Its SETF goes through
  `%set-symbol-function`, as SYMBOL-FUNCTION's does.
- SYMBOL-MACROLET is in the evaluator (`sf_symbol_macrolet`, a frame of
  the kind SYMBOL_MACROS) and in the compiler (`c-symbol-macrolet`, a
  variable that is `(:symbol-macro . form)`). `lookup_variable` says that
  a name stands for a form by the lowest bit of the address it returns,
  and not through a variable of its caller's: `eval_car` has a frame on
  the stack for every form inside a form, and with one more word in it
  a function called itself 3110 deep where it had 3456. Look at that
  line of the boot report after any change there.
- A text of the self-test cannot print REAL: lisp/clos.lisp exports
  it, and the self-test runs before that, so it prints as
  `COMMON-LISP::REAL` there and as `REAL` in the host program, which
  tools write the answers from.
- `*MACROEXPAND-HOOK*` since 0.0.222 (issue #512; DESIGN.md,
  "`*MACROEXPAND-HOOK*`"). Whatever expands calls the hook: in
  kernel/lisp/eval.c `hooked()` says whether there is one and
  `through_hook` calls it; in lisp/compiler.lisp `expand-with` and
  `expand-symbol` do. A new way to expand goes through one of them.
  `%hooked-expansion` (lisp/boot.lisp) is walked before the world is
  compiled: it binds the variable back to FUNCALL around its own COND,
  or expanding that COND comes back to it without end.
- DEFINE-SYMBOL-MACRO since 0.0.221 (issue #511). A symbol has a third
  flag, `LISP_SYMBOL_MACRO` (kernel/lisp/lisp.h), beside special and
  constant, and its form under the property `%symbol-macro`. Whatever
  reads or sets a variable that no frame binds asks `symbol_macro_of`
  first (kernel/lisp/eval.c: `eval_car`, `sf_setq`,
  `lisp_macroexpand_1`); the compiler asks MACROEXPAND-1
  (`convert-variable`, `c-setq`). Whatever makes a symbol special
  refuses one with the flag (`define_variable`, `sf_defconstant`,
  `OP_DEFVAR`, `OP_DEFCONSTANT`).
- Declarations since 0.0.255 (issue #623). DESIGN.md has the decisions
  in "Declarations (#623, 0.0.255)". A symbol has a fourth flag,
  `LISP_DECLARATION` (kernel/lisp/lisp.h). A declaration with such a
  name says nothing and gets no warning.
  - The ten names of the standard have the flag from the start
    (kernel/lisp/eval.c). `%mark-declaration` gives it to a name that
    PROCLAIM gets with DECLARATION, to the name of a type, and to a
    name after its one STYLE-WARNING.
  - The evaluator (`declarations`, kernel/lisp/eval.c), the compiler
    (lisp/compiler.lisp) and PROCLAIM give a declaration with no flag
    to `%unknown-declaration` (lisp/boot.lisp). Nothing else says the
    warning.
  - Each form that defines a type calls `%no-declaration` first, and
    PROCLAIM asks `%names-type`. A new form that defines a type does
    the same.
  - An entry about the warning goes into tools/session.txt. SBCL
    signals a WARNING for such a declaration, and the host twin of
    `no-declaration` (lisp/host/objects.lisp) does nothing.
  - EVAL and LOAD compile in a full world, so the check of the
    evaluator runs there only for `(cl::%self-test)`. One text of the
    self-test holds it, the one with `sloth-623`.
- Compiler macros since 0.0.220 (issue #514; DESIGN.md, "Compiler
  macros"). `convert-cons` (lisp/compiler.lisp) asks `compiler-expand`
  about a call of a function for everybody and `compiler-expand-funcall`
  about `(funcall #'name ...)`, after the functions and macros in sight
  and the special forms, before the macros of the world. A new way to
  convert a call asks them too. A body's `notinline` and `inline` go
  into the environment's `notinline` slot through `declare-inlining`,
  which `convert-body` and `convert-function` call: a form with a body
  of its own converts it with one of the two. `INLINE` and `NOTINLINE`
  are exported symbols of the language now; the other names of
  declarations are not, and the code that reads them compares nothing.
- Places of a program's own since 0.0.219 (issue #513; DESIGN.md,
  "Places of a program's own"). A name's expander is under `%expander`
  and comes before `%writer`, `%inside` and the rest in `%setf` and
  `%place` (lisp/boot.lisp). `%place` gives such a place as
  `(%expanded-place reader stores writer)`: a macro that takes a place
  apart with `%place` writes what it got with SETF and with nothing
  else, or a program's place is read where it should be written.
- A safe point is `safe_point()` in eval.h, a look at `lisp_attention`,
  and `attend()` in eval.c is the call behind it. Whatever brings about
  something for a thread to see at a safe point sets that word: the
  allocator when it is time to collect, a thread that queues for the
  runtime, whoever stops or interrupts a thread, an interrupt. `attend`
  clears it before it looks at anything, and what is still to be answered
  when it returns sets it again. The timer sets it at every tick, so a
  place that forgets to shows as a wait of up to a hundredth of a second
  and not as a machine that hangs: what finds it is a test that wants the
  thing seen at once, like the loop of `new_world` that makes lists in
  less than a tick and has to collect.
- Evaluating is coming to a safe point: `lisp_apply` is one, and so is
  GO. So across any call of `eval_car`, `progn`, `lisp_eval` or
  `lisp_apply`, an object that has to survive is on the evaluator's value
  stack (`*g_sp++ = x`, or `lisp_push` in a loop, which looks for room),
  not in a C variable: the frame a special form made, the arguments so
  far, a list being built. Forms need no pushing; they hang from the
  function being called. Whatever a function pushes or binds it gives
  back on every way out (`g_sp = base`, `unbind(bound)`):
  `lisp_evaluate` panics when the stacks are not where they were.
- After every one of those calls, look at `g_unwind.to` (or
  `lisp_unwinding()` outside eval.c) and return when it is set: a
  RETURN-FROM, a GO, a THROW or a condition is on its way out, and the
  value in hand means nothing.
- Report an error from C with `return lisp_fail("... ~S ...", x)`. ~S
  and ~A take a `lisp`, ~Z takes a C string. Say what went wrong in
  words, the way the fault reports do. `lisp_fail` makes a condition of
  the type ERROR. Where a program would want to tell the error apart,
  `lisp_fail_as("UNBOUND-VARIABLE", "NAME", x, "...")` makes one of a
  type that lisp/boot.lisp defines, with a slot or with NULL for none.
  A full stack or heap is a STORAGE-CONDITION, which no handler for
  errors takes.
- Make a TYPE-ERROR in C with `lisp_type_error(x, lisp_type("INTEGER"),
  "...", ...)`, never with `lisp_fail_as`: the condition needs both what
  was given and the type that was wanted (issue #476). `lisp_type` reads
  a type from a text, as Common Lisp writes it: `"LIST"`, `"(INTEGER
  0)"`, `"(OR STRING NULL)"`. A `#` in the text stands for the next
  `int64_t` argument: `lisp_type("(INTEGER 0 (#))", length)`. The
  object must not be of the type you name: a handler counts on that,
  and so do the ANSI suite's tests of errors.
- LDB and MASK-FIELD are places by a property of the name, `%deposits`,
  which names the function that puts the bits back (`%setf` and
  `%place`, lisp/boot.lisp). A byte specifier is a cons of the size and
  the position.
- GETF is a place by its name (`%getf-place-p`, with a branch in
  `%setf` and one in `%place`, lisp/boot.lisp; issue #494). `%putf`
  writes the value into the list when the list has the indicator, and
  gives a longer list when it has not. SETF writes the place inside
  with what `%putf` gives. Keep the order: the forms inside the place,
  the indicator, the default, the new value. SBCL refuses an FLET of
  GETF, so the self-test alone holds that such a GETF is no place.
  DEFINE-SETF-EXPANDER is not there (#513).
- SUBSEQ is a place by a writer that DEFSETF names (`%set-subseq`,
  lisp/boot.lisp; issue #550, 0.0.188). SETF hands the writer the
  place's arguments and then the new value, so its third argument is
  the end or the new sequence: it tells them apart by whether a fourth
  is there. REPLACE does the work. There is no function `(setf
  subseq)`, as SBCL has none.
- A DEFCONSTANT of lisp/boot.lisp whose value is a list gives the list
  that the name has already when it has one (LAMBDA-LIST-KEYWORDS,
  issue #552): the file loads twice, and a second list of the same
  elements is another value, which DEFCONSTANT refuses.
- A text of `compilations` is compiled whole before any of it runs: a
  LET of a variable that a DEFVAR of the same text makes special binds
  a lexical variable. Put such a LET inside an EVAL.
- A text of `compilations` runs before the compiler is compiled: what
  it compiles, the evaluator compiles. A function of 4,095 parameters
  took half a minute there on an emulated machine, in every first boot
  (0.0.194, where CI stopped the first x86_64 boot at its 180 s). Keep
  what such a text compiles small, and put the large case into
  tools/language.txt, which is typed at a world that is compiled. Time
  the first x86_64 boot against main's after new texts
  (`tools/boottest.sh x86_64`, two minutes).
- The self-test holds an answer of up to 511 characters: a text whose
  answer is longer fails at every boot. And its texts are read in
  CLARA.SELF-TEST, a package of the system's: what treats the system's
  names another way, as TRACE and FMAKUNBOUND do, is tested there with
  symbols of no package (`make-symbol`).
- SPECIAL-OPERATOR-P (lisp/boot.lisp, issue #500, 0.0.199) is true of
  the standard's 25 names alone. A new special form of eval.c that the
  standard calls a macro needs a MACRO-FUNCTION, or the function calls
  it a special operator.
- A new special form is a function `sf_name(args, env)` in eval.c and a
  row in `specials`: how many subforms it takes, and whether it passes on
  the values of a form inside it. A new function in C is a `PRIMITIVE` in
  builtin.c and a row in `lisp_primitives`: its name, external in
  COMMON-LISP unless it begins with %, and how many arguments it takes.
  `lisp_wants("a list", "LIST", x)` is the TYPE-ERROR for an argument of
  the wrong kind: the words for a person, then the type for a program.
  Name the type exactly: everything the function refuses there is
  outside it, and everything it takes is inside. Pass NULL where Common
  Lisp has no name for what you want (a lock, a list of strings): the
  condition then names NIL, the type that nothing is of.
  `lisp_wants_type` takes a type that you worked out with `lisp_type`,
  and `lisp_wants_end(list, end)` refuses a list that ends with
  something other than NIL. A function that calls a function it was given is written in
  Lisp, in boot.lisp, so that C never holds a list across the call. A
  name that begins with `CLARA:` or `CLARA.UNSAFE:` is in that package;
  the functions of thread.c and unsafe.c are declared in lisp.h with
  `LISP_PRIMITIVE` and have their rows in the same table. Whatever goes
  into CLARA or CLARA.UNSAFE needs its stand-in in lisp/host/clara.lisp
  in the same change, and a name in COMMON-LISP has to be Common Lisp's:
  the host tests read the tables and fail otherwise.
- Nothing in C writes to the console for Lisp. The printer makes a
  string (`PRIN1-TO-STRING`, `%FORMAT`), and the function that writes,
  which is Lisp, in boot.lisp, hands it to a stream. `kprintf` is for the
  boot report and for a panic: once the console in Lisp has the screen,
  what the substrate prints goes to the serial port only.
- A Lisp form that is not what it should be must not take the kernel
  down. In eval.c `car` and `cdr` give NIL for anything but a cons; use
  them, or look with `lisp_is_cons` first, wherever a form's shape is not
  yet known.
- `lisp_selftest` (kernel/lisp/lisp.c) runs at every boot: new syntax gets
  a line in `forms`, with the text and its print, and whatever has to be
  refused gets one in `refused`. It reads in a package of its own, so
  that its symbols do not stay in COMMON-LISP-USER. `eval_selftest` runs
  after boot.lisp is loaded: anything new in the evaluator, in builtin.c
  or in boot.lisp gets a line in `evaluations`, a text and what
  evaluating it gives, the values with a space between them or `error: `
  and the text of the error. Every wrong answer is printed before the
  panic. `collector_selftest` runs before boot.lisp is loaded, and a text
  that has to do with what the evaluator holds calls `(cl::%collect)`
  in the middle. A text whose answer depends on the machine, its ports
  or its screen, goes into `either`, with both answers. The texts are
  evaluated again with a collection at every safe point, and every call
  of a function in Lisp is one, so a text that goes round a thousand
  times costs seconds where the machine is emulated. After the texts the
  evaluator has to collect without being asked, which it does when as
  much has been made as was in use: `eval_selftest` makes lists by the
  thousand until it has, and no fixed number of them, since what is in
  use grows with boot.lisp and with the texts (5000 lists were enough
  until 0.0.79, and were not once boot.lisp was a tenth longer).
  Threads in a text
  have to be made to overlap, with `clara:thread-yield` or an event:
  left alone, each finishes within its first turn. After a change to
  eval.c, look at how deep a function can call itself, in the boot
  report: when the compiler stops inlining a function on that path, a
  third of the depth is gone. After a change to the runtime, break it on
  purpose and see that the boot notices, and after a change to a file in
  lisp/ that the host tests do; ROADMAP.md lists what was tried, under the
  slow test mode. Doing that for the evaluator found a text that could
  not fail. When a source is patched for such a check, delete the object
  that was built from it before `make`, and the kernel image with it:
  make goes by the second, and a patch written in the second of the last
  build is not built, or built and not linked, so the check passes on
  the kernel that was there before.
- kernel/lisp/self-test.lisp is a file with a mistake in it, which the
  build puts on the boot volume beside lisp/boot.lisp and the evaluator's
  self-test loads. A text that needs a file to load finds one there.
