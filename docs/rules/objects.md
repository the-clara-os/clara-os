# Rules: Objects, types and conditions

This file has the rules for work on this part of ClaraOS: CLOS (classes, generic functions, methods, method combinations, metaclasses), structures, types and SUBTYPEP, conditions, handlers, restarts, the debugger, TRACE.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Objects, types and conditions" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- Handlers that are called, restarts, and what follows a `#` (issues
  #397 and #398; DESIGN.md has what was decided). What holds for whoever
  changes one:
  - An error that C signals may have a function to call, one that
    HANDLER-BIND bound, or INVOKE-DEBUGGER, and C cannot call it where
    it stands. `lisp_fail` and its relations then leave with the exit
    SIGNALLING, and the first that would undo something calls
    `lisp_handle()` before it does (`lisp_error` in kernel/lisp/eval.c
    has the whole account). The machine does that for compiled code, at
    `unwind:` in vm.c, and the evaluator for a form, on its way out of
    `eval_car`. Code for the processor does it sooner, since 0.0.121:
    right behind the function in C that it called
    (`lisp_native_slow_call`) and where arguments are refused
    (`lisp_native_arguments`), so that the call in which the condition
    came up is still there when a handler, or the debugger, asks what
    led to it ("The calls", below). A function in C that only returns
    when an exit is under
    way needs nothing. One that binds a variable, or puts something
    back, around a call that can fail does it for itself, after the
    call and before the undoing, with what it holds on the value stack
    as at a safe point: `if (g_unwind.to == SIGNALLING) lisp_handle();`,
    as `lisp_load_text` has it. What comes of that is an exit like any
    other. A condition that says that something is full never takes
    this way: there is nothing to call a function with.
  - `eval_car` has a frame for every form inside a form. What it does
    after something went wrong is a tail call of a function that is
    marked `COLD` (`left`, `no_value`, `no_function`, `no_form`,
    `wrong_parts`), and never code of its own: with the test for
    SIGNALLING written into it, its frame was 0x70 bytes for 0x60 on
    AArch64, and a function called itself 3108 deep where it had 3455.
    The boot report's line says so, and `objdump -d` of eval.o shows
    the frame.
  - A clause of HANDLER-CASE is for a type that C decides alone
    (`condition_type` and `covers`, eval.c): the name of a type of
    condition, T, NIL, and an OR, an AND or a NOT of those, 16 deep. The
    evaluator and the machine ask `clause_type` where the form begins,
    and lisp/host/vm.lisp has the same question (`condition-type-p`).
    No Lisp is called to find a clause, so a stack or a heap that is
    full is taken by one, which is what a listener's own clause for
    SERIOUS-CONDITION lives on. A type that only TYPEP knows stays
    refused there (#464): HANDLER-BIND takes it, by way of
    `%handler` in lisp/boot.lisp.
  - `%*HANDLERS*`, `%*RESTARTS*` and the structure RESTART are Lisp's
    (lisp/boot.lisp), and C reads them: `offer` in eval.c goes through
    the clusters of the first, `debugger_wanted` asks whether the second
    is empty, and the printer knows the first two slots of a restart by
    their places (print.c). Whoever changes the shape of one changes
    both sides. `offer` looks at the list before it follows it, like a
    form, since anybody can bind the variable.
  - INVOKE-DEBUGGER ends in the debugger (below) where that stops, and
    otherwise in the restart ABORT that a listener offers around every
    form (lisp/listener.lisp, `answer`). Whatever else comes to evaluate
    what a person gave it offers the same, or a BREAK there goes to the
    top level of its thread.
  - No form of tools/language.txt or tools/objects.txt may come to
    INVOKE-DEBUGGER under SBCL: a BREAK, an ABORT with no restart of the
    form's own around it, an ASSERT with places that is continued, which
    asks on the terminal. The host tests give SBCL those forms as a
    script, and SBCL ends there. Such a form goes into
    tools/session.txt, which only a kernel answers, or into the
    evaluator's texts, which have `asking` for what is asked on the
    terminal.
  - Which file gets a new entry. An entry that SBCL answers with the
    same text goes into tools/language.txt. An entry about the object
    system goes into tools/objects.txt, where lisp/clos.lisp under
    SBCL answers also. An instance is a structure of SBCL there, thus
    EQUALP of two instances is true in that world, and such an entry
    goes into tools/language.txt. An entry that only a kernel answers
    goes into tools/session.txt. Ask SBCL about each entry before it
    goes into a file, and take the answer of a kernel from a boot.
  - The evaluator's texts run before lisp/clos.lisp is loaded: TYPEP
    and COERCE are not there. The program that answers the ANSI suite
    (build/ansi/clara) runs the reader's texts and not the
    evaluator's. Boot a kernel after a change to the evaluator's
    texts.
  - The self-test asks for a collection after compiled code made two
    times the heap in use (`stops_to_collect`, kernel/lisp/lisp.c,
    issue #651). A count that is written in a test is at its limit one
    day: 20,000 lists passed by 39 KB in 0.0.267, and 100 more lines
    in lisp/boot.lisp stopped each boot.
  - A text that the self-test evaluates outside its own package is
    read in COMMON-LISP-USER, and a name that it invents stays there
    in each world (`stops_to_collect`: I, N and GROW, which were there
    before). The first texts of #651 left LISTS, FREE, DEEP and SIZE.
    To see the names, list the symbols of COMMON-LISP-USER in a new
    world of main and of the branch.
  - Lisp runs for the reader, for a form after `#.` and for the
    constructor of a `#S` (kernel/lisp/read.c). Before it does, the
    text of the form has to be all there (`whole`), and what the reader
    has in hand goes on the value stack (`hold`: its lists, its labels,
    and the package that the text is read in while a feature is read in
    KEYWORD); what comes back goes through `made`. A new place where
    the reader calls Lisp does all three, and two things more. It asks
    first whether the read before this one has the answer (`again`),
    and leaves its own for the next (`keep`): a reader that came with a
    cons (`r->given`, CLARA:READ-TYPED) is back with a text that stopped
    short, and nothing runs twice for it. So does `read_conditional`
    for what became of a `#+` or a `#-`, since a form that ran since
    may have changed `*FEATURES*`. And in a reader that has Lisp run
    for nothing (`r->dry`: the one of `whole`, and CLARA:READ-AS-WRITTEN)
    the place gives the form as it is written and counts it
    (`r->passed`), which is how `read_conditional` knows that it can no
    longer say what a feature comes to. The value stack is not there
    yet when the reader's self-test runs, and a `lisp_push` there is a
    fault: a text of `forms` or `refused` evaluates nothing. A text
    with a form to evaluate goes into `evaluations`, in a string for
    READ-FROM-STRING: a `#S` that is written into the text of a row is
    read before the row's DEFSTRUCT is evaluated, and a label holds for
    the whole row.
  - What the reader leaves out, the form behind a `#+` that does not
    hold, and what it passes over, every form of a reader that
    READ-FROM-STRING made while `*READ-SUPPRESS*` was true
    (`r->passing`, set after `lisp_reader_init`), go one way
    (`r->suppress`): nothing is made of a token, nothing runs for a
    `#.` or a `#S`, what follows a `#` is held to nothing that only
    an object which is kept has to keep to, and a comma needs no
    backquote around it. A new refusal in read.c
    asks `r->suppress` first. A new place that calls Lisp asks
    `r->passing` as well: the feature of a `#+` at the top of a form
    that is passed over is read for what it says (`read_conditional`
    takes the suppression off for it), and nothing is to run there
    either. The prompt, LOAD and CLARA:READ-AS-WRITTEN make readers
    that do not ask the variable, so a `*READ-SUPPRESS*` that somebody
    left true costs them no form (issue #452; DESIGN.md has why).
  - `collector_selftest` says that a second lot of objects fits where
    the first was, which holds only when no two objects of the first
    lot are freed as one block. The reader's self-test leaves free
    blocks behind, and two objects of that lot can come to lie side by
    side inside one, so the test fills those blocks first, with a list
    that it holds. When
    it says that the heap grew by a few words after a change to the
    reader's texts, look at the free lists before the collector.
- The debugger (Julio's issue #354; DESIGN.md has what was decided). It
  is `debugger` in lisp/listener.lisp, which INVOKE-DEBUGGER and BREAK
  call through `CLARA:PROVIDE-DEBUGGER` (lisp/boot.lisp, `%give-up`),
  and it stops only inside a form of a listener's whose
  `clara.listener:*debugger*` is true: a REPL window's, or the console's
  after a `setq`. What holds for whoever changes it:
  - No line that it writes begins with two spaces. A session of the test
    run and a transcript of the manual take such a line for one that is
    typed (tools/boottest.sh, site/build.py), so what SBCL's debugger
    indents by two is indented by one here: what the condition says, the
    restarts, the names that a beginning could mean, the lines of HELP.
    A new line of its own keeps to that, and a host test holds the lines
    of HELP to it.
  - The console's is off, and stays off: every session and every
    transcript shows an error as "error: " and goes on. A session that
    turns it on turns it off again, and ends at the listener's prompt:
    at the end of input the debugger gives up the form and the listener
    finds the end next, so a session that ran off its end in the
    debugger shows an END-OF-FILE that nobody typed.
  - A line that is typed at its prompt is `^A text` in a session, before
    the kernel's line `0] text`, and `0] <kbd class="answer">text</kbd>`
    in the manual, as an answer to a question is. The second line of a
    form that is typed there begins with two spaces in both, like any
    other.
  - Its lines are a listener's lines (`*begun*` is bound around each),
    so a REPL window keeps them in its history: the lists of
    `(clara.terminal:history)` in tools/session.txt and
    tools/resumed.txt, and the count in tools/upgrade.txt, have the
    lines that the session typed at the debugger in the window.
  - Its words are in `*commands*`, and `*help*` says each of them, which
    a host test holds it to. A new word may begin like the name of a
    restart: a beginning that both could mean is then ambiguous, and the
    manual says which beginnings are enough (`c` for CONTINUE, `abort`).
  - Under SBCL, lisp/host/clara.lisp puts `to-debugger` into
    `sb-ext:*invoke-debugger-hook*`, which does what INVOKE-DEBUGGER
    does here: the function in `*DEBUGGER-HOOK*`, then the debugger,
    then SBCL's own, which ends a script. SBCL calls that function with
    the variable bound to NIL, so it binds the variable to itself again
    for as long as the debugger runs. SBCL has restarts of its own in
    force around a file that it loads, and they would stand in the
    debugger's list: the tests bind `sb-kernel::*restart-clusters*` to
    NIL around what they type (`debugged`). The rule above about
    tools/language.txt and tools/objects.txt holds as it did, since the
    console's debugger is off there.
  - The calls (0.0.121). Behind the variables of every compiled call
    lies one word of the value stack: where the variables lie of the
    call that it came from, or 0 (kernel/lisp/eval.h has the picture),
    and `g_call` is the innermost call of the thread that runs, kept
    with the thread's stacks (`lisp_evaluator_out`, eval.c). Three
    places make the variables of a call and write that word: `machine`
    where it begins a call, `lisp_native_arguments` (both vm.c), and
    the code that `lower` writes where a function begins
    (lisp/native.lisp), whose check of the stack counts the word. A
    fourth place does the same. A change to the words of a call is a
    new FORMAT in image.c, since a saved world holds the code that it
    made for the processor, which lays a call out.
  - `g_call` is right whenever C runs, and code for the processor does
    not store it: it has the place of its variables in a register. So
    every function in C that such code calls, and that can come to call
    Lisp, takes that place and sets `g_call` first: `native`,
    `lisp_native_safe_point`, `lisp_native_arguments` and
    `lisp_native_slow_call` in vm.c, the last through `lisp_native_call`
    in both entry.S files. A new way from that code into C does the
    same, or a backtrace from there begins at a call that is over. The
    machine sets it where a call begins and puts it back at both of its
    returns, and `top_level` panics when a call is left in it.
  - Two texts of the evaluator's hold all that at every boot,
    CALLS_SHOWN and CALLS_NAMED in lisp.c: what the parameters of each
    kind show,
    and which call is the innermost when a function in C fails, when
    arguments are refused, and in a thread of its own. The evaluator
    leaves no calls, so their answers there are lists of NIL, and what
    compiled code answers is in `compiled[]`. Either of the two calls of
    `lisp_handle` taken out of vm.c is a panic of that boot: try it
    after a change to how code for the processor leaves a call.
  - `lisp_p_backtrace` (vm.c) follows the chain with pointers into the
    stack in variables of C while it makes its lists. That holds for as
    long as making an object never collects, which is so: a collection
    runs at a safe point. It panics on a call that says it came from a
    call that is not under it.
  - Under SBCL the calls are made up: `clara:backtrace` there gives
    `clara::*calls*` (lisp/host/clara.lisp), which is NIL unless a test
    binds it, so the debugger's other tests show no line for a call.
    The tests put the debugger's own way in at the front of the list,
    as a kernel has it (`led-there`), and `calls` in lisp/listener.lisp
    leaves it out: a function more between INVOKE-DEBUGGER and the
    debugger, or between a listener's handler and INVOKE-DEBUGGER, is
    looked at there.
  - The line under the restarts is one row more in a REPL window: the
    rows that tools/session.txt reads after `(car 7)` count it. That
    session goes to the outermost call at the console, `7] ` and
    `(CLARA.LISTENER:RUN NIL)`, and the manual lists all of them: a
    function more between a listener and the form that it evaluates
    changes those lines in both.
  - A function's code is one push longer where it begins: the host
    test that holds FIB's code to a size has the figures
    (lisp/host/tests.lisp).
- The object system (lisp/clos.lisp; DESIGN.md has what was decided) is
  the second file that SBCL cannot load as it stands: it gives Common
  Lisp's own names their meaning, DEFCLASS and the rest. Its first four
  forms are what the host tests take it by: `(in-package "COMMON-LISP")`,
  the `(export '(...))` of those names, the DEFPACKAGE of CLARA.CLOS and
  the IN-PACKAGE. Under SBCL the tests read it a form at a time into
  CLARA.CLOS with every exported name hidden behind a symbol of that
  package (`load-objects`, lisp/host/tests.lisp). So a name goes into
  that list only when the language did not have it before: one that it
  had, and that the file calls, would be a symbol there that nothing
  defines, and the tests say so. The list is also what site/build.py
  reads for the manual's lists of names. Everything else in the file is
  the subset, as in any file of the world, and its own names are internal
  to CLARA.CLOS. What it asks of the kernel is seventeen functions at its
  top, under `#+clara`, the only place where it names a symbol of
  lisp/boot.lisp's or the substrate's (`cl::%type-of`,
  `cl::%function-structure`, `cl::%set-function-structure`,
  `cl::%structure`, `cl::%condition`, `cl::%setf-name`, `cl::%printed`,
  `cl::%address`, `cl::%plain`, for a structure that is made empty
  and filled, `cl::%make-structure`, `cl::%structure-ref` and
  `cl::%structure-set`, for ETYPECASE and CTYPECASE, since 0.0.218,
  `cl::%no-clause`, `cl::%no-clause-for` and `cl::%place`, and for the
  PROGRAM-ERROR of an incorrect definition, from 0.0.233,
  `cl::%make-condition`); under SBCL
  lisp/host/objects.lisp defines the seventeen, from what SBCL knows. A
  `cl::%` name anywhere else in the file stops SBCL's reader, which may
  not intern a symbol in COMMON-LISP, and only `make host-test` says so:
  no boot reads the file under SBCL. Run `make host-test` after every
  change to lisp/clos.lisp, and after a change to a function of
  lisp/boot.lisp that lisp/host/tests.lisp reads with `read-from-boot`
  (PARSE-INTEGER and `%part-end` are two): a helper that such a function
  calls has to be read there too, or made there.
- An incorrect DEFCLASS, DEFGENERIC or DEFMETHOD form is a
  PROGRAM-ERROR, through `wrong-program` (issue #599). Examples are a
  slot or an option two times, an option that does not exist, and a
  keyword that no method accepts. An error with its cause in the world
  stays a plain ERROR: a class that is not there, a class sequence that
  is not possible. A new error of the first type calls `wrong-program`,
  and gets an entry in tools/objects.txt with its text.
- You can define a class before its superclass (issue #600). Until the
  superclass is there, a stand-in has its position in the direct
  superclasses. The stand-in comes from `class-above`, and is a class of
  the type CLARA.MOP:FORWARD-REFERENCED-CLASS that FIND-CLASS does not
  find. The class waits: `finalize` calls `missing-above` first. That
  function replaces each stand-in with its class when the class is
  there. It does the checks of DEFCLASS for the subclass
  (`check-above`), and names a class that is not there. Thus a function
  that calculates a class (`fresh`, `a-class`) rejects a class that
  waits. The readers of the data of a definition use `any-class`, which
  does not reject it. A class with `:metaclass` cannot wait (issue
  #621).
- SBCL's own object system is the second opinion on that file, the piece
  of its tests that nobody here wrote. tools/objects.txt is a transcript
  that is answered three times: by lisp/clos.lisp under SBCL, to the
  letter, an address apart (below); by SBCL's own, which has to fail
  where the answer is an error and to go well where the answer shows a
  `#<`, and to give the same text otherwise; and by a kernel,
  x86_64-objects of `make test`. That boot starts from the world that
  the first x86_64 session saved, since 0.0.72, and the transcript
  begins with `(cl:in-package "COMMON-LISP-USER")` for it, as
  tools/format.txt does: a start from the files was 25 of that boot's 90
  seconds where CI emulates the machine, the 470 forms took 58 of them
  in CI's container, and a form is a tenth of a second there. Since
  0.0.78 the boot is given 300 seconds (`TIMEOUT=` in the Makefile's
  line), like the other long sessions: its 595 forms took 69 of the 90
  in that container, and a slow runner types slower. So a name
  that tools/session.txt has defined is there when the transcript is
  typed (`tank` is, a class, and the form that defines it again answers
  as it did): a new form whose answer a kernel gives otherwise than
  both systems under SBCL is looked at for that first. A new entry of
  the session takes no name that tools/objects.txt, tools/format.txt or
  tools/language.txt define, which are all typed into a world that a
  session saved: a structure `spot` of the session made the
  transcript's `(defclass spot ...)` an error (0.0.228), and only the
  whole `make test` said so, since no check of planted mistakes boots
  that transcript. And a name that
  a session gave an ordinary function with DEFUN cannot be a generic
  function's there, since 0.0.74: the transcript's `deepness` and
  `aglow` were `depth` and `lit` until then, which tools/session.txt
  defines, and the boot refused them where both systems under SBCL
  took them. It holds the other way round: a DEFUN that is new in
  tools/session.txt takes a name that no transcript typed into that
  world has for a generic function or for an accessor. The session's
  `per-hour` was `rate` for an hour (0.0.121), which is an accessor of
  the transcript's `savings`, and only the boot x86_64-objects said so,
  eight boots into `make test`. `git grep -w` for the name in tools/
  comes before the form does: tools/resumed.txt, tools/upgrade.txt,
  tools/format.txt and tools/language.txt are typed into such a world
  too. A DEFVAR is no different: the transcript's `*looked-above*` was
  `*asked*` for one run of `make test` (0.0.183), which
  tools/session.txt has with a number in it, and DEFVAR leaves a
  variable alone that has a value. The manual's boots start from the
  files and have a world of
  their own.
  So a form
  there shows nothing that the two systems put differently (the type of
  a character past ASCII, the text of an error of the substrate's), and
  every error in it is
  one that lisp/clos.lisp words itself. What only a kernel can answer is
  in tools/session.txt, tools/resumed.txt and the manual. A new thing in
  the file gets its forms there: type the form and what should come back,
  and the host tests say what each system answers when that is not it.
  Besides, classes, methods and redefinitions that chance picks are given
  to both systems (`both`, `chance`): a change to the precedence list, to
  which methods fit and in which order, or to how an instance follows its
  class is tried by those. Two things that they taught: SBCL's SORT uses
  up the list that it is given, which ClaraOS's does not, so a list that
  is kept gets a COPY-LIST before it is sorted; and SBCL keeps a class
  that it refused among the ones below the classes it was to be a kind
  of, and fails when one of those is defined again, which is why the
  classes that are defined again there are a family that is never
  refused. Under SBCL a form for lisp/clos.lisp is evaluated by SBCL's
  interpreter (`answer-of`, lisp/host/tests.lisp): the file itself is
  compiled, a form asks the same of it either way, and compiling every
  form was a quarter of what that section of the host tests takes.
  SBCL's own object system is given the forms of the transcript
  interpreted too, since 0.0.72, which took more than half of what they
  cost there. It answers a form the same way compiled or interpreted,
  but for one that is known: where a slot that the instances share was
  made unbound, the next MAKE-INSTANCE fills it again when the form is
  interpreted. A form that has a piece of text which
  `*compiled-for-theirs*` lists is compiled for SBCL, as its users'
  forms are; a new form that fails for SBCL alone is tried compiled
  before anything else, and gets a line there when the compiler's
  answer is the one to hold to. The forms that chance writes (`both`)
  are interpreted for both systems (`*theirs-compiled*`): what they ask
  is which methods run and in which order, and compiling them was a
  third of what they took.
- Texts (DOCUMENTATION and DESCRIBE, lisp/clos.lisp). A defining form
  that takes a text keeps it: in a field of what it defines, or with
  `keep-text` under `(kind . name)`. The manual's table under "What a
  definition says of itself" gets a row for it. Where the entries go:
  what SBCL's object system answers alike goes to tools/objects.txt;
  the text of a DEFUN, a DEFSTRUCT, a DEFTYPE or a DEFPACKAGE goes to
  tools/language.txt, because lisp/clos.lisp under SBCL sees no body of
  a function and no hook of boot.lisp; DESCRIBE's own words go to
  lisp/host/tests.lisp, through `described`. A check there does not
  print a function, a package or an instance on its first line: SBCL
  writes `#<INTERPRETED-FUNCTION BARE>` and `#<COMMON-LISP:PACKAGE
  "KEYWORD">`. An entry for the wrong number of arguments of a plain
  function has SBCL's words under SBCL: leave it out. An error entry of
  tools/language.txt holds this system's words, and `entries3.py`
  writes SBCL's: correct the line. A kernel compiles what is typed or
  loaded, and the host program that answers a single form does not: a
  compiled function has its text as the last constant of its code
  (`*text-mark*`, lisp/compiler.lisp), and what a text does at a kernel
  shows only in a boot. In a session, a line that begins with two
  spaces is the kernel's when it follows a line of the kernel's
  (tools/boottest.sh), and typed when it follows a typed line.
- Methods by hand (FIND-METHOD, REMOVE-METHOD, ADD-METHOD and
  ENSURE-GENERIC-FUNCTION; lisp/clos.lisp, "Methods by hand"). A method
  comes into a generic function through `check-method` and
  `install-method` only, DEFMETHOD's too, and leaves through
  REMOVE-METHOD or by another method taking its place. A method keeps
  the generic function that it was last one of: ask `method-home`
  whether it still is one of its methods, never the field alone. An
  entry of tools/objects.txt does not print a method that was taken
  out: SBCL writes it without a name.
- Classes of classes (lisp/clos.lisp, "Classes of classes"; Julio's
  issue #299, 0.0.183; DESIGN.md has what was decided). A class whose
  class is a program's, a kind of STANDARD-CLASS named after
  `:metaclass`, goes through the generic functions of the protocol, and
  a class of STANDARD-CLASS itself never does: `class-metaclass` is NIL
  for it, and that one look is all that the ordinary path pays. So what
  the object system does for a class is written once, in an ordinary
  function or a macro (`settle`, `merged-slot`, `merged-defaults`,
  `slot-read` and the three beside it, `define-anew`, `make`), and the
  protocol's method for STANDARD-CLASS calls that: a change to one of
  them is a change for both kinds of class, and a new thing that only
  one path does is a mistake. The slots that a class has from its
  class are in an instance beside it (`class-self`), which never leaves
  the file: a generic function is given the class (`holder`,
  `class-now`, the third argument of `bring-up`). MAKE-INSTANCE is a
  generic function whose own function does the work of its two methods
  while they are all that it has; a third method of the system's would
  end that for every program. The names of the protocol are exported
  from CLARA.MOP by the DEFPACKAGE that is the file's fifth form, since
  the file names them before it defines them, and each is in the
  manual's list. The numbers to hold are in ROADMAP.md ("Metaclasses"): time SLOT-VALUE and MAKE-INSTANCE of a class without
  `:metaclass` after a change to this part. In tools/objects.txt a form
  asks SBCL for `clara.mop:class-precedence-list` or
  `clara.mop:class-slots` of a class with `:metaclass` only after an
  instance was made: SBCL works such a class out when it is first
  used, and fails before. A method of the protocol that counts its
  calls is not asked of both: a class is worked out here whenever some
  class was defined again since it was last looked at.
- An instance follows its class at two places and no others: a look at a
  slot (`current`) and a call of a generic function with it
  (`class-in-call`, from `dispatch` and `applicable`). CLASS-OF changes
  nothing. A class works out what it keeps when `*epoch*` has moved on
  (`fresh`), which a class that is defined again moves, a method
  combination that is, and MAKE-INSTANCES-OBSOLETE (both below), and
  nothing else; whatever reads the
  precedence list, the slots or the layout of a class has it from
  `fresh`. A generic function drops what it keeps when its methods
  change, or how they are put together (`tune`), and when the number
  has moved.
- A generic function is a function that carries a structure (Julio's
  issue #66; DESIGN.md has what was decided). `struct lisp_function` has
  a word for the structure (`structure`, kernel/lisp/lisp.h), which
  `%TYPE-OF` and the printer look at (`lisp_carried`) and a call never
  does; `cl::%function-structure` reads it, and
  `cl::%set-function-structure` writes it for a function that is
  written in Lisp. A change to that struct, as to any in lisp.h, is a
  new `FORMAT` in image.c. In lisp/clos.lisp the structure is what a
  generic function keeps, `standard-generic-function` as before, and it
  never leaves the file: whatever hands a generic function to a program
  hands the function (`standard-generic-function-function`: DEFGENERIC,
  the first argument of NO-APPLICABLE-METHOD and of NO-NEXT-METHOD), and
  whatever takes one from a program asks `kept-by`, which says when it
  was given something else. `generic-of` takes the structure as well,
  so that the printer does not fail where it comes to one, in the slot
  of a method. A name has a generic function when its function is one
  (`generic-named`); nothing is kept on the name's property list. Under
  SBCL the function that carries is another object than the one that
  `carry` was handed, one of SBCL's own objects that can be called
  (lisp/host/objects.lisp), so the file uses what `carry` gives back
  and nothing else; on the machine the two are one, and a mistake there
  shows under SBCL alone. A generic function is written by its method
  of PRINT-OBJECT wherever the printer can ask, and as `#<FUNCTION
  AREA>` where it cannot. So a session that shows `#'name` shows
  `#<STANDARD-GENERIC-FUNCTION NAME (2)>`, with the number of its
  methods, which is another number once a method is defined before that
  line. What only a kernel can say of it is in tools/resumed.txt: that
  a generic function comes back from a world that was saved as what it
  was, the text of an error of the substrate's, and the function as
  `plain-text` writes it. The substrate's part is in the self-test
  (`evaluations`, kernel/lisp/lisp.c).
- An address is never compared (Julio's issue #65; DESIGN.md has what
  was decided). An instance of a class with no method of PRINT-OBJECT is
  written as `#<ACCOUNT {40000012A458}>`, and `:identity t` of
  PRINT-UNREADABLE-OBJECT writes the same number of any object, last
  before the `>` (`write-identity`, lisp/clos.lisp; `%ADDRESS`,
  builtin.c; the printer's own for a structure that it can ask nobody
  about, print.c). The number is the object's for as long as it is
  there, and another on every machine, at every boot and after any
  change that makes an object before it. So tools/boottest.sh takes
  whatever digits stand between braces before a `>` for `{...}`, in the
  session and in what the kernel said (`addresses`, `check_session`),
  and the host tests do the same with tools/objects.txt
  (`without-addresses`). A session writes `#<ACCOUNT {...}>`; the manual
  writes an address as a screen showed one, which reads better and is
  held to as little. What the kernel said is in build/session-<name>.txt
  as it said it, and build/asked-<name>.txt is the session as it was
  compared. Whatever is to be known of an address is asked in Lisp, with
  an answer that has no address in it: that two objects differ and one
  stays the same, by comparing the texts (`(equal (prin1-to-string one)
  (prin1-to-string other))`, tools/objects.txt), and that the digits are
  the address, at a kernel, where FORMAT has `~X` and `cl::%address` is
  there (tools/resumed.txt). Such a form shows a `#<` in its answer as
  well, so that SBCL's own object system only has to go well with it:
  SBCL's collector moves objects, and its addresses with them, so two
  texts of one object can differ there once in a long while. For the
  same reason lisp/host/objects.lisp does not ask SBCL where an object
  lies: `address-of` there hands out numbers of its own, which an object
  keeps. A self-test text (kernel/lisp/lisp.c) that shows a marked
  structure cuts the address out of what it compares.
- The class of an integer is FIXNUM or BIGNUM, both below INTEGER
  (Julio's issues #67 and #265; DESIGN.md has what was decided). The
  substrate says INTEGER of an integer that fits a word and BIGNUM of a
  longer one (`%TYPE-OF`), and `class-of-kind` makes the class FIXNUM of
  the first, for CLASS-OF and for a call alike (`class-in-call`): a
  class that the language begins with and that the substrate has no name
  for is a row of the table in lisp/clos.lisp and a line there. TYPEP
  has no line of its own for either, which are classes like any other to
  it. SBCL says FIXNUM and BIGNUM of the two classes as well:
  tools/objects.txt asks both systems for FIXNUM and for a method for it
  beside one for INTEGER, the host tests ask both for BIGNUM
  (lisp/host/tests.lisp, where SBCL's fixnums are the kernel's, 62 bits
  and a sign, so `kind-of` in lisp/host/objects.lisp tells the two
  apart as the substrate does), and tools/language.txt asks a kernel
  for methods for FIXNUM, BIGNUM, INTEGER and an EQL specializer that
  is a bignum.
- TYPE-OF answers as SBCL does (Julio's issue #325; DESIGN.md has what
  I decided). It is no longer the name of the class for everything:
  - An integer is `(INTEGER 0 4611686018427387903)`, BIT for a 0 or a 1,
    and FIXNUM below zero. One that is too long for a word is
    `(INTEGER 4611686018427387904)` above zero and BIGNUM below. T is
    BOOLEAN and a keyword KEYWORD.
  - An array says what it holds and how long each dimension is:
    `(SIMPLE-ARRAY CHARACTER (3))`, `(SIMPLE-VECTOR 2)`, `(VECTOR T 3)`,
    `(SIMPLE-BIT-VECTOR 3)`, `(SIMPLE-ARRAY T (2 2))`. A fill pointer
    does not shorten a dimension.
  - A character is STANDARD-CHAR, BASE-CHAR below code 128, or
    CHARACTER. A compiled function is COMPILED-FUNCTION. Both names are
    types that SUBTYPEP places below the class: an AND of the class and
    a SATISFIES (`canonical-list`).
  - Anything else is still the name of its class. Two answers differ
    from SBCL's and stay out of the transcripts: a character past ASCII
    is CHARACTER here and EXTENDED-CHAR there, and SBCL writes `(AND
    (VECTOR CHARACTER 3) (NOT SIMPLE-ARRAY))` for a string that is not
    simple, where ClaraOS writes `(VECTOR CHARACTER 3)`.
  - Whatever TYPE-OF answers, TYPEP has to take for a type that the
    object is of, and SUBTYPEP for a type below the object's class.
    tools/language.txt asks a kernel and SBCL for the answers, and
    PRINT-UNREADABLE-OBJECT writes them, so tools/objects.txt has two.
- The generic functions that the object system does not call (issues
  #649 and #662, 0.0.301 and 0.0.302). CLASS-NAME, `(setf class-name)`,
  ADD-METHOD, REMOVE-METHOD, FIND-METHOD, METHOD-QUALIFIERS and
  FUNCTION-KEYWORDS are generic functions with one method each.
  lisp/clos.lisp itself calls the plain functions `class-proper-name`,
  `added-method`, `removed-method`, `found-method`, `qualifiers-of`
  and `keywords-of`. Call those in new code of the object system, so
  that a method of a program cannot stop it. The slot of the class
  structure is `proper-name`: a slot `name` makes DEFSTRUCT define a
  function CLASS-NAME.
- Shared slots (issue #660, 0.0.299). SHARED-INITIALIZE fills a shared
  slot with no value from its initform. MAKE-INSTANCE does not (CLHS
  7.1.4): `make` binds `*made*` to the new instance, and `fill-slots`
  passes over the shared slots of that instance. SBCL answers there
  by the path of the call. So a transcript for the two systems asks
  about a direct SHARED-INITIALIZE and not about a new instance.
- A DEFGENERIC keeps the methods of its `:method` options in the slot
  `own` of the generic function. The subsequent DEFGENERIC of that
  name removes them before it looks at the parameters (issue #268,
  0.0.313).
- MAKE-CONDITION takes an OR and an AND of types of condition (issue
  #650, 0.0.311). For an AND with no type below the others it makes a
  type below each, one time (`%joined-condition`, lisp/boot.lisp). The
  name of that type is in no package.
- Where ClaraOS goes by the standard or the suite and SBCL does not
  (issues #664, #667 and #668, 0.0.304 to 0.0.308). IMAGPART of a
  negative float is -0.0. SXHASH gives 0.0 and -0.0 one code. SUBTYPEP
  of two `(complex ...)` types goes by the upgraded types of the
  parts. A transcript that the two systems answer has no such form.
  SXHASH has a mode of its own in `hash` (`HASH_SXHASH`, builtin.c),
  and a hash table does not use it. A table keeps two symbols of one
  name and the two zeros apart.
- A condition type that is defined again (issue #639, 0.0.334).
  SBCL refuses to make a condition of a type below it, "obsolete
  structure". An entry about the conditions below goes into
  tools/session.txt, and tools/language.txt asks only about the type
  itself.
- Method combinations (Julio's issue #68; DESIGN.md has what was
  decided). A generic function keeps the name of its combination and
  what DEFGENERIC wrote after it (`combination`, `options`), and the
  combination itself is on the name's property list (`find-combination`):
  one that is defined again is found by the next call, since
  `install-combination` moves `*epoch*`. STANDARD is put together of
  closures (`standard-effective`). Every other one makes a form, the
  short form's in `short-form` and the long form's by the function that
  DEFINE-METHOD-COMBINATION made of its body (`long-combination`), and
  `form-function` evaluates it: CALL-METHOD is a local macro there, over
  `call-chain`, which a method that calls on goes through under STANDARD
  too, and the arguments are in one variable, `*given*`, which a
  MAKE-METHOD binds again. So a form is compiled by EVAL at the call
  that first comes to those methods, and kept in `combined` under the
  list of them; a call of a generic function with STANDARD evaluates
  nothing, as before. The system compares the qualifiers of a method
  with the combination two times, and not at the definition of the
  method. DEFMETHOD accepts all qualifiers from 0.0.235 (issue #601), as
  the standard and SBCL do. An evaluated DEFGENERIC removes the methods
  that do not agree with the combination that it names (`place-p`, from
  `define-generic`). The system also examines the methods of a call when
  it puts them together (`misplaced`, from `short-form`, `sorted-into`
  and `standard-effective`). A call that such a method is applicable to
  is the error that names the method, and other calls are correct. A
  change to the qualifiers that a combination accepts is a change to the
  two positions. `standard` is a
  name that the file exports, like `call-method` and `make-method`:
  under SBCL each is a symbol of CLARA.CLOS, and what the tests type for
  lisp/clos.lisp reads them so. The nine operators are Common Lisp's own
  symbols there too, which is why `define-combination` refuses a name of
  the system's by its package, and why the ten are put in by
  `install-combination`. tools/objects.txt asks both systems for
  everything that they answer alike, the errors that both have among it.
  What they put differently is asked of lisp/clos.lisp alone in the host
  tests, with SBCL's side beside it where a comment says what SBCL does,
  and of a kernel in tools/resumed.txt and the manual: the text of the
  error for a method that does not agree with the combination, which is
  different in each system; a DEFGENERIC without the option, which is
  STANDARD here and what it
  was there, and which lets go of the methods without a place here and
  keeps them there; an option of DEFGENERIC twice, and an option of the
  short form that is none, which SBCL takes; and a variable of
  `(:arguments ...)` that can be left out, for an argument that the
  generic function has no parameter for, which is what it says itself
  here and in the standard, and NIL in SBCL when the generic function
  takes more arguments after it.
  A second DEFGENERIC of one name removes the methods that the
  `:method` options of the first one made, as SBCL does (issue #268,
  0.0.313). So a transcript can have such a form. The
  name of a generic function in the transcript is held against the whole
  file before it is used: one that is there already has methods, and the
  form answers something else in both systems alike.
- An instance that is given another class, and one that is brought up
  (Julio's issue #69; DESIGN.md has what was decided). `change`
  (lisp/clos.lisp) is CHANGE-CLASS for an instance and a class of
  DEFCLASS's, and `bring-up` is what a look at an instance does once its
  class was defined again, or was told that its instances are obsolete.
  Each ends in a call of a generic function for a program's methods,
  UPDATE-INSTANCE-FOR-DIFFERENT-CLASS and
  UPDATE-INSTANCE-FOR-REDEFINED-CLASS, inside an UNWIND-PROTECT that
  puts the instance back as it was when the call does not return: an
  instance has its new class, or its new slots, once those methods went
  through, and whatever is changed there keeps the old class, the old
  names and the old vector until then. A class takes a new vector of
  names (`lay-out`) when the names are others, and when a class of its
  precedence list was told that its instances are obsolete since it last
  worked out what it keeps (`obsolete`, a number of `*epoch*`'s, which
  MAKE-INSTANCES-OBSOLETE moves): an instance is held against that
  vector by EQ, and nothing else says that it waits. `check-initargs` is
  given the calls whose methods may take a keyword, and what is being
  done with the instance, for its two errors (`done-with-keywords`).
  tools/objects.txt asks both systems for everything that they answer
  alike. What SBCL puts differently is asked of lisp/clos.lisp alone in
  the host tests, with SBCL's side beside it: the order of the names
  that the two generic functions are told, a slot that went without a
  value, a slot that stays without one, which SBCL fills, an instance
  that is made after its class was told, which SBCL brings up, a class
  that is given another class, and the instance as it was, which is an
  instance to keep here and is gone in SBCL when CHANGE-CLASS returns. So
  a form that SBCL is given never holds on to that one, and never ends
  in an error that names it: SBCL stops with a memory fault when it
  writes such an error. A form of the transcript shows one new slot and
  one that went at a time, each with a value, and no slot that stays
  without a value across a new definition; it gives no instance a class
  of its own family right after MAKE-INSTANCES-OBSOLETE, where SBCL
  calls the method a second time; and after a new definition it looks
  at a slot before it asks what a method was told, since TYPEP brings an
  instance up in SBCL and not here. A method with `&key` that runs
  before the one that looks at the keywords, a `:before` method for
  one, fails in the substrate's words, or in SBCL's, when a keyword has
  no value: such a form is typed for two classes that have no such
  method. The instances that chance gives another class (`held`) are the
  ones of the classes that are defined again, after those.
- A name that has an ordinary function, or a macro, cannot be made a
  generic function (Julio's issue #75; DESIGN.md has what was decided).
  `refuse-function` (lisp/clos.lisp) is asked by `ensure-generic` before
  it makes one, and by `ensure-class` for the names of a class's readers
  and writers before anything of the class is changed. FMAKUNBOUND
  (lisp/boot.lisp, over `%FMAKUNBOUND` in builtin.c, which goes through
  `lisp_set_function` like everything that writes a symbol's function)
  is the way on, for a symbol and for `(setf symbol)`; it refuses a name
  of the system's by the name of its package, COMMON-LISP, KEYWORD or
  one that begins with CLARA, as `system-name-p` does in lisp/clos.lisp,
  and the two say the same thing in two files because lisp/clos.lisp
  names nothing of lisp/boot.lisp's that begins with a %. So a text of
  the self-test that takes a function away makes its names with
  MAKE-SYMBOL: a name read in CLARA.SELF-TEST is one of the system's.
  Typed at a prompt, `(fmakunbound 'name)` is a form that takes
  something back (`taken-back`, lisp/system.lisp): a key that is a list
  there stands for every key that begins with its text, the methods of
  one name. tools/objects.txt asks both systems for the refusal and the
  way on. What SBCL puts differently is asked of lisp/clos.lisp alone in
  the host tests: a macro, which SBCL has lost by the time it has
  refused the method, and a class that is refused whole.
- The keywords of a call of a generic function (Julio's issue #71;
  DESIGN.md has what was decided). `effective` puts a function around
  what the methods come to when `accepted-keys` gives a list: the
  keywords that the generic function's own lambda list names and the
  ones of the methods that fit, T standing for any, which is also what
  it gives when none of them says &KEY. `parameter-keys` says `:none`
  of a lambda list without &KEY, which is another thing than NIL, &KEY
  with no names, and `standard-method-keys` is one of the three; what
  reads it looks before it takes it for a list (`method-keys`). The
  function of a method still takes any keyword (`open-keys`), so the
  look in `check-keys` is the only one, before any method runs, and a
  CALL-NEXT-METHOD with other arguments is not looked at again, as in
  SBCL. A generic function of the language's own that takes keywords
  for an instance says `&key &allow-other-keys` in its DEFGENERIC, or a
  method of a program's with `&key` would have every keyword that
  fills a slot refused. A generic function that a method makes gets
  `implied-parameters`, the method's without its keywords.
  tools/objects.txt asks both systems. The one thing that SBCL puts
  differently is asked of lisp/clos.lisp alone in the host tests, with
  SBCL's side beside it: a generic function whose DEFGENERIC says
  `&rest` and no `&key`, where SBCL looks at no keyword whatever the
  methods say.
- Asking (Julio's issue #72, its first half; DESIGN.md has what was
  decided). The 22 functions of CLARA.MOP are in lisp/clos.lisp before
  the printing, each over a reader of one of the file's structures,
  through `a-class`, which asks `fresh`, `kept-by`, `a-method` or
  `a-slot`, and each gives a list of its own (COPY-LIST, or REVERSE for
  the methods): the host tests write into every one. The package is
  made by a second DEFPACKAGE in the file, after the four forms that the
  tests take the file by, and the functions are defined by their full
  names, `(defun clara.mop:class-slots ...)`; site/build.py reads a
  DEFPACKAGE up to the next line at the margin for it. A new reader goes
  into that `:export`, into the manual's list and its table (`#asking`),
  and gets a form in tools/objects.txt. Both systems are asked there,
  SBCL's own with `sb-mop:` in the place of `clara.mop:` (`for-theirs`,
  lisp/host/tests.lisp), so a form asks nothing that the two put
  differently: the order of the slots, of the methods and of a slot's
  keywords, a method for one object, which is for the list `(eql
  object)` here and for an object of SBCL's there, SBCL's own class
  SLOT-OBJECT in every precedence list (a form takes the first three),
  and the slots of a structure's type. Those are asked of lisp/clos.lisp
  alone, with SBCL's side beside them. SBCL answers for a class only
  once an instance of it was made, and for the class above it once that
  had one of its own; and no form writes into a list that SBCL gave,
  which is the list that SBCL's class keeps. A kernel has no STRING<: a
  form that would sort names counts them. A slot of a class's own
  definition has the names of its readers and writers, and LAY-OUT
  takes them off the copy that an instance's slots are made of.
- What the printer asks about (Julio's issue #73; DESIGN.md has what was
  decided). The mark `cl::%printed` is on the name of a structure's
  type, as before, and can now be on the name of a type of condition,
  which stands for the types below it too (`condition_written_by_lisp`
  in print.c goes up the parents that DEFINE-CONDITION leaves under
  `%CONDITION`), and on STRUCTURE-OBJECT, FUNCTION and T, which stand
  for every structure, every function, and those and every condition
  (`all_written_by_lisp`, only where somebody can be asked). `define-method`
  puts the mark there for a method of PRINT-OBJECT whose first
  parameter is for one of those classes (`asked-for-p`,
  lisp/clos.lisp); the three names count once the file is loaded
  (`*loaded*`), since its own method for everything is no reason to
  ask. That method must never ask the printer for something that the
  printer would hand back: `plain-text` makes a structure's text in
  Lisp, and has `cl::%plain` (builtin.c), the printer with nobody to
  ask, for a condition and a function. Under SBCL
  lisp/host/objects.lisp bridges SBCL's own PRINT-OBJECT to the file's
  for a structure's type and a type of condition, and leaves the three
  names alone: a method of SBCL's for T would be asked for everything
  that SBCL itself writes. So what a method for one of the three does
  is asked of a kernel only, in tools/resumed.txt, in one PROGN that
  defines the three, looks, puts the file's own words back in their
  place and takes the marks off again, since nothing takes a method
  away (#263) and the world of that session goes on into other boots;
  the substrate's part is in the self-test, with a `%object-text` of
  the text's own. tools/objects.txt asks both systems for a method for
  a type of condition and for `:report`. The report is
  lisp/boot.lisp's, `%report` on the name, made into the condition's
  text by MAKE-CONDITION (`%said`): SBCL never loads that file, so
  under SBCL the transcript's `:report` is SBCL's own, and what holds
  the kernel's to it is the boot that is typed the transcript, and the
  texts of the self-test.
- Types (Julio's issue #74; DESIGN.md has what was decided). TYPEP,
  SUBTYPEP, CHECK-TYPE, COERCE and DEFTYPE are in lisp/clos.lisp and go
  by one form of a type (`canonical`, with the list of forms in the
  comment above it): a new type is a clause of `canonical-list`, one of
  `holds-p` when it has a form of its own, and one of `form-set`. Two
  forms that are EQUAL are one type to SUBTYPEP, so what a form cannot
  say in full it keeps as it was written, `(:huge bits)`, `(:many
  shape)`, the range of a `vague`: two types that were written
  differently and came to one form were one type by mistake, and no
  random test found it. A name of a type that is no class and no
  function of the language's, BIT, UNSIGNED-BYTE, SIMPLE-VECTOR, goes
  into the file's `export`, or a program's `'(unsigned-byte 8)` is
  another symbol than the file's; under SBCL the tests hide it behind a
  symbol of CLARA.CLOS like the others. A set (`nothing`, `set-not`,
  `set-or`, `set-and`, `set-empty`) has twelve parts since 0.0.257
  (issue #304), which the comment above `fc-not` lists, and `put` writes
  one: SETF does not know a place that is deeper than CADDR, and a
  kernel has no STRING<, no MAP and no SOME over two lists, which SBCL
  has and the host tests therefore do not miss; type the new forms at a
  kernel. A set that is too large or too small stands for a type
  without one (`over`), the other way round under a NOT. The integers
  of a set are ranges, `(low . high)` in order and apart, where NIL is
  an end that a range does not have: `((NIL))` is every integer, FIXNUM
  is one range and BIGNUM the two on either side of it. The ratios and
  the floats of a set are spans, `(low . high)` with ends `(rational .
  side)`, and a span of floats is cut to the floats of its kind
  (`tidy`, `written-span`, `floats-in`). The model is dense, as SBCL's
  is: no span of ratios or floats is empty between two different ends.
  The classes of a set are pruned after every operation
  (`classes-tidy`), or a NOT of an AND of classes fills the heap (issue
  #490). A MEMBER or an EQL of an object that is no number, character
  or symbol is in the last part of a set (`named-objects`, `*named*`).
  An array that is no vector is a set of boxes since 0.0.278 (issue
  #636): a box has, for each dimension, the lengths that are in and
  the lengths that are out (`boxes-and`, `boxes-not`, `shapes`). Two
  FUNCTION types compare in `functions-inside`, by the rule of SBCL
  2.6.10 and not by the rule of the type theory: the host tests hold
  each pair against SBCL.
  A FUNCTION type with arguments is the form `function-of`: TYPEP
  refuses it, and SUBTYPEP takes it as some of the functions. A range
  of SINGLE-FLOAT or DOUBLE-FLOAT takes an end of its own kind only, as
  in SBCL (issue #524). SBCL 2.6.0, which the container of CI has, and
  SBCL 2.6.10 answer differently for a range of floats that ends at a
  ratio that no float is: `(subtypep '(float 1/3 1/3) nil)` is NIL and T
  in 2.6.0, and T and T in 2.6.10 and here. Keep such a type out of
  tools/objects.txt and out of `any-type`. The host tests ask
  lisp/clos.lisp alone about it. tools/objects.txt asks both systems; the host
  tests give both SUBTYPEPs 2000 pairs of types that chance writes
  (`any-type`) and both TYPEPs 300 types with objects of every kind:
  where both are certain they agree, and lisp/clos.lisp is never the
  one that does not know. STRING, SEQUENCE and GENERIC-FUNCTION are not
  among what chance writes, since SBCL has more kinds of string,
  classes of a program's below SEQUENCE, and generic functions below
  STANDARD-OBJECT; those and what is not known here are asked alone,
  with SBCL's side beside them. CHECK-TYPE's error is a
  SIMPLE-TYPE-ERROR of lisp/boot.lisp's, which SBCL has of its own, so
  the words are the same under both.
- The slots of a structure and of a condition since 0.0.256 (issue
  #592). `plain-kind` says if a class is one of the two, and
  `plain-slot` does the operation (lisp/clos.lisp). SLOT-VALUE, its
  SETF, SLOT-BOUNDP, SLOT-MAKUNBOUND, SLOT-EXISTS-P and WITH-SLOTS go
  through them. A condition of the system has no slots by name. A new
  operation on a slot asks `plain-kind` before it wants a standard
  object.
- Since 0.0.218 (issue #435): ECASE, CCASE, ETYPECASE and CTYPECASE
  make their error with `%no-clause` (lisp/boot.lisp), a TYPE-ERROR
  whose expected type is `(member key...)` or `(or type...)`; CCASE and
  CTYPECASE take their place apart with `%place`, once. ETYPECASE and
  CTYPECASE are in lisp/clos.lisp, which names nothing of lisp/boot.lisp
  outside its `#+clara` block: they call `no-clause`, `no-clause-for`
  and `place-parts`, which are those three on the machine and SBCL's
  own under the host tests (lisp/host/objects.lisp). While
  `*BREAK-ON-SIGNALS*` is not NIL, `lisp_signal` and `lisp_error`
  (kernel/lisp/eval.c) hand every condition to `%break-on-signal` before
  any handler: a new way to signal from C goes through one of the two.
- Since 0.0.216 (issue #402): a method's parameters have to go with its
  generic function's in `&rest` and `&key` too (`goes-with-p`,
  lisp/clos.lisp; CLHS 7.6.4), also the methods of the system's own
  files, which are refused as the file loads. CALL-NEXT-METHOD with
  arguments works out the fitting methods twice (`other-arguments`).
  COMPILE answers three values, and the self-test prints every value of
  a text. A text of the self-test cannot use the object system, which
  is loaded after it: such a check goes into tools/language.txt or
  tools/objects.txt.
- The class of a name is the property `clara.clos::%class` of the
  symbol (lisp/clos.lisp, 0.0.189). No property of a symbol of
  COMMON-LISP has an indicator that is external in COMMON-LISP or in
  KEYWORD, or that COMMON-LISP-USER can reach: the ANSI suite reads the
  property list of every such symbol (its tests SYMBOL-<name>). A new
  property there gets an indicator that begins with % in COMMON-LISP,
  or a symbol of the file's own package.
- TRACE (lisp/boot.lisp, issue #555, 0.0.197) gives a name a function
  that watches the old one, and UNTRACE gives the old one back. The
  watcher of a function that carries a structure carries the same one:
  that is how a traced generic function stays one for lisp/clos.lisp.
  `%traced` is the list of what is traced.
- An entry of tools/language.txt about TRACE stands by itself: it
  begins and ends with `(untrace)`, and shows how many lines a call
  wrote and what a line of values says, not the line of the call. The
  host tests give every entry to SBCL in two packages of one world: a
  trace that an entry leaves is there for the next, `(trace)` lists the
  names of both packages, and SBCL writes a call with the package of
  its name. The manual's session and the self-test show the lines as
  they are: a kernel types those, and SBCL does not.
- Conditions and types of one's own (issues #303 and #307; DESIGN.md,
  "Default initargs of a condition").
  - DEFINE-CONDITION keeps what `:default-initargs` says on the type's
    name, as `%default-initargs`: a list of (key function).
    MAKE-CONDITION asks `%default-initargs` for the type's own and
    those above it, the nearest first, and adds each key that it was
    not given before it looks at the slots. A change to how a
    condition is made goes through MAKE-CONDITION: ERROR, SIGNAL, WARN
    and CERROR call it.
  - After the system loads lisp/clos.lisp, DEFINE-CONDITION makes a method
    for each `:reader`, `:writer` and `:accessor` of a slot (issue #628,
    0.0.266). The macro asks `%condition-accessors` (lisp/clos.lisp, under
    `#+clara`) for two forms. The first form refuses a name that has an
    ordinary function, before the macro changes a property
    (`refuse-accessors`). The second form makes the methods with the
    functions of DEFCLASS (`define-condition-accessors`, `accessor-forms`,
    `define-accessors`). A second definition of a type removes the methods
    of the first.
  - Before the system loads lisp/clos.lisp, a reader is an ordinary function
    and `:writer` is an error. The conditions of lisp/boot.lisp,
    lisp/compiler.lisp, lisp/native.lisp and lisp/clos.lisp are from that
    time, and TYPE-ERROR-DATUM stays an ordinary function.
  - The entries are in tools/language.txt, which SBCL also answers. SBCL
    defines the first reader of a definition that it then refuses, thus the
    entry for a refusal that changes nothing is in tools/session.txt. The
    host tests ask `define-condition-accessors` and `refuse-accessors`
    alone.
  - DEFTYPE keeps a function of `&rest` that binds the parameters with
    DESTRUCTURING-BIND. `starred-parameters` in lisp/clos.lisp writes
    `'*` after a parameter that can be left out, in a list inside the
    parameters too. `&whole` and `&environment` are taken out first
    and bound by DEFTYPE itself.
  - The evaluator's rows in lisp.c run before lisp/clos.lisp is
    loaded: a row for DEFTYPE goes into tools/language.txt and
    lisp/host/tests.lisp.
  - A name in a new entry of tools/language.txt must not be one that
    tools/session.txt defines. `make test` types the transcripts at a
    kernel that starts from the world saved after that session, where
    `*tally*` is a hash table: `(defvar *tally* 0)` changed nothing
    there, and `make test` failed. Keep the names of a row in lisp.c
    apart from the sessions' as well: tools/stress.txt defines `*made*`
    with DEFVAR. Search every tools/*.txt for a new name first.
  - In the host tests lisp/clos.lisp runs inside SBCL, so an error of
    DESTRUCTURING-BIND has SBCL's words there. An entry of
    tools/language.txt that is an error has to be an error in SBCL, in
    any words, and a kernel is held to this system's.
