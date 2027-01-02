# Rules: Objects, types and conditions

This part of ClaraOS is CLOS (classes, generic functions, methods, method combinations, metaclasses),
structures, types and SUBTYPEP, conditions, handlers, restarts, the debugger and TRACE.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Objects, types and conditions" of `DESIGN.md` has the decisions.

## Handlers, restarts and `lisp_handle` (issues #397 and #398)

- **C cannot call a handler where it stands: `lisp_handle()` does.** An error that C signals can have a
  function to call: one that HANDLER-BIND bound, or INVOKE-DEBUGGER. `lisp_fail` and its relations then leave
  with the exit SIGNALLING. The first code that would undo something calls `lisp_handle()` before it does.
  `lisp_error` in kernel/lisp/eval.c has the whole account.
- **Where `lisp_handle()` is called.** Compiled code calls it at `unwind:` in vm.c. The evaluator calls it on
  its way out of `eval_car`. Since 0.0.121 processor code calls it sooner: right after the C function that it
  called (`lisp_native_slow_call`), and where arguments are refused (`lisp_native_arguments`). Thus the call
  where the condition came up is still there when a handler or the debugger asks for the backtrace (see "The
  call chain and backtraces").
- **A C function that binds or restores around a call that can fail calls `lisp_handle()` itself.** A C
  function that only returns while an exit is under way needs nothing. A function that binds a variable, or
  restores something, around a call that can fail does it after the call and before the undo. It holds its
  values on the value stack as at a safe point: `if (g_unwind.to == SIGNALLING) lisp_handle();`, as
  `lisp_load_text` has it. The result is an exit like any other. A condition that says that something is full
  never takes this way, because nothing is left to call a function with.
- **`eval_car` writes no error code of its own.** `eval_car` has a frame for each form inside a form. After an
  error it does a tail call of a function marked `COLD`: `left`, `no_value`, `no_function`, `no_form`,
  `wrong_parts`. With the test for SIGNALLING in it, its frame was 0x70 bytes for 0x60 on AArch64. A function
  then recursed 3108 deep where it had 3455. The boot report's line shows the depth, and `objdump -d` of
  eval.o shows the frame.
- **C decides a HANDLER-CASE clause for a condition type itself, and asks TYPEP about the rest (issue
  #464).** The deciders are `clause_well_formed`, which refuses a malformed type, and `covers`, tri-state
  for whether C decides a well-formed one itself (eval.c). A type that C decides alone is the name of a
  condition type, T, NIL, or an OR, AND or NOT of those, 16 deep. The evaluator and the machine ask
  `clause_type` where the form begins. lisp/host/vm.lisp asks the same well-formedness question
  (`condition-type-p`). No Lisp runs to find a clause that C decides alone, so such a clause still takes a
  full stack or a full heap. A REPL's own clause for SERIOUS-CONDITION depends on that. TYPEP now decides
  any other type that it knows (`clause_typep`), where Lisp can run. A full stack or heap has no room for
  that call, and passes such a clause over.
- **C reads `%*HANDLERS*`, `%*RESTARTS*` and the structure RESTART.** They are Lisp's (lisp/boot.lisp).
  `offer` in eval.c goes through the clusters of `%*HANDLERS*`. `debugger_wanted` asks whether `%*RESTARTS*`
  is empty. The printer knows the first two slots of a restart by their positions (print.c). If you change the
  shape of one, change both sides. `offer` examines the list before it follows it, as it does a form, because
  any code can bind the variable.
- **INVOKE-DEBUGGER ends in the debugger or in the restart ABORT.** It ends in the debugger where the debugger
  stops (see "The debugger"). Otherwise it ends in the restart ABORT that a REPL offers around each form
  (lisp/repl.lisp, `answer`). Any other code that evaluates what a person typed offers the same restart.
  If it does not, a BREAK there goes to the top level of its thread.

## Which transcript gets an entry

- **No form of tools/language.txt or tools/objects.txt may come to INVOKE-DEBUGGER under SBCL.** Examples are
  a BREAK, and an ABORT with no restart of the form's own around it. A continued ASSERT with places is one
  too: it asks on the terminal. The host tests give SBCL those forms as a script, and SBCL ends there. Put
  such a form in tools/session.txt, which only a kernel answers. Or put it in the evaluator's texts, which
  have `asking` for questions on the terminal. The SBCL debugger hook does not change this rule, because the
  console's debugger is off there.
- **Which file gets a new entry.** An entry that SBCL answers with the same text goes into tools/language.txt.
  An entry about the object system goes into tools/objects.txt, where lisp/clos.lisp under SBCL answers too.
  There an instance is an SBCL structure, so EQUALP of two instances is true: such an entry goes into
  tools/language.txt. An entry that only a kernel answers goes into tools/session.txt. Ask SBCL about each
  entry before you add it, and take the kernel's answer from a boot.

## The self-test and the evaluator's texts

- **The evaluator's texts run before lisp/clos.lisp loads.** TYPEP and COERCE are not there yet, and a
  self-test text cannot use the object system. Put such a check in tools/language.txt or tools/objects.txt.
  The ANSI suite program (build/ansi/clara) runs the reader's texts and not the evaluator's. Boot a kernel after you
  change the evaluator's texts.
- **A count in a self-test text reaches its limit one day.** The self-test asks for a collection after
  compiled code allocated two times the heap in use (`stops_to_collect`, kernel/lisp/lisp.c, issue #651). In
  0.0.267, 20,000 lists went over the limit by 39 KB, and 100 more lines in lisp/boot.lisp stopped each boot.
- **A self-test text leaves its names in COMMON-LISP-USER.** A text that the self-test evaluates outside its
  own package is read in COMMON-LISP-USER. A name that it invents stays there in each world.
  `stops_to_collect` uses I, N and GROW, which were there before. The first texts of #651 left LISTS, FREE,
  DEEP and SIZE. To see the names, list the symbols of COMMON-LISP-USER in a new world of main and of the
  branch.
- **COMPILE gives three values, and the self-test prints each value of a text.**

## The reader and Lisp (`read.c`)

- **Before the reader calls Lisp: `whole`, `hold` and `made`.** Lisp runs in the reader for a form after `#.`
  and for the constructor of a `#S` (kernel/lisp/read.c). Before it runs, the text of the form must be
  complete (`whole`). What the reader holds goes on the value stack (`hold`). That is its lists, its labels,
  and the package of the text while a feature is read in KEYWORD. What comes back goes through `made`. A new
  place where the reader calls Lisp does all three.
- **A new place where the reader calls Lisp also does `again`, `keep` and the `r->dry` count.** It asks first
  whether the previous read has the answer (`again`), and leaves its own answer for the next read (`keep`). A
  reader that came with a cons (`r->given`, CLARA:READ-TYPED) comes back with a text that stopped short, and
  nothing must run two times for it. `read_conditional` does the same for the result of a `#+` or a `#-`,
  because a form that ran since then can have changed `*FEATURES*`. In a reader that runs no Lisp (`r->dry`:
  the reader of `whole`, and CLARA:READ-AS-WRITTEN), the place gives the form as written and counts it
  (`r->passed`). That count tells `read_conditional` that it can no longer say what a feature comes to.
- **The reader's self-test evaluates nothing.** The value stack is not there yet when the reader's self-test
  runs, and a `lisp_push` there is a fault. So a text of `forms` or `refused` evaluates nothing. A text with a
  form to evaluate goes into `evaluations`, in a string for READ-FROM-STRING. The reason: a `#S` in the text
  of a row is read before the row's DEFSTRUCT runs, and a label holds for the whole row.
- **`r->suppress` covers what the reader leaves out and what it passes over.** It covers the form after a `#+`
  that does not hold. It also covers each form of a reader that READ-FROM-STRING made while `*READ-SUPPRESS*`
  was true (`r->passing`, set after `lisp_reader_init`). Then no object is made of a token, nothing runs for a
  `#.` or a `#S`, and a comma needs no backquote around it. What follows a `#` must keep to nothing that only
  an object that is kept must keep to. A new refusal in read.c asks `r->suppress` first.
- **A new place that calls Lisp asks `r->passing` too.** In a form that is passed over, `read_conditional` removes the
  suppression to read the feature of a top `#+` for what it says. Nothing may run there either. The prompt, LOAD and CLARA:READ-AS-WRITTEN make readers that do not ask the variable. Thus
  a `*READ-SUPPRESS*` that somebody left true costs them no form (issue #452, `DESIGN.md` has the reason).
- **`collector_selftest` and the free blocks of the reader's self-test.** `collector_selftest` says that a
  second lot of objects fits where the first lot was. That holds only when no two objects of the first lot are
  freed as one block. The reader's self-test leaves free blocks, and two objects of the lot can lie side by
  side in one. So the test first fills those blocks with a list that it holds. If it says that the heap grew
  by a few words after a change to the reader's texts, examine the free lists before the collector.

## The debugger (Julio's issue #354)

- **Where the debugger is.** It is `debugger` in lisp/repl.lisp. INVOKE-DEBUGGER and BREAK call it through
  `CLARA:PROVIDE-DEBUGGER` (lisp/boot.lisp, `%give-up`). It stops inside a form of a REPL whose
  `clara.repl:*debugger*` is true: in a REPL window, or at the console after a `setq`. It stops also in
  a window `Debugger: ` of a thread that `run-debugged` runs (issue #454).
- **Ctrl-C stops a form of a REPL in the debugger while `*debugger*` is true (`interrupted`, issue
  #453).** The debugger then offers ABORT and no CONTINUE. Thus a Ctrl-C in a REPL window stops in the
  debugger. A test that presses it waits until the form runs, and leaves the debugger with `top`. Else the
  form binds `clara.repl:*debugger*` to NIL, as `calm` does in tools/resumed.txt.
- **A Ctrl-C at a long product or division offers CONTINUE now (issue #742).** `lisp_integer_multiply` and
  `lisp_integer_divide` put their integers and their result on the value stack and pass ASK 1 to
  `lisp_break_point` (eval.c), so the keyboard interrupt calls Lisp there and a collection is safe: no object
  moves. The reader, the printer and a thread that waits in `attend` for another thread's sum pass ASK 0 and
  offer ABORT only. `(long-product)` in tools/resumed.txt shows the CONTINUE restart.
- **A thread of the system is made with `clara::%own-thread`, not `clara:make-thread`.** `thread-start` gives
  no debugger window to a thread with that mark. Only a program's `clara:make-thread`, `launch` and
  `run-command` make threads without it (issue #454).
- **A test that makes an application or a command fail while the window manager runs waits in a debugger
  window.** Set `clara.repl::*window-debugger*` to NIL around it, as the host tests "Nothing", "Broken"
  and "Missing" do, or end the thread.
- **No debugger line begins with two spaces.** A session of the test run and a transcript of the manual take
  such a line for a typed line (tools/boottest.sh, site/build.py). So what SBCL's debugger indents by two,
  this one indents by one. That is the condition's text, the restarts, the names that a prefix can mean, and
  the lines of HELP. A new line of the debugger keeps to that. A host test holds the lines of HELP to it.
- **The console's debugger is off, and stays off.** Each session and each transcript shows an error as "error:
  " and goes on. A session that turns it on turns it off again and ends at the REPL's prompt. At the end
  of input the debugger gives up the form, and the REPL then finds the end. Thus a session that ran off
  its end in the debugger shows an END-OF-FILE that nobody typed.
- **How a line typed at the debugger prompt is written.** In a session it is `^A text`, before the kernel's
  line `0] text`. In the manual it is `0] <kbd class="answer">text</kbd>`, as an answer to a question is. The
  second line of a form typed there begins with two spaces in both, like any other.
- **The debugger's lines go into the REPL history.** They are a REPL's lines (`*begun*` is bound around
  each). Thus a REPL window keeps them in its history. These include the lines that the session typed at the
  debugger in the window: the lists of `(clara.terminal:history)` in tools/session.txt and tools/resumed.txt.
  The count in tools/upgrade.txt includes them too.
- **Debugger commands are in `*commands*`, and `*help*` names each.** A host test holds `*help*` to that. A
  new command can begin like the name of a restart. A prefix that both can mean is then ambiguous. The manual
  says which prefixes are enough (`c` for CONTINUE, `abort`).
- **`step`, `next` and `out` step from one safe point to the next (issue #740).** A safe point is a call of
  a function in Lisp and a jump backwards. `step` stops at the next one, whatever the call; `next` stops at
  the next one of the frame that is looked at, over its calls; `out` goes on until the frame returns, and
  shows the values. They work at the granularity of the calls that `g_call` has, the compiled ones, as
  `return` and `restart-frame` do.
- **A step needs the restart CONTINUE to go on (issue #740).** Ctrl-C and BREAK offer one, a plain error does
  not. `step-on` (lisp/repl.lisp) looks for one and says so when there is none, then calls `cl::%step`
  with the mode and the frame and invokes CONTINUE. The substrate brings the thread back at the safe point
  that stops the step, through `CLARA::%STEPPED` (lisp/boot.lisp), as Ctrl-C comes back through
  `CLARA::%INTERRUPTED`.
- **The step stops in no resume function (issue #740).** `step` descends into a called function, but the
  path back from the debugger (BREAK, `%GIVE-UP`, `%STEPPED`, `%INTERRUPTED`) has safe points of its own as
  it returns by CONTINUE. `step_resuming` (vm.c) keeps the step out of those four, and `g_step_from` keeps it
  out of the debugger's own frame. Without both, `step` stepped the resume and never reached the callee, and
  `calls` (which cuts the chain at BREAK) showed the caller. The set is the one that `calls` leaves out.
- **The step costs a plain call nothing (issue #740).** A thread that does not step sets nothing and looks at
  nothing new: the safe points already look at `lisp_attention`, which `cl::%step` sets. So `out` stays at the
  safe points too: it stops at the first safe point after the frame returns, in the caller, and does not show
  the values the frame returned. Showing them needs a look at every return, which the path of a plain call
  cannot pay.
- **The debugger under SBCL (`to-debugger`, `debugged`).** lisp/host/clara.lisp puts `to-debugger` into
  `sb-ext:*invoke-debugger-hook*`. It does what INVOKE-DEBUGGER does here: the function in `*DEBUGGER-HOOK*`,
  then the debugger, then SBCL's own, which ends a script. SBCL calls that function with the variable bound to
  NIL, so it binds the variable to itself again while the debugger runs. SBCL has its own restarts around a
  file that it loads, and they would show in the debugger's list. So the tests bind
  `sb-kernel::*restart-clusters*` to NIL around what they type (`debugged`).

## The call chain and backtraces (0.0.121)

- **The call chain on the value stack.** Behind the variables of each compiled call is one word of the value
  stack. It holds the place of the variables of the calling call, or 0. The file kernel/lisp/eval.h has the
  picture. `g_call` is the innermost call of the running thread, kept with the thread's stacks
  (`lisp_evaluator_out`, eval.c).
- **Each place that makes a call's variables writes that word.** Three places do it: `machine` where it begins
  a call, and `lisp_native_arguments` (both vm.c). The third is the code that `lower` writes where a function
  begins (lisp/native.lisp), whose stack check counts the word. A fourth place that you add does the same.
- **A change to the words of a call is a new FORMAT in image.c.** A saved world holds the processor code that
  it made, and that code lays out a call.
- **Set `g_call` in each C function that processor code calls and that can call Lisp.** `g_call` is correct
  whenever C runs. Processor code does not store it: it keeps the place of its variables in a register. So
  each such function takes that place and sets `g_call` first: `native`, `lisp_native_safe_point`,
  `lisp_native_arguments` and `lisp_native_slow_call` in vm.c. The last one goes through `lisp_native_call` in
  both entry.S files. A new way from that code into C does the same, or a backtrace from there begins at a
  call that is over.
- **The machine sets `g_call` where a call begins and restores it at both of its returns.** `top_level` panics when a call is left in it.
- **CALLS_SHOWN and CALLS_NAMED test the call chain at each boot.** These two evaluator texts in lisp.c test
  what the parameters of each kind show. They also test which call is innermost when a C function fails, when
  arguments are refused, and in a thread of its own. The evaluator leaves no calls, so its answers are lists
  of NIL. The answers of compiled code are in `compiled[]`. If you remove either call of `lisp_handle` from
  vm.c, that boot panics: try it after a change to how processor code leaves a call.
- **`lisp_p_backtrace` holds raw stack pointers.** `lisp_p_backtrace` (vm.c) follows the chain with pointers
  into the stack in C variables while it makes its lists. That is safe only while making an object never
  collects, which is true: a collection runs at a safe point. It panics on a call that says it came from a
  call that is not below it.
- **Under SBCL the calls are made up (`led-there`, `calls`).** `clara:backtrace` there gives `clara::*calls*`
  (lisp/host/clara.lisp), which is NIL unless a test binds it. So the other debugger tests show no call line.
  The tests put the debugger's own entry at the front of the list, as a kernel has it (`led-there`). `calls`
  in lisp/repl.lisp leaves it out, and leaves out `unhandled`, `interrupted`, `thread-failed` and the
  function in `*window-debugger*`. If you add a function between INVOKE-DEBUGGER and the debugger, or
  between a REPL's handler and INVOKE-DEBUGGER, examine `calls`.
- **`calls` calls `cl::%call-places` itself.** A function between them shifts the places by one call against
  the backtrace (issue #456).
- **A function with `&optional` or `&key` has one slot more, right after its parameters.** The slot holds
  the word that says what a call passed: the count of positional arguments in bits 0 to 15, and a bit for
  each of the first 45 keyword parameters (issue #457). Each thing that counts the slots of a function
  counts it: the compiler, `check` in vm.c and lisp/host/vm.lisp.
- **A parameter's cell exists only when no parameter before it is `LISP_UNBOUND`.** `cell_made` in vm.c
  says so, and `opened` and `variable_at` open a cell only then (issue #726). Until then the parameter holds
  its argument as it is.
- **A write at the debugger prompt to a variable that an inner function copies is refused.** The compiler
  marks such a variable `(name . T)`, and `variable_at` refuses the write also before the call made the
  closure (issue #727). A read still works.
- **The line under the restarts is one more row in a REPL window.** The rows that tools/session.txt reads
  after `(car 7)` count it. That session goes to the outermost call at the console, `7] ` and
  `(CLARA.REPL:RUN)`, and the manual lists all of the calls. A function more between a REPL and
  the form that it evaluates changes those lines in both.
- **A function's code is one push longer at its start.** The host test that holds FIB's code to a size has the
  figures (lisp/host/tests.lisp).

## The file lisp/clos.lisp under SBCL

- **SBCL cannot load lisp/clos.lisp as it is.** It is the second such file: it gives Common Lisp's own names
  (DEFCLASS and the rest) their meaning. The host tests take it by its first four forms: `(in-package
  "COMMON-LISP")`, the `(export '(...))` of those names, the DEFPACKAGE of CLARA.CLOS, and the IN-PACKAGE.
  Under SBCL the tests read it one form at a time into CLARA.CLOS. Each exported name hides behind a symbol of
  that package (`load-objects`, lisp/host/tests.lisp).
- **Export a name only when the language did not have it before.** A name that the language had, and that the
  file calls, would be a symbol of CLARA.CLOS that nothing defines. The tests say so. The script site/build.py
  also reads the export list for the manual's lists of names. The rest of the file is the subset, as in any
  file of the world. Its own names are internal to CLARA.CLOS.
- **The 27 kernel functions of lisp/clos.lisp are in its `#+clara` block, at its top (issue #300).** Only
  there does the file name a symbol of lisp/boot.lisp or the substrate: `cl::%type-of`,
  `cl::%function-structure`, `cl::%set-function-structure`, `cl::%structure`, `cl::%condition`,
  `cl::%setf-name`, `cl::%printed`, `cl::%address` and `cl::%plain`. For a structure that is made empty and
  filled: `cl::%make-structure`, `cl::%structure-ref` and `cl::%structure-set`. For ETYPECASE and CTYPECASE,
  since 0.0.218: `cl::%no-clause`, `cl::%no-clause-for` and `cl::%place`. For the PROGRAM-ERROR of an
  incorrect definition, from 0.0.233: `cl::%make-condition`. For a condition's report, run when `plain-text`
  writes the condition for a person: `cl::%condition-text` (issue #302). `condition-type-slots`, for
  CLASS-SLOTS of a type of condition, is the 27th. Under SBCL lisp/host/objects.lisp defines the 27 from
  what SBCL knows.
- **A `cl::%` name elsewhere in lisp/clos.lisp stops SBCL's reader.** SBCL may not intern a symbol in
  COMMON-LISP. Only `make host-test` shows it, because no boot reads the file under SBCL. Run `make host-test`
  after each change to lisp/clos.lisp. Run it also after a change to a lisp/boot.lisp function that
  lisp/host/tests.lisp reads with `read-from-boot` (PARSE-INTEGER and `%part-end` are two). A helper that such
  a function calls must be read there too, or made there.

## Definitions: DEFCLASS, DEFGENERIC and DEFMETHOD

- **An incorrect DEFCLASS, DEFGENERIC or DEFMETHOD is a PROGRAM-ERROR (issue #599).** It goes through
  `wrong-program`. Examples are a slot or an option two times, an option that does not exist, and a keyword
  that no method accepts. An error with its cause in the world stays a plain ERROR: a class that is not there,
  an impossible class sequence. A new error of the first type calls `wrong-program` and gets an entry with its
  text in tools/objects.txt.
- **A class can come before its superclass (issue #600).** Until the superclass is there, a stand-in has its
  position in the direct superclasses. The stand-in comes from `class-above`: a
  CLARA.MOP:FORWARD-REFERENCED-CLASS that FIND-CLASS gives back too, and that DEFMETHOD takes for a parameter
  (issue #621). FIND-CLASS still signals its error for a name that no class waits for. The class waits:
  `finalize` calls `missing-above` first. That function replaces each stand-in with its class when the class
  is there. It does the DEFCLASS checks for the subclass (`check-above`), and names a class that is not there.
- **Functions that calculate a class reject a waiting class.** `fresh` and `a-class` reject it. The readers of
  the data of a definition use `any-class`, which does not. A class with `:metaclass` can wait too (issue
  #621).
- **A DEFGENERIC keeps its `:method` methods in the slot `own` (issue #268, 0.0.313).** The next DEFGENERIC of the name removes them before it examines the parameters, as SBCL does. So a transcript can have such a
  form.
- **Method parameters must agree with the generic function in `&rest` and `&key` too (since 0.0.216, issue
  #402).** The check is `goes-with-p` (lisp/clos.lisp, CLHS 7.6.4). It covers the methods of the system's own
  files too, which are refused as the file loads. CALL-NEXT-METHOD with arguments calculates the applicable
  methods two times (`other-arguments`).

## tools/objects.txt and SBCL's object system

- **tools/objects.txt is answered three times.** SBCL's own object system is the second opinion on
  lisp/clos.lisp: the part of its tests that nobody here wrote. Under SBCL, lisp/clos.lisp must answer the
  transcript to the letter, apart from addresses (see "Addresses"). SBCL's own system must fail where the
  answer is an error, and succeed where the answer shows a `#<`. Otherwise it must give the same text. A
  kernel answers it in the boot x86_64-objects of `make test`.
- **x86_64-objects starts from a saved world, with 300 seconds.** Since 0.0.72 that boot starts from the world
  that the first x86_64 session saved. So the transcript begins with `(cl:in-package "COMMON-LISP-USER")`, as
  tools/format.txt does. A start from the files was 25 of that boot's 90 seconds where CI emulates the
  machine. The 470 forms took 58 of them in CI's container, and a form takes a tenth of a second there. Since
  0.0.78 the boot has 300 seconds (`TIMEOUT=` in the Makefile's line), like the other long sessions. Its 595
  forms took 69 of the 90 in that container, and a slow runner types slower.
- **Names that tools/session.txt defines are there when tools/objects.txt is typed.** `tank` is there, a
  class, and the form that defines it again answers as before. If a kernel answers a new form otherwise than
  both systems under SBCL, look for this first.
- **A new session entry takes no name that the transcripts define.** tools/objects.txt, tools/format.txt and
  tools/language.txt are all typed into a world that a session saved. A structure `spot` of the session made
  the transcript's `(defclass spot ...)` an error (0.0.228). Only the whole `make test` showed it, because no
  check of planted mistakes boots that transcript.
- **A session's DEFUN name cannot be a generic function in the transcripts (since 0.0.74).** The transcript's
  `deepness` and `aglow` were `depth` and `lit`, which tools/session.txt defines. The boot refused them where
  both systems under SBCL took them. The reverse also holds. A new DEFUN in tools/session.txt takes no name
  that a transcript of that world uses for a generic function or an accessor. The session's `per-hour` was
  `rate` (0.0.121), an accessor of the transcript's `savings`. Only the boot x86_64-objects showed it.
- **Run `git grep -w` for a new name in tools/ before you add the form.** tools/resumed.txt,
  tools/upgrade.txt, tools/format.txt and tools/language.txt are also typed into such a world. A DEFVAR is no
  different, because DEFVAR does not change a variable that has a value. The transcript's `*looked-above*` was
  `*asked*` (0.0.183), which tools/session.txt has with a number in it. The
  manual's boots start from the files and have a world of their own.
- **A form of tools/objects.txt shows nothing that the two systems write differently.** Examples are the type
  of a character past ASCII and the text of a substrate error. Each error in it is one that lisp/clos.lisp
  words itself. What only a kernel can answer goes in tools/session.txt, tools/resumed.txt and the manual. A
  new thing in lisp/clos.lisp gets its forms in tools/objects.txt: type the form and the answer that should
  come back. The host tests say what each system answers when that is not it.
- **Random classes, methods and redefinitions test both systems (`both`, `chance`).** They test a change to
  the precedence list, to which methods fit and in which order, or to how an instance follows its class.
  SBCL's SORT uses up its list, and ClaraOS's does not: a kept list gets a COPY-LIST before it is sorted. SBCL
  keeps a class that it refused among the subclasses of the classes it was to be a kind of. It then fails when
  one of those is defined again. So the classes that the random tests define again are a family that is never
  refused.
- **The host tests interpret the forms for lisp/clos.lisp under SBCL (`answer-of`).** The file itself is
  compiled, and a form asks the same of it either way. Compiling each form was a quarter of the time of that
  section of the host tests. Since 0.0.72 SBCL's own object system also gets the transcript's forms
  interpreted, which saved more than half of their cost there. It answers the same compiled or interpreted,
  except in one known case. Where a shared slot was made unbound, the next MAKE-INSTANCE fills it again when
  the form is interpreted.
- **`*compiled-for-theirs*` and `*theirs-compiled*`.** A form with a piece of text that
  `*compiled-for-theirs*` lists is compiled for SBCL, as its users' forms are. If a new form fails for SBCL
  alone, try it compiled first. Add a line there when the compiler's answer is the one to hold to. The random
  forms (`both`) are interpreted for both systems (`*theirs-compiled*`). They ask which methods run and in
  which order, and compiling them was a third of their time.

## Documentation texts: DOCUMENTATION and DESCRIBE

- **A defining form that takes a text keeps it (lisp/clos.lisp).** It keeps it in a field of what it defines,
  or with `keep-text` under `(kind . name)`. The manual's table under "What a definition says of itself" gets
  a row for it.
- **Where documentation entries go.** What SBCL's object system answers alike goes to tools/objects.txt. The
  text of a DEFUN, a DEFSTRUCT, a DEFTYPE or a DEFPACKAGE goes to tools/language.txt. The reason:
  lisp/clos.lisp under SBCL sees no function body and no hook of boot.lisp. DESCRIBE's own words go to
  lisp/host/tests.lisp, through `described`.
- **A `described` check prints no function, package or instance on its first line.** SBCL writes
  `#<INTERPRETED-FUNCTION BARE>` and `#<COMMON-LISP:PACKAGE "KEYWORD">`. Leave out an entry for the wrong
  number of arguments of a plain function, because it has SBCL's words under SBCL.
- **An error entry of tools/language.txt holds this system's words.** A script that writes entries from SBCL's
  answers (`entries3.py` was one) writes SBCL's words: correct the line.
- **A compiled function's text shows only in a boot.** A kernel compiles what is typed or loaded, and the host
  program that answers a single form does not. A compiled function has its text as the last constant of its
  code (`*text-mark*`, lisp/compiler.lisp).
- **Two-space lines in a session.** A line that begins with two spaces is the kernel's when it
  follows a line of the kernel's (tools/boottest.sh). It is typed when it follows a typed line.

## Methods by hand

- **A method enters a generic function only through `check-method` and `install-method`.** This holds for
  FIND-METHOD, REMOVE-METHOD, ADD-METHOD and ENSURE-GENERIC-FUNCTION (lisp/clos.lisp, "Methods by hand"), and
  for DEFMETHOD. A method leaves through REMOVE-METHOD, or when another method takes its place.
- **Ask `method-home` whether a method is still in its generic function, never the field alone.** A method keeps the generic function that it was last a method of.
- **An entry of tools/objects.txt does not print a removed method.** SBCL writes it without a name.

## The generic functions that the object system does not call (issues #649 and #662)

- **Call the plain functions in new object system code (0.0.301, 0.0.302).** CLASS-NAME, `(setf class-name)`,
  ADD-METHOD, REMOVE-METHOD, FIND-METHOD, METHOD-QUALIFIERS and FUNCTION-KEYWORDS are generic functions with
  one method each. lisp/clos.lisp itself calls `class-proper-name`, `added-method`, `removed-method`,
  `found-method`, `qualifiers-of` and `keywords-of`. Call those, so that a method of a program cannot stop the
  object system.
- **The slot of the class structure is `proper-name`.** A slot `name` makes DEFSTRUCT define a function
  CLASS-NAME.

## Metaclasses (Julio's issue #299, 0.0.183)

- **Only a class with `:metaclass` goes through the protocol.** A class whose class is a program's kind of
  STANDARD-CLASS, named after `:metaclass`, goes through the generic functions of the protocol
  (lisp/clos.lisp, "Classes of classes"). A class of STANDARD-CLASS itself never does. `class-metaclass` is
  NIL for it, and that one test is all that the ordinary path pays.
- **Write what the object system does for a class one time, in a plain function or a macro.** Examples are
  `settle`, `merged-slot`, `merged-defaults`, `slot-read` and the three beside it, `define-anew` and `make`.
  The protocol's method for STANDARD-CLASS calls it. A change to one of them is a change for both kinds of
  class. A new thing that only one path does is a mistake.
- **The slots that a class gets from its class are in an instance beside it (`class-self`).** That instance
  never leaves the file: a generic function gets the class (`holder`, `class-now`, the third argument of
  `bring-up`).
- **The own function of the generic function MAKE-INSTANCE does the work of its two methods while it has only
  those.** A third method of the system's would end that for each program.
- **The fifth form of lisp/clos.lisp exports the protocol names.** It is a DEFPACKAGE of CLARA.MOP, because
  the file names them before it defines them. Each name is in the manual's list.
- **Time SLOT-VALUE and MAKE-INSTANCE of a class without `:metaclass` after a change to this part.** ROADMAP.md ("Metaclasses") has the numbers to hold.
- **Ask SBCL about a class with `:metaclass` only after an instance exists.** This holds for `clara.mop:class-precedence-list` and `clara.mop:class-slots` in tools/objects.txt. SBCL works such a class out at its first use, and fails before.
- **Do not ask both systems about a protocol method that counts its calls.** Here a class is worked out
  whenever some class was defined again since its last look.

## How an instance follows its class

- **An instance follows its class at two places only.** These are a look at a slot (`current`) and a call of a
  generic function with it (`class-in-call`, from `dispatch` and `applicable`). CLASS-OF changes nothing.
- **A class works out what it keeps only when `*epoch*` moved (`fresh`).** A redefined class, a redefined
  method combination and MAKE-INSTANCES-OBSOLETE move it (see "Method combinations" and "CHANGE-CLASS").
  Nothing else moves it. All code that reads the precedence list, the slots or the layout of a class gets it
  from `fresh`.
- **A generic function drops what it keeps (`tune`).** It does this when its methods change, or how they are
  put together, and when the number of `*epoch*` moved.

## Generic functions are functions (Julio's issue #66)

- **A generic function is a function that carries a structure.** `struct lisp_function` has a word for the
  structure (`structure`, kernel/lisp/lisp.h). `%TYPE-OF` and the printer read it (`lisp_carried`), and a call
  never does. `cl::%function-structure` reads it, and `cl::%set-function-structure` writes it for a function
  in Lisp. A change to that struct, as to any in lisp.h, is a new `FORMAT` in image.c.
- **The structure `standard-generic-function` never leaves lisp/clos.lisp.** Code that hands a generic
  function to a program hands the function (`standard-generic-function-function`). Examples are DEFGENERIC and
  the first argument of NO-APPLICABLE-METHOD and of NO-NEXT-METHOD. Code that takes one from a program asks
  `kept-by`, which says when it got something else. `generic-of` takes the structure too, so that the printer
  does not fail on one in the slot of a method.
- **A name has a generic function when its function is one (`generic-named`).** Nothing is kept on the name's
  property list.
- **Use only what `carry` gives back.** Under SBCL the carrying function is another object: an SBCL object that can be called (lisp/host/objects.lisp). On the machine the two are
  one, so a mistake there shows under SBCL alone.
- **How a generic function prints.** Its method of PRINT-OBJECT writes it wherever the printer can ask, and it
  is `#<FUNCTION AREA>` where the printer cannot. So a session that shows `#'name` shows
  `#<STANDARD-GENERIC-FUNCTION NAME (2)>`, with the number of its methods. That number changes when a method
  is defined before that line.
- **What only a kernel can say of a generic function is in tools/resumed.txt.** That is: it comes back as it
  was from a saved world, the text of a substrate error, and the function as `plain-text` writes it. The
  substrate's part is in the self-test (`evaluations`, kernel/lisp/lisp.c).
- **A funcallable instance needs no kernel change, because the carrying function is one already (issue
  #566).** A generic function of a program's own class holds a `discriminator` box, made from
  `compute-discriminating-function`. The carrying function it already has calls that box. `class-of` reaches
  the program's class through one `class-of-kind` clause, keyed on the `standard-generic-function` kind,
  which any other argument skips. The slots live in a `self` standard-object beside the structure, reached on
  `holder`'s third clause, which a standard object never falls to. So the hot path of a standard call,
  `make-instance` and `slot-value` stays untouched.

## Call cost of the Metaobject Protocol (issues #565 and #566)

- **The hot path of the object system is not the MOP readers.** A call of a generic function goes through
  `dispatch`, `applicable` and `effective`. `make-instance` goes through a class's layout, and `slot-value`
  goes through a slot's location. `class-slots`, `class-direct-slots` and the `slot-definition-*` readers are
  off that path. So neither #565's slot instances nor #566's generic-function protocol add anything to a
  call. Measured on aarch64 under HVF: 193 ns a generic call, 93 ns a `slot-value`, and 1593 ns a
  `make-instance`, each within the base's load noise.
- **Measure object-call cost on aarch64, not x86_64, on an Apple Silicon Mac.** aarch64 runs under HVF at
  near-native speed. x86_64 runs under QEMU TCG emulation, about 16 times slower, so it is not the regime a
  call-cost limit names. Boot the two trees back to back and take the minima. The first of such a pair pays
  about 2% more for the Mac's own load.
- **A timing session has `> ` lines with no expected output, so `boottest.sh` reports it FAILED.** That
  failure is only the transcript comparison, and the kernel still ran and halted. Read the "N milliseconds"
  lines from `build/boot-<name>.log` instead. Other sessions that time object or generic-function calls report
  the same way.

## Addresses (Julio's issue #65)

- **An address is never compared.** An instance of a class with no method of PRINT-OBJECT prints as `#<ACCOUNT
  {40000012A458}>`. `:identity t` of PRINT-UNREADABLE-OBJECT writes the same number of any object, last before
  the `>`. The code is `write-identity` (lisp/clos.lisp), `%ADDRESS` (builtin.c), and the printer's own for a
  structure that it can ask nobody about (print.c). The number stays the object's while the object exists. It
  is different on each machine, at each boot and after any change that makes an object before it.
- **The tests replace addresses with `{...}`.** The script tools/boottest.sh replaces any digits between
  braces before a `>` with `{...}`, in the session and in the kernel's output (`addresses`, `check_session`).
  The host tests do the same with tools/objects.txt (`without-addresses`). A session writes `#<ACCOUNT
  {...}>`. The manual writes an address as a screen showed one, which reads better and is checked as little.
- **Where to see what the kernel said.** See build/session-<name>.txt for the kernel's output as it was, and build/asked-<name>.txt for the session as compared.
- **Ask about an address in Lisp, with an answer that has no address.** To show that two objects differ and
  one stays the same, compare the texts: `(equal (prin1-to-string one) (prin1-to-string other))`, in
  tools/objects.txt. To show that the digits are the address, ask at a kernel, where FORMAT has `~X` and
  `cl::%address` is there (tools/resumed.txt). Such a form also shows a `#<` in its answer, so SBCL's own
  object system only has to succeed. SBCL's collector moves objects and their addresses, so two texts of one
  object can differ there one time in a long while.
- **lisp/host/objects.lisp never asks SBCL where an object is.** SBCL moves objects, so `address-of` there gives numbers of its own, which an object keeps.
- **A self-test text that shows a marked structure cuts the address out of what it compares (kernel/lisp/lisp.c).**
- **A deferred report that names a stream has a volatile address.** `strip_identity` already drops it, to
  `{...}`, before a self-test answer is held against what it must be. A self-test text need not cut the
  address out itself with `subseq`/`position`: it holds the whole printed form with `{...}` instead, which
  reads better and is the same answer each time (kernel/lisp/lisp.c, issues #393 and #505).

## The classes of integers and TYPE-OF

- **The class of an integer is FIXNUM or BIGNUM, both below INTEGER (Julio's issues #67 and #265).** The
  substrate says INTEGER of an integer that fits a word and BIGNUM of a longer one (`%TYPE-OF`).
  `class-of-kind` makes the class FIXNUM of the first, for CLASS-OF and for a call alike (`class-in-call`).
  Each class that the language begins with, and that the substrate has no name for, is a row of the table in
  lisp/clos.lisp. It is also a line there. TYPEP has no line of its own for either: they are classes like any
  other to it.
- **Tests of FIXNUM and BIGNUM.** SBCL also names the two classes FIXNUM and BIGNUM. tools/objects.txt asks
  both systems for FIXNUM, and for a method for it beside one for INTEGER. The host tests ask both for BIGNUM
  (lisp/host/tests.lisp). There SBCL's fixnums are the kernel's, 62 bits and a sign. So `kind-of` in
  lisp/host/objects.lisp tells the two apart as the substrate does. The file tools/language.txt asks a kernel
  for methods for FIXNUM, BIGNUM, INTEGER and an EQL specializer that is a bignum.
- **TYPE-OF answers as SBCL does (Julio's issue #325).** It no longer gives the name of the class for
  everything. `DESIGN.md` has what Julio decided.
- **TYPE-OF of integers and symbols.** An integer is `(INTEGER 0 4611686018427387903)`, BIT for a 0 or a 1,
  and FIXNUM below zero. An integer too long for a word is `(INTEGER 4611686018427387904)` above zero and
  BIGNUM below. T is BOOLEAN, and a keyword is KEYWORD.
- **TYPE-OF of arrays.** An array says what it holds and the length of each dimension: `(SIMPLE-ARRAY
  CHARACTER (3))`, `(SIMPLE-VECTOR 2)`, `(VECTOR T 3)`, `(SIMPLE-BIT-VECTOR 3)`, `(SIMPLE-ARRAY T (2 2))`. A
  fill pointer does not make a dimension shorter.
- **TYPE-OF of characters and compiled functions.** A character is STANDARD-CHAR, BASE-CHAR below code 128, or
  CHARACTER. A compiled function is COMPILED-FUNCTION. SUBTYPEP places both names below the class, as an AND
  of the class and a SATISFIES (`canonical-list`).
- **Two TYPE-OF answers differ from SBCL's and stay out of the transcripts.** Other objects still give the
  name of their class. A character past ASCII is CHARACTER here and EXTENDED-CHAR in SBCL. For a string that
  is not simple, SBCL writes `(AND (VECTOR CHARACTER 3) (NOT SIMPLE-ARRAY))`, and ClaraOS writes `(VECTOR
  CHARACTER 3)`.
- **TYPEP and SUBTYPEP must agree with each TYPE-OF answer.** TYPEP must take the answer for a type of the
  object, and SUBTYPEP for a type below the object's class. The file tools/language.txt asks a kernel and SBCL
  for the answers. PRINT-UNREADABLE-OBJECT writes them, so tools/objects.txt has two.

## Slots and shared slots

- **MAKE-INSTANCE does not fill a shared slot that has no value (issue #660, 0.0.299).** SHARED-INITIALIZE
  fills such a slot from its initform. MAKE-INSTANCE does not (CLHS 7.1.4): `make` binds `*made*` to the new
  instance, and `fill-slots` passes over the shared slots of that instance. SBCL's answer depends on the path
  of the call. So a transcript for the two systems asks about a direct SHARED-INITIALIZE, not about a new
  instance.
- **Slots of a structure or a condition go through `plain-kind` and `plain-slot` (since 0.0.256, issue
  #592).** `plain-kind` says whether a class is one of the two, and `plain-slot` does the operation
  (lisp/clos.lisp). SLOT-VALUE, its SETF, SLOT-BOUNDP, SLOT-MAKUNBOUND, SLOT-EXISTS-P and WITH-SLOTS go
  through them. A condition of the system has no slots by name. A new slot operation asks `plain-kind` before
  it requires a standard object.

## Where ClaraOS follows the standard and SBCL does not

- **Forms where ClaraOS follows the standard or the suite stay out of shared transcripts (issues #664, #667
  and #668, 0.0.304 to 0.0.308).** IMAGPART of a negative float is -0.0. SXHASH gives 0.0 and -0.0 one code.
  SUBTYPEP of two `(complex ...)` types goes by the upgraded types of the parts. A transcript that the two
  systems answer has no such form.
- **A hash table does not use SXHASH's mode.** SXHASH has a mode of its own in `hash` (`HASH_SXHASH`,
  builtin.c). A hash table keeps two symbols of one name, and the two zeros, apart.

## Method combinations (Julio's issue #68)

- **Where a combination is kept.** A generic function keeps the name of its combination and what DEFGENERIC
  wrote after it (`combination`, `options`). The combination itself is on the name's property list
  (`find-combination`). The next call finds a combination that is defined again, because `install-combination`
  moves `*epoch*`.
- **STANDARD uses closures, and each other combination makes a form.** STANDARD is put together of closures
  (`standard-effective`). The short form's form comes from `short-form`. The long form's comes from the
  function that DEFINE-METHOD-COMBINATION made of its body (`long-combination`). `form-function` evaluates it.
  CALL-METHOD is a local macro there, over `call-chain`, which a method that calls on uses under STANDARD too.
  The arguments are in one variable, `*given*`, which a MAKE-METHOD binds again.
- **A combination's form is compiled at the first call for its methods.** EVAL compiles it then, and
  `combined` keeps it under the list of those methods. A call of a generic function with STANDARD evaluates
  nothing, as before.
- **The system compares qualifiers with the combination at two places, not at DEFMETHOD.** DEFMETHOD accepts
  all qualifiers from 0.0.235 (issue #601), as the standard and SBCL do. An evaluated DEFGENERIC removes the
  methods that do not agree with its combination (`place-p`, from `define-generic`). The system also examines
  the methods of a call when it puts them together (`misplaced`, from `short-form`, `sorted-into` and
  `standard-effective`). A call that such a method applies to is the error that names the method, and other
  calls are correct. A change to the qualifiers that a combination accepts changes both places.
- **`standard`, `call-method` and `make-method` are names that the file exports.** Under SBCL each is a symbol
  of CLARA.CLOS, and what the tests type for lisp/clos.lisp reads them so. The nine operators are Common
  Lisp's own symbols there too. So `define-combination` refuses a name of the system's by its package, and
  `install-combination` puts in the ten.
- **Where combination tests go.** tools/objects.txt asks both systems for everything that they answer alike,
  the errors of both among it. What they answer differently is asked of lisp/clos.lisp alone in the host
  tests, with SBCL's side beside it where a comment says what SBCL does. It is also asked of a kernel in
  tools/resumed.txt and the manual.
- **The combination answers that differ from SBCL.** The error text for a method that does not agree with the
  combination differs in each system. A DEFGENERIC without the option gives STANDARD here and what it was in
  SBCL. Here it lets go of the methods without a place, and SBCL keeps them. SBCL takes an option of
  DEFGENERIC two times, and a short form option that does not exist. A variable of `(:arguments ...)` that can
  be left out, for an argument with no parameter, is what it says itself here and in the standard. SBCL gives
  NIL when the generic function takes more arguments after it.
- **Look for the name of a transcript's generic function in the whole transcript before you use it.** A name that is
  there already has methods, and the form answers something else in both systems alike.

## CHANGE-CLASS and redefined classes (Julio's issue #69)

- **`change` and `bring-up`.** `change` (lisp/clos.lisp) is CHANGE-CLASS for an instance and a class of
  DEFCLASS's. For a class, `change` delegates to `change-metaclass`, which gives a class of a program's
  another metaclass and keeps the class the object that it is (issue #567). `defclass`/`ensure-class` with
  another `:metaclass` goes the same way, through `refuse-other-class`. `change-metaclass` calls no
  UPDATE-INSTANCE-FOR-DIFFERENT-CLASS method: the class's own instance beside it is a class of a metaclass,
  and the default method would call SHARED-INITIALIZE on it and fail. `bring-up` is what a look at an
  instance does after its class was defined again, or made obsolete. For an instance, `change` and
  `bring-up` each end in a generic function call for a program's methods: UPDATE-INSTANCE-FOR-DIFFERENT-CLASS
  and UPDATE-INSTANCE-FOR-REDEFINED-CLASS.
- **An UNWIND-PROTECT restores the instance when that call does not return.** An instance has its new class or
  its new slots only after those methods completed. Until then the changed copy keeps the old class, the old
  names and the old vector.
- **When a class takes a new vector of names (`lay-out`).** It takes one when the names are different. It also
  takes one when a class of its precedence list was made obsolete since it last worked out what it keeps. That
  is `obsolete`, a number of `*epoch*`, which MAKE-INSTANCES-OBSOLETE moves. An instance is compared with that
  vector by EQ, and nothing else says that it waits.
- **`check-initargs` gets the calls and the operation for its two errors (`done-with-keywords`).** It gets the
  calls whose methods can take a keyword, and what is being done with the instance.
- **What the host tests ask lisp/clos.lisp alone about class changes.** tools/objects.txt asks both systems
  for everything that they answer alike. The host tests ask lisp/clos.lisp alone, with SBCL's side beside it,
  about what SBCL answers differently. That is the order of the names given to the two generic functions, and
  a removed slot that had no value. It is also a slot that stays without one, which SBCL fills. It is also an
  instance made after its class was made obsolete, which SBCL brings up. It is also a class that gets another
  class, and the old instance. The old instance stays an
  instance here, and is gone in SBCL when CHANGE-CLASS returns.
- **No form for SBCL holds the old instance after CHANGE-CLASS.** No form for SBCL ends in an error that names
  it either: SBCL stops with a memory fault when it writes such an error.
- **Limits on class change forms in tools/objects.txt.** A form shows one new slot and one removed slot at a
  time, each with a value. No slot stays without a value across a new definition. No form gives an instance a
  class of its own family right after MAKE-INSTANCES-OBSOLETE, where SBCL calls the method a second time.
  After a new definition a form looks at a slot before it asks what a method got. The reason: TYPEP brings an
  instance up in SBCL and not here.
- **An `&key` method that runs before the keyword check fails on a keyword with no value.** A `:before` method
  is an example. It fails in the substrate's words, or in SBCL's. So type such a form for two classes that
  have no such method. The instances that the random tests give another class (`held`) are those of the
  classes that are defined again, after those.

## Ordinary functions and FMAKUNBOUND (Julio's issue #75)

- **A name with an ordinary function or a macro cannot become a generic function.** `ensure-generic` asks
  `refuse-function` (lisp/clos.lisp) before it makes one. `ensure-class` asks it for the names of a class's
  readers and writers before it changes anything of the class.
- **FMAKUNBOUND is the way on.** FMAKUNBOUND (lisp/boot.lisp) works for a symbol and for `(setf symbol)`. It
  is over `%FMAKUNBOUND` in builtin.c, which goes through `lisp_set_function`, like all code that writes a
  symbol's function. It refuses a name of the system's by its package: COMMON-LISP, KEYWORD, or one that
  begins with CLARA. `system-name-p` in lisp/clos.lisp does the same. The test is in two files because
  lisp/clos.lisp names nothing of lisp/boot.lisp that begins with a %.
- **A self-test text that removes a function makes its names with MAKE-SYMBOL.** A name read in
  CLARA.SELF-TEST is a name of the system's.
- **`(fmakunbound 'name)` at a prompt is a form that takes something back (`taken-back`, lisp/system.lisp).**
  A key that is a list there stands for each key that begins with its text: the methods of one name.
- **Tests of the refusal.** tools/objects.txt asks both systems for the refusal and the way on. The host tests
  ask lisp/clos.lisp alone what SBCL answers differently. That is a macro, which SBCL has lost after it
  refused the method, and a class that is refused whole.

## The keywords of a generic function call (Julio's issue #71)

- **`effective` checks the keywords of a call.** It puts a function around the result of the methods when
  `accepted-keys` gives a list. The list has the keywords of the generic function's own lambda list and of the
  methods that fit. T stands for any keyword. `accepted-keys` also gives T when none of them says &KEY.
- **`parameter-keys` says `:none` of a lambda list without &KEY.** `:none` is not NIL, which is &KEY with no
  names. `standard-method-keys` is one of the three. Code that reads it looks before it takes it for a list
  (`method-keys`).
- **`check-keys` is the only keyword check.** The function of a method still takes any keyword (`open-keys`).
  So `check-keys` looks one time, before any method runs. A CALL-NEXT-METHOD with other arguments is not
  looked at again, as in SBCL.
- **A generic function of the language that takes keywords for an instance says `&key &allow-other-keys`.** It
  says so in its DEFGENERIC. Otherwise a program's method with `&key` would have each keyword that fills a
  slot refused.
- **A generic function that a method makes gets `implied-parameters`.** Those are the method's parameters
  without its keywords.
- **Tests of keywords.** tools/objects.txt asks both systems. The host tests ask lisp/clos.lisp alone, with
  SBCL's side beside it, about the one difference. That is a DEFGENERIC with `&rest` and no `&key`, where SBCL
  looks at no keyword, whatever the methods say.

## The readers of CLARA.MOP (Julio's issue #72, its first half)

- **The 22 functions of CLARA.MOP.** They are in lisp/clos.lisp before the printing. Each is over a reader of
  one of the file's structures, through `a-class`, which asks `fresh`, `kept-by`, `a-method` or `a-slot`. Each
  gives a list of its own (COPY-LIST, or REVERSE for the methods): the host tests write into each one.
- **A second DEFPACKAGE makes CLARA.MOP.** It comes after the four forms by which the tests take the file. The
  functions are defined by their full names, `(defun clara.mop:class-slots ...)`. site/build.py reads a
  DEFPACKAGE up to the next line at the margin for it.
- **A new reader goes into the `:export`.** It also goes into the manual's list and its table (`#asking`),
  and gets a form in tools/objects.txt.
- **A form of tools/objects.txt asks nothing that the two systems answer differently.** SBCL's own system gets
  `sb-mop:` in the place of `clara.mop:` (`for-theirs`, lisp/host/tests.lisp). The differences are the order
  of the slots, of the methods and of a slot's keywords. Also a method for one object, which is for the list
  `(eql object)` here and for an SBCL object in SBCL. Also SBCL's own class SLOT-OBJECT in each precedence
  list (a form takes the first three), and the slots of a structure's type. The host tests ask lisp/clos.lisp
  alone about those, with SBCL's side beside them.
- **SBCL answers for a class only after an instance of it was made.** It answers for the class above it only
  after that class had an instance of its own.
- **No form writes into a list that SBCL gave.** It is the list that SBCL's class keeps.
- **A kernel has no STRING<.** A form that would sort names counts them.
- **A slot of a class's own definition has the names of its readers and writers.** LAY-OUT takes them off the
  copy from which an instance's slots are made.

## What the printer asks about (Julio's issue #73)

- **Where the mark `cl::%printed` can be.** It is on the name of a structure's type, as before. It can also be
  on the name of a condition type, and then covers the types below it too. `condition_written_by_lisp` in
  print.c goes up the parents that DEFINE-CONDITION leaves under `%CONDITION`. It can also be on
  STRUCTURE-OBJECT, FUNCTION and T. These cover each structure, each function, and those and each condition
  (`all_written_by_lisp`, only where somebody can be asked).
- **`define-method` sets the mark for a method of PRINT-OBJECT on one of those classes (`asked-for-p`,
  lisp/clos.lisp).** The three names count once the file is loaded (`*loaded*`). The file's own method for
  everything is no reason to ask.
- **That method asks a condition for its report, not only the printer for a structure's text.** `plain-text`
  makes a structure's text in Lisp. For a function it uses `cl::%plain` (builtin.c), the printer with nobody
  to ask. For a condition written for a person (`*print-escape*` NIL), it runs the condition's report itself
  (`cl::%condition-text`), so a direct `print-object` call and a program's method that hands on with
  `call-next-method` reach the report too. Escaped, or with no report, a condition uses `cl::%plain` as well
  (issue #302).
- **Under SBCL the bridge covers structure types and condition types only.** lisp/host/objects.lisp bridges
  SBCL's own PRINT-OBJECT to the file's for those. It leaves the three names alone, because a method of SBCL's
  for T would be asked for everything that SBCL itself writes.
- **Only a kernel tests a method for STRUCTURE-OBJECT, FUNCTION or T.** The test is in tools/resumed.txt, in
  one PROGN that defines the three and looks. It then puts back the file's own words and takes the marks off
  again. The reason: nothing removes a method (#263), and the world of that session goes on into other boots.
  The substrate's part is in the self-test, with a `%object-text` of the text's own.
- **`:report` is lisp/boot.lisp's.** tools/objects.txt asks both systems for a method for a condition type and
  for `:report`. The report is `%report` on the name, made into the condition's text by MAKE-CONDITION
  (`%said`). SBCL never loads lisp/boot.lisp, so under SBCL the transcript's `:report` is SBCL's own. The boot
  that types the transcript, and the self-test texts, hold the kernel's report to it.
- **A report is run by the asking printer, not by the substrate.** `lisp_print`/`lisp_princ` in C do not ask
  Lisp, so a deferred report shows `#<TYPE :slots>` there: the self-test harness, an uncaught error in the
  ansi host, a panic. The REPL and the debugger write with the Lisp printer (`format ~A`), which asks, so a
  person sees the report. A self-test that pins a report's words must catch the condition and read them
  through `princ-to-string`, not leave the error for the harness to print (issue #302).

## Types (Julio's issue #74)

- **TYPEP, SUBTYPEP, CHECK-TYPE, COERCE and DEFTYPE go by one form of a type.** They are in lisp/clos.lisp and
  use `canonical`, with the list of forms in the comment above it. A new type is a clause of `canonical-list`,
  one of `holds-p` when it has a form of its own, and one of `form-set`.
- **Keep as written what a form cannot say in full.** SUBTYPEP takes two forms that are EQUAL for one type. So
  such a part stays as written: `(:huge bits)`, `(:many shape)`, the range of a `vague`. Two types that were
  written differently came to one form and were one type by mistake, and no random test found it.
- **Export a type name that is no class and no function of the language.** BIT, UNSIGNED-BYTE and
  SIMPLE-VECTOR go into the file's `export`. Otherwise a program's `'(unsigned-byte 8)` is another symbol than
  the file's. Under SBCL the tests hide it behind a symbol of CLARA.CLOS like the others.
- **A set has twelve parts (since 0.0.257, issue #304).** The set functions are `nothing`, `set-not`,
  `set-or`, `set-and` and `set-empty`. The comment above `fc-not` lists the parts, and `put` writes one. SETF
  knows no place deeper than CADDR. A kernel has no STRING<, no MAP and no SOME over two lists. SBCL has them,
  so the host tests do not miss them: type the new forms at a kernel.
- **A set that is too large or too small stands for a type without one (`over`).** Under a NOT it is the other
  way round.
- **The integers of a set are ranges.** They are `(low . high)` in order and apart, where NIL is an end that a
  range does not have. `((NIL))` is every integer. FIXNUM is one range, and BIGNUM is the two on either side
  of it.
- **The ratios and the floats of a set are spans.** A span is `(low . high)` with ends `(rational . side)`. A
  span of floats is cut to the floats of its kind (`tidy`, `written-span`, `floats-in`). The model is dense,
  as SBCL's is: no span of ratios or floats is empty between two different ends.
- **Prune the classes of a set after each operation (`classes-tidy`).** Otherwise a NOT of an AND of classes
  fills the heap (issue #490).
- **A MEMBER or an EQL of other objects goes into the last part of a set.** That is an object that is no
  number, character or symbol (`named-objects`, `*named*`).
- **An array that is no vector is a set of boxes (since 0.0.278, issue #636).** For each dimension, a box has
  the lengths that are in and the lengths that are out (`boxes-and`, `boxes-not`, `shapes`).
- **Two FUNCTION types compare by the rule of SBCL 2.6.10 (`functions-inside`).** They do not compare by the
  rule of type theory. The host tests hold each pair against SBCL.
- **A FUNCTION type with arguments is the form `function-of`.** TYPEP refuses it, and SUBTYPEP takes it as
  some of the functions.
- **A range of SINGLE-FLOAT or DOUBLE-FLOAT takes an end of its own kind only, as in SBCL (issue #524).**
- **Keep a float range that ends at a ratio out of the shared tests.** SBCL 2.6.0, in CI's container, and SBCL
  2.6.10 answer differently for a float range that ends at a ratio that no float is. `(subtypep '(float 1/3
  1/3) nil)` is NIL and T in 2.6.0, and T and T in 2.6.10 and here. Keep such a type out of tools/objects.txt
  and out of `any-type`. The host tests ask lisp/clos.lisp alone about it.
- **Random tests of types (`any-type`).** tools/objects.txt asks both systems. The host tests give both
  SUBTYPEPs 2000 pairs of random types, and both TYPEPs 300 types with objects of each kind. Where both are
  certain they agree, and lisp/clos.lisp is never the one that does not know.
- **STRING, SEQUENCE and GENERIC-FUNCTION are not among the random types.** SBCL has more kinds of string,
  program classes below SEQUENCE, and generic functions below STANDARD-OBJECT. Those types, and what is not
  known here, are asked alone, with SBCL's side beside them.
- **CHECK-TYPE's error is a SIMPLE-TYPE-ERROR of lisp/boot.lisp.** SBCL has its own, so the words are the same
  under both.
- **A thread, a lock and an event are built-in classes, not T (issue #489).** `TYPE-OF` and `CLASS-OF` give
  `CLARA:THREAD`, `CLARA:LOCK` or `CLARA:EVENT`, and a method can specialize on any of the three. The
  refusals in `kernel/lisp/thread.c` name the class too, in place of `(SATISFIES CLARA:THREADP)` or `NIL`. A
  method has no name of its own, so it writes with its identity instead (issue #260).

## Conditions

- **MAKE-CONDITION takes an OR and an AND of condition types (issue #650, 0.0.311).** For an AND with no type
  below the others, it makes a type below each, one time (`%joined-condition`, lisp/boot.lisp). The name of
  that type is in no package.
- **A condition type that is defined again (issue #639, 0.0.334).** SBCL refuses to make a condition of a type
  below it: "obsolete structure". An entry about the types below goes into tools/session.txt.
  tools/language.txt asks only about the type itself.
- **ECASE, CCASE, ETYPECASE and CTYPECASE make their error with `%no-clause` (since 0.0.218, issue #435).**
  `%no-clause` is in lisp/boot.lisp: a TYPE-ERROR whose expected type is `(member key...)` or `(or type...)`.
  CCASE and CTYPECASE take their place apart with `%place`, one time.
- **ETYPECASE and CTYPECASE call `no-clause`, `no-clause-for` and `place-parts`.** They are in lisp/clos.lisp,
  which names nothing of lisp/boot.lisp outside its `#+clara` block. The three are those of lisp/boot.lisp on
  the machine, and SBCL's own under the host tests (lisp/host/objects.lisp).
- **A new way to signal from C goes through `lisp_signal` or `lisp_error`.** While `*BREAK-ON-SIGNALS*` is not
  NIL, those two (kernel/lisp/eval.c) give each condition to `%break-on-signal` before any handler.
- **`:default-initargs` of DEFINE-CONDITION (issues #303 and #307).** DEFINE-CONDITION keeps it on the type's
  name as `%default-initargs`: a list of (key function). MAKE-CONDITION reads `%default-initargs` of the type
  and of the types above it, the nearest first. It adds each key that it did not get before it looks at the
  slots. A change to how a condition is made goes through MAKE-CONDITION: ERROR, SIGNAL, WARN and CERROR call
  it. `DESIGN.md`, "Default initargs of a condition", has the decisions.
- **After lisp/clos.lisp loads, DEFINE-CONDITION makes accessor methods (issue #628, 0.0.266).** It makes a
  method for each `:reader`, `:writer` and `:accessor` of a slot. The macro asks `%condition-accessors`
  (lisp/clos.lisp, under `#+clara`) for two forms. The first refuses a name that has an ordinary function,
  before the macro changes a property (`refuse-accessors`). The second makes the methods with the functions of
  DEFCLASS (`define-condition-accessors`, `accessor-forms`, `define-accessors`). A second definition of a type
  removes the methods of the first.
- **Before lisp/clos.lisp loads, a reader is an ordinary function and `:writer` is an error.** The conditions
  of lisp/boot.lisp, lisp/compiler.lisp, lisp/native.lisp and lisp/clos.lisp are from that time.
  TYPE-ERROR-DATUM stays an ordinary function.
- **Condition accessor entries are in tools/language.txt.** SBCL answers that file too. SBCL defines the first
  reader of a definition that it then refuses. So the entry for a refusal that changes nothing is in
  tools/session.txt. The host tests ask `define-condition-accessors` and `refuse-accessors` alone.
- **The class of a name is the property `clara.clos::%class` of the symbol (lisp/clos.lisp, 0.0.189).** No
  property of a symbol of COMMON-LISP has an indicator that is external in COMMON-LISP or KEYWORD, or that
  COMMON-LISP-USER can reach. The ANSI suite reads the property list of each such symbol (its tests
  SYMBOL-<name>). A new property there gets an indicator that begins with % in COMMON-LISP, or a symbol of the
  file's own package.

## DEFTYPE

- **DEFTYPE keeps a function of `&rest` that binds the parameters with DESTRUCTURING-BIND.**
  `starred-parameters` in lisp/clos.lisp writes `'*` after a parameter that can be left out, also in a list
  inside the parameters. DEFTYPE takes out `&whole` and `&environment` first and binds them itself.
- **A row for DEFTYPE goes into tools/language.txt and lisp/host/tests.lisp.** The evaluator's rows in lisp.c
  run before lisp/clos.lisp loads.
- **A DESTRUCTURING-BIND error has SBCL's words in the host tests.** There lisp/clos.lisp runs inside SBCL. An
  error entry of tools/language.txt must be an error in SBCL, in any words. A kernel is held to this system's
  words.
- **Search each tools/*.txt for a new name first.** A name in a new entry of tools/language.txt must not be
  one that tools/session.txt defines. `make test` types the transcripts at a kernel that starts from the world
  saved after that session. There `*tally*` is a hash table: `(defvar *tally* 0)` changed nothing, and `make
  test` failed. Keep the names of a row in lisp.c apart from the sessions' too: tools/stress.txt defines
  `*made*` with DEFVAR.

## TRACE (lisp/boot.lisp, issue #555, 0.0.197)

- **TRACE gives a name a function that watches the old one.** UNTRACE gives the old one back. The watcher of a
  function that carries a structure carries the same one. That is how a traced generic function stays one for
  lisp/clos.lisp. `%traced` is the list of what is traced.
- **A TRACE entry of tools/language.txt stands by itself.** It begins and ends with `(untrace)`. It shows how
  many lines a call wrote and what a line of values says, not the line of the call. The host tests give each
  entry to SBCL in two packages of one world. A trace that an entry leaves is there for the next, and
  `(trace)` lists the names of both packages. SBCL writes a call with the package of its name.
- **The manual's session and the self-test show the trace lines as they are.** A kernel types those, and SBCL
  does not.
