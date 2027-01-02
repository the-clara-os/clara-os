# Rules: The evaluator and the compiler

This part of ClaraOS is the evaluator, the special forms, safe points, the compiler and the virtual
machine. It also has code for the processor, environments, macros, declarations and the self-test.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The evaluator and the compiler" of `DESIGN.md` has the decisions.

## The compiler (`lisp/compiler.lisp`) and its machine (`kernel/lisp/vm.c`)

- **A compiled function means what the evaluator makes of its forms.** A test holds this. At each boot from
  the files, `compiler_selftest` (`lisp.c`) compiles and runs each text of `evaluations`. Each answer must
  be the answer of the evaluator.
- **Put each text in the right table.** A change to the evaluator, to `builtin.c` or to `boot.lisp` that
  gets a row in `evaluations` is also tried compiled by that row. A text whose answer differs once it is
  compiled goes into `compiled`, with its compiled answer. A text that only makes sense with a compiler goes
  into `compilations`. Examples are COMPILE and its kin, and a function of one kind that calls one of the
  other kind. The evaluator gets `compilations` once the compiler is loaded.
- **The code of a function has 14 items, and `LISP_CODE_VARIABLES` is the last (issue #456).** A new item
  goes at the end and raises `FORMAT` in image.c. `code-p` in the host tests and two checks in
  lisp/host/vm.lisp count the items.
- **An item of `LISP_CODE_VARIABLES` is a name, `(name)` for a cell, or `(name . T)` for a variable that an
  inner function copies.** In vm.c use `name_in` and `in_cell`, never `lisp_is_cons` alone (issue #727).
- **Keep no name in no package where no form can name it.** Such a name, which a macro made with GENSYM,
  costs a symbol and a string for each variable. `variable-names` writes NIL for it, or `(NIL)` for such a
  variable in a cell (issue #729).
- **A cache of the compiler keeps only names of COMMON-LISP.** A cache that keeps objects of the compiler
  keeps their symbols, and with them the functions and values of a package that is gone. The native
  self-test counts the pieces of code and finds it (`shared-names`, `*names-made*`).
- **A cache of the other undeletable packages gives nothing back (issue #739).** Sharing the vectors whose
  names are all of KEYWORD, COMMON-LISP-USER, CLARA or CLARA.UNSAFE keeps no gone symbol, but the heap in
  use at a first prompt is 5,689 KiB either way. The 9 KiB that the share of every package would reclaim is
  in the names of deletable packages, which a cache keeps alive after they are gone. Only a hook that empties
  the cache on DELETE-PACKAGE, in lisp/boot.lisp, could reclaim it safely.
- **A new special form in `eval.c` gets a converter in `*special-forms*` and a generator, with the same
  count of parts.** The host tests hold the two tables against each other.
- **The texts go through four rounds at such a boot.** First the evaluator runs them. Then the compiler
  compiles them while the evaluator still walks the compiler. Then the compiler compiles them after it
  compiled itself and `boot.lisp` (`new_world`). Last, they are compiled and translated, so that the
  processor runs them itself (`native_selftest`). `compilations` is in the last three rounds.
- **A text of `compilations` whose answer differs once it is translated has a row in `translated`.** An
  example is a listing.
- **A text leaves nothing behind for the next round.** A text that gives a system function another meaning
  puts the old one back in an UNWIND-PROTECT.

## A compiled world

- **After `lisp/compiler.lisp` calls `clara:provide-compiler`, EVAL and LOAD compile.** EVAL compiles the
  form that it gets, and LOAD each form that it reads (`lisp_eval_form`, `eval.c`). So all that is typed or
  loaded runs on the machine.
- **`lisp_evaluate` in C is still the evaluator.** The texts of the self-test go to it. So `(defun ...)` in a
  text of `compilations` makes a walked function, and `(eval '(defun ...))` makes a compiled one.
- **Each top-level form of `boot.lisp` and `compiler.lisp` must bear two loads.** When a machine starts from
  the files, `lisp/boot.lisp` and `lisp/compiler.lisp` are loaded twice. First they are walked, then they
  are compiled, the compiler first. Keep what lasts in a DEFVAR. Nothing there may add to what the first
  load made, such as a PUSH onto a list or a counter.
- **Each definition of `compiler.lisp` works with both kinds of the others.** During the second load the
  compiler is partly walked and partly compiled.
- **A file of the world is never walked.** It is compiled a form at a time as it loads. So a macro stands
  before the first function that uses it, as in any compiled file.
- **`new_world` panics at a function that the evaluator would walk.** When the world is loaded,
  `new_world` goes through the heap for such functions and macros (`lisp_heap_functions`). One cause is a
  table entry that the first load of the two files made and the second load did not replace. Another cause
  is an object held from outside the heap: on the value stack, in the bindings, in `lisp_values` or in
  `g_unwind`.
- **An exit that is over leaves nothing in `g_unwind`.** The collector looks there. A clause that stayed
  there held on to its function and to all that the symbols of the function lead to.

## EVAL and LOAD at the top level (since 0.0.265, issue #627)

- **EVAL and LOAD take the top-level forms one at a time.** These are the forms of a PROGN, an EVAL-WHEN
  with `:execute`, a LOCALLY, a MACROLET and a SYMBOL-MACROLET. The expansion of a macro counts too.
  `evaluate` in `lisp/compiler.lisp` does it for the two. `top-level-parts` says which forms a form holds.
- **`evaluate` compiles each form inside MACROLET, SYMBOL-MACROLET and LOCALLY again (`wrapped`).** A form
  of the four types that is not correct goes to the compiler whole, and fails in its usual words.
- **`evaluate` calls the code of a form itself.** A function between the two puts a frame into each
  backtrace, and the debugger entries of `tools/session.txt` count the frames.
- **`%compile-top-level` in `lisp/boot.lisp` has the same steps for COMPILE-FILE.** A change to the steps
  of one is a change to the two.
- **Where the entries are.** The entries for EVAL are in `tools/language.txt`, which SBCL also answers. The
  entry for LOAD is in `tools/session.txt`, after the entry for a compiled file of form 1. It loads a
  source, the same source with `:print`, and its compiled file.

## Macros and environments

- **A macro that compiled code makes is a LISP_MACRO whose code is a compiled function of the whole form
  and its environment.** See `convert-expander` in `lisp/compiler.lisp` and `expand` in `eval.c`. The macro
  of the evaluator has a lambda list and a body there.
- **A compiled macro takes its form apart with `destructure-bindings`, in the words of `bind`.**
  `destructure-bindings` is told who calls it, for the words of an error. The words are the ones of `bind`
  in `eval.c`. The texts of `evaluations` about macros hold the two to one answer.
- **MACRO-FUNCTION (`lisp/boot.lisp`) gives a function of a form and an environment.** A macro that
  compiled code made is one. So is a macro that `(setf (macro-function name) function)` made. The function
  is the code of the macro, with T where the macro of the evaluator has its environment
  (`lisp_make_macro` in `eval.c`, `OP_DEFMACRO` in `vm.c`).
- **`expand` calls such a macro with the form and its environment.** MACRO-FUNCTION gives the same
  function back (`lisp_macro_function`).
- **Do not keep the closure of MACRO-FUNCTION for a walked macro.** For a macro that the evaluator made,
  MACRO-FUNCTION makes a closure that calls `%expand`, a new one at each call. Do not keep that closure
  where a world holds on to it, on a property list or in a table. The self-test makes macros while the
  evaluator still walks functions, and `new_world` panics over a walked function that is left.
- **An environment is a structure of two lists in the shape of the compiler.** This is what a macro gets
  after `&ENVIRONMENT` (`lisp_make_environment` in `eval.c`, `environment` in `lisp/compiler.lisp`). The
  functions are `(name :MACRO . function)` or a function of FLET. The variables are
  `(name :SYMBOL-MACRO . form)` or a variable.
- **A change to `env-functions` or `env-variables` changes three C functions.** `lisp_macroexpand_1`,
  `lisp_macro_in` and `lisp_environment` read those lists.
- **A walked macro finds its environment under its arguments.** `expand` puts it there and `bind` reads
  `argv[-1]`. So a new caller of `apply_closure` for a macro puts one there too.
- **A macro of `lisp/boot.lisp` that expands a form of its caller hands MACROEXPAND the environment.** SETF
  and RESTART-CASE ask for their environment.
- **Ask `%known`, not the property list.** What SETF knows of a name (`%writer`, `%inside`) holds only where
  no function of FLET or LABELS and no macro of MACROLET has the name.

## Special declarations

- **In the evaluator, `(declare (special name))` is a frame entry with the value `LISP_UNBOUND`.**
  `lookup_variable` gives NULL for it, and the caller goes to the symbol.
- **A special form that binds asks `special_declarations` of its body once and hands that to
  `bind_variable`.** A form that only has a body calls `declarations(body, &env)`. A new form that binds
  does both.
- **In the compiler a special declaration is `(name . :special)` among `env-variables`.** `bind-name`
  takes the names of `body-specials`.
- **A binding macro of `lisp/boot.lisp` puts the declarations of the body at the binding.** It uses
  `%split-body`, as DOLIST, DOTIMES and DO do. The suite asks that a declaration there is about the
  variable of the loop.

## `bind` (`eval.c`)

- **`bind` takes eight arguments, the count that the registers of AArch64 hold.** With a ninth, the frame
  of `apply_closure` was 112 bytes for 96. A walked function then called itself 3272 deep where it had
  3454 (0.0.157). Do not hand `bind` what it can work out itself, such as the list that the arguments of a
  macro were spread from.

## Special forms that the standard calls macros

- **Nine standard macros are special forms here.** They are DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER,
  DEFCONSTANT, LAMBDA, MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and HANDLER-CASE. The standard wants a macro
  definition for each.
- **The last field of a row of `specials` says what MACROEXPAND-1 makes of a form.** `AS_ITSELF` makes
  nothing. `AS_FUNCTION` makes `(function form)`, which is the one of LAMBDA. `AS_TWIN` makes the same form
  under a second name: the name after a `%`, internal in COMMON-LISP.
- **The second name has its own row at the end of the table.** That row has the same C function and
  `AS_ITSELF`. If you give it the function object of the first name, MACROEXPAND never ends.
- **The compiler and the host tests know the second names.** `lisp/compiler.lisp` adds them to
  `*special-forms*` where the substrate made their symbols. The host tests hold the row of a second name
  against the row of its first name.
- **A new special form that the standard calls a macro gets `AS_TWIN`.** It also gets a second row, and
  its name in the list of eight of the compiler.

## The instructions of the machine

- **A new instruction goes into all tables, at the end, in the same change.** The instructions are a table
  in `vm.c`, with the enum above it in the same order. They are also a list in `lisp/compiler.lisp`,
  `*operations*`. It says for each what it does to the depth of the stack and what its operands are.
  `lisp/host/vm.lisp` is the same machine again, in Lisp.
- **A new instruction raises `FORMAT` in `image.c`.** A saved world holds its code.
- **The name of a new instruction that makes a record or binds a special variable goes into `plain-p` of
  `lisp/native.lisp`.** Processor code leaves any other new instruction to the machine without being told.
  See the section "An instruction is the machine's unless it is written out".
- **`check` in `vm.c` looks at each operand before code becomes a function.** It uses the kinds that the
  table gives the operands. It looks at the number of an instruction before it uses it for anything.
- **The instructions from `OP_CAR` on stand for C functions.** Each has the name of its function. One more
  of them is a row in both tables and a line `ONE` or `TWO` in `vm.c`. Its name goes in the list of
  `lisp/compiler.lisp` that gives the symbols their `instruction`. It gets a place in the sentence of the
  manual that names them.
- **The line in `vm.c` must give what the function in `builtin.c` gives.** The line says which arguments
  the instruction takes for itself and what it gives for them. It leaves all else to the function
  (`known:`), which says what is wrong in its own words.
- **Only `lisp_set_function` sets the bits of `g_original`.** Such an instruction does its work only while
  its bit of `g_original` is set. Nothing else gives a symbol its function once the evaluator has started.
  The host tests count the places in the sources that do.
- **`vm.c` keeps what it holds on the value stack, like `eval.c`.** The two share their state through
  `eval.h`. Across `lisp_apply` and `safe_point`, nothing that the collector must find is in a C variable
  alone. The GC stress boot runs the collector at each safe point of compiled code, so that it finds each
  such mistake.
- **An address in a stack record is a multiple of eight.** A record on the stack is six words that the
  collector takes for values.

## Code for the processor (`lisp/native.lisp`, `kernel/lisp/native.c`, `entry.S`)

- **Translation is the rule.** `clara.native:*translate*` is true. All that the compiler makes is
  translated before it runs, so a world is the processor's through and through. The code also has two
  routines at the end of each `entry.S`.
- **The translator loads right after the compiler compiles itself.** `lisp/native.lisp` and the file of the
  processor load as code for the machine. Then `clara.native:translate-all` goes through the heap for each
  function that the machine still runs (`clara.unsafe:untranslated-code`). It translates each one, its own
  first. It has the processor enter each function (`clara.unsafe:native-functions`).
- **A new file of the world needs nothing.** It is translated a form at a time as it is compiled.
- **`new_world` panics at a compiled function that the machine runs.** This must not be in the heap once
  the world is loaded. It is the same panic as for a function that the evaluator would walk.
- **The machine of `vm.c` stays.** It does the instructions that processor code leaves to it. It runs what
  is compiled while `clara.native:*translate*` is NIL. The texts run on it twice before the translator is
  loaded.

## An instruction is the machine's unless it is written out

- **Translation goes an instruction at a time.** An instruction is the machine's unless `instruction` or
  `known` in `lisp/native.lisp` writes it out. `(flush)` and `machine-step` have `vm.c` do that one
  instruction (`lisp_native_step`). They use the piece of code for that behind each function
  (`step-piece`). So a new instruction works without a line, and gets one only for speed.
- **Written-out code does what the case in `vm.c` does, to the word.** It makes the same test of the
  arguments and the same count of values. The stack is as deep afterwards.
- **Go to the machine before you change anything.** Where the code finds arguments that it cannot do, it
  goes to the machine (`to-machine`). The arguments are on the stack as the machine would have found them.
  So nothing changes before the last test has passed. A sum that did not fit is taken back first.
- **Reach each kernel word through :RT, never by an address.** The number comes from `where`. The code of a
  saved world must be good for a kernel that lies somewhere else.

## Pending values (`*pending*`)

- **A value is not pushed until it must be.** `(:local n)`, `(:const n)` and `(:closed n)` are still to be
  fetched. `(:reg)`, always the oldest, is in :A and nowhere else.
- **A written-out instruction takes its arguments with `arguments`.** `arguments` brings them into :A and
  :B and pushes the rest. The instruction says `result` when what it made is in :A. Each other instruction
  begins with `(flush)`.
- **Nothing is pending where two paths through the code meet.** These are the instructions that `targets`
  finds, a call, a jump, and each place where the collector can look.
- **Nothing that the collector must find is in a register across `:call-lisp`.** The same holds across a
  jump backwards and an instruction of the machine. :A to :F mean nothing after `:call-lisp`.
- **`:cons`, `:cell` and `:closure` are no safe point.** These three C functions make an object. They are
  called with what is in the registers.
- **A comparison and its jump are written as one (`jump-after`, `*taken*`).** This is for a comparison
  whose value only the next instruction wants, a JUMP-IF-NIL that nothing else jumps to.
- **`value-made` lists the instructions that take a value off the stack for themselves.** When one of them
  comes next, an instruction for a C function does not write that it made one value. An instruction that
  reads the count of values, or leaves the value where it is, must not be on that list.

## `machine` in `vm.c`

- **`machine` is the machine in three ways.** CALL is a call from its arguments to its return. STEP is
  for a call that the processor is in the middle of: one instruction. UNWIND is the way out when an exit is
  under way. Each says where the code goes on.
- **`pad` means two things.** The place that a record names, `pad`, is the number of an instruction to the
  machine. To the processor it is a count of bytes into the code, which `lisp/native.lisp` writes into the
  word of the instruction (`:word`). Each time the machine sets `pc` to one, it sets `landed`.
- **Two hidden words keep the innermost record and the count of bindings.** A processor call keeps them
  after its local variables when its code makes either. Otherwise it has no such words (`hidden`,
  `LISP_NATIVE_HIDDEN`). The maker of the variables of a call makes those two words. That is `machine`
  for a call from C, and the code itself for a function of required parameters. For all others it is
  `lisp_native_arguments`.
- **A function added to vm.c goes at the end of the file, after the machine and `lisp_native_*`.** A take
  of an exit goes into a cold function out of line, as `left` does. Otherwise the machine can lose 10% by
  the place of the code alone (issue #458).
- **Time the machine beside main, both at the same time, with 30 million calls.** With 3 million calls the
  difference is at the 10 ms step of the clock.
- **A step out of a machine frame shows its values at `leave:` (issue #755).** `leave:` in `vm.c` is the
  one place a step out's frame comes back through, so the debugger reads the values there
  (`lisp_step_out`). The test `g_step_mode == 3` on the return path costs nothing measurable. A
  20,000,000-call loop timed VM returns at 240 ms (HVF) and 3847 ms (emulated), against 237 ms and 4083 ms
  on main, within noise.
- **Give `lisp_step_out` the first value (issue #759).** A call that returns one value sets only the count
  in `lisp_values`. The first value is in the hand of the code that returns. Without it, `out` showed a
  stale word for a call of one value, and the collector did not find the value.

## The step out of code for the processor (`entry.S`, `vm.c`)

- **Never test for a step out in the native return (issue #759).** 300 million calls of `(defun f (x) x)`
  in a tight loop, aarch64 under HVF: main runs at 710 ms min. A check at the native return epilogue runs
  at 760 ms, +7.0% min to min. The limit is 1% for a plain call.
- **A step out changes the return address of the call.** `lisp_p_step` writes the address of
  `lisp_native_out` (`entry.S`) over the return address that the call keeps on the processor's stack. The
  call returns there. `lisp_native_returned` (`vm.c`) shows the values and says the old address. A plain
  call pays nothing.
- **`lisp_native_enter` keeps a record of each entry (`struct lisp_entry`, `lisp.h`).** The record is one
  word on the processor's stack: the place of the record before it. `lisp_machine.entered` has the newest
  record, and a thread switch keeps it (`lisp_evaluator`). NATIVE-LAYOUT does not name the word, because
  the code never reads it. So a saved world needs no new format.
- **The record costs a call from C 0.6%, and a plain call nothing.** 300 million calls through APPLY,
  aarch64 under HVF, main and the change at the same time: 5,180 to 5,400 ms against 5,210 to 5,430 ms.
  300 million plain calls take 730 to 770 ms on both. A record of two words, with the local variables
  of the entered call, cost 2 to 3%. So `return_slot` reads those from the frame of the entered call.
- **`return_slot` counts the calls from a frame to the entered call.** A call that processor code makes
  itself lies right below its caller on the processor's stack. Each call keeps `NATIVE_FRAME` bytes. So
  the count says where the return address lies.
- **`machine.h` has the frame numbers of `(:save)`.** `NATIVE_FRAME`, `NATIVE_RETURN` and `NATIVE_CALLER`
  say what `(:save)` pushes in `lisp/arm64.lisp` and `lisp/x86-64.lisp`. Change the three places together.
- **`(:call-lisp)` stays in the body of a function.** There the processor's stack is at the base of the
  frame, and `return_slot` counts on that. The step piece moves that stack, so it calls only C.
- **`return_slot` checks two words before `lisp_p_step` writes.** The return address must lie in the
  caller's code, or be `lisp_native_entered` for the call that C entered. The word beside it must be the
  caller's local variables. If not, nothing changes, and `out` stops in the caller with no values.
- **Each `%step` first puts back the address that the step before it changed (`step_out_no_more`).** Two
  changed calls at a time have no owner. The three words of the change are a thread's own (`g_out`).
- **An exit through the call also comes to `lisp_native_returned`.** It shows nothing then, as `leave:`
  shows nothing. The step stops at the next safe point outside the call.
- **`lisp_native_returned` lets go of the record when the entered call returned.** The frame of that call
  is gone, and `return_slot` reads the entered call from that frame. A second `out` from that stop read
  a stale word and showed no values. The session entry with APPLY in tools/resumed.txt tests this.
- **Type each step-out session again after a change to the record.** The probe that passed before the
  change did not step out two times from a call that C entered.

## `struct lisp_machine` and where the code lies

- **`struct lisp_machine` (`lisp.h`) is all that processor code knows of the kernel.** `g_sp`, `g_unwind`,
  `g_bound`, `lisp_values`, `lisp_attention` and `g_original` are words of it, under their old names.
- **A word that the code reads goes into three places with the same number.** These are the struct, the
  table of NATIVE-LAYOUT in `native.c`, and the stand-in of `lisp/host/vm.lisp`. The host tests hold the
  names of the two tables against each other.
- **The two routines in `entry.S` take their numbers from `machine.h`.** `native.c` holds `machine.h`
  against the structs.
- **The code lies outside the heap (`native.c`).** It is pieces in a region that is mapped to run. Only
  `put` writes them, through the RAM address of a page frame. The heap object for a piece is a LISP_NATIVE,
  and the sweep of the collector frees the piece with it.
- **Call `arch_code_written` after each write of code.** If not, AArch64 goes on to run the old code.

## The two processors (`lisp/arm64.lisp`, `lisp/x86-64.lisp`)

- **A new processor instruction goes into both files.** These files write the processor instructions that
  `lisp/native.lisp` makes up and lists at its top. A new one also gets a row in the host tests, with the
  bytes that the LLVM assembler writes for it, for both processors.
- **Get the bytes from `llvm-mc`.** Run `echo 'add x9, x20, #32' | llvm-mc -triple=aarch64 -show-encoding`,
  and `-triple=x86_64` with `leaq 32(%rbx), %r10`.
- **The length of an instruction must not depend on where a label lies.** The first twenty bytes of the
  code of a function are the same count on both processors (`NATIVE_LEAVE`, `NATIVE_FAST`).
- **See what a form becomes.** `sh tools/processor-code.sh arm64 '(lambda (n) (+ n 1))'` shows the code,
  read back by LLVM.

## `native_selftest` (`lisp.c`)

- **When it runs.** It runs when the language, the compiler and the translator are translated, and before
  the rest of the world loads.
- **What it holds.** The texts run once more, and must make code and send the processor into it. A
  recursive function and a loop that adds must leave next to nothing to C. When every call and instruction
  goes the long way, the answers are right too, but no quicker than the machine. Functions of the machine
  and of the processor call each other, with exits through both. One function of the machine becomes the
  processor's, with a closure that was made of it before.
- **More of what it holds.** A loop and a recursive function must stop for the collector. At the end, as
  many pieces of code are in use as before the texts.
- **The GC stress boot collects at the first fifty safe points of new code.** This counts from when a
  function is made of what the compiler made (`lisp_native_watched`, `lisp_p_make_compiled_function`). The
  compiler is such code too, and would use the fifty up before a text had run. A loop without a call must
  have a collection at each of its first fifty turns.
- **A new place where processor code comes to a safe point gets a `watched_native()`.**
- **Measure the GC stress boot, do not guess.** Its cost was guessed wrongly three times before it was
  measured (`ROADMAP.md`, "What a translated world costs CI"). To see where its time goes, start it with
  `NO_HVF=1`. Print the time at each new line of `build/boot-<name>.log`.
- **`tools/stress.txt` types one translation and compiles its other forms for the machine.** A form that
  is typed with a collection at each safe point is translated with one at each call of the translator,
  which takes seconds.

## A name of an instruction with another function

- **The way to the machine comes back with a value.** This is for a written-out instruction whose name was
  given another function. For a comparison that was written with its jump, the jump is made there
  (`to-machine`).
- **Only such a text comes that way.** A comparison of values that are not numbers is an error.
  `compilations` has one such text. It puts the names right with `cl::%set-symbol-function` and not with
  SETF, because SETF is Lisp and compares while it expands.
- **Under SBCL none of it runs.** The tests there translate each function that the forms of the compiler
  make, for both processors. They look at what can be seen without a run.

## Faults in processor code

- **The fault report says "code that the Lisp world made for the processor".** The report of a kernel fault
  names a place in the image there.
- **The registers on AArch64.** The register x19 is `lisp_machine`, and x20 is the top of the value
  stack. The register x21 holds the local variables of the call, with the function itself in the word under
  them. The register x22 holds its constants, and x23 holds NIL.
- **The registers on x86_64.** In the same order, those are r15, rbx, rsi, r14 and rdi.

## Four traps of the Lisp of the kernel (found by `lisp/native.lisp`)

- **A DEFVAR stands before the first function that binds the variable.** A file of the world is compiled a
  form at a time. If not, the function binds a variable of its own and nobody sees the value.
- **Do not make a large vector with `(apply #'vector items)`.** A call takes a word of the stack for each
  argument, so this does not work for thousands.
- **A vector of flags is made with `:initial-element nil`.** `make-array` fills a vector with 0, here and
  under SBCL, and 0 is true. Without it each instruction counted as a jump target, and nothing stayed
  pending. The code was as long as before and each test passed. Now the host tests hold the code of `fib`
  to a length.
- **A variable of the compiler or the translator counts when the form is compiled.** For a typed form, that
  is before any of it runs. `(let ((clara.native:*translate* nil)) (defun ...))` translates the function. A
  SETQ on a line of its own, or the LET around a COMPILE or a LOAD, does not.

## The depth of the stack (`*depth*`)

- **The compiler counts the stack.** Each `emit` moves `*depth*` by what the table says. `gen` puts it
  right after a form, whichever way the branches of the form went. What code says it needs of stack is the
  deepest that got.
- **Try a new generator under SBCL first.** The machine of the kernel believes the count. The machine under
  SBCL counts the words and fails the run when code needs more.
- **No jump leaves where the depth is not known as the code is written.** An example is the values of a
  form on the stack. The forms there are converted behind a barrier (`behind`). An exit from them goes by a
  tag and a record.

## `compiler.lisp` is in the world

- **Write `compiler.lisp` in what the evaluator has.** It loads under SBCL as it stands.
- **It names no substrate name that begins with a %.** The exceptions are `cl::%setf-name` in `known-as`
  and `cl::%environment` in `environment`, under `#+clara`. For the first, see the topic "Functions that
  SETF writes with". An environment is the substrate's to make.
- **What compiled code needs done is an instruction.** It can also be a function of the package of the
  compiler (`key-tail`).
- **The compiler writes three forms of its own into a form that it rewrites.** They are `%call`, `%fail`
  and `%raise`.
- **The forms of the host tests keep to plain macros.** Under SBCL, SBCL expands a macro. So keep to the
  special forms, to functions, and to macros whose expansions are plain. Those are WHEN, UNLESS, AND, OR,
  COND, DOLIST, DOTIMES, RETURN, and INCF and PUSH of a variable. SETF of anything else, CASE and LOOP with
  keywords are the business of SBCL there.
- **A form in `same` cannot bind a Common Lisp name as a function.** SBCL evaluates it too.
- **DISASSEMBLE output.** What DISASSEMBLE writes is in a session and in the manual. A session line that
  begins with two spaces is typed. A line of a listing begins with its number.

## `lisp/boot.lisp`

- **`boot.lisp` is the part of the language in Lisp.** It sits on top of the special forms (`eval.c`) and
  the C functions (`builtin.c`).
- **A new definition also goes into the `export` list.** The file is read in COMMON-LISP. Without the
  export, no other package can call the definition. A helper that nothing else should use has a name that
  begins with %.
- **The order of the file matters only for what runs while it loads.** A macro body runs when the macro is
  first used. DEFSETF is one thing that runs while the file loads. This holds the first time, when the
  evaluator walks the file. It loads a second time, compiled, once there is a compiler (see "A compiled
  world").
- **Its last two parts are read in CLARA and in CLARA.UNSAFE.**
- **Keep `(defun ` and its like at the start of a line.** The host tests read the file as text and hold its
  names against the names of SBCL.
- **CASE compares a symbol or integer key with EQ.** Compiled code does that without a call.
- **Look at the instructions of a macro of this file (`disassemble`).** Each file of the world runs what a
  macro of this file expands into.

## Counts: DOTIMES, NTH, NTHCDR (`lisp/boot.lisp`, Julio's issue #410)

`DESIGN.md` has what was decided.

- **DOTIMES hands a count through %TIMES.** It does so when the loop begins, for a count that is not
  written out as an integer. The C function %TIMES (`builtin.c`) gives an integer back and refuses all
  else.
- **Measure the GC stress boot, four at once, before you add to DOTIMES.** Each loop of the world compiles
  and runs what stands in that macro. A Lisp function there cost that boot 2%, because it is a safe point
  at the start of each loop. The same check written out into the loop also cost 2%. That is four more forms
  that the session of that boot compiles and translates for each of its two loops.
- **NTH, NTHCDR and the SETF place walk with %NTHCDR.** It refuses a count that is not an integer or is
  below zero, under the name that it was called by. It is written without a macro, which the
  evaluator would work out again at each call.
- **The refusal is a TYPE-ERROR with the count for its datum.** This holds for %NTHCDR and %TIMES, as in
  SBCL.
- **Where the tests are.** The texts of the evaluator hold what DOTIMES says. `tools/language.txt` holds
  what NTH and NTHCDR say. A text that ends in an error is the most costly kind for the GC stress boot. Do
  not add one there for words that the transcript holds.

## Texts of the self-test (`evaluations`, `kernel/lisp/lisp.c`)

- **A text gives the same answer with `lisp/boot.lisp` only and in a full world (since 0.0.256).** The
  first boot runs it in the first world. `(cl::%self-test)` runs it in the second (`tools/resumed.txt`).
  `(make-sequence '(array t (*)) 2)` was an error in the first and a vector in the second, and the resumed
  boot stopped.
- **A text does not read a type name that COMMON-LISP does not export yet (since 0.0.256).** `%TYPE-OF`
  exports INTEGER the first time that it answers with it. A text that reads `integer` before that makes a
  second symbol. Each later text then prints `COMMON-LISP:INTEGER`, and each first boot stops. FUNCTION is
  external from the start.
- **The package of the self-test is a system package (`CLARA.SELF-TEST`).** So a name that a text defines
  there is a system name. TRACE refuses a system function, and DEFUN refuses `(setf name)` for a system
  place (issues #577 and #277).
- **A text that needs a name of its own writes it in no package.** Write it one time with a reader label,
  `#1=#:name`, and then as `#1#`. Such a text puts no names into COMMON-LISP-USER. A function that stays
  there is one that the evaluator walks. The boot then stops with "functions and macros are still the
  evaluator's to walk".
- **An answer has 511 characters at most.** A text whose answer is longer fails at each boot.
- **Test the special handling of system names with symbols of no package (`make-symbol`).** The texts are
  read in CLARA.SELF-TEST, a system package. TRACE and FMAKUNBOUND treat system names in another way.
- **A text of the self-test cannot print REAL.** `lisp/clos.lisp` exports it, and the self-test runs
  before that. So it prints as `COMMON-LISP::REAL` there, and as `REAL` in the host program, from which the
  tools write the answers.
- **A text of `compilations` is compiled whole before any of it runs.** So a LET of a variable that a
  DEFVAR of the same text makes special binds a lexical variable. Put such a LET inside an EVAL.
- **Keep what a text of `compilations` compiles small.** Such a text runs before the compiler is compiled,
  so the evaluator does the compiling. A function of 4,095 parameters took half a minute there on an
  emulated machine, in each first boot. That was 0.0.194, where CI stopped the first x86_64 boot at its
  180 s. Put the large case into `tools/language.txt`, which is typed at a compiled world.
- **Time the first x86_64 boot against main after new texts.** Run `tools/boottest.sh x86_64`, which takes
  two minutes.

## `(setf name)` for a system place (issue #277, 0.0.324)

- **A function `(setf name)` for a system place is refused.** `%own-place-p` (`lisp/boot.lisp`) is the one
  test. The evaluator asks it in `define` and `local_functions` (`place_of_its_own`, `eval.c`). The
  compiler asks it in `function-name`, and the object system in `refuse-function`.
- **`%system-name-p` stands before `%own-place-p` in the file.** The evaluator calls it at the first
  `(defun (setf ...))` of `lisp/boot.lisp`.
- **A place that no function writes is an UNDEFINED-FUNCTION.** See "The two paths of `%setf`" in the
  section "Functions that SETF writes with".

## The evaluator does what the compiler does at a DEFUN

- **Change both.** The program that answers the ANSI suite walks a DEFUN that is typed at it. A kernel
  compiles one.
- **A DEFUN of a traced name calls `%retraced` from `define` (`eval.c`) and from the form that `c-defun`
  makes (issue #577, 0.0.331).**
- **The check of a HANDLER-CASE clause is in `sf_handler_case` and in `c-handler-case`, with the same
  words (issue #465, 0.0.328).**

## Functions that SETF writes with (Julio's issue #70)

`DESIGN.md` has what was decided.

- **A function `(setf name)` lives in a symbol.** The name keeps that symbol under `cl::%setf`. The symbol
  keeps the name under `cl::%setf-of`.
- **`lisp_setf_symbol` in `eval.c` is the one place that makes that symbol.** `cl::%setf-name` is the same
  in Lisp.
- **All that takes a function name takes `(setf name)` through it.** In `eval.c` that is `define`,
  `sf_function` and `local_functions`. Then `p_fboundp`, and `c-defun`, `c-function`, `c-flet` and
  `c-labels` (`known-as`, `lisp/compiler.lisp`). Then COMPILE and DISASSEMBLE (`%function-symbol`,
  `lisp/boot.lisp`), and `lisp/clos.lisp` (`function-symbol`). A new form or function that takes such a
  name goes the same way, and gets a row in `evaluations` beside the others.
- **Look at a function name before you take it for a symbol.** The function has the name as it was
  written, a list. `fn->name` and the name of code are a symbol, `(setf symbol)` or NIL.
- **`tools/resumed.txt` catches a missed look.** `translate-all` (`lisp/native.lisp`) did not look, and no
  boot from the files noticed. The texts of the self-test define functions that are gone before
  translation. So `tools/resumed.txt` types such a function while nothing is translated, and translates
  all after it.
- **An error names the function by that list too.** `undefined_function` in `eval.c` gets the symbol.
- **How `%setf` calls the function.** When the name has a symbol as the form expands, `%setf` calls the
  symbol. It does this also when the symbol has no function yet, so that a function of FLET is called.
  Otherwise `%setf-function` looks for the function when the form runs. It gives the error of a call of an
  undefined function.
- **The two paths of `%setf` say the same from 0.0.323 (issue #276).** They say "the function (SETF NAME)
  is not defined", an UNDEFINED-FUNCTION with that name. A place that no function writes says the same.
- **FBOUNDP makes no symbol.**
- **The order of lookup.** DEFSETF comes first: a reader with that kind of writer never gets further.
  Then comes the table of places that are the car or the cdr of what another reader gives (`%inside`,
  `lisp/boot.lisp`). It has the names from CAAR to CDDDDR that have no writer of their own, and FOURTH
  (Julio's issue #339).
- **Such a place is a line of the table and no function.** `(setf (cddr l) v)` is `(%set-cdr (cdr l) v)`.
- **Under SBCL the compiler knows such a function by its name.** The FDEFINITION of SBCL takes the name,
  and the SETF of SBCL asks for it.
- **FDEFINITION (`lisp/boot.lisp`, Julio's issue #275, 0.0.186) goes from a name to its function.** The
  name is a symbol or (SETF symbol). Files of the world use it too: `lisp/native.lisp` asks it and names
  nothing that begins with a %. Its SETF goes through `%set-symbol-function`, as the SETF of
  SYMBOL-FUNCTION does.

## Places

- **Places of a program's own (since 0.0.219, issue #513).** `DESIGN.md` has "Places of a program's own".
  The expander of a name is under `%expander`. It comes before `%writer`, `%inside` and the rest in `%setf`
  and `%place` (`lisp/boot.lisp`).
- **Write a place from `%place` with SETF only.** `%place` gives such a place as
  `(%expanded-place reader stores writer)`. A macro that takes a place apart with `%place` writes what it
  got with SETF and with nothing else. If not, a place of a program is read where it should be written.
- **LDB and MASK-FIELD are places by the property `%deposits` of the name.** It names the function that
  puts the bits back (`%setf` and `%place`, `lisp/boot.lisp`). A byte specifier is a cons of the size and
  the position.
- **GETF is a place by its name (`%getf-place-p`, issue #494).** It has a branch in `%setf` and one in
  `%place` (`lisp/boot.lisp`). `%putf` writes the value into the list when the list has the indicator. It
  gives a longer list when it has not. SETF writes the inner place with what `%putf` gives.
- **Keep the order of GETF: the forms inside the place, the indicator, the default, the new value.**
- **Only the self-test holds that a GETF that an FLET defines is no place.** SBCL refuses an FLET of GETF.
- **DEFINE-SETF-EXPANDER is not there (#513).**
- **SUBSEQ is a place by a DEFSETF writer (`%set-subseq`, issue #550, 0.0.188).** SETF hands the writer
  the arguments of the place and then the new value. So its third argument is the end or the new sequence.
  It tells them apart by whether a fourth is there. REPLACE does the work. There is no function
  `(setf subseq)`, as SBCL has none.
- **A list DEFCONSTANT of `lisp/boot.lisp` keeps the list that the name has (issue #552).** An example is
  LAMBDA-LIST-KEYWORDS. The file loads twice, and a second list of the same elements is another value,
  which DEFCONSTANT refuses.

## Symbol macros, the macro hook and compiler macros

- **SYMBOL-MACROLET is in the evaluator and in the compiler.** The evaluator has `sf_symbol_macrolet`, a
  frame of the kind SYMBOL_MACROS. The compiler has `c-symbol-macrolet`, a variable that is
  `(:symbol-macro . form)`.
- **`lookup_variable` marks a symbol macro by the lowest bit of the address it returns.** It does not use a
  variable of its caller. `eval_car` has a frame on the stack for each form inside a form. With one more
  word in it, a function called itself 3110 deep where it had 3456. Look at that line of the boot report
  after each change there.
- **`*MACROEXPAND-HOOK*` (since 0.0.222, issue #512).** `DESIGN.md` has "`*MACROEXPAND-HOOK*`". All that
  expands calls the hook. In `kernel/lisp/eval.c`, `hooked()` says whether there is one and `through_hook`
  calls it. In `lisp/compiler.lisp`, `expand-with` and `expand-symbol` do. A new way to expand goes through
  one of them.
- **`%hooked-expansion` (`lisp/boot.lisp`) binds the hook back to FUNCALL around its own COND.** It is
  walked before the world is compiled. Without the binding, the expansion of that COND comes back to it
  without end.
- **DEFINE-SYMBOL-MACRO (since 0.0.221, issue #511).** A symbol has a third flag, `LISP_SYMBOL_MACRO`
  (`kernel/lisp/lisp.h`), beside special and constant. Its form is under the property `%symbol-macro`.
- **Ask `symbol_macro_of` first for a variable that no frame binds.** This holds for each reader and
  setter (`kernel/lisp/eval.c`: `eval_car`, `sf_setq`, `lisp_macroexpand_1`). The compiler asks
  MACROEXPAND-1 (`convert-variable`, `c-setq`).
- **All that makes a symbol special refuses one with `LISP_SYMBOL_MACRO`.** These are `define_variable`,
  `sf_defconstant`, `OP_DEFVAR` and `OP_DEFCONSTANT`.
- **Compiler macros (since 0.0.220, issue #514).** `DESIGN.md` has "Compiler macros". `convert-cons`
  (`lisp/compiler.lisp`) asks `compiler-expand` about each function call. It asks
  `compiler-expand-funcall` about `(funcall #'name ...)`. It asks after the functions and macros in sight
  and the special forms, and before the macros of the world. A new way to convert a call asks them too.
- **`notinline` and `inline` of a body go through `declare-inlining`.** They go into the `notinline` slot
  of the environment. `convert-body` and `convert-function` call `declare-inlining`. A form with a body of
  its own converts it with one of the two.
- **Only `INLINE` and `NOTINLINE` are exported declaration names.** They are exported symbols of the
  language now. The other declaration names are not, and the code that reads them compares nothing.

## Declarations (since 0.0.255, issue #623)

`DESIGN.md` has the decisions in "Declarations (#623, 0.0.255)".

- **`LISP_DECLARATION` marks a declaration name.** It is the fourth flag of a symbol
  (`kernel/lisp/lisp.h`). A declaration with such a name says nothing and gets no warning.
- **Who gets the flag.** The ten names of the standard have it from the start (`kernel/lisp/eval.c`).
  `%mark-declaration` gives it to a name that PROCLAIM gets with DECLARATION, and to the name of a type. It
  also gives it to a name after its one STYLE-WARNING.
- **Only `%unknown-declaration` says the warning.** The evaluator (`declarations`, `kernel/lisp/eval.c`),
  the compiler (`lisp/compiler.lisp`) and PROCLAIM give a declaration without the flag to
  `%unknown-declaration` (`lisp/boot.lisp`).
- **Each form that defines a type calls `%no-declaration` first, and so does a new one.** PROCLAIM asks
  `%names-type`.
- **An entry about the warning goes into `tools/session.txt`.** SBCL signals a WARNING for such a
  declaration. The host twin of `no-declaration` (`lisp/host/objects.lisp`) does nothing.
- **The check of the evaluator runs in a full world only for `(cl::%self-test)`.** EVAL and LOAD compile in
  a full world. One text of the self-test holds the check, the one with `sloth-623`.

## Safe points

- **A safe point is `safe_point()` in `eval.h`.** It looks at `lisp_attention`. `attend()` in `eval.c` is
  the call behind it.
- **Each cause of work at a safe point sets `lisp_attention`.** The causes are the allocator when it is time
  to collect, and a thread that queues for the runtime. They are also a stop or interrupt of a thread, and
  an interrupt.
- **`attend` clears the word first.** It clears it before it looks at anything. What is still to be
  answered when it returns sets it again.
- **A place that forgets to set it shows as a wait.** The timer sets the word at each tick. So the wait is
  up to a hundredth of a second, and the machine does not hang. A test that wants the thing seen at once
  finds it. An example is the loop of `new_world` that makes lists in less than a tick and must collect.
- **Each evaluation comes to a safe point.** `lisp_apply` is one, and so is GO. An object that must
  survive goes on the value stack of the evaluator, not in a C variable. This holds across each call of
  `eval_car`, `progn`, `lisp_eval` or `lisp_apply`. Use `*g_sp++ = x`, or `lisp_push` in a loop, which
  looks for room. Examples are the frame of a special form, the arguments so far, and a list that you
  build. Forms need no push, because they hang from the function that is called.
- **Give back what you push or bind on each way out.** Use `g_sp = base` and `unbind(bound)`.
  `lisp_evaluate` panics when the stacks are not where they were.
- **After each of those calls, look at `g_unwind.to` and return when it is set.** Outside `eval.c` use
  `lisp_unwinding()`. A RETURN-FROM, a GO, a THROW or a condition is on its way out, and the value in hand
  means nothing.
- **Ctrl-C may call Lisp only where `attend` is entered with nothing held outside the value stack.** ASK
  is 1 only where the caller rooted what it holds. The long product, the long division, the reader and
  the printer all do, and pass ASK 1 to `lisp_break_point` (issues #742, #753). The loop over
  `lisp_thread_pass` in `attend` passes ASK 1 too, because it is at a safe point with everything on the
  value stack (issue #753). `interrupted` keeps `lisp_values`, `g_division` and `g_primitive`, and puts
  them back after the call (issue #725).

## Errors from C

- **Report an error with `return lisp_fail("... ~S ...", x)`.** ~S and ~A take a `lisp`, and ~Z takes a C
  string. Say what went wrong in words, as the fault reports do. `lisp_fail` makes a condition of the type
  ERROR.
- **Use `lisp_fail_as` for an error that a program tells apart.** For example
  `lisp_fail_as("UNBOUND-VARIABLE", "NAME", x, "...")` makes one of a type that `lisp/boot.lisp` defines.
  Give a slot, or NULL for none.
- **A full stack or heap is a STORAGE-CONDITION.** No handler for errors takes it.
- **A HANDLER-CASE clause may be for any type that TYPEP knows (issue #464).** C decides a condition
  type, T, NIL, and an OR, AND or NOT of those itself (`clause_well_formed`, `covers`, eval.c). Any other
  type, such as SATISFIES, MEMBER, EQL, a non-condition type name or a DEFTYPE name, is `clause_typep`'s
  to ask, where Lisp can run. A full stack or a full heap has no room for that call, and passes such a
  clause over (`clause_for`, mode FRAMES).
- **A full value stack gives a HANDLER-BIND function a reserve, once (issue #434).** `take_reserve`
  (eval.c) raises `lisp_machine.stack_end` by STACK_RESERVE, 4096 words, and lowers `g_c_limit` by half of
  MARGIN. That is enough for a function to leave or decline, not to go on. `drop_reserve` (`attend`) gives
  it back once the stack falls below the limit again. A second full stack before that gets the
  HANDLER-CASEs alone, as a full stack always did. A full heap keeps its old behaviour: collection-freed
  room only, never a reserve.
- **Make a TYPE-ERROR with `lisp_type_error`, never with `lisp_fail_as` (issue #476).** Write
  `lisp_type_error(x, lisp_type("INTEGER"), "...", ...)`. The condition needs both the given value and
  the wanted type.
- **`lisp_type` reads a type from a text, as Common Lisp writes it.** Examples are `"LIST"`,
  `"(INTEGER 0)"` and `"(OR STRING NULL)"`. A `#` in the text stands for the next `int64_t` argument:
  `lisp_type("(INTEGER 0 (#))", length)`.
- **The object must not be of the type that you name.** A handler counts on that, and so do the error
  tests of the ANSI suite.

## New special forms and C functions

- **SPECIAL-OPERATOR-P (`lisp/boot.lisp`, issue #500, 0.0.199) is true of the 25 standard names only.** A
  new special form of `eval.c` that the standard calls a macro needs a MACRO-FUNCTION. If not, the
  function calls it a special operator.
- **A new special form is `sf_name(args, env)` in `eval.c` and a row in `specials`.** The row says how many
  subforms it takes. It also says whether it passes on the values of a form inside it.
- **A new C function is a `PRIMITIVE` in `builtin.c` and a row in `lisp_primitives`.** The row has its name
  and how many arguments it takes. The name is external in COMMON-LISP unless it begins with %.
- **`lisp_wants("a list", "LIST", x)` is the TYPE-ERROR for a wrong argument.** First come the words for
  a person, then the type for a program.
- **Name the type exactly.** All that the function refuses there is outside the type, and all that it takes
  is inside. Pass NULL where Common Lisp has no name for what you want (a lock, a list of strings). The
  condition then names NIL, the type that nothing is of.
- **`lisp_wants_type` and `lisp_wants_end`.** `lisp_wants_type` takes a type that you made with
  `lisp_type`. `lisp_wants_end(list, end)` refuses a list that ends with something other than NIL.
- **A function that calls a function it was given is written in Lisp, in `boot.lisp`.** So C never holds a
  list across the call.
- **Package prefixes and `LISP_PRIMITIVE`.** A name that begins with `CLARA:` or `CLARA.UNSAFE:` is in that
  package. The functions of `thread.c` and `unsafe.c` are declared in `lisp.h` with `LISP_PRIMITIVE`. They
  have their rows in the same table.
- **A new name in CLARA or CLARA.UNSAFE needs its stand-in in `lisp/host/clara.lisp`, in the same change.**
  A name in COMMON-LISP must be a Common Lisp name. The host tests read the tables and fail otherwise.

## C and Lisp at the boundary

- **No C code writes to the console for Lisp.** The printer makes a string (`PRIN1-TO-STRING`,
  `%FORMAT`). The function that writes is Lisp, in `boot.lisp`, and hands the string to a stream.
- **`kprintf` is for the boot report and for a panic.** Once the Lisp console has the screen, what the
  substrate prints goes to the serial port only.
- **A bad Lisp form must not take the kernel down.** In `eval.c`, `car` and `cdr` give NIL for anything but
  a cons. Use them, or look with `lisp_is_cons` first, wherever the shape of a form is not yet known.

## The self-tests (`kernel/lisp/lisp.c`)

- **`lisp_selftest` runs at each boot.** New syntax gets a line in `forms`, with the text and its print.
  What must be refused gets a line in `refused`. It reads in its own package, so that its symbols do not
  stay in COMMON-LISP-USER.
- **`eval_selftest` runs after `boot.lisp` loads.** Each new thing in the evaluator, in `builtin.c` or in
  `boot.lisp` gets a line in `evaluations`. The line has a text and what its evaluation gives. That is the
  values with a space between them, or `error: ` and the text of the error. Each wrong answer prints
  before the panic.
- **`collector_selftest` runs before `boot.lisp` loads.** A text about what the evaluator holds calls
  `(cl::%collect)` in the middle.
- **A text whose answer depends on the machine, its ports or its screen goes into `either`, with both
  answers.**
- **A text that loops a thousand times costs seconds where the machine is emulated.** The texts run again
  with a collection at each safe point, and each Lisp function call is one.
- **After the texts the evaluator must collect without being asked.** It does this when as much was made
  as was in use. So `eval_selftest` makes lists by the thousand until it has, and no fixed number. What is
  in use grows with `boot.lisp` and with the texts. 5000 lists were enough until 0.0.79, and not once
  `boot.lisp` was a tenth longer.
- **Make threads in a text overlap.** Use `clara:thread-yield` or an event. Left alone, each finishes in
  its first turn.
- **After a change to `eval.c`, read the call depth in the boot report.** When the compiler stops inlining
  a function on that path, a third of the depth is gone.
- **After a change to the runtime, break it on purpose and see that the boot notices.** After a change to a
  file in `lisp/`, see that the host tests notice. `ROADMAP.md` lists what was tried, under the slow test mode.
  This once found a text of the evaluator that could not fail.
- **Delete the object and the kernel image before `make` after a patch for such a check.** `make` goes by
  the second. A patch written in the same second as the last build is not built, or not linked. The check
  then passes on the old kernel.
- **`kernel/lisp/self-test.lisp` is a file with a mistake in it.** The build puts it on the boot volume
  beside `lisp/boot.lisp`, and the self-test of the evaluator loads it. A text that needs a file to load
  finds one there.
