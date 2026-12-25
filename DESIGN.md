# ClaraOS design

## What it is for

A system small enough for one person to hold in their head, running on the
two machines at hand: Apple silicon (AArch64, virtualized in UTM) and x86_64
(emulated in UTM). It should read well from top to bottom. It is not a Unix,
not POSIX, and does not aim to run existing software.

## The shape: a Lisp machine (decided 2026-11-11)

ClaraOS is a C substrate under a Lisp world. The machine boots into a window
manager, and the applications are Lisp programs loaded into that world.

- **The substrate** is the C kernel: bringing up the CPU, physical and
  virtual memory, threads and the scheduler, interrupt and exception entry,
  timers, the lowest layer of device access, and the Lisp runtime itself:
  object representation, reader, printer, evaluator and garbage collector.
  It has no policy and no personality.
- **The world** is Lisp: the console and the REPL, the logic of the drivers,
  the filesystem, the window manager, every application.
- **One address space, one heap, kernel mode.** Lisp runs in supervisor mode
  next to the substrate. There is no user mode, no system-call layer and no
  inter-process communication. Protection comes from the language: Lisp code
  cannot forge a pointer, and the few unsafe primitives (raw memory access,
  port I/O) live in one package that only drivers use. Applications are
  isolated by packages and threads, not by page tables. An application error
  is a condition the window manager handles; stopping an application means
  unwinding its threads. A bug in the substrate or a driver takes the whole
  machine down, as on a Lisp machine. The alternative, hardware-protected
  Lisp processes with a kernel between them, was rejected as Unix with Lisp
  paint.
- **The Lisp is a subset of Common Lisp, not a new dialect.** The subset is
  chosen so that every Lisp file in this repository also loads under SBCL on
  the host: development and tests happen in SBCL, deployment is ClaraOS, and
  existing Common Lisp knowledge and code carry over. First: symbols and
  packages, conses, fixnums, characters and strings, vectors, hash tables,
  closures, special variables, multiple values, macros, defstruct, the
  lambda-list keywords, conditions with handler-case and unwind-protect.
  Since M20, classes, generic functions and methods ("Objects", below),
  and since 0.0.62 the directives of FORMAT ("The directives of FORMAT",
  below). Since 0.0.63 a time is taken apart, into the hour, the day and
  the rest ("The clock", below). Since 0.0.94, floats, single ones and
  double ones ("Floats", below), and since 0.0.108 the directives of
  FORMAT for them. Hash tables are there since 0.0.98, and LOOP with its
  keywords since 0.0.99 ("What a small language model asked for",
  below).
- **Interpreter first, compiler later.** The substrate evaluates Lisp with an
  interpreter written in C. A compiler is written in Lisp once the world
  can host it, which it is since M14a ("The compiler", below): it makes
  code for a small machine that the substrate has, and not yet for the
  processor. The interpreter stays as the bootstrap and the fallback.
- **The image is the system.** Booting means taking a saved heap image for
  the heap and starting the world that is in it, with the window manager
  running when the world was saved with it running ("Images" and
  "Windows", below). The boot handoff reads the files of the system's own
  directory under the ESP's `\clara` through the UEFI file protocol
  before ExitBootServices, so no disk driver is needed to start: the image
  when there is one, and the Lisp sources that the build puts there from
  lisp/, which a machine without an image makes its world from.
- **Threads are substrate threads.** A Lisp thread is a kernel thread with a
  Lisp-visible dynamic-binding stack. The garbage collector runs while no
  other Lisp thread does; precise, non-moving mark-sweep first, something
  better when it hurts.
- **Graphics is a framebuffer.** The UEFI GOP framebuffer, software rendered
  from Lisp with double buffering and damage rectangles. Input arrives as
  virtio-input events on both architectures. Fonts are bitmaps first.

## Platform decisions

- UEFI only, on both architectures. No BIOS path, no multiboot, no separate
  bootloader: the kernel is the EFI application (`efi_main` in kernel/boot.c)
  and ExitBootServices is the moment the machine becomes ours.
- One source tree, one toolchain. clang and lld targeting `*-unknown-windows`
  produce the PE/COFF images the firmware wants. Architecture-specific code
  lives under kernel/arch/<arch>/ behind the few `arch_*` functions declared
  in kernel/kernel.h; everything else compiles for both. Each of the two
  directories has one assembly file, entry.S, for what C cannot say, and
  one header, arch.h, for what its own files share.
- Serial first. Every milestone is observable on the serial port before
  anything is drawn, and the boot test reads the serial log.
- The firmware describes the hardware. ACPI tables on both architectures
  (EDK2 exposes ACPI, not a device tree, on the virt machine), PCIe for
  device discovery, virtio for the drivers.
- Tests are boots. `make test` boots both architectures headless; no
  milestone lands without it passing on both. Substrate code that can check
  itself does so during the boot and panics when a check fails, so a boot
  that reaches its last line has passed. The boot test also types at the
  kernel over the serial port, and what comes back has to be the session
  in tools/session.txt, to the byte. A machine boots from a disk that is
  made for it, writes to it, and boots a second time from what it left
  there. Lisp code is also tested on the host under SBCL, where a test can
  look at what a boot cannot: `make test` runs lisp/host/tests.lisp before
  it boots anything.
- The user manual is part of the system, and is held to it
  (site/manual.html, built by site/build.py). What it shows of the prompt
  is a session like the others, typed at a kernel by `make test`, and its
  lists of what is defined are compared with the kernel's tables when the
  website is built, in both directions. A manual that is only written
  falls behind in a week; this one stops the build when it does.
- C11, freestanding, no libc, `-Wall -Wextra -Werror`. The targets are LLP64,
  so `long` is 32 bits: the kernel uses the stdint types and never `long`.

## The address space (decided in M3, 2026-11-12)

One address space and one set of page tables, in 4 KiB pages on both
architectures (kernel/vm.c).

- RAM is mapped at its own address: in RAM a virtual address is the
  physical address. Page tables, device queues and everything else that
  deals in physical addresses need no translation, and `phys_ptr()` is the
  one place where that cast is written.
- The screen and device registers sit at their own addresses too, mapped
  one by one by the code that uses them. What nobody mapped faults.
- The first megabyte is never mapped, so a null pointer faults.
- The kernel image stays where the firmware loaded it and is mapped by
  section: code and constants read-only, data not executable. It is not
  moved to the upper half of the address space. A higher-half kernel leaves
  the lower half to user programs, and here there are none; moving would
  mean applying the image's relocations a second time and translating
  between physical and virtual addresses from then on. The price is that C
  code has no fixed address, so a saved heap must never hold one.
- 64 TiB starting at 64 TiB (`VM_HEAP_BASE`) are reserved for the Lisp
  heap: the same addresses on every machine and every boot, which is what a
  saved heap image needs. The region is above any physical address the two
  machines have, and inside the 47 bits both architectures offer without
  x86_64's upper half or AArch64's second table register.
- The only memory that can be run is the kernel image's code. All other
  RAM is data, the firmware's old code included, and on AArch64 the
  processor is also told that whatever can be written cannot be run.
  Since M16a there is a second kind, the code that the Lisp world makes
  for the processor: 1 GiB starting at 32 TiB (`VM_CODE_BASE`) are
  reserved for it, mapped to be run and never to be written. It is
  written through the addresses that its page frames have as RAM, so the
  rule holds as it stands, that no address is both (Code for the
  processor, below).

## Exceptions and interrupts (decided in M4, 2026-11-13)

- The kernel installs its own exception vectors first, before it touches
  memory management, so a fault anywhere after the first line of the boot
  report is the kernel's to report. Once its page tables are in place as
  well, nothing of the firmware's is in use: boot-services memory joins
  the free page frames, and it is overwritten on the way in, so that a
  boot which still depended on it would fail there and then.
- A fault the kernel did not provoke stops the machine. The kernel says
  what happened in words ("a write to 0x..., which is read-only"), where
  in its image, and what was in every register, on the serial port and on
  the screen, and halts. The only faults it recovers from are those of the
  self-test's probes, which provoke one fault of each kind at every boot
  and check how it comes back.
- A stack that overflows cannot be reported on the stack it happened on,
  so a handler never depends on that stack. On AArch64 the kernel proper
  runs on SP_EL0 and every exception is taken on SP_EL1, which points at a
  stack kept for the purpose. On x86_64 handlers run on the stack they
  interrupted, and the double fault that follows a failed push has a spare
  stack, named in the TSS.
- Whatever the cause, the entry code in entry.S saves every register in a
  frame and hands the frame to C, and what C leaves in the frame is what
  the interrupted code resumes with. That is how a probe is made to resume
  somewhere else, and how threads will be switched.
- An interrupt handler runs with interrupts off, never allocates memory,
  never maps any, never waits, and returns. Anything longer belongs to a
  thread. The timer is the only source so far; devices will deliver theirs
  to Lisp as events.
- The interrupt controller comes from ACPI, not from an assumed address:
  the MADT names the local APIC and the I/O APICs on x86_64, and on
  AArch64 the GIC, whose versions 2 and 3 are both driven because QEMU
  offers the first and UTM asks for the second.
- Time is a count of ticks, `TIMER_HZ` of them a second, from the local
  APIC's timer on x86_64 and the generic timer on AArch64.

## Threads (decided in M5, 2026-11-14)

- A thread is a stack and, while it is not running, the registers the
  exception entry saved for it. The processor changes threads in one
  place only, on the way out of an exception or an interrupt: the frame in
  hand is put away in the thread that was running, and the next thread's
  frame takes its place (kernel/thread.c). Being taken off the processor
  by the timer and giving it up to wait are the same mechanism; a thread
  that waits raises an exception of its own to get there. There is no
  second way of saving registers to keep in step with the first. The
  price is that a wait costs an exception.
- One processor. With interrupts off the running thread is alone, and the
  scheduler's own state is only ever touched that way. A thread looks at
  what it is about to wait for and starts waiting inside one such stretch,
  so nothing it waits for can slip in between.
- The threads that are ready take turns in the order they became ready. A
  turn ends at the next tick when another thread is waiting for one. No
  priorities. An idle thread runs when no other can, and sleeps until the
  next interrupt.
- A thread sleeps for a number of ticks, and the tick wakes it.
- Shared data sits behind a lock, and locks are for threads: one that
  finds a lock taken queues up and sleeps, and the lock is handed down the
  queue in order. An interrupt handler takes no lock, because it cannot
  wait; it may wake a thread and that is all. A lock is held briefly:
  never across a sleep, never while the thread waits for another to
  finish, never at a safe point.
- Every thread but the first has a stack of fixed size with an unmapped
  page under it, so an overflow is a fault that names the thread, not
  damage to whatever lay below. The first thread is the flow of control
  that kmain started in, on the stack in the kernel image.
- Stopping the world is by agreement. A safe point is a place where a
  thread says it can be held up: where the interpreter will know that
  everything the thread holds can be found. A thread asleep, or waiting
  for another to finish, is at one as well, and parks if it wakes while
  the world is stopped. `thread_stop_the_world` returns when every other
  thread is at a safe point; a thread that was waiting for a lock gets it
  and runs on to its next one first. This is what the collector's
  "all threads stopped" means on one processor: not that the others are
  off the processor, which they always are, but that each is somewhere
  its state can be read.
- Whoever makes a thread waits for it to finish (`thread_join`), and that
  is when its stack is given back.
- Since M7 the collector does not stop the world: one Lisp thread at a
  time has the runtime, which is all that stopping the others was for.
  The mechanism is still in kernel/thread.c, with no caller but its own
  test.

## Lisp objects, the reader and the printer (decided in M6a, 2026-11-14)

- A Lisp value is one 64-bit word, and its lowest bits say what it is
  (kernel/lisp/lisp.h). A clear lowest bit is a fixnum, the integer in the
  other 63. The lowest three bits tell a cons, a symbol, any other object
  in the heap, and an immediate apart; an immediate is a character, a
  marker, such as the one for a symbol without a value, or since 0.0.94
  a single float ("Floats", below). Type tests for the commonest things
  read no memory.
- Every object in the heap begins with a header word: its type, a byte
  for the collector, and a length. Conses have one too, which makes them
  three words where two would do. In return the heap can be walked from
  its first object to its last by anything that knows the header, and
  that is all the collector's sweep, a saved image and a census need. The
  alternative, pages that hold conses only and a table that says which,
  is more machinery for less memory, and can come later.
- The heap is the region the address space reserves for it. It fills from
  the bottom and grows a page frame at a time. Objects do not move, so a
  C pointer to one stays good, and NIL, the first object of all, has an
  address that is a constant. A frame in the heap keeps its place in the
  mapping of RAM as well: the rule that RAM is at its own address has no
  exceptions but the guard pages, and a driver can reach the frames of a
  heap object the way it reaches any others. A stray write through a
  physical address can therefore land in an object, as it can anywhere
  in RAM.
- NIL is a symbol like the others, and the empty list is the same word.
- A character is a Unicode code point, and a string holds its characters
  at 32 bits each, so that the n-th one is found at once, as Common Lisp
  expects. Text on its way in or out, the serial port and files, is
  UTF-8. The reader refuses text that is not well-formed UTF-8.
- An integer is a fixnum or, since 0.0.158, a bignum, and a ratio is two
  integers since 0.0.159. What the reader has no object for it refuses
  with an error: a float until 0.0.94, a longer integer until 0.0.158, a
  ratio until 0.0.159, and `#C` still. It does not read it as a symbol,
  because the same text must not mean one thing here and another under
  SBCL.
- Packages work as in Common Lisp: a symbol is internal or external in the
  package that holds it, and a package that uses another finds the other's
  external symbols by name. The tables are vectors in the heap, so a saved
  image holds them. `*PACKAGE*` says where names are read.
- The reader reads text that is already in memory, all of it, and never
  waits. When the text ends inside a form it says so, and whoever can get
  more of the text comes back with the form from its beginning. Reading a
  line again costs nothing that matters, and it leaves no place in the
  reader where a thread could be held up with half a list in its hands.
- The collector runs at safe points only, never inside an allocation. The
  C code of the runtime relies on it: between two safe points it keeps
  objects in local variables and nothing has to be told. The evaluator,
  which does come to safe points, keeps what it holds where the collector
  can find it (below). M6c built the collector on this and found it to
  hold.
- The printer writes an object so that the reader makes the same object of
  it, wherever there is such a text: a symbol with its package when the
  name alone would not find it, bars around a name that would not read
  back, `'x` for `(QUOTE X)`.
- Lists nest by recursion in C in both, on a thread's fixed stack, so
  there is a depth past which the reader refuses and the printer cuts
  short. The evaluator has a limit of the same kind (below).
- What the substrate itself holds on to in the Lisp world is in one
  struct, `lisp_roots`: where the collector starts, and what an image has
  to bring back.

## The evaluator (decided in M6b, 2026-11-14)

- It is an interpreter that walks the lists the reader made; there is no
  form in between. A symbol is a variable, a list is a special form, a
  macro call or a call, and anything else is its own value
  (kernel/lisp/eval.c). The special forms are a table in C. Whatever can
  be a symbol's function is one type of object, of four kinds: a function
  in C, a special operator, a closure, a macro. The two in C hold their
  place in a table, never an address.
- An environment lives in the heap: a chain of frames, each a vector,
  that hold variables, local functions, a block or a tagbody. A closure
  keeps the chain it was made in. Finding a variable walks the chain,
  which is slow and plain; a compiler will know where each one is.
- A special variable has its value in the symbol. Binding it puts the old
  value on a stack of bindings, and whatever bound it puts the value back
  on its way out. Every Lisp thread has such a stack, and the symbol holds
  the value that the running thread sees (M7, below).
- A non-local exit is not a jump. RETURN-FROM, GO, THROW and an error
  mark where control is going and return; every piece of C on the way
  sees the mark and returns in turn; the block, the tagbody or the catch
  it is meant for takes the mark off. There is no setjmp, nothing in
  assembly to keep in step on two architectures, and since the way out
  passes through every frame, each undoes what it did: bindings now,
  UNWIND-PROTECT later. The price is a look at the mark after every form.
- An error is what went wrong, in words, and unless something handles it
  (below) it goes to the top level, which prints it and reads on: `error:
  CAR wants a list, and 5 is not one`. A mistake at the prompt does not
  stop the machine.
- A form can give several values or none. C returns the first, and one
  place holds how many there are and the rest; only the forms that pass
  the values of a form inside them on keep more than one.
- The evaluator keeps what it holds on a stack of its own, the value
  stack: the arguments of a call while they are evaluated, every frame it
  makes for as long as it evaluates in it, values that wait for a body to
  finish. A C variable holds an object only from one call of the
  evaluator to the next. That is what "precise" asks of an interpreter
  written in C: at a safe point, which the evaluator comes to at every
  call and every GO, the collector finds everything in the heap, on that
  stack, on the stack of bindings and in a few words beside them, and
  never has to guess at what a C frame holds. The alternative, looking
  through the thread's own stack for words that might be objects, is
  less code here and gives up knowing.
- A macro call is expanded once. The expansion takes the call's place in
  the list that holds the call, so the next time round the evaluator
  finds the expansion; the call itself is not touched, because somebody
  else may hold it, quoted, to show it in a message. Without this every
  turn of a loop would expand its macros again, and until there is a
  compiler the interpreter runs everything. EVAL copies the form it is
  given, so that data stays what it was. Two threads can come to one
  call at once, since an expansion has safe points: the first to be done
  puts its expansion in the call's place, and the other evaluates what
  it finds there (0.0.66; until then the second took the place again,
  and the first went on in an expansion that nothing held, which the
  collector freed under it).
- The Lisp world has a thread of its own, with a megabyte of stack,
  because the evaluator calls itself in C for every form inside a form.
  It looks at how far down the stack it is, and well before the guard
  page it stops with an error, "the stack is full", like any other
  error: a function that calls itself without end is a mistake in a
  program, not a fault of the machine.
- Arithmetic gives the right number or an error. Until 0.0.158 a sum that
  left 63 bits was refused, and until 0.0.159 a division that does not
  come out even, for the reason the reader refused a ratio: the same
  text must not mean one thing here and another under SBCL. Now the one
  is a bignum and the other a ratio ("Integers of any length" and
  "Ratios", below). A sum with a float in it gives the float that SBCL's
  gives ("Floats", below).
- The same goes for the language: what the evaluator does not know it
  refuses, with an error that says so, where taking it for something
  else would change what a program means. A `declare` where a form has
  to be is one. A LOOP through the symbols of a package was another
  until 0.0.192.
  `(declare (special ...))` and `&environment` were two until 0.0.157
  ("Environments and special declarations", below).
- The language is in two parts. In C is what has to be, the special
  forms and the functions that reach inside an object, and what the rest
  is built from. The rest is Lisp, lisp/boot.lisp: the macros, the
  functions on lists, SETF, DEFSTRUCT, DEFPACKAGE. The kernel loads it
  before anything else and stops if it cannot. What C defines is external
  in COMMON-LISP, boot.lisp is read in COMMON-LISP and exports what it
  defines, and a name that begins with % is the implementation's own and
  stays internal there.

## The collector and conditions (decided in M6c, 2026-11-15)

- The collector marks and sweeps (kernel/lisp/heap.c). It starts from
  what the substrate holds, `lisp_roots`, and from what the evaluator
  holds: its value stack, the special variables that are bound, the
  values of the last form, the exit under way. It follows every value to
  the object it points at, and what it has not reached by the end is
  free. It is precise. Every word after the header of an object is a
  value, except in a string, which has none, so the collector never
  guesses and never keeps an object by mistake. Objects do not move.
- It runs when the evaluator, at a safe point, finds that as much has
  been made since the last collection as was in use after it. Making an
  object never collects. That is the bet M6a made, and it held: the
  reader, the printer, the packages and the functions in C went under
  the collector as they were, and the evaluator needed three changes, to
  hold a function while it is called, a list while it is taken apart,
  and the words that outlive an exit.
- The price is that memory can run out between two safe points while the
  heap is full of what nobody needs. So the evaluator stops a computation
  early: when a collection leaves less than a sixteenth of the machine's
  memory, the safe point ends in an error, STORAGE-CONDITION, and what is
  left is for the C code that cannot stop halfway. Whatever makes an
  object as large as a program asks for looks first and refuses in the
  same way. Running out for good is still a panic.
- Free memory stays in the heap as free blocks, each with a header like
  an object's, so the heap can still be walked from end to end. A new
  object goes into a block of its length, or into part of a longer one,
  and past the end of the heap only when no block will do. The heap ends
  where its last object does, and gives the page frames beyond that
  back.
- An object that was freed while something still held it must not go
  unnoticed. Freed memory is filled with a value that is the address of
  nothing: following it is a fault, the collector refuses to follow it,
  and the allocator refuses a free block that somebody has written to.
  And there is a way to ask for a collection at every safe point, under
  which nothing that the evaluator fails to hold survives its next call;
  `make test` boots once like that.
- An error is a condition: an object with a type, what it says to a
  person, and slots. A type is a name with parents, which
  DEFINE-CONDITION records in Lisp; all the substrate asks is whether
  one type is another's descendant. The substrate's own errors have
  Common Lisp's types where a program would tell them apart, and are
  plain ERRORs otherwise.
- HANDLER-CASE handled conditions, and nothing else did until 0.0.112.
  Signalling a condition looks for the innermost clause that names its
  type and leaves for it, the way a THROW leaves for its CATCH; no
  handler ran in the middle of the form that signalled. HANDLER-BIND and
  the restarts were left for the day of a debugger, and came before it,
  since programs and the ANSI tests are written with them ("Handlers
  that are called", below). UNWIND-PROTECT is on the way out like every
  other form, and evaluates its cleanup whichever exit is passing.
- What a condition says is a string, put together when the condition is
  made. A report function would write to a stream, which there was none
  of when this was decided, and DEFINE-CONDITION refused one until
  0.0.77. It takes `:report` now, and what the report says is still made
  when the condition is made ("Objects", below).
- A stack or a heap that is full is not an error in Common Lisp's
  sense, and neither is Ctrl-C: `(handler-case ... (error ...))` and
  IGNORE-ERRORS let them pass, as they do under SBCL, and a clause for
  STORAGE-CONDITION or SERIOUS-CONDITION takes them.
- Ctrl-C stops a computation where it can be stopped cleanly, at the
  evaluator's next safe point, as a condition that unwinds like any
  other, CLARA:KEYBOARD-INTERRUPT. The timer's tick takes in what is
  typed on the serial port, so that it is seen while the evaluator is
  busy.
- A thread that stands at a safe point holds no lock, because the thread
  that stopped the world may want any of them. That was a rule in
  comments; now a thread counts the locks it holds, and sleeping,
  joining or coming to a safe point with one is a panic.

## Lisp in the driver's seat (decided in M7, 2026-11-15)

- A Lisp thread is a thread of the substrate that evaluates
  (kernel/lisp/thread.c). It has a megabyte of stack for the evaluator's
  calls of itself, and the evaluator's two stacks to itself: its values,
  and its bindings of the special variables.
- One Lisp thread at a time has the runtime: the heap, the packages, the
  evaluator's own variables. It keeps it from one safe point to the next,
  and gives it up there when a tick has gone by and another thread wants
  it, or when it has to wait. So the C of the runtime is what it was with
  one thread: nothing in it takes a lock, and between two safe points
  nobody else is in the heap. It also follows that the collector, which
  runs in the thread that has the runtime, finds every other Lisp thread
  at a safe point without stopping anybody. The alternative, a lock on
  the heap and one on every table, with threads that can lose the
  processor in the middle of the runtime, is the larger half of a
  runtime for several processors, and this kernel runs on one. The price:
  a function in C that takes long holds every Lisp thread up, and a
  second processor would be of no use to Lisp. The substrate goes on
  taking the processor away at every tick; what it gives it to meanwhile
  is a thread that does not evaluate.
- A function in C that takes long because it has megabytes to go through
  goes through them in pieces, and between two pieces it looks whether
  anything waits, the way the evaluator does, and comes to a safe point
  when something does (issue #89, 2026-11-29; kernel/lisp/unsafe.c). It
  is the sum of memory, 64 KiB at a time, and the copy and the fill of
  it, a megabyte at a time: the three whose length is the caller's to
  say. What they work on is memory by its address, so there is no object
  for a collection to take from under them. The sum of 64 MiB kept every
  other thread waiting for a tenth of a second before, which a sound
  card that plays by the clock made heard as a gap; now a thread that
  wakes every hundredth of a second has every one of its turns
  meanwhile. Writing the sound further ahead would have hidden the same
  wait at the price of a sound that begins later, and for one thread
  only. Issue #350 has the steps that still keep every thread waiting.
- A special variable keeps its value in the symbol, and what the symbol
  holds is what the running thread sees. When a thread makes way, its
  bindings are undone, the newest first, and when it comes back they are
  done again: a binding travels with its thread. A thread that has bound
  nothing sees the value that was there before anybody did, so a new
  thread starts with those and not with its maker's bindings, as under
  SBCL.
- Waiting is one mechanism in the substrate: a thread sleeps until
  another thread or an interrupt handler says that there is something
  for it to look at, or until a time has passed, and then it looks
  (`thread_wait`, `thread_wake`). A wake that comes before the wait is
  remembered, so a thread can put itself on record with what it waits for
  and then wait, with nothing held in between. Locks, events,
  `join-thread` and `sleep` are built on that in thread.c: a thread that
  waits gives the runtime up first.
- An interrupt reaches Lisp as an event. A handler cannot run Lisp and
  does not have to: it signals the event of its source, and the driver
  is a thread that waits for it. An event counts what a program signals;
  an interrupt that arrives while the last one has not been waited for
  is not counted again, as with an interrupt line.
- Nobody has to wait for a thread. When its function returns, when a
  condition comes out of it that nothing handled, or when it has been
  told to stop, what became of it stays in the object that Lisp holds,
  and a thread of the substrate's that does nothing else gives its
  memory back. Stopping a thread is asked of it, and done by it: at its
  next safe point, or out of the wait it is in, it leaves by way of
  every UNWIND-PROTECT, and no handler sees it go, because it is no
  condition. It is not stopped in the middle of the cleanup of an
  UNWIND-PROTECT, nor interrupted there: the cleanup runs to its end
  first, since what it is there to give back, a lock for one, would
  otherwise stay taken (found in M12, when Ctrl-C began to reach threads
  that hold locks).
- What the substrate offers that Common Lisp has no name for is in two
  packages. CLARA has the threads, locks and events, under the names
  that Bordeaux Threads made usual, a way to make a stream, and the
  condition that Ctrl-C is. CLARA.UNSAFE has what only a driver should
  touch (unsafe.c): memory by its address, the I/O ports of the machine
  that has them, page frames to share with a device, the events of the
  interrupts, and what the firmware said about the screen and the serial
  port. That is the one place where Lisp can make a pointer of an
  integer, so who uses it can be found by its name. It catches one
  mistake, an address where nothing is mapped; any other is a mistake in
  the kernel.
- A stream is two functions: one that is given a string to write, and
  one that gives the next line that was read. The printer, which is C,
  makes strings, and everything that writes is Lisp that hands one to a
  stream (lisp/boot.lisp). Generic functions would be the Common Lisp
  way, and there were none when this was decided; they are there since
  M20 ("Objects", below), and a stream is still two functions.
- There are two consoles. The substrate's (console.c, fbcon.c) prints the
  boot report, before there is a Lisp, and the kernel's last words, when
  there may be none left. The world's is Lisp (lisp/console.lisp), and a
  driver in the full sense: it sends each byte to the UART itself,
  through I/O ports on one machine and through memory on the other, and
  draws each character on the framebuffer from the font, which is Lisp
  data. The two draw the same cells, neither remembers what the screen
  shows, and both scroll by moving the pixels up, so all they hand each
  other is where the next character goes. A fault report takes the
  screen without asking, and clears it.
- Input stays half in the substrate. The timer's interrupt takes in the
  bytes that have arrived on the serial port, because Ctrl-C has to be
  seen while Lisp is busy, and signals an event; the console in Lisp
  waits for it, puts the line together and echoes it. While a line is
  being read, Ctrl-C is a byte like the others, which gives the line up;
  at any other time it stops what the thread is computing.
- The listener is Lisp (lisp/listener.lisp): it reads lines from
  `*standard-input*`, hands them to the reader until they hold a form,
  evaluates, and prints. The substrate starts it, and starts it again
  should a condition come all the way out of it.
- The files in lisp/ are developed and tested under SBCL as well.
  lisp/host/clara.lisp stands in for the substrate there: CLARA is made
  of SBCL's threads and Gray streams, and CLARA.UNSAFE is a machine that
  is a vector, with devices that are functions put at an address. The
  tests in lisp/host/tests.lisp load the same files and look at every
  byte the console sends, every pixel it draws and every key it is
  typed, which a boot cannot do. They also hold the names on both sides
  against each other: what boot.lisp exports from COMMON-LISP has to be
  Common Lisp's, and what the substrate has in CLARA and CLARA.UNSAFE has
  to have its stand-in. What they cannot say is whether the interpreter
  runs the files: that is what the boots are for.

## Devices (decided in M8, 2026-11-16)

- Devices are found, not assumed. The firmware's MCFG table says where
  the configuration space of the PCI devices is in memory, and Lisp reads
  it from there (lisp/pci.lisp): what is on the first bus, and what is
  behind every bridge. The firmware has been there before and has given
  each device addresses for its registers; they are taken as they are.
- A driver is Lisp, all of it, and the substrate gives it four things
  through CLARA.UNSAFE: where the configuration space is; a device's
  registers as memory, mapped at their own address like everything else;
  page frames whose address is their physical address, for what driver
  and device share; and an interrupt as an event to wait for.
- A device interrupts by sending a message: it writes a number to an
  address, and the interrupt controller makes an interrupt of the write
  (MSI-X, and since M21c the older MSI for a device that has no table of
  messages). It never does so by a line. Which line of which controller a
  device is wired to is written in the DSDT, in ACPI's bytecode, and an
  interpreter for that is a larger thing than everything here that takes
  messages; a message needs no wiring to be known. The price is paid on
  AArch64, where what takes a message is one of two things, a GICv2m
  frame or the interrupt translation service with its tables and its
  queue of commands, and the kernel has to drive both: QEMU has the one
  under Apple's hypervisor and with GIC version 2, and the other when it
  emulates version 3. On x86_64 it is the local APIC, and nothing needs
  setting up. A device that cannot send messages cannot interrupt.
- The substrate keeps a table of the interrupts it has handed out
  (kernel/interrupt.c), and all a handler does is signal the event of its
  source. The driver is a thread that waits for the event, which is what
  M7 decided for every interrupt that reaches Lisp.
- Virtio is the family of devices with drivers (lisp/virtio.lisp):
  version 1 of it, over PCI, with queues of the plain kind and nothing
  that a device merely offers. One file has what every virtio device has
  in common, the opening moves and the queues, and a file for each kind
  of device has the rest. (It was the one family until M21, which added
  what UTM gives a machine in its place: a USB controller with a
  keyboard and pointers, and Intel's sound card, each below. Since then
  a disk can be one of USB as well.)
- A keyboard's driver turns keys into characters and hands them to the
  console, where they are read along with what the serial port brings. A
  key that types no character, an arrow or a function key, is handed on as
  well, as a code past the last that a character can have, and a key that
  is typed with Alt held has a number added to its code: one stream of
  integers serves a line at a prompt, which passes over what is no
  character, and an editor, which does not.
  Mice and tablets move one pointer, whose place is kept for whoever
  asks. Both can be sent to a function in place of that, a call for every
  character and for every change of the pointer, which is how the window
  manager has them. Each device has a thread of its own.
- A driver is tested twice. Under SBCL, against a device that the tests
  make up, registers, queues and messages and all, which is where its
  logic is looked at closely; and by booting, where `make test` types on
  QEMU's keyboard and moves its mouse, which says that the real device,
  the interrupt controller and the interpreter agree with the tests.

## Disks and files (decided in M9, 2026-11-17)

- A disk, to its driver, is a row of sectors and nothing else
  (lisp/disk.lisp, on virtio like the keyboard's, and since 0.0.85 on
  USB as well: "The Universal Serial Bus", below). A request names the
  sectors and the memory, and the thread that makes it waits for the
  device's interrupt with the disk's lock in its hands, so one request is
  under way at a time. Queues of requests, and anything held back in
  memory, can come when something is slow for the want of them.
- What a disk reads and writes is page frames, not objects. The device
  goes by physical addresses, and the heap is somewhere else. A file
  system looks at what was read where it lies, a byte or a word at an
  address, as the other drivers look at their devices' memory, and Lisp
  gets what a file holds in one piece: its text as a string, or the page
  frames themselves for whoever can use those. The other way is the same:
  a text is written out into page frames, and those become a file. There
  is no vector of bytes yet for anything between the two.
- The first file system is FAT, because that is what the firmware boots
  from: the volume that the kernel came from is there to be read without
  another format having to be made up, on the tests' machines and in UTM
  alike. And it is there to be written to, which is what an image needs:
  a file that the firmware finds at the next boot.
- A file is written whole, and in an order: its bytes into clusters that
  are free, then the table that makes those clusters a file, in every
  copy of it, and last the entry in a directory that says where the file
  begins and how long it is. A machine that stops at any moment of that
  leaves clusters that belong to nobody, which a program that mends
  volumes gives back, and never a name that leads to what is not a file.
  A file that takes the place of another keeps the other's entry, and the
  other is whole until that entry changes. Nothing is written in the
  middle of a file, and what a program writes to a stream is kept until
  the stream is closed. There is no clock, so a file has no date but the
  first that the format knows.
- A file that a stream adds to is not written whole since 0.0.349. The
  new bytes go behind the file, in the same order: the bytes, then the
  table, then the entry (`add-to-file`; "Files that grow", below).
- Volumes are found by looking: a disk that is one volume from its first
  sector on, the partitions of a table in that sector, the partitions of
  a GUID partition table. Which of the three kinds of FAT a volume is
  follows from how many clusters it has, as its specification says, and
  from nothing that the volume says of itself. Names are looked up on the
  first that was found, the one the machine was started from, until
  `clara.fat:*volume*` is given another, and since 0.0.61 a name can say
  for itself which volume it means (below, under volumes): a second disk
  is how a user's
  files outlive the system's disk, which is made again for every newer
  system. The volumes are found again at every start, and a name is looked
  up on one of those and on nothing else: a volume that a saved world
  still holds from an earlier start knows a disk and a page frame that are
  no longer its own.
- A file is named by a string: the directories that lead to it from the
  root and then its own name, with a slash before each. There are no
  pathnames. Common Lisp's are a small language of their own, and what
  they are for, a name that means the same on every file system, is
  nothing this system needs while it has one. Letters match whatever
  their case, as FAT has it.
- The language's own functions for files, OPEN, LOAD, PROBE-FILE,
  DIRECTORY and DELETE-FILE, are in lisp/boot.lisp and know nothing of
  disks. A file system is four functions that it hands over when it has
  started (`clara:provide-files`): one that gives the text of the file of
  a name, one that gives the names in a directory, one that makes a file
  of bytes in memory, and one that deletes a file. That is the shape a
  stream has, for the same reason: there were no generic functions. A
  program written with those five runs under SBCL on the host's files.
- LOAD takes a file from the disk when the file system has one of that
  name, and otherwise from the files that the boot handoff read. Those
  stay: the world is loaded from them before there is any driver, and a
  machine whose disk has no driver here still starts. An image takes
  their place as what a world is made of, and they are read all the same,
  for the boot at which an image is refused.
- The disk driver and the file system are tested three times over. Under
  SBCL, on disks that the tests make up, which look at how they are
  asked, and on volumes that the tests lay out by the specification, of
  every kind, in pieces and back to front; a volume that was written to
  is looked at there by a checker of the tests' own, which reads its
  bytes without the file system, also after a disk that stopped at each
  request of a write in turn. By booting, on disks that tools/mkdisk.py
  makes, of the three kinds: the firmware reads what the kernel wrote,
  since it boots from it again, and after every boot the host's own
  program for mending FAT volumes has to find nothing to mend, which is a
  second opinion and a third. And by hand on volumes that macOS made,
  where its own driver reads the files back.

## Images (decided in M10, 2026-11-17)

- A world is saved by writing its heap out. Everything that is defined is
  an object in the heap, the heap is at the same addresses on every
  machine and every boot, and nothing in it is an address of the kernel's
  own: so the file is the heap word for word, with the substrate's hold
  on it, `lisp_roots`, and a few words that say what it is
  (kernel/lisp/image.c). Nothing is moved and nothing translated, on the
  way out or on the way in.
- An image is made at one moment: by a function in C that comes to no
  safe point, so that no other thread has the runtime while the heap is
  copied into page frames. Writing those to a file is Lisp's part, by way
  of the file system, like any other file (`clara:save-image`). The file
  is `\clara\clara.image` on the boot volume, and the boot handoff reads
  it with the other files there, before the kernel has a driver for
  anything.
- The machine is not in the image. A thread is a stack of calls in the
  kernel's code, which lies somewhere else at every boot and in every
  build, so no thread comes back, the one that saved included: saving is
  not a place that a world wakes up in. It begins again where a new world
  does, with the console, the drivers and the file system started afresh
  and the listener at its prompt, and with the window manager started
  again if it was running; what a driver knew of its device was true of
  another boot. So the same lines of C start a world that was
  loaded from the files and one that came as an image. The alternative, a
  world that goes on in the middle of what it was doing, needs the
  evaluator's own state in the heap, which an interpreter that calls
  itself in C does not have.
- What comes back of the threads, the locks and the events is the
  objects, without what they were to the substrate: a thread that ran was
  stopped when its machine was, a lock is free, and nobody waits for
  anything.
- A special variable comes back with the value it has outside every
  binding. Its value is in the symbol, and what is there while a thread
  runs is that thread's view: so for as long as the heap is copied the
  bindings of the thread that saves are undone, as they are whenever a
  thread makes way for another.
- A world is started by the system that saved it, and by no other (since
  M15a; until then an image outlived the kernel that saved it). A world
  holds the system's own Lisp as it was when the world was made: the
  console, the file system, the window manager. A newer kernel that went
  on in it would run under the older system's Lisp, with whatever the two
  no longer agree on, and nobody would have asked for that. So an image
  has its system's name in it, and a kernel of another system makes a
  world of its own files (Upgrades, below). A function in C is still in
  the heap as its place in a table and found again by its name, which is
  what lets a row be put anywhere in a table without a new format.
- An image is refused, with the reason in the boot report, and the world
  is made from the files as on a machine without one: when the file is
  not whole, by its length or by its checksum, which is taken of the heap
  where it lies after the copy; when it was saved on the other
  architecture, since what is defined in a world depends on the machine;
  when its objects are not laid out as this kernel has them, which is a
  number in image.c that a change to lisp.h has to raise; when it has
  a function in C that this kernel has not; and when another system saved
  it. The files are read at every boot for that reason, and stay in
  memory as before. An image that was started and did not come to its
  prompt is not started a second time: the handoff does not read it
  (Upgrades, below).
- A world that came as an image is not tested by the kernel. The tests
  of the reader, the collector and the evaluator are for a world that
  this boot has made, and somebody else's world is not the place to try
  what a new one has to be like. The first thing done in it is a
  collection: that frees what the threads held that are gone, and finds
  the free blocks of the heap, which are in no list in a file.
- Room for a world (issue #140, 0.0.55, 2026-11-24). A file is written
  beside the one that it replaces, which is what keeps a volume from ever
  holding half a file, so a world that is saved needs its own size free a
  second time. A world is the one file that can be too large for that: it
  is as large as the heap has become, and a world that is worked in is
  not small (one came to 15 MiB in three hours, on a disk that had 14 for
  the second copy). And it is the one file that a machine cannot go on
  without writing: shutting down, starting again and taking a newer
  system all save first, so a machine whose world could not be saved a
  second time could not be stopped either, short of saying `:save nil`.
  So a world goes one of two ways (`put-file` in lisp/fat.lisp). With
  room for both it is written like every file. Without, the older world
  is taken away first and the newer one is written where it was, and a
  machine that stops between the two has no saved world: it starts from
  its files and from what /home holds as text, which is what that text
  is kept for. Only a world goes first; any other file is written
  beside the one before it or not at all. When a world has no room even
  so, nothing is touched, the error says how much the world takes and
  how much the disk has, and a machine that was asked to stop says how
  that is done without saving (`finish` in lisp/system.lisp). The other
  half is the disk. tools/run.sh makes a machine's disk of 1024 MiB
  (`SIZE=`), and no longer of 35: the heap is copied into page frames of
  its own before it is written, so a world is at most half of a
  machine's memory, and such a disk holds the largest world of a machine
  of 512 MiB twice, with the user's files beside it. Most of that disk is
  nothing, which the file on the host does not hold. A disk that is
  smaller, as every disk was until then, is made again that large the
  next time the machine is run: tools/mkdisk.py `--grow` reads every
  file of the old volume, lays them out on a new one, reads that back
  and holds it against the old one, and tools/run.sh keeps the old disk
  under another name. The disks that the tests boot from stay as small
  as they were, where a volume that is full is quickly made.
- Images are tested by booting twice. Each machine of `make test` ends
  its first session by saving the world to the disk it booted from, with
  a lock held, a thread waiting and names read in a package that uses no
  other; the second boot starts from a copy of that disk, has to say that
  its heap is an image, and answers for what the first one defined
  (tools/resumed.txt), the evaluator's whole self-test among it. One more
  machine boots from such a disk with a byte of the image changed, and
  has to refuse it.

## Drawing (decided in M11, 2026-11-17)

- Whatever is drawn is drawn on a surface: a rectangle of pixels in
  memory, 32 bits to the pixel (lisp/draw.lisp). The screen is one, whose
  memory is the framebuffer, and a program makes others. There is one way
  of drawing, whatever it is drawn on.
- A surface's pixels are page frames, not an object in the heap. The
  language has no vector of anything but Lisp values, a collector that
  walked megabytes of pixels at every collection would find nothing in
  them, and a saved world would carry every picture that was ever drawn.
  The price is the one that a driver's memory has: the collector does not
  give page frames back, so a surface is freed by whoever made it, and a
  world that is saved keeps its surfaces without their pixels. A surface
  that came back with a world is refused when something draws on it, since
  its address is somebody else's memory by then: each holds the machine it
  was made on, and that is made anew at every boot.
- Every surface has its pixels the way the screen has them, red, green and
  blue in the bits that the firmware said, so that copying to the screen
  is copying and nothing else. A colour is made a pixel once, when it is
  named, and what draws takes pixels.
- The substrate writes the pixels and Lisp says which. The interpreter,
  going from pixel to pixel, takes 80 ms over a screen of 800 by 600 where
  the processor is the host's own and more than a second where it is
  emulated; the substrate fills such a screen and copies it in a third of a
  millisecond. So three functions of CLARA.UNSAFE do a rectangle to the
  call: one fills it, one copies it, in the order that is right when the
  two lie over each other, and one makes pixels of a bitmap of one bit to
  the pixel, which is a glyph. What is left is the rasterizer, and all of
  it is Lisp: what a surface has of a rectangle, where a string's
  characters go and which of them show, what has changed.
- Everything is cut to what can be drawn on: the surface, and within it
  the part that drawing is kept to for the time being. A rectangle that
  lies half outside is drawn half, and one that lies outside is not an
  error; a function that draws says whether it drew anything. Whoever
  draws need not know where the edges are, which is what a window will
  want of what is drawn in it.
- A surface remembers what was drawn on it, its damage, as a few
  rectangles, and showing a surface copies those to the screen and
  forgets them. That is the whole of double buffering here: a picture is
  put together out of sight, on a surface that is not the screen, and what
  reaches the screen is what has changed, when it is whole. The
  rectangles are kept few by joining them, two that make one rectangle
  between them and, past a handful, all of them into the one around them:
  what is copied may be more than changed and is never less.
- The console is not drawn with any of this. It has the screen, as it had,
  draws its own cells and moves the pixels up when a line is full,
  whatever those pixels show: a picture on the screen scrolls away with
  the text around it. The console is the first thing that works and the
  last that should stop, and it pays some forty calls of the evaluator for
  a character as it is. The window manager takes the screen from it, and
  a console in a window draws the way everything else does ("Windows").
- The text that can be drawn is the console's font, in its one size. There
  are no lines but those along a row or a column, which are rectangles, no
  curves, no scaling, and nothing between a pixel that is drawn and one
  that is not. Each waits for the first thing that needs it. (Text was
  the first: "Fonts of outlines" has letters at any size, and with them a
  pixel that takes a part of a colour.)
- It is tested where it can be seen. Under SBCL the tests draw on surfaces
  of a machine that is made up and look at every pixel, against what the
  pixel should be by a rule that the tests write down themselves:
  rectangles, outlines, bitmaps, text and copies at every place on a
  surface and around it. The three functions in C are tried by the
  kernel's own self-test at every boot. And each machine of `make test`
  draws a picture on its screen, reads pixels of the screen back, and
  draws it again from the world that it saved, which is the picture on the
  website.

## Windows (decided in M12, 2026-11-18)

- A window is a surface and a place. Its program draws on the surface,
  which is the inside of the window, and says when it has; the window
  manager (lisp/windows.lisp) draws the frame around it, and knows where
  it lies and what lies over it. So a program draws in a window the way it
  draws anywhere, and never learns how much of it can be seen.
- Nothing draws on the screen. What the screen is to show is put together
  on a surface of the screen's size, out of sight, from the lowest layer
  to the topmost: the desk and the launcher's bar, the windows, the
  launcher's list, the pointer. Whatever changes says which rectangle of
  the screen it changed; those rectangles are put together again, and
  then copied to the screen. The price is the memory of a second screen
  and a copy. What it buys: nothing is seen half drawn, a window that is
  moved needs no help from its program, and the pointer needs no memory of
  what is under it, being the last thing that is painted. The topmost
  window whose inside takes in a whole rectangle hides the rest, so text
  that is printed in the window on top costs one copy, however many
  windows there are.
- The focus is the top. The window on top is the one that the keys go to,
  and a click brings a window there. One order is easier to hold in the
  head than two, and nothing yet needs a window that is typed in while
  another lies over it.
- Input comes to the window manager as calls, in the thread of the device.
  The driver of the keyboards calls a function for every character, and
  the driver of the pointers one for every change (lisp/input.lisp), each
  in the order in which its device said them: no press is lost between two
  looks at the pointer, and nothing waits for a thread of the window
  manager's, which has none. A window is told the same way: a key, a
  button on its inside, a click on its close box are functions that it was
  opened with, called in that thread, and they hand on what they are told
  to the window's own.
- A window belongs to the thread that opened it. Its pixels are page
  frames, which the substrate writes to without asking whose they are, so
  a surface must not be freed while somebody draws on it: the thread that
  draws is the one that closes, and anybody else may only when that thread
  is no more. The window manager reads a window's surface and never
  writes to it. Everything else, the windows there are, their order, the
  surface that the screen is put together on, is touched with one lock
  held, by whichever thread it is.
- An application is a name and a function, and running it is a thread
  that calls the function. The launcher lists the names. Whatever windows
  the thread has open when the function is done, or when the thread is
  stopped, are closed on its way out, so stopping the thread is how an
  application is ended, by its close box or by anybody. Applications are
  threads in the one world, with what protects any part of it from
  another: the language.
- The launcher's list is in the order in which its names were defined,
  until a line is moved (Julio's issue #42, 0.0.51): `move-up` and
  `move-down` take a line one place, among the lines of its kind, so the
  applications stay over the line across the list and the commands under
  it. One place at a time is all there is: an order is a matter of a
  dozen names, and two functions that answer with what they made of the
  list are easier to hold in the head than a way of writing an order
  down. Moving a line changes the list and nothing else. What the window
  manager launches as it starts was the first of the list while the list
  had one order, and is the application that was defined first, which
  each has a number for: a machine whose list was put in another order
  still starts with somewhere to type. The order is the user's once a
  line was moved, and not before. It is saved with the world like
  anything else, and a world that leaves for a newer system says it in
  its account (below, under a world made again). It is not text: a
  definition is written down because it says what a name is, and a move
  says where a line went from where it stood, which means nothing in a
  world that has its names in another order.
- The listener in a window is the console's listener with other streams.
  A terminal (lisp/terminal.lisp) is a window with a grid of cells and a
  stream, and puts its lines together with the console's own function for
  that. Each listener has a thread and a package to be in, and they share
  everything else, which is what one world means: what is defined in a
  window is defined at the serial port. As an application it is the REPL
  (`clara.terminal:repl`), which is what the launcher's list, the window's
  title and its thread say; it was the Listener until 0.0.49 (Julio's
  issue #40). The listener is still the name of what reads, evaluates and
  prints, at the serial port and in every such window
  (lisp/listener.lisp).
- Ctrl-C is for a thread. The serial port's goes to the thread that reads
  from the console, as it did. The keyboard's goes to the window that has
  the focus, whose terminal stops the thread that reads from it, by a
  function of the substrate that does to any thread what the serial port's
  Ctrl-C does to the first (CLARA:INTERRUPT-THREAD).
- The console keeps the serial port. When the window manager starts, the
  console lends it the screen and goes on without one, with its listener:
  that is how the tests type, and how a machine without a keyboard is
  reached. The substrate's console still takes the screen for a fault
  report, without asking.
- A world that was saved with the window manager running starts in it.
  Whether it ran is a variable of the world's, and the window manager's
  own function looks at it when the substrate calls it at every boot
  (RESUME): what it knew of windows and pixels is forgotten, the pixels
  and the threads having stayed behind, and it starts afresh, with one
  REPL. A world that is made from the files starts at the console, and
  the window manager is started from there.
- A terminal keeps what its rows say (Julio's issue #46, 0.0.56: "Let
  the REPL scroll up, infinitely preferably"). Until then it knew nothing
  of what it had drawn, like the console, and a row that moved out at the
  top was gone. The row that is being written is a string now, a row
  that is finished joins a ring of strings, and the window can show any
  of them: Page Up and Page Down. What is kept is rows as they were
  drawn, and not lines as they were written: a long line is as many rows
  as it took, and going back is drawing strings that are there. Until
  0.0.88 a window had one width for as long as it was open, and nothing
  was ever laid out again. The rows say where a line went on since 0.0.58,
  for what is copied of them (below, under highlighting), and that is
  what lets a window have another width since: the lines are put together
  again from the rows, and laid out anew (below, under minimizing,
  maximizing and other sizes).
- The rows are in the heap. The collector frees them with the terminal,
  whichever way the window went, where page frames would have to be
  given back by hand, as a surface's are, by everything that can close a
  window. The price is that all the rows there are means the heap: a
  loop that prints without end was harmless until somebody typed Ctrl-C,
  and with every row kept it fills the heap. On a machine of 128 MiB
  that took 227124 lines of 81 characters, about a minute, and from then
  on the prompt at the serial port answered `the heap is full` to every
  form, the one that would have cleared the window among them, until the
  window was closed by its box. So a terminal keeps a number of rows
  beyond its window,
  `clara.terminal:*rows-kept*`, and the number is 100000 unless somebody
  says another; NIL is all of them, for whoever takes that price. With
  the number the same machine wrote 400000 such lines and answered as
  before. A window that has had 100000 rows of thirty characters holds
  13 MiB of them, and the heap is 33 MiB long where it was 5, since the
  collector lets as much be made as is in use before it looks again. A
  world that is saved then has the rows of its open windows in it, like
  everything else in the heap: 34.0 MiB where it was 6.9. And it is 32.3
  MiB with the window closed again, an image being the heap as far as
  its last object.
- The two keys are heard where they arrive, in the thread of the
  keyboard, which draws the rows: the one thing that a window is told
  and that is not handed on to the window's own thread. That thread is
  the one that computes, and the rows are wanted while it does. The
  drawing has the lock that every writer has, so it comes between two
  strings. While the window shows rows from further back, a writer draws
  nothing: it finishes rows, and the window's place goes back by one with
  each, so the window goes on showing what it showed, until the oldest of
  those rows is no longer kept. Any other key shows the last rows first,
  since that is where what it types is echoed.
- The window manager has one key of its own, Tab with Alt held, which
  brings the lowest window to the top and so each in turn, of the windows
  that are on the screen. Every other key is the focused window's, as it
  comes.
- It is tested where it can be seen. Under SBCL the tests have a rule of
  their own for what every pixel of the screen should be, from the windows
  there are and where they lie, and hold the whole screen against it after
  everything that is done, some two hundred times, most of them in an
  order that is drawn at random. The boots type on QEMU's keyboard into a
  window, take a window by its title with QEMU's mouse, launch from the
  list, close by the box, save the world, and start again in it.

## Applications (decided in M13, 2026-11-18)

- An application that comes with the system is a file, and not part of
  the world. The kernel loads the console, the drivers, the file system and
  the window manager as it starts, and leaves the editor, Emma, and the
  file browser, Jaid, on the boot volume. The launcher knows each by a name and the
  name of its file, and loads the file when the application is first
  launched, in the thread that is to run it. So the world that starts is no
  larger for the applications it could run, an application can be changed
  while everything else goes on, and the first two are made the way that a
  third will be: nothing about them is the kernel's to know.
- The file says what it is. Its last form defines the application, under
  the name that the launcher has for it, the way lisp/terminal.lisp does
  for the REPL. What a launcher would otherwise have to be told, which
  function to call, is then in one place, the file.
- Unloading is deleting packages. An application's file makes a package
  for what it defines, and the launcher notes which packages were not there
  before it loaded the file. To unload the application is to stop its
  threads, which closes its windows, and to delete those packages: nothing
  finds its functions by name any more, and the collector takes them when
  the last thread that was running one has gone. That is all the unloading
  a single heap needs, and all it can have: what something else still
  holds, stays.
- An application runs on what the language has. The editor reads and
  writes files with OPEN, and the browser lists a directory with DIRECTORY:
  neither knows of disks or of FAT. The price is what the language does not
  say, the size of a file for one, which the browser therefore does not
  show. Where the browser needed what Common Lisp has no word for, which
  volumes there are and a file like another, the language was given the
  word, and not the browser the file system (below, under volumes).
- A program takes what happens to its window in its own thread. The window
  manager's three functions for a key, a button and the close box are
  called in the thread of the device, where nothing may draw; a window that
  is opened to keep them queues what it is told, and its program asks for
  the next when it is ready (`next-event`). An application is then a loop:
  wait, change what it holds, draw. The terminal did by hand what this
  gives every window.
- One application starts another by its name, with arguments. The browser
  opens a file by launching the editor with the file's name, and holds no
  symbol of the editor's: either can be unloaded, or be another program
  altogether under the same name, without the other knowing.
- The editor is Emma. That is the application's name, in the launcher's
  list and for its threads, and its file and its package go by it,
  lisp/emma.lisp and CLARA.EMMA, the way the file and the package of an
  application that a user writes go by that application's name (Julio's
  issue #41; it was the Editor, lisp/editor.lisp and CLARA.EDITOR, until
  0.0.50). What it is, is still an editor, which is what these notes and
  the names inside its file go on calling it. Its window is titled `Emma`
  while the text has no file, and `Emma - ` and the file's name from then
  on (Julio, as it was being renamed: "in the window title, i would like
  it to say `Emma - <name of open file>`"); before that the title was the
  file's name alone.
- The file browser is Jaid, by the same rule (Julio's issue #45; it was
  Files, lisp/files.lisp and CLARA.FILES, until 0.0.54): its file and its
  package are lisp/jaid.lisp and CLARA.JAID, and its window is titled
  `Jaid - ` and the directory that it lists, the way Emma's names its
  file, where the title was `Files in ` and the directory. What it is, is
  still a browser of files, which is what these notes and the names
  inside its file go on calling it.
- An old name of an application is kept for one thing, the order of the
  launcher's list. A world that leaves for a newer system writes that
  order into its account once its user has moved a line, in the names
  that it knows, and the newer system may know the application by
  another. So the window manager has a list of the names that the
  system's applications had before, each with the one that it has now,
  and reads `Files` in such an account as Jaid: the browser stands where
  its user put it, whatever it is called by then. A world that has an
  application of the old name, one of the user's own, means that one.
  Nothing else answers to an old name. LAUNCH says that there is no such
  application and which ones there are, and a file of the user's that
  launches the browser by its old name is the user's to change: an old
  name that went on working would be a second name for good.
- The editor's text is its lines, around the cursor. The lines above the
  cursor's are a list, the nearest first, the line itself is a string, and
  the lines below are a list in order. Whatever is typed is done at the
  cursor, so a character makes a new string of one line, and a new line, or
  a line that goes, is a cons, however long the text is. A vector of lines
  would be copied at every Enter, by an interpreter; a single string would
  be copied at every key.
- A window of text is drawn a row at a time, and only the rows that
  changed. Each of the two keeps what it drew in every row, as a string,
  and draws a row again when what it should show is another string. That
  is one comparison in the substrate for a row that stays, where drawing
  it is eighty calls. When the text moves up or down, the rows that stay
  are copied as pixels and what was noted moves with them.
- A file, to the editor, is lines with an end after each. The line with
  nothing in it after the last is where the text ends, and is not written.
  A file comes back as it was saved, and a text that was typed without a
  last Enter is a file that ends in a new line, like any other.
- The forms of a text are evaluated in a thread of their own. An editor
  that evaluated in its own thread would hear nothing while a form runs,
  not Ctrl-C and not its close box; so it starts a thread for the forms,
  waits for it, and stops it when Ctrl-C comes. What the forms define is
  defined in the one world, as with a file that is loaded.
- They are tested where they can be seen. Under SBCL each is driven key by
  key in the thread of the test, with no thread of its own to wait for, and
  every cell of its window is held against what its text or its list says
  it should show. The editor is also held against a second editor, written
  in the tests the slow way, a list of lines and two numbers, over hundreds
  of keys drawn at random. The files are the host's own there, since SBCL's
  OPEN is what an application calls under SBCL. The boots type on QEMU's
  keyboard into both windows, on the real file system.

## The compiler (decided in M14a, 2026-11-18)

- The compiler makes code for a machine that the substrate has, and not
  for the processor (lisp/compiler.lisp, kernel/lisp/vm.c). Four things
  follow. One compiler serves both architectures. Compiled code is data in
  the heap like any other, so a world that is saved holds it, and the rule
  that nothing can be run but the kernel image's code stays as it is. The
  collector stays precise, because such a machine keeps what it holds where
  the evaluator does. And an image still holds no address of the kernel's.
  Code for the processor would be several times as quick again, and would
  cost all four: two generators and their assemblers, memory that is
  written and then run, a way for the collector to know what a register
  and a frame of the processor's hold, and code in the heap that must not
  name where the kernel is. It can come later, behind the same first pass.
  (It came with M16a, behind the second pass and not the first, and most
  of the four did not have to be paid: Code for the processor, below.)
- The machine works on a stack, and the stack is the evaluator's value
  stack: a call of a compiled function is the function, its local
  variables and what its instructions push and pop, in one stretch of it.
  So nothing had to be taught to the collector, and a safe point means
  what it meant. An instruction is a word, a fixnum: the operation in its
  lowest eight bits and two operands above them. Bytes would be a quarter
  of that, and want a kind of object that the heap does not have; a word
  is read without taking it apart, and the vector that holds the
  instructions is a vector like any other.
- A compiled function means what the evaluator makes of its forms, which
  is the rule that the reader and the arithmetic go by: the same text must
  not mean one thing here and another there. So a function is found by its
  name at every call, and one that is defined again is the one that is
  called; nothing is put in the place of a call, however small the
  function, without a look whether the name still means what it meant (the
  instructions of M14b, below). The errors are the evaluator's, in its
  words and of its types.
  A form that is not what it should be does not stop the compiler: the
  code fails when it comes to the form, as the evaluator would. And the
  test is that rule: every text of the evaluator's self-test is compiled
  and run at every boot, and has to give the answer that the evaluator
  gave. The differences that remain are few and are written down: a
  DEFVAR counts for the forms that are compiled after it has been
  evaluated, as in a file under any Common Lisp, a macro that is defined
  again does not reach the functions that were compiled before, and the
  macros of a MACROLET run while their form is compiled, where the
  variables around them have no values yet.
- It is Lisp, in the world, in the part of the language that the evaluator
  has, and the evaluator runs it, until it has compiled itself (M14b,
  below). Walked, it takes half a millisecond for a small function, which
  is slow by a compiler's standards and was no obstacle: the 400 texts are
  compiled in under half a second. It works in
  two passes. The first makes a tree of a form in which nothing is left to
  look up: macros are expanded, a name is the variable, the block or the
  tag that it stands for, and what a function inside a function uses of
  the variables around it is noted. Only then is it known which variables
  are shared and which blocks are left from afar, and the second pass
  writes the instructions.
- A variable is a slot of its function's call, known by its number. One
  that a function inside uses is handed to that function when it is made,
  among the values that it closes over: the value itself when the variable
  is never set, and a cell that both hold when it is. The evaluator's
  frames in the heap, a vector for every LET, are gone from compiled code;
  what is left in the heap is what closures need.
- Leaving is the evaluator's way, by returning, so that an exit, a THROW
  or a condition passes through functions of both kinds without either
  knowing the other. What a compiled function has in force, a CATCH, a
  HANDLER-CASE, an UNWIND-PROTECT, a block or a tagbody that can be left
  from afar, is a record on the stack, and the way out goes through the
  records. A RETURN-FROM or a GO that stays inside its function and leaves
  nothing undone on the way is a jump, which is every loop. The compiler
  tells the two apart by a barrier: a function inside, the form and the
  cleanup of an UNWIND-PROTECT, and wherever the stack is as deep as some
  forms have values.
- A safe point is a call of a function in Lisp and a jump backwards. A
  function in C is called without one: it does not last, and the turn of a
  loop or the next call in Lisp is near. That is where compiled code gains
  most of what it gains after the variables.
- A macro's body runs when a call is expanded, and for compiled code that
  is while it is compiled. In M14a macros were the evaluator's and nothing
  was compiled unless somebody asked: DEFUN made a function for the
  evaluator, and COMPILE made it a compiled one. Both changed with M14b.
- Code is looked at before it is made a function: every operand has to
  name a constant, a variable or an instruction that is there. That the
  instructions use the stack as they say is the compiler's word, and not
  checked, so the function that makes a function of code is in
  CLARA.UNSAFE with the others that can bring the kernel down. Checking it
  is possible, by following every path through the code, and is what a
  machine that took code from strangers would have to do.
- Under SBCL the compiler is the same file, and the machine is a second
  one, written in Lisp the slow way (lisp/host/vm.lisp), which keeps a
  stack as deep as the kernel's and says so when code needs more than it
  claims. The tests there have a witness that the kernel does not: SBCL
  says what a form means, and what the compiler makes of the form has to
  give the same, for some 180 forms that were written and four hundred
  that are put together at random.

## A compiled world (decided in M14b, 2026-11-18)

- Whatever is typed or loaded is compiled before it runs. EVAL, and LOAD
  for every form that it reads, hand the form to the compiler once a
  compiler has said that it is there (`lisp_eval_form`, eval.c;
  CLARA.COMPILER:EVALUATE): the form is compiled and what that made is
  run. The listener, the editor and the launcher go through those two, so
  they needed no change. The other way would have been for DEFUN to
  compile and for everything else to stay with the evaluator. It was not
  taken, because a function is not only made by DEFUN: a closure made at
  the top of a file, a LAMBDA kept in a table, a loop typed at the prompt
  would have gone on being walked, and a world would have been compiled
  in parts. Evaluating a form by compiling it is also the path that the
  400 texts had been through since M14a.
- The evaluator stays. It runs lisp/boot.lisp and lisp/compiler.lisp when
  a machine starts from the files, since something has to run the
  compiler before the compiler has compiled itself; it evaluates the few
  forms that the substrate writes itself (`lisp_evaluate`); and it is the
  witness of the self-test, which holds compiled code against it. Nothing
  that a user types reaches it any more.
- The compiler compiles itself by being loaded a second time. A new world
  is made in this order: boot.lisp, walked, and the evaluator's texts;
  compiler.lisp, walked, and the same texts compiled by it; then
  compiler.lisp again, which LOAD now hands to the compiler form by form,
  so that the walked compiler puts a compiled definition in the place of
  each of its own as it goes; then boot.lisp again, compiled by a compiler
  that is compiled; the texts a third time; and the files of the world,
  which were never walked. So the two files are written to bear a second
  load, which is little to ask: a DEFVAR leaves alone what the first one
  made, and the rest says the same things again. The other way, to compile
  every function where it is from the form it was made of, needs a walk
  over all the symbols and leaves behind whatever a file put into a table
  as it was loaded. Doing it in the build, under SBCL, was looked at in
  M14a and left alone: it wants ClaraOS's macros under SBCL, which is a
  cross-compiler. Measured: the two files take 150 ms and the world 70 ms
  where the processor runs the code itself, 1.9 to 2.7 s and 0.8 to 1.2 s
  where it is emulated. A machine that starts from an image pays none of
  it.
- "Through and through" is checked and not hoped. When the world is
  loaded, the heap is gone through, and a function or a macro that the
  evaluator would still have to walk is a panic. The first run of that
  found two, of the self-test's own and held by nothing in the heap: the
  evaluator kept the clause that had last taken a condition, and the place
  that the last GO went to, where the collector looks, and the clause held
  on to a symbol, and the symbol to its package and every function in it.
  That had been so since M6c, and the heap had held 27 functions more
  than boot.lisp defines after every self-test. An exit that is over
  leaves nothing there now.
- A macro is a function of a form. DEFMACRO in compiled code makes a
  compiled function of one argument, the form that calls the macro, which
  takes the subforms apart itself by the way the compiler has for
  DESTRUCTURING-BIND, and fails in the words that the evaluator has for a
  macro that is called wrongly. It is made where the DEFMACRO stands, so
  it sees the variables there. The object is still a function of the kind
  LISP_MACRO; its code is that function where the evaluator's has a lambda
  list and a body, and whoever expands a call looks which it is. The
  macros of a MACROLET are compiled when the compiler comes to the form,
  and it calls them: they see the macros of the MACROLETs around them and
  no variable, as in any Common Lisp.
- The commonest functions in C have an instruction each, twenty of them
  (`car` to `svref`, vm.c). Such an instruction does the function's work
  for the arguments that it usually gets and calls the function for any
  others, so an error is the function's own, in its words. It does not
  look the name up, and still a function of that name that is defined
  again is the one that is called: a word has a bit for each of the twenty
  that says whether its name still means the function in C, and the one
  place where a symbol is given a function keeps the bits right
  (`lisp_set_function`). The dearer way was to look at the symbol's
  function at every such instruction, five loads where this is one. The
  price is a rule, that nothing else writes the function of a symbol, and
  the host tests read the sources to see that it holds. A world that was
  saved with one of the twenty defined again comes back with its bit off,
  which a session of the boot test does with `svref`.
- A safe point is a look at a word (`lisp_attention`, `safe_point` in
  eval.h). Whoever has something for a thread to look at there says so:
  the allocator when enough has been made for a collection, a thread that
  wants the runtime, whoever stops or interrupts a thread, Ctrl-C, and
  every interrupt, the timer's among them, so that what nobody said in so
  many words is seen within a tick. The call behind it clears the word
  before it looks, so nothing that comes up meanwhile is lost, and sets it
  again for what is still to be answered. And compiled code calls compiled
  code without the detour through `lisp_apply`.
- What it gained, where the processor runs the code itself: `(fib 30)` 100
  ms before and 80 after, five million additions in a loop 150 and 70, a
  million items pushed, reversed and mapped over 530 and 120, a small
  function compiled in 0.7 ms and in 0.1. The boot that collects at every
  safe point, emulated, took 110 s before M14a, 133 s after it and takes
  61 s now, because compiled code comes to a safe point at a call of a
  function in Lisp and at a jump backwards, where the evaluator came to
  one at every call. What is left is the call itself: a function is
  entered through some thirty lines of C that look at its lambda list
  every time, and a function of two lines, the reader of a structure's
  slot or `cadr`, costs as much to call as a long one. Putting such a
  function into its caller is the next thing to gain from, and wants an
  answer to what happens when it is defined again, as the instructions
  have one.

## Code for the processor (decided in M16a, 2026-11-18)

- The processor runs a compiled function itself, when it is asked to:
  lisp/native.lisp makes of the function's instructions the instructions
  of AArch64 or of x86-64. What is translated is what the compiler's
  second pass wrote, the machine's instructions one after the other, and
  not the tree of the first pass a second time, which is what "behind the
  first pass" had meant. A second generator from the tree would have been
  the compiler's second pass again, twice over: every special form with
  its records, its barriers and its counting of the stack, once for each
  processor, and three things to keep in step from then on. The machine's
  instructions are the place where all of that has been decided already.
  What the tree knows and they do not is little: that a value on the stack
  is about to be taken off again, and that a comparison is only wanted for
  a jump. Both can be seen in the instructions themselves by looking one
  ahead, and are left to be gained later.
- The processor does alone what a function spends its time on: its
  variables, constants and closed-over values, the stack, the jumps, calls
  and returns, and the instructions that stand for the commonest functions
  in C (`car`, `<`, `+`, `svref` and the rest, without `cons` and `*`) for
  the arguments that they usually get. Every other instruction is left to
  the machine of vm.c, which is called for that one instruction
  (`lisp_native_step`) and says where to go on. So records, exits,
  cleanups, bindings, the values of forms and every error are written
  once, in C, for both ways of running a function, and the two cannot
  come to mean different things. The price is a call into the kernel for
  such an instruction, which costs about what the machine spends on any
  instruction.
- A call keeps on the value stack what the machine's call keeps there, in
  the same places: the function, its local variables, then what its
  instructions push and pop. The machine's own two variables, the
  innermost record and the count of bindings, are two words after the
  local variables, in a function that makes records or binds special
  variables, and nowhere in one that does not. Nothing that the collector
  has to find is in a register across a call or a jump backwards, and the
  processor's own stack holds return addresses and no value. That is how
  the third of the four costs was not paid: the collector looks where it
  looked, and a safe point is what it was. The registers that such code
  keeps for itself are ones that a function in C leaves alone, so a call
  into the kernel saves nothing.
- One function of such code calls another without the kernel: a routine
  in entry.S looks at what is called, the function or the symbol that
  names it at that moment, and when it is such code too, and no safe point
  has anything to look at, goes straight on into it. The arguments stay
  where they were pushed and are the callee's first local variables as
  they lie. A function object has a word for where it is entered that way
  (`entry`), which is why a function is five words now. Anything else is
  C's: another kind of function, something that is no function, a safe
  point with something to look at, and the arguments of a lambda list
  with more to it than required parameters, which C sorts into the local
  variables in place.
- The code is not in the heap. Memory that is written cannot be run here,
  on AArch64 by the processor's own rule, and that rule was worth more
  than having one allocator. Code lies in a region of its own at fixed
  addresses, 1 GiB at 32 TiB, in pieces, mapped to be run and not to be
  written; the one function that writes there goes through the address
  that the same page frame has as RAM, where it can be written and not
  run. The heap has a small object for each piece (`LISP_NATIVE`), which
  the code vector of the function holds, and when the collector's sweep
  frees that object the piece is free. A piece that is freed is filled
  with what the processor refuses to run. On AArch64 the processor is
  told to forget what it remembers of memory that was written
  (`arch_code_written`).
- Code names no address of the kernel's, which is somewhere else on every
  boot. One register holds the address of `lisp_machine`, a struct with
  the words of the running thread that such code reads and writes itself,
  the top of the value stack, the exit under way, the word that a safe
  point looks at, the count of values, and after them the functions that
  it calls. The words were variables of eval.c and vm.c before, and are
  known there by the names they had. Where each lies the kernel tells the
  translator (`clara.unsafe:native-layout`), so the numbers are written
  once, in C. A world that is saved holds its code, word for word after
  the heap, and it is good on the next boot as it is; the order of those
  words is therefore part of what an image is (`FORMAT`, image.c).
- The translation is written once, for a processor that lisp/native.lisp
  makes up: eleven registers and some two dozen instructions. Each real
  processor has a file that writes those, lisp/arm64.lisp and
  lisp/x86-64.lisp, about a hundred lines, and a machine loads its own.
  What they write is held against LLVM's assembler, byte for byte, in the
  host tests.
- SBCL cannot run such code, so the witness is the kernel's: at every
  boot from the files the texts of the self-test are compiled, translated
  and run by the processor, on all three machines of `make test`, and
  have to give the evaluator's answers; one boot has the collector run at
  the safe points of such code; and when the texts are over no piece of
  code may be left. Under SBCL every function that the compiler's tests
  compile is translated for both processors and looked at as far as that
  goes without running it.
- In M16a nothing is translated unless somebody asks:
  `clara.native:translate` for a function, `clara.native:*translate*`
  for whatever is compiled from then on. The world itself is still the
  machine's, which is M16b. (It came the day after: A world for the
  processor, below.)
- What it gained, where the processor runs the code itself: `(fib 32)`
  takes 210 ms on the machine and 30 translated, five million additions
  in a loop 70 and 20, `(tak 22 16 8)` 30 and 10. A million items pushed,
  reversed and mapped over take 100 ms either way: the time goes into
  `mapcar` and `reverse`, which are the world's and not translated, and
  into making conses, which is left to the machine. The code is four to
  five times as long as the instructions that it was made of, 732 bytes
  on AArch64 and 828 on x86-64 for the 18 instructions of `fib`, because
  every instruction is translated by itself: a value is pushed and taken
  off again at once, and every instruction that can fail has its own way
  to the machine written out.

## A world for the processor (decided in M16b, 2026-11-19)

- Translating is the rule. Whatever the compiler makes is translated
  before it is run (`clara.native:*translate*` is true in every world), so
  a machine that starts from the files, or from a world that was saved,
  runs on its processor from the language's own functions to the window
  manager, as it ran on the kernel's machine before. The machine stays. It
  does the instructions that the processor's code leaves to it, it runs
  what is compiled while the variable is NIL and a function that is too
  long for a processor's jumps, and it is the second witness of the
  self-test, after the evaluator: the texts are run on it twice at every
  start from the files, before the translator is loaded.
- The translator translates itself by going through what is there, and
  not by being loaded twice like the compiler. lisp/native.lisp and the
  processor's file are loaded right after the compiler has compiled itself
  and lisp/boot.lisp, as code for the machine like those; then every
  function in the heap is translated (`clara.native:translate-all`), the
  translator's own first, so that the processor runs it while it does the
  rest, and every function object is given the place where the processor
  enters it. A second load would have translated the three files a form at
  a time and left behind whatever holds on to a function of the first
  load; going through the heap finds those as well, and it is also what
  `translate` needed to reach the closures that were made before their
  code was translated, which M16a had left open. A function that the
  machine is in the middle of a call of, the translator at that moment,
  finishes the call there: the machine looked at the function when the
  call began, and does not look again. Everything after that is compiled
  and translated a form at a time, by code that the processor runs.
- "Through and through" is checked as it was in M14b, by going through the
  heap once the world is loaded: a compiled function that the processor
  does not run is a panic there, like a function that the evaluator would
  walk.
- The translation is still one instruction of the machine's after the
  other, and looks no further than one instruction ahead and at what it
  has not yet written. A value that the machine would push is not pushed
  until somebody needs it on the stack. A local variable, a constant and a
  closed-over value stay where they are, and what an instruction made
  stays in a register, and the instruction that takes them as its
  arguments fetches them from there. Everything is on the stack wherever
  two ways through the code meet, at every call and wherever the collector
  can look, so that neither the collector nor the machine had to learn
  anything: an instruction that goes to the machine after all puts its
  arguments on the stack first, as the machine would have found them. A
  small integer that is written into a function is written into the code.
  A comparison whose value is wanted by the jump after it and by nothing
  else is one comparison and one jump of the processor's, and no T or NIL
  is made. The way to the machine is written once for a function and
  called from the instructions that need it, three instructions each
  where there were ten. A cons, a cell and a closure are made by a
  function in C that the code calls as it stands, with nothing of the
  stack handed over. And an instruction that stands for a function in C
  no longer says that it made one value when the next instruction takes
  the value for itself, since nobody reads it then.
- CASE compares its keys with EQ where that is what EQL comes to, for
  symbols and integers, which is nearly every CASE in the system and every
  one in the translator. EQ is an instruction, and with the jump after it
  a comparison of the processor's; EQL and MEMBER are calls. It was
  measured before it was changed: the translator spends its time going
  through CASE forms of thirty clauses, once for every instruction that it
  writes.
- What it costs to start from the files. Where the processor runs the code
  itself, the language, the compiler and the translator are translated in
  100 ms, 450 functions, and the rest of the world is compiled and
  translated in 90 ms, where compiling it took 60; the texts of the
  self-test take 110 ms where they took 200. Where x86-64 is emulated,
  those are 2.1 s, 2.3 s where it was 0.7, and 1.5 s where it was 3.1.
  Translating a small function takes about five times as long as compiling
  it, 0.06 ms against 0.01, because the translator makes a list for every
  instruction of the processor's and goes through it twice. A machine
  that starts from an image pays none of it.
- What it costs in memory. The code for the processor of the whole world
  is 700 KiB on AArch64 and 830 KiB on x86-64, beside a heap of a mebibyte
  in use, and an image is that much longer: 3.2 MiB where it was 2.2. A
  function keeps the compiler's instructions too, which the listing shows
  and the machine needs for the instructions that are left to it.
- What it gained, where the processor runs the code itself: `(fib 35)`
  takes 750 ms on the machine and 70 translated, fifty million additions
  in a loop 610 and 70, `(tak 22 16 8)` ten times over 240 and 20. A
  million items pushed, reversed and mapped over take 60 ms on the machine
  and 50 translated: `mapcar` and `reverse` are the processor's now, and
  what is left is the making of a million conses and their collection,
  which the translation does not touch. The code of `fib` is 560 bytes on
  AArch64 and 660 on x86-64, where it was 732 and 828.

## Upgrades (decided in M15a, 2026-11-20)

- A system is one build: two kernels and the Lisp files that they were
  built with. It has a name, its version and eight digits worked out from
  every source that goes into it (tools/system.py), so the same sources
  are the same system wherever they are built and any change is another.
  The version alone would not do: a version is one number for many builds,
  and what has to be told apart is builds.
- On a disk a system is a directory, `\clara\<name>`: its Lisp files, a
  copy of its two kernels, and a manifest that lists them all, each with
  its length and its SHA-512. The kernel has its system's name in it and
  reads the files of that directory and no others (kernel/boot.c). So two
  systems lie side by side on one volume without either seeing the
  other's files, which is the whole of what makes an upgrade safe: a
  kernel is never started with Lisp that it was not built with. The world
  that was saved, `\clara\clara.image`, is outside those directories and
  has its system's name inside it.
- An upgrade is done by the system that is running (lisp/system.lisp). It
  takes the directory of another system from another disk, any disk that
  ClaraOS starts from being such a disk, holds every file against the
  manifest as it comes, and writes the manifest last, which is what says
  that a system is whole. Nothing else on the volume is written to. A
  machine that stops at any moment of that starts as it did before.
- The newer system is tried before it takes the old one's place. The
  upgrade ends by writing one line into `\clara\next`, "try" and the
  system's name, and starting the machine again. The firmware starts the
  kernel that it always started, the old one, whose handoff reads the
  line, writes "tried" in its place, and has the firmware load and start
  the new system's kernel from its directory, in place of itself. When
  that system has come to its prompt it puts its kernels where the
  firmware looks for them, each in the one step that writing a file over
  another is, takes the line away, and then the old system's directory.
  When it does not come to its prompt, the machine is started again by
  whoever is there, the old kernel reads "tried", and goes on as itself,
  in the world that it saved before the upgrade: the old system was never
  touched. So the kernel that the firmware starts is always one that has
  come to its prompt on this machine, until a newer one has.
- There is still no boot loader. What chooses between two systems is the
  first few hundred lines of the kernel that is in place, while the
  firmware's services are there, and it chooses once, on a line that the
  system itself wrote.
- Every start is counted before it is known how it goes. The handoff
  writes `\clara\starts`, through the firmware's file system, with how
  many starts in a row have not come to a prompt, and the world deletes
  the file when it has come to its prompt. A start that finds the file
  knows that the one before it did not get there, and is more careful:
  the saved world is passed over, and a new one made from the files. That
  is the key that was missing since M10, for a world that was saved in a
  state which does not start; it needs nobody at the keyboard at the right
  moment, only that the machine be started once more. It has to be the
  firmware that writes, since the point is that it holds when no Lisp
  runs.
- The same file says which volume the machine was started from. The
  handoff puts a number into it that no other start was given, the kernel
  knows the number, and the volume that has it is the system's own,
  wherever its disk is on the bus. Until this, the first volume on the bus
  was taken for it, and a second disk in front of it was mistaken for the
  system's.
- The manifest is a text that a later system may add to: a reader passes
  over every line that it does not know. The upgrade of one version reads
  the manifest of the next, so its form cannot be changed, only extended.
- `make run-*` goes the same way, which is what keeps the mechanism
  honest. The machine's disk is made once and kept. When the build is
  another system than the one on it, tools/run.sh gives the machine the
  build as a second disk with a file on it that says "at once", and the
  system takes it as it starts and starts again by itself. A system that
  was tried that way and failed is not taken a second time unasked.
- What does not come across is the world. The newer system does not start
  the older one's image (Images, above), and makes a world of its own.
  What was defined at a prompt comes across as text (Work kept as text,
  below), and what the variables had come to, as far as that is text (A
  world made again, below).
- Upgrades are tested by doing them. The build makes two more systems of
  the same sources under other names, one of which has a boot.lisp that
  is no Lisp. A machine of each kind of processor takes the good one and
  has to come up as it, by way of the old kernel, with the files that
  were written before; a machine that takes the bad one has to be the old
  system again after it is reset; and a world that is saved standing still
  before its prompt has to be passed over at the next start. Under SBCL
  the same procedures run on volumes that the tests make up and look at
  afterwards without the file system.

## Work kept as text (decided in M15b, 2026-11-20)

- A world is kept two ways. The image is the heap, quick to start and
  good for the system that saved it and no other. The text is what was
  typed, which every system reads. So what a user defines is written down
  as text as it is defined, without anybody asking, and a world that is
  made from the files is given that text.
- It lives in `/home`, on the volume that the machine was started from.
  The directory is the user's: no system writes there but for one file,
  no upgrade touches it, and a system makes it at its first start, so
  neither `make image` nor tools/mkdisk.py knows of it. It is on the boot
  volume, and not on a disk of the user's own, because a machine may have
  no second disk, and because the text has to be where the system that
  reads it is: an upgrade in place leaves both where they are.
- Two files there. `init.lisp` is the user's to write, for whatever a new
  world should begin with. `defined.lisp` is written by the listeners
  (`clara.listener:*record*`, `clara.system::record`): a form that was
  typed at a prompt, at the top and not inside another, that was
  evaluated without an error, and that defines something. The file is
  plain Lisp, and the user's to read and to change.
- What "defines something" means is decided by the form's first word,
  since nothing short of evaluating a form says what it does: a word that
  begins with DEFINE-, whatever it names, as the window manager's
  DEFINE-APPLICATION, which is a function; a word that begins with DEF
  and is one of the language's own or a macro, which is what a defining
  form is called, the user's own among them; and LOAD, since what a file
  defined is in none of the forms that were typed. A function whose name
  happens to begin with the three letters, DEFAULT-SIZE, is called and
  not written down.
- What takes a definition back is not written down, with one exception:
  the window manager's two functions that take an application or a
  command out of the launcher's list take the form that put it there out
  of the file. Without that, an application that was tried and removed
  was there again in the next world, which nobody would have expected of
  a function called remove. DELETE-PACKAGE and whatever else undoes a
  definition are left to the user and the editor: the file is theirs.
- A form is kept as it was typed, comments and all, and not as the
  printer would write it: the text is for a person to read. A form that
  defines a name again takes the place of the earlier one, so the file
  holds each definition once, where it was first made, and does not grow
  with every correction. Which name a form defines is its first two
  words, in the package that it was read in; a line `(cl:in-package ...)`
  stands wherever the package changes.
- A world that was made from the files loads `init.lisp` and then
  `defined.lisp`, a form at a time. A form that fails is said, with the
  reason, and passed over, and the rest goes on: the forms were written
  under another system, and one that this system does not understand must
  not keep a world from being made. When the form that fails is the one
  that says which package the next ones are read in, those are passed
  over with it: read in another package they would define other names.
  A form that cannot be read is passed over by itself since 0.0.131,
  and what was passed over is tried again when the rest of the file has
  been loaded since 0.0.132 ("The other functions on sequences, every
  name from CAAR to CDDDDR, and a file of /home that is loaded past
  what it cannot take", below).
- Nothing in the text may keep a machine from its prompt. Each file is
  loaded by a thread that is given a minute (`*patience*`) and is stopped
  after it. A LOAD of one of the two files from one of them is refused,
  since the file would load itself without end. And after two starts in a
  row that did not come to a prompt the text is not loaded at all: the
  first such start costs the image (Upgrades, above), the second the
  text, and the third is the system's files alone.
- A world is saved on the volume that the machine was started from,
  wherever names are looked up at the moment (`clara.fat:*image-volume*`):
  a machine looks for an image there and nowhere else. Until this, a
  world saved while `clara.fat:*volume*` named another disk was an error,
  or a file that no start found.
- What is not text is not kept by this: the value that a variable came to
  after it was defined, an object that was built by hand, whatever a form
  did that was no definition. The next section is about those.

## A world made again (decided in M15c, 2026-11-20)

- A world is two things on the disk, the image and the text, and the two
  are kept in step. A world knows which text it has: each of the two
  files as it last loaded or wrote it. A start in a saved world holds the
  files against that and loads the forms that the world does not have:
  what was defined after the world was saved, on a machine that then
  stopped without saving, and what somebody wrote into a file since. So a
  machine that has its plug pulled loses no definition, with an image or
  without one. A form that the world has is not evaluated a second time.
- After an upgrade the world is made again, and saved without anybody
  asking. The newer system makes a world of its own files, loads the text
  into it, and saves it, since the world on the disk is the old system's
  and of no use to it. The next start is then as quick as before the
  upgrade.
- What the text does not have is known to the world that is leaving and to
  nobody else. So that world leaves an account of itself for the system
  that is to be tried, as its last act before the machine starts again
  (`carry`, from the shutdown): which functions and variables there are in
  the packages that are the user's, and of the variables the values that
  can be written as text and read back the same, numbers, characters,
  strings, symbols and lists of those. The system that comes gives the
  variables those values, after the text has defined them, and says what
  it found: which variables have the values that they had come to, which
  held something that is no text, a function, a lock, a window, and are
  as their forms make them, and which names of the old world are not
  defined in the new one at all. That is the whole of "what did not come
  across", by name, and it is kept in the world and said again when it is
  asked for (`clara.system:report`).
- The account is a text of the same kind as the manifest: forms of
  keywords and strings, one to a line, of which a reader passes over the
  ones it does not know. It is written by one system and read by the
  next, so its form is only ever added to. It is for one start, the trial
  of the system that it names, and is deleted by any other.
- What is the user's is what is in COMMON-LISP-USER and in the packages
  that were made after the world was, apart from the ones called CLARA,
  which the launcher makes when it loads an application of the system's.
  A value is carried when it reads back as an equal value, which is tried
  before it is written; nothing is said to be text on trust.
- No converter from one layout of the heap to the next was written, and
  none is needed: the old system knows its own objects and writes text,
  and the new one reads text. What cannot be text is named and left
  behind.
- The window manager is started in the new world when it was running in
  the old one, before the text is loaded, so that a form of the text which
  opens a window finds a screen to open it on.
- The order of the launcher's list comes across the same way, when it is
  the user's (0.0.51): the account names the applications and the
  commands in their order, and the system that comes puts its list in
  that order once the text has defined what the user had in it. A name
  that the old world did not have, an application that is new with the
  system, stands behind the name that it is defined after, so the newer
  system's own order holds wherever the user's says nothing; a name that
  is gone is passed over, and the name that an application of the
  system's had before is read as the one that it has now (above, under
  applications; 0.0.54). A list that nobody moved a line of is not in
  the account, and is the newer system's to order. A world that is made
  of the text alone, with no account, has every name where it was first
  defined, as a variable there has what its DEFVAR gives it.
- A saved world that does not come to its prompt is replaced, the second
  time. The first time the handoff passes it over, a world is made of the
  files and the text in its place, the saved one is kept and the next
  start tries it again: one start that did not come to a prompt may have
  been anything, a machine that was switched off as it started. A note of
  which world it was stays on the disk. When the same world is passed over
  again, it is the world that is at fault, and the one that was made
  takes its place. A saved world that comes to its prompt takes the note
  away.
- After two starts in a row that did not come to a prompt, the world is
  the system's alone and follows no text: nothing of `/home` is loaded
  into it by itself, then or at a later start, until the user has put the
  files right and asks (`clara.system:load-home`).

## The network, and a system fetched over it (decided in M15d, 2026-11-20)

- There is a network because a newer ClaraOS should be fetched and not
  carried, and there is as much of it as that takes (lisp/net.lisp): a
  machine that asks and does not serve, over IPv4, with one card. The
  driver is for virtio's network card, on lisp/virtio.lisp like the disk's;
  above it are ARP, IPv4 without pieces, UDP for DHCP and DNS, TCP, and
  HTTP as far as fetching a file goes.
- A frame is put together and taken apart where the card reads and writes
  it, in page frames, a byte at a time, since the wire has its numbers the
  other way round from the processor. One thread takes what arrives, hands
  it up through the protocols and answers what is answered at once.
  Whoever waits for something is told to look, looks, and asks again every
  second until an answer comes or patience ends: nothing waits for one
  particular packet. The sums that the protocols make of every byte are
  added up in C (`clara.unsafe:internet-sum`), which is a loop and nothing
  more.
- The machine asks which address it has when something first wants the
  network, and not as it starts. A machine that fetches nothing sends
  nothing, and a boot is no slower for having a card.
- TCP is the client's half. What arrives goes into one stretch of page
  frames that grows, each piece where it belongs: a piece that comes
  before the one that is missing is kept for when the gap is filled, so a
  lost piece costs the other side one piece and not everything after it.
  Every piece is answered with how far the bytes have come without a gap,
  which is how the other side learns what to send again. What this side
  sends is one request of a few hundred bytes, so it has no need of the
  rules by which a sender finds out how fast it may send.
- There is no encryption, and what replaces it is a signature. TLS would
  be the largest thing in the system: an exchange of keys, ciphers,
  certificates and their chain to a root, the time of day to hold them
  against, which the machine does not know, and arithmetic on numbers of
  thousands of bits. What an upgrade needs is less than what TLS gives:
  not that nobody reads a system which is published for everybody, but
  that what arrives is what was published. So a release is signed, and
  the road is not trusted at all. That is as far as M15d went, and it was
  not far enough: Julio's word on it (2026-11-20) was that ClaraOS is not
  published over plain HTTP ("we don't do that here"). M15f is the
  answer: TLS, under the signature, which stays. A release is fetched by
  HTTPS and from no other kind of address (below).
- A release is a system as a disk holds it, a directory with its files
  and its manifest, on a web server, and beside the manifest a signature
  of it (tools/release.py): Ed25519, whose check is five hundred lines of
  C that need nothing but SHA-512, which the kernel has (kernel/ed25519.c,
  `clara.unsafe:ed25519`). The manifest has the sum of every file, so the
  one signature covers all of them. The system that fetches holds the
  manifest against the signature with the public half of the key, which
  is in the system (`clara.system:*release-key*`), and every file against
  the manifest as it arrives, exactly as it does with a system from a
  disk: taking a system is one function, which is given a way of reading
  a file by its name (`take`).
- Which release is the newest is said by a file that is not signed. That
  is enough: whoever changes it can name another release that was really
  published, and no more, since any release is held against its
  signature and its manifest names its system. A system that is no newer
  than the one that runs is not taken unless somebody asks for it by
  saying so (`:any t`), so nobody can send a machine back to an older
  ClaraOS by changing that file. Withholding everything is what remains,
  and nothing protects from that.
- A system without a key takes nothing over the network, and a system
  that knows of no place where ClaraOS is published looks nowhere: both
  are variables, which were empty until there was a key and a place.
  Since 0.0.31 the system has both (below).
- Signatures are checked here and never made. The secret half of the key
  is with whoever publishes, in no repository and on no machine that runs
  ClaraOS.
- The network is tested against a network. Under SBCL the tests make one
  up at the other end of a made-up card's wire: it answers for ARP, DHCP
  and DNS, serves files over a TCP of its own, holds every frame that the
  machine sends against checksums that it works out another way, and
  loses, spoils and mixes up what it sends when a test says so. On a real
  kernel, QEMU's own network is at the other end, and a web server and a
  name server on the host (tools/serve.py), from which a machine fetches a
  signed release of another system and has to come up as it. The check
  of signatures is held against the examples of RFC 8032 at every boot.

## Where ClaraOS is published (decided 2026-11-20)

- The place is the website: `https://claraos.org/releases/`, which was
  Julio's choice. It answers HTTPS as it is, so nothing had to be set up
  or switched off for it, and a deployment was there already. The system
  has the address in it (`clara.system:*releases*`), and the public half
  of the key that what is published there is signed with
  (`clara.system:*release-key*`): the two came in one change, since a
  system with a place and no key would ask and then take nothing.
- A machine asks there when it is told to upgrade and no other disk of
  it holds a system, and at no other time: nothing looks for a newer
  ClaraOS by itself. It says where it looks before it does. That is the
  one address which a machine asks without somebody having typed it.
- A system without a key asks for nothing. The key is looked for before
  the network is: whatever came could be held against nothing.
- What is published is the system of main's newest commit. Pages puts a
  whole site in the place of the one before, so every deployment has to
  carry the release, and the website's workflow builds it, each time,
  from the commit that it publishes the pages of
  (.github/workflows/site.yml). There is one release there, the newest,
  and no history of them: a machine only ever asks for the newest.
- The secret half of the key is a secret of the environment that the
  site is deployed from, which takes deployments from main and from no
  other branch. So what can be signed is what was merged, and a pull
  request cannot read the key, whatever it changes in the workflow. The
  price is that the publishing cannot be tried before a merge. What can
  be tried is everything but the secret: the laying out and the signing
  are `make release`, which `make test` runs with a key that it makes
  (`make release-test`).
- `make release` lays nothing out with a key whose public half is not the
  one in the source, and holds what it did lay out against that half,
  with the check that a machine makes, before anything is uploaded. A
  secret that holds another key therefore publishes nothing: the job
  fails, and the site that is there stays, with its release.
  The same for a secret that is missing, since a site without a release
  would take away the one that machines are told to look for.
- No test asks the place. What is tested is a system that knows of none,
  or of one on this computer: the tests are to say the same thing with
  the Internet and without it, and the website is not theirs to load.

## A connection that is kept closed (decided in M15f, 2026-11-20)

- HTTPS is there because plain HTTP is not how a system is published, or
  how anything else is fetched that matters: what a machine asks for is
  nobody's to read on the way, and which release is the newest is said by
  a file that nobody signed. TLS closes both (lisp/tls.lisp). The
  signature of a release stays under it: the connection says that this is
  the web server that was asked, and the signature that the release is
  its publisher's, whoever serves it.
- TLS 1.3, and nothing older (RFC 8446). A version that was made after
  twenty years of mending the ones before is the one to write once: one
  round of greeting, no ciphers that are known to be weak to refuse, and
  every server that matters speaks it. Of what it allows, one of each:
  X25519 for the exchange of keys, AES-128 in Galois/Counter Mode for the
  records, SHA-256 under the keys. The cipher is the one that every TLS
  1.3 has to have, so no server is left out for it; the exchange is one
  that a server should have and nearly every one has, and a server that
  has not is told so.
- The arithmetic is the substrate's and everything else is Lisp, as with
  SHA-512 and Ed25519: sums, HMAC, AES in its mode, X25519, a number to a
  power, and the signatures of the two curves P-256 and P-384 are C
  (kernel/sha256.c, hmac.c, aes.c, ed25519.c, bignum.c, ecdsa.c), each
  held against the examples of its standard at every boot, and each a
  function of CLARA.UNSAFE on bytes of memory. What the bytes mean is
  Lisp: the pieces of a certificate, the greeting, the records, and the
  two ways in which RSA pads a signature. It is written here and not
  taken from a library, like everything else in the system. What stands
  in for the review that a library has had: the examples of the
  standards; the same arithmetic a second time, in SBCL's big numbers,
  which the host tests hold against the same examples; a third time in
  Python, against which the C was run on two thousand numbers made at
  random, once; a web server of OpenSSL's at the other end in the boot
  test; and the certificates of Mozilla's list, which are a hundred
  signatures that nobody here made.
- Nothing in the checking of a signature is a secret, so none of it takes
  care to take the same time whatever the numbers are. What is a secret
  is this side's number in the exchange of keys, and the keys: X25519 does
  the same work for every number, and the multiplication of the mode's
  tag has no branch. AES is written with its table, so its time depends a
  little on the key, which somebody who shared the processor's cache
  could measure: nobody does, since the machine runs one world.
- Who the other side is: a certificate for the name that was asked for,
  good today, signed by somebody whose certificate is good today and who
  may sign, and so on up to a certificate that the system trusts (RFC
  5280, as far as the web uses it). The ones that it trusts are Mozilla's
  list, as curl publishes it, a file of the system (lisp/roots.pem): the
  same authorities that a browser believes, and no list of this system's
  own making, which nobody would keep up. The list is the system's, so an
  upgrade is what renews it. The user can add to it (`clara.tls:trust`),
  for a server of their own. What a certificate says that has to be
  understood and is not understood here makes it one that is not taken.
  Whether a certificate was taken back since it was signed is not asked.
- A certificate is good from one day to another, so the system has to
  know the day. It asks the firmware's clock once, in the handoff, and
  counts on from there with its own ticks: there is no driver for a clock
  (`get-universal-time`). A machine whose clock is wrong takes no
  certificate, and the error says what the clock says.
- The keys of a connection are made of numbers that nobody can guess, and
  a machine that computes has none of its own. They come from virtio's
  device for that, which hands on the host's (lisp/random.lisp), and are
  used as they come: nothing is kept of them and nothing is made of them
  by a rule, since a world that is saved and comes back twice would make
  the same numbers twice. A machine without the device fetches nothing by
  HTTPS, and says why.
- What arrives is opened where it lies, in the memory of the connection,
  and what the other side said is moved to the beginning of that memory
  as it is opened: always behind the place that the next record is read
  from, since a record is longer than what it carries. So HTTP finds its
  answer where it always did, and the file that is fetched is in the same
  page frames at the end. lisp/net.lisp knows of TLS only that there are
  six functions for it, which lisp/tls.lisp hands over when it is loaded
  (`clara.net:*secure*`). (Changed in 0.0.350: seven, with `:pack` for a
  stream of lines.)
- A file whose length nobody said is over when the connection is. On a
  connection that is kept closed the other side has to say that it is
  done, in a record like any other; an end without that word is an end
  that somebody on the way may have made, and the file is not taken. That
  is what TLS says, and stricter than most programs are.
- A machine goes from an address that is not kept closed to one that is,
  when a web server sends it there, and never the other way.
- A release is fetched by HTTPS only (`clara.system:upgrade :from`). What
  M15d built for plain HTTP stays for `clara.net:fetch`, for a web server
  on one's own computer: it is no way to publish, and it is not shut off.

## The rest of a network (decided in M17a, 2026-11-21)

- What a connection sends is looked after by the thread of the card.
  Until now whoever had something to say sent a piece and waited for the
  word that it had arrived, which does for a request and for nothing
  longer: the other side waits a while before it says that one piece
  has arrived, in case a second follows, so a piece went out every
  twentieth of a second at best. Now what is to be sent lies in memory
  of the connection's until the other side has it. Whoever says
  something puts it there, and the thread that takes what arrives sends
  more as the other side makes room, sends again what was lost, and
  gives up when nothing comes back. `say-bytes` still returns when all
  of it has arrived, which is what a request wants, so HTTP and TLS are
  as they were.
- That thread still waits for nobody, and it now also acts when nothing
  arrives: it looks at what time has brought about (`tend`) twenty times
  a second while there is a connection, four times while the machine has
  an address to keep, and once a second on a machine that has nothing to
  do with its network, which should pay next to nothing for having one.
  Since it cannot wait to learn which card has an address, it sends that
  question, drops what it meant to send, and comes to it again at its
  next turn.
- Bytes go out with the connection's lock held, because the memory that
  they lie in moves up when the other side says that it has some of
  them. So nothing waits for the network with that lock: whoever puts
  bytes there has asked who has the other side's address before, and
  inside the lock an address that nobody has claimed is an error and not
  a wait (`*waits*`).
- How much is on its way at once is a rough answer to a question that
  has careful ones (RFC 5681): ten pieces at first, one more for every
  word that more has arrived, half after the other side has said three
  times that it lacks a piece, one piece after a silence, and never more
  than the other side has room for. A piece that is missing goes out
  again as soon as the other side says so three times, and after a
  second otherwise, then two, then four; when more than one piece was
  lost, each word that some more has arrived sends the next that is
  missing (RFC 6582). A side that has no room is asked with one byte
  whether it has some again.
- A connection ends in the background. Whoever is done with one says so
  and goes: the word that this side is done is sent behind what is
  still to be sent, and sent again like any piece, the other side's
  word is taken, and then the connection is forgotten, or after as long
  as patience is when the other side says nothing. What arrives for it
  after its owner has gone is answered with the word that nobody takes
  it. The patience is the owner's: a thread that looks after the
  connections of others has its own bindings of `*patience*` and
  `*again*`, so each connection keeps the ones of whoever last used it.
- What other machines say about this machine's packets (ICMP) is
  anybody's to send, and is believed as far as it can be held against
  something that an outsider would have to guess. The word that a
  machine cannot be reached ends a connection that is beginning, when
  the word has that connection's number; it does not end one that is
  open. The word that a packet was too long makes the pieces of that
  connection shorter, which costs time and nothing else when it is a
  lie. The word that a connection is given up (TCP's own) is taken when
  it has the number that is expected next.
- The numbers that tell one exchange from another, the number that a
  connection counts its bytes from, the number of a question, the port
  that it is asked from, are from the device that makes numbers which
  nobody can guess, when the machine has one (lisp/random.lisp). They
  were worked out from the clock, which somebody who wants to put a
  word in from outside can do as well.
- A port that a connection spoke from rests for two minutes before
  another speaks from it (added with M18a, 2026-11-21, which found the
  need). The other side remembers a connection that is over for a while,
  by the two addresses and the two ports, so that a piece of it which
  comes late is not taken for something new; a beginning from the same
  port is such a piece to it, and gets no answer. A port that is picked
  by chance comes up a second time sooner than it seems: one time in ten
  among fifty connections to one place. Two minutes is what the other
  side's memory is at its longest in the systems that are met, and of
  16384 ports a hundred and thirty connections a second can be begun
  with that.
- The machine keeps its address by asking the server that gave it,
  from half the time on for which it was given. When the time is over
  without an answer, the address is given up, and whatever wants the
  network next asks for one as a machine does that never had one.
- The name servers are asked in turn, a second apart, and the next at
  once when one says that it cannot say or the word comes back that it
  takes no questions. An answer that says of itself that it was cut
  short is asked for again by TCP. What is known of a name is forgotten
  when the time is over that the answer gave it.
- The network that the tests make up learned the other side of each of
  these: it answers a ping and says when something cannot be reached or
  was too long, gives an address for a time and is asked for it again,
  has two name servers that can refuse, fail or cut an answer short,
  loses pieces that the machine sends, says how much room it has, and
  fails the run when more arrives than that. On a real kernel QEMU's
  network is at the other end, which brings about less of it; ROADMAP.md
  says which three things no kernel was seen to do.

## A machine that listens (decided in M17b, 2026-11-21)

- A connection is handed to a program as a stream, and a stream here is
  two functions, one that writes a string and one that reads a line. So a
  connection is lines of text to whoever has it. That is what the
  Internet's older protocols are made of, and it is all that the
  language can say about a stream; bytes that are no text would need
  another kind of stream, which is not here.
- Nothing is taken at a port until somebody says so (`serve`), and what
  is taken is handed to a function of the user's, each connection in a
  thread of its own. The card's thread answers the beginning of a
  connection, since that is something that is answered at once, keeps
  what TCP needs of it, and starts the thread when the other side has
  said that it heard the answer. Nothing of the user's runs in the
  card's thread. A port takes as many connections at once as it was told
  (eight), and a machine that asks for one more is told that there is
  none, which it hears at once, and does not wait for an answer that is
  not coming.
- What the function ends in, when that is an error, is kept and not
  printed: another side that goes away in the middle of a line is an
  everyday thing for a machine that listens, and the prompt is no place
  for it. `(clara.net:serving)` shows the last one.
- Reading takes from the front of what has arrived. The memory is put in
  order, what was not read moved to its front, when all of it was read
  or sixteen thousand bytes of it were; the room that the other side is
  told of is what is free behind what arrived, and when reading makes
  room where there was next to none, the other side is told at once, or
  it would wait for room that it never hears of.
- What is written is the connection's to send when the write returns,
  and not yet the other side's (the card's thread sends it, above). That
  the other side is gone shows at the next write or read. `close` says
  that this side is done, behind what is still to be sent.
- A machine reaches itself without the wire. A packet for an address of
  its own, or for 127.0.0.1, is put together in a page frame and left
  for the card's thread, which takes it as it takes what arrives: so one
  thread looks at everything that arrives, wherever it came from, no
  protocol calls itself, and no lock is taken twice. From the wire,
  nothing is taken that is for 127.0.0.1 or that says it is from this
  machine's own address.
- The ports are the world's and not the card's (`*doors*`). A world that
  is saved while it takes connections takes them again when it starts,
  on the card of that start; the connections themselves are gone, like
  every thread. For that the machine needs its address at once, which a
  thread asks for, so the start does not wait for a network that may say
  nothing.
- There is no web server, and no TLS for what the machine takes. What M15f
  wrote is the half of TLS that asks. A machine that hands out pages in
  the open is what Julio ruled out for ClaraOS's own publishing, so it is
  not put into the system by the way; ROADMAP.md has what the other half
  would take.

## IPv6 (decided in M17c, 2026-11-21)

- An address is a number when it is one of IPv4's and a list of eight
  numbers of sixteen bits when it is one of IPv6's. The language has no
  number of 128 bits, and a list is what it compares (EQUAL), prints and
  takes apart without help. Everything above the packets takes an
  address as it comes: UDP, TCP, the name servers, HTTP, TLS and the
  ports that take connections are written once, and only what puts a
  packet together or takes one apart asks which kind it has.
- The machine speaks IPv6 unless it is told not to (`clara.net:*ipv6*`).
  That costs a network that has none of it one question to the routers,
  when something first wants the network, and up to a second of waiting
  for an answer that does not come. It was that or a machine that has to
  be told which networks have routers.
- It makes its addresses itself (RFC 4862): the one that goes no further
  than its own network, and one on each network that a router names for
  that, each with its card's address as the second half. It does not ask
  first whether another machine has the same address, and it makes no
  address that hides the card; ROADMAP.md says what that costs.
- What neighbours and routers tell each other is believed only when
  nobody handed it on, which the number 255 says that a packet has left
  of the times it may be handed on: that is all that keeps a machine
  elsewhere from naming itself this network's router (RFC 4861).
- Which address of a name comes first is one rule: IPv6 when the
  machine's own address of that kind is one of the Internet's, IPv4
  otherwise. Under QEMU the machine's addresses of IPv6 mean something
  on a network that QEMU makes up, and whether the Internet is reached
  through them depends on the computer that QEMU runs on; the rule keeps
  a machine there on the road that it has always taken. When nothing
  takes a connection at the first address, the next is tried.
- A network with IPv6 alone is good enough: a DHCP server that does not
  answer is said once, and is not asked again for a minute.
- The network that the tests make up serves IPv6 without a second web
  server, name server or caller. What the machine sends by IPv6 is
  turned into the same thing over IPv4 before the code that knows only
  that looks at it, and what that code sends back is turned the other
  way, with the checksums put right for the other addresses both times.
  What only IPv6 has, a router's word, the neighbours' questions and
  ICMPv6, is written there as itself.

## Fonts of outlines (decided in M18a and M18b, 2026-11-21)

- A letter is a shape, and its picture is worked out when it is wanted. A
  font file has the outline of every glyph, in units of its own;
  lisp/type.lisp brings an outline to a size and gives every pixel a
  shade, how much of the pixel the shape covers, and the pixel takes that
  much of the colour of the text. So there is one font for every size,
  and an edge that slants is smooth. The console keeps its pictures of 8
  by 16: it is the first thing that works and the last that should stop,
  and it needs no file.
- The files are TrueType's: tables in a file, outlines of straight lines
  and of curves of the second degree. Fonts of that kind are to be had
  freely, in small files, and a curve of the second degree is cut into
  straight pieces with a handful of multiplications. Files of the other
  kind of outline are refused, in words. The programs in a file that fit
  a glyph to the pixels of a small size are passed over: the machine that
  runs them is more than everything else that is read of a file, and what
  it buys, sharper letters at a dozen pixels, is left for when that is
  what hurts most.
- What a shape covers of a pixel is worked out, and not sampled. Every
  straight piece of an outline is followed through the pixels that it
  crosses, and leaves in each how much of it the shape begins or ends
  there, with a sign for the way the piece runs; the sum along a row is
  each pixel's share. A piece is cut where it leaves a row and where it
  leaves a pixel, and each cut is worked out from the two ends of the
  piece, never from the cut before it: so the parts of a piece add up to
  the piece whatever the rounding, a closed shape leaves nothing behind
  it, and no row has a streak to the right of a letter, which is what a
  sum that is off by one gives.
- All of it is in whole numbers, the language having had no others then
  (floats came with 0.0.94). A place is a count of 256ths of a pixel,
  and a pixel that is covered is 131072, twice 256 times 256, so the
  arithmetic of a letter of 400 pixels stays far inside a fixnum. A place
  is rounded once, to the nearest 256th, the upper of two that are as
  near.
- A curve is cut into as many pieces as it takes for none to lie further
  than a sixty-fourth of a pixel from it, across or down. FreeType allows
  a sixteenth. The pieces lie inside the curve, so what they cut off
  makes a round letter lighter than it is: at a sixteenth that was a
  pixel in sixty of a round shape, at a sixty-fourth it is one in two
  hundred and fifty, for twice the pieces.
- The substrate lays the colour on, and Lisp says how much of it. One
  function was added to the three of "Drawing"
  (`clara.unsafe:blend-shades-32`): a colour over a rectangle of pixels,
  by a vector of shades, with the bits of a pixel that hold each part of
  a colour as arguments, so that it is right on any screen and can be
  tried without one. Everything else is Lisp, which the processor runs
  (M16b): ninety-five glyphs at 13 pixels are made in less than a tick of
  the clock where the processor is the computer's own.
- The picture of a glyph is a vector in the heap, an item to the shade,
  made when its character is first drawn in a font and kept for the
  font: beside it and not in it, so that a font which is the value of a
  form at a prompt prints as a line, its name, its file, its size and
  where its lines lie. It is not page frames, as a surface's pixels are:
  the pictures are many and small, and the collector takes the ones that
  are let go of. The price is a word for a number below 256. What the
  pictures were made from, the bytes of the file, is memory of one start.
  So a font comes back with a world that was saved, and the pictures of
  its glyphs are let go of at the next start, since the file may be
  another by then: the font holds the name of its file, finds the file
  again when it is next used, and makes its glyphs again.
- The fonts that come with the system are files of the system's
  directory, and the handoff reads them into memory with the system's
  Lisp, where `clara.unsafe:system-file` finds them. The window manager
  writes its letters when it starts, which in a world that was saved is
  before the system has asked which volume the machine was started from;
  and a machine with no disk that is known here has its letters all the
  same. Any other font is a file, read through the file system when a
  font is first made of it.
- They are the Go fonts, which Bigelow & Holmes drew for the Go project:
  a sans and a font of fixed width, each upright, bold, italic and bold
  italic, with Latin, Greek and Cyrillic letters, made for screens and
  for reading code, under a BSD license like the console's Spleen. And
  they are small, eight files in 1.3 MiB where the eight of DejaVu are
  four: a system is copied whole when a machine takes a newer one, and
  lies on its volume twice for a moment. There was no font with serifs
  until 0.0.60, whose third family is Serif ("The letters of a window",
  below).
- A font is a file at a size, in whole pixels, and a glyph moves on by a
  whole number of pixels, its own way rounded. So a letter looks the same
  wherever it stands, one picture of it serves, and the width of a string
  is a sum. The price is spacing that is the designer's only to the half
  pixel.
- There is one way to draw text. `clara.draw:draw-text` and `text-width`
  take a font as one more argument, and are what they were without it:
  lisp/type.lisp hands them its two functions when it is loaded, since
  lisp/draw.lisp is loaded before there are files to read a font from.
- The window manager writes the bar, the list and the titles in such a
  font, Sans at 13 pixels, whose line is 16 pixels high like the
  console's, so nothing else on the screen moved. Which font is a
  variable of the world's. On a machine whose system has no such file the
  letters are the console's, and it says so once: a font that cannot be
  read must not cost anybody the screen. For the same reason a glyph that
  cannot be read shows nothing and is no error, while a file that is no
  font is refused when a font is first made of it, where the refusal has
  somebody to go to.
- A file is somebody else's, so nothing in it is trusted. Every byte is
  asked for by its place and held against the file's length; every table
  against the file before anything is read from it; how many points and
  parts a glyph is put together of, how deep it is made of other glyphs,
  and how many pixels its picture has, against limits.
- It is tested against what it did not make. The pictures of shapes,
  against areas that the host tests work out with fractions, by cutting a
  polygon down to the square of each pixel. The reader, against font
  files that the tests put together byte by byte, right ones and wrong
  ones, of outlines that the tests know because they wrote them. And the
  files that come with the system, against what FreeType reads of them,
  to every point of every outline, in a table that a program printed
  (tools/fontcheck.c); FreeType's pictures were held against these by
  hand, and ROADMAP.md says what came of it.

## Sound (decided in M19a, M19b and M19c, 2026-11-22)

- The card is virtio's (lisp/sound.lisp, over lisp/virtio.lisp), the one
  family of devices with drivers here at the time, and QEMU has it: what
  the machine plays goes to the sound of the computer it runs on. UTM
  gives a machine another card unless it is told, one of Intel's, which
  is a driver of another family: registers of its own, a tree of parts to
  be asked what they are, and an interrupt by a message of the older
  kind. M21c wrote that driver ("Intel's sound card", below); until then
  the card was chosen by hand in UTM, as the keyboard was.
- Sound is taken, not sent. A program says what is to sound, which adds
  a voice to a list and returns; a thread of the card's puts the next
  hundredth of a second together out of every voice that is sounding and
  hands it to the card, whenever the card has room for one. The card is
  given four such periods before the first is played. The clock that
  moves threads on ticks a hundred times a second, so a thread that
  computes can keep the card's thread waiting for one of them, and a
  collection for part of another; with fewer periods ahead a gap would be
  heard, and with more a sound that is added to what plays would come
  later than the twentieth of a second that it comes now.
- Time is counted in frames and never read from a clock. A note is so
  many frames long, a voice is at such a frame, and a period is the next
  480 of them, however late the thread comes to it. So what is played is
  the same numbers every time, on a machine that is quick and on one that
  is emulated, and a test can hold them all against what they should be.
- It is all Lisp, and nothing was added to the substrate. Drawing has its
  loops over pixels in C (M11), and the fonts one more (M18a); since M16b
  the processor runs Lisp, and here the loops are a table looked up, two
  multiplications and some additions for each frame of a voice, of which
  every one has an instruction of its own. A voice costs half a
  thousandth of a second for a second of sound where the processor is the
  computer's own, and fifteen where it is emulated, with fifty-five more
  there, once for all voices, to write the frames where the card reads
  them.
- A wave is a table of 1024 numbers for one turn, gone through at the
  pace of the pitch: a place in it is a whole number and 1048576ths, and
  moves on by the pitch over the card's pace, to the nearest. No number
  is made between two of the table, which leaves a tone with what is not
  in it a thousand times fainter than itself. The sine is worked out
  when the file is loaded, by its series, in numbers with 28 bits behind
  the point, and every one of the 1024 is the nearest number to the real
  sine: the tests hold them against SBCL's. Noise is no table: a number
  held until the wave has gone round, and then the next of a row made by
  a rule, so that it is the same noise every time.
- A note comes up over 256 frames and goes down over its last 512, or
  over the largest halvings of those that are a quarter and a half of a
  short one. They are halvings so that the way up is a whole number of
  65536ths a frame, and nothing has to be rounded on the way. There is
  no other shape to a note: one that dies away, as a string that was
  plucked, is an instrument, and there are none yet.
- What the voices add up to is 67108864 times too large, a wave's number
  times how far the note is up times how loud its side is, and is
  brought back once for all of them, to the nearest, and kept at the ends
  of 16 bits where it is past them. A wave at its loudest goes a quarter
  of the way, so that four can sound together and be whole; a file at
  its loudest is as loud as it was made.
- How loud the machine is, is a variable of the world's
  (`clara.sound:*volume*`), which the card's thread reads for every
  period. So it holds for what is already sounding, and it is set and
  not bound: a binding is the thread's that made it.
- What is played returns at once, and `wait` is for whoever wants the
  end. Two things that are played one after the other therefore begin as
  far apart as the second took to be worked out, and `together` holds
  what is played inside it back until its last form is done, and hands it
  to the card in one piece.
- A melody is a list, since this is Lisp: notes by their names, each for
  a step, a list for the notes that sound together, a number at its end
  for how many steps. The language had no fractions then, so there are
  none in a melody: the tempo is how many steps there are to the minute,
  and a melody with shorter notes has a quicker tempo and its longer
  notes written as several steps.
- Stopping lets go of a note as its end would: the step is cut to where
  it is and ten thousandths of a second more, which is its way down. So
  nothing clicks, and nothing has to know how to fade.
- Whatever is played ends with a period of nothing. A card that is given
  no more may do as it likes with the last number that it had. And the
  card is told to stop when it has been quiet for three tenths of a
  second, not at once: what it was given last is still on its way to the
  loudspeaker, and one sound is often followed by the next.
- A machine without a card plays nothing, and that is not an error:
  every function gives NIL there. A sound is seldom what a program is
  for, and one that beeps when a key is pressed should not need to ask
  first. What is wrong with what was asked for, a note that is none, is
  an error on every machine. A card that stops answering is given up,
  said once, and from then on the machine is one without a card.
- A file of sound is a WAVE file of plain numbers, 8 or 16 bits, one
  side or two: what every program that makes sound can write, and what
  can be played by reading it. It is read whole into page frames, which
  are given back when the last frame has been played, and brought to the
  card's pace by going through its frames faster or slower than the card
  takes them, the nearest frame before each time. Nothing in it is
  trusted: every piece is held against the length of the file.
- A world that is saved has the tables in it and nothing of the card:
  the card, its thread and what it was playing are another machine's by
  the next start, which finds the card anew.
- It is tested against what it did not make. Under SBCL a card that the
  tests make up keeps every number that it is given, fails the run when
  it is asked out of order or given more than it was told to hold, and
  can play at its own pace, say no, or say nothing; and the numbers are
  held, every one, against a rule that works each frame out by itself,
  in fractions, from how far the wave has gone round by then, where the
  driver adds a step to the frame before. At a real kernel QEMU writes
  what each machine of `make test` plays into a file, tools/heard.py says
  what is in it, how long each stretch of sound is, how often it turns
  and how far it goes on each side, and the session has the lines that it
  is to say; the same forms played under SBCL give the same lines. And
  files that macOS's own converter made of its system sounds were played
  once, by hand, and came out of the card to the byte.

## Objects (decided in M20a, M20b and M20c, 2026-11-22)

- Common Lisp's object system is Lisp here, a file of the world
  (lisp/clos.lisp), and not a part of the substrate. An instance, a
  class and a method are structures, a generic function is a function
  that carries one (below), and what they hold are lists, vectors and
  closures: the heap has no kind of object for any of them, and a world
  that is saved holds its classes and its instances as it holds
  everything else. The substrate was given three things for it: a
  function that says what an object is (`%type-of`), a printer that asks
  Lisp what such a structure looks like, and SYMBOL-MACROLET; and since
  then a fourth, the word of a function that holds the structure which
  it carries. The other
  ways were an instance as an object of the substrate's own, which is
  more in C for nothing that can be seen yet; and the whole of it in
  lisp/boot.lisp with the rest of the language, which the evaluator would
  walk before it is compiled, twice at every start from the files, and
  whose texts the stress boot would go through with a collection at
  every call.
- Its names are Common Lisp's, symbols of COMMON-LISP, as they are in
  any Common Lisp: `defclass` in a program means the same symbol here and
  under SBCL. So lisp/clos.lisp is the second file that SBCL cannot load
  as it stands, after lisp/boot.lisp, and unlike that one it is tested
  there all the same: the host tests read it a form at a time into a
  package in which those names are symbols of its own, beside SBCL's
  object system, which is then the second opinion that nobody here
  wrote. One transcript, tools/objects.txt, is answered three ways: by
  this file under SBCL, by SBCL's own, and by a kernel at which
  `make test` types it; and classes, methods and redefinitions that
  chance picks are given to both systems under SBCL, which have to agree
  call for call. What that found before any kernel had run a line of it:
  a SORT that used up the list of a generic function's methods, which
  SBCL's does and ClaraOS's does not; and when an instance follows a
  class that was defined again, below.
- An instance is a structure of three slots: its class, the names of its
  slots in the order of their values, and the values in a vector of
  their own. The vector is apart because objects in the heap neither
  move nor grow, and an instance has to be able to get other slots: a
  class can be defined again, at the prompt, with instances of it in
  variables, and that is how programs are written here. The instance
  finds out when it is next used, by its names no longer being the ones
  that its class has, and is given a new vector: the slots that it had
  keep their values, the ones that are gone are dropped, the new ones
  begin as the class says. "Used" is a look at a slot or a call of a
  generic function with the instance. The standard asks only for the
  first; SBCL does the second too, so a slot that one definition took
  away is gone when a later one brings it back, and here it is the same.
- A class does not know the classes below it. A number goes up when a
  class is defined again, and every class and every generic function
  remembers at which number it last worked out what it keeps: a class
  its precedence list and its slots, a generic function what its methods
  come to. Whoever finds the number moved on works that out again, when
  it is next asked. A list of the classes below would have to be kept
  right for classes that go away, with the package of an application
  that is unloaded, and nothing here could say when they do.
- An instance can be given another class (CHANGE-CLASS, Julio's issue
  #69), and stays the object that it is: the same structure, with another
  class, other names and another vector. What it keeps goes by name. A
  slot that the new class gives each of its instances, and that the
  instance had under that name, holds what it held, or nothing when it
  held nothing, also when the instances of the old class had that slot
  between them; the other slots of the new class are new to it, and what
  it had besides is dropped. Then UPDATE-INSTANCE-FOR-DIFFERENT-CLASS is
  called with the instance as it was and as it is, and the method that
  comes with the system fills the new slots the way SHARED-INITIALIZE
  fills any, from the keywords that CHANGE-CLASS was given or from what
  the class says. Both are generic functions, for a program's methods.
  The instance as it was is a second instance, of the old class, with
  the old names and the old vector: three words, and nothing is copied.
  SBCL makes that one where it is gone when the call returns, as the
  standard allows; here it is in the heap like everything else, and a
  method that keeps it has an instance of the old class. Only an
  instance of a class that DEFCLASS made can be given another class, and
  only such a class: a class is no such instance, although its own class
  has STANDARD-OBJECT above it here and in SBCL, which goes through with
  it and has lost the class.
- A change that does not come back leaves the instance as it was. The
  standard has the instance changed first and the keywords looked at
  afterwards, by a method of that generic function. Left at that, a
  keyword that was typed wrongly would leave an instance of the new
  class whose new slots have no value, and the same form typed again,
  rightly, would not fill them: they are not new the second time. So the
  old class, the old names and the old vector are put back when
  UPDATE-INSTANCE-FOR-DIFFERENT-CLASS is left in any other way than by
  returning, by an error in a method of a program's or in the form for
  a slot's first value as well. SBCL does the same.
- The same goes for an instance that is brought up to a class which was
  defined again. Bringing it up ends in a call of
  UPDATE-INSTANCE-FOR-REDEFINED-CLASS with the instance as it is now,
  the names of the slots that are new to it, the names of the ones that
  went, and what those held, a name and a value in turn. The method that
  comes with the system fills the new ones, which is all that happened
  until 0.0.72, and a method of a program's can carry something over
  from a slot that went. When that call does not come back, the instance
  is put back as it was, and the next look at it brings it up again:
  until 0.0.72 a form for a slot's first value that failed left the
  instance with its new slots empty for good. The price is that every
  look at such an instance fails until the method, or the class, is put
  right, which is SBCL's way too. The other way, the instance brought
  up whatever the method does, loses what the slots that went were
  holding to a mistake in a method. What says the error has its text by
  then (`make-condition`), so the instance is written in it as it was
  inside the call, and writing it does not bring it up again.
- The names in those lists come in the order in which the class has its
  slots, where SBCL has each list the other way round. A slot that went
  without a value is among the ones that went, as the standard says, and
  SBCL leaves it out; and a slot that stays and had no value still has
  none, as the standard says, where SBCL counts it among the new ones
  and fills it. tools/objects.txt asks both systems for what they answer
  alike, and the host tests ask lisp/clos.lisp alone for the rest, with
  SBCL's answers beside them.
- MAKE-INSTANCES-OBSOLETE has the instances of a class brought up once
  more without the class being defined again, and the instances of every
  class below it, as in SBCL. A class does not know the classes below
  it, so this is done with the number as well: the number goes up, the
  class keeps the number at which it was told, and a class that works
  out what it keeps takes a new vector of names when it, or a class
  above it, was told since it last did. An instance then finds that its
  names are no longer the ones of its class, as after a new definition.
  An instance that is made afterwards has the new vector and is not
  brought up, where SBCL brings it up as it is made.
- Which keywords such a call takes is asked of the methods that it comes
  to, as when an instance is made: for CHANGE-CLASS the methods of
  UPDATE-INSTANCE-FOR-DIFFERENT-CLASS and of SHARED-INITIALIZE that fit,
  for an instance that is brought up those of
  UPDATE-INSTANCE-FOR-REDEFINED-CLASS and of SHARED-INITIALIZE, and for
  REINITIALIZE-INSTANCE its own and SHARED-INITIALIZE's. Until 0.0.72
  REINITIALIZE-INSTANCE asked the methods of INITIALIZE-INSTANCE in
  place of its own: a keyword that a method of REINITIALIZE-INSTANCE
  takes was refused, and one that only a new instance takes was taken.
- A generic function is a function: the one that is called under its
  name, which hands DISPATCH the arguments in a list. What the
  methods that fit come to is one function of that list, made when
  arguments of some classes first arrive and kept under those classes,
  as many of them from the left as any method looks at; for a generic
  function with a method for one particular object, an EQL, nothing is
  kept, and it is worked out at every call. A call costs a list for its
  arguments and a walk through what is kept, which is what a first
  version costs and is measured in ROADMAP.md; a method could be reached
  without either, and the roadmap says how.
- That function carries a structure with what a generic function keeps:
  its name, its parameters, its methods and what they come to (Julio's
  issue #66). Until 0.0.69 the structure was the generic function, and
  the function an ordinary one beside it: DEFGENERIC gave back an object
  that could not be called, `#'area` was a plain FUNCTION to CLASS-OF,
  and a method for GENERIC-FUNCTION was never chosen for it, where
  Common Lisp has one object for both. So a function has a word for a
  structure to carry (`struct lisp_function`, kernel/lisp/lisp.h), and
  the substrate two functions that read and write it
  (`%FUNCTION-STRUCTURE`, `%SET-FUNCTION-STRUCTURE`). For such a
  function `%TYPE-OF` says the type of the structure, which makes it a
  STANDARD-GENERIC-FUNCTION to CLASS-OF, a kind of GENERIC-FUNCTION and
  of FUNCTION; and the printer leaves it to PRINT-OBJECT as it leaves
  the structure, so `#'area` and what DEFGENERIC gave back are written
  as the one thing that they are, `#<STANDARD-GENERIC-FUNCTION AREA
  (2)>`. A call does not look at the word: the evaluator, the machine
  that runs compiled code and the code for the processor go into the
  function as they went into it before. The structure stays inside
  lisp/clos.lisp. A program is given the function wherever it is given a
  generic function, by DEFGENERIC and as the first argument of
  NO-APPLICABLE-METHOD and NO-NEXT-METHOD, and the name's function is
  all that says whether a name has one: nothing is kept on the name's
  property list any more. Where the printer can ask nobody, in an error
  of the substrate's, such a function is `#<FUNCTION AREA>`, which it is
  as well, and which has the name.
- The other ways. A kind of function of its own, beside the five, would
  have to be known wherever a function is called, and code for the
  processor goes to a function's instructions without asking what kind
  it is. An object that is a structure and can be called, which is how
  other Lisps have it (a funcallable instance), is the same word seen
  from the other side, with the call to teach in place of the type and
  the printer. And a table in Lisp from functions to structures would
  be asked at every CLASS-OF of a function, and would hold on to every
  generic function for good, since nothing here lets go of a key that
  only the table has. The word is eight bytes in every function. An
  image is laid out differently for it (`FORMAT`, kernel/lisp/image.c),
  which no machine notices: a world is started by the system that saved
  it and by no other.
- Methods are put together in the standard's standard way, the method
  combination STANDARD, unless DEFGENERIC names another (below): the
  :AROUND methods, then the :BEFORE methods, the most specific method
  with its CALL-NEXT-METHOD, and the :AFTER methods. A method is a
  function of the arguments; one whose body names CALL-NEXT-METHOD or
  NEXT-METHOD-P is given two things before them, the arguments as a list
  and the chain of methods that it is the first of, and is the only kind
  that makes a closure when it is called.
- A method combination is a way of putting together the methods that fit
  a call, and there are others than the standard one (Julio's issue
  #68): the nine that Common Lisp has built in, `+`, `and`, `append`,
  `list`, `max`, `min`, `nconc`, `or` and `progn`, each of which calls
  every method that fits and hands their values to that operator; and
  whatever DEFINE-METHOD-COMBINATION defines, in its short form with an
  operator of one's own, and in its long form, where a program says
  which groups the methods are sorted into and writes the form that a
  call comes to. Until 0.0.71 DEFGENERIC refused `(:method-combination
  +)`, and DEFMETHOD a method with `+` before its parameters. Every
  combination but STANDARD works the way the standard describes it: the
  methods that fit are made into a form, `(+ (call-method one)
  (call-method other))`, in which CALL-METHOD stands for the call of a
  method and MAKE-METHOD for a method that is made of a form, and that
  form is evaluated, which here means compiled, into a function of the
  arguments. The function is kept under the list of methods that it was
  made of, beside what a generic function keeps under the classes of
  its arguments: one with a method for a particular object keeps
  nothing under classes, and would evaluate a form at every call.
  STANDARD has no form. Its function is put together of closures as it
  was, since it is what nearly every call goes through, and a call
  there costs what it cost.
- The other ways. The nine could have been closures as well, a loop
  over the methods for each operator, with no form to evaluate. But
  three of the operators are no functions (AND, OR and PROGN), the short
  form can name any operator, and the long form is a form by its
  definition: the form would have been there anyway, beside nine loops
  that say the same thing. And the form could have been walked by
  something that knows CALL-METHOD and a few words more, which is an
  evaluator of its own for a language that the standard leaves open,
  since the body of a long form may write any form at all. EVAL was
  there, and what it makes is compiled like everything that is typed.
- A method whose words before its parameters have no place among the
  methods of its generic function is refused when it is defined: under
  STANDARD anything but :BEFORE, :AFTER and :AROUND, under a combination
  of the short form anything but its name and :AROUND, under one of the
  long form what none of its groups takes. The standard leaves the
  moment open, and SBCL waits for the first call that such a method
  fits; here a mistake is said where it is made, as it was for STANDARD
  before. It cannot always be seen then: a group of the long form can
  ask a function that is not defined yet, and a combination can be
  defined again while generic functions with methods have it. So the
  call looks again, and names the method that is in the way.
  This changed in 0.0.235: DEFMETHOD accepts such a method, and only
  the call rejects it (issue #601, "Eleven language items and two test
  issues", below).
- DEFGENERIC says how the methods are put together, and in which order
  the arguments count (`:argument-precedence-order`), also by saying
  nothing: a generic function that is defined again without the option
  is back at STANDARD, and at left to right. SBCL leaves the combination
  what it was when the option is not there, and puts the order back. A
  form that is typed takes the place of the one before it in the text
  that is kept, and a world that is made again of that text has what
  the last form says: with SBCL's reading, the world in which it was
  typed would have had something else.
- A DEFGENERIC lets go of the methods that have no place under the
  combination that it names: the ones with nothing before their
  parameters when a generic function is given `+`, the ones with `+`
  there when it goes back to STANDARD. The standard keeps them, and so
  does SBCL, where every call that such a method fits then fails. Here
  that would be for good: a method with those words is refused from
  then on, so none can take its place, and nothing takes one method
  away yet (issue #263; FMAKUNBOUND, since 0.0.74, takes the generic
  function with all of them). The first version of this piece kept
  them, and a
  generic function that had been given methods for two combinations in
  turn could not be called under either. What decides it is the text
  again: a world that is made again of what was typed refuses those
  methods as their forms are loaded, so the world in which the
  DEFGENERIC was typed is without them too. The methods that have a
  place stay, an :AROUND method across any change between STANDARD and
  a combination of the short form. What is left for a call to find is a
  method whose place went when its combination was defined again, and
  one that a function of the long form says no to which was not there
  when the method was defined; the call names it, and a DEFGENERIC of
  its generic function lets go of it. The methods that an earlier
  DEFGENERIC defined with `:method` stay as well, which is another
  matter and issue #268 (done in 0.0.313).
- A combination that is defined again moves the number that a class
  moves when it is defined again, so every generic function works out
  anew what its methods come to, the ones with that combination among
  them. The ten that the language begins with cannot be defined again,
  and no other name of the system's can be defined as one: the standard
  does not let a program make a method combination of a symbol of
  COMMON-LISP. NCONC came with all this, in lisp/boot.lisp: it is one of
  the nine operators, and the language did not have it.
- The classes that the language begins with are the standard's, under
  the standard's names, and one more: FIXNUM, below INTEGER, which is
  the class of every integer (Julio's issue #67). The standard has
  FIXNUM as a type and names no class for it, and until 0.0.70 the class
  of 5 was INTEGER here on that ground: a method for FIXNUM is a program
  that runs under one Common Lisp and maybe not the next. But the Common
  Lisps that such programs are written against have the class, all four
  that were asked, SBCL, CCL, ECL and ABCL, and a program with a method
  for FIXNUM was refused here where each of them takes it. A method for
  INTEGER fits every integer as before, and is still the one that the
  standard promises. Until 0.0.158 every integer was a FIXNUM, because
  there were no larger ones: the substrate says INTEGER of each, and
  CLASS-OF and a call make the class FIXNUM of that (`class-of-kind`,
  lisp/clos.lisp). Since then a longer integer is of another class below
  INTEGER, BIGNUM in those four, and the substrate says which an integer
  is ("Integers of any length", below). TYPEP takes FIXNUM as it takes
  any class. TYPE-OF was the name
  of the class, so the type of 5 was FIXNUM, where the four say four
  things, `(INTEGER 0 4611686018427387903)` in SBCL: a type in a list,
  which TYPEP knows here since 0.0.78 (below) and TYPE-OF did not
  give until 0.0.145 ("Arrays, bit vectors, and TYPE-OF as SBCL answers
  it", below). A type that DEFSTRUCT made and a type
  of condition are classes, made when they are first asked for; what has
  no class of its own, a thread, is a T. A method can be written for any
  of them. Only a class that DEFCLASS made can have a class below it,
  and there is one kind of such class: of the metaobject protocol there
  are the readers (below, since 0.0.76), and not the half that makes
  other kinds of class (#299). (Classes of classes are there since
  0.0.183: "Classes of classes", below.)
- MAKE-INSTANCE refuses a keyword that fills no slot and that no method
  of INITIALIZE-INSTANCE or SHARED-INITIALIZE takes, as the standard has
  it: that is what finds a keyword that was typed wrongly.
- A call of any other generic function is held against the keywords of
  the methods that fit it (Julio's issue #71): it may have the ones that
  those methods take and the ones that DEFGENERIC names, and any other
  is refused before a method has run, unless the call says
  `:allow-other-keys` with a true value, the first time that it says
  it, or one of those methods or the generic function says
  &ALLOW-OTHER-KEYS. That is the standard's rule (7.6.5), and until
  0.0.75 nothing looked: every method is made to take any keyword, so
  that it can be given the ones of the other methods, and a keyword
  that was typed wrongly went through in silence. The look is where the
  methods that fit are put together (`effective`), a function around
  what they come to, and only where the generic function or one of
  those methods says &KEY: a call of any other generic function pays
  nothing for it, and a method with &REST and no &KEY has no say, as
  the standard has it. SBCL looks in fewer places: only where the
  generic function's own parameters say &KEY, so one that DEFGENERIC
  gave `&rest` and nothing else takes any keyword there, whatever its
  methods say. The standard's "an error should be signaled" is followed
  here; what runs here runs there. The generic functions that the
  language itself has for making and changing an instance say `&key
  &allow-other-keys`, as the standard writes them, since their keywords
  are held against the slots as well, by `check-initargs`. A generic
  function that a DEFMETHOD makes, there being none, takes its
  parameters from the method without the method's keywords, `(thing
  &key)`, as SBCL does: the keywords are that method's, and a call that
  it does not fit is not to take them for its sake. Whether the
  parameters of a method fit the generic function's is still asked by
  their number alone (#298).
- The printer asks. It is in C, and goes through an object twice, once
  to count the characters and once to store them, so it cannot call
  Lisp in the middle: a method of PRINT-OBJECT would run twice, and
  could say something longer the second time. So a structure whose
  type's name is marked is left out of a first round and noted; then
  Lisp is asked for the text of each (PRINT-OBJECT into a string), in
  the order in which the printer came to them, and the two rounds of
  before follow with those texts in place. That
  happens in the functions that make a string for Lisp, PRIN1-TO-STRING,
  PRINC-TO-STRING and FORMAT, so an instance is written by its method
  wherever it stands, at the prompt, in a list, in the text of an error
  that a program signals. Where nobody can be asked, in what an error of
  the substrate's says, it is `#<STANDARD-OBJECT {40000012A458}>`, the
  type of the structure and its address. The marked types are the six
  of lisp/clos.lisp, and any structure's type for whose class a method
  of PRINT-OBJECT is written.
- The same goes for a condition and for more than one type at a time
  (Julio's issue #73). A method of PRINT-OBJECT for a type of condition
  puts the mark on that type's name, and the printer leaves a condition
  to Lisp when its type has the mark or a type above it has, which it
  finds by the parents that DEFINE-CONDITION leaves on the name: a type
  that is defined below it later needs nothing, and neither does one
  that was there before the method. Three names stand for more than a
  type: a method for STRUCTURE-OBJECT marks that name, and every
  structure is Lisp's to write then; one for FUNCTION does it for every
  function; and one for T for both, and for every condition. The
  printer looks at those three only where it can ask somebody, so what
  an error of the substrate's says of an object is what it always was.
  An integer, a list, a string and a symbol are the printer's own
  whatever method there is: a method for INTEGER is taken and never
  asked, and to ask for every object would be a call of Lisp for every
  number in a list. The method of lisp/clos.lisp for everything, which
  a method of a program's hands on to with CALL-NEXT-METHOD, gives the
  printer's own words without asking the printer for what the printer
  would hand straight back: a structure with its slots, made in Lisp,
  and a condition or a function as the substrate writes one when it
  asks nobody (`%PLAIN`). A method of PRINT-OBJECT is not told whether
  it writes for a person or to be read back: there is no
  `*print-escape*`, and the printer does not say which round it is in
  to what it asks. So a method writes one text for `~A` and `~S`, as an
  instance's always did, and a condition's method that hands on gets
  the words that are read back, its type and what it says (#301).
  (Since 0.0.155 `*PRINT-ESCAPE*` tells the method: "The printer's
  variables and `*READ-BASE*`" below.)
- What a type of condition says for itself (`:report` of
  DEFINE-CONDITION, the same issue) is made when the condition is made,
  like what FORMAT makes of the control string of a SIMPLE-CONDITION,
  and is the condition's text from then on: a condition is its type,
  what it says and its slots, and the printer needed nothing new for
  it. The report is a string, or a function of the condition and a
  stream, as a LAMBDA form or by its name, kept on the property list of
  the type's name; a type says what the nearest type above it says, in
  the order in which DEFINE-CONDITION names them, and SIMPLE-CONDITION's
  own report is the control string, so a type below it that has a
  report says that and one that has none says what FORMAT makes. Common
  Lisp has the function called when the condition is written, by the
  method of PRINT-OBJECT that every condition has. Here that would be a
  call of Lisp for every condition that is written, by a printer that
  asks only for what a method was written for, and a condition's slots
  do not change after it is made, so the words would be the same. What
  differs: a report function is given a condition that says nothing
  yet, and is not the one that is signalled; it runs for a condition
  that is handled and never written; and an error in it is an error of
  making the condition (#302). A method of PRINT-OBJECT for the type comes
  before the report, as in Common Lisp.
- An instance is written as `#<ACCOUNT {40000012A458}>`: the name of its
  class and the address at which it lies, in hexadecimal between braces,
  the way SBCL writes one (Julio's issue #65: two instances of a class
  looked the same wherever they were written). The address is what
  `:identity t` of PRINT-UNREADABLE-OBJECT writes, of any object, last
  before the `>`, and the method of PRINT-OBJECT for STANDARD-OBJECT
  asks for it. It is the object's own for as long as the object is
  there: nothing in the heap moves, and a world that was saved comes
  back with every object where it was. So two instances never show the
  same text, and one shows the same text every time, in a world that
  was started again too. The substrate's part is one function,
  `%ADDRESS`, and the printer in C writes the same number where it can
  ask nobody, so that an error of the substrate's says which instance it
  met. An integer, a character or a single float is a word by itself and
  lies nowhere:
  `:identity` writes nothing for one.
- The other way would have been a number counted for each class,
  `#<ACCOUNT 2>` for the second account that was made. It comes out the
  same at every run of a session, which the address does not, at the
  price of a word in every instance, and it says nothing of an object
  that is no instance, which `:identity` is asked about as well. The
  address won because it is what the standard means by the word and
  what every Common Lisp shows. Its price is paid in the tests: an
  address is another on every machine and at every boot, and with a
  change to anything that makes an object before it. So nothing that is
  compared has one. tools/boottest.sh and the host tests take whatever
  digits stand between braces before a `>` for `{...}`, in what a
  session has and in what was answered: a session writes
  `#<ACCOUNT {...}>`, the manual an address as a screen showed it, and
  both are held to everything but the number. That two instances differ
  and one stays the same is asked in Lisp, of the texts themselves
  (tools/objects.txt), and that the digits are the address, at a kernel
  (tools/resumed.txt).
- A function that SETF writes with has the name (SETF name) in Common
  Lisp. Here it lives in a symbol of its own, in no package, that the
  name keeps on its property list, and every form that takes the name
  of a function takes that symbol for such a name: DEFUN, FUNCTION, FLET
  and LABELS in the evaluator and in the compiler, FBOUNDP, COMPILE and
  DISASSEMBLE (Julio's issue #70), and DEFGENERIC, DEFMETHOD and the
  accessors of a class, which were the first to make such functions.
  Below those forms nothing knows of the name. The machine has no
  instruction for it, a call of the function is the call of a symbol's
  function like any other, and a function of FLET's is in the frame, or
  among the functions that the compiler has in sight, under that
  symbol. The function itself carries the name as it was written, which
  is what the printer, an error and FUNCTION-LAMBDA-EXPRESSION say, and
  the block around its body has the second word of it. SETF calls the
  symbol for a place that begins with a name which is no macro's and has
  no writer of the older kind (DEFSETF): as a call like any other when
  the name has such a symbol as the SETF is expanded, which is how the
  function of an FLET around the form is the one that is called, and by
  looking for the symbol when the form runs otherwise, so a function can
  be compiled before the class whose accessor it writes with. The two
  say it differently when there is no function: "the function (SETF
  NAME) is not defined", as a call does and as SBCL does, once (SETF
  name) has been written where a function is named, and "SETF does not
  know the place", as before, for a name that never was. Considered and
  not done: the name as a constant of the code, for the machine to find
  the symbol by, which is one look at a property list for every place
  that is written, two instructions that take another kind of constant,
  and code for the processor that has to learn of it; and the words of
  a call for every unknown place, which is simpler and is what Common
  Lisp says, and changes what a mistyped place has said here since SETF
  was there.
- What a class, a generic function, a method and a slot are made of can
  be asked (Julio's issue #72, the first of its two halves): 22
  functions, the readers of the metaobject protocol under the names that
  the protocol gives them, in a package of their own, CLARA.MOP, as SBCL
  has them in SB-MOP. A program that inspects, or that writes instances
  to a file, is written with those. They are in a package of their own
  and not external names of CLARA.CLOS because six of the names are what
  the structure of a class calls its own readers there
  (`class-precedence-list`), and those give what the class last worked
  out, which is not what it is once a class above it was defined again:
  the ones of CLARA.MOP ask the class as it is now. They are ordinary
  functions over what lisp/clos.lisp keeps, and each gives a list that
  is the caller's own, so that a program which sorts one does not take
  the class apart. A method for one particular object says the list
  `(eql object)` where the protocol has an object of a class of its
  own; a slot is the structure that the class keeps of it, written
  `#<SLOT OWNER>`, the same kind for a slot of a class's own definition
  and for one of an instance, where the protocol has two classes; and
  how the methods are put together is the structure of the combination,
  written `#<METHOD-COMBINATION STANDARD>`. A slot keeps more for it
  than it did: the form that it begins with beside the function, what
  `:type` said, which is still held against nothing, and the names of
  the functions that read and write it. The second half of the
  protocol is not here: classes of classes (`:metaclass`) and the
  generic functions that such a class has methods for, which would make
  generic functions of what this file calls directly, the look at a
  slot among it (#299; there since 0.0.183 for a class of a class of a
  program's, "Classes of classes", below). Nor is every reader: a class does not know
  the classes below it or the methods that are for it, so there is no
  `class-direct-subclasses` and no `specializer-direct-methods` (#300).
- A name has one function, and a generic function does not take the
  place of another kind without a word (Julio's issue #75). A DEFMETHOD
  or a DEFGENERIC for a name that has an ordinary function, or a macro,
  is refused, as the standard asks and as SBCL does; until 0.0.74 the
  function went, and the first sign of it was a call that no method
  fitted. The way to a generic function under such a name is
  FMAKUNBOUND, which came with the refusal: to refuse with no way on
  would have left the name to the DEFUN for good. It takes the function
  of a name away, or its macro, or its generic function, for a symbol
  and for (SETF symbol), and refuses a name of the system's, which is
  what the machine runs on. The other two choices were to go on and say
  so with a warning, and to leave it. A warning is a line that scrolls
  past, and the function is gone all the same. SBCL warns the other way
  round, where a DEFUN takes the place of a generic function, and that
  way stays as it was here: taken, like any DEFUN for a name that has a
  function. A class whose definition names an ordinary function for a
  slot is refused before anything of it is changed, where SBCL fails
  with the class defined. What is kept as text follows the world:
  `(fmakunbound 'name)` typed at a prompt takes out of
  /home/defined.lisp what gave the name its function, the DEFUN or the
  DEFMACRO, the DEFGENERIC and every DEFMETHOD of it, so that a world
  which is made of the text has no function there either, and takes the
  method that was refused for the DEFUN's sake. What a DEFCLASS made for
  a slot is not taken out: the class is in the text, and a world that
  is made of it has the reader again (#308).
- SYMBOL-MACROLET is a special form of the evaluator's and a converter of
  the compiler's, which WITH-SLOTS and WITH-ACCESSORS are written with:
  a name stands for a form, where it is evaluated and where it is set.
  The compiler makes nothing for it, the name being a form wherever it
  is in sight. The evaluator keeps such names in a frame of a kind of
  its own and looks for a variable in both kinds; that it found a form
  it says by the lowest bit of the address it gives back, so that the
  function which evaluates a form inside a form, and has a frame on the
  stack for each, has no word more than before.
- TYPEP, TYPE-OF, TYPECASE and ETYPECASE came with it, since a class is
  a type and nothing here asked what type an object is of before. They
  are Lisp over CLASS-OF, and know the classes, a few names that are
  types and no classes, and the types that are put together of others.
- The rest of what Common Lisp has for types (Julio's issue #74): the
  types of numbers and of arrays in TYPEP, `(integer 0 9)`, `(mod 10)`,
  `(unsigned-byte 8)`, `(vector character 3)`, `(simple-vector 3)`,
  `(array t (*))`, `(string 3)`, and `(cons integer string)`; DEFTYPE;
  CHECK-TYPE; COERCE; and SUBTYPEP. They are in lisp/clos.lisp with
  TYPEP, since a class is a type and the file is where types were. All
  of them go by one form of a type, which `canonical` makes of the type
  as it is written, so that what a name or a list means is said in one
  place.
- A type means what it means in Common Lisp, also where this system has
  less than the language. Every integer here is a FIXNUM, every array a
  vector and a simple one, and a number is an integer or, since 0.0.94,
  a float; SUBTYPEP still says that INTEGER is not inside FIXNUM, VECTOR
  not inside SIMPLE-VECTOR, and REAL not inside the integers and the
  floats, as SBCL does. A program that asks is asking about the
  language, and the answers stayed true when the arrays that grow, the
  larger integers and the ratios came. What is the system's own shows in two places: a string is a
  vector of characters and nothing else, where SBCL has more kinds of
  string, and the elements of an array are characters or anything,
  since no vector here is made for one kind of number.
- SUBTYPEP works with sets. A type is made into the set of its objects,
  in seven parts for the seven kinds that a type can tell apart one by
  one: ranges of integers, with the integers below and above the ones
  that there are as two parts of their own; the characters, the
  keywords and the other symbols, each as the ones that are in or the
  ones that are out; the conses, as products of a set for the CAR and
  one for the CDR; the arrays, by what they hold, whether they are
  simple, and their lengths; and everything else by classes, as the
  objects that are of some classes and of none of some others. One
  type is inside another when nothing is in the first and outside the
  second. The other way would have been rules, a class against a class
  by the precedence list, a range against a range, and NIL and NIL for
  the rest: shorter, and wrong or unknowing as soon as OR, AND and NOT
  come into it, where `(subtypep '(and integer (not (integer 0 9))) '(or
  (integer * -1) (integer 10)))` has an answer.
- What it does not know, it says: the second value is NIL. A type that
  has no set, what a function of SATISFIES says, a MEMBER of an object
  that is one of endlessly many alike, a range that ends past the
  integers here, is given a set that is too large or one that is too
  small as the question needs it, and the answer is certain only when
  it holds even so. Two classes of a program's that neither is a kind
  of the other may get a class below both one day, and so may two
  types of condition: whether something is of both is not known, as in
  SBCL. A MEMBER on the left is asked object by object, which SBCL does
  not do for SATISFIES. A range of REAL or RATIONAL is known for its
  integers and no further, and an array of more than one dimension as
  no vector and no further: there some answers are NIL and NIL that
  the standard wants known (#304). Since 0.0.145 such an array is known
  by its number of dimensions too ("Arrays, bit vectors, and TYPE-OF as
  SBCL answers it", below). Since 0.0.257 SUBTYPEP counts out the
  ratios and the floats of a range ("SUBTYPEP with ranges", below).
- CHECK-TYPE signals a SIMPLE-TYPE-ERROR, which is a type of the
  language's that came with it: the error holds the value and the type
  for a handler, and says the place, the value and the type, or what
  the string says in the type's place. It offers the restart
  STORE-VALUE since 0.0.112 (#305): the value that the restart is
  invoked with is stored in the place, and the place is looked at
  again. COERCE makes sequences of
  sequences, a character of a string or a symbol of one letter, and a
  function of a name or a LAMBDA form; there is no number to make of
  another. DEFTYPE keeps a function on the name that gives the type
  that the name stands for, with the parameters of a function and `*`
  for one that is left out; a name of the system's and the name of a
  class cannot be defined as a type.
- What is typed is kept as text (above), a form taking the place of an
  earlier one that defined the same name. The methods of a generic
  function all begin with the same two words, so each is told apart
  there by what is before its parameters and by what each parameter is
  for: without that, a world made again after an upgrade would have had
  the last method that was typed and no other.

## The Universal Serial Bus (decided in M21a and M21b, 2026-11-22; hubs, the older controllers and disks on 2026-11-29)

- Three kinds of controller are driven. xHCI, the newest, is what UTM
  gives a machine that it virtualizes on Apple silicon, with a tablet, a
  mouse and a keyboard at its ports, and what QEMU has for either
  processor: lisp/usb.lisp, which also has everything that is the same
  for all three. EHCI and UHCI, the kinds before it, are what UTM gives a
  machine that it emulates as x86_64 (issue #87): one controller of the
  first kind, for devices of the fast kind, and three of the second
  beside it that share its ports, for the slower ones. Each is a file of
  its own, lisp/ehci.lisp and lisp/uhci.lisp, as Intel's sound card is
  beside virtio's: a file that is the controller and nothing else, with
  the same eleven functions under the same names, which lisp/usb.lisp
  calls through one macro (`older`). The fourth kind, OHCI, which no
  machine here has, is named in the report and left.
- The two older kinds are looked at, and not heard from. They raise an
  interrupt line and have no message to send, and messages are the
  interrupts that this system takes (kernel/interrupt.c): a line would
  need the tables that say which line a device has, which are a program
  of the firmware's to be run. So their interrupts stay off, and the
  controller's thread looks by itself: every hundredth of a second for
  reports while a keyboard or a mouse is listened to, four times a
  second otherwise, and four times a second at the ports, which is how
  a device that is plugged in is found. A request, or bytes in bulk, are
  waited for by the controller's own count of frames for the first four
  thousandths of a second, since most are answered in the next frame,
  and a hundredth at a time after that. A machine without such a
  controller pays nothing for any of it; one with a keyboard at such a
  controller has a thread that wakes a hundred times a second (issue
  #341 is the interrupt line). A controller of the kind UHCI has its
  registers at I/O ports, so it is a controller of x86_64 here (issue
  #348).
- A file of an older kind knows nothing of devices. It opens a way to an
  endpoint, is handed what is to go there as a list of stages, the eight
  bytes of a request, bytes that come, bytes that go, and says how it
  went when it is asked: the code that a controller of the newest kind
  would have said, and a count of bytes. What a request is, which address
  a device has and what a report means is lisp/usb.lisp's, once for the
  two. The address is the lowest that no device of the controller has,
  given by the request that the specification has for it, where a
  controller of the newest kind gives addresses itself.
- A controller of the kind EHCI is started before the ones of the kind
  UHCI, whatever their places on the bus. Until it is told otherwise the
  ports that the two share are the slower controllers', so started the
  other way round every device would be found by them, lost, and found
  again. A port at which a reset shows a slower device is handed on to
  the controller beside it, which finds the device at its next look.
  What it takes back by itself when the device is pulled out is QEMU's
  doing, and a real controller's is untried (issue #342).
- What did not start is switched off at its port, behind a hub and at
  the older kinds. It would otherwise go on answering, at the address 0
  or at an address that is given out again, in the place of the next
  device: the controller of the tests showed it, where two devices
  answered one request.
- The memory that the older kinds are given has addresses of 32 bits.
  The allocator hands out the lowest page frames first, so on the
  machines here it has: one that lies higher is refused in words, and
  nothing is copied to a lower place (issue #347).
- Nothing is taken over from the firmware, which has used the controller
  and the keyboard before the system started: the controller is stopped
  and reset, and everything is found again.
- A ring is one page, 255 entries and a link back to the first. The
  driver does one thing at a time with each: a command waits for its
  answer, a request to a device for the three entries that it is, and an
  endpoint that is listened at has one entry under way. So a ring cannot
  fill, and nothing looks whether it has.
- One thread for each controller takes in what it says, and everything
  that speaks to a controller runs in that thread, or before it is
  started. That is instead of a lock: a controller's state is its rings
  and the places in them, and two threads writing one ring is what a lock
  would be there to stop. START does the first round in its own thread,
  finding what is at the ports and telling whoever takes devices, and
  starts the controller's thread last; so the lines of the boot report
  come in order and before the prompt, which a session counts on.
- What a device is, it says: who made it, what it calls itself, and
  which interfaces it has, each of a class. lisp/usb.lisp knows one
  class, hubs, which are its own. For the others it tells whoever has
  said that it takes devices (`take-devices`, under a name, so that a
  second start takes the place of the first) of every device that
  arrives and of every one that goes, carries requests (`control`),
  brings reports (`listen-at`) and carries bytes in bulk (`carry-at`,
  `carry`). lisp/input.lisp takes the class of things that people type
  and point with, and lisp/disk.lisp the class of disks. A taker is told
  of the devices that a start found unless it says that it looks through
  them itself: the disks do, since they are started after the keyboards,
  and would otherwise open every disk twice at the second start of a
  world. The price is a start that is typed at the prompt, which finds
  the keyboards again and not the disks (issue #349).
- What speaks to a device after the start is left for the controller's
  thread (`in-turn`): a thread that wants the sectors of a disk leaves a
  function there and waits for what it returns. That keeps the rule that
  one thread speaks to a controller, where a lock would have had to be
  taken around every wait for an answer. A thread that is stopped while
  it waits goes on waiting until the function has returned or has been
  taken off the list unstarted, since the memory that the function
  writes to is the waiting thread's to give back.
- A device can come and go while the machine runs. The controller says
  that something happened at a port, and its thread looks: a device that
  is new arrives as at the start, and one that is gone gives back its
  slot and its pages. What did not start is not tried again until its
  port says that it was plugged anew, since the port has more to say
  while a device is being started, and each time would be another try.
- A hub is looked behind (issue #86). It is a device with ports of its
  own, which are asked and reset by requests to the hub, and LOOK is one
  function for a port of a controller and a port of a hub: only how a
  port is looked at and how it is reset differ, three ways each. A
  device says where it is by the ports that lead to it, `port 4.2` for
  the second port of the hub at port 4, and a controller of the newest
  kind is told the same way when it gives the device its address, with
  the hub that turns a slower device's packets round where there is one.
  Five hubs in a row are the most, which is the specification's number
  and what that way has room for. A hub goes on saying that something
  happened at a port until the change is taken back, so its endpoint is
  not asked again before the ports that it named have been looked at:
  asked at once, it would answer at once, for ever. A hub that is
  pulled out takes what hangs from it along, the farthest first. What is
  not there: a hub of the fastest kind (USB 3), whose ports for slower
  devices are a hub of their own and are found (issue #343), and a
  slower device behind a hub of the fast kind at a controller of the kind
  EHCI, which is spoken to through the hub in a way of its own (issue
  #344).
- A disk of USB is a disk (issue #88; lisp/disk.lisp, "Disks of USB"):
  an interface of the class 8 that takes the commands of SCSI in the 31
  bytes of the plain way of speaking to such a disk, which is what every
  stick is and what QEMU's is. It is a second kind of disk in the file
  that has virtio's, behind the same four functions, so lisp/fat.lisp
  reads its volume without knowing, and names are still looked up on the
  first volume, which is the one the machine started from since the
  disks of USB come after the others. A disk that is plugged in while
  the machine runs is a disk from then on and its volumes are volumes;
  one that is pulled out takes its volumes along, and whatever is asked
  of it afterwards is an error that says so. Nothing is done for a file
  that was open on it (issue #346). What is not there: the newer way of
  speaking to a disk (UAS), sectors of another size than 512 bytes,
  disks of more than 2 TiB, and a device with more than one disk in it
  (issue #345). A machine that starts from such a disk was not tried
  (issue #351).
- A keyboard or a pointer is read by what it says of its own reports, and
  not by the fixed report that a firmware asks such devices for. The
  tablet decided that: it is the pointer that UTM moves, it has no fixed
  report, and what reads a tablet's description reads a keyboard's and a
  mouse's as well. So there is one way for all three, and a device is a
  keyboard because it says that it has keys.
- A keyboard of USB says which keys are down, where a keyboard of
  virtio's says what happened. The keys of the report before are kept,
  and the difference is the events: what is no longer down went up, and
  what is new went down, in that order. From there on a key is a key,
  whichever keyboard it came from: the same table of characters, the
  same keys that are held with others, the same repeating.
- Each such device has a thread of its own, as a virtio one has, which
  is where its keys repeat and where what is typed is handed on; the
  controller's thread only puts a report by for it. A window manager
  that takes long over a key keeps one keyboard waiting, and not the
  controller with everything else that hangs from it. Of reports that a
  thread does not get to, the oldest go, since the newest is the one that
  says which keys are down.
- What is not there: the lights of a keyboard, a wheel, and the keys
  that are no part of a keyboard's own page, the ones for sound and the
  like.
- It is tested as every driver is, twice. Under SBCL against
  controllers that the tests make up, one of each kind, which read the
  rings, the queues and the packets as the specifications have a
  controller read them, and fail the run for what a real one would
  silently get wrong: memory that is not the driver's, a command out of
  its order, a port switched off, a device named by a way that does not
  lead to it, a packet with the mark of the one before, two devices at
  one address. The ones of the older kinds begin a frame when the driver
  reads the register that counts them and at no other time, so nothing
  is looked at while the driver is in the middle of writing it. A hub
  and a disk are made up as well. And by booting: three machines of
  `make test` have the devices that UTM gives one, of which the x86_64
  one has the older controllers, and two more have a hub, a keyboard
  behind it and disks, read, written, plugged in and pulled out. What a
  boot cannot do from QEMU's monitor was done by hand: a tablet's place
  on the screen, which is how UTM moves the pointer.

## Intel's sound card (decided in M21c, 2026-11-22)

- It is the card that UTM gives a machine, so it is played on
  (lisp/hda.lisp), and lisp/sound.lisp stays what has something to play:
  the voices, the periods and the thread are the same for both cards,
  and the card's kind decides four things, how a period is handed over,
  how the card says what it has played, and how it is started and
  stopped.
- The codec is spoken to through the two rings that every such
  controller has, and not through the pair of registers that takes one
  word at a time, which a controller may be without. QEMU's sends
  nothing more after an answer until the flag of that answer has been
  taken back, so the driver takes it back after every word, which a real
  controller does not mind.
- The way through a codec is found and not assumed. From a socket that
  can give sound out and that something was wired to, a line out, a
  loudspeaker or headphones, through at most four parts that mix or
  choose, to a part that takes numbers off the link: the first such way
  of the first codec that has one. Every part on it is switched on, and
  every amplifier on it is turned to where a sound passes as it is: how
  loud the machine is stays a number of lisp/sound.lisp's, which is one
  place for both cards.
- The card plays by the clock, and the driver is built around that. The
  ring is thirty-two periods, a third of a second. The driver writes two
  periods on from the one that the card is in, so that the card is not
  in a period while it is being written, and keeps three more ahead; that
  is a twentieth of a second from a sound being asked for to its being
  heard, as with virtio's card. A period that the card has played is
  made silent again before the card comes round to it. So a driver that
  comes too late is heard as a gap and never as an old sound played
  again, and it goes on, two periods after where the card is by then,
  with the period that it had come to: time is frames here too, and a
  machine that was busy plays the same numbers with nothing between
  some of them. What kept a machine busy that long was one long step of
  the substrate, the sum of megabytes for one, during which no other
  thread ran: such a step comes to a safe point in the middle now (issue
  #89; "Lisp in the driver's seat" has it), and the card's thread has
  its turn.
- A period has two kilobytes of the ring to itself, of which it uses
  1920 bytes or 1764: each then begins where a controller wants a
  period to begin, at a multiple of 128.
- The card says when it is done with a period only while it has
  something of the driver's to play. A stream that runs with nothing in
  it would otherwise wake the card's thread a hundred times a second,
  for as long as it lingers after a sound, and a thread that wakes by
  itself is paid for by every boot.
- The stream is reset whenever it is started, so that it begins at the
  beginning of its ring on QEMU's controller and on a real one alike.
- 48000 frames a second, or 44100 when that is all a codec takes; 16
  bits; two sides. Nothing is recorded.
- Such a card has one message to send, of the older kind (MSI), where
  every virtio device has a table of them (MSI-X). lisp/pci.lisp sets
  either up, the table when a device has one.
- A machine with a card of each kind plays on the one that comes first
  on its bus.
- What a boot can hold such a card to is less than for virtio's. QEMU
  takes the numbers out of the machine's memory by its own clock, and
  throws away what its codec holds when it has fallen behind (its
  hw/audio/hda-codec.c, "drop buffer"), which a computer that is busy
  with other things brings about. So the boots hold what was recorded to
  what the sound is
  like: at least half of it, the right number of turns to the second,
  as far out on each side (`^H about`, tools/heard.py). Every number is
  held to the rule under SBCL, where the card of the tests plays a
  period when a test says so, which is also how a test has the driver
  come too late.
- Tried on QEMU's cards and codecs and on nothing else. A real card has
  more to it that nothing here does: a socket that says whether
  something is plugged in, an amplifier that has to be switched on
  beside a loudspeaker, and several ways out to choose between.

## Shutting down (decided in M15e, 2026-11-20)

- Shutting down is something the system does, and not something that is
  done to it. Until this milestone a machine was stopped from outside,
  which is the plug pulled: nothing was told, and the world as it had
  become since it was last saved was gone. Now the machine is asked: at a
  prompt, by the launcher's list, or by its power button, which is what a
  host presses when it wants a machine to stop. The three come to one
  procedure (lisp/system.lisp), and starting again is the same procedure
  with another last step.
- The procedure is Lisp, and the substrate's part is two functions and a
  question: turn the machine off, start it again, has the button been
  pressed. Each goes by what ACPI's table of fixed hardware says of the
  machine. On AArch64 that is PSCI, a call to whatever runs above the
  kernel, by the instruction that the table names. On x86_64 it is a few
  I/O ports: the sleep state S5 written to the PM1 control register, the
  reset register, and where there is none the keyboard controller's line
  to the processor's reset pin.
- The firmware has a runtime service for both, ResetSystem, the same on
  both architectures, and the kernel does not call it. A runtime service
  is the firmware's code, run by the kernel in the kernel's address space,
  and the address space has one rule about code: the only memory that can
  be run is the kernel's own image and what the Lisp world made for the
  processor. Mapping what the firmware left behind so that it can be run,
  and its data so that it can be written, on the word of a memory map from
  before the handoff, gives that up for the sake of two calls. A call to a
  higher level and a write to a port need nothing of the kind.
- A machine that is started again keeps what its memory held, and its
  firmware starts in that memory. What the firmware's map calls free is
  the system's to write on, and a firmware should take nothing there on
  trust at its next start; one did. OVMF looks for what a loader of
  another kind (IGVM) leaves it in a page frame at a fixed address,
  0x812000, and for three months of EDK2, a release among them, neither
  kept that frame to itself nor looked at more than two words of it:
  with words of the Lisp heap there, a machine that was told to start
  again was laid out by them and stood still in its firmware (ROADMAP.md,
  0.0.44). The firmware was mended by keeping the frame to itself in its
  map. The system does that for itself: on x86_64 that one frame never
  leaves the allocator once the map has given it up, and is cleared
  (kernel/pmm.c, `arch_kept_frame`), so that the firmware finds nothing
  there whatever starts the machine again, the system, the host, or a
  fault. It costs 4 KiB on a machine that has no such firmware. Clearing
  all of memory before the machine is told to start again would guard
  against every firmware that reads what it should not: it takes seconds
  where a machine is emulated, cannot be taken back when the machine
  turns out to have no way of starting again, and does nothing when the
  machine is started again from outside.
- Two facts are in the DSDT and nowhere else: the type of the sleep state
  that is "off", and where the registers of the generic event device are,
  which is what has the power button on a machine without a PC's fixed
  hardware. The DSDT is AML, a bytecode, and there is no interpreter for
  it here (Devices, above). Both facts are written in it as a name with a
  constant behind it, so the table is searched for those bytes
  (kernel/acpi.c). A firmware that says them another way is not
  understood; the boot report then says that the machine has no way of
  being turned off, or no button, and it is stopped from outside as
  before.
- The power button is looked at and not waited for. On both machines it
  would raise an interrupt, and on both the interrupt comes by a line,
  whose number is in the DSDT's bytecode: the same reason for which no
  device here interrupts by a line. A thread asks the substrate four times
  a second, which costs a read of one register.
- Before anything is done, the windows are asked. A window can be given a
  function that says what its program holds that would be lost if the
  window went, in a few words, and the editor's says so when its text is
  not saved. While any window answers, the machine is not shut down: that
  window comes to the top and whoever asked is told which it is. Asking
  with `:force t` asks nobody. This is the whole of what an application is
  told: it is not asked to close, and a program without a window is not
  asked at all.
- The world is saved, unless the shutdown is told not to: the next start
  then goes on in the world that was left. It is saved while the window
  manager still runs, so that the machine starts in it again; then the
  window manager is stopped, which stops the applications; then every disk
  is asked to put what it was given where it lasts, by the request that
  virtio has for that, when the disk says that it holds anything back; and
  then the substrate is told. A world that cannot be saved stops the
  procedure before anything else is done, with the reason, so that
  something can be done about it. A machine without a disk has nowhere to
  save a world and goes all the same.
- A thread of its own does all of that. The thread that asked may be an
  application's, the REPL's for one, and stopping the window
  manager stops it halfway. Whoever asked waits for that thread, and hears
  from the procedure again only if the machine is still there: when a
  world could not be saved, or when the substrate has no way of turning
  this machine off, which is then said, with the world saved and the
  machine left for the host to stop.
- Ctrl-D at the first prompt is what it was: the session ends, the kernel
  says that it has nothing more to do, and the machine stands still. It
  saves nothing and turns nothing off. The boot tests end their sessions
  that way and then look at the screen of a machine that is still there.
- Shutting down is tested twice. Under SBCL the machine that the tests
  make up takes note of what it is told and stays on, as a machine does
  that cannot be turned off from inside, and the tests look at the order
  of things up to there, through a disk that says at each request whether
  the window manager still runs. And by booting: each kind of processor
  starts once more from the disk that its first session left, is asked to
  shut down while an editor holds a text that is not saved, is told to
  start again and has to come up in the world that it saved on the way,
  and has its power button pressed, after which it has to save once more
  and be gone by itself, with its volume in order.

## Packages (decided for issue #43, 2026-11-23)

- A package is a name, a version and files of Lisp: files that are loaded
  when it is installed, and applications for the launcher's list. The
  word is Julio's ("Parker - Package Management"), and the language has
  it already for a set of names, so the sources and the manual say "a
  package of the language" where they mean that one. What installs
  packages is Parker: lisp/parker.lisp, the package CLARA.PARKER, and an
  application of that name with a window.
- Parker is a file of the world and not one that the launcher loads when
  it is picked, because a start needs it: the packages that are installed
  have to be in a world before the text of `/home` is loaded, which may
  be written with them.
- Packages are published the way the system is, and beside it:
  `https://claraos.org/packages/`, laid out and signed by the workflow
  that lays out the release, with the same key, from the directory
  `packages/` of the repository. A machine takes them the way it takes a
  release: by HTTPS and no other road, the index held against its
  signature, every file against the index by its length and its SHA-512.
  The same key signs two kinds of text, and neither can be offered as the
  other: a manifest begins "ClaraOS system: " and an index "ClaraOS
  packages", and each reader takes its own first line and nothing else.
  One key is what was there; whether packages should have a key of their
  own is an open question (issue #111).
- A source is an address and the public half of a key, and a machine can
  name several (`clara.parker:*sources*`): whoever wants to publish
  packages needs a web server and a key, and nothing of ClaraOS's. Of two
  sources with a package of one name the first is asked.
- A package is code, and has the whole machine, like everything here:
  there is one address space and no protection but the language's. So
  what is trusted is a source's key, and the manual says that plainly.
- The index is lines of words, like a manifest, and is read without the
  Lisp reader, which would intern whatever arrived. A line that Parker
  does not know is passed over, so that a later one can say more: every
  ClaraOS that there has been reads the index of the day, so its form is
  only ever added to. A package with a line that is known and wrong, or
  that names a file it has not, is left out of what a machine is shown:
  it could not be installed as written. The tool that lays packages out
  (tools/release.py) refuses to publish such a one.
- A file is published under its package's version,
  `<name>/<version>/<file>`. A website is not replaced in one instant,
  and an index that is a moment older or newer than the files then names
  files that are either whole or not there, never the ones of another
  version, which would fail their sums for no reason that a user can
  see.
- On the machine a package is a directory, `/packages/<name>`, on the
  disk that the machine was started from, with its files and a file
  `package`: what the index said of it, word for word, with the lines
  that this Parker passed over, which a later one may read. That file is
  written last and deleted first, so a machine that stops on the way has
  a package that is not installed, and never one that is and lacks a
  file. Every file is fetched, and held against the index, before the
  first is written: a package that cannot be had whole leaves the disk as
  it was, also where it was to replace an older version.
- The disk says what is installed, and a world follows it (`follow`). A
  world is its system's and is made again at every upgrade, so what a
  world has cannot be what counts; and a world that was saved can be
  older than the disk, in either direction. So a world that a start made
  loads every package that the disk has, each after the ones that it
  needs, and a world that came back as an image takes what was installed
  since it was saved and lets go of what was taken out. A package is
  given as long as a file of `/home`, in a thread of its own, and after
  two starts that did not come to a prompt none is loaded: a package may
  be the reason.
- Of a package's files, the ones that it says are to be loaded are loaded
  at once, and an application's file when the application is first
  picked, which is the launcher's own way with a file and needed nothing
  new: an application of a package is installed with the full name of
  its file.
- What loading made is remembered by the world, as the names of the
  packages of the language that were new afterwards. Taking a package
  out deletes those, so what the files defined is gone, and takes its
  applications out of the list. What a file defined in a package of the
  language that was there before stays: nothing says whose it is.
- A package that fails as it is loaded when it is installed is not
  installed, and the disk has nothing of it. One that fails as a start
  loads it stays installed, is said, and is tried again at the next
  start. A newer version that fails is the second case: the older one is
  gone by then (issue #112).
- What a package defined is not the user's: the world that leaves for a
  newer system does not write the packages of the language that came of
  installed packages into its account, since the newer system has them
  from the disk. lisp/system.lisp is loaded before lisp/parker.lisp and
  knows of it what it hands over as it is loaded, two functions
  (`clara.system::*parker*`), as lisp/net.lisp knows of TLS.
- Parker's window asks the sources as it opens, and its last row says
  whom it asks, before it does. That is the second address which a
  machine asks without somebody having typed it; the first is the place
  of the releases. Nothing asks while the window is not open.
- No test asks the place. The host tests take the sources away from the
  system as they do the place of the releases, and a session names the
  test's own web server, or has the test's name server, which knows no
  name outside this computer.
- How it is tested. Under SBCL the made-up network's web server hands out
  sources, with TLS, signed with the tests' key: what an index says and
  what it leaves out; every refusal, each with the disk and the world
  held to having nothing of the package afterwards and no page frame
  kept; a disk that stops at each request in turn while a package is
  written; versions that replace each other; every kind of start; and
  the window, cell by cell. And by booting: the machine that fetches a
  release (aarch64-network) is first given the repository's own packages
  by the test's web server. It has to refuse a source by plain HTTP, one
  without a key and one signed with another key, install `sun`, find its
  files on the volume, launch its application in a window, replace it by
  a newer version, upgrade the system and come up with the package
  loaded into the world that was made again, and take it out.

## Ares, a web browser (decided for issue #44, 2026-11-23)

- Ares is an application with a window that shows a page of the web and
  goes where its links lead: lisp/ares.lisp, the package CLARA.ARES. The
  name is Julio's ("Ares - Web Browser"). It is a file that the launcher
  loads when the application is picked, like the editor, and no file of
  the world: nothing that the system does needs it, and a browser is the
  largest thing here that only its user wants.
- Every page is asked for by HTTPS, and by nothing else (Julio,
  2026-11-20, of releases by plain HTTP: "we don't do that here"). An
  address that is written with `http://`, typed, in a link, or named by a
  web server as the place to go on to, is asked for with `https://` in
  its place, and a web server that does not answer so shows no page.
  `clara.net:fetch` itself still takes `http://` from whoever types it at
  a prompt, for a web server on the same computer; Ares hands it no such
  address.
- A page goes through four steps, each a function of what the one before
  made, with nothing kept between two pages: bytes become text
  (`bytes-text`), the text a tree of elements (`read-page`), the tree
  lines of text for a width (`lay-page`), and the lines pixels in a
  window (`paint`). The tests take each by itself.
- Bytes are read as UTF-8 unless what came with them, or the page in its
  first thousand bytes, says otherwise. A page that says UTF-8 and has
  bytes that are none is read all the same, such a byte as the character
  that Windows has there, which is what it nearly always was. Any other
  way of writing is read a byte to the character, by that table: right
  for western Europe, wrong for the rest, whose letters the system's two
  fonts have no pictures of anyway.
- The tree is made by the rules that browsers read a page by (the
  WHATWG's HTML Standard, 13.2), and not by a simpler grammar of tags that
  match. Pages leave tags out, close what they did not open, and put
  things where they do not belong, and what such a page is elsewhere is
  what those rules make of it: a paragraph ends where a list begins, a
  cell is in a row that nobody wrote, and nothing that a page can say is
  an error. Two of the rules are left out, both for elements that end in
  another order than they began: letters that were made bold, or a link,
  in a block that ended are not bold again behind it (the "active
  formatting elements"), and what stands between the rows of a table
  stays there and is not moved in front of the table ("foster
  parenting"). A page that is well made never meets either.
- The kind of an element is a keyword where the file names that kind
  anywhere, and otherwise the name itself, a string. So nothing that a
  page writes makes a symbol: a page with ten thousand kinds of its own
  invention leaves nothing behind when it is gone.
- What holds the reader to those rules is a browser. lisp/host/pages.lisp
  has three hundred pages, each with the tree that Chrome makes of it,
  written by tools/pagecheck.py and by nobody's hand, and the host tests
  have the reader make the same of each. The parser that is asked is the
  one that reads a page as it arrives (`document.write`). The quicker one
  behind `DOMParser` was asked first and differs from the standard in two
  corners that the pages happened to have, the name of a character before
  an `=` in what a tag says and white space written by name before a
  page's first word, where this reader was right and it was not: a second
  opinion is worth what it is checked against.
- Nothing that a page says about its looks is read, in a style sheet, in
  an element or anywhere else. An element looks as its kind looks here: a
  heading is larger, a list has its marks, a link is underlined. A style
  sheet is a second language as large as the first, with rules of its own
  for which of its sayings counts, and a page without it is still its
  text, in the order in which it was written. What that costs: a page
  that hides parts of itself by a rule shows them, and a page that puts
  its parts side by side has them one under the other.
- A page is laid out as lines, each a few pieces of text that look one
  way, and rectangles for what is no text. The pieces of a line stand on
  one line of their own whatever their sizes; the space between two
  blocks is the larger of the two that they ask for and not the sum, as
  on a page elsewhere. A table's columns are found before anything of it
  is laid out: how wide each cell is at the least, when its lines are
  broken wherever they can be, and at the most, when none is, both in one
  pass over the cell that lays nothing out (`measure`); a column is then
  as wide as its widest cell where the window has room, no narrower than
  its longest word where it has room for that, and between the two by how
  much it could do with. Where there is no room for the longest words
  either, the columns are made narrower all the same and the words are
  cut: there is no way to move a page sideways, so nothing may lie
  outside it.
- The letters are two of the system's families of outlines
  (lisp/type.lisp), Sans and Mono, at the sizes that the kinds of elements
  have. Where a
  font cannot be had, the console's letters stand in, all of one size,
  and a page is laid out all the same.
- No picture is fetched: the system has nothing that reads a picture, and
  what most pictures are packed with is not here either. The words that a
  page has for a picture stand for it. No script is run, and none is
  planned in this piece. A form shows what its fields are and cannot be
  filled in or sent. Each of those is an issue.
- `clara.net:fetch` got a keyword and three values for this, where Ares
  could have had a client of its own: with `:any` what a web server
  answers is taken whatever its number, with what it sent along, and the
  values after the first three are the address that answered, the number,
  and the lines of the head. One client means one place that opens a
  connection, says who asks, and holds a certificate against a name. An
  answer that leads on to another address is followed by Ares, which
  reads an address the way RFC 3986 says, from the address of the page,
  as it reads a link.
- What is sent of an address is never what a page wrote as it stands
  (`sendable`): a tab or the end of a line is taken out, and a space or a
  letter that is not ASCII's is written as bytes with `%`. A link cannot
  put a line of its own making into what the machine says to a web
  server.
- A window fetches in its own thread, the one that draws it: while a page
  is on its way the window does nothing else, and what is typed waits.
  The row at its bottom says so first.
- A window keeps the pages that it was at as it showed them, twenty of
  them, so that going back fetches nothing and shows the page where it
  was. Nothing outlasts a window: no addresses, nothing that a web server
  asked to have remembered.
- Three limits, so that a page cannot take the machine with it: a page of
  more than four megabytes is not taken, an address that leads on more
  than ten times is not followed, and what lies deeper in a tree than two
  hundred elements is not shown.
- Ares says who asks to every web server, since the system's fetch does:
  `ClaraOS` and its version. So no test goes further than this computer,
  and nothing was fetched from the Internet with it while it was built:
  the first pages of the web that it shows are Julio's to open.
- How it is tested. Under SBCL: the names and numbers of characters;
  addresses against the examples of RFC 3986, each also what Python's
  `urljoin` gives; bytes of every kind as text; the three hundred trees
  of Chrome's; the words of random paragraphs broken into lines against a
  second way of breaking them that is written out in the tests; lists,
  tables, typed text and the rest by where their lines lie; a page of
  everything at every width, of which nothing may lie outside; and the
  window, with a web that is a list in place of the network: every key,
  the pointer, what the rows say, and its pixels held two ways, against
  what drawing the whole window anew gives after every key, and against
  the page, which says where a pixel may be another colour than the
  paper's. One test fetches as the window does, from the made-up
  network's web server over TLS. And by booting: the machine that fetches
  (aarch64-network) is given a few pages by the test's web server
  (tools/pages), launches Ares at them by HTTPS, follows a link and goes
  back by the keys, and lays the first page out at the prompt, where its
  lines have to be the ones that SBCL made of the same page.

## Parentheses (decided for issue #47, 2026-11-24)

- What is typed in a REPL's window and in Emma shows which of its
  parentheses belong together (Julio: "parentheses should be matched
  using a variety of colors, to assist with authoring common lisp code.
  Also a phantom hint block cursor should appear at the starting matching
  parentheses for further assistance"). A pair has a colour by its level,
  which is how many pairs it lies within: the outermost the first of six,
  and a pair that lies deeper than six takes them from the first again. So
  two that stand next to each other in a row of closing ones are never
  alike, and a pair is found by its colour. A closing parenthesis that
  nothing opens has the red of the console's alarms.
- The hint is a block under the opening parenthesis, in a paler shade
  than a cursor would have, with the parenthesis in its colour on it. It
  is there while the character before the cursor is the closing one of
  that pair: at a prompt that is the character typed last, until an arrow
  takes the cursor into the line (The cursor of a line, below). It is
  what a form's author looks for at that moment, where the form began
  that the parenthesis has just ended. It is
  drawn only where the window shows the opening one, and nothing says
  where that is when it has left the window.
- Which parentheses count is asked in one place, lisp/syntax.lisp, the
  package CLARA.SYNTAX, which goes through a text a character at a time
  the way the reader does (kernel/lisp/read.c) and makes nothing of it. A
  parenthesis in a string, in a comment of either kind, between two bars
  or after a backslash is none, and neither is the character of `#\(`. A
  text can be no Lisp, and half typed it never is: so nothing there fails,
  and what the reader would refuse is gone through as far as it goes. The
  reader itself was no way to ask: it stops at the first thing that it
  cannot read, says nothing of where a list began, and reads a text from
  its start every time.
- What is known at a place of a text is a value that is never changed:
  what the place is in, what the character before it has begun, and the
  opening parentheses that are not closed yet. Going on from it makes
  another. That is what lets a text be gone through in pieces and only
  as far back as it has changed. Emma keeps what is known at the end of
  each line above the cursor's from one drawing to the next, since a line
  changes only while the cursor is in it, and tells the lines that are
  still the same by the conses that the list of them shares with the one
  before; the lines in the window are gone through at every drawing, a
  tenth of a millisecond for a window of 24 rows.
- A form at a prompt is often more lines than one, and the terminal reads
  lines. The listener knows what a line goes on from, and says so while
  it reads one (`clara.listener:*begun*`): the text that is still to be
  made something of. The terminal does not work that out for itself from
  the lines that it read, because only the listener knows what became of
  them: a text that the reader refused is dropped, Ctrl-C gives one up,
  and a line that a program asked for with `read-line` was never the
  listener's. What the terminal knows is where it drew each character of
  the lines that it read, the row by its number from the first row that
  there was, since the rows of a window move up: that is how the hint
  finds a parenthesis that was typed three lines ago.
- A terminal's rows keep their colours as they keep what they say, a
  list of the cells that are in another colour for each row, so that
  Page Up shows them as they were typed. They are pixels, as they were
  drawn: a line that was typed before the colours were changed stays as
  it is. What a form prints has no colours. It was not typed, and nothing
  says where in a row of output a form begins.
- The echo of a line that is read in a window is the terminal's own now,
  where it was the console's, written to the window's stream: a
  character in a colour is not something that a stream of characters can
  say. With it, Backspace at the start of a row goes back to the last
  cell of the row above, which a line that is longer than a row has gone
  on from: the row that was finished is the one that is being written
  again. On the screen of the first prompt the cursor still stays where
  it is then, as it did in a window until now.
- The colours are variables, `clara.syntax:*colors*`, `*stray*` and
  `*hint*`, each colour its red, green and blue, and NIL does without.
  The six are of one family with the colours that the console and the
  window manager have, and each stands out from the paper by 7 to 1 or
  more, as contrast is counted for text.
- The screen of the first prompt, before there are windows, shows none of
  this, and the serial port could only show it to a terminal that
  understands colours, which nothing here assumes.
- It is tested where the reader is. Under SBCL the tests read every text
  with SBCL's own reader as well, through a table that notes where each
  list begins and ends, and hold what lisp/syntax.lisp says against it:
  texts that were written to be hard, four thousand that are made of the
  characters that matter as they come, and the text of the editor after
  every one of seven hundred keys, whose window is held against it cell
  by cell. The boots type a form into a REPL's window and into Emma's by
  QEMU's keyboard and hold the rows against the same letters drawn beside
  them in the colours of their levels, with the hint and without.

## Highlighting, cutting, copying and pasting (decided for issue #48, 2026-11-24)

- Text in a window is highlighted with the pointer, and three keys go with
  it (Julio: "Let user highlight text and cut, copy, and paste across the
  window manager"). The left button goes down where the text begins, the
  pointer is moved with it held, and what lies between the two places, as
  the text is read, stands on another ground. Ctrl-C copies it, Ctrl-X
  cuts it, and Ctrl-V puts in what was cut or copied last. Those are the
  keys that every other system has for it, which is the reason for them.
- What was cut or copied is one text for all the windows, and it is the
  window manager's: `clara.windows:clipboard`, a string, which a program
  reads and writes. That is what "across the window manager" comes to. It
  is text and nothing else, a variable of the world's like any other, so a
  world that is saved has it.
- The highlighting is each program's own. The window manager knows a
  window as pixels and never what they say, so it cannot highlight for a
  program, or know what was meant. What it gives is the moves of the
  pointer: a window that asks for them (`:drag`) is told where the pointer
  is for as long as the left button is down that went down on its inside,
  also when the pointer has left the window, where the place is counted
  from the inside's corner all the same. A window that does not ask is
  told what it always was, a button that goes down or comes up, so a
  program that was written before this hears nothing new.
- A move is a drag once the pointer is three pixels from where the button
  went down. A hand is not still while it clicks, and in Emma what is
  typed takes the place of what is highlighted: a click that highlighted a
  character by a tremble would cost that character at the next key.
- A place is between two characters, the two that the pointer is nearest
  to, so a character is highlighted once the pointer has passed its
  middle, from either side. A click in Emma still puts the cursor on the
  character that it is on, as before.
- Ctrl-C is also the key that stops. In a REPL window it copies while
  something is highlighted, and the highlight goes with that, so that the
  next Ctrl-C is the one that stops what the window computes: nobody has
  to look for a way out of a highlight while a form runs away. With
  nothing highlighted the key is what it was. The other way, Shift with
  Ctrl for the copy, is what terminals on Linux have; here the keyboard's
  driver gives Ctrl with a letter one code whatever Shift does, and one
  key for one thing in every window is the easier rule to hold. In Emma
  the key had no meaning outside a question and the forms that Ctrl-E
  runs, and what is highlighted there stays so after a copy, to be cut or
  typed over.
- A terminal's highlight is two places in its rows, each row by its
  number from the first that there was, like the cells of a line that is
  read: so it stays with its rows when they move up, when the window
  shows others, and while the button is held and Page Up is typed, which
  is how more than a window's worth is highlighted. The rows are drawn in
  the thread of the mouse, with the lock that every writer has, for the
  reason that Page Up is heard in the keyboard's: the thread that reads
  may be computing. Whatever draws a cell asks one function what the cell
  stands on.
- A row says whether its line went on in the next one. Until now a
  terminal kept rows as they were drawn and nothing of the lines that
  they were, which was enough to show them again. What is copied has to
  be the line: a long form that is copied with a new line wherever the
  window happened to end a row is another text, in a string or in the
  middle of a name. So a row that was written to its last cell and ended
  by one character more is kept with that said, in a third ring beside
  what the rows say and their colours, and is copied to its last cell,
  spaces and all, with no new line behind it. It is also what a window
  that changes its width will need.
- In a terminal Ctrl-X copies, since nothing that a window has written
  can be taken out of it. And Ctrl-V types: what was copied goes where
  the keys go, so a line of it that has an end is read as it stands, a
  form of several lines is evaluated when its last line is in, and the
  last line waits for Enter. All of it is typed, however long, where the
  keys that wait are otherwise held to a number; and what is no character
  of a text is left out, since a Ctrl-C or a Ctrl-D that came in a text
  would stop the window's form or close the window.
- In Emma the highlight is from a mark to the cursor: the mark is set
  where the button went down, once the pointer is dragged, and the cursor
  goes where the pointer goes, so the window follows it past its edges.
  What is typed takes the place of what is highlighted, Backspace and
  Delete take it out, and a key that moves the cursor ends it. What
  Ctrl-K cuts is what was cut last, like anything else that is cut, and
  Ctrl-Y is Ctrl-V under its old name: one text that was cut, and not one
  for each pair of keys.
- The end of a line that is highlighted shows as the cell behind the
  line's last character, in a terminal and in Emma. Without it a line
  with nothing in it would show nothing, and whether the new line at the
  end is part of what will be copied would be a guess.
- The ground is a blue, 48 64 112, `clara.windows:*highlight*`. The ink
  stands out from it by 8 to 1, as contrast is counted for text, and the
  six colours of the parentheses by 4 to 1 or more; it stands out from
  the paper by less than 2 to 1, which a block of it does not need more
  of, and by its hue from the hint, which is a cell of violet.
- Jaid copies the name that is picked, with its directory, since that is
  the text that its window has to give, and Ares takes what was copied
  into the row of its address. What a page says in Ares cannot be
  highlighted yet: its letters have their own widths and its lines lie
  side by side in the cells of tables, and that is a piece of work of its
  own. Parker's list has nothing to copy. Nor is anything highlighted with
  the keyboard: the driver gives Shift with an arrow no code of its own.
  And the screen of the first prompt has no pointer.
- It is tested where it can be seen. Under SBCL the tests move the
  pointer of a made-up screen over a terminal of three rows and look at
  every cell, at what is copied, and at what a reader is handed when
  Ctrl-V types; the editor is held against the second editor of the
  tests, which learned the pointer and the three keys the slow way, a
  text in one string and a place a count of characters, over seven
  hundred keys and drags as they come. The boots press and move QEMU's
  mouse over a form in a REPL's window, copy it, type it again with
  Ctrl-V, and cut a word out of a line in Emma and put it back.

## History (decided for issue #49, 2026-11-25)

- A line that was typed at a REPL's prompt comes back (Julio: "Command
  history function, with up and down arrow lookup"). While a line is read
  there, the arrow up puts the line that was read before it in its place,
  and the arrow down the line after that one, down to the line that was
  being typed. Those are the keys that the issue names and that every
  shell has for it.
- What is remembered is lines, and not forms. A prompt reads a line at a
  time, and one line is what it lets a hand change. A form of three lines
  that came back as one thing would have to be made one line, and the end
  of a line is no space: it ends a comment, and in a string it is a
  character. So a form comes back as the lines that it was typed in, the
  last of them first, each as it was.
- There is one list for all the windows. The REPL windows are prompts of
  the one world: what is defined in one is defined in the next, and what
  was typed in one comes back in the next in the same way, and in a window
  that is opened after the first is closed, where a list for each window
  would begin with nothing every time. A shell keeps a list for each
  terminal and puts them together in a file when a terminal ends; here
  the world is what lasts. The list is a variable of the world's, like
  the text that was copied, so a world that is saved has it. A world that
  a newer system makes of the files begins without one: the lines are not
  written down as text.
- The terminal remembers, and the listener knows nothing of it
  (lisp/terminal.lisp). A line is remembered where it can come back, and
  that is a window: the console of the first prompt drops the keys that
  type no character, and on the serial port an arrow is three bytes that
  nothing there reads as a key. What is typed at those two is not among
  the lines.
- Only a listener's lines are remembered, the ones that are read while
  `clara.listener:*begun*` says what they go on from. A line that a
  program reads from a terminal is an answer to something that the
  program asked, which nobody wants evaluated a second time, and the
  arrows mean nothing while it is typed.
- The line editor learned one thing. `clara.console:read-edited-line`
  asks a function, when it is given one, about a key that types no
  character, and when the function gives a line, that line stands in the
  place of the one that is there. A window echoes a line that comes back
  as it echoes any line: the colours of its parentheses, the hint, the
  rows that a long line goes on in, and the rows that come down again
  when it goes. And such a line holds what could have been typed and
  nothing else, whatever a program has put among the lines. Until 0.0.78
  the line that was there was taken back a character at a time and the
  other one typed after it, which went through the line once for every
  character: a line of 4096 characters, the longest that a prompt reads,
  came and went in 2.3 s. Since the cursor moves (The cursor of a line,
  below) the window is told the line once, and that one takes 18 ms.
- A line that the arrows leave is left as it stands. The lines are two
  lists while a line is read, the ones before the line that the window
  shows and the ones after it, and an arrow moves that line from the one
  list to the other as it is: what was typed into a line that came back
  is there when the arrows come to it again, as the line is that was
  being typed. Only the line that Enter reads is remembered, as the
  newest, and the lines that were remembered are not changed by any of
  it.
- The lines that the arrows go through are the ones that there are when
  the first arrow asks, not the ones of the moment when the prompt was
  written: a window that sat at its prompt while a line was read in
  another one has that line.
- A line is not remembered a second time right after itself, since the
  arrow up would bring the same line twice and seem to have done nothing,
  and one that says nothing is not remembered at all. A line that was
  given up with Ctrl-C was never read.
- The newest 1000 lines are kept, `clara.terminal:*lines-kept*`, and NIL
  there keeps them all. They are in the heap: a thousand lines of forty
  characters are 221 KiB of it. Remembering a line takes 23 millionths of
  a second with the list at that length.
- A program reads and writes the lines with `clara.terminal:history`, the
  way it does the text that was copied, and both ways the list is a copy:
  nothing outside can change the lines while a window goes through them,
  and what is no list of strings is refused.
- It is tested where it can be seen. Under SBCL the tests press the
  arrows in a terminal of three rows and look at every cell: the colours
  and the hint of a line that comes back, a line that is longer than a
  row in a window that is full, a line that was left, a line that is
  given up, the lines of another window. And the arrows among other keys
  as they come are held against a second way of keeping the lines, a row
  of slots with a place in it. The boots press the arrows of QEMU's
  keyboard in a REPL's window, read a line a second time, leave a line
  that is begun and come back to it, and bring a line back in the world
  that was saved, after the machine has started again.

## The cursor of a line (decided for issue #77, 2026-11-29)

- The arrows left and right move the cursor in the line that is being
  typed in a REPL window (Julio: "Left and right arrow should move the
  cursor left and right in the REPL."), a character at a time and no
  further than the line's two ends, which Home and End take it to. What
  is typed goes in where the cursor stands, Backspace takes out the
  character before it and Delete the one that it stands at, and Enter
  reads the whole line wherever it is. Those are Emma's keys with Emma's
  meanings, so a hand that knows the one window knows the other.
- Delete took the last character back in a window until 0.0.78, as
  Backspace does. That is the serial port's meaning of the code, which a
  terminal's Backspace key sends there. What is typed in a window comes
  from a keyboard, which has a key of its own for that, so in a window
  Delete is the key that it is in Emma, and at the end of a line it takes
  out nothing. The first prompt and the serial port are as they were.
- The cursor moves in a window and nowhere else. The console of the first
  prompt and the serial port write a line to a stream as it is typed, a
  character and a rubout at a time, and on the serial port an arrow is
  three bytes that nothing there reads as a key (issue #166). So the line
  editor that every prompt shares, `clara.console:read-edited-line`, has
  a cursor that moves only where somebody echoes for it, and without that
  the cursor is the line's end, as it was.
- On the console a key costs what it cost before. The line editor knows
  how much of a line a key leaves as it was, and says so where a stream
  is written; only a terminal, which may be told any line, looks for the
  difference itself. The boot that collects at every safe point types a
  thousand characters on the console, where every call and every turn of
  a loop is a collection, and a look through the line at every key had
  that boot take twice its time.
- Any line that is read in a window has the cursor, a program's as well
  as a listener's. The arrows up and down are a listener's alone, since a
  program's line is not remembered; a line that is typed is changed in
  the same way whoever asked for it.
- The line editor keeps the line and the place of the cursor, and tells
  the terminal both whenever either has changed: the line as it is now,
  and how many of its characters stand before the cursor. It does not say
  what changed. The terminal keeps the line as its rows show it, finds
  the first character at which the two differ, takes back what it drew
  from there on, from the line's end, and draws what the line has there
  now. So there is one way for everything that happens to a line: a
  character at its end, which is one cell drawn, as it always was; a
  character that goes in or out anywhere before that; and a line that the
  arrows up and down bring back, which stands in the other's place at
  once and is no longer typed a character at a time.
- What stands behind a change is drawn again, and not moved by a cell. A
  character that goes into the middle of a line can give every
  parenthesis behind it another colour, by lying deeper or less deep, or
  none at all, when it is the quotation mark that makes a string of the
  rest; and it can move where a row ends, for an emoji that the row has
  one cell left for. Drawing the rest of the line is right in all of
  those, and it is what the terminal already knew how to do.
- A line that is longer than a row is taken back through its rows and
  typed forward through them again. In a window that is full, the rows
  above the line come down as it goes back and move up as it comes
  again: the window is drawn once for that, when the line has gone back
  as far as it goes, and not once for every row.
- The hint goes by the character before the cursor, as it does in Emma,
  and no longer by the line's last (Parentheses, above): the arrow left
  from behind a form's last parenthesis goes through the hints of the
  ones before it.
- A character that takes no cell, one that only says how another is
  shown, has no place for a cursor to stand at, so the arrows pass it:
  each arrow moves the cursor by something that the row shows. Backspace
  and Delete still take out one character, whether or not it shows.
- A line that the arrows up and down bring back has the cursor at its
  end, where what a hand most often wants of such a line is typed: the
  rest of a form, or Enter.
- What it costs, under hvf, in a window of 80 columns: a character at
  the end of a line is what it was; a character at the start of a line
  of 40 characters, which draws all of them again, 0.15 ms, of 200
  characters 0.8 ms, of 1000 characters 4 ms, and of 4096, the longest
  that a prompt reads, 17 ms. A line that comes back, and goes again:
  0.2 ms for 40 characters, 0.8 ms for 200, 4 ms for 1000 and 18 ms for
  4096, where typing them took 0.7 ms, 8 ms, 0.15 s and 2.3 s. The
  comparison of the two lines is paid at every key: 4096 characters
  typed one after another, which is what Ctrl-V does with a line of that
  length, take 1.36 s where they took 1.20 s (issue #164).
- What is not there: the pointer does not place the cursor, since a
  click in a terminal begins what is highlighted; what is highlighted of
  the line that is being typed is not cut, and is not typed over; the
  cursor moves by a character and not by a word; and the first prompt and
  the serial port have none of it. Each is an issue.

## The letters of a window (decided for issue #51, 2026-11-25)

- The issue asks for more fonts, for bold, italic, underlined and struck
  through, and for sizes (Julio: "Add more system fonts, bold, italic,
  underline, strikethrough, font sizes, etc."). A font has been all of
  that since M18, for whatever draws, and Ares writes a page that way.
  What was left was the windows that are grids of the console's cells,
  the REPL's, Emma's, Jaid's and Parker's, which had one font at one
  size, and the families, which were two.
- Text in cells is a way of drawing, beside a line of text
  (`clara.draw:draw-cells`, `cell-width`, `cell-height`), and the four
  windows draw through it: one place says what a cell is. In the
  console's letters that is what it was, 8 by 16 and a picture in each.
  In a font of outlines a cell is as high as a line of the font and as
  wide as the widest of the characters that are typed moves on, the ones
  from the space to the tilde, which in a font of one width is how far
  every one of them does.
- A character stands in the middle of its cell and is cut at its cell's
  edges. A window draws a cell at a time: the character that was typed,
  the cursor that is taken away, a parenthesis in its colour, a cell that
  is highlighted. A letter that reached into the cell beside its own
  would be laid over what is there at every such drawing, a shade darker
  each time, and what it left there would stay when its own cell is drawn
  again. So nothing is drawn outside a cell, and the cells beside one are
  never drawn for its sake. The price is the tip of a leaning letter: in
  the italics of Mono, a column of pale pixels at the edge of many
  letters.
- Any font can be had, and the one of one width is the one that fits. A
  font whose letters differ in width has each in a cell as wide as its
  widest, and its words come out spaced. It is not refused: a refusal
  would need a rule for which fonts are of one width, of a file that
  anybody may bring, and whoever wants a window in Serif can see what it
  looks like.
- A window has its font from when it opens to when it closes. A
  terminal's rows are strings as long as a row, and the places of what is
  highlighted and of the lines that were read are cells: another font in
  a window that is open means a window of another size or other rows,
  and windows have the size that they were opened with. The next window
  is in the font that is said by then.
- Which font is `clara.windows:*text-font*`, one variable for all such
  windows, said like the one for the bar and the titles: a list of what
  `clara.type:font` is told, or a font, or NIL for the console's letters.
  It is the window manager's because the applications that are files
  have no package until they are launched: a form in `/home/init.lisp`
  that named a variable of Emma's could not be read. One window is told
  its own with `:font`, through `clara.windows:launch` or
  `clara.terminal:open-terminal`, and NIL there is the console's letters
  whatever the variable says. A font that cannot be had is said on the
  serial port, and the window opens in the console's letters: a name
  that is mistyped must not cost anybody the window.
- As the system comes, the variable is NIL, and the windows are in the
  console's letters as they were. Those are pictures that were drawn for
  8 by 16 pixels, and at that size they are sharper than outlines that
  nothing fits to the pixels: Mono at 13, whose cells are the same 8 by
  16, is paler on the dark ground. From 15 or 16 pixels on the outlines
  read well. So nothing changes on a machine whose user says nothing,
  and the font is one form away. Which the windows open in is Julio's to
  say (#175).
- The third family is Serif, and its files are Charter, which Matthew
  Carter drew for Bitstream in 1987 for printers of 300 dots to the inch:
  sturdy shapes that hold at few pixels with nothing fitted, which is
  what this screen is. Bitstream gave it to the X Consortium in 1992
  under a notice that allows everything as long as the notice stays, and
  the TrueType files are the ones that Matthew Butterick made of it. The
  four are 145 KiB together, where the eight Go fonts are 1.3 MiB, and
  the system reads its fonts into memory at every start. They have the
  Latin letters of western Europe and no more, 229 glyphs. Their table
  says how far the letters reach below the baseline as that distance,
  where a number below nought is meant; the reader takes it either way,
  as other readers do, and a line is as high as the letters need.
- The bar, the list and the titles take a font said the same way, so
  bold titles are `(list "Sans" 13 :bold t)`. Their strips keep their
  heights (#177).
- The first prompt, before the window manager, and what the kernel says
  of a fault keep the console's letters: they need no file, and they are
  what is left when something else is not.

## Volumes, and a file that goes from one to another (decided for issue #52, 2026-11-25)

- A name says which volume it is on (Julio: "Be able to select other
  volumes in Jaid and the ability to copy/move files between volumes.
  Being able to drag and drop files between volumes"). Until now a volume
  was something that a variable held, `clara.fat:*volume*`, and a name
  meant another file when the variable was another volume. That is enough
  for a form at a prompt, and it is not enough for anything that hands a
  name on: the browser gives the editor the name of the file to open,
  what was copied is a name for another window to use, a file loads
  another by its name, and a variable that was bound in one thread is not
  bound in the next. So the volume is part of the name, and goes wherever
  the name goes.
- It is said by a number and a colon before everything else:
  `"2:/mine.lisp"` is on the second volume, in the order in which the
  volumes were found, which is the order of the boot report and of
  `(clara.fat:volumes)`. No name of a file on a FAT volume has a colon in
  it, so nothing else can begin that way, and a name that says nothing is
  looked up where it always was, on the volume that the variable holds:
  whatever was written before means what it meant. A number, because it
  is the one thing that every volume has and no two share. What a volume
  calls itself, its label, need not be there, need not be the only one of
  its kind on a machine, and is in the letters of an alphabet that the
  volume does not name. The price of the number is that it is the disk's
  place among the machine's disks: a disk that is put before another
  changes the other's number, and a machine that is started without its
  second disk has no `2:`. A name of that kind is then an error that says
  which volumes there are, and to PROBE-FILE and DIRECTORY there is no
  such file.
- The file system reads that part of a name, and nothing above it does
  (lisp/fat.lisp, `the-volume`). The language's functions for files take a
  name apart at its slashes and hand the directory on as it stands, so
  OPEN, LOAD, PROBE-FILE, DIRECTORY and DELETE-FILE needed nothing, and
  neither did the editor, whose window is titled with the name that it
  was given. One thing the language had to learn: the first directory of
  a volume is in no directory, so PROBE-FILE asks which volumes there are
  when a name is `2:/` and nothing more.
- The language has two more functions, in CLARA, which a file system hands
  it with the others: `clara:volumes` and `clara:copy-file`. An
  application runs on what the language has, so that it runs under SBCL
  on the host's files and knows nothing of disks; Common Lisp has no word
  for either, and the browser cannot do without. `volumes` gives each
  volume as the name of its first directory, which is what a name on it
  begins with, and after it what is known of the volume, a keyword and
  what it says: how large it is, whether the machine was started from it,
  whether it is the one for the names that say nothing, and whether its
  disk cannot be written. That list is read by programs, so it is only
  ever added to.
- A file is copied as bytes, whole: read into page frames with one
  volume's lock, written from them with the other's. It is the one way
  that a file is written here (above, under disks and files), so the
  order that lets a machine stop at any moment holds for a copy as for
  any file: the file that was there under the name is whole until the
  copy has its entry. Nobody holds two locks. And it is no text on the
  way, where OPEN would have refused whatever is not UTF-8 and written
  every line with an end. The price is memory: a file that is larger than
  what the machine has free is not copied.
- The two names of a copy must not be the same file's, and the file
  system is what says so, by the entry that each name leads to and not by
  how the names are spelt: with a volume and without, in letters of
  either case, by a long name and by a short one. A move is a copy and
  then a delete, in that order, so that a machine which stops between the
  two has the file twice and never not at all; whoever moved a file onto
  itself by two spellings would have deleted it.
- Nothing is renamed, and a file that moves within its volume is copied
  like one that leaves it. An entry that changed its directory would be
  quicker and would need no room for the file a second time; it is a
  second way of writing, with an order of its own to get right, and
  belongs with renaming (issue #105).
- In Jaid the volumes are a list above the first directories. The way up
  from the first directory of a volume leads there, and Enter on a volume
  goes into it, so another volume is selected the way another directory
  is. A machine with one volume has nowhere to go up to, and there the
  first directory has no way up, as before: nothing that such a machine
  showed has changed. The window is titled `Jaid` while it lists the
  volumes, by the rule of Emma's, which is `Emma` while the text has no
  file.
- A file is copied and moved by the keys that copy and move text. Ctrl-C
  in Jaid had been the name of what is picked, for another window; Ctrl-V
  in Jaid takes what was copied last for the name of a file, and puts a
  copy of that file into the directory that is listed. Ctrl-X is Ctrl-C
  for a file that is to move. Those are the keys that every other system
  has for it, in its windows of files as in its texts. What was copied
  stays what it is, one text for all the windows: a name that was copied
  in a REPL can be put in Jaid, and one that was copied in Jaid typed at
  a prompt. That a name was cut is Jaid's own to know, and holds while
  the name is still what was copied last.
- Nothing is replaced unasked. Where a file of the name is already, the
  last row of the window asks, as it does before a file is deleted, and
  only y replaces.
- What the pointer takes hold of in one window and lets go in another is
  the window manager's to hand on, and it is a text, like what is copied
  (lisp/windows.lisp, `carry`). The window manager knows a window as
  pixels and cannot know what a press took hold of, so the program says
  it, while the left button is down that went down on its window; the
  window that the button comes up on is told the text and the place, if
  it was opened to be told; and the window that it was carried from is
  told where it was let go, as the last of the moves, with no button
  down. What is carried belongs to one press and ends with it, so a text
  that nobody took cannot be let go later, somewhere else. A window that
  keeps what happens to it cannot say what is carried while it still has
  a button to take: its program is behind the pointer then, and what it
  would say belongs to an earlier press. The price is that such a press
  carries nothing, which is what a hand finds when it is quicker than
  the machine.
- A name in Jaid is opened when the button comes up where it went down,
  on the name that was picked already, and no longer when it goes down:
  what can be carried cannot be opened by taking hold of it.
- What is let go on a directory goes into it, and anywhere else on a
  window of Jaid's into the directory that the window lists. On another
  volume there is a copy afterwards, and on its own volume the file has
  moved: the rule of the Finder and of the Explorer, for the reason of
  the keys. The window that it was let go on comes to the top, since that
  is where the question is asked and where the file shows.
- What is not there. A directory is not copied, moved or carried. The
  pointer shows nothing of what it carries; the last row of the window
  that it came from says it. No other program takes what is let go on it.
  A window of Jaid's does not notice what another one did. A volume shows
  by its number and its size, and not by its label, nor by how much of it
  is free.
- It is tested where it can be seen. Under SBCL: two volumes on one disk
  that the tests make up, with names of every kind looked up, written and
  deleted on both, files copied both ways and within one, onto others and
  not onto themselves, every pair of names held against whether they are
  one file, what each volume holds afterwards read without the file
  system, and a disk that stops at each request of a copy in turn; the
  window manager with three windows, of which one takes what is let go,
  one does not, and one is where it came from, and what each is told;
  and Jaid on two directories of the host's that stand for two volumes,
  with the keys, the question, and the pointer of the made-up screen
  taking a name from one window to the other. And a boot
  (tools/volumes.txt): a machine with a second disk writes, loads and
  copies by such names, opens and saves a file of the second volume in
  Emma, and in two windows of Jaid QEMU's mouse carries a file to the
  other volume and to a directory of its own, and the keys move one.

## The directives of FORMAT (decided for issues #56 and #81, 2026-11-26)

- FORMAT has its directives, and not two more of them (Julio's issues:
  "FORMAT does not know the directive #\2 in \"~23@a\"", from his
  calculator, and "FORMAT does not know the directive #\{ in
  \"~{~a:~10t~a~%~}~%\""; and when he named them: "so far I've recorded
  two issues with FORMAT directives"). The substrate knew five, `~A ~S ~D
  ~%` and `~~`, with nothing between the tilde and the character, and each
  control string that somebody knew from another Lisp was the next thing
  that it refused. A parameter, a modifier, a loop and a column are one
  piece of work, the taking apart of a control string, and with that done
  each further directive is a few lines. So the whole of section 22.3 of
  the standard is there as far as the system's objects go: `~A ~S ~W`,
  `~D ~B ~O ~X ~R`, `~C`, `~% ~& ~| ~~` and the tilde at the end of a
  line, `~T`, `~*`, `~?`, `~(`, `~[`, `~{`, `~^`, `~P` and `~<`, each
  with its parameters, `V` and `#` among them, and its modifiers.
- What is left out is what there is nothing to write with. `~F ~E ~G`
  and `~$` are for numbers with a fraction, and were left out until
  there were such numbers: an integer could have been written with a
  point and noughts behind it, and that would have been a directive that
  does one of the things it is for. They came with the numbers, in
  0.0.108 ("What a small language model asked for", below). `~_`, `~I`,
  `~/`, `~:T` and a `~<` that ends in `~:>`
  are the pretty printer's, and there was none until 0.0.180 ("The
  pretty printer", below). Each of them was refused,
  in the words that an unknown directive always was, or, for the last
  two, with the reason, since their letters are known. So were a
  function as a control string and FORMATTER, which makes one, until
  0.0.126 ("Checks that wait for what they look at", below).
- It is Lisp, a file of the world (lisp/format.lisp), and the five stay
  where they were, in C. Nearly every control string in the system and in
  a user's program is made of the five, and for those nothing has
  changed: `%FORMAT` makes the text as before, at the price that it
  always had, which is the price that every line of the boot report, and
  every form of the boot that collects at each safe point, pays. When it
  comes to anything else after a tilde it stops and gives that character
  in place of a string, and FORMAT, in lisp/boot.lisp, hands the whole
  control string to the function that the file handed over
  (`clara:provide-format`, as a file system and a compiler say that they
  are there), which does the five as well, so that there is one reading
  of a control string that has more. Until the file is loaded, and in a
  world without it, the five are all that there is, and the error says
  what it said. In C the same thing would have been written twice over:
  what stands in a `~(` or a `~<` is written somewhere else first, a loop
  goes back in the control string, and the printer there goes through
  everything twice, to count and then to store.
- What a condition says is made in C, when the condition is made
  (`condition_of`), and takes the same way: where the five are not
  enough, C calls FORMAT itself, the function in Lisp, with NIL for the
  stream. So `(error "~D file~:P could not be read" 2)` says what it
  should, and an error in a control string of ERROR's is the error that
  is heard of.
- The text of a call is made whole, in a string stream, and handed to
  the stream in one piece, as it always was: what two threads write with
  one call each does not come out in pieces of each other.
- Columns are counted in the call. `~T` and the `~:;` of a `~<` need to
  know where a line stands, and a stream here knows one thing about
  that, whether it is at the start of a line (`%stream-fresh`), which
  FORMAT asks and passes on: a `~&` at the beginning of a text writes a
  new line when the stream is in the middle of one. For the rest, the
  file counts what it has written since the last new line, and takes a
  line that the call did not begin to have begun where the call did,
  which is the second of the three things that the standard allows a
  FORMAT to do there. A stream that knew its column would make it the
  first.
- Where the standard leaves a thing open, the file does what SBCL does,
  since SBCL's FORMAT is what the tests hold it against: a parameter
  that is a character is looked at when something is padded with it; a
  `~:;` makes the last part of a `~[` the one for every other number
  only when it is the last divider; `~@(` makes the first letter or
  digit a capital and everything after it small; a field that does not
  have to grow may be told to grow by nothing; a `~^` in an argument
  that is the body of a `~{~}` ends that time through; a `~W` between a
  `~<` and its `~>` is refused. Three things it does on purpose that
  SBCL does not: an argument that is to be gone through has to be a
  list, also when it is never taken from; a parameter that is to be a
  number has to be one, also when it is not used; and what is no integer
  is written by `~B ~O ~X` and `~R` as `~A` writes it, with the integers
  in it in tens, because the printer has no radix to be told
  (`*print-base*`). (Since 0.0.155 the integers in it are in the
  directive's radix, as SBCL writes them. Two things are left that it
  does on purpose.)
- The words of an error are the system's: what was found, where, and
  what would have been right, with the control string. The function that
  words them uses the five and nothing else, so that it never needs
  itself.
- How it is tested. Under SBCL the file's function and SBCL's FORMAT
  are given the same control strings and arguments: a transcript of 157
  forms (tools/format.txt), which a kernel is typed too, so that the
  three give one answer, and ten thousand control strings that chance
  writes, of every directive but `~W`, nested three deep, with the
  arguments that they take. An error on one side has to be an error on
  the other. Where the file differs from SBCL on purpose it is asked
  alone. What only a kernel has, the way through C for a condition, the
  stream's start of a line, the five before the file is loaded, is in
  the sessions of the boots and in the self-test's texts.

## The clock (decided for issue #57, 2026-11-26)

- The bar says the day and the time at its right-hand end (Julio: "Time
  and date on the window manager, perhaps on the top bar, far right").
  That end is where the system's name stood. The clock has it now, and the
  name stands before the clock, 16 pixels away: a bar's far end is where a
  clock is looked for, and the name says the same thing all day. Where a
  screen has room for one of the two, it is the clock.
- It says `Thu Nov 26 00:52`: the day of the week, the month, the day of
  it, the hour and the minute. No year, which nobody looks at a bar for;
  no seconds, which move at the edge of what is being read; and the hour
  of twenty-four, which needs no word after it to say which half of the
  day is meant. All of
  that is a choice, and somebody else's will be another, so the words are
  a function's and not the system's: `clara.windows:*clock*` holds a
  function that makes a string of a time, and `clara.windows:day-and-time`
  is the one that the system comes with. The variable holds the name and
  not the function as the system comes, so it shows what it is at a
  prompt, and a function that is defined again is the clock at once.
- A function, and not a pattern for FORMAT, although FORMAT has its
  directives now: a pattern cannot turn the hour 13 into 1, pick a word
  for a number, or leave the date out on a narrow screen, and whoever
  wants another clock wants one of those.
- The window manager has a thread of its own for it, the first: until
  now everything there ran in the thread of a keyboard, a mouse or a
  program. The thread asks the function every second: what it says is
  what the bar says, and the bar is put together again only when the
  words are others than before, which for the clock that the system comes
  with is once a minute. So the bar is right within a second of the
  minute; a time zone that is set, or another function, shows within a
  second, where a clock that was asked once a minute would have left
  whoever set it wondering for most of one; and a function that says the
  seconds is a clock with seconds. Asking costs 11 millionths of a second
  at a kernel that the Mac runs itself, a hundred thousandth of the
  second. A thread that wakes by itself is paid for by every boot, most by
  the boot that collects at every safe point: that boot has no window
  manager, and so no clock.
- The function is called in that thread and nowhere else, with no lock
  held. One that fails leaves the bar without a clock, and that is said
  on the serial port once, not every minute. One that never comes back
  costs the clock and nothing else: START does not ask the clock itself,
  so the bar is first drawn without one, and a world that was saved with
  such a function still starts.
- The time is the one that there was: what the firmware's clock said in
  the handoff, and the ticks since (kernel/timer.c). (Since 0.0.348 the
  machine's own clock counts the seconds, and the ticks count only
  between two reads of it: "The clock of the machine", below.) That is
  Greenwich's
  time, and nothing tells a machine where it stands: the firmware of
  QEMU's machines says no time zone on either architecture, which was
  looked at. So it is a variable, `clara:*time-zone*`, counted as Common
  Lisp counts a time zone, in hours that the place is behind Greenwich,
  which is 5 for New York in winter. It is in the language's package and
  not in the window manager's, because the language is what goes by it:
  `decode-universal-time` without a time zone, and whatever else tells the
  time one day, a calendar for one.
- `decode-universal-time` and `get-decoded-time` are Common Lisp's, in
  lisp/boot.lisp: the arithmetic of kernel/timer.c the other way round,
  with the day of the week from the fact that 1900 began on a Monday. A
  time zone is a whole number of hours there, since the language had no
  ratios until 0.0.159 (#209, done in 0.0.312), and daylight
  saving time is never in force, since nothing knows
  when it is: both are what the standard's ninth and eighth value are for,
  and both are left as they are until the language can say more. There
  was no `encode-universal-time`, which no clock needs, until 0.0.203:
  FILE-WRITE-DATE needs it (#210). lisp/tls.lisp keeps
  its own few lines for the dates of certificates, which are Greenwich's
  whatever the variable says.
- The time zone goes across an upgrade in the account of the world that
  leaves, `(:time-zone 5)`, as the order of the launcher's list does. It
  is a number that was said at a prompt, which is no definition, so the
  text of `/home` does not have it; and every newer build that `make run`
  hands a machine makes the world anew, which would put the machine back
  in Greenwich several times a day. The account is read after the text,
  so what was said last holds. The clock's function does not go across:
  it may be one that the text defines, and the text is loaded anyway.
- What the clock cannot know. A machine that is paused counts no time,
  and is behind by that much for as long as it runs: eight seconds of
  QEMU's `stop` were eight seconds lost (issue #207). The firmware's clock
  is read once, as the machine starts, and a driver for the clock itself
  would be what reads it again.
- It is tested without a clock that moves. The thread sleeps until the
  time can be divided by `clara.windows::*beat*`, which is 1, and START
  makes no thread at all when that is NIL: under SBCL it is NIL, the
  tests tell the time themselves (`tell-time`, with a time of their
  choosing), and hold every pixel of the bar against a rule of their own,
  at every width at which something comes or goes, in both kinds of
  letters. A thread that woke by SBCL's clock would draw on a test's
  screen in the middle of a look at it. That the thread wakes by itself is
  tried where time is real, in the world that each machine saved and
  started again: its session gives the window manager another clock and
  waits for the bar's words to be that clock's, with nobody telling it,
  and then gives the system's own back and holds the pixels of the bar
  against the day and the time. The first session of a machine has two
  lines for the clock that wait for nothing: its boot was the one that had
  the fewest seconds to spare on a slow runner of CI (issue #213), and
  every machine has one.

## Settings (decided for issue #58, 2026-11-27)

- Julio's issue asks for "a settings application to manipulate various
  aspects of ClaraOS, both in the system and the desktop". The system had
  its settings already: they are variables, which a form at a prompt
  sets, `clara:*time-zone*` and `clara.sound:*volume*` and the rest. So
  the application is a window onto those variables and holds nothing of
  its own. A line says what its variable holds, and a change sets the
  variable, as `setq` would. The two ways are one: what was set at a
  prompt shows in the window, which looks again every second, and what
  was set in the window is what a form finds. An application that kept
  its own table of what was chosen would have had to be told of every
  `setq`, and would have been wrong whenever it was not.
- Nine lines, under three headings. System: where the machine is, for
  the clock, and how loud it is. Desktop: the letters of the bar, the
  list and the titles, and their size; the letters of a window of text,
  and their size; and whether the bar has a clock. REPL: how many rows a
  window keeps for Page Up, and how many typed lines it remembers. They
  are the variables that the manual tells a user to set and that have a
  few values worth choosing among. What is not there is what has no such
  few: a colour is three numbers (issue #214), the order of the
  launcher's list is a list (issue #215), and where releases and packages
  come from is a text (issue #216).
- A line goes through its values a step at a time, with the arrows to the
  left and to the right, and nothing is typed into it: a time zone is one
  of 27, how loud the machine is one of 21, a size one of 8 or of 16. A
  field that takes text would be an editor in a row, and none of the
  nine needs one. A value that somebody set elsewhere and that is none of
  the line's own, 37 for how loud, is said as it is, and the first step,
  either way, goes to the nearest of the line's.
- A line shows a `<` before its value when there is a value that way and
  a `>` after it when there is one that way, each in a cell of its own
  that stays where it is whatever the value says: they are what tells a
  user that the arrows do something there, and they are where the pointer
  clicks, as often as it likes without moving.
- The last row names the variable that the picked line sets, the way a
  form names it, and says what it is for: `clara.sound:*volume*: how
  loud the machine is`. The window is the way to the variable for whoever
  does not know its name, and should leave them knowing it.
- The list is the application's own, in its file. There is no
  `define-setting` for a package or a user's file to add a line with
  (issue #217): one list has one user so far, and what a setting needs to
  be for a second one is not known before there is a second.
- The letters of the bar show at once. The window manager made them of
  `clara.windows:*font*` when it started, and until now another font
  meant stopping it, which ends every application, and starting it again.
  `clara.windows:redraw` makes the letters again of what the variable
  says and puts the whole screen together in them; the line calls it,
  and so can a form. The sizes of that line end at 16 pixels, which is
  what the strips of the bar and the titles have room for (issue #177).
- The letters of a window do not. A window reads `clara.windows:*text-font*`
  as it opens and keeps what it read (issue #176), so the line is for
  the windows that open from then on, which its note says, and the
  window of the settings itself stays in the letters that it opened in.
- The window itself is in the letters of the windows of text when the
  screen has room for its 62 cells in them, and in the console's when it
  has not (`letters-for`). `Sans` at 13 pixels, the first family that the
  arrow comes to, has cells of 13 pixels, since every cell of such a font
  is as wide as its widest letter (issue #179), and 62 of them are wider
  than the 800 pixels of a screen under QEMU: the `>` of every line
  would lie outside it, in the one window where letters that came out
  too large are made smaller.
- Letters that the machine has no file of are not set. The line makes
  the font before it sets the variable, and what goes wrong in that is
  said in the last row: a bar that silently fell back to the console's
  letters while the line said `Serif` would be a line that lies.
- What is set goes across an upgrade, in the account of the world that
  leaves. lisp/system.lisp has the six variables besides the time zone
  (`clara.system::*settings*`), each with the value that it had when the
  file was loaded, which is the one that the system came with, since
  nothing of the user's has run by then. A world that leaves writes down
  the ones that hold something else, as it writes the user's variables:
  `(:name "CLARA.SOUND" "*VOLUME*" :variable)` and `(:value "CLARA.SOUND"
  "*VOLUME*" "35")`. That is a form that the account already had, so
  nothing new is read: `arrive` gives the variable its value, says it by
  name among the user's, and says of a value that was no text, a clock
  that is a function, that the variable is as this system makes it. It
  then has the screen put together again, since the letters of the bar
  were made before the account was read.
- By the variable, and not by the line of the window: two lines are
  parts of one variable, and what was set at a prompt goes across like
  what was set in the window, since nobody should have to remember which
  way they set a thing. The time zone keeps the line that it had,
  `(:time-zone 5)`, which every system since 0.0.63 reads.
- Only what is no longer as the system came. A variable that nobody set
  has the newer system's value after an upgrade, which may be another:
  an account that named every variable would hold a newer system to the
  choices of an older one that nobody made.
- The account and not the text of `/home`, for the reason that the time
  zone is there: a `setq` is no definition, so the text does not have it,
  and the account is read after the text, so what was set last holds. A
  world that is made anew for another reason, an image that was deleted
  or refused, has no account and so the system's own values, as it has
  Greenwich's time (issue #218).
- The application is a file that the launcher loads when it is first
  picked, like Emma, Jaid and Ares, and not a part of the world: it
  costs a machine nothing until then, and the first boot of CI had no
  seconds for another file then (issue #213). The six variables are named in
  lisp/system.lisp as well, which is in the world, because the account
  is written whether the window was ever opened or not; a test holds the
  two lists against each other.
- The window looks at its variables once a second when nothing happens
  to it (`clara.settings::*look*`), which is what makes a `setq` at a
  prompt show in it. It costs what nine lines cost to put into words,
  and draws nothing when they say what they said.

## Finding (decided for issue #59, 2026-11-27)

- Emma finds text (Julio: "Add ability to find text in Emma editor").
  Ctrl-F asks `Find: ` in the status row, Enter looks for what was typed
  there, and Ctrl-G looks for the same once more. Ctrl-F is the key that
  finding has nearly everywhere, and Ctrl-G the key for the next one in a
  good many places, the programs of the Mac among them, where it goes
  with the other key of the two. Emma had neither in use.
- The question is the status row's, which asked for the name of a file
  before (`ask`): what is typed is the answer, Backspace takes a character
  back, Ctrl-V adds the first line of what was copied, Escape gives it up.
  So the text is looked for when Enter hands it over, and not while it is
  typed. An answer of nothing looks for nothing.
- It is looked for from the cursor to the end of the text, and then from
  the start of the text down to the cursor, so the place where the cursor
  stands never decides whether a thing is found, only which one comes
  first. An editor that stopped at the end would have its user go to the
  top of the text before every look. The row says when the looking began
  again at the start, since the window then moves up where a hand expected
  it to move down.
- What is found is highlighted, by the mark and the cursor that the
  pointer highlights with, the cursor behind it. Nothing new is drawn for
  it, and everything that is done to what is highlighted is done to what
  was found: Ctrl-C copies it, a character or Ctrl-V takes its place, a
  key that moves the cursor leaves it. That is also how one thing is put
  in the place of another, with Ctrl-G for the next: there is no key for
  that of its own. And because the cursor is behind what was found, the
  next look begins there, so what is found twice in a row is never the
  same place, nor one that lies over it: `aa` is in `aaa` once.
- A letter is found in either case. Most of what is looked for in a text
  here is a name of Lisp, which the reader takes in either, and whoever
  looks for a word in a sentence means the word at the start of a
  sentence too. The letters are those that `string-downcase` knows, the
  ones from `a` to `z` (issue #205). Every other character is itself.
  Both strings are made small letters and then held against each other
  a character at a time, by a loop of the editor's own, because the
  language had no `search` then, no `string-equal` for a part of a
  string and no `char-equal`. SEARCH came with 0.0.82, the part of a
  string with 0.0.97 (issue #232) and CHAR-EQUAL with 0.0.169 (issue
  #231), and the loop is still the editor's (issue #333).
- What is looked for lies in one line, since the row reads one line and a
  line's end cannot be typed there. So the text is gone through a line at
  a time, each made small letters as it is come to, and nothing is put
  together of the whole text.
- A line that the window does not show comes to the middle of the window,
  where a key that moves the cursor moves the window no further than it
  has to: what was found is read with the lines above it and below it,
  and a definition that was looked for by its name has its body under it.
  A line that the window shows stays where it is.
- The row says what a hand could not see for itself: that the looking
  began again at the start (`none further down: the first in the text`);
  that what was found is the only one, which it is when the next one
  behind it is itself, so every look that finds something looks once
  more from there; and that there is none, with what was looked for,
  since a slip of the finger is the usual reason. After Ctrl-F has found
  one of several it says that Ctrl-G finds the next one, which is where
  that key is learned. What is not found changes nothing, what is
  highlighted included.
- Each window remembers what was looked for in it (`sought`), as it has
  its own text, and forgets it when it closes. What was copied is the one
  thing that the windows share, and Ctrl-V brings it into the question.
- What it costs: a look through all of lisp/net.lisp, 2783 lines and 130
  KiB, takes 3.6 thousandths of a second at a kernel that the Mac runs
  itself. Each line is copied in small letters for the look, so a look
  leaves as much to collect as it went through.
- It is tested where it can be seen. Under SBCL the tests press the keys
  and look at every cell of the window: what is highlighted, where the
  cursor and the window are, and what the row says, for what is found
  further down, from the start again, where it was, and not at all; for
  capitals on either side; for what begins at the cursor and what the
  cursor is in the middle of; for a line that is longer than the window
  is wide. And among other keys as they come the editor is held against
  the second one of the tests, which keeps the text as one string and has
  SBCL's SEARCH look through it. A boot presses Ctrl-F and Ctrl-G on
  QEMU's keyboard in a window of Emma and looks at the cells that are
  highlighted (tools/volumes.txt).

## Sanitizers (decided for issue #60, 2026-11-27)

The C of ClaraOS is looked at by the compiler's sanitizers, as the C of a
program is, and it takes two ways, because this C is a kernel.

- **Undefined behaviour is checked in the kernels themselves.**
  `make test SANITIZE=undefined` builds both kernels with every check that
  clang's `-fsanitize=undefined` stands for: arithmetic that does not fit
  its type, shifts, an index outside its array, a load through a pointer
  that is null or not aligned for what it points at, an offset that takes a
  pointer round the end of memory, a call through a pointer to another
  kind of function, and the rest. Such a check needs nothing of the
  machine: it is a comparison and a call. What it calls is in the kernel,
  kernel/sanitize/undefined.c, one function for each kind of check under
  the names and with the arguments that the compiler has for them, and each
  says where it was and what was about to happen and stops the machine:
  `panic: undefined behaviour at kernel/main.c:25:54: 2147483647 + 1 is not
  a value of 'int'`. So the test is the boots of `make test`, with the same
  sessions, on the machines that the C is written for, and it is all of the
  C: the handoff, the code for each processor, the drivers' primitives, the
  ciphers with what a server sent.
- **A report is a panic, and nothing is gone on from.** The sanitizer can
  be told to say what it found and to go on (the default), which finds
  several things in one run. Here the first one stops the kernel
  (`-fno-sanitize-recover`): a boot that has reported something has not
  passed, tools/boottest.sh ends a boot at a line that begins with
  `panic:`, and a kernel that goes on after undefined behaviour says
  nothing that can be relied on. The checks are also smaller that way,
  since what follows a failed one is no code at all.
- **Signed overflow is undefined, whatever the compiler would make of it.**
  From version 20 on clang takes the sum of two signed integers that does
  not fit to wrap around on the kernel's two targets, which are Windows's
  to it, as Microsoft's compiler does, and it leaves the check of a shift
  to the left out for that; Ubuntu's clang 21 does not. The kernel that
  checks itself is built with `-fno-wrapv`, so that both compilers hold it
  to what C says, and the kernel leans on neither.
- **Such a kernel is another system, and is never the one that is
  released.** Its one more source is not among the files that the kernel
  is otherwise built of (kernel/sanitize/ is no directory that the Makefile
  takes sources from by itself), so the digits of its name are others, the
  build links the kernels again when the kind changes, and a kernel in
  build/esp that is not the kind that was asked for stops the build, by its
  name. Its objects are in directories of their own. A kernel without
  SANITIZE has no check in it and not a byte of that file: it is what it
  was.
- **It is slower, and is given time.** Only what runs in C is slower,
  and a world is the processor's code through and through: where both
  machines are emulated, as on CI, the boots take half as long again, and
  the one that collects at every safe point, which is the collector's C
  from end to end, twice as long. Every boot is given three times its
  time (`PATIENCE`, tools/boottest.sh): the times were set for the
  released kernel, with seconds to spare on a slow runner (issues #122,
  #213), and a boot that runs out of time says nothing about the C.
- **Addresses are checked on the computer that builds the system.** The
  address sanitizer keeps a second memory beside the first, a byte for
  every eight, which says what may be touched, and puts a border that may
  not around every variable. A program gets that from the compiler and a
  library. A kernel has to give it to itself: the second memory mapped
  for everything that it maps, before its first instrumented instruction,
  on two processors, under a compiler that offers the kernel's kind of
  this sanitizer for neither of ClaraOS's targets (issue #237). So the C
  that needs no machine is taken out of the kernel and run as a program
  (`make sanitize`): the sums, the ciphers and the signatures, the
  functions for bytes, the console's printing, and the runtime of Lisp.
  Each file is compiled as it stands. What they ask of the rest of the
  kernel is tools/host/machine.c, some sixty functions: page frames from
  one stretch of memory, the heap's addresses, threads of which one runs
  at a time, the timer's interrupt from a thread of its own, the console
  on standard output, and the answers of a machine without a screen,
  ports, a PCI bus or a power button, in the words in which a real one
  without them gives them. The program runs their self-tests, with the
  undefined-behaviour sanitizer in it as well.
- **The host's machine refuses more than a real one.** A page frame that is
  free is filled with a byte and may not be touched; a frame that is
  mapped into the heap has its bytes at the heap's address and at no
  other, where a real machine has it at both; the heap's addresses may be
  touched only where a frame is mapped. All three are the address
  sanitizer's to enforce (it can be told what may not be touched), and
  they find the frame that is used after it was freed and the write past
  the end of the heap, which have nothing to do with borders around
  variables.
- **The world there ends before the processor's code.** A world is
  translated for the processor before it is used (M16b), and the kernel
  panics when it is not. The host makes no such code: on x86-64 the code
  and the two routines of entry.S go by the calling convention of the
  kernel's target, which is not the host's, and the code is written
  through one address and run at another, which needs page tables. So
  tools/host/world.c does what `new_world` does up to there, the
  collector's test, boot.lisp, the evaluator's texts, both with a
  collection at every safe point, the compiler, its texts on the machine
  of vm.c, with a collection at its safe points, and the compiler compiled
  by itself. Those functions are lisp.c's own, so world.c is that file,
  included whole, with one function after it: lisp.c does not change for
  it, and the order of `new_world` is written down twice.
- **What the address sanitizer does not see.** One object of the heap
  written into from the object before it: they lie side by side, and no
  border is between them. What that leaves is the collector's to find,
  which walks the heap by its headers and panics at a word that leads to
  no object. And nothing that the host does not run: code for a
  processor, the image, the drivers' primitives on a real device's
  registers, the substrate proper (pmm.c, vm.c, thread.c, the handoff),
  which have the first way only.
- **A workflow of its own.** .github/workflows/sanitizers.yml runs both
  on every pull request and every push to main, as jobs beside CI's, on
  runners of their own, so the time of CI's own jobs is as it was. The
  boots there are in the four parts that CI has them in, each in a job of
  its own (issue #373), and leave out what `make test` does before them,
  the tests of the Lisp files under SBCL and the laying out of a release:
  no C of the kernel's runs in either. None of these jobs is a check that
  the ruleset on main asks for; that is Julio's to say (issue #241).

## Emoji (decided for issue #62, 2026-11-27)

- The issue asks for emoji across the system (Julio: "Emoji support
  across the system."). The language had them from its first day: a
  character is a code of Unicode, a string holds any of them, and text
  outside the heap is UTF-8, so an emoji could be read, kept in a file
  and written to the serial port. The screen was what had none, and
  showed a box. So this is about pictures: where they come from, which
  characters get one, and what a window of cells does with a character
  that is wider than a letter.
- The pictures are a font's, and the font is Twemoji: the emoji that
  Twitter drew and gave away, as the font that Mozilla made of them for
  Firefox, version 0.7.0, 3,689 pictures in 1.4 MiB, which are the emoji
  of Unicode 14. It is the one font of emoji that is what the renderer
  already reads. Its glyphs are outlines of TrueType's kind, and a
  picture is so many of them laid over each other, each in one colour:
  the tables "COLR", in its first form, and "CPAL". So a picture is the
  rasterizer that there is, called once for each layer, and the
  substrate's function that lays a colour on by shades. The others are
  pictures of other kinds. Google's Noto Color Emoji is bitmaps in PNG,
  10 MiB of them, or layers with gradients that run from colour to
  colour, the second form of "COLR"; Apple's is bitmaps and nobody's to
  hand on; and a font of emoji as plain outlines, Noto Emoji, is line
  drawings in the colour of the text, which is not what anybody means by
  the word.
- The price is the size. The system's directory grows from 4.2 MiB to
  5.6, a third, and that much more is fetched and copied by a machine
  that takes a newer system, and lies on its volume twice for a moment.
  The file is among the system's fonts, read into memory by the handoff
  with the others, so that the pictures are there wherever the letters
  are; reading it is too little of a boot to measure (#256).
- A picture is a glyph like a letter's, made when it is first drawn and
  kept beside its font: its layers, each the shades of the glyph that it
  names and the pixel of its colour, laid on in their order. A colour
  that shows only in part fades the shades of its layer once, when the
  picture is made. A layer may say that it is in the colour of the text,
  and a font of emoji that is plain outlines is drawn in that colour
  throughout: `clara.type:define-family` gives the name Emoji to another
  file.
- One rule says which font a character is drawn in: the text's own, and
  the pictures' for a character from the code 8192 on that the text's
  font has no glyph for. An emoji is at the size of the text and on its
  baseline. So the heart that Sans has is the heart of Sans, in the
  colour of the text, as the trade mark sign in a page is a letter and
  no blue square; the character that Unicode has for saying "as a
  picture", U+FE0F, makes either the picture. The other rule, every
  character of Unicode's list a picture wherever it stands, is simpler
  to say and wrong in every page that has such a sign in a sentence.
  The other characters that are there to be passed over, the space of
  no width for one, are no part of this and are the box that they were
  (#258).
- The font says which characters are one picture between them: the two
  letters of a country, a hand and a colour of skin, people and the
  character that joins them, a digit and the frame of a key. That is the
  table "GSUB", in its lists of the kind that puts one glyph in the place
  of several, and nothing else of it is read. A list is asked only where
  the next character is one that can go with the one before it, since
  the lists are long and most text has no such character. What the font
  has no picture for between them is drawn a character at a time, and
  the characters that only say something, the joiner and the ones that
  pick a form, show nothing by themselves. The font has each row in one
  spelling, with U+FE0F wherever Unicode wants it, and a row that is
  written without is not one picture (#257).
- Which characters are emoji is Unicode's list and not the font's: a
  table in lisp/draw.lisp, 1,424 characters, which tools/emoji.py makes
  of Unicode's file. It is what says that a character takes two cells,
  and that must not depend on a file that a machine may be without, or
  on which file it is: a row is laid out before anything of it is drawn.
  The table is that of Unicode 17 and the font's emoji are those of 14,
  so thirty-four characters have their two cells and a box (#255).
- A window of text stays a grid with a character to the cell, and an
  emoji takes two cells. The string that is drawn has a character of its
  own in the second cell, `clara.draw:+taken+`, the code 65535, which
  Unicode keeps free of characters for good: so a place in such a string
  is still a cell, and whatever counts cells by characters goes on doing
  so, the cursor, what is highlighted, the colours of a row, where each
  character of a line that is read was drawn. The other way, strings as
  the text has them and every place worked out from the widths before
  it, changes every sum in every window. The price is that what stands
  in cells is no longer the text: `clara.draw:in-cells` makes the one of
  the other and `from-cells` the text again, and a terminal, which keeps
  cells, does not keep the characters that show nothing. Nor is anything
  joined in cells: a flag there is two letters, each a picture. A cell
  that held several characters would be another kind of row (#252).
- In cells every emoji of the table is a picture, also the few that a
  font of letters has a shape for, thirteen in Mono: there the width has
  to be known from the character alone (#254). Among the console's letters, which are 8 pixels
  wide, a picture is in the family Emoji at the largest size whose line
  is no higher than a cell and whose pictures are no wider than two, 13
  pixels to the em for Twemoji.
- A window takes part by making its rows with `in-cells`. The terminal
  does, and so the REPL: it writes an emoji into two cells, begins the
  next row when one is left, leaving that cell nobody's, takes both back
  at the key that takes a character back, highlights and copies an emoji
  whole, and blanks the half that is left when the other half is written
  over. Emma, Jaid, Parker and Settings do not yet (#249, #250), and
  show what they showed, a box in one cell, since an emoji that has no
  `+taken+` after it is drawn as any character that the font has no
  glyph for: nothing changed for a window that was not taught. The
  console before the window manager is not taught either: it is the
  substrate's twin, cell for cell, and has to work without a file
  (#253). And no key types an emoji (#251).
- Nothing in the file is trusted, as with the letters. What it says of
  its colours is held against its tables once, when a font is first made
  of it, and a file that says more than it has room for is refused; a
  picture of more than 256 layers, or of layers that the file has not,
  shows nothing; no more than 16 characters are one glyph, and no more
  than 4096 lists are looked at; a list that cannot be read joins
  nothing. None of that is an error at the time of drawing.
- It is tested against what it did not make. FreeType says which layers
  every glyph of the file has and in which colours, as a sum
  (`fontcheck colours`), and the host tests work the same sum out.
  HarfBuzz says which glyphs a row of characters comes to: for a sample
  in the host tests, and by hand for every sequence of Unicode's
  emoji-test.txt, 5,225 of them, with not one that differed. The rules
  are tried on files that the tests put together, right ones and wrong
  ones, with every pixel held against the layers; and a kernel and SBCL
  count the same pixels of one face.

## Sequences (decided for issues #82, #83 and #84, 2026-11-29)

- What takes a sequence takes a list, a string or a vector, and a program
  that goes well under SBCL should go well here: that is what the three
  issues have in common. Each function has the two ways written out, a
  walk for a list and the places of a string or a vector read with AREF
  (lisp/boot.lisp, "Sequences"). The other way was one loop for all
  three kinds, over a function that hands out the next element: a call
  for every element, which is what a long list costs, and where the
  collector is tested every call is a collection.
- A list is walked and never measured (issue #82). FIND and POSITION,
  with their -IF and -IF-NOT, stop at what they look for, so a list that
  ends before the `:end` that was named is an error only when the walk
  comes to the list's end first; and a list that is shorter than its
  `:start` is found out the same way. That is SBCL's rule, and Common
  Lisp leaves it open. Until 0.0.79 the rule was the one of strings and
  vectors, a part that is not there is an error, at the price of a walk
  for the length: one rule for the three kinds, but a program that names
  an end past a list's length went well under SBCL and stopped here.
  What cannot name a part of anything, a start or an end that is no
  number, a start below 0, an end before the start, is refused before the
  walk. With `:from-end` the last one is asked for, and COUNT asks for
  all of them: both go through the whole part, so for them it has to be
  there, as in SBCL. A string and a vector know their length, and say at
  once that a part is not there. SUBSEQ of a list signals the same
  errors from 0.0.327 (issue #330). Before, it gave what the list had.
- A sequence that is made is of the kind that was given: REMOVE and its
  two kin, REVERSE and SUBSEQ give a new string of a string and a new
  vector of a vector. SORT and NREVERSE change a string or a vector where
  it is and give that same one. Common Lisp allows them to, and does not
  ask it; but a program that sorts a vector and then looks at the vector
  and not at what SORT gave is common, goes well under SBCL, and would go
  wrong in silence here. A list they leave alone, as before, and give a
  new one. SORT keeps the order of what its predicate does not tell
  apart in a vector as in a list, since it sorts the elements as a list
  and puts them back; SBCL's SORT of a vector does not keep it.
- REDUCE of nothing, with no `:initial-value`, calls its function with no
  arguments, which is Common Lisp's rule: 0 for `+`, 1 for `*`, and an
  error for a function that takes no fewer than one. It gave NIL for an
  empty list (issue #294), and the same loop written for a vector would
  have had to give NIL on purpose.
- The -IF-NOT functions and `:test-not` are there, though the standard
  says that they are on their way out: programs have them, SBCL takes
  them, and each is one more word to `%seek`, which FIND, POSITION and
  COUNT are, with their -IF and -IF-NOT: an element passes when the test
  says no. `:test` and `:test-not` in one call are refused, as SBCL
  refuses them.
- SEARCH reads both sequences by their places, so a list is copied into a
  vector first: one copy for a call, where a list read by its places
  would be walked from its start for each of them. Its parts have to be
  there, in a list too, as in SBCL.
- What stays as it was. REMOVE takes `:test` and no other keyword
  argument, REMOVE-IF and REMOVE-IF-NOT none (issue #329), and EVERY and
  SOME one sequence (issue #328; several since 0.0.151). REDUCE has its other keywords since
  0.0.106, and MAP and MAP-INTO are there since 0.0.102 ("What a small
  language model asked for", below). MAPCAR and its kin, MEMBER and
  ASSOC take lists, as they do in
  any Common Lisp. CONCATENATE makes a string of strings or a list of
  lists (issue #331; any kind of sequence since 0.0.146), and of the functions on sequences that are
  not there the manual names ELT and COPY-SEQ (issue #332). (REMOVE and
  its two have their keywords since 0.0.127, and the functions that
  were not there are there: "The other functions on sequences", below.
  The calls that chance makes are 30,000 since then, of 42 functions.)
- SBCL's own functions are the second opinion, at every run of the
  tests. lisp/boot.lisp is the one file that SBCL never loads, so its
  functions cannot be called there as they stand; but these are Lisp,
  and the host tests read them out of the file into a package where
  their names are other symbols, as they do with DECODE-UNIVERSAL-TIME,
  and give them and SBCL's the same 20,000 calls that chance makes.
  The evaluator's texts are then few: what a kernel has to show is
  that its evaluator, its compiler and its processor run these
  functions, a form or two for each, and what an error says. The
  other way was to have the texts carry all of it, some hundred and
  thirty forms: the boot that collects at every safe point has the
  evaluator walk these functions, with some seven collections for
  every element of a sequence in a text.

## Minimizing, maximizing and other sizes (decided for issue #99, 2026-11-30)

Julio's issue: "In the Window Manager, allow windows to be maximized,
minimized, and resized."

- A window that is minimized is off the screen, and that is all. A
  program draws on a surface and never learns how much of it can be seen
  (above, under windows), so not being seen at all is nothing that it has
  to be told: it goes on, draws, and what it shows when the window is back
  is what it drew by then. The focus goes to the window below, since the
  focus is the top.
- The bar has the titles of the windows that were minimized. It had room
  between its button and what its right-hand end says, and a title there
  is one click from being back; a line in the launcher's list would have
  been two, and a strip of its own along the bottom would have taken
  twenty rows from every window. The titles stand in the order in which
  the windows left, so a title stays where it was seen until one before
  it goes. They share the room in places of one width, 144 pixels at the
  most: with more windows than the bar has room for at that, the places
  are narrower and the titles cut short, and every window still has one.
  A screen so narrow that the system's name leaves no room has no titles,
  and `raise-window` brings a window back there; nothing else was done
  for it, since the name is twenty letters and such a screen is the
  tests' (issue #368). Since 0.0.165 the bar has the title of every
  window, in the order in which the windows were opened (issue #419:
  "The bar has the title of every window", below).
- Alt with Tab goes through the windows on the screen and leaves the
  minimized ones where they are. A key that brought them back in their
  turn would bring back with the second press what the first had put
  away. No key minimizes or maximizes yet, and none brings back: which
  keys is a question of its own (issue #365), and the functions do from a
  prompt what the pointer does.
- The size of a window is its program's to give. The inside is a surface,
  page frames that the program's thread writes to without asking, and
  another size is another surface: only the program knows when it is not
  drawing on the old one. So `new-surface` is the program's call, like
  `close-window`, and the window manager has no way of its own to change
  a size. What it has is a wish: whoever lets go of an edge, clicks the
  box or calls `resize-window` says which size is wanted, the program is
  told by the function that the window was opened with (`:resize`), and
  until it answers the window is as it was. A program that computes
  answers when it gets round to it, and its window stays whole meanwhile.
- The place goes with the size. A window that is maximized lies in the
  corner under the bar, and one that is wished back lies where it was;
  were it moved at once and given the size later, it would be seen in
  between, at the new place in the old size. So the wish keeps the place,
  and `new-surface` moves the window as it gives it the surface, with the
  lock that the screen is put together under. Whoever asks for the size
  or the place asks with that lock as well, since 0.0.118 (issue #386,
  "A window's size and its place are read with the lock" below): a
  thread that asked between the two saw the new size at the old place.
  What a window was before it
  was maximized is kept with it from the moment at which its program
  answers that wish, and forgotten when the program gives it any size
  that is not the answer to one: a size of the program's own is the
  window's size, and there is nothing to go back to.
- A window whose program takes no other size is as it always was: no box
  that maximizes, and edges that take hold of the window. Nothing changes
  for a program that was written before this, Julio's own among them,
  but that its window can be minimized, which asks nothing of it.
- An edge is the line of the frame and four pixels outside it, and
  nothing is drawn for it: the pointer's picture says that the edge is
  there, an arrow that points both ways. A grip that is drawn would have
  taken pixels from the inside, which is the program's to the last one,
  or made every frame wider. The pixels outside the line are the desk's
  or another window's, which lose them to the window on top, as they lose
  a click on anything that lies over them.
- The right-hand edge, the lower one and the corner between them. The
  left edge and the top would move the corner of the inside, which is the
  window's place, and the band along the top is where a window is taken
  to be moved. They can be added (issue #366); what is there reaches
  every size.
- An outline goes with the pointer, and the window is as it was until the
  button comes up. Giving the window every size on the way would be a
  surface made and freed, and a terminal's rows laid out again, at every
  move of the pointer, by every program, also by one that is busy. One
  wish at the end is one answer (issue #367 has the other ways). The
  outline is a layer of the screen like the launcher's list, over the
  windows and under the pointer.
- The boxes are letters, `-`, `+` and `x`, in the letters of the titles:
  the close box was one already, and one way of drawing them is one rule
  in the tests. They stand at the right-hand end of the band in that
  order. A band keeps 24 pixels beside them to take the window by, which
  is as narrow as a window can be opened, so a window that is narrower
  than the boxes need has fewer: the one that minimizes goes first. The
  close box is there however narrow the window is, as it was.
- A window is as large as it is wished to be, to the pixel. A program
  whose text stands in cells has as many of them as there is room for,
  from the upper left corner, and leaves blank what is over: so a window
  that is maximized fills the screen, and an edge stays where it was let
  go. The other way, a window that takes the largest number of whole
  cells, leaves a strip of the desk beside every maximized terminal.
- A terminal lays its rows out again at another width. The rows say
  where a line went on in the next (`joined`), so the lines are there to
  be put together: a row that went on was written to its last cell, with
  spaces where it says nothing, but for a last cell that was left to
  nobody before an emoji, which is taken out again. Each line is then as
  many rows as it takes at the new width. A line is what was written up
  to its end: a tab is the spaces that it was, and a row that was written
  back over after a carriage return says what it said last. A row is kept
  without the spaces at its end, so the spaces that a line ended with are
  not there either: where they had begun a row of their own, that row was
  blank, and at another width it is gone (issue #371 has the three). Most lines
  are one row that has room at the new width as it is, and those rows are
  not touched; all the rows that are kept are gone through all the same,
  which is the price of keeping rows and not lines.
- What the terminal remembers of places goes with the text. The cells of
  the line that is being read, of the lines before it that the form is
  made of, the parenthesis that the hint is for, where the button went
  down and what is highlighted are each a row by its number and a column,
  and each is told where its text is now, so that a line that is being
  typed goes on being typed, and what is highlighted is the same text. A
  window that looks back still begins with the row that has what its
  first row began with. The oldest row that is kept keeps its number.
- A line that fills its last row to the last cell is that row, written
  full, with the next character to go into a row that is not begun: what
  writing it leaves. A terminal that took a character back across the
  start of a row has an empty row begun instead, and the two cannot be
  told apart afterwards from what the rows say; the first is what most
  lines are.
- Emma, Jaid and Parker have the columns and rows that there is room for,
  and the row of the status lies under them, across the whole window and
  down to its lower edge, where a status belongs. Each begins no further
  down its text or its list than leaves the window full.
- Ares lays its page out again. A page is laid out for the width of its
  window, from what was read of it, and kept what was laid out alone; it
  keeps what was read as well since, the page that is shown and the twenty
  that the window can go back to, each of which is laid out again when
  the window goes back to it and has another width by then. The price is
  the memory of those trees, for as long as the window is open. Where the
  window is in a page is a number of pixels down it, which is another
  line in a page that is laid out anew: the window is at the same part of
  the whole, which is near what it showed and not exactly it (issue
  #369). The link that Tab picked is picked still, a link being a number
  in the page however it is laid out.
- Settings keeps its size: its window is as large as what it lists (issue
  #370).
- It is tested where it can be seen. The tests' rule for every pixel of
  the screen has the boxes, the bar's places, the outline and the
  pointer's four pictures, each said there a second time; a walk of 100
  steps at random minimizes, brings back, wishes, answers at once, later
  and with other sizes, and takes the pointer over the boxes, the edges
  and the bar. A terminal that has had sizes at random is held against one
  that had the last of them all along and was written and typed the
  same: the rows, and every pixel. The boots take a window by its box and
  by its edge with QEMU's mouse.

## The ends of a string, and what kind of character a character is (decided for issues #197 and #334, 2026-12-01)

Both came of one file, the calculator on Julio's disk, which takes the
blanks off the end of a line and then looks for its last character that
is no digit.

- STRING-TRIM, STRING-LEFT-TRIM and STRING-RIGHT-TRIM are one function
  that is told which ends to look at (`%trim` in lisp/boot.lisp), so the
  three came together, the two of issue #289 with the one of #197. They
  are Lisp: the characters to take off come as a list, a string or a
  vector, and FIND knows all three.
- What is in the bag is held against a character with CHAR=, as in SBCL,
  so something there that is no character is refused when the look comes
  to it. `(string-trim '(" ") line)`, a list of a string where a
  character was meant, is the mistake that this is for: with EQL it would
  be a string that is quietly left as it was. A bag that is no sequence
  is refused before anything is looked at, in the name of the function
  that was called.
- With nothing to take off, what comes back is the string that was given
  and no copy of it. Common Lisp allows either and SBCL gives the string,
  so a program that goes on to change what it got changes the same thing
  here and there.
- The functions that say what kind of character a character is are in C,
  beside the ones that change a letter's case (kernel/lisp/builtin.c).
  They call nothing that they were given, and a function in C adds
  nothing to lisp/boot.lisp, which the boot that collects at every safe
  point walks. Beside the six of the issue there are BOTH-CASE-P,
  GRAPHIC-CHAR-P and STANDARD-CHAR-P, which are a line each there and
  are what Common Lisp has of the kind.
- A capital is a character that CHAR-DOWNCASE changes, and a small letter
  one that CHAR-UPCASE changes: UPPER-CASE-P, LOWER-CASE-P, BOTH-CASE-P,
  ALPHA-CHAR-P and ALPHANUMERICP ask the two functions that change the
  case (`capital` and `small`) and have no table of their own. Common
  Lisp wants the five and the two to agree, and this way they cannot do
  otherwise; and the letters beyond ASCII come to all of them at once
  when they come to the two (issue #205).
- Until then a letter is a letter of ASCII, and `(alpha-char-p #\é)` is
  NIL where SBCL says T. The other way was to refuse a character from
  beyond ASCII, so that no program gets another answer here than there:
  but a program that goes through a text with one such character in it
  would stop, where its answer for every other character is right, and
  Common Lisp leaves it to each system which characters beyond the
  standard ones are letters. The manual says it where it says the same
  of STRING-UPCASE. A letter that has no other case, which no table of
  cases will ever tell, is issue #382.
- A digit is one of ASCII's ten, and in a radix above ten one of its
  letters, in either case, whatever the letters come to be: those are the
  digits that the reader takes in a number. SBCL takes the digits of
  other scripts as well (issue #382).
- GRAPHIC-CHAR-P is SBCL's own rule, which needs no table: the codes from
  32 to 126 and every code from 160 on. STANDARD-CHAR-P is true of the 95
  of those that ASCII has and of the end of a line.
- SBCL's functions are the second opinion on the three that are Lisp, at
  every run of the tests, as they are on the sequences: the host tests
  read them out of lisp/boot.lisp and give them and SBCL's the same 5,000
  calls that chance makes. On the functions in C, which SBCL cannot run,
  it is the second opinion once, by hand: every answer in the evaluator's
  texts is one that SBCL gives as well, but for the text that says what a
  letter beyond ASCII is here.
- What stayed as it was then: CHARACTER, CHAR-INT, CHAR-NAME and
  NAME-CHAR were issue #383, which 0.0.170 closed, and the comparisons
  of characters beyond CHAR= and CHAR< were issue #231, which 0.0.169
  closed. The files of the world still have loops of their own for what
  these functions do (issue #384).

## Questions, and the integer in a string (decided for issues #222, #233 and #234, 2026-12-02)

All three came of one file, the functions that Julio typed from Practical
Common Lisp: `prompt-read` writes what it asks to `*query-io*` and reads a
line from it, `prompt-for-cd` makes a rating of that line with
`(parse-integer ... :junk-allowed t)`, and it and `add-cds` ask with
`y-or-n-p`.

- `*QUERY-IO*` holds the stream of the terminal that a thread is at, and
  is no stream of a kind of its own. At the first prompt that is the
  console's stream, which the console puts there when it starts, where it
  puts it into `*STANDARD-OUTPUT*` and `*STANDARD-INPUT*`; a REPL in a
  window binds it to the window's stream beside the other two. Common
  Lisp has it lead to `*TERMINAL-IO*` through a stream that stands for a
  variable, and there is neither such a stream nor that variable here
  (issue #389). What a program sees of it is the same: what is
  written there is asked at the terminal and what is read there was typed
  at it, whatever `*STANDARD-OUTPUT*` and `*STANDARD-INPUT*` are bound to
  meanwhile. (Since 0.0.153 both are here: `*TERMINAL-IO*` holds the
  terminal's stream, and `*QUERY-IO*` is a synonym stream for it. See
  "Streams that give characters and forms" below.)
- The other way was one stream for everybody, which writes to whatever
  `*STANDARD-OUTPUT*` is at the moment and reads from `*STANDARD-INPUT*`:
  nothing but lisp/boot.lisp would have changed. But a form that leads its
  output into a string would have its questions in the string, and whoever
  sits at the terminal would wait for a question that never shows: that
  is the one thing the variable is there to prevent.
- So `*QUERY-IO*` and `*STANDARD-OUTPUT*` are one stream at a prompt, where
  SBCL has two. Nothing should lean on that. (Since 0.0.153 it is
  `*TERMINAL-IO*` that is the same stream as `*STANDARD-OUTPUT*` at a
  prompt, and `*QUERY-IO*` leads to it.)
- A thread that is neither the console's listener nor a window's has the
  console for its terminal, as it has it for its output: a thread that a
  form made, an application, a command of the launcher. What such a
  thread asks is asked on the serial port (issue #391).
- Y-OR-N-P and YES-OR-NO-P are one function in lisp/boot.lisp, `%ask`,
  which is told the two words and whether the whole word is wanted. They
  are Lisp because they write with FORMAT and read with READ-LINE.
- They ask as SBCL's do, to the character: at the start of a line, the
  question, a space, and `(y or n) ` or `(yes or no) `; and for a line
  that is no answer, `Please type "y" for yes or "n" for no.` and the
  question once more. Common Lisp leaves it to each system whether it
  says what an answer looks like. Practical Common Lisp writes
  `(y-or-n-p "Ripped [y/n]: ")`, with a hint of its own, and shows here
  what it shows under SBCL, both hints side by side: a program is read
  with the book beside it, and SBCL is the second opinion on the two at
  every run of the tests, which it can only be when the words are its
  own.
- An answer is a line, since a stream gives lines here and no characters
  (issue #390). SBCL's Y-OR-N-P reads one character and lets go
  of the rest of its line, so the first character of the line decides
  here: `yes` is a yes, and a line with nothing in it, or one that begins
  with a blank, is asked again, as there. YES-OR-NO-P takes the line
  without the spaces around it, and it is spaces alone that SBCL takes
  off as well. (Since 0.0.152 a stream gives characters too. A question
  still takes a line, and forgets first what a form left unread of a
  line before.)
- The question is made before anything is written, so a control string
  that FORMAT refuses writes nothing, not half a question.
- At the end of what there is to read, Ctrl-D at a terminal, a question
  is the END-OF-FILE that READ-LINE signals, as it is under SBCL; Ctrl-C
  gives it up like any line that is being typed.
- No bell. SBCL rings the terminal's before YES-OR-NO-P asks. The machine
  has a sound card and `clara.sound:beep`, but lisp/boot.lisp is the
  language and is there before any driver, and a question that makes a
  noise nobody asked for is Julio's to want (issue #392).
- PARSE-INTEGER is Lisp as well, in lisp/boot.lisp, though it calls
  nothing that it was given, which is why the functions that say what
  kind of character a character is went into C (above). What it does with
  blanks, a sign, a part of the string, junk and the place where it
  stopped is a dozen cases that lean on each other, and SBCL can be asked
  about them at every run of the tests only when the function is one that
  SBCL can read. What that costs the boot that collects at every safe
  point was measured, and ROADMAP.md has the figures.
- A blank is one of the five characters that SBCL's passes over: the
  space, the tab, and the three that end a line or a page. The backspace,
  the rubout and the spaces beyond ASCII are none, there as here.
- The digits are added up with the sign, below zero for a number that
  begins with a minus, so the least integer that there is can be read:
  it lies one further from zero than the greatest, and a sum that went up
  first and changed its sign at the end would stop one short of it.
  Until 0.0.158 a number that was too large for an integer of 63 bits
  was the error of the arithmetic that came to it; since then it is a
  bignum, as everywhere ("Integers of any length", below).
- With `:junk-allowed` the look stops behind the last digit and gives
  that place, also when blanks follow; without it the blanks after the
  number are passed over and the place is the end. Both are SBCL's.
- A string that is not an integer and nothing else is a PARSE-ERROR, the
  type that Common Lisp names for it, and says which of the two it is:
  `PARSE-INTEGER found no integer in "seven"`, or `found more than an
  integer in "7x"`. The type has nothing to say for itself, so the
  condition is made with its words (`%make-condition`). What is wrong
  with the call, something that is no string, a radix that is none, a
  part that the string has not, is a plain error and no PARSE-ERROR: a
  program that handles what a person typed should not swallow its own
  mistake.
- What a form asks can be answered in a session of the boot test: a line
  `^A text` is typed on the serial port where a form reads a line
  (tools/boottest.sh), and in the manual a line of the machine's ends
  with the answer in `<kbd class="answer">` (site/build.py), so that the
  manual shows a question and `make test` asks it. A question in a
  window is answered on the keyboard, with `^T`.

## The ANSI test suite (decided for issue #381, 2026-12-03)

How far the Lisp of ClaraOS is from Common Lisp is counted with what
the implementations of Common Lisp count it with: the ANSI test suite
that Paul Dietz began in 1998
(https://gitlab.common-lisp.net/ansi-test/ansi-test), 21,953 tests in 24
chapters. `make ansi` runs it, a workflow runs that on every pull
request and on main, and with 0.0.93 3,055 of the tests pass.

- **The Lisp is the world as a program, and not a kernel.** It is the
  program that `make sanitize` builds of the C that needs no machine
  (tools/host/machine.c), without the sanitizers and with another last
  file: tools/host/ansi.c loads what `new_world` loads up to FORMAT, in
  its order and without the code for a processor, and then answers a
  file of records, each a form that is
  read and evaluated as one typed at a prompt is, by the same reader,
  evaluator and compiler that a kernel has. That is what lets the whole
  suite run in a minute and a half in a job without QEMU, and in forty
  seconds on the Mac, so that it is run for every change to the
  language. What the program is not: it has no code for a processor.
  It had no files and no stream but the console until 2026-12-19, when
  it got a disk (#400, below: "The suite's disk").
- **The suite's harness and its loader are stood in for, and nothing
  else is.** The suite brings a harness of its own (RT), a package for
  its tests and a loader, written in a good deal more of Common Lisp
  than ClaraOS has. Handed over as they are, they would define no test,
  and the count would be nothing until the language was nearly whole.
  tools/ansi/rt.lisp stands in for them in the Lisp that there is: the
  two packages, and a DEFTEST that runs its test at once by RT's own
  rule, the values of the form under EVAL against the values that the
  test names, compared as RT compares them. The loader's work is the
  runner's (tools/ansi/run.py): the files in the loader's order, and
  the forms of a file in the place of the form that loads it. Everything
  else is the suite's own text, its auxiliary files too, and where one
  of them asks for something that is not there, the tests that needed
  it fail. Nothing of Common Lisp is defined for the suite's sake
  outside lisp/: a count that a stand-in helped to would say more than
  is so. One thing is left out because it cannot be said here: the
  suite's own HANDLER-CASE and HANDLER-BIND, two macros in a package
  that shadows Common Lisp's names, each Common Lisp's own with a LET
  around it. Nothing shadows a name in ClaraOS, so the names are Common
  Lisp's and the two macros are not handed over.
- **SBCL says what the suite is.** Where each form of a file begins and
  ends: ClaraOS's reader stops at the first thing that it does not know,
  and a file handed over whole would end at its first such form. And
  which tests there are, chapter by chapter, from the suite's own list
  after SBCL has loaded it: the count is of the suite's tests, and a
  test that ClaraOS never came to define is one that it does not pass.
  SBCL is already what `make test` tests the Lisp files under.
- **A process for each chapter, several at once.** The chapters need
  nothing of each other after the files that the suite loads before the
  first. A form has twenty seconds, after which a thread interrupts it as
  Ctrl-C would. A form that ends the program, or that the program does
  not come back from, costs its chapter that process and not the run:
  the next one is handed again the forms that ran no test, for what they
  define, and goes on behind it.
- **What a test comes to** is one of seven things, and the summary
  counts each: it passes; it gives other values; it ends with a
  condition, or its form cannot be read or evaluated, and then what
  ClaraOS said is kept, since the commonest of those lines are the list
  of what to build next; it runs out of time; it ends the program; the
  program never comes back from it; or nothing defined it, where a macro
  of the suite's that makes several tests did not go well.
- **How many tests pass fails nothing; a test that is lost does.** The
  count is where the language stands, and is read. What fails the job
  is a test that passed in main's last run that went well and does not
  pass now: every run leaves what it found of each test as an artifact,
  and a run that is not on main fetches main's and is held against it.
  So nothing is kept by hand. A list of the tests that pass, in the
  repository, would be exact, and would have to be changed with every
  gain; a count below which the job fails would have to be raised. A
  run on main is held against nothing, so that what a change took away
  on purpose is the state after its merge. The job is not a check that
  the ruleset on main asks for. These are Julio's to say (issue #401).
- **The suite is fetched, not kept.** 867 files of other people's stay
  out of the repository; the Makefile names the commit, so that what is
  counted changes only when that line does. It is moved by hand
  (issue #401).
- **It is no part of `make test`**, which says whether the build is
  right; a test of the suite that fails says what the language has not
  got yet. And nothing of the system changed for it.

What the first run found is in the issues: a form of the suite's that
ClaraOS never came back from, which cost every chapter its ten seconds
until 0.0.109 (#396, NCONC of a list with itself); the three lines that
stand in the way of the most tests and had no issue, HANDLER-BIND and
the restarts (#397), what the reader
does not know after a `#` (#398) and ASSERT (#399); and the 82 tests
that are answered with other values than they name (#402; 64 of them
pass since 0.0.219, and the other 18 have issues of their own).

## Floats (decided for issue #280, 2026-12-03)

The issue came of the microGPT of *Loving Common Lisp* (issue #313), in
which every number but a size or a count is a float, and it named three
things to choose: which floats, who does the sums, and what is written.

- **Both kinds.** SINGLE-FLOAT is the binary32 of IEEE 754 and
  DOUBLE-FLOAT its binary64, which is what SBCL has; SHORT-FLOAT is
  another name for the first and LONG-FLOAT for the second, as there. A
  number with a point or an `e` is read as a single one, and one with a
  `d` or an `l` as a double one. One kind alone would have been less to
  build, and would have read `1.0d0` as something that it is not, or
  written a sum of single floats with the digits of a double one: the
  program that the issue came of asks for single floats by name and gets
  a double one from `pi`.
- **A single float is a word, and a double float an object.** The 32 bits
  of a single float lie in the upper half of an immediate word, as the
  code of a character lies in one (kernel/lisp/lisp.h): making one costs
  nothing, the collector never sees one, and two of them are EQ exactly
  when they are EQL. A double float has no room in a word beside a tag.
  It is an object in the heap of two words, its header and its 64 bits,
  which are no Lisp value: the collector passes them by as it passes the
  characters of a string. The other way was a third word, the bits in two
  halves that the collector takes for fixnums, with nothing for the
  collector to learn; it would have made every double float half as large
  again for a comparison that the collector's loop does not feel (500
  collections took no longer). Two double floats of the same bits are two
  objects and one number: EQL compares the bits, and so does whatever goes
  by EQL, EQUAL, a key of CASE, MEMBER and its kin; EQ does not, which
  Common Lisp allows of any number.
- **The sums are done in integers** (kernel/lisp/float.c), and not by the
  floating-point instructions of the processor. The kernels are built to
  leave the floating-point registers alone (`-mgeneral-regs-only`): no
  handler of an interrupt saves them, and no switch from one thread to
  another moves them. To use them is to change that on both processors,
  in the code that every interrupt and every switch goes through, and to
  have two processors and the computer that builds the kernel each do a
  sum its own way, with nothing but the standard to say that the three
  agree. Done in integers, a sum is one piece of C: it is the same code
  on both processors and in the program that the tests run on the
  computer, where it was held against SBCL, and what was found there
  holds on a machine. The price is speed. A product is four products of
  32 bits and a division a loop of 64 steps, some tens of nanoseconds
  where the processor takes one; a call of `+` through the evaluator is
  many times that already. When a program waits for its sums, the
  registers can be saved and the functions of float.c given other
  insides: nothing outside that file knows how a sum is done
  (issue #404).
- **A sum gives what SBCL's gives, to the bit**: the nearest float to the
  result, and the even one of two that are as near, which is what IEEE
  754 asks and what the processor does for SBCL. SBCL has the processor
  stop at a result that is too large, at a division by zero and at zero
  divided by zero, and makes an error of each; so do the functions here,
  with the same three conditions, FLOATING-POINT-OVERFLOW,
  DIVISION-BY-ZERO and FLOATING-POINT-INVALID-OPERATION. So there is no
  infinity and nothing that is "not a number": nothing has to write one,
  compare one or look out for one. A result too small for its kind is no
  error there and none here: it is the nearest float, one of the small
  ones that have fewer bits, or zero.
- **An integer that meets a float** in a sum is made a float of its kind
  first, the nearest one, and a single float that meets a double one is
  made a double one, which changes nothing of it. A comparison is of the
  numbers as they are: `(= 16777217 16777216.0)` is false, although the
  nearest single float to the integer is that float, because the integer
  is not rounded to be compared. Both are Common Lisp's rules.
- **A float is read to the nearest one**, however many digits it has. The
  digits are a whole number, of any length that a token can have, and it
  is multiplied by a power of ten or divided by one in integers of up to
  2,240 bits; nothing is rounded before the one rounding at the end. That
  is what SBCL's reader comes to, which goes by a ratio. A float too
  large for its kind fails the read, as it does there; one too small is
  read as the nearest, zero in the end, as there.
- **A float is written with the fewest digits that read back as the same
  float**, and of those the nearest: the free-format algorithm of Burger
  and Dybvig, which is SBCL's. From a thousandth to
  below ten million a float is written out, and otherwise with one digit
  before the point and a power of ten; a double float has a `d` there, and
  `d0` where a single one has nothing. So `(+ 0.1 0.2)` is `0.3`, and
  `(+ 0.1d0 0.2d0)` is `0.30000000000000004d0`.
- **FLOOR, TRUNCATE, MOD and REM go SBCL's way**: the quotient is what the
  division of the two floats gives, rounded as any division is, without
  what follows its point; and what is left over is the number less the
  divisor times that, in two steps that are each rounded. So `(floor 0.3
  0.1)` is 3 and 0.0, where the two floats as they are divide to a little
  under 3, and the two results need not add up to the number. The exact
  quotient would be the better arithmetic and another answer than SBCL's,
  and a program that runs here is to get what it gets there. The quotient
  has to be a fixnum; MOD and REM, which do not give it, take one of any
  size.
- **The types.** FLOAT is a class below REAL, with SINGLE-FLOAT and
  DOUBLE-FLOAT below it, and `(float 0.0 1.0)`, `(single-float * 0.0)`
  and `(real 0.5 2)` are ranges that can end at a float. SUBTYPEP knows
  that a REAL is a RATIONAL or a FLOAT and nothing else, and a FLOAT a
  single one or a double one: that is said where a class is made a set
  (`class-set`, lisp/clos.lisp), since no list of classes says that two
  classes are all there is of a third. The floats of a range are not
  counted out, so a set has the floats of a class or none, and some
  questions about ranges are answered "not known" (issue #304; the
  floats of a range are counted out since 0.0.257). COERCE
  makes the nearest float of a number.
- **What is not there** has an issue each. SQRT, EXP, LOG and their kin
  were not, and with them a power with a float in it, until 0.0.95
  ("Roots, powers and angles" below): a float multiplied by itself so
  many times comes to another last digit than the `pow` of SBCL's.
  CEILING, ROUND and the four that give
  a float were #405, which 0.0.174 closed, and the constants,
  MOST-POSITIVE-SINGLE-FLOAT and the others, #407, which 0.0.168
  closed. What takes a float apart, DECODE-FLOAT and its
  relations, was #406, which 0.0.181 closed.
  `*READ-DEFAULT-FLOAT-FORMAT*`: a number
  without a letter is always a single float (#408). The directives
  of FORMAT for a number with a fraction came with 0.0.108 (#200,
  "What a small language model asked for" below). SLEEP takes whole
  seconds (#409). And what counts with `<` took a float where SBCL
  refuses one, DOTIMES and NTH among them, until 0.0.110 (#410, "A list
  joined to itself, counts, and names that could be numbers" below).
- **An image** of before has another format: a new type of object and a
  new kind of immediate word (FORMAT 8, kernel/lisp/image.c).
- **SBCL was asked by hand**, with forms that chance wrote, of the C as a
  program on the computer (ROADMAP.md has the counts). The texts of the
  self-test hold the edges at every boot, on both processors, and the
  host tests the types at every run; a change to float.c is held against
  SBCL again by whoever makes it, until something does that at every run
  (issue #413).

## Roots, powers and angles (decided for issue #281, 2026-12-04)

The microGPT of issue #313 draws its first numbers with SQRT, LOG, COS
and `pi`, its softmax is EXP, its loss is LOG, and it divides with
`(expt x -1.0)`. The issue named one thing to choose, how the answers
are held against SBCL's, to the digit or within a distance, and Julio
chose the digit, with a list of the exceptions.

- **What there is.** SQRT, EXP, LOG with one number or with a base,
  EXPT with a float as the number or as the power, SIN, COS, TAN, the
  constant PI, and ISQRT. Not ASIN, ACOS, ATAN and the six hyperbolic
  ones, which have an issue: nothing that asked for these asks for them.
  (They are there since 0.0.182: "The arcs and the hyperbolic
  functions", below.)
- **SBCL's steps, and the nearest float.** SBCL does not work these out.
  It makes its number a double float, asks the C library of the computer
  that it runs on, and makes the answer a single float again unless it
  was given a double one (src/code/irrat.lisp of its sources). ClaraOS
  takes the same steps, each of them rounded as SBCL's is, down to the
  odd ones: an integer is made a single float before EXP, SIN, COS and
  TAN, so `(sin 16777217)` is the sine of 16777216.0, and a double float
  before SQRT and LOG; the logarithm of an integer is its logarithm to
  the base 2 divided by that of e, and one to a base is two logarithms
  divided. In the place of the C library is kernel/lisp/float.c, which
  gives the double float nearest to the true answer. So an answer that
  is a single float is SBCL's: a library would have to be off by half of
  the last place of a double float, less a few hundred millionths, for
  the single float to come out another, and none is. An answer that is a
  double float is SBCL's wherever SBCL's library gave the nearest one,
  which is not always: of the forms that chance wrote, Apple's gave the
  float beside the nearest for three tangents in ten, and for a sine, a
  cosine or a power in fifty or so (ROADMAP.md has the counts). Those
  are the exceptions, and there is no list of them to keep, since
  another library has others: `(sin 4.0d0)` ends in 82 here, 0.44 of a
  last place from the truth, and in 83 with SBCL on a Mac, 0.56 from it;
  3.0d0 to the power 34 lies exactly between two floats, and is the even
  one here and the odd one there. Within a distance, the other way, the
  tests would have passed for either, and a wrong last digit of ours
  with them.
- **In integers, to 192 bits.** The kernels leave the processor's
  floating point alone ("Floats" above), so these are done as the sums
  are. A number in the making has 192 bits and a power of two. EXP takes
  off the whole multiples of ln 2 and adds up its series; LOG takes the
  number as m * 2^e with m near 1 and adds up the series of (m - 1) /
  (m + 1); a power is e to the power times the logarithm; SIN, COS and
  TAN take off the quarter turns, with 2 / pi to 1,408 bits, enough for
  the largest double float, and add up the two series. A double float
  keeps 53 of the 192 bits, and the rest say on which side of a float
  the answer lies; an answer that comes out as a float and then sixty
  bits of nothing, or of ones, is taken for that float, which is how 2.0
  to the power 3 is 8.0 and a tie goes to the even float. That is no
  proof for every number, and no number is known where it fails. SQRT is
  exact: the root of a whole number, and whether anything was left over.
  The price is time, some microseconds a call where the processor would
  take a hundredth of one (issue #404 is about the processor's own
  floating point).
- **No complex numbers.** The root or the logarithm of a number below
  zero, and a power of one that is no whole number, are complex numbers
  in SBCL and an ARITHMETIC-ERROR here that says so. Since 0.0.160
  they are complex numbers here too ("Complex numbers", below).
- **DEFCONSTANT compares with EQL.** `pi` is a double float, an object,
  and lisp/boot.lisp is loaded twice: the second DEFCONSTANT met another
  object of the same bits and refused it. The standard says EQL, and the
  evaluator and the compiled code now say it too.

## Numbers by chance (decided for issue #283, 2026-12-04)

The issue named two ways: RANDOM asks the entropy device every time, as
`clara.random:below` does for keys, or a generator that goes by a rule
from a state. Julio chose the generator.

- **A state is an object, and the numbers come of it by a rule.**
  `*RANDOM-STATE*` holds the one that RANDOM goes by, MAKE-RANDOM-STATE
  makes a new one or a copy, RANDOM-STATE-P asks. A copy draws the same
  numbers as what it was copied from, which is what the language says
  and what a program wants that is to run once more as it ran. A state
  is in the world like any object: a world that was saved comes back
  with its states where they were, and two machines started from one
  image draw the same numbers until one begins a state anew. That is
  why lisp/random.lisp keeps nothing and makes nothing by a rule, and
  why a key is still made there and never with RANDOM.
- **Where a state begins.** `(make-random-state t)` takes 256 bits from
  the machine's entropy device when lisp/random.lisp has found one, which
  it tells the language with CLARA:PROVIDE-ENTROPY as a file system or a
  compiler says that it is there. A machine without the device, and the
  first state of all, which is made before any driver is loaded, begin
  from the time of day, the ticks of the timer and a count of the states
  begun so: different from one start to the next, and to be worked out
  by anyone who knows the hour.
- **The generator is xoshiro256\*\*** (Blackman and Vigna, 2018), four
  words of 64 bits, with SplitMix64 to make four words of one number.
  SBCL has the Mersenne Twister, 624 words; its numbers could not be
  ours in any case, since its state begins elsewhere. An integer here
  has 63 bits, so a state is a structure of eight slots, each half a
  word, and the rule is in C (kernel/lisp/builtin.c). It is printed as a
  structure and can be read by eye, and no type of object was added, so
  an image is what it was.
- **Every number as likely as any other.** Below an integer, a draw from
  the uneven stretch at the low end of the 64 bits is thrown away and
  another taken. Below a float, the limit is multiplied by one of 2^24
  fractions, or 2^53 for a double float, and a product that was rounded
  up to the limit itself is thrown away, so the limit is never an answer.

## The comparisons of strings (decided for issue #232, 2026-12-04)

The language had STRING=, STRING-EQUAL and STRING-LESSP, each for two
whole strings. It has all twelve now, and each takes a part of either
string: STRING=, STRING/=, STRING<, STRING>, STRING<= and STRING>=, and
the six that take a capital and its small letter for one character,
STRING-EQUAL, STRING-NOT-EQUAL, STRING-LESSP, STRING-GREATERP,
STRING-NOT-GREATERP and STRING-NOT-LESSP.

- **They are in C, all twelve, and the keywords are read there.** The
  three that were there are called in every file of the world, some
  hundred and twenty times, with two strings and nothing else. A function
  in Lisp with `&key` would have had the evaluator look for keywords at
  each of those calls, and a dozen more definitions in lisp/boot.lisp are
  walked by every collection of the boot that collects at every safe
  point. So one routine in kernel/lisp/builtin.c does the work for all
  twelve, each of which says only which outcomes are a yes, and it reads
  `:start1`, `:end1`, `:start2` and `:end2` from its arguments itself. A
  call with two strings costs what it did.
- **The keywords behave as a function's in Lisp do.** The first of a
  keyword that comes twice counts, an odd number of them and a keyword
  that is none of the four are a PROGRAM-ERROR, in the words that the
  evaluator has for a function in Lisp, and `:allow-other-keys t` lets
  any other keyword pass. SBCL also refuses the second value of a keyword
  that comes twice when it is no index; here nobody looks at it.
- **What comes back.** STRING= and STRING-EQUAL say T or NIL. The ten
  others say where the two strings first differ, or NIL when the answer is
  no: an index of the first string, counted from its own start whatever
  `:start1` is, and where the first part ends when the two parts are the
  same. That is what the language says and what SBCL gives.
- **A part that a string has not got is an error**, in the words of the
  sequences: `"abc" has no part from 0 to 4`. So is a start that is no
  integer, and a NIL for an end is the end of the string.
- **Which letter the six go by.** A capital and its small letter are one
  character for them, of the letters of ASCII as everywhere here (issue
  #205). To say which of two strings comes first they go by the small
  letter, which SBCL does: the six characters that ASCII has between its
  two alphabets, `[`, `\`, `]`, `^`, `_` and the backquote, come before
  every letter. STRING-LESSP went by the capital until now, where those
  six came after every letter; the language leaves it open, and SBCL is
  the second opinion on everything else here.
- **A string may be a symbol or a character**, as for STRING: the name of
  the one, the other as a string of itself.

## What a small language model asked for (decided for issues #200, #284 to #288, #290 to #293 and #295, 2026-12-05)

Julio's microGPT is a program of two hundred lines that trains a small
language model, written in the Common Lisp that any book teaches. Floats
were the first thing it stopped at (#280); these eleven are the rest of
what it uses: hash tables, LOOP with its keywords, the options of
DEFSTRUCT, DECLAIM, MAP and MAP-INTO, ROTATEF and its relations, PUSHNEW,
a vector that grows, the keywords of REDUCE, the name of the file that
is being loaded, and FORMAT for a number with a fraction.

- **A hash table is a structure, and C knows it.** No new type of
  object: a table is a structure of the type HASH-TABLE with three
  slots, the name of its test, the count of its keys, and a vector of
  lists of pairs. So the collector, the image and the printer's walk
  have nothing new to know, and an image of before is still read.
  GETHASH, its SETF, REMHASH and CLRHASH are in C
  (kernel/lisp/builtin.c): a look into a table is what a table is for,
  and in Lisp it would be a dozen calls for the evaluator. The other way
  was a type of its own in the heap, which is what a table of weak keys
  would need one day; nothing asks for one, and the functions' names
  would stay.
- **What a key's number is made of.** Two keys that the table's test
  takes for one have to come to one number. For EQ and EQL the number is
  the key's own word, which is where the object lies: nothing in this
  heap moves, and a world that was saved comes back with every object at
  its address, so a table of symbols is as good after a start as before.
  A double float is its bits there, since two objects can hold the same
  ones. For EQUAL it is made of a string's characters and of the first
  elements of a list, and for EQUALP of those without the case of
  letters, of a vector's elements, and of what a number is worth.
  EQUALP itself was not there and came with the tables. The vector is as
  long as a power of two and is let go for one twice as long when there
  are two keys to a place. A test is named by EQ, EQL, EQUAL or EQUALP,
  the symbol or the function; anything else is refused, since no table
  can tell what number goes with another test.
- **Going through a table goes through a list of its pairs**, made at
  that moment (MAPHASH, WITH-HASH-TABLE-ITERATOR, and LOOP's HASH-KEYS).
  The standard lets a program change only the pair that it is at;
  here it may change anything, and sees the table as it was.
  `:size` and the two rehash arguments are read and do nothing. The
  order that a table is gone through in is not SBCL's, which keeps the
  order in which the keys came.
- **A vector that grows is a structure too**, of the type %ADJUSTABLE:
  its fill pointer and the simple vector that holds its places. LENGTH,
  AREF and its SETF, VECTORP and the printer know it in C, and the
  functions on sequences are written with those, so they take one as
  they take any vector, as far as the fill pointer. VECTOR-PUSH-EXTEND
  puts a vector of twice the places behind it when it is full.
  It is a VECTOR and no SIMPLE-VECTOR to TYPEP; SVREF, which is AREF
  here, reads one all the same, where SBCL refuses.
  MAKE-ARRAY takes one dimension, `:initial-element`, `:fill-pointer`
  and `:adjustable`; a vector with either of the last two is of this
  kind, and so ADJUST-ARRAY gives that vector itself and a new one for a
  plain vector, which is what the standard allows. Since 0.0.143 the
  structure is %ARRAY, with seven slots, and MAKE-ARRAY takes every
  argument that it has in Common Lisp ("Arrays, bit vectors, and
  TYPE-OF as SBCL answers it", below).
- **DEFSTRUCT does the options that give things other names, and
  `:include`.** `:conc-name`, `:constructor` as often as it comes, with
  a list of arguments for one that takes them by their order,
  `:copier`, `:predicate`, and `:read-only` for a slot. A structure
  that includes another has that one's slots first, the type's name
  says so on its property list, and the predicate, the readers, TYPEP
  and the methods of a generic function all walk that way up, as does
  the printer when it looks for what writes a structure.
  `:print-function` and `:print-object` are a method of PRINT-OBJECT,
  so they want the object system, which every world has once it is
  made; a structure with one that is defined in a file loaded before
  lisp/clos.lisp cannot be. A slot's `:type` is read and not held
  (#420).
- **A structure with a `:type` is a list or a vector, and only its own
  functions know.** `(:type list)`, `(:type vector)` and `(:type
  (vector element-type))` make DEFSTRUCT define a constructor that
  calls LIST, VECTOR or MAKE-ARRAY, readers that call NTH or AREF, and
  COPY-SEQ under the copier's name (issue #421, 0.0.179).
  - The name is no type. TYPEP, the printer and the object system see
    a list or a vector, so `:print-function` and `:print-object` are
    refused beside a `:type`: nothing would call them.
  - The layout is on the name's property list under `%TYPED`, apart
    from `%STRUCTURE`: the representation, the type of the elements,
    the length, where each name stands, and each slot with its index.
    `:include` reads the other structure's layout from there, and
    refuses one with no `:type` or with another.
  - `:named` puts the name where the layout says, after the free
    elements of `:initial-offset`. The predicate asks for a list or a
    vector that is long enough and has the name there. A vector whose
    elements cannot be a symbol cannot be `:named`, and DEFSTRUCT says
    so.
  - A free element holds NIL in a list and 0 in a vector, as SBCL's
    do.
  - A keyword constructor binds each slot under the slot's own name,
    so one slot's default can name an earlier slot, as before. A name
    that is a constant, a keyword or a special variable cannot be
    bound that way, and such a slot gets a new symbol with the keyword
    of its name. CLARA:VARIABLE-KIND tells them apart when DEFSTRUCT
    expands. A new symbol for every slot was the simpler rule, and it
    cost the GC stress boot 2,260 collections more for boot.lisp
    alone.
  - An option that DEFSTRUCT does not know is an error now. It was
    passed over, which hid a misspelt `:include`.
- **LOOP with its keywords is a file of its own**, lisp/loop.lisp,
  handed over as the directives of FORMAT are (CLARA:PROVIDE-LOOP). The
  macro in lisp/boot.lisp does the LOOP whose forms are all lists, as it
  did, and hands one with a word in it to that file; before the file is
  loaded such a loop is an error that says so. It is some five hundred
  lines, and in lisp/boot.lisp every collection of the boot that
  collects at every safe point would walk them; boot.lisp, the
  compiler, the two processors' files, the object system and
  lisp/format.lisp are loaded before it and keep to the plain LOOP,
  DO and DOLIST. The file loads under SBCL, so SBCL's LOOP is the
  second opinion on what it makes of a loop.
  A loop becomes one BLOCK, LETs, a TAGBODY and SETQs, with no function
  called for it at run time but for a table's pairs. Variables are
  stepped one FOR after the other, and with AND at once, and the tests
  that end a loop stand where the standard has them, so the value of a
  variable in FINALLY is SBCL's. FOR ... BEING THE SYMBOLS OF
  a package came with 0.0.192 (#422).
- **DECLAIM and PROCLAIM take SPECIAL and pass over the rest.** A
  declaration that says how fast or of what type changes nothing of
  what a program means, and nothing here would use it. SPECIAL does:
  it makes the variable special, as a DEFVAR without a value does.
  What is no declaration at all is passed over too, where SBCL refuses
  it.
- **MAP, MAP-INTO, PUSHNEW, ADJOIN, ROTATEF, SHIFTF, PSETF and the
  keywords of REDUCE are Lisp**, in lisp/boot.lisp. The three macros
  work out what leads to each place once and read every place before
  they write one. MAP makes a list, a vector or a string, as its first
  argument names one, and no other kind of sequence. REDUCE with none
  of its new keywords runs the loop that it ran; with one it reads the
  part by its places, a list copied into a vector first, as SEARCH does.
- **A file's name is a string, and stays one.** `*LOAD-PATHNAME*` and
  `*LOAD-TRUENAME*` hold the name that LOAD was given and the one that
  it found the file under; MERGE-PATHNAMES fills in what a name has not
  got from another name, the directory and what follows the last point,
  and gives a string; NAMESTRING gives a string back and TRUENAME the
  name of a file that is there. That is what a program needs to find
  the file that lies beside it. A pathname as an object with six parts
  was not here (#423): a name on ClaraOS is a volume and a path, and
  nothing took one apart that could not do it with the string. 0.0.177
  has the object ("Pathnames", below), and these functions give
  pathnames since.
- **FORMAT's `~F`, `~E`, `~G` and `~$` are SBCL's reading of the
  standard, step for step.** The standard leaves open what is written
  when a field is too narrow for the zero before the point, how many
  digits a float has when none are asked for, and which way a 5 at the
  end goes; a program that prints a table of numbers shows all three.
  So the digits come from the routine that the printer has in
  kernel/lisp/float.c, the fewest digits that read back as the float,
  taught to stop at a place and round there the way SBCL's does (its
  FLONUM-TO-DIGITS; CLARA:FLOAT-TO-DIGITS here), and lisp/format.lisp
  makes the text of them the way SBCL's FORMAT does. The tests hold
  every answer against SBCL's, which they could not if each had its own
  reading. Which SBCL: 2.6.10, since SBCL has not always written the
  same, and 2.6.0, which the runners have, writes
  "529.9999999999999d-16" where the later one writes "530.0d-16". The
  host tests ask the SBCL that runs them how it writes five floats, and
  hold the four directives against its FORMAT where it writes them as
  2.6.10 does, and against the answers of tools/format.txt where it
  does not. An integer is written as the single float it makes, and what
  is no number as `~A` writes it. Digits are asked for no further than
  four hundred places from the point.
- **A third transcript, tools/language.txt**, is typed at a kernel after
  tools/format.txt, in the same boot, and answered by SBCL in the host
  tests: some two hundred forms of all of this, each with the answer
  that both give. For its loops SBCL answers twice, once with its own
  LOOP and once with what lisp/loop.lisp makes of the loop. The
  evaluator's texts are twenty: what C does, and one form for each of
  the rest.
- **What it left** is in the issues: a slot's type (#420), structures
  that are lists or vectors (#421, there since 0.0.179), the symbols of a package in a LOOP
  (#422, there since 0.0.192), pathnames (#423), `:initial-contents` and `:element-type` for
  MAKE-ARRAY and a string with a fill pointer (#424), and the functions
  of a hash table that say how large it is (#425, there since 0.0.196).

## A list joined to itself, counts, and names that could be numbers (decided for issues #396, #410 and #411, 2026-12-05)

Three places where a form meant another thing here than in SBCL. The
first was found by the ANSI tests, the second came with the floats, and
the third was seen beside them.

- **NCONC does not walk its last argument.** It joined its lists by the
  last cons of each, and looked for the last cons of the last list too,
  which nothing is joined to. `(nconc x x)` makes of x a list that leads
  back into itself, and the look for its end never came back. The suite
  makes its circular lists that way, in a file that every chapter loads,
  so each of the 24 processes of `make ansi` waited its ten seconds
  there. The last argument is now handed on as it is, whatever it is,
  which is the standard's own account of NCONC. By the same account an
  empty list after a list that ends in something else takes that end
  off: `(nconc (list* 1 2 3) nil)` is `(1 2)`, as in SBCL, where it was
  `(1 2 . 3)`.
- **A count is an integer, and is looked at once.** DOTIMES went round
  while its variable was below the count, and NTHCDR counted with
  DOTIMES, so since floats are numbers (#280) a float was counted up to.
  The issue named two ways, a check in each or leaving it, and this is
  the check. Every loop of the world pays for the one in DOTIMES, so
  it is the least that a check can be: the count goes through %TIMES
  when the loop begins, a function in C that gives an integer back and
  refuses anything else, and a count that is written out as an integer
  does not go through it at all. A round of the loop costs what it did,
  and so does the whole of `(dotimes (i 8) ...)`. Two shapes in Lisp
  were measured first, on the boot that collects at every safe point,
  four boots side by side: a function in Lisp in that place is a safe
  point at the start of every loop that the world runs, and the look
  written out into the loop, `(if (integerp count) nil (error ...))`,
  is four forms more to compile and to translate for every loop. That
  boot took 2% longer with either (522 and 523 seconds for main beside
  532 and 534, and 596 and 606 beside 612 and 617). With %TIMES it is
  half of one percent, 511 and 511 seconds beside 513 and 515, and
  what is left is in the two forms of that boot's session that compile
  and translate a loop: a call more for each to compile. What a loop
  that runs pays at its start that boot does not show: the other forms
  of its session took what they took on main, to a few tenths of a
  second.
  NTH, NTHCDR, the place that SETF writes with NTH, and NTH-VALUE take
  an integer that is not negative, and refuse anything else under their
  own names. The standard says that of the count and SBCL holds it; a
  number below zero was no step at all here, so `(nth -1 list)` was the
  list's first element. The calls of the world with a count that is not
  written out were read, 69 of them in sixteen files, and none can come
  to a count below zero. What they refuse is a TYPE-ERROR with the
  count for its datum, as SBCL's is, so a program that handles one
  there handles it here. SUBSEQ of a list refuses a start or an end
  that is no integer, and a start below zero, in the words of the
  sequences; the other functions on sequences did already. A part that
  reaches past the end of a list is still what the list has of it
  (lisp/host/tests.lisp says why).
- **A name that could be a number is written between bars, by the
  standard's rule.** The printer put bars around a name that the reader
  here takes for a number. `1E`, `1/` and `+.E2` are no numbers here.
  They are what the standard calls potential numbers (2.3.1.1 of the
  HyperSpec): tokens that it keeps for the numbers that a Lisp may have
  beyond its own, which another Lisp may read as a number or refuse.
  Those of a ratio's form, `1/2`, are ratios here since 0.0.159. SBCL
  writes each between bars, and so does the printer now. The rule is the
  standard's, in base ten: nothing but digits, signs, points, slashes,
  `^`, `_` and letters of which no two stand side by side; a digit
  somewhere; a digit, a sign, a point, `^` or `_` at the start; and no
  sign at the end. It is `lisp_potential_number` in kernel/lisp/read.c,
  beside the routine that says what a number is, and whatever that one
  calls a number is one of these. The other way was to do as SBCL's
  printer does, which goes by a routine of its own and puts bars
  around a few names more than the rule: one with a `#` after its first
  character, `E#`, and one that begins with a sign, a point, `^` or `_`
  and has two letters side by side before its first digit, `.+SA2`
  (issue #427 has the counts). The standard is what a printer is held
  to, and a name that is written without bars here is read as the same
  symbol there.
- **What it left** is in the issues: #427, the names that SBCL writes
  between bars and the rule does not; #428, LIST-LENGTH (there since 0.0.198), with which a
  program asks whether a list leads back into itself, is not there;
  #430, a test of the ANSI suite that takes all of its ten seconds on a
  runner, and failed the job of this change; #431, a button that comes
  up on one device while another moves the pointer, which the window
  manager can hear as a press that nobody made, and which failed the
  sanitizers' aarch64 boot of this change once, as #386 did once; and
  a line on #205, since the letters of the rule are ASCII's.

## Handlers that are called, restarts, and what follows a `#` (decided for issues #397 and #398, 2026-12-06)

The two things that stood in the way of the most ANSI tests. ASSERT
(#399) and the new value of CHECK-TYPE (#305) waited for restarts, and
came with them.

- **A function that HANDLER-BIND bound is called where the condition
  was signalled**, before anything is left, and takes the condition by
  leaving: with a RETURN-FROM, a GO or a THROW of its own, which is what
  invoking a restart comes to. A function that returns has declined, and
  the next handler is asked. The HANDLER-CASEs in force are a chain in
  C, as they were. What HANDLER-BIND bound is a list in Lisp, the value
  of `%*HANDLERS*`, and each item of it holds the bindings of one
  HANDLER-BIND and the number of HANDLER-CASEs that were in force when
  it was evaluated. By that number a condition finds which of the two
  kinds is the inner one, so neither had to be written again as the
  other. A function is called with the handlers that were in force where
  it was bound and no others, as the standard has it: a condition that
  it signals itself does not come back to it. A type that is no name of
  a type of condition, `(or type-error my-condition)`, gets a function
  that asks TYPEP and declines for the rest.
- **An error that C signals reaches those functions a little later.**
  Whoever fails in C is in the middle of something, with objects in
  variables that the collector knows nothing of, and no function in Lisp
  can be called from there. So C asks without calling. When a
  HANDLER-CASE comes first, control leaves for it as it always did. When
  a function comes first, every function in C returns, as for any other
  exit, up to the first that would undo something, a binding, a block, a
  CATCH, a HANDLER-CASE, an UNWIND-PROTECT, and that one has the
  handlers called before it undoes anything. The function finds every
  variable, block, CATCH and restart as they were when the error came
  up. What it cannot do is have the computation go on from there, and no
  handler of an error can do that anywhere, since ERROR does not return.
  The other way was for every function in C to keep what it holds where
  the collector finds it, at each of the hundreds of places where one
  can fail, which the next such place would forget. The evaluator looks
  for such a condition where it leaves a call or a special operator,
  which is before any of those places, and that look costs a loop that
  it walks a tenth of its time. The machine looks only when an exit is
  under way, and compiled code pays nothing.
- **A stack or a heap that is full is not shown to those functions**:
  there is nothing left to call one with. A HANDLER-CASE takes such a
  condition as it did (#434).
- **Restarts are Lisp**, in lisp/boot.lisp. A restart is a structure:
  its name, what it says for itself, its function, the function that
  asks for its arguments, and the one that says whether it is for a
  condition. The restarts in force are a list, `%*RESTARTS*`, the
  innermost first. A clause of RESTART-CASE is a tag: the restart's
  function keeps the arguments and leaves for the tag with a GO, and the
  forms of the clause are evaluated there, outside the handler that
  invoked the restart and outside the restarts of that RESTART-CASE.
  When the form of a RESTART-CASE is a call of SIGNAL, ERROR, CERROR or
  WARN, the condition is made first and the restarts are said to be for
  that one, so that whoever asks for the restarts of another condition
  is not shown them; WITH-CONDITION-RESTARTS says the same of any list.
  That look at the form sees a macro of MACROLET's since 0.0.156: the
  macro takes the environment of its form (#438).
  A restart that is invoked after its RESTART-CASE or RESTART-BIND was
  left is a CONTROL-ERROR, and so is a name that no restart in force
  has. ABORT and MUFFLE-WARNING are for a restart that has to be there;
  CONTINUE, STORE-VALUE and USE-VALUE do nothing when there is none.
- **WARN writes the warning on standard output**, after "warning: ",
  when no handler took it and none muffled it. There is no stream for
  errors apart from that one. (Since 0.0.153 there is: WARN writes to
  `*ERROR-OUTPUT*`, which leads to the terminal.)
- **ASSERT with places, and the STORE-VALUE of CHECK-TYPE, ask on the
  terminal.** A handler that invokes ASSERT's CONTINUE is asked on
  `*QUERY-IO*`, for each place, whether it is to have another value, and
  then for a form whose value that is, and the test is made again. The
  STORE-VALUE of CHECK-TYPE stores the value that it is invoked with,
  and asks for a form only when it is invoked without one
  (INVOKE-RESTART-INTERACTIVELY), which is what the debugger does.
- **INVOKE-DEBUGGER, and what stands in a debugger's place where none
  stops.** The function in `*DEBUGGER-HOOK*` is called first, with the
  condition and itself, and the variable is NIL meanwhile. When that
  returns, or there is none, the condition is the debugger's ("The
  debugger", below, since 0.0.120), which stops for it inside a
  listener that was told to. Where it does not stop, what was decided
  before there was one holds: with a restart ABORT in force, the
  condition is said on `*QUERY-IO*` (on `*DEBUG-IO*` since 0.0.153) and
  the innermost ABORT is invoked,
  a program's own when it has one. Without one the condition goes to
  the top level of its thread as one that nothing handled, which is
  where every such condition went before. A listener offers ABORT
  around every form that it evaluates. So `(abort)` in what was typed
  gives the form up without a word, and BREAK there says "break: " and
  what it was told, and gives the form up as well: nobody can be asked
  whether to go on, and a program that stopped at a BREAK and went on
  unasked would have had no BREAK. It offers CONTINUE all the same,
  which the debugger lets somebody choose. An error that nothing in a
  form handled is said by the listener as it was; when somebody has put
  a function in `*DEBUGGER-HOOK*`, the error goes to that first.
- **A form after `#.` is evaluated when the text of the form around it
  is all there, and not before.** SBCL evaluates it as it reads, from a
  stream that gives each character once. A listener here reads what is
  typed a line at a time, and comes back with the text from its
  beginning when a line was not the end of a form, so the form after
  `#.` would be evaluated once for every line. Before the first `#.` or
  `#S` of a form is evaluated, the text is therefore read once by a
  reader that evaluates nothing, and a text that stops short is a text
  that stops short. One text got past that: a `#+` or `#-` at the top
  whose own feature has a `#.` in it and does not hold, with the
  beginning of another form after it on the line. What a feature is
  cannot be known without evaluating, so the feature's form was
  evaluated, the read went on for the other form, and that one stopped
  short (#440). Since 0.0.123 a listener reads what is typed in another
  way, which evaluates that form once as well, and the way of this
  paragraph is the one of every reader that is not a listener's ("A
  text that is read once", below). A form after `#.` is evaluated in the
  package that the text is read in and with no variables but the
  special ones; `*READ-EVAL*` at NIL makes it an error of the reader's;
  nothing is evaluated in what `#+` or `#-` leaves out; and a form that
  leaves, with a THROW or an error, has the read leave with it. A form
  that gives no value gives NIL: the reader has no way to make nothing
  of what it has begun.
- **A label stands for its object from `#n=` to the end of the form
  that is being read.** Until the object is there a cons stands in for
  it, and when it is, the object takes the place of the stand-in in the
  lists and the vectors that the reader made of that text. What Lisp
  made for a `#.` or a `#S` is not gone into: nobody knows what is in
  it, or whether it ever ends. And Lisp is never handed a stand-in: a
  `#n#` inside a `#.` or a `#S`, for an object that is not all read
  yet, is refused. So is `#1=#1#`, and a number that two labels have in
  one form. The printer writes no labels yet (#439; it does since
  0.0.229, with `*PRINT-CIRCLE*` true).
- **`#S` goes through a constructor**, the one that takes every slot by
  a keyword, whose name DEFSTRUCT leaves on the name of the structure.
  That is the standard's own account of `#S`. A structure without such
  a constructor is not read, and a slot may be named by a symbol of any
  package or by a string.
- **What needs a kind of object that is not there is refused by name**:
  `#*` wants bit vectors (#433), `#C` complex numbers (#437), `#P`
  pathnames (#423), and `#nA` an array of no dimension or of more than
  one (#424). `#1A` is a vector, and is read. Each is read past under a
  `#+` or `#-` that leaves it out, which is where a file for several
  Lisps has them. Since 0.0.144 `#*` and `#nA` are read, and only `#C`
  and `#P` are refused. Since 0.0.160 `#C` is read, and only `#P` is
  refused. Since 0.0.177 `#P` is read too ("Pathnames", below).
- **What the system keeps of what was typed is its text**, and it reads
  that text again when it looks for the definition that a new one
  replaces. A form after `#.` in such a text was evaluated again then
  (#440); since 0.0.123 the text is read for that as it is written, and
  nothing of it runs ("A text that is read once", below).
- **The collector's self-test fills the heap's free blocks first.** It
  makes two lots of objects and says that the second fits where the
  first was. The reader's self-test runs before it and leaves free
  blocks behind, and two objects of the first lot that came to lie side
  by side inside one of them were freed as one block, of a length that
  nothing asks for. Which objects lie so depends on every text that the
  reader's self-test reads, and with the new ones two did: the heap
  grew by 48 bytes, and the test called that a leak. It fills those
  blocks with a list that it holds, before it counts.
- **What it left** is in the issues: #433 (bit vectors and `#*`), #434
  (a stack or a heap that is full, and HANDLER-BIND), #435 (CCASE,
  CTYPECASE and `*BREAK-ON-SIGNALS*`), #436 (a clause of HANDLER-CASE
  for a type put together of several), #437 (complex numbers and `#C`,
  which 0.0.160 brought),
  #438 (`&ENVIRONMENT`), #439 (`*PRINT-CIRCLE*`), #440 (a form after
  `#.` that is evaluated more than once) and #441 (the second value of
  READ-FROM-STRING, which is older than this), with lines on #339, #354,
  #423 and #424.

## A request that the disk has, and a field of any width (decided for issues #174 and #243, 2026-12-06)

Two bugs that were found by reading and by a session, each as old as
the code it is in.

- **A request that the device has is not given up** (#174). A thread
  that was stopped while it waited for a virtio disk, by
  `clara:destroy-thread`, by `clara:interrupt-thread` or by Ctrl-C at
  its prompt, left its request with the device. The device answered it
  later, the next request took that answer for its own, and so did
  every request after it, each a request late: the byte that says how
  a request went was still the 255 that the driver had written there,
  and nothing was read or written until the machine was started again.
  That was the lesser half. The device also wrote the sectors of the
  request that nobody waited for into page frames that the thread had
  given back as it left, which by then could be anybody's.
  Of the four ways that the issue names, the request now waits: `ask`
  in lisp/disk.lisp makes the request and waits for its answer in the
  cleanup of an UNWIND-PROTECT, where a thread is neither stopped nor
  interrupted, and what stops it is still to be answered when the
  cleanup is over (`g_cleaning`, kernel/lisp/eval.c). It is the way in
  which a request of a disk of USB was waited for already
  (`clara.usb:in-turn`), and for the same reason: the memory is the
  waiting thread's to give back. A stop costs the time of one request
  more, which is under a millisecond for a disk that answers, and
  `clara.disk:*patience*`, ten seconds, for one that does not, after
  which the disk is asked nothing more, as before.
  Not taken: remembering that an answer is owed and taking it first
  leaves the device writing into memory that has been given back,
  unless the page frames of every request are kept until its answer,
  which is the waiting again with more to go wrong; and starting the
  device afresh is the opening moves once more, in the middle of
  whatever else the disk was doing, for something that a wait of a
  millisecond does.
- **What a machine did with it before** was worse than the issue
  says. The first read after the stop was answered at once with the
  answer of the request before it, "it went well", and with sectors
  that the device had not written yet: `(directory "/clara/*")` gave
  an empty list where there is one entry, and only the reads after it
  were refused. And a thread that went on reading, a request late each
  time, gave its page frames back while the device still had them: the
  step of tools/session.txt that now tests this ends main's kernel
  with an exception in the listener's thread, a read of address 16, at
  the same place twice. That it is the device's late write, into
  memory that had become something else, is the likely reading and was
  not shown.
- **The network card and the sound card are as they were.** The
  network card's pages are its own, and it takes back what was sent
  before it sends again. The sound card's requests to its device
  (`request` in lisp/sound.lisp) are made as the disk's were, with a
  page of the card's own, so a thread that is stopped there would leave
  an answer for the next request to take. That is from reading, was not
  tried, and is to be an issue of its own. (It was #448. Since 0.0.346
  the request is in a cleanup, as the disk's.)
- **What fills a field of `kprintf` goes to the console and not through
  the buffer** (#243). `put_num` in kernel/console.c had 24 characters
  for a number and padded the number there, so `%030d` wrote six
  characters past them, on the stack. Nothing in the kernel asks for
  more than 16, so nothing happened. Of the two ways, a width that is
  cut at what the buffer holds would have printed something other than
  what the format says. The buffer holds the digits alone now, of which
  a number of 64 bits has twenty at the most, and the sign and what
  fills the field are written one character at a time: zeroes after the
  sign, spaces before it, as they were.

## A press that nobody made, a pass that stopped collecting, and two limits of CI (decided for issues #431, #443, #359 and #430, 2026-12-06)

Four things that made a run of CI fail with nothing wrong in the change
it ran for. Two were bugs of the system and two were limits.

- **The pointer's changes are heard in the order in which they
  happened** (#431). A button is down when it is down on any device, and
  each device has a thread. `handle-event` in lisp/input.lisp read the
  buttons of all the devices with no lock held, and `move-pointer` wrote
  them with the pointer's lock held and told the window manager once the
  lock was free. So a mouse that moved could read the buttons while the
  tablet still had one down, and write and tell after the tablet's
  thread had said that it came up: the window manager heard "up" and
  then "down", a press that nobody made, and the pointer kept a button
  down that nobody held until its next move.
  Of the five ways that the issue names, Julio took the second. The
  buttons are read where the place is, in `move-pointer` with the
  pointer's lock held, so what is written is what was true at that
  moment. What the function of `send-pointer-to` is to hear goes into a
  list in the same step, and one thread at a time tells it: the thread
  that finds nobody telling, which goes on until the list is empty
  (`tell-pointer`). No thread was added for it, and no lock is held
  while the function is called, so an application that starts at a
  click keeps no device waiting for a lock. A device whose change is
  put behind another's does not wait for it to be told. The event of
  `pointer-changed` is still signalled after the function has heard a
  change, once for each.
  What it costs: the function is in one thread at a time now, so while
  it is busy with one change, the start of an application for one, the
  changes of another device wait in the list, where they used to be
  told at once from their own thread, in the middle of the first. One
  device alone is told as it was, each change before its thread takes
  the next. And a thread that is stopped while it tells, a device of
  USB that is taken away for one, leaves what is still in the list to
  the thread of the next change, which tells it first.
  Not taken: one lock around the three, which the start of an
  application would have held; telling the window manager only that
  something changed, which loses a button that goes down and comes up
  between two looks; and changing the session alone, which leaves the
  press to a person with two devices.

- **A thread that is interrupted goes on collecting** (#443). A safe
  point is a look at a word, and `attend` (kernel/lisp/eval.c) clears
  the word before it looks at anything; what is still to be looked at
  sets it again. While every safe point is to collect, the function
  that collects does that, and `attend` returned before it came to that
  function when the thread was interrupted from the keyboard or told to
  stop. From then on a safe point found nothing to look at until
  something else set the word, so the boot that collects at every safe
  point no longer did after the text of its self-test that breaks a
  loop from the keyboard, for seven texts in most boots and for all
  that followed in some. `attend` sets the word again in those two
  returns now, while every safe point is to collect or the compiler's
  self-test watches its safe points (`lisp_collecting_every`,
  kernel/lisp/heap.c).

- **Twenty-five minutes for the boot that collects at every safe
  point** (#359). It had fifteen, `TIMEOUT=900` in its line of the
  Makefile, took 886 to 889 seconds on a slow runner and was stopped
  there twice on 2026-12-06. Julio chose more time, `TIMEOUT=1500`,
  over a cheaper boot: leaving the function that fills the stack out of
  that pass gives back 3% and one test less. The boot's job has
  forty-five minutes and takes eighteen when the boot runs for fifteen.
  The kernel that checks itself keeps 900 in that line, which is 2,700 s
  with the three times that its boots are given (`PATIENCE`): 1,500
  would have been 4,500 s there, more than the hour of its job, so that
  a boot which stands still would end as `cancel` and not with its own
  report. It takes 1,763 to 1,778 s of them on the slowest runners.
  (Since 2026-12-13 the line has 1,500 for both kernels, and the
  sanitizers' job ninety minutes: #506, "Seventy-five minutes for the
  sanitized boot that collects at every safe point" below.)

- **Twenty seconds for a form of the ANSI suite** (#430). A form had
  ten (`*limit*` in tools/ansi/rt.lisp), and one test, SUBTRACT.4, takes
  seven to twelve on a runner, where twenty-four processes share four
  processors. Julio chose the longer limit over asking such a test
  again alone and over forgiving a test that was near its limit on
  main. A form that never ends costs its chapter ten seconds more.

## A window's size and its place are read with the lock (decided for issue #386, 2026-12-06)

- **Whoever asks for the size or the place of a window waits for the
  window manager's lock** (#386). `new-surface` gives a window its
  width and its height and, some forms later, its place, all with the
  lock held, and `window-size` and `window-position` read without it.
  A thread that was given the processor between the two saw a window of
  the new size where the old one lay, which is what the place going
  with the size ("Minimizing, maximizing and other sizes" above) was
  there to keep from the screen. The first session of a boot waits for
  the size of the window that it maximized and then asks for its place,
  and answered `(MAXIMIZED OK (60 300) OK)` three times between
  2026-12-01 and 2026-12-06, once on each of the three machines.
  Of the three ways that the issue names, Julio took the second. The
  two functions take the lock, so each gives two values of one moment,
  and a thread that has seen the new size finds the new place: it was
  told the size only when `new-surface` had let the lock go. The
  session is as it was, and is the check of this at a real kernel.
  What it costs: a thread that asks while the screen is put together
  waits until that is done, where it had an answer at once. And a
  thread that holds the lock cannot ask, since a lock is not taken
  twice: nothing in lisp/windows.lisp asks with it held, and what the
  window manager calls for a window, its functions for a key, for the
  pointer, for the close box and for another size, and the function of
  the bar's clock, is called when the lock is free.
  Not taken: a session that waits for the place as it waits for the
  size, which passes and leaves the window between two sizes to every
  other thread that asks; and `new-surface` giving the place before the
  size, which makes the moment shorter and of the other kind, the old
  size at the new place.

## Sara, a small language model (decided for issue #313, 2026-12-06)

Julio's issue is one line: Sara is a MicroGPT based on the chapter
"Building a MicroGPT in Common Lisp" of Mark Watson's *Loving Common
Lisp, or the Savvy Programmer's Secret Weapon*, which is Andrej
Karpathy's microGPT in Common Lisp. The language's part came first,
for the chapter's program (#280 to #295, above). What Sara is was left
to choose, and each choice below is one that Julio can turn over; the
pull request names them.

- **Sara is an application**, the fifth that is a file (lisp/sara.lisp,
  CLARA.SARA), in the launcher's list after Settings: a window in which
  a model learns names, says how it is doing and shows what it makes
  up. The other shapes were a package for Parker, which a machine
  fetches when somebody asks for it and which keeps the names out of
  every system, and functions with no window. The things of this system
  that have a name of their own are applications, and a model that
  learns is something to watch.
- **The model, the way of learning and every number are the chapter's;
  the code is written for this system.** One layer, sixteen numbers to
  a character, four heads, sixteen places: 4192 numbers for names of 26
  letters. They are drawn near nothing, 0.08 from it on the whole. A
  character and its place are added and leveled; attention; a matrix of
  four times the width, nothing kept that is below nothing, and one
  back; what came in is added after each of the two. Adam's rule moves
  the numbers, by 0.01 that falls in a line to nothing over the lesson,
  with 0.85, 0.99 and 1e-8, and a name is made up at a temperature of
  0.5. The host tests hold this against a second model of their own,
  written the chapter's way in plain numbers, which has to be wrong
  about a name by the same.
  What the code does otherwise than the chapter's:
  - The values that a sum makes are kept in the order in which they are
    made, and GRADE goes back through them. The chapter looks for that
    order afterwards, with a table of the values that it has seen. A
    value has six slots: its number, its slope, the one or two values
    that it was made of and what it changes by with each.
  - How wrong a guess was is the logarithm of all that the values count
    for together, less what the value of the character that came is
    above the largest. The chapter takes the logarithm of that
    character's share, which is the same number until the share is too
    small for a float: then it is the logarithm of nothing, an error
    here as in SBCL, and the lesson would end. A model fifty times as
    sure as one begins is in the tests.
  - Every number is a single float, and nothing is raised to a power: a
    quotient is a division and the leveling a square root, where the
    chapter has `(expt x -1.0)` and `(expt x -0.5)`.
  - What chance gives comes through a function in a variable
    (`*chance*`), which is RANDOM unless a test says otherwise. The
    application draws from a state of its own, begun as
    `(make-random-state t)` begins one: the world's state is as it was
    saved, and a machine that came back to the same world twice would
    give the same lesson twice.
  - The model is asked between two characters whether to go on
    (`*between*`), which is how the window answers a key within a
    character's time and not a name's.
  The other way was the chapter's program as a file of the system, with
  a window around a program that prints. It is Mark Watson's text, and
  it would have been his under this system's license and in another
  voice than the rest of lisp/; and it could not be asked to stop
  between two characters.
- **The names come with the system.** lisp/names.txt is the names.txt
  of Karpathy's makemore, which the chapter's program reads too: 32,033
  names, 29,494 that differ, of 2 to 15 of the letters a to z, 228,145
  bytes. It is unchanged, from https://github.com/karpathy/makemore at
  commit 988aa59e4d8fefa526d06f3b453ad116258398d4, where it has been
  the same file since the first commit; its SHA-256 is
  0a30b5557f192f32ab962680889aac5f6fda0f4cecf40a6d0b5694f58ea8cc4d,
  and it is under the MIT license in lisp/LICENSE.names. The build
  copies it to the system's directory as it copies lisp/roots.pem, and
  READ-NAMES reads it from the volume that the machine was started
  from, as lisp/tls.lisp reads that list. What it costs: a system's
  directory is 6,544 KiB with it, 223 of them the names, which is 3.5%
  more to read at every start and to fetch with every upgrade. The
  other ways were
  to fetch the names when a lesson first asks, which needs a network
  and somewhere to keep them, and a shorter list, which would not be
  the chapter's lesson. It is a file that is replaced by hand, like the
  fonts and the list of roots, and its notice is in the repository, as
  the fonts' are, and not in the system's directory.
- **The window.** Four headings in the colour of a lit frame, a row for
  each thing that it says, a row for each time that the model made
  names up, and a status row with the keys: Space has the model wait
  and go on, Enter has it make up five names now, Ctrl-Q closes. The
  number to watch is the loss of late, what it was before with the last
  name's loss for a twentieth of it: one name is easy and the next is
  not. The rows are drawn in cells, as Settings draws its lines, and a
  row is drawn only when it says something else than it did.
- **A lesson is its window's.** Closing the window ends the model, and
  nothing writes a model to a file. A world that is saved comes back
  without the window, as without any other.
- **What it takes.** A name takes about 18 ms on the Mac, where the
  machine runs at the processor's own speed, and the thousand names of
  a lesson 17.8 s; with the processor emulated a name takes half a
  second to a second. The values that a name makes, some fifty
  thousand for one of six letters, are garbage after it, and the
  collector ran 1,112 times in a boot that learned from a thousand
  names, in a heap of 24 MiB with 14 MiB free at the end.
- **A model keeps the names that it will come to, and no others**: the
  first so many of the order that chance gave them all, and how many it
  was given as a number, for the window's row. A lesson of a thousand
  reads one name in thirty, and a collection goes through whatever is
  alive: with the window of a lesson open, the heap in use was 5,677
  KiB while the model kept all 32,033 and is 4,267 KiB, and 200
  collections took 1,810 ms emulated on the Mac and take 1,280, for 870
  without the window. Every other window pays that for as long as the
  lesson's is open. The lesson itself is no quicker for it that three
  lessons of each could show (18.6 to 19.4 s for a thousand names
  before, 18.4 to 18.6 after, on the Mac at the processor's own speed).
- **What the manual types of Sara** is a lesson that is launched and
  closed again as soon as its window is there, Ctrl-Q through
  `clara.windows:key-typed` and `join-thread` on what `launch` gave, in
  one `let`; and a model that learns from two names at a prompt. It is
  typed at a kernel in the boot that types the whole manual, which has
  a minute and a half on CI. Two things about the first transcript were
  wrong, and neither showed in a test that failed.
  It left the lesson in its window. That boot took 83 s on CI's slow
  runners where it had taken 66 to 70 s before Sara, with a lesson of
  ten names and with one of two alike, so the lesson's length was not
  what cost the time. The lesson learned in its thread beside the lines
  that were typed after it, the two shared the processor, and each
  collected with all the names alive: typed in the manual's own
  session, emulated on the Mac, the chapter took 5.2 s that way and
  takes 2.3 s, and the boot 31 s for main's 29. (Timed at a first
  prompt the same lines had taken 4 s, and the first estimate for CI
  was made from that: a chapter is timed where it is typed.)
  And it made the names and the model in a `defvar` each. A `defvar`
  typed at a prompt is written down in /home/defined.lisp as it stands,
  and a world that is made anew, or one that comes back from an image
  saved before it, evaluates it again. Sara's file is not loaded then:
  the machine that the manual starts again found no package before the
  colon of `clara.sara:read-names`, and passed over that form and
  everything after it in the file. Nothing that is typed there asks for
  what came after, so the boot passed; a launch in a `defvar`, tried
  for the thread, opened a lesson's window in that machine, and that
  was seen. So the thread is held in a `let`, the model goes into its
  variable with `setq` after a `defvar` that gives it nothing, and the
  manual says why. What the loader of /home does after a form that it
  cannot read is issue #452.
- **How it is held.** Under SBCL: the sums of a value against
  arithmetic done by hand; the model against the tests' plain one, as
  it begins and with every number five times as far from nothing; the
  slope of every number against what the loss does when the number
  moves; Adam's first step, a hundredth for every number, and the rate
  that falls; a loss that falls and a name that is learned; the window
  cell by cell; the keys, also in the middle of a name; and the
  application in its thread. 42 mistakes planted one at a time in
  lisp/sara.lisp are each found. The four sums of floats are the
  processor's and SBCL's to the bit here (#280), and the roots, powers
  and logarithms are SBCL's answers (#281), so what holds there holds
  on the machine; the manual's transcript is typed at a kernel.
- **What it left.** A lesson that is kept and taken up again (issue
  #450), and what a world that is made anew does with a form of
  /home/defined.lisp that names the package of an application that is
  not loaded yet (issue #452).

## The debugger (decided for issue #354, 2026-12-07)

Julio's issue is one line: the REPL should enter an SBCL-like debugger
when errors occur. Where it is entered, and whether the calls that led
to an error come with it, were asked of him before anything was built.
The rest was left to choose, and the pull request names each choice.

- **A form stops in the debugger in a REPL window, and at the console
  when the console is told to** (Julio's choice of three ways).
  `CLARA.LISTENER:*DEBUGGER*` says whether a listener's form stops
  there. The REPL of a window binds it to T. It is NIL otherwise, so the
  console says "error: " and what happened and gives the form up, as it
  did. Somebody is at a window. What types at the console may be a
  script: every session of the test run is one, and so is every
  transcript of the manual, and a script that made a mistake would be
  left at a prompt that it knows nothing of. The variable is looked at
  when the form fails, so `(setq clara.listener:*debugger* t)` turns the
  console's on, a form can bind it around what it calls, and a world
  that is saved keeps what it was set to. The other ways were the
  debugger at every listener, with every session and transcript that
  shows an error written anew, and no debugger until a form asks for
  one.
- **It knows what happened, which restarts there are, and the calls
  that led there.** The first two came with 0.0.120. A backtrace needs
  every call to leave something behind that can be followed, and
  neither compiled code nor the evaluator left it: that is the second
  piece of the issue, which Julio asked for in the same pull request,
  with a version of its own, 0.0.121. "The calls that led there",
  below, has what was decided for it.
- **How a condition comes to it.** The debugger is Lisp, in
  lisp/listener.lisp, which is loaded after lisp/boot.lisp, where
  INVOKE-DEBUGGER and BREAK are. It says that it is there with
  `CLARA:PROVIDE-DEBUGGER`, as the compiler, FORMAT and LOOP say that
  they are: a function of a condition, which is called after the
  function in `*DEBUGGER-HOOK*`, and by BREAK without it. It returns
  when it does not stop for the condition, and what stood in a
  debugger's place before is what happens then ("INVOKE-DEBUGGER",
  above). A listener calls INVOKE-DEBUGGER for an error of its form that
  no handler took, from a function that HANDLER-BIND bound, so that the
  form is where it failed when somebody looks: when the variable is
  true, or there is a function in `*DEBUGGER-HOOK*`, as before. It stops
  only inside a form of a listener's, where that listener's ABORT is in
  force and somebody is at the other end of `*QUERY-IO*`. A thread of a
  window's, or one that a program made, has neither, and an error there
  ends the thread as it did.
- **It is made after SBCL's**, since that is the debugger that whoever
  writes Common Lisp knows: a line that says "debugger invoked on a
  TYPE-ERROR in thread" and the thread, what the condition says, "Type
  HELP for debugger help.", and the restarts in force under "restarts
  (invokable by number or by possibly-abbreviated name):", each with its
  number, its name in brackets as wide as the longest, and what it says
  for itself; a name that an inner restart has already is left out,
  since by name only the inner one is reached. The prompt is `0] `, and
  `0[2] ` in a debugger that a form of the first one came to: the first
  number is that of the call that is looked at, as in SBCL, and 0 is
  the innermost.
  What it does otherwise than SBCL's:
  - A line that SBCL begins with two spaces begins with one. A session
    of the test run, and a transcript of the manual, take a line that
    begins with two spaces for one that is typed, the second line of a
    form, and the debugger's lines have to stand in both. The other way
    was a mark in those files for a line that is printed and begins with
    two spaces, in tools/boottest.sh and site/build.py, and every such
    line marked by hand.
  - What is typed at the end of input, Ctrl-D, gives up the form that
    was typed at the listener, from any depth, as TOPLEVEL does. SBCL
    goes one level up. A session that ends in the debugger ends at the
    listener that way, and the listener's own end of input is the next
    thing that it finds.
  - Ctrl-C does not stop a form there, nor does a stack or a heap that
    is full: neither is an error, the listener gives the form up for
    them as it did, in a window as well. There is nothing to call a
    function with when something is full, and a form that Ctrl-C stopped
    cannot be gone on with as things are.
- **What is typed there.** A number is the restart of that number, and a
  name the first restart of that name, or one of the debugger's own
  words: HELP and `?`, ERROR, RESTART, TOPLEVEL and TOP, and since
  0.0.121 BACKTRACE, DOWN and D, UP and U, FRAME and F, BOTTOM and B,
  PRINT and P. A name can be
  shortened to any beginning that only one of all those names has, and
  one of the debugger's words comes before a restart of the same name,
  which is SBCL's rule too. A beginning that several have is said to be
  ambiguous, with the names, and nothing is done. So `a`, `c` and `t`
  are not variables at that prompt, and a variable of such a name is
  asked for inside a form. Anything else is a form. It is evaluated
  where the first one stopped, with what that one had bound and its
  restarts in force, and with one more, an ABORT that goes back to this
  debugger; a form that fails there stops in a debugger one level
  deeper, which lists that ABORT first. A restart is invoked as
  INVOKE-RESTART-INTERACTIVELY invokes it, so one that asks for what it
  takes asks on the terminal.
- **Its lines are a listener's lines.** The debugger writes and reads on
  `*QUERY-IO*` (on `*DEBUG-IO*` since 0.0.153, which leads to the same
  terminal), and what the form itself writes stays on standard
  output. It reads a line at a time with `*BEGUN*` bound to what was
  typed of the form before, which is how a REPL window knows a line of a
  listener's: the line is edited, comes back with the arrows, and has
  its parentheses coloured, and a form can go over several lines. Ctrl-C
  at its prompt gives up the line. A form that went well is told to
  `*RECORD*`, so what is defined there is kept as text like what is
  defined at the prompt.
- **The calls that led there (0.0.121).** Whether they come with the
  debugger was asked of Julio, and he said now, in the same pull
  request. How was left to choose:
  - *A call says which call it came from, in one word of the value
    stack.* The variables of a compiled function's call lie on the value
    stack, the parameters first, with the function in the word under
    them. Behind them there is one word more now: where the variables
    lie of the call that this one came from, or 0 (kernel/lisp/eval.h
    has the picture). So the calls of a thread are a chain, from the
    innermost outwards, and `g_call` is where it begins. The other ways
    were to read the processor's own stack, which code for the processor
    has and the machine in C has not, and which each processor and the C
    compiler lay out as they like; and a list of calls kept beside the
    stacks, which is a store at every call and at every return, and one
    more thing for a thread to carry. The word is one push where a
    function begins, of a register that code for the processor has at
    hand: the place of the caller's variables, which it is about to make
    its own.
  - *`g_call` is right whenever C runs, and code for the processor does
    not keep it.* A store at every call and return would be paid by
    every call for a question that is asked when something has failed.
    So the code keeps the place of its variables in a register, as it
    did, and every way from it into C that can come to call Lisp says
    whose call it is: a step or an exit that the machine does for the
    code, a safe point, a call that the code does not do alone, and
    arguments that it cannot take as they lie (vm.c). The machine sets
    it where a call begins and puts it back where the call ends. The top
    level begins in no call, and panics when it ends in one.
  - *A function in C is no call*: ERROR, CAR and `+` are not on the
    list, and the innermost call is the function in Lisp that called
    one of them, which is what somebody wants to see first. For that
    function to be there still when the debugger looks, a condition
    that comes up in C is handed to the functions of HANDLER-BIND before
    code for the processor leaves the call: right behind the function in
    C, and where arguments are refused. Until then a function that makes
    no record was simply over, and the handlers were called by whatever
    had entered it, which nothing could tell, since such a function has
    nothing to undo.
  - *The evaluator's calls are not followed.* A function that the
    evaluator walks leaves nothing on the chain. No function of a world
    that is loaded is walked, and what is typed at a prompt is compiled
    before it runs, so the debugger never meets one. Following them
    would be a word in every frame of `eval_car`, and the evaluator's
    depth is counted in such words ("3110 deep where it had 3456",
    CLAUDE.md).
  - *What is shown of a call is what its parameters hold.* Nothing keeps
    what a function was called with: the arguments become the
    parameters where they lie. So `CLARA:BACKTRACE` gives each call as
    the function and its parameters as they are at that moment: the
    positional ones up to the first that was left out, the elements of
    a `&rest` list, and otherwise each keyword parameter that has a
    value behind its keyword. A default that was taken stands there
    like an argument that was passed, a parameter that the function has
    set shows what it was set to, and one that a function inside sets
    shows the vector that it is kept in (#456 and #457). SBCL shows what
    was passed where it still has it.
  - *What the debugger leaves out* is its own way in: every call down to
    that of INVOKE-DEBUGGER or BREAK, and the function by which a
    listener sends an error there. The listener's own calls stay, under
    the form that was typed, as SBCL's do.
  - *A call is one line* of 160 characters at most, with three dots
    behind them when it was longer, and the end of a line in a string
    among the arguments is shown as a space. SBCL would go over several
    lines; the lines of a session and of a REPL window are short of
    room. An argument is written whole before the line is cut, which
    the printer bounds by itself: it stops after 65,536 objects, and a
    list of a hundred thousand numbers is 5 ms of a line.
  - *Looking at a call is only that.* DOWN, UP, FRAME, BOTTOM and PRINT
    move through the list and show a line, as in SBCL, and the prompt
    says the number. A form that is typed is evaluated with what is
    bound, whichever call is looked at, and knows nothing of a call's
    own variables: the compiler keeps no names of them (#456). There is
    no returning from a call, no starting it again and no stepping
    (#458).
  - *What it costs.* A word of the value stack for every call: a
    function of one parameter that calls itself runs 16,379 deep as code
    for an AArch64 processor where it ran 21,840, and as deep as before
    on x86-64 and in the machine in C, where another stack ends first.
    An instruction more where a function begins, 5 KiB more of the code
    that a boot translates. And a saved world is of another kind
    (FORMAT 9, image.c), since it holds the code that it made for the
    processor, which lays a call out: a world that an older kernel
    saved is made anew from the files, as after any such change.
- **How it is held.** Under SBCL the debugger is given its lines in a
  string and held to every line that it writes: lisp/host/clara.lisp
  puts a function of its own where SBCL would enter its debugger, which
  does what INVOKE-DEBUGGER does here. A REPL window is typed at there
  too. At a kernel, the first session of every machine turns the
  console's debugger on and goes through it, then types a form that
  fails into the REPL window and reads the window's cells; and the
  manual's chapter is typed at a kernel like the others. The calls are
  held in three places. Two texts of the evaluator's (lisp.c) ask
  `CLARA:BACKTRACE` what the parameters of each kind hold, and which
  call is the innermost when a function in C fails, when arguments are
  refused and when a thread begins, in the machine and as code for the
  processor: taking the handlers' call out of either place in vm.c is a
  panic of that boot. Under SBCL the calls are made up
  (`CLARA::*CALLS*`, lisp/host/clara.lisp), with the debugger's way in
  among them as a kernel has it, and every command is held to its
  lines. And the first session lists the calls of a function that
  divides by zero, of a method, and of a function without a name, and
  goes up and down them, to the listener's own outermost call.
- **What it left.** A form that Ctrl-C stopped, which could stop there
  and go on (#453); a thread that is not at a prompt, whose error ends
  it as before (#454); and of the calls: their own variables, by name
  and for a form that is typed (#456), a call as it was made, without
  the defaults that it took (#457), and returning from a call, starting
  it again and stepping (#458).

## A text that is read once, where a form ends, and a clause for several types (decided for issues #440, #441 and #436, 2026-12-08)

Three issues that 0.0.113 left behind, each with a way or two written
into it. Which of them was taken, and why not the other, is here.

- **What is typed is read with a memory** (#440, its second text). A
  listener comes back with the text from its beginning when a line was
  not the end of a form, and the reader that ran nothing first (0.0.113)
  could not say of every text whether it was all there: what a `#+` or a
  `#-` comes to is not known until the form in its feature has been
  evaluated. A first pass that takes the form after such a feature to be
  there lets the text of the issue through, and the feature's form ran
  once for every line. One that takes it to be left out never finds
  `'#+#.(f) a` whole when the feature holds, and a text that is in order
  would be an END-OF-FILE for READ-FROM-STRING and for LOAD. No pass
  that evaluates nothing is right for both. So the reader is given
  somewhere to remember, which is the way that the issue names. A
  listener holds a cons beside the text that is still to be read and
  reads with `CLARA:READ-TYPED`. In the cons the reader keeps, in the
  order of the text, the value of every form after `#.`, every
  structure that a `#S` made, and for every `#+` and `#-` whether its
  form was there. When the text is back, longer, it takes them from the
  cons as it comes to each place, and evaluates from where the read
  before it stopped. What a `#+` came to is kept with the rest, and not
  asked again: a form of the same text that ran in between may have
  changed `*FEATURES*`, and the second read would go another way
  through the text than the first, past values that were kept for other
  places.
- **So a form after `#.` at a prompt is evaluated when its line has
  been typed**, as under SBCL, where it was when the whole form had
  been. With a cons there is no first pass. What the form did is done
  when the rest of the text turns out to be wrong, or is given up with
  Ctrl-C; the values that were kept go with the text then, and the same
  line typed again is evaluated again. The cons is emptied whenever a
  read ends in another way than at a text that stops short.
- **A reader without a memory reads once first, as before**, and
  READ-FROM-STRING and LOAD are such readers: nothing is evaluated
  until the text of the whole form is there. That first pass decides a
  `#+` or a `#-` as READ does for as long as it has passed no form that
  Lisp would run for, so what a feature leaves out is no part of the
  question. From there on it takes the form after a feature to be
  there, which never refuses a text that is in order. A program that
  calls READ-FROM-STRING again with more of the issue's text has the
  feature's form evaluated again, as it would under SBCL, and
  READ-TYPED is there for that program.
- **The system looks at what it keeps and evaluates nothing** (#440, its
  first text). `CLARA:READ-AS-WRITTEN` reads as READ does and has Lisp
  run for nothing: where `#.form` stands it gives the form, and for a
  `#S(...)` the list, and its third value says whether there was one.
  The system reads `/home/defined.lisp` that way when it looks for the
  definition that a new one replaces, when it says what a world has of
  the file, and when a definition is taken out. A new world that loads
  the file evaluates each form once, and a form after `#.` with it: the
  form's own text is read by READ-FROM-STRING then, inside what passes
  a failed form over. So a `#.` that fails is one form that was passed
  over, where it ended the loading of the file before. The issue's two
  ways were `*READ-EVAL*` at NIL for those reads, and a mark beside the
  text. With the first, a definition that has a `#.` cannot be read at
  all: the file would be known up to it, no definition from there on
  would be found again, and each new one would be written at the end
  beside the old. The second changes a file that every later system
  reads and that is its owner's to change by hand. One thing such a
  reader cannot decide is a feature that has a `#.` in it: it takes
  the form after it to be there, and the third value tells whoever is
  about to evaluate the form to read it again. And a package whose name
  is worked out as the text is read, `(in-package #.(...))`, ends what
  the system knows of the file there, as a package that is not there
  does.
- **READ-FROM-STRING says where it stopped as READ would** (#441): one
  further when a blank follows the form, since READ takes that
  character from its stream, and at the end of the form with
  `:preserve-whitespace`. `:start` and `:end` are places in the string,
  in characters, and the text between them is all that the reader
  sees. The function in C behind it took two arguments and takes up to
  five now. With two it answers as it did, since a world that an older
  kernel saved calls it so.
- **A clause of HANDLER-CASE is for a type that C decides alone**
  (#436): the name of a type of condition, T, NIL, and an OR, an AND or
  a NOT of those, to a depth of 16. No Lisp is called to find the
  clause, so a stack or a heap that is full still finds its clause,
  which is what a listener's own clause for it lives on (#434). That is
  why two other ways were left. HANDLER-CASE as a macro over
  HANDLER-BIND, which is how SBCL has it, calls a function for every
  handler that is asked. And TYPEP called from C is Lisp as well, and
  with SATISFIES it is anybody's function, in the middle of a search
  that has to come to an end. A type that only TYPEP can decide is
  refused where the form begins, as every type but a name was before,
  in words that say what is taken (#464); HANDLER-BIND takes
  any type, as it did.
- **How it is held.** The kernel's self-test reads the texts of all
  three at every boot: where READ-FROM-STRING stops, with a string of
  more bytes than characters among them; a text that comes back twice
  with a cons, with a `#.`, a `#S` and a feature in it, and what the
  cons holds after each read; the same text read as it is written; and
  the types of a clause, to the depth that is taken and one past it,
  with a stack that is full. That one is asked in the text that filled
  the stack already: a second text that fills it is some 3,700
  collections more in the boot that collects at every safe point, the
  one that ran out of its time on a slow runner before (#359).
  tools/language.txt types the issue's own texts at a kernel and under
  SBCL, and the host tests type them at a listener and at the
  debugger's prompt, with Ctrl-C and a text that cannot be read in
  between. For the system they define something with a `#.` in it,
  replace it, take it out and load it into a new world, and count what
  was evaluated. READ-FROM-STRING was held against SBCL 2.6.10 with 85
  forms, and HANDLER-CASE with 54.
- **What it left.** A clause of HANDLER-CASE for a type that only TYPEP
  knows (#464), and a clause without a lambda list, which is
  taken and should not be (#465). READ, READ-CHAR and
  WITH-INPUT-FROM-STRING are #390, as they were. (They are here since
  0.0.152.)

## Checks that wait for what they look at, a function for a control string, and WITH-STANDARD-IO-SYNTAX (decided for issues #360, #363, #336, #195, #204 and #395, 2026-12-08)

Four checks of the host tests looked at what a thread does before the
thread had done all of it, and two names of Common Lisp's were not
there. Each issue had a way or two written into it. Which of them was
taken, and why not the other, is here.

- **A look at a terminal is taken with the terminal's lock** (#360). The
  thread that reads has that lock from the first cell that it draws for
  a key until the cursor and the hint are where they belong and the
  window has shown them (`echo`, lisp/terminal.lisp). `typed-p` and
  `hint-p` look with the lock (`caught-up-p`), so a row that shows what
  was typed is one whose cursor and hint are drawn as well, and no look
  falls between the two. The issue's ways were to have its four checks
  wait for the hint with `hint-p` before they look at the hint's row,
  and to give `typed-p` that row too. Either mends the four and leaves
  the next check that is written like them to be found as these were.
  With the lock the checks stay as they are written, in whatever order
  they look. It holds for as long as `echo` draws all that a key changes
  with the lock, and CLAUDE.md says so where it says how the tests wait.
- **One look asks for a thread once** (#363), as the issue says: the
  thread of the check before may be there for the first question and
  gone for a second.
- **What threads say is waited for as text** (#336). `said-by-all` takes
  the text that a check expects, and when its function has come back it
  waits for as long as what was said is a beginning of that text, since
  the rest may be on its way. A text that has gone wrong is known at
  once, and one that stops short after five seconds. `check-said` hands
  the expected text to the check and to the wait, so that it is written
  once. What the threads write goes to a stream that can be read while
  they write, under a lock (`said-stream`); it was a string stream,
  which gives up its text once. The other way in the issue was for the
  product to say its line before the device is listed. That mends the
  one check, and fifteen more of the hubs and the sticks had the same
  question answered with a sleep: they waited for a test and then a
  fiftieth of a second for the lines to come (`said-until`). They wait
  for their text now, and the sleep is gone.
- **The sound card's last line is there when its thread is not** (#195).
  The thread tells whoever waits that the card is quiet, says why it
  gives up, and ends, in that order (`serve`, lisp/sound.lisp), so the
  check waits for the thread to end, as the two checks beside it did
  already. Of the issue's ways, to wait for the whole line is the way of
  #336 and would do here too. A line that the thread writes in one piece
  can still be a line that is not there yet: the check has read nothing
  at all once (the issue's second comment). And a `wait` that comes back
  after the line makes everybody who waits for a quiet card wait for
  something that is said when a card gives up, and at no other time.
- **A function where a control string goes** (#204). FORMAT takes one
  for its control string and calls it with the stream and the arguments;
  with NIL for the stream it is given a string stream, whose text FORMAT
  gives back (lisp/boot.lisp). `~?`, `~@?` and `~{~}` take one where
  they take a control string as an argument (lisp/format.lisp). There it
  is called with a string stream of the directive's own, so that the
  call of FORMAT knows what was written: where its line stands
  afterwards, and the text itself, for a `~(` or a `~<` around it. That
  stream begins as far into a line as the call is, with blanks that are
  taken off again, so a `~&` or a FRESH-LINE of the function's knows
  whether there is a line to end.
- **What such a function gives back** is the arguments that it left, and
  a `~@?` and a `~{~}` go on with them. It has to be a list, and no
  longer than what the function was given. What is taken from it is how
  long it is, and the call goes on with so many of its own arguments:
  the function may have been handed them in a list of its own, which is
  what APPLY and `&REST` come to in more Lisps than one, and a `~:*` or
  a `~:P` afterwards looks for its place among the call's own. SBCL
  2.6.10 goes on with the list that it was given back, and never comes
  back from `(format nil "~@?~:*~a" (formatter "~a") 1 2)`; the control
  strings that chance writes found that, and that the `~:P` of
  lisp/format.lisp would look as long if it were handed such a list.
  Where nothing goes on with what is left, FORMAT itself, a `~?` and a
  `~:{~}`, what the function gave back is not looked at.
- **FORMATTER, the plain way.** `(formatter "...")` is a function that
  hands its control string and its arguments to lisp/format.lisp, writes
  the text to its stream, and gives back the arguments that the control
  string did not come to, which that file's function has for a second
  value now. The control string is taken apart at every call. The other
  way in the issue takes it apart when the macro is expanded and makes
  code of the directives: a second FORMAT, to be held against the first
  for every directive with its parameters and modifiers, for a function
  that is quicker than the string, which nothing has asked for yet. What
  the issue was opened for is programs and tests that do not run at all
  without the name: the ANSI suite defines a test of FORMATTER beside
  most of its tests of FORMAT, 650 of them. So the plain way is first,
  and the other is #467. Two things follow from it. A mistake in the
  control string is an error when the function is called, where SBCL has
  it when the macro is expanded; only what is no string is refused
  there. And until lisp/format.lisp is loaded such a function has
  nothing to take its control string apart with, and says so: the files
  that are loaded before it do not use FORMATTER.
- **A column in such a function** is counted from where its text begins.
  The stream that it is given says whether a line begins there and not
  how far into one it is, which is what a `~T` of FORMAT's own lives
  with already (#202): `(format nil "ab~?" (formatter "~5tc") nil)` is
  `"ab     c"` here and `"ab   c"` under SBCL.
- **WITH-STANDARD-IO-SYNTAX binds what there is** (#395): `*PACKAGE*`,
  to COMMON-LISP-USER, and `*READ-EVAL*`, to T. Common Lisp binds
  twenty-one variables there, and the other nineteen are not here: the
  printer has none to be told by, and the reader has no readtable, no
  `*READ-BASE*` and no `*READ-DEFAULT-FLOAT-FORMAT*` (#408). What the
  system does without them is what their standard values ask for, with
  one exception: `*PRINT-READABLY*` is T there, and an object that
  cannot be read back is an error for a printer that has it, where this
  one writes its `#<...>`. The other way was to define the nineteen with
  those values. `(let ((*print-base* 16)) ...)` would then be a binding
  of a variable that is there and that nothing reads, in a system where
  what is not there says so: as it is, a program that asks for one of
  them is told that it has no value. They come with the printer that
  reads them (#468). (`*READ-SUPPRESS*` came with a reader that asks
  it, in 0.0.131, and is bound here to NIL: three of the twenty-one,
  and eighteen that are not here. `*READTABLE*` came with readtables,
  in 0.0.154, and is bound here to the standard readtable: four, and
  seventeen that are not here. Ten more came with the printer that
  reads them, in 0.0.155: fourteen, and seven that are not here. Since
  then the macro refuses an object that cannot be read back.)
- **How it is held.** For each of the four checks the second of its two
  things was made late, in a copy of main's tree and in a copy of this
  one: main's tests fail in the checks of the issues, and this tree's
  pass (ROADMAP.md has the delays and the numbers). For a function in a
  control string's place SBCL's FORMAT and FORMATTER are the second
  opinion, in the transcript's forms and in the control strings that
  chance writes, and a kernel answers the same transcript. 33 mistakes
  were planted, one at a time and each in a copy of the tree: five in
  WITH-STANDARD-IO-SYNTAX, eleven in FORMAT and FORMATTER of
  lisp/boot.lisp, one in C's words and sixteen in lisp/format.lisp. Each
  was noticed by the check that it was given to: the kernel's self-test,
  the transcripts as a kernel's Lisp answers them, or the host tests.
  Six were given to a second check, and one of those passed there. With
  a `~@?` that goes on with the list which a function gave back, a
  kernel's Lisp answered both transcripts as they are written: a form
  that goes back over an argument that a function took is one that SBCL
  never comes back from, so the transcripts could have none.
  tools/session.txt has one now, which only a kernel answers, and a
  kernel with that mistake does not come back from it.
- **What it left.** FORMATTER that takes its control string apart when
  the macro is expanded (#467); the variables of the printer and the
  reader, with a WITH-STANDARD-IO-SYNTAX that binds them (#468); and a
  function where a condition is made of a control string, which ERROR,
  WARN, CERROR, SIGNAL, BREAK and ASSERT refuse (#469): what a condition
  says is made in C when the condition is, of a string, and that is
  another place than the two that #204 names. A column that a stream
  knows is #202, as it was.

## The other functions on sequences, every name from CAAR to CDDDDR, and a file of /home that is loaded past what it cannot take (decided for issues #332, #340, #447, #339, #452 and #269, 2026-12-10)

Four of the six issues ask for names of Common Lisp's that were not
there, and two are about `/home/defined.lisp`, where one form that
could not be read or that stood before what it needs cost a world more
than that form. Each issue had its ways written into it. Which was
taken, and why not the others, is here.

- **The functions on sequences that were not there** (#332): ELT,
  COPY-SEQ, FILL, REPLACE, MISMATCH, SUBSTITUTE and NSUBSTITUTE, each
  with its -IF and its -IF-NOT, DELETE with its two, REMOVE-DUPLICATES
  and DELETE-DUPLICATES, STABLE-SORT and MERGE. They are Lisp, in
  lisp/boot.lisp under "Sequences" with the others, and each has all the
  keyword arguments that Common Lisp gives it. REMOVE, REMOVE-IF and
  REMOVE-IF-NOT have theirs with them, `:key`, `:start`, `:end`,
  `:count`, `:from-end` and `:test-not`, since DELETE is made of the
  same function: that was issue #329.
- **They look at a sequence by its places.** What takes elements out or
  puts others in their place, `%without`, `%substitute` and `%once`,
  copies a list into a vector first, as SEARCH does, and marks in a
  second vector what goes (`%kept` makes the sequence of what stays).
  `:count` with `:from-end` asks for the last ones, and
  REMOVE-DUPLICATES holds every element against the ones after it: by
  places that is one loop for the three kinds, from either end. The
  other way was the one of FIND, a walk for a list and AREF for the
  rest, written out twice for each of fourteen functions, with a list
  turned round or counted first wherever the end is asked for. It saves
  the copy, which is a vector as long as the list for one call. A part
  has to be there, in a list too, as for SEARCH and as in SBCL.
- **A REMOVE of the whole sequence goes through it once.** REMOVE and
  DELETE with no `:start`, `:end` or `:count`, which is how every file
  of the world calls them, walk a list once and read a vector once, and
  copy nothing (`%without`), as REMOVE did before it had keywords; a
  part or a count goes by places (`%without-some`). The first build of
  this had the one way for all of it, and a REMOVE of a list took four
  passes where it had taken one: DEFSTRUCT's expansion calls REMOVE-IF,
  and each DEFSTRUCT in a text of the self-test was 90 collections more
  in the boot that collects at every safe point.
- **DELETE is REMOVE under another name**, and DELETE-DUPLICATES is
  REMOVE-DUPLICATES. Common Lisp lets them use up the sequence that
  they are given and does not ask it, and a program that looks at what
  it handed over and not at what came back is wrong in every Lisp. So
  they give a new sequence and leave the old one alone, where SBCL
  makes a list shorter where it is. NSUBSTITUTE, FILL and REPLACE are
  another matter: they are called for what they do to the sequence, so
  they change it where it is, a list too, and give it back, like SORT
  and NREVERSE of a string or a vector.
- **A place that a sequence has not got is an error for ELT**, a
  TYPE-ERROR, in a list too, where NTH gives NIL: that is what the
  standard asks of ELT, and what tells the two apart. The list is
  walked (`%element`), and its length is asked for only when the walk
  came to its end, for the error's expected type, so a list that leads
  back into itself is never measured.
- **Every sequence function refuses a non-sequence in its own name,
  with a TYPE-ERROR** (`%none`). The new functions did that from the
  start. REVERSE, NREVERSE, REDUCE, EVERY, SOME, SORT, REMOVE, REMOVE-IF
  and REMOVE-IF-NOT used the same words with a plain error, and went
  through `%none` in this change. FIND, POSITION, COUNT, SEARCH, SUBSEQ,
  MAP and MAP-INTO followed in 0.0.135 (#473). A wrong bound still gets
  a plain error from every one of them (#488).
- **A refusal's TYPE-ERROR is made without MAKE-CONDITION**
  (`%type-error`). It is the condition that `(error 'simple-type-error
  :datum ... :expected-type ... :format-control ... :format-arguments
  ...)` makes, with its four slots and its words, handed to the
  primitive that makes a condition, as WARN's and the control errors
  are. MAKE-CONDITION looks through the slots of the type for every
  argument. Where an error is rare nobody notices, and in the boot that
  collects at every safe point it is some 470 collections for each
  refusal that a text of the self-test asks for: the text of five
  refusals that was there before took 2,407 collections where it had
  taken 63, and takes 109. NTHCDR's
  and MAKE-RANDOM-STATE's refusals, which were made the long way, are
  made this way as well. The other ways were to leave what is no
  sequence a plain error where it was one, which is what the standard
  does not want and what the ANSI suite counts, or to take refusals out
  of the self-test's texts.
- **STABLE-SORT is SORT.** The sort here is a merge of halves and keeps
  the order of what its predicate does not tell apart (Sequences,
  above), so the name that promises it is the same function (`%sorted`),
  and MERGE is that sort's own merge (`%merge`) of two sequences that
  are made lists first (`%list-of`) and written into a new sequence of
  the kind that was asked for (`%into`). `:key nil` is no key, for all
  three, which SORT refused.
- **MAKE-SEQUENCE knows a kind of sequence by its name** (#340), and
  MERGE asks the same function (`%kind`): LIST, NULL and CONS make a
  list; VECTOR and SIMPLE-VECTOR a vector; STRING and SIMPLE-STRING a
  string; and a list that begins with one of those four may go on with
  what the elements are and how many, `(vector character 3)`, which is
  a string since its elements are characters. A length that the type
  names has to be the length that is asked for, NULL is of no elements
  and CONS of one at least: anything else is a TYPE-ERROR, as in SBCL.
  The standard's way is to ask whether the type is a kind of sequence,
  which is SUBTYPEP's to say, and SUBTYPEP is in lisp/clos.lisp, which
  is loaded after this file: COERCE is there and asks it, and MAP, which
  is here, knows its kinds by their names as well. So `(array t (*))`
  and `(simple-array character (*))`, which name a vector and a string
  in Common Lisp and to COERCE, are refused by MAKE-SEQUENCE and MERGE
  with every type that is none of the seven names, in an error that
  says so. MAP and CONCATENATE have lists of names of their own, which
  are shorter (#474; they ask the same function since 0.0.147). A list is of NILs, a vector of zeros as
  MAKE-ARRAY's is, and a string of the character of code 0 as
  MAKE-STRING's, unless `:initial-element` says otherwise.
- **MAKE-LIST** (#447) stands beside COPY-LIST. What is no count is
  refused before a cons is made, with a TYPE-ERROR.
- **Every name from CAAR to CDDDDR is a function** (#339), 28 of them,
  each a DEFUN of one line in lisp/boot.lisp: seven were there. In C
  they would be 21 functions more in the kernel for what two or three
  calls do, and the ones that were there are Lisp.
- **Each of them is a place**, and FOURTH with them. `(setf (cddr l) v)`
  is `(%set-cdr (cdr l) v)`: the first letter says whether a car or a
  cdr is written, and the letters after it name the cons. SETF has that
  from a table on the names' property lists (`%inside`), which it asks
  after the places that have a writer of their own, so the places that
  were there cost what they did. The other way was a function for each
  of the 26 new places and a DEFSETF for it, as CADR and CADDR have: 26
  functions in a file that every collection goes through, to save one
  look at a property list where a SETF is expanded. FOURTH was the one
  of FIRST to FOURTH that was no place, and is one line more of the
  table; the issue did not ask for it.
- **A form that cannot be read is passed over by itself** (#452, the
  first of the issue's four ways). The loader could not go on because
  it did not know where such a form ends. The reader knows, without
  making anything of what it reads: that is how it leaves out the form
  behind a `#+` that does not hold. `*READ-SUPPRESS*` is Common Lisp's
  name for asking it to, so the variable is there now, and
  READ-FROM-STRING passes over a form while it is true: NIL, and where
  the form ends (`r->passing`, kernel/lisp/read.c). The loader asks it
  for the end of a form that it could not read (`end-of-unread`,
  lisp/system.lisp), passes over that form, says so with the reader's
  reason, and reads on. The way that the issue names for it was to tell
  the forms apart by where a line begins, which holds for what the
  system wrote and not for a file that its user has changed, and
  init.lisp is all the user's. Counting parentheses in Lisp would be a
  second reader, with its strings, its comments and its `#\(`.
- **Who looks through the text sees such a form too** (`records`): as a
  form that defines nothing which is known. So a form that is typed
  again still finds the one that it replaces behind it, FMAKUNBOUND
  still takes out what stands behind it, and a world that comes back
  from its image has that form like the others and does not report it
  at every start. Only a text whose parentheses do not come out even
  cannot be gone through to its end, as before: what is left of it is
  passed over as one.
- **Only READ-FROM-STRING asks the variable.** The prompt
  (CLARA:READ-TYPED), LOAD and CLARA:READ-AS-WRITTEN do not. In Common
  Lisp everything that reads asks it, and `(setq *read-suppress* t)` at
  a prompt of SBCL's leaves a prompt that reads NIL for whatever is
  typed. Here the system's own readers go through `/home/defined.lisp`
  at every definition, and a variable that somebody left true must not
  cost them their forms; and a prompt that still listens is how it is
  set back. The feature of a `#+` or a `#-` at the top of a form that
  is passed over is read for what it says, as SBCL reads it, so that
  what is left out is left out. Nothing after `#.` is evaluated, and
  what is passed over or left out is held to nothing that only a form
  which is kept has to keep to: not to a number after the `#`, whether
  one goes there or how large it is, not to how many items a `#3(` has,
  not to the colons in a name, not to a backquote around a comma. Those
  four were refused in a form behind a `#+` as well, until now, and SBCL
  passes over all of them. A comma
  goes with the form after it, as a quote does: SBCL passes over the
  comma alone there, so that `'(#+no-such-thing ,a x)` is `(X)` here
  and `(A X)` in SBCL, and inside a list, where the two cannot be told
  apart, they are not. What is still refused there is a `#<`, as in
  SBCL.
- **WITH-STANDARD-IO-SYNTAX binds it** to NIL, so three of the
  standard's twenty-one are here now, and #468 has eighteen left.
  (Four since 0.0.154, which brought `*READTABLE*`, and fourteen since
  0.0.155.)
- **What was passed over is tried again when the rest of the file has
  been loaded** (#269, the second of the issue's three ways), in the
  order of the file, each form read in its own package, round after
  round for as long as a round takes one of them (`try-again`). A form
  that stands before what it needs goes well then, and so does a chain
  of them, which one more pass would not do. The first way was to put a
  form that is typed again at the end of the file. It moves the trouble
  to the forms between the two places that need the name, as the issue
  says; the file would no longer be in the order in which things were
  first defined, which is how its user finds things in it; and it does
  nothing for init.lisp, which the user writes, or for a file that an
  older system wrote. The third way was to leave the order and say what
  the world lost.
- **A form is tried again only when another has gone well since it
  failed** (`went`): nothing else has changed for it. So the last form
  of a file is evaluated once if it fails, and a file in which nothing
  goes well after a failure is loaded as it was before. What it costs:
  a form that fails with forms after it may be evaluated a second
  time, and what it did before it failed it then does again (#475).
  Since 0.0.261 a form is tried again only when its error named what
  was missing ("The loader of /home evaluates a form that fails one time",
  below).
  The minute that a file is given is for the rounds too.
- **The report says what failed in the end**, once for each form, with
  the reason that it had last, and nothing of the tries. A form that
  went well the second time is counted with the ones that were loaded.
- **What the first way does not do.** A definition that names a symbol
  of an application's package is still not in a world that is made
  anew: the form is passed over alone now, and the forms after it are
  loaded. The issue's second and third ways are about that form itself,
  to load the application's file first or not to write such a form
  down, and are #472. Since 0.0.260 the file has a line that loads the
  application's file first.
- **The functions are in lisp/boot.lisp**, where the issues put them
  and where the other functions on sequences are, and the boot that
  collects at every safe point pays for the size of that file: every
  collection of the evaluator's pass goes through what the file left in
  the heap, which is a seventh more with these 57 definitions, 671 KiB
  for 586. That pass takes a fifth more, and the boot a twentieth
  (ROADMAP.md has the boots, with their lines stamped). The other way
  is a file of their own for the functions that nothing in boot.lisp
  calls, loaded with the world as lisp/format.lisp is: by the conses of
  their definitions, some two thirds of what is new. Their texts would
  leave the kernel's self-test, which runs before the world is loaded,
  and the transcripts would hold them alone; the host tests would read
  that file where they read a part of this one. It is the first of the
  calls that the pull request leaves to Julio.
- **How it is held.** SBCL's own functions are the second opinion on
  the sequences. The host tests read the part of lisp/boot.lisp that is
  headed Sequences into a package of their own, and give it and SBCL
  the same calls that chance makes: 30,000 of them, of 42 functions,
  where they were 20,000 of 22. tools/language.txt has 74 entries more,
  which SBCL and a kernel answer alike, and the kernel's self-test four
  texts. For the files of /home the host tests load texts with forms
  that cannot be read and forms that stand before what they need, into
  a new world and into one that comes back, hold the report line by
  line and count how often each form is tried; and the boot of `make
  test` that starts a newer system has both kinds of form in the
  init.lisp that it writes, on both architectures. 94 mistakes were
  planted, one at a time and each in a copy of the tree: 69 in
  lisp/boot.lisp, fifteen in lisp/system.lisp, seven in
  kernel/lisp/read.c and three in kernel/lisp/builtin.c. Each was given
  to one check, the kernel's self-test (33), the calls that chance makes
  (27), the transcripts as a kernel's Lisp answers them (19) or the
  host tests (15), and 93 were noticed by it. The one that passes spells
  the type that a count was expected to be, `(integer 1)` for `(integer
  0)`: nothing that is refused as a count is of the one and not of the
  other, and the transcripts hold that what was given is not of the
  type, and not how the type is written. The first round had 95, and
  seven of them passed. Two had been given to the calls of chance,
  which cannot see them: chance gives every argument a sequence of its
  own, so it never has REPLACE copy a sequence onto itself, and both
  sides refuse an element past the end, whatever the refusal is. They
  went to the transcripts, which notice them. Three showed what no
  check asked: a first argument of MISMATCH that is no sequence, a form
  that is tried in a later round again though nothing has gone well
  since it last failed, and what is counted when a world that comes back
  loads the forms that are new to it. Each has its check now. One was
  no mistake, an end that READ-FROM-STRING is given and that changes
  nothing which can be seen, and was taken off the list. The ANSI suite
  found one that nobody had planted: a number after a `#` with more
  digits than any number there can mean was still refused in a form
  that is passed over, in eleven of its tests, where a comment in the
  reader said that such a form is not held to what the number is. The
  digits are passed over now, and two entries of tools/language.txt ask
  for it.
- **What it left.** Five things are still open, each with an issue:
  - A world made anew still lacks a definition that names an
    application's package (#472; done in 0.0.260).
  - MAKE-SEQUENCE with MERGE, MAP and CONCATENATE each keep a list of
    their own for the names of sequence types. The standard asks
    SUBTYPEP (#474; one function for the four since 0.0.147, and
    SUBTYPEP is #501).
  - The loader evaluates a form of /home a second time when it fails
    with forms after it (#475; done in 0.0.261).
  - Every sequence function refuses a wrong bound with a plain error
    (#488).
  - The printer and the reader have eighteen variables to go (#468;
    seven since 0.0.155).

  It also left three things that the next section settles: the older
  sequence functions' refusal of a non-sequence (#473), the expected
  type of the kernel's TYPE-ERRORs (#476), and WRITE-TO-STRING (#477).

## A type in every TYPE-ERROR, WRITE, and five small names of Common Lisp (decided for issues #477, #476, #473, #470, #462, #461 and #266, 2026-12-10)

These seven issues are one commit. Most of them stood between the ANSI
suite and its tests of errors: the suite asks WRITE-TO-STRING about
every error it tests, and it asks a TYPE-ERROR which type was wanted.
Four of the issues listed ways to go. I took the first way of each, and
this section says why. The other three name one thing to add.

### WRITE and WRITE-TO-STRING (#477)

- **What they take.** WRITE-TO-STRING takes `:escape`. WRITE takes
  `:escape` and `:stream`. `:escape` is true when you leave it out,
  which is the standard's value of `*PRINT-ESCAPE*`. With it the object
  is written as PRIN1 writes it, without it as PRINC does. WRITE
  returns the object.
- **Every other keyword is refused.** `(write x :base 16)` is a
  PROGRAM-ERROR. The second way took all of the standard's keywords and
  looked at these two. A call that asks for base 16 would then print in
  base 10 and say nothing. The third way waits for the printer's
  variables (#468). When they arrive, each keyword comes with its
  variable. (Nine arrived in 0.0.155, and their keywords with them.)
- **Why the suite needs it.** Its `signals-error` calls `printable-p`
  on every condition it catches, and `printable-p` calls
  `(write-to-string object)`. Without the function no test of an error
  could pass.

### The type that was wanted (#476)

- **Every refusal in C names its type beside its words.**
  `lisp_wants("a list", "LIST", x)` makes the TYPE-ERROR: the words are
  for a person, the type is for a program. The condition holds the
  object in DATUM and the type in EXPECTED-TYPE. All 92 calls of
  `lisp_wants` in the kernel's five files of primitives do this.
- **The types are Common Lisp's own.** `lisp_type` reads one from a
  text: `"LIST"`, `"(INTEGER 0)"`, `"(OR STRING SYMBOL CHARACTER)"`,
  `"(MEMBER :TIMER :SERIAL)"`. A `#` stands for a number that C worked
  out, so an index into something three long is refused with
  `(INTEGER 0 (3))`, as ELT refuses it. Most of the types are the ones
  SBCL names for the same refusal. A few are spelled another way:
  SBCL writes `(INTEGER 0 2)` for that index.
- **The type is exact.** Everything the function refuses is outside the
  type, and everything it takes is inside. A handler counts on the
  first half, and the suite checks it: `(typep datum expected-type)`
  has to be false.
- **NIL where Common Lisp has no name.** A lock, an event, a list of
  strings and a function that is written in Lisp have no type name.
  Those refusals name NIL, the type that nothing is of. That is the
  second way of the issue, used only where the first has nothing to
  say. A thread has a predicate, so its refusals name `(SATISFIES
  CLARA:THREADP)`. Types of their own for the three are #489.
- **A list that ends with something else.** `(length '(1 2 . 3))`
  refuses the 3, not the list: the end is the object that is no list.
  `lisp_wants_end` makes that error for LENGTH, APPEND and APPLY. SBCL
  has the same datum.
- **Two errors changed their kind.** A `*GENSYM-COUNTER*` that is no
  count was a plain error and is a TYPE-ERROR now. DOTIMES and RANDOM
  made TYPE-ERRORs without a type and name one now.
- **Why not NIL for all.** The second way would have passed the suite's
  check with one line of C. A program that reads the type would learn
  nothing from it.
- **What I left.** Some refusals are plain errors and no TYPE-ERRORs at
  all: a call of what is no function, PARSE-INTEGER, COERCE, the
  functions of a fill pointer (#492).

### What is no sequence (#473)

- FIND, POSITION and COUNT with their -IF and -IF-NOT, SEARCH, SUBSEQ,
  MAP and MAP-INTO refuse what is no sequence through `%none`, as the
  newer functions do. The condition is a TYPE-ERROR with SEQUENCE for
  its type.
- The words are now the same for all: `FIND takes a list, a string or a
  vector, and 5 is none`.
- A wrong `:start` or `:end` stays a plain error. The issue's second
  way made it a TYPE-ERROR too. Every function on sequences refuses a
  wrong bound, so that change is wider than this one, and SBCL has two
  kinds of condition for it. It is #488.

### COERCE asks about the object first (#470)

- `made-of` in lisp/clos.lisp asked SUBTYPEP what the type was before
  it looked at the object. A number that was to become a SHORT-FLOAT
  cost six questions. Now each clause tests the object first, so a
  number is asked about the float types and nothing else.
- 81,910 calls of `(coerce i 'short-float)` take 0.20 s on the Mac
  where they took 10.44 s. FORMAT.F.38 takes 1.6 s in CI's
  container where it took 14.6 s, and SUBTRACT.4 takes 0.81 s
  where it took 4.3 s.
- The second way kept a table of type names in COERCE, which SUBTYPEP
  already knows. The third made SUBTYPEP quicker for everybody, which
  is a larger change and still open. The fourth gave a form more time
  and left COERCE slow.

### GENSYM and GENTEMP (#462)

- GENSYM takes one argument or none. A string is what the name begins
  with in place of `G`, and the counter goes up. An integer that is not
  negative is the number of the name, and the counter stays. Anything
  else is a TYPE-ERROR.
- GENTEMP makes a symbol in a package: `T` or your prefix, then a
  number. It counts with a counter of its own and passes over a name
  that the package already has. It leaves `*GENSYM-COUNTER*` alone, as
  SBCL's does.
- GENTEMP's loop is written with TAGBODY and GO. LOOP's expansion calls
  GENSYM, and in a world without the compiler that moved
  `*GENSYM-COUNTER*` each time GENTEMP ran.

### CONSTANTP (#461)

- CONSTANTP is in C, beside the other predicates, because the mark of
  a constant is there (`LISP_CONSTANT`).
- It answers true for an object that is its own value, for a symbol
  with the mark (T, NIL, a keyword, what DEFCONSTANT defined) and for
  `(quote object)`. It answers NIL for every other form, which the
  standard allows.
- The second argument is an environment. It changes nothing: no form is
  constant in one place and not in another (0.0.156, #438).

### The ends of the integers (#266)

MOST-POSITIVE-FIXNUM and MOST-NEGATIVE-FIXNUM are two DEFCONSTANTs in
lisp/boot.lisp: 4611686018427387903 and -4611686018427387904.

### What the suite found, and what I left

- **A SUBTYPEP that fills the heap.** With CONSTANTP there, eight tests
  reach SUBTYPEP with a NOT of an AND, and it uses all the memory there
  is (#490). They end with a STORAGE-CONDITION, as they ended with an
  error before. Since 0.0.258 SUBTYPEP makes its lists of classes
  short, and the tests pass.
- **A heap that stays full.** After such an error the kernel refuses
  whatever is long until it collects again, and four tests after the
  first of the eight were refused the words of their own error (#491).
  The suite's harness now collects after a test that ends with a
  STORAGE-CONDITION (`run` in tools/ansi/rt.lisp). I did not change the
  kernel's collector in this commit: when it collects after a full heap
  is a decision of its own.
- **Still open from the suite's run:** two `:allow-other-keys` in one
  call (#309, WRITE.ERROR.4), and DO-EXTERNAL-SYMBOLS, where GENTEMP's
  five tests of the suite stop (#422 names it).

### How I checked it

- The suite: 10,435 of its 21,953 tests pass in CI's container
  on the Mac, where main's run counted 8,672. 1,763 pass that
  did not, and none that passed stopped passing. ROADMAP.md has the
  counts by cause.
- 37 mistakes, planted one at a time in a copy of the tree. The first
  round noticed 31. The other six showed what no check asked: the type
  of an integer's refusal, the type of a bad `*GENSYM-COUNTER*`, an
  environment given to CONSTANTP, a name that GENTEMP's package already
  has, GENTEMP's own words, and GENTEMP's one value. Each has a check
  now, and all 37 are noticed.
- No refusal names a type that its object is of. I ran the suite with a
  harness that prints what a failed test got, and no test of an error
  failed for that.

## The prompt's variables, APROPOS, and the missing list functions (decided for issues #326, #432 and #459, 2026-12-12)

These three issues are one commit. Two are Julio's own asks at the
prompt: `*` for the last value, and APROPOS. The third brings the 46
list functions that Common Lisp has and ClaraOS lacked. The issues say
what to add. This section says what I chose where they and the standard
leave room.

### `*` and the nine variables beside it (#326)

- **A listener sets ten variables.** `*`, `**` and `***` hold the first
  value of each of the last three forms. `/`, `//` and `///` hold the
  lists of all their values. `+`, `++` and `+++` hold the forms
  themselves, and `-` holds the form that is being evaluated. The macro
  `evaluated` in lisp/listener.lisp sets them, and the console's prompt,
  a REPL window and the debugger all evaluate through it. It is a macro
  and no function, so the debugger's list of calls has no call of the
  listener's between your form and ANSWER.
- **A form that fails moves `+` and leaves `*` and `/`.** SBCL's prompt
  does the same.
- **Every listener has its own ten.** `answer-lines` binds them to NIL
  when a listener starts, as SBCL's top level does. A window is a
  thread, and a thread has its own dynamic bindings, so `*` in one REPL
  window is that window's last value. The other way was one set for the
  whole machine. A value typed in one window would then turn up as `*`
  in another.
- **A form that stopped in the debugger becomes `+` when it ends.** It
  comes after the forms you typed in the debugger. SBCL sets `+` from
  `-` at that moment, and the debugger's forms have changed `-` by then,
  so SBCL names the last of them twice. ClaraOS keeps the form itself.
- **The ten are DEFVARs in lisp/boot.lisp.** A program can read them
  where no listener runs, and they are NIL there.

### APROPOS and APROPOS-LIST (#432)

- **What matches.** A symbol matches when its name contains the string,
  whatever the case of the letters. A symbol or a character can stand
  for the string.
- **Where they look.** With a package, they look at every symbol you can
  reach in it, the inherited ones too. With none, they look at every
  package and take each symbol once, in its home package.
- **The answer is sorted by name, then by package.** The standard
  promises no order. A sorted list reads better, and a transcript can
  show it.
- **APROPOS writes a symbol to a line, the way SBCL's does:** the symbol
  as PRIN1 writes it, then ` (bound)` when it has a value and `
  (fbound)` when it has a function.
- **Both are Lisp, in lisp/boot.lisp.** They upcase every name and call
  SEARCH. C would be quicker, and nobody has asked for that yet.

### The list functions (#459)

- **What is new.** For trees: COPY-TREE, TREE-EQUAL, SUBST, SUBST-IF,
  SUBST-IF-NOT, SUBLIS and the four that write into the tree, NSUBST,
  NSUBST-IF, NSUBST-IF-NOT and NSUBLIS. For lists as sets: UNION,
  INTERSECTION, SET-DIFFERENCE, SET-EXCLUSIVE-OR, their four N relations
  and SUBSETP. For association lists: ACONS, PAIRLIS, COPY-ALIST,
  ASSOC-IF, ASSOC-IF-NOT, RASSOC, RASSOC-IF and RASSOC-IF-NOT. MEMBER-IF
  and MEMBER-IF-NOT. For the end of a list: BUTLAST, NBUTLAST, LDIFF,
  TAILP, REVAPPEND and NRECONC. MAPL, MAPLIST and MAPCON. GET-PROPERTIES
  and REMF. FIFTH to TENTH, which SETF can write.
- **What changed in the functions that were there.** LAST takes a count.
  MEMBER, ADJOIN and ASSOC take `:test-not`, and so PUSHNEW does. A
  `:key` of NIL means no key, as the standard says.
- **COMPLEMENT and CONSTANTLY** came along. The issue asks for them
  because the suite's tests of lists call them.
- **They are in lisp/boot.lisp, under Lists**, where the issue puts
  them. That file's size has a price: the heap holds 774 KiB after it,
  where it held 674, and every collection of the GC stress boot's first
  pass goes through all of it. ROADMAP.md has the boots. The other way
  is a file of their own for functions that nothing in boot.lisp calls,
  loaded with the world as lisp/format.lisp is. It was the first open
  choice of the pull request for #332, and it is still open.
- **One helper for a family.** `%subst` is SUBST and its five relations,
  `%sublis` the two SUBLISes, `%assoc` seven of the eight association
  functions, and `%those` the four set functions. MEMBER and ASSOC keep
  loops of their own: the system calls them often, and where the
  evaluator walks this file a call costs a collection in the GC stress
  boot.
- **A tree is walked in a loop along its CDRs.** The functions call
  themselves only for a CAR. A list of 20,000 elements costs no stack
  that way, and tools/session.txt asks for one at every kernel.
- **Which functions write into their argument.** NSUBST, NSUBST-IF,
  NSUBST-IF-NOT, NSUBLIS, NBUTLAST and NRECONC do. NUNION,
  NINTERSECTION, NSET-DIFFERENCE and NSET-EXCLUSIVE-OR do not. They call
  the other four, which the standard allows.
- **The order of a set.** UNION puts what only the second list has
  before the first list. INTERSECTION and SET-DIFFERENCE give their
  elements in reverse. SBCL 2.6.10 answers the issue's forms in the same
  order. The standard promises none, so don't count on it.
- **Which argument a test gets first.** A set function hands the test an
  element of the first list, then one of the second. SUBLIS hands it
  what KEY made of the subtree, then the key from the association list.
  SBCL does the same, and the suite's SUBLIS.9 counts on it.
- **One answer differs from SBCL's.** `(butlast '(1 2 . 3) 0)` is `(1
  2)` here. The standard defines BUTLAST as LDIFF of LAST, and LDIFF
  drops the 3. SBCL answers `(1 2 . 3)`.
- **What they refuse.** What is no list is a TYPE-ERROR that names LIST.
  A count below zero is a TYPE-ERROR that names `(INTEGER 0)`. `:test`
  together with `:test-not` is an error, as it is for the sequence
  functions; the standard leaves that open and SBCL refuses it too.
  PAIRLIS refuses two lists of different lengths, which the standard
  leaves undefined.
- **What I left.** LIST-LENGTH has an issue of its own (#428, there since 0.0.198), and
  thirteen of the chapter's tests wait for it. `(setf (getf plist
  indicator) value)` is no place yet (#494; it is one since 0.0.176).
  REALP is not there (#412; there since 0.0.148).

### How I checked it

- **Against SBCL, with calls that chance makes.** The host tests read
  the part of lisp/boot.lisp headed Lists into a package of their own
  and give it and SBCL the same 30,000 calls of 72 functions. A set
  function's answer is held as a set. BUTLAST of a dotted list is never
  asked to drop nothing.
- **Against SBCL, by transcript.** tools/language.txt has 63 entries
  more. SBCL and a kernel answer each of them the same.
- **The ANSI suite.** 11,714 of its 21,953 tests pass in CI's container
  on the Mac, where main's run counted 10,435. The chapter on conses
  passes 1,763 of its 1,882, where it passed 634. ROADMAP.md has the
  counts by cause.
- **The listener.** The host tests run it on strings: at a prompt, in
  the debugger, and in two listeners one after the other.
  tools/session.txt types the variables and APROPOS at every kernel, and
  the manual shows both.
- **Mistakes planted on purpose.** 64 mistakes, one at a time, each in a
  copy of the tree. The first round had 62 and noticed 57. Two had gone
  to a check that cannot see them, and the kernel's transcript notices
  both. Three showed what no check asked: whether NSUBST writes into a
  subtree, a key for SUBLIS, and the order of APROPOS-LIST's answer.
  Each has a check now. I planted two more for the new checks, and all
  64 are noticed.
## Arrays, bit vectors, and TYPE-OF as SBCL answers it (decided for issues #424, #433 and #325, 2026-12-12)

These three issues are one commit, because they share one question: what
an array is. #424 asks for MAKE-ARRAY's missing arguments, for arrays of
more than one dimension, and for a string that grows. #433 asks for bit
vectors. #325 asks TYPE-OF to answer as SBCL does, and half of SBCL's
answers name an array type.

### What an array is

- **A simple vector and a simple string stay as they were.** Each is one
  object in the heap: a header with its length, and the elements after
  it.
- **Every other array is a header beside its elements.** The header is a
  structure of the type %ARRAY with seven slots: the fill pointer, the
  elements, the dimensions, what an element can be, whether the array
  can grow, the offset of a displaced array, and the total. It replaces
  %ADJUSTABLE, the two-slot structure that issue #292 made for a vector
  that grows. kernel/lisp/builtin.c has the slots in a comment and reads
  them. lisp/boot.lisp makes the structure.
- **Why a structure.** The other way was a new kind of object in the
  heap. The collector, the image and every function that walks the heap
  would have to learn it. They know a structure already, and a vector
  with a fill pointer was one before this change.
- **There are three kinds of element.** An array holds anything,
  characters, or bits. MAKE-ARRAY upgrades the type you name to one of
  them: a type of characters makes a string, a type of bits a vector of
  bits, and any other type an array that holds anything. `(make-array 3
  :element-type 'single-float)` holds anything, and ARRAY-ELEMENT-TYPE
  says T of it. The issue suggested exactly that. The type NIL is a
  fourth kind, for an array that can hold nothing, because the standard
  has one.
- **A bit is a fixnum in a simple vector.** A vector of bits takes a
  word of memory for each bit, 64 times what bits side by side would
  take. In return, everything in C that reads a simple vector reads this
  storage as it is: AREF, the printer, EQUALP, the sequence functions.
  Packed bits would be a third kind of storage for all of them (#496).
- **C trusts no slot.** Lisp can put anything into a structure.
  `lisp_array` checks what it reads and cuts an array down to what its
  storage really has, so a header whose slots disagree gives a wrong
  answer and never a read outside the heap.
- **An array has up to seven dimensions.** ARRAY-RANK-LIMIT is 8, the
  least the standard allows.

### MAKE-ARRAY and ADJUST-ARRAY (#424)

- **MAKE-ARRAY takes all its keyword arguments now.**
  `:initial-contents` takes the elements as sequences inside sequences,
  one level for each dimension. When you name nothing, an array is
  filled with 0 and a string with the character of code 0, as before and
  as in SBCL.
- **A fill pointer still makes a vector that can grow.**
  VECTOR-PUSH-EXTEND works on a vector made with `:fill-pointer` alone,
  as it has since #292, and ADJUSTABLE-ARRAY-P says T of it. SBCL
  refuses to extend such a vector. The standard leaves that to the
  implementation, and programs written here already count on it.
- **A string can have a fill pointer.** `(make-array 0 :element-type
  'character :fill-pointer 0 :adjustable t)` is a string, and
  VECTOR-PUSH-EXTEND gathers text in it a character at a time. Every
  function in C that takes a string calls `lisp_plain` first. For a
  string that is not simple, that makes a simple string with the
  characters that count, and the function goes on as it always did. CHAR
  and AREF read the string itself and reach past the fill pointer.
- **Displaced arrays came along.** The issue does not name
  `:displaced-to`. The ANSI suite makes every special string and vector
  four ways, two of them displaced, so without it the tests of
  `:element-type` would stop one step later. A displaced array has no
  elements of its own. Its header points at the array it shares, and
  `lisp_array` follows that at every access, up to sixteen arrays away.
  So the array still sees the other one's elements after ADJUST-ARRAY
  gave the other new storage. When the other array becomes too short,
  the displaced one is cut down to what is left.
- **ADJUST-ARRAY keeps each element at its subscripts.** An array that
  can grow is changed where it is and stays the same object. For any
  other array you get a new one, which is a simple vector or a simple
  string when that is what the result is.
- **MAP-INTO fills past a fill pointer.** It fills the vector as far as
  there is room and then sets the fill pointer to how far it came, as
  the standard says.
- **MAKE-STRING takes `:element-type`** for a type of characters, and
  changes nothing for it. The same tests that give MAKE-ARRAY the
  argument give it to MAKE-STRING.
- **What they refuse.** A subscript outside its dimension and a wrong
  number of subscripts are errors. Storing what is no bit into an array
  of bits, or what is no character into a string, is a TYPE-ERROR that
  names the type. The functions of a fill pointer signal a TYPE-ERROR
  for a vector without one, where they signalled a plain error.

### Bit vectors (#433)

- **`#*1011` reads as a vector of bits, and prints that way.** With a
  number, `#6*10`, it has that many bits and the last one fills it.
- **BIT and SBIT read a bit, and SETF writes one.** They take a
  subscript for each dimension, since an array of bits can have any
  shape.
- **One function is the ten that combine two arrays.** `%bits` takes a
  table of four bits that says what each pair of bits gives. BIT-AND is
  the table 8, BIT-XOR the table 6, and BIT-NOT is NOR of an array with
  itself. The last argument says where the answer goes: a new array, the
  first array for T, or the array you hand over.
- **Two vectors of bits are EQUAL when their bits are.** An EQUAL hash
  table finds one by its bits. The same holds for a string with a fill
  pointer and its characters.
- **A vector of bits is a sequence.** COUNT, FIND, REVERSE and the rest
  read it through AREF. A function that makes a sequence of the kind it
  was given makes a vector of bits: SUBSEQ, REMOVE, COPY-SEQ.
  MAKE-SEQUENCE, MAP, MERGE and COERCE make one by the name BIT-VECTOR.
- **BIT-VECTOR is a class, below VECTOR.** SIMPLE-BIT-VECTOR is a type:
  a vector of bits with no fill pointer that cannot grow and is not
  displaced.

### The reader and the printer

- **`#nA` reads an array of n dimensions**, up to seven. Each row is a
  list or a vector. `#0A5` is the array of no dimension that holds 5.
  The first row at each level says how long its dimension is, and a row
  of another length is refused.
- **The reader makes its arrays in C**, so `#*101` and `#2A((1 2) (3
  4))` are read before lisp/boot.lisp is loaded, and the reader's own
  self-test holds them. The type of the header is the value of %ARRAY.
  Whichever of C and lisp/boot.lisp gets there first makes that list.
- **The printer writes what the reader reads.** A string with a fill
  pointer is written as a string, as far as the fill pointer goes. An
  array of another shape is written as `#2A((1 2) (3 4))`. Its rows are
  lists whatever they hold: SBCL writes a row of characters as `(#\a
  #\b)` too.

### Types

- **The type forms know bits and shapes.** `(array bit)`, BIT-VECTOR,
  `(simple-bit-vector 3)`, `(array t (2 *))`, `(array * 2)` and `(array
  * nil)` are all understood. TYPEP is exact for every one of them.
- **SUBTYPEP knows an array that is no vector by its number of
  dimensions.** `(subtypep '(array t 2) '(array t (* *)))` is certain. A
  type that names a length inside a shape, `(array t (2 3))`, is a
  guess: SUBTYPEP answers what it is sure of and says NIL and NIL
  otherwise.
- **BASE-CHAR is CHARACTER.** There is one kind of character, so every
  character is a BASE-CHAR and none is an EXTENDED-CHAR. STANDARD-CHAR
  is the characters that STANDARD-CHAR-P is true of.
- **lisp/boot.lisp exports the type names that MAKE-ARRAY compares.**
  UPGRADED-ARRAY-ELEMENT-TYPE knows BIT, CHARACTER, BASE-CHAR and
  STANDARD-CHAR by name and asks SUBTYPEP about any other type. Before
  lisp/clos.lisp is loaded there is no SUBTYPEP, and any other type
  upgrades to T.
- **The commonest types of numbers are known by name.** These are
  FIXNUM, INTEGER, the floats, NUMBER, REAL and RATIONAL, and
  `(unsigned-byte 8)` or `(signed-byte 16)` with any count of bits above
  one. An array for one of them holds anything. SUBTYPEP takes about 20
  microseconds, and MAKE-ARRAY asked it three times: `(make-array 8
  :element-type 'fixnum)` took 57 microseconds, and takes 0.3 now. TYPEP
  asks the same question of every type of array that it is given, so
  lisp/clos.lisp has the same list.

### TYPE-OF (#325)

- **TYPE-OF answers as SBCL does.** `(type-of "the dog ran quickly")` is
  `(SIMPLE-ARRAY CHARACTER (19))`, and `(type-of 100193)` is `(INTEGER 0
  4611686018427387903)`. These are the issue's two examples.
- **Integers.** A 0 or a 1 is a BIT, any other integer that is not
  negative is `(INTEGER 0 4611686018427387903)`, and one below zero is a
  FIXNUM.
- **Arrays.** `(SIMPLE-VECTOR 2)`, `(VECTOR T 3)` for a vector with a
  fill pointer, `(SIMPLE-BIT-VECTOR 3)`, `(SIMPLE-ARRAY T (2 2))`. A
  fill pointer does not shorten a dimension.
- **Symbols.** T is a BOOLEAN, a keyword a KEYWORD, NIL a NULL, and any
  other symbol a SYMBOL.
- **Characters.** A character that every Common Lisp has is a
  STANDARD-CHAR, and any other character of ASCII a BASE-CHAR, as in
  SBCL. STANDARD-CHAR is a type now, the characters that STANDARD-CHAR-P
  is true of, and SUBTYPEP places it below CHARACTER.
- **Functions.** A function that is compiled, or written in C, is a
  COMPILED-FUNCTION, which is a type now too. A generic function is a
  STANDARD-GENERIC-FUNCTION, as it was.
- **Anything else is the name of its class**, as it was: a structure, an
  instance, a condition, a float, a cons.
- **What still differs.** A character past ASCII is a CHARACTER here and
  an EXTENDED-CHAR in SBCL. There is one kind of character here, so no
  character is an EXTENDED-CHAR. SBCL writes `(AND (VECTOR CHARACTER 3)
  (NOT SIMPLE-ARRAY))` for a string that is not simple. ClaraOS writes
  `(VECTOR CHARACTER 3)`, because the standard asks TYPE-OF for a type
  without AND and NOT.
- **TYPE-OF is no longer the name of the class.** That was the decision
  for issue #67. CLASS-OF is unchanged: the class of 5 is still FIXNUM.
  PRINT-UNREADABLE-OBJECT writes the type, so it writes `#<(INTEGER 0
  4611686018427387903)>` for a 5 now, as SBCL does.

### PACKAGE-USED-BY-LIST came along (#486)

- **Why.** The suite has a test that makes a package named TEST1 from a
  string of the element type BASE-CHAR and leaves it there. That test
  stopped at `:element-type` before. Now it passes, and the next tests
  ask PACKAGE-USED-BY-LIST before they delete TEST1. Two of them passed
  on main and would have stopped.
- **What I took.** The first of #486's four ways: PACKAGE-USED-BY-LIST
  alone, in C beside DELETE-PACKAGE. The issue stays open for
  UNUSE-PACKAGE, USE-PACKAGE and PACKAGE-USE-LIST. (They are there
  since 0.0.150.)

### The ANSI harness compares arrays

- `same` in tools/ansi/rt.lisp is the suite's own EQUALP-WITH-CASE. It
  compared conses and vectors, and took any other array for unequal,
  since there were none. It now compares two arrays of another shape by
  their dimensions and their elements, as the suite's RT does. About 200
  tests of the arrays chapter expect an array of no dimension or of two.

### What I left

- CONCATENATE makes a string of strings or a list of lists (#474, #331).
  147 tests stop there now, where 80 did: tests that stopped at
  MAKE-ARRAY before come as far as CONCATENATE. 22 of them want a vector
  of bits.
- MAP takes the names BIT-VECTOR and SIMPLE-BIT-VECTOR, and not
  `(bit-vector 6)` (#474). Four tests. (Both are settled since 0.0.146
  and 0.0.147.)
- A vector of the element type NIL is no string here. The suite marks
  the 73 tests that expect one with a note of their own,
  `:nil-vectors-are-strings`. Ten of them pass.
- Two `:allow-other-keys` in one call are still refused the wrong way
  (#309): MAKE-ARRAY.ERROR.4 and ADJUST-ARRAY.ERROR.5.
- UNUSE-PACKAGE, USE-PACKAGE and PACKAGE-USE-LIST are still missing
  (#486). 114 tests stop at one of them, where 142 stopped at
  PACKAGE-USED-BY-LIST. (They are there since 0.0.150.)
- A bit takes a word of memory (#496).

### How I checked it

- **Against SBCL, by transcript.** tools/language.txt has 35 entries
  more. SBCL 2.6.10 on the Mac, SBCL 2.6.0 in CI's container and a
  kernel answer each of them the same.
- **The type algebra, against SBCL's.** The host tests give both
  SUBTYPEPs the same 2,000 pairs of types that chance writes, and both
  TYPEPs 300 types with objects of every kind. Chance now writes types
  of bits and of shapes, and the objects include vectors of bits and
  arrays of two dimensions.
- **The kernel's self-test** has 17 texts more for the evaluator, and
  the reader's has the new syntax and what it refuses.
- **The ANSI suite.** 14,121 of its 21,953 tests pass, where the first
  commit of this pull request counted 11,714 and main 10,435. ROADMAP.md
  has the counts by chapter.
- **Mistakes planted on purpose.** 77 mistakes, one at a time, each in a
  copy of the tree. The first round had 66 and noticed 60. Two were
  behind a form that answers the same whether it stored or refused. One
  was in the string functions, for a string with unused room past its
  fill pointer. One was the class BIT-VECTOR's row. Two were where the
  host tests did not ask: TYPEP and TYPE-OF of an array that is not
  simple. Each has a check now. I planted eleven more for the code that
  came later, and one of those needed a new host check. All 77 are
  noticed.

## CONCATENATE, the integer functions, MACRO-FUNCTION and packages that use packages (decided for issues #331, #474, #412, #485, #486 and #328, 2026-12-12)

Six issues, each a gap in the language that the ANSI suite stops at.
Each has a version of its own, 0.0.146 to 0.0.151, and they are one
commit.

### CONCATENATE and MAP make any kind of sequence (#331, #474)

- **What changed.** `(concatenate 'list '(1) (vector 2))` is `(1 2)`. It
  was `(1 . #(2))`, because CONCATENATE handed its sequences to APPEND.
  It takes lists, strings, vectors and vectors of bits together now, and
  makes any of the four.
- **One function says what a type makes.** That is `%kind` in
  lisp/boot.lisp, which MAKE-SEQUENCE and MERGE asked already. MAP and
  CONCATENATE ask it now. So the four take the same types: LIST, NULL
  and CONS, the names of the vectors, the strings and the vectors of
  bits, and a list that begins with one of those names, such as
  `(vector * 3)` or `(string 2)`. `(vector character)` is a string for
  all four.
- **I took the first of #474's four ways.** The four refuse `(array t
  (*))`, `(simple-array character (*))`, a class and an `(or ...)`, all
  in the same words. The second way asks SUBTYPEP about a type that
  `%kind` does not know. SUBTYPEP is in lisp/clos.lisp, which loads
  after lisp/boot.lisp. #501 holds that way, with the 12 tests that
  need it.
- **A length in the type counts.** `(concatenate '(vector * 3) "ab")` is
  a TYPE-ERROR, and so is `(map '(vector * 2) #'identity '(1 2 3))`, as
  in SBCL. `%kind` holds the length against NULL and CONS too.
- **MAP asks before it calls.** `(map 'fixnum #'print '(1 2))` printed
  both elements and then refused the type. It refuses first now.
- **Strings stay quick.** When the type is STRING and every argument is
  a string, CONCATENATE calls `%string-append`, as before.
- **CONCATENATE moved** into the sequences part of lisp/boot.lisp. The
  host tests read that part and run it under SBCL, so chance now holds
  CONCATENATE against SBCL's own.

### EVERY, SOME, NOTANY and NOTEVERY (#328)

- EVERY and SOME take several sequences, of any kinds together, and stop
  at the end of the shortest. NOTANY and NOTEVERY are new.
- `%asked` in lisp/boot.lisp is the walk for all four. A call with one
  sequence is the common one, so `%asked` writes that walk out, once for
  a list and once for a vector or a string. Several sequences go through
  `%map`, which MAP uses.

### The integer functions (#412)

- **New.** REALP, RATIONALP, COMPLEXP, SIGNUM, GCD, LCM, INTEGER-LENGTH,
  LOGCOUNT, LOGBITP, LOGTEST, LOGANDC1, LOGANDC2, LOGORC1, LOGORC2,
  LOGNAND, LOGNOR, LOGEQV, BOOLE with its sixteen constants, NUMERATOR,
  DENOMINATOR and CONJUGATE.
- **All are Lisp**, in lisp/boot.lisp, on LOGAND, LOGIOR, LOGXOR, LOGNOT,
  ASH and REM. None needed C.
- **An integer has 63 bits and a sign that goes on.** `(logbitp 100 -1)`
  is T and `(logbitp 100 5)` is NIL, as for an integer of any length.
- **An answer past the 63 bits was an ARITHMETIC-ERROR**, until 0.0.158.
  SBCL answers 4611686018427387904 to `(gcd most-negative-fixnum)`, and
  a larger integer still to `(lcm most-positive-fixnum 2)`. ClaraOS had
  no such integers, and refused both as it refused `(abs
  most-negative-fixnum)`. It answers all three as SBCL does now
  ("Integers of any length", below), with Euclid's way and
  INTEGER-LENGTH in C.
- **BOOLE's constants are SBCL's numbers**, 0 for BOOLE-CLR to 15 for
  BOOLE-ORC2. The standard leaves the numbers open. A number that names
  none of the sixteen is a TYPE-ERROR.
- **Until there are complex numbers** (#437), COMPLEXP is false of
  everything and CONJUGATE gives its number back, as #412 asked. They
  came with 0.0.160: COMPLEXP is a primitive since, and CONJUGATE turns
  the sign of an imaginary part.
  RATIONALP, NUMERATOR and DENOMINATOR answered for an integer alone
  until the ratios of 0.0.159, and are primitives since.
- **GCD found a bug that was there.** `(rem most-negative-fixnum -1)`
  was an ARITHMETIC-ERROR, and is 0 in SBCL. GCD stepped around it.
  #499 had the bug, and 0.0.158 closed it.

### MACRO-FUNCTION (#485)

- **What a macro is here.** A macro is an object of its own kind,
  `LISP_MACRO`. It holds a lambda list with a body, which the evaluator
  walks, or a function of the whole form, which the compiler made.
  Neither is a function of a form and an environment, which is what
  MACRO-FUNCTION has to give.
- **MACRO-FUNCTION makes that function.** For a macro of DEFMACRO's it
  gives a new closure that takes a form and an environment and calls the
  macro. It is new at every call, so two calls for one macro are not EQ.
  The standard does not ask that they be, and no test of the suite does.
- **Why it keeps none.** I first kept the closure on the symbol's
  property list. The kernel's self-test then left nine closures that the
  evaluator walks in a world that must hold none, and the kernel
  stopped, as it should.
- **SETF of MACRO-FUNCTION** stores the function itself as the macro's
  code. `expand` in eval.c calls such a macro with the form and NIL, and
  MACRO-FUNCTION gives that same function back. The macro's environment
  slot holds T to tell the two kinds of code apart.
- **The other way** makes every compiled macro a function of a form and
  an environment, and MACRO-FUNCTION returns it as it is. That changes
  what the compiler makes of DEFMACRO and MACROLET, the machine in
  vm.c, and the format of a saved world. I did not take it: it is a
  larger change than #485 asks for, and `&environment` (#438) is where
  it belongs. 0.0.156 took it ("Environments and special declarations",
  below).
- **The environment is read and not used**, until #438 (0.0.156).

### Nine standard macros are special operators here (#485)

- DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER, DEFCONSTANT, LAMBDA,
  MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and HANDLER-CASE are special
  operators in ClaraOS. The standard calls them macros, and says that a
  macro may be a special operator as long as it has a macro definition
  too.
- **Each has one now.** `(macroexpand-1 '(lambda (x) x))` is `(FUNCTION
  (LAMBDA (X) X))`, as in SBCL. A form of the other eight expands to the
  same form under a second name: `(defun f ())` to `(common-lisp::%defun
  f ())`.
- **The second name is a special operator of its own**, a row in
  `specials[]` of eval.c that runs the same C function. My first try
  gave the second name the first name's function object, and
  MACROEXPAND expanded `(%defun ...)` into itself for ever.
- **The compiler knows the second names** too: lisp/compiler.lisp adds
  them to `*special-forms*` when the kernel has them. Under SBCL it
  finds none, and adds none.
- **MACROEXPAND-1 changed.** It answered `(DEFUN F ()) NIL` for such a
  form, and answers `(COMMON-LISP::%DEFUN F ()) T` now. A program that
  walks code sees a name that it does not know. The other way gives the
  nine no macro function: then the suite's tests of them stop, and
  MACROEXPAND-1 stays as it was.

### Packages that use packages (#486)

- **New.** USE-PACKAGE, UNUSE-PACKAGE and PACKAGE-USE-LIST, in C beside
  PACKAGE-USED-BY-LIST. PACKAGE-ERROR is a condition now, with
  PACKAGE-ERROR-PACKAGE.
- **USE-PACKAGE refuses a name that would mean two symbols.** It looks
  at every external symbol of the package to be used. When the using
  package finds another symbol by that name, USE-PACKAGE signals a
  PACKAGE-ERROR and does not use the package.
- **It offers no restart.** SBCL offers to take either symbol. That
  needs SHADOWING-IMPORT and UNINTERN, which came with 0.0.167 (#498).
  The restart is #532.
- **A list is used one package at a time.** The ones before a package
  that is refused stay used. SBCL looks at the whole list first.
- **The package KEYWORD is refused** as a package to use, with a
  PACKAGE-ERROR. SBCL signals a plain error there.
- **Three older refusals are PACKAGE-ERRORs now**: a name that finds no
  package, deleting a package that another one uses, and the new
  conflict. They were plain errors. The suite's tests handle
  PACKAGE-ERROR by name.

### What I left

- BYTE, LDB, DPB, LDB-TEST, MASK-FIELD, DEPOSIT-FIELD, BYTE-SIZE and
  BYTE-POSITION were #497, which 0.0.173 closed. 80 tests stopped at
  one of them.
- IMPORT, SHADOW, UNINTERN, UNEXPORT, SHADOWING-IMPORT, RENAME-PACKAGE,
  PACKAGE-NICKNAMES, PACKAGE-SHADOWING-SYMBOLS, FIND-ALL-SYMBOLS,
  DO-EXTERNAL-SYMBOLS, DO-ALL-SYMBOLS and WITH-PACKAGE-ITERATOR were
  #498, which 0.0.167 closed. 166 tests stopped at one of them.
- SPECIAL-OPERATOR-P is not there (#500, there since 0.0.199).
- `&environment` (#438): 308 tests stop there, more than at anything
  else but the readtable.

### How I checked it

- **Against SBCL, by transcript.** tools/language.txt has 11 entries
  more. SBCL 2.6.10 on the Mac, SBCL 2.6.0 in CI's container and a
  kernel answer each of them the same.
- **Against SBCL, by chance.** The host tests call 45 sequence
  functions 30,000 times with arguments that chance makes, in SBCL's
  version and in lisp/boot.lisp's, and hold the answers together.
  CONCATENATE, NOTANY and NOTEVERY are among the 45 now, EVERY and SOME
  get one to three sequences, and MAP gets types of bits and types with
  a length.
- **The kernel's self-test** has eight texts more for the evaluator and
  one for the compiler, which compiles a form of each second name.
- **The ANSI suite.** 14,876 of its 21,953 tests pass, where main
  counts 14,121. None that passed stopped passing.
- **Mistakes planted on purpose.** 38 mistakes, one at a time, each in a
  copy of the tree. The checks noticed 36. The other two hid behind a
  self-test text that answered the same either way. One was a refusal
  that C makes too, in other words. The other was the package KEYWORD,
  which a package that uses COMMON-LISP refuses anyway, for a name that
  would mean two symbols. The text asks for the words now and uses an
  empty package, and all 38 are noticed.

## Streams that give characters and forms, and the seven stream variables (decided for issues #390 and #389, 2026-12-12)

Two issues, with a version each, 0.0.152 and 0.0.153, in one commit. A
stream gave lines and nothing smaller. It gives characters and forms
now. `*QUERY-IO*` was the terminal's stream itself. `*TERMINAL-IO*` is
that now, and four variables lead to it.

### A stream's text (#390)

- **One text for every way of reading.** A stream that is read has a
  text, a place in it and an end: `text`, `at` and `end` of `%STREAM`
  (lisp/boot.lisp). READ-CHAR, PEEK-CHAR, UNREAD-CHAR, READ-LINE and
  READ all move `at`. So a program reads a form, a character and a line
  from one stream in any order.
- **A string stream's text is its string.** A simple string is not
  copied. A string with a fill pointer is, because the stream reads it
  with CHAR up to an end of its own.
- **A stream that gives lines fills the text a line at a time.** The
  console, a terminal window and a connection give lines
  (`clara:make-stream`). When a reader of characters has used the text
  up, `%more` asks for the next line and puts it there with its newline.
  READ-LINE with nothing left asks for the line itself, as before, so a
  line costs what it cost.
- **READ hands the reader a part of the text.** The reader is in C
  (`%READ-FROM-STRING`) and turns its whole string into UTF-8 at every
  call. A long file that is read form by form would be turned once for
  each form. So `%read` hands over 512 characters and on to the end of
  their line. When the form goes on behind the part, the part doubles.
- **A sixth argument says "the text stops short".** With it,
  `%READ-FROM-STRING` gives NIL and that argument where it signaled
  END-OF-FILE in the middle of a form. `%read` then takes a longer part,
  or asks the stream for its next line. A stream that has no more is at
  its end in the middle of a form, which is END-OF-FILE whatever
  `eof-error-p` says, as in SBCL.
- **Nothing is evaluated twice.** The reader evaluates a form after `#.`
  only when the whole form is there (kernel/lisp/read.c), so a part that
  stops short has run nothing.
- **A form that cannot be read is passed over.** READ signals the
  reader's error with the stream behind that form: `%pass-over` reads it
  once more under `*READ-SUPPRESS*`, and passes one character where that
  fails too. So the next READ does not meet the same error, and a loop
  that reads to the end of a stream comes to the end. SBCL stops where
  the error is and reads on inside the broken form.
- **READ takes the blank behind a form**, one character, as SBCL's does.
  READ-PRESERVING-WHITESPACE leaves it.
- **A READER-ERROR counts its line and column from where its form
  began**, not from the beginning of the stream.
- **WITH-INPUT-FROM-STRING evaluates `:start` and `:end` in the order
  written.** SBCL evaluates `:start` first. The string and the options
  are evaluated outside the reach of the body's declarations.
- **LISTEN and READ-CHAR-NO-HANG answer from the text.** They do not ask
  for a line, so they never wait. A key that is pressed and is no line
  yet is unknown to them: the console hands over whole lines.
- **CLEAR-INPUT forgets the rest of a line that was typed**, and leaves
  the characters of a string.

### The prompt forgets what a form left (#390)

- **The choice.** `(read-char)` at the prompt takes a line, uses one
  character and leaves the rest in the stream. SBCL's REPL reads its
  next form from that rest. Here the listener calls CLEAR-INPUT before
  it reads a line, and so do the debugger and `%ask`. The rest is
  forgotten.
- **Why.** The listener reads lines and makes forms of them itself
  (`clara:read-typed`), so that a window colours and edits what is
  typed. A rest that came to the listener as a line would run as a form
  that nobody typed as one, and a question would take text that was
  typed before it for its answer.
- **A form that reads takes the next line.** What stands behind it on
  its own line is the listener's next form: the listener had the whole
  line before the form ran.

### Streams that stand for others (#389)

- **`kind` and `of`.** A `%STREAM` has a kind: STRING-STREAM,
  FILE-STREAM, SYNONYM-STREAM, TWO-WAY-STREAM, BROADCAST-STREAM, or NIL
  for a stream of the system's own, such as the console's. `of` holds
  what a stream stands for: a symbol, a pair of streams, or a list of
  streams.
- **Every function finds the last stream first.** `%output` and `%input`
  follow synonym and two-way streams to the stream that writes or reads
  (`%leads-to`). After 64 steps that is an error, so a synonym of itself
  does not hang the machine. Whether a line has begun (`fresh`) is kept
  on that last stream, so FRESH-LINE is right through any number of
  synonyms.
- **A stream that needs no step pays none.** `%output` and `%input`
  first ask whether the stream writes or reads by itself, which is one
  test for the console and for a string.
- **A broadcast stream is a stream with a function** that writes to each
  of its streams. With none it swallows the text.
- **Not here then:** concatenated and echo streams, which were #503
  and came with 0.0.172.

### The seven variables (#389)

- **`*TERMINAL-IO*` holds the terminal's stream.** `clara.console:start`
  sets it and a REPL window binds it, where they set and bound
  `*QUERY-IO*` before. Until the console starts, it is a two-way stream
  of the first `*STANDARD-INPUT*` and `*STANDARD-OUTPUT*`.
- **`*QUERY-IO*`, `*DEBUG-IO*`, `*ERROR-OUTPUT*` and `*TRACE-OUTPUT*`
  are synonym streams for it**, as in SBCL. A program that binds one of
  them changes that one alone.
- **`*STANDARD-INPUT*` and `*STANDARD-OUTPUT*` stay the streams
  themselves.** SBCL has synonym streams there too. Here every FORMAT
  and every line of the prompt goes through them, and a synonym would
  cost each a step. `(eq *terminal-io* *standard-output*)` is T at a
  prompt, where SBCL says NIL. Nothing should lean on that.
- **Who writes where.** WARN writes to `*ERROR-OUTPUT*`. The debugger,
  and `%give-up` where no debugger stops, use `*DEBUG-IO*`. TIME writes
  to `*TRACE-OUTPUT*`. A thread that fails says so on `*ERROR-OUTPUT*`.
  So a form that binds `*STANDARD-OUTPUT*` to a string gets its own text
  in the string and no warning.
- **T names `*TERMINAL-IO*`, and NIL the standard stream.** That is the
  standard's rule for a stream designator. T named `*STANDARD-OUTPUT*`
  before. FORMAT keeps its own rule, which is the standard's too: T is
  `*STANDARD-OUTPUT*` and NIL a string.

### What a stream is to the rest of the language

- **STREAM-ERROR keeps its stream** (STREAM-ERROR-STREAM). An
  END-OF-FILE that Lisp makes says "nothing is left to read from the
  stream".
- **So does a condition of the reader.** READ names its stream to
  `%READ-FROM-STRING` in a seventh argument, and the READER-ERROR or
  END-OF-FILE keeps it. READ-FROM-STRING has no stream. Its condition
  keeps the string and how far the reader came, and STREAM-ERROR-STREAM
  makes a stream of the rest of that string for the first who asks, the
  same one for whoever asks again. SBCL has a stream for the string from
  the start. The ANSI suite asks every such condition for its stream.
- **The printer writes `#<KIND {address}>`.** It wrote the structure,
  `#S(COMMON-LISP::%STREAM ...)`, with the stream's functions and all
  its text. kernel/lisp/print.c knows the structure by its name and its
  eleven slots, and reads the ninth and the tenth. The two change
  together. No object changed in memory, so `FORMAT` in image.c stays.
- **The five kinds are classes below STREAM** (lisp/clos.lisp). CLASS-OF
  gives the class of the kind, so TYPEP, SUBTYPEP and a method know
  them.
- **A TYPE-ERROR for the wrong direction** carries `(and stream
  (satisfies input-stream-p))`, or the same with OUTPUT-STREAM-P.
- **A closed stream.** Writing to one is an error. Reading from a closed
  string or file stream finds its end, as it did. The standard leaves
  that undefined, and SBCL signals an error. A closed stream that stood
  for others refuses both.
- **WITH-OUTPUT-TO-STRING writes to a string of the program's** when one
  stands behind the variable. That string has a fill pointer.
  WRITE-STRING and WRITE-LINE take `:start` and `:end`.

### What the GC stress boot pays

- **The texts about streams are in the compiler's table.** The self-test
  has two tables (kernel/lisp/lisp.c). The evaluator runs `evaluations`
  in a world that has lisp/boot.lisp alone, and compiled code runs them
  again. `compilations` waits for the compiler. In the boot that
  collects at every safe point, a text of the first table costs a
  collection for every call in the evaluator's pass. The two passes for
  compiled code stop at 200 and at 50 collections a text, and a text of
  the second table runs in those alone.
- **Why.** With all of the streams' texts in the first table, the
  evaluator's pass made 113,453 collections, where 0.0.151 makes 100,025
  and main 94,801. The sanitized kernel's stress boot took 2,411 s of
  its 2,700 on CI with 0.0.151. It would not have fit.
- **What moved.** Eleven of the thirteen new texts, and four texts of
  0.0.146 to 0.0.151: EVERY and SOME, CONCATENATE, BOOLE, and GCD. All
  of them call functions of lisp/boot.lisp and ask nothing of the
  evaluator that its other texts do not ask. The texts of 0.0.146 to
  0.0.151 about MACRO-FUNCTION and the packages stay: C answers those.
- **What stays for the evaluator.** Two small texts: T and a synonym
  stream as places to write to, and a string read by characters and
  forms. The warning's text asks about `*ERROR-OUTPUT*` alone.
- **Four functions lost a call.** FORMAT called `eq` to tell T from NIL
  for every string that it made, which was 600 collections in one text.
  It asks with `if` now, and so do `%output` and `%input`. WRITE-STRING
  tells a whole string from a part without a call.
- **What I could not move.** The cost of that boot is the collections
  times the heap that lisp/boot.lisp leaves, since every collection goes
  through all of it. The heap grows with every definition in the file:
  849 KiB on main, 903 with 0.0.151, 966 now. The pass makes 97,046
  collections now, 2% more than main's, in a heap that is 14% larger.
- **The limit is Julio's.** He chose more time over a cheaper boot once
  ("Twenty-five minutes for the boot that collects at every safe point"
  above). The sanitized kernel's boot is where the choice comes up
  again. The ways I see: more time for that boot and its job; or new
  parts of the language in a file that loads after the compiler, as
  lisp/format.lisp and lisp/loop.lisp do, so that the evaluator's world
  stays as small as it is.

### What I left

- Concatenated and echo streams were #503, which 0.0.172 closed.
- READ-SEQUENCE and WRITE-SEQUENCE were #504, which 0.0.171 closed.
- FILE-POSITION, FILE-LENGTH and FILE-STRING-LENGTH, READ-BYTE and
  WRITE-BYTE, STREAM-EXTERNAL-FORMAT, and a file that is opened for
  bytes were #505, which 0.0.178 closed.
- READ-DELIMITED-LIST belongs to the readtable (#460).
- `(declare (special ...))`, which the evaluator refuses (#463). 11
  tests of the suite's chapter on streams stop there.
- A condition that LOAD's reader makes is a plain ERROR, and has no
  stream.

### How I checked it

- **Against SBCL, by transcript.** tools/language.txt has 21 entries
  more. SBCL 2.6.10 on the Mac, SBCL 2.6.0 in CI's container and a
  kernel answer each of them the same.
- **The host tests** run the listener and the debugger under SBCL with
  forms that read: `(read-char)`, `(read)` and `(read-line)` at the
  prompt, and a restart that asks. They hold the stream of
  lisp/host/clara.lisp, which stands in for a terminal's there, to the
  same answers. Under `sbcl --script`, `*DEBUG-IO*` is SBCL's own stream
  of standard input and standard error, so those tests bind it.
- **The kernel's self-test** has thirteen texts more, two for the
  evaluator and eleven in the compiler's table. They read a stream of
  lines by characters, forms and lines, pass over forms that cannot be
  read, read 40 forms in parts, and ask a question with typed-ahead text
  in the stream.
- **A session at a kernel.** The manual's new section is typed at one by
  `make test`, with a line typed in answer to `(list (read)
  (read-line))`.
- **The ANSI suite.** 15,236 of its 21,953 tests pass, where the commit
  before counts 14,876. None that passed stopped passing.
- **Mistakes planted on purpose.** 60, one at a time, each in a copy of
  the tree. The checks noticed 58. Two passed: a part of READ that did
  not grow, and a question that kept what was typed ahead of it. A list
  of 300 lines and an `n` typed ahead of an answer notice them now, and
  all 60 are noticed.

## Readtables: the object first, and the case of a name's letters (decided for issue #460, 2026-12-13)

Issue #460 offers two ways: a table that the reader asks at every
character, or the object first, with every character as it is today.
This is the second.

### What a readtable is

- **A structure with one slot**, which holds `:UPCASE`, `:DOWNCASE`,
  `:PRESERVE` or `:INVERT` (lisp/boot.lisp, "Readtables"). read.c and
  print.c know it by its name and that slot, so the three change
  together. No object changed in memory, so `FORMAT` in image.c stays.
- **Two readtables are there when the system starts.** `*READTABLE*`
  holds one that a program may change. The standard readtable is
  another: `(copy-readtable nil)` copies it, and
  WITH-STANDARD-IO-SYNTAX binds it.
- **Nothing changes the standard readtable.** The SETF of
  READTABLE-CASE refuses it, and so does COPY-READTABLE when it is the
  second argument. The standard leaves that undefined. SBCL refuses it
  too.
- **Its class is a structure's**, as HASH-TABLE's is here, so `(typep
  table 'structure-object)` is T. SBCL says the same.
- **The printer writes `#<READTABLE {address}>`.**

### Who asks for the case

- **The reader, once for each form.** `lisp_read` asks `*READTABLE*` as
  it begins a form (`lisp_letters`, read.c). A form that changes the
  case changes it for the forms after it, and not for itself. SBCL asks
  at every name: after a `#.` that changes the case, it reads the rest
  of the same form by the new one.
- **A token keeps how its letters were written.** `read_token` makes
  capitals as before, which is what a number is read by under any
  readtable. It notes each letter that nothing escaped, and its case,
  in two rows of bits. A symbol's name gets its letters as the readtable
  wants them just before the symbol is made (`letters_as_asked`). A
  number, a character after `#\` and the digits after `#x` do not ask.
- **The whole token is one name for `:INVERT`**, the package before a
  colon too, as the standard says. `cl:car` reads as `CL:CAR` there.
  Under `:PRESERVE` it names a package `cl`, which is not there.
- **The printer, once for each object that it writes**, and only when
  it comes to a name (`print_name`). It writes a name so that the
  readtable in `*READTABLE*` reads the same name back (CLHS
  22.1.3.3.2): bars around a name with letters that the reader would
  change; capitals for small letters under `:DOWNCASE`; and every
  letter of a name of one case turned around under `:INVERT`.
- **`*PRINT-CASE*` came one version later**, in 0.0.155. It has its
  say where the readtable makes one case of both ("The printer's
  variables and `*READ-BASE*`" below).
- **Every name that is written hears the readtable**: the type in
  `#<BROADCAST-STREAM {...}>`, a slot in `#S(...)`, a symbol in an
  error's message. Under `:INVERT` a missing function is `zzz`. SBCL
  does the same.

### What reads through a readtable

- **LOAD binds `*READTABLE*`**, in C beside `*PACKAGE*`
  (`lisp_load_text`), once the variable has a value. A file that sets
  it to a readtable of its own is read by that one, and nothing after
  the file is. A file that changes the readtable it was given changes
  it for everyone, as in any Common Lisp.
- **The prompt reads by `*READTABLE*`** like everything else. After
  `(setf (readtable-case *readtable*) :preserve)` at a prompt, the next
  form has to be typed in capitals. `*READ-SUPPRESS*` is not asked at
  the prompt, because nothing could be typed to set it back. Here
  something can.
- **The system's own files are read by it too.** A window that loads a
  file while `*READTABLE*` says `:PRESERVE` reads `defun` as a name in
  small letters, and fails. I left that as the standard has it. The
  other way binds the standard readtable around every text that the
  system reads for itself.

### READ-DELIMITED-LIST

- **It is Lisp, on top of PEEK-CHAR and READ.** It looks for the
  character where a form could begin. A character that does not end a
  name, as `]` does not, has to stand after a blank: `3]` is one name.
  The standard says the same, and tells a program to make such a
  character a macro character, which cannot be done here yet. Since
  0.0.215 it can (#507).
- **A comment before the character is passed over**, of a line or
  between `#|` and `|#`. READ would pass over the comment and take the
  character for the start of a name.

### What I left

- SET-MACRO-CHARACTER, GET-MACRO-CHARACTER, the three functions for what
  a `#` begins, and SET-SYNTAX-FROM-CHAR (#507). They need the first way
  of #460: a reader that asks a table at every character. Settled in
  0.0.215: the section "Macro characters" below.
- `*PRINT-CASE*` and the other variables of the printer (#468), which
  the next section brings.

### How I checked it

- **Against SBCL, by transcript.** tools/language.txt has 14 entries
  more. SBCL 2.6.10 on the Mac, SBCL 2.6.0 in CI's container and a
  kernel answer each of them the same.
- **The kernel's self-test** has three texts more, all in the
  compiler's table: five spellings of a name under the four cases, what
  the printer writes under each and that it reads back, and the object
  with its refusals, LOAD's binding and READ-DELIMITED-LIST. The
  transcript has the nine spellings of the ANSI suite's own table.
- **A session at a kernel.** The manual's new session is typed at one
  by `make test`.
- **The ANSI suite.** 15,340 of its 21,953 tests pass in CI's container,
  where 0.0.153 passes 15,236: 104 more, and none that passed stopped
  passing.
- **Mistakes planted on purpose.** I planted 26, one at a time, each in
  a copy of the tree. The self-test noticed 23 and the transcript one.
  Two passed: a `(copy-readtable nil)` that copied the current
  readtable, and a `*READTABLE*` that was the standard readtable itself.
  The self-test's third text asks for both now, and notices all 26.

## Seventy-five minutes for the sanitized boot that collects at every safe point (decided for issue #506, 2026-12-13)

- **What happened.** The kernel that checks itself gave that boot 900 s
  three times over, 2,700 s (`TIMEOUT` in its line of the Makefile, and
  `PATIENCE`). On a slow runner the boot took 2,126 s on main at
  0.0.145 and 2,411 s at 0.0.151. On a fast one the same trees take
  half of that: 1,232 s, and 909 s at 0.0.154.
- **Why it grows.** The boot's first pass collects at every call of the
  evaluator's self-test, and every collection goes through the heap
  that lisp/boot.lisp leaves. Both grow with the language. By
  collections and heap, 0.0.154 costs the boot 5% more than 0.0.151:
  about 2,530 s on a slow runner.
- **Julio chose more time**, as for the other kernel in #359, over a
  smaller world for the evaluator. The line has `TIMEOUT=1500` for both
  kernels now. Three times over that is 4,500 s, seventy-five minutes.
- **The job has ninety minutes**, for sixty
  (.github/workflows/sanitizers.yml). Its other steps take three to
  five minutes, so a boot that stands still ends with its own report
  after eighty, and not as `cancel`.
- **What it costs.** A boot that hangs takes seventy-five minutes to
  say so, where it took forty-five.
- **Not built.** Parts of the language that load after the compiler, as
  lisp/format.lisp and lisp/loop.lisp do, so that the evaluator's world
  stops growing. Lighter texts: two of them make 19% of that pass on
  main. #506 has both.

## The printer's variables and `*READ-BASE*` (decided for issues #468, #301 and #203, 2026-12-13)

Issue #468 offers three ways: each variable comes with the code that
reads it; all of them are defined first and read later; or
`*PRINT-READABLY*` comes first and alone. This is the first way, for
ten of the seventeen variables that were missing.

### Which variables are here

- **Ten are new.** The printer asks `*PRINT-ESCAPE*`,
  `*PRINT-READABLY*`, `*PRINT-BASE*`, `*PRINT-RADIX*`, `*PRINT-CASE*`,
  `*PRINT-GENSYM*`, `*PRINT-ARRAY*`, `*PRINT-LEVEL*` and
  `*PRINT-LENGTH*`. The reader asks `*READ-BASE*`.
- **Seven are not defined.** (`*PRINT-CIRCLE*` is there since 0.0.229.)
  A program that asks for one hears that it
  has no value: `*PRINT-CIRCLE*` (#439), `*READ-DEFAULT-FLOAT-FORMAT*`
  (#408), and the pretty printer's `*PRINT-PRETTY*`, `*PRINT-LINES*`,
  `*PRINT-MISER-WIDTH*`, `*PRINT-RIGHT-MARGIN*` and
  `*PRINT-PPRINT-DISPATCH*` (#201). Nothing would read them, and a
  variable that nothing reads is not defined here (#395). The pretty
  printer's five came with it in 0.0.180 ("The pretty printer", below),
  and WITH-STANDARD-IO-SYNTAX binds nineteen since, and twenty since
  0.0.229.
- **WITH-STANDARD-IO-SYNTAX binds fourteen** of the standard's
  twenty-one. `*PRINT-READABLY*` is T inside it, as the standard says.
  `(with-standard-io-syntax (prin1-to-string #'car))` gave `"#<FUNCTION
  CAR>"` and signals PRINT-NOT-READABLE now.

### Who asks the variables

- **The caller of the printer asks once for each piece of writing**
  (`lisp_print_how`, print.c). The printer goes through an object up to
  three times, and Lisp runs in between. All three rounds go by the same
  answers (`struct lisp_print_how`, lisp.h).
- **The substrate's own words ask no variable.** `lisp_print`,
  `lisp_princ`, an error that C words and the self-test write as the
  standard's values say (`lisp_print_plainly`).
- **PRIN1 turns escape on. PRINC turns escape and readably off.** Both
  are in C, since every FORMAT uses them. WRITE and `~W` take all nine
  as they are.
- **The reader asks `*READ-BASE*` at the start of every form**
  (`read_base`, read.c), where it asks the readtable. Digits of the base
  make an integer before the reader looks for a float: `1E2` is 482 in
  base sixteen. A number with a point is in base ten.

### A wrong value

- **A variable takes any value, and the printer counts a wrong one as
  the standard's.** After `(setq *print-base* 40)` it writes integers in
  tens. The printer tells every error. One that refused its own
  variables could not print the answer to the form that puts them right.
  SBCL refuses the binding instead.
- **The reader counts a wrong `*READ-BASE*` as ten**, for the same
  reason: the prompt has to read the form that puts it right.
- **WRITE and WRITE-TO-STRING refuse a wrong keyword value** with a
  TYPE-ERROR that names the type: `(INTEGER 2 36)`, `(MEMBER :UPCASE
  :DOWNCASE :CAPITALIZE)` or `(OR NULL (INTEGER 0))`. The call names the
  value itself, so the mistake is the call's. A value that the variable
  holds already passes, so a call without the keyword never fails for
  the variable.
- **Five keywords take NIL and nothing else**: `:PRETTY`, `:LINES`,
  `:MISER-WIDTH`, `:RIGHT-MARGIN` and `:CIRCLE`. NIL is how this printer
  writes. Any other value asks for a pretty printer or for
  `*PRINT-CIRCLE*`, and silence would print something else than the call
  asked for. (Since 0.0.229 `:CIRCLE` is `*PRINT-CIRCLE*`, and any
  value is taken.) `:PPRINT-DISPATCH` is no keyword here: its value is a table
  of the pretty printer's, and there is none to give. Since 0.0.180 only
  `:CIRCLE` is such a keyword: the other four and `:PPRINT-DISPATCH`
  bind the pretty printer's variables ("The pretty printer", below).

### `*PRINT-READABLY*`

- **It counts as escape, gensym and array on, and as no level and no
  length.** The four variables keep their values: a method of
  PRINT-OBJECT sees `*PRINT-GENSYM*` as the program set it. SBCL does
  the same.
- **The printer notes the first object that has no text which reads
  back**, and its caller signals PRINT-NOT-READABLE with it
  (`not_readable`, builtin.c). Such an object is a function, a package,
  a stream, a hash table, a readtable, a restart, a condition, a thread,
  a lock, an event, a list or a structure that lies deeper than the
  printer goes, or the three dots after 65,536 objects.
- **The printer refuses a text before it writes any of it.** Everything
  that prints makes a string first. SBCL writes the part before the
  object and then signals.
- **PRINC and `~A` turn it off**, as the standard says of them. `~A`
  writes an error's message, so the message never fails for the
  variable.
- **PRINT-UNREADABLE-OBJECT signals too.** That refuses an instance: the
  method for STANDARD-OBJECT calls it (lisp/clos.lisp).
- **Two texts differ from SBCL's.** The printer refuses a hash table,
  where SBCL writes `#.(MAKE-HASH-TABLE)`. It writes the character
  `#\3`, where SBCL writes `#\DIGIT_THREE`.

### What a method of PRINT-OBJECT sees (#301)

- **The nine, bound to how the printer wrote at that object**
  (`ask_for_texts`, builtin.c). The printer notes escape, readably,
  base, radix and the depth with each object that it leaves to Lisp
  (`LISP_FOUND_...`, lisp.h). So `~A` of a list of instances calls each
  method with `*PRINT-ESCAPE*` NIL, and `~X` calls it with
  `*PRINT-BASE*` 16.
- **`*PRINT-LEVEL*` holds the levels that are left below the object.** A
  list that the method writes stops at the depth where the printer would
  stop. The text is SBCL's. The variable's value is not: SBCL keeps the
  value and counts the depth elsewhere.
- **CALL-NEXT-METHOD gives what the printer would write**, by the same
  variables (`plain-text`, lisp/clos.lisp). A condition's method that
  hands on gets the condition's words under `~A`, and its type with them
  under `~S`. That closes #301.
- **The words of a class, a generic function, a method and a slot follow
  `*PRINT-CASE*`**, like the printer's own words in C:
  `#<standard-generic-function who (2)>` under `:DOWNCASE`. Their
  methods write each word as `~A` writes a symbol.

### FORMAT (#203)

- **`~S` turns escape on. `~A` turns escape and readably off. `~D` also
  writes in base ten without a radix.** The three are in C (`format`,
  builtin.c).
- **`~B`, `~O`, `~X` and `~nR` bind `*PRINT-BASE*` and write as `~A`
  does**, also what is no integer: `(format nil "~X" '(255 ten))` is
  `"(FF TEN)"` (`in-radix`, lisp/format.lisp). That closes #203.
- **`~W` writes by the variables as they are**, as WRITE does.
- **`~F`, `~E`, `~G` and `~$` bind base ten** around the integers that
  they write.

### Names, bars and words

- **A name that could be a number gets bars** when it could be one in
  base ten or in `*PRINT-BASE*`: `|FACE|` under base 16 (CLHS 22.1.3.3).
  SBCL looks at the base that it writes in only. Under base 2 it writes
  the symbols `|7|` and `|1.5|` without bars, and a reader in base ten
  takes them for numbers.
- **One letter after digits makes a name that could be a number, also
  after a digit that is a letter**: `|AG|` and `|DEEP|` under base 16.
  SBCL goes by how many such digits come before the letter. It writes
  `AG` and `DEEP` without bars, after one and after three, and `|AAG|`
  and `|BEG|` with them, after two. In base ten the two agree on every
  name of up to four characters that I tried.
- **`*PRINT-CASE*` has its say where the readtable makes one case of
  both.** Under `:UPCASE` it says how the printer writes a capital.
  Under `:DOWNCASE` it says how the printer writes a small letter. Under
  `:PRESERVE` and `:INVERT` it has no say. SBCL does the same.
- **The printer's own words follow it**: `#<function car>`, `#<package
  "COMMON-LISP">` and `#<hash-table ...>` under `:DOWNCASE`, as in SBCL.
  The name of a character does not, and neither do the digits above
  nine: `#\Space`, `FF`.

### Levels, lengths and arrays

- **`*PRINT-LEVEL*` and `*PRINT-LENGTH*` count lists, vectors, arrays
  and structures written as `#S(`.** The printer writes a string and a
  vector of bits whole.
- **An array below the last level is `#`**, as the standard says. SBCL
  writes `#2A#`.
- **With `*PRINT-ARRAY*` NIL an array is `#<` and the type that TYPE-OF
  gives it**, then its address: `#<(SIMPLE-VECTOR 2) {...}>`, as in
  SBCL. The printer still writes a string as a string.
- **A structure that lies 64 deep is `#`**, like a list (`LISP_DEPTH`).
  The printer counted lists and vectors and no structures: printing a
  structure that held itself overflowed the kernel's stack, on main too
  (#508). The structure of #508, with its one slot, is 961 characters
  now, and `*PRINT-READABLY*` refuses it.

### What keeps the standard's values

- **The words of a condition.** The system makes them when it makes the
  condition, by the standard's values of the nine (`%plainly`,
  lisp/boot.lisp; `condition_of`, builtin.c). Somebody reads them later:
  at a prompt, in a log, in another thread. SBCL makes them when it
  prints the condition, by the values of that moment.
- **The debugger's own lines** (`plainly`, lisp/listener.lisp): its
  first lines, the restarts and the calls. A program that fails under
  `*PRINT-READABLY*` or under `*PRINT-LEVEL*` 0 still gets a debugger
  that you can read. A form that you type there prints by the variables.
- **The texts that the system keeps and compares** (lisp/system.lisp).
  `standard-text` makes the key of a saved definition and a package's
  name in the loader. `as-text` writes a variable's value into the
  account for the next system, and `read-carried` reads it there. All
  three work inside WITH-STANDARD-IO-SYNTAX. `as-text` turns
  `*PRINT-READABLY*` off, because it tests for itself that the text
  reads back.
- **The name of a SETF function** (`maker-form`, lisp/clos.lisp). It is
  made of the symbol's name, and not by FORMAT.

### What I left as the standard has it

- **A `setq` at a prompt sets a variable for every thread.** A REPL
  window binds `*PACKAGE*` and the streams, and no variable of the
  printer or the reader.
- **LOAD binds `*READTABLE*` and `*PACKAGE*`, and not `*READ-BASE*`.** A
  file that is loaded while `*READ-BASE*` is 8 has its `10` read as 8.
  SBCL does the same.
- **The system's own loads go by the prompt's variables** (#510).
  `loaded-function` (lisp/windows.lisp) loads an application's file with
  LOAD. After `(setq *read-base* 8)` at a prompt, Jaid fails to start:
  its `48` is no number then. The first way of #510 binds base ten and a
  copy of the standard readtable there. That is done in 0.0.263.
- **The system writes a definition down as you typed it** (#509). One
  that you type while `*READ-BASE*` is 8 answers 8 for its `10` in this
  world and 10 after a restart. defined.lisp says the package of a form
  and nothing of the base or the case.
- **Why I left them.** Each is a choice about what a prompt's `setq`
  means, with more than one good answer. #509 and #510 have the ways.
  Since 0.0.262 and 0.0.263 the system reads its own files with the
  standard reader ("A definition from a prompt with another reader",
  below).

### How I checked it

- **Against SBCL, by transcript.** tools/language.txt has 20 entries
  more. SBCL 2.6.10 on the Mac, SBCL 2.6.0 in CI's container and a
  kernel answer each of them the same.
- **The kernel's self-test** has sixteen texts more, all in the
  compiler's table. They hold what SBCL answers otherwise: a wrong value
  in a variable, the bars under base 2, an array at the last level, the
  words of a condition, the seven variables that are not defined, and a
  structure that holds itself.
- **Sessions at a kernel.** `make test` types the manual's new session
  at one. tools/session.txt enters the debugger while `*PRINT-READABLY*`
  is true and the base is 16: the debugger names its thread all the
  same, and prints a value that is typed there in sixteens.
  tools/objects.txt has an entry for the words of a generic function
  under `:DOWNCASE`.
- **The host tests** hold the debugger's lines, the keys of saved
  definitions, the account and the loader's package name under variables
  that are set otherwise. They make 134,353 checks under SBCL 2.6.10 and
  134,345 under SBCL 2.6.0 in CI's container, and none fails.
- **Two things only a kernel shows, or only a `setq`.** The host's
  thread writes itself by a method of its own, so the host tests cannot
  tell whether the debugger's first line keeps the standard's values:
  the session does. The system loads a file of /home in a thread of its
  own, and a LET around the start does not reach that thread: the host
  test sets the variable itself, as a `setq` at a prompt does.
- **The ANSI suite.** 15,649 of its 21,953 tests pass in CI's container,
  where 0.0.154 passes 15,340: 309 more, and none that passed stopped
  passing.
- **Mistakes planted on purpose.** I planted 71, one at a time, each in
  a copy of the tree. The self-test noticed 49, the transcript four and
  the host tests five. Three did not build, and one overflowed the
  stack. Nine passed. Four were in the kernel: the printer kept the last
  object that cannot be read back and not the first, it wrote a string
  with a fill pointer as `#<` under `*PRINT-ARRAY*` NIL, a method heard
  the wrong base under `~D`, and a TYPE-ERROR that Lisp makes had its
  words by the variables. Five were in the system's Lisp: the loader's
  package name, the reading of the account, the debugger's first line,
  the words of a `:report` function in the debugger, and the name of a
  SETF function. A transcript entry, two longer texts of the self-test,
  four host tests and the debugger in tools/session.txt notice all nine
  now.

## Environments and special declarations (decided for issues #438 and #463, 2026-12-13)

Two things that the evaluator refused by name are here: a macro that
asks where its form stands, and a declaration that makes a name special
for one body.

### What an environment is (#438)

- A macro asks with `&environment name`, at the top of its lambda list.
  MACROEXPAND-1, MACROEXPAND and MACRO-FUNCTION take what it gets as
  their last argument.
- An environment is a structure of two lists, the functions and the
  variables that are in sight, in the shape that the compiler keeps them
  (kernel/lisp/eval.c, `lisp_make_environment`):
  - `(name :MACRO . function)` is a macro of MACROLET, and any other
    entry of the first list a function of FLET or LABELS.
  - `(name :SYMBOL-MACRO . form)` is a name of SYMBOL-MACROLET, and any
    other entry of the second list a variable.
  - The first entry with a name is the one in sight, so a function hides
    a macro of the same name and a variable hides a symbol macro.
- **Three ways to make one.**
  - Hand a macro what each side has: the evaluator's frames, the
    compiler's ENV. Then two kinds of object are environments, and
    everything that takes one knows both.
  - Make the structure wherever a MACROLET or a SYMBOL-MACROLET begins.
    Every such form pays, and nearly none of them has a macro that asks.
  - Make one kind of object, when a macro asks. I took this one. The
    evaluator turns its frames into the two lists when it binds a
    parameter after `&environment` (`lisp_environment`). The compiler
    hands its two lists over with every macro that it expands
    (`environment`, lisp/compiler.lisp), which costs a structure of two
    words for each.
- **Every compiled macro is a function of a form and an environment.**
  That is the other way of #485, taken here. DEFMACRO in compiled code
  makes the macro of such a function (`OP_DEFMACRO`, vm.c), MACROLET's
  expanders take the two, and MACRO-FUNCTION gives the function itself,
  the same one each time. A world that an older system saved holds
  expanders of one argument, so `FORMAT` in image.c is 11.
- **A macro that the evaluator made** is a closure whose lambda list the
  evaluator binds. `expand` puts the environment under the arguments,
  and `bind` reads it there when a parameter asks.
- **What an environment knows**: the macros, the symbol macros, and what
  hides them. It knows nothing of a variable's type or of any other
  declaration. Nothing in Lisp reads its two slots, and the printer
  writes it as `#<ENVIRONMENT {...}>`: the compiler's lists hold
  structures that lead back into themselves.
- **Who else takes one.** SETF and RESTART-CASE ask for theirs. So a
  place that is a call of a local macro is the place it expands to, and
  INCF, PUSH and the others get that through SETF. RESTART-CASE sees
  that a local macro comes to a call of ERROR. CONSTANTP, TYPEP,
  SUBTYPEP, FIND-CLASS and UPGRADED-ARRAY-ELEMENT-TYPE take one and do
  not look at it.
- **A macro of MACROLET in compiled code** sees the macros and the
  symbol macros around it, as the standard says, and no variable or
  function, which have no values while the compiler runs. A walked one
  sees all of them, since the evaluator is running the forms around it.
  The standard leaves that undefined.
- **The parameter is bound before the others**, wherever it stands in
  the lambda list. A default that stands before it can use it, which is
  what SBCL does and what the ANSI suite asks for (MACROLET.38). The
  evaluator looks for it before it binds anything (`bind`, eval.c), and
  the compiler puts its binding first (`destructure-bindings`).
- **A place that is a macro call** is the place that it expands to. SETF
  expands it once, with the environment, before it takes the place apart
  (`%place`, lisp/boot.lisp), and so do INCF, DECF, PUSH, PUSHNEW, POP,
  PSETF, ROTATEF, SHIFTF and REMF. A name that SETF knows a writer for
  is not expanded, even when it is a macro: the writer wins.
- **A local function or macro hides what SETF knows of its name.** What
  DEFSETF said of a name, and the places that SETF knows inside another,
  are about the function that the name has everywhere. Where a macro of
  MACROLET has the name, the place is the macro's call, and SETF expands
  it. Where a function of FLET or LABELS has it, the function
  `(setf name)` writes the place. SETF asks the environment for that
  (`%local-in`, a function in C over the environment's first list), and
  SBCL does the same. Without it, a local macro that shares its name
  with a structure's accessor was written as the structure's slot: the
  transcript showed that, where an entry far above had made an accessor
  called `a`.
- **What is refused**: `&environment` anywhere but the top of a macro's
  lambda list, and a second one. Both are errors when the macro is
  called, as a wrong lambda list is.
- **What it costs a call.** `bind` takes eight arguments, which is as
  many as AArch64 passes in registers. With a ninth, `apply_closure`
  kept 16 bytes more of the stack for each call, and the walked
  evaluator went 3,272 calls deep where it had gone 3,454. So the form
  that `&whole` gives is worked out inside `bind` and not handed to it.

### A name that is special in one body (#463)

- `(declare (special name...))` does two things. With a binding of the
  form that the body belongs to, that binding is dynamic. Without one,
  the name means the dynamic variable in the body, whatever is bound
  around it.
- **The evaluator** keeps no new kind of frame. A declared name is an
  entry of a frame of variables whose value is the mark for "no value"
  (`LISP_UNBOUND`). `lookup_variable` finds the entry as it finds any
  other and then goes to the symbol. A name that is not declared pays
  one comparison when it is found.
- **A binding** asks the body's declarations once (`special_declarations`)
  and binds a declared name as a DEFVAR's is bound, then leaves the
  mark, so that the defaults after it and the body see the dynamic
  variable. The forms that a LET takes its values from are outside the
  declaration, as the standard says.
- **The compiler** keeps `(name . :SPECIAL)` among its variables.
  `bind-name` gives the symbol itself for such a name, which is how the
  generator knows a dynamic binding.
- **SYMBOL-MACROLET** refuses a name that its own body declares special,
  with a PROGRAM-ERROR, as the standard says. Its older refusal, of a
  name that is special everywhere, is a PROGRAM-ERROR now too.
- **The loops.** DOLIST, DOTIMES, DO and DO* put the declarations of
  their bodies where they bind (`%split-body`, lisp/boot.lisp). A
  declaration about the loop's variable is about that binding, and one
  about another name reaches the body and the result form and not the
  form that the list or the count comes from.
- **A tag in a loop's body.** The body of DOLIST and DOTIMES is a
  TAGBODY, as the standard says, when a symbol or an integer stands
  among its forms (`%tagged`). A body without one stays the forms that
  it is, so the loops of the system compile to what they did.
- **PROGV** is a macro over a function in C, `%PROGV`, which binds the
  symbols and calls a function of no arguments that the macro makes of
  the body. A special form would need a case in the evaluator, one in
  the compiler and an instruction in the machine. This way costs a
  closure for each PROGV, and nothing else knows of it.

### What I left

- DEFINE-SYMBOL-MACRO is #511, `*MACROEXPAND-HOOK*` #512, the SETF
  expanders with DEFINE-MODIFY-MACRO and the long DEFSETF #513, and
  compiler macros #514. Each takes or makes an environment.
- PROG and PROG* are #515 (there since 0.0.194), and `()` as a pattern in a lambda list that
  takes a list apart is #516. The suite's tests about environments and
  special declarations stop at those two, and at CCASE (#435).
- At the top level a macro gets NIL for its environment. SBCL hands it
  an object there too. Both mean the same to MACROEXPAND.
- A declaration other than SPECIAL changes nothing, as before.

### How I checked it

- **Against SBCL, by transcript.** tools/language.txt has 50 entries
  more. SBCL 2.6.10 answers each as a kernel does, compiled and walked.
- **The kernel's self-test** has five texts more: four that run walked,
  compiled and as code for the processor, and one where a walked macro
  and a compiled one ask each other's environments.
- **The host tests** make 134,476 checks under SBCL 2.6.10, and none
  fails. They hold the compiler's side: the environment parameter in
  each place, the refusals, and the special declarations.
- **The ANSI suite.** 16,110 of its 21,953 tests pass in CI's container,
  where 0.0.155 passes 15,649: 461 more, and none that passed stopped
  passing.
- **How deep a call goes.** The walked evaluator, the compiler and code
  for the processor go 3,454, 5,645 and 16,379 calls deep, as on
  0.0.155.
- **Planted mistakes.** I put 100 mistakes into the new code, one at a
  time: a declaration that is not read, a parameter that stays lexical,
  an environment that is dropped on the way. Each went against the
  self-test, the transcripts and the host tests.
  - The first round passed 27: nine in the evaluator's special
    declarations, three in what an environment shows, four in what C
    refuses, six in the compiler and five in lisp/boot.lisp. The fifth
    text of the self-test and 18 entries of the transcript are for
    those, and a second round found each of the 100 noticed.
  - A text that asks `(symbol-value 'b)` passes by luck when a text
    before it left a value in `b`. Two mistakes hid behind that. The
    fifth text binds names that no other text gives a value.
  - `make test` types the transcript at a kernel, which compiles what it
    is given. A mistake in the evaluator needs a text of the self-test,
    which runs walked as well.
  - One new entry failed because an entry far above it had made an
    accessor called `a`. That is how I found that a local macro has to
    hide what SETF knows of its name.

## Integers of any length (decided for bignums, which Julio asked for on 2026-12-13 without an issue, and for issues #265, #499 and #242, 2026-12-14)

An integer had 62 bits and a sign, and a sum that passed them was an
error. Now an integer is as long as it needs to be.

### What an integer is

- **Two kinds, and one form for each integer.** An integer that 62 bits
  and a sign hold is a fixnum, a word by itself, as before. Any other is
  a bignum, an object in the heap (`LISP_BIGNUM`,
  kernel/lisp/integer.c). What fits a fixnum is one, so no integer is
  both, and two integers are the same number exactly when EQL says so.
- **Three ways to keep a long integer.**
  - Two's complement in words of 64 bits, as SBCL keeps it. LOGAND and
    its kin read the words as they are. The long division then divides
    128 bits by 64, which C does with a function of the compiler's
    library on both machines (`__udivti3`), and the kernel does not
    link that library.
  - A sign and a size in words of 64 bits. It needs the same division.
  - A sign and a size in pieces of 32 bits. A product of two pieces
    with a carry fits a word of 64 bits, and so does a dividend of two
    pieces: plain C on both machines. I took this one. It takes twice
    the steps of 64-bit words, and the bit functions work out a two's
    complement as they go.
- **The header** holds twice the count of pieces, and the sign in the
  lowest bit. The pieces follow, the lowest first, two to a word. The
  highest piece is never zero.
- **The sums are those of school.** Addition and subtraction carry from
  piece to piece. A product costs the two lengths multiplied. A division
  is Knuth's algorithm D. GCD is Euclid's way and ISQRT is Newton's. The
  printer divides by the largest power of the base that a piece holds,
  again and again, and the reader multiplies by it.
- **What that costs.** I measured on this Mac, with the C as a program.
  3 to the power 2,000,000 has 954,243 digits. Making it takes 2.8
  seconds, squaring it 7, printing it 36 and its ISQRT 38. 3 to the
  power 400,000 prints and reads back in under 2 seconds. An integer of
  a few thousand digits costs nothing that a person notices. There is no
  Karatsuba and no faster printing (#519).
- **A result is made as long as it can come out** and cut to what it
  came to (`lisp_shorten`, heap.c). The words that it gives up are a
  free block where they lie, which the next collection finds. Making an
  object never collects, so integer.c holds on to nothing.
- **Nothing else runs during a sum.** integer.c has no safe point, and
  the threads take turns at safe points. A product of two integers of a
  million digits holds the machine for seconds. Ctrl-C waited with
  everything else until 0.0.175 (#518): a long sum gives up when it
  comes now, and the other threads wait as they did (#533).
- **An integer that the heap has no room for** is a STORAGE-CONDITION,
  the error of any object that is too large. Every function of
  integer.c returns NIL after failing, which no integer is, and
  `lisp_integer_divide` says 0.

### Who knows the two kinds

- **The functions of numbers take every integer**: `+`, `-`, `*`, `/`,
  FLOOR, TRUNCATE, MOD, REM, the comparisons, ABS, ASH, the LOG
  functions, ISQRT, GCD, LCM, INTEGER-LENGTH and EXPT. Two fixnums
  whose sum is a fixnum are added in a word, as before.
- **A count, an index and a code stay fixnums.** No string is longer
  than a fixnum says. A function that takes one refuses a bignum with
  the words that it had for the largest fixnum (`INTEGER`, builtin.c).
  NTH and NTHCDR walk to the end of the list and give NIL for a count of
  any length.
- **`/` gave an integer or refused**, as before, until the ratios of
  0.0.159 ("Ratios", below).
- **A float and a bignum.** FLOAT gives the nearest float, and of two
  that are as near the one whose last bit is 0. An integer past the
  largest float of the kind is a FLOATING-POINT-OVERFLOW. A comparison
  rounds nothing: `(= (1+ (expt 2 70)) (float (expt 2 70)))` is NIL.
  FLOOR and TRUNCATE of a float give an integer of any length. LOG takes
  an integer that is too large for a double float, by its bits.
- **EXPT squares**, once for every bit of the power. A power that no
  fixnum holds leaves 0, 1 and -1 what they are. Of any other base it is
  a STORAGE-CONDITION at once: the answer has more bits than any memory,
  and the squares would run for hours before the heap is full. SBCL says
  "Exponent too large to fit into memory".
- **Compiled code** adds, subtracts and compares fixnums in its own
  instructions (kernel/lisp/vm.c) and calls the primitive when an answer
  is no fixnum. Code for the processor does the same
  (lisp/native.lisp). The compiler folds no constants and turns no EQL
  into an EQ, so it did not change.
- **EQL, EQUAL and EQUALP** compare two bignums as numbers, and so do
  CASE and the hash tables of those three. EQ asks whether two objects
  are one: `(eq (expt 2 70) (expt 2 70))` is NIL, as in SBCL.
- **The classes.** BIGNUM is a class below INTEGER, beside FIXNUM
  (#265). The substrate says which an integer is (`%TYPE-OF`). A method
  takes either, and an EQL specializer can be a bignum.
- **TYPE-OF** says `(INTEGER 4611686018427387904)` of a bignum above
  zero and BIGNUM of one below, as SBCL does.
- **The types.** A set of integers in lisp/clos.lisp is a list of
  ranges, where NIL is an end that a range does not have. `(integer 0)`,
  `(unsigned-byte 64)` and `(signed-byte 128)` are exact, and SUBTYPEP
  is certain of them. The stand-in `(:HUGE bits)` is gone, and so is the
  refusal of a range that ends at a float past the fixnums.
- **`(rem most-negative-fixnum -1)` is 0** (#499). The quotient is a
  bignum, and nothing overflows.
- **`clara.unsafe:memory-64`** reads and writes all 64 bits. It refused
  a word above the largest fixnum, and a driver read two halves. An
  address, a count and a port stay fixnums.
- **GENSYM's counter** goes past the fixnums.
- **A saved world** can hold bignums, so `FORMAT` in image.c is 12.

### The reader and the printer

- **A token holds 255 characters**, and an integer can have more digits
  than that. Three ways:
  - A token that grows in the heap. The reader would make an object
    while it reads a name, where it makes none now.
  - A longer token on the stack. Any length is too short for some
    integer.
  - Read a long integer from the text itself. I took this one.
    `read_long_integer` (read.c) looks at a token of more than 255
    characters before it is copied. When it is a sign and digits of the
    base, with a point after them at the most, the digits go to
    `lisp_integer_read` as they stand in the text.
- **Everything else keeps the limit.** A name, a float and a number with
  a letter in it have 255 characters at the most. #242 asked for a test
  of that refusal, and the self-test has five rows for it now.
- **`#x`, `#o`, `#b` and `#nR`** take a long integer the same way, and
  `*READ-BASE*` counts. Under `#+` with a feature that is not there, a
  long integer is passed over like any other token.
- **The printer** asks `lisp_integer_digits` for a string of the digits
  and writes the sign and the base itself. `*PRINT-BASE*` and
  `*PRINT-RADIX*` count, and FORMAT's `~D`, `~B`, `~O`, `~X` and `~R`
  write through the printer. `~R` has words for a number of up to 66
  digits, as SBCL has.
- **PARSE-INTEGER** takes as many digits as the string holds.

### Where it differs from SBCL

- `(expt 3 (expt 2 70))` and `(ash 1 (expt 2 70))` are a
  STORAGE-CONDITION here and a SIMPLE-ERROR there. Neither makes the
  number.
- `(code-char (expt 2 70))` is NIL here, as `(code-char 1114112)` is.
  SBCL says a TYPE-ERROR. The standard has NIL.
- `(ash 0 (expt 2 70))` is 0 here. SBCL refuses a count that long.
- A bignum where a count or an index goes gets the answer that the
  largest fixnum gets: `(nth-value (expt 2 70) (floor 7 2))` is NIL, and
  `(subseq '(1 2) (expt 2 70))` is NIL. SBCL signals a TYPE-ERROR for
  some of these. They were so before.
- `(the fixnum (expt 2 70))` is the integer. THE checks nothing here.
- The words of an error are this system's own.

### What I left

- #518 was a sum on very long integers that holds the machine and
  that Ctrl-C did not stop. 0.0.175 closed it: Ctrl-C stops the sum.
  The other threads wait as before, which is #533.
- #519: a million digits take seconds to multiply and most of a
  minute to print.
- #520: a name or a float of more than 255 characters is refused.
- #521: `#*` with more than 255 bits is printed and not read back.
  That was so before.
- Ratios were #282, which 0.0.159 closed, and complex numbers #437,
  which 0.0.160 closed.
  ROUND and CEILING were #405, which 0.0.174 closed, and what takes a
  float apart was #406, which 0.0.181 closed.

### How I checked it

- **A self-test in C for integer.c** (`integer_selftest`,
  kernel/lisp/lisp.c). A generator that begins the same at every boot
  makes 470 pairs of integers, of up to 1,536 bits. Half of the pieces
  are all zeros, all ones or a single bit. Every pair of fifteen edges
  is among them: where a fixnum ends, where a piece ends and where a
  word ends. No answer is written down. Each sum is held against the
  others by a rule that holds for any two integers: `(a + b) - b` is
  `a`, the quotient times the divisor and what is left over are the
  dividend, the digits of `a` in a base spell `a`, the float of `a` is
  the nearest. It runs at every boot, in the ANSI program and under the
  sanitizers, and leaves 2.7 MiB for the first collection.
- **Planted mistakes in integer.c.** I planted 55, one at a time: a
  carry that is dropped, a sign that is wrong, a guess of the long
  division that is not taken back, an edge of the fixnums that is one
  off. The first version of the self-test let eight through. Four were at an
  exact edge, which is why the fifteen edges are there. Two were about a
  float of another integer and about two bignums that differ in one high
  bit, and each has a rule now. The last two change no answer: the long
  division takes back a guess of 2^32 either way, and a product with
  zero comes out zero without its shortcut. The 53 others stop the boot.
- **Against Python.** A scratch tool of mine asked a build 12,000
  questions that chance wrote, walked and compiled, about every function
  above, and compared each answer with Python's integers. None differed.
- **Against SBCL, by transcript.** tools/language.txt has 56 entries
  more. SBCL 2.6.10 answers each as a kernel does, compiled and walked.
  Two more asked for a float that is too large, `(sqrt (expt 10 100))`
  and `(expt 2.0 (expt 2 70))`. SBCL 2.6.0 in CI's container on the Mac
  answers those with an infinity, since the processor of that Linux does
  not stop for an overflow, so the evaluator's texts ask them instead.
- **The kernel's self-test** has 15 texts more for the reader and the
  printer and one more that the reader refuses, eight more for the
  evaluator, which run walked, compiled and as code for the processor,
  and six more for the compiler alone. The texts that expected an
  ARITHMETIC-ERROR past the fixnums expect the integer now.
- **The host tests** make 134,535 checks under SBCL 2.6.10 and 134,527
  under SBCL 2.6.0 in CI's container, and none fails. They ask
  lisp/clos.lisp and SBCL for the class and the type of a bignum, and
  PARSE-INTEGER for integers past the fixnums.
- **The ANSI suite.** 16,365 of its 21,953 tests pass in CI's container,
  where 0.0.157 passes 16,110. 256 pass that did not: 121 in the chapter
  on the printer, 88 in the one on numbers, and the rest in ten others.
  - One test that passed does not: BIGNUM-AND-RATIO-ARE-DISJOINT. The
    suite asks SUBTYPEP there only when one of the two names is a
    class. Neither was, so the test passed without a question. BIGNUM
    is a class now, the suite asks, and RATIO is none until #282.
  - CI's ANSI job holds a run against main's last one, so it fails on
    this commit for that one test. The ratios come next in the same
    pull request.
- **How deep a call goes.** The walked evaluator, the compiler and code
  for the processor go 3,454, 5,645 and 16,379 calls deep, as on
  0.0.157.
- **The GC stress boot.** Its first pass, emulated, makes 103,874
  collections in 745 texts, where 0.0.157 makes 103,299 in 737. Two
  boots of this build and two of main ran at once, with small jobs of
  mine beside all four: 651 s and 652 s against main's 622 and 629, 4%
  more.
- **`make test`** passes in 852 s. One run before it hung in the boot
  `aarch64-trial`: QEMU did not come back from a reset that the session
  asks its monitor for, and tools/boottest.sh waited for it without a
  limit. The kernel has no part in that, and the same boot passed in the
  runs before and after. #522 has what I saw.

## Ratios (decided for issue #282, 2026-12-14)

A division of two integers that does not come out even was an error, and
the reader refused `1/2`. Now both give a ratio. #282 had two ways: ratios,
or no ratios and a float for whoever wants a fraction. Julio asked for
#282, and its first way is the standard's.

### What a ratio is

- **Two integers, and one form for each number.** A ratio is an object in
  the heap (`LISP_RATIO`, kernel/lisp/rational.c) that holds a numerator
  and a denominator, integers of any length. The two share no divisor,
  the denominator is 2 or more, and the sign is the numerator's. What
  comes out with 1 under the line is the integer. So two rationals are
  the same number exactly when EQL says so, as two integers are.
- **Two ways to keep a ratio.**
  - In lowest terms always. Every sum pays for a greatest common divisor.
    I took this one: EQL, the hash tables and the printer need no work of
    their own, and the numbers stay as short as they can be.
  - As it came out, and in lowest terms when somebody looks. A long sum
    is faster, and its numbers grow with every step.
- **Two places for the sums.**
  - In C, over the integers of integer.c. I took this one. `+` and its
    kin are primitives that look at the kind of each number, and the
    reader makes a ratio before any Lisp is loaded.
  - In lisp/boot.lisp, over the integer primitives. The collector could
    then run during a sum, and every sum would be a call from C into
    Lisp.
- **The sums are those of school**: a common denominator for a sum, tops
  and bottoms multiplied for a product. What the parts share is taken
  out before a product is made, where that keeps the numbers short
  (Knuth, volume 2, 4.5.1).
- **What a sum leaves behind.** Every step of a greatest common divisor
  makes an integer, so a sum of two long ratios leaves tens of kilobytes
  for the collector. Nothing in rational.c reaches a safe point: it
  holds on to nothing, and nothing else runs meanwhile, as in integer.c
  (#533).
- **After failing** a function of rational.c returns NIL, which no number
  is, with the error under way: a DIVISION-BY-ZERO, or the
  STORAGE-CONDITION of an integer that the heap has no room for.

### Who knows ratios

- **`/` gives the rational that the division comes to**: `(/ 7 2)` is
  7/2, `(/ 6 3)` is 2, and `(/ 2)` is 1/2. `+`, `-`, `*`, `1+`, `1-`,
  ABS, SIGNUM, the comparisons, MAX, MIN, ZEROP, PLUSP and MINUSP take a
  ratio. MAX and MIN give the argument as it is, as SBCL does: `(max 1/2
  0.3)` is 1/2.
- **FLOOR, TRUNCATE, MOD and REM** take rationals. The quotient is an
  integer, and what is left over is a rational: `(floor 7/2)` is 3 and
  1/2.
- **NUMERATOR, DENOMINATOR and RATIONALP** are primitives. An integer is
  itself over 1.
- **A ratio that meets a float** in a sum is made a float of that kind
  first, the nearest one. A ratio too large for the kind is a
  FLOATING-POINT-OVERFLOW, and one too small is the nearest float, zero
  in the end.
- **A comparison rounds nothing.** A float is the rational that it is
  for it: `(= 1/3 0.33333334)` is NIL and `(< 1/3 0.33333334)` is T, as
  in SBCL and in the standard.
- **FLOAT gives the nearest float**, and of two that are as near the one
  whose last bit is 0. The top or the bottom is moved up until the
  quotient has 63 or 64 bits, and float.c rounds those once, with a mark
  for what the division left over.
- **RATIONAL gives the rational that a float is, exactly**: `(rational
  0.1)` is 13421773/134217728.
- **RATIONALIZE gives the simplest rational that a float stands for**:
  the one with the smallest denominator among the numbers that are
  nearer to the float than to its neighbours. `(rationalize 0.1)` is
  1/10. I followed SBCL's steps (src/code/target-float.lisp), so the
  answers are its answers. SBCL takes a float smaller than the usual
  ones as if it had all the bits of its kind, and so does this.
- **EXPT** of a rational to an integer is exact, and a ratio when the
  power is below zero: `(expt 2 -3)` is 1/8. A power that is a ratio
  gives a float: `(expt 4 1/2)` is 2.0, as in SBCL.
- **SQRT, EXP, SIN, COS and TAN** take a ratio as they take an integer:
  the nearest double float first, and a single float in the end.
- **LOG goes by SBCL's steps** (LOG in src/code/irrat.lisp of SBCL
  2.6.10), so that a single float comes out as SBCL's does.
  - Of a rational it is the logarithm to the base 2 of the nearest
    double float. A rational that is too large or too small for a double
    float is brought to between a half and two by a power of two first.
  - A ratio between a half and two is 1 + y, and its logarithm is that
    of 1 + y for the double float nearest to y. That keeps the digits of
    a ratio close to 1. float.c has that logarithm now
    (`LISP_FLOAT_LOG1P`), to the nearest float.
  - With one argument, a ratio from 3/4 to 5/4 goes that way, and any
    other is the difference of the two integers' logarithms.
  - 0.0.158 took the highest 53 bits of a long integer for LOG, cut and
    not rounded. `(log 5134327459162675120 2d0)` ended in 79 where SBCL
    has 795. It goes by SBCL's steps now and ends as SBCL's does.
- **EQL, EQUAL and EQUALP.** Two ratios are EQL when their integers are.
  EQUALP says that 1/2 and 0.5 are the same number, so a table of EQUALP
  finds the one by the other: a ratio that is a double float exactly
  hashes as that float (`lisp_ratio_double`).
- **The class RATIO** is below RATIONAL, beside INTEGER. TYPE-OF says
  RATIO. A method takes it, and an EQL specializer can be a ratio.
- **The types.** `ratio` is a type. A range of `rational` or `real` takes
  a ratio for an end: `(rational 1/3 2/3)`. TYPEP holds a number against
  the ends as the numbers that they are. SUBTYPEP knows that the
  rationals are the integers and the ratios. It does not count out the
  ratios of a range, as it does not count out the floats (#304). Since
  0.0.257 it counts out both.
- **COERCE** makes a float of a ratio, and leaves a ratio a ratio for
  `rational`, `real`, `number` and T.
- **Where an integer is wanted**, a count, an index or a code, a ratio is
  a TYPE-ERROR, and so it is for EVENP, GCD, ISQRT, ASH and the functions
  of bits. RANDOM refuses a ratio, as SBCL does.
- **FORMAT.** `~D`, `~B`, `~O` and `~X` write a ratio in their base, and
  `~F`, `~E`, `~G` and `~$` write the float of it, as in SBCL. `~R` of a
  ratio is an error, there and here.
- **Compiled code** adds, subtracts and compares fixnums itself and calls
  the primitive for anything else, so kernel/lisp/vm.c and
  lisp/native.lisp did not change.
- **A saved world** can hold ratios, so `FORMAT` in image.c is 13.
- **The collector reads how long an object is from a table** (`g_extent`,
  kernel/lisp/heap.c), where it had a switch over the types. RATIO is
  the sixteenth type. With it the compiler wrote the switch in the
  collector's look into an object as a jump through a table of
  addresses. A processor loses nothing by that. QEMU's emulator looks
  every such jump up, so 300 collections took 1,870 ms emulated where
  0.0.158 takes 1,430, and the boot that collects at every safe point a
  quarter longer than main's. I chose between:
  - *An attribute or a flag that forbids the compiler such jumps.* It
    holds for the code as it is compiled today, and says nothing to
    whoever reads the function.
  - *A table*, which I took: the words that every object of a type has,
    and what share of its length counts as well. No function of heap.c
    has such a jump left, where six had one on main, the one that makes
    an object among them. 300 collections take 1,260 to 1,310 ms
    emulated, where main's take 1,440 to 1,460.

### The reader and the printer

- **A ratio is a sign or none, digits, a slash and digits**, in the base
  that integers are read in: `*READ-BASE*`, `#x1/A`, `#b`, `#o` and
  `#nR`. It is read in lowest terms: `2/4` is 1/2 and `4/2` is 2.
- **Nothing stands over zero.** `1/0` fails the read with "a ratio whose
  denominator is zero", a READER-ERROR, as in SBCL 2.6.10.
- **What is no ratio is a symbol**, as in SBCL: `1/-2`, `1/2/3`, `1/`,
  `/2` and `1/2.`. The printer writes each between bars, and a symbol
  whose name is `1/2` as `|1/2|`.
- **A ratio of more than 255 characters** is read from the text itself,
  as a long integer is (`read_long_number`, read.c).
- **The printer** writes the two integers with a slash between them, in
  `*PRINT-BASE*`. With `*PRINT-RADIX*` a ratio says its base in front:
  `#x-A/B`, and `#10r1/2` in base ten, where an integer has a point
  behind it. A point there would make a float of what stands under the
  line.

### Where it differs from SBCL

- `(sqrt -1/4)`, `(log -1/2)` and `(expt -8 1/3)` are errors here. They
  are complex numbers in SBCL, and #437 comes next. Since 0.0.160 they
  are complex numbers here.
- SUBTYPEP says "not known" of two ranges of rationals: `(subtypep
  '(rational 0 1) '(rational 0 2))` is NIL and NIL here, T and T there
  (#304). It is never certain of a wrong answer. Since 0.0.257 the
  answer is T and T.
- `(typep 0.5 '(single-float 1/3))` is T here. SBCL refuses a rational as
  the end of a range of SINGLE-FLOAT or DOUBLE-FLOAT. That was so for an
  integer before (#524). Since 0.0.259 ClaraOS refuses that end too.
- The expected type of a TYPE-ERROR is NUMBER here where SBCL says REAL,
  for `(< 1/2 "x")` and `(floor 1/2 'a)`. Every number here is real
  until #437. Since 0.0.160 it is REAL here too.
- `(subseq "abc" 1/2)` is an error that is no TYPE-ERROR. That was so
  for a float before.
- ARITHMETIC-ERROR-OPERATION and ARITHMETIC-ERROR-OPERANDS are not there
  (#523).
- A double float of LOG can differ from SBCL's in its last digit, since
  SBCL has what the C library of its computer says ("Floats", above).
- The words of an error are this system's own.

### What I left

- #523: ARITHMETIC-ERROR-OPERATION and ARITHMETIC-ERROR-OPERANDS.
- #524: a range of SINGLE-FLOAT or DOUBLE-FLOAT takes an end that
  SBCL refuses (done in 0.0.259).
- #304 has what SUBTYPEP does not know of a range (done in 0.0.257).
- #409: SLEEP takes whole seconds, and #209: a time zone is a whole
  number of hours. A ratio can say both now (#209, done in 0.0.312).
- Complex numbers are #437, which comes next (0.0.160). ROUND and CEILING
  were #405, which 0.0.174 closed; what takes a float apart was #406,
  which 0.0.181 closed, and ATAN was #415, which 0.0.182 closed.

### How I checked it

- **A self-test in C for rational.c** (`rational_selftest`,
  kernel/lisp/lisp.c). It holds 405 pairs of rationals against rules
  that hold for any two: `(a + b) - b` is `a`, `(a / b) * b` is `a`, the
  integer that `a / b` comes to, times `b`, and what is left over are
  `a`, `a` is its two integers whatever both are multiplied by, the
  float of `a` is no further from it than the floats on either side, and
  the simplest rational of that float has that float. 225 pairs are of
  fifteen edges: where a ratio's integers stop being fixnums and where a
  float's fraction ends. 180 are made by a generator that begins the
  same at every boot, of integers of up to 1,536 bits. It runs at every
  boot, in the ANSI program and under the sanitizers.
- **The self-test collects as it goes.** Its sums leave twelve megabytes
  behind, and nothing in C is a safe point. The first run of the first
  session failed for that: the heap had grown to 15 MiB, and the world
  that the session saves did not fit its disk. Now the heap is 1,514 KiB
  after the self-tests, where 0.0.158 has 3,006.
- **Planted mistakes.** I planted 68 mistakes, one at a time: in
  rational.c, in what builtin.c, read.c, print.c and float.c do for a
  ratio, and in EXPT. The self-tests at the start of a boot stop 40, and
  the evaluator's and the compiler's texts stop 25. Three change no
  answer: a sum whose top is zero comes out 0 either way, and two are in
  RATIONALIZE, where a model of its steps in Python gave the same
  rational for 145,520 floats with either one. The first round let four
  more through: EQUALP of a ratio and a float that is another number,
  and three in LOG of a ratio close to 1. The texts ask for both now,
  the LOG in double floats as well.
- **Against Python.** A scratch tool of mine asked a build 14,000
  questions that chance wrote, walked and compiled, and compared each
  answer with Python's fractions. None differed.
- **Against SBCL, by transcript.** tools/language.txt has 215 entries
  more. SBCL 2.6.10 on the Mac and SBCL 2.6.0 in CI's container answer
  each as a kernel does, compiled and walked.
- **What the two SBCLs do not agree on** is not in the transcript, and
  the evaluator's and the compiler's texts ask it instead, where the
  answer is this Lisp's own and SBCL 2.6.10's:
  - SBCL 2.6.0 reads `0/0` as 0, and says 0 for `(/ 0 1/2 0)`.
  - `(float 33554435/2)` is 1.6777216e7 there, which is not the nearest
    float.
  - A float smaller than the usual ones is read and written another way
    there: `1e-45` is read as 0.
  - A LOG or a power that is a double float can differ in its last
    digit, by the C library.
- **The kernel's self-test** has 18 texts more for the reader and the
  printer and seven more that the reader refuses, three more for the
  evaluator, which run walked, compiled and as code for the processor,
  and six more for the compiler alone.
- **The host tests** make 134,756 checks under SBCL 2.6.10 and 134,748
  under SBCL 2.6.0 in CI's container, and none fails. They ask
  lisp/clos.lisp and SBCL for the class and the type of a ratio, and for
  the ranges that end at one.
- **The ANSI suite.** 16,611 of its 21,953 tests pass in CI's container,
  where 0.0.158 passes 16,365. 246 pass that did not: 92 in the chapter
  on numbers, 53 in the one on objects, 24 in the one on types and
  classes, and the rest in nine others. None that passed on 0.0.158
  stopped. BIGNUM-AND-RATIO-ARE-DISJOINT passes again, so CI's ANSI job
  has nothing to hold against this commit.
- **How deep a call goes.** The walked evaluator, the compiler and code
  for the processor go 3,453, 5,645 and 16,379 calls deep. The first
  went 3,454 deep on 0.0.158, and the other two are as they were.
- **The GC stress boot.** Its first pass, emulated, makes 104,079
  collections in 748 texts, where 0.0.158 makes 103,874 in 745. Two
  boots of this build and two of main ran at once, with small jobs of
  mine beside all four: 723 s and 724 s against main's 794 and 794, 9%
  less.
  The same four took 962 s and 962 s against 774 and 777 before the
  collector read an object's length from a table: that is how I came
  upon the jump (Who knows ratios, above). Where the Mac runs the
  machine itself, one boot at a time, the build took 79 s and 80 s
  before the table, 0.0.158 took 81 and 82, and main 75 and 76.
- **`make test`** passes in 868 s, and `make sanitize` in 96 s.

## Complex numbers (decided for issue #437, 2026-12-14)

The square root of a number below zero was an error, and the reader
refused `#C(1 2)` by name. Now there are complex numbers. #437 named what
was missing: `#C`, COMPLEX, COMPLEXP, REALPART, IMAGPART, CONJUGATE, PHASE,
CIS, the type COMPLEX, and SQRT and LOG of a number below zero.

### What a complex number is

- **Two real numbers of a kind.** A complex number is an object in the
  heap (`LISP_COMPLEX`, kernel/lisp/lisp.h) that holds a real part and an
  imaginary one: two rationals, two single floats or two double floats.
  COMPLEX makes one of any two real numbers. Where one is a float, the
  other is made a float of its kind, a double one where either is.
- **One form for each number.** Two rationals of which the imaginary one
  is 0 give the real one itself: `(complex 1 0)` is 1, and `#C(1 0)` is
  read as 1. So no complex number is the same number as a rational, and
  EQL says what `=` says of two exact numbers. A float beside a zero that
  is a float stays complex: `#C(1.5 0.0)`. That is the standard's rule
  and SBCL's.
- **Two places for the sums.**
  - In C, in kernel/lisp/builtin.c, beside the sums of real numbers. I
    took this one: `+`, `-`, `*` and `/` are primitives that look at the
    kind of each number already, and each part of a complex sum is a sum
    of real numbers, which the same file does.
  - In lisp/boot.lisp, over the real primitives. Each `+` of two
    fixnums in walked code would pay for a look at whether one of them
    is complex, in Lisp.
- **The sums are SBCL's, step by step** (TWO-ARG-+, -, * and / in its
  src/code/numbers.lisp), so that a float comes out as SBCL's to the last
  digit:
  - a complex number and a real one are added part by part, the real one
    beside the integer 0: `(+ #C(1 2) 1.5)` is `#C(2.5 2.0)`;
  - they are multiplied by multiplying each part: `(* 0 #C(1.0 2.0))` is
    `#C(0.0 0.0)`;
  - anything is divided by a complex number in Smith's way, by the larger
    of the divisor's two parts first, which keeps the squares of large
    parts out of the sum.
- **A sum of complex numbers with rational parts is exact**, and gives a
  rational where nothing imaginary is left: `(* #C(0 1) #C(0 1))` is -1.
- **After failing** a step returns NIL with the error under way, as the
  sums of real numbers do, and the steps after it do nothing.

### Who knows complex numbers

- **`+`, `-`, `*`, `/`, `1+`, `1-`, `=`, `/=` and ZEROP** take one.
- **What puts numbers in an order refuses one** with a TYPE-ERROR whose
  expected type is REAL: `<`, `>`, `<=`, `>=`, MAX, MIN, PLUSP, MINUSP,
  FLOOR, TRUNCATE, MOD, REM, FLOAT, RATIONAL and RATIONALIZE. They said
  NUMBER until now, when every number was real, and SBCL says REAL.
- **MAX and MIN look at a number that comes alone.** They gave it back
  whatever it was: `(max 'a)` was A, and `(max #C(1 2))` would be the
  complex number. Both are a TYPE-ERROR now, as in SBCL.
- **REALPART and IMAGPART** give the two parts. Of a real number they
  give itself and a zero of its kind: 0, 0.0 or 0.0d0.
- **ABS** says how far a complex number is from zero: of rational parts
  the root of the sum of their squares, a single float, and of floats the
  nearest float to that root, of the parts' kind. float.c has that
  (`lisp_float_hypotenuse`): the two squares are exact in 192 bits, so a
  part as large as 1e30 does not overflow on the way.
- **PHASE** is the angle. Of a real number it is 0, or pi for one below
  zero, a float of the number's kind and a single float for a rational.
  `(phase -0.0)` is pi, as in SBCL. Of a complex number it is the angle
  of the point that its parts are (`lisp_float_arctangent`, float.c: the
  arc tangent of two numbers, to the nearest float).
- **SIGNUM** of a complex number is the number at the same angle that is
  1 away from zero, and a zero is given back as it came. **CONJUGATE**
  turns the sign of the imaginary part. **CIS** is the cosine and the
  sine of an angle as a complex number.
- **SQRT** of a real number below zero is the root of the number without
  its sign, as the imaginary part beside a zero: `(sqrt -4)` is `#C(0.0
  2.0)`. Of a complex number it is the principal root, in Kahan's way as
  SBCL has it (COMPLEX-SQRT in its src/code/irrat.lisp).
- **LOG** of a real number below zero is the logarithm of the number
  without its sign beside pi: `(log -1)` is `#C(0.0 3.1415927)`. Of a
  complex number it is the logarithm of its size beside its angle
  (COMPLEX-LOG there). With a base, the steps are SBCL's too: `(log -8
  2)` is `#C(3.0 4.53236)`.
- **EXP** of a complex number is e to the real part, times the cosine and
  the sine of the imaginary part.
- **EXPT** follows SBCL's cases (EXPT in its src/code/irrat.lisp):
  - a complex number with rational parts to an integer is exact, made of
    squares as a rational's power is: `(expt #C(0 1) 2)` is -1;
  - a real number below zero to a power that is no whole number is the
    power of the number without its sign, turned by the power times pi:
    `(expt -8 1/3)` is `#C(1.0 1.7320508)`;
  - a complex number to a rational power is the power of its size, turned
    by the power times its angle;
  - any other is e to the power times the logarithm of the base.
- **EQL and EQUAL** say yes of two complex numbers whose parts are EQL.
  **EQUALP** compares them as `=` does, so `#C(1 2)` and `#C(1.0 2.0)`
  are the same there, and a table of EQUALP finds the one by the other:
  a complex number hashes by its two parts, and one whose imaginary part
  is a zero as its real part.
- **The class COMPLEX** is below NUMBER, beside REAL. A method takes it.
- **The types.** `complex` is a type, and `(complex part)` the type of the
  complex numbers whose parts are of the kind that the part's type is
  upgraded to. SBCL upgrades to the kinds of real numbers that the type
  takes anything of, the rationals, the single floats and the double
  floats, so `#C(1/2 2)` is a `(complex integer)` there and here.
  UPGRADED-COMPLEX-PART-TYPE says which: RATIONAL, SINGLE-FLOAT,
  DOUBLE-FLOAT, FLOAT, REAL, or an OR of two of them. A type of parts that
  is not known to hold real numbers only is an error, as in SBCL.
- **TYPE-OF** says `(COMPLEX RATIONAL)`, `(COMPLEX SINGLE-FLOAT)` or
  `(COMPLEX DOUBLE-FLOAT)`, as SBCL does.
- **SUBTYPEP** knows that the numbers are the real ones and the complex
  ones, and that the three kinds of complex numbers are apart. A set of
  types has a part for them, three bits (lisp/clos.lisp).
- **COERCE** makes a complex number of a real one for a type of complex
  numbers, with floats for parts where the type asks for floats.
  `(coerce 1 'complex)` is 1, since no complex number is a rational.
- **FORMAT.** `~D`, `~F`, `~E`, `~G` and `~$` write a complex number as
  `~A` does, as the standard says for what is no real number.
- **The reader** takes `#C` and a list of two real numbers. Anything else
  after it fails the read. Where `#+` or `#-` leaves it out, and with
  `*READ-SUPPRESS*`, it is read past, as before.
- **The printer** writes `#C(real imaginary)`, each part as it is written
  by itself: with `*PRINT-RADIX*` an integer part has its point,
  `#C(1. 2.)`.
- **Compiled code** adds, subtracts and compares fixnums itself and calls
  the primitive for anything else, so kernel/lisp/vm.c and
  lisp/native.lisp did not change.
- **A saved world** can hold complex numbers, so `FORMAT` in image.c is
  14.

### Where it differs from SBCL

- **SIN, COS and TAN refuse a complex number** (#525). SBCL makes them
  of the hyperbolic functions, which are #415. (They take one since
  0.0.182, which has both.)
- **A double float can differ in its last digit.** For a double float
  SBCL has what the C library of its computer says: `hypot` for ABS,
  `atan2` for PHASE, `cos` and `sin` for CIS and EXP, `log` and `pow`.
  Here each is the nearest double float, or SBCL's steps over such
  ones. A single float is made of the double one, and comes out as
  SBCL's.
- **`(imagpart -0.0)`** is 0.0 here and in SBCL 2.6.10, and -0.0 in
  SBCL 2.6.0, which CI has.
- **`#2C(1 2)` is refused**, as any number is between `#` and a letter
  that takes none. SBCL reads it as `#C(1 2)`.
- **The class of `#C(1.0 2.0)` is COMPLEX.** SBCL has classes of its own
  below COMPLEX for the two kinds of floats.
- **SUBTYPEP says "not known"** of `(subtypep 'complex '(member #C(1
  2)))`, where SBCL is certain that it is not. It is never certain of a
  wrong answer.
- **`(isqrt #C(4 1))`** is a TYPE-ERROR whose expected type is
  `(INTEGER 0)`, where SBCL says UNSIGNED-BYTE. That was so before.
- The words of an error are this system's own.

### What I left

- #525: SIN, COS and TAN of a complex number.
- #415: ASIN, ACOS, ATAN and the hyperbolic functions. float.c has the
  arc tangent of two numbers now (`lisp_float_arctangent`), for PHASE
  and LOG.

Both are there since 0.0.182.
- #405: ROUND and CEILING, which 0.0.174 closed. #408:
  `*READ-DEFAULT-FLOAT-FORMAT*`.
- #306 asked for names of types. The manual still said that there is no
  standard-char, base-char or compiled-function. They have been there
  for a while, and its sentence names the two kinds of type that are
  refused now: `(function ...)` and `(values ...)`.

### How I checked it

- **The evaluator's self-test** (kernel/lisp/lisp.c) has 20 texts more:
  making a complex number and its parts, the sums, the comparisons and
  the tables, ABS, SIGNUM, PHASE and CIS, SQRT and EXP, LOG, EXPT in two
  texts, the printer and the reader, six refusals, and the five that
  the planted mistakes asked for (below). The reader's has
  12 more that are read and printed back, and seven that are refused.
  `make sanitize` runs them under the sanitizers.
- **Two limits of a text failed me first.** Its answer has to be under
  511 characters, the room that the self-test prints into. And the
  evaluator's texts run before lisp/clos.lisp is loaded, where the name
  of a type that C made prints with its package: a text asks for the
  SYMBOL-NAME of an expected type.
- **tools/language.txt** has 20 entries more. SBCL 2.6.10, SBCL 2.6.0
  and a kernel, compiled and walked, answer each the same. None asks for
  a double float of ABS, EXP, LOG, EXPT, CIS or PHASE, where the C
  libraries differ. An entry's answer is one line: a newline in a
  printed string hid a difference from my comparison until I saw it.
- **The host tests** make 134,795 checks under SBCL 2.6.10 and
  134,787 under SBCL 2.6.0 in CI's container, and none fails. Ten are
  new: the class of a complex number, the types `complex` and `(complex
  part)`, UPGRADED-COMPLEX-PART-TYPE, SUBTYPEP and COERCE, each held
  against the expected answer and against SBCL's.
- **Chance.** A scratch tool wrote 8,000 questions and SBCL 2.6.10
  answered them on the Mac. All 4,000 with rational parts or single
  floats agree. Of the 4,000 with double floats, or with parts of
  several kinds, 39 differ, each in the last digit of a double float:
  15 of ABS, 7 of EXPT, 6 of EXP, 6 of CIS, 4 of SIGNUM and 1 of LOG. I
  held ten of ABS against exact arithmetic: this system's float is the
  nearest in each, and the Mac's `hypot` is one place off.
- **Planted mistakes.** I planted 76 in the code for complex numbers,
  one at a time: 45 in builtin.c, 6 in float.c, 4 in the reader, the
  printer and EQL, 10 in lisp/boot.lisp and 11 in lisp/clos.lisp.
  - The kernel's self-test stopped 50, and tools/language.txt 12, all
    of lisp/clos.lisp's among them: the evaluator's texts run before
    that file is loaded.
  - 14 passed. They were in a float beside a double one, EQUALP and
    its table, the sign of a zero, the nearest single floats that PHASE
    takes of two rationals, and numbers too large or too small for
    their squares. Five new texts ask for those, with SBCL's answers,
    and stop 11.
  - Three change no answer that I could find. The root of a real number
    below zero takes the number with its sign or without: the root's
    function does not look at the sign. The root of a complex number
    asks whether its real part is below zero, and for the zero that is
    negative both ways come to the same two parts. And a bit that the
    root of two squares shifts out for an odd power of two counts only
    where that root lies halfway between two floats: I found no two
    floats whose squares do that.
  - My tool held the first 24 that passed the self-test against a list
    of entries to pass over that was older than the bignums, so each
    looked noticed. I made the list anew and ran them again.
- **The ANSI suite.** 16,903 of its 21,953 tests pass in CI's container,
  where 0.0.159 passes 16,611. 292 pass that did not: 162 in the chapter
  on numbers, 38 in `misc`, 24 in the one on objects, 16 each in those
  on sequences and on types and classes, and the rest in seven others.
  None that passed on 0.0.159 stopped.
- **How deep a call goes.** The walked evaluator, the compiler and code
  for the processor go 3,453, 5,645 and 16,379 calls deep, as on
  0.0.159.
- **No jump in the collector.** `llvm-objdump -d` on the kernel shows
  no `br` between `lisp_heap_init` and `lisp_cons`: the seventeenth type
  is a row of the table (`g_extent`, kernel/lisp/heap.c).
- **The GC stress boot.** Its first pass, emulated, makes 105,696
  collections in 767 texts, where 0.0.159 makes 104,079 in 748. Two
  boots of this build and two of main ran at once: 769 s and 777 s
  against main's 828 and 829, 7% less, with 9% more collections to
  make.
- **`make test`** passes in 864 s, and `make sanitize` in
  104 s.

## Default initargs of a condition, and a DEFTYPE that takes a list apart (decided for issues #303 and #307, 2026-12-14)

Two refusals went: `(:default-initargs ...)` in DEFINE-CONDITION, and a
list among the parameters of DEFTYPE.

### `:DEFAULT-INITARGS` in DEFINE-CONDITION (#303, 0.0.161)

- **What it does.** `(:default-initargs :left 0)` gives the key `:left`
  a value for when MAKE-CONDITION is not given it. ERROR, SIGNAL, WARN
  and CERROR make a condition of a type's name through MAKE-CONDITION,
  so they have it too.
- **The form is kept as a function** and called each time a condition
  is made without the key, as an `:initform` is: `(:default-initargs
  :n (incf *count*))` counts those conditions. It sees the variables
  around the DEFINE-CONDITION.
- **The nearest type says it.** A type's own defaults come first, then
  those of the types above it, in the order that the slots are gathered
  in (`%default-initargs`, lisp/boot.lisp). A key that a nearer type
  gave counts as given, so the form of a type further up is not
  evaluated. SBCL answers the same.
- **A default comes before an `:initform`**, as in DEFCLASS: the slot
  has the default's value.
- **A key that fills no slot is refused** when a condition is made, in
  the words that MAKE-CONDITION has for such a key when it is given.
  Two ways:
  - Refuse it. I took this one: MAKE-CONDITION refuses such a key here
    already, and a default that can reach no slot is a mistake in the
    definition.
  - Pass over it, as SBCL does. SBCL passes over such a key when it is
    given, too.
- **A key without a form**, `(:default-initargs :n)`, is refused when
  the definition is expanded. SBCL refuses it too.
- **The same key twice in one option**: the first counts here and the
  last in SBCL. The standard says nothing of it for conditions, and
  calls it an error for DEFCLASS. No test asks for it.

### The parameters of DEFTYPE are a macro's (#307, 0.0.162)

- **What it does.** A parameter of DEFTYPE can be a list, which takes
  an argument apart: after `(deftype pair-of ((first second)) (list
  'cons first second))`, a `(pair-of (integer string))` is a cons of an
  integer and a string. `&key` inside such a list, a dotted list,
  `&aux`, `&body`, `&whole` and `&environment` work as in SBCL.
- **Through DESTRUCTURING-BIND.** The function that DEFTYPE keeps takes
  the arguments as a list and binds the parameters with
  DESTRUCTURING-BIND, which the evaluator and the compiler have. Two
  ways:
  - That one, taken: one place knows a macro's parameters.
  - A walk of the parameters in lisp/clos.lisp that writes a LAMBDA,
    as before, with a LET for each list. It would know the parameters
    a second time.
- **`*` for what is left out**, inside a list as well, as in SBCL:
  `(deftype in-list ((a &optional b)) ...)` has `*` for `b` in
  `(in-list (1))`. `starred-parameters` in lisp/clos.lisp writes `'*`
  after each name that can be left out and says nothing else.
- **`&whole`** is the type as it was written, the name with its
  arguments. DESTRUCTURING-BIND would give the arguments alone, so
  DEFTYPE takes `&whole` off the front and binds it itself.
- **`&environment`** is NIL: TYPEP takes an environment and does not
  look at it. DEFTYPE takes the parameter out and binds it itself.
- **A documentation string** stays where a function has it, before the
  DESTRUCTURING-BIND, so a declaration can come after it.
- **The wrong number of arguments** is DESTRUCTURING-BIND's error:
  `(typep 1 '(pair-of (integer)))` says "DESTRUCTURING-BIND got too few
  arguments". SBCL signals an error too, in other words.

### How I checked them

- **The evaluator's self-test** has three texts more for the defaults:
  what a condition has that is made with a key and without, by ERROR
  and by SIGNAL, below a type that says a default and below one that
  says another; a key without a form; and a key that fills no slot.
  The text that expected the refusal of `:default-initargs` expects
  that of `:metaclass` now.
- **tools/language.txt** has 41 entries more: ten for the defaults and
  31 for DEFTYPE. Three are refusals, which SBCL refuses too. SBCL 2.6.10, SBCL
  2.6.0 and a kernel, compiled and walked, answer each the same.
- **The host tests** make 134,848 checks under SBCL 2.6.10 and
  134,840 under SBCL 2.6.0 in CI's container, and none fails. Eleven
  are new, for DEFTYPE in lisp/clos.lisp: ten held against SBCL's
  answers and one against the answers written out. There lisp/clos.lisp
  runs in SBCL, so the wrong number of arguments has SBCL's words, and
  tools/language.txt asks a kernel for this system's.
- **Planted mistakes.** I planted 14, one at a time: six in the defaults
  and eight in DEFTYPE. The evaluator's self-test stopped the six, and
  tools/language.txt six of DEFTYPE's. Two passed. One was in a key of
  `&key` whose name is a list with a part that can be left out, and an
  entry asks for that now. The other changes no answer: without the
  documentation string taken out, DESTRUCTURING-BIND here takes a
  declaration after a string all the same.
- **The ANSI suite.** 16,953 of its 21,953 tests pass in CI's container,
  where 0.0.160 passes 16,903. The 50 that pass now are in the chapter on
  conditions: the suite defines three of its conditions with
  `:default-initargs`, and every test of those three stopped there. None
  that passed on 0.0.159 stopped.
- **`make test`** passes in 869 s, and `make sanitize` in
  107 s. Two emulated GC stress boots of this build and two of
  main ran at once: 847 s and 862 s against main's 878 and 881, 3% less.
  0.0.160 was 7% less than main. The first pass, which walks the code
  with a collection at every safe point, makes 120,913 collections in
  770 texts, where 0.0.160 makes 105,696 in 767. Native boots of three
  variants say where the 15,217 come from:
  - The three new texts make 5,961.
  - The three lines that give MAKE-CONDITION its defaults make 7,099 in
    the 767 texts that were there. They ask every type above a
    condition's own, for every condition that is made.
  - The other 2,150 are DEFINE-CONDITION's longer expansion.
  - Two cheaper ways to ask did not help. A type that keeps what it
    found until the next definition saves 938. A loop that only a type
    with defaults reaches saves none.

## Jaid loads a file, and a file gets another name (decided for issues #247 and #105, 2026-12-14)

Julio asked for both in one message, with nine other things. Each is a
key in Jaid, and the second needed something of the language first.

### Ctrl-L loads the file that is picked

- **The key is Ctrl-L**, for LOAD. Jaid's other keys are Ctrl and a
  letter as well. Ares has Ctrl-L for its address, in another window.
- **A lisp file is one whose name ends in `.lisp`**, in letters of
  either case. The last row refuses any other file, and says what
  Ctrl-L wants. The issue says "if it is a lisp file", and a text that
  is no Lisp gives an error that says less.
- **LOAD has a thread of its own**, named "loading", as the forms of
  Emma's Ctrl-E have. Jaid waits for it and hears Ctrl-C, which
  interrupts it. The close box interrupts it too, and the window closes
  after. A new size is taken. Emma's loop drops both, and I did not
  change Emma.
- **The last row says** "loaded" and the name, or the file's own name
  and the error's words, or that the file was stopped. What was
  evaluated before an error stays defined, as with LOAD at a prompt.
- **What the file prints goes to the console**, like the forms of
  Ctrl-E. A window for it would be a REPL, which is there already.
- **The list is not read again** after a file is loaded. A file that
  writes into the directory shows after Ctrl-R, like anything that
  another window writes.

### RENAME-FILE

- **The language has RENAME-FILE now.** Until 0.0.163 the manual said
  "A file cannot be renamed", and Jaid moves a file by copying it and
  deleting the one before. A rename that copies would refuse a file
  that the machine has no memory for, would need room for it twice,
  and could not change a name to itself in other letters. So the file
  system renames: CLARA:PROVIDE-FILES takes `:rename`, its eighth
  function.
- **lisp/fat.lisp calls it MOVE-FILE.** The package uses COMMON-LISP,
  where RENAME-FILE is the language's. Its REMOVE-FILE is not called
  DELETE-FILE for the same reason.
- **A new entry first, then the old one is deleted.** A machine that
  stops between the two has the file under both names, which a check of
  the volume says, and never under neither. The other order can lose
  the file's entry. For a name in other letters the two entries have
  one short name between the two writes.
- **A new name without a slash is in the old one's directory.** With a
  directory before it the file goes there, on the same volume: the
  entry is all that moves. Since 0.0.177 RENAME-FILE merges the new
  name with the old one, as the standard says, so the new name takes
  the old type too when it has none ("Pathnames", below).
- **A directory is renamed where it is.** It says in itself which
  directory it is in (`..`). To move it, that has to be written, and a
  directory that would go into itself has to be refused. Nobody asked
  for that.
- **Another volume is refused**, with words that say to copy.
  COPY-FILE and DELETE-FILE do that, and Jaid's Ctrl-X and Ctrl-V.
- **Something of the new name is never replaced.** The error says that
  there is one.
- **Three values**, as the standard says: the new name, what the file
  was found as before, and what it is found as now, the last two as
  PROBE-FILE gives them.

### Ctrl-N renames the file that is picked

- **The key is Ctrl-N**, for name. Other systems have F2, which is two
  keys on a Mac's keyboard.
- **The last row asks, and the answer begins as the name that the file
  has**, since most new names keep a part of the old one. The keys of
  the answer are those of Emma's questions: a character goes to the
  end, Backspace and Delete take the last away, Ctrl-V adds the first
  line of what was copied last, Enter ends it, and Escape and Ctrl-C
  leave it. A line under the place of the next character stands for
  the cursor, and an answer that is too long for the row shows its end.
- **The new name is in the directory that is listed.** A slash in it
  is refused, with words that name Ctrl-X and Ctrl-V.
- **A directory is not renamed from Jaid**, as it is not deleted, copied
  or moved from there. RENAME-FILE at a prompt renames one.
- **Jaid looks first whether there is something of the new name**, and
  says so. RENAME-FILE would refuse it here. Under SBCL, where the
  tests run Jaid, it would replace the file.
- **Jaid's move still copies**, on one volume as well (issue #526).

### Where it differs from SBCL

- RENAME-FILE merges nothing: `(rename-file "/a/b.txt" "c")` makes
  `/a/c`, where SBCL makes `/a/c.txt`.
- It refuses a new name that something has, where SBCL replaces a file.

### What I left

- Jaid still moves a file on its own volume by copying it (issue #526).
- Jaid renames no directory (issue #527).
- RENAME-FILE keeps a directory in the directory that it is in (issue
  #528).
- Emma loses a click on its close box, and a new size, while Ctrl-E runs
  forms (issue #529). I tried that at a kernel.
- What a loaded file prints goes to the serial port, like what the forms
  of Ctrl-E print (issue #391).
- Pathnames: seven tests of the ANSI suite for RENAME-FILE want
  MAKE-PATHNAME or `#P`.

### How I checked it

- The host tests rename a file on volumes of the kinds 12, 16 and 32,
  and look at the bytes of the volume after each: a short name, a long
  one, the file's own name in other letters, another directory, and a
  directory with what is in it. 134,990 checks under SBCL 2.6.10 and
  134,982 under SBCL 2.6.0, none failed.
- A disk stops at every request of three renames, one at a time. The
  file is under one of its two names after each, or under both, and
  holds what it held.
- The two keys are typed in a window of Jaid's on the host and at a
  kernel (tools/session.txt), where the three machines of `make test`
  have volumes of the three kinds. A file that does not end is stopped
  with Ctrl-C and with the close box on the host.
- tools/volumes.txt asks RENAME-FILE across two volumes.
- `make test` passes in 883 s, `make sanitize` in 108 s,
  and the ANSI suite passes 16,955 of 21,953 tests, two more than
  0.0.162.
- I planted 32 mistakes, one at a time, in lisp/fat.lisp, lisp/boot.lisp
  and lisp/jaid.lisp. The host tests stopped 28 and the kernel's
  sessions four. Two passed at first, and a check asks for each now: a
  window that gets another size while a file loads, and a file that
  Ctrl-N names as it is named, in other letters.
- The host's THREAD-ALIVE-P (lisp/host/clara.lisp) was an error for a
  thread that MAKE-THREAD had listed and not started yet. A test that
  waits for the thread of a file found one so, once. Such a thread is
  alive now.

## The bar has the title of every window (decided for issue #419, 2026-12-14)

Julio's issue: "Keeps track of open windows in the window manager bar,
even if the window is not minimized." And: "Clicking on a window on the
bar will bring that window to the foreground and into focus."

- **Every window has a place in the bar**, on the screen or not. The
  places are the ones that the minimized windows had (issue #99):
  between the button and what the right-hand end says, 144 pixels each
  at the most, and narrower when there are more windows than the bar
  has room for at that.
- **The titles stand in the order in which the windows were opened.**
  The titles of the minimized windows stood in the order in which they
  left the screen, which says nothing of a window that never left.
  From the top down, every click would move every title. As opened, a
  title stays where it is until a window that was opened before its own
  closes, so it is found where it was. `*made*` has that order already,
  the newest first, and the bar reads it (`bar-windows`): there is no
  second list to keep in step.
- **The ground says where the window is.** The title of the window that
  has the focus stands on the lit ground of its band, in the band's
  letters. The others on the screen stand on the dim ground of theirs.
  A window that was minimized has no band, and its title stands on the
  bar's own ground, as it did. So the bar says which window is typed
  into, and which windows a click brings back to the screen.
- **A click on a title brings its window to the top**, where it has the
  focus: `raise` for a window on the screen, `come-back` for one that
  was minimized.
- **A click on the title of the window that is on top changes
  nothing.** Other systems minimize the window then. Here the `-` of
  the band does that, and a second click by mistake would put away what
  the first brought up.
- **`minimized-windows` keeps its order**, the window that has been away
  longest first. That was the order of the titles, and the manual said
  so. It says what the order is now.
- **The bar is drawn again when the focus moves.** `raise`, `unlink`
  and `open-window` say `bar-damaged`, as whatever changed a title did.
- **A place of 12 pixels or less has its line and nothing else**, as
  before. It is still clicked.

### What I left

- With many windows the titles share the bar's room and are cut short,
  and a screen that leaves no room has none (issue #368). Every window
  has a title there now, so that comes sooner than it did.
- No key goes through the titles, or brings a window back (issue #365).

### How I checked it

- The host tests hold every pixel of the screen against a rule after
  each thing that they do (`wrong-pixels`). The rule's `bar-places` gives
  each title its place and its ground, and `bar-rule` the pixels of the
  bar. New tests open, minimize, raise, rename and close windows, click
  their titles, and look at the order and the grounds after each.
  135,008 checks under SBCL 2.6.10 and 135,000 under SBCL 2.6.0, none
  failed.
- The walk of random steps clicks in the bar. Its count of clicks that
  brought a window back fell under what the test asks, since most
  titles are of windows on the screen now.
  The walk counts the clicks that bring a window to the top as well, is
  200 steps long, and begins from a seed with which it comes to all of
  it. With 25 seeds at that length no pixel was wrong at any of the
  2,500 looks.
- tools/session.txt clicks titles at a kernel, on the three machines of
  `make test`: the title of a window under another, and of one that was
  minimized. It reads the ground of each title from the screen.
- I planted 19 mistakes in lisp/windows.lisp, one at a time. The host
  tests stopped 18. A ground in a place of 7 to 12 pixels passed, and
  the test of narrow places has such places now.
- That test failed in CI's container the first time: SBCL's name is
  longer there, and left the bar less room. The bar says a name of the
  tests' own in that test now, as it does for the walk.
- `make test` passes in 895 s and `make sanitize` in 113 s.

## A line begins where its form has it, and guides (decided for issue #324, 2026-12-14)

Julio's issue: "The REPL and Emma should automatically know how to indent
forms according to their types based on convention." And: "Indent guides
should be drawn to help the user with alignment when working with long
forms (but always draw indent guides) in a subdued color to not distract
from the content."

- **The convention is three rules**, by the innermost form that is
  still open where the line begins (`clara.syntax:indentation`). A form
  with a body has its body 2 columns in from the parenthesis, and what
  comes before the body 4. A call of anything else has the line under
  its first argument when that stands in the line of the name, and
  under the name when it does not. A list that begins with no name has
  the line under its first thing.
- **Which forms have a body is a table**, `clara.syntax:*indents*`: the
  name, in small letters and without a package, and how many things
  come before the body. A name that is not in it and begins with `def`,
  `with-` or `do-` has one thing before its body. So a macro of the
  user's own is one `push`. I did not ask the macro for its `&body`: a
  text is laid out before it is evaluated, and the editor lays out what
  the world has no macro for yet.
- **`cond` and `loop` have no body.** What follows either in its line
  is where the next line begins, and with nothing there the next line
  begins 2 columns in.
- **A function of `flet`, `labels` or `macrolet`** is laid out like a
  `defun` without the word: its parameters 4 in, its body 2.
- **Nothing is read.** The text is gone through as `scan` goes through
  it, for where the things of a form begin (`things`, `thing-end`). The
  reader stops at a form that is not finished, which is every form that
  a line goes on in, and it interns what it reads.
- **In a REPL window the line is given the blanks**, as if they had
  been typed (`first-blanks`, and BEGIN of
  `clara.console:read-edited-line`). They are the line's own: Backspace
  takes them back, the form is read with them, and the arrow up brings
  the line back with them. A wider prompt would have kept them out of
  the text, and a form that the arrows bring back would have lost its
  shape.
- **The blanks are counted in the window, not in the text.** The lines
  of a form stand behind prompts that are not all as wide: `> `, `0] `,
  and the two blanks before a line that goes on. The terminal knows
  where it drew each parenthesis, and has the line begin where the
  convention has it on the screen (`under`).
- **A row keeps 8 cells.** The line is given no more blanks than leave
  the row that many: a narrow window would have nothing left to type
  in.
- **A line that goes on inside a string is given no blank.** A blank is
  part of the string there. Emma begins such a line as far in as the
  line that it comes from, as before.
- **A line that is pasted keeps its own blanks.** `paste` puts a code
  of its own before each line that follows another (`+pasted+`), and
  that line loses the blanks that it was given. Without it a form that
  was copied out of a file would be indented twice.
- **Ctrl-D in a line that holds only the blanks it was given** says
  what it says at the start of a line: no more is coming.
- **Emma's Enter** begins the new line where the convention has it, and
  what the cursor stood before goes there without the blanks that it
  began with. After the line that closes the last open form the new
  line begins at the margin, where the next form begins. Outside every
  form it begins as far in as the line that it comes from, as before: a
  text that is no Lisp keeps what it had.
- **Tab is what it was**, spaces up to the next multiple of eight. No
  key lays out a line that is there already.
- **A guide is a line one pixel wide**, down the left-hand edge of the
  cell under an opening parenthesis, in each line under it that begins
  with blanks there, and through a line that has nothing but blanks. It
  ends with the line that closes the parenthesis. So the guides of a
  line are the parentheses that are open where the line begins, which
  `scan` knows already.
- **The colour is `clara.syntax:*guide*`**, (70 64 100): a little
  lighter than the paper, (30 27 46), and darker than the hint. NIL
  does without guides.
- **"Always draw indent guides."** Emma draws them in every line of an
  open form, long or short. A REPL window draws them in the lines that
  it reads, which are the lines of it that are in a form.
- **In a terminal a guide is a blank that has a colour.** The rows keep
  the colours of their cells already, through a scroll, Page Up and a
  window that is drawn again. Nothing else gives a blank a colour, so
  nothing new is kept.
- **`indentation` gives the parenthesis as a second value.** The
  terminal needs it to count in the window.
- **The serial console and the screen of the first prompt are as they
  were.** A form that is sent to the serial port, by a terminal's paste
  or by the sessions of `make test`, has its own blanks, and a serial
  line cannot tell a paste from typing.

### What I left

- No key of Emma lays out a line that is there already (issue #530).
- The console of the first prompt and the serial port give a line no
  blanks (issue #531).

### How I checked it

- The host tests make 135,360 checks under SBCL 2.6.10 and 135,352 under
  SBCL 2.6.0 in CI's container, and none fails. 352 are new.
- A table has 110 texts and where the line after each begins
  (`begins-at`): forms with a body, calls, lists of things, `cond` and
  `loop`, the functions of `flet`, strings, comments, and forms inside
  forms.
- A terminal with room for the blanks reads forms of two and three
  lines: the blanks that the line is given, its guides, Backspace
  through the blanks, Ctrl-D, a string, prompts of other widths before
  the lines, a paste, and no colour for the guides. The tests that typed
  forms of several lines into the terminal of 10 columns hold the 2
  blanks that it has room for.
- Emma's tests press Enter in forms with a body, calls and lists, in the
  middle of a line, in a string and behind a comment, and look at the
  guides in a window that shows the text from further right and further
  down.
- `editor-guides` asks SBCL's reader where the guides of an editor's
  window are, and `editor-wrong` holds every cell against that. The
  second editor of the tests does Enter the slow way, from the start of
  the text. The walk of 700 random keys has to come by more than 1,200
  guides and more than 15 lines that Enter began inside a form (on the
  Mac 2,476 and 34), and the two editors were never apart.
- tools/session.txt has two entries more. The three machines of `make
  test` type a form of two lines into the REPL window and into Emma, and
  look at the blanks, the guide and the history. The machines that start
  from the image have the two lines in their history, and go past them
  with the arrow up (tools/resumed.txt).
- The manual's new examples are typed on a kernel with the rest of it.
- `make test` passes in 882 s, and `make sanitize` in 106 s.
- I planted 45 mistakes in lisp/syntax.lisp, lisp/emma.lisp,
  lisp/terminal.lisp and lisp/console.lisp, one at a time, and the host
  tests notice each. Two passed at first: a list of things whose next
  line always began behind its parenthesis, and a first argument that
  counted whatever line it stood in. The table has texts for both now.

## Packages, characters, streams, bytes and rounding, and a long sum that Ctrl-C stops (decided for issues #498, #407, #231, #383, #504, #503, #497, #405, #518 and #487, 2026-12-16)

Julio asked for ten issues at once. Eight add what Common Lisp has and
this Lisp refused, one is a bug in the long integers, and one is a bug
in CI. The first nine are a version each, 0.0.167 to 0.0.175. The
tenth changes nothing in the system.

### Packages (#498, 0.0.167)

- **What is there now.** IMPORT, SHADOW, SHADOWING-IMPORT, UNINTERN,
  UNEXPORT, RENAME-PACKAGE, PACKAGE-NICKNAMES,
  PACKAGE-SHADOWING-SYMBOLS, FIND-ALL-SYMBOLS, DO-EXTERNAL-SYMBOLS,
  DO-ALL-SYMBOLS and WITH-PACKAGE-ITERATOR. DEFPACKAGE takes `:shadow`,
  `:shadowing-import-from`, `:import-from`, `:intern`, `:size` and
  `:documentation` beside the three options that it had.
- **A package has a list of its shadowing symbols** (`shadowing` in
  `struct lisp_package`, kernel/lisp/lisp.h). A symbol on it stands
  before every symbol of its name that a used package offers. A saved
  world holds the list, so the image's format is 15
  (kernel/lisp/image.c), and a world that 0.0.166 saved is made anew
  from the files.
- **What changes a package is in C**: `lisp_import`, `lisp_unintern`,
  `lisp_unexport` and `lisp_intern_own` in kernel/lisp/symbol.c, with
  their primitives in kernel/lisp/builtin.c, beside INTERN and EXPORT.
  What only reads is Lisp, in lisp/boot.lisp, over one primitive:
  `%PACKAGE-PART` lists the internal, the external or the inherited
  symbols of a package.
- **Two symbols of one name are an error, and nothing changes.**
  IMPORT of a symbol whose name the package has for another, and
  UNINTERN of a shadowing symbol that hid two symbols of used packages,
  signal a PACKAGE-ERROR. Two ways:
  - Refuse, and offer no restart. I took this one. USE-PACKAGE did so
    already. The conflict is found in C, and a restart has to be
    offered from Lisp.
  - SBCL's restarts, which keep one symbol or the other. That is #532.
- **EXPORT still does not look** at the packages that use the package
  (#534, done in 0.0.310). I put the check in, and the world did not
  load: lisp/clos.lisp
  exports NUMBER from COMMON-LISP after lisp/compiler.lisp has read a
  `number` of its own. The files of the world have to be put in order
  first, so the check came out again.
- **The system's packages keep what they have.** UNINTERN, UNEXPORT and
  a SHADOWING-IMPORT that would push a symbol out are refused in
  COMMON-LISP, CLARA and CLARA.UNSAFE, whose symbols every file of the
  world reads by name. Those three, KEYWORD and COMMON-LISP-USER keep
  their names, as DELETE-PACKAGE deletes none of the five. SBCL has
  package locks for that, and asks before it goes on. KEYWORD takes no
  symbol from elsewhere, since a symbol there is a keyword and its own
  value, and UNEXPORT leaves a keyword external.
- **An inherited symbol that is hidden is none.** DO-SYMBOLS and
  WITH-PACKAGE-ITERATOR with `:inherited` pass over a symbol of a used
  package when the package has a symbol of its own by that name.
  FIND-SYMBOL does not find it there either.
- **WITH-PACKAGE-ITERATOR makes its list first.** `%package-entries`
  gathers a symbol, its kind and its package for every symbol that is
  asked for, and the name is a MACROLET that takes the next one off.
  A package that changes inside the body does not change what the
  iterator gives. The standard leaves that open.
- **DEFPACKAGE finds everything before it makes anything.** It looks up
  the symbols of `:shadowing-import-from` and `:import-from` and the
  packages of `:use` before it makes the package. A form that names
  what is not there leaves no package behind, as in SBCL. Then the
  options act in the standard's order: shadow, shadowing import, use,
  import, intern, export. `:size` is read and dropped, and so is
  `:documentation`: DOCUMENTATION is not there (#270).
- **RENAME-PACKAGE to a name that another package has** is a
  PACKAGE-ERROR, and the package keeps its names. With its own name it
  changes the nicknames alone.

### Float constants (#407, 0.0.168)

- **Thirty-two DEFCONSTANTs in lisp/boot.lisp.** For each of SHORT,
  SINGLE, DOUBLE and LONG: the most positive and the most negative
  float, the least positive and the least negative, those two
  normalized, and the two epsilons. A short float is a single float
  here and a long one a double, so sixteen values have two names each.
- **The file has the digits**, `3.4028235e38`, `1.0e-45`,
  `5.960465e-8`, and the reader makes the nearest float of each. Two
  ways:
  - Digits, which I took. The reader and the printer are held against
    SBCL already, and the self-test holds each constant against a sum
    that defines it.
  - Bits put together in C. That needs a primitive that nothing else
    wants before DECODE-FLOAT comes (#406, there since 0.0.181).
- **An epsilon is the standard's**: the smallest float that changes 1.0
  when it is added, and for the negative one when it is taken off. SBCL
  has the same numbers.

### Comparisons of characters (#231, 0.0.169)

- **Twelve functions in C over one loop** (`compare_characters`,
  kernel/lisp/builtin.c): CHAR=, CHAR/=, CHAR<, CHAR>, CHAR<= and
  CHAR>=, and the six that pass over the case, CHAR-EQUAL to
  CHAR-NOT-LESSP. Each takes one character or more. CHAR/= and
  CHAR-NOT-EQUAL hold every pair against each other, and the others
  each character against the next.
- **CHAR= and CHAR< were two lines of Lisp** over CHAR-CODE, for two
  characters. Now the error names the function: `(char= #\a 1)` says
  that CHAR= wants a character, where CHAR-CODE said so before. Every
  argument has to be a character, also after the answer is settled, as
  in SBCL.
- **The case is ASCII's**, as everywhere here (#205): `(char-equal
  #\λ #\Λ)` is NIL, and T in SBCL.

### CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR (#383, 0.0.170)

- **CHARACTER** takes a character, or a string or a symbol of one
  character. Anything else is a TYPE-ERROR, an integer too.
- **CHAR-INT is CHAR-CODE.** A character has nothing but its code.
- **CHAR-NAME and NAME-CHAR go by the reader's table**
  (`lisp_character_names`, kernel/lisp/read.c), which the printer
  writes from too. So `#\Space`, CHAR-NAME and NAME-CHAR agree. A
  control character that the table does not name is `U+` and its code,
  as the printer writes it and the reader takes it back.
- **A character that ink shows has no name**: `(char-name #\a)` is
  NIL. SBCL gives Unicode's name, `"LATIN_SMALL_LETTER_A"`. Two ways:
  - No name, which I took. The standard asks for names of the
    characters that are not graphic, and the kernel has no table of
    Unicode's names.
  - Unicode's names, some 150,000 of them in the kernel or in a file.
- **NAME-CHAR** takes a name in capitals or in small letters, and a
  symbol or a character where a string goes. A name that nothing has is
  NIL.

### READ-SEQUENCE and WRITE-SEQUENCE (#504, 0.0.171)

- **Characters, like every stream then.** Since 0.0.178 a stream of
  bytes gives and takes integers ("Bytes, and where a stream is",
  below).
  READ-SEQUENCE fills a string, a vector or a list from `:start` to
  `:end` and gives the place behind the last element that it wrote.
  WRITE-SEQUENCE writes that part and gives the sequence.
- **READ-SEQUENCE copies from the stream's text** with REPLACE, as much
  as is there, and asks for more when it runs out (`%more`): a file
  comes in blocks and the console in lines. It does not call READ-CHAR
  for every character.
- **An element that is no character** stops WRITE-SEQUENCE with a
  TYPE-ERROR (`%written-character`).
- **A stream, and not T or NIL.** The standard asks for a stream there
  and no designator, and SBCL refuses T too.

### Concatenated and echo streams (#503, 0.0.172)

- **Two more kinds of the stream that reads text.** A stream here has
  a text, a place in it, and a way to fetch more when the text runs out
  (`%more`, lisp/boot.lisp). A concatenated stream fetches from the
  first of its streams and drops that one at its end. An echo stream
  fetches from its input stream. So every function that reads works on
  both and knows neither: READ, READ-LINE, READ-CHAR, PEEK-CHAR,
  UNREAD-CHAR, LISTEN, READ-CHAR-NO-HANG and READ-SEQUENCE.
- **They fetch one character at a time** (`%pull`), where a file
  fetches a block. A character that nobody has read stays with the
  stream that it came from, so a program reads a form through the
  outer stream and goes on reading from the one underneath. READ and
  READ-LINE fetch the rest of a line at once. Two ways:
  - One character, which I took. The standard describes it so, SBCL
    does it, and the ANSI suite reads from the streams underneath
    afterwards.
  - A block, as a file. That is quicker, and takes from the streams
    underneath what nobody asked for.
- **An echo stream writes a character when it is read**, and not when
  it is fetched. `end` says how far the echo has come (`%read-to`). A
  character that PEEK-CHAR looked at is echoed when READ-CHAR takes
  it, and one that UNREAD-CHAR put back is not echoed again.
- **Closed, both find their end.** Reading a closed stream is an
  END-OF-FILE here, as with a string stream. SBCL signals a
  CLOSED-STREAM-ERROR. The condition names the outer stream, and SBCL's
  the one underneath.
- **An echo stream is no TWO-WAY-STREAM.** The standard has the two
  side by side. SBCL makes the echo stream a kind of the other.
- **CONCATENATED-STREAM and ECHO-STREAM are classes** below STREAM
  (lisp/clos.lisp), and the printer writes the kind's name.
- **INTERACTIVE-STREAM-P asks the stream underneath**: the first that a
  concatenated stream has left, and an echo stream's input.

### Bytes of an integer (#497, 0.0.173)

- **Eight functions of Lisp** in lisp/boot.lisp, over ASH and the
  functions that combine bits: BYTE, BYTE-SIZE, BYTE-POSITION, LDB,
  LDB-TEST, DPB, MASK-FIELD and DEPOSIT-FIELD.
- **A byte specifier is a cons** of the size and the position, as in
  SBCL. The standard says only that BYTE makes one. A size or a
  position that is below zero or no integer is a TYPE-ERROR.
- **LDB and MASK-FIELD are places.** `(setf (ldb byte place) value)`
  evaluates the byte specifier, then the place's own forms, then the
  value; it writes the place and gives the value. SETF knows the two by
  a property of the name, `%deposits`: DPB for LDB and DEPOSIT-FIELD
  for MASK-FIELD. INCF, ROTATEF, SHIFTF and PSETF go the same way
  (`%place`). Two ways:
  - A branch in SETF, which I took. SETF has one for every kind of
    place here.
  - DEFINE-SETF-EXPANDER, which is not there (#513).
- **The place inside has to be one that SETF writes.** GETF is none
  yet (#494; it is one since 0.0.176).

### ROUND, CEILING and the four that give a float (#405, 0.0.174)

- **In C, beside FLOOR and TRUNCATE.** One function divides for all
  eight (`quotient_and_remainder`, kernel/lisp/builtin.c). It is told
  which way to round (`enum lisp_rounding`, kernel/lisp/lisp.h) and
  what to give: both values, what is left over for MOD and REM, or the
  quotient as a float.
- **Rationals: FLOOR first**, and one step up where the way asks for
  it (`rounded_up`). CEILING goes up when something is left over. ROUND
  goes up when twice what is left over is more than the divisor, or as
  much and the quotient odd. The sums are exact.
- **Floats: the quotient is rounded to a whole float** in
  kernel/lisp/float.c (`lisp_float_whole`, which rounded two ways and
  rounds four), and what is left over is the number less the divisor
  times that. Those are SBCL's steps. 760 forms, fixed ones and ones
  that chance wrote, come to SBCL's answers to the last digit.
- **FFLOOR, FCEILING, FTRUNCATE and FROUND** give the quotient as a
  float: a double float when an argument is one, a single float
  otherwise, for two rationals too. A zero keeps the sign of the
  division: `(ftruncate -1 2)` and `(ffloor 0 -5)` are -0.0, as in SBCL.
- **A quotient of two rationals that no single float holds** is a
  FLOATING-POINT-OVERFLOW.

### A long sum that Ctrl-C stops (#518, 0.0.175)

- **The first of the issue's four ways.** The long loops of
  kernel/lisp/integer.c ask once for every row whether the thread was
  told to stop, or Ctrl-C was typed where it reads (`given_up`). Then
  the sum gives up as it does when the heap is full: it returns NIL
  with the error under way, and what it made is garbage. The loops are
  the product's, the division's, the printer's and the reader's. ISQRT,
  GCD and EXPT are made of the first two.
- **It is no safe point.** `lisp_break_point` (kernel/lisp/eval.c) is
  the part of a safe point that a sum can come to. The thread is
  stopped or interrupted there; no other thread gets a turn and nothing
  is collected. `lisp_thread_told` (kernel/lisp/thread.c) is that part
  of `lisp_thread_safe_point`, taken out. A sum holds objects that
  nothing else knows of, and a collection there would lose them.
- **A sum that nobody stops pays a look at one word a row**:
  `lisp_attention`, which a tick of the timer sets.
  Three products of an integer of 954,243 digits take 15.0 s with it and
  14.9 s on 0.0.166, and one run differs from the next by more. Three
  divisions, three prints and three reads take the same on both, to a
  tenth of a second.
- **A thread on its way out gives up the next sum at its first row.**
  The printer goes through an object twice, the first time for the
  length of the text. `(prin1-to-string x)` took Ctrl-C in the first
  pass and then ran the second to its end, as long as the first was
  going to be. So the break point leaves `lisp_attention` set while the
  thread unwinds, and says no to every sum on that way.
- **And it makes nothing on that way.** `lisp_integer_digits` looks
  before it makes room for the digits. The printer goes on to the next
  integer of a list after one gave up, and nothing is collected inside
  a primitive. A list of a hundred integers of 630,000 digits left 3 MiB
  for each, twice, and x86_64 could not save its world afterwards
  (#536). GENSYM asks for the digits once, so the session stops a
  GENSYM too: there the look between two rows is the only one.
- **The session collects after its sums.** The five entries leave the
  heap 16,567 KiB long where it had 9,492, and the next collection is
  due when as much again has been made as is in use. What the entries
  after them defined lay behind those 7 MiB, and the first boot saved
  its world 1.7 MiB longer. The x86_64 boots share one disk of 34 MiB.
  With the kernels that check themselves the upgrade boot had no room
  there for its second system: "the volume is full: 2412 clusters are
  wanted, and 2408 are free", in the first run of this pull request's
  checks. One entry behind the sums, `(plusp (cl::%collect))`, frees
  them at once. The heap has its 9,492 KiB again, and the world is as
  long as without the sums. What somebody at the prompt has of this is
  #538, and the room that the upgrade boot has left is #539.
- **What it leaves** is #533. The other threads wait for a long sum as
  they did. The window manager is one of them, and it hears the keys of
  a window: a sum that was typed in a REPL window does not get its
  Ctrl-C before it is done. A safe point inside the loops would let the
  others run, and needs every pointer of a sum where the collector
  finds it. Sums in pieces from Lisp go with the faster ways of #519. A
  cap on an integer's length is something that SBCL does not have.
- **Julio's to confirm.** The issue names four ways and picks none.

### The install step of CI (#487, no version)

- **tools/ci-install.sh** runs `apt-get update` and `apt-get install`
  for the packages that it is given. When that fails it waits twenty
  seconds and tries again, three times in all. The six install steps of
  the four workflows call it.
- **After the third failure it says why.** When apt knows no package of
  a name, the script writes an error annotation: the runner has no
  source for these packages, issue #487, run the job again. Then it
  prints `apt-cache policy`, which lists the sources that the runner
  has.
- **The issue has three ways**: leave it, try again, say what it was. I
  took the second and the third together. A job that fails all the same
  takes a minute longer. Whether a second try helps on such a runner is
  not known: the failure has come once, and nothing brings it about.
- **Julio's to confirm**, as with #518.

### What I left

- #532: a name conflict offers no restart.
- #534: EXPORT does not look at the packages that use the package
  (done in 0.0.310).
- #533: the other threads wait while a long sum runs, and a sum that
  was typed in a window does not hear Ctrl-C.
- #535: a long list of long integers fills the heap while it is
  printed. 0.0.166 does that too.
- #536: after a primitive filled the heap, x86_64 has no page frames
  for an image of it. I found no way to see it on 0.0.166, and not
  where the frames are.
- #538: what is kept after a long computation lies behind it, and the
  world is saved that long. 0.0.166 does that too.
- #539: the upgrade boot of the x86_64 kernels that check themselves has
  about 1.5 MiB left on its disk. These nine versions took 1.1 MiB.
- #205 and #382: a letter beyond ASCII has no case, for CHAR-EQUAL and
  its five as for CHAR-UPCASE.
- #270: DOCUMENTATION, which would keep what DEFPACKAGE's
  `:documentation` says.
- #505: READ-BYTE and WRITE-BYTE, and with them READ-SEQUENCE and
  WRITE-SEQUENCE of bytes (there since 0.0.178).
- #406: what takes a float apart (there since 0.0.181). #494: GETF as
  a place, inside LDB's as anywhere (there since 0.0.176).

### How I checked them

- The host tests make 135,644 checks under SBCL 2.6.10 and 135,636 under
  SBCL 2.6.0 in CI's container, and none fails. 284 are new.
- tools/language.txt has 132 entries more. SBCL answers each as it is
  written there, and a kernel of `make test` types them. The tests run a
  form more than once in one world, so an entry that makes packages
  deletes them before it ends.
- The self-test has 14 texts more, seven for the evaluator and seven
  that are compiled first. Each of the eight additions has one at least.
- 760 forms of ROUND, CEILING and the four that give a float, fixed ones
  and ones that chance wrote, come to SBCL's answers.
- The ANSI suite passes 17,914 of its 21,953 tests in CI's container,
  where 0.0.166 passes 16,955: 959 pass that did not, and none is lost.
  A run before it counted one less: one test's answer depends on the
  run.
- tools/session.txt has nine entries more. The three machines of `make
  test` start a product, a division, a GENSYM, a print and a read of
  long integers, each in a loop, and type Ctrl-C. A variable shows
  afterwards that no sum came to its end, and the last entry collects.
- I took each look out of kernel/lisp/integer.c in turn, and the break
  point's part for a thread on its way out, and booted each of the six.
  Two passed at first. Without the break point's part, the print that
  ran to its end took 37 s more: the session prints one integer a
  hundred times now, and that boot runs out of its time. That print left
  x86_64 no memory to save its world, which is why the digits look
  before they make room. Without that look the x86_64 boot fails, and
  the AArch64 one does not. And with that look, nothing missed the one
  between two rows of the digits: the session stops a GENSYM now, which
  asks for the digits once.
- I planted 43 mistakes in kernel/lisp/builtin.c, kernel/lisp/float.c
  and lisp/boot.lisp, one at a time: 12 in the packages, 4 in the
  constants, 6 in the characters, 5 in the sequences, 5 in the streams,
  5 in the bytes and 6 in the rounding. Four passed at first: a
  DEFPACKAGE that left its package behind, a symbol that
  FIND-ALL-SYMBOLS listed twice, a line that took more from the stream
  underneath than its own, and another wording for WRITE-SEQUENCE's
  refusal. tools/language.txt has entries for the first three now, and
  the self-test holds the wording. The self-test notices 35 of the 43,
  and tools/language.txt 8.
- The manual's new examples are typed on a kernel with the rest of it.
- `make test` passes in 909 s, and `make sanitize` in 115 s.
- The first run of the checks on GitHub failed in one job of twelve,
  the x86_64 kernels that check themselves, at the upgrade boot: its
  disk was four clusters short. `make test-x86_64 SANITIZE=undefined`
  failed there on the Mac too, 40 clusters short, where 0.0.166
  passes. With the session's collection it passes, and the six
  mistakes that I planted in the long sums are noticed as before.
- I ran the script in throwaway containers of CI's image. With the
  sources as they are it installs at the first try. With none it tries
  three times, writes the annotation and fails. With sources that come
  back before the second try it warns once and installs. With an install
  that fails for another reason it says that apt knows every package by
  name.
- On GitHub ci.yml, sanitizers.yml and ansi.yml ran from a probe branch,
  which is deleted. The install step of all eleven jobs passed, in 6 to
  40 s, where the five of main's last CI run took 9 to 31. site.yml puts
  the website out, so I did not start it. Its step is the same line, and
  runs first when this is merged.

## SETF of GETF (decided for issue #494, 2026-12-16, 0.0.176)

`(setf (getf plist indicator) value)` sets a property of the list in a
place. Julio met the gap with the `update` function in the third
chapter of Practical Common Lisp.

- **SETF knows GETF by name.** `%setf` and `%place` (lisp/boot.lisp)
  each have a branch for a GETF, beside the one for LDB and MASK-FIELD.
  The issue names three ways:
  - The branch, which I took. It is the smallest change, and SETF has
    a branch for every kind of place here.
  - DEFINE-SETF-EXPANDER and GET-SETF-EXPANSION, which is how the
    standard describes such a place. They are not there (#513). When
    they come, this branch becomes GETF's expander.
  - Leave GETF as it was. A program then puts the indicator in front
    of the list itself, and loses the case where the list has it.
- **SETF writes the value into the list when the list has the
  indicator.** `%putf` puts it into the cons after the indicator and
  gives the same list. When the list has not got the indicator, `%putf`
  gives a new list: the indicator, the value, then the old list. SBCL
  does both the same way.
- **SETF always writes the place inside**, with the same list too. The
  standard says that SETF reads and writes it. So the place inside has
  to be one that SETF writes: a variable, a CAR, an AREF, a
  SYMBOL-PLIST, another GETF. A field of LDB can hold a GETF now, which
  0.0.173 left open.
- **The order.** SETF evaluates the forms inside the place first, then
  the indicator, the default and the new value, each once. Then it
  reads the place and writes it. The ANSI suite holds that order
  (SETF-GETF.ORDER.2). SETF evaluates the default and does not use it.
  INCF, PUSH and the other macros read the property with it.
- **SETF gives the new value**, as it does for every place.
- **A GETF with no indicator, or with more than a default, is no such
  place.** SETF says that it does not know the place, as it says of any
  form that it cannot write.
- **A GETF of FLET or LABELS is no such place either.** What SETF knows
  of a name is about the function that the name has everywhere
  (`%known`). SBCL cannot be asked: it refuses the FLET.
- **A list that ends after an indicator is refused** when SETF comes to
  that indicator, with RPLACA's TYPE-ERROR. SBCL refuses it too.

### How I checked it

- I typed the chapter's 39 forms at a kernel. 0.0.175 stops at the call
  of `update`, and 0.0.176 answers every form as the book has it.
- tools/language.txt has 14 entries more, which SBCL 2.6.10 and SBCL
  2.6.0 answer as they are written there. The self-test has one text
  more.
- A copy of Julio's machine's disk took 0.0.176 as an upgrade, and his
  own `update` set both ratings there.
- The ANSI suite passes 17,926 of its 21,953 tests, twelve more than
  0.0.175, and loses none: the ten of GETF as a place, PSETF.33 and
  ROTATEF.33.
- I planted 22 mistakes in lisp/boot.lisp, one at a time. The
  self-test notices 17 and the new entries of tools/language.txt five.
  One passed at first, a GETF with four arguments that was taken for a
  place, and an entry holds both wrong lengths now.

## Pathnames (decided for issue #423, 2026-12-16, 0.0.177)

A pathname is the name of a file as an object: `(pathname
"/home/notes.txt")` answers `#P"/home/notes.txt"`, and
`pathname-directory`, `pathname-name` and `pathname-type` take it
apart. Julio is working through Practical Common Lisp at the prompt,
and its chapters 14 and 15 are about files and pathnames. ASDF (#358)
is built on them too.

- **A pathname is an object, and not a string.** The issue names two
  ways:
  - The functions on strings: PATHNAMEP would be STRINGP, and `#P`
    would read a string. It is the smaller change, and it answers
    `(pathname "/home/notes.txt")` with a string, where every Lisp and
    the book answer with `#P"/home/notes.txt"`.
  - The object, which I took. `#P`, the class PATHNAME and PATHNAMEP
    need it, 540 tests of the ANSI suite stopped there, and ASDF
    compares pathnames and takes them apart.
- **The structure.** PATHNAME (lisp/boot.lisp, "Pathnames") has eight
  slots: the host, the device, the directory, the name, the type, the
  version, the namestring, which MAKE-PATHNAME and PATHNAME work out
  once, and whether that string reads back as the same pathname. The
  printer writes `#P` and the namestring, and the string alone for
  PRINC (kernel/lisp/print.c). The reader calls PATHNAME for a string
  after `#P` (kernel/lisp/read.c). The class is a built-in class below
  T, as on SBCL, and no structure class.
- **A pathname whose namestring spells another pathname is not written
  under `*PRINT-READABLY*`.** `(make-pathname :type "txt")` has a type
  and no name. Its namestring is `.txt`, which reads back as a name and
  no type. PRINT-NOT-READABLE is what SBCL signals too. MAKE-PATHNAME
  and MERGE-PATHNAMES hold the namestring of what they make against
  its parts; a pathname that was read from a string needs no such look.
- **How a name is taken apart.** In `2:/home/notes.txt` the device is
  `"2"`, the volume before the colon. The directory is `(:ABSOLUTE
  "home")`; a name that begins with no slash has a `:RELATIVE` one.
  The type follows the last dot, and a name that begins with its only
  dot, `.emacs`, has none. A `*` is `:WILD`, a directory `**` is
  `:WILD-INFERIORS` and a directory `..` is `:UP`. Two slashes in a
  row count as one, and a directory `.` stays a string. SBCL answers
  all of these the same way.
- **A name with a star in the middle keeps its string.** `a*b.lisp`
  has the name `"a*b"`, where SBCL makes a pattern object of it.
  WILD-PATHNAME-P and PATHNAME-MATCH-P read the star in the string.
- **The version is `:NEWEST` for a name with a file in it, and EQUAL
  passes over it.** SBCL does both. No file system here keeps
  versions. If EQUAL looked at the version, a pathname from
  MAKE-PATHNAME, whose version is NIL, would differ from the one that
  its own print reads back as, and the ANSI suite holds that the two
  are EQUAL. EQUALP takes two pathnames as EQUAL does, as the standard
  says, and SXHASH hashes the namestring.
- **The host is NIL.** There were no logical pathnames until 0.0.202
  (#542). The class LOGICAL-PATHNAME was there with nothing in it, and
  TRANSLATE-LOGICAL-PATHNAME gave a pathname back as it is: four
  tests of the suite that passed on main ask every pathname those two
  questions. MAKE-PATHNAME and PARSE-NAMESTRING refused a host, and
  still refuse one that is no logical host.
- **Every function that takes the name of a file takes a string, a
  pathname or a stream that OPEN made** (`%file-name`). A stream keeps
  the pathname that it was opened with, also after CLOSE.
- **Every function that answers with the name of a file answers with
  a pathname.** PROBE-FILE, TRUENAME, DIRECTORY, MERGE-PATHNAMES, the
  three values of RENAME-FILE, `*LOAD-PATHNAME*` and `*LOAD-TRUENAME*`
  gave strings until 0.0.176. A program that used one of those answers
  as a string calls NAMESTRING on it now. Jaid does
  (lisp/jaid.lisp). OPEN, LOAD and the others take the pathname as
  they took the string, so `(merge-pathnames "names.txt"
  *load-truename*)` and `(load (car (directory "/home/*.lisp")))` go
  on working.
- **`*DEFAULT-PATHNAME-DEFAULTS*` begins as a pathname with nothing in
  it, and then a name goes to the file system as you wrote it.** Once
  you bind it, `%file-name` merges every name with it first: `(let
  ((*default-pathname-defaults* #P"/home/")) (open "notes.txt"))`
  opens `/home/notes.txt`.
- **A relative name still starts at the top of the volume.** There is
  no current directory, so TRUENAME of `"notes.txt"` is
  `#P"notes.txt"`, the file of that name in the first directory. One
  file had several truenames that way, as it had several names before
  (#547). Since 0.0.205 it has one, `#P"/notes.txt"`.
- **DIRECTORY's star fits every name, with a type or without.** On
  SBCL `(directory "/home/*")` lists the names that have no type, and
  `*.*` lists all. Here `*` listed everything before there were
  pathnames, the manual says so and Jaid lists a directory that way.
  `*.*` lists everything too. A star in a directory was not followed
  until 0.0.206 (#541).
- **RENAME-FILE merges the new name with the old one**, as the
  standard says. Until 0.0.176 the new name took the directory alone.
  It takes the type too now: `(rename-file "/notes.txt" "list")` names
  the file `list.txt`, as on SBCL. `(make-pathname :name "list" :type
  :unspecific)` drops the type, and Jaid says that for a name that you
  type without one.
- **FILE-ERROR** is the condition for what a file function cannot do,
  and FILE-ERROR-PATHNAME gives the pathname. OPEN signals it for a
  file that is not there or is there already. OPEN, PROBE-FILE and
  TRUENAME signal it for a wild name, where one file is wanted.
  MAKE-PATHNAME signals it for a directory list that goes up from the
  first directory: the standard asks for that, and SBCL makes the
  pathname.
- **What the file system refuses is a FILE-ERROR in the file system's
  own words** (`%as-file-error`): in OPEN, in CLOSE as it writes the
  file, in DELETE-FILE and in RENAME-FILE. The first version of this
  piece asked PROBE-FILE first and said "there is no file" itself. It
  then said that of `3:/note.txt` on a machine with two volumes, where
  the file system says "there is no volume for 3:/note.txt: this
  machine has 1: to 2:".
- **LOAD signals a FILE-ERROR for a file that is nowhere.** It looks
  on the disk, then asks the kernel whether it read a file of that name
  as it started (`clara.unsafe:system-file`), and says what the kernel
  said before: "LOAD finds no file ...". An error of a form in the file
  is passed on as it is.
- **USER-HOMEDIR-PATHNAME is `#P"/home/"`**, where the system keeps
  what you define.

### What I left

- Logical pathnames, TRANSLATE-PATHNAME and the host: #542, there
  since 0.0.202.
- A star in a directory of DIRECTORY's pattern: #541, there since
  0.0.206.
- ENSURE-DIRECTORIES-EXIST, FILE-WRITE-DATE and FILE-AUTHOR: #543,
  there since 0.0.204.
- One file has several truenames: #547, one since 0.0.205.

## Bytes, and where a stream is (decided for issue #505, 2026-12-16, 0.0.178)

`(open name :element-type '(unsigned-byte 8))` gives a stream of
bytes for READ-BYTE and WRITE-BYTE. FILE-POSITION says where a stream
is in its file and moves it, and FILE-LENGTH says how long the file
is.

- **A place is counted in bytes**, the second of the issue's ways for
  FILE-POSITION and FILE-LENGTH. The text of a file is UTF-8, so `é`
  moves the place by two. SBCL counts the same way, and
  FILE-STRING-LENGTH then says how far a string moves the place, which
  is what the standard has it for. The other way counts characters,
  and two streams on one file would then name one place by two
  numbers.
- **Most files are ASCII, and cost nothing.** A stream that reads text
  knows how many bytes its file has. When that is the number of its
  characters, the place is the number of characters read. In any other
  file the stream counts the bytes from the place that it was asked
  for last (`%read-place`).
- **A stream of characters moves only to a byte where a character
  begins.** Any other place is an error, and so is a place past the
  end, for every kind of stream. SBCL moves anywhere and reads what it
  finds.
- **A stream of bytes takes any type of integers that has a size.**
  `(unsigned-byte 8)`, `(signed-byte 16)`, `(mod 300)`, `(integer 0
  1000)`, UNSIGNED-BYTE and BIT. An integer takes one, two, four or
  eight bytes of the file, the lowest first, and more for a type that
  needs more. SBCL takes the same sizes, and STREAM-ELEMENT-TYPE
  answers with the size that the stream took, as it does there. Such a
  stream counts its place and its length in integers.
- **The bytes are in memory whole, each as a character.** A file was
  read whole and written whole before, and still is. (Since 0.0.349 a
  stream that only added to its file sends the new bytes: "Files that
  grow", below.) A stream of bytes
  keeps them in a string, a character of the byte's code for each,
  which takes four bytes of the heap for a byte of the file. A
  megabyte takes 200 ms to write a byte at a time and 160 ms to read
  with READ-SEQUENCE, on the Mac's own processor (#545).
- **The file system hands out bytes through a ninth function.**
  CLARA:PROVIDE-FILES takes `:read`, which is `clara.fat:read-file`:
  the file in page frames, as the file system reads it. `%file-bytes`
  copies them and gives the frames back.
- **A stream of bytes refuses characters, and a stream of characters
  refuses bytes**, each in words that name the functions to use.
  READ-SEQUENCE and WRITE-SEQUENCE take either kind. FINISH-OUTPUT,
  FORCE-OUTPUT and CLEAR-OUTPUT take a stream of bytes and do nothing,
  as they do for any stream. Since 0.0.213 the first two write a
  file's stream to its file (#589).
- **A stream that is written to writes over what is there once you
  move it back.** A stream of text keeps what you wrote as a list of
  strings until then, as before. From the first move it keeps one
  string and a place in it (`%write-over`), until the place is the end
  again.
- **A string stream counts characters**, from where it began: `(with-
  input-from-string (s "abcdef" :start 2) (file-position s))` is 0, as
  on SBCL. A string stream that is written to says how many characters
  it has, and is not moved: FILE-POSITION answers NIL for any place
  but its end, which the standard allows. SBCL moves it (#546).
- **A stream with no place answers NIL**: the terminal, a two-way
  stream, a concatenated stream. A broadcast stream answers for its
  last stream, and with no streams it is at 0, has the length 0 and
  FILE-STRING-LENGTH 1, as the standard says.
- **FILE-LENGTH wants a stream that OPEN made**, and refuses any other
  with a TYPE-ERROR that expects a FILE-STREAM.
- **STREAM-EXTERNAL-FORMAT is `:UTF-8` for a stream of characters on a
  file and `:DEFAULT` for any other.** OPEN takes `:external-format`
  with `:default` or `:utf-8`, and refuses another.
- **OPEN with `:if-does-not-exist :create` makes the file for a stream
  that reads, too.** It answered NIL there before, as for NIL.
- **What a stream knows of its file** is a vector of seven in the
  stream's slot `of`, which a file stream did not use: the pathname,
  the size of an integer, whether it is written to, and the bytes or
  the place. lisp/boot.lisp has the list above `%element-width`.

### What I left

- `:direction :io` and `:probe`, the other four values of
  `:if-exists`, and the default of `:if-does-not-exist` beside
  `:append`: #544, there since 0.0.200.
- A stream has its whole file in memory, and a byte takes four: #545.
- A string stream that is written to is not moved: #546.
- The program that answers the ANSI suite has no files (#400). The
  suite's tests that open a file stop there, as the issue said they
  would. It has a disk since 2026-12-19.

### How I checked both

- I asked SBCL some 240 forms about pathnames and files before I
  wrote the first function, and held ClaraOS against its answers
  afterwards.
- tools/language.txt has 16 entries more, on the functions that
  take a name apart. SBCL 2.6.10 on the Mac and SBCL 2.6.0 in CI's
  container answer each as it is written there, and a kernel of
  `make test` types them.
- The self-test has three texts more, which the kernel compiles.
  They hold what SBCL cannot be asked: the volume as the device,
  the refusals, and the place of a string stream.
- tools/session.txt has 12 entries more, on every machine of `make
  test`: a file of bytes written, read back and moved in, integers
  of two bytes, a text with `é` and `€` whose place is counted in
  bytes, RENAME-FILE's merge, and the FILE-ERRORs. The manual's
  own boot types 17 forms more.
- A copy of Julio's machine's disk took 0.0.178 as an upgrade. His
  own `read-test-1`, `readline-test`, `save-db` and `load-db`
  answer as before, and his calendar, init and nested files load.
- The host tests make 135,771 checks under SBCL 2.6.10 and 135,763
  under SBCL 2.6.0 in CI's container, and none fails. One of them
  is new: Jaid renames a file to a name without a type.
- The ANSI suite passes 18,271 of its 21,953 tests in CI's
  container, where 0.0.176 passes 17,926: 346 more, one fewer. The
  chapter on pathnames passes 176 of 215 where it passed 53, the
  one on files 29 of 87 where it passed 8, and the one on streams
  506 of 803 where it passed 469.
- WRITE-BYTE.ERROR.3 is the one that no longer passes. It passed
  because OPEN refused `:element-type` with a PROGRAM-ERROR, which
  is the error that the test wants from another call. On a machine
  with a disk the test's form signals that PROGRAM-ERROR. The
  program that answers the suite has no disk (#400), and 256 tests
  end there.
- I planted 140 mistakes, one at a time, in lisp/boot.lisp, the
  three C files, lisp/fat.lisp, lisp/clos.lisp and lisp/jaid.lisp,
  and built and booted each. 25 passed at first. I added entries
  and cases until the self-test, the entries or the host tests
  noticed every one.
- `make test` passes, 23 boots. `make sanitize` passes.

## The pretty printer (decided for issue #201, 2026-12-17, 0.0.180)

The issue names two ways. The first has FORMAT take the pretty
printer's directives and do what SBCL does where nothing is printed
prettily: a few clauses, and no pretty printer. The second is a pretty
printer. This is the second.

- **Why the second.** The first makes a control string from elsewhere
  run, and it writes on one line what the string asks to have laid
  out. A program that prints a long list for somebody to read wants
  the lines. A pretty printer also gives the first way for free:
  without `*PRINT-PRETTY*` the directives do what the first way has
  them do.
- **It is SBCL's, in this Lisp.** lisp/pprint.lisp follows SBCL's
  src/code/pprint.lisp function for function: the stream with its
  buffer and its queue, the sections, the miser's style, the tabs. That
  is the algorithm of XP, which Common Lisp took its pretty printer
  from. A text then breaks here where it breaks in SBCL, and SBCL can
  answer every entry of the transcripts. An algorithm of my own would
  have broken some lines elsewhere, and nothing would say which of the
  two is right.
- **`*PRINT-PRETTY*` starts NIL.** SBCL starts it T. Here every value
  at the prompt, every line of a log and every text of a test was
  written on one line until now, and the pretty printer takes ninety
  times as long as the printer in C for a list of twenty numbers.
  Whoever wants lines says so, with the variable, with `:pretty t` or
  with PPRINT.
- **A line is 80 characters** while `*PRINT-RIGHT-MARGIN*` is NIL, in a
  window and on the console alike. A stream does not say how wide it
  is, and a text that breaks by the width of the window that it was
  written in is another text in the next one.
- **A list is written as PPRINT-FILL writes it**, whatever its first
  element is. SBCL has a layout for every special form and for a call
  of a function. Those are a table of names and a function for each
  shape, and they are a piece of their own (#558). Until then no entry
  of tools/language.txt has a list that begins with a function's name,
  since SBCL lays such a list out as code.
- **A vector is written the same way**, between `#(` and `)`. A string,
  a vector of bits, a structure, an instance and an array of more
  dimensions are written by the printer in C, on one line (#560).
- **A method of PRINT-OBJECT gets a string stream**, as before. The
  printer in C asks Lisp for the texts of such objects between two
  rounds through the object, before it knows where they will stand. So
  a block in a method begins at column 0 (#559). (Changed in 0.0.329:
  the pretty printer calls the method with its own stream.)
- **Where a line begins.** The pretty printer's stream begins at the
  column that the stream behind it is at. A string stream knows that
  from its text. Any other stream knows it only when nothing was
  written since its last new line (`%STREAM-COLUMN`). FORMAT has the
  same rule for `~T` since 0.0.62. Issue #561 is for the other streams.
  (Changed in 0.0.330: a broadcast stream and an echo stream ask the
  streams that they write to, as a synonym stream and a two-way stream
  did before. Changed in 0.0.337: each stream counts its own column,
  and `~T` counts from it. That was #682.)
- **PRIN1, PRINC and PRINT write to the stream itself** while
  `*PRINT-PRETTY*` is true, and no longer make a string first. Inside a
  PPRINT-LOGICAL-BLOCK the stream is the pretty printer's, and a list
  that is written there becomes a block inside that block.
  PRIN1-TO-STRING and PRINC-TO-STRING are in C, and C asks Lisp for the
  text then (`%PRETTY-TEXT`).
- **FORMAT is not done in C while `*PRINT-PRETTY*` is true.** The five
  directives that C does write an object as the printer in C writes it.
  lisp/format.lisp hands an `~A` or an `~S` without a field to PRINC or
  PRIN1, and gives the pretty printer's stream to FORMAT when FORMAT
  was called with one.
- **`~:@>` fills at every depth.** A `~:_` follows every run of blanks
  in the block's text, also inside a `~{`, a `~[` and a block in the
  block. Common Lisp says "the body", and SBCL takes the control
  string apart flat, which comes to that. The ANSI suite has five
  tests that expect it. A prefix, a suffix and what a `~(` changes
  stay as they are.
- **What Common Lisp refuses is refused.** A directive of the pretty
  printer's between a `~<` and its `~>`, and one anywhere beside a
  `~<` to `~>` that has a `~:;`. The second needs a look through the
  whole control string before any of it is written (`whole` in
  lisp/format.lisp).
- **The table.** `*PRINT-PPRINT-DISPATCH*` starts as an empty table
  that SET-PPRINT-DISPATCH can change. WITH-STANDARD-IO-SYNTAX binds
  another empty one that it cannot change, as in SBCL, and
  `(copy-pprint-dispatch nil)` copies that one. Of two entries with
  the same priority the older writes the object, as in SBCL. A type of
  the shape `(cons (eql name))` is an entry like any other here: SBCL
  keeps such entries in a table of their own, by the name.
- **A function of the table that writes its own type goes round
  without end** unless it binds `*PRINT-PRETTY*` to NIL, since the
  printer asks the table for the object again. SBCL does the same, and
  the manual says so.
- **A variable that holds what it cannot hold** counts as NIL: a
  margin that is no positive integer is 80, and lines or a miser's
  width that are no integers set no limit. The printer refuses
  nothing, since every error is said with it.
- **The names are symbols of COMMON-LISP**, which the file exports from
  there, as lisp/clos.lisp does. Its own functions are in CLARA.PPRINT,
  which uses COMMON-LISP. A function there with a name of Common
  Lisp's is Common Lisp's function from then on: ROOM was one for a
  day. SBCL cannot load the file, so nothing said so before the ANSI
  suite did. The host tests now look for such a name in every file of
  the world.
- **`*PRINT-LINES*` keeps room for its two dots only when it is 0.**
  SBCL takes three columns and the suffixes off the line when the
  number of lines written equals `*PRINT-LINES*`. It ends the text one
  line earlier, so the two are equal only for 0. The file does the
  same, and an entry of tools/language.txt holds both.

### What I left

- A layout for code (#558).
- A method of PRINT-OBJECT on the printer's line (#559).
- Structures and arrays of more dimensions over several lines (#560).
- The column of a stream that is no string stream (#561).
- `*PRINT-CIRCLE*`, which the ANSI suite asks of the pretty printer in
  ten tests (#439). 0.0.229 has the variable, and the printer writes
  an object that needs a label for the pretty printer; the pretty
  printer's own labels are #620.
- A prefix that is a vector with no element type, which one test of
  the ANSI suite takes for a string.

### How I checked it

ROADMAP.md has the numbers ("The pretty printer"). The second opinion
is SBCL's pretty printer: 124 forms asked before and while I wrote the
file, and every entry of the transcripts answered by SBCL 2.6.10 and
2.6.0 as it is written there. The ANSI suite was the third: it found
the name ROOM, the refusal of a `~:;` beside a directive of the pretty
printer's, and the filling inside a `~{`.

## A float taken apart (decided for issue #406, 2026-12-17, 0.0.181)

DECODE-FLOAT, INTEGER-DECODE-FLOAT, SCALE-FLOAT, FLOAT-SIGN,
FLOAT-DIGITS, FLOAT-PRECISION and FLOAT-RADIX. The issue said where
they go: a float is what `unpack` of kernel/lisp/float.c makes of it, a
sign, a fraction and a power of two, and the seven are sums on those
three. The standard leaves several answers open. I took SBCL 2.6.10's
for each, so a program that takes a float apart gets the same numbers
in both.

- **They are functions in C.** Each is a few lines on the bits of a
  float, and kernel/lisp/float.c has the bits. A function in Lisp
  would need a primitive that hands the bits out, which nothing else
  wants.
- **The numbers of a kind stay in float.c.** How many bits a kind keeps
  and what its last bit is worth are in one table there.
  `lisp_float_decode` gives a float as a whole number and a power of
  two, and the functions of builtin.c ask it.
- **A zero has the power 0 and keeps its sign.** `(decode-float -0.0)`
  gives 0.0, 0 and -1.0, and `(integer-decode-float -0.0)` gives 0, 0
  and -1. The standard does not say which power a zero has.
- **A float smaller than the usual ones has fewer bits.**
  `(integer-decode-float 1.0e-45)` gives 1 and -149, the one bit that
  the float has and what it is worth. The standard allows 8388608 and
  -172 as well. FLOAT-PRECISION of that float is 1, and of a zero 0.
  DECODE-FLOAT still gives a fraction from a half to 1: 0.5 and -148.
- **SCALE-FLOAT gives the nearest float.** Where the answer is smaller
  than the usual floats it loses bits, and `pack` rounds them as it
  rounds every sum: to the nearest float, and to the even one of two
  that are as near. `(scale-float 1.5 -149)` is 3.0e-45, two of the
  smallest float. SBCL 2.6.10 answers the same. SBCL 2.6.0 cuts the
  bits off and answers 1.0e-45.
- **Too large is an error, too small is a zero.** `(scale-float 1.0
  128)` is a FLOATING-POINT-OVERFLOW, as a product that large is.
  `(scale-float 1.0 -200)` is 0.0, and keeps the sign of the float.
- **The power can be any integer.** No float is 4,000 powers of two
  from another, so a power beyond that either way counts as 4,000. An
  integer of thirty digits is then too large or nothing, and never
  wraps round to a small power. A zero stays the zero that it is,
  whatever the power.
- **FLOAT-SIGN of two kinds gives a double float.** `(float-sign -1.0
  3.0d0)` is -3.0d0, and so is `(float-sign -1.0d0 3.0)`. SBCL
  multiplies the sign by the size, so a double float on either side
  makes the answer one. The standard says only which sign and which
  size the answer has.
- **What is no float is refused by name.** Each wants a FLOAT, and
  SCALE-FLOAT an INTEGER for the power. `(float-radix 1)` is a
  TYPE-ERROR, although the answer could only be 2.

### What I left

- FLOATING-POINT-UNDERFLOW and FLOATING-POINT-INEXACT are no types of
  condition (#562, there since 0.0.195). Nothing here would signal either, and SBCL signals
  neither unless a program asks the processor to. A program that
  guards SCALE-FLOAT with a clause for one is refused all the same,
  and 20 tests of the ANSI suite stop at the two names.

### How I checked it

ROADMAP.md has the numbers ("DECODE-FLOAT and its family"). The second opinion
is SBCL 2.6.10: 157 forms, and 6,000 floats made by chance with every
function asked of each. SBCL 2.6.0 in CI's container is no second
opinion where the smallest floats are: it reads, writes and scales
them otherwise. What the two answer alike is in tools/language.txt,
and the rest is in the self-test.

## The arcs and the hyperbolic functions (decided for issue #415, 2026-12-17, 0.0.182)

ASIN, ACOS, ATAN with one number or with two, SINH, COSH, TANH, ASINH,
ACOSH and ATANH. The issue said how: as the functions of "Roots,
powers and angles" are made, the function of a double float in
kernel/lisp/float.c as the nearest double float, and SBCL's steps
around it in kernel/lisp/builtin.c. SIN, COS and TAN of a complex
number (#525) came along. SBCL makes them of SINH, COSH and TANH, and
#525 waited for those three.

- **Each is worked out to 192 bits, from what the file had.** The arc
  sine and the arc cosine are the angle of a point, which
  `lisp_float_arctangent` gave already: the point is x and the root of
  (1 - x)(1 + x). That product keeps the bits that 1 - x^2 loses for
  an x close to 1. The hyperbolic sine and cosine are half the
  difference and half the sum of e^x and 1 / e^x. Below a quarter the
  sine is its series, since the difference would lose its upper bits.
  ASINH, ACOSH and ATANH are logarithms: of 1 + w with w = x + x^2 /
  (1 + root(1 + x^2)), of 1 + w with w = t + root(t (t + 2)) and t =
  x - 1, and half of the one of (1 + x) / (1 - x). Each form keeps the
  digits where the plain one loses them: close to zero, close to 1,
  and close to zero again.
- **One piece of arithmetic is new: the root of a `struct great`.**
  `root` gave the root of a double float alone. `great_root` finds 64
  bits a bit at a time, and two of Newton's steps double them twice.
- **A rational is made a single float first, and the answer is a
  single float** unless a double float was given. That is SBCL's
  `handle-reals`, as for SIN: `(asin 1/2)` is 0.5235988.
- **ATAN of two numbers wants both real.** The answer is a double
  float where either is one. Otherwise both are made single floats
  first, and the angle is of those two. It is the angle of the point
  (x, y), from minus pi to pi. A zero's sign counts as in C's `atan2`:
  `(atan -0.0 -1)` is minus pi, and `(atan 0 0)` is 0.0.
- **What leaves the real numbers is a complex number.** ASIN and ACOS
  of a number beyond 1 or -1, ACOSH of one below 1 and ATANH of one
  beyond 1 or -1: `(asin 2)` is `#C(1.5707964 -1.3169578)`. The
  standard says so, and on which side of each cut the answer lies.
- **A complex number goes through SBCL's steps, which are Kahan's**
  ("Branch Cuts for Complex Elementary Functions", 1987). ASIN, ACOS
  and ACOSH take the roots of 1 - z and 1 + z, or of z - 1 and z + 1.
  ATANH is a logarithm and an angle, with a way of its own for a
  number far out and one for a real part of 1. ASINH and ATAN are ASIN
  and ATANH of the number turned by a quarter. Every sum in them is
  rounded as SBCL rounds it: a sum of single floats is done in single
  floats, and ATANH and TANH are done in double floats and made single
  at the end. So a single float comes out as SBCL's, bit for bit.
- **The sign of a zero says which side of a cut a float is on.**
  `(atanh #C(2.0 0.0))` has half of pi as its imaginary part, and
  `(atanh #C(2.0 -0.0))` minus half of pi. A real number beyond a cut
  lands where the standard says.
- **Where SBCL divides by a zero and goes on, the answer is half of
  pi.** In COMPLEX-ASIN and its kin SBCL takes the arc tangent of a
  quotient with the division by zero masked: the processor gives an
  infinity, and its arc tangent is half of pi. There is no infinity
  here. `arc_of_quotient` gives half of pi, with the two signs, for a
  number divided by a float zero. It is the only place. It reads the
  sign of the zero as the division would. No call that I found makes
  that zero negative: the roots that it is made of lie right of zero.
- **ATANH of 1 or -1 is a DIVISION-BY-ZERO**, as SBCL 2.6.10 signals
  it on the Mac. SINH and COSH of a number whose answer is too large
  are a FLOATING-POINT-OVERFLOW. TANH is 1.0 or -1.0 there.
- **They are functions in C**, nine rows in `lisp_primitives`, as SIN
  is. Compiled code calls them as it calls any function.

### Where it differs from SBCL

- **A double float can differ in its last digit**, where SBCL's C
  library gave the float beside the nearest. `(acos 0.5d0)`, a third
  of pi, ends in 79 here and in SBCL 2.6.0 on Linux, and in 76 in
  SBCL 2.6.10 on a Mac. Exact arithmetic says 79.
- **The double floats of a complex answer can differ in their last
  places.** The steps are SBCL's, and each function in them is the
  nearest float here and the C library's there. Of 8,000 calls that
  chance wrote, 439 differ, by one to three last places.
- **SBCL 2.6.0 in CI's container does not stop** at ATANH of 1 or at a
  SINH that is too large: its processor makes an infinity there. Those
  cases are in the self-test, and not in tools/language.txt.
- The words of an error are this system's own.

### What I left

Nothing of its own. 14 of the ANSI suite's 185 tests on these twelve
functions stop at the suite's `*MINI-UNIVERSE*`, which has no value
until #549, #550 and #263 are done (they are, since 0.0.188).

### How I checked it

ROADMAP.md has the numbers ("ASIN, ACOS, ATAN and the hyperbolic functions").
The second opinion is SBCL 2.6.10 with calls that chance writes. Which
of two double floats is the nearest is asked of exact arithmetic, never
of SBCL: Python's `decimal` with 70 digits, for every answer of ours
that is a real double float. What both SBCLs answer alike is in
tools/language.txt, and the rest is in the self-test.

## Classes of classes (decided for issue #299, 2026-12-17, 0.0.183)

Julio's issue #299: "There is one kind of class, and nothing of the
object system is a generic function that a program could write methods
for." A program can now define a kind of STANDARD-CLASS and name it
after `:metaclass`, and the object system calls the generic functions
of the metaobject protocol for a class of such a class.

### What is there, and what is not

The issue names eight generic functions "and the rest of the book's
list". This piece has the part of the book that is about classes:

- `:metaclass` in DEFCLASS, and every other option of the class given
  to the class of classes as a keyword, with the rest of the option as
  a list.
- VALIDATE-SUPERCLASS, ENSURE-CLASS, ENSURE-CLASS-USING-CLASS.
- MAKE-INSTANCE and ALLOCATE-INSTANCE as generic functions.
- FINALIZE-INHERITANCE, COMPUTE-CLASS-PRECEDENCE-LIST, COMPUTE-SLOTS,
  COMPUTE-EFFECTIVE-SLOT-DEFINITION, COMPUTE-DEFAULT-INITARGS.
- SLOT-VALUE-USING-CLASS, its SETF, SLOT-BOUNDP-USING-CLASS,
  SLOT-MAKUNBOUND-USING-CLASS.
- A class made by MAKE-INSTANCE from keywords, and defined again by
  REINITIALIZE-INSTANCE.
- CLASS-PROTOTYPE, CLASS-FINALIZED-P, and COMPUTE-APPLICABLE-METHODS
  for a program to ask.

Not there, each with an issue of its own: classes of slots and slot
options of a program's own (#565); classes of generic functions and of
methods, with COMPUTE-EFFECTIVE-METHOD,
COMPUTE-DISCRIMINATING-FUNCTION and FUNCALLABLE-STANDARD-CLASS (#566);
a class that is defined again with another `:metaclass` (#567); the
dependents (#568); and CLASS-DIRECT-SUBCLASSES, which was #300
already. The cut is where the protocol has another kind of
metaobject: this piece makes classes metaobjects of a program's, and
leaves slots, generic functions and methods the one kind that they
were.

### A class of STANDARD-CLASS never goes through the protocol

The book forbids a program a method that fits the system's own classes
alone. So a class whose class is STANDARD-CLASS itself cannot be the
argument of a method of a program's, and the object system does for it
what it always did, with no generic function between. SLOT-VALUE asks
one thing more of the class of an instance, whether that class has a
class of a program's, and that is all that a program without
`:metaclass` pays: 98 ns for a SLOT-VALUE where it was 90.

MAKE-INSTANCE had to become a generic function, which a call of it
pays for whatever the class: 1.7 microseconds where it was 1.06 for a
class without keywords. The function that MAKE-INSTANCE is therefore
looks before it hands the arguments on. While its two own methods are
all that it has, it does what they would do itself, and a call costs
1.2. Once a program writes a method for it, every call goes the way of
any generic function. That is what the book calls the discriminating
function, written by hand for the one generic function where it pays.

### A class that is an instance

A class is the structure that it was, and has three things more: the
class that it is of when that is a program's (`metaclass`), an instance
of that class which holds the slots that the class gives it (`self`),
and whether its own instances are classes (`meta`). The alternative
was to make every class an instance with slots, which is how SBCL has
it: every reader of a class in lisp/clos.lisp would have become a look
at a slot, on the path of every call of a generic function.

SLOT-VALUE and the three beside it take a class with slots of its own
and go to what holds them. What a generic function is given is always
the class: `self` never leaves the file. A class of classes that is
defined again brings its classes up as it does any instance, and
UPDATE-INSTANCE-FOR-REDEFINED-CLASS is given the class.

STANDARD-CLASS is a class that DEFCLASS can define a class as a kind
of, and nothing else of the system's is. It cannot be defined again,
and neither can STANDARD-OBJECT.

### Where this differs from SBCL, on purpose

- A class is worked out when it is defined, and again when it is next
  looked at after some class was defined again (`*epoch*`). So
  FINALIZE-INHERITANCE and the four under it run more often than in
  SBCL, where they run once. A method that counts its calls counts
  more here. CLASS-FINALIZED-P is true of every class.
- A class that is defined again with another `:metaclass` is refused.
  SBCL gives the class that class with CHANGE-CLASS.
- A class cannot be defined again so that its instances become classes,
  or stop being classes. SBCL lets it, and the instances that are there
  are then neither.
- What a method of COMPUTE-SLOTS, COMPUTE-CLASS-PRECEDENCE-LIST or
  COMPUTE-DEFAULT-INITARGS gives is looked at before the class keeps
  it, and refused in this system's words when the class cannot keep it.
- VALIDATE-SUPERCLASS is as in SBCL: two classes of one class go
  together, and a class with `:metaclass` whose definition names no
  class above it is refused until the program writes a method, because
  STANDARD-OBJECT is of another class. That is what the book says and
  what every program written for SBCL already does.

### How I checked it

ROADMAP.md has the numbers ("Metaclasses"). The second opinion
is SBCL's own object system: tools/objects.txt has 82 new
entries, which lisp/clos.lisp answers to the letter under SBCL and at
a kernel, and which SBCL answers alike with `sb-mop:` for
`clara.mop:`. What SBCL does otherwise on purpose is asked of
lisp/clos.lisp alone (lisp/host/tests.lisp).

## DOCUMENTATION and DESCRIBE (decided for issue #270, 2026-12-17, 0.0.184)

- **A text is kept with the thing where the thing has a place.** A
  class, a slot, a generic function, a method and a method combination
  are structures of lisp/clos.lisp, and each has a field for its text.
  A function that is no generic function has its text where it was
  written: `function-lambda-expression` gives its body, and the string
  at its head is the text, so a DEFUN costs nothing for it.
- **The compiler keeps the text of a compiled function.** Such a
  function has no body left, and a kernel compiles whatever is typed or
  loaded, so at a kernel every DEFUN lost its text. The last constant
  of a function's code is `(mark . text)` now, where the mark is an
  object that no program can write (`*text-mark*`, lisp/compiler.lisp).
  No instruction names that constant, and a function without a text
  pays nothing. The other ways: a fourteenth part of the code vector,
  which every function pays for and the kernel's check has to know; a
  table by function, which holds every function that was ever defined
  with a text. lisp/boot.lisp finds the reader through
  CLARA:PROVIDE-COMPILER, as it finds the compiler's other functions.
- **The rest is in one table.** `*texts*` is an EQUAL table. Its keys
  are an object, a function or a package, or `(kind . name)` for a name
  as a variable, a place for SETF, a compiler macro, and a type or a
  structure that has no class. SETF of a function's text writes there,
  and that entry comes before the body, so NIL can be written too.
  A function with an entry is held by the table. I took that: SETF of
  a function's text is rare, and a definition writes no entry.
- **One method each.** DOCUMENTATION and its SETF function are generic
  functions with one method for any object and any kind, which goes by
  `text-place`. SBCL has 28 methods for the same. A program's methods
  come before that one.
- **What a new definition does to an old text** is SBCL's. DEFGENERIC
  says the text also by writing none. DEFCLASS, DEFTYPE, DEFSTRUCT and
  DEFPACKAGE keep the old text when they write none.
- **Where this differs from SBCL on purpose.** A name as a STRUCTURE
  has the text of a structure only; SBCL gives the text of any class.
  The kinds SETF and COMPILER-MACRO keep what they are given; SBCL
  keeps a text only where such a thing is defined. A `:documentation`
  that is no text is refused everywhere; SBCL takes one in DEFGENERIC.
  A compiled function keeps the text of its body; SBCL 2.6.10 gave
  NIL after `(compile 'name)`.
- **DESCRIBE's words are this system's.** The first line says what the
  object is, the text stands under it, set in by two columns, and then
  comes what the object is made of. One method for any object writes
  the language's own kinds by cases, and six more write an instance, a
  class, a generic function, a method, a slot and a method combination.
  A structure is written as the printer writes it, which shows its
  slots.
- **Four names of the language were not exported.** VARIABLE and TYPE
  were symbols inside COMMON-LISP, and STRUCTURE and COMPILER-MACRO
  were not there. lisp/boot.lisp exports the four now.
- **A session can show a line that is set in.** tools/boottest.sh
  typed every line of a session that begins with two spaces, as a form
  that goes on, so no session could show what DESCRIBE or the pretty
  printer set in. Such a line is typed now only after a typed line;
  after a line of the kernel's it is the kernel's. No session had such
  a line. The first line of an answer still cannot begin that way.
- **What it leaves** is #569: DEFVAR, DEFPARAMETER, DEFCONSTANT and
  DEFMACRO are forms of the kernel and pass over their text.
- **How I checked it.** ROADMAP.md has the numbers ("DOCUMENTATION
  and DESCRIBE"). The second opinion is SBCL: tools/objects.txt has 55
  new entries, which lisp/clos.lisp answers to the letter under SBCL
  and at a kernel, and which SBCL's own object system answers alike;
  tools/language.txt has 29, for the texts that lisp/boot.lisp and the
  compiler keep. DESCRIBE's words are asked of lisp/clos.lisp alone
  (lisp/host/tests.lisp). The host program that answers a single form
  does not compile it, so it never showed that a compiled function
  lost its text: the manual's session at a kernel did.

## Methods by hand (decided for issue #263, 2026-12-17, 0.0.185)

- **The generic function is the function.** FIND-METHOD, REMOVE-METHOD
  and ADD-METHOD take `#'area`, and the three that give a generic
  function give that function (`kept-by` finds what it keeps).
- **A method remembers the generic function that it was last one of.**
  Whether it still is one of its methods is asked of that generic
  function's list (`method-home`). So a method that was taken out, or
  that another took the place of, is written with the old name, a call
  of it that is still running finds its generic function, and
  `clara.mop:method-generic-function` gives NIL for it, as in SBCL.
  The other way, NIL in the method, wants a case for NIL in the
  printer, in DESCRIBE and in CALL-NEXT-METHOD.
- **DEFMETHOD and ADD-METHOD go one way.** `check-method` holds the
  parameters and the words before them against the generic function,
  and `install-method` puts the method in place of the one for the same
  classes. DEFINE-METHOD is those two around MAKE-STANDARD-METHOD.
- **A generic function without parameters yet.** ENSURE-GENERIC-FUNCTION
  without `:lambda-list` makes one whose parameters nobody has said
  (`unsaid`), and its first method says them. A generic function that a
  DEFMETHOD made keeps its parameters when its methods are gone, as in
  SBCL.
- **The function of a new generic function is evaluated.** DEFGENERIC
  and DEFMETHOD write that function out where the name is known
  (`maker-form`). ENSURE-GENERIC-FUNCTION has the name only when it
  runs, and evaluates the same form, so the function has its name in a
  backtrace either way.
- **What a keyword does not name stays.** DEFGENERIC says everything
  also by saying nothing; ENSURE-GENERIC-FUNCTION changes what its
  keywords name. One exception: a new `:lambda-list` without
  `:argument-precedence-order` puts the order back to left to right,
  because the old order names the old parameters.
- **Where this differs from SBCL on purpose.** ADD-METHOD of a method
  that is one of the generic function's already does nothing; SBCL
  refuses it. A `:documentation` that is no text and an
  `:argument-precedence-order` that leaves a parameter out are refused;
  SBCL takes both. `:method-combination` takes a method combination
  and no list.
- **How I checked it.** ROADMAP.md has the numbers ("FIND-METHOD,
  REMOVE-METHOD, ADD-METHOD and ENSURE-GENERIC-FUNCTION"). The second
  opinion is SBCL's own object system: tools/objects.txt has 93 new
  entries, which lisp/clos.lisp answers to the letter under SBCL and
  at a kernel, and which SBCL answers alike. What SBCL does otherwise
  is asked of lisp/clos.lisp alone (lisp/host/tests.lisp).

## FDEFINITION (decided for issue #275, 2026-12-17, 0.0.186)

- **FDEFINITION is SYMBOL-FUNCTION for a symbol**, and `%function-of`
  for `(setf symbol)`, which COMPILE and DISASSEMBLE ask already. So a
  macro gives `#<MACRO COND>` and a special operator
  `#<SPECIAL-OPERATOR SETQ>`: the standard leaves both to the system.
- **Its SETF is `%set-symbol-function`** on the symbol that the
  function lives in. It refuses what `(setf (symbol-function name))`
  refuses: what is no function, and a special operator.
- **`clara.native:translate` and `clara.native:translated-p` ask
  FDEFINITION** for whatever is no function. lisp/native.lisp still
  names nothing of the substrate's that begins with a %.
- **`(fdefinition '(setf car))` is an UNDEFINED-FUNCTION.** A place
  that DEFSETF knows has no function `(setf car)` here (#277). SBCL
  has one.
- **FMAKUNBOUND was there.** The issue names it too; it came with
  0.0.74 for #75.
- **How I checked it.** ROADMAP.md has the numbers ("FDEFINITION").
  The second opinion is SBCL: 26 forms were asked of it first, and
  they are entries in tools/language.txt now, which SBCL, the host
  program and a kernel answer alike. Where the answer is an error the
  entry holds this system's words, and SBCL has to fail there too.

## The keyword with an empty name (decided for issue #549, 2026-12-18, 0.0.187)

- **A bar after the last colon makes a name.** `read_token`
  (kernel/lisp/read.c) notes in the token whether a `|` stands after
  the last package marker (`named`). `read_symbol` refuses a colon only
  when neither a character nor a bar follows it. So `:||` is the
  keyword with a name of no characters, which the printer already wrote
  that way, and `package::||` is the symbol of that name in a package.
- **`package:||` is no exception.** One colon asks for an external
  symbol, of this name as of any other. `keyword:||` makes the keyword,
  as `keyword:key` does.
- **`::||` stays refused**, with "two colons with no package before
  them", as `::a` is. SBCL reads both as keywords; the standard leaves
  two colons with nothing before them undefined.
- **How I checked it.** ROADMAP.md has the numbers ("The keyword with
  an empty name"). The second opinion is SBCL: the forms that it was
  asked first are entries in tools/language.txt now, which SBCL, the
  host program and a kernel answer alike.

## SETF of SUBSEQ (decided for issue #550, 2026-12-18, 0.0.188)

- **SUBSEQ has a writer that DEFSETF names**, `%set-subseq`: the
  issue's second way. Every other place of lisp/boot.lisp has such a
  writer, and SETF calls it without a look for a function at run time.
  The issue's first way was a function `(setf subseq)`. SBCL has no
  such function: `(fdefinition '(setf subseq))` is an
  UNDEFINED-FUNCTION there, and it is one here.
- **The writer tells the end from the new sequence by how many
  arguments it gets.** SETF hands a writer the place's arguments and
  then the new value: `(sequence start new)` or `(sequence start end
  new)`. An end that is written as NIL counts as an end.
- **REPLACE does the work.** So SETF changes as many elements as the
  shorter of the two has, copies a sequence first that is written into
  itself, and refuses a part that the sequence has not got, in
  REPLACE's words.
- **SETF gives the new sequence as it was given**, not the sequence
  that it changed. That is what SBCL gives.
- **How I checked it.** ROADMAP.md has the numbers ("SETF of SUBSEQ").

## The class of a name (2026-12-18, 0.0.189)

- **The class of a name is the property `clara.clos::%class` of the
  symbol.** It was the property CLASS, an external symbol of
  COMMON-LISP. The standard forbids such an indicator on a symbol of
  COMMON-LISP (CLHS 11.1.2.1.1), and the ANSI suite reads the property
  list of every one of them.
- **Why it showed only now.** FIND-CLASS and CLASS-OF make the class of
  a type of condition, or of a structure, when somebody first asks. On
  main few names had been asked. The suite's `*universe*`, which has a
  value since 0.0.188, asks for all of them.

## The case of a string (decided for issue #551, 2026-12-18, 0.0.190)

- **All six functions are Lisp**, the issue's second way. A lambda
  list with `&key` reads `:start` and `:end`, with everything that the
  standard says of keywords: the first of two counts,
  `:allow-other-keys` is taken, an unknown keyword is refused. The
  first way gave the two functions in C their own reading of keywords.
- **The functions in C stay**, as `%string-upcase` and
  `%string-downcase`: a call that names no part goes to them, so the
  usual call costs what it did.
- **A wrong argument is refused in the function's own name**
  (`%stringy`), in the words that the function in C had.
- **A word is a run of letters and digits**, as ALPHANUMERICP knows
  them: those of ASCII. The first character of the part begins a word,
  whatever stands before the part. SBCL does the same.
- **An NSTRING function takes a string and nothing else.** A symbol's
  name is not to be changed.
- **A part that the string has not got is an error, and no
  TYPE-ERROR.** `%part-end` says it in the words of the sequence
  functions. SBCL signals a TYPE-ERROR for a start that is no integer.

## The limits of a call (decided for issue #552, 2026-12-18, 0.0.191)

- **CALL-ARGUMENTS-LIMIT and LAMBDA-PARAMETERS-LIMIT are 4096**, a
  number written down and not a rule: the issue's first way. Nothing
  refuses a call above it.
- **Why 4096.** A program reads the constant to stay below it, so it
  has to be a number that always works. ROADMAP.md has what a kernel
  took ("CALL-ARGUMENTS-LIMIT and three more constants"): at least
  eight times as much in every case that I tried.
- **MULTIPLE-VALUES-LIMIT is 21**, one more than `LISP_VALUES_MAX`
  (kernel/lisp/lisp.h), which VALUES refuses to pass.
- **LAMBDA-LIST-KEYWORDS has the standard's eight words.**

## LOOP and the symbols of a package (decided for issue #422, 2026-12-18, 0.0.192)

- **A list of the symbols is made first**, by `symbols` in
  lisp/loop.lisp, and the loop walks it. It is how the clause for a
  hash table works.
- **The list comes from DO-SYMBOLS, DO-EXTERNAL-SYMBOLS and
  WITH-PACKAGE-ITERATOR**, and from nothing of the kernel's own, so
  the file still loads under SBCL.
- **PRESENT-SYMBOLS are the internal and the external symbols** of the
  package, without the ones it gets from the packages it uses.

## REMPROP, COPY-SYMBOL and MAKUNBOUND (decided for issue #554, 2026-12-18, 0.0.193)

- **MAKUNBOUND refuses a constant**, as SET does and as SBCL does.
- **MAKUNBOUND takes the value that is in sight.** A LET of a special
  variable keeps the older value aside, and gives it back at its end.
- **A MAKUNBOUND at a prompt takes the DEFVAR out of
  /home/defined.lisp** (`taken-back` in lisp/system.lisp), with the
  name written out, as FMAKUNBOUND does for a DEFUN. Otherwise the
  next world made of the text would give the variable its value back.
  A DEFCONSTANT stays: MAKUNBOUND refuses the name.
- **REMPROP answers T or NIL.** SBCL answers the rest of the list,
  which is true as well.
- **COPY-SYMBOL copies a function or a macro, and no special
  operator.** `%set-symbol-function` refuses to give a name one.
  SBCL 2.6.10 fails on a macro.

## PROG, PROG* and PROG2 (decided for issues #515 and #553, 2026-12-18, 0.0.194)

- **Three macros of lisp/boot.lisp**, the first way of both issues.
  PROG is `(block nil (let bindings declarations (tagbody forms)))`,
  and `%split-body` takes the declarations off, as DO has it.
- **PROG2 is `(progn first (prog1 second forms))`.**

## Two more conditions for floats (decided for issue #562, 2026-12-18, 0.0.195)

- **Two types, and nothing signals them**: the issue's first way.
  FLOATING-POINT-UNDERFLOW and FLOATING-POINT-INEXACT stand below
  ARITHMETIC-ERROR, beside the two that were there. SBCL signals
  neither unless a program switches the processor's traps on.
- **Why not signal an underflow.** A sum that gives zero today would
  stop, and portable code expects the zero.

## How large a hash table is (decided for issue #425, 2026-12-18, 0.0.196)

- **The readers say what a table does.** A table has room for two keys
  to each of its places and doubles when it has more
  (kernel/lisp/builtin.c). So HASH-TABLE-SIZE is twice the places,
  HASH-TABLE-REHASH-SIZE is 2.0 and HASH-TABLE-REHASH-THRESHOLD is 1.0.
  SBCL gives back what MAKE-HASH-TABLE was told. Here a table would
  have to keep two numbers that it never follows.
- **`:size` is followed.** A table begins with eight places, or with
  the power of two that holds so many keys.
- **`:rehash-size` and `:rehash-threshold` are checked and change
  nothing.** The standard lets a system do that.
- **The issue's other three things have issues of their own**: the
  order of a table's keys (#573), weak keys (#574) and a test
  of a program's own (#575). Each needs another kind of table in
  C.

## TRACE and UNTRACE (decided for issue #555, 2026-12-18, 0.0.197)

- **A traced name has another function**, the issue's first way:
  `%watcher` in lisp/boot.lisp makes one that writes a line, calls the
  function that the name had, and writes a line with its values.
  UNTRACE gives the name its function back.
- **The watcher of a generic function carries the generic function's
  structure** (`%set-function-structure`). lisp/clos.lisp finds a
  generic function by what the function of its name carries, so
  DEFMETHOD, REMOVE-METHOD and DEFGENERIC work on a traced one, and
  the old function, which the watcher calls, sees the new methods.
- **`(trace)` lists only names that still have their watcher.** A
  DEFUN gives a name a new function, and the trace is gone with the
  old one (#577). SBCL keeps such a trace. (Changed in 0.0.331: the
  trace stays, on the new function.)
- **A function of the system's is refused** (#576). The
  watcher writes its lines with such functions, and a traced one of
  those would call itself without end. A name without a function is an
  UNDEFINED-FUNCTION, where SBCL warns.
- **While a line is written, a traced function runs unseen**
  (`%trace-writing`): a PRINT-OBJECT method of a program's own may
  call one.
- **The lines are SBCL's**: two blanks for each level, the level, a
  colon, the call as a list, and `name returned` with the values.

## LIST-LENGTH (decided for issue #428, 2026-12-18, 0.0.198)

- **Two walks, one twice as quick**, in lisp/boot.lisp. No table of
  the conses that were seen.
- **A list that does not end in NIL is a TYPE-ERROR** whose datum is
  what it ends in, as in SBCL.

## SPECIAL-OPERATOR-P and LOAD-TIME-VALUE (decided for issue #500, 2026-12-18, 0.0.199)

- **True of the standard's 25 and of nothing else**: the issue's
  second way, with LOAD-TIME-VALUE added, its third. The first way was
  true for every row of `specials[]`, DEFUN among them. A program that
  walks code asks SPECIAL-OPERATOR-P first and MACRO-FUNCTION second:
  it would take DEFUN for a special operator that it does not know.
- **How the function tells.** A special operator is no function to
  FUNCTIONP and has no MACRO-FUNCTION. The nine names that are special
  operators here and macros to the standard have a MACRO-FUNCTION, so
  they are false. PROGV and LOAD-TIME-VALUE are macros here and true by
  name. DECLARE has a row in `specials[]` and is false by name.
- **LOAD-TIME-VALUE is a macro**: `(quote value)`, with the value that
  EVAL gives the form when the macro is expanded. Compiled code holds
  the value as a constant. The evaluator expands a macro at every call,
  so walked code evaluates the form each time; the world is compiled.

## Files: a disk for the suite, OPEN, logical pathnames, dates, the one name of a file and DIRECTORY's stars; MAKE-LOAD-FORM (decided for issues #400, #544, #556, #542, #210, #543, #547 and #541, 2026-12-19, 0.0.200 to 0.0.206)

### The suite's disk (#400)

- **The program has a disk that is memory**: the issue's first way,
  with one change. The issue said a file of the computer's that the
  world reads and writes. `make ansi` makes a FAT image of the suite's
  directory `sandbox/` (tools/mkdisk.py), and the program is handed it
  as one more file, which the made-up machine reads into page frames.
  A write changes those frames and never the image.
- **Why not the file itself.** `make ansi` runs a chapter to a process,
  several at once. With one file they would write over each other,
  and a second run would begin with what the first left. Now every
  process begins with the same volume, and a run leaves nothing.
- **The stand-in is for the driver alone**: tools/ansi/disk.lisp is
  the package CLARA.DISK as lisp/fat.lisp asks for it, 78 lines. The
  file system above it is the system's own, so the suite tests the
  code that a machine runs.
- **Each test runs in `/sandbox/`**, as under the suite's own harness:
  tools/ansi/rt.lisp binds `*DEFAULT-PATHNAME-DEFAULTS*` to it.
- **What the processes do not share** is what one chapter leaves for
  the next. Four tests of the chapter on streams want a directory that
  the chapter on files makes (#593).

### OPEN (#544, 0.0.200)

- **`:io` is one stream with one place.** It keeps the text whole, as
  the other file streams do (#545): what is read comes from the place,
  what is written goes over the characters there, and the file is made
  when the stream is closed.
- **`:probe` gives a stream that is closed already.** It keeps the
  pathname, which is all that such a stream is asked for.
- **`:new-version` and `:rename-and-delete` do what `:supersede`
  does.** No file system here keeps versions, and the old file is gone
  at CLOSE either way.
- **`:rename` keeps the old file as `name.bak`**: the whole name with
  `.bak` behind it, so `notes.txt` and `notes.lisp` keep two files. A
  file that was kept so before is replaced. SBCL does the same.
- **`:overwrite` starts at the beginning, `:append` at the end**, and
  both want a file: `:if-does-not-exist` is `:error` beside them, as
  the standard says.
- **`:if-exists` is `:error` when nothing is said.** The standard says
  `:new-version`, which here would put a new file in the place of the
  old one without a word. SBCL signals the error too. The manual and a
  text of the self-test count on it. Two tests of the suite stop
  there, OPEN.OUTPUT.30 and OPEN.IO.30.
- **WITH-OPEN-FILE takes declarations** before its body.

### MAKE-LOAD-FORM (#556, 0.0.201)

- **A generic function in lisp/clos.lisp, with the standard's four
  methods**: a class gives `(find-class 'name)`; an instance, a
  structure and a condition give an error that says what to do.
  Nothing here compiles to a file (#581), so the system never asks.
  Since 0.0.209 COMPILE-FILE asks.
- **MAKE-LOAD-FORM-SAVING-SLOTS** gives `(allocate-instance (find-class
  'name))` and a PROGN that fills each slot which has a value.
- **ALLOCATE-INSTANCE makes a structure too**, with NIL in every slot:
  the first form needs it, and the standard lets a system do it.
- **The form that fills a structure sets each slot by its place**,
  with `clara.clos::set-structure-slot`. SLOT-VALUE does not reach
  into a structure here (#592). A read-only slot is set too: the
  object is new.
- **A class has to be found under its name**, or there is no form for
  it.

### Logical pathnames (#542, 0.0.202)

- **A logical pathname is the same structure**: its host is the name
  of the host, a string in capitals, and its device is `:UNSPECIFIC`.
  The type LOGICAL-PATHNAME asks for the string.
- **A name is logical when what stands before its colon is a host
  that is defined.** `"2:/notes.txt"` stays a volume. A host cannot be
  all digits. `(pathname "ROWS:A/B")` is a PARSE-ERROR: a slash is no
  character of a logical pathname. SBCL reads it as a file's name.
- **Hosts are a list in `%logical-hosts`**, each with its
  translations as two pathnames. LOGICAL-PATHNAME-TRANSLATIONS gives
  those pathnames. SBCL gives back the strings that were set.
- **SYS is there from the start** and leads to `/clara`, where the
  system's files are. LOAD-LOGICAL-PATHNAME-TRANSLATIONS reads
  `SYS:SITE;host.TRANSLATIONS`, the file
  `/clara/site/host.translations`, for a host that is not defined.
- **Words go into a file's name in small letters.** A logical pathname
  is in capitals, and names here are written small.
- **Every function that takes the name of a file translates first**
  (`%file-name`). A stream that was opened by a logical pathname gives
  it back from PATHNAME. RENAME-FILE's first value is logical when the
  new name is.
- **EQUAL holds two logical pathnames apart by their versions**, and
  passes over the version of any other pathname (0.0.177). SBCL does
  both. `"ROWS:A.LISP"` and `"ROWS:A.LISP.NEWEST"` are two names in
  the standard's own examples.
- **TRANSLATE-PATHNAME pairs the stars by their order**: each star of
  the target stands for what the same star of the pattern stood for,
  `**` for a run of directories. The standard leaves the rule open.
  This is SBCL's, by the answers.
- **ENOUGH-NAMESTRING gives a logical pathname whole.**

### ENCODE-UNIVERSAL-TIME (#210, 0.0.203)

- **It came with this work** because FILE-WRITE-DATE makes a universal
  time of an entry's day and time.
- **The time zone can be a ratio**, so many seconds of an hour.
  DECODE-UNIVERSAL-TIME still takes whole hours (#209, done in
  0.0.312).
- **A year below 100 lies within fifty years of now**, as the standard
  says, so it asks the clock. A time before 1900 is an error.

### Directories and dates (#543, 0.0.204)

- **The file system gets two more functions** through
  `clara:provide-files`, eleven now: one that makes the directory of a
  name unless it is there, and one that says when a file was written.
- **ENSURE-DIRECTORIES-EXIST returns the name as it was given**, and
  whether it made a directory.
- **An entry keeps the time of the place**, as FAT has it: lisp/fat.lisp
  writes the time that `clara:*time-zone*` gives, and reads it back the
  same way. A volume written elsewhere is read as if it were written
  here, which is what every FAT reader does.
- **A file that gets another name keeps its date.** A copy is new.
- **No clock, no date**: the first of January 1980. A time zone that
  is no whole number of hours counts as Greenwich, so a file is
  written whatever the variable holds. (Since 0.0.312 a ratio that
  comes to whole seconds counts as itself, #209.)
- **FILE-AUTHOR is NIL.** FAT keeps no author.

### The one name of a file (#547, 0.0.205)

- **Absolute, and spelt as the disk spells it.** `%true-name` lists
  each directory from the top and takes each part as the list has it.
  `"notes.txt"`, `"/NOTES.TXT"` and `"1:/notes.txt"` have one truename.
- **The volume is said only when the file is not on the volume that a
  name without one is looked up on.** So the truename of a file of the
  system's stays `/clara/boot.lisp`, and leads to the file again on
  any machine. The other way, the volume always, would have changed
  every answer that a program compares with a string.
- **A directory that is reached by its short name alone** stays as it
  was written: no list has it under that name.
- **`..` is not worked out** (#588). A name with it finds no file.
  Since 0.0.212 the file functions take it out of the name.

### DIRECTORY's stars (#541, 0.0.206)

- **DIRECTORY walks the directories itself** (`%walk`) and asks the
  file system for one directory at a time, which it could do already.
  The other way was a new function of the file system that takes a
  pattern, and every file system would have had to follow stars.
- **A star in a directory fits the directories of that place; `**` is
  this directory and every one below.** A pattern that ends in a slash
  gives the directories themselves.
- **The answers are truenames**, in the order the file system lists
  them. Two `**` reach a directory by more than one way, and it is
  listed once.
- **`*.*` lists directories too**, as `*` does (0.0.177).
- **A directory that is not there gives NIL**, and no error.
- **Jaid** puts the directory as it was asked for before each name
  (lisp/jaid.lisp): a truename can say a volume that the place did not.

### What I left

- A name with `..` in it finds no file: #588, settled in 0.0.212.
- FINISH-OUTPUT writes nothing before CLOSE: #589, settled in 0.0.213.
- Bytes do not go through a concatenated, an echo or a broadcast
  stream: #590. 12 tests.
- A generic function that gets too few arguments signals no
  PROGRAM-ERROR: #591. 13 tests.
- SLOT-VALUE and SLOT-EXISTS-P do not reach into a structure or a
  condition: #592.
- Four tests want a directory that another chapter makes: #593.
- OPEN refuses an `:element-type` that is an OR of ranges: #594,
  settled in 0.0.214.
- DECODE-UNIVERSAL-TIME takes no ratio as a time zone: #209 (done in
  0.0.312).
- A stream holds its whole file: #545. COMPILE-FILE: #581, there
  since 0.0.209.

### How I checked

- The ANSI suite passes 20,656 of its 21,953 tests in CI's container,
  where 0.0.199 passes 20,290: 366 more, none fewer. The chapter on
  streams passes 766 of 803 where it passed 526, the one on files 87
  of 87 where it passed 29, the one on pathnames 215 of 215 where it
  passed 191, and the one on objects 717 of 862 where it passed 689.
- tools/language.txt has 17 entries more and tools/objects.txt 11.
  SBCL answers 22 of them alike, and six are refusals in ClaraOS's
  own words. Nothing there opens a file.
- tools/session.txt has 13 entries more, on every machine of `make
  test`: they write, rename and delete files and directories under
  `/deep`, and take them away again. Five answers of the sessions
  changed, each to the one name of its file.
- The self-test has five compiled texts more and three for the
  evaluator. The host tests hold what lisp/fat.lisp writes into an
  entry against the clock, with a time zone and with nonsense for one.
- I planted 42 mistakes, one at a time, in lisp/boot.lisp,
  lisp/clos.lisp, lisp/fat.lisp, lisp/jaid.lisp and
  kernel/lisp/builtin.c, and built and booted each. The checks noticed
  38 at first, and all 42 after four more checks.
- A copy of Julio's machine's disk and of his work disk took 0.0.206
  as an upgrade from 0.0.186. His `read-test-1`, `readline-test`,
  `save-db` and `load-db` answer as before, and his files load. They
  say `:if-exists :supersede` alone.
- `make test` passes, 23 boots. `make sanitize` passes, and so do
  `make test-x86_64` and `make test-aarch64-gic2` with the kernels
  that check themselves. The host tests make 140,213 checks under
  SBCL 2.6.10 and 140,205 under SBCL 2.6.0 in CI's container.
- The first x86_64 boot takes 95 s on the Mac and main's 94 s. The
  boot that collects at every safe point, emulated, four at once,
  takes 927 and 929 s, and main's 890 and 893 s: 4% more. 500
  collections take 2,470 and 2,500 ms on this kernel and 2,420 and
  2,460 ms on main's, which is one boot's spread. The world has 62
  functions more.

## System construction: STYLE-WARNING, LOAD's keywords, COMPILE-FILE, modules and WITH-COMPILATION-UNIT; three bugs of files (decided for issues #579 to #583, #588, #589 and #594, 2026-12-19, 0.0.207 to 0.0.214)

### STYLE-WARNING (#579, 0.0.207)

- **The type is there and nothing signals it**: the issue's first way.
  The compiler here makes no remarks about style, and remarks that
  nobody asked for would change what a session shows.

### LOAD (#580, 0.0.208)

- **LOAD is one function in Lisp with two ways to load.** A source
  without `:print` goes to the kernel as before (`%load-text`), which
  says the file and the line of a form that fails. With `:print`, for
  a compiled file and for a stream that is no file's, `%load-forms`
  reads and evaluates the forms one by one.
- **`:verbose` writes `; loading #P"..."` and `:print` writes `; value,
  value`**, to `*STANDARD-OUTPUT*`. The standard leaves the words
  open. The suite looks for a semicolon.
- **`*LOAD-VERBOSE*` and `*LOAD-PRINT*` start as NIL**, as SBCL's do: a
  session shows what a file prints and nothing else.
- **`:external-format` takes `:default` and `:utf-8`** and refuses
  anything else: a file's text is UTF-8.
- **A stream that is no file's** is read to its end with
  `*LOAD-PATHNAME*` and `*LOAD-TRUENAME*` NIL.

### COMPILE-FILE (#581, 0.0.209)

- **A compiled file is a text**: the issue's first way. The kernel
  compiles every form that it evaluates, a loaded one too. Code in a
  file would be for one kind of processor, and every object that the
  code names would need a form on the disk. A text loads on both.
- **What COMPILE-FILE does that reading does not** is what a program
  can tell: EVAL-WHEN is settled as the standard has it for a file
  (CLHS 3.2.3.1), the forms are read by the `*PACKAGE*` and the
  `*READTABLE*` of the moment of compiling, and `#.` has happened.
- **Every symbol is written with its package.** The file is read in
  the standard syntax with KEYWORD as the package, so it means the
  same whatever `*PACKAGE*` and `*READTABLE*` are when it is loaded.
  A writer of its own does that (`%dump-text`): the printer leaves a
  package out when the symbol can be read without it.
- **The first line is `;;; ClaraOS compiled file 1`**, and LOAD knows
  a compiled file by it, whatever the file is called. The type is
  `fasl`, which is what programs look for. The number is for a later
  form of the file. Form 2 came with 0.0.243 (#609, below).
- **Macros stay as they are written.** A macro of the system's means
  the same in every version, so its form goes into the file as it is.
  A macro of the program's at the top level is expanded only to see
  whether it becomes a PROGN or an EVAL-WHEN, whose parts are then
  taken one by one. A walker that expands every form inside would have
  to know every special operator, and the compiler has that knowledge
  only where it makes code. From 0.0.241 COMPILE-FILE expands the macros
  of a program, and the compiler finds the calls (#607, below).
- **Ten macros are evaluated at compile time and written as well**
  (`%compile-time-macros`): IN-PACKAGE, DEFPACKAGE, DEFMACRO, DECLAIM,
  DEFTYPE, DEFSETF and four more that define what the rest of a file
  is read or expanded by. The standard asks for it.
- **An object without a text** is written as `(%load-object n form)`,
  with the first form of MAKE-LOAD-FORM, and named as `#.(%loaded n)`
  after that. The second form follows as soon as every object that it
  names is made, which is the standard's order (CLHS 3.2.4.4). Objects
  whose second forms wait for each other go in the order they were
  met. A symbol without a package and a package are made the same
  way.
- **The three values**: the truename of the file, whether anything
  warned, and whether anything warned that was no STYLE-WARNING. A
  handler counts and declines, so WARN still writes its warning.
- **`*COMPILE-VERBOSE*` and `*COMPILE-PRINT*` start as NIL.** SBCL's
  `*COMPILE-VERBOSE*` is T. A line for every file that a program
  compiles would be in every session that compiles one.

### Modules (#582, 0.0.210)

- **REQUIRE without a file signals an error** for a module that
  nothing provided: the issue's first way, and what SBCL does. Parker
  installs packages with a signature and an order of files, and a
  REQUIRE that reached into it would install without the user asking.
  From 0.0.267 REQUIRE first asks the functions of
  `clara:*module-provider-functions*`, as SBCL does. Parker is still
  not asked.
- **A name is compared with STRING=.** `(provide :brick)` provides
  `"BRICK"`.

### WITH-COMPILATION-UNIT (#583, 0.0.211)

- **PROGN and `:override`**: the issue's first way. Any other option
  is an error when the macro is expanded.

### `..` in a name (#588, 0.0.212)

- **The file functions take `..` out of the name**: the issue's first
  way. `%file-name` is where every file function gets the name that
  the file system is asked for, so one place does it for all of them.
- **The name alone decides.** `/a/b/../c.txt` is `/a/c.txt` whether
  `/a/b` is there or not. FAT's own `..` entries would say the same
  for a directory that is there, and no link here leads elsewhere.
- **Above the top is a FILE-ERROR**, as MAKE-PATHNAME has it for
  `(:absolute :up)`.

### FINISH-OUTPUT (#589, 0.0.213)

- **FINISH-OUTPUT and FORCE-OUTPUT write the file whole**: the issue's
  first way. A stream keeps a function that writes its file as it
  stands (slot 7 of its vector), which CLOSE's own writing made
  possible. The second way waits for #545.
- **`:abort t` after that** leaves the file as FINISH-OUTPUT wrote it:
  what reached the disk is not taken back.

### An OR of ranges (#594, 0.0.214)

- **The widest part decides**: the issue's first way. `%element-bits`
  counts the bits of each part, and a part without a sign takes one
  more beside a part that has one. SUBTYPEP is not there yet when
  lisp/boot.lisp is loaded.

### What I left

- COMPILE-FILE expands no macro inside a form: #607. 0.0.241 changed
  that.
- MACROLET, SYMBOL-MACROLET and a LOCALLY with a declaration are one
  form at the top level: #608. 0.0.242 changed that.
- A list that leads back into itself, a hash table and a function
  have no text in a compiled file: #609. From 0.0.243 only a function
  has no text.
- Three tests of the chapter on system construction want
  GET-MACRO-CHARACTER: #507, below.

### How I checked it

- **Against SBCL.** Seven entries in tools/language.txt that ClaraOS
  and SBCL answer alike.
- **At a kernel.** Four entries in tools/session.txt, typed on a real
  FAT volume: a file that is compiled, loaded and required, names
  with `..` in them, and a file that FINISH-OUTPUT wrote and another
  stream read. Six compiled texts in the self-test, and the session
  of the manual's section "Compiled files and modules".
- **The ANSI suite.** 158 tests pass that did not, in the five
  chapters that the change touches, and none fewer. The chapter on
  system construction passed 74 of its 77 then, and passes whole
  since 0.0.215.
- **Planted mistakes.** 35, one at a time. I made the session's
  entries stronger first, for eight that I expected to slip through,
  and the checks stopped all 35.

## Macro characters: a readtable says what a character means (decided for issue #507, 2026-12-19, 0.0.215)

SET-MACRO-CHARACTER, GET-MACRO-CHARACTER, MAKE-DISPATCH-MACRO-CHARACTER,
SET-DISPATCH-MACRO-CHARACTER, GET-DISPATCH-MACRO-CHARACTER and
SET-SYNTAX-FROM-CHAR. The section on readtables above left them for a
reader that asks a table at every character. This is that reader.

### The reader stays in C

- **The issue's first way: the reader in C asks the readtable at every
  character.** The second way was a reader in Lisp on READ-CHAR. The
  kernel reads its own files with the reader in C before any Lisp is
  there, so that reader stays whatever is added, and two readers would
  have to agree on every token. The third way kept `(`, `"` and the
  others as they are, and the suite gives each standard character the
  meaning of each of the others.
- **`meaning_under` says what a character is**: one of a name, a blank,
  a single or a multiple escape, or a macro character, and for that one
  whose work it does and whether it ends a name. `skip`, `read_token`,
  `read_string` and `read_item` ask it where they compared with a
  character before. A readtable that was told nothing has no table:
  `r->table` is NIL and the old comparisons run. The first x86_64 boot
  takes 97 and 96 s on the Mac, and main's 95 and 95 s.
- **What a character is inside a name stays with it** (CLHS 2.1.4.2).
  A colon parts a package from a name whatever syntax it was given, and
  a letter that was given the syntax of a colon is a letter. A blank or
  a Backspace that is made a character of a name is one that no name
  can have: a READER-ERROR, which the suite asks for.

### What a readtable keeps

- **A second slot, `syntax`: NIL or a vector of 129.** An entry for
  each character of ASCII, and a list of `(character . entry)` for the
  others. An entry is NIL, a character, `(x . non-terminating)` or a
  vector of four for a dispatching macro character; the comment over
  "Readtables" in lisp/boot.lisp has the meanings. read.c and print.c
  know the structure by its name and its slots, so the three change
  together. A world that an older kernel saved has readtables of one
  slot: C takes those for readtables that were told nothing.
- **COPY-READTABLE copies the table, every entry.** What one readtable
  is told later, the other is not.
- **The standard readtable is still not to be changed.** All five
  functions that write refuse it with the words that
  `(setf readtable-case)` has.

### A function of Lisp's

- **The reader calls `%READER-MACRO` in lisp/boot.lisp.** It makes a
  string stream of the text, which stands behind the macro character,
  calls the function, and answers with the place where the stream
  stands afterwards and with the value, when the function gave one.
  The reader goes on from that place. No value is a comment.
- **The string is the one that READ-FROM-STRING was given.** A reader
  that reads a text of bytes, as LOAD does for a file, makes a string
  of the text from the form's beginning on, when the first such
  character of the form comes, and drops it with the form. A file with
  such a character in every form pays for a string of the rest of the
  file in each. I did not measure a file where that matters.
- **END-OF-FILE on that stream means that the text may go on.** The
  helper answers `:SHORT`, and the read ends as a text does that stops
  in the middle of a form: READ fetches more of its stream, and the
  prompt waits for the next line. So the function is called again for
  the same place with the longer text, which the standard lets a
  reader do (CLHS 2.1.4.4). An END-OF-FILE of another stream is the
  function's own business and goes on to its handlers.
- **`*READ-SUPPRESS*` is true while the function runs for a form that
  `#+` or `#-` leaves out**, and what it gives is dropped.
- **The stream is not the one that READ was called with.** READ hands
  the reader a piece of its stream's text, and moves the stream when
  the form is read. SBCL gives the function the stream itself (#611).

### The eight standard macro characters

- **The reader in C does their work, and GET-MACRO-CHARACTER gives a
  name for each**, `%READ-AS-QUOTE` and its seven kin. SBCL answers
  with a name too. SET-MACRO-CHARACTER knows the eight by name and as
  functions, and writes `(#\' . NIL)` into the table: the character
  then does the work of `'` in C, and no Lisp runs.
- **Called by a program, such a function reads on from its stream** as
  if the character had just been read (`%READ-AS`): the reader gets the
  character and then the stream's text. That is for a function of the
  program's own which does something and then lets the standard one
  read.
- **They are functions with names, not closures in a list.**
  lisp/boot.lisp is loaded twice when a machine starts from its files.
  A closure that the first load made and a DEFVAR kept would be a
  function that the evaluator still walks, and the kernel refuses to
  start a world with one. The first build did panic there.

### Dispatching macro characters

- **A vector of four: non-terminating, the functions by sub-character,
  whether the other sub-characters mean what they mean after a `#`, and
  the function that GET-MACRO-CHARACTER gives.** `#` has no entry until
  a program gives it a sub-character more, and then the fourth is true
  for it: `#!` is the program's, and `#'` is still read in C.
- **A sub-character is looked for by its capital and handed over as it
  was typed**, as SBCL does. Only a letter of ASCII has a capital here.
- **GET-MACRO-CHARACTER gives a function that knows the character's
  sub-characters**, so a program can give it to another character and
  both dispatch alike, as in SBCL.
- **GET-DISPATCH-MACRO-CHARACTER gives a function for the
  sub-characters that `#` has in the standard**, a new one at every
  call. It reads on from the stream as `%READ-AS` does.
- **A digit is refused as a sub-character**, and so is a character that
  does not dispatch: an error, which the suite asks for.

### The printer, PEEK-CHAR and READ-DELIMITED-LIST

- **`needs_bars` asks the table** (`lisp_constituent_under`): a name
  with a character that the readtable makes something else gets bars.
  SBCL 2.6.10 does that and SBCL 2.6.0 does not, so the check is a
  compiled text in the self-test and no entry of tools/language.txt.
- **PEEK-CHAR with T and the blank that READ takes along go by the
  readtable's blanks** (`%whitespace-p`). The suite has two tests.
- **READ-DELIMITED-LIST asks what work a character does**, for the
  comments that it passes over. It calls a function of Lisp's itself:
  one that gives no value before the closing character is a comment
  there, where READ would go on and find the closing character.

### What I left

- What a function reads with READ knows nothing of the labels and the
  backquote of the form around it; the stream is the reader's own; the
  function may be called twice for one place (#611, with the ways).
- lisp/syntax.lisp goes through a text by the standard characters, so
  the terminal and the editor colour by those (#612).
- A readtable that is set at the prompt reaches the files that the
  system loads for itself (#510, which was there for `*READ-BASE*`).
  Since 0.0.263 it does not.
- A character with the syntax of `)` closes a list here. In SBCL only
  `)` itself does, and such a character is always an error.

### How I checked it

- **Against SBCL, by transcript.** 36 entries in tools/language.txt,
  which SBCL 2.6.10 and 2.6.0 answer alike.
- **At a kernel.** Five entries in tools/session.txt. One sets the
  prompt's own readtable, and the next is a form that is typed over
  three lines with a comment character of the program's in it: the
  reader comes back with the longer text and calls the functions again.
  Another reads a form that a file has over three lines.
- **In the self-test.** Ten compiled texts, which every boot runs
  walked, compiled and translated.
- **The ANSI suite.** 48 tests pass that did not, none fewer.
- **Planted mistakes.** I planted 49, one at a time: 27 in
  lisp/boot.lisp and 22 in kernel/lisp/read.c.
  - The checks stopped 37 as they were.
  - Nine passed, and each has a check now: six entries of
    tools/language.txt, two compiled texts, and a form of 400 lines,
    whose first part ends inside what a macro character began.
  - One was a mistake of my own, which planting its opposite showed:
    the reader exported `%READER-MACRO` from COMMON-LISP the first
    time it called it. A compiled text asks for that now.
  - Two change no answer. A readtable that keeps the function of a
    standard macro character in place of its name calls the same
    function. And the value that a function gives under
    `*READ-SUPPRESS*` is dropped again by whoever asked for the form.
  - The host tests do not run tools/language.txt. I ran the first
    plants under them, and five passed that an entry stops: a plant in
    the language goes under the boot that types the entries.

## A vector inside a backquote (decided for issue #587, 2026-12-19, 0.0.217)

The reader refused a vector inside a backquote. Now it reads one.

- **A vector inside a backquote is a form.** The standard says what
  `` `#(a ,b) `` means: `` (apply #'vector `(a ,b)) `` (CLHS 2.4.6). The
  reader makes exactly that, behind a comma: `` `,(apply #'vector `(a
  ,b)) `` (`backquoted_vector` in kernel/lisp/read.c). The comma takes
  the form out of the backquote around it and the backquote inside puts
  the items back in, so a comma in the vector belongs to the backquote
  that it belonged to, however deep the backquotes nest. The evaluator
  (`quasi` in kernel/lisp/eval.c) and the compiler (`c-quasiquote` in
  lisp/compiler.lisp) see a comma and a list, which they know.
- **A vector without a comma is a form too.** That was the issue's first
  way. The second kept such a vector as the constant that a quote gives:
  no call and no new vector, which the standard allows. But SBCL makes a
  new vector at every evaluation, a list inside a backquote is copied
  here every time, and a program that changes what a backquote gave it
  must not change the next one. So the same text means the same thing
  here and there.
- **The printers write it back.** `` `,(apply #'vector `(a ,b)) `` is
  written `` `#(A ,B) ``, by the printer in C (`vector_in_backquote`
  in kernel/lisp/print.c) and by the pretty printer (lisp/pprint.lisp).
  A program that writes the long form itself gets the short one back,
  which means the same.
- **A number before the vector.** `` `#3(a ,b) `` is `` `,(%vector-of-length
  3 `(a ,b)) ``: the last item fills the rest when the form is evaluated,
  and too many items are an error then. It is written back in the long
  form.
- **What stays refused.** A structure and an array of several dimensions
  with a comma in them (#615). Without a comma both
  are read inside a backquote as outside, and are the objects that a
  quote gives. `` `#1A(a ,b) `` is the vector, which SBCL refuses.

How I checked: the issue's forms and thirteen more in the Lisp world as
a program on the Mac, against SBCL 2.6.10 and SBCL 2.6.0 where SBCL
reads the form; the entries and the texts above at a kernel. I planted
15 mistakes, one at a time: seven in the reader, three in each printer
and two in lisp/boot.lisp. The checks stopped ten as they were. Five
passed and have a check now: an entry for a structure with a comma, a
text that only VECTOR makes the short form, and an empty vector in the
session's entry, which the pretty printer writes.

## Places of a program's own (decided for issue #513, 2026-12-19, 0.0.219)

SETF knew a place by the name of the function that reads it, and a
program could add to that in one way: `(defsetf reader writer)`, the
name of a function that writes. Now a program can say all of it.

### What I decided

- **The issue's second way.** A name can have an expander, a function
  of a place and an environment that gives the standard's five values:
  the variables for the forms inside the place, those forms, the
  variables for the new values, the form that writes, and the form
  that reads. `%setf` and `%place` ask for it first. The places of the
  language keep the ways they had: `(setf (car x) v)` is still
  `(%set-car x v)`, with no variables around it.
- **Why not one mechanism under all of it.** Every SETF of the
  system's own files would go through five values and a LET* of
  variables, for the same code in the end. I did not measure what that
  costs the first boot, which walks lisp/boot.lisp. The second way
  costs it nothing.
- **How the other macros come to know such a place.** INCF, PUSH,
  ROTATEF and the others take a place apart with `%place`, which gives
  bindings and a form that reads, and write with a SETF of that form.
  For a place with an expander the form is `(%expanded-place reader
  stores writer)`: a macro call that expands to the reader, and a place
  that `%setf` writes with the expander's own form, the variables for
  the new values bound around it. So none of those macros changed.
- **DEFINE-SETF-EXPANDER** makes the expander of its body, with the
  lambda list of a macro: `&whole` is the whole place and
  `&environment` the environment. The body stands in a block of the
  reader's name.
- **The long DEFSETF** makes an expander too (`%long-setf`). The forms
  inside the place are evaluated once, in order, into variables, and the
  body is a function that is called with those variables and gives the
  form that writes. Its lambda list is a function's, so `&optional`,
  `&rest` and `&key` work as in a call. A keyword in the place is handed
  to the body as it is, not in a variable, or `&key` could not take it.
- **A name has an expander or a writer, never both.** Whichever of
  DEFSETF's two forms or DEFINE-SETF-EXPANDER comes last takes the
  other away.
- **A function or a macro of FLET, LABELS or MACROLET hides the
  expander**, as it hides a writer (`%known`).
- **GET-SETF-EXPANSION** gives a program's five values as the expander
  made them. For a place of the language's it gives the bindings of
  `%place`, one new variable, and as the form that writes
  `(setf place-with-variables new)`. A name that only a function
  `(setf name)` could write gets `(funcall #'(setf name) new ...)`,
  which the standard asks for and the ANSI suite looks for.
- **DEFINE-MODIFY-MACRO** is a macro over `%place`, as INCF is. Its
  lambda list takes `&optional` and `&rest`; any other lambda list
  keyword is refused.

### What I left

- `(values ...)`, `(the ...)` and `(apply ...)` are no places
  (#616). Each would be an expander of a few
  lines now.
- A text in DEFINE-MODIFY-MACRO goes where DEFMACRO puts one, which is
  nowhere yet (#569).

### How I checked it

- **Against SBCL, by transcript.** 36 entries in tools/language.txt,
  which SBCL 2.6.10 and 2.6.0 answer alike.
- **At a kernel.** An entry in tools/session.txt writes a file that
  defines a place each way and uses them, compiles it and loads it.
- **In the self-test.** One compiled text, which every boot runs
  walked, compiled and translated.
- **The ANSI suite.** 34 tests pass that did not, none fewer. The
  issue's 32 all pass.
- **Planted mistakes.** I planted 27, one at a time. The checks
  stopped 26 as they were: the self-test nine and tools/language.txt
  17. One passed, a long DEFSETF that never ran its body, which only a
  place with no arguments shows, and an entry asks for that now.

## Compiler macros (decided for issue #514, 2026-12-19, 0.0.220)

A compiler macro is another way to write the call of a function, which
only the compiler looks at. A program could not define one.

### What I decided

- **The issue's second way: the compiler asks.** The first way keeps
  the definition and never uses it, which the standard allows and the
  ANSI suite accepts. Then DEFINE-COMPILER-MACRO would be a form that
  does nothing a program can see, in a system where everything typed
  is compiled.
- **Where it asks.** `convert-cons` (lisp/compiler.lisp) asks about a
  call `(name ...)` after it has looked for a function or a macro of
  FLET, LABELS or MACROLET and for a special form, and before it
  expands a macro of the world. So a compiler macro can stand before a
  macro as well as before a function, as the standard says. About
  `(funcall #'name ...)` it asks when no function in sight has the
  name. It does not ask about `(funcall 'name ...)`, which SBCL does
  and the standard does not name.
- **What the macro's function gets.** The call and the compiler's
  environment, which knows the macros around the call. The lambda list
  takes the arguments of either way to write the call (`%call-arguments`)
  and `&whole` the call itself. A macro that gives back the very form it
  got has declined, and the call is compiled. One that gives an equal
  copy is asked again about the copy, without end: that is the
  program's mistake, here as in SBCL.
- **Functions named `(setf name)`.** Such a function lives in a symbol
  of its own, and SETF calls it through that symbol. The compiler macro
  is kept with that symbol. For a call through it the macro gets
  `(funcall #'(setf name) new ...)`, the one way the standard writes
  such a call.
- **NOTINLINE and INLINE.** A body's declarations go into the
  compiler's environment (`declare-inlining`), the innermost first, and
  PROCLAIM keeps a mark with the function's symbol. A declaration in a
  body wins over the mark, so `(declare (inline name))` under a
  `(declaim (notinline name))` asks the macro, as in SBCL. The two
  symbols are exported from COMMON-LISP now. They mean nothing else:
  the compiler inlines no function.
- **A macro that fails.** Its call becomes a form that signals the
  macro's condition when it runs, which is what a failing macro's call
  becomes (`expand`). SBCL prints a warning and compiles the call. The
  compiler here has no way to warn while it compiles.
- **One function for two macros.** DEFINE-COMPILER-MACRO and
  DEFINE-SETF-EXPANDER make their functions with `%expander-function`:
  a macro's lambda list, `&whole`, `&environment`, a block, a text.
- **The evaluator never asks.** The standard says so. The program that
  answers the ANSI suite walks a form at its top level, and a kernel
  compiles it, so only `(compile nil '(lambda ...))` shows a compiler
  macro in both.

### What it costs

The compiler looks up a property for every call of a function that it
converts. I could not measure it by itself. The first x86_64 boot of
`make test`, which a Mac emulates, takes 102 s at 0.0.229, with this
and fourteen more issues in, where main's takes 96 s at 0.0.206: the
self-test has 37 texts more, and lisp/boot.lisp is longer.

### How I checked it

- **Against SBCL, by transcript.** 14 entries in tools/language.txt,
  which SBCL 2.6.10 and 2.6.0 answer alike. One difference stays out
  of them: SBCL 2.6.0 refuses `(declare (notinline name))` for a macro's
  name.
- **At a kernel.** Eight entries in tools/session.txt: the prompt, a
  function compiled before the macro went away, a file compiled by its
  own compiler macro, a macro that fails, a NOTINLINE, and two
  refusals.
- **In the self-test.** One compiled text, which every boot runs
  walked, compiled and translated.
- **The ANSI suite.** 22 tests pass that did not, none fewer. The
  issue's 18 all pass.
- **Planted mistakes.** I planted 22, one at a time. The checks
  stopped 20 as they were. Two needed a better entry in the session.
  That COMPILE-FILE defines a compiler macro as it meets it shows only
  right after COMPILE-FILE, since LOAD defines it again: the entry
  asks then. The entry for a compiler macro that is no function named
  CAR, and the planted mistake broke the boot instead of the entry: it
  names a function nobody has now.

## DEFINE-SYMBOL-MACRO (decided for issue #511, 2026-12-19, 0.0.221)

SYMBOL-MACROLET gave a name a form for the length of its body.
DEFINE-SYMBOL-MACRO gives it one everywhere.

### What I decided

- **The issue's second way: a flag on the symbol.** A symbol has a
  third flag, `LISP_SYMBOL_MACRO` (kernel/lisp/lisp.h), beside special
  and constant, and the form is in the property `%SYMBOL-MACRO`. The
  evaluator looks at the flag only for a name that nothing in sight
  binds. The first way, a property looked up at every such read, makes
  every global variable pay for a feature few programs use.
- **The form as written, and a copy to work on.** The property holds
  both. MACROEXPAND-1 gives the form as it was written. The evaluator
  keeps the expansion of a macro call in the form it evaluates, so it
  works on the copy; `%copy-form` leaves quoted data alone.
- **A binding in sight wins.** LET of the name makes a variable for
  its body, as the standard says, and SETQ of the name is SETF of the
  form.
- **A name is one thing.** A special variable or a constant cannot
  become a symbol macro: a PROGRAM-ERROR, as the standard says. DEFVAR,
  DEFPARAMETER and DEFCONSTANT refuse the name of a symbol macro.
  SBCL refuses DEFVAR and accepts DEFCONSTANT, which leaves a name
  that is both.
- **The compiler asks MACROEXPAND-1** for a name that nothing in sight
  binds (`convert-variable` and `c-setq`, lisp/compiler.lisp), so the
  walked and the compiled program read the same form.
- **COMPILE-FILE** evaluates a DEFINE-SYMBOL-MACRO as it meets it and
  writes it into the compiled file, as it does a DEFMACRO.

### How I checked it

- **Against SBCL, by transcript.** 17 entries in tools/language.txt,
  which SBCL 2.6.10 and 2.6.0 answer alike.
- **At a kernel.** 11 entries in tools/session.txt, among them a file
  that defines a name for a form and is compiled by it.
- **In the self-test.** One compiled text.
- **The ANSI suite.** Five tests pass that did not, none fewer.
- **Planted mistakes.** I planted 18, one at a time. The checks
  stopped 13 as they were. Five passed, and each has a check now:
  - DEFVAR and DEFCONSTANT of a symbol macro's name in the walked
    evaluator. The text asked through EVAL, which compiles at the
    self-test; it has the two forms themselves now.
  - The copy the evaluator works on. A macro call that is the whole
    form only swaps the copy's one cell, so the text has the call
    inside another form now.
  - The refusal of a name that is no symbol, and the definition at
    compile time, which shows only right after COMPILE-FILE: both are
    entries of the session.

## `*MACROEXPAND-HOOK*` (decided for issue #512, 2026-12-19, 0.0.222)

The standard puts one function between every macro and its form: the
value of `*MACROEXPAND-HOOK*`, which gets the function that expands,
the form and the environment. The variable was not there.

### What I decided

- **The issue's second way: every expansion calls the hook.** With the
  first way only MACROEXPAND-1 would, and a program that binds the
  hook around COMPILE or EVAL would hear nothing.
- **Who calls it.** In kernel/lisp/eval.c the evaluator, where it
  expands a macro call or reads or sets a name that stands for a form,
  and `lisp_macroexpand_1`. In lisp/compiler.lisp the compiler: a macro
  of the world through MACROEXPAND-1, a macro of MACROLET and a
  compiler macro through `expand-with`, a name of SYMBOL-MACROLET
  through `expand-symbol`.
- **FUNCALL costs nothing.** The variable holds the symbol FUNCALL to
  begin with, which is also what SBCL has there. While it holds that or
  FUNCALL's function, the C code expands as before, and pays the look
  at one variable.
- **The function that the hook gets.** A compiled macro has a function
  of a form and an environment already. A macro that the evaluator
  made and a special form that expands get a closure over `%expand`,
  and a name that stands for a form gets a closure that gives the form.
  `%hooked-expansion` (lisp/boot.lisp) makes them, since making a
  closure is easier there than in C. Each expands without the hook, as
  the function that MACRO-FUNCTION gives does.
- **Symbol macros go through it everywhere.** SBCL calls the hook for
  one in MACROEXPAND-1 and not in its compiler. The standard names no
  such exception, so the compiler here calls it too.
- **The environment.** The hook gets NIL for a form at the top level,
  where SBCL gives an environment object.

### What follows from the evaluator

A kernel compiles what is typed, and the compiler expands every macro
call of a form before the form runs. So a hook that the form itself
binds hears of none of them. The evaluator, which the first boot and
the program for the ANSI suite use, expands a call when it first comes
to it, and a hook that is bound then hears of it. Two things follow.

- A hook that the evaluator walks must not use a macro that it has not
  expanded yet, or expanding that macro calls the hook again, without
  end. `%hooked-expansion` binds the variable back to FUNCALL around its
  own COND for this reason.
- A text of the self-test cannot run the compiler under a hook: the
  compiler is walked there, the hook hears of its macros too, and the
  kernel's stack is too small for the calls inside calls. That check is
  in tools/session.txt.

### How I checked it

- **Against SBCL, by transcript.** 11 entries in tools/language.txt.
  They ask whether the hook heard of a name, not for all that it
  heard: SBCL's own macros go through its hook as well.
- **At a kernel.** 14 entries in tools/session.txt: MACROEXPAND-1 and
  EVAL under a hook, a hook that gives another form, two hooks that
  are no functions, and COMPILE under a hook for a macro, a macro of
  MACROLET, a name of SYMBOL-MACROLET, one of DEFINE-SYMBOL-MACRO and
  a compiler macro.
- **In the self-test.** One compiled text, and one for the evaluator
  alone, which compiled gives another answer.
- **The ANSI suite.** One test passes that did not, the symbol, and
  none fewer.
- **Planted mistakes.** I planted 12, one at a time, and the checks
  stopped each: the self-test eight, tools/language.txt two and the
  session two, the compiler's calls of the hook, which only a
  kernel's prompt shows.

## Who divided by zero (decided for issue #523, 2026-12-19, 0.0.223)

The standard gives every ARITHMETIC-ERROR two readers,
ARITHMETIC-ERROR-OPERATION and ARITHMETIC-ERROR-OPERANDS. ClaraOS had
the types and not the readers.

### What I decided

- **The issue's first way.** ARITHMETIC-ERROR has two slots, and a
  division by zero fills them. The second way, readers that always
  answer NIL, tells a handler nothing; the third fills them for every
  float error too, which SBCL does not do and nothing asked for.
- **The function the program called.** `(floor 7 0)` says FLOOR and
  `(7 0)`; `(/ 6 3 0)` says / and `(2 0)`, the division that failed.
  SBCL says / for FLOOR and MOD of integers, the numbers of its own
  inner division for a ratio, and NIL for a float on a Mac. A handler
  that reads the two wants what the program wrote, so ClaraOS says
  that for every kind of number.
- **Two calls in C.** A primitive that divides calls
  `lisp_dividing(a, b)` before it begins. Whatever finds the zero,
  among integers, ratios or floats, calls `lisp_division_by_zero()`,
  which makes the condition with both slots when the record is the
  running primitive's and with neither when it is not. So the code
  that finds the zero need not know who called it, and a primitive
  that never recorded cannot report the numbers of another.
- **EXPT says itself.** It is written in Lisp over /, and made
  `(expt 0 -1)` a division of 1 by 0. It makes the condition with
  EXPT and `(0 -1)` now, as SBCL does.
- **The rest is NIL.** An overflow, and a division by zero that a
  float's own function finds, `(log 0)`. The substrate makes those
  with no slots, so the two readers are written by hand and answer
  NIL for a slot that is not there.

### How I checked it

- **Against SBCL.** 19 entries in tools/language.txt that ClaraOS,
  SBCL 2.6.10 on a Mac and SBCL 2.6.0 on Linux answer alike: / of
  integers, compiled and through MAPCAR, EXPT, conditions made with
  the two arguments, and the readers' own errors.
- **At a kernel.** Five entries in tools/session.txt and one text in
  the self-test hold what is ClaraOS's own: FLOOR and its kin, a
  ratio, a float, a complex number, and NIL for an overflow.
- **The ANSI suite.** Nine tests pass that did not: the seven of
  numbers/arithmetic-error.lsp and the two symbols. SUBTYPEP.AND.4,
  which draws its types at random, failed in this run (#490).
- **Planted mistakes.** I planted 16, one at a time. The checks
  stopped 15 as they were. One passed: a condition that took the
  numbers of an earlier division by another function. The text of the
  self-test divides, and then asks `(log 0)`, now.

## `*PRINT-CIRCLE*` (decided for issue #439, 2026-12-20, 0.0.229)

The reader takes `#1=` and `#1#` since 0.0.113. The printer wrote a
list that leads back into itself until it had written 65,536 objects,
and an object that was in a list twice came back from the reader as
two.

### What I decided

- **In C, where the issue points.** The printer goes through the
  object once before it writes, and keeps what it comes to. That
  round is the printer itself, told to write nowhere
  (`p->noting`): it takes the same steps as the round that writes, so
  it stops where `*PRINT-LENGTH*` and `*PRINT-LEVEL*` stop the text,
  and an object that is cut off is not counted. A second walker
  would have to copy every one of those rules.
- **A table by address.** A vector of pairs, an object and how it was
  come to: once, twice, or the number of its label. Objects stay
  where they are (the collector moves nothing), so the address finds
  one. The table doubles when it is half full, and nothing collects
  while the printer runs. With no room for it the printer writes as
  it does without the variable.
- **Every round does both.** A piece of writing is several rounds of
  the printer: one to find what Lisp writes, one to count, one to
  store. Each makes its own table and gives out its own numbers, in
  the order of the text, so they agree. One table for all rounds
  would have to know which round wrote a label.
- **What gets a label.** Everything but a number, a character and a
  symbol in a package: two of those cannot be told apart in a text.
  That is SBCL's rule, and it gives a string and a symbol in no
  package a label. The first way I thought of, lists and vectors
  only, would read `(#:G #:G)` back as two symbols.
- **The label before the level.** An object that was written before
  is its `#1#` however deep it lies, and `#1=#` is what a labelled
  object beyond `*PRINT-LEVEL*` looks like. SBCL has both.
- **The rest of a list.** A cons that is there twice and is the rest
  of a list goes behind a dot: `(1 . #1=(2 3 . #1#))`.
- **Lisp in the middle hears NIL or T as it was.** A method of
  PRINT-OBJECT runs with `*PRINT-CIRCLE*` bound to what the piece of
  writing began with. What a condition says is made with NIL, like
  the other variables.
- **The pretty printer asks, and hands over.** It gives out no
  labels. While the variable is true it asks the printer once, at
  the outermost object, whether that object holds something twice
  (`cl::%shared-p`). If so the printer writes the object, on one
  line. So a list that leads back into itself ends under
  `*PRINT-PRETTY*` too, and the text reads back. The pretty
  printer's own labels are #620: its blocks and the printer would
  share one table, and the rounds above would have to be told apart
  in it.

### What follows

- A method of PRINT-OBJECT that writes parts of its object starts a
  text of its own. A label there counts from 1, and what the parts
  share with the text around them is written twice (#620).
- `*PRINT-CIRCLE*` true costs a second pass over every object with
  parts, and a table of 64 words or more for each round. A number, a
  string and a symbol are written as before.

### How I checked it

- **Against SBCL.** 30 entries in tools/language.txt that ClaraOS,
  SBCL 2.6.10 on a Mac and SBCL 2.6.0 on Linux answer alike: lists,
  rests, vectors, arrays, structures, strings, symbols in no package,
  the limits, FORMAT, an instance with a method, the pretty printer,
  and texts that are read back and compared.
- **At a kernel.** Eight entries in tools/session.txt, the prompt
  among them, and one text in the self-test, which runs walked,
  compiled and translated.
- **The ANSI suite.** 25 tests pass that did not, and none fewer:
  the issue's five, PRINT.CONS.RANDOM.2, which writes 50 lists that
  lead into themselves at random and reads each back, nine that bind
  the variable, eight of the pretty printer, WITH-STANDARD-IO-SYNTAX.5
  and the symbol.
- **Planted mistakes.** I planted 22, one at a time. The checks
  stopped 20 as they were. One changes no answer: the substrate
  exports the name already. One passed: a table that forgot what it
  held when it grew. The entry named its object a third time, at the
  end of the list, which brought the label back; it names another
  object there now, and the mistake is noticed.

## Eleven language items and two test issues: a loop that is not possible, a class that waits, a deleted package (decisions for issues #596 to #606, #570 and #578, 2026-12-20, 0.0.230 to 0.0.240)

Thirteen issues are in one pull request, in the sequence that Julio
gave. In eleven issues, the ANSI suite and SBCL agree, and ClaraOS gave
a different answer. Each of these has a version. Two issues are about
the tests and have no version. Each issue gave alternatives and no
decision. These are the alternatives that I selected.

### LOOP (#596, #597 and #598, 0.0.230 to 0.0.232)

- **Each LOOP error is a PROGRAM-ERROR**: the second alternative of
  #596, and the behavior of SBCL. The standard wants a PROGRAM-ERROR for
  three conditions. A program that handles those three wants the same
  type for the others. One function, `refuse`, signals them all. In
  SBCL, where the host tests load lisp/loop.lisp, the condition is a
  type of that file with the same text.
- **A loop names a variable one time.** `add-variable` keeps the names
  of the loop (`*names*`), and LOOP rejects a second clause with a name.
  Examples are two FOR, two WITH, a pattern such as `(x . x)`, and a
  hash table key and value. INTO uses the same list, and thus it cannot
  use a WITH variable. Two clauses that collect into one variable in the
  same manner continue to be one variable.
- **Two clauses that give the loop its value.** ALWAYS, NEVER and
  THEREIS set `*judged*`. LOOP rejects a clause that collects without
  INTO when one of them is in the loop, in each sequence. The three
  continue to go together.
- **A type gives the start value of a number** (#597). `pass-type` reads
  `of-type` and a type, or `fixnum`, `float`, `t` and `nil` with no
  `of-type`. `zero-of` knows a type by its name, or by the first name of
  a list: 0, 0.0, 0.0d0, and NIL for all other types. LOOP does not
  compare a value with a type. SBCL declares the variable, and a type
  declaration has no effect in ClaraOS.
- **The four items of #598**, its first alternative. NIL counts in a
  variable that the loop does not show. MINIMIZE and MAXIMIZE are one
  type of collection. LOOP binds `it` for the clause immediately after
  the test, and for no other clause. FOR with IN stops as ENDP does
  (`no-list`), with a TYPE-ERROR that has the atom as its datum and LIST
  as the type.
- **The fifth item stays as in SBCL.** A counter that `finally` returns
  is the value that stopped the loop. The suite wants the last value in
  the limits, and identifies its four tests as a problem in the text of
  the standard. To pass them, each loop that counts must do the test of
  the subsequent value before it assigns that value.

### DEFCLASS and DEFGENERIC reject an incorrect form with a PROGRAM-ERROR (#599, 0.0.233)

- **New checks, and one type for an incorrect form**: the first
  alternative of the issue. A definition with an incorrect form is a
  PROGRAM-ERROR. An error with its cause in the world stays a plain
  error. Examples are a class that is not there, a class sequence that
  is not possible, and a metaclass that does not accept the superclass.
- **Through a shim.** lisp/clos.lisp also loads in SBCL, and can name
  `cl::%make-condition` only at its top. Thus `wrong-program` is the
  seventeenth function there, and lisp/host/objects.lisp gives SBCL a
  PROGRAM-ERROR type with the same text.
- **A call is a program too.** A keyword that no method accepts, and an
  odd number of keyword arguments, are PROGRAM-ERRORs, as the standard
  tells for a call.
- **One difference from SBCL.** ClaraOS rejects `:allocation :nowhere`.
  SBCL makes the class, and the slot has no storage.

### A class before its superclass (#600, 0.0.234)

- **A stand-in, as in SBCL**: the first alternative of the issue. For a
  name without a class, `class-above` gives DEFCLASS a class of the type
  CLARA.MOP:FORWARD-REFERENCED-CLASS that has the name and nothing else.
  The stand-in is in the direct superclasses of the class that named it,
  and in no other position. FIND-CLASS does not find it. Thus the name
  is not a type and not a method parameter, and you cannot make an
  instance of it. That part of the SBCL behavior is #621.
- **The first use calculates the class that waits.** `finalize` calls
  `missing-above` first. That function examines the superclasses and
  replaces each stand-in with the class of that name when there is one.
  It names a class that is not there, and `refuse-waiting` makes the
  error from that name. Thus a new class does not tell other classes
  that it is there, and a class does not know its subclasses.
- **The checks of DEFCLASS move to that moment.** ClaraOS does these
  checks when it calculates the class the first time. The checks are a
  structure or a built-in class as the superclass (`check-above`), the
  metaclass (`check-meta`), and the class sequence. The first
  MAKE-INSTANCE names an error that DEFCLASS named before.
- **A second definition can make a class wait.** A class that gets a
  superclass that is not there keeps its instances as they are. ClaraOS
  updates them when you can use the class again, with the same count
  that updates each instance.
- **A class with `:metaclass` cannot wait.** CLARA.MOP:ENSURE-CLASS
  makes it from classes, not names, and VALIDATE-SUPERCLASS wants the
  two classes. #621.

### The call rejects a method that does not agree with its combination (#601, 0.0.235)

- **The call, and not the definition**: the first alternative of the
  issue. In "Objects", for 0.0.71, I made the definition reject such a
  method, because the best position for an error message is where the
  error is. The standard tells for the short form that the error occurs
  when the system combines the methods. The suite defines the method
  before its handler starts, and SBCL waits for the call. A file that a
  different Lisp loads must load here.
- **One rule for each combination.** DEFMETHOD compares the lambda list
  with the generic function and does not examine the qualifiers
  (`check-method`). `misplaced` names the method when the system
  combines the methods of a call. `short-form` calls it, `sorted-into`
  calls it for the long form, and `standard-effective` calls it for a
  method with a different qualifier, or with two.
- **Only a call that the method is applicable to is an error.** The
  other calls of the generic function are correct, and the suite does
  this test with `append`.
- **A second DEFGENERIC continues to remove** the methods that do not
  agree. SBCL keeps them.

### FORMAT: a width that is less than zero (#602, 0.0.236)

- **No width**: the third alternative of the issue. `field` in
  lisp/format.lisp ignores a width that is less than zero, for `~A`,
  `~S`, `~D`, `~B`, `~O`, `~X` and `~R`. SBCL signals an error. The
  behavior that the suite wants has no cost. A width from `V` is a
  number that a program calculated, and FORMAT writes a text that is too
  wide as it is.
- **`~F` stays as SBCL writes it.** The field can be too narrow for a
  digit on each side of the point. Then the suite wants `0.` and `.0`,
  and SBCL writes the digits that go in. ClaraOS writes floats as SBCL
  writes them, to the character. Eight tests are not sufficient cause
  for a second rule.

### Packages (#603, #604 and #605, 0.0.237 to 0.0.239)

- **DEFPACKAGE examines the options first** (#603, first alternative).
  `%defpackage` reads all options. Then it compares the names of
  `:shadow`, `:shadowing-import-from`, `:import-from` and `:intern` with
  each other, and `:export` with `:intern` (`%apart`). It makes the
  package only after that. Thus a definition that it rejects makes no
  package.
- **A deleted package has no name** (#604, first alternative).
  `p_delete_package` sets the name and the nicknames to NIL. The symbols
  that had their home there have no home package (`lisp_disown`,
  symbol.c), as in SBCL. The standard does not specify their home. A
  symbol with a home that has no name gives one result in the printer
  and a different result in SYMBOL-PACKAGE. The printer writes
  `#<PACKAGE (deleted)>`, the text of SBCL without the address.
- **The functions continue to accept a deleted package.** The second
  alternative of the issue is #622. It changes each package function
  through `package_of`. (Changed in 0.0.332: the functions that change
  a package or find a name in it refuse a deleted package, and so does
  the reader.)
- **CONTINUE, in Lisp** (#605). MAKE-PACKAGE and DELETE-PACKAGE are
  functions of lisp/boot.lisp that call the primitives `%make-package`
  and `%delete-package`, because Lisp code makes a restart. Each restart
  is there for a PACKAGE-ERROR, and for a program that calls CONTINUE
  with no condition (`%package-error-p`). A TYPE-ERROR of the same call
  has no CONTINUE. The test uses the substrate function, because TYPEP
  comes with lisp/clos.lisp.
- **Each CONTINUE does what SBCL does**, and the transcript has the
  answers. MAKE-PACKAGE gives the package that has the name, and does
  not add a nickname that a different package has. DELETE-PACKAGE
  removes the package from the packages that use it and deletes it. For
  a name without a package it deletes nothing. DEFPACKAGE makes the
  symbol in the package that did not have it.
- **DELETE-PACKAGE rejects the five system packages** as before, with a
  plain error and no restart.

### Declarations (#606, 0.0.240)

- **The names, and a check in PROCLAIM**: the first two alternatives of
  the issue. Eleven declaration names are external in COMMON-LISP.
  PROCLAIM signals a TYPE-ERROR for a declaration that is not a proper
  list, with the last item as its datum.
- **No warning for a declaration that the system does not know.** The
  third alternative is #623. For that, PROCLAIM must keep the names of
  `declaration`, and three functions that read declarations must use
  them.

### The disks of the first AArch64 sessions (#570)

- **48 MiB, through `--size`.** tools/mkdisk.py accepted `--size` only
  for a FAT32 volume. It accepts it for FAT12 and FAT16 at this time,
  and makes the clusters two times as large until the FAT type can count
  them. A FAT12 volume has 4,084 clusters at most, and thus 48 MiB has
  clusters of 16 KiB. The tool rejects a size that makes clusters larger
  than 64 KiB. The first two sessions use 48 MiB in the Makefile, as the
  network boot does from #539.
- **The sizes that a person sees stay.** A USB disk of the tests and the
  disks without `--size` did not change. Thus the manual and
  tools/usb.txt did not change. tools/volumes.txt names the system
  volume, which is 46 MiB at this time.
- **Alternatives that I did not select**: No change, with 2.8 MiB free
  at 0.0.229 and less with each language item. A shorter world (#538),
  which is more work than a test issue. Larger disks only for the
  kernels that check themselves, which gives the two run types two disk
  types.
- **The free space.** After its session, the FAT16 disk has 20.1 MiB
  free and the FAT12 disk has 20.6 MiB. The FAT16 disk of 30 MiB had 2.8
  MiB at 0.0.229. With the kernels that check themselves, the values are
  19.2 and 19.8 MiB.

### The time of the boot that collects at each safe point (#578)

- **More time: 2,100 s with the usual kernels.** Julio selected more
  time two times before (#359, #506). The boot used 1,170 of 1,500 s on
  a slow runner at 0.0.199, and the time increases with each language
  item in Lisp. 35 minutes go into the 45 minutes of the `boots` job,
  with the build and the other steps.
- **The kernels that check themselves keep 1,500 s, multiplied by
  three.** 2,100 s multiplied by three is 105 minutes, and the job has
  90 minutes (`timeout-minutes` in sanitizers.yml). Julio changes that
  file, and the pull request gives a value that is sufficient.
- **Where the time goes.** In an emulated boot of 0.0.229 with the time
  of each line, the self-test texts in the evaluator are 51% of the
  boot. The compiled and the translated texts with the files of the
  world are 17%, and the typed session is 31%. The numbers in the line
  that the kernel writes are collections, not milliseconds. I read them
  incorrectly at first.
- **The collections are not in a small number of texts.** The 788 texts
  of `evaluations` make 122,676 of the 129,788 collections of that part,
  and the largest text makes 8,449. 25 texts make more than 1,000 each.
  A limit of 1,000 collections for each text decreases them by 23%, and
  a limit of 500 decreases them by 39%. Each limit also removes a check.
- **The branch and main.** Four boots operated at the same time, two of
  each kernel, emulated, with other checks on the Mac. The branch used
  1,519 and 1,522 s. Main used 1,499 s, and one boot of main stopped at
  its limit of 1,500 s. That is 1.4% more time, for 2.5% more
  collections. The boot of main at its limit on a busy computer is the
  cause to give more time.
- **Alternatives that I did not select**: A collection at each second
  safe point, which decreases the time and the number of examined points
  by half. Fewer texts. No change.

### What stays

- FIND-CLASS and SUBTYPEP for a class that waits, and a class with
  `:metaclass` before its superclass: #621.
- INTERN, USE-PACKAGE, EXPORT and the reader accept a deleted package:
  #622.
- A declaration that the system does not know gives no warning, and a
  name can be a type and a declaration: #623.
- A name conflict in USE-PACKAGE, IMPORT and UNINTERN gives no restart:
  #532, which was open.
- LOOP.1.40 to .43 and eight tests of `~F`, where SBCL and the suite are
  different and ClaraOS agrees with SBCL.
- The host tests stop with no message when SBCL cannot print the text of
  an error: #624.

### How I tested it

- **With SBCL.** 86 new entries in tools/language.txt, 65 of LOOP and 21
  of packages and declarations, and 25 in tools/objects.txt, for which
  the CLOS of SBCL gives the same answers. lisp/loop.lisp and
  lisp/clos.lisp in SBCL give the same text for each error, character by
  character. Where ClaraOS is different from SBCL by design,
  lisp/host/tests.lisp tests only lisp/format.lisp and lisp/clos.lisp.
- **At a kernel.** Six texts in the self-test, which the kernel walks,
  compiles and translates. Two changed forms of tools/resumed.txt. Nine
  forms in three sessions of the manual. The self-test stopped the first
  boot one time: a restart of mine called TYPEP, which lisp/boot.lisp
  does not have.
- **The ANSI suite.** 203 more tests pass, and no test that passed on
  main fails. They are 66 of LOOP, 32 of DEFCLASS and DEFGENERIC, 4 of
  classes that wait, 20 of method combinations, 34 of FORMAT, 29 of
  packages and 18 of declarations.
- **Errors that I put into the code.** I put in 52, one at a time, each
  in a copy of the tree. The checks found 45. Seven passed: an INTO
  variable that the loop did not keep, a type for a pattern in a
  pattern, a structure as the superclass of a class that waits, a method
  with two qualifiers in the standard combination, CONTINUE with no
  condition, and two in the C code that removes the home of the symbols
  of a deleted package. Ten more entries in the two transcripts find all
  seven. Three of the 45 stop the host tests with no message, because
  SBCL cannot print the text of the error: #624.
- **The full run.** `make test` passes its 23 boots. The host tests have
  140,830 checks in SBCL 2.6.10, and 140,822 in the SBCL of the CI
  container. With the kernels that check themselves, `make test-x86_64`,
  `make test-aarch64-gic2` and the first AArch64 boot pass. A copy of
  the two disks of Julio accepts 0.0.240 as an upgrade from 0.0.206. The
  thirteen files of Julio load, and the session of Julio gives the same
  answers as in 0.0.229.

## Compiled files: macros in a form, forms in a MACROLET and objects with no text. More time for CI (decisions for issues #607, #608, #609 and #626, 2026-12-21, 0.0.241 to 0.0.243)

### Macros in a form (#607, 0.0.241)

- **The compiler finds the macro calls**: the first alternative of the
  issue, with no new walker. COMPILE-FILE compiles each form one time
  and discards the code. Each expansion in ClaraOS goes through
  `*MACROEXPAND-HOOK*`. A hook of COMPILE-FILE records each call and its
  expansion. `%dump-replaced` then writes a copy of the form with the
  expansions in the positions of the calls.
- **Only the macros of a program.** A macro of the system has the same
  effect in each version, and its expansion can name internal functions
  that change. A compiler macro is an optimization, and LOAD applies
  it. The file keeps the two as the source has them.
- **A form in a QUOTE stays as it is.** A macro can put one form into its
  expansion two times, as code and as a constant. The copy does not go
  into a QUOTE.
- **LOAD-TIME-VALUE**: the hook gives the compiler the form, and
  COMPILE-FILE does not evaluate it. The file keeps the
  LOAD-TIME-VALUE, with the macros in its form expanded.
- **A form with an expansion that contains a function goes into the
  file as the source has it.** A function has no text. LOAD expands the
  macros of such a form, as it did before 0.0.241.
- **A macro call that signals an error stays in the file as the source
  has it**, and LOAD gives the error. The other calls of the form are
  expanded. The compiler of ClaraOS does not stop at such a call.
- **COMPILE-FILE compiles only a form that names a macro of a
  program.** `%names-macro-p` looks for such a name in the form. A file
  that has no macro of its own compiles in the same time as before.

### Forms in a MACROLET (#608, 0.0.242)

- **The forms in a MACROLET, a SYMBOL-MACROLET and a LOCALLY at the top
  level are top-level forms**: the first alternative of the issue.
  `%compile-top-level` keeps a list of the forms around the position.
  `%wrapped` puts each inner form back into them before COMPILE-FILE
  evaluates or writes the form.
- **A local macro at the top level**: COMPILE-FILE expands it with the
  environment of its position. A small macro, `%environment-here`,
  gives `%top-level-expansion` that environment. COMPILE-FILE evaluates
  it in the forms around the position.
- **The declarations of a LOCALLY** go around each form of its body.

### Objects with no text (#609, 0.0.243)

- **A label for a list or a simple vector that a form contains two
  times**: the first alternative of the issue. `%dump-text` writes
  `#1=` and `#1#`, and the reader makes one object again. A list that
  contains itself has a label too. A form with no such object has no
  label, thus most files do not change.
- **A hash table is two forms**: MAKE-HASH-TABLE with the same test, and
  `%load-table` with the keys and the values. The second form comes
  after the first, thus a hash table can contain itself.
- **An array of objects is two forms too**: MAKE-ARRAY with the same
  dimensions, and `%load-array` with the elements. The title of the
  issue does not name arrays, but its text does. A simple vector stays
  a text, `#(...)`. The array in the file has no fill pointer and is
  not adjustable. The standard lets an implementation do that (CLHS
  3.2.4.2.2).
- **The first line says form 2.** A LOAD of 0.0.240 does not have
  `%load-table` and `%load-array`. LOAD accepts each number, thus a
  file of form 1 loads as before.
- **A function has no text**, as before. For a source that contains a
  function as a constant, COMPILE-FILE signals the error of
  MAKE-LOAD-FORM.

### More time for CI (#626, and the GC stress boot)

- **The first boot of each machine has 300 s**, and not 180 s: the
  first alternative of #626. With 0.0.240 the first x86_64 boot was 173
  s and 175 s on slow runners. A shorter first session, the second
  alternative, moves entries between sessions each time the session
  becomes longer.
- **The GC stress boot is two boots**, each in a CI job of its own. With
  0.0.240 the one boot was 1,998 s of its 2,100 s on a slow runner, and
  its time increases with each language item. The first half collects
  at each safe point of the evaluator. The second half does the same
  for compiled code and for processor code, and then types the session.
  Each half has 2,100 s, and the job limit of 45 minutes does not
  change.
- **The file `\clara\stress` selects the half** with its first words,
  `the evaluator` or `compiled code`. tools/boottest.sh writes the words
  into the disk image (`STRESS=`, tools/mkdisk.py `--stress`). Other
  words select the two halves in one boot, thus a disk from an older
  session does the full boot.
- **The alternative that I did not select**: more time again, 3,000 s
  and a job of 60 minutes. That moves the limit, and the time continues
  to increase.
- **The kernels with the sanitizers**: each half has 1,400 s multiplied by
  three, 4,200 s. The one boot had 4,500 s. With 0.0.240 it used 1,880 s,
  and 2,874 s on a slow runner. With the 900 s of the first session, a
  job has 85 minutes of boots in its 90 minutes.
- **Those kernels get less from the two halves.** In the run of
  2026-12-21, the half for the evaluator used 786 s and the half for
  compiled code used 2,289 s. That is 55% of the limit. The one boot
  used 64% of its limit on a slow runner. The alternative is 1,500 s
  again for each half, and 100 minutes for the job. The limit of the
  job is a decision for Julio.

### What stays

- LOAD and EVAL compile the body of an EVAL-WHEN, a MACROLET, a
  SYMBOL-MACROLET and a LOCALLY as one form. A macro that the body
  defines is not there for the next form of the body (#627, done in
  0.0.265).
- The reader function of a DEFINE-CONDITION replaces a generic function
  of the same name (#628, done in 0.0.266).
- ASDF 3.3.7 does not load as it is. The first load is in #358. The
  package `asdf` is the port, from 0.0.267.

## Thirteen issues: type errors, three places, bytes through streams, the slots of a structure (decisions for issues #492, #335, #469, #613, #408, #616, #591, #501, #614, #590, #623, #592 and #593, 2026-12-21, 0.0.244 to 0.0.256)

Thirteen issues are in one pull request, in the sequence that Julio
gave. Twelve issues change the language, and each of these has a
version. #593 is about the tests and has no version. The pull request
also corrects the listener, because a sanitizer job on main failed.
Where an issue gave alternatives, these are the alternatives that I
selected.

### A Ctrl-C while the listener reads (0.0.244)

- **The failure.** The Sanitizers run of main (64206a0) failed in its
  x86_64 job. The session types a loop and then Ctrl-C. That Ctrl-C came
  after the loop stopped, while the listener read the subsequent line.
  No handler was there. The condition left the listener, and the kernel
  started the listener again with the condition as its argument. A `b`
  in the debugger then showed one more frame than the session expects.
- **The correction.** `answer-lines` (lisp/listener.lisp) handles a
  SERIOUS-CONDITION around a full turn, and the turn includes the read.
  It writes the error as the prompt does, and continues with an empty
  line. `*` keeps its value.
- **The check.** A session with `#.(loop)` and Ctrl-C failed on the
  kernel of main and passes with the correction. tools/session.txt has
  that entry. The second attempt of the failed job passed with no
  change, which agrees with a race.

### TYPE-ERRORs (#492, 0.0.245, and #335, 0.0.246)

- **A call of an object that is no function is a TYPE-ERROR**: the
  third alternative of #492. `lisp_apply` (kernel/lisp/eval.c) signals
  it for FUNCALL, APPLY and each function that calls a function. The
  datum is the object, and the type is `(OR FUNCTION SYMBOL)`. A symbol
  with no function is an UNDEFINED-FUNCTION, as before.
- **The refusals in the Lisp files are TYPE-ERRORs too.** These
  are PARSE-INTEGER, the three STRING-TRIM functions, NCONC,
  FMAKUNBOUND, COMPILE, COERCE and the `~{` of FORMAT. In
  lisp/boot.lisp they use `%type-error`. lisp/clos.lisp and
  lisp/format.lisp load in SBCL too, thus they signal a
  SIMPLE-TYPE-ERROR.
- **The five calls that ClaraOS accepted are errors.** `(endp 5)`,
  `(copy-list 5)` and `(values-list 5)` want a LIST. `(svref "abc" 0)`
  wants a SIMPLE-VECTOR, and SVREF is a primitive of its own
  (`p_svref`). The fifth, a LOOP with `in 5`, was a TYPE-ERROR
  before this change.
- **What stays a plain error**: a call of the function of a macro with
  arguments that are not a form and an environment.
- **FIND, POSITION and COUNT on a list that ends in an atom** (#335).
  `%seek` signals a TYPE-ERROR when the walk comes to that end. The
  datum is the atom and the type is LIST. A walk that stops before the
  end gives its answer: `(find 1 '(1 2 . 3))` is 1, and an `:end` that
  is in the list stops the walk. SBCL signals the error for the `:end`
  too.

### A function as the text of a condition (#469, 0.0.247)

- **One place in C and one in Lisp.** `condition_of`
  (kernel/lisp/builtin.c) and `%said` (lisp/boot.lisp) accept a
  function where they accepted a string. ERROR, WARN, CERROR, SIGNAL,
  BREAK and ASSERT go through them. The report calls the function with
  the stream and the arguments, as FORMAT does.

### A vector of the element type NIL is a string (#613, 0.0.248)

- **More than the first alternative.** The first alternative changes
  SUBTYPEP only. Then `(typep x 'string)` is true and `(stringp x)` is
  false for the same object. I changed the two together: STRINGP,
  SIMPLE-STRING-P, TYPEP, TYPE-OF, CLASS-OF, the printer and the string
  functions know such a vector as a string.
- **The elements are in a string.** `struct lisp_array` has a field
  `text` (kernel/lisp/lisp.h). A vector of the element type NIL has a
  string of NUL characters as its storage, and `string_of_nothing`
  knows it. A world from before 0.0.248 has a vector there, and such an
  object stays no string.
- **STRING and SIMPLE-STRING are an OR** in the canonical form of
  lisp/clos.lisp: the characters, or `no-element`. BASE-STRING stays a
  vector of characters only. Thus `(subtypep 'string '(vector
  character))` is false, as the suite and the standard want.
- **`(string x)` gives the object itself** for such a vector. For each
  other string that is not simple it gives a copy, as before, because
  callers in the kernel want a simple string.
- **What stays**: a program can read an element of such a vector that
  is not empty, and gets a NUL character (#630). STRING gives a copy of
  each other string that is not simple, and the standard wants the
  object (#631).

### `*READ-DEFAULT-FLOAT-FORMAT*` (#408, 0.0.249)

- **The reader and the printer ask one function**, `lisp_float_usual`
  (kernel/lisp/read.c). It is true when the variable is DOUBLE-FLOAT or
  LONG-FLOAT. A number with no letter, or with an `e`, is of that kind.
  The printer writes no letter for that kind, and `d` or `f` for the
  other kind. `~E` writes the same letter (`marker-of`,
  lisp/format.lisp).
- **WITH-STANDARD-IO-SYNTAX binds it** to SINGLE-FLOAT, and thus binds
  all twenty-one variables of the standard.
- **A value that is no float type** makes the reader and the printer
  go by SINGLE-FLOAT. They signal no error for it.

### Three places (#616, 0.0.250)

- **An expander for each**, with DEFINE-SETF-EXPANDER in
  lisp/boot.lisp: the first alternative.
- **VALUES** asks GET-SETF-EXPANSION for each place in it and takes
  one new value for each place. A place in it that takes more values
  than one, such as a second VALUES, takes one value and NIL for its
  others (CLHS 5.1.2.3).
- **PSETF, ROTATEF and SHIFTF take such a place.** They bind as many
  variables as the place has stores (`%value-names`, `%bound`,
  `%given`).
- **THE** puts a THE of the type around the new values.
- **APPLY accepts each name that a function writes**, and not only
  AREF, BIT and SBIT. The function is the one that the short form of
  DEFSETF named, or `(setf name)`. A name with an expander, or with the
  long form of DEFSETF, is an error. A function that does not have
  the form `#'name` is an error too.
- **What stays**: PSETF evaluates the forms of all its places before
  the first new value (#633). PSETF.ORDER.2 of the suite wants the
  sequence of SETF. It failed before this change too.

### A generic function with too few arguments (#591, 0.0.251)

- **A PROGRAM-ERROR, and the words say "1 argument"**: the second
  alternative. One function, `too-few`, signals it for `applicable`,
  `classes-of` and `dispatch` (lisp/clos.lisp).
- **`dispatch` does the check first**, before it looks at the calls
  that it kept. Without that, a call with too few arguments after a
  good call found a method and signaled a different error.

### The type of a new sequence (#501, 0.0.252, and #614, 0.0.253)

- **`%kind` asks SUBTYPEP about a type that it does not know by name**:
  the first alternative of #501. `sequence-kind` (lisp/clos.lisp) says
  LIST, STRING, BIT-VECTOR or VECTOR. Before lisp/clos.lisp loads,
  `%kind` knows the names only, as before.
- **A type with two kinds of vector is a TYPE-ERROR**: the first
  alternative of #614, for COERCE and for the four functions.
  `several-kinds-p` finds it. `(or (vector t 10) (vector t 5))` is one
  kind, and the four functions accept it.
- **A size that the type does not have is a TYPE-ERROR** when SUBTYPEP
  is sure. When SUBTYPEP is not sure, the function makes the sequence.
- **SBCL does less here.** It rejects a type of DEFTYPE that expands to
  an OR, and `(or (vector t 10) (vector t 5))`, as "too hairy". The
  suite wants the two.

### Bytes through the streams that stand for others (#590, 0.0.254)

- **READ-BYTE and WRITE-BYTE hand the byte on**: the first alternative.
  A concatenated stream reads from its first stream that has a byte. An
  echo stream writes each byte that it reads. A broadcast stream writes
  to each of its streams.
- **`%byte-end` finds the stream of bytes** that a stream reads from or
  writes to, through synonym, two-way, echo, concatenated and broadcast
  streams. `%bytes-p` takes a direction, because an echo stream and a
  two-way stream have two ends. READ-SEQUENCE, WRITE-SEQUENCE and
  STREAM-ELEMENT-TYPE use the two.
- **What stays**: STREAM-ELEMENT-TYPE of a broadcast stream with no
  streams is CHARACTER, and the standard wants T (#632). No test of the
  suite asks for it.

### Declarations (#623, 0.0.255)

- **The second alternative, with a STYLE-WARNING.** PROCLAIM keeps the
  names that `declaration` gives it. A declaration with a name that the
  system does not know gets a warning. The four forms that define a
  type reject the name of a declaration, and `declaration` rejects the
  name of a type.
- **A STYLE-WARNING, and not a WARNING.** COMPILE and COMPILE-FILE
  count a WARNING as a failure. With a WARNING, a file from a different
  Lisp that has such a declaration does not compile. The suite accepts
  the two types.
- **One time for each name.** The evaluator reads the declarations of a
  body each time the body runs. The name gets a flag in its header
  (`LISP_DECLARATION`, kernel/lisp/lisp.h), and `declarations`
  (kernel/lisp/eval.c) calls Lisp only for a name with no flag. The ten
  names of the standard have the flag from the start.
- **The name of a type is no unknown declaration**: `(fixnum x)` is
  `(type fixnum x)`. `%unknown-declaration` asks lisp/clos.lisp
  (`%type-name-p`). Before that file loads, nothing gets a warning.
- **SBCL signals a WARNING.** Thus the entries about the warning are in
  tools/session.txt and not in tools/language.txt.
- **The check of the evaluator runs for the self-test only.** In a
  full world EVAL and LOAD compile each form, and the compiler does the
  check. The evaluator does it for a form that the kernel gives it. One
  text of the self-test has an unknown declaration. `(cl::%self-test)`
  in the resumed boot gives that text to the evaluator in a full world.

### The slots of a structure and of a condition (#592, 0.0.256)

- **The third alternative**: SLOT-VALUE, its SETF, SLOT-BOUNDP,
  SLOT-EXISTS-P and WITH-SLOTS for a structure and for a condition.
- **A structure**: a slot is the place that DEFSTRUCT gave it, with the
  slots of an included type. `(setf slot-value)` writes a read-only
  slot, as in SBCL. SLOT-MAKUNBOUND is an error, because a slot of a structure
  always has a value.
- **A condition**: the slots are those that DEFINE-CONDITION named for
  the type and the types above it. A slot with no value is an
  UNBOUND-SLOT. SETF and SLOT-MAKUNBOUND change the condition
  (`%set-condition-slots`, kernel/lisp/builtin.c).
- **A condition of the system has no slots by name.** `(slot-value c
  'datum)` of a TYPE-ERROR finds no slot. The standard gives no names
  for them.
- **MAKE-LOAD-FORM-SAVING-SLOTS does not change.** Its second form for
  a structure sets each slot with a function of the system.

### The four tests that want a directory (#593)

- **One form for the chapter `streams`** (`LEFT`, tools/ansi/run.py).
  The runner gives each chapter a disk of its own. In the suite's own
  run, ENSURE-DIRECTORIES-EXIST.8 of `files` makes `scratch/`, and four
  tests of `streams` write a file there. The runner gives the chapter
  the form that makes the directory, after the common files and before
  the files of the chapter.
- **Not the third alternative of the issue**, a `scratch/` in each
  image. With that, ENSURE-DIRECTORIES-EXIST.8 finds the directory and
  no longer tests that it makes one.

### What stays

- A read of an element of a vector of the element type NIL gives a NUL
  character (#630).
- STRING gives a copy of a string that is not simple (#631).
- STREAM-ELEMENT-TYPE of a broadcast stream with no streams is
  CHARACTER (#632).
- PSETF evaluates the forms of all its places before the first new
  value (#633). PSETF.ORDER.2, PSETF.7 and PSETF.8 fail for this.
- `~E` keeps the first power of ten when its digits round up to the
  subsequent power (#635, done in 0.0.264). SBCL writes the same text. `"~,2,,0e"` of
  9.992084e17 gives `"1.00e+18"`, and the standard gives `"0.10e+19"`.
  FORMAT.E.26 makes 20 floats by chance, and it fails in approximately
  one run in three for this. Before 0.0.249 it failed in each run.
  The ANSI job of a pull request fails when this test passed in the
  last run of main and does not pass in its run. Start the job again.
- Eight tests of EXP and EXPT want a FLOATING-POINT-UNDERFLOW. They are
  not about a TYPE-ERROR, and they have no issue.
- The tests with two `:allow-other-keys` in one call are #309.

### How I verified it

- **The ANSI suite** passes 21,597 of 21,953 tests in each run in the
  container. These are the 21,377 tests of 0.0.243 and 220 more. One
  test that the thirteen issues name does not pass each time:
  FORMAT.E.26 of #408 passes in approximately two runs of three (#635).
  All the other tests that the issues name pass.
- **`make test`** passes with its 24 boots, in 1,127 s. The host
  tests have 140,901 checks with SBCL 2.6.10 and 140,893 checks with
  SBCL 2.6.0 in the container of CI.
- **The kernels that check themselves** pass `make test-x86_64` and
  `make test-aarch64-gic2`.
- **Planted errors.** I put 77 errors into the new Lisp and 22 into
  the new C, one at a time. The new entries found 60 of the 77 at
  first, and 76 after more checks in the entries. The one that stays
  changes nothing that a program can see. The entries find 21 of the
  22. The last one is in the check of the evaluator. The new text of
  the self-test finds it: the resumed boot of that kernel stops.
- **A text of the self-test stopped each first boot.** My text read
  `integer` in the package of the self-test. COMMON-LISP exports that
  name later, when `%TYPE-OF` answers with it first. The text made a
  second symbol, and five later texts printed `COMMON-LISP:INTEGER`.
  The text reads `function` now. CLAUDE.md has the rule.
- **The world that tools/session.txt saves has an SVREF of its own.**
  The boot that types tools/language.txt starts from that world. The
  check of SVREF is in tools/session.txt, before that definition.
- **SBCL 2.6.0 writes `~E` of 1.5d0 as `1.4999999999999997e+0`.** The
  container of CI has that version. The `~E` form of #408 is in
  tools/format.txt, with 2.5d0.
- **The times**, emulated, with main in the same minutes. The first
  x86_64 boot is 109 s and 108 s, and 103 s and 102 s for main: the
  session has 13 more entries. The half of the GC stress boot for the
  evaluator is 518 s and 526 s, and 501 s and 505 s for main.
  lisp/boot.lisp has 12% more collections there (12,730 and 11,372), and
  the texts have 0.5% more. The half for compiled code is 486 s and 484
  s, and 481 s and 483 s for main. 500 collections are 2,410 ms, and
  2,380 ms for main. The kernel is 6 KiB larger, and the collector is 4
  KiB higher in it.
- **The disks of Julio.** A copy of the machine disk of Julio has
  0.0.206. It accepts 0.0.256 as an upgrade and comes to its prompt. The
  13 Lisp files on the two disks load, and COMPILE-FILE and LOAD work
  for a new file there.

## SUBTYPEP with ranges, and four errors of the work kept as text (decisions for issues #304, #490, #524, #472, #475, #509 and #510, 2026-12-22, 0.0.257 to 0.0.263)

Seven issues are in one pull request, in the sequence that Julio gave.
Each issue has a version. Three issues are about SUBTYPEP and the
types. Four issues are about the text that the system keeps in /home.
Where an issue gave alternatives, these are the alternatives that I
selected.

### SUBTYPEP knows a range (#304, 0.0.257)

- **The ratios and the floats of a range are spans.** A span is `(low
  . high)`. An end is NIL for no end, or `(rational . side)`. The side
  says if the end itself is in the span. A set has three new parts for
  them: the ratios, the single floats and the double floats.
- **The two zeros of the floats are apart from the spans.** A part for
  floats is `(zeros . spans)`. The zeros are two bits, for 0.0 and for
  -0.0. A range that has zero has the two zeros, as TYPEP says.
- **The model is dense, as the model of SBCL is.** A span with two
  different ends is never empty. `(single-float (1.0) (1.0000001))` has
  no float. SUBTYPEP says that the type is not empty, and SBCL says the
  same. A span of one number is exact: it is empty when the kind
  cannot have that number (`tidy`, `float-at-p`).
- **A MEMBER or an EQL can name any object.** SUBTYPEP collects the
  objects that are no real numbers, characters or symbols from the two
  types first (`named-objects`, `*named*`). The last part of a set
  lists the objects that are in it, and TYPEP says that for each type.
  The other parts then stand for all other objects.
- **A FUNCTION type with arguments has a form of its own**
  (`function-of`). SUBTYPEP refused such a type. It now takes the type
  as some of the functions. The type is in FUNCTION, and it is in a
  type with the same text (`same-form-p`). Two such types with
  different texts are "not known", and SBCL knows more there. TYPEP
  refuses such a type, as before.
- **An array of more than one dimension.** The issue says that
  SUBTYPEP knows such an array as no vector only. Since 0.0.145 it
  knows the array by its number of dimensions, and the example of the
  issue has its answer. SUBTYPEP does not count out the lengths in a
  shape: `(subtypep '(array t (2 3)) '(array t (2 *)))` is "not known"
  (#636).

### A NOT of an AND of classes (#490, 0.0.258)

- **SUBTYPEP makes the lists of classes short after each operation**
  (`classes-tidy`). A list that can have no object goes. A list that
  another list contains goes. In a list, a class goes when another
  class of the list says the same or more (`term-tidy`).
- **Two classes are apart when no object can be of the two**
  (`apart-p`). Neither class is below the other, and no class of a
  program can be below the two.
- **There is no limit on the number of lists.** The alternative was a
  limit, with the answer "not known" above it. The ten tests that the
  issue names need no limit. The slowest of them, SUBTYPEP.AND.4, is
  2.0 s in the container.
- **The guard in tools/ansi/rt.lisp stays.** It collects after a test
  that ends with a STORAGE-CONDITION, and #491 is open.

### The end of a range of floats (#524, 0.0.259)

- **A range of SINGLE-FLOAT takes a single float for an end, and a
  range of DOUBLE-FLOAT takes a double float.** `*` is an end as
  before, and so is such a float in a list. Any other end is an error
  that says what to write. SBCL refuses the same ends.
- **SHORT-FLOAT and LONG-FLOAT follow.** They are other names for the
  two types. FLOAT, REAL and RATIONAL take the ends that they took.

### A definition that needs the package of an application (#472, 0.0.260)

- **The first alternative of the issue.** `note` writes a line
  `(clara.windows:load-application "NAME")` into defined.lisp for each
  application whose file made a package that the form needs. A new
  world loads the file there, and reads the form after it.
- **What a form needs** (`needs`). It needs the packages of its
  symbols and the package of the prompt that read it. A DEFPACKAGE
  also needs the packages that it names after `:use`, `:import-from`
  and `:shadowing-import-from`. The
  launcher knows which packages a file made
  (CLARA.WINDOWS:PACKAGE-APPLICATION).
- **Where the line is** (`needing`). It is after the form that
  installs the application, when the file has that form. Otherwise it
  is before the first form. The applications of the system and of
  Parker's packages are in the list before the system loads the text.
  The
  file has the line once for each application.
- **CLARA.WINDOWS:LOAD-APPLICATION is a new function.** It loads the
  file of an application without a launch, and gives the name.
- **REMOVE-APPLICATION at a prompt removes the line** (`taken-back`).
  Nothing else does. A line that no form needs any more loads a file
  that nobody asked for. The manual tells the user to remove it.
- **The line loads the application when the system makes the world.**
  The first launch did that before. A new world is slower by that
  file, and the first launch is faster by it.
- **init.lisp gets no line.** It is the text of its writer, and the
  manual says to write the line there.
- **The other alternatives.** One was not to write such a form down:
  that loses a definition. One was that the launcher tries the forms
  that the loader passed over. Then a launch changes the definitions
  of the world, a long time after the report of the start.

### The loader of /home evaluates a form that fails one time (#475, 0.0.261)

- **The first alternative of the issue.** The loader evaluates a form
  again only when its condition names what was not there, and that is
  there by now (`wanting`, `arrived-p`, `ready-p`).
- **A form can wait for four kinds of name.** They are the function
  of an UNDEFINED-FUNCTION, the value of an UNBOUND-VARIABLE and the
  package of a PACKAGE-ERROR. The fourth is the name of any other
  CELL-ERROR. That name is
  a class, a type, a method combination, a structure that a DEFSTRUCT
  includes, or a type of condition (`clara.clos::there-p`).
- **Those errors are CELL-ERRORs now.** Four errors go through
  `missing` (lisp/clos.lisp). Two are the error of FIND-CLASS and the
  error for a type with arguments that TYPEP does not know. Two are
  the errors for a method combination that is not there and for a
  class that waits for a class above it. DEFSTRUCT with `:include` and the slots
  of a type of condition have the same condition in lisp/boot.lisp.
  The words of each error did not change. SBCL also signals a
  CELL-ERROR for a class that is not there.
- **The loader reads a form again in each round when it did not
  evaluate the form.** That is a form that the reader refused, a form whose package is not
  there, and an IN-PACKAGE line.
- **What it costs.** The loader does not try a form again that signals
  an error of its own, `(error "no table yet")`, because something is
  not there. The issue says this for its first alternative. Before 0.0.261 the
  second round loaded such a form.
- **The loader evaluates a form that waited two times**, as before. What it
  did before it failed, it does again. The example of the issue gives
  12 where it gave 22.
- **The other alternatives.** One was a second try only after a form
  further down went well: the loader still evaluates the form of the
  issue two times. One was a report of the forms that ran two times.

### A definition from a prompt with another reader (#509, 0.0.262)

- **defined.lisp is the text of the system, and the standard reader
  reads it.** The loader of a new world reads the file inside
  CLARA:WITH-STANDARD-READER, and so does each function that looks
  through the file (`as-written` with `own`). The base and the case
  that a prompt set do not change what the file means.
- **A text goes into the file as the user typed it when the standard
  reader gives the same form** (`same-reading-p`, `alike`). That is so for
  almost every form, and the comments stay.
- **Otherwise the form goes into the file as the printer writes it**
  inside WITH-STANDARD-IO-SYNTAX, in the package of the form, with
  `*PRINT-CIRCLE*` true (`kept`). `(defun ten () 10)` from a prompt in
  base 8 is `(DEFUN TEN NIL 8)` in the file. This is the first
  alternative of the issue, for the forms that need it only.
- **The system does not write down a form that has no text that reads
  back.** The printer signals PRINT-NOT-READABLE, and the console has the line
  "home: what was defined could not be written down". That is the
  third alternative, for such a form only.
- **The loader evaluates a form of the file in the world as it is.** A
  form that sets `*READ-BASE*` sets it for the prompts. The loader
  reads the forms after it in base ten.
- **init.lisp is the text of its writer.** The system reads it as LOAD
  reads a file, by the variables. A form of init.lisp can set the base
  or the readtable for the prompts.
- **The second alternative** was a line in the file for the base and
  the case between the forms. A macro character of a program has no
  such line, and each later system must read the lines.
- **What it costs.**
  - A form that the printer writes loses its comments and its lines.
    The printer writes a `#.` in it as the value that it had.
  - The comparison uses the reader as it is after the evaluation. The
    system compares a definition that changes the reader itself with
    the new reader.
  - A defined.lisp of an older system can have forms from a prompt in
    another base, with an init.lisp that sets that base. The system
    read that file by what init.lisp set. It reads the file in base ten
    now.
  - The first lines of a new file say "as it was typed". They stay,
    because each file that is there has them.

### The system reads its own files with the standard reader (#510, 0.0.263)

- **The first alternative of the issue.** CLARA:WITH-STANDARD-READER
  binds `*READ-BASE*` to 10, `*READ-DEFAULT-FLOAT-FORMAT*` to
  SINGLE-FLOAT, `*READ-EVAL*` to T, `*READ-SUPPRESS*` to NIL and
  `*READTABLE*` to a copy of the standard readtable. The launcher loads
  the file of an application inside it (`loaded-function`), and Parker
  loads the files of a package inside it (`bring`).
- **The two also bind `*PACKAGE*` to COMMON-LISP-USER.** The issue does
  not ask for this. LOAD binds `*PACKAGE*` to the value that it has,
  and that was the package of the prompt that launched the
  application. A file without an IN-PACKAGE line had its symbols in
  that package.
- **The macro does not bind `*PACKAGE*` or a variable of the printer.**
  A program that reads a text in a package of its own can use the
  macro.
- **The copy of the readtable is new for each file.** A file that
  changes its readtable changes the copy, as with LOAD. A macro
  character that a prompt defined does not reach the file (the comment
  of the issue, from #507).
- **The second alternative** was that each listener binds the
  variables of the reader and the printer. Then a `setq` at a prompt
  is for that prompt only. That changes what 0.0.126 decided for the
  printer (#468), and this issue does not need it.
- **What stays as it was.** LOAD and REQUIRE of a program go by the
  variables, as in SBCL. Jaid loads a file that the user selects with
  LOAD, and Emma evaluates by the variables.

### What I left

- SUBTYPEP does not count out the lengths in the shape of an array of
  more than one dimension. It knows little of two FUNCTION types. The
  two are #636.
- Eight tests of the chapter `types-and-classes` do not pass. They did
  not pass before, and the seven issues do not name them. One of them,
  SUBTYPEP-COMPLEX.8, has no more time than a form gets. SBCL gives the
  answers that ClaraOS gives for its types.
- `(subtypep 'package 'structure-object)` is T here and NIL in SBCL. A
  package is a structure here.
- A line `(clara.windows:load-application "NAME")` stays in
  defined.lisp when no form needs it any more.
- FORMAT.E.26 fails in approximately one run in three (#635, done in
  0.0.264). This work does not change it.

### How I verified it

- **The ANSI suite** passes 21,679 of 21,953 tests in the container.
  These are the 21,597 tests of 0.0.256 and 82 more, all in the chapter
  `types-and-classes`: 619 of its 627 tests pass. No test of main
  stopped. FORMAT.E.26 is one more test in approximately two runs of
  three (#635).
- **Chance wrote 10,500 pairs of types** for the two SUBTYPEPs. Where
  the two are certain, they agree, with one exception: `(subtypep
  'package 'structure-object)`.
- **`make test`** passes with its 24 boots, in 1,143 s. After that run
  I changed one entry of tools/objects.txt, two host tests and one
  comment in lisp/system.lisp. The host tests and the seven x86_64
  boots of `make test` passed again.
- **The host tests** have 141,029 checks with SBCL 2.6.10 and 141,021
  checks with SBCL 2.6.0 in the container of CI.
- **SBCL 2.6.0 answers three questions differently.** `(subtypep
  '(float 1/3 1/3) nil)` is NIL and T there. SBCL 2.6.10 and ClaraOS
  answer T and T, because no float is 1/3. The entries that the two
  systems answer have no range of floats that ends at such a ratio.
  The host tests ask ClaraOS alone about those. CLAUDE.md has the
  rule.
- **A kernel answered the new entries** on AArch64 and on x86_64. One
  session wrote an init.lisp with five forms before what they need and
  one form with an error of its own, and made the world anew. The five
  forms loaded, and the sixth ran one time.
- **The upgrade boot** types a definition in base 8 and one with the
  case `:preserve`, and launches an application in base 8. Then it
  makes the world anew with the new system. The new world gives 8 for
  the first definition and has the second with its case.
- **The disks of Julio.** A copy of the machine disk has 0.0.206. It
  accepts 0.0.263 as an upgrade: `/home/init.lisp` loads 3 forms and
  `/home/defined.lisp` loads 61 forms, and the loader passes over no
  form. The 13 Lisp files on the two disks load. The two files of
  /home set no base and no readtable.
- **What I did not do.** I did not run the kernels that check
  themselves on the Mac, and I planted no errors. This work changes no
  C, and CI runs the sanitizers. I did not run main in the same
  minutes for the times. The first x86_64 boot is 105 s here, and the
  two halves of the GC stress boot are 99 s and 66 s.

## `~E` and a power of ten, forms at the top level, readers of a condition, and ASDF as a package (decisions for issues #635, #627 and #628 and for the port of ASDF, #358, 2026-12-23, 0.0.264 to 0.0.267)

Julio named two pieces of work: #635, and then #627, #628 and the port
of ASDF. They are in one pull request. Each issue has a version, and
the port has the fourth. Where an issue gave alternatives, these are
the alternatives that I selected.

### `~E` writes the subsequent power of ten (#635, 0.0.264)

- **`~E` gets the power after it has the digits.** `fraction-text`
  gives a fifth value when the rounded digits are a 1 at the
  subsequent power of ten. The text then goes with that power.
  `exponential` calculates the digits of the power and the room of
  the field after it has that value (`exponent-of`).
- **This is the first alternative of the issue.** The second
  alternative was "as it is". `~G` has the correction where it writes
  as `~E` does. Where `~G` writes as `~F` does, the standard gives the
  rule with the power of the float before `~G` rounds it, and nothing
  changes.
- **lisp/format.lisp is not SBCL at this one place.** SBCL writes
  `"10.00e+0"` for `(format nil "~,2e" 9.996)`. The file follows SBCL
  for each other float.
- **SBCL stays the second opinion.** A float that rounds up to a power
  of ten must have the text of that power of ten. The host tests ask
  SBCL for the text of the float and for the text of the power of ten.
  When the two texts are one number and not one text, the float rounds
  up, and lisp/format.lisp must give the second text. 4,000 floats
  that chance writes near a power of ten go through that check.
- **The control strings that chance writes have no such float** for
  `~E` and `~G` (`any-float-with-a-power`). The digits of such a float
  begin with 95 or more. The two systems must give one text for a
  control string, and they do not for such a float.
- **A directive that asks for no digit stays as SBCL writes it.**
  `~,0,,0E` has no digit before the point and no digit after it. SBCL
  and ClaraOS write `"1.e+1"` for 5.0 there.
- **A small float in a narrow field is not part of this.** `(format
  nil "~7e" 5.0e-17)` writes zeros in SBCL and here (#638; from 0.0.333
  it writes `"5.0e-17"` here). The fifth
  value is true only for a 1 at the subsequent power, thus those texts
  did not change.

### EVAL and LOAD take the forms at the top level one at a time (#627, 0.0.265)

- **One function does it for EVAL, for LOAD and for the prompt.**
  `evaluate` in lisp/compiler.lisp took the forms of a PROGN one at a
  time. It now does the same for an EVAL-WHEN that says `:execute`, a
  LOCALLY, a MACROLET and a SYMBOL-MACROLET (`top-level-parts`). This
  is the first alternative of the issue, and it is what SBCL does.
- **The compiler gets each form inside its wrappers again.** It gets
  a form in a MACROLET as `(macrolet (...) form)`. Thus it compiles
  each macro of the MACROLET one time for each form in it. I did not
  measure that cost: such a form at the top level is rare.
- **The macros of a MACROLET expand the head of a form in it.**
  `evaluate-inside` keeps the environment of the
  compiler for the wrappers (`macrolet-env`, `symbol-macrolet-env`).
  A local macro that hides a macro of the same name is the one that
  expands.
- **An EVAL in the code of such a form does not see the wrappers.**
  EVAL starts with no wrappers each time.
- **A form that is not correct goes to the compiler whole.** The
  compiler then signals the error that it signalled before.
- **`evaluate` keeps its one parameter and its frame.** My first
  version had helper functions between `evaluate` and the code of the
  form. The debugger then showed two more frames for each form from a
  prompt. The second version gave `evaluate` two optional parameters,
  and the manual's backtrace showed them. The forms inside wrappers go
  through `evaluate-inside`, and only they have one more frame.
- **COMPILE-FILE has its own function for the same steps**
  (`%compile-top-level`, lisp/boot.lisp, from 0.0.242). I did not join
  the two: lisp/compiler.lisp names nothing of lisp/boot.lisp that
  starts with `%`.

### A reader of a condition is a method (#628, 0.0.266)

- **This is the first alternative of the issue**, with one limit. The
  ANSI suite wants a generic function (CONDITION-27-READER-IS-GENERIC),
  and SBCL makes one. The second alternative made a method only when
  a generic function had the name.
- **The limit: conditions from before the object system.**
  lisp/boot.lisp, lisp/compiler.lisp, lisp/native.lisp and
  lisp/clos.lisp define their conditions before the system has all of
  lisp/clos.lisp. Their readers stay ordinary functions. The standard
  calls TYPE-ERROR-DATUM a function, and SBCL has an ordinary function
  there too.
- **DEFINE-CONDITION uses the code of DEFCLASS.** The macro asks
  `%condition-accessors` for two forms. `accessor-forms` and
  `define-accessors` make the methods, and the class of the type of
  condition keeps them. A second definition removes the methods of
  the first (`forget-accessors`).
- **`:writer` and the SETF of an `:accessor` are new.** They write the
  slot as `(setf slot-value)` does from 0.0.256.
- **DEFINE-CONDITION refuses a name with an ordinary function, and
  changes nothing.** SBCL also refuses the name, but it defines the readers
  before that one. Before 0.0.266 DEFINE-CONDITION replaced the
  function with no message.
- **A reader with no value for its slot signals UNBOUND-SLOT**, as
  SLOT-VALUE does. Before, it was a plain error with the same text.

### ASDF as a package (#358, 0.0.267)

- **ASDF is a package of Parker, not a part of the system.** A
  package is the established way to add software to ClaraOS. The
  system does not load 717 KB of Lisp that most machines do not use,
  and the manual does not list the names of ASDF.
- **The package loads ASDF into each world from the files.** That is
  what `load asdf.lisp` in the file `package` means for each package.
  The alternative was a small file that loads ASDF at the first
  `(require "asdf")`. Then Parker does not know the packages of ASDF
  and cannot take them out. The load is 550 ms in the program on the
  Mac, and it adds 9 s to the emulated network boot.
- **A tool makes the file.** packages/asdf/asdf.lisp is the file of
  the ASDF project after tools/asdf-port.py. The tool has 21 changes.
  It stops when a change does not find its text, or when the file is
  not ASDF 3.3.7. Nobody edits the file by hand. The file of the ASDF
  project is not in the repository, because CI has no network for it.
- **ClaraOS is an operating system of its own for UIOP**, as Mezzano
  is: `:os-clara`, and not `:os-unix`. My first load of ASDF on
  2026-12-21 used `:unix`. With `:unix`, UIOP runs `rm -rf` to delete
  a directory tree, and ClaraOS runs no programs. Without it, UIOP
  deletes the tree in Lisp, and that works.
- **What UIOP gets from ClaraOS:** no environment variables, no
  command line, and the current directory from
  `*default-pathname-defaults*`. It also gets
  `clara.fat:remove-directory`, `clara:backtrace`, and one file for the
  compiled files of a system. A compiled file is a text here.
- **What UIOP does not get:** `uiop:run-program` and `uiop:quit`
  signal ASDF's "not implemented" error. To quit is to stop the
  machine, and I did not connect that.
- **REQUIRE asks a list of functions**
  (`clara:*module-provider-functions*`). SBCL, Clozure CL and Mezzano
  have a variable of that name, and ASDF knows it. This changes my
  decision of 0.0.210 that REQUIRE without a file is an error: it is
  an error only when no function loads the module. Parker is still not
  asked, and REQUIRE installs nothing.
- **The merge publishes the package.** The Website workflow puts
  packages/ at `https://claraos.org/packages/` with the release, and
  signs the index with the release key. ASDF has the MIT license, and
  the file keeps its license text and says that it is a changed copy.

### What a package brings leaves with it (Parker, 0.0.267)

- **An uninstall of ASDF left 38 of its 40 packages of the language.**
  Parker deleted them in the sequence in which the file made them, and
  the language refuses to delete a package that another one uses.
  `delete-packages` now tries again while a pass deletes a package.
- **Features, modules and functions for REQUIRE are the package's
  too.** `bring` records what the files added to `*FEATURES*`, to
  `*MODULES*` and to `clara:*module-provider-functions*`, and `unload`
  removes those. Without this, `#+asdf` was true and `(require
  "asdf")` was content after the uninstall of ASDF.
- **Nobody asked for this.** The network boot showed it when it took
  ASDF out. I did not make it an issue, because the port is not
  correct without it.

### What I left

- `~E` with a width and no digit count writes zeros for a float below
  0.1, and 0.1 for 0.05. SBCL does the same for the first (#638).
- A type of condition with a second definition and other parents can
  keep its first class (#639). It does when a program asked for the
  class before the second definition. The defect is older than this
  work. From 0.0.266 the readers go by that class too.
- The port is 21 changes to a file of the ASDF project. The ASDF
  project can take them (#640). I did not run the test suite of ASDF.
- This work does not have Quicklisp and Ultralisp (#358). As far as I
  know, Quicklisp has its own network code for each Lisp, and it gets
  its files with HTTP. I did not read its source for this work.
- `(uiop:hostname)` is NIL, because MACHINE-INSTANCE is NIL.
- FAT keeps the time of a file in steps of two seconds. ASDF can miss
  a change to a source within two seconds of its compiled file.
- An older `/home/defined.lisp` with a DEFUN and then a
  DEFINE-CONDITION reader of the same name does not load that
  DEFINE-CONDITION. The two disks of Julio have no such file.

### How I verified it

- **The ANSI suite** passes 21,681 of 21,953 tests in the container.
  These are the 21,680 tests of 0.0.263 and one more,
  CONDITION-27-READER-IS-GENERIC. No test of main stopped. The body of
  FORMAT.E.26 fails in 0 of 300 runs from one state of RANDOM, and in
  102 of 300 runs with 0.0.263.
- **`make test`** passes with its 24 boots, in 1,151 s. The first
  x86_64 boot is 106 s. The two halves of the GC stress boot
  are 103 s and 68 s.
- **The host tests** have 145,104 checks with SBCL 2.6.10 and
  141,094 checks with SBCL 2.6.0 in the container of CI.
- **A kernel answered the new entries** on x86_64 and on the two
  AArch64 machines. The network boot installed ASDF through Parker
  from the web server of the test. It loaded a system with a
  dependency from `/home/common-lisp/`, asked REQUIRE for a system,
  and took ASDF out. No package, feature or module of ASDF stayed.
- **ASDF in the program that answers the ANSI suite** loaded a system
  with a dependency and a module, two times. It loaded the system
  again after a change to a source. `test-system`, `compile-bundle-op`
  and a package-inferred system operate. ASDF signals its conditions
  for a component that is not there. A second load of asdf.lisp is an
  upgrade with no error.
- **Planted errors.** I put 26 errors into the new code, one at
  a time. The new checks find 25. The other one changed nothing: its condition could not be false, and I removed the condition. The first
  run found 12 of 14 in lisp/compiler.lisp, and I added two entries
  for the other two.
- **The network boot emulated:** 86 s, and 77 s
  with main, side by side. CI runs that boot emulated, in 135 s of
  its 300 s.
- **The GC stress boot emulated**, with two trees of main and two of
  the branch at the same time. The half for the evaluator is 578 s
  and 584 s (main: 579 s and 579 s). The half for compiled code is
  618 s and 616 s (main: 621 s and 616 s).
- **The kernels that check themselves** pass on the Mac: `make
  sanitize` (215 s), `make test-x86_64 SANITIZE=undefined` (575 s) and
  `make test-aarch64-gic2 SANITIZE=undefined` (189 s).
- **The disks of Julio.** A copy of the machine disk has 0.0.206. It
  accepts 0.0.267 as an upgrade: `/home/init.lisp` loads 3 forms and
  `/home/defined.lisp` loads 61 forms, and the 13 Lisp files on the
  two disks load. The same copy gives the same answers with 0.0.263.
- **What I did not do.** I did not run the test suite of the ASDF
  project. I did not try ASDF on x86_64: the network boot is an
  AArch64 boot. I did not run 500 collections, because this work
  changes no C.

## The ANSI tests that had no issue, and ten issues (decisions for issues #642 to #648, #309, #633, #569, #636, #630, #631, #632, #620, #516, #520, #532 and #651, 2026-12-23, 0.0.268 to 0.0.286)

Julio named two pieces of work. The first piece is the tests of the
ANSI suite that failed and had no issue. These are 82 tests of the
reader with one cause, and six families of 11 to 28 tests. The second
piece has ten issues.
They are in one pull request. I filed an issue for each family before
I changed it, and each issue has a version. Where an issue gave
alternatives, these are the alternatives that I selected.

### The names of the graphic characters (#642, 0.0.268)

- **The kernel has the 94 names.** `lisp_graphic_names`
  (kernel/lisp/read.c) is a table of the names of Unicode for the
  codes 33 to 126, with `_` for each space. CHAR-NAME reads it, and
  NAME-CHAR and `#\` find a name in it with no regard to the case of
  the letters.
- **The alternative was a table in the program that answers the
  suite.** The suite makes the name of a test from CHAR-NAME, and the
  names must be those that SBCL makes. A table in the tool keeps the
  language as it was. I selected the kernel because a program that
  SBCL runs can print `#\LATIN_SMALL_LETTER_A`, and ClaraOS must read
  it. Decision 1 of the pull request is about this.
- **A character of a different script gets no name.** The table is for
  the standard characters only.

### Conditions (#643, 0.0.269)

- **A slot keeps a list of its initargs.** `%initargs` gives the list,
  and `%first-key` finds the first keyword of a call that is in the
  list. SBCL fills the slot from the first one also.
- **A class stands for its name.** `%condition-name` gives the name of
  a class of a type of condition. MAKE-CONDITION calls it, and
  `clause_name` (kernel/lisp/eval.c) does the same for a clause of
  HANDLER-CASE.
- **An error in a report function stays in `%said`.** The function
  runs in a HANDLER-CASE. The condition then has no text, and the
  printer writes it as `#<NAME>`. The standard does not say what must
  occur. SBCL lets the handlers get the condition, and the suite has a
  test for that.
- **UNBOUND-SLOT is a CELL-ERROR and no SIMPLE-CONDITION.** The system
  makes its text from the name and the instance.
- **MAKE-CONDITION with an OR or an AND stays refused** (#650). SBCL
  refuses the two also. (Done in 0.0.311.)

### `(setf find-class)` (#644, 0.0.270)

- **The function writes the table that FIND-CLASS reads.** NIL takes
  the name out of the table. The class keeps its CLASS-NAME, as the
  standard says.
- **`proper-class` is the check.** An object that is no class is a
  TYPE-ERROR.
- **I did not select the check for the classes of the system.** A
  program can give INTEGER a different class. SBCL has a package lock
  for this, and ClaraOS has no such lock.

### STEP, FUNCTION-KEYWORDS and the symbols of COMMON-LISP (#645, 0.0.271)

- **STEP evaluates its form in an empty LET.** The form is then not at
  the top level, as the standard says. The standard leaves the stepper
  to the system. SBCL does the same for code that it did not compile
  for its stepper.
- **FUNCTION-KEYWORDS reads the lambda list of the method.** It gives
  the keyword of each `&key` parameter, also for the form `((:sea
  c))`.
- **The names of the slots of `%ARRAY` are internal symbols.** The
  kernel interned them as external symbols, and the suite counts the
  external symbols of COMMON-LISP.
- **DECLARE is not FBOUNDP.** `lisp_is_declare` (kernel/lisp/eval.c)
  is the check. The evaluator keeps DECLARE as the name of a form that
  it knows.
- **The key of a method combination is `clara.clos::%method-combination`.**
  The suite makes sure that a symbol of COMMON-LISP has no property
  below a symbol of COMMON-LISP or a keyword.

### EQUALP (#646, 0.0.272)

- **`tables_equalp` (kernel/lisp/builtin.c) compares two hash
  tables.** It asks the second table for each key of the first one.
  The test of the tables finds the key, and EQUALP compares the
  values.
- **An instance is a structure in the kernel.** EQUALP goes through
  the slots of a structure. It now stops at a structure whose class is
  a STANDARD-OBJECT, and compares with EQ.

### NIL as the name of a local function (#647, 0.0.273)

- **`lisp_setf_symbol` and the compiler take NIL in a binding of FLET,
  LABELS and MACROLET.** A definition at the top level stays refused:
  `(defun nil ...)` is an error of the person in most cases.
- **A call `(nil)` looks for a local function first.** With no local
  function of that name, the error is the same as before.

### The first `:allow-other-keys` (#309, 0.0.274)

- **Three places had the rule "one true `:allow-other-keys` is
  sufficient".** They are the evaluator, the machine (kernel/lisp/vm.c)
  and `check-keys` of the compiler. Each one now stops at the first
  `:allow-other-keys` of the call.

### The reader (#648, 0.0.275)

- **`#nA` takes each sequence as its contents.** For `#1A`, the reader
  copies the elements up to the fill pointer into a simple vector.
- **A label is a FIXNUM.** The reader refuses a number that is larger, as
  before. The reader compares labels as numbers, and a FIXNUM is
  sufficient for each text that a machine can hold.
- **`same` in tools/ansi/rt.lisp compares two pathnames with EQUAL.**
  This is the rule of the suite's own `equalp-with-case`. Nothing of
  Common Lisp is in the tool to make a test pass: the comparison is
  the suite's.

### PSETF (#633, 0.0.276)

- **`%psetq` makes the expansion.** For each pair it binds the
  temporary variables of the place, then the new value. The writes
  come after all the pairs.
- **PSETQ cannot use DO.** DO expands into PSETQ. `%psetq` uses a loop
  of TAGBODY.
- **`%place-name-p` finds a symbol macro.** PSETQ with only ordinary
  variables stays a form of SETQ on temporary variables.

### The text of a definition (#569, 0.0.277)

- **The kernel's forms call `%DEFINED-TEXT`.** `defined_text`
  (kernel/lisp/eval.c) calls it for DEFVAR, DEFPARAMETER and
  DEFCONSTANT with a text. `body_text` finds the text of a DEFMACRO.
  The compiler does the same with `*defined-text*`.
- **Before the system loads lisp/clos.lisp, it does not keep the
  text.** `%DEFINED-TEXT` asks if `(setf documentation)` is there.
- **A macro that the evaluator walks keeps its text below its name.**
  MACRO-FUNCTION makes a new function for such a macro on each call,
  thus the function cannot hold the text (`walked-macro-p`).
- **A DEFMACRO tells also that it has no text.** A second definition
  with no text must take the first text away, as for DEFUN.

### SUBTYPEP: shapes of arrays and FUNCTION types (#636, 0.0.278)

- **A kind of array is a set of ranks, and for each rank a set of
  boxes.** A box has, for each dimension, a set of lengths that are in
  and a set of lengths that are out. `boxes-and` and `boxes-not`
  calculate with boxes, as #304 does for ranges. `(array t (2 *))` is
  one box with the length 2 in the first dimension.
- **Vectors stay as they were.** A vector type is a set of lengths
  since 0.0.257. The boxes are for the ranks 0 and 2 and above.
- **Two FUNCTION types compare as in SBCL 2.6.10.** The type of each
  argument of the first one must be a subtype of the type of the same
  argument of the second one. The values compare the same way. This
  is not the rule of the type theory, where arguments go the other
  way. I selected the rule of SBCL because the host tests hold
  SUBTYPEP against SBCL for each pair.
- **With `&rest` or `&key`, the answer is NIL and NIL.** SBCL gives
  that answer for most such pairs. For five types, the host tests
  permit the answer NIL and NIL where SBCL knows more.
- **TYPEP refuses a FUNCTION type with arguments,** as the standard
  says.

### A vector of the element type NIL (#630, 0.0.279)

- **`nothing_to_read` signals a TYPE-ERROR.** The datum is the array,
  and the expected type is `(NOT (ARRAY NIL))`. AREF and
  ROW-MAJOR-AREF call it, and ELT reads a vector through AREF.
- **The text of the error does not show the array.** The printer reads
  the storage of such a vector, which is NUL characters. The first
  text showed them, and the serial log of a boot became a binary file.
- **The functions that read all of a string stay as they were.**
  COPY-SEQ, SUBSEQ, CONCATENATE, the string functions in C and the
  printer read the storage. This is the second alternative of the
  issue. Decision 5 of the pull request is about this.

### STRING (#631, 0.0.280)

- **`p_string` gives each string as it is.** `%name-string` gives a
  simple string for a name. The 24 places in lisp/boot.lisp that make
  a symbol, a package or a file name from a designator call it.

### An empty broadcast stream (#632, 0.0.281)

- **`%takes-all-p` is true for a broadcast stream with no streams.**
  STREAM-ELEMENT-TYPE gives T for it.

### One table of labels for a piece of output (#620, 0.0.282)

- **The table is in a record that the variable `CL::%CIRCLE` holds.**
  The record has the table, the room, the count of labels and the
  count of calls. The table is a vector of threes: the object, its
  state, and the call and round that saw it first.
- **The outermost call makes the record.** `written`
  (kernel/lisp/builtin.c) binds `%CIRCLE` for an object that has parts,
  and runs the rounds two times: one time to find and one time to
  write. `as-a-piece` (lisp/pprint.lisp) does the same for the
  outermost PPRINT-LOGICAL-BLOCK.
- **An inner call uses the record that is there.** The C printer calls
  Lisp for the text of an instance. The method calls the printer
  again, and that call finds `%CIRCLE` bound.
- **Each call has a number, and each round of a call has a number.**
  The C printer goes through an object in rounds. A second look at an
  object in a later round of the same call is not a second occurrence.
  `met_by_all` makes this decision.
- **The labels have the order of the text.** When the object has a part two
  times, the printer asks Lisp for one text at a time (`lisp_circle_in_order`)
  and starts the round again after each one. This costs one more round
  for each object that Lisp writes.
- **A method of PRINT-OBJECT runs two times.** The first run finds what
  the method writes, and its text goes to a broadcast stream with no
  streams. A method with a side effect has that effect two times.
  SBCL does the same. Decision 8 of the pull request is about this.
- **FORMAT gives each argument a table of its own.** With
  `*PRINT-CIRCLE*` true and no record, FORMAT goes to lisp/format.lisp
  for each control string, and each directive there calls the printer
  from the outside.
- **The table of one call stays in three places.** These are `%plain`
  at the top level, FORMAT in C before the system loads
  lisp/format.lisp, and a heap with no room for a record.

### `()` as a pattern (#516, 0.0.283)

- **`bind_parameter` (kernel/lisp/eval.c) and `bind-pattern` of the
  compiler take `()` as a list with no parameters.** An element that
  is not NIL is "too many arguments".

### A token of any length (#520, 0.0.284)

- **The reader keeps a token in 255 characters of its own, and then in
  the heap.** `longer` (kernel/lisp/read.c) makes a string with two
  times the room and copies the token. The reader holds the string
  where the collector finds it.
- **A float keeps 768 digits.** That is more than the 767 digits that
  the nearest double float can need. A digit after them that is not
  zero sets a mark, and the mark decides a tie.
- **The size of the reader's record stays.** `lisp_reader_init` points
  the token at the room in the record.

### A restart for a name conflict (#532, 0.0.285)

- **The functions in C signal `clara:name-conflict`.** They are
  `%USE-PACKAGE`, `%IMPORT` and `%UNINTERN` now. The functions of
  lisp/boot.lisp call them in a RESTART-CASE.
- **One restart, `clara:resolve-conflict`.** It takes the symbol to
  keep. The function makes that symbol a shadowing symbol of the
  package and continues. SBCL has the same restart and two more for
  each function.
- **The names are in CLARA.** The standard asks for a restart and
  names none.
- **The files of the system use the functions in C until
  RESTART-CASE is there.**

### The self-test and the collector (#651, 0.0.286)

- **The check was at its limit.** The subsequent collection comes when
  the program made as much as the heap had in use. 20,000 lists are
  1,440,000 bytes, and a kernel of 0.0.267 had 1,478,968 bytes in use.
- **`stops_to_collect` makes lists for two times the heap in use.** It
  asks `%ROOM`. The count grows with the system, and no person must
  change it.
- **The texts of the check have the names I, N and GROW.** These
  texts are read in COMMON-LISP-USER, and a new name stays there in
  each world. The three names were there before. My first texts left
  four more symbols in a new world. The check of Julio's disks showed
  three of them.

### What I left

- CLASS-NAME and `(setf class-name)` are no generic functions (#649).
  The object system calls CLASS-NAME in many places. (Done in
  0.0.301.)
- MAKE-CONDITION with an OR or an AND of types (#650, done in
  0.0.311).
- EXPORT does not look for a conflict (#534, done in 0.0.310).
- The rows of the table of ANSI tests that Julio did not name: the
  printer, SHARED-INITIALIZE, EXP and SXHASH. They have no issue.

### How I verified it

- **The ANSI suite** passes 21,883 of 21,953 tests in the container.
  These are the 21,681 tests of 0.0.267 and 202 more. No test of main
  stopped. I compared the two runs test by test.
- **`make test`** passes with its 24 boots, in 1,140 s. The first
  x86_64 boot is 104 s. The two halves of the GC stress boot
  are 105 s and 68 s.
- **The host tests** have 146,490 checks with SBCL 2.6.10 and
  142,480 checks with SBCL 2.6.0 in the container of CI. SBCL 2.6.0
  does not know three FUNCTION types as the second type, and the
  check accepts its answer for them.
- **A kernel answered the new entries** on x86_64 and on the two
  AArch64 machines: 20 in tools/language.txt, seven in
  tools/objects.txt and ten in tools/session.txt. SBCL answers the
  entries of tools/language.txt to the character.
- **Planted errors.** I put 26 errors into the new code, one at a
  time, and a kernel with each error answered the new entries. The
  first run found 20. One error did not compile, and I wrote it
  again. Five errors were in code that only the evaluator or the
  reader of a long token uses: a session does not go there. I added
  five texts to the self-test, and the checks find all 26.
- **The check for a collection (#651).** I measured the heap with a
  temporary line in the self-test. Main has 1,478,968 bytes in use,
  and this branch has 1,513,312. The lists were 1,440,000 bytes. With
  the count of lists divided by ten, the new check stops the boot.
- **500 collections, emulated,** in a first boot of each tree, one
  boot after the other. Each tree gave nine results: 2,420 to
  2,440 ms with this branch, and 2,410 to 2,470 ms with main. `lisp_collect` and `look_into_the_waiting` have the same
  addresses in the two kernels.
- **The kernels that check themselves** pass on the Mac: `make
  sanitize` (212 s), `make test-x86_64 SANITIZE=undefined` (541 s) and
  `make test-aarch64-gic2 SANITIZE=undefined` (176 s).
- **The disks of Julio.** A copy of the machine disk has 0.0.206. It
  accepts 0.0.286 as an upgrade: `/home/init.lisp` loads 3 forms and
  `/home/defined.lisp` loads 61 forms, and the 13 Lisp files on the
  two disks load. The same copy gives the same answers with main,
  with one difference: three variables of Julio's files have their
  text for DOCUMENTATION (#569). COMMON-LISP-USER has the same 179
  symbols with the two builds. The first run showed three more
  symbols with this branch, which the texts of #651 left there.
- **What I did not do.** I did not run the GC stress boot emulated
  and side by side with main. I did not run the planted errors
  against the host tests or the ANSI suite. A boot with the new
  entries was the check for each error.

## The heap after it was full, a long heap, and the threads during a long sum (decisions for issues #491, #535, #536, #538 and #533, 2026-12-23, 0.0.287 to 0.0.291)

Julio named five issues. Each one is about the heap or about the
threads, and each one has a version. They are in one pull request.
Where an issue gave alternatives, these are the alternatives that I
selected.

### A collection after a full heap (#491, 0.0.287)

- **The collector runs where the exit ends.** `lisp_exit_over`
  (kernel/lisp/eval.c) has three callers: `sf_handler_case`, the
  machine where a record of a handler takes the exit
  (kernel/lisp/vm.c), and `top_level`. For a STORAGE-CONDITION it
  calls `lisp_collect`. Each caller has the condition on the value
  stack or in the values of the form.
- **Not when the kernel makes the condition.** The exit comes to safe
  points of its own, in the cleanup of an UNWIND-PROTECT. The
  computation holds all its objects there.
- **Not at the next safe point.** That was my first version. A clause
  that is a constant comes to no safe point, and compiled code that
  calls only functions in C comes to none. The listener then made the
  list of the values at the end of the full heap, and `/` held the
  heap at that length.
- **For each STORAGE-CONDITION.** An object that the heap refused and
  a full stack also leave garbage. The issue named the full heap
  only. Decision 1 of the pull request is about this.
- **The listener lets go of the condition.** The kernel made the
  condition when the heap was full, so its text lies at the end of
  the heap. Compiled code keeps a variable until its function
  returns. So `answer` and `obey` (lisp/listener.lisp) set the
  variable of their clause to NIL after they print the condition.
  The collection before the next prompt then frees the end of the
  heap.

### An object that its maker gives back (#535, 0.0.288)

- **`lisp_give_back` frees one object.** It is for an object that a
  function in C made and that nobody else saw. The last object of the
  heap moves the end of the heap back. A different object goes to the
  list of free blocks.
- **The parts of a free block become one block again.** `take` cuts
  an object from the first long free block and puts the remainder at
  the front of the list. When the object comes back, the two become
  one block.
  Without this, each string of digits cut a piece from the longest
  free block.
- **The printer writes the digits and gives back two objects.** They
  are the string of digits and the copy of the integer that the
  division used. `lisp_integer_put` (kernel/lisp/integer.c) does it.
  `lisp_integer_digits` gives back the copy and returns the string.
- **The first alternative was no string at all.** The digits come out
  of the division with the last digit first, so they need a place to
  wait. The third alternative was a collection inside the printer,
  and the printer holds pointers that the collector does not find.

### Page tables (#536, 0.0.289)

- **The cause was in kernel/vm.c, and x86_64 only showed it.** The
  heap takes one page frame at a time, and `vm_map` takes a frame for
  a table from the same allocator after each 512 of them. `vm_unmap`
  left the tables. After a heap of hundreds of megabytes, a table lay
  after each 2 MiB of free frames, and `pmm_alloc` found no longer run.
  On AArch64 the firmware leaves a different map of the memory, and a
  long run stayed free.
- **`drop_tables` frees a table with no entries.** `vm_unmap` calls
  it for each page. It goes up from the lowest table and stops at the
  first table that has an entry. It does not free the root. The
  processor forgets the tables with the page: INVLPG and TLBI VAAE1
  do that.
- **The issue asked for the frames, and then for two messages.** The
  heap's refusal says "the heap is too full for an image of it". The
  allocator's refusal has the message that was there. Decision 3 of
  the pull request is about the change to kernel/vm.c.

### A collection between two forms (#538, 0.0.290)

- **`%collect-between` is for a top level that holds nothing.** The
  listener and the debugger call it after they print the values of a
  form. It collects when the forms made a quarter of the bytes that
  the last collection left in use.
- **It counts all that the forms made.** A collection of the
  collector itself comes in the middle of a form, where the form still
  holds its objects. So `g_made` counts the bytes before that
  collection also.
- **A quarter.** With a half, a form of 16 MiB in a heap of 40 MiB in
  use leaves its garbage for the next form. With a quarter, the first
  session has 14 percent more collections: 653, and 574 with 0.0.286.
  Its heap is 11,189 KiB long at the end, and 12,091 KiB with
  0.0.286. Decision 4 of the pull request is about this number.
- **LOAD does not call it.** A form of a file is in a call of LOAD,
  and LOAD holds the stream and the forms before. I did not change
  it (#671). (Changed in 0.0.336: LOAD gives the collector its turn
  after each form of a file.)
- **The short free blocks have the lowest address first.** The walk
  of the heap puts each free block at the end of its list
  (`free_run`). Before, a short block went to the front, and the next
  objects went into the highest free blocks of the heap. This is a
  part of the third alternative. The long blocks had that order
  before. tools/memory.txt has a computation that leaves 8 MiB of
  conses with a hole adjacent to each. With the old order, a list of
  three elements that the program keeps then holds the heap 12 MiB
  longer.
- **A long heap with short holes stays long.** A new object that is
  longer than each hole goes to the end of the heap. The collector
  does not move objects, and I did not change that.
- **The fourth alternative stays open.** A collector that moves
  objects is a different collector.

### A turn for the other threads in a long sum (#533, 0.0.291)

- **A sum is at a point where the other threads can run, and the
  collector cannot.** `lisp_break_point` (kernel/lisp/eval.c) calls
  `lisp_thread_turn` (kernel/lisp/thread.c) one time for each row of
  a long loop. When a tick went by and a thread waits, that thread
  gets the runtime. The sum holds objects in variables of C, so
  `lisp_heap_hold` tells the heap, and `lisp_collect` does nothing
  until the sum has the runtime again.
- **This is the first alternative without the collection.** The issue
  said that a safe point in the loops needs each pointer of a sum in a
  place where the collector finds it. With no collection, no pointer
  needs a new place. An object does not move.
- **A thread that makes much waits for the sum.** The other threads
  go on until they made two times the bytes for a collection. That is
  room that the last collection saw, because the collector sets the
  quantity to half of the room at most. Then `attend` gives the turn
  up (`lisp_thread_pass`) until the sum is back. My first version made
  each thread wait when a collection was due. Then a sum that came to
  the time of a collection with its own result held all the threads
  as before.
- **A request for a collection holds no thread.** A function that
  asks for a collection during a sum gets it after the sum, and goes
  on. My second version held each thread from such a request on. The
  listener at the serial port asks before each prompt. So the thread
  of the windows waited, and Ctrl-C in a window did not stop the sum.
  The entry of tools/session.txt that types `(sum)` in a window found
  this. The entries with threads of their own did not.
- **What a sum can see changed by a different thread.** An integer
  does not change, and nobody else saw what the sum made. The numbers
  of a division for the DIVISION-BY-ZERO condition are one variable
  for all threads (`g_division`), and `lisp_break_point` keeps them
  across the turn. The printer and the reader keep their state on the
  stack of C.
- **A boot that collects at each safe point does not let the other
  threads run in a sum.** Each safe point there is the time of a
  collection, so each thread gives its turn up.

### What I left

- LOAD does not collect between two forms of a file (#671). (It does
  since 0.0.336.)
- During a long sum the collector does not run. A thread that makes
  many objects waits for the sum, and `(cl::%collect)` frees nothing
  (#672).
- HANDLER-BIND does not get the condition of a full heap (#434).
- The fourth alternative of #538, a collector that moves objects.

### How I verified it

- **`make test`** passes with its 25 boots, in 1,164 s. The first
  x86_64 boot is 106 s, and the two halves of the GC stress boot are
  106 s and 69 s. The new boot, x86_64-memory, is 7 s.
- **The host tests** have 146,492 checks with SBCL 2.6.10, and
  142,482 checks with SBCL 2.6.0 in the container of CI.
- **The ANSI suite** passes 21,883 of 21,953 tests in the container.
  These are the tests that pass with 0.0.286. `run` in
  tools/ansi/rt.lisp has no guard for a full heap in this run.
- **The same sessions with a kernel of main.** Each new check of
  tools/memory.txt fails there. Three new entries of
  tools/session.txt fail there also. Main answers NEVER for the
  thread that counts the ticks. It answers `(T 1 T)` for the product
  that a different thread stops, and `(STOPPED T T)` for the sum in a
  window.
- **Planted errors.** I put 27 errors into the new code, one at a
  time. Four are for #536, five for #535, six for #491, six for #538
  and six for #533. The first run found 25. The other two were the
  variable of the debugger that holds the condition, and the sequence
  of the short free blocks. I added an entry to tools/memory.txt for
  each, and the checks find all 27. Eight errors change only an answer
  of tools/memory.txt. I ran them again in a saved world, as `make
  test` runs that session, and the session finds each one there.
- **The entry with a window found a defect of mine.** My version held
  each thread after a request for a collection. The entries with
  threads of the session passed. The entry that types `(sum)` and
  Ctrl-C in a window failed, and the cause was the request of the
  listener before each prompt.
- **`make test` found a second defect of mine.** I tried
  tools/memory.txt on a new disk only. The saved world has a different
  package at its prompt, and each entry failed in the first `make
  test`. The session starts with `(cl:in-package "COMMON-LISP-USER")`
  now.
- **500 collections, emulated,** in a first boot of each tree, ten
  boots of each in turn, three results from each boot. Three of the
  ten boots were after my last change to kernel/lisp/heap.c. This
  branch: 2,420 to 2,610 ms, and 2,473 ms as the mean. Main: 2,410 to
  2,520 ms, and 2,449 ms as the mean. The mean is 1 percent more with
  this branch, and two boots of one tree differ by more than that.
  `lisp_collect` and `look_into_the_waiting` have the same addresses
  in the two kernels.
- **The kernels that check themselves** pass on the Mac: `make
  sanitize` (210 s), `make test-x86_64 SANITIZE=undefined`
  (558 s) and `make test-aarch64-gic2 SANITIZE=undefined`
  (178 s).
- **The disks of Julio.** A copy of the machine disk has 0.0.206. It
  accepts 0.0.291 as an upgrade: `/home/init.lisp` loads 3 forms and
  `/home/defined.lisp` loads 61 forms, and the 13 Lisp files on the
  two disks load. The same copy gives the same answers with main. The
  heap is 11,279 KiB long after the files, and 11,193 KiB with main.
- **What I did not do.** I found no path that reads the numbers of a
  division after a turn, and no test changes them in a second thread.
  I measured the ticks that a second thread sees on AArch64 only. I
  did not run the GC stress boot emulated and side by side with main.

## The last tests of the ANSI suite (decisions for issues #653 to #670, #649, #650, #534, #209 and #268, 2026-12-23, 0.0.292 to 0.0.314)

Julio named 23 issues. Together they are the 48 tests of the ANSI suite
that can pass with no change to an earlier decision. They are in one
pull request, and each issue has a version. Where an issue gave
alternatives, these are the alternatives that I selected. The other 22
tests that fail need a change to a decision, and Julio changed none.

### The space as a character (#653, 0.0.292)

- **The printer writes `#\ `.** `print_character` (kernel/lisp/print.c)
  looks for a name first. The space is a graphic character, and the
  standard wants the character itself for one (CLHS 22.1.3.2). SBCL
  writes the same.
- **The reader does not change.** It accepts `#\Space` and `#\ `.
  CHAR-NAME gives "Space" as before.
- **The cost.** A person does not easily see a space at the end of a
  line. The transcripts have no such line in an answer.

### A symbol with `*print-readably*` (#654, 0.0.293)

- **The printer writes for the standard readtable.** The standard wants
  a text that the standard readtable reads back. `letters_of` answers
  `:upcase` and no table of changed characters while `*print-readably*`
  is true. Then a symbol with a small letter gets bars with each case of
  the current readtable.
- **Only the letters change.** The package prefix and the other
  variables of the printer go as before.

### An array with a dimension of zero (#655, 0.0.294)

- **PRINT-NOT-READABLE.** The text `#2A()` does not say the second
  dimension of a (0 2) array. With `*print-readably*` true,
  `print_array` signals PRINT-NOT-READABLE when a dimension of zero is
  before a dimension that is not zero.
- **No `#.` form.** The second alternative reads back only while
  `*read-eval*` is true, and WITH-STANDARD-IO-SYNTAX is not the only
  reader of such a text.
- **No syntax of our own.** SBCL writes `#A((0 2) T)`. A text that only
  one Lisp reads is not better than an error that the standard names.

### The text of a random state (#656, 0.0.295)

- **`#S` finds a constructor.** The reader calls the function that it
  finds under `%constructor` for the name of a structure. RANDOM-STATE
  had none, because DEFSTRUCT does not make the type.
  `%read-random-state` (lisp/boot.lisp) is that function now.
- **It does a check of each slot.** A slot is an integer from 0 to
  4294967295. Each other value is a TYPE-ERROR, so a text cannot make a
  state that RANDOM cannot use.
- **The printer does not change.** The text was correct, and SBCL writes
  the same form.

### PRINT-UNREADABLE-OBJECT (#657, 0.0.296)

- **The spaces of the standard.** The type has a space after it, also
  when the body writes nothing. The identity has a space before it, also
  when no type and no body are before it. SBCL writes each of these
  spaces.
- **No identity for an object with no address.** A small integer, a
  character and a short float are no objects of the heap.
  `write-identity` (lisp/clos.lisp) writes the space and no braces for
  them: `#<FOO >`. SBCL writes `{0}` for the integer 0, which is no
  address. Decision 5 of the pull request is about this.
- **Two texts of the transcripts changed.** tools/objects.txt and
  lisp/host/tests.lisp had the text with no space.

### An initarg with no value (#658, 0.0.297)

- **The two errors are PROGRAM-ERRORs.** MAKE-INSTANCE and CHANGE-CLASS
  signal one for a keyword with no value and for a keyword that no slot
  and no method takes. The words did not change.
- **SHARED-INITIALIZE does the check too.** `check-pairs` refuses a
  keyword with no value, and a key that is no symbol. SBCL accepts the
  second. The suite wants the error (SHARED-INITIALIZE.ERROR.4), and a
  function with `&key` refuses such a key also (CLHS 3.5.1.5).
- **Not whether a slot takes the keyword.** SHARED-INITIALIZE does not
  ask that, because a program can call it with keywords of its own
  methods.

### Too many arguments (#659, 0.0.298)

- **The count is before NO-APPLICABLE-METHOD.** A method that fits a
  call refuses too many arguments itself, because its parameters agree
  with those of the generic function. So `too-many` counts only when no
  method fits. The answer is the same as for a count before the methods,
  and a call that has a method pays nothing.
- **SBCL answers by the calls before.** Its first call with too many
  arguments and no method signals the error for no applicable method.
  The suite wants the PROGRAM-ERROR.

### Shared slots (#660, 0.0.299)

- **The initform of the class precedence list.** A subclass can make an
  inherited slot shared and give no initform. `begin-shared` takes the
  initform from the most specific class that gives one (CLHS 7.5.3).
- **SHARED-INITIALIZE fills a shared slot with no value.** `fill-slots`
  does for a shared slot what it does for a slot of the instance, when a
  program calls SHARED-INITIALIZE, INITIALIZE-INSTANCE or
  REINITIALIZE-INSTANCE.
- **MAKE-INSTANCE does not.** CLHS 7.1.4 says that a shared slot gets
  the value of its initform one time, at the definition of the class. So
  `make` binds `*made*` to the new instance, and `fill-slots` passes
  over the shared slots of that instance. An entry of tools/objects.txt
  showed that my first version filled them.
- **SBCL answers by its path there.** A MAKE-INSTANCE with a constant
  class goes a different way in SBCL than a call through the generic
  function. So the new entry of tools/objects.txt asks about a direct
  SHARED-INITIALIZE only.

### The class of a method (#661, 0.0.300)

- **STANDARD-OBJECT is in the two lists.** STANDARD-METHOD and METHOD
  are below STANDARD-OBJECT. The standard gives METHOD the list METHOD,
  T, and the suite asks for more. SBCL answers as the suite.
- **A method stays a structure.** #566 is about the classes of generic
  functions and of methods, and this change does not come before it.

### CLASS-NAME (#649, 0.0.301)

- **Two generic functions, and a plain function for the system.** The
  object system asks for the name of a class in many places, also before
  it is complete. Those calls go to `class-proper-name`, which is the
  reader of a slot of the class structure. CLASS-NAME is a generic
  function with one method that calls it.
- **`(setf class-name)` changes that slot only.** FIND-CLASS does not
  find the class under the new name, as in SBCL. TYPE-OF then gives the
  class itself, as it does for a class with no name.
- **The slot has a new name.** The structure of a class had the slot
  `name` with the reader `class-name`. The slot is `proper-name` now, so
  that DEFSTRUCT does not make a function with the name of the generic
  function.

### ADD-METHOD and four more (#662, 0.0.302)

- **Five generic functions with one method each.** ADD-METHOD,
  FIND-METHOD, REMOVE-METHOD, METHOD-QUALIFIERS and FUNCTION-KEYWORDS.
- **The object system calls plain functions.** DEFMETHOD calls
  `added-method` and not ADD-METHOD. A method of a program for
  ADD-METHOD thus does not change DEFMETHOD. In SBCL it does. The second
  alternative of the issue says so, and I selected it because a defect
  in such a method must not stop the object system. Decision 9 of the
  pull request is about this.
- **A program can write a method for each.** The suite asks only that
  each is a generic function.

### DEFTYPE (#663, 0.0.303)

- **A block with the name of the type.** The macro puts its body into
  `(block name ...)`, as DEFUN and DEFMACRO do.

### IMAGPART (#664, 0.0.304)

- **The float times 0.** The standard defines the imaginary part of a
  real number as `(* 0 number)`. For a negative float that is -0.0. SBCL
  answers 0.0. Julio selected the issue with its two tests, so ClaraOS
  goes by the standard and by the suite.
- **COERCE keeps its answers.** `(coerce -1.0 'complex)` is
  `#C(-1.0 0.0)` as in SBCL, and COMPLEX with one argument also.
  lisp/clos.lisp does not use IMAGPART there.

### MAKE-STRING-OUTPUT-STREAM (#665, 0.0.305)

- **The stream keeps an element type of NIL.** `%holds-nothing-p` asks
  whether the type upgrades to NIL. Then the stream keeps a string of
  the element type NIL, and its write function signals a TYPE-ERROR for
  each character.
- **Each other type makes a stream of characters.** There is one kind of
  character, so BASE-CHAR and CHARACTER give the same stream.
- **STREAM-ELEMENT-TYPE gives NIL for such a stream.** SBCL makes a
  stream of characters there. The suite wants the string of the element
  type NIL.

### SXHASH of a symbol (#666, 0.0.306)

- **The code comes from the name.** `hash` (kernel/lisp/builtin.c) has a
  fifth mode, `HASH_SXHASH`, that only `p_sxhash` uses. It gives a
  symbol the code of its name, as SBCL does.
- **Not the name of the package too.** The second alternative gives two
  symbols of one name in two packages two codes. The standard does not
  ask for that, and a package can get a different name.
- **The tables do not change.** A hash table gives a symbol its code as
  before, so two symbols of one name are two keys.

### SXHASH of the two zeros (#667, 0.0.307)

- **One code for 0.0 and -0.0.** The same mode gives the two zeros of a
  float type one code, also as the parts of a complex number. SBCL gives
  two codes. Julio selected the issue with its three tests.
- **The tables do not change.** An EQL or EQUAL table keeps 0.0 and -0.0
  as two keys. A self-test row shows that.

### SUBTYPEP of two COMPLEX types (#668, 0.0.308)

- **The rule of the standard.** `(complex a)` is a subtype of
  `(complex b)` in two cases (CLHS, SUBTYPEP): the two types of parts
  upgrade to the same type, or `a` is a subtype of `b`. `complex-inside`
  (lisp/clos.lisp) answers so.
- **It differs from the sets.** TYPEP goes by the upgraded type of the
  parts, so each `(complex integer)` is a `(complex (real 0 1))`. By the
  rule the first type is no subtype of the second. SBCL answers by the
  sets. Decision 13 of the pull request is about this.
- **Only for two COMPLEX types.** An OR, an AND or a NOT with a COMPLEX
  type in it goes by the sets as before. The rule has no answer for
  those.
- **`plain-kinds`.** UPGRADED-COMPLEX-PART-TYPE asked SUBTYPEP three
  questions for each type. The usual names and a range of floats now get
  their answer from a table. SUBTYPEP-COMPLEX.8 asks 1,000 questions:
  760 ms before, and 40 ms now.
- **The second commit: two more quick paths.** After the first commit
  the test took 8.6 s in the container on the Mac. The runner of CI is
  approximately three times slower, and the test ran out of its twenty
  seconds there: CI had 21,930 of 21,953. `plain-kinds` now answers for
  the integers of so many bits also, such as `(unsigned-byte 8)`.
  `complex-inside` has one more case with no question to SUBTYPEP. In
  that case the first part type has a kind of number by its name, and
  the second one has none of that kind. That leaves 1,141 of the 13,924
  pairs of the test for SUBTYPEP. The test takes 2.2 s to 2.5 s in the
  container now.
- **The answers did not change.** A session asked SUBTYPEP about 21,316
  pairs of COMPLEX types, with the code of each commit. The two texts
  are the same. A type that says its kind in no name still gets the
  question: `(and integer (satisfies oddp))` can be empty, so SUBTYPEP
  is not sure there.
- **No change to the time limit of a test.** #401 has the limits of the
  ANSI job, and a limit of CI is Julio's to change.

### EXPORT of a symbol that the package does not have (#669, 0.0.309)

- **A PACKAGE-ERROR with the package.** The words did not change.
- **No restart.** The second alternative gives a restart that imports
  the symbol. No test needs it, and #605 and #532 show the form if
  somebody wants it.
- **EXPORT looks first.** It goes through its symbols two times. The
  first time it looks, and the second time it exports. So a list with a
  symbol that it refuses changes nothing, as in SBCL. The manual says
  that IMPORT and UNINTERN change nothing then, and EXPORT must not
  differ.

### EXPORT and the packages that use the package (#534, 0.0.310)

- **The check.** `export_conflict` finds a package that uses the package
  and has a different symbol of that name, which is no shadowing symbol
  there. EXPORT signals a `clara:name-conflict` with that package.
- **The restart.** `clara:resolve-conflict` takes the symbol to keep.
  That symbol becomes a shadowing symbol of the package that uses, and
  EXPORT starts again (lisp/boot.lisp).
- **The files of the world have no such conflict.** lisp/clos.lisp
  exports names from COMMON-LISP after other files read them. Four names
  had a second symbol: lisp/compiler.lisp and lisp/native.lisp used
  `number` and `keyword` as names of variables. I gave the variables
  different names. The first alternative of the issue asks for this, and
  the second and the third alternative hide such a conflict.
- **A defect that the check found.** `clara:with-standard-reader` bound
  `*read-default-float-format*` to a symbol `single-float` of the
  package CLARA. It binds the symbol of COMMON-LISP now.
- **A rule for a new file.** A file that the world loads before
  lisp/clos.lisp must not use a name that lisp/clos.lisp exports from
  COMMON-LISP. The kernel stops with the conflict when a file does, so
  `make test` finds it.

### MAKE-CONDITION with a list (#650, 0.0.311)

- **An OR makes its first type.** `%condition-below` (lisp/boot.lisp)
  takes the first name of a type of condition in the list that is a
  subtype of the whole type.
- **An AND makes the type below the others.** `(and error type-error)`
  makes a TYPE-ERROR.
- **An AND with no type below the others.**
  `(and simple-error type-error)` names two types, and neither is below
  the other. The issue wanted a refusal there. MAKE-CONDITION.4 wants a
  condition of the two types. So `%joined-condition` makes a type below
  each of them with DEFINE-CONDITION, one time, and keeps it. Its name
  is in no package: `#:SIMPLE-ERROR-AND-TYPE-ERROR`. Decision 16 of the
  pull request is about this.
- **Each other list is a TYPE-ERROR.** `(and error integer)` names no
  type of condition that is below it.

### A time zone with a part of an hour (#209, 0.0.312)

- **A rational number of hours.** The standard wants a rational multiple
  of 1/3600 from -24 to 24. DECODE-UNIVERSAL-TIME accepts that now, as
  ENCODE-UNIVERSAL-TIME did. It gives back the ratio as its ninth value.
- **The variable too.** `clara:*time-zone*` takes the same values
  (`time-zone-p`, lisp/system.lisp), so the account of a world keeps a
  ratio. The dates of files (lisp/fat.lisp) and the clock of the windows
  go by it.
- **Settings says it and does not step to it.** `zone-words` says "5
  hours and 30 minutes ahead of Greenwich". The arrows go an hour at a
  time, and from a ratio to the nearest hour. (Changed in 0.0.338: the
  arrows go through the zones with a part of an hour, and the words are
  `5:30 ahead of Greenwich`.)
- **Not the minutes in a second variable.** That was the second
  alternative, from the time before the language had ratios.

### A second DEFGENERIC of one name (#268, 0.0.313)

- **A generic function keeps the methods of its DEFGENERIC.** The
  structure has the slot `own`. The macro makes
  `(own-method 'name (defmethod ...))` of each `:method` option.
- **The subsequent DEFGENERIC removes them first.** `define-generic`
  calls `forget-own-methods` before it compares the parameters with the
  methods that stay. So DEFGENERIC.31 can give the function different
  parameters, as in SBCL.
- **A method of DEFMETHOD stays.** A class does the same with the
  methods of its slots (`forget-accessors`).

### The second run of a test (#670, 0.0.314)

- **A test runs at its definition.** RT, the harness of the suite,
  defines all the tests and then runs them. tools/ansi/rt.lisp runs each
  test when the suite defines it, so that a failure cannot stop a
  chapter. Two tests call a function that a later form of the suite
  defines.
- **A second run only after an UNDEFINED-FUNCTION.** `run` keeps such a
  test in `*again*`. `(again)` is the last record of each chapter. It
  runs those tests again and says "later" for each that passes.
  tools/ansi/run.py counts "later" as a pass, and the summary lists the
  tests.
- **Not a second run for each failure.** My first version did that.
  OPEN.IO.30 then passed, because its first run made the file that its
  second run needs. That test is one of the 22 decided tests.
- **SETF signals an UNDEFINED-FUNCTION.** DEFUN.4 writes to a place
  before the suite defines `(setf name)`. `%setf-function`
  (lisp/boot.lisp) signaled a simple error. It signals an
  UNDEFINED-FUNCTION for `(setf name)` now, with the same words. Nothing
  of Common Lisp went into the harness to make a test pass. Decision 19
  of the pull request is about this.
- **Not the second alternative.** A run of all the tests after the load
  changes when each test runs, and thus what the 21,883 other tests see.

### What I left

- **The 22 decided tests.** FORMAT.F and FORMATTER.F (eight tests),
  LOOP.1.40 to .43, OPEN.OUTPUT.30 and OPEN.IO.30, EXP.ERROR.8 to .11
  and EXPT.ERROR.8 to .11. Each needs a change to an earlier decision.
- **A process of the harness that starts again (#674).** The tests of a
  chapter before that have no second run. (They have one now: the
  runner gives them to the new process.)
- **Settings does not step to a part of an hour (#675).** (It does
  since 0.0.338.)
- **The object system does not call its generic functions (#676).** A
  method of a program for ADD-METHOD or CLASS-NAME does not change
  DEFMETHOD or DEFCLASS. (Since 0.0.339 DEFMETHOD calls a program's
  method of ADD-METHOD and of REMOVE-METHOD.)
- **SUBTYPEP with an OR of COMPLEX types (#677).** It goes by the sets,
  and two COMPLEX types go by the rule. (Decided on 2026-12-24: it
  stays.)

### How I verified it

- **`make test`** passes with 25 boots in 1,192 s. The first x86_64 boot
  is 106 s, and the two halves of the GC stress boot are 111 s and 71 s.
  With 0.0.291 they were 106 s, 106 s and 69 s.
- **The self-test** has 23 more texts. A kernel runs them at each boot,
  in a world with lisp/boot.lisp only.
- **The transcripts** have 24 more entries: ten in tools/language.txt,
  ten in tools/objects.txt and four in tools/session.txt. A kernel and
  SBCL answer the entries of tools/language.txt the same.
  tools/objects.txt has no form that the two systems answer differently.
- **The host tests** have 146,548 checks with SBCL 2.6.10, and 142,538
  checks with SBCL 2.6.0 in the container of CI. One new check compares
  20,000 time zones that chance selected with SBCL.
- **The ANSI suite** passes 21,931 of 21,953 tests in the container, in
  each of the last three runs. 48 tests pass that did not, and 0 no
  longer pass. The 22 tests that fail are the 22 decided tests. DEFUN.4
  and CLASS-04.ERROR.3 pass at their second run, and no other test has a
  second run that passes.
- **The same forms in SBCL 2.6.10.** I asked the program that answers
  the suite and SBCL the forms of each issue. The answers differ only
  where the decisions say so. Those are an object with no address
  (#657), a key that is no symbol (#658) and a method of a program for
  ADD-METHOD (#662). The others are #664, #665, #667, #668 and #650.
- **Planted errors.** I put 38 errors into the new code, one at a time:
  each one takes a change back, or a part of it. A boot with the 24 new
  entries ran first, and then the host tests. The first run found 35.
  One error planted nothing, because its text was in two places. The
  other two were a slot of a random state that is too large, and a ratio
  in `time-zone-p`. I added a self-test text and a host check, and the
  checks find all 38. The self-test finds 16, the new entries find 15
  and the host tests find 7.
- **The checks found four defects of mine.** A rename of `class-name`
  changed `#'class-named` also, and the host tests stopped for each
  class with a metaclass. My first version of #660 filled a shared slot
  in MAKE-INSTANCE, and an old entry of tools/objects.txt failed. A
  second run for each failed test made OPEN.IO.30 pass. And EXPORT
  exported the first symbols of a list before it refused a later one. I
  found that when I wrote the sentence for the manual, and SBCL showed
  the difference.
- **500 collections, emulated,** in a first boot of each tree, three
  boots of each in turn, three results from each boot. This branch:
  2,450 to 2,550 ms, and 2,502 ms as the mean. Main: 2,440 to 2,590 ms,
  and 2,489 ms as the mean.
- **The kernels that check themselves** pass on the Mac: `make sanitize`
  (215 s), `make test-x86_64 SANITIZE=undefined` (570 s) and
  `make test-aarch64-gic2 SANITIZE=undefined` (186 s).
- **The disks of Julio.** A copy of the machine disk has 0.0.206. It
  accepts 0.0.314 as an upgrade: `/home/init.lisp` loads 3 forms and
  `/home/defined.lisp` loads 61 forms, and the 13 Lisp files on the two
  disks load. The same copy gives the same answers with main.
- **The second commit.** It changes `plain-kinds` and `complex-inside`,
  one entry of tools/session.txt and one check of the host tests. On its
  tree `make test` passes with 25 boots in 1,195 s. The first x86_64
  boot is 106 s, and the two halves of the GC stress boot are 116 s and
  72 s. The host tests have 146,549 checks with SBCL 2.6.10, and 142,539
  in the container. The ANSI suite gives the same results as before in
  two runs: 21,931 of 21,953. The checks find the two planted errors of
  #668 again, and four new ones in the new lines.
- **What I did not do.** I booted no kernel for the Settings window with
  a ratio: the host tests have the words of the line. I did not measure
  the cost of the generic function CLASS-NAME for a program, because the
  object system does not call it. I did not run three checks again for
  the second commit. They are the kernels that check themselves on the
  Mac, the 500 collections and the disks of Julio. CI runs the kernels
  that check themselves.

## Quicklisp's first load, the desktop requests and fifteen language bugs (decisions for issues #358, #680, #106, #149, #158, #134, #104, #245, #271 to #639, 2026-12-24, 0.0.315 to 0.0.334)

Julio named three items of the list of work. The first is a first load
of Quicklisp. The second is his desktop requests. The third is fifteen
bugs of the language that the ANSI suite has no test for. They are in
one pull request, and each issue has a version. Where an issue gave
alternatives, these are the alternatives that I selected.

### A `.` in a path (#680, 0.0.315), and the first load of Quicklisp (#358)

- **The file system does not see the `.`.** `%without-up` removes each
  `.` part from the name that goes to the file system. A pathname keeps
  its `"."`, so PATHNAME-DIRECTORY answers as in SBCL. The reader of a
  pathname does not change.
- **The first load is a trial, and not a port.** `quicklisp.lisp` loads
  on 0.0.314 with no change: 185 of 185 forms. The installer needs two
  parts that the system does not have: the part of the client for an
  implementation, and a function that fetches. The trial gave them as
  stand-ins in a file of its own, outside the repository.
- **The trial did not go to the Internet.** The rule of the repository
  is that no test goes further than this computer. The files of
  Quicklisp came to the Mac with HTTPS, and the stand-in read them from
  a folder.
- **HTTP or HTTPS is a decision for the port.** `clara.net:fetch` takes
  the two schemes. The client keeps one function for each scheme
  (`ql-http:*fetch-scheme-functions*`), and its own function speaks
  HTTP only. The hosts of Quicklisp speak TLS 1.3 with the suites that
  ClaraOS has. Julio decides which scheme a port uses (#358).

### The kinds of a text in Emma (#106, 0.0.316)

- **Four kinds.** A string, a comment, a keyword, and the first name of
  a form that has a body. `body-after` (lisp/syntax.lisp) knew those
  forms already, for the indentation.
- **One scanner.** `scan` tells a second function the pieces that have a
  kind. The parentheses and the kinds come from one pass over the text,
  so they cannot disagree.
- **One list of colours.** `clara.syntax:*tints*` is an alist from a
  kind to its red, green and blue. A kind with no entry has the colour
  of the text.
- **The REPL window does not change.** Its rows are answers and typed
  forms together, and a string of an answer is not a string of a
  program.
- **The reader of SBCL is the second opinion.** The host tests read
  6,000 texts that chance makes, with a readtable that records each
  piece, and hold the scanner against it.

### Two and three presses (#158 and #149, 0.0.317)

- **The window manager counts.** `count-press` holds the time and the
  place of the last press. A press within `*double-click*`, 500 ms, at
  the same place is the second or the third. A window gets `(:click x y
  count)` after the `(:pointer ...)` of the press, when it asked with
  `:click`.
- **A word is a Lisp token.** `clara.syntax:word` gives the token at a
  position. The other alternative of #158, the text between two blanks,
  takes the parentheses with a name.
- **Three presses are a line**, with all the rows that the line has in
  the window.
- **Ctrl-A is Emma's only.** A REPL window keeps as many as 100,000
  rows, and all of them in the paste buffer has no use.
- **Two presses on the title change the size** of a window that can
  change its size, as its box does (#149).
- **The tests have a clock.** `*now*` gives the time of a press in the
  host tests, so that two presses of one check are not a double click by
  accident.

### The wheel (#134 and #149, 0.0.318)

- **A new event for a window**, the first alternative of #134.
  The wheel as arrow keys would move the cursor of Emma, and would
  bring back an earlier form in a REPL window.
- **The window under the pointer gets the steps**, with the focus or
  without it, as on other systems. The list of applications, the bar
  and the desk do nothing with the wheel.
- **Three rows for a step** in a terminal and in Emma, and six lines in
  Ares. A list moves its selection one line for a step: Jaid, Parker and
  Settings.
- **A wheel wakes nobody who waits for the pointer.** The steps go to
  the window in sequence with the moves of the pointer.
- **Two fingers on a touchpad** are the wheel in QEMU, and that is the
  gesture of #149. A touchpad of a real machine is the PS/2 or I2C
  driver that the system does not have.

### Categories (#104, 0.0.319)

- **One variable.** `clara.windows:*categories*` has the categories and
  their applications. An application does not name its category, so a
  program can change all of it in one place.
- **Four categories at the start**: Development, Internet, Science and
  System. An application that no category names keeps a line of its own
  in the list.
- **The pointer opens a category.** A press does the same. The
  applications of the category show at the side of the list.
- **Not among the settings.** `clara.system::*settings*` has the
  variables that the window of Settings lists, and those go to the
  subsequent system at an upgrade. The categories are not in that
  window. A world that is saved keeps the variable, and
  `/home/init.lisp` sets it for a new world, as for
  `clara.syntax:*colors*`.

### The Console (#245, 0.0.320)

- **The kernel keeps the text.** A ring of 64 KiB in kernel/console.c
  gets each byte that goes to the console. Text from before the Lisp
  world, such as the report of the boot, is thus in the window too.
- **The Lisp side adds its part.** lisp/console.lisp sends its text to
  the serial port by itself, and tells the ring with
  `clara.unsafe:note-console`.
- **The window asks each 100 ms.** `clara.unsafe:console-noted` gives
  the text from a position on, 1,024 bytes at the most and whole
  characters. No thread waits in the kernel for the console.
- **A terminal with no input.** The window is a terminal, so it has the
  rows, Page Up, the wheel and the highlight of one.

### The fifteen bugs (0.0.321 to 0.0.334)

- **#271, 0.0.321: the second alternative.** DEFGENERIC holds the
  arguments against the lambda list of the combination before a call
  needs them. An error of the forms of the combination passes through.
- **#273, 0.0.322: the standard.** A slot that was shared and is local
  keeps the shared value (CLHS 4.3.6.1). The class keeps its earlier
  layout for that.
- **#276, 0.0.323: the words of a call**, for each place that no
  function writes. A mistyped place says "the function (SETF LENGHT) is
  not defined".
- **#277, 0.0.324: refuse, for the system's places only.** SBCL refuses
  with its package lock, which is the same set. A place of a program's
  own keeps the rule that the writer of DEFSETF comes first.
- **#310, 0.0.325 and #311, 0.0.326: the words.** No alternative.
- **#330, 0.0.327: an error**, as for a vector and as in SBCL.
- **#465, 0.0.328: a PROGRAM-ERROR**, from the evaluator and from the
  compiler with the same words.
- **#521: no change.** The correction of #520 (0.0.284) made it correct.
- **#559, 0.0.329: the stream of the printer.** A method of a program
  writes to it. The label of `*print-circle*` stays the printer's.
- **#561, 0.0.330: the third alternative.** A stream that stands before
  other streams asks them. A broadcast stream takes the first answer of
  its streams, as SBCL does. The console, a window and a file are #682.
  (They count their own column since 0.0.337.)
- **#577, 0.0.331: keep the trace**, as SBCL does.
- **#622, 0.0.332: the first and the third alternative.** A deleted
  package is an error for the functions that put a name into a package
  or find one there, and for the reader. DELETE-PACKAGE leaves the
  symbols in the package.
- **#638, 0.0.333: the first alternative.** Only a float below 0.1
  changes, with a width and no number of digits.
- **#639, 0.0.334: the class follows.** The class of the type gets the
  new parents, and the conditions below it follow.

### What I left

- **The port of Quicklisp (#358).** The implementation part, the fetch
  and the scheme are decisions of Julio. He decided the scheme on
  2026-12-24, and the next section is the port.
- **The first `quickload` takes 52 s (#681).** I did not measure where
  the time goes. (FORCE-OUTPUT wrote the whole file after each record.
  It adds to the file since 0.0.349.)
- **The console, a window and a file do not know their column (#682).**
  (They do since 0.0.337.)
- **A touchpad of a real machine.** The system has no driver for one.
- **Keys for the list of applications.** The list had none before, and
  the categories add none.

### How I verified it

- **`make test`** passes with 25 boots in 1,246 s. The first x86_64 boot
  is 124 s, and the two halves of the GC stress boot are 113 s and 71 s.
  With 0.0.314 they were 106 s, 111 s and 71 s. The 43 new entries of
  the first session are the 18 s of the first boot. With a session of
  one entry, that boot is 47 s, and 46 s with 0.0.314.
- **The self-test** has 11 more texts: three for the evaluator and
  eight for the compiler. A kernel runs them at each boot. A name of a
  program in such a text is in no package (`#1=#:name`). The package of
  the self-test is a package of the system.
- **The transcripts** have 61 more entries: 14 in tools/language.txt,
  four in tools/objects.txt and 43 in tools/session.txt. A kernel and
  SBCL answer the entries of tools/language.txt the same.
- **The host tests** have 146,879 checks with SBCL 2.6.10, and 142,868
  checks with SBCL 2.6.0 in the container of CI. For #106, a check
  compares the kinds of 6,000 texts that chance made with the reader of
  SBCL.
- **The ANSI suite** passes 21,931 of 21,953 tests in the container. 0
  tests pass that did not, and 0 no longer pass. The slowest test takes
  1.7 s.
- **The same forms in SBCL 2.6.10.** I asked the program that answers
  the suite and SBCL the forms of each language bug. The answers differ
  only where the decisions say so. Those are the digits of `~E` (#638)
  and a condition below a type that a program defines again (#639),
  where SBCL says "obsolete structure".
- **Quicklisp.** The first load ran in the program that answers the
  ANSI suite, with the files of Quicklisp in a folder of the Mac. No
  kernel ran it. No ClaraOS machine asked a host of Quicklisp. The rule
  for a trial by hand permits only the website and the repository of
  the project. `openssl s_client` on the Mac showed TLS
  1.3 with X25519 and TLS_AES_128_GCM_SHA256 for the two hosts, and
  lisp/roots.pem has the roots of their chains.
- **Planted errors.** I put 87 errors into the new code, one at a time:
  each one takes a change back, or a part of it. A boot with the new
  entries ran first, then the host tests, and then the first session.
  The first run found 77 of 85. Two of the other eight were in code
  that nothing called. A synonym stream and a two-way stream had the
  correct column before 0.0.330, because `%output` gives the stream
  that they lead to. A comparison with SBCL then showed that a
  broadcast stream asked its last stream, where SBCL asks its streams
  in their order. I corrected that. For the other six I added entries
  and host checks. They are for the object system and `(setf car)`, for
  EXPORT with a deleted package, and for the wheel with the list of
  applications on the screen. They are also for the wheel during a
  question of Jaid, for the text that the kernel itself writes to the
  console, and for the keys that the Console forgets. With two more
  errors for the new code, the checks find all 87. The 75 errors that
  the first run found did not run again after these changes.
- **The checks found five more defects of mine.** The evaluator took a
  DEFUN of `(setf car)` that the compiler refused. `%system-name-p`
  came after its first use in lisp/boot.lisp, and the file did not
  load. Two older self-test texts used a deleted package. A name of a
  self-test text in COMMON-LISP-USER stopped the boot with "still the
  evaluator's to walk". And `make site` found that my heading for the
  colours of Emma had the `id` of an older heading, "kinds".
- **500 collections, emulated,** in a first boot of each tree, four
  times each, the two trees at the same time. They take 2,540 to 2,560
  ms with this work, and 2,560 to 2,600 ms with 0.0.314.
- **A copy of Julio's machine disk** accepts 0.0.334 as an upgrade from
  0.0.206. `/home/init.lisp` loads 3 forms and `/home/defined.lisp`
  loads 61 forms. The 13 Lisp files on the two disks load.
- **The kernels that check themselves** pass on the Mac:
  `make sanitize`, `make test-x86_64 SANITIZE=undefined` and
  `make test-aarch64-gic2 SANITIZE=undefined`.
- **What I did not verify.** No real mouse turned its wheel: QEMU gave
  the steps (`mouse_move 0 0 1`). No real machine showed the colours of
  Emma. No kernel ran the first load of Quicklisp. For the port, a
  kernel ran the installation: the next section.

## Quicklisp, as a package (decisions for issue #358, 2026-12-24)

Julio decided the scheme of a port on 2026-12-24: HTTPS for each
address, and plain HTTP only by a variable. This is the port with that
rule. It is a package of Parker. The system does not change, and it has
no new version.

### The package

- **A package, and not a part of the system.** `packages/quicklisp`
  needs the package `asdf`, and Parker installs the two together. A
  machine that does not use Quicklisp has nothing of it.
- **The repository has no copy of Quicklisp.** The quickstart file has
  no licence text, and the client changes without us. The package has
  three files of its own: `package`, `quicklisp.lisp` and `client.lisp`.
- **One quickstart file, by its sum.** `(clara.quicklisp:install)` fetches
  `quicklisp.lisp` by HTTPS and loads it only when its SHA-512 is the
  one in the package. That file is from 2015-01-28 and has 57,144 bytes.
  A new quickstart file needs a new version of the package.
- **The quickstart file does the installation.** The package replaces
  one function of that file, `qlqs-http:fetch`, and then calls its
  `install`. The options of that function go through, but not a proxy.
- **The client learns ClaraOS from a file in its own directory.** The
  client loads each file of `local-init/` before its first fetch. The
  package writes `local-init/clara.lisp` before the installation. That
  file calls `clara.quicklisp:adopt`, and `adopt` loads `client.lisp`
  of the package. `client.lisp` has a class for ClaraOS, three methods
  and the function that fetches for the two schemes.
- **The three methods.** The entries of a directory are as for Mezzano.
  The init file is `init.lisp`, the file of `/home` that a new world
  loads. An empty directory goes with `clara.fat:remove-directory`,
  because DELETE-FILE of ClaraOS is for files only. All other functions
  of the client work with their defaults.
- **A new world loads the client.** The last form of `quicklisp.lisp`
  loads `/home/quicklisp/setup.lisp` when the disk has it. Thus
  `(ql:add-to-init-file)` is not necessary. An error there is Parker's
  to report, as for each package. When the client is in the world
  already, the form calls `adopt`. A package that Parker installs again
  thus gives the client its new functions.
- **The files go through `clara.fat`.** A fetch gives memory, and
  `clara.fat:write-file` writes memory. The host tests also need this:
  their disk is in memory, and OPEN is the host's there.

### The scheme

- **Each address goes by HTTPS.** This is alternative (a) of decision 1
  of pull request #683, which Julio selected. `clara.quicklisp:address`
  changes `http://` to `https://`, and a port 80 goes. Quicklisp writes
  its addresses with `http://` in the client and in the files of a
  dist.
- **Plain HTTP is by a variable, for the hosts that it names.**
  `clara.quicklisp:*plain-http*` is a list of host names, and it is
  empty. `t` is all hosts. A list was my selection: one host without
  HTTPS does not open the others.
- **The package follows a moved address itself.** `clara.net:fetch`
  gives the answer as it is (`:any t`), and the package applies the
  rule to each new address. An address of HTTPS never leads on to plain
  HTTP, also for a host that the variable names.
- **A request that fails names the variable.** When Quicklisp wrote the
  address with `http://` and the request by HTTPS fails, the error says
  the two addresses and names `*plain-http*`.
- **The client's own condition.** An answer that is not 200 signals
  `ql-http:unexpected-http-status` when the client is in the world. The
  client waits for that condition when it asks for a compressed file
  first.
- **One file has 128 MiB at most** (`clara.quicklisp:*limit*`). A
  connection takes its memory as the file arrives.

### What I left

- **A second trial against the hosts of Quicklisp and Ultralisp.** The
  rule of the repository permits a trial by hand only against the
  project's own website and repository. Julio permitted one trial on
  2026-12-24, and "How I verified it" has its results. Each subsequent
  trial against those hosts needs Julio's word again.
- **Ultralisp in a test.** No test has a second dist. The trial showed
  the installation of Ultralisp and one library from it.
- **The integrity of an archive.** The client holds an archive only
  against its size. HTTPS protects the archive on its way, and nothing
  protects it at the host. That is the design of Quicklisp.
- **The first `quickload` after the installation of a dist takes about
  one minute (#681).** The client makes its index of the dist then.
  (Since 0.0.349 that step takes about 2.4 s in the program for the
  ANSI suite. The full flow did not run again.)
- **A client that `install` brought into a world stays there** after
  `(clara.parker:uninstall "quicklisp")`, until the next start from the
  files. Parker knows only the packages of the language that a load of
  the package made.

### How I verified it

- **A kernel, by hand, with the test rig of the repository**
  (tools/serve.py and tools/certs.py). The web server had the packages,
  signed, and a copy of the files of Quicklisp of 2026-12-24. A script
  changed `http://beta.quicklisp.org/` in those files to
  `http://quicklisp.test:` and the HTTPS port. Parker installed
  `quicklisp`, and `asdf` with it. `(clara.quicklisp:install)` with
  `:client-url` and `:dist-url` took 2 s: the client of 2021-02-13 and
  the dist of 2026-11-29. `(ql:quickload "alexandria")` took 69 s, and
  `(ql:quickload "split-sequence")` took 1 s. Each fetch went by HTTPS.
  A request by HTTPS to the port of plain HTTP failed, and the error
  named the variable. With the host in `*plain-http*`, the same address
  gave the file. A second start, from the files, loaded the client.
  `alexandria` then loaded from the disk in 2 s, and
  `(ql:uninstall "split-sequence")` removed its directory. Parker took
  the package out, with the packages of the client. No request left
  the Mac.
- **The program that answers the ANSI suite** ran the same
  installation, with a stand-in for `clara.net:fetch` that reads the
  copy. These commands of the client also ran there: `uninstall`,
  `update-client`, `update-all-dists`, `system-apropos-list`,
  `who-depends-on`, `where-is-system`, `bundle-systems` and
  `ql-dist:clean`.
- **The host tests** have 12 new checks, 146,891 in all. They have a
  quickstart file and a client of their own, and a web server that
  answers from a list. They check the rule for an address, a fetch, the
  moved addresses, each refusal, the memory, the installation and a new
  world.
- **The network boot** has six new entries in tools/network.txt. It
  installs the package from the web server of the test. It fetches by
  HTTPS, and by plain HTTP for a named host. It gets the two refusals,
  and it takes the package out again. `(clara.quicklisp:install)` there finds
  no machine of the name `beta.quicklisp.org`, because the name server
  of the test knows no name outside the computer.
- **`make test`** passes with 25 boots in 1,252 s.
- **Planted errors.** I put 45 errors into the two Lisp files of the
  package, one at a time. The first run found 44. No check had a
  second installation after one that failed. I added that check, and
  the second run found all 45.
- **The hosts themselves, by hand (2026-12-24, by Julio's word).** A
  ClaraOS machine on the Mac got the package from the web server of
  the test. Then it asked the hosts, with the name servers of the
  network. `(clara.quicklisp:install)` took 3 s: the client of
  2021-02-13 and the dist of 2026-11-29. `(ql:quickload "alexandria")`
  took 68 s. `(ql-dist:install-dist "http://dist.ultralisp.org/"
  :prompt nil)` took 2 s, and the first lookup in that dist took 89 s.
  `(ql:quickload "split-sequence")` then took the library from
  Ultralisp in 2 s, because the client prefers the dist that it
  installed last. The record of the packets shows 9 connections to
  `beta.quicklisp.org` and 4 to `dist.ultralisp.org`, each one to the
  port 443. A second start loaded the two libraries from the disk in
  2 s.
- **Where the minute goes.** A copy of that disk ran in a machine with
  no network card. With the index of a dist on the disk, a lookup took
  less than 0.1 s. Without the two index files, the first lookup took
  66.7 s, and it made them again. So the client makes its index one
  time for each dist, and not one time for each world.
- **What I did not verify.** The ANSI suite and the kernels that check
  themselves did not run again on the Mac. The system is the same as in
  the first commit, and CI runs them. No trial had a dist with a new
  version, so `ql:update-all-dists` fetched nothing.

## Violet, the clock, files that grow, thirteen smaller changes and the rewrites (decisions for issues #679, #674, #671, #672, #682, #675 to #677, #153, #166, #322, #230, #529, #444, #448, #427, #207, #141, #681, #236 and #479 to #483, 2026-12-24, 0.0.335 to 0.0.350)

Julio named 25 open issues of the list of work. They are in one pull
request, and each issue that changes the system has a version. Where an
issue gave alternatives, these are the alternatives that I selected.
ROADMAP.md has what I measured.

### The kept answers of SUBTYPEP (#679, 0.0.335)

- **Make the slow part quicker**: the first alternative of the issue.
  The limits of CI stay as they are. They are Julio's to change.
- **Only closed types.** A closed type has numbers and the names of
  `*closed-names*` (lisp/clos.lisp). A class, a structure, a DEFTYPE
  name, MEMBER, EQL and SATISFIES are not closed, so no definition makes
  a kept answer incorrect.
- **The key is a copy.** A program can change the list that it gave.
- **2,000 answers, then an empty table.** The table does not grow
  without a limit.

### The owed tests of the ANSI harness (#674)

- **The runner gives the owed tests to the new process.** The new
  process reads the record of each owed test again and keeps the test.
  The harness learns nothing of Common Lisp for this: it records which
  tests wait.
- **A second run that ends the program keeps its first result.** The
  summary names that test.

### LOAD and the collector (#671, 0.0.336)

- **The collector has its turn after each form.** This is what the
  listener does since 0.0.290.
- **Not for the system's own files.** A turn after each of their forms
  makes the start of a new world slower, and their objects stay.

### A thread that waits for a long sum (#672)

- **No change**: the first alternative of the issue. A thread that
  makes little runs during the sum, and the window manager is such a
  thread. The manual says what waits.
- The second alternative lets the collector run during a sum. The 33
  functions of kernel/lisp/integer.c hold their objects in variables of
  C, and each must give them to the collector. That is a change to
  each function, with the GC stress boot as its check.
- The third alternative gives the other threads more room. It moves the
  wait and does not remove it.

### The column of a stream (#682, 0.0.337)

- **Each stream counts for itself.** WRITE-STRING counts the characters
  after the last new line, and the count is in the stream. The console,
  a window, a file and a stream of `clara:make-stream` thus know their
  column with no function of their own.
- **`~T` asks the stream.** FORMAT counted from the start of its call
  before. SBCL asks the stream.
- **The kernel's printer knows a stream by its number of slots.** The
  two change together (kernel/lisp/print.c).

### Time zones with a part of an hour in Settings (#675, 0.0.338)

- **The whole hours and the zones of the world**: 40 values. Each
  quarter of an hour is 105 values, and most of them are no place.
- **The short words**: `5:30 ahead of Greenwich`. The line has 28
  cells.
- A zone that is not in the list stays as it is until the first arrow.

### ADD-METHOD and REMOVE-METHOD in DEFMETHOD (#676, 0.0.339)

- **Only when a program gave them a method.** The system has one method
  for each of the two. `program-method-p` finds a second method. Without
  one, DEFMETHOD calls no generic function.
- **The order of the Metaobject Protocol.** ADD-METHOD runs first, and
  it calls REMOVE-METHOD for the method that the new method replaces.
- **CLASS-NAME and the four others stay.** The object system reads the
  name of a class from its slot. A program's method for CLASS-NAME is
  for the program's own calls.

### SUBTYPEP with a COMPLEX type in an OR (#677)

- **As it is.** Two COMPLEX types go by the rule of the standard, and a
  COMPLEX type in an OR, an AND or a NOT goes by the sets of numbers.
- The rule of the standard is not transitive. `(complex integer)` is a
  subtype of `(complex real)`. `(complex real)` is a subtype of
  `(complex (real 0 1))`, because the two upgrade to one type. But
  `(complex integer)` is not a subtype of `(complex (real 0 1))`. No
  model of sets gives these three answers.
- The answers by the sets agree with TYPEP. The rule in an OR gives NIL
  and T where TYPEP says that each object is of the type.
- SBCL goes by the sets also for two COMPLEX types. Then
  SUBTYPEP-COMPLEX.8 of the ANSI suite fails.

### The console: Backspace, the cursor and the arrow keys (#153, #322 and #166, 0.0.340 to 0.0.342)

- **Backspace goes to the row above** when the line came from there. The
  console counts the rows that the line filled (`*joined*`).
- **The next row starts for the cursor** when the line fills its row.
  The console remembers that the row started only for the cursor
  (`*begun*`), so Enter makes no empty row there.
- **An escape sequence is one key, and the console drops it.** The
  console has no history and no cursor in its line, so an arrow has no
  work there. An Escape with nothing after it types nothing, as
  before.
- **The clock says when a sequence is over**: a quarter of a second
  with no byte. One wait for the event of the port does not say it,
  because the event can be set from a byte that was taken before.
  A boot of `make test` on x86_64 cut a sequence that way one time in
  four runs, with a wait of 50 milliseconds.

### Emma's close box (#230 and #529, 0.0.343 and 0.0.344)

- **The x gives the question up, then it closes.** This is what Escape
  and then Ctrl-Q do. A text that is not saved says so first.
- **While forms run, Emma takes what Jaid takes** while it loads a
  file: Ctrl-C, a new size and the x.

### A Ctrl-C after Enter (#444, 0.0.345)

- **The listener says `error: interrupted from the keyboard`.** The line
  was whole, so the Ctrl-C is for its form. The window says that the
  line has its Enter (`clara.listener:*ended*`).

### The request to the sound card (#448, 0.0.346)

- **As the disk does it** (`ask`, lisp/disk.lisp): the request and the
  wait are in the cleanup of an UNWIND-PROTECT, where nothing stops a
  thread.

### The bars of the printer (#427, 0.0.347)

- **As SBCL in base 10.** A session compares the text of a symbol with
  SBCL, and base 10 is the base of each such text.
- **The rule of the standard in each other base.** SBCL writes `|7.5|`
  as `7.5` in base 2, and its reader takes that text for a number. A
  symbol must read back as a symbol.

### The clock of the machine (#207, 0.0.348)

- **A driver for the clock**: the second alternative of the issue.
- **Not the firmware's GetTime while the system runs.** The kernel maps
  the memory of the firmware as data. The code of the firmware would run
  with the rights of the kernel.
- **Not the network.** A machine without a network has a clock too.
- **The firmware's time at the start stays the time.** The driver counts
  the seconds from then on. The difference between the two goes to the
  nearest quarter of an hour, so a time zone of the firmware stays and
  the seconds of the handoff go.
- **A machine whose firmware gave no time has no time**, as before. The
  count of the device alone is not a time.
- **One read a second at most**, when a program asks the time. On
  x86_64 a read is about twenty port reads with interrupts off.

### `make run` and an older build (#141)

- **tools/run.sh does not give a machine a build that is older than its
  system.** A machine that upgraded over the network is ahead of the
  clone. The older build would replace the newer system.
- **`OLDER=1` gives the build all the same**, for a person who went
  back to an older commit.

### Files that grow (#681, 0.0.349)

- **Measure, and correct the system**: the first alternative of the
  issue. The client calls FORCE-OUTPUT after each of 6,401 records,
  and each call wrote the whole file. READ-LINE and the hash tables
  were not the cause.
- **The stream sends what is new, and the FAT driver adds it.**
- **The stream knows how much of its text the file has.** The file
  system counts each change to a directory of the volume (`stamp`). A
  stream that finds a different count writes the file whole.
- **The order on the disk**: the new bytes, then their clusters after
  the last cluster of the file, then the new size in the entry. A
  machine that stops on the way keeps the file as it was.
- **A stream of `:io` writes whole**, as before.

### Violet (#236, 0.0.350)

- **One window for one server.** A row lists the conversations, and
  Ctrl-N and Ctrl-P go through them. A window for each channel needs a
  connection that many windows share.
- **A thread reads the connection.** The window's thread draws and
  takes the keys. The reader gives each line to it through a list with a
  lock.
- **TLS by default, at 6697.** Plain IRC is only for the servers of
  `clara.violet:*plain*`, and that list is empty. This is the scheme
  that Julio decided for Quicklisp on 2026-12-24.
- **`clara.net:connect` takes `:secure t`.** TLS was only in `fetch`.
  A program other than Violet can now have a stream of lines through
  TLS. A session of TLS has a lock, because one thread reads and another
  writes.
- **A stream of lines keeps its connection** when bytes come that the
  window has no room for. The other machine sends them again. A fetch
  ends the connection there, as before: this is how it finds a file that
  is too long.
- **A connection that ends without the close of TLS is an error** for
  READ-LINE. The last lines can be missing.
- **No SASL, no server password, no answer to CTCP.** Each is an issue
  (#688, #689, #690).
- **A line that is not UTF-8 is not shown.** Violet says that it came.

### The rewrites (#479 to #483)

- **The manual in one pull request (#479)**: the first alternative of
  the issue. A reader then has one voice in the whole manual.
- **The manual's rules are those of the rule "Writing"**, with these
  limits: 25 words in a sentence, no semicolon, no contraction.
- **The community files keep their facts (#480).**
- **A title names the change (#481).** A section of DESIGN.md that has
  the old name of an entry keeps its name.
- **The system's messages (#482): the second alternative.** A change
  rewrites the messages of the area that it touches. All messages in one
  version change each session and each transcript at one time.
- **The three large documents (#483): the third alternative.** Shorten
  first, then rewrite the part that stays. A rewrite of 2.3 MB of text
  that nobody reads to its end costs more and helps less. The work is
  not in this pull request: #694, #695 and #696 have it.

### What I left

- **Violet** (#688 to #693): SASL, a server password, an answer to
  CTCP, a cursor that moves in the line that you type, a line that is
  not UTF-8, more than one server.
- **The empty row in a window** after Enter at a full row (#684, from
  #322).
- **Bars in a print base other than 10** that SBCL does not write
  (#686), and the bars of SBCL for characters above U+00FF (#685).
- **The rest of the cost of FORCE-OUTPUT** (#687): about 0.3 ms for each
  call, and a stream of `:io`.
- **The collector during a long sum (#672).**
- **The three large documents (#483)**: #694, #695 and #696, one for
  each document.
- **Not tried**: Violet against a real IRC network, the flow of
  Quicklisp against its hosts after 0.0.349, the pause of UTM, a Mac
  that sleeps, a real machine.

### How I verified it

- **`make test`** passes with 25 boots in 1,281 s.
- **The host tests** have 147,617 checks with SBCL 2.6.10. They
  had 146,891.
- **The transcripts** have 27 more entries. A kernel and SBCL
  answer the entries of tools/language.txt the same.
- **The ANSI suite** passes 21,931 of 21,953 tests in the container: 0
  tests pass that did not, and 0 no longer pass.
- **Planted errors**: 54, one at a time. The checks find 53. The one
  that they do not find is the request to the sound card without its
  cleanup (#448): no test stops a thread there. The first run found 46
  of 53. One error was in code that main has, and it left the list. Five
  showed a gap in a new check, and each gap has a check now: the LOAD
  that reads its forms in Lisp, a class in the entry of SUBTYPEP, the
  prompt of the debugger, the count of the times that a stream adds to
  its file, and the moment of the new keys of TLS. Two errors came into
  the list for checks that I added later. One is a stream of text that
  writes its file whole. The other is one wait that ends an escape
  sequence.
- **The sanitizers**: `make sanitize` and the two boots with
  `SANITIZE=undefined` pass on the Mac.
- **Julio's disks**: The build ran as a system that the machine takes at
  once, on fresh copies of his two disks (taken on 2026-12-24). His 13
  `.lisp` files load from `/`, `/home/` and `2:/`. A file of 50,000
  bytes grows through 101 calls of FORCE-OUTPUT on each volume. It has
  the same bytes as a file that its stream writes one time. 6,401
  records with a FORCE-OUTPUT after each take 5.2 s on `2:/`, and the
  file has each record. `fsck_msdos` finds nothing to change on the two
  volumes.
- **The network boot** has an IRC server of its own (tools/serve.py). A
  machine reads 8,000 lines through TLS and runs Violet against it.
- **The clock**: a session stops each machine for 3 seconds
  (`^P seconds`) and compares its time with the time of the Mac. With
  the driver switched off, the boot fails.
- **The manual**: a script compared each of the 18 pieces with its
  original. The 240 kept blocks are the same bytes. Six agents compared
  the facts of each piece with the original and corrected 46 places.
  `make site` passes, and a kernel answers the transcripts as before.

## Conventions

- C: lower_snake_case for functions and files. Kernel-wide symbols carry
  their subsystem as a prefix: `kprintf`, `fb_fill`, `arch_halt`. The Lisp
  runtime's C code is prefixed `lisp_` and lives in kernel/lisp/; a Lisp
  value in C has the type `lisp`.
- Lisp: sources live under lisp/, one package per subsystem, named
  `clara.<subsystem>`. Each file loads under SBCL; host-only shims live in
  lisp/host/ and are never loaded on ClaraOS. The exception is
  lisp/boot.lisp, the part of Common Lisp itself that is written in Lisp:
  SBCL has all of it already, and never loads it. The substrate's own
  packages are CLARA and CLARA.UNSAFE.
- Comments say why, or what the hardware requires. The code says what.
- One C struct per hardware or firmware table, laid out as the specification
  says, with a comment on any padding or reserved slot that matters.
- Numbers from specifications cite the document when they are not obvious.
- A physical address is a `uint64_t`, and `phys_ptr()` makes a pointer of
  one. Memory is handed out in 4 KiB page frames on both architectures
  (kernel/pmm.c).
- No early abstraction: write it for one architecture, make it work on the
  second, then extract the shared interface.
- Third-party material is vendored unmodified with its license beside it
  (fonts/), and a generated file names its generator in its first line.
