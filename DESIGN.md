# ClaraOS design

ClaraOS is a system small enough for one person to hold in their head. It runs on the two machines at hand:
Apple silicon (AArch64, virtualized in UTM) and x86_64 (emulated in UTM). It reads well from top to bottom. It
is not a Unix and not POSIX, and it does not aim to run existing software.

This file says how ClaraOS is built today. It has one section for each part of the system, and each section
has the decisions that hold now.

- When a decision changes, change its bullet here. Do not keep the old decision beside the new one.
- [docs/design/](docs/design/) has the sections by date that each pull request wrote until 0.0.350. They are
  history. You do not need them to understand the system.
- [docs/rules/](docs/rules/) has the rules for work on each part.
- [ROADMAP.md](ROADMAP.md) lists the finished work, and [docs/roadmap/](docs/roadmap/) has what each piece
  of work measured and checked.
- The [user manual](https://claraos.org/manual.html) says how to use the system.

## The parts

| Part | What belongs to it |
|---|---|
| [The substrate](#the-substrate) | The C kernel: the UEFI handoff, the build, physical and virtual memory, exceptions, interrupts, timers, the clock of the machine, threads and locks in C, power, panics |
| [Objects and the heap](#objects-and-the-heap) | Tagged objects, object layouts, the heap, the collector, a full heap, images of the heap (save and restore) |
| [The evaluator and the compiler](#the-evaluator-and-the-compiler) | The evaluator, special forms, safe points, the compiler, the virtual machine, code for the processor, environments, macros, declarations, the self-test |
| [The reader and the printer](#the-reader-and-the-printer) | The reader, readtables, macro characters, the printer and its variables, the pretty printer, FORMAT |
| [Data](#data) | Lists, sequences, strings, characters, arrays, bit vectors, hash tables, symbols, Lisp packages (DEFPACKAGE, IMPORT), LOOP |
| [Numbers](#numbers) | Fixnums, integers of any length, ratios, floats, complex numbers, random numbers, rounding, the math functions |
| [Objects, types and conditions](#objects-types-and-conditions) | CLOS (classes, generic functions, methods, method combinations, metaclasses), structures, types and SUBTYPEP, conditions, handlers, restarts, the debugger, TRACE |
| [Streams and files](#streams-and-files) | Streams, file streams, pathnames, FAT volumes, disks, LOAD, COMPILE-FILE, system construction, time functions, the work kept as text in /home |
| [Devices](#devices) | PCI, virtio devices, USB controllers, hubs and devices, keyboards and pointers, sound cards |
| [The network](#the-network) | The card, IP, IPv6, TCP, a machine that listens, name look-up, TLS, certificates, HTTP and HTTPS fetches |
| [The world and the system](#the-world-and-the-system) | The world, saved images of the world, upgrades, a world made again, shutting down, releases at claraos.org, Parker and its packages, ASDF, Quicklisp |
| [Drawing and fonts](#drawing-and-fonts) | Surfaces and drawing, bitmap and outline fonts, emoji |
| [Windows](#windows) | The window manager, the bar and its clock, the menu, windows of text (the terminal), the REPL window, the cursor of a line, the history, highlighting and the clipboard, parentheses, Settings |
| [Applications](#applications) | Emma, Jaid, Ares, Sara, Violet, Galculator, the Console application, how an application is defined and launched |
| [Tests and CI](#tests-and-ci) | `make test`, the sessions of tools/boottest.sh, the host tests, the sanitizers, the ANSI test suite, planted errors, CI workflows and their limits, timings, QEMU |
| [The website and the documents](#the-website-and-the-documents) | site/build.py, the manual, the milestones page, the published releases, README and the community files, how the documents are written |

## The substrate

The substrate is the C kernel of ClaraOS. It starts from UEFI and owns the processor, memory, exceptions,
interrupts, timers, the clock, threads, locks, power and panics. It lives in kernel/, with the code of each
architecture in kernel/arch/<arch>/ and the C code of the Lisp runtime in kernel/lisp/.

### One machine, one address space

- The substrate is the C kernel: CPU, memory, threads, scheduler, exceptions, interrupts, timers, low device
  access, and the Lisp runtime.
- The substrate has no policy and no personality.
- Lisp runs in supervisor mode in one address space with one heap. There is no user mode, no system calls, no
  IPC.
- Protection comes from the language: Lisp cannot forge a pointer. The unsafe primitives live in one package
  for drivers.
- Packages and threads isolate applications. An application error is a condition for the window manager.
- A bug in the substrate or a driver takes the whole machine down.
- A Lisp thread is a kernel thread with a Lisp-visible dynamic-binding stack.

### Boot, build and firmware

- The system is UEFI only. The kernel is the EFI application (`efi_main` in kernel/boot.c).
- clang and lld target `*-unknown-windows` to make PE/COFF images.
- Arch code lives under kernel/arch/<arch>/ behind the `arch_*` functions in kernel/kernel.h.
- The code is C11, freestanding, no libc, `-Wall -Wextra -Werror`.
- The targets are LLP64, so the kernel uses the stdint types and never `long`.
- ACPI describes the hardware on both architectures, PCIe finds devices, virtio drives them.
- The kernels are built with `-mgeneral-regs-only`. No interrupt handler or thread switch saves the
  floating-point registers.

### Physical and virtual memory

- Memory goes out in 4 KiB page frames on both architectures (kernel/pmm.c).
- One set of page tables, in 4 KiB pages (kernel/vm.c). RAM is mapped at its own address.
- `phys_ptr()` is the one place of the cast from a physical address.
- Device registers are mapped one by one at their own addresses. Unmapped memory faults.
- The first megabyte is never mapped, so a null pointer faults.
- The kernel image stays where the firmware loaded it. Code and constants are read-only, data not executable.
- `VM_HEAP_BASE`: 64 TiB from 64 TiB, reserved for the Lisp heap, the same on every machine and boot.
- `VM_CODE_BASE`: 1 GiB from 32 TiB for processor code that Lisp makes. It is outside the heap, mapped to run
  and never written.
- The one writer of that code uses the RAM addresses of its page frames, so no address is both writable and
  executable.
- On AArch64 `arch_code_written` makes the processor forget stale memory after a write of code.
- `clara.unsafe:memory-64` reads and writes all 64 bits. An address, a count and a port stay fixnums.

### Page tables

- The heap takes one page frame at a time. `vm_map` takes a frame for a table from the same allocator after
  each 512 of them.
- `drop_tables` (kernel/vm.c) frees a table with no entries. `vm_unmap` calls it for each page.
- `drop_tables` goes up from the lowest table, stops at the first table with an entry, and does not free the
  root.
- INVLPG and TLBI VAAE1 make the processor forget the tables with the page.
- The heap's refusal says "the heap is too full for an image of it". The allocator's refusal keeps its
  message.

### Exceptions

- The kernel installs its exception vectors first. Boot-services memory then joins the free frames and is
  overwritten.
- An unprovoked fault halts the machine with a report in words, the place in the image and every register.
- The kernel recovers only from the self-test probes, one fault of each kind at every boot.
- On AArch64 the kernel runs on SP_EL0, and exceptions take SP_EL1, a dedicated stack.
- entry.S saves every register in a frame for C. The interrupted code resumes with what C leaves in the frame.

### Interrupts and ticks

- An interrupt handler runs with interrupts off, and never allocates, maps or waits.
- The MADT of ACPI names the interrupt controller: local APIC and I/O APICs, or the GIC (versions 2 and 3).
- Time is a count of ticks, `TIMER_HZ` a second, from the local APIC timer or the AArch64 generic timer.
- An interrupt handler signals the event of its source. An unwaited interrupt is not counted twice.

### Threads and the scheduler

- A thread is a stack and its saved registers (kernel/thread.c).
- Threads change only on the way out of an exception. A thread that waits raises an exception of its own.
- One processor: with interrupts off, the running thread is alone, and only then is scheduler state touched.
- Ready threads take turns in order. A turn ends at the next tick when another thread waits. No priorities.
- Every thread but the first has a fixed stack with an unmapped guard page under it.
- A safe point is a place where everything that a thread holds can be found.
- `thread_stop_the_world` returns when every other thread is at a safe point. Only its test calls it.

### Locks, waits and events

- `thread_wait` and `thread_wake` are the one wait mechanism. A wake before the wait is remembered.
- Locks, events, `join-thread` and `sleep` are built on it. A thread that waits gives the runtime up first.
- A lock queues its waiters in order. An interrupt handler takes no lock.
- A lock is never held across a sleep, a join or a safe point.
- A thread counts its locks. To sleep, join or come to a safe point with a lock is a panic.

### A turn for the other threads in a long sum

- `lisp_break_point` (kernel/lisp/eval.c) calls `lisp_thread_turn` (kernel/lisp/thread.c) one time for each
  row of a long loop.
- When a tick went by and a thread waits, that thread gets the runtime.
- A thread that makes much goes on until it made two times the bytes for a collection. Then `attend` gives the
  turn up (`lisp_thread_pass`) until the sum is back.
- The collector sets the quantity for a collection to half of the room at most. Thus two times that is room
  that the last collection saw.
- A request for a collection during a sum holds no thread. The function gets the collection after the sum and
  goes on.
- The numbers of a division for DIVISION-BY-ZERO are one variable for all threads (`g_division`).
  `lisp_break_point` keeps them across the turn.
- The printer and the reader keep their state on the stack of C.
- A boot that collects at each safe point does not let the other threads run in a sum.

### The clock of the machine

- A driver reads the clock device of the machine. The ticks count only between two reads of it.
- The kernel does not call the firmware's GetTime while the system runs. It maps the firmware memory as data.
- The reason: the code of the firmware would run with the rights of the kernel.
- The time does not come from the network. A machine without a network has a clock too.
- The firmware's time at the start stays the time. The driver counts the seconds from then on.
- The difference between the two goes to the nearest quarter of an hour. Thus a time zone of the firmware
  stays, and the seconds of the handoff go.
- The firmware of QEMU gives no time zone, so the time under QEMU is Greenwich time.
- A machine whose firmware gave no time has no time. The count of the device alone is not a time.
- The driver reads the device one time a second at most, when a program asks the time.
- On x86_64 a read is about twenty port reads with interrupts off.

### MACHINE-VERSION and the site, since #617

- MACHINE-VERSION reads the processor's own name through `arch_processor`. On x86_64 it reads CPUID's brand
  string, leaves 80000002h to 80000004h. On AArch64 it reads MIDR_EL1's maker and part, through a small
  table of the names it knows.
- A maker or a part that the table does not know gives its number in words, such as `processor 0x4e` or
  `part 0x999`.
- A processor with no CPUID brand string gives 0, and MACHINE-VERSION answers NIL, as the standard allows.
- MACHINE-INSTANCE, SHORT-SITE-NAME and LONG-SITE-NAME read the CLARA variables `*MACHINE-INSTANCE*`,
  `*SHORT-SITE-NAME*` and `*LONG-SITE-NAME*`. Each answers NIL until the owner types it into Settings, which
  keeps it on the disk.

### Power off, restart and the power button

- The three functions follow ACPI's table of fixed hardware.
- On AArch64 they use PSCI, by the instruction that the table names.
- On x86_64 they write S5 to the PM1 control register and use the reset register, else the keyboard
  controller's reset line.
- The kernel does not call ResetSystem. Only the kernel image and Lisp-made code may run, and firmware code
  would need new mappings.
- OVMF reads a page frame at 0x812000 that an IGVM loader leaves. Some EDK2 releases do not reserve it, and
  heap words there hang a restart.
- On x86_64 that frame never leaves the allocator and is cleared (kernel/pmm.c, `arch_kept_frame`). It costs 4
  KiB.
- The kernel does not clear all memory before a restart.
- The type of the "off" sleep state and the generic event device registers are only in the DSDT, which is AML
  bytecode.
- There is no AML interpreter. kernel/acpi.c searches the table for the name and constant bytes.
- A firmware that writes them another way is not understood. The boot report says that the machine has no off
  or no button.
- A thread polls the power button four times a second, a read of one register. Its interrupt line number is
  only in the DSDT's bytecode.

### The trial of a new system in the handoff

- The upgrade writes "try" and the name into `\clara\next`. The old kernel's handoff writes "tried" and starts
  the new kernel.
- At its prompt the new system installs its kernels, removes the line, then the old directory. Otherwise the
  old system goes on.
- The handoff writes `\clara\starts` with the count of starts in a row that did not reach a prompt. The world
  deletes it.
- A start that finds the file skips the saved world.
- The same file holds a number unique to the start. The volume with that number is the system's own.

### Cryptographic arithmetic in C

- kernel/sha256.c, hmac.c, aes.c, ed25519.c, bignum.c and ecdsa.c do the arithmetic, P-256 and P-384 included.
- Each is a CLARA.UNSAFE function on bytes of memory, held against its standard's examples at every boot.
- kernel/ed25519.c (`clara.unsafe:ed25519`) checks Ed25519 with SHA-512 alone.
- Its examples are those of RFC 8032.

### The console

- A ring of 64 KiB in kernel/console.c gets each byte that goes to the console.
- Text from before the Lisp world, such as the report of the boot, is thus in the ring.
- lisp/console.lisp sends its text to the serial port itself, and tells the ring with
  `clara.unsafe:note-console`.
- `clara.unsafe:console-noted` gives the text from a position on, 1,024 bytes at most and whole characters.
- No thread waits in the kernel for the console.
- `put_num` in kernel/console.c keeps only the digits of a `kprintf` field in its buffer, twenty at most.
- The sign and the fill go to the console a character at a time: zeroes after the sign, spaces before it.

### Conventions of the code

- C uses lower_snake_case for functions and files.
- Kernel-wide symbols carry their subsystem as a prefix: `kprintf`, `fbcon_putc`, `arch_halt`.
- The C code of the Lisp runtime has the prefix `lisp_` and lives in kernel/lisp/.
- A Lisp value in C has the type `lisp`.
- Comments say why, or what the hardware requires. The code says what.
- One C struct for each hardware or firmware table, laid out as the specification says.
- A comment marks padding or a reserved slot that matters.
- Numbers from specifications cite the document when they are not obvious.
- A physical address is a `uint64_t`, and `phys_ptr()` makes a pointer of one.
- No early abstraction: write for one architecture, make it work on the second, then extract the shared
  interface.
- Third-party material is vendored unmodified with its license beside it (fonts/).
- A generated file names its generator in its first line.

## Objects and the heap

A Lisp value is one tagged word, and each other object is in the heap behind a header word. The collector is a
precise, non-moving mark-sweep, and an image is the heap saved to a file. The part is in kernel/lisp/lisp.h,
kernel/lisp/heap.c and kernel/lisp/image.c.

### Values and objects

- A Lisp value is one 64-bit word with tag bits (kernel/lisp/lisp.h). A clear lowest bit is a 63-bit fixnum.
- The lowest three bits tell a cons, a symbol, another heap object, and an immediate.
- An immediate is a character, a marker, or a single float.
- Every heap object begins with a header word: type, a collector byte, a length. A cons is three words.
- Reason: anything that knows the header can walk the heap, as the sweep, an image and a census do.
- `lisp_roots` holds what the substrate keeps in the world, for the collector and for an image.

### Object types in the heap

- The collector reads object lengths from a table (`g_extent`, kernel/lisp/heap.c).
- RATIO is the sixteenth type.
- Reason: a switch over the types becomes a jump table, which QEMU's emulator runs slowly.
- A complex number is an object in the heap, `LISP_COMPLEX` (kernel/lisp/lisp.h).
- It holds a real part and an imaginary part: two rationals, two single floats or two double floats.
- The complex type is a row of the table `g_extent`, so the collector has no jump for it.
- A `LISP_NATIVE` object in the heap stands for each piece of code.
- When the sweep frees a `LISP_NATIVE` object, the piece of code is freed and filled.
- `struct lisp_function` (kernel/lisp/lisp.h) has an eight-byte word for a structure.

### The collector

- The collector marks and sweeps from `lisp_roots` and the evaluator stacks (kernel/lisp/heap.c).
- It is precise: every word after a header is a value, except in a string, a double float and a bignum.
- It does not move objects.
- The collector runs while no other Lisp thread runs.
- The collector runs only at safe points, so C code keeps objects in local variables between them.
- It runs at a safe point when allocation since the last collection equals the memory then in use.
- When a collection leaves less than a sixteenth of memory, the safe point signals STORAGE-CONDITION.
- To run out of memory for good is a panic.
- `(cl::%heap-room)` asks whether an object of one mebibyte would still fit, with half that sixteenth of
  memory left over (`lisp_heap_room`). A caller that would otherwise grow without bound asks it before it
  grows further, instead of running the heap full (issue #144).
- The collector's self-test fills the heap's free blocks with a held list before it counts.
- Reason: free blocks from the reader's self-test let two freed objects merge into a block that nothing asks
  for.

### Free blocks

- Free memory stays as free blocks with headers. The heap gives back the page frames past its last object.
- Freed memory holds the address of nothing. The allocator refuses a free block that something wrote to.
- The walk of the heap puts each free block at the end of its list (`free_run`).
- So the short free blocks have the lowest address first.
- A new object longer than each hole goes to the end of the heap. So a long heap with short holes stays long.
- `take` cuts an object from the first long free block and puts the remainder at the front of the list.
- `lisp_give_back` frees one object that a function in C made and that nobody else saw.
- The last object of the heap moves the end of the heap back. A different object goes to the list of free
  blocks.
- When the object comes back, it and the remainder become one block again.

### A collection after a full heap

- `lisp_exit_over` (kernel/lisp/eval.c) calls `lisp_collect` for a STORAGE-CONDITION where the exit ends.
- `lisp_exit_over` has three callers: `sf_handler_case`, `top_level`, and the machine where a record of a
  handler takes the exit (kernel/lisp/vm.c).
- Each caller has the condition on the value stack or in the values of the form.
- The collection does not occur when the kernel makes the condition.
- Reason: the exit comes to safe points of its own in UNWIND-PROTECT cleanups.
- The collection does not wait for the next safe point.
- Reason: a constant clause or compiled code that calls only C functions comes to none.
- The collection occurs for each STORAGE-CONDITION, also an object the heap refused and a full stack.

### A collection between two forms

- The REPL and the debugger call `%collect-between` after they print the values of a form.
- `%collect-between` collects when the forms made a quarter of the bytes that the last collection left in use.
- `g_made` counts all that the forms made, also the bytes before a collection in the middle of a form.
- A quarter, not a half: with a half, a form of 16 MiB in a heap of 40 MiB leaves its garbage for the next
  form.
- The first thread collects one time at the end of a start, before the REPL reads the first form
  (`lisp_main`).
- Reason: the start drops objects, and in a saved world the fonts let go of the glyphs that came with it.
- Until a collection, that memory is in no list of free blocks, so the first program makes its objects at
  the end of the heap.
- An object that stays there keeps the heap that long, and the next saved world is that much larger.

### The collector during a long sum

- A sum away in another thread holds objects in variables of C, so `lisp_heap_hold` tells the heap, and
  `lisp_collect` does nothing until the sum has the runtime again.
- The long product and the long division put their integers and their result on the value stack, so a
  collection in the running thread, after a Ctrl-C calls Lisp, is safe (issue #742). No object moves, so the
  pieces that the sum reads stay where they are.
- During a long sum in another thread `(cl::%collect)` frees nothing.

### Images

- An image is the heap word for word, as far as its last object.
- It holds `lisp_roots` and a few words of description (kernel/lisp/image.c).
- A C function with no safe point copies the heap into page frames. `clara:save-image` writes them to a file.
- `clara:save-image` runs the thunks of `%before-save` before it copies the heap (issue #767). A later
  file hands it a thunk there to do first. `lisp/type.lisp` hands it `shed`, so the fonts let their
  glyphs go before the collection. The file of the world then carries no memory that the next start
  would drop anyway.
- The file is `/clara/clara.image` on the boot volume.
- A C function is in the heap as its table place, found again by its name.
- A saved world holds its code after the heap, so the order of those words is part of the image.
- The image format is `FORMAT` 17 (kernel/lisp/image.c): code for the processor asks the kernel where a call
  ends (`leaving`). Code names its variables (`LISP_CODE_VARIABLES`).
- A world of another format, as 16 or 15, is refused with the message that it has objects that are not laid
  out as here. The system makes the world from its files.
- The names of the variables make the heap in use at a first prompt 179 KiB larger: 5,531 KiB against 5,352
  KiB without them.
- Without `shared-names` and the GENSYM rule they cost 429 KiB, and 500 collections took 8.7% longer.
- `shared-names` shares only the vectors whose names all belong to COMMON-LISP (issue #739). A cache of the
  other packages that DELETE-PACKAGE cannot delete (KEYWORD, COMMON-LISP-USER, CLARA, CLARA.UNSAFE) stays
  inside the compiler and keeps no symbol of a gone package, but it gives back nothing: the heap in use at a
  first prompt was 5,689 KiB both ways. The 9 KiB that the share of every package would give back is in the
  names of deletable packages, which a cache keeps alive after they are gone. So the names stay as they are.
- A saved world can hold floats, bignums, ratios and complex numbers, and the shadowing list of each package.
- Only the system that saved a world starts it.
- A world that an older kernel saved is made anew from the files.

## The evaluator and the compiler

The evaluator walks Lisp forms in C, and a compiler in Lisp makes code for a virtual machine of the substrate.
A translator then makes code for the processor of that code. The parts are in kernel/lisp/eval.c,
kernel/lisp/vm.c, lisp/compiler.lisp, lisp/native.lisp, lisp/arm64.lisp and lisp/x86-64.lisp, with the macros
in lisp/boot.lisp and the self-test in kernel/lisp/lisp.c.

### The language and how it runs

- The Lisp is a subset of Common Lisp. Every Lisp file in the repository also loads under SBCL on the host.
- An interpreter in C evaluates Lisp. It stays as the bootstrap and the fallback.
- A compiler in Lisp makes code for a small machine of the substrate.
- EVAL and LOAD hand each form to the compiler once it exists (`lisp_eval_form`, eval.c,
  CLARA.COMPILER:EVALUATE).
- The evaluator runs boot.lisp and compiler.lisp at a start from the files, the substrate's forms
  (`lisp_evaluate`), and the self-test.
- A second load of compiler.lisp replaces each definition with a compiled one. Then boot.lisp loads again,
  compiled. So the two files must bear a second load.
- Whatever the compiler makes is translated into code for the processor before it runs.
- After the world loads, a function or macro that the evaluator must walk causes a panic.
- After the world loads, a compiled function that the processor does not run causes a panic.
- A kernel compiles what is typed, and the compiler expands every macro call before the form runs.

### The evaluator

- The interpreter walks the lists of the reader (kernel/lisp/eval.c). The special forms are a table in C.
- A function object has five kinds: C function, special operator, closure, macro, compiled function.
  C kinds hold a table place.
- An environment of the evaluator is a heap chain of vector frames. A closure keeps its chain.
- A special variable has its value in the symbol. A binding saves the old value on a stack of bindings.
- A non-local exit sets a mark and returns through every C frame. There is no setjmp.
- A form can give several values. C returns the first, and one place holds the count and the rest.
- The value stack holds all that the evaluator holds. A C variable holds an object only between two evaluator
  calls.
- A macro call is expanded once, and the expansion replaces the call in its parent list. EVAL copies its
  form.
- When two threads expand one call, the first to finish places its expansion, and the other uses it.
- Well before the guard page, the evaluator stops with the error "the stack is full".
- An unhandled error prints at the top level, for example `error: CAR wants a list, and 5 is not one`.
- The evaluator refuses what it does not know, for example a `declare` where a form must be.
- C has the special forms and the primitives. lisp/boot.lisp has the macros, list functions, SETF, DEFSTRUCT,
  DEFPACKAGE.
- The kernel loads boot.lisp first, and stops if it cannot. A name that begins with % stays internal.
- The evaluator's calls are not in the chain of calls, because loaded and typed code is compiled.

### Lisp threads and the runtime

- A Lisp thread is a substrate thread with a megabyte of stack and its own two stacks (kernel/lisp/thread.c).
- One Lisp thread at a time has the runtime, from one safe point to the next. No runtime C code takes a lock.
- The sum, the copy and the fill of memory work in pieces, and come to a safe point when a thread waits
  (kernel/lisp/unsafe.c).
- A thread that makes way undoes its bindings, and does them again when it comes back.
- A finished thread keeps its result in the Lisp object. Nobody has to join it.
- A stop request takes effect at the next safe point or wait, through every UNWIND-PROTECT, and no handler
  sees it.
- A thread is never stopped inside an UNWIND-PROTECT cleanup, so a lock does not stay taken.
- CLARA has threads, locks and events under Bordeaux Threads names, a way to make a stream, and the Ctrl-C
  condition.
- CLARA.UNSAFE (unsafe.c) has memory by address, I/O ports, page frames, interrupt events, and firmware data
  on screen and serial port.
- CLARA.UNSAFE is the one place where Lisp can make a pointer of an integer.

### Safe points

- The evaluator comes to a safe point at every call and every GO.
- In compiled code a safe point is at a call of a Lisp function and at a backward jump. A C function call has
  none.
- A safe point is a look at a word (`lisp_attention`, `safe_point` in eval.h).
- The allocator, thread stops and interrupts, Ctrl-C and every interrupt set the word.
- The call behind the word, `attend` (kernel/lisp/eval.c), clears the word first, and sets it again for what
  is still open.
- `attend` sets the word again on its returns for a keyboard interrupt or a stop, while
  `lisp_collecting_every` (kernel/lisp/heap.c) holds.
- `lisp_break_point` (kernel/lisp/eval.c) is the part of a safe point that a sum can come to.
- At a break point the thread stops or is interrupted, and another thread can run, but no collection runs on
  its own.
- The long product, the long division, the reader and the printer root their objects on the value stack
  and pass ASK 1, so Ctrl-C there calls Lisp and the debugger offers CONTINUE (issues #742, #753). A
  thread that waits in `attend` for another thread's long sum passes ASK 1 too, because it is at a safe
  point and holds everything on the value stack (issue #753).
- `lisp_thread_told` (kernel/lisp/thread.c) is that part of `lisp_thread_safe_point`, taken out.

### The compiler and its machine

- The compiler makes code for a machine of the substrate (lisp/compiler.lisp, kernel/lisp/vm.c), one for both
  architectures.
- Compiled code is data in the heap. The collector stays precise, and an image holds no kernel address.
- The machine's stack is the evaluator's value stack. A call is the function, its locals and its pushes, in
  one stretch.
- An instruction is a fixnum: the operation in its lowest eight bits and two operands above them.
- The first pass expands macros and resolves each name to its variable, block or tag. It notes what inner
  functions use.
- The second pass writes the instructions.
- A variable is a numbered slot of its call. An inner function gets the value if it is never set, else a
  shared cell.
- The code of a function has 14 items. The last, `LISP_CODE_VARIABLES`, names the variables by their places.
- It is NIL, or a vector with an item for each local variable, then for each closed-over value
  (`variable-names`).
- An item is the name, `(name)` for a variable in a cell, `(name . T)` for a variable that an inner function
  copies, or NIL for a place with no name.
- A variable that an inner function uses and nobody sets (`var-captured` and not `var-assigned`) is such a
  copy.
- A place with no name is the tag of a block, the word of the call, or a function of FLET or LABELS.
- A variable whose name is in no package, as a GENSYM of a macro, has no name there. In a cell it is `(NIL)`,
  so that the backtrace still opens the cell.
- The reason: no form can name such a variable, and its symbols kept about 240 KiB of heap after the compiler.
- The vector ends at its last item that is not NIL.
- A function with no named variable gets NIL, so it costs nothing. A special variable has no name there.
- `shared-names` shares equal vectors through `*names-made*`, a cache of 512 places by SXHASH of the names.
- Only a vector whose names all belong to COMMON-LISP comes to the cache. A cache of other names keeps their
  symbols, and with them the functions and values of a package that is gone.
- `check` in vm.c takes NIL or a vector of symbols and of conses with a symbol first. `variable_at` checks
  each number against the call.
- vm.c reads an item with `name_in` and `in_cell`, never with `lisp_is_cons` alone.
- The cost of the names is the heap that they keep, because the time of a collection follows the heap in use,
  about one to one. The work of `variable-names` costs 3% at most of a compile.
- A function with `&optional` or `&key` has one slot more, right after its parameters: the word of the call.
- `arguments` in vm.c writes there what the caller passed, as a fixnum. Bits 0 to 15 count the positional
  arguments.
- Bit 16 plus j is set when keyword parameter j got an argument, for the first 45 (`PASSED_COUNT`,
  `PASSED_KEYS`).
- `check` refuses such code without room for the word: "it has more parameters than local variables".
- A function of required parameters only gets no word. `arguments` takes a short path for it at its top.
- Reason: without the path, the code of the word made every call of the machine 5% slower.
- Three million calls of `(x &optional y)` take 81.5 ms in the machine, 2% more than without the word.
- As code for the processor they take 21.5 ms, 5% more. A call of `(x)` is as fast as without the word.
- CATCH, HANDLER-CASE, UNWIND-PROTECT and a block or tagbody left from afar are records on the stack.
- A local RETURN-FROM or GO that leaves nothing undone is a jump.
- Compiled code calls compiled code without `lisp_apply`.
- Each operand must name a constant, a variable or an existing instruction. Stack use is not checked.
- Because stack use is not checked, the function that makes a function of code is in CLARA.UNSAFE.
- Twenty common C functions have an instruction each (`car` to `svref`, vm.c). Unusual arguments go to the
  function.
- A word has a bit for each of the twenty: whether its name still means the C function.
- `lisp_set_function` keeps the bits right. Rule: nothing else writes the function of a symbol.
- Compiled code adds, subtracts and compares fixnums itself, and calls the primitive for any other number.
- So kernel/lisp/vm.c and lisp/native.lisp have no code for complex numbers.
- CASE compares with EQ for symbol and integer keys. EQ is an instruction, EQL and MEMBER are calls.

### Meaning of compiled code

- A function is found by its name at every call. Nothing is inlined without a check that the name still means
  it.
- The errors are the evaluator's. A malformed form fails when the code reaches it.
- A DEFVAR counts for forms compiled after its evaluation.
- A macro defined again does not reach functions compiled before.
- `evaluate` (lisp/compiler.lisp) takes the parts of PROGN, EVAL-WHEN, LOCALLY, MACROLET and SYMBOL-MACROLET
  one at a time (`top-level-parts`).
- `evaluate-inside` keeps the wrappers (`macrolet-env`, `symbol-macrolet-env`). COMPILE-FILE has its own
  `%compile-top-level`.

### Code for the processor

- lisp/native.lisp translates the machine's instructions into AArch64 or x86-64. It does not use the tree of
  the first pass.
- The processor does variables, constants, closed-over values, the stack, jumps, calls, returns and the
  C-function instructions, without `cons` and `*`.
- Other instructions go to vm.c one at a time (`lisp_native_step`). So records, exits, bindings and errors
  are written once, in C.
- A native call keeps the machine's layout on the value stack.
- The innermost record and the count of bindings are two words after the locals, only where needed.
- No collector value is in a register across a call or backward jump. The processor stack holds only return
  addresses.
- A routine in entry.S calls native code directly when no safe point waits. The pushed arguments become the
  callee's locals.
- A function object has an `entry` word and a `structure` word, so a function is six words.
- One register holds the address of `lisp_machine`: stack top, exit, safe-point word, count of values, then
  the called functions.
- `clara.unsafe:native-layout` gives the translator the offsets, so they are written once, in C.
- The last word of `struct lisp_machine`, `leaving` (offset 328), is `lisp_native_leave`. On the way of an
  exit, the prologue at `NATIVE_LEAVE` jumps to the piece `leaving`, which asks it whether the exit ends here.
- `lisp_native_leave` gives NIL when the exit is not for this call. Else it gives the first value and sets
  `g_call` to the caller.
- The jump to `leaving` has the size of the jump that it replaces, so `NATIVE_LEAVE` stays 12 and
  `NATIVE_FAST` 20.
- A function added to vm.c goes at the end of the file, after the machine and the `lisp_native_`
  functions. The place of the code alone can make the machine 10% slower.
- lisp/native.lisp targets a made-up processor of eleven registers. lisp/arm64.lisp and lisp/x86-64.lisp
  write the real instructions.
- `clara.native:translate` translates a function. `clara.native:*translate*` is true in every world.
- The machine runs code compiled while `clara.native:*translate*` is NIL, and functions too long for a
  processor's jumps.
- `clara.native:translate-all` translates every function in the heap, the translator first, after the
  compiler has compiled itself.
- The translation looks at most one instruction ahead. A value is pushed only when the stack needs it.
- Everything is on the stack where two paths meet, at every call and wherever the collector can look.
- A comparison used only by the next jump is one compare and one jump. No T or NIL is made.
- A cons, a cell and a closure are made by a C function that the code calls directly.
- A function keeps the compiler's instructions too, for the listing and for the machine.

### The chain of calls

- Behind a compiled call's variables on the value stack lies one word: where the caller's variables lie, or 0
  (kernel/lisp/eval.h).
- The calls of a thread form a chain from `g_call` outwards.
- Code for the processor does not keep `g_call`. Every way from code into C that can call Lisp sets it
  (vm.c).
- The top level begins in no call, and panics when it ends in one.
- A function in C, such as ERROR, CAR or `+`, is no call.
- A condition from C reaches HANDLER-BIND functions before processor code leaves the call.
- A self-call of one parameter runs 16,378 deep on AArch64 as code for the processor. The compiler's
  self-call in the boot report runs 5,646 deep.
- The word of the call changes neither depth.

### Special operators

- DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER, DEFCONSTANT, LAMBDA, MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and
  HANDLER-CASE are special operators in ClaraOS.
- The standard calls them macros and permits a special operator that also has a macro definition. Each of the
  nine has one.
- `(macroexpand-1 '(lambda (x) x))` is `(FUNCTION (LAMBDA (X) X))`, as in SBCL.
- A form of the other eight expands to the same form under a second name: `(defun f ())` to
  `(common-lisp::%defun f ())`.
- The second name is a special operator of its own, a row in `specials[]` of eval.c that runs the same C
  function.
- The second name cannot share the first name's function object, because MACROEXPAND then expands
  `(%defun ...)` into itself for ever.
- lisp/compiler.lisp adds the second names to `*special-forms*` when the kernel has them. Under SBCL it adds
  none.
- MACROEXPAND-1 answers `(COMMON-LISP::%DEFUN F ()) T` for such a form. A code walker sees a name that it
  does not know.
- SPECIAL-OPERATOR-P is true of the 25 of the standard only, and not of every row of `specials[]`.
- The nine special operators here that are macros in the standard have a MACRO-FUNCTION and are false.
- PROGV and LOAD-TIME-VALUE are macros here and true by name. DECLARE is false by name.
- LOAD-TIME-VALUE expands to `(quote value)`, with the EVAL of the form at expansion.
- Walked code evaluates the LOAD-TIME-VALUE form at the first call only, because the evaluator expands a
  macro call once and keeps the expansion.
- PROGV is a macro over `%PROGV`, in C, with a closure of the body. So no special form is needed.
- PROG is a macro: `(block nil (let bindings declarations (tagbody forms)))`, with `%split-body`.
- PROG2 is `(progn first (prog1 second forms))`.
- STEP evaluates its form in an empty LET, so the form is not at the top level. SBCL does the same for code
  not compiled for its stepper.
- DECLARE is not FBOUNDP. `lisp_is_declare` (kernel/lisp/eval.c) is the check, and the evaluator keeps
  DECLARE as the name of a form it knows.
- After its type, a clause of HANDLER-CASE has a list of one variable or of none. Anything else signals a
  PROGRAM-ERROR, from the evaluator and from the compiler with the same words.

### Macros and MACRO-FUNCTION

- A macro is an object of its own kind, `LISP_MACRO`.
- Every compiled macro is a function of a form and an environment (`OP_DEFMACRO`, vm.c), of the kind
  `LISP_MACRO`.
- DEFMACRO destructures the form itself and sees the variables where the DEFMACRO stands.
- The macro's environment slot holds T to tell the two kinds of code apart.
- `expand` in eval.c calls such a macro with the form and the environment where the form stands.
- A macro without T in that slot takes the whole form alone. Older saved worlds hold such expanders.
- For a compiled macro, MACRO-FUNCTION returns that function as it is, the same function each time.
- MACRO-FUNCTION keeps no closure on the symbol's property list. The self-test world must hold no closures
  that the evaluator walks.
- SETF of MACRO-FUNCTION stores the function itself as the macro's code.
- A macro that the evaluator walks keeps its text below its name (`walked-macro-p`). MACRO-FUNCTION makes a
  new function for it on each call.
- MACROLET macros are compiled when the compiler reaches the form. They run at compile time, when the
  variables around them have no values.
- A compiled MACROLET macro sees outer MACROLETs and symbol macros only, and no variable. A walked one sees
  variables and functions too.

### Environments

- A macro asks with `&environment name`. MACROEXPAND-1, MACROEXPAND and MACRO-FUNCTION take an environment
  last.
- An environment is a structure of two lists, functions and variables, in the compiler's shape
  (kernel/lisp/eval.c, `lisp_make_environment`).
- `(name :MACRO . function)` is a MACROLET macro. `(name :SYMBOL-MACRO . form)` is a symbol macro. Other
  entries are functions or variables.
- The first entry with a name is the one in sight.
- The evaluator makes one (`lisp_environment`) for a parameter after `&environment`, for a macro that the
  compiler made, and for a call of a hook other than FUNCALL.
- The compiler hands its two lists with every macro that it expands (`environment`, lisp/compiler.lisp).
- `expand` puts the environment under the arguments of an evaluated macro, and `bind` reads it there.
- An environment knows only macros, symbol macros and what hides them. It prints as `#<ENVIRONMENT {...}>`.
- CONSTANTP, TYPEP, SUBTYPEP, FIND-CLASS and UPGRADED-ARRAY-ELEMENT-TYPE take one and ignore it.
- The `&environment` parameter is bound first, wherever it stands (`bind`, eval.c, `destructure-bindings`),
  as SBCL (MACROLET.38).
- `&environment` not at the top level of the lambda list, or twice, is an error at the call.
- At the top level a macro gets NIL for its environment.
- `bind` takes eight arguments, the AArch64 register count, so it works out `&whole` itself.
- RESTART-CASE asks for its environment, so it sees a local macro that comes to a call of ERROR.

### Symbol macros

- SYMBOL-MACROLET is a special form of the evaluator and a converter of the compiler. WITH-SLOTS and
  WITH-ACCESSORS use it.
- The compiler makes no code for SYMBOL-MACROLET. The evaluator keeps such names in a frame of its own kind.
- The lowest bit of the returned address says that a form was found, so frames need no extra word.
- SYMBOL-MACROLET refuses a special name with a PROGRAM-ERROR.
- A symbol has a third flag, `LISP_SYMBOL_MACRO` (kernel/lisp/lisp.h), beside special and constant.
- The form of a global symbol macro is in the property `%SYMBOL-MACRO`.
- The evaluator looks at the flag only for a name that nothing in sight binds.
- Reason: a property look-up at every such read makes every global variable pay for a feature few programs
  use.
- The property holds the form as written and a copy to work on.
- MACROEXPAND-1 gives the form as it was written.
- The evaluator keeps the expansion of a macro call in the form it evaluates, so it works on the copy.
- `%copy-form` leaves quoted data alone.
- A binding in sight wins: LET of the name makes a variable for its body, as the standard says.
- SETQ of the name is SETF of the form.
- A special variable or a constant cannot become a symbol macro. That is a PROGRAM-ERROR, as the standard
  says.
- DEFVAR, DEFPARAMETER and DEFCONSTANT refuse the name of a symbol macro.
- ClaraOS differs from SBCL: SBCL refuses DEFVAR and accepts DEFCONSTANT, which leaves a name that is both.
- The compiler asks MACROEXPAND-1 for a name that nothing in sight binds (`convert-variable` and `c-setq`,
  lisp/compiler.lisp).
- So the walked and the compiled program read the same form.

### `*MACROEXPAND-HOOK*`

- Every expansion calls the hook, not only MACROEXPAND-1.
- Reason: a program that binds the hook around COMPILE or EVAL must hear of the expansions.
- In kernel/lisp/eval.c, the evaluator calls the hook where it expands a macro call or reads or sets a name
  that stands for a form.
- `lisp_macroexpand_1` also calls the hook.
- In lisp/compiler.lisp, a macro of the world goes through MACROEXPAND-1.
- A macro of MACROLET and a compiler macro go through `expand-with`.
- A name of SYMBOL-MACROLET goes through `expand-symbol`.
- The variable holds the symbol FUNCALL to begin with, as in SBCL.
- While it holds FUNCALL or FUNCALL's function, the C code expands and pays only the look at one variable.
- A compiled macro already has a function of a form and an environment, and the hook gets that.
- A macro that the evaluator made and a special form that expands get a closure over `%expand`.
- A name that stands for a form gets a closure that gives the form.
- `%hooked-expansion` (lisp/boot.lisp) makes these closures, since a closure is easier to make there than in
  C.
- Each such closure expands without the hook, as the function that MACRO-FUNCTION gives does.
- Symbol macros go through the hook everywhere, also in the compiler.
- ClaraOS differs from SBCL: SBCL calls the hook for a symbol macro in MACROEXPAND-1 and not in its compiler.
- The hook gets NIL for a form at the top level, where SBCL gives an environment object.
- A hook that a typed form itself binds hears of none of its macro calls, because the compiler expands them
  first.
- The evaluator expands a call when it first comes to it, and a hook that is bound then hears of it.
- A hook that the evaluator walks must not use a macro that it has not expanded yet. Else the expansion calls
  the hook again, without end.
- `%hooked-expansion` binds the variable back to FUNCALL around its own COND for this reason.
- A self-test text cannot run the compiler under a hook. The walked compiler's macros reach the hook, and the
  kernel's stack is too small.

### Compiler macros

- The compiler asks for a compiler macro and uses it. It does not only keep the definition.
- Reason: everything typed is compiled, so a kept definition that nobody uses would do nothing that a program
  can see.
- `convert-cons` (lisp/compiler.lisp) asks about a call `(name ...)` after it looks for a function or macro
  of FLET, LABELS or MACROLET and a special form.
- `convert-cons` asks before it expands a macro of the world. So a compiler macro can stand before a macro as
  well as a function.
- The compiler asks about `(funcall #'name ...)` when no function in sight has the name.
- The compiler does not ask about `(funcall 'name ...)`. SBCL does, and the standard does not name it.
- The macro's function gets the call and the compiler's environment, which knows the macros around the call.
- The lambda list takes the arguments of either way to write the call (`%call-arguments`), and `&whole` takes
  the call itself.
- A macro that gives back the very form it got has declined, and the compiler compiles the call.
- A macro that gives an equal copy is asked again about the copy, without end. That is the program's mistake,
  here as in SBCL.
- The compiler macro of a `(setf name)` function is kept with the symbol of that function.
- For a call through that symbol, the macro gets `(funcall #'(setf name) new ...)`.
- The call of a compiler macro that fails becomes a form that signals the macro's condition when it runs, as
  for a failing macro (`expand`).
- ClaraOS differs from SBCL here: SBCL prints a warning and compiles the call. The compiler here has no way
  to warn while it compiles.
- DEFINE-COMPILER-MACRO and DEFINE-SETF-EXPANDER make their functions with `%expander-function`.
- `%expander-function` makes a macro's lambda list, `&whole`, `&environment`, a block and a text.
- The evaluator never asks for a compiler macro, as the standard says.
- The compiler looks up a property for every call of a function that it converts.

### Declarations

- `(declare (special name...))` makes the form's binding of the name dynamic. Without one, the name means the
  dynamic variable in the body.
- A declared name is a frame entry with the value `LISP_UNBOUND`. `lookup_variable` then goes to the symbol.
- A binding asks the body's declarations once (`special_declarations`). The LET value forms are outside the
  declaration.
- The compiler keeps `(name . :SPECIAL)`. `bind-name` gives the symbol itself, which marks a dynamic binding.
- Declarations other than SPECIAL change no binding.
- DOLIST, DOTIMES, DO and DO* put body declarations where they bind (`%split-body`, lisp/boot.lisp).
- The DOLIST and DOTIMES body is a TAGBODY only when a tag is among its forms (`%tagged`).
- DECLAIM and PROCLAIM take SPECIAL.
- A body's declarations go into the compiler's environment (`declare-inlining`), the innermost first.
- PROCLAIM keeps an INLINE or NOTINLINE mark with the function's symbol.
- A declaration in a body wins over the mark. So `(declare (inline name))` under `(declaim (notinline name))`
  asks the compiler macro, as in SBCL.
- INLINE and NOTINLINE are exported from COMMON-LISP. They mean nothing else: the compiler inlines no
  function.
- Eleven declaration names are external in COMMON-LISP.
- PROCLAIM signals a TYPE-ERROR for a declaration that is not a proper list, with the last item as its datum.
- PROCLAIM keeps the names that `declaration` gives it. A name that the system does not know gets a
  STYLE-WARNING.
- The reason: COMPILE-FILE counts a WARNING as a failure. SBCL signals a WARNING here.
- Each name warns one time: the flag `LISP_DECLARATION` (kernel/lisp/lisp.h). `declarations`
  (kernel/lisp/eval.c) calls Lisp only without it.
- A name can be a type and a declaration. The name of a type is no unknown declaration (`%type-name-p`).
- Before lisp/clos.lisp loads, nothing warns.
- The evaluator does the check of declaration names for the self-test only. In a full world the compiler does
  it.

### SETF function names

- A (SETF name) function lives in its own uninterned symbol, kept on the property list of the name.
- DEFUN, FUNCTION, FLET, LABELS, FBOUNDP, COMPILE, DISASSEMBLE, DEFGENERIC, DEFMETHOD and accessors take that
  symbol.
- Below those forms nothing knows the name. The virtual machine has no instruction for it.
- SETF calls the symbol for a place without a macro or a DEFSETF writer.
- A known symbol at expansion gives a plain call, so the FLET around the form wins. Else the look is at run
  time.
- `%setf-function` (lisp/boot.lisp) signals an UNDEFINED-FUNCTION for `(setf name)` with no function: "the
  function (SETF NAME) is not defined", as SBCL does.
- For a place that no function writes, the error names the call: "the function (SETF LENGHT) is not defined".
- A definition of a SETF writer for a place of the system is refused. SBCL refuses the same set with its
  package lock.
- The evaluator and the compiler both refuse a DEFUN of `(setf car)`.
- For a place of a program, the writer of DEFSETF comes first.
- FDEFINITION is SYMBOL-FUNCTION for a symbol, and `%function-of` for `(setf symbol)`.
- FDEFINITION gives `#<MACRO COND>` for a macro and `#<SPECIAL-OPERATOR SETQ>` for a special operator.
- The SETF of FDEFINITION is `%set-symbol-function`, which refuses a non-function and a special operator.
- `clara.native:translate` and `clara.native:translated-p` ask FDEFINITION for whatever is no function.
- `(fdefinition '(setf car))` is an UNDEFINED-FUNCTION. SBCL has such a function.

### SETF of places

- SETF expands a macro place once, with the environment, before it takes it apart (`%place`, lisp/boot.lisp).
  INCF, PUSH, POP and kin do the same.
- A name that SETF knows a writer for is not expanded. The writer wins.
- A local function or macro hides what SETF knows of its name (`%local-in`, in C), as SBCL. A FLET function
  uses `(setf name)`.
- `%setf` and `%place` (lisp/boot.lisp) each have a branch for GETF. With DEFINE-SETF-EXPANDER it becomes the
  expander.
- When the list has the indicator, `%putf` sets the next cons and gives the same list.
- Otherwise `%putf` gives a new list: the indicator, the value, then the old list, as in SBCL.
- SETF of GETF always writes the inner place, so it must be a place that SETF writes.
- SETF of GETF evaluates the inner forms, then the indicator, the default and the value, each once. Then it
  reads and writes the place.
- SETF of GETF evaluates the default but does not use it. SETF gives the new value.
- A GETF with no indicator or too many arguments is not a place.
- A GETF of FLET or LABELS is not a place, because `%known` describes the global function.
- A list that ends after an indicator gets the TYPE-ERROR of RPLACA, as in SBCL.
- VALUES, THE and APPLY have expanders with DEFINE-SETF-EXPANDER in lisp/boot.lisp.
- VALUES takes one new value for each place. A place with more stores gets NIL for its others (CLHS 5.1.2.3).
- PSETF, ROTATEF and SHIFTF bind as many variables as a place has stores (`%value-names`, `%bound`,
  `%given`).
- APPLY accepts a `#'name` whose writer is `(setf name)` or a short DEFSETF. An expander or a long DEFSETF is
  an error.
- `%psetq` makes the expansion of PSETQ. It binds a temporary variable to the new value of each pair,
  then one SETQ writes them all.
- `%psetq` uses a loop of TAGBODY, not DO, because DO expands into PSETQ.
- `%place-name-p` finds a symbol macro. PSETQ with only ordinary variables stays a form of SETQ on temporary
  variables.

### Places of a program's own

- A name can have an expander: a function of a place and an environment that gives the standard's five
  values.
- The five values are the variables for the forms inside the place, those forms, the variables for the new
  values, the form that writes and the form that reads.
- `%setf` and `%place` ask for the expander first.
- The places of the language keep their ways: `(setf (car x) v)` is `(%set-car x v)`, with no variables
  around it.
- Reason: one mechanism under all SETF forms would send every SETF of the system's own files through five
  values and a LET*.
- INCF, PUSH, ROTATEF and the others take a place apart with `%place`, which gives bindings and a form that
  reads, and write with a SETF of that form.
- For a place with an expander, that form is `(%expanded-place reader stores writer)`.
- `%expanded-place` is a macro call that expands to the reader, and a place that `%setf` writes with the
  expander's own form.
- The variables for the new values are bound around the expander's form that writes. So the modify macros
  need no change for expanders.
- DEFINE-SETF-EXPANDER makes the expander of its body with the lambda list of a macro.
- In DEFINE-SETF-EXPANDER, `&whole` is the whole place and `&environment` the environment. The body stands in
  a block of the reader's name.
- The long DEFSETF makes an expander too (`%long-setf`).
- The long DEFSETF evaluates the forms inside the place once, in order, into variables.
- The body of the long DEFSETF is a function that gets those variables and gives the form that writes.
- The lambda list of the long DEFSETF is a function's, so `&optional`, `&rest` and `&key` work as in a call.
- A keyword in the place goes to the body as it is, not in a variable, or `&key` could not take it.
- A name has an expander or a writer, never both. The last of DEFSETF's two forms or DEFINE-SETF-EXPANDER
  takes the other away.
- A function or a macro of FLET, LABELS or MACROLET hides the expander, as it hides a writer (`%known`).
- GET-SETF-EXPANSION gives a program's five values as the expander made them.
- For a place of the language, GET-SETF-EXPANSION gives the bindings of `%place`, one new variable, and
  `(setf place-with-variables new)` as the form that writes.
- For a name that only a function `(setf name)` can write, the form that writes is
  `(funcall #'(setf name) new ...)`, as the standard asks.
- DEFINE-MODIFY-MACRO is a macro over `%place`, as INCF is.
- The lambda list of DEFINE-MODIFY-MACRO takes `&optional` and `&rest`. It refuses any other lambda list
  keyword.
- A text in DEFINE-MODIFY-MACRO goes where DEFMACRO puts one.

### Calls and lambda lists

- `lisp_apply` (kernel/lisp/eval.c) signals a TYPE-ERROR for a call of an object that is no function. The
  type is `(OR FUNCTION SYMBOL)`.
- A symbol with no function is an UNDEFINED-FUNCTION.
- CALL-ARGUMENTS-LIMIT and LAMBDA-PARAMETERS-LIMIT are 4096. Nothing refuses a call above it.
- MULTIPLE-VALUES-LIMIT is 21, one more than `LISP_VALUES_MAX` in kernel/lisp/lisp.h.
- LAMBDA-LIST-KEYWORDS has the eight words of the standard.
- The evaluator, the machine (kernel/lisp/vm.c) and `check-keys` of the compiler stop at the first
  `:allow-other-keys` of the call.
- `bind_parameter` (kernel/lisp/eval.c) and `bind-pattern` of the compiler take `()` as a list with no
  parameters.
- An element that is not NIL for a `()` pattern is "too many arguments".
- `lisp_setf_symbol` and the compiler take NIL in a binding of FLET, LABELS and MACROLET.
- A definition of NIL at the top level stays refused: `(defun nil ...)` is an error of the person in most
  cases.
- A call `(nil)` looks for a local function first. With no local function, the error is that of a call of
  NIL.

### Constants, loops and quasiquote

- DEFCONSTANT compares old and new values with EQL, in the evaluator and in compiled code.
- CONSTANTP is in C, beside the other predicates, because the mark of a constant is there (`LISP_CONSTANT`).
- CONSTANTP is true for an object that is its own value, for a symbol with the mark, and for
  `(quote object)`.
- Symbols with the mark are T, NIL, a keyword and what DEFCONSTANT defined.
- CONSTANTP answers NIL for every other form, which the standard allows.
- The second argument of CONSTANTP is an environment and changes nothing: no form is constant in one place
  and not in another.
- DOTIMES passes its count once through `%TIMES`, a function in C that returns an integer and refuses
  anything else.
- A count written out as an integer does not go through `%TIMES`.
- Reason: a Lisp function there is a safe point in every loop, and an inline test adds four forms to every
  loop.
- `quasi` in kernel/lisp/eval.c and `c-quasiquote` in lisp/compiler.lisp see only a comma and a list.
- SUBSEQ of a list signals an error for a part that the list has not got, as for a vector and as in SBCL.

### Texts of definitions

- The last constant of the code of a function is `(mark . text)`, with `*text-mark*` of lisp/compiler.lisp as
  mark.
- No instruction names that constant. A function without a text pays nothing.
- lisp/boot.lisp finds the reader of the text through CLARA:PROVIDE-COMPILER.
- `defined_text` (kernel/lisp/eval.c) calls `%DEFINED-TEXT` for DEFVAR, DEFPARAMETER and DEFCONSTANT with a
  text.
- `body_text` finds the text of a DEFMACRO. The compiler finds it with `body-text` and gives it to the
  function that expands.
- Before the system loads lisp/clos.lisp, it keeps no text. `%DEFINED-TEXT` asks if `(setf documentation)` is
  there.
- A DEFMACRO with no text takes the first text away, as for DEFUN.

### The self-test

- A kernel runs the self-test texts at each boot that makes a new world, and not at a boot from an image.
- The self-test has two main tables and three small ones (kernel/lisp/lisp.c). The evaluator runs
  `evaluations` in a world with lisp/boot.lisp alone.
- Compiled code runs `evaluations` again. `compilations` waits for the compiler.
- A text that calls lisp/boot.lisp functions and asks nothing new of the evaluator goes in the compiler's
  table.
- A name of a program in a self-test text is in no package (`#1=#:name`).
- The package of the self-test is a package of the system.
- A self-test text that names a symbol in COMMON-LISP-USER stops the boot with "still the evaluator's to
  walk".
- In the boot that collects at every safe point, a text of the first table costs a collection for every
  evaluator call.
- The two passes for compiled code stop at 200 and at 50 collections a text.
- FORMAT, `%output` and `%input` tell T from NIL with `if` and not with a call of `eq`.
- WRITE-STRING tells a whole string from a part without a call.
- `stops_to_collect` makes lists for two times the heap in use, which it asks from `%ROOM`. The count grows
  with the system.
- The subsequent collection comes when the program made as much as the heap had in use.
- The texts of that check use only the names I, N and GROW, which are already in COMMON-LISP-USER. A new name
  there stays in each world.

## The reader and the printer

The reader turns text into Lisp objects, and the printer and FORMAT turn objects back into text. The reader is
in kernel/lisp/read.c and the C printer in kernel/lisp/print.c, with helpers in kernel/lisp/builtin.c.
Readtables and macro characters are in lisp/boot.lisp, FORMAT in lisp/format.lisp, and the pretty printer in
lisp/pprint.lisp.

### The base of the reader

- The reader refuses malformed UTF-8.
- The reader never reads unknown syntax as a symbol, so that a text means the same here and under SBCL.
- The reader reads text already in memory and never waits. On a partial form, the caller comes back with more
  text.
- Nesting is C recursion, so past a depth the reader refuses and the printer cuts short.
- The reader makes its arrays in C, so `#*101` and `#2A((1 2) (3 4))` read before lisp/boot.lisp loads.

### Tokens, integers and ratios

- The reader keeps a token in 255 characters of its own, and then in the heap.
- `longer` (kernel/lisp/read.c) makes a string with two times the room and copies the token. Nothing
  collects before the token becomes a symbol or a number.
- The size of the reader's record does not change. `lisp_reader_init` points the token at the room in the
  record.
- `read_long_number` (read.c) reads a long integer or a ratio into `lisp_integer_read`.
- `#x`, `#o`, `#b` and `#nR` read long integers too.
- The printer gets the digits of a bignum from `lisp_integer_put`.
- A ratio reads in the integer base, in lowest terms: `2/4` is 1/2. `1/0` is a READER-ERROR, as in SBCL
  2.6.10.
- A token of ratio form, `1/2`, is a ratio.
- `1/-2`, `1/2/3`, `1/`, `/2` and `1/2.` are symbols and print between bars.
- With `*PRINT-RADIX*` a ratio prints its base in front: `#10r1/2`.
- Digits of the base make an integer before the reader looks for a float: `1E2` is 482 in base sixteen.
- A number with a point is in base ten.

### Floats in the reader and the printer

- A number with a point or an `e` reads as a float of the kind that `*READ-DEFAULT-FLOAT-FORMAT*` names. A `d`
  or an `l` gives a double float.
- The reader and the printer ask `lisp_float_usual` (kernel/lisp/read.c). It is true for DOUBLE-FLOAT or
  LONG-FLOAT.
- A float reads to the nearest float, with one rounding at the end. Too large fails the read.
- A float keeps 768 digits, more than the 767 that the nearest double float can need.
- A nonzero digit after the 768 digits sets a mark, and the mark decides a tie.
- A float prints with the fewest digits that read back, by the algorithm of Burger and Dybvig, as SBCL does.
- From a thousandth to below ten million a float prints out in full. Otherwise it has one digit before the
  point and an exponent.
- The printer writes no letter for the kind that the variable names, and `d` or `f` for the other kind.
- So with the standard value, `(+ 0.1d0 0.2d0)` is `0.30000000000000004d0`.
- A value of the variable that is no float type counts as SINGLE-FLOAT, with no error.

### Complex numbers

- The reader takes `#C` and a list of two real numbers. Anything else after `#C` fails the read.
- Where `#+`, `#-` or `*READ-SUPPRESS*` leaves a `#C` out, the reader reads past it.
- `#C(1 0)` reads as 1.
- `#2C(1 2)` is refused, as any number between `#` and a letter that takes none. SBCL reads it as `#C(1 2)`.
- The printer writes `#C(real imaginary)`, each part as it is written alone: with `*PRINT-RADIX*`,
  `#C(1. 2.)`.

### Characters

- `lisp_graphic_names` (kernel/lisp/read.c) is a table of the Unicode names of the codes 33 to 126, with `_`
  for each space.
- CHAR-NAME reads the table. NAME-CHAR and `#\` find a name in it with no regard to the case of the letters.
- The names are in the kernel and not in the tool of the suite, because ClaraOS must read a text such as
  `#\LATIN_SMALL_LETTER_A` that SBCL prints.
- A character of a different script gets no name. The table is for the standard characters only.
- `print_character` (kernel/lisp/print.c) writes the space as `#\ `, because it is a graphic character (CLHS
  22.1.3.2). SBCL writes the same.
- The reader accepts `#\Space` and `#\ `. CHAR-NAME gives "Space".
- ClaraOS writes `#\3` where SBCL writes `#\DIGIT_THREE`.

### Arrays and bit vectors

- `#*1011` reads as a vector of bits and prints that way. `#6*10` has six bits, and the last one fills it.
- `#nA` reads an array of n dimensions, up to seven. Each row is a sequence, a list or a vector.
- For `#1A`, the reader copies the elements up to the fill pointer into a simple vector.
- `#0A5` is the array of no dimension that holds 5.
- The first row at each level gives the length of its dimension. A row of another length is refused.
- The type of the header is the value of %ARRAY. Whichever of C and lisp/boot.lisp comes first makes that
  list.
- A string with a fill pointer is written as a string, as far as the fill pointer goes.
- An array of another shape is written as `#2A((1 2) (3 4))`. Its rows are lists whatever they hold, as in
  SBCL.

### `#.`, labels and `#S`

- A reader that is not a REPL's reads the whole form once without evaluation before the first `#.` or `#S`
  runs.
- A `#.` form runs in the package of the read, with only special variables. `*READ-EVAL*` at NIL makes it a
  reader error.
- Nothing runs in what `#+` or `#-` leaves out. A `#.` form that exits makes the read exit. No value gives
  NIL.
- Difference from SBCL: SBCL evaluates `#.` as it reads.
- A label holds from `#n=` to the end of the form. A cons stands in, and the object replaces it in the
  reader's lists and vectors.
- A label is a FIXNUM. The reader refuses a larger number and compares labels as numbers.
- The reader does not go into objects of `#.` or `#S`. A `#n#` there for an unfinished object is refused.
- `#1=#1#` and one number on two labels in a form are refused.
- `#S` calls the function under `%constructor` for the name of a structure: the keyword constructor that
  DEFSTRUCT records.
- A structure without such a function is not read.
- `%read-random-state` (lisp/boot.lisp) is that function for RANDOM-STATE, which DEFSTRUCT does not make.
- A `#S` slot may be named by a symbol of any package or by a string.
- `#*`, `#nA`, `#C` and `#P` are all read.

### A reader with a memory (`CLARA:READ-TYPED`)

- A REPL comes back with the text from its beginning when a line is not the end of a form.
- No pass that evaluates nothing can decide every `#+` and `#-`, because a feature is known only after its
  form is evaluated.
- A REPL holds a cons beside the text that is still to be read, and reads with `CLARA:READ-TYPED`.
- The cons keeps, in the order of the text, the value of every form after `#.`, every structure that a `#S`
  made, and whether each `#+` and `#-` form was there.
- When the text comes back longer, the reader takes the kept values from the cons at each place. It evaluates
  from where the read before it stopped.
- What a `#+` came to is kept and not asked again, because a form that ran in between may have changed
  `*FEATURES*`.
- A form after `#.` at a prompt is evaluated when its line is typed, as under SBCL.
- What such a form did stays done when the rest of the text is wrong or is given up with Ctrl-C.
- The kept values go with the text then, and the same line typed again is evaluated again.
- The cons is emptied whenever a read ends in another way than at a text that stops short.

### Readers without a memory

- READ-FROM-STRING and LOAD read once first, and evaluate nothing until the text of the whole form is there.
- That first pass decides a `#+` or a `#-` as READ does, for as long as it has passed no form that Lisp would
  run.
- From there on the first pass takes the form after a feature to be there, which never refuses a text that is
  in order.
- A program that calls READ-FROM-STRING again with more text has the feature's form evaluated again, as under
  SBCL. READ-TYPED is there for that program.
- READ-FROM-STRING says where it stopped as READ would: one further when a blank follows the form. READ takes
  that character from its stream.
- With `:preserve-whitespace` it stops at the end of the form.
- `:start` and `:end` are places in the string, in characters, and the reader sees only the text between them.
- The C function behind it takes up to seven arguments. With two it answers as before, since a world that an
  older kernel saved calls it so.
- `CLARA:READ-AS-WRITTEN` reads as READ does and has Lisp run for nothing.
- Where `#.form` stands it gives the form, and for a `#S(...)` the list. Its third value says whether there
  was one.
- It takes the form after a feature that has a `#.` in it to be there. Its third value tells the caller to
  read the form again.

### `*READ-SUPPRESS*`

- READ-FROM-STRING passes over a form while `*READ-SUPPRESS*` is true.
- It then gives NIL and where the form ends (`r->passing`, kernel/lisp/read.c).
- READ-FROM-STRING and READ ask the variable. CLARA:READ-TYPED, LOAD and CLARA:READ-AS-WRITTEN do not.
- ClaraOS differs from Common Lisp here, where everything that reads asks it.
- The reason: the system's readers go through `/home/defined.lisp` at every definition. A prompt that still
  listens is how the variable is set back.
- The feature of a `#+` or a `#-` at the top of a passed form is read for what it says, as SBCL reads it.
- Nothing after `#.` is evaluated in a passed or left-out form.
- Such a form is not held to a number after the `#`, to the item count of a `#3(`, to the colons in a name, or
  to a backquote around a comma.
- A number after a `#` with more digits than any number can mean is passed over too.
- A comma goes with the form after it, as a quote does.
- `'(#+no-such-thing ,a x)` is `(X)` here and `(A X)` in SBCL, which passes over the comma alone.
- A `#<` is still refused in a passed form, as in SBCL.

### What a readtable is

- A readtable is a structure with the slots `letters` and `syntax` (lisp/boot.lisp, "Readtables").
- The slot `letters` holds `:UPCASE`, `:DOWNCASE`, `:PRESERVE` or `:INVERT`.
- The slot `syntax` is NIL or a vector of 129: an entry per ASCII character, then an alist for the others.
- An entry is NIL, a character, `(x . non-terminating)` or a vector of four.
- read.c, print.c and lisp/boot.lisp know the structure by name and slots, so they change together.
- No object changed in memory, so `FORMAT` in image.c stays.
- `*READTABLE*` holds one that a program may change. The standard readtable is a second one.
- `(copy-readtable nil)` copies the standard readtable. COPY-READTABLE copies every entry.
- The writers refuse the standard readtable, the SETF of READTABLE-CASE among them. So does COPY-READTABLE as
  the second argument. SBCL refuses it too.
- Its class is a structure's, as HASH-TABLE's is, so `(typep table 'structure-object)` is T, as in SBCL.
- The printer writes `#<READTABLE {address}>`.
- A readtable set at the prompt does not reach the files that the system loads.

### The case of a name's letters

- `lisp_read` asks `*READTABLE*` once as it begins a form (`lisp_letters`, read.c).
- A form that changes the case changes it for the forms after it. SBCL asks at every name, also inside the
  same form.
- `read_token` makes capitals, which a number is read by under any readtable.
- `read_token` notes each unescaped letter and its case in a byte for each character.
- `letters_as_asked` gives a symbol's name its letters as the readtable wants, just before the symbol is made.
- A number, a character after `#\` and the digits after `#x` do not ask the readtable.
- Under `:INVERT` the whole token is one name, the package before a colon too. `cl:car` reads as `CL:CAR`.
- Under `:PRESERVE`, `cl:car` names a package `cl`, which is not there.
- The printer asks once for each object, and only when it comes to a name (`print_name`).
- The printer writes a name so that `*READTABLE*` reads the same name back (CLHS 22.1.3.3.2).
- It writes bars around a name with letters that the reader would change.
- It writes capitals for small letters under `:DOWNCASE`. Under `:INVERT` it turns every letter of a one-case
  name around.
- `*PRINT-CASE*` has its say where the readtable makes one case of both. It applies only under readtable case
  `:UPCASE` and `:DOWNCASE`, as in SBCL.
- Every name that is written hears the readtable: a stream type, a slot in `#S(...)`, a symbol in an error
  message. SBCL does the same.

### Macro characters

- The five macro character functions are there, and SET-SYNTAX-FROM-CHAR.
- The reader in C asks the readtable at every character, because the kernel reads its files before Lisp is
  there.
- `meaning_under` gives the syntax of a character. `skip`, `read_token`, `read_string` and `read_item` ask it.
- A readtable that was told nothing has `r->table` NIL, and the old comparisons run.
- A colon inside a name parts a package from the name whatever syntax it has (CLHS 2.1.4.2).
- A character with the syntax of `)` closes a list here. In SBCL only `)` does.
- `needs_bars` asks the table (`lisp_constituent_under`).
- PEEK-CHAR with T goes by the blanks of the readtable (`%whitespace-p`).

### Reader macro functions

- The reader calls `%READER-MACRO` in lisp/boot.lisp with a string stream of the text after the character.
- It answers with the new place, the labels the read has now, and the value. No value is a comment (issue
  #611).
- END-OF-FILE on that stream gives `:SHORT`. READ fetches more text and calls the function again (CLHS
  2.1.4.4).
- `*READ-SUPPRESS*` is true while the function runs for a form that `#+` or `#-` leaves out.
- The function gets a stream of its own. SBCL gives the stream of READ.
- The reader hands that function's read the labels of the form around the character, and how many
  backquotes are open there. It takes the labels back when that read ends (`read_by_lisp`, issue #611).
- So a `#n#` inside the function's read finds a `#n=` outside it, and a `#n#` outside finds a `#n=` inside
  it. A comma inside answers a backquote outside.
- `CLARA::%READING-FOR-MACRO` (lisp/boot.lisp, a `progv` binding) carries the stream, the labels and the
  backquotes from `%reader-macro` to `%read`. One read of the stream carries them to the next.
- The labels travel only when none of the form's own labels is still open (`r->open == 0`). Inside an open
  `#n=`, such a function still starts a read that knows nothing of the form around it. This is a
  documented sub-limitation of the deeper case.
- `p_read_from_string` takes two more arguments, the seed labels and the seed backquotes (issue #611). It
  gives the labels the read ends with as one more value.
- GET-MACRO-CHARACTER gives a named function for the eight standard characters, such as `%READ-AS-QUOTE`.
- SET-MACRO-CHARACTER of such a function writes `(#\' . NIL)`, so C does the work.
- A program that calls such a function reads on as if the character was just read (`%READ-AS`).
- The functions have names, because the kernel refuses a world with a closure from the first load of
  lisp/boot.lisp.
- A dispatching entry has four parts: non-terminating, the sub-character functions, the standard flag, and the
  GET-MACRO-CHARACTER function.
- A sub-character is looked up by its capital and passed as typed, as in SBCL.
- A digit as a sub-character is an error.

### READ-DELIMITED-LIST

- READ-DELIMITED-LIST is Lisp, on top of PEEK-CHAR and READ. It looks for the character where a form could
  begin.
- A character that does not end a name, as `]`, has to stand after a blank: `3]` is one name.
- A program can make such a character a macro character.
- READ-DELIMITED-LIST passes over a comment before the character, of a line or between `#|` and `|#`.
- It asks the work of a character for its comments.

### The keyword with an empty name

- `read_token` in kernel/lisp/read.c notes whether a `|` follows the last package marker (`named`).
- `read_symbol` refuses a colon only when neither a character nor a bar follows it.
- `:||` is the keyword with an empty name. `package::||` and `package:||` name that symbol in a package.
- `::||` is refused, as `::a` is. SBCL reads both as keywords.

### A vector inside a backquote

- The reader reads `` `#(a ,b) `` as `` `,(apply #'vector `(a ,b)) `` (`backquoted_vector` in
  kernel/lisp/read.c).
- A vector without a comma is a form too, so each evaluation makes a new vector, as in SBCL.
- `vector_in_backquote` in kernel/lisp/print.c and lisp/pprint.lisp write the short form back.
- `` `#3(a ,b) `` reads as a call of `%vector-of-length`.
- A structure with a comma inside a backquote reads as a call of the primitive
  `%STRUCTURE-FROM-PLIST` (`backquoted_structure` in kernel/lisp/read.c, issue #615). The backquote fills
  the plist in when the form runs.
- `%STRUCTURE-FROM-PLIST` (kernel/lisp/builtin.c) looks up the constructor under `%CONSTRUCTOR` and calls
  it with the plist, so a later redefinition of the type still runs.
- An array of several dimensions with a comma inside a backquote reads as a call of MAKE-ARRAY with
  `:INITIAL-CONTENTS` (`backquoted_array`, issue #615). Its dimensions come from the shape as read.
- A splice that changes a row's length makes MAKE-ARRAY refuse the contents when the form runs.
- `structure_in_backquote` and `array_in_backquote`, in kernel/lisp/print.c and lisp/pprint.lisp, write
  each form back as it was read.
- The reader still refuses a `#S` of an undefined type, comma or not: `read_structure` checks the
  constructor before it calls `backquoted_structure`.

### The base of the printer

- The printer writes text that reads back as the same object, with a package prefix, bars, and `'x`.
- The printer writes a stream as `#<KIND {address}>`.
- kernel/lisp/print.c knows the stream structure by its name and its twelve slots, and reads the ninth and the
  tenth. The two change together.
- No object changed in memory, so `FORMAT` in image.c stays.
- An instance prints as `#<ACCOUNT {40000012A458}>`, its class and its hexadecimal address, as SBCL does.
- The address is stable: heap objects do not move, and a saved world comes back at the same places.
- `:identity t` of PRINT-UNREADABLE-OBJECT writes the address last. `%ADDRESS` gives it.
- In PRINT-UNREADABLE-OBJECT, the type has a space after it, also when the body writes nothing. SBCL writes
  the same spaces.
- The identity has a space before it, also when no type and no body are before it.
- `write-identity` (lisp/clos.lisp) writes the space and no braces for an object with no address: `#<FOO >`.
- A small integer, a character and a short float have no address. SBCL writes `{0}` for the integer 0.
- A function with no name, a thread, a lock, an event and a method write their address too, since #260.
  `put_identity` (kernel/lisp/print.c) writes it for the first four, and `:identity t` for a method, because
  a method has no name.
- A named function, a class, a generic function and a package stay with no address. Their name already tells
  one from another.
- `clara:object-at` (kernel/lisp/heap.c, `lisp_object_at`) takes an address back to its object, since #261.
  It walks the heap from the first object and gives back the one whose header begins exactly there. An
  address that falls inside an object, in a free block, or past the last object is refused in words.
- The walk holds the heap still: no thread may move or free an object while `clara:object-at` runs.
- An address keeps nothing alive. An object that only the text of an error named can be gone at the next
  collection, and the same number can later name another object, or none.

### The printer asks Lisp

- The C printer goes through an object twice, to count and to store, so it cannot call Lisp in the middle.
- A structure whose type name has a mark is left out of a first round. Then PRINT-OBJECT into a string gives
  its text.
- PRIN1-TO-STRING, PRINC-TO-STRING and FORMAT do this. A substrate error prints
  `#<STANDARD-OBJECT {40000012A458}>`.
- The marked types are the five of lisp/clos.lisp and each structure type with a PRINT-OBJECT method.
- A PRINT-OBJECT method for a condition type marks it. Subtypes follow by the parents that DEFINE-CONDITION
  keeps.
- A method for STRUCTURE-OBJECT marks all structures, FUNCTION all functions, T both and all conditions.
- Integers, lists, strings and symbols always print by the printer. A method for INTEGER is never asked.
- The default method prints a structure with its slots in Lisp, and a function by `%PLAIN`. For a condition
  written for a person, it runs the condition's report (`%CONDITION-TEXT`). Escaped, or with no report, it
  is a condition's type and its slots, by `%PLAIN` too (issue #302).
- `*PRINT-ESCAPE*` tells the method whether it writes for a person.
- The words of a condition use the standard's values, made with the condition (`%plainly`, lisp/boot.lisp,
  `condition_of`, builtin.c). SBCL makes them when it prints.
- The name of a SETF function is made of the symbol's name, not by FORMAT (`maker-form`, lisp/clos.lisp).

### The printer's variables and `*READ-BASE*`

- Each variable comes with the code that reads it. A variable that nothing reads is not defined.
- The printer asks `*PRINT-ESCAPE*`, `*PRINT-READABLY*`, `*PRINT-BASE*`, `*PRINT-RADIX*`, `*PRINT-CASE*`,
  `*PRINT-GENSYM*`, `*PRINT-ARRAY*`, `*PRINT-LEVEL*` and `*PRINT-LENGTH*`.
- The reader asks `*READ-BASE*` at the start of every form (`read_base`, read.c).
- The caller of the printer asks the variables once for each piece of writing (`lisp_print_how`, print.c,
  `struct lisp_print_how`, lisp.h).
- The substrate's own words, C errors and the self-test use the standard's values (`lisp_print_plainly`).
- PRIN1 turns escape on. PRINC turns escape and readably off. Both are in C. WRITE and `~W` take the nine as
  they are.
- The printer counts a wrong value of a variable as the standard's value, so it can print the form that puts
  it right. SBCL refuses the binding.
- The reader counts a wrong `*READ-BASE*` as ten.
- The printer's own words follow `*PRINT-CASE*`: `#<function car>`. Character names and digits above nine do
  not.
- `*PRINT-LEVEL*` and `*PRINT-LENGTH*` count lists, vectors, arrays and `#S(` structures. Strings and bit
  vectors print whole.
- An array below the last level is `#`. SBCL writes `#2A#`.
- With `*PRINT-ARRAY*` NIL an array is `#<(SIMPLE-VECTOR 2) {...}>`, as in SBCL. A string stays a string.
- A structure 64 deep is `#` (`LISP_DEPTH`). So a structure that holds itself does not overflow the kernel's
  stack.

### WRITE and WRITE-TO-STRING

- WRITE-TO-STRING takes `:escape`. WRITE takes `:escape` and `:stream`.
- `:escape` is true when it is left out, the standard value of `*PRINT-ESCAPE*`.
- With `:escape` the object is written as PRIN1 writes it, without it as PRINC does.
- WRITE returns the object.
- They also take the keywords of the nine printer variables. Each keyword comes with its variable.
- `:PRETTY`, `:LINES`, `:MISER-WIDTH`, `:RIGHT-MARGIN` and `:PPRINT-DISPATCH` bind the pretty printer's
  variables.
- `:CIRCLE` binds `*PRINT-CIRCLE*` and takes any value.
- Every other keyword is refused. A keyword is not taken and then ignored.
- WRITE and WRITE-TO-STRING refuse a wrong keyword value with a TYPE-ERROR: `(INTEGER 2 36)`,
  `(MEMBER :UPCASE :DOWNCASE :CAPITALIZE)` or `(OR NULL (INTEGER 0))`.
- A keyword value that the variable holds already passes.
- The ANSI suite needs WRITE-TO-STRING: its `signals-error` calls `printable-p`, which calls
  `(write-to-string object)`.

### `*PRINT-READABLY*`

- It counts as escape, gensym and array on, and no level and no length. The four variables keep their values,
  as in SBCL.
- The printer notes the first object without a readable text, and its caller signals PRINT-NOT-READABLE
  (`not_readable`, builtin.c).
- Such objects: functions, packages, streams, hash tables, readtables, restarts, conditions, threads, locks,
  events, too deep lists or structures, the dots after 65,536 objects.
- The printer makes a string first, so it refuses before it writes. SBCL writes the part before the object and
  then signals.
- PRINC and `~A` turn it off. PRINT-UNREADABLE-OBJECT signals too, so an instance is refused (lisp/clos.lisp).
- ClaraOS refuses a hash table where SBCL writes `#.(MAKE-HASH-TABLE)`.
- While `*print-readably*` is true, `letters_of` answers `:upcase` and no table of changed characters. So the
  text is for the standard readtable.
- A symbol with a small letter then gets bars with each case of the current readtable.
- Only the letters change. The package prefix and the other printer variables go as before.
- `print_array` signals PRINT-NOT-READABLE when a dimension of zero is before a dimension that is not zero.
- The printer writes no `#.` form for that array, because that reads back only while `*read-eval*` is true.
- The printer writes no syntax of its own for it. SBCL writes `#A((0 2) T)`.

### Bars around names that could be numbers

- The printer writes a name between bars when it is a potential number by the standard's rule (2.3.1.1).
- Examples: `1E`, `1/` and `+.E2`.
- The rule: only digits, signs, points, slashes, `^`, `_` and non-adjacent letters, a digit somewhere, a
  proper first character, no final sign.
- The rule is `lisp_potential_number` in kernel/lisp/read.c, beside the number routine. Every number is also a
  potential number.
- The rule's letters are ASCII.
- In base 10 the printer puts bars on a symbol as SBCL does.
- In each other base the printer follows the rule of the standard, so a symbol reads back as a symbol.
- A name gets bars when it could be a number in base ten or in `*PRINT-BASE*`: `|FACE|` under base 16. SBCL
  looks at the print base only.
- One letter after digits makes a potential number: `|AG|` and `|DEEP|` under base 16. SBCL goes by the count
  of such digits.
- ClaraOS writes `|7.5|` in base 2 where SBCL writes `7.5`, which its reader takes for a number.
- SBCL also writes bars around a name that its own count of states takes for a number, such as `+.AF5S`.
  `as_sbcl_counts` is that count, state for state (kernel/lisp/print.c).
- A letter beyond ASCII that has a case counts as a number marker in that count, as a letter of ASCII does,
  so `0Ñ` gets bars as SBCL writes them (issue #734). `cased_letters` is the table of such letters, from
  SBCL, that tools/cased.py makes. A letter with no case, such as a Han character, is no marker, and `0中`
  keeps none.

### Bars around characters that NFKC changes

- The printer writes bars around a name with a character above U+00FF that NFKC changes, as SBCL does
  (`changed_by_nfkc`, kernel/lisp/print.c).
- The reason: SBCL's reader changes a name to the normal form NFKC, so `Ĳ` without bars reads back as `IJ`
  there.
- `nfkc_changes` has 4,979 characters in 250 sorted ranges. `changed_by_nfkc` finds a character with a binary
  search.
- tools/nfkc.py makes the four tables of NFKC from SBCL, and writes the C tables on standard output.
- The small letters that have a capital letter are not in the table, because the reader here makes capitals of
  `a` to `z` only.
- The printer also writes bars around a name that NFKC changes while each of its characters stays as it is
  alone. `needs_bars` asks `nfkc_moves` last, as SBCL's `normalized-p` with `:nfkc`.
- The way is "normalize and compare". No smaller data gives the answer: X U+0301 U+0316 changes with no pair,
  and A U+0323 U+0302 makes a pair past another mark.
- `nfkc_part` decomposes and puts the marks in the order of their classes, as SBCL's `decompose-string`.
- `nfkc_piece_moves` puts the parts together again, as SBCL's `canonically-compose`, and compares the result
  with the piece.
- `nfkc_class` reads `nfkc_classes`: 1,002 characters with a class of combining, in 422 runs.
- `nfkc_pair` reads `nfkc_pairs`: 961 pairs, each with what it makes, the first and the second.
  `nfkc_join` makes Hangul by its numbers, as SBCL does.
- `nfkc_joins` has the 96 characters of class 0 that can come together with the character before them, in 34
  ranges.
- `nfkc_moves` does the work only when a character after the first one has a class or is in `nfkc_joins`. It
  cuts the name before each other character, because nothing comes together or changes places across it.
- So `E` and U+0301 is `|É|`, as in SBCL. X U+0301 and É U+0316 get no bars. X U+0301 U+0316 gets bars.
- A piece of more than 64 parts after decomposition gets bars without the work, where SBCL can write none.
  The reason: the printer allocates nothing while it writes, so the parts go into a buffer of 64 on the stack.
- Such a name reads back as the same symbol, so its text is only longer than SBCL's.
- `in_ranges` has the binary search that `changed_by_nfkc` and `joins_under_nfkc` share.
- The tables follow SBCL's code, not the text of the standard. tools/nfkc.py takes them from SBCL 2.6.10, and
  checks that the pairs give SBCL's decomposition of each character that a pair makes.

### `*PRINT-CIRCLE*`: the rounds

- `*PRINT-CIRCLE*` is done in C. The printer goes through the object once before it writes, and keeps what it
  comes to.
- That first round is the printer itself, told to write nowhere (`p->noting`).
- The first round takes the same steps as the round that writes. So it stops where `*PRINT-LENGTH*` and
  `*PRINT-LEVEL*` stop the text.
- An object that is cut off is not counted.
- Reason: a second walker would have to copy every rule of the printer.
- The variable `CL::%CIRCLE` holds a record with the table, the room, the count of labels and the count of
  calls.
- The table is by address: a vector of threes, the object, its state, and the call and round that saw it
  first.
- The state of an object is once, twice, or the number of its label.
- The address finds an object because the collector moves nothing.
- The table doubles when it is half full. Nothing collects while the printer runs.
- With no room for the table, the printer writes as it does without the variable.
- `written` (kernel/lisp/builtin.c) binds `%CIRCLE` in the outermost call for an object with parts. It runs
  two rounds: one to find, one to write.
- `as-a-piece` (lisp/pprint.lisp) makes the record for the outermost PPRINT-LOGICAL-BLOCK.
- An inner call, such as a PRINT-OBJECT method that the C printer calls, uses the record that is there.
- Each call and each round of a call has a number. A second look at an object in a later round of the same
  call is no second occurrence (`met_by_all`).
- The labels have the order of the text. The printer asks Lisp for one text at a time (`lisp_circle_in_order`)
  and starts the round again after each.
- With `*PRINT-CIRCLE*` true and no record, FORMAT goes to lisp/format.lisp. Each directive calls the printer
  from the outside with a table of its own.
- The table of one call stays in `%plain` at the top level, in FORMAT in C before lisp/format.lisp loads, and
  in a heap with no room for a record.
- `*PRINT-CIRCLE*` true costs a second pass over every object with parts, and a table of 96 words or more.
- A number, a string or a symbol alone costs no second pass.

### `*PRINT-CIRCLE*`: the labels

- The reader takes `#1=` and `#1#`, and the printer writes labels while `*PRINT-CIRCLE*` is true.
- Everything gets a label except a number, a character and a symbol in a package. That is SBCL's rule.
- So a string and a symbol in no package get a label. `(#:G #:G)` reads back as one symbol.
- An object written before is its `#1#` however deep it lies.
- A labelled object beyond `*PRINT-LEVEL*` looks like `#1=#`. SBCL has both.
- A cons that is there twice and is the rest of a list goes behind a dot: `(1 . #1=(2 3 . #1#))`.
- A method of PRINT-OBJECT runs with `*PRINT-CIRCLE*` bound to the value that the piece of writing began with.
- A method of PRINT-OBJECT runs two times. Its first text goes to a broadcast stream with no streams, so a
  side effect occurs two times, as in SBCL.
- The label of `*print-circle*` stays the printer's when a method of a program writes.
- What a condition says is made with `*PRINT-CIRCLE*` NIL, like the other variables.

### WITH-STANDARD-IO-SYNTAX and CLARA:WITH-STANDARD-READER

- WITH-STANDARD-IO-SYNTAX binds all twenty-one standard variables of the reader and the printer.
- It binds `*PACKAGE*` to COMMON-LISP-USER, `*READ-EVAL*` to T and `*READ-SUPPRESS*` to NIL.
- It binds `*READTABLE*` to the standard readtable.
- `*PRINT-READABLY*` is T inside it, so the macro refuses an object that cannot be read back.
- It binds `*READ-DEFAULT-FLOAT-FORMAT*` to SINGLE-FLOAT.
- It binds `*PRINT-PPRINT-DISPATCH*` to an empty table that cannot change, as in SBCL.
- CLARA:WITH-STANDARD-READER binds the reader variables to standard values and `*READTABLE*` to a new copy of
  the standard readtable.
- It binds `*read-default-float-format*` to the symbol `single-float` of COMMON-LISP.
- The macro does not bind `*PACKAGE*` or a variable of the printer.

### The pretty printer

- lisp/pprint.lisp follows SBCL's src/code/pprint.lisp function for function, the XP algorithm.
- The reason: lines then break where SBCL breaks them, so SBCL can check every entry.
- `*PRINT-PRETTY*` starts NIL. SBCL starts it T. The pretty printer is ninety times slower than the C printer.
- A line is 80 characters while `*PRINT-RIGHT-MARGIN*` is NIL, in a window and on the console alike.
- A list is written as PPRINT-FILL writes it. SBCL lays out code by form.
- A vector is written the same way. Strings, bit vectors and instances stay on one line.
- A structure with no PRINT-OBJECT method of its own breaks as a block, each slot on a line of its own, since
  #560. A hash table, a restart, a stream, a readtable and a pathname keep their own text on one line: the
  printer in C gives each of them a text of its own, not `#S(...)`.
- An array of more than one dimension breaks as a block for each row, since #560. The innermost row fills as
  PPRINT-FILL fills a list.
- The pretty printer calls a PRINT-OBJECT method with its own stream. The method writes to the stream of the
  printer.
- The pretty printer's stream begins at the column of the stream behind it. Each stream counts its own column.
- PRIN1, PRINC and PRINT write straight to the stream while `*PRINT-PRETTY*` is true.
- PRIN1-TO-STRING and PRINC-TO-STRING are in C, and ask Lisp for the text (`%PRETTY-TEXT`).
- `*PRINT-PPRINT-DISPATCH*` starts empty.
- Of two entries with equal priority, the older one writes.
- A `(cons (eql name))` type is a normal entry. SBCL keeps such entries in a separate table.
- A table function that writes its own type loops forever unless it binds `*PRINT-PRETTY*` to NIL, as in SBCL.
- A bad value of a variable counts as NIL. A margin that is not a positive integer is 80.
- The names are COMMON-LISP symbols. The internal functions are in CLARA.PPRINT.
- The host tests look for a Common Lisp name in every file of the world.
- `*PRINT-LINES*` keeps room for its two dots only when it is 0, as in SBCL.

### FORMAT in Lisp and in C

- FORMAT is Lisp, in lisp/format.lisp. The five directives `~A ~S ~D ~%` and `~~`, with no parameters, stay in
  C, in `%FORMAT`.
- At any other directive `%FORMAT` stops and gives the character. FORMAT in lisp/boot.lisp then hands the
  control string to the function from `clara:provide-format`.
- That function also does the five. Until the file is loaded, and in a world without it, only the five exist.
- FORMAT is not done in C while `*PRINT-PRETTY*` is true.
- The text of a call is made whole in a string stream and written in one piece, so two threads do not mix
  their output.
- The errors of FORMAT give what was found, where, what would be right, and the control string. Their function
  uses only the five.

### The directives of FORMAT

- FORMAT has all of section 22.3 of the standard, with parameters (`V` and `#` among them) and modifiers.
- It has `~F ~E ~G` and `~$`, and the pretty printer directives `~W ~_ ~I ~/ ~:T` and `~<...~:>`.
- Where the standard leaves a thing open, the file does what SBCL does.
- A `~:;` makes the last clause of `~[` the default only as the last divider. `~@(` capitalizes the first
  letter or digit only.
- A `~^` in the body of a `~{~}` ends that iteration.
- ClaraOS differs from SBCL on purpose: an argument to iterate over must be a list. A numeric parameter must
  be a number, also when not used.
- `field` in lisp/format.lisp ignores a width that is less than zero, for `~A`, `~S`, `~D`, `~B`, `~O`, `~X`
  and `~R`.
- SBCL signals an error for such a width.
- A width from `V` is a number that a program calculated. FORMAT writes a text that is too wide as it is.
- `~R` has words for up to 66 digits, as SBCL.

### FORMAT and the printer's variables

- `~S` turns escape on. `~A` turns escape and readably off. `~D` writes in base ten without a radix (`format`,
  builtin.c).
- `~B`, `~O`, `~X` and `~nR` bind `*PRINT-BASE*` and write as `~A` (`in-radix`, lisp/format.lisp):
  `(format nil "~X" '(255 ten))` is `"(FF TEN)"`.
- So they write a non-integer as `~A` does, with its integers in the radix of the directive, as SBCL does.
- `~D`, `~B`, `~O` and `~X` write a ratio in their base.
- `~F`, `~E`, `~G` and `~$` bind base ten around their integers. They write the float of a ratio.
- `~D`, `~F`, `~E`, `~G` and `~$` write a complex number as `~A` does, as the standard says for what is no
  real number.
- `~E` writes the letter for the kind of float as the printer does (`marker-of`).

### FORMAT for numbers with a fraction

- FORMAT's `~F`, `~E`, `~G` and `~$` follow SBCL 2.6.10. The digits come from CLARA:FLOAT-TO-DIGITS, a
  primitive of kernel/lisp/builtin.c on float.c, and lisp/format.lisp makes the text.
- `~F` stays as SBCL writes it, to the character.
- When the field is too narrow for a digit on each side of the point, ClaraOS writes the digits that go in, as
  SBCL does.
- The ANSI suite wants `0.` and `.0` there. Eight tests of `~F` fail for this reason.
- `fraction-text` gives a fifth value when the rounded digits are a 1 at the subsequent power. `exponential`
  then uses it (`exponent-of`).
- So `~E` writes the subsequent power of ten. SBCL keeps the first power.
- In `~E`, only a float below 0.1 changes, with a width and no number of digits. The digits of `~E` differ
  from SBCL there.
- `(format nil "~7e" 5.0e-17)` writes `"5.0e-17"` here.

### Columns in FORMAT

- FORMAT passes whether a stream is at the start of a line (`%stream-fresh`) on to `~&`.
- `~T` and `~:;` ask the stream for its column, not only what this call of FORMAT itself wrote (issue
  #202, wired by issue #682).
- The line that the call began in has the characters that the stream had there before (`%STREAM-COLUMN`).
- A column in a FORMATTER function is counted from the start of the line, as for a `~T` of FORMAT.
- `(format nil "ab~?" (formatter "~5tc") nil)` is `"ab   c"` here, as under SBCL.

### A function as a control string

- FORMAT takes a function for its control string and calls it with the stream and the arguments
  (lisp/boot.lisp).
- With NIL for the stream, the function gets a string stream, and FORMAT gives back its text.
- `~?`, `~@?` and `~{~}` take a function where they take a control string as an argument (lisp/format.lisp).
- There the function is called with a string stream of the directive's own. So FORMAT knows where its line
  stands and the text, for a `~(` or a `~<` around it.
- That stream begins as far into a line as the call is, with blanks that are taken off again. So a `~&` or
  FRESH-LINE knows whether to end a line.
- Such a function gives back the arguments that it left, and a `~@?` and a `~{~}` go on with them.
- The value must be a list, no longer than what the function was given.
- Only its length is used: the call goes on with that many of its own arguments. So a later `~:*` or `~:P`
  finds its place among the call's own.
- SBCL 2.6.10 goes on with the list it was given back, and never comes back from
  `(format nil "~@?~:*~a" (formatter "~a") 1 2)`.
- FORMAT itself, a `~?` and a `~:{~}` do not look at what the function gave back.

### FORMATTER

- `(formatter "...")` is a function that hands its control string and arguments to lisp/format.lisp. It writes
  the text and gives back the arguments not used.
- The function of lisp/format.lisp gives those unused arguments as a second value.
- Once lisp/format.lisp is loaded, the macro takes the control string apart when it expands (issue #467).
  The function it makes keeps the pieces and runs them at each call, and reads the string no more.
- A mistake in the control string is then an error at the expansion, as SBCL has it, not at a call.
- PIECES-OF of lisp/format.lisp holds the string to the letters OBEY knows, so an unknown directive is
  refused at expansion too, wherever it stands.
- Until lisp/format.lisp is loaded, such a function cannot take its control string apart and says so. At
  expansion then only what is no string is refused.
- The files loaded before lisp/format.lisp do not use FORMATTER.

### FORMAT and the pretty printer

- lisp/format.lisp gives an `~A` or `~S` without a field to PRINC or PRIN1.
- `~:@>` fills at every depth, inside a `~{`, a `~[` and inner blocks also.
- A pretty printer directive inside `~<` to `~>`, or beside one that has `~:;`, is refused. A `~W` there is
  refused.
- The second refusal needs a look through the whole control string first (`whole` in lisp/format.lisp).

## Data

The data part holds the Lisp objects that programs keep and walk: lists, sequences, strings, characters,
arrays, bit vectors, hash tables, symbols, packages and LOOP. Most of it is Lisp in lisp/boot.lisp and
lisp/loop.lisp. The primitives that must be quick or that change a package are C in kernel/lisp/builtin.c and
kernel/lisp/symbol.c.

### Characters

- A character is a Unicode code point. Text in and out is UTF-8.
- The character predicates are in C beside the case functions (kernel/lisp/builtin.c). They include
  BOTH-CASE-P, GRAPHIC-CHAR-P and STANDARD-CHAR-P.
- UPPER-CASE-P, LOWER-CASE-P and BOTH-CASE-P ask the case functions `capital` and `small`. A capital is a
  character that `lower` changes, and a small letter one that `upper` changes.
- `upper` and `lower` fold every character that has a case, not ASCII alone (issue #205). Beyond ASCII they
  ask `case_delta`, a binary search of the runs and singletons of `kernel/lisp/characters.h`.
- The tables hold 52 upcase runs and 615 singletons, and the same count for downcase. `tools/characters.py`
  makes them from UnicodeData.txt.
- A character has another case when its simple mapping goes there and back, SBCL's rule for BOTH-CASE-P. It
  holds for every Lu and Ll character, the oddballs U+00DF, U+1E9E, U+0130 and U+0131 included.
- Titlecase characters (category Lt) have no case either way. CHAR-UPCASE and CHAR-DOWNCASE leave them as
  they are, and BOTH-CASE-P is NIL for them. This is the one documented limit of the case tables (issue
  #205).
- ALPHA-CHAR-P and ALPHANUMERICP ask `is_letter` (kernel/lisp/builtin.c), not `capital` and `small` (issue
  #382). A letter need have no case: `(alpha-char-p #\é)` and `(alpha-char-p #\ß)` are both T, as SBCL also
  answers, though `(both-case-p #\ß)` is NIL.
- `is_letter` finds a character beyond ASCII among the 682 letter ranges of `kernel/lisp/characters.h`: the
  general categories Lu, Ll, Lt, Lm and Lo.
- A digit is one of ASCII's ten, or a letter in a radix above ten. A decimal digit of another script is a
  digit too, for a radix up to 10 (`digit_value`, issue #382).
- `digit_value` finds such a digit among 76 digit blocks of `kernel/lisp/characters.h`.
- SBCL refuses `(digit-char-p (code-char #x0660))`, though U+0660 is an Nd zero. ClaraOS answers 0, which is
  more correct.
- The reader still takes only the ten digits of ASCII inside a number. You cannot write a number with a
  digit of another script.
- GRAPHIC-CHAR-P is SBCL's rule: codes 32 to 126 and every code from 160 on.
- STANDARD-CHAR-P is true of the 95 graphic characters of ASCII and of the end of a line.
- Twelve comparisons of characters, CHAR= to CHAR-NOT-LESSP, are C over one loop, `compare_characters`
  (kernel/lisp/builtin.c).
- Each comparison takes one character or more. The error names the function, and every argument must be a
  character, as in SBCL.
- The case is of every letter that has one, not ASCII alone (issue #205): `(char-equal #\λ #\Λ)` is T, as
  in SBCL.
- CHARACTER takes a character, or a string or symbol of one character. Anything else is a TYPE-ERROR.
- CHAR-INT is CHAR-CODE.
- CHAR-NAME and NAME-CHAR use the reader's table `lisp_character_names` (kernel/lisp/read.c), which the
  printer also uses.
- An unnamed control character is `U+` and its code.
- A standard graphic character has its Unicode name, as in SBCL: `(char-name #\a)` is
  `"LATIN_SMALL_LETTER_A"`. Any other graphic character has no name.
- NAME-CHAR takes any case, and a symbol or character for the string. An unknown name gives NIL.

### Strings

- A string holds 32 bits a character.
- Every C function that takes a string calls `lisp_plain` first. For a string that is not simple, it makes a
  simple string of the characters that count.
- `p_string` gives each string as it is. `%name-string` gives a simple string for a name.
- The 23 places in lisp/boot.lisp that make a symbol, a package or a file name from a designator call
  `%name-string`.
- STRING-TRIM, STRING-LEFT-TRIM and STRING-RIGHT-TRIM are one function, `%trim` in lisp/boot.lisp. The bag is
  a list, a string or a vector.
- The bag is compared with CHAR=, as in SBCL. A non-character in it is refused when reached. A bag that is no
  sequence is refused first.
- With nothing to take off, a trim function returns the given string and no copy, as SBCL does.
- The six case functions of strings are Lisp, with `&key` `:start` and `:end`.
- A case call that names no part goes to the C functions `%string-upcase` and `%string-downcase`.
- `%stringy` refuses a wrong argument in the name of the function.
- A word is a run of letters and digits, of any script that ALPHANUMERICP knows (issue #205). The first
  character of the part begins a word, as in SBCL.
- An NSTRING function takes only a string.
- A part that the string lacks is a TYPE-ERROR from `%part-end`, as in SBCL.

### Comparisons of strings

- All twelve exist, from STRING= to STRING-NOT-LESSP, and each takes a part of either string.
- They are in C. One routine in kernel/lisp/builtin.c does the work and reads `:start1`, `:end1`, `:start2`
  and `:end2` itself.
- The first of a repeated keyword counts. An odd count or an unknown keyword is a PROGRAM-ERROR.
  `:allow-other-keys t` is accepted.
- STRING= and STRING-EQUAL return T or NIL. The others return the index of the first difference, counted
  from the first string's own start.
- A part that a string does not have is an error: `"abc" has no part from 0 to 4`. A NIL end is the end.
- The case-blind six order by the small letter, as SBCL does.
- A symbol or a character can stand for a string.

### Lists

- NIL is a symbol, and the empty list is the same word.
- NCONC is in lisp/boot.lisp.
- NCONC hands its last argument on as it is, and does not walk it. So `(nconc x x)` returns a circular list.
- `(nconc (list* 1 2 3) nil)` is `(1 2)`, as in SBCL.
- NTH, NTHCDR, the SETF place of NTH, and NTH-VALUE refuse a count that is not a non-negative integer, with a
  TYPE-ERROR on the count.
- MAKE-LIST stands beside COPY-LIST. What is no count is refused with a TYPE-ERROR before a cons is made.
- LIST-LENGTH makes two walks, one twice as quick.
- A list that does not end in NIL is a TYPE-ERROR for LIST-LENGTH, whose datum is its end, as in SBCL.
- `(endp 5)`, `(copy-list 5)` and `(values-list 5)` are errors.
- Every name from CAAR to CDDDDR is a function, 28 of them, each a DEFUN of one line in lisp/boot.lisp.
- They are not in C, which would add 21 functions to the kernel for what two or three calls do.
- Each of them is a place, and FOURTH as well.
- `(setf (cddr l) v)` is `(%set-cdr (cdr l) v)`. The first letter says whether a car or a cdr is written,
  and the rest name the cons.
- SETF finds this in a table on the names' property lists (`%inside`).
- SETF asks that table after the places that have a writer of their own, so earlier places cost the same.
- There is no function and DEFSETF for each of the 26 new places, as CADR and CADDR have.

### The list functions

- For trees: COPY-TREE, TREE-EQUAL, SUBST, SUBST-IF, SUBST-IF-NOT, SUBLIS, NSUBST, NSUBST-IF, NSUBST-IF-NOT
  and NSUBLIS.
- For sets: UNION, INTERSECTION, SET-DIFFERENCE, SET-EXCLUSIVE-OR, their four N relations, and SUBSETP.
- For association lists: ACONS, PAIRLIS, COPY-ALIST, ASSOC-IF, ASSOC-IF-NOT, RASSOC, RASSOC-IF and
  RASSOC-IF-NOT.
- MEMBER-IF and MEMBER-IF-NOT are there.
- For the end of a list: BUTLAST, NBUTLAST, LDIFF, TAILP, REVAPPEND and NRECONC.
- MAPL, MAPLIST, MAPCON, GET-PROPERTIES and REMF are there.
- FIFTH to TENTH are there, and SETF can write them.
- `(setf (getf plist indicator) value)` is a place.
- LAST takes a count.
- MEMBER, ADJOIN and ASSOC take `:test-not`, and so does PUSHNEW.
- A `:key` of NIL means no key.
- COMPLEMENT and CONSTANTLY are there, because the suite's tests of lists call them.
- LIST-LENGTH and REALP are there.
- The list functions are in lisp/boot.lisp, under Lists.
- `%subst` serves SUBST and its five relations, `%sublis` the two SUBLISes, `%assoc` five of the six
  association functions, and `%those` the four set functions.
- MEMBER and ASSOC keep loops of their own, because the system calls them often.
- A tree is walked in a loop along its CDRs, and the functions call themselves only for a CAR.
- So a list of 20,000 elements costs no stack.

### How the list functions behave

- NSUBST, NSUBST-IF, NSUBST-IF-NOT, NSUBLIS, NBUTLAST and NRECONC write into their argument.
- NUNION, NINTERSECTION, NSET-DIFFERENCE and NSET-EXCLUSIVE-OR do not write: they call the other four, which
  the standard allows.
- UNION puts what only the second list has before the first list.
- INTERSECTION and SET-DIFFERENCE give their elements in reverse. SBCL 2.6.10 gives the same order. The
  standard promises none.
- A set function hands the test an element of the first list, then one of the second.
- SUBLIS hands the test what KEY made of the subtree, then the key from the association list, as SBCL does.
- `(butlast '(1 2 . 3) 0)` is `(1 2)` here, because BUTLAST copies the elements and drops what the list ends
  in. SBCL answers `(1 2 . 3)`.
- What is no list is a TYPE-ERROR that names LIST.
- A count below zero is a TYPE-ERROR that names `(INTEGER 0)`.
- `:test` together with `:test-not` is an error, as for the sequence functions and in SBCL.
- PAIRLIS refuses two lists of different lengths.

### Functions on sequences

- Each function has a walk for a list and AREF for a string or vector (lisp/boot.lisp, "Sequences"), not one
  loop over a next-element function.
- ELT, COPY-SEQ, FILL, REPLACE, MISMATCH, SUBSTITUTE and NSUBSTITUTE with their -IF and -IF-NOT are there.
- DELETE with its two, REMOVE-DUPLICATES, DELETE-DUPLICATES, STABLE-SORT and MERGE are there too.
- They are Lisp, in lisp/boot.lisp under "Sequences", and each has all the keyword arguments of Common Lisp.
- MAP, MAP-INTO, PUSHNEW, ADJOIN, ROTATEF, SHIFTF, PSETF and the REDUCE keywords are Lisp, in lisp/boot.lisp.
- REMOVE, REMOVE-IF and REMOVE-IF-NOT take `:key`, `:start`, `:end`, `:count`, `:from-end` and `:test-not`.
- The -IF-NOT functions and `:test-not` are there. FIND, POSITION and COUNT are `%seek`.
  `:test` with `:test-not` is refused.
- REMOVE and its two kin, REVERSE and SUBSEQ keep the kind: a string gives a string, a vector a vector.
- SORT and NREVERSE change a string or vector in place and return it. They give a new list of a list.
- SORT is stable for a vector too, since it sorts the elements as a list. SBCL's SORT of a vector is not
  stable.
- REDUCE of nothing with no `:initial-value` calls its function with no arguments.
- SEARCH copies a list into a vector first. Its parts must be there.
- `%without`, `%substitute` and `%once` copy a list into a vector first, as SEARCH does, and mark in a second
  vector what goes.
- `%kept` makes the sequence of what stays.
- `:count` with `:from-end` asks for the last ones. REMOVE-DUPLICATES holds every element against the ones
  after it.
- By places, one loop serves lists, strings and vectors, from either end.
- REMOVE and DELETE with no `:start`, `:end` or `:count` walk a list once, read a vector once, and copy
  nothing (`%without`).
- A part or a count goes by places (`%without-some`).
- The single pass matters because DEFSTRUCT's expansion calls REMOVE-IF.

### The parts of a sequence

- A list is walked and never measured. A list shorter than `:start` or `:end` is an error only when the walk
  reaches its end first.
- A bad start or end (no number, below 0, end before start) is refused before the walk.
- With `:from-end`, and for COUNT, the whole part must be there, as in SBCL. A string or vector checks at
  once.
- The asked part must be there, in a list too, as for SEARCH and as in SBCL.
- SUBSEQ of a list refuses a start or an end that is no integer, and a start below zero.
- SUBSEQ of a list signals the same errors for a missing part as the other sequence functions.
- `%seek` signals a TYPE-ERROR when FIND, POSITION or COUNT comes to the atom at the end of a list. A walk
  that stops before it gives its answer.
- A place that a sequence has not got is a TYPE-ERROR for ELT, in a list too, where NTH gives NIL.
- ELT walks the list (`%element`), and asks its length only when the walk reaches the end, so a circular
  list is never measured.

### What changes a sequence

- DELETE is REMOVE under another name, and DELETE-DUPLICATES is REMOVE-DUPLICATES.
- They give a new sequence and leave the old one alone, where SBCL makes a list shorter in place.
- NSUBSTITUTE, FILL and REPLACE change the sequence in place, a list too, and give it back. SORT and
  NREVERSE do the same to a string or a vector.
- STABLE-SORT is SORT (`%sorted`): the sort is a merge of halves and keeps the order of elements the
  predicate does not tell apart.
- MERGE is that sort's own merge (`%merge`) of two sequences made lists first (`%list-of`).
- MERGE writes the result into a new sequence of the asked kind (`%into`).
- `:key nil` is no key for SORT, STABLE-SORT and MERGE.
- DEFSETF names `%set-subseq` as the writer of SUBSEQ. There is no function `(setf subseq)`, as in SBCL.
- The writer tells the end from the new sequence by the count of its arguments. An end of NIL counts.
- REPLACE does the work of SETF of SUBSEQ, with its limits and its words.
- SETF of SUBSEQ gives the new sequence as it was given, as in SBCL.

### Refusals of what is no sequence

- Every sequence function refuses a non-sequence in its own name, with a TYPE-ERROR (`%none`).
- REVERSE, NREVERSE, REDUCE, EVERY, SOME, SORT, REMOVE, REMOVE-IF and REMOVE-IF-NOT go through `%none`.
- FIND, POSITION and COUNT with their -IF and -IF-NOT, SEARCH, SUBSEQ, MAP and MAP-INTO go through `%none`.
- The condition is a TYPE-ERROR with SEQUENCE for its type.
- The words are the same for all: `FIND takes a list, a string or a vector, and 5 is none`.
- A wrong `:start` or `:end` is a TYPE-ERROR (`%no-part`) from every one of them. SBCL has two kinds of
  condition for it.
- A refusal's TYPE-ERROR is made without MAKE-CONDITION (`%type-error`).
- It is the condition that `(error 'simple-type-error :datum ... :expected-type ... :format-control ...
  :format-arguments ...)` makes, with its four slots and words.
- It is handed to the primitive that makes a condition, as WARN's and the control errors are.
- MAKE-CONDITION is not used because it looks through the slots of the type for every argument. That costs
  some 470 collections per refusal in the GC stress boot.
- NTHCDR's and MAKE-RANDOM-STATE's refusals are made this way as well.
- PARSE-INTEGER, STRING-TRIM and the two others, NCONC, FMAKUNBOUND, COMPILE, COERCE and the `~{` of FORMAT
  signal a TYPE-ERROR (`%type-error` in lisp/boot.lisp).
- lisp/clos.lisp and lisp/format.lisp load in SBCL too, thus they signal a SIMPLE-TYPE-ERROR.

### The kind of a new sequence

- `%kind` in lisp/boot.lisp says what a type makes. MAKE-SEQUENCE, MERGE, MAP and CONCATENATE ask it.
- LIST, NULL and CONS make a list. VECTOR and SIMPLE-VECTOR make a vector. STRING and SIMPLE-STRING make a
  string.
- MAKE-SEQUENCE, MAP, MERGE and COERCE make a vector of bits by the name BIT-VECTOR.
- A list that begins with one of those names may give the element type and the length. `(vector character)`
  and `(vector character 3)` are strings.
- A length in the type must be the asked length. `(concatenate '(vector * 3) "ab")` is a TYPE-ERROR, as in
  SBCL.
- `%kind` holds the length against NULL and CONS too. NULL has no elements and CONS has one at least.
- `%kind` asks `sequence-kind` (lisp/clos.lisp), and thus SUBTYPEP, about a type that it does not know by
  name.
- A type with two kinds of vector is a TYPE-ERROR (`several-kinds-p`). A size that SUBTYPEP is sure the type
  lacks is a TYPE-ERROR.
- ClaraOS accepts `(or (vector t 10) (vector t 5))`, which SBCL rejects as "too hairy".
- A type that names no kind of sequence is a TYPE-ERROR, as in SBCL.
- A new list is of NILs, a vector of zeros, and a string of the character of code 0, unless
  `:initial-element` says otherwise.
- CONCATENATE takes lists, strings, vectors and vectors of bits together, and makes any of the four.
- When the type is STRING and every argument is a string, CONCATENATE calls `%string-append`.
- CONCATENATE is in the sequences part of lisp/boot.lisp, which the host tests run under SBCL.
- MAP refuses a wrong result type before it calls the function.
- MAP-INTO fills the vector as far as there is room past a fill pointer, then sets the fill pointer to how
  far it came.
- EVERY and SOME take several sequences of any kinds together, and stop at the end of the shortest.
- `%asked` in lisp/boot.lisp is the walk for EVERY, SOME, NOTANY and NOTEVERY.
- `%asked` writes out the walk with one sequence, once for a list and once for a vector or a string.
- Several sequences go through `%map`, which MAP uses.

### What an array is

- A simple vector and a simple string are one object in the heap: a header with its length, and the
  elements after it.
- Every other array is a header beside its elements. The header is a structure of the type %ARRAY with seven
  slots.
- The seven slots are the fill pointer, the elements, the dimensions, the element kind, whether it can grow,
  the displaced offset, and the total.
- kernel/lisp/builtin.c has the slots in a comment and reads them. lisp/boot.lisp makes the structure.
- The header is a structure because the collector, the image and every heap walk know structures already.
  A new heap object kind would need changes in all of them.
- C trusts no slot. `lisp_array` checks what it reads and cuts an array down to what its storage really has.
- A header whose slots disagree gives a wrong answer and never a read outside the heap.
- An array has up to seven dimensions. ARRAY-RANK-LIMIT is 8, the least the standard allows.
- A vector that can grow is a %ARRAY. VECTOR-PUSH-EXTEND puts a vector of twice the places behind a full
  vector.
- A vector that can grow is no SIMPLE-VECTOR to TYPEP.
- SVREF is a primitive (`p_svref`). `(svref "abc" 0)` is an error.
- A displaced array has no elements of its own. Its header points at the array it shares.
- `lisp_array` follows a displaced array at every access, up to sixteen arrays away.
- A displaced array still sees the other array's elements after ADJUST-ARRAY gave the other new storage.
- When the other array becomes too short, the displaced one is cut down to what is left.

### Element types

- An array holds anything, characters, or bits. MAKE-ARRAY upgrades the named type to one of these three
  kinds.
- A type of characters makes a string, a type of bits a vector of bits, and any other type an array that
  holds anything.
- `(make-array 3 :element-type 'single-float)` holds anything, and ARRAY-ELEMENT-TYPE says T of it.
- The type NIL is a fourth kind, for an array that can hold nothing, because the standard has one.
- lisp/boot.lisp exports the type names that MAKE-ARRAY compares.
- UPGRADED-ARRAY-ELEMENT-TYPE knows BIT, CHARACTER, BASE-CHAR and STANDARD-CHAR by name, and asks SUBTYPEP
  about any other type.
- Before lisp/clos.lisp loads there is no SUBTYPEP, and any other type upgrades to T.
- FIXNUM, INTEGER, the floats, NUMBER, REAL, RATIONAL, and `(unsigned-byte 8)` or `(signed-byte 16)` with any
  bit count above one are known by name.
- An array for one of these number types holds anything. The reason: SUBTYPEP takes about 20 microseconds.
- TYPEP asks the same question of every array type, so lisp/clos.lisp has the same list.

### MAKE-ARRAY and ADJUST-ARRAY

- MAKE-ARRAY takes all its keyword arguments. `:initial-contents` takes sequences inside sequences, one level
  for each dimension.
- With no initial value, an array is filled with 0 and a string with the character of code 0, as in SBCL.
- VECTOR-PUSH-EXTEND works on a vector made with `:fill-pointer` alone, and ADJUSTABLE-ARRAY-P says T of it.
- ClaraOS extends a vector with a fill pointer alone where SBCL refuses. The standard leaves that to the
  implementation.
- A string can have a fill pointer. `(make-array 0 :element-type 'character :fill-pointer 0 :adjustable t)`
  is a string.
- CHAR and AREF read the string itself and reach past the fill pointer.
- ADJUST-ARRAY keeps each element at its subscripts. An array that can grow is changed in place and stays the
  same object.
- For any other array ADJUST-ARRAY gives a new one, a simple vector or simple string when the result is that.
- MAKE-STRING takes `:element-type` for a type of characters, and changes nothing for it.
- A subscript outside its dimension and a wrong number of subscripts are errors.
- Storing a non-bit into an array of bits, or a non-character into a string, is a TYPE-ERROR that names the
  type.
- The fill pointer functions signal a TYPE-ERROR for a vector without one.

### A vector of the element type NIL

- STRINGP, TYPEP, TYPE-OF, CLASS-OF, the printer and the string functions know a vector of the element type
  NIL as a string.
- Its storage is a string of NUL characters in the field `text` of `struct lisp_array` (kernel/lisp/lisp.h).
  `string_of_nothing` knows it.
- STRING and SIMPLE-STRING are an OR in lisp/clos.lisp: the characters, or `no-element`. BASE-STRING stays
  characters only.
- `nothing_to_read` signals a TYPE-ERROR with the array as the datum and `(NOT (ARRAY NIL))` as the expected
  type.
- AREF and ROW-MAJOR-AREF call `nothing_to_read`, and ELT reads a vector through AREF.
- The text of the error does not show the array, because its storage is NUL characters.
- COPY-SEQ, SUBSEQ, CONCATENATE, the string functions in C and the printer still read the storage.

### Bit vectors

- A bit is a fixnum in a simple vector. A vector of bits takes one word of memory for each bit.
- The reason: AREF, the printer, EQUALP and the sequence functions in C read this storage as a simple vector.
- BIT and SBIT read a bit, and SETF writes one. They take a subscript for each dimension.
- One function, `%bits`, does the ten functions that combine two arrays. It takes a table of four bits that
  says what each pair gives.
- BIT-AND is the table 8, BIT-XOR the table 6, and BIT-NOT is NOR of an array with itself.
- The last argument says where the answer goes: a new array, the first array for T, or the array given.
- A vector of bits is a sequence. COUNT, FIND, REVERSE and the rest read it through AREF.
- SUBSEQ, REMOVE and COPY-SEQ make a vector of bits from one.

### Hash tables

- A hash table is a structure of type HASH-TABLE with three slots: the test name, the key count, and a vector
  of lists of pairs.
- GETHASH, its SETF, REMHASH and CLRHASH are in C (kernel/lisp/builtin.c).
- The test must be EQ, EQL, EQUAL or EQUALP.
- For EQ and EQL the hash is the key's address. Objects never move. A double float hashes by its bits.
- EQUAL hashes strings and the first list elements. EQUALP also ignores case and hashes vectors and number
  values.
- The vector length is a power of two. A table holds two keys for each place and doubles when it has more.
- A table begins with eight places, or with the power of two that holds `:size` keys.
- HASH-TABLE-SIZE is twice the places. REHASH-SIZE is 2.0 and REHASH-THRESHOLD is 1.0. SBCL gives back what
  it got.
- `:rehash-size` and `:rehash-threshold` are checked and change nothing.
- MAPHASH and the iterators walk a list of the pairs made at that moment. The walk order is not SBCL's.

### Equality and hashes

- Two vectors of bits are EQUAL when their bits are. An EQUAL hash table finds one by its bits.
- A string with a fill pointer is EQUAL to another by its characters, and an EQUAL hash table finds it that
  way.
- EQL and EQUAL say yes of two complex numbers whose parts are EQL.
- EQUALP compares complex numbers as `=` does, so `#C(1 2)` and `#C(1.0 2.0)` are the same there.
- A complex number hashes by its two parts. In an EQUALP table one whose imaginary part is zero hashes as
  its real part.
- `tables_equalp` (kernel/lisp/builtin.c) compares two hash tables. It asks the second table for each key of
  the first one, and EQUALP compares the values.
- An instance is a structure in the kernel. EQUALP stops at a structure whose class is a STANDARD-OBJECT and
  compares with EQ.
- `hash` (kernel/lisp/builtin.c) has a fifth mode, `HASH_SXHASH`, that only `p_sxhash` uses.
- `HASH_SXHASH` gives a symbol the code of its name, as SBCL does. The name of the package is not in the code.
- `HASH_SXHASH` gives 0.0 and -0.0 one code, also as the parts of a complex number. SBCL gives two codes.
- Hash tables do not use that mode. A symbol gets its usual code, and an EQL or EQUAL table keeps 0.0 and
  -0.0 as two keys.

### Symbols

- GENSYM takes one argument or none.
- A string replaces `G` at the beginning of the name, and the counter goes up.
- An integer that is not negative is the number of the name, and the counter stays.
- Anything else is a TYPE-ERROR.
- GENTEMP makes a symbol in a package: `T` or the prefix, then a number.
- GENTEMP counts with a counter of its own and passes over a name that the package already has.
- GENTEMP leaves `*GENSYM-COUNTER*` alone, as SBCL's does.
- GENTEMP's loop is written with TAGBODY and GO, because LOOP's expansion calls GENSYM and moves
  `*GENSYM-COUNTER*` in a world without the compiler.
- MAKUNBOUND refuses a constant and takes the visible value. A LET gives its older value back at its end.
- REMPROP answers T or NIL. SBCL answers the rest of the list.
- COPY-SYMBOL copies a function or a macro, but no special operator.

### APROPOS and APROPOS-LIST

- A symbol matches when its name contains the string, in any case of the letters.
- A symbol or a character can stand for the string.
- With a package, they look at every symbol reachable in it, inherited ones too.
- With no package, they look at every package and take each symbol once, in its home package.
- The answer is sorted by name, then by package.
- APROPOS writes one symbol to a line, as PRIN1 writes it. Then it writes ` (bound)` when the symbol has a
  value and ` (fbound)` when it has a function.
- Both are Lisp, in lisp/boot.lisp. They upcase every name and call SEARCH.

### Packages

- Package tables are vectors in the heap, so an image holds them.
- The system has IMPORT, SHADOW, SHADOWING-IMPORT, UNINTERN, UNEXPORT, RENAME-PACKAGE, PACKAGE-NICKNAMES,
  PACKAGE-SHADOWING-SYMBOLS and FIND-ALL-SYMBOLS.
- It also has DO-EXTERNAL-SYMBOLS, DO-ALL-SYMBOLS and WITH-PACKAGE-ITERATOR.
- A package has a list of shadowing symbols, `shadowing` in `struct lisp_package` (kernel/lisp/lisp.h). They
  stand before the symbols of used packages.
- What changes a package is in C: `lisp_import`, `lisp_unintern`, `lisp_unexport` and `lisp_intern_own` in
  kernel/lisp/symbol.c.
- What only reads a package is Lisp in lisp/boot.lisp, over the primitive `%PACKAGE-PART`.
- COMMON-LISP, CLARA and CLARA.UNSAFE refuse UNINTERN, UNEXPORT and a SHADOWING-IMPORT that pushes a symbol
  out.
- The reason: every file of the world reads their symbols by name. SBCL has package locks for this.
- Those three, KEYWORD and COMMON-LISP-USER keep their names, and DELETE-PACKAGE deletes none of the five.
- KEYWORD takes no symbol from elsewhere, and UNEXPORT leaves a keyword external.
- A hidden inherited symbol is not inherited: DO-SYMBOLS, WITH-PACKAGE-ITERATOR and FIND-SYMBOL pass over it.
- WITH-PACKAGE-ITERATOR makes its list first with `%package-entries`, so a change of the package inside the
  body does not change it.
- RENAME-PACKAGE to the name of another package is a PACKAGE-ERROR. With its own name it changes only the
  nicknames.
- PACKAGE-ERROR is a condition, with PACKAGE-ERROR-PACKAGE.
- A name that finds no package is a PACKAGE-ERROR.

### DEFPACKAGE

- DEFPACKAGE takes `:shadow`, `:shadowing-import-from`, `:import-from`, `:intern`, `:size` and
  `:documentation`.
- `%defpackage` reads all options before it makes the package.
- `%apart` compares the names of `:shadow`, `:shadowing-import-from`, `:import-from` and `:intern` with each
  other, and `:export` with `:intern`.
- DEFPACKAGE finds all named symbols and packages before it makes the package. So a bad form leaves no
  package, as in SBCL.
- DEFPACKAGE options act in this order: shadow, shadowing import, use, import, intern, export.
- DEFPACKAGE drops `:size`. The text of `:documentation` becomes the package's DOCUMENTATION when
  DOCUMENTATION is there.
- With CONTINUE, DEFPACKAGE makes the symbol in the package that did not have it.

### Packages that use packages

- USE-PACKAGE, UNUSE-PACKAGE, PACKAGE-USE-LIST and PACKAGE-USED-BY-LIST are in C beside DELETE-PACKAGE.
- USE-PACKAGE looks at every external symbol of the package to use.
- A list is used one package at a time. The ones before a refused package stay used. SBCL looks at the whole
  list first.
- The package KEYWORD is refused as a package to use, with a PACKAGE-ERROR. SBCL signals a plain error there.
- EXPORT of a symbol that the package does not have signals a PACKAGE-ERROR with the package, and gives no
  restart.
- EXPORT goes through its symbols two times: first it looks, then it exports. A list with a refused symbol
  changes nothing, as in SBCL.
- `export_conflict` finds a package that uses the package and has a different symbol of that name that is no
  shadowing symbol there.

### Name conflicts

- When the using package finds another symbol by that name, USE-PACKAGE signals a name conflict and does not
  use the package.
- `%USE-PACKAGE`, `%IMPORT` and `%UNINTERN` in C signal `clara:name-conflict`, a PACKAGE-ERROR. The functions
  of lisp/boot.lisp call them in a RESTART-CASE.
- A name conflict in IMPORT or UNINTERN changes nothing before the restart.
- EXPORT signals a `clara:name-conflict` with the package that `export_conflict` finds.
- The one restart is `clara:resolve-conflict`. It takes the symbol to keep, makes it a shadowing symbol of
  the package and continues.
- For EXPORT, the restart makes the kept symbol a shadowing symbol of the package that uses, and EXPORT
  starts again (lisp/boot.lisp).
- SBCL has the same restart and two more for each function.
- The names are in CLARA, because the standard asks for a restart and names none.
- The files of the system use the functions in C until RESTART-CASE is there.

### MAKE-PACKAGE and DELETE-PACKAGE

- MAKE-PACKAGE and DELETE-PACKAGE are functions of lisp/boot.lisp over the primitives `%make-package` and
  `%delete-package`.
- Reason: Lisp code makes the CONTINUE restart.
- Each CONTINUE restart is there for a PACKAGE-ERROR, and for a CONTINUE with no condition
  (`%package-error-p`).
- A TYPE-ERROR of the same call has no CONTINUE. The test uses the substrate function, because TYPEP comes
  with lisp/clos.lisp.
- With CONTINUE, MAKE-PACKAGE gives the package that has the name, and does not add a nickname that another
  package has.
- Deleting a package that another one uses is a PACKAGE-ERROR.
- With CONTINUE, DELETE-PACKAGE removes the package from the packages that use it and deletes it.
- For a name without a package, DELETE-PACKAGE with CONTINUE deletes nothing.
- DELETE-PACKAGE rejects the five system packages with a plain error and no restart.

### A deleted package

- `p_delete_package` sets the name and the nicknames of a deleted package to NIL.
- DELETE-PACKAGE leaves the symbols in the package.
- The symbols with their home in a deleted package have no home package (`lisp_disown`, symbol.c), as in SBCL.
- The printer writes a deleted package as `#<PACKAGE (deleted)>`, the text of SBCL without the address.
- A deleted package is an error for the reader and for the functions that put a name into a package or find
  one there.
- EXPORT with a deleted package is an error.

### The symbols of COMMON-LISP

- lisp/boot.lisp exports VARIABLE, TYPE, STRUCTURE and COMPILER-MACRO from COMMON-LISP.
- The names of the slots of `%ARRAY` are internal symbols of COMMON-LISP, except FILL-POINTER, which
  COMMON-LISP exports.
- A file that the world loads before lisp/clos.lisp must not use a name that lisp/clos.lisp exports from
  COMMON-LISP. The kernel stops with the conflict.

### LOOP

- LOOP with keywords is lisp/loop.lisp, provided with CLARA:PROVIDE-LOOP. The macro in lisp/boot.lisp does
  only the loop of plain lists.
- Files that load before it use only the plain LOOP, DO and DOLIST.
- A loop becomes one BLOCK, LETs, a TAGBODY and SETQs.
- FOR ... BEING THE SYMBOLS OF a package is there.
- `symbols` in lisp/loop.lisp makes a list first from DO-SYMBOLS, DO-EXTERNAL-SYMBOLS and
  WITH-PACKAGE-ITERATOR, so the file loads under SBCL.
- PRESENT-SYMBOLS are the internal and external symbols, without inherited ones.
- A type gives the start value of a number.
- `pass-type` reads `of-type` and a type, or `t`, `fixnum`, `float`, `integer`, `number`, `real`,
  `single-float` and `double-float` with no `of-type`.
- `zero-of` knows a type by its name, or by the first name of a list. It gives 0, 0.0, 0.0d0, or NIL for all
  other types.
- LOOP does not compare a value with a type. A type declaration has no effect in ClaraOS. SBCL declares the
  variable.
- LOOP binds `it` for the clause immediately after the test, and for no other clause.
- FOR with IN stops as ENDP does (`no-list`), with a TYPE-ERROR that has the atom as its datum and LIST as the
  type.
- A counter that `finally` returns is the value that stopped the loop, as in SBCL.
- ClaraOS and SBCL differ from the ANSI suite here: the suite wants the last value in the limits (LOOP.1.40 to
  .43).

### LOOP errors and clauses

- Each LOOP error is a PROGRAM-ERROR, as in SBCL. One function, `refuse`, signals them all.
- Reason: the standard wants a PROGRAM-ERROR for three conditions, and a program that handles those wants the
  same type for the others.
- In SBCL, where the host tests load lisp/loop.lisp, the condition is a type of that file with the same text.
- A loop names a variable one time. `add-variable` keeps the names of the loop (`*names*`).
- LOOP rejects a second clause with a name. Examples: two FOR, two WITH, a pattern such as `(x . x)`, or a
  hash table key and value.
- INTO uses the same list of names, so it cannot use a WITH variable.
- Two clauses that collect into one variable in the same manner continue to be one variable.
- NIL counts in a variable that the loop does not show.
- MINIMIZE and MAXIMIZE are one type of collection.
- ALWAYS, NEVER and THEREIS set `*judged*`.
- LOOP rejects a clause that collects without INTO when ALWAYS, NEVER or THEREIS is in the loop, in each
  sequence.
- ALWAYS, NEVER and THEREIS continue to go together.

## Numbers

The numbers are fixnums, integers of any length, ratios, single and double floats, and complex numbers. The
sums are in C, in kernel/lisp/integer.c, kernel/lisp/rational.c, kernel/lisp/float.c and
kernel/lisp/builtin.c.
Many functions on numbers are Lisp in lisp/boot.lisp, and random numbers are in lisp/random.lisp.

### Integers

- An integer is as long as it needs to be. ClaraOS sets no cap on the length of an integer.
- A fixnum fits 62 bits and a sign. Any other integer is a bignum (`LISP_BIGNUM`, kernel/lisp/integer.c).
- So EQL decides sameness. EQL, EQUAL, EQUALP, CASE and their hash tables compare bignums as numbers.
- MOST-POSITIVE-FIXNUM and MOST-NEGATIVE-FIXNUM are two DEFCONSTANTs in lisp/boot.lisp: 4611686018427387903
  and -4611686018427387904.
- A bignum is a sign and pieces of 32 bits, so plain C needs no `__udivti3`, which the kernel does not link.
- The header holds twice the piece count and the sign in the lowest bit. Pieces follow, lowest first.
- The highest piece is never zero.
- Arithmetic gives the right number or an error.
- All arithmetic functions take every integer. A count, an index and a code stay fixnums (`INTEGER`,
  builtin.c).
- Compiled code and code for the processor work in fixnums and call the primitive otherwise (kernel/lisp/vm.c,
  lisp/native.lisp).
- GENSYM's counter goes past the fixnums.

### Integer arithmetic

- Division is Knuth's algorithm D, GCD is Euclid's and ISQRT is Newton's. There is no Karatsuba.
- A result is cut to its length by `lisp_shorten` (heap.c). Making an object never collects.
- A full heap gives a STORAGE-CONDITION. Functions return NIL after a failure, and `lisp_integer_divide`
  returns 0.
- FLOAT gives the nearest float, ties to an even last bit. Past the largest float it is a
  FLOATING-POINT-OVERFLOW.
- A comparison rounds nothing: `(= (1+ (expt 2 70)) (float (expt 2 70)))` is NIL.
- EXPT with a power past the fixnums is a STORAGE-CONDITION, except for 0, 1 and -1.
- `(rem most-negative-fixnum -1)` is 0, as in SBCL.
- ClaraOS gives a STORAGE-CONDITION for `(ash 1 (expt 2 70))`, where SBCL signals a SIMPLE-ERROR.
- `(code-char (expt 2 70))` is NIL, as the standard says. SBCL signals a TYPE-ERROR.
- `(ash 0 (expt 2 70))` is 0. A bignum count or index acts as the largest fixnum.
- SBCL signals a TYPE-ERROR for some bignum counts and indexes.
- `(the fixnum (expt 2 70))` is the integer. THE checks nothing.

### A long sum

- integer.c has a break point, not a full safe point. The collector does not run of its own during a sum.
- The long loops of kernel/lisp/integer.c (product, division, printer, reader) check `given_up` once each row.
- The check reads one word, `lisp_attention`, which a tick of the timer sets. So Ctrl-C stops a long sum.
- The long product and the long division put their integers and their result on the value stack, where the
  collector finds them, and pass ASK 1 to `given_up`. So Ctrl-C there calls Lisp and the debugger offers
  CONTINUE (issue #742). No object moves, so the pieces that the sum reads stay put across a collection.
- A sum that gives up returns NIL with the error under way, as on a full heap.
- The break point leaves `lisp_attention` set while a thread unwinds. So every later sum on that way gives up
  at its first row.
- Other threads wait for a long sum. The manual says what waits.
- A thread that makes little runs during the sum, and the window manager is such a thread.
- The reader and the printer now put their objects on the value stack too, where the collector finds them,
  and pass ASK 1 (issue #753). A Ctrl-C at one of them offers CONTINUE, as it does at the product and the
  division. A thread that waits in `attend` for another thread's sum offers CONTINUE too, because it holds
  everything on the value stack at that point.

### The digits of an integer

- `lisp_integer_put` (kernel/lisp/integer.c) writes the digits. It gives back the string of digits and the
  copy of the integer that the division used.
- `lisp_integer_digits` gives back the copy and returns the string.
- `lisp_integer_digits` checks `given_up` before it makes room for the digits.
- The digits need a string, because they come out of the division with the last digit first.
- `digits_of` now roots the copy and the string on the value stack, where the collector finds them
  (issue #753). A collection can run there too, when Ctrl-C calls Lisp. No object moves, so the pieces
  that the printer reads stay put across it.

### The integer functions

- REALP, RATIONALP, COMPLEXP, SIGNUM, GCD, LCM, INTEGER-LENGTH, LOGCOUNT, LOGBITP, LOGTEST and the other LOG
  functions are in this set.
- LOGANDC1, LOGANDC2, LOGORC1, LOGORC2, LOGNAND, LOGNOR, LOGEQV, BOOLE, NUMERATOR, DENOMINATOR and CONJUGATE
  are in it too.
- The functions are Lisp in lisp/boot.lisp, on LOGAND, LOGIOR, LOGXOR, LOGNOT, ASH and REM.
- COMPLEXP, RATIONALP, NUMERATOR and DENOMINATOR are primitives.
- The sign of an integer goes on to the left: `(logbitp 100 -1)` is T and `(logbitp 100 5)` is NIL.
- GCD, LCM and ABS give integers past 63 bits as SBCL does, with Euclid's way and INTEGER-LENGTH in C.
- BOOLE's constants are SBCL's numbers, 0 for BOOLE-CLR to 15 for BOOLE-ORC2. Another number is a TYPE-ERROR.

### Bytes of an integer

- BYTE, BYTE-SIZE, BYTE-POSITION, LDB, LDB-TEST, DPB, MASK-FIELD and DEPOSIT-FIELD are Lisp in lisp/boot.lisp,
  over ASH.
- A byte specifier is a cons of the size and the position, as in SBCL. A bad size or position is a TYPE-ERROR.
- LDB and MASK-FIELD are places. SETF evaluates the byte specifier, then the forms of the place, then the
  value.
- SETF finds them by the property `%deposits`: DPB for LDB, DEPOSIT-FIELD for MASK-FIELD.
- INCF, ROTATEF, SHIFTF and PSETF use `%place`.
- SETF keeps a branch of its own for LDB and MASK-FIELD (`%field-place-p`). DEFINE-SETF-EXPANDER is there
  as well.
- The place inside LDB can be a GETF.

### PARSE-INTEGER

- PARSE-INTEGER is Lisp, in lisp/boot.lisp, so that SBCL can check it.
- A blank is the space, the tab, or one of the three that end a line or a page, as in SBCL.
- The digits are added with the sign, so the least integer can be read.
- A number too large for 63 bits is a bignum.
- With `:junk-allowed` the place returned is behind the last digit.
- Without `:junk-allowed`, the blanks after the number are skipped and the place is the end.
- A string that is not only an integer is a PARSE-ERROR, made with `%make-condition`.
- The PARSE-ERROR has words such as `found no integer in "seven"`.
- A wrong call, such as a bad radix, is a plain error and no PARSE-ERROR.

### Ratios

- A ratio is two integers.
- A division that does not come out even gives a ratio, in C (`LISP_RATIO`, kernel/lisp/rational.c).
- A ratio is always in lowest terms, with a denominator of 2 or more and the numerator's sign.
- So EQL decides the sameness of ratios.
- A product takes out common parts first (Knuth, volume 2, 4.5.1). rational.c has no safe point.
- Failures return NIL with a DIVISION-BY-ZERO or a STORAGE-CONDITION under way.
- `(/ 7 2)` is 7/2 and `(/ 2)` is 1/2.
- MAX and MIN give the argument as it is: `(max 1/2 0.3)` is 1/2, as SBCL.
- FLOOR, TRUNCATE, MOD and REM give an integer quotient and a rational remainder.
- A ratio meets a float as the nearest float. A comparison rounds nothing: `(= 1/3 0.33333334)` is NIL.
- RATIONAL is exact: `(rational 0.1)` is 13421773/134217728.
- RATIONALIZE follows SBCL's steps: `(rationalize 0.1)` is 1/10.
- `(expt 2 -3)` is 1/8. A ratio power gives a float: `(expt 4 1/2)` is 2.0.
- LOG follows SBCL 2.6.10's steps, with `LISP_FLOAT_LOG1P` in float.c for a ratio close to 1.
- EQUALP hashes a ratio that is exactly a double float as that float (`lisp_ratio_double`).
- RANDOM, EVENP, GCD, ISQRT, ASH and the bit functions refuse a ratio.
- `(sqrt -1/4)` is a complex number. The expected type of a TYPE-ERROR is REAL, as SBCL.

### Kinds of floats

- SINGLE-FLOAT is IEEE 754 binary32 and DOUBLE-FLOAT is binary64.
- SHORT-FLOAT and LONG-FLOAT are other names for them, as in SBCL.
- A single float is an immediate word, its 32 bits in the upper half (kernel/lisp/lisp.h).
- Two single floats are EQ exactly when EQL.
- A double float is a heap object of two words, a header and its 64 bits. The collector skips the bits.
- EQL, EQUAL, CASE and MEMBER compare double floats by bits. EQ does not.

### Float constants

- lisp/boot.lisp has thirty-two float DEFCONSTANTs: eight for each of SHORT, SINGLE, DOUBLE and LONG.
- The two epsilons are among the eight of each kind.
- A short float is a single float and a long float is a double float, so sixteen values have two names each.
- The file has the digits, such as `3.4028235e38`, and the reader makes the nearest float of each.
- An epsilon is the smallest float that changes 1.0 when added, or taken off for the negative one.
- SBCL has the same numbers.

### Float arithmetic

- kernel/lisp/float.c does the sums in integers, not with processor instructions. Nothing outside float.c
  knows how.
- A result is the nearest float, ties to even, as SBCL gives to the bit.
- Overflow signals FLOATING-POINT-OVERFLOW, division by zero DIVISION-BY-ZERO.
- Zero by zero signals FLOATING-POINT-INVALID-OPERATION. There is no infinity and no NaN.
- A result too small is no error. It is the nearest subnormal float or zero.
- FLOATING-POINT-UNDERFLOW and FLOATING-POINT-INEXACT stand below ARITHMETIC-ERROR, and nothing signals them.
- Reason: portable code expects zero from an underflow.
- An integer or a single float meets another float as the nearest float of the larger kind.
- Comparisons do not round: `(= 16777217 16777216.0)` is false.
- DOTIMES, NTH and other counts refuse a float as SBCL does.

### Division and rounding

- One C function divides for FLOOR, TRUNCATE, ROUND, CEILING and the four F forms: `quotient_and_remainder`
  (kernel/lisp/builtin.c).
- It takes the way to round (`enum lisp_rounding`, kernel/lisp/lisp.h) and what to give back.
- For rationals it does FLOOR, then one step up where needed (`rounded_up`). The sums are exact.
- ROUND goes up when twice the remainder is more than the divisor, or equal and the quotient odd.
- For floats `lisp_float_whole` (kernel/lisp/float.c) rounds the quotient four ways, as in SBCL.
- FLOOR, TRUNCATE, MOD and REM of floats go SBCL's way, in rounded steps. So `(floor 0.3 0.1)` is 3 and 0.0.
- FFLOOR, FCEILING, FTRUNCATE and FROUND give a double float when an argument is one, and a single float
  otherwise.
- A zero keeps the sign of the division: `(ftruncate -1 2)` is -0.0, as in SBCL.
- A quotient of two rationals that no single float holds is a FLOATING-POINT-OVERFLOW.

### A float taken apart

- DECODE-FLOAT, INTEGER-DECODE-FLOAT, SCALE-FLOAT, FLOAT-SIGN, FLOAT-DIGITS, FLOAT-PRECISION and FLOAT-RADIX
  are in C.
- They use what `unpack` (kernel/lisp/float.c) makes: a sign, a fraction and a power of two.
- Where the standard leaves an answer open, each gives SBCL 2.6.10's answer.
- One table in float.c has the bits of each kind. `lisp_float_decode` gives a whole number and a power of two.
- A zero has the power 0 and keeps its sign: `(decode-float -0.0)` gives 0.0, 0 and -1.0.
- A subnormal has fewer bits: `(integer-decode-float 1.0e-45)` gives 1 and -149.
- FLOAT-PRECISION of that float is 1, and of a zero 0.
- SCALE-FLOAT rounds with `pack` to the nearest float, ties to even: `(scale-float 1.5 -149)` is 3.0e-45.
- SBCL 2.6.0 cuts the bits and answers 1.0e-45.
- A SCALE-FLOAT that is too large is FLOATING-POINT-OVERFLOW. A SCALE-FLOAT that is too small is a signed
  zero.
- A power beyond 4,000 either way counts as 4,000, so a big integer power never wraps.
- FLOAT-SIGN with a double float on either side gives a double float, as in SBCL.
- Each function wants a FLOAT. `(float-radix 1)` is a TYPE-ERROR.

### Roots, powers and angles

- The functions are SQRT, EXP, LOG, EXPT with a float, SIN, COS, TAN, PI and ISQRT.
- ClaraOS takes SBCL's steps (src/code/irrat.lisp).
- kernel/lisp/float.c takes the place of the C library and gives the nearest double float.
- An integer becomes a single float before EXP, SIN, COS and TAN, and a double float before SQRT and LOG.
- A single-float answer is SBCL's. A double-float answer can differ where SBCL's host library is not nearest.
- Tests compare to the digit.
- The work uses 192 bits and a power of two. EXP, LOG, the power and the angles sum series.
- SIN, COS and TAN reduce with 2 / pi to 1,408 bits.
- An answer with sixty zero or one bits after a float is that float. So ties go to even.
- SQRT is exact.
- The root or log of a negative number is a complex number.

### The arcs and the hyperbolic functions

- ASIN, ACOS, ATAN, SINH, COSH, TANH, ASINH, ACOSH and ATANH are nine rows in `lisp_primitives`.
- The double float function is in kernel/lisp/float.c. SBCL's steps around it are in kernel/lisp/builtin.c.
- Each is worked out to 192 bits, in forms that keep digits close to zero and close to 1.
- ASIN and ACOS use `angle_between` with the root of (1 - x)(1 + x).
- SINH below a quarter is its series.
- `great_root` gives the root of a `struct great`: 64 bits one at a time, then two Newton steps.
- A rational becomes a single float first, as in SBCL's `handle-reals`: `(asin 1/2)` is 0.5235988.
- ATAN of two numbers wants both real. The angle runs from minus pi to pi, with zero signs as in C's `atan2`.
- Outside the real range the answer is a complex number: `(asin 2)` is `#C(1.5707964 -1.3169578)`.
- A complex argument goes through SBCL's steps, which are Kahan's (1987).
- Single float sums are done in single floats, so single float answers match SBCL bit for bit.
- The sign of a zero chooses the side of a cut.
- `arc_of_quotient` gives a signed half of pi for a division by a float zero. SBCL gets an infinity there.
- ATANH of 1 or -1 is a DIVISION-BY-ZERO. A SINH or COSH that is too large is a FLOATING-POINT-OVERFLOW.
- A double float can differ from SBCL in its last digit. Here each function gives the nearest float.
- In a complex answer, the double floats can differ by one to three last places.

### Complex numbers

- COMPLEX makes a complex number of any two real numbers.
- Where one part is a float, COMPLEX makes the other a float of its kind, a double float where either is.
- Two rationals with an imaginary part of 0 give the real part itself: `(complex 1 0)` is 1.
- No complex number is the same number as a rational, so EQL says what `=` says of two exact numbers.
- A float beside a float zero stays complex: `#C(1.5 0.0)`, as the standard and SBCL say.
- REALPART and IMAGPART give the two parts. REALPART of a real number gives the number.
- IMAGPART of a real number is `(* 0 number)`, so a negative float gives -0.0. SBCL answers 0.0.
- COERCE makes a complex number of a real number for a complex type, with float parts where the type asks for
  floats.
- `(coerce 1 'complex)` is 1, since no complex number is a rational.
- `(coerce -1.0 'complex)` is `#C(-1.0 0.0)` as in SBCL, and COMPLEX with one argument also.
- lisp/clos.lisp does not use IMAGPART there.
- CONJUGATE turns the sign of the imaginary part.
- The words of an error are this system's own.

### Sums of complex numbers

- The complex sums are in C, in kernel/lisp/builtin.c, beside the sums of real numbers.
- Reason: `+`, `-`, `*` and `/` are primitives that look at the kind of each number already.
- Sums in lisp/boot.lisp would slow each fixnum `+` of walked code.
- The sums follow SBCL's TWO-ARG-+, -, * and / (src/code/numbers.lisp) step by step.
- So a float is the same as SBCL's to the last digit.
- A complex number and a real number add part by part, the real one beside the integer 0.
- For example, `(+ #C(1 2) 1.5)` is `#C(2.5 2.0)`.
- A complex number times a real number multiplies each part: `(* 0 #C(1.0 2.0))` is `#C(0.0 0.0)`.
- Division by a complex number uses Smith's way, by the larger of the divisor's two parts first.
- A sum of complex numbers with rational parts is exact.
- It gives a rational where no imaginary part is left: `(* #C(0 1) #C(0 1))` is -1.
- After a failure a step returns NIL with the error under way, and the steps after it do nothing.
- `+`, `-`, `*`, `/`, `1+`, `1-`, `=`, `/=` and ZEROP take a complex number.
- `<`, `>`, `<=`, `>=`, MAX, MIN, PLUSP, MINUSP, FLOOR, TRUNCATE, MOD, REM, FLOAT, RATIONAL and RATIONALIZE
  refuse a complex number.
- The refusal is a TYPE-ERROR whose expected type is REAL.
- MAX and MIN with one argument check it: `(max 'a)` and `(max #C(1 2))` are a TYPE-ERROR, as in SBCL.

### Functions of complex numbers

- ABS of a complex number with rational parts is a single float, the root of the sum of the squares.
- ABS of a complex number with float parts is the nearest float to that root, of the parts' kind.
- `lisp_float_hypotenuse` (float.c) makes ABS. Its two squares are exact in 192 bits.
- So a part as large as 1e30 does not overflow.
- PHASE of a real number is 0, or pi below zero. It is a float of the number's kind, and a single float for a
  rational.
- `(phase -0.0)` is pi, as in SBCL.
- PHASE of a complex number is the angle of the point of its parts, from `lisp_float_arctangent` (float.c).
- That angle is the nearest float.
- SIGNUM of a complex number is the number at the same angle that is 1 away from zero. A zero comes back as it
  came.
- CIS gives the cosine and the sine of an angle as a complex number.
- SQRT of a real number below zero has the root of the number without its sign as the imaginary part.
- For example, `(sqrt -4)` is `#C(0.0 2.0)`.
- SQRT of a complex number is the principal root, in Kahan's way as SBCL's COMPLEX-SQRT (src/code/irrat.lisp).
- LOG of a real number below zero is the logarithm without its sign beside pi.
- For example, `(log -1)` is `#C(0.0 3.1415927)`.
- LOG of a complex number is the logarithm of its size beside its angle, as SBCL's COMPLEX-LOG.
- LOG with a base follows SBCL's steps: `(log -8 2)` is `#C(3.0 4.53236)`.
- EXP of a complex number is e to the real part, times the cosine and the sine of the imaginary part.
- SIN, COS and TAN take a complex number. They use SINH, COSH and TANH, as in SBCL.
- A double float can differ from SBCL in its last digit.
- SBCL uses the C library's `hypot`, `atan2`, `cos`, `sin`, `log` and `pow`.
- ClaraOS makes each of those the nearest double float, or SBCL's steps over such floats.
- A single float is made of the double float, and is the same as SBCL's.
- `(isqrt #C(4 1))` is a TYPE-ERROR whose expected type is `(INTEGER 0)`, where SBCL says UNSIGNED-BYTE.

### EXPT

- EXPT follows the cases of SBCL's EXPT (src/code/irrat.lisp).
- EXPT of a complex number with rational parts to an integer is exact, made of squares: `(expt #C(0 1) 2)` is
  -1.
- EXPT of a real number below zero to a power that is no whole number turns the unsigned power.
- It turns it by the power times pi: `(expt -8 1/3)` is `#C(1.0 1.7320508)`.
- EXPT of a complex number to a rational power is the power of its size, turned by the power times its angle.
- Any other EXPT is e to the power times the logarithm of the base.

### Random numbers

- RANDOM uses a generator with a state, not the entropy device.
- `*RANDOM-STATE*` holds the state. MAKE-RANDOM-STATE makes a new one or a copy, and a copy draws the same
  numbers.
- A state is a world object. Two machines from one image draw the same numbers, so a key is never made with
  RANDOM.
- `(make-random-state t)` takes 256 bits from the entropy device, which lisp/random.lisp announces with
  CLARA:PROVIDE-ENTROPY.
- Otherwise a state begins from the time of day, the timer ticks and a count of states.
- The first `*RANDOM-STATE*` begins from the clock this way, since lisp/boot.lisp makes it before the
  entropy device is found. `clara.random:start` begins it anew from the device once found (issue #416).
  It does this only while the state is still that first object, with the words it began with. A state
  already drawn from or set goes on as it was.
- The generator is xoshiro256\*\*, seeded by SplitMix64. SBCL has the Mersenne Twister.
- A state is a structure of eight slots of half a word. The rule is in C (kernel/lisp/builtin.c).
- RANDOM throws away biased draws, and never returns the limit of a float.
- `%read-random-state` checks each slot: an integer from 0 to 4294967295. Each other value is a TYPE-ERROR.
- The printer writes a random state in the same form as SBCL.

### ARITHMETIC-ERROR-OPERATION and ARITHMETIC-ERROR-OPERANDS

- ARITHMETIC-ERROR has two slots, and a division by zero fills them.
- The slots name the function that the program called. `(floor 7 0)` says FLOOR and `(7 0)`.
- `(/ 6 3 0)` says / and `(2 0)`, the division that failed.
- SBCL says / for FLOOR and MOD of integers, its inner division for a ratio, and NIL for a float on a Mac.
- Reason: a handler that reads the two slots wants what the program wrote. So ClaraOS says that for every kind
  of number.
- A primitive that divides calls `lisp_dividing(a, b)` before it begins.
- Code that finds the zero, among integers, ratios or floats, calls `lisp_division_by_zero()`.
- `lisp_division_by_zero()` fills both slots when the record is the running primitive's, and neither slot when
  it is not.
- So the code that finds the zero need not know its caller.
- A primitive that never recorded cannot report another's numbers.
- EXPT is written in Lisp over /. It makes the condition with EXPT and `(0 -1)` for `(expt 0 -1)`, as SBCL
  does.
- An overflow, and a division by zero that a float's own function finds, such as `(log 0)`, give NIL in both
  slots.
- The substrate makes those conditions with no slots. So the two readers are written by hand and answer NIL
  for a missing slot.

## Objects, types and conditions

This part is CLOS with its classes, generic functions, methods, method combinations and metaclasses. It also
holds structures, types, SUBTYPEP, conditions, handlers, restarts, the debugger and TRACE. The Lisp files are
lisp/clos.lisp for objects and types, lisp/boot.lisp for conditions and restarts, and lisp/repl.lisp for
the debugger, with C in kernel/lisp/builtin.c.

### Where the object system lives

- CLOS is Lisp in lisp/clos.lisp, not in the substrate. Instances, classes and methods are structures. The
  heap has no kind for them.
- The substrate gives `%type-of`, a printer that asks Lisp, SYMBOL-MACROLET, and a structure word in each
  function.
- Its names are COMMON-LISP symbols.
- lisp/clos.lisp also loads in SBCL, and can name `cl::%make-condition` only at its top. So `wrong-program` is
  the 25th function there, after `condition-type-slots` (issue #300) moved it one place down.
- lisp/host/objects.lisp gives SBCL a PROGRAM-ERROR type with the same text.
- The class of a name is the property `clara.clos::%class` of the symbol.
- The key of a method combination is `clara.clos::%method-combination`.
- No symbol of COMMON-LISP has a property below a symbol of COMMON-LISP or a keyword (CLHS 11.1.2.1.1).

### Instances and redefined classes

- An instance is a structure of three slots: its class, its slot names in value order, and a vector of values.
- The vector is separate because heap objects neither move nor grow.
- At its next use an instance sees that its names differ from its class, and gets a new vector.
- Kept slots keep their values. Removed slots go. New slots begin as the class says.
- "Use" is a slot access or a generic function call with the instance. The standard asks only the first. SBCL
  and ClaraOS do both.
- A class does not know its subclasses. A global number, `*epoch*`, goes up at each class redefinition.
- A class keeps the number at which it computed its precedence list and slots. A generic function keeps it for
  its effective methods.
- Reason: a subclass list must stay correct when an application package is unloaded, and nothing can say when.
- A class is worked out again when next looked at after any redefinition.
- A slot that was shared and is local keeps the shared value (CLHS 4.3.6.1). The class keeps its earlier
  layout for that.

### Update for a redefined class

- An update ends in UPDATE-INSTANCE-FOR-REDEFINED-CLASS with the new slot names, the discarded names, and a
  property list of discarded values.
- A program method can carry a value over from a discarded slot.
- When that call does not return, the instance goes back, and the next access updates it again. SBCL does the
  same.
- The lists are in the slot order of the class. SBCL reverses them.
- An unbound discarded slot is in the discarded list, as the standard says. SBCL leaves it out.
- A kept unbound slot stays unbound, as the standard says. SBCL fills it as new.
- MAKE-INSTANCES-OBSOLETE moves the number. The class keeps the number of the request, and takes a new names
  vector at its next computation.
- It also reaches all subclasses, as in SBCL. An instance made afterwards is not updated. SBCL updates it as
  it is made.

### CHANGE-CLASS

- CHANGE-CLASS keeps the same structure, with another class, other names and another vector.
- A local slot of the new class keeps the value of the old slot of that name, also when the old slot was
  shared.
- Then UPDATE-INSTANCE-FOR-DIFFERENT-CLASS gets the old and the new instance. Its system method fills new
  slots as SHARED-INITIALIZE does.
- The old copy is a second instance of three words, with the old class, names and vector. Nothing is copied.
- The old copy is in the heap. SBCL gives it dynamic extent.
- Only an instance of a DEFCLASS class can change class, and only to such a class. A class is no such
  instance.
- When UPDATE-INSTANCE-FOR-DIFFERENT-CLASS does not return, the old class, names and vector come back. SBCL
  does the same.

### Initargs and keyword checks

- The keywords of CHANGE-CLASS come from the methods of UPDATE-INSTANCE-FOR-DIFFERENT-CLASS and
  SHARED-INITIALIZE.
- An update takes those of UPDATE-INSTANCE-FOR-REDEFINED-CLASS and SHARED-INITIALIZE.
- REINITIALIZE-INSTANCE takes its own and those of SHARED-INITIALIZE.
- MAKE-INSTANCE refuses a keyword that fills no slot and that no INITIALIZE-INSTANCE or SHARED-INITIALIZE
  method takes.
- MAKE-INSTANCE and CHANGE-CLASS signal a PROGRAM-ERROR for a keyword with no value and for a keyword that no
  slot and no method takes.
- `check-pairs` in SHARED-INITIALIZE refuses a keyword with no value and a key that is no symbol. SBCL accepts
  the second.
- SHARED-INITIALIZE does not ask whether a slot takes the keyword, because a program can call it with keywords
  of its own methods.
- Other generic function calls refuse keywords that no applicable method and no DEFGENERIC names (standard
  7.6.5).
- In a call, a keyword that no method accepts and an odd number of keyword arguments are PROGRAM-ERRORs.
- `:allow-other-keys` true, the first time, or &ALLOW-OTHER-KEYS in a method or the generic function, lifts
  the check.
- The check wraps the effective method (`effective`), only when the generic function or an applicable method
  says &KEY.
- The built-in instance functions say `&key &allow-other-keys`. `check-initargs` checks their keywords against
  the slots.
- A generic function that DEFMETHOD makes takes `(thing &key)`, without the method keywords, as SBCL does.
- `check-method` checks parameter congruence by count, by `&rest` and `&key`, and by the keywords
  (`goes-with-p`).

### Shared slots

- `begin-shared` takes the initform of a shared slot from the most specific class that gives one (CLHS 7.5.3).
- `fill-slots` fills a shared slot with no value when a program calls SHARED-INITIALIZE or
  INITIALIZE-INSTANCE.
- MAKE-INSTANCE does not fill shared slots (CLHS 7.1.4).
- `make` binds `*made*` to the new instance, and `fill-slots` passes over its shared slots.

### Built-in classes

- The built-in classes are those of the standard, plus FIXNUM and BIGNUM below INTEGER.
- The substrate says INTEGER, and `class-of-kind` (lisp/clos.lisp) makes FIXNUM of it. A longer integer is a
  BIGNUM (`%TYPE-OF`).
- RATIO is a class below RATIONAL, beside INTEGER.
- FLOAT is a class below REAL, with SINGLE-FLOAT and DOUBLE-FLOAT below it.
- The class COMPLEX is below NUMBER, beside REAL. A method can take it.
- The class of `#C(1.0 2.0)` is COMPLEX. SBCL has its own classes below COMPLEX for the two kinds of floats.
- BIT-VECTOR is a class below VECTOR.
- STANDARD-METHOD and METHOD are below STANDARD-OBJECT, as in SBCL. A method stays a structure.
- DEFSTRUCT types and condition types are classes, made at the first request.
- A thread, a lock and an event are each a built-in class below T, since #489. TYPE-OF gives CLARA:THREAD,
  CLARA:LOCK or CLARA:EVENT, and a method can specialize on any of the three.
- Only a DEFCLASS class can have a subclass. STANDARD-OBJECT and STANDARD-CLASS are the only system classes
  that DEFCLASS can extend.
- STANDARD-CLASS and STANDARD-OBJECT cannot be defined again.

### Class names and FIND-CLASS

- CLASS-NAME is a generic function with one method that calls `class-proper-name`.
- The object system calls `class-proper-name`, the reader of a slot of the class structure, also before the
  object system is complete.
- The slot of the class structure is `proper-name`, so that DEFSTRUCT makes no function named `class-name`.
- `(setf class-name)` changes that slot only. FIND-CLASS does not find the class under the new name, as in
  SBCL.
- After `(setf class-name)`, TYPE-OF gives the class itself, as for a class with no name.
- The object system reads the name of a class from its slot. A program's method for CLASS-NAME does not change
  DEFCLASS.
- `(setf find-class)` writes the table that FIND-CLASS reads. NIL takes the name out of the table.
- The class keeps its CLASS-NAME after `(setf find-class)`, as the standard says.
- `(setf find-class)` is the check. An object that is no class and not NIL is a TYPE-ERROR.
- A program can give a class of the system, such as INTEGER, a different class. SBCL has a package lock for
  this, and ClaraOS has none.

### A class before its superclass

- For a name without a class, `class-above` gives DEFCLASS a CLARA.MOP:FORWARD-REFERENCED-CLASS with the name
  and nothing else, as in SBCL.
- The stand-in is only in the direct superclasses of the class that named it.
- FIND-CLASS gives the stand-in back, as SBCL does, so a method can take it for a parameter (issue #621).
  FIND-CLASS still signals its error for a name that no class waits for.
- A class that waits still has no instances: `fresh` and `a-class` reject it.
- SUBTYPEP answers for a class that waits, from the classes it is known to be a kind of: `T T` when a defined
  class above it shows the other side, `NIL NIL` otherwise. It never errors and never finalizes the waiting
  class (issue #621).
- `finalize` calls `missing-above` first, at the first use of the class.
- `missing-above` replaces each stand-in with the class of that name when there is one.
- When a superclass is still not there, `refuse-waiting` makes the error from that name.
- So a new class does not tell other classes that it is there, and a class does not know its subclasses.
- The DEFCLASS checks happen when ClaraOS calculates the class the first time.
- Those checks are a structure or built-in class as superclass (`check-above`), the metaclass (`check-meta`),
  and the class sequence.
- So the first MAKE-INSTANCE names an error that DEFCLASS named before.
- A second definition can make a class wait. Its instances stay as they are.
- ClaraOS updates such instances when the class can be used again, with the same count that updates each
  instance.
- A class with `:metaclass` can wait too (issue #621). The plain ENSURE-CLASS, CLARA.MOP:ENSURE-CLASS and the
  SHARED-INITIALIZE that DEFCLASS runs all resolve superclasses through `class-above`, which gives a stand-in
  in place of an error.

### Metaclasses

- DEFCLASS takes `:metaclass` with a kind of STANDARD-CLASS. Other class options go to the metaclass as
  keywords.
- The protocol has VALIDATE-SUPERCLASS, ENSURE-CLASS, ENSURE-CLASS-USING-CLASS, FINALIZE-INHERITANCE and the
  COMPUTE- functions for precedence, slots and default initargs.
- It has SLOT-VALUE-USING-CLASS, its SETF, SLOT-BOUNDP-USING-CLASS, SLOT-MAKUNBOUND-USING-CLASS,
  CLASS-PROTOTYPE and CLASS-FINALIZED-P.
- MAKE-INSTANCE and ALLOCATE-INSTANCE are generic functions.
- Classes, slots and generic functions are metaobjects of a program, since issues #565 and #566. A class of
  methods or of dependents is not there.
- A class whose class is STANDARD-CLASS itself never goes through the protocol.
- DIRECT-SLOT-DEFINITION-CLASS and EFFECTIVE-SLOT-DEFINITION-CLASS are generic functions too (issue #565). A
  class of classes names a kind of slot with a method of one of them.
- A slot of a program's kind is an instance of the class that DIRECT-SLOT-DEFINITION-CLASS or
  EFFECTIVE-SLOT-DEFINITION-CLASS names, kept beside the structure SLOT, as CLASS-SELF is kept beside a class
  (issue #565). A slot of a class whose class of classes names no kind of its own stays the structure it is,
  and pays nothing more.
- CLARA.MOP:STANDARD-INSTANCE-ACCESS reads a slot of an instance by its location, the number that
  SLOT-DEFINITION-LOCATION gives. Its SETF writes the slot the same way (issue #565).
- A program defines its own class of generic function with the metaclass
  CLARA.MOP:FUNCALLABLE-STANDARD-CLASS, named from `:generic-function-class` of DEFGENERIC (issue #566). A
  call of it goes through the function that CLARA.MOP:COMPUTE-DISCRIMINATING-FUNCTION makes, remade whenever
  its methods change.
- CLARA.MOP:SET-FUNCALLABLE-INSTANCE-FUNCTION sets that function by hand. CLASS-OF and SLOT-VALUE give the
  program's class and its slots, through a SELF instance beside the structure, as #565 keeps a slot's own
  fields beside it.
- A method is still of one kind, STANDARD-METHOD. `:method-class` refuses any other class, because a method
  is a structure with no slots of its own (issue #566).
- The protocol also has CLARA.MOP:COMPUTE-APPLICABLE-METHODS-USING-CLASSES, COMPUTE-EFFECTIVE-METHOD and
  MAKE-METHOD-LAMBDA, each a generic function with a default method (issue #566).
- CLARA.MOP:READER-METHOD-CLASS and WRITER-METHOD-CLASS name the classes of a slot's reader and writer
  methods, CLARA.MOP:STANDARD-READER-METHOD and STANDARD-WRITER-METHOD, below STANDARD-METHOD (issue #566).
  DEFCLASS still makes each accessor method a STANDARD-METHOD, not an instance of either.
- While MAKE-INSTANCE has only its two own methods, it does their work itself, with no generic dispatch.
- A class keeps three more fields: `metaclass`, `self` (an instance with the slots of the metaclass) and
  `meta` (its instances are classes).
- Reason: with every class an instance with slots, as in SBCL, every class reader in lisp/clos.lisp becomes a
  slot look.
- A generic function always gets the class. `self` never leaves the file.
- FINALIZE-INHERITANCE runs more often than in SBCL, because a class is worked out again after any
  redefinition.
- CLASS-FINALIZED-P is true of every class but a stand-in and a class that waits for a class above it.
- A redefinition with another `:metaclass`, or CHANGE-CLASS of the class itself, gives it the other
  metaclass, through CHANGE-METACLASS. The class stays the object that it is: its instances, its subclasses
  and its methods go on with it (issue #567).
- CHANGE-METACLASS carries a slot that both metaclasses have, and begins a slot that is new to the class from
  the other metaclass's initform. It calls no UPDATE-INSTANCE-FOR-DIFFERENT-CLASS method (issue #567,
  Decision 6): the class's instance beside it (`self`) is itself a class of a metaclass, and the default
  method would call SHARED-INITIALIZE on it, which the class's own SHARED-INITIALIZE `:after` would take for
  a class and fail on.
- Keywords given to CHANGE-CLASS of a class are ignored: the other metaclass's slots are carried by name, not
  run as MAKE-INSTANCE runs them (issue #567, Decision 7).
- A redefinition cannot make instances into classes, or the reverse. SBCL lets it.
- The system checks what COMPUTE-SLOTS, COMPUTE-CLASS-PRECEDENCE-LIST or COMPUTE-DEFAULT-INITARGS methods
  give, and refuses what the class cannot keep.
- A `:metaclass` class with no superclass is refused until the program writes a VALIDATE-SUPERCLASS method, as
  in SBCL.

### Readers of the metaobject protocol

- 29 protocol readers are in the package CLARA.MOP, as SBCL has SB-MOP.
- They are not in CLARA.CLOS because six names there are cached class readers, such as
  `class-precedence-list`.
- The CLARA.MOP readers ask the class as it is now. An EQL specializer is `(eql object)`.
- CLASS-DIRECT-SLOTS, CLASS-SLOTS and the SLOT-DEFINITION-* readers look at a slot's structure or at the
  instance beside it, whichever the slot is of (issue #565).
- CLARA.MOP:INTERN-EQL-SPECIALIZER interns an EQL specializer as one object, the same one for EQL objects
  (issue #566). CLARA.MOP:SPECIALIZER-DIRECT-METHODS takes that object, and CLARA.MOP:EQL-SPECIALIZER-OBJECT
  reads it back.
- One slot structure, `#<SLOT OWNER>`, serves direct and effective slots. Its `:type` is checked against
  nothing.
- `class-direct-subclasses`, `specializer-direct-methods` and `specializer-direct-generic-functions` scan the
  classes and the generic functions that are there, at the time a program asks, instead of a kept list (issue
  #300). A class still does not keep its subclasses: such a list would name a class that a package unload took
  away, and keeping it right would cost every definition a look.
- `generic-function-declarations` always gives NIL: the file keeps no declarations of a generic function, and
  DEFGENERIC's `:declare` is ignored (issue #300, Decision 4).

### Dependents (issue #568)

- A class and a generic function each keep a list of dependents: a class in its own field, a generic function
  in the structure that its function carries.
- CLARA.MOP:ADD-DEPENDENT and CLARA.MOP:REMOVE-DEPENDENT add a dependent and take one off, by EQ.
  ADD-DEPENDENT dedups with PUSHNEW. CLARA.MOP:MAP-DEPENDENTS calls a function with each dependent.
- CLARA.MOP:UPDATE-DEPENDENT is a generic function with no method of its own. A program writes a method for
  it, for its own class of classes or generic functions, or for any.
- `define-anew` calls UPDATE-DEPENDENT with no initargs when a class is defined again. `define-method` calls
  it with the symbol ADD-METHOD and the method when a generic function gets one.
- The system calls UPDATE-DEPENDENT for those two changes only. SBCL also calls it on REMOVE-METHOD,
  REINITIALIZE-INSTANCE of a class and `(setf class-name)`, which ClaraOS does not.
- A class or a generic function with no dependent pays one look and no more.

### The generic function is a function

- A generic function is the function called under its name. It hands DISPATCH the arguments in a list.
- The function carries a structure with the name, the parameters, the methods and the effective methods.
- `%FUNCTION-STRUCTURE` and `%SET-FUNCTION-STRUCTURE` read and write the word.
- `%TYPE-OF` gives the structure type, so CLASS-OF gives STANDARD-GENERIC-FUNCTION, a GENERIC-FUNCTION and a
  FUNCTION.
- It prints through PRINT-OBJECT as `#<STANDARD-GENERIC-FUNCTION AREA (2)>`. A substrate error prints
  `#<FUNCTION AREA>`.
- A call does not look at the word. The evaluator, the virtual machine and processor code call it as before.
- DEFGENERIC, NO-APPLICABLE-METHOD and NO-NEXT-METHOD give programs the function. The structure stays inside
  lisp/clos.lisp.
- DEFGENERIC, DEFMETHOD and ENSURE-GENERIC-FUNCTION evaluate one `maker-form`, so the function has its name in
  a backtrace.

### Dispatch and argument counts

- The effective method is a function of the argument list, cached under the classes of as many arguments as
  any method looks at.
- With an EQL method nothing is cached, and dispatch is computed at each call.
- `too-few` (lisp/clos.lisp) signals a PROGRAM-ERROR that says "1 argument".
- `dispatch` does that check before it looks at the kept calls.
- `too-many` counts the arguments only when no method fits, before NO-APPLICABLE-METHOD. A call that has a
  method pays nothing.
- A method that fits refuses too many arguments itself.
- SBCL signals the error for no applicable method on its first such call. ClaraOS signals the PROGRAM-ERROR.

### One function for each name

- DEFMETHOD or DEFGENERIC for a name with a function or a macro is refused, as SBCL does.
- FMAKUNBOUND removes the function, macro or generic function of a symbol or (SETF symbol). It refuses a
  system name.
- FMAKUNBOUND removes a generic function with all its methods.
- A DEFUN replaces a generic function without a word. SBCL warns.
- A class that names an ordinary function as an accessor is refused before any change. SBCL defines the class
  first.

### Method combinations

- STANDARD runs :AROUND, :BEFORE, the most specific primary with CALL-NEXT-METHOD, then :AFTER.
- A method that names CALL-NEXT-METHOD or NEXT-METHOD-P gets the argument list and its method chain first.
  Only it makes a closure.
- The nine built-in combinations are `+`, `and`, `append`, `list`, `max`, `min`, `nconc`, `or` and `progn`.
- DEFINE-METHOD-COMBINATION has the short form and the long form.
- Each combination except STANDARD makes a form, such as `(+ (call-method one) (call-method other))`, with
  CALL-METHOD and MAKE-METHOD.
- That form is compiled into a function, cached under the method list. With an EQL method it is evaluated at
  each call.
- STANDARD has no form. Its effective method is made of closures, because nearly every call uses it.
- A redefined combination moves the class number, so all effective methods are computed again.
- The ten initial combinations cannot be defined again. No COMMON-LISP symbol can name a new one.
- DEFGENERIC holds the arguments against the lambda list of the combination before a call needs them.
- An error of the forms of the combination passes through.

### Methods that do not agree with their combination

- The call, not the definition, rejects a method that does not agree with its method combination, and names
  it.
- Reason: the standard says the error occurs when the system combines the methods, and SBCL waits for the
  call.
- DEFMETHOD compares the lambda list with the generic function and does not examine the qualifiers
  (`check-method`).
- `misplaced` names the method when the system combines the methods of a call.
- `short-form` calls `misplaced`, and `sorted-into` calls it for the long form.
- `standard-effective` calls `misplaced` for a method with a different qualifier, or with two.
- Only a call that the method is applicable to is an error. The other calls of the generic function are
  correct.
- A second DEFGENERIC removes the methods that have no place under its combination. SBCL and the standard keep
  them.
- Reason: a world made again from the text refuses those methods as they load.

### DEFGENERIC again

- DEFGENERIC without an option goes back to STANDARD and left-to-right `:argument-precedence-order`. SBCL
  keeps the combination.
- Reason: a world made again from the kept text has what the last form says.
- A generic function keeps the methods of its DEFGENERIC in the slot `own`.
- The macro makes `(own-method 'name (defmethod ...))` of each `:method` option.
- `define-generic` calls `forget-own-methods` before it compares the parameters with the methods that stay.
- So the methods of an earlier DEFGENERIC `:method` go, and a new DEFGENERIC can change the parameters, as in
  SBCL.
- A method of DEFMETHOD stays. A class does the same with the methods of its slots (`forget-accessors`).

### Methods by hand

- The generic function is the function: FIND-METHOD, REMOVE-METHOD and ADD-METHOD take `#'area`. `kept-by`
  finds the structure.
- ADD-METHOD, FIND-METHOD, REMOVE-METHOD, METHOD-QUALIFIERS and FUNCTION-KEYWORDS are generic functions with
  one method each.
- A method remembers its last generic function. `method-home` asks that list whether it is still a member.
- `clara.mop:method-generic-function` gives NIL for a method that was taken out, as in SBCL.
- DEFINE-METHOD is `check-method` and `install-method` around MAKE-STANDARD-METHOD. DEFMETHOD uses it, and
  ADD-METHOD calls `check-method` and `install-method` itself.
- `program-method-p` finds a second method of ADD-METHOD or REMOVE-METHOD that a program gave.
- DEFMETHOD calls a program's method of ADD-METHOD and of REMOVE-METHOD. Without one, DEFMETHOD calls no
  generic function.
- ADD-METHOD runs first, and calls REMOVE-METHOD for the method that the new method replaces, as in the
  Metaobject Protocol.
- A program's method for CLASS-NAME and the four others is for the program's own calls.
- ADD-METHOD of a method already there does nothing. SBCL refuses it.
- ENSURE-GENERIC-FUNCTION without `:lambda-list` gives `unsaid` parameters. The first method says them.
- ENSURE-GENERIC-FUNCTION changes only what its keywords name. A new `:lambda-list` resets
  `:argument-precedence-order` to left to right.
- A `:documentation` that is no text and an incomplete `:argument-precedence-order` are refused. SBCL takes
  both.
- `:method-combination` takes a method combination and no list.
- FUNCTION-KEYWORDS reads the lambda list of the method and gives the keyword of each `&key` parameter, also
  for the form `((:sea c))`.

### Errors of definitions

- A DEFCLASS or DEFGENERIC with an incorrect form is a PROGRAM-ERROR.
- An error with its cause in the world stays a plain error.
- Examples of plain errors: a class that is not there, an impossible class sequence, a metaclass that does not
  accept the superclass.
- A DEFMETHOD whose parameters do not agree with the generic function's `&rest`, `&key` or keywords
  (`goes-with-p`) is a plain error too, a SIMPLE-ERROR, not a PROGRAM-ERROR (issue #298, Decision 1). The
  ANSI suite asks only for any `error` there.
- ClaraOS rejects `:allocation :nowhere`. SBCL makes the class, and the slot has no storage.
- `missing` (lisp/clos.lisp) signals a CELL-ERROR for FIND-CLASS, an unknown type, a method combination and a
  waiting class.

### Structures

- DEFSTRUCT does `:conc-name`, `:constructor`, `:copier`, `:predicate`, `:include`, and `:read-only` for a
  slot.
- `:print-function` and `:print-object` become a method of PRINT-OBJECT, so they need the object system.
- A slot's `:type` is enforced, since #420. The constructor and what writes the slot signal a TYPE-ERROR for
  a value of another type, once lisp/clos.lisp has loaded TYPEP. A structure that the system defines before
  then holds no check, and a slot with no `:type` costs nothing.
- A BOA constructor leaves a slot unset, with no default and no type check, when the slot's name is a bare
  `&aux` variable with no value form (issue #420). An `&optional` or `&key` slot with no value still takes
  the slot's default, which is checked.
- An unknown option is an error.
- `(:type list)` or `(:type vector)` gives a structure that is a plain list or vector.
- The layout is on the property list under `%TYPED`, apart from `%STRUCTURE`.
- `:named` puts the name after the `:initial-offset` elements.
- SLOT-VALUE, its SETF, SLOT-BOUNDP, SLOT-EXISTS-P and WITH-SLOTS work for a structure and for a condition.
- `(setf slot-value)` writes a read-only slot of a structure, as in SBCL. SLOT-MAKUNBOUND on a structure is an
  error.

### MAKE-LOAD-FORM

- MAKE-LOAD-FORM is generic, with the four methods of the standard. A class gives `(find-class 'name)`, the
  others an error.
- COMPILE-FILE asks MAKE-LOAD-FORM.
- MAKE-LOAD-FORM-SAVING-SLOTS gives `(allocate-instance (find-class 'name))` and a PROGN that fills the bound
  slots.
- ALLOCATE-INSTANCE makes a structure too, with NIL in every slot.
- `clara.clos::set-structure-slot` sets the slots of a structure, read-only slots too.

### DOCUMENTATION and DESCRIBE

- Classes, slots, generic functions, methods and method combinations keep their text in a field of their
  structure.
- Another function keeps its text as the head string of its body, from `function-lambda-expression`.
- `*texts*` is an EQUAL table for other texts. Its keys are an object, a function, a package, or
  `(kind . name)`.
- SETF of the text of a function writes to `*texts*`, and that entry wins over the body.
- DOCUMENTATION and its SETF are generic functions with one method each, which uses `text-place`. SBCL has 28.
- DEFGENERIC with no text sets none. DEFCLASS, DEFTYPE, DEFSTRUCT and DEFPACKAGE keep the old text when they
  write none.
- A name as a STRUCTURE has the text of a structure only. SBCL gives the text of any class.
- A `:documentation` that is no text is refused everywhere. SBCL takes one in DEFGENERIC.
- A compiled function keeps its text. SBCL 2.6.10 gives NIL after `(compile 'name)`.
- DESCRIBE writes what the object is, then the text set in by two columns, then the parts of the object.
- One method writes the kinds of the language by cases. Six more write instances, classes, generic functions,
  methods, slots and method combinations.
- The parts of an array of several dimensions are its elements in row-major order, each named by its
  subscripts, such as `(1 0)` (`parts`, lisp/clos.lisp, issue #619). A setter for one goes through
  ROW-MAJOR-AREF.

### Types

- TYPEP, TYPE-OF, TYPECASE and ETYPECASE are Lisp over CLASS-OF.
- TYPEP knows forms such as `(integer 0 9)`, `(mod 10)`, `(unsigned-byte 8)`, `(vector character 3)` and
  `(cons integer string)`.
- DEFTYPE, CHECK-TYPE, COERCE and SUBTYPEP are in lisp/clos.lisp. All use one form of a type, made by
  `canonical`.
- A type means what it means in Common Lisp.
- SIMPLE-BIT-VECTOR is a type: no fill pointer, cannot grow, not displaced.
- The type forms `(array bit)`, BIT-VECTOR, `(simple-bit-vector 3)`, `(array t (2 *))`, `(array * 2)` and
  `(array * nil)` are understood.
- TYPEP is exact for every one of these array type forms.
- BASE-CHAR is CHARACTER. Every character is a BASE-CHAR and none is an EXTENDED-CHAR.
- STANDARD-CHAR is a type: the characters that STANDARD-CHAR-P is true of. SUBTYPEP places it below CHARACTER.
- COMPILED-FUNCTION is a type.
- STYLE-WARNING is a type. Only an unknown declaration signals it.
- An integer type in lisp/clos.lisp is a list of ranges. `(unsigned-byte 64)` is exact.
- `(rational 1/3 2/3)` is a type. Ranges such as `(real 0.5 2)` can end at a float.
- A range of SINGLE-FLOAT or DOUBLE-FLOAT takes a float of its kind or `*` for an end. Other ends are errors,
  as in SBCL.
- TYPEP refuses a FUNCTION type with arguments, as the standard says.
- TYPEP refuses a standalone `(values ...)` type too: it says what a form returns, not what an object is
  (issue #761).

### Complex types

- `complex` is a type. `(complex part)` is the type of complex numbers whose parts are of the upgraded part
  type.
- The upgraded kinds are the rationals, the single floats and the double floats, as in SBCL. So `#C(1/2 2)` is
  a `(complex integer)`.
- UPGRADED-COMPLEX-PART-TYPE gives RATIONAL, SINGLE-FLOAT, DOUBLE-FLOAT, FLOAT, REAL, or an OR of two of them.
- `plain-kinds` gives UPGRADED-COMPLEX-PART-TYPE the answer from a table for the usual names, a range of
  floats and integers of so many bits.
- A part type that is not known to hold only real numbers is an error, as in SBCL.
- TYPEP goes by the upgraded part type, so each `(complex integer)` is a `(complex (real 0 1))`.

### DEFTYPE, CHECK-TYPE and COERCE

- DEFTYPE keeps a function on the name, with `*` for an omitted parameter. A system name or class name cannot
  be a type.
- DEFTYPE puts its body into `(block name ...)`, as DEFUN and DEFMACRO do.
- A parameter of DEFTYPE can be a list that takes an argument apart, as a macro's parameters do.
- Example: after `(deftype pair-of ((first second)) (list 'cons first second))`, `(pair-of (integer string))`
  is a cons of an integer and a string.
- `&key` inside such a list, a dotted list, `&aux`, `&body`, `&whole` and `&environment` work as in SBCL.
- The function that DEFTYPE keeps takes the arguments as a list and binds the parameters with
  DESTRUCTURING-BIND.
- Reason: one place knows a macro's parameters. A walk in lisp/clos.lisp that writes a LAMBDA would know them
  a second time.
- A parameter that is left out is `*`, inside a list as well, as in SBCL.
- `starred-parameters` in lisp/clos.lisp writes `'*` after each name that can be left out.
- `&whole` is the type as written, the name with its arguments. DEFTYPE takes `&whole` off the front and binds
  it itself.
- `&environment` is NIL, because TYPEP does not look at its environment. DEFTYPE takes the parameter out and
  binds it itself.
- A documentation string stays before the DESTRUCTURING-BIND, so a declaration can come after it.
- The wrong number of arguments gives DESTRUCTURING-BIND's error, for example "DESTRUCTURING-BIND got too few
  arguments". SBCL signals an error in other words.
- CHECK-TYPE signals SIMPLE-TYPE-ERROR with the value and the type.
- CHECK-TYPE offers STORE-VALUE. The value goes to the place, and the check runs again.
- COERCE converts sequences, a one-letter string or symbol to a character, and a name or LAMBDA form to a
  function.
- COERCE converts a real to a float type and a number to a complex type.
- `made-of` in lisp/clos.lisp tests the object first in each clause, so a number is asked about the float
  types only.
- COERCE keeps no table of type names of its own, since SUBTYPEP knows them.

### TYPE-OF

- TYPE-OF answers as SBCL does. `(type-of "the dog ran quickly")` is `(SIMPLE-ARRAY CHARACTER (19))`.
- A 0 or a 1 is a BIT. Any other integer that is not negative is `(INTEGER 0 4611686018427387903)`. One below
  zero is a FIXNUM.
- TYPE-OF says `(INTEGER 4611686018427387904)` of a positive bignum and BIGNUM of a negative one, as SBCL.
- TYPE-OF says `(COMPLEX RATIONAL)`, `(COMPLEX SINGLE-FLOAT)` or `(COMPLEX DOUBLE-FLOAT)`, as SBCL does.
- Arrays give `(SIMPLE-VECTOR 2)`, `(VECTOR T 3)` for a vector with a fill pointer, `(SIMPLE-BIT-VECTOR 3)`,
  `(SIMPLE-ARRAY T (2 2))`.
- A fill pointer does not shorten a dimension in TYPE-OF.
- T is a BOOLEAN, a keyword a KEYWORD, NIL a NULL, and any other symbol a SYMBOL.
- A standard character is a STANDARD-CHAR, and any other ASCII character a BASE-CHAR, as in SBCL.
- A compiled function, or one written in C, is a COMPILED-FUNCTION. A generic function is a
  STANDARD-GENERIC-FUNCTION.
- Anything else gives the name of its class: a structure, an instance, a condition, a float, a cons.
- A character past ASCII is a CHARACTER in ClaraOS where SBCL answers EXTENDED-CHAR.
- For a string that is not simple, ClaraOS writes `(VECTOR CHARACTER 3)` where SBCL writes
  `(AND (VECTOR CHARACTER 3) (NOT SIMPLE-ARRAY))`.
- The reason: the standard asks TYPE-OF for a type without AND and NOT.
- CLASS-OF is unchanged: the class of 5 is FIXNUM.
- PRINT-UNREADABLE-OBJECT writes the type, so it writes `#<(INTEGER 0 4611686018427387903)>` for a 5, as SBCL
  does.

### How SUBTYPEP works

- SUBTYPEP makes each type a set of twelve parts. They are integers, characters, keywords, other symbols,
  conses, arrays, classes, complex numbers, ratios, single floats, double floats and named objects.
- The integers are one part, a list of ranges `(low . high)`. NIL stands for no end on that side.
- Conses are products of a CAR set and a CDR set. Arrays go by element type, simpleness and lengths.
- A type is inside another when nothing is in the first and outside the second.
- When it does not know, the second value is NIL. SATISFIES gets a set too large or too small, as the question
  needs.
- SUBTYPEP says INTEGER is not inside FIXNUM, as SBCL does.
- Two unrelated program classes or condition types give an unknown answer, as in SBCL.
- SUBTYPEP first collects the other objects of a MEMBER or an EQL (`named-objects`, `*named*`). The last part
  lists them.
- `classes-tidy` makes the lists of classes short after each operation, with `term-tidy` in a list. So a NOT
  of an AND does not fill the heap.
- `apart-p` says two classes are apart when no object can be of the two. There is no limit on the number of
  lists.
- `(subtypep 'package 'structure-object)` is NIL here and T in SBCL.

### SUBTYPEP of numbers

- SUBTYPEP knows that REAL is RATIONAL or FLOAT, and FLOAT is single or double. `class-set` in lisp/clos.lisp
  says it.
- SUBTYPEP counts out the ratios and the floats of a range.
- The ratios and the floats of a range are spans `(low . high)`. An end is NIL, or `(rational . side)`.
- A set has parts for the ratios, the single floats and the double floats. A float part is `(zeros . spans)`.
- The model is dense, as in SBCL. A span of one number is empty when the kind cannot have it (`tidy`,
  `float-at-p`).
- SUBTYPEP knows that the numbers are the real ones and the complex ones, and that the three kinds of complex
  numbers are apart.
- A set of types has three bits for the complex kinds (lisp/clos.lisp).
- `(subtypep 'complex '(member #C(1 2)))` says "not known", where SBCL is certain that it is not. It is never
  certain of a wrong answer.

### SUBTYPEP of two COMPLEX types

- `complex-inside` (lisp/clos.lisp) answers by the rule of CLHS SUBTYPEP: the part types upgrade to the same
  type, or `a` is a subtype of `b`.
- A COMPLEX type in an OR, an AND or a NOT goes by the sets of numbers. The answers by the sets agree with
  TYPEP.
- The rule of the standard is not transitive, so no model of sets agrees with it.
- `(complex integer)` is a subtype of `(complex real)`, and `(complex real)` is a subtype of
  `(complex (real 0 1))`.
- `(complex integer)` is not a subtype of `(complex (real 0 1))`.
- SBCL goes by the sets also for two COMPLEX types, and SUBTYPEP-COMPLEX.8 of the ANSI suite fails there.
- `complex-inside` asks SUBTYPEP nothing when the first part type has a kind of number by its name and the
  second has none of that kind.
- A type that says its kind in no name still gets the question. `(and integer (satisfies oddp))` can be empty.

### SUBTYPEP of arrays and functions

- SUBTYPEP knows an array that is no vector by its number of dimensions.
  `(subtypep '(array t 2) '(array t (* *)))` is certain.
- A kind of array is a set of ranks, and for each rank a set of boxes.
- A box has, for each dimension, a set of lengths that are in and a set of lengths that are out.
- `boxes-and` and `boxes-not` calculate with boxes, as SUBTYPEP does for ranges.
- `(array t (2 *))` is one box with the length 2 in the first dimension.
- A vector type stays a set of lengths. The boxes are for the ranks 0 and 2 and above.
- A FUNCTION type with arguments has a form of its own (`function-of`).
- Two FUNCTION types compare as in SBCL 2.6.10: each argument type and each value type of the first must be a
  subtype of the same one of the second.
- This is not the rule of type theory, where arguments go the other way. The host tests hold SUBTYPEP against
  SBCL for each pair.
- With `&rest` or `&key`, the answer is NIL and NIL. For five types the host tests permit NIL and NIL where
  SBCL knows more.
- A standalone `(values ...)` type, apart from the values of a FUNCTION type, compares the same way: each
  value type of the first must be a subtype of the same one of the second. A type that is no VALUES form
  stands for its one value (issue #761).

### Kept answers of SUBTYPEP

- SUBTYPEP keeps its answers for closed types only.
- A closed type has numbers and the names of `*closed-names*` (lisp/clos.lisp).
- A class, a structure, a DEFTYPE name, MEMBER, EQL and SATISFIES are not closed. Thus no definition makes a
  kept answer incorrect.
- The key of a kept answer is a copy, because a program can change the list that it gave.
- After 2,000 answers the table becomes empty again.
- The limits of CI stay as they are. They are Julio's to change.

### Conditions

- A condition has a type, a message and slots. DEFINE-CONDITION records the type and its parents in Lisp.
- A full stack, a full heap and Ctrl-C are not errors. A clause for STORAGE-CONDITION or SERIOUS-CONDITION
  takes them.
- Ctrl-C signals CLARA:KEYBOARD-INTERRUPT at the next safe point. The timer tick reads the serial port.
- When a condition type is defined again, the class of the type gets the new parents, and the conditions below
  it follow.
- ClaraOS answers with the new parents where SBCL says "obsolete structure".
- `%condition-name` gives the name of a class of a type of condition. MAKE-CONDITION calls it.
- `%condition-below` (lisp/boot.lisp) takes the first name of a type of condition in the list that is a
  subtype of the whole type.
- So for MAKE-CONDITION an OR makes its first type. An AND makes the type below the others:
  `(and error type-error)` makes a TYPE-ERROR.
- For an AND with no type below the others, `%joined-condition` makes a type below each with DEFINE-CONDITION,
  one time, and keeps it.
- The name of a joined type is in no package: `#:SIMPLE-ERROR-AND-TYPE-ERROR`.
- Each other list, such as `(and error integer)`, is a TYPE-ERROR.

### The text of a condition

- The text of a condition made by ERROR, WARN, SIGNAL or CERROR with a string or function control is made in
  C when the condition is made (`condition_of`), and is its text from then on.
- Beyond the five directives that C knows, C calls the Lisp FORMAT with NIL for the stream.
- `condition_of` (kernel/lisp/builtin.c) calls such a function once, at make time, with the stream and the
  arguments, as FORMAT does for one (issue #469).
- DEFINE-CONDITION takes `:report`. A report that is a function, by itself or by name, runs when the
  condition is written, not when it is made (`%condition-text`, lisp/boot.lisp, issue #302).
- A report that is a string, or SIMPLE-CONDITION's own report of its control string through FORMAT, has no
  side effect, so it is made once, when the condition is made (`%said`, lisp/boot.lisp).
- A report is a string or a function of the condition and a stream, kept on the property list of the type
  name.
- A type without a report takes that of the nearest parent. SIMPLE-CONDITION reports its control string
  through FORMAT.
- The report function gets the very condition that was signalled, the same one a handler gets, not a
  condition made just to ask it (issue #302).
- A report function that signals signals from the write, as in SBCL, not from MAKE-CONDITION (issue #302).
- SBCL lets the handlers get the error of a report function, and ClaraOS does too now. The standard does not
  say what must occur.
- A PRINT-OBJECT method for the type comes before the report.
- A condition with a report and no text of its own is asked for one only when it is written and not escaped.
  Escaped (`*print-escape*`), it shows its type, like a restart, not the report's text (issue #302).
- The printer in C runs a report only through the path that asks Lisp (`print.c`, `p->ask`). The substrate's
  own print, with nobody to ask, shows `#<TYPE :slots>` instead: the self-test harness, an uncaught error in
  the ansi host, a panic.

### Slots and readers of a condition

- A slot keeps a list of its initargs. `%initargs` gives the list, and `%first-key` finds the first keyword of
  a call that is in the list.
- The slot gets its value from the first such keyword, as in SBCL.
- DEFINE-CONDITION makes its readers as methods (`accessor-forms`, `define-accessors`). The early conditions
  keep ordinary functions.
- DEFINE-CONDITION refuses the name of an ordinary function for a reader.
- A reader with no value for its slot signals UNBOUND-SLOT.
- A slot of a condition with no value is an UNBOUND-SLOT. `%set-condition-slots` (kernel/lisp/builtin.c)
  changes it.
- UNBOUND-SLOT is a CELL-ERROR and no SIMPLE-CONDITION. The system makes its text from the name and the
  instance.
- A condition of the system has no slots by name.

### `:default-initargs` in DEFINE-CONDITION

- `(:default-initargs :left 0)` gives the key `:left` a value when MAKE-CONDITION does not get it.
- ERROR, SIGNAL, WARN and CERROR make a condition of a type's name through MAKE-CONDITION, so they use the
  defaults too.
- The form of a default is kept as a function and called each time a condition is made without the key, as an
  `:initform` is.
- The function sees the variables around the DEFINE-CONDITION.
- A type's own defaults come first, then those of the types above it, in the order of the slots
  (`%default-initargs`, lisp/boot.lisp).
- A key that a nearer type gave counts as given, so the form of a type further up is not evaluated. SBCL
  answers the same.
- A default comes before an `:initform`, as in DEFCLASS: the slot has the default's value.
- A default key that fills no slot is refused when a condition is made, in the words of MAKE-CONDITION for
  such a given key.
- Reason: MAKE-CONDITION refuses such a key already, and a default that reaches no slot is a mistake. SBCL
  passes over such a key.
- A key without a form, `(:default-initargs :n)`, is refused when the definition is expanded. SBCL refuses it
  too.
- With the same key twice in one option, the first counts here and the last in SBCL.

### The expected type of a TYPE-ERROR

- Every refusal in C names its type beside its words: `lisp_wants("a list", "LIST", x)` makes the TYPE-ERROR.
- The words are for a person and the type is for a program.
- The condition holds the object in DATUM and the type in EXPECTED-TYPE.
- Each call of `lisp_wants` in the kernel's five files of primitives gives a type, or NULL for none.
- `lisp_type` reads a type from a text, such as `"(INTEGER 0)"`, `"(OR STRING SYMBOL CHARACTER)"` or
  `"(MEMBER :TIMER :SERIAL)"`.
- A `#` in the text stands for a number that C worked out.
- An index into something three long is refused with `(INTEGER 0 (3))`, as ELT refuses it. SBCL writes
  `(INTEGER 0 2)`.
- Most types are the ones SBCL names for the same refusal.
- The type is exact: everything the function refuses is outside the type, and everything it takes is inside.
- `(typep datum expected-type)` is false for every refusal.
- A list of strings and a function written in Lisp have no type name. Those refusals name NIL.
- A thread, a lock and an event refuse with their class name, CLARA:THREAD, CLARA:LOCK or CLARA:EVENT, since
  #489.
- NIL is not used for all refusals, because a program that reads the type would learn nothing.
- `(length '(1 2 . 3))` refuses the 3, the object that is no list, as SBCL does.
- `lisp_wants_end` makes that error for LENGTH, APPEND and APPLY.
- A `*GENSYM-COUNTER*` that is no count is a TYPE-ERROR.
- DOTIMES and RANDOM make TYPE-ERRORs that name a type.
- A call of what is no function, PARSE-INTEGER, COERCE and the fill pointer functions make TYPE-ERRORs too.

### HANDLER-CASE

- A signal leaves for the innermost HANDLER-CASE clause of its type, as THROW leaves for CATCH.
- A clause of HANDLER-CASE may be for any type that TYPEP knows, as SBCL allows (issue #464). C decides a
  condition type, T, NIL, and an OR, an AND or a NOT of those itself. Any other type, such as SATISFIES,
  MEMBER, EQL, a type name that is no condition, or a name that DEFTYPE gave, is TYPEP's to say.
- Such a type nests to a depth of 16.
- `clause_name` (kernel/lisp/eval.c) gives the name of a class in a clause of HANDLER-CASE.
- No Lisp is called to find a clause for a condition type, T, NIL, or an OR, an AND or a NOT of those. A
  full stack or a full heap still finds such a clause. A REPL's own clause for it lives on that.
- HANDLER-CASE is not a macro over HANDLER-BIND, as in SBCL, because that calls a function for every handler
  that is asked.
- TYPEP decides a clause that C cannot decide itself (`clause_typep`, kernel/lisp/eval.c), where Lisp can
  run. With SATISFIES it can be any function.
- A full stack or heap has no room for that call. A clause that only TYPEP can decide is passed over there.
- A clause whose type is no type at all is refused where the form begins, in words that say what is taken.

### HANDLER-BIND and errors that C signals

- A HANDLER-BIND function is called where the condition was signalled. It takes the condition by a
  RETURN-FROM, a GO or a THROW.
- A handler that returns has declined, and the next handler is asked.
- HANDLER-BIND takes any type.
- HANDLER-CASEs are a chain in C. HANDLER-BIND bindings are a Lisp list, `%*HANDLERS*`.
- Each item of `%*HANDLERS*` holds one HANDLER-BIND's bindings and the count of HANDLER-CASEs in force, which
  tells which kind is inner.
- A handler runs with only the handlers in force where it was bound.
- A type that is no condition type name gets a function that asks TYPEP and declines for the rest.
- C signals without a call to Lisp, because C holds objects that the collector does not know.
- A HANDLER-CASE that comes first gets control directly.
- Otherwise the C functions return up to the first binding, block, CATCH, HANDLER-CASE or UNWIND-PROTECT,
  which calls the handlers before it undoes anything.
- The evaluator looks for such a condition where it leaves a call or a special operator. The machine looks
  only during an exit.
- A full stack reaches HANDLER-BIND functions once, through a reserve (issue #434). `take_reserve`
  (kernel/lisp/eval.c) raises the stack's limit by STACK_RESERVE, 4096 words, and gives half of MARGIN of
  C stack. That is enough for a function to leave or decline, not to go on. `drop_reserve` gives the
  reserve back once the stack falls below the limit again (`attend`).
- A second full stack before the reserve comes back gets the HANDLER-CASEs alone, as a full stack always
  did. A full heap is unchanged: collection-freed room only, never a reserve.

### Restarts

- Restarts are Lisp, in lisp/boot.lisp: a structure of name, report, function, interactive function and test
  function.
- The restarts in force are a list, `%*RESTARTS*`, innermost first.
- A RESTART-CASE clause is a tag. The restart function keeps the arguments and does a GO there, outside the
  handler and the clause's restarts.
- When the RESTART-CASE form calls SIGNAL, ERROR, CERROR or WARN, the restarts belong to that condition.
  WITH-CONDITION-RESTARTS does so for any list.
- That form test sees a MACROLET macro.
- A restart invoked after its form was left, or a name with no restart in force, is a CONTROL-ERROR.
- ABORT and MUFFLE-WARNING require a restart. CONTINUE, STORE-VALUE and USE-VALUE do nothing without one.
- An unhandled, unmuffled warning goes to `*ERROR-OUTPUT*` after "warning: ". `*ERROR-OUTPUT*` leads to the
  terminal.
- ASSERT's CONTINUE asks on `*QUERY-IO*` for each place whether to change it, then for a form, and tests
  again.
- CHECK-TYPE's STORE-VALUE stores the value that it gets. It asks for a form only when invoked interactively.

### INVOKE-DEBUGGER

- INVOKE-DEBUGGER calls the `*DEBUGGER-HOOK*` function first, with the condition and itself, and the variable
  NIL meanwhile.
- Then the debugger gets the condition.
- Where the debugger does not stop, the condition is reported on `*DEBUG-IO*` and the innermost ABORT is
  invoked.
- Without an ABORT the condition goes to the top level of its thread, unhandled.
- A REPL offers ABORT around every form. BREAK there without a debugger says "break: " and gives the form
  up, but offers CONTINUE.

### Where the debugger stops

- The debugger is in lisp/repl.lisp, loaded after lisp/boot.lisp. It registers with
  `CLARA:PROVIDE-DEBUGGER`.
- It is called after `*DEBUGGER-HOOK*`, and by BREAK without the hook. It returns when it does not stop.
- `CLARA.REPL:*DEBUGGER*` says whether a REPL's form stops in the debugger. A REPL window binds it to
  T.
- It is NIL elsewhere, so the console says "error: " and gives the form up.
- Reason: test sessions and manual transcripts are scripts.
- The variable is read when the form fails. A saved world keeps its value.
- A REPL calls INVOKE-DEBUGGER from a HANDLER-BIND function, so the form is still where it failed.
- It stops in a REPL's form, with that ABORT in force and a person at `*QUERY-IO*`.
- With `*DEBUGGER*` on, Ctrl-C in a REPL's form enters the debugger too (`interrupted`). A full stack and
  a full heap do not.
- At a safe point that may call Lisp, Ctrl-C calls `CLARA::%INTERRUPTED` (`interrupted`, kernel/lisp/eval.c).
  It signals the error in a RESTART-CASE with CONTINUE.
- CONTINUE says "Go on from where Ctrl-C stopped the computation." The safe point then goes on as if nothing
  came.
- `interrupted` keeps `lisp_values`, the two numbers of `g_division` and `g_primitive` across the call, and
  puts them back.
- Both `told` calls in `attend` take ASK 1 (issue #753). At either one, the thread holds what it has on
  the value stack or where the collector finds it.
- The long product, the long division, the reader and the printer pass ASK 1 to `lisp_break_point`. They
  put their integers and their result on the value stack, where the collector finds them. So Ctrl-C there
  offers CONTINUE too (issues #742, #753).
- The loop over `lisp_thread_pass` passes ASK 1 too, because the thread that waits there holds everything
  on the value stack already (issue #753).
- Where `%INTERRUPTED` is not there yet, as early in the boot, Ctrl-C signals CLARA:KEYBOARD-INTERRUPT as an
  error with no CONTINUE.
- `calls` leaves out the call of `%INTERRUPTED`, so frame 0 is the call that Ctrl-C stopped.
- Ctrl-C may call Lisp only where `attend` is entered with nothing held outside the value stack.
- A form typed at the debugger prompt that Ctrl-C stops is given up there. Ctrl-C at the prompt gives up the
  line.
- With the debugger off, `interrupted` does not call `*DEBUGGER-HOOK*`. The console says
  "error: interrupted from the keyboard".

### The debugger of a thread

- CLARA:MAKE-THREAD calls `clara::%thread-start`, in the making thread, with the function of the new thread,
  and runs what it gives.
- `thread-start` wraps the function in `run-debugged` for an application and a command of the launcher
  (`*program*`).
- It also wraps a thread that a REPL's form makes with `*DEBUGGER*` on and the REPL's ABORT in force.
- The decision is made when the thread is made. A thread that such a thread makes gets no wrapper.
- An application and a command get a debugger window whenever the window manager runs. Reason: somebody is
  at the screen.
- A thread of the system is made with `clara::%own-thread`, which binds `clara::%own` to T. Such a thread gets
  no wrapper.
- So the drivers, the network, the sound, the clock and the own threads of Emma, Jaid, Parker and Violet stay
  as they were. No list of names is kept.
- `run-debugged` is a RESTART-CASE with ABORT, "End the thread.", around a HANDLER-BIND of ERROR to
  `thread-failed`.
- The restart shows only for the error that `thread-failed` took, so a REPL window's debugger lists no more
  restarts.
- When the restart is invoked, the error is signalled again outside. The thread ends with it, as without a
  debugger.
- A thread that invokes ABORT itself with no error ends without an error.
- `thread-failed` calls `*window-debugger*`, which is `window-debugger` of lisp/terminal.lisp.
- `window-debugger` opens a terminal titled `Debugger: ` and the thread's name, of a REPL window's size, and
  calls INVOKE-DEBUGGER.
- There `top`, Ctrl-D and the ABORT restart end the thread. The close box calls DESTROY-THREAD.
- The window closes when the debugger is left.
- With no window manager, or with no window to be had, the error ends the thread as before.

### What the debugger shows

- It follows SBCL: "debugger invoked on a TYPE-ERROR in thread", the report, "Type HELP for debugger help.",
  and the restarts.
- Restarts show under "restarts (invokable by number or by possibly-abbreviated name):", with number,
  bracketed name and report.
- A name that an inner restart already has is left out.
- The prompt is `0] `, and `0[2] ` when nested. The first number is the frame looked at, 0 the innermost.
- Difference from SBCL: a line that SBCL indents by two spaces is indented by one, since two spaces mark typed
  input.
- Difference from SBCL: Ctrl-D gives up the REPL's form from any depth. SBCL goes one level up.
- The debugger's own lines use the standard's values of the printer's variables (`plainly`,
  lisp/repl.lisp).
- A form typed there prints by the variables.

### Commands of the debugger

- A number or a name invokes a restart.
- The words: HELP, `?`, ERROR, RESTART, TOPLEVEL, TOP, BACKTRACE, DOWN, D, UP, U, FRAME, F, BOTTOM, B, PRINT,
  P, LIST-LOCALS, L, RETURN and RESTART-FRAME.
- LIST-LOCALS and L write `NAME = value` for each variable of the call that is looked at, a line each, cut at
  160 characters.
- A variable with no value yet says `NAME has no value yet`. SBCL writes `N  =  7`.
- LIST-LOCALS lists no variable whose name is in no package, as the list that DOLIST walks. The compiler
  keeps no such name.
- Any unique beginning works. A debugger word wins over a restart of the same name. An ambiguous beginning
  says so and lists the names that it fits.
- Other input is a form, evaluated with the failed form's bindings and restarts, plus an ABORT to this
  debugger.
- The form also reads and sets the variables of the call that is looked at, by name (`in-call`).
- `in-call` puts the form in a SYMBOL-MACROLET. Each name stands for `call-variable` of the place and the
  number.
- Of two variables with one name, the later place wins. A name that is a special variable or a constant is
  left out.
- A SETQ of a variable in a cell sets the shared cell.
- A SETQ of a variable that an inner function can copy, `(name . T)`, is refused: `~S cannot be set here: a
  function inside the call can have a copy of it`. A read works.
- The refusal comes also before the call made the closure. The compiler knows at no cost that a copy can
  exist, and a mark of each closure on its call would cost at each closure.
- `-`, `+` and `*RECORD*` get the form as typed, not the wrapped form.
- A restart is invoked as INVOKE-RESTART-INTERACTIVELY does.
- The debugger uses `*DEBUG-IO*`.
- It reads lines with `*BEGUN*` bound, as a REPL does. A form that went well goes to `*RECORD*`.

### Backtrace

- `CLARA:BACKTRACE` gives each call as its function and the parameters that the caller passed, as they hold
  now: `(REFILL "main")`.
- So a default is left out, and a parameter that the function set shows its new value: `(BUMP 8)`.
- It shows positional parameters up to the count passed, `&rest` elements, and the keyword parameters that got
  an argument.
- Keyword parameters show in the order of the lambda list, not in the order of the call.
- A keyword parameter after the first 45, or a word that is no fixnum, shows when it holds a value.
- For a parameter in a cell, the backtrace shows what the cell holds: `(TALLY 7)` (`opened`, vm.c).
- `opened` and `variable_at` open a cell only when `cell_made` says that the call made it. So a parameter
  whose cell is not made yet shows its argument: `(TOPPED :EACH #(5))`.
- The parameters get their cells one after the other. A parameter after one that is still `LISP_UNBOUND`
  holds its argument, because the default of that one is still worked out.
- `cell_made` reads the slots only when the debugger asks, so it costs nothing in a call.
- The lines of the backtrace are made once, when the debugger is entered. A SETQ later does not change them.
- `calls` in lisp/repl.lisp gives the places of the calls as a second value. It calls `cl::%call-places`
  itself.
- `calls` leaves out `interrupted`, `thread-failed` and the function in `*window-debugger*`.
- It leaves out the debugger's way in, down to INVOKE-DEBUGGER or BREAK. The REPL's own calls stay.
- A call is one line of 160 characters at most, with three dots when cut. The printer stops after 65,536
  objects.
- `cl::%call-places` gives the places of the calls of the thread, innermost first.
- `cl::%call-variables` gives a list of `(name . number)` for a place.
- `cl::%call-variable` gives the value and T, or NIL and NIL when the variable has no value yet.
  `cl::%set-call-variable` sets it.
- `call_at` refuses a place that is no call of the running thread: "~S is the place of no call that this
  thread is in".
- `variable_at` refuses a number with no name, and a write to a closed-over copy that is no cell.
- A variable whose binding is over, or not made yet, has its place and shows NIL or its last value.
- `return form` evaluates the form with the variables of the call that is looked at (`in-call`). The call
  returns those values, and the program goes on from there.
- `restart-frame` calls the function of the call again with the arguments of a fresh `CLARA:BACKTRACE`, and
  its values are the values of the call.
- `cl::%leave-call` checks the place with `call_at`, takes at most 20 values, and starts an exit `LEAVING`.
  `g_unwind.tag` is `(place . again)`, and AGAIN is NIL or the function and its arguments.
- The exit undoes what the calls inside bound and made, as any exit does. Only a cleanup of UNWIND-PROTECT
  takes it, and that cleanup goes on with it.
- The call whose `locals` are the place takes the exit (`arrived`, vm.c). Code for the processor asks
  `lisp_native_leave` through the word `leaving` of `struct lisp_machine`.
- The plain return does not pass there, so a call costs no more. The take of the exit is in `left`, a cold
  function out of line.
- `*outside*` holds the place of the innermost call of the REPL, or of the thread of `run-debugged`.
  Only a call inside it can be left.
- Else the debugger says "The call is the REPL's own, and the debugger cannot leave it."
  `CLARA.COMPILER:EVALUATE`, between the REPL and the form, is inside, and its values are the form's.
- `*named*` notes, as the debugger is entered, whether each function is what its name had then (`named-p`).
  For such a call, `restart-frame` calls what the name has now, so a DEFUN at the prompt takes effect.
- A local function, a lambda, and a function that was defined again before the debugger started are called as
  the object of the call.
- Calls that the evaluator walks are not in the list of calls, so they cannot be left by name. Only the texts
  of the self-test are walked.
- `step`, `next` and `out` step from one safe point to the next (issue #740). A safe point is a call of a
  function in Lisp and a jump backwards, in the machine and in code for the processor. A plain call costs no
  more, because a thread that does not step sets nothing and looks at nothing new.
- `step` stops at the next safe point, whatever the call, so it goes into a function that the frame calls.
  `next` stops at the next safe point of the frame that is looked at, or once that frame has returned, so it
  goes over the calls that the frame makes. `out` goes on until the frame returns, and stops in the caller.
- A step needs the restart CONTINUE to go on from where the computation stopped: Ctrl-C and BREAK offer one,
  and a plain error does not. Without it, the debugger says that there is nothing to step.
- `cl::%step` sets the thread's step: a mode (1 for `step`, 2 for `next`, 3 for `out`) and the place of the
  frame, kept with the thread (`g_step_mode`, `g_step_frame`, eval.h). It asks the next safe points to be
  looked at (`lisp_attention`). `lisp_step_here` (vm.c) says which safe point stops the step.
- The step stops in no frame that brings the thread back from the debugger. `g_step_from`, the frame that
  armed the step, keeps it out of the debugger's own call of INVOKE-RESTART. `step_resuming` (vm.c) keeps it
  out of BREAK, `%GIVE-UP`, `%STEPPED` and `%INTERRUPTED` while they return by their CONTINUE, so `step`
  descends into the called function instead of stepping the resume itself. `calls` leaves out the same
  functions, so what the debugger shows and where the step stops agree.
- At the safe point that stops `step` or `next`, `attend` calls `CLARA::%STEPPED` with no values. The
  values of the last form, a division and the function in C last called are kept across the call and put
  back. `%STEPPED` enters the debugger inside a RESTART-CASE with CONTINUE, so the thread steps on or goes
  on.
- `out` on a frame of the virtual machine stops where the frame returns (`leave:` in vm.c), not at the
  next safe point. `lisp_step_out` calls `%STEPPED` there with the frame's return values (issue #755).
  `%STEPPED` takes `out`, the values, and whether they are shown. Only the one frame of the step comes
  there (`g_step_mode == 3`), so a plain call and a plain return pay nothing more.
- `out` on a frame of code for the processor also stops where the frame returns, and shows its values
  (issue #759). The native return has no test for a step: a test there costs each plain return 7%.
  `cl::%step` changes the return address that the frame keeps on the processor's stack. The frame
  returns to `lisp_native_out` (entry.S), and `lisp_native_returned` (vm.c) calls `lisp_step_out`. Then
  the frame returns to its caller. No other call pays for this.
- `cl::%step` finds that return address with the records of `lisp_native_enter`. Each entry from C into
  code for the processor keeps a record on the processor's stack: one word, the place of the record
  before it (`struct lisp_entry`). The entered call lies right below the record, and a call that such
  code makes itself lies right below its caller. So the count of calls from the frame to the entered
  call says where the address lies. The record costs a call from C 0.6%, and a plain call nothing.
- `cl::%step` checks the two words that it finds before it writes. When they are not the words of such
  a call, it changes nothing. Then `out` stops at the first safe point in the caller and shows no values.
  It does the same when an exit passes through the frame.
- `lisp_step_out` takes the first value from the code that returns. A call of one value sets only the
  count in `lisp_values`, so the debugger showed a stale word for such a call before (issue #759).
- The step tracks the calls that `g_call` has, which are the compiled ones, as `return` and `restart-frame`
  do. In a world the prompt compiles what it reads, so these are the calls that a user sees.

### What a method of PRINT-OBJECT sees

- The nine variables are bound to how the printer wrote at that object (`ask_for_texts`, builtin.c,
  `LISP_FOUND_...`, lisp.h).
- `*PRINT-LEVEL*` holds the levels left below the object. SBCL keeps the value and counts the depth elsewhere.
- CALL-NEXT-METHOD gives what the printer would write (`plain-text`, lisp/clos.lisp).
- The words of a class, a generic function, a method and a slot follow `*PRINT-CASE*`:
  `#<standard-generic-function who (2)>`.

### TRACE and UNTRACE

- `%watcher` in lisp/boot.lisp gives a traced name a function that writes, calls the old function, and writes
  the values.
- The watcher of a generic function carries its structure (`%set-function-structure`), so DEFMETHOD works on a
  traced one.
- A DEFUN of a traced name keeps the trace, on the new function, as SBCL does.
- TRACE no longer refuses every function of the system (issue #576). It refuses two kinds of function.
  One is an instruction of the machine, such as CAR, which the compiler writes in line. The other is a
  function the watcher itself calls, such as PRIN1. Every other function, MAPCAR and the functions of
  the CLARA packages among them, can be traced.
- A name without a function is an UNDEFINED-FUNCTION. SBCL warns.
- While a line is written, a traced function runs without trace (`%trace-writing`).
- The lines are those of SBCL: two blanks for each level, the level, a colon, the call, and `name returned`
  with the values.

## Streams and files

This part holds streams, file streams, pathnames, FAT volumes and disks, LOAD, COMPILE-FILE, modules and the
time functions. It also holds the work that the system keeps as text in `/home`. The files are lisp/disk.lisp,
lisp/fat.lisp, lisp/boot.lisp and lisp/system.lisp, with the reader and the printer in kernel/lisp/read.c and
kernel/lisp/print.c.

### Disks

- A disk is a row of sectors (lisp/disk.lisp), on virtio and on USB.
- A request waits for its interrupt with the disk lock held, so one request is under way at a time.
- A disk reads and writes page frames. Lisp gets a file as a string or as page frames.
- `ask` in lisp/disk.lisp waits for its answer in the cleanup of an UNWIND-PROTECT, so a stopped thread does
  not give up a request.
- A thread in such a cleanup is not stopped or interrupted until it ends (`g_cleaning`, kernel/lisp/eval.c).
- A USB disk request waits the same way (`clara.usb:in-turn`). Reason: the memory is the waiting thread's to
  give back.
- A stop waits at most `clara.disk:*patience*`, ten seconds. Then the disk is asked nothing more.
- Not taken: a record of an owed answer, and a reset of the device.
- tools/run.sh makes a 1024 MiB machine disk (`SIZE=`). tools/mkdisk.py `--grow` makes an old disk again at
  that size.

### FAT volumes and the order of writes

- The first file system is FAT, because the firmware boots from it.
- Volumes are whole disks, MBR partitions or GPT partitions. The cluster count gives the FAT kind.
- Volumes are found again at every start, because a saved volume refers to an old disk and page frame.
- A write goes in order: bytes into free clusters, the table in every copy, then the directory entry.
- A stop at any moment leaves only orphan clusters, never a name that leads to no file.
- A stream that adds to a file writes the new bytes behind it, in the same order (`add-to-file`).
- The order of an addition on the disk: the new bytes, then their clusters after the last cluster of the file,
  then the new size in the entry.
- A machine that stops during an addition keeps the file as it was.
- The file system counts each change to a directory of the volume (`stamp`).
- With room for two copies, `put-file` in lisp/fat.lisp writes a world beside the old one.
- Without room, it removes the old world first. Only a world goes first.
- With no room even so, nothing changes, and `finish` in lisp/system.lisp says how to stop without a save.

### The file system and the language

- OPEN, LOAD, PROBE-FILE, DIRECTORY and DELETE-FILE in lisp/boot.lisp use the functions from
  `clara:provide-files`.
- `clara:provide-files` takes twelve functions, among them one to make a directory and one for the write date.
- `clara:provide-files` takes `:rename`, the function that renames a file.
- `clara:provide-files` takes `:read`, `clara.fat:read-file`. `%file-bytes` copies its page frames and gives
  them back.
- `clara:provide-files` takes `:remove`, the 13th element of `cl::%files`, which takes away an empty
  directory. `clara.fat:start` gives it `remove-directory`.
- A file system hands the language two more functions in CLARA, `clara:volumes` and `clara:copy-file`, so
  applications also run under SBCL.
- LOAD takes a file from the disk, otherwise from the boot handoff files.
- LOAD signals a FILE-ERROR for a file that is not on the disk or in `clara.unsafe:system-file`.

### Volumes in the names of files

- The volume is part of the name of a file, so it goes wherever the name goes.
- A number and a colon name the volume: `"2:/mine.lisp"` is on the second volume.
- The volumes have the order of the boot report and of `(clara.fat:volumes)`.
- No FAT name has a colon. A name without a volume is looked up on the volume that `clara.fat:*volume*` holds.
- The boot volume is the default volume until `clara.fat:*volume*` changes.
- A label and a colon name a volume too: `"WORK:/mine.lisp"`, in letters of either case (`volume-prefix`,
  `numbered-volume`).
- `label-in` reads the label in `open-volume`: 11 characters at byte 43, or byte 71 on FAT32, when byte 38
  or 66 is `#x29`.
- Spaces at the end are dropped. `NO NAME` and an empty label are no label.
- A label that two volumes of the machine have names neither.
- A label with a space, a small letter, a colon, a digit first or another sign names no volume.
- Reason: such a label is no word of a logical host, or is the number of a volume, or cannot be said in a
  name.
- A logical host of the same name wins, because lisp/boot.lisp gives the name to the translations first.
- A name that the system gives back says the number: `%volume-named` turns a label into the first directory of
  its volume.
- So `(probe-file "WORK:/note.txt")` is `#P"2:/note.txt"`.
- The boot report gives the label of a volume in quotes at the end of its line (`take-disk`):
  `... from its sector 2048 on "WORK"`.
- That line says the label as it is on the volume, also when two volumes have it or it names nothing. The
  reason: a later disk can change which volume answers to a label, and the line stays true.
- A volume without a label gets the line without the label part. A space and the quotes are the shortest
  label part, so a label of 11 makes the lines of the system 92 to 99 characters.
- At a start, a disk put before another changes the number of the other. A machine without its second disk
  has no `2:`.
- A volume keeps its number until the next start (`*numbered*`). `clara.fat:start` numbers the volumes again.
- A volume that is gone keeps its number, and a new volume gets the next one. So a number names one volume
  only.
- When a disk is taken away, `lose-disk` sets the slot `gone` of its volumes.
- A name on a gone volume is an error that names the disk:
  `the volume 2: is gone: its disk ... was taken away`.
- A gone volume in `clara.fat:*volume*` gives the same error. The words "from an earlier start" are for a
  volume of a saved world only.
- A name on a missing volume is an error that lists the volumes. To PROBE-FILE and DIRECTORY there is no such
  file.
- Only the file system reads the volume part (lisp/fat.lisp, `the-volume`).
- OPEN, LOAD, PROBE-FILE, DIRECTORY and DELETE-FILE need no change for the volume part.
- PROBE-FILE asks which volumes there are when a name is `2:/` and nothing more.

### `clara:volumes` and `clara:copy-file`

- `volumes` gives each volume as the name of its first directory, then keywords: size, boot volume, default
  volume, read-only disk.
- Programs read the list of `volumes`, so it is only ever added to.
- `volumes` adds `:label` after `:bytes`, only for a volume that answers to a label.
- A copy goes a piece at a time: `copy-clusters` reads some clusters of FROM into page frames and writes them
  to the new file.
- `put-file` takes that function in place of an address, then links the clusters and writes the table and the
  entry.
- A piece is 16 page frames, 64 KiB, a multiple of every cluster size.
- Without 16 page frames side by side, a piece is one page frame or the larger cluster, whichever is more.
- The copy holds the locks of both volumes for the whole copy, taken in the order of `*numbered*`
  (`with-two-volumes`).
- So two copies the two ways cannot wait for each other. `put-file` with HELD takes no lock.
- Reason: a copy that read FROM without its lock would fail at any write on that volume, as of history.txt.
- A long copy blocks every write on both volumes meanwhile. A write waits until the copy ends.
- A copy of 16 MiB blocks for less than 0.1 s with HVF, and for less than 0.6 s with `NO_HVF=1`. So the
  locks stay as they are.
- The old file under the name stays whole until the copy has its entry. The written clusters are then in no
  chain, so they stay free.
- `clara:copy-directory` (lisp/boot.lisp) takes the names of all in FROM first, then makes TO and its
  directories and copies each file with `copy-file`.
- It refuses a FROM that is not there, a file, a TO that is taken, and a TO inside FROM, also by another
  spelling.
- `clara:copy-directory` notes each thing that it made in `made`: each directory above TO that was not there,
  TO, each directory inside, and each file after `copy-file` returns.
- It makes each directory with the function of the file system that ENSURE-DIRECTORIES-EXIST calls
  (`(nth 9 cl::%files)`, `need-directory`). It notes a directory only when that call says that it made it.
- `need-directory` looks and makes under the lock of the volume. So a directory that another thread made
  meanwhile is never noted, and never removed.
- A copy that stops on any `serious-condition` takes away what is in `made`, the last first. Then it signals
  the first condition again, with its own type.
- What was at the new place before stays. A file that `copy-file` did not finish has no entry, so nothing of
  it stays.
- When the cleanup fails too, the error gives the first condition, then "A part of the copy stays in" TO and
  the second condition. A file system with no `:remove` makes the cleanup fail.
- A file system with no function to make a directory gets an error before anything is made.
- A new step of the copy that makes something must add it to `made`, or a copy that stops leaves it.
- `clara:copy-directory` of the kernel reads `clara::*need-directory*` and `clara::*remove-directory*`
  before the file system calls them (issue #738). Each defaults to nil, so plain use calls the file system
  directly, as before. A session at a kernel can replace either, as lisp/host/clara.lisp already lets a
  host test do.
- The file system refuses a copy onto the same file, by the entries that the names lead to, not by their
  spelling.

### RENAME-FILE

- The language has RENAME-FILE, and the file system renames.
- Reason: a rename by copy would refuse a file too large for memory and need room twice.
- Also, a rename by copy could not change only the case of a name.
- lisp/fat.lisp calls the function MOVE-FILE, because its package uses COMMON-LISP. For the same reason
  REMOVE-FILE is not DELETE-FILE.
- The rename writes the new entry first, then deletes the old one.
- Reason: a stop between the two leaves the file under both names, which a check of the volume shows, never
  under neither.
- For a name in other letters, the two entries share one short name between the two writes.
- A new name without a slash is in the old name's directory. With a directory before it, the file goes there
  on the same volume.
- RENAME-FILE merges the new name with the old one, as the standard says.
- So `(rename-file "/notes.txt" "list")` gives `list.txt`, as in SBCL.
- A directory moves into another directory of its volume. MOVE-FILE writes the new entry, then the entry `..`
  of the directory (`set-parent`), then deletes the old entry.
- A stop between has the directory under both names, as for a file.
- MOVE-FILE refuses a directory that would go into itself or into a directory in it (`within-p`,
  `parent-cluster`).
- `within-p` goes up by the `..` entries, with a bound on the steps against a ring.
- A directory that gets a new name in its own directory keeps its `..` entry as it is.
- A rename to another volume is refused, with words that say to copy.
- RENAME-FILE never replaces something of the new name. The error says that there is one. SBCL replaces a
  file.
- RENAME-FILE returns three values: the new name, the old truename and the new truename, as PROBE-FILE gives
  them.
- A renamed file keeps its date. FILE-AUTHOR is NIL.

### Pathnames

- A pathname is an object, not a string. `#P`, PATHNAMEP, the ANSI suite and ASDF need it.
- The structure PATHNAME (lisp/boot.lisp) has eight slots.
- The slots are host, device, directory, name, type, version, namestring, and whether it reads back.
- The printer writes `#P` and the namestring (kernel/lisp/print.c). The reader calls PATHNAME after `#P`
  (kernel/lisp/read.c).
- The class PATHNAME is built-in below T, as in SBCL.
- A pathname whose namestring reads back as another signals PRINT-NOT-READABLE under `*PRINT-READABLY*`, as in
  SBCL.
- In `2:/home/notes.txt` the device is `"2"` and the directory is `(:ABSOLUTE "home")`.
- The type follows the last dot. `.emacs` has no type.
- `*` is `:WILD`, `**` is `:WILD-INFERIORS` and `..` is `:UP`, as in SBCL.
- `a*b.lisp` keeps the name `"a*b"`. SBCL makes a pattern object.
- The version is `:NEWEST`, and EQUAL ignores it, as in SBCL. No file system here keeps versions.
- SXHASH hashes the five parts before the version, as EQUAL compares them.
- A pathname keeps its `"."`, so PATHNAME-DIRECTORY answers as in SBCL. The reader of a pathname does not
  change it.
- USER-HOMEDIR-PATHNAME is `#P"/home/"`.

### Names that the file functions take

- Every function that takes a file name takes a string, a pathname or a stream from OPEN (`%file-name`).
- PROBE-FILE, TRUENAME, DIRECTORY, MERGE-PATHNAMES and RENAME-FILE answer with pathnames.
- `*LOAD-PATHNAME*` and `*LOAD-TRUENAME*` are pathnames that LOAD sets. NAMESTRING exists.
- `%file-name` merges a name with `*DEFAULT-PATHNAME-DEFAULTS*` first. Its start value is an empty pathname.
- Every file function translates a logical pathname first (`%file-name`).
- `%file-name` takes `..` out by the name alone. A name above the top is a FILE-ERROR.
- `%without-up` removes each `.` part from the name that goes to the file system.
- There is no current directory. TRUENAME of `"notes.txt"` is `#P"/notes.txt"`.
- FILE-ERROR is the condition for file failures. OPEN, PROBE-FILE and TRUENAME signal it for a wild name.
- MAKE-PATHNAME signals FILE-ERROR for a directory that goes up from the first one. SBCL makes the pathname.
- `%as-file-error` turns a refusal of the file system into a FILE-ERROR in its own words.

### Logical pathnames

- A logical pathname is the same structure, with a host string in capitals and the device `:UNSPECIFIC`.
- A name is logical when a defined host stands before its colon. A host cannot be all digits.
- A slash in a logical pathname is a PARSE-ERROR. SBCL reads it as a file name.
- `%logical-hosts` lists hosts, with translations as two pathnames. SBCL gives back the set strings.
- SYS leads to `/clara`. LOAD-LOGICAL-PATHNAME-TRANSLATIONS reads `/clara/site/host.translations`.
- Words go into a file name in small letters.
- EQUAL holds logical pathnames apart by version, and passes over other versions, as in SBCL.
- TRANSLATE-PATHNAME pairs the stars by their order, as SBCL does.

### Truenames, directories and DIRECTORY

- `%true-name` gives an absolute name, spelt as the disk spells it.
- The truename names the volume only when the file is not on the default volume.
- `clara:provide-files` has a function to make a directory. ENSURE-DIRECTORIES-EXIST returns the name as
  given, and whether it made a directory.
- DIRECTORY walks one directory at a time itself (`%walk`).
- A star fits the directories of one place. `**` is this directory and every one below.
- DIRECTORY follows a star in a directory.
- The star of DIRECTORY fits names with and without a type. SBCL lists only names without a type.
- DIRECTORY gives truenames, each once. A directory that is not there gives NIL.
- `*.*` lists directories too.

### What a stream is

- `clara:make-stream` makes a stream of two functions: one writes a string, one gives the next line. The
  printer in C makes strings.
- A `%STREAM` has a `kind`: STRING-STREAM, FILE-STREAM, SYNONYM-STREAM, TWO-WAY-STREAM, BROADCAST-STREAM,
  CONCATENATED-STREAM, ECHO-STREAM, or NIL for a system stream.
- `of` holds what a stream stands for: a symbol, a pair of streams, or a list of streams.
- `%output` and `%input` follow synonym and two-way streams to the stream that writes or reads (`%leads-to`).
- After 64 steps that is an error, so a synonym of itself does not hang the machine.
- `fresh` is kept on the last stream, so FRESH-LINE is right through any number of synonyms.
- `%output` and `%input` first ask whether the stream writes or reads by itself, one test for the console and
  a string.
- A broadcast stream has a function that writes to each of its streams. With none it swallows the text.
- The seven kinds are classes below STREAM (lisp/clos.lisp). CLASS-OF gives the class of the kind.
- The kernel's printer (kernel/lisp/print.c) knows a stream by its number of slots. The two change together.

### The text of a stream that is read

- A stream that is read has a text, a place in it and an end: `text`, `at` and `end` of `%STREAM`
  (lisp/boot.lisp).
- READ-CHAR, PEEK-CHAR, UNREAD-CHAR, READ-LINE and READ all move `at`, so a program mixes them on one stream
  in any order.
- A string stream's text is its string. A simple string is not copied. A string with a fill pointer is copied.
- The console, a terminal window and a connection give lines (`clara:make-stream`).
- When a reader of characters has used the text up, `%more` asks for the next line and puts it there with its
  newline.
- READ-LINE with nothing left asks for the line itself.
- LISTEN and READ-CHAR-NO-HANG answer from the text and never wait. A pressed key that is no line yet is
  unknown to them.
- CLEAR-INPUT forgets the rest of a typed line, and leaves the characters of a string.
- WITH-INPUT-FROM-STRING evaluates `:start` and `:end` in the order written. SBCL evaluates `:start` first.
- WITH-INPUT-FROM-STRING evaluates the string and the options outside the reach of the body's declarations.

### READ on a stream

- The reader is in C (`%READ-FROM-STRING`) and turns its whole string into UTF-8 at every call.
- `%read` hands the reader 512 characters and on to the end of their line. When the form goes on past the
  part, the part doubles.
- With a sixth argument, `%READ-FROM-STRING` gives NIL and that argument where it would signal END-OF-FILE
  inside a form.
- `%read` then takes a longer part, or asks the stream for its next line.
- A stream with no more text inside a form is END-OF-FILE whatever `eof-error-p` says, as in SBCL.
- The reader evaluates a form after `#.` only when the whole form is there (kernel/lisp/read.c). A short part
  runs nothing.
- READ signals the reader's error with the stream behind the broken form. `%pass-over` reads it again under
  `*READ-SUPPRESS*`.
- When that fails too, `%pass-over` passes one character. SBCL stops where the error is and reads on inside
  the broken form.
- READ takes the one blank behind a form, as SBCL's does. READ-PRESERVING-WHITESPACE leaves it.
- A READER-ERROR counts its line and column from where its form began.

### The seven stream variables

- `*TERMINAL-IO*` holds the terminal stream of a thread. `clara.console:start` sets it and a REPL window binds
  it to the window's stream.
- Until the console starts, `*TERMINAL-IO*` is a two-way stream of the first `*STANDARD-INPUT*` and
  `*STANDARD-OUTPUT*`.
- Another thread, such as an application, has the console for its terminal. Its questions go to the serial
  port.
- `*QUERY-IO*`, `*DEBUG-IO*`, `*ERROR-OUTPUT*` and `*TRACE-OUTPUT*` are synonym streams for `*TERMINAL-IO*`,
  as in SBCL.
- `*STANDARD-INPUT*` and `*STANDARD-OUTPUT*` are the streams themselves, where SBCL has synonym streams.
- The reason: every FORMAT and prompt line goes through them, and a synonym costs each a step.
- `(eq *terminal-io* *standard-output*)` is T at a prompt, where SBCL says NIL. Nothing should lean on that.
- WARN writes to `*ERROR-OUTPUT*`. A thread that fails says so on `*ERROR-OUTPUT*`.
- The debugger, and `%give-up` where no debugger stops, use `*DEBUG-IO*`. TIME writes to `*TRACE-OUTPUT*`.
- DRIBBLE stands in for `*ERROR-OUTPUT*` too, besides `*STANDARD-OUTPUT*` and `*STANDARD-INPUT*`, for as
  long as its record is open, so a WARN goes into the file (lisp/boot.lisp, issue #619). It now stands in
  for `*DEBUG-IO*` as well, so the debugger's prompt and its lines go into the file too (issue #758). What
  reaches the terminal another way still stays out of the file.
- As a stream designator, T names `*TERMINAL-IO*` and NIL the standard stream.
- FORMAT keeps its own rule: T is `*STANDARD-OUTPUT*` and NIL a string.

### Y-OR-N-P and YES-OR-NO-P

- Both are one function in lisp/boot.lisp, `%ask`. It is told the two words and whether the whole word is
  necessary.
- They ask as SBCL does: the question, a space, and `(y or n) ` or `(yes or no) `.
- A bad answer gets `Please type "y" for yes or "n" for no.`
- An answer is a line. For Y-OR-N-P the first character decides. An empty line or a line that begins with a
  blank is asked again.
- A question first forgets what a form left unread of an earlier line.
- The question is made before it is written, so a bad control string writes nothing.
- At end of input a question signals END-OF-FILE, as under SBCL.
- YES-OR-NO-P rings `%bell` once before it asks, for your attention, on a machine with a sound card.
  Y-OR-N-P rings nothing (issue #392).
- `lisp/sound.lisp` hands the ring over when it loads, with `clara:provide-bell`, as it hands over FORMAT
  with `clara:provide-format`. A machine with no sound card asks the same and stays silent.

### Concatenated, echo and broadcast streams

- A text stream has a text, a place in it, and `%more` (lisp/boot.lisp) to fetch more.
- A concatenated stream fetches from its first stream and drops it at its end. An echo stream fetches from its
  input.
- So all reading functions work on both without special code.
- Both fetch one character at a time (`%pull`). READ and READ-LINE fetch the rest of a line at once.
- The reason: an unread character stays on the inner stream, as the standard, SBCL and the ANSI suite expect.
- An echo stream echoes a character when it is read, not fetched (`%read-to`). A character put back with
  UNREAD-CHAR is not echoed again.
- A read from a closed one is an END-OF-FILE that names the outer stream. SBCL signals CLOSED-STREAM-ERROR on
  the inner one.
- An echo stream is not a TWO-WAY-STREAM, unlike SBCL.
- CONCATENATED-STREAM and ECHO-STREAM are classes below STREAM (lisp/clos.lisp).
- INTERACTIVE-STREAM-P asks the inner stream.
- READ-BYTE and WRITE-BYTE go through concatenated, echo and broadcast streams.
- `%byte-end` finds the stream of bytes behind them. `%bytes-p` takes a direction, because echo and two-way
  streams have two ends.
- `%takes-all-p` is true for a broadcast stream with no streams. STREAM-ELEMENT-TYPE gives T for it.

### Stream errors and closed streams

- STREAM-ERROR keeps its stream (STREAM-ERROR-STREAM).
- An END-OF-FILE that Lisp makes has a report: it asks STREAM-ERROR-STREAM and names the stream that has
  nothing more to read (issue #393). Before, it said a fixed sentence and named nothing.
- READ names its stream to `%READ-FROM-STRING` in a seventh argument, and the READER-ERROR or END-OF-FILE
  keeps it.
- `read-from-string` of an empty string now keeps a stream too, the rest of that string (`%read-string`,
  lisp/boot.lisp, issue #393). Before, such an END-OF-FILE kept none.
- A condition of READ-FROM-STRING keeps the string and how far the reader came.
- STREAM-ERROR-STREAM of such a condition makes a stream of the rest of the string at the first ask. It gives
  the same one after.
- SBCL has a stream for the string from the start.
- A condition that LOAD's reader makes is a plain ERROR, and has no stream.
- A TYPE-ERROR for the wrong direction carries `(and stream (satisfies input-stream-p))`, or the same with
  OUTPUT-STREAM-P.
- Writing to a closed stream is an error.
- Reading from a closed string or file stream finds its end. SBCL signals an error there.
- A closed stream that stood for others refuses both reads and writes.

### The column of a stream

- Each stream counts its own column. WRITE-STRING counts the characters after the last new line, and keeps the
  count in the stream.
- The console, a window, a file and a stream of `clara:make-stream` thus know their column with no function of
  their own.
- `~T` asks the stream for the column, as SBCL does.
- A stream that stands before other streams asks them for the column.
- A broadcast stream takes the first answer of its streams, in their order, as SBCL does.
- A synonym stream and a two-way stream get the column through `%output`, which gives the stream that they
  lead to.

### Writing to strings and sequences

- WITH-OUTPUT-TO-STRING writes to a program's string when one stands behind the variable. That string has a
  fill pointer.
- WRITE-STRING and WRITE-LINE take `:start` and `:end`.
- READ-SEQUENCE fills a string, vector or list from `:start` to `:end`, and gives the place after the last
  element written.
- WRITE-SEQUENCE writes that part and gives the sequence. Both take integers on a stream of bytes.
- READ-SEQUENCE copies the stream's text with REPLACE, and asks for more with `%more`. It does not call
  READ-CHAR for each character.
- WRITE-SEQUENCE signals a TYPE-ERROR for an element that is not a character (`%written-character`).
- The stream argument of both must be a stream, not T or NIL, as in SBCL.
- MAKE-STRING-OUTPUT-STREAM asks UPGRADED-ARRAY-ELEMENT-TYPE whether the element type upgrades to NIL.
- Then the stream keeps a string of the element type NIL. Its write function signals a TYPE-ERROR for each
  character.
- STREAM-ELEMENT-TYPE gives NIL for such a stream. SBCL makes a stream of characters there.
- Each other type makes a stream of characters. BASE-CHAR and CHARACTER give the same stream.

### OPEN

- `:io` is one stream with one place. The file is made at CLOSE.
- `:probe` gives a closed stream that keeps the pathname.
- `:new-version` and `:rename-and-delete` do what `:supersede` does.
- `:rename` keeps the old file as the whole name plus `.bak`, as in SBCL.
- `:overwrite` and `:append` need a file.
- `:if-exists` is `:error` by default, as in SBCL. The standard says `:new-version`.
- OPEN with `:if-does-not-exist :create` makes the file also for a stream that reads.
- OPEN takes `:external-format` `:default` or `:utf-8` only.
- STREAM-EXTERNAL-FORMAT is `:UTF-8` on a character file stream, and `:DEFAULT` otherwise.
- WITH-OPEN-FILE takes declarations.
- The slot `of` of a file stream holds a vector, listed above `%element-width` in lisp/boot.lisp.

### Streams of bytes and FILE-POSITION

- `:element-type '(unsigned-byte 8)` gives a stream of bytes for READ-BYTE and WRITE-BYTE.
- A stream of bytes takes any integer type with a size, such as `(signed-byte 16)`, `(mod 300)` and BIT.
- For an `:element-type` that is an OR of ranges, the widest part decides (`%element-bits`).
- An integer takes one, two, four or eight bytes, the lowest first. Place and length count in integers.
- A stream of bytes refuses characters, and a stream of characters refuses bytes.
- A stream of bytes keeps them in a string, so a byte of the file takes four bytes of the heap.
- FILE-POSITION and FILE-LENGTH count in bytes, so `é` moves the place by two, as in SBCL.
- The reason: with characters, two streams on one file give one place two numbers.
- An ASCII file costs nothing. Another file counts bytes from the last place asked for (`%read-place`).
- A character stream moves only to the start of a character. A place past the end is an error. SBCL moves
  anywhere.
- After a move back, a stream writes over its text with `%write-over`.
- A string stream counts characters from its start. A string stream that is written to moves too, with
  FILE-POSITION (issue #546). The next write goes over what is there, from the new place, and past the old
  end it lengthens the string.
- GET-OUTPUT-STREAM-STRING gives the text of such a stream as far as the writing came, then begins the
  stream empty again.
- The terminal, a two-way stream and a concatenated stream have no place and answer NIL.
- A broadcast stream answers for its last stream.
- FILE-LENGTH refuses a stream that OPEN did not make with a TYPE-ERROR.

### How a file stream writes its file

- A stream holds its whole file in memory.
- FINISH-OUTPUT and FORCE-OUTPUT write a file stream to its file, with the function in slot 7 of the stream
  vector.
- A file stream sends only what is new, and the FAT driver adds it to the file.
- A stream knows how much of its text the file has. A stream that finds a different `stamp` writes the file
  whole.
- A stream of `:io` and a stream that writes over a part also send only what changed (`%send-bytes`,
  `%send-text`).
- Item 10 of the state of a file stream holds what the stream wrote over since the last send
  (`%written-over`).
- For a byte stream it is a list of parts, the highest part first. A part is a pair: the first byte and the
  byte after the last.
- `%over-part` takes each byte that goes over what the file has into a part that it overlaps or touches. Parts
  that are only near stay apart.
- The highest part first lets a stream that writes forward extend its first part at a cost that does not grow
  with the parts.
- For a character stream it is one range: the first character, its place in bytes, and the character after the
  last.
- That last character is NIL when the bytes after the part moved, and the part then goes to the end of the
  file.
- `%add-bytes` lays the sectors of each part one after the other in its memory and gives the list of parts to
  the FAT driver.
- `add-to-file` (lisp/fat.lisp) takes FROM as a number or as a list of parts `(from . to)`.
- `add-to-file` writes each part in its own sectors, with their head and tail read from the disk. It writes
  the table and the entry once, under one lock.
- The parts are in order and apart, each from at most KEPT. Only the last can end past KEPT, and at SIZE when
  the file grows.
- Writes at the bytes 600, 601 and 2999 of a file of 3,000 bytes send the parts 600 to 602 and 2999 to 3000.
- A FORCE-OUTPUT costs about 0.3 ms.

### LOAD

- Without `:print`, LOAD gives a source to the kernel (`%load-text`), which says the file and line of a failed
  form.
- Otherwise `%load-forms` reads and evaluates the forms one by one.
- `:verbose` writes `; loading #P"..."` and `:print` writes `; value, value`.
- `*LOAD-VERBOSE*` and `*LOAD-PRINT*` start as NIL.
- `:external-format` takes only `:default` and `:utf-8`.
- LOAD binds `*READTABLE*` in C beside `*PACKAGE*` (`lisp_load_text`), once the variable has a value.
- A file that sets `*READTABLE*` to its own is read by it, and nothing after the file is.
- A file that changes the readtable it was given changes it for everyone.
- LOAD binds `*READTABLE*` and `*PACKAGE*`, and not `*READ-BASE*`, as SBCL.
- A `setq` at a prompt sets a variable for every thread. A REPL window binds only `*PACKAGE*` and the streams.
- The system reads its own files with base ten and the standard reader (`loaded-function`, lisp/windows.lisp).
- LOAD gives the collector a turn after each form (`%collect-between`), as the REPL does.
- The system's own files get no turn after each form. It makes the start of a new world slower, and their
  objects stay.

### COMPILE-FILE

- A compiled file is a text, so it loads on both processors.
- EVAL-WHEN follows CLHS 3.2.3.1, and `#.` has happened.
- `%dump-text` writes every symbol with its package, for the standard syntax with KEYWORD as package.
- The first line is `;;; ClaraOS compiled file 2`. LOAD knows a compiled file by it. The type is `fasl`.
- LOAD accepts each form number, so a file of form 1 loads as before.
- A LOAD of 0.0.240 does not have `%load-table` and `%load-array`.
- Ten macros (`%compile-time-macros`), such as IN-PACKAGE, DEFMACRO and DEFSETF, are evaluated at compile time
  and written.
- COMPILE-FILE evaluates a DEFINE-SYMBOL-MACRO as it meets it and writes it into the compiled file, as it does
  a DEFMACRO.
- The three values are the truename, any warning, and any warning other than a STYLE-WARNING.
- `*COMPILE-VERBOSE*` and `*COMPILE-PRINT*` start as NIL. SBCL has `*COMPILE-VERBOSE*` T.

### Macros in a compiled form

- COMPILE-FILE expands the macros of a program.
- COMPILE-FILE compiles each form one time and discards the code, with no new walker.
- A hook of COMPILE-FILE on `*MACROEXPAND-HOOK*` records each macro call and its expansion.
- `%dump-replaced` writes a copy of the form with the expansions in the positions of the calls.
- Only the macros of a program are expanded in the file.
- Reason: a system macro has the same effect in each version, and its expansion can name internal functions
  that change.
- A compiler macro is an optimization that LOAD applies.
- The file keeps system macros and compiler macros as the source has them.
- A form in a QUOTE stays as it is. The copy does not go into a QUOTE.
- For LOAD-TIME-VALUE the hook gives the compiler the form, and COMPILE-FILE does not evaluate it.
- The file keeps the LOAD-TIME-VALUE, with the macros in its form expanded.
- A form with an expansion that contains a function goes into the file as the source has it. LOAD expands its
  macros.
- A macro call that signals an error stays in the file as the source has it, and LOAD gives the error.
- The other calls of that form are expanded. The compiler of ClaraOS does not stop at such a call.
- COMPILE-FILE compiles only a form that names a macro of a program. `%names-macro-p` looks for such a name.
- A file that has no macro of its own compiles in the same time as before.

### Forms in a MACROLET

- The forms in a MACROLET, a SYMBOL-MACROLET and a LOCALLY at the top level are top-level forms.
- `%compile-top-level` keeps a list of the forms around the position.
- `%wrapped` puts each inner form back into those forms before COMPILE-FILE evaluates or writes it.
- COMPILE-FILE expands a local macro at the top level with the environment of its position.
- A small macro, `%environment-here`, gives `%top-level-expansion` that environment.
- COMPILE-FILE evaluates `%environment-here` in the forms around the position.
- The declarations of a LOCALLY go around each form of its body.

### Objects with no text in a compiled file

- An object without a text is `(%load-object n form)`, then `#.(%loaded n)`, in the order of CLHS 3.2.4.4.
- `%dump-text` writes `#1=` and `#1#` for a list or simple vector that a form contains two times. The reader
  makes one object again.
- A list that contains itself has a label too. A form with no such object has no label.
- A hash table is two forms: MAKE-HASH-TABLE with the same test, and `%load-table` with the keys and values.
- The second form comes after the first, so a hash table can contain itself.
- An array of objects is two forms: MAKE-ARRAY with the same dimensions, and `%load-array` with the elements.
- A simple vector stays a text, `#(...)`.
- An array in the file has no fill pointer and is not adjustable. The standard permits that (CLHS 3.2.4.2.2).
- Only a function has no text. For a source with a function as a constant, COMPILE-FILE signals the error of
  MAKE-LOAD-FORM.

### Modules and WITH-COMPILATION-UNIT

- REQUIRE asks `clara:*module-provider-functions*`, and is an error only when no function loads the module.
- REQUIRE never asks Parker, because Parker must not install without the user's ask.
- Module names compare with STRING=.
- WITH-COMPILATION-UNIT is a PROGN that takes `:override` only.

### Time zone and universal time

- `clara:*time-zone*` holds the time zone in hours behind Greenwich, as Common Lisp counts it: 5 for New York
  in winter.
- `clara:*time-zone*` takes a rational multiple of 1/3600 from -24 to 24 (`time-zone-p`, lisp/system.lisp).
- So the account of a world keeps a ratio. The zone is not in minutes in a second variable.
- ENCODE-UNIVERSAL-TIME and DECODE-UNIVERSAL-TIME accept the same values. DECODE-UNIVERSAL-TIME gives back the
  ratio as its ninth value.
- `decode-universal-time` and `get-decoded-time` are in lisp/boot.lisp, with the day of the week from 1900
  that began on a Monday.
- `encode-universal-time` is there for FILE-WRITE-DATE.
- A year below 100 lies within fifty years of now. A time before 1900 is an error.
- Daylight saving time is never in force.
- The dates of files (lisp/fat.lisp) and the clock of the windows go by `clara:*time-zone*`.
- lisp/fat.lisp writes and reads local time with `clara:*time-zone*`.
- For the dates of files, a time zone of whole seconds counts as itself. Any other counts as Greenwich.
- With no clock, the date is the first of January 1980.
- lisp/tls.lisp keeps its own date lines for certificates, always in Greenwich time.

### The directory /home

- Definitions are kept as text in `/home` on the boot volume. A world made from the files loads that text.
- `/home` is the user's. A system makes it at its first start, and no upgrade touches it.
- `init.lisp` is the user's. The REPLs write `defined.lisp` (`clara.repl:*record*`,
  `clara.system::record`).
- A top-level typed form that ran without error and defines something goes into `defined.lisp`.
- The first word decides: DEFINE-, a DEF word of the language or a macro, or LOAD.
- A new definition of a name replaces the old one in place.
- The name is the first two words in the read package. A `(cl:in-package ...)` line marks each change of
  package.
- defined.lisp records the package of a typed definition, and nothing of the base or the case.
- A typed text stays when the standard reader reads it the same (`same-reading-p`, `alike`).
- Otherwise the printer writes the form with standard syntax and `*PRINT-CIRCLE*` true (`kept`). An unreadable
  form is not written down.

### What leaves defined.lisp

- The launcher's two remove functions also remove the form. Other undo forms are not written.
- `(fmakunbound 'name)` removes from /home/defined.lisp the DEFUN or DEFMACRO, the DEFGENERIC and each
  DEFMETHOD of the name. The name is held as a symbol (`defined-by`, `taken-p`, issue #308). A name of
  another package than the one that defined it is a different symbol, and finds nothing. A name that
  is worked out, as in `(fmakunbound (car names))`, is no symbol at the time it is written, and finds
  nothing either.
- A DEFCLASS stays in the text, as it must, when `(fmakunbound 'name)` takes out the reader, writer or
  accessor that one of its slots made. The FMAKUNBOUND itself goes into the file after the class
  (`accessor-fmakunbound-p`, `provides-accessor-p`, issue #308). A world made again runs it, and has
  no such function either.
- The kept text tells methods apart by qualifiers and specializers. Else a world made again keeps only the
  last method.
- A MAKUNBOUND at a prompt takes the DEFVAR out of /home/defined.lisp (`taken-back` in lisp/system.lisp).
- `note` writes `(clara.windows:load-application "NAME")` into defined.lisp for an application whose package a
  form needs (`needs`, `needing`).
- So the file has a line that loads the application's file first.
- REMOVE-APPLICATION at a prompt removes the line (`taken-back`). init.lisp gets no line.

### Reads of /home/defined.lisp

- The system reads `/home/defined.lisp` with `CLARA:READ-AS-WRITTEN`, without evaluation, when it looks for
  the definition that a new one replaces.
- It also reads it that way when it says what a world has of the file, and when a definition is taken out.
- The standard reader reads defined.lisp (`as-written` with `own`), in base ten.
- `*READ-EVAL*` at NIL for those reads is not used: a definition with a `#.` could not be read.
- Then new definitions would be written at the end beside the old.
- A mark beside the text is not used: it changes a file that every later system reads and that its owner
  changes by hand.
- An `(in-package #.(...))` ends what the system knows of the file there, as a package that is not there does.
- `(ed 'name)` opens the file at the form that defined a function named by a prompt (`place-of-name`,
  `ed-target`, issue #618). The name is held as a symbol, as FMAKUNBOUND holds it, so one of another
  package finds its own form.
- When a function kept no form but a lambda expression, `ed-target` gives that text with no file, and
  `ed` opens it in Emma (issue #618).
- A function that kept neither, such as one the kernel compiled with no form to keep, is refused by
  `ed`, in words that say so.

### The load of the text in /home

- Each file loads in a thread with one minute (`*patience*`). A LOAD of one of the two files from either is
  refused.
- After two failed starts in a row the text is not loaded.
- A new world that loads the file evaluates each form once, with any form after `#.` in it.
- The form's own text is then read by READ-FROM-STRING, inside what passes a failed form over.
- So a `#.` that fails is one form passed over.
- A form that fails is reported and skipped. The forms of a failed package change are skipped with it.
- An unreadable form is skipped alone.
- The loader asks `*READ-SUPPRESS*` for the end of a form it could not read (`end-of-unread`,
  lisp/system.lisp).
- It passes over that form, says so with the reader's reason, and reads on.
- Forms are not told apart by where a line begins, because that holds only for what the system wrote.
  init.lisp is all the user's.
- Parentheses are not counted in Lisp, because that would be a second reader.
- A text whose parentheses do not come out even cannot be gone through to its end. The rest of it is passed
  over as one.
- `records` sees an unreadable form as a form that defines nothing which is known.
- So a form typed again finds the one it replaces behind it, and FMAKUNBOUND takes out what stands behind it.
- A world that comes back from its image has that form like the others, and does not report it at every start.

### Forms of /home tried again

- What was passed over is tried again when the rest of the file has been loaded, in the order of the file
  (`try-again`).
- Each form is read in its own package, round after round, for as long as a round takes one of them.
- A form that stands before what it needs goes well then, and so does a chain of them.
- A form typed again is not put at the end of the file. The file stays in the order of first definition.
- init.lisp gets no help from that way.
- A form is tried again only when another has gone well since it failed (`took`).
- The loader evaluates a form again only when the name its condition names is there now (`wanting`,
  `arrived-p`, `ready-p`).
- The names are of an UNDEFINED-FUNCTION, an UNBOUND-VARIABLE, a PACKAGE-ERROR or another CELL-ERROR
  (`clara.clos::there-p`).
- The minute that a file is given covers the rounds too.
- The report says what failed in the end, once for each form, with its last reason, and nothing of the tries.
- A form that went well the second time is counted with the ones that were loaded.

## Devices

Devices are the drivers of ClaraOS, all in Lisp: PCI, the virtio devices, the USB controllers, hubs and
devices, keyboards and pointers, and the sound cards. They live in lisp/pci.lisp, lisp/virtio.lisp,
lisp/usb.lisp, lisp/ehci.lisp, lisp/uhci.lisp, lisp/input.lisp, lisp/disk.lisp, lisp/random.lisp,
lisp/sound.lisp and lisp/hda.lisp, with the table of interrupts in kernel/interrupt.c.

### PCI and interrupts

- Lisp reads the PCI configuration space where the MCFG table puts it (lisp/pci.lisp), behind every bridge.
- A driver is Lisp, with config space, registers, page frames and interrupt events from CLARA.UNSAFE.
- A device interrupts only by message: MSI-X or MSI. A device without messages cannot interrupt.
- lisp/pci.lisp sets up MSI or the MSI-X table, the table when a device has one.
- On AArch64 the kernel drives a GICv2m frame and the interrupt translation service. On x86_64 the local APIC
  needs no setup.
- kernel/interrupt.c keeps the table of handed-out interrupts.

### Virtio devices

- lisp/virtio.lisp drives virtio version 1 over PCI, with plain queues. Only the disk and the network card ask
  for optional features.
- One file has what all virtio devices share. Each device kind has its own file.
- The keyboards and pointers, the network card and the sound card each have a thread. The disk and the
  random device have none.
- The network card's pages are its own.
- Keys come from virtio's random device (lisp/random.lisp), as they come, with no rule.
- Reason: a world restored twice would make the same numbers twice.
- Without the random device the machine fetches nothing by HTTPS and says why.

### Keys and keyboards

- A non-character key goes on as a code past the last character code. Alt and Shift each add a number to
  the code: `clara.input:+alt+` and `clara.input:+shift+` (issue #157).
- Ctrl with one of the four arrows gives the arrow's code plus `clara.input:+control+`, #x400000
  (`key-character`). Ctrl with another key that types no character gives that key alone.
- Ctrl with a letter and Shift held adds `+shift+` to the control character, so the driver says Shift
  first (`key-character`, issue #159).
- Alt adds `+alt+` after that in `type-key`, so Alt-Ctrl-Left is `+alt+` plus `+control+` plus `+left+`.
  Shift adds `+shift+` there too, for a key with no character. A window can then tell Shift with an arrow
  from the arrow alone (issue #157).
- `clara.input:plain-arrow` gives the arrow alone for an arrow with `+control+`, and keeps Alt. It gives every
  other code unchanged.
- A window that gives Ctrl with an arrow no meaning of its own calls `plain-arrow` on the code: Jaid, Parker,
  Settings and Violet.
- Keys and pointer can go to a function, which the window manager uses.
- A USB keyboard or pointer is read by its own report descriptor, not the boot report, because the UTM tablet
  has none.
- A device is a keyboard because its descriptor has keys.
- A USB keyboard reports the keys that are down. The difference to the previous report gives the key ups
  first, then the key downs.
- After that a key goes through the same character table, modifiers and repeat as a virtio key.
- Each such USB device has its own thread for repeat and delivery. The controller thread only stores a report.
- Of reports that the thread misses, the oldest go.
- Not there: keyboard lights, and keys outside the keyboard page.

### Pointers

- Mice and tablets move one pointer.
- A button is down when it is down on any device. Each device has a thread.
- `move-pointer` in lisp/input.lisp reads the buttons with the pointer's lock held.
- In the same step the change goes into a list for the `send-pointer-to` function.
- One thread tells the list at a time: the thread that finds nobody telling empties it (`tell-pointer`).
- No thread is added for this, and no lock is held while the function runs.
- `pointer-changed` is signalled once for each change after the function heard it.
- A thread stopped while it tells leaves the list to the next change's thread.
- In QEMU, two fingers on a touchpad are the wheel.
- The system has no PS/2 or I2C driver for the touchpad of a real machine.

### USB controllers

- xHCI, EHCI and UHCI are driven. lisp/usb.lisp is the xHCI driver and has all common code.
- UTM on Apple silicon and QEMU give xHCI. UTM as x86_64 gives one EHCI and three UHCI on the same ports.
- lisp/ehci.lisp and lisp/uhci.lisp have the same fourteen functions. lisp/usb.lisp calls them through the
  macro `older`.
- OHCI is named in the report and not driven.
- UHCI uses I/O ports, so it is an x86_64 controller here.
- An older driver file knows no devices. It takes a list of stages and gives an xHCI result code and a byte
  count.
- lisp/usb.lisp gives older-kind devices the lowest free address. xHCI gives addresses itself.
- EHCI starts before UHCI. Else each device is found, lost and found again.
- A port with a slower device after reset goes to the companion controller.
- When a port of a UHCI controller at the root becomes empty, `give-back` gives the port back to the EHCI
  controller (`port-back`).
- So a fast device that comes next to that port is found at the EHCI controller.
- `give-back` puts its job on the thread of the EHCI controller (`controller-work`). It calls `port-back`
  itself when that thread does not run yet.
- `companion-of` finds the EHCI controller in the same PCI bus and slot, at a higher function.
- `shared-port` gives the EHCI port of a companion port, by HCSP-PORTROUTE when the controller has it.
  Otherwise each companion has N_PCC ports in turn.
- `port-back` writes the port owner bit to 0 only when it is 1, and keeps the change bits and the enable bit
  out of the write.
- A UHCI controller has no companion, so its `port-back` and `shared-port` give NIL. No OHCI port is given
  back, because OHCI has no driver.
- `place-look` in lisp/usb.lisp writes back to an xHCI port only the change bits that its read showed.
- So a change that comes between the read and the write stays set, and the look for its event finds it.
- `port-look` of EHCI and UHCI writes back the value that it read, and only when the read showed a change. The
  change bits are "write 1 to clear", so the write clears only those changes.
- A hub's branch of `place-look` clears each change bit that the hub said, one at a time.
- Known limit, of the hardware: a change bit holds one change of its kind, so a look can miss a second change
  of the same kind.
- When the second change comes before the read, the read shows only the state after both changes.
- When the second change comes after the read, the write that takes back the first change takes back the
  second too. The next look shows the state after it, but not as fresh.
- The hub's window is longer, one control transfer for each bit, but the limit is the same.
- The loss does no known harm: `look` also acts on the present bit, and `arrive` comes after the
  write. The comments in `place-look` and in each `port-look` say so.
- A device that did not start is switched off at its port. Else it answers in place of the next device.
- Older kinds get 32-bit memory. A higher page is refused, and nothing is copied lower.
- Nothing comes from the firmware. Each controller is stopped and reset.
- A ring is one page: 255 entries and a link. One operation at a time on each ring, so a ring cannot fill.
- One thread for each controller does all speech to it. That replaces a lock.
- START does the first round in its own thread and starts the controller thread last, so boot lines come
  before the prompt.

### Polls of the older controllers

- EHCI and UHCI raise interrupt lines. The system takes only message interrupts (kernel/interrupt.c), so they
  poll.
- The thread polls reports each 10 ms while a keyboard or mouse is read, else four times a second.
- Ports are polled four times a second.
- A transfer is polled by frame count for the first 4 ms, then each 10 ms.

### USB devices and takers

- lisp/usb.lisp knows one class, hubs. `take-devices` names a taker of other classes, and a second start
  replaces the first.
- It gives requests (`control`), reports (`listen-at`) and bulk bytes (`carry-at`, `carry`).
- lisp/input.lisp takes keyboards and pointers. lisp/disk.lisp takes disks and looks through the devices
  itself.
- `clara.usb:*after-start*` lists the functions that START calls after it found the devices. lisp/usb.lisp
  knows nothing of disks.
- An error of one such function prints `usb: what was to follow the start did not: ...`, and the others run.
- lisp/disk.lisp puts `usb-again` on that list. So a start typed at the prompt keeps each USB disk and its
  volumes.
- `usb-again` gives the old disk object the new pipes (`reopen`) when the stick at the same place has the same
  number of sectors.
- Otherwise `usb-again` loses the disk as at a pull, and finds a new disk as at a plug-in.
- `usb-again` does nothing when `*bus*` is the device list of an earlier start, as in a saved world that
  starts again.
- After the start, speech to a device goes through `in-turn` in the controller thread. The caller leaves a
  function and waits.
- A stopped thread waits until the function returns or leaves the list unstarted, because the function writes
  its memory.
- Devices come and go while the machine runs. A gone device gives back its slot and pages.

### Hubs

- Hubs are supported. LOOK serves controller and hub ports. Look and reset differ three ways each.
- A device location is its port chain, such as `port 4.2`. xHCI gets the same route, with the translator hub
  for a slow device.
- Five hubs in a row are the most.
- The hub endpoint is not asked again until the named ports are looked at. Else it answers at once, for ever.
- A pulled hub takes its devices, the farthest first.
- Not there: USB 3 hubs, and a slow device behind a fast hub at EHCI.

### Disks of USB

- A USB disk is a class 8 interface with SCSI commands in 31-byte bulk-only wrappers.
- It is a second disk kind in lisp/disk.lisp behind the same four functions. lisp/fat.lisp reads it unchanged.
- Names are looked up on the first volume, the boot volume, because USB disks come last.
- A pulled disk takes its volumes. Later requests give an error. Open files get nothing.
- Not there: UAS, sectors other than 512 bytes, disks over 2 TiB, devices with more than one disk.
- Nobody has tried a boot from a USB disk.

### Sound: voices, waves and the mix

- Two cards are driven: virtio's card and Intel's card, the card that UTM gives. All of it is Lisp.
- lisp/sound.lisp keeps the voices, periods and thread for both cards.
- A play adds a voice and returns. The card's thread mixes periods of a hundredth of a second, four ahead.
- A period is 480 frames. Time is frames, never a clock.
- A wave is a 1024-entry table. Its place is a whole number and 1048576ths, with no interpolation.
- The sine table comes from its series at load, 28 fraction bits, each entry the nearest to the real sine.
- Noise holds one number per cycle from a fixed sequence.
- A note rises over 256 frames and falls over 512, halved for short notes.
- The mix is scaled by 67108864 once and clipped to 16 bits. One wave at its loudest takes a quarter.
- `clara.sound:*volume*` is read for each period. It is set, not bound.
- The volume stays a number in lisp/sound.lisp, one place for both cards.
- A stop ends a note in ten thousandths of a second.
- A WAVE file of 8 or 16 bits, one or two sides, is read into page frames and resampled by the nearest earlier
  frame.

### Sound: plays, waits and the card's thread

- `wait` waits for the end. `together` hands its plays to the card in one piece.
- A melody lists note names by step, chords as lists, and a count at the end. Tempo is steps per minute.
- Play ends with a silent period. The card stops after 0.3 s of silence.
- Without a card every function gives NIL. A wrong note is an error. A dead card is given up once.
- A restored world finds the card anew.
- A machine with both kinds of card plays on the one that comes first on its bus.
- The sound card's thread tells whoever waits that the card is quiet, says why it gives up, and ends, in that
  order (`serve`, lisp/sound.lisp).
- A `wait` does not come back after the line. Else all who wait for a quiet card would wait for something said
  only when a card gives up.
- `request` in lisp/sound.lisp puts the request and the wait in the cleanup of an UNWIND-PROTECT, where
  nothing stops a thread.
- This is as the disk does it (`ask`, lisp/disk.lisp).

### Intel's sound card (HD Audio)

- lisp/hda.lisp drives Intel's card.
- The kind of card decides how a period goes to it, how it reports play, and how it starts and stops.
- The driver speaks to the codec through the controller's two rings, not the one-word register pair, which a
  controller can lack.
- The driver takes back the flag of an answer after every word. QEMU sends nothing more until then.
- The driver finds the path through a codec: from a wired output socket, through at most four mixers or
  selectors, to a converter.
- It uses the first such path of the first codec that has one. It switches on each part and sets each
  amplifier to pass sound unchanged.
- The ring is thirty-two periods, a third of a second. The driver writes two periods ahead of the card and
  keeps three more ahead.
- Latency is a twentieth of a second, as with virtio's card.
- The driver makes a played period silent again. A late driver gives a gap, never an old sound.
- A long substrate step comes to a safe point in the middle, so the card's thread gets its turn.
- A period has two kilobytes of the ring and uses 1920 bytes or 1764. Each begins at a multiple of 128.
- The card reports a finished period only while it has driver data. An empty stream would wake the thread a
  hundred times a second.
- The driver resets the stream at each start, so it begins at the start of its ring.
- Format: 48000 frames a second, or 44100 when the codec takes only that. 16 bits, two channels. Nothing is
  recorded.
- The card has one MSI message.
- QEMU drops what its codec holds when it falls behind (hw/audio/hda-codec.c, "drop buffer").
- Known limit: tried on QEMU's cards only. No plug detection, no external amplifier switch, no choice of
  outputs.

## The network

The network is the stack of ClaraOS in Lisp, from virtio's network card up to IPv4, IPv6, TCP, DHCP, DNS, a
machine that listens, TLS 1.3 and HTTP and HTTPS fetches. It lives in lisp/net.lisp, with TLS and certificates
in lisp/tls.lisp and the trusted roots in lisp/roots.pem.

### The stack

- The network is in lisp/net.lisp, with one card: virtio's network card, on lisp/virtio.lisp.
- Above the driver: ARP, IPv4 without fragments, UDP for DHCP and DNS, TCP, and HTTP to fetch a file.
- Frames are built and parsed in place in page frames, a byte at a time.
- One thread takes what arrives, hands it up, and sends immediate answers.
- A waiter looks again every second until an answer comes or patience ends.
- Checksums are C (`clara.unsafe:internet-sum`).
- DHCP runs when something first wants the network, not at start.

### The card's thread and `tend`

- `tend` runs 20 times a second with a connection, 4 with an address to keep, and once otherwise.
- For an unknown address it sends ARP, drops the packet and tries at its next turn.
- Packets to an own address or 127.0.0.1 go to the card's thread in a page frame.
- From the wire, packets for 127.0.0.1 or from the own address are dropped.

### TCP: send, receive and retransmission

- Data to send stays in the connection's memory until acknowledged. The card's thread sends, retransmits and
  gives up.
- `say-bytes` returns when all of its bytes arrived.
- Bytes go out under the connection's lock. Inside it, an unknown address is an error (`*waits*`).
- TCP keeps out-of-order pieces in one growing stretch of page frames, and acknowledges the bytes that have no
  gap.
- The window starts at ten pieces and grows by one for each acknowledgement (RFC 5681).
- It halves after three duplicate acknowledgements, falls to one after a silence, and never passes the
  receiver's room.
- Retransmission comes after three duplicates, or after 1 s, then 2, then 4.
- Partial acknowledgements send the next missing piece (RFC 6582).
- A zero window is probed with one byte.

### TCP: close, ICMP and ports

- A close is in the background: FIN after queued data, retransmitted, then the connection is forgotten.
- Data for a closed connection gets a reset.
- Each connection keeps the `*patience*` and `*again*` of its last user.
- An unreachable message ends only a connection that is beginning and has its number.
- Packet-too-big shortens the pieces. A reset is taken with the expected next number.
- Sequence numbers, DNS question numbers and source ports come from the random device.
- A used port rests two minutes. With 16384 ports that allows 130 connections a second.

### DHCP and DNS

- The lease is renewed from half its time. An expired lease is given up.
- A silent DHCP server is reported once and not asked again for a minute.
- Name servers are asked in turn, a second apart, and the next at once after a refusal.
- A truncated answer is asked again over TCP. A cached name expires with its time.

### IPv6

- An IPv4 address is a number. An IPv6 address is a list of eight 16-bit numbers, compared with EQUAL.
- Only packet code asks which kind an address is.
- `clara.net:*ipv6*` is on by default. It costs one router question and up to a second.
- The machine makes a link-local address and one for each router prefix, with the card's address as the second
  half (RFC 4862).
- It does no duplicate check and makes no address that hides the card.
- Neighbour and router messages need a hop limit of 255 (RFC 4861).
- IPv6 comes first when the own IPv6 address is global, IPv4 otherwise. A refused address passes to the next.

### A machine that listens (`serve`)

- A connection is a stream of two functions: one writes a string, one reads a line.
- `serve` opens a port and gives each connection to a user function in its own thread.
- The card's thread answers the handshake. No user code runs in it.
- A port takes as many connections as it was told (eight). One more is refused at once.
- A handler's error is kept, not printed. `(clara.net:serving)` shows the last one.
- Ports belong to the world (`*doors*`). A restored world listens again. A thread fetches the address.
- There is no web server and no server-side TLS, by Julio's ruling.

### Reads and writes of a connection

- The buffer is compacted when all of it, or sixteen thousand bytes, was read.
- The window is the free room behind the data. A read that frees room from near zero tells the other side at
  once.
- A write returns when queued. `close` sends FIN behind it.
- A stream of lines keeps its connection when bytes come that the window has no room for. The other machine
  sends them again.
- A fetch ends the connection there. This is how it finds a file that is too long.
- While `clara.net:*latin-1*` is true, `take-line` gives a line that is not UTF-8 as Latin-1. The variable is
  NIL at first, and such a line is then an error.

### A text with a secret

- A program binds `clara.net:*secret*` to T around the write of a text with a secret. It is NIL at first, so
  other traffic is as it was.
- With the mark, `say-bytes` notes in the slot `secret` of the connection how far its memory to send holds a
  secret.
- While `secret` is above 0, an acknowledgement writes zeros over the bytes that it frees (`heard-of`).
- So TCP keeps a segment until the other side has it, and overwrites it then.
- While `secret` is above 0, `make-way` and `release-out` write zeros over the old memory first.
- With the mark, `write-text` writes zeros over its memory of the text before it frees it.
- With the mark, `write-secure` writes spaces over a piece that it copies. A piece that is the caller's string
  is the caller's to overwrite.
- `clara.net::wipe-memory` writes zeros over the bytes at an address of any alignment. TLS calls it too.
- `send-frame` notes the page of a frame in the slot `hushed` of the card while `*secret*` or
  `clara.net::*secret-frame*` is true.
- `take-back` takes the pages that the card gave back, and writes zeros over the 1526 bytes of each page in
  `hushed` before it makes the page spare.
- The zeros come only after `queue-take` gives the page back, because the device does not touch a buffer
  after it marks it used.
- `send-frame` calls `take-back`, and `tend` calls it while `hushed` has a page. So the zeros come at most
  about one second after the card gives the page back.
- `pump` and `again` bind `*secret-frame*` for each piece that begins in the secret part of the memory to
  send. A new path that sends bytes of that memory must bind it too.
- `say-bytes` with the mark also sets the slot `hush` of the connection, and `hush` stays T.
- On a connection with `hush`, `take-piece` writes zeros over the bytes in the frame, also over a piece that
  it does not take. The page is still this machine's then.
- On a connection with `hush`, `advance` packs the memory of what arrives at each read. `pack` writes zeros
  over what lay behind the bytes that moved.
- `forget-memory` writes zeros over the whole memory of what arrives before it goes back. `make-room`,
  `forget` and `disconnect` call it.
- A connection without the mark does what it did, at the cost of a few tests in each frame and each read.
- `send-inside` notes in each entry of `card-inside` whether a packet to the machine itself has a secret.
  `take` writes zeros over such a packet before it frees the page.
- `take` binds `*secret-frame*` while it hands such a packet on, so the connection at the other end gets
  `hush`.
- Not overwritten: the strings of the program, such as the text that it wrote and each line of `read-line`.
- The memory of what arrives on a connection that gives its data to the caller (`disconnect` with KEEP,
  `fetch`) is the caller's.

### TLS

- TLS 1.3 only (RFC 8446), in lisp/tls.lisp. The release signature stays under it.
- X25519 for the key exchange, AES-128-GCM for the records, SHA-256. A server without X25519 is told so.
- Lisp parses certificates, the handshake, records and the two RSA paddings. No library.
- X25519 does the same work for each number. The GCM multiplication has no branch.
- AES uses a table, so its time depends a little on the key.
- Records are decrypted in place. The plaintext moves to the start of the connection's memory.
- lisp/tls.lisp hands lisp/net.lisp seven functions (`clara.net:*secure*`).
- `clara.net:connect` takes `:secure t`, so any program can have a stream of lines through TLS.
- A session of TLS has a lock, because one thread reads and another writes.
- With `clara.net:*secret*`, `say` writes zeros over the record in the session page after `send-record`.
- It also writes zeros over the plain bytes in the page that it allocates, before it frees the page.
- A test may bind `clara.net::*said-plain*` to a function, which `say` and `write-text` call with the
  address and byte count of that page before they free it, so a boot can look at the freed page and see
  that no plain bytes stay (issue #736). It is NIL at first, costs one test, and holds no bytes.
- A connection that ends without the close of TLS is an error for READ-LINE.
- On TLS, a file of unknown length needs the close word from the other side, or it is not taken.

### Certificates

- A certificate must match the name, be good today, and chain through signers that may sign to a trusted root
  (RFC 5280).
- The roots are Mozilla's list as curl publishes it (lisp/roots.pem). An upgrade renews it.
- lisp/roots.pem has the roots of the chains of the two hosts of Quicklisp.
- `clara.tls:trust` adds a root.
- A certificate with a part that must be understood, and is not, is refused. Revocation is not checked.
- With a wrong clock no certificate passes, and the error shows the clock.

### Fetches over HTTP and HTTPS

- `clara.net:fetch` takes the two schemes, HTTP and HTTPS.
- `clara.net:fetch` keeps plain HTTP, `http://` at a prompt, for a server on the same computer.
- `clara.system:upgrade :from` takes HTTPS only.
- A redirect goes from HTTP to HTTPS, never back.
- With `:any`, `fetch` takes an answer of any status number. Its fourth to sixth values are the address, the
  status and the head lines.
- `clara.net:fetch` with `:any t` gives the answer as it is, and does not follow a moved address.
- While a fetch waits for the head, `head-end` gives a second value: where the next look begins.
- That place comes from the same count of bytes that `head-end` looked at, under the connection's lock.
- The reason: a second read of `said` after the lock missed the bytes that came between the two reads, and the
  end of the head with them.
- One client opens connections, says who asks and checks certificates, so Ares has no client of its own.
- The hosts of Quicklisp speak TLS 1.3 with X25519 and TLS_AES_128_GCM_SHA256, suites that ClaraOS has.

## The world and the system

The world is the Lisp side of ClaraOS: a saved heap image and the text of `/home`, kept in step, over a C
substrate. This part covers saved images, systems and upgrades, a world made again, shutting down, signed
releases at claraos.org, Parker and its packages, ASDF and Quicklisp. It lives in `lisp/system.lisp`,
`lisp/parker.lisp`, `kernel/boot.c`, `tools/system.py`, `tools/release.py` and `packages/`.

### The aim and the shape

- ClaraOS is small enough for one person to hold in their head.
- It is not a Unix, not POSIX, and does not aim to run existing software.
- ClaraOS is a C substrate under a Lisp world. The machine boots into a window manager.
- The world is Lisp: the console, the REPL, driver logic, the filesystem, the window manager, every
  application.
- To boot is to start the world in a saved heap image. The window manager runs again if it ran at the save.
- The boot handoff reads the files under the ESP's `\clara` through the UEFI file protocol before
  ExitBootServices.
- Those files are the image and the Lisp sources from `lisp/`. A machine without an image makes its world from
  the sources.

### Conventions of the Lisp sources

- Lisp sources live under `lisp/`, one package for each subsystem, named `clara.<subsystem>`.
- Each file loads under SBCL. Host-only shims live in `lisp/host/` and never load on ClaraOS.
- `lisp/boot.lisp` is the exception. It is the part of Common Lisp that is written in Lisp, and SBCL never
  loads it.
- The packages of the substrate are CLARA and CLARA.UNSAFE.

### Saved images

- No thread comes back from an image. Console, drivers, file system and REPL start again.
- Reason: a resumed world needs evaluator state in the heap, which this interpreter does not have.
- A world is started only by the system that saved it. The image holds the system name.
- A package or file rename needs no new FORMAT (issue #100): `lisp_image_load` (kernel/lisp/image.c) already
  refuses an image whose system name differs, and the rename changes the system's source digits.
- An image is refused for a bad length or checksum, the other architecture, another layout number in
  `image.c`, or a missing C function.
- A refused image gives its reason in the boot report, and the world is made from the files.
- A world from an image runs no kernel self-tests, and starts with a collection.
- A world is saved on the boot volume (`clara.fat:*image-volume*`), and a start looks for an image only there.

### The world and its text

- A world is the image and the text on the disk, kept in step.
- A world records each of the files of `*home-files*` as it last loaded or wrote it.
- A start in a saved world loads the forms of the files that the world does not have. It evaluates no form
  twice.
- So a machine that loses power loses no definition.

### Systems

- A system is one build: two kernels and their Lisp files. Its name is its version and eight digits from every
  source (`tools/system.py`).
- On disk a system is `\clara\<name>`: its Lisp files, its two kernels and a manifest of lengths and SHA-512s.
- The kernel reads only its own system's directory (`kernel/boot.c`). The saved world `\clara\clara.image`
  names its system.

### An upgrade

- The running system copies another system's directory from another disk (`lisp/system.lisp`), checks each
  file, and writes the manifest last.
- A reader of the manifest skips lines that it does not know. The form can only be extended.
- The world does not come across. Definitions come across as text in `/home`.
- `tools/run.sh` gives a new build to the kept disk as a second disk with an "at once" file.
- A failed system is not taken again unasked.
- After an upgrade, the newer system makes a world of its own files, loads the text, and saves it, unasked.
- No converter between heap layouts exists. The old system writes text and the new one reads it.
- The window manager starts in the new world before the text loads, when it ran in the old one. It opens what
  `clara.windows:*opens*` names only after the carried settings are set.

### The account of the old world (`carry`)

- Before the restart, the old world writes an account of itself (`carry`, from the shutdown).
- It names the functions and variables of the user's packages, with values that read back as an equal value.
- Such values are integers, characters, strings, symbols in a package and lists of those. The system tries
  the read before it writes.
- The new system sets those values after the text defines the variables.
- It reports which values came, which held no text, and which names are not defined. `clara.system:report`
  says it again.
- The account is keyword and string forms, one to a line. As with the manifest, a reader skips what it does
  not know.
- Its format only gets additions.
- The account is for the one trial start of the system that it names. Any other start deletes it.
- The user's packages are COMMON-LISP-USER and packages made after the world, except those called CLARA, which
  the launcher makes.
- The world that leaves for a newer system does not write packages of the language from installed packages
  into its account.
- `standard-text`, `as-text` and `read-carried` (`lisp/system.lisp`) work inside WITH-STANDARD-IO-SYNTAX.
- `as-text` turns `*PRINT-READABLY*` off, because it tests for itself that the text reads back.

### What the account carries besides definitions

- The account keeps the user's order of the launcher's list. A list that nobody changed is not in it.
- A new name stands behind the name that it is defined after. A gone name is skipped.
- An earlier name of a system application is read as its current name.
- The time zone goes across an upgrade as `(:time-zone 5)`. The account is read after the text of `/home`.
- The function of the clock does not go across, because the text may define it.
- `lisp/system.lisp` lists 11 variables besides the time zone (`clara.system::*settings*`), with their values
  at load time. `lisp/parker.lisp` adds `clara.parker:*sources*` to the list as it loads (issue #117), for
  12 in all.
- `carry` takes its list from `kept-settings`: those of `*settings*`, then the variable of each line of
  Settings with its default. It skips a symbol that has no package.
- `clara.system:*releases*` goes across, because it is a line of Settings. `clara.parker:*sources*` goes
  across, because it is in `*settings*`. `*release-key*` does not.
- A world that leaves writes those that changed, as `(:name "CLARA.SOUND" "*VOLUME*" :variable)` and
  `(:value "CLARA.SOUND" "*VOLUME*" "35")`.
- `arrive` sets the variable, says that a value that was no text is as this system makes it, and draws the
  screen again.
- The account goes by variable, so a value set at a prompt goes across too.
- Unchanged variables take the values of the newer system.
- A world made anew has no account and so the values of the system. A test compares the two lists.
- /home/settings.lisp sets the values before `carry` runs. So the upgrade report names no variable and no time
  zone that the file set.

### What was set (/home/settings.lisp)

- /home/settings.lisp has four comment lines, then a `setq` for each variable of `kept-settings` whose value
  is not the value that the system came with.
- A font is written as the list that makes it: `(setq clara.windows:*font* '("Mono" 15 :bold t))`.
- A value that no text can say becomes a comment: `;; clara.windows:*clock* holds what no text can say, ...`.
- An application's variable has `(clara.windows:load-application "Ares")` before it.
- The last form is `(clara.windows::arrange '(...) '(...))` when the launcher's list was moved.
- The values are printed in small letters with `*print-pretty*` NIL, and each text is read back before it goes
  into the file. A ratio, such as a zone of -11/2, is taken.
- `form-lines` writes a form that fits in 80 characters on one line. A longer form has its head on a line and
  each part on its own line after one space.
- A quoted list that is still too long has its items on more lines after three spaces. A string that is longer
  than a line stays whole.
- `keep-settings` writes the file whole after each form that went well at a prompt, after `move-up` or
  `move-down`, in `finish` and when the world is saved. It uses `write-text`.
- It writes only when the settings differ from what the world had when it last wrote or loaded the file
  (`*settings-said*`). So a text that you write into the file stays until the world sets something.
- A machine on which nothing was set gets no file.
- `*home-files*` is `("init.lisp" "defined.lisp" "settings.lisp")`. `load-home` and `catch-up` go through it,
  and then call `settings-loaded`.
- So a made world loads settings.lisp last. A resumed world loads the forms of it that it does not have.
- The world passes over a form that fails, and the boot report names it. A form for a variable whose package
  is gone fails at the reader, and the forms after it load.
- An error of the write says `home: what was set could not be written down in /home/settings.lisp: ...`.
- `taken-back` knows `(clara.windows:remove-setting "X")`. It takes each `DEFINE-SETTING "X" ...` form out of
  defined.lisp.
- An older world writes no settings.lisp, but `carry` keeps each setting and the order. The new world writes
  settings.lisp at its first save.

### A saved world that does not come to its prompt

- The first failure: the handoff skips the saved world, makes one of the files and text, and keeps the saved
  one. A note on the disk names it.
- A second failure of the same world: the made world replaces it. A prompt removes the note.
- After two failed starts in a row, nothing of `/home` loads by itself until the user calls
  `clara.system:load-home`.

### Shutting down

- A prompt, the launcher's list and the power button start one procedure in `lisp/system.lisp`. A restart
  differs only in its last step.
- The procedure is Lisp. The substrate gives two functions and a question: turn off, restart, was the button
  pressed.
- First the procedure asks the windows. While any window answers, the shutdown stops, and that window comes to
  the top.
- `:force t` asks no window. An application is not asked to close. A program without a window is not asked.
- The procedure saves the world, unless told not to, while the window manager still runs.
- Then it stops the window manager, which stops the applications.
- Then it asks each disk that holds data back to flush it, with virtio's request.
- Then it tells the substrate.
- A world that cannot be saved stops the procedure first, with the reason. A machine without a disk shuts down
  all the same.
- A thread of its own runs the procedure, because the stop of the window manager would stop a REPL's thread
  halfway.
- The requester waits, and hears again only if the machine stays: the save failed, or the substrate cannot
  turn it off.
- Ctrl-D at the first prompt ends the session and the machine stands still. It saves nothing and turns nothing
  off.

### Signed releases

- A release is a directory with its files and manifest on a web server, with an Ed25519 signature of the
  manifest (`tools/release.py`).
- The manifest has the sum of every file. The public key is `clara.system:*release-key*`.
- One function, `take`, takes a system from a disk or the network, given a way to read a file by name.
- A release is fetched by HTTPS only, under the signature.
- The file that names the newest release is not signed. It can only name a real release.
- A system no newer than the running one is taken only with `:any t`.
- Without a key or a place, the system takes nothing. Both are variables.
- The system checks signatures and never makes them. The secret key is in no repository.
- The place is `https://claraos.org/releases/` (`clara.system:*releases*`).
- A machine asks there only for an upgrade when no other disk holds a system. It says where it looks.
- The system looks for the key before the network.

### Parker and its sources

- A package is a name, a version and Lisp files: files to load at install, and applications for the launcher's
  list.
- The sources say "a package of the language" for a Lisp package.
- Parker is `lisp/parker.lisp`, the package CLARA.PARKER, and an application with a window.
- Parker is a file of the world, because installed packages must load before the text of `/home`.
- `lisp/system.lisp` loads before `lisp/parker.lisp` and gets two functions from it
  (`clara.system::*parker*`).
- Packages are at `https://claraos.org/packages/`, from `packages/` of the repository, signed by the release
  workflow with the release key.
- One key signs the systems and the index of packages (issue #111). One repository and one workflow publish
  both, and each package that `packages/` takes in gets the review that the system gets. A manifest begins
  "ClaraOS system: " and an index "ClaraOS packages", so neither reader takes the other's text. Give packages
  a key of their own when they come from other people, or when they move to a repository of their own.
- A source is an address and a public key. `clara.parker:*sources*` can name several. Of two with one package
  name, the first wins.
- `clara.parker:*sources*` is kept (issue #117): it is in `*settings*`, so it goes into /home/settings.lisp
  and across an upgrade, as `clara.system:*releases*` does. A source that a user adds is there again in a
  world that is made anew. Settings has a line for each source (issue #746).
- A source's address is a web server (`https://`) or a directory of a volume, such as `2:/packages/`, laid out
  the same way (issue #113). A machine without a network installs from a disk, as it takes the system from one
  (`from-volume`). `volume-source-p` tells the two apart, `source-fetch` and `source-fetch-text` read either.
- A package has the whole machine, so what is trusted is a source's key.
- A machine takes packages by HTTPS or from a volume. It checks the index signature, and each file by length
  and SHA-512, for both roads.
- A manifest begins "ClaraOS system: " and an index "ClaraOS packages". Each reader takes only its own first
  line.
- The index is lines of words, read without the Lisp reader, which would intern what arrives.
- Parker passes over unknown lines, so the index form only gets additions.
- `needs <name>` names a package to install with this one. `oldest <name> <version>` names the oldest version
  of a needed one that will do (issue #120). A Parker from before the line passes over it and installs what a
  source has; this one reads it, in `entry-line`, and `plan` holds a needed package to the floor.
- A package with a wrong known line or a missing file is not shown. `tools/release.py` refuses to publish it.
- Files are published at `<name>/<version>/<file>`, so an index never names another version's files.
- Parker's window asks the sources at Ctrl-R, not when it opens (issue #116): the window opens with what is
  installed, and its last row says which key asks. Nothing goes out before that key.

### Packages on the machine

- On the machine a package is `/packages/<name>` on the start disk, with its files and a file `package`.
- `package` holds the index lines word for word, also unknown ones. Parker writes it last and deletes it
  first.
- Parker fetches and checks every file before it writes the first. A failed fetch leaves the disk as it was.
- The disk says what is installed, and the world follows it (`follow`).
- A world made at a start loads every package, each after its dependencies.
- A restored image loads packages installed since its save and lets go of removed ones.
- A package loads in a thread of its own, like a file of `/home`. After two starts that did not reach a
  prompt, no package loads.
- Load files load at install. An application's file loads at first pick, installed with its full file name.
  At install Parker reads each application's file to its end and evaluates nothing, so a file that it cannot
  read refuses the package there, not only at the pick (issue #115, `bring` with `:verify`, `read-whole`).
- Parker loads the files of a package inside CLARA:WITH-STANDARD-READER (`bring`), with `*PACKAGE*` bound to
  COMMON-LISP-USER.
- The world remembers the packages of the language that each package made. Removal deletes them and its
  applications.
- An install notes what a package's files define outside their own packages: a function, a macro or a
  variable that was not there before. This holds for a package that was there before the install (issue
  #114, issue #754, `defined-outside`, `write-defined`, `take-back-disk-definitions`). It writes the record
  on the disk beside the package (`/packages/<name>/defined`), and removal takes those back. The record on
  the disk outlasts the install's world, so a removal after a start that reloaded the package still takes
  the definitions back. The look for new definitions runs at the install only, over every package of the
  world, not only on COMMON-LISP-USER. A look on every package, on each of a start's many loads, cost the
  host tests a quarter of their time. That package grows over each run, so the look must run once, not on
  each load. A package that the install itself made is left out of the look, since it goes with the package
  whole. The install's own world removes by the function object, so a definition that something replaced
  since stays. A later world removes the recorded names instead. A definition with a package prefix, or
  after `in-package`, is tracked too, as long as that package was there before the install. The disk record
  names the symbol's package since issue #754. An older two-field record names only the symbol, and
  `take-back-disk-definitions` reads it as COMMON-LISP-USER.
- The whole-world look for a package's definitions runs once, at the install, not on each of a start's many
  loads. That keeps it cheap (issue #114). Over 39 packages it costs about 10 ms at a kernel (issue #754),
  far under its 1 s budget. Recording a name as a package's file defines it is the alternative. It is more
  code for no gain at today's sizes.
- `delete-packages` tries again while a pass deletes a package.
- `unload` removes what `bring` recorded in `*FEATURES*` and `*MODULES*`.
- A package that fails at install is not installed. One that fails at a start stays installed, is reported,
  and retries next start.
- A newer version is loaded before the older one's files go (issue #112, the second way): `put-newer` writes
  it into a directory beside the older one's, loads it from there, and only then puts it in the older one's
  place. A newer version that fails to load leaves the older one installed and loaded, and says so.

### ASDF and the Quicklisp package

- ASDF is a package of Parker. `packages/asdf/asdf.lisp` comes from `tools/asdf-port.py` (21 changes, ASDF
  3.3.7), never edited by hand.
- ClaraOS is `:os-clara` for UIOP. `uiop:run-program` and `uiop:quit` signal "not implemented".
- Quicklisp is a package of Parker, `packages/quicklisp`, and not a part of the system.
- The package needs the package `asdf`, and Parker installs the two together.
- The repository has no copy of Quicklisp. The quickstart file has no licence text, and the client changes
  without us.
- The package has three files: `package`, `quicklisp.lisp` and `client.lisp`.
- `quicklisp.lisp` loads with no change: 185 of 185 forms.
- `(clara.quicklisp:install)` fetches `quicklisp.lisp` by HTTPS and loads it only when its SHA-512 is the one
  in the package.
- The expected quickstart file is from 2015-01-28 and has 57,144 bytes. A new quickstart file needs a new
  version of the package.
- The package replaces `qlqs-http:fetch` of the quickstart file, then calls its `install`.
- The options of `install` go through, but not a proxy.
- No test goes further than this computer. This is a rule of the repository.
- Each trial against the hosts of Quicklisp and Ultralisp needs Julio's word.

### The Quicklisp client

- Before the installation, the package writes `local-init/clara.lisp`. The client loads each file of
  `local-init/` before its first fetch.
- `local-init/clara.lisp` calls `clara.quicklisp:adopt`, and `adopt` loads `client.lisp` of the package.
- `client.lisp` has a class for ClaraOS, three methods and the function that fetches for the two schemes.
- The client of Quicklisp keeps one function for each scheme (`ql-http:*fetch-scheme-functions*`). Its own
  function speaks HTTP only.
- The entries of a directory are as for Mezzano.
- The init file of the client is `init.lisp`, the file of `/home` that a new world loads.
- An empty directory goes with `clara.fat:remove-directory`, because DELETE-FILE of ClaraOS is for files only.
- All other functions of the client use their defaults.
- The last form of `quicklisp.lisp` loads `/home/quicklisp/setup.lisp` when the disk has it, so
  `(ql:add-to-init-file)` is not necessary.
- An error in that load is Parker's to report, as for each package.
- When the client is in the world already, that form calls `adopt`. A reinstalled package thus gives the
  client its new functions.
- The files go through `clara.fat:write-file`, which writes memory from a fetch. The host tests need this,
  because OPEN is the host's there.
- A client that `install` brought into a world stays there after `(clara.parker:uninstall "quicklisp")`, until
  the next start from the files.
- Parker knows only the packages of the language that a load of the package made.
- The client makes its index one time for each dist, at the first lookup, and not one time for each world.

### Quicklisp addresses

- Each address goes by HTTPS.
- `clara.quicklisp:address` changes `http://` to `https://`, and removes a port 80.
- `clara.quicklisp:*plain-http*` is a list of host names for plain HTTP. It is empty, and `t` is all hosts.
- A list was selected so that one host without HTTPS does not open the others.
- The package applies the rule to each moved address itself.
- An address of HTTPS never leads on to plain HTTP, also for a host that `*plain-http*` names.
- When a request by HTTPS fails for an address that Quicklisp wrote with `http://`, the error gives the two
  addresses and names `*plain-http*`.
- An answer that is not 200 signals `ql-http:unexpected-http-status` when the client is in the world.
- The client waits for that condition when it asks for a compressed file first.
- One file has 128 MiB at most (`clara.quicklisp:*limit*`).
- A connection takes its memory as the file arrives.
- The client holds an archive only against its size. Nothing protects an archive at the host. That is the
  design of Quicklisp.

## Drawing and fonts

Drawing and fonts put pixels on surfaces and text in windows, from Lisp. lisp/draw.lisp holds the surfaces,
the
drawing and the cells, and lisp/type.lisp holds the outline fonts and the emoji. The system fonts are the Go
fonts, Charter and Twemoji.

### Surfaces and drawing

- Graphics is the UEFI GOP framebuffer, drawn from Lisp with double buffering and damage rectangles.
- All drawing is on a surface of 32-bit pixels (lisp/draw.lisp). The screen is the surface of the framebuffer.
- Surface pixels are page frames, not a heap object. The maker of a surface frees it.
- A saved world keeps its surfaces without pixels. A draw on such a surface is refused.
- Pixels have the layout of the screen, so a copy to the screen is only a copy.
- Four CLARA.UNSAFE functions do a rectangle a call: a fill, a copy that allows overlap, a one-bit bitmap
  and a blend of shades.
- Drawing is cut to the surface and its clip. A drawing function says whether it drew anything.
- A surface records its damage as a few rectangles. To show it copies them to the screen.
- There are no diagonal lines, curves or scaling.

### Outline fonts

- Outline fonts give text of any size with partial pixels.
- lisp/type.lisp scales a TrueType outline and shades each pixel by its covered area.
- The console keeps its 8 by 16 pictures.
- Other outline kinds are refused, in words. Hinting programs are skipped.
- Coverage is exact. Each straight piece adds a signed share to the pixels it crosses, summed along the row.
- Each cut comes from the two ends of the piece, never from the cut before.
- A place is 256ths of a pixel. A covered pixel is 131072. Rounding is once, to the nearest, ties up.
- Curves become pieces no further than a sixty-fourth of a pixel from them, inside the curve.
  FreeType allows a sixteenth.
- `clara.unsafe:blend-shades-32` lays a colour by a shade vector. Its arguments give the colour bits of a
  pixel.
- A font has bold, italic, underline, strikethrough and sizes.
- The font has the slots `bold` and `italic`, and the key of its cache includes them.
  `clara.type:font-bold-p`, `font-italic-p`, `font-underline-p` and `font-strike-p` read them.
- A size is whole pixels, and a glyph advances by whole pixels. The width of a string is a sum.
- `clara.draw:draw-text` and `text-width` take a font as one more argument, from lisp/type.lisp at its load.

### Font files and glyph pictures

- The handoff reads the system fonts into memory. `clara.unsafe:system-file` finds them.
- The Go fonts are a sans and a fixed-width font, four styles each, eight files in 1.3 MiB.
- The third family is Serif.
- A glyph picture is a heap vector made at first draw, kept beside the font. The collector takes it.
- A restored world drops the pictures. The font finds its file again by name.
- Every byte, table, point count, composite depth and picture size of a file is checked.
- An unreadable glyph shows nothing. A file that is no font is refused at first use.

### Serif

- Serif is Charter, drawn by Matthew Carter for Bitstream in 1987, under the X Consortium notice of 1992.
- The TrueType files are Matthew Butterick's. The four are 142 KiB, and the system reads fonts into memory
  at every start.
- Charter has 229 glyphs, the Latin letters of western Europe.
- Its descent is positive where a negative number is meant. The font reader accepts both signs.

### Text in cells

- `clara.draw:draw-cells`, `cell-width` and `cell-height` draw text in cells for the REPL and Emma, in any
  font.
- A console cell is 8 by 16. An outline cell is a line high and as wide as the widest advance from the space
  to the tilde.
- A character stands in the middle of its cell. A row of a font that leans, such as Mono italic, draws as
  one run. A letter reaches into the cell beside it, and only the run's two ends are cut, not each cell
  (issue #178).
- The reason: a window that redraws one cell of a leaning font redraws the cell before and after it too,
  clipped to the changed cell, in its ink. Nothing darkens, and Mono italic keeps every pixel of its lean.
- `clara.type:leans-p` says whether a font leans. It asks whether any printable glyph, from the space to
  the tilde, reaches past the left or right edge of its cell. The console's letters and an upright font
  that fits do not lean. The answer is cached per font, in `kept-leans`.
- Any font is accepted. A proportional font gets cells as wide as its widest letter.
- A terminal has one font. `clara.terminal:with-style` sets a per-cell style, bold, italic, underline or
  strike, for what a program writes next. `styled-font` gives a cached variant of the font for the style.
  A row keeps the style of each cell beside its colour, through scrollback and a resize. The console's
  letters have no variants, so a terminal in them takes no style.
- Jaid, Parker and Settings draw cells too, for a font of one width such as `Mono`. For a font of many
  widths they write a row as a line of text instead, with `clara.draw:draw-text` and `from-cells`. So the
  words are not spaced. `clara.type:one-width-p` tells the fonts apart. Parker's columns no longer line up
  for such a font (issue #179).

### The emoji font

- The emoji font is Twemoji, Mozilla's version 0.7.0: 3,689 pictures in 1.4 MiB, the emoji of Unicode 14.
- A picture is layers of TrueType outlines, each in one colour, from "COLR" (first form) and "CPAL".
  The existing rasterizer draws them.
- The file is among the system fonts that the handoff reads.
- A picture is a glyph made when first drawn and kept beside its font.
  A partial colour fades its layer once, at that time.
- A layer can use the colour of the text. `clara.type:define-family` gives the name Emoji to another file.
- The file is checked once, when a font is made of it. A picture of more than 256 layers shows nothing.
- No more than 16 characters make one glyph and no more than 4096 lists are read.
- Nothing is an error at drawing time.

### Which font draws a character

- The text font draws a character.
- The emoji font draws a character from code 8192 on that the text font has no glyph for, at text size and
  baseline.
- U+FE0F makes such a character the picture. ClaraOS draws nothing for every character of Unicode's
  Default_Ignorable_Code_Point set, not only the emoji marks that use U+FE0F. `clara.draw::*silent*` holds
  that set (4,174 codes in 17 runs), made by `tools/emoji.py --silent` from DerivedCoreProperties.txt, plus
  U+20E3 by hand in `silent-p`.
- Only the many-to-one lists of "GSUB" are read, for flags, skin tones, joined people and keycaps.
  They are read only where the next character can join.
- `joined` tries `joined-told` when a row joins nothing. `joined-told` spells the row again with a U+FE0F
  after each text-default emoji, and joins that instead. A sequence without U+FE0F can still be one
  picture this way (issue #257).
- A table in lisp/draw.lisp, 1,424 characters of Unicode 17, made by tools/emoji.py, says which characters
  are emoji.
- The table does not depend on a font file. Thirty-four characters of it have two cells and a box.
- In cells, an emoji that is a picture by default takes two, its own cell and the one after.
- An emoji that a font draws as a letter until it is told takes one cell, its letter. It takes two only
  with U+FE0F after it (issue #254). `clara.draw::*text-default*` (`text-default-p`) holds those runs, 205
  codes in 114 runs, made by `tools/emoji.py --text`.
- On the console letters a picture is 13 pixels to the em.

## Windows

The window manager (lisp/windows.lisp) puts the screen together from windows, the bar with its clock and the
launcher's list. The terminal and the REPL window (lisp/terminal.lisp), the REPL (lisp/repl.lisp), the
console (lisp/console.lisp), the syntax of parentheses (lisp/syntax.lisp) and Settings (lisp/settings.lisp)
are the windows of text and their parts.

### Consoles

- The substrate console (console.c, fbcon.c) prints the boot report and the last words of the kernel.
- The world console (lisp/console.lisp) drives the UART itself and draws characters from a font in Lisp data.
- The console draws its own cells, not with surfaces. The window manager takes the screen from it.
- The console keeps the serial port and lends the screen to the window manager. The substrate still takes the
  screen for a fault report.
- The timer interrupt takes in serial bytes, so Ctrl-C is seen while Lisp is busy.
- During a line read, Ctrl-C gives the line up. At other times it stops the computation.
- A world saved while the window manager ran starts in it. A variable of the world records this.
- The substrate calls RESUME at every boot. It forgets old windows and pixels and starts with one REPL.
- A world made from the files starts at the console.
- The console draws an emoji as a picture in two cells, once lisp/draw.lisp and lisp/type.lisp have handed it
  `emoji-p` and a drawer (`provide-emoji`, called in `clara.draw:start`, issue #253). A code under #x2000
  asks nothing more, so a line of ASCII costs what it did.
- The screen draws the emoji picture, and the serial port stays as it is: it sends the UTF-8 bytes it always
  sent, and the terminal at the other end draws them.
- Backspace and the other line keys take an emoji by both of its cells, and the cursor stands where the
  emoji began (issue #253, `line-cells`). The screen path counts cells, not characters, so an edit or a cut
  that takes an emoji back takes both of them. Backspace, Delete, Ctrl-K and Ctrl-W over an emoji at the end
  of a line go to the screen path for this, and the serial port still sends its one rubout, byte for byte.
- An emoji that wraps to a new row from the last column of the screen leaves a cell of the row above blank.
  The cursor cannot return across that blank cell until the console keeps its rows (issue #147), so after a
  key takes such an emoji back the cursor stays on the wrapped row. Both of its cells still go. At the first
  prompt a line rarely reaches the last column.

### The line of the console

- Backspace goes to the row above when the line came from there. `*joined*` counts the rows that the line
  filled.
- When the line fills its row, the next row starts for the cursor.
- `*begun*` records that the row started only for the cursor, so Enter makes no empty row there.
- An escape sequence is one key, and the console drops it on the serial port, so the arrows there do nothing.
- With a screen, the console echoes the line for itself and the cursor moves (issue #318, `console-echo`,
  `line-recall`, `read-text-line`). The arrows left and right, Home and End, Ctrl-A, Ctrl-E and the word
  moves place it, Ctrl-K and Ctrl-W cut, and a character goes in where the cursor stands.
- The screen shows the line and a bar where the cursor is. The serial port stays as before: it rubs the line
  out from where it changed and types the new end, a rubout and a character at a time (`serial-edit`).
- A key that moves the cursor to the end of a line (the arrow right, End, Ctrl-E, a word move) changes no
  text, so `becomes` writes nothing and draws the bar at the end on the screen alone; the serial port gets
  nothing and keeps its bytes (issue #318).
- `provide-keys` (from lisp/input.lisp) hands the console the codes of the arrows and the other keys, which
  load after it. Without them, and with no screen, the line stays as it was: the cursor at the end.
- Delete at the cursor removes the character there (issue #319). On the serial port, which has no cursor, and
  with no screen, Delete removes the last character, as before.
- Ctrl-V types what was copied last (issue #163, `paste`). lisp/windows.lisp hands the console the clipboard
  with `provide-clipboard`, for a world that had the window manager and left it.
- The console colours a keyboard line's parentheses as a REPL window does, through `console-echo`
  (issue #150). Each pair has its level's colour. A block marks the opening one while the cursor stands
  right behind its closing one. A serial line stays in the one ink, since a scan at every key would slow
  the GC stress boot that types through this console.
- The console keeps the rows that leave the top of its screen, in a ring of page frames (issue #147). Page
  Up and Page Down show the rows before and after the screen, as a REPL window does. The grid of the cells
  and the ring are page frames, not the Lisp heap, so they do not grow the saved world. `show` keeps a cell
  with one store, and `scroll` keeps a row that leaves with one `copy-memory`, so the GC stress boot does
  not feel it. What the substrate drew before Lisp ran is not kept, and shows as blanks once it leaves the
  top. A line that reflows past the top still loses those rows of it.
- The first prompt keeps history now, with the lines of the REPL windows (issue #167). The arrows up and
  down bring a line back there, as they do in a window. Only a line the keyboard types is kept. A serial
  line and a program's read are not, since the gate is `clara.repl:*begun*` being a string and
  `*form-from-keyboard*` being set. A line that goes on inside a form begins where the convention has it
  when the keyboard typed the form, and keeps the serial port's own blanks otherwise (issue #531). The
  serial port stays byte for byte as it was for each of these.
- The console and the terminal put a line together with one `read-edited-line`, and share the one copy of
  `alike`, `word-character-p`, `word-start` and `word-end`, which the console has since it loads first
  (issue #756). `leftwards`, `rightwards` and `cut-out` differ between them and stay apart.
- An Escape with nothing after it types nothing.
- A sequence is over after a quarter of a second with no byte.
- One wait for the event of the port does not end a sequence, because a byte that was taken before can set the
  event.

### Windows and the window manager

- A window is a surface and a place. The program draws on the surface. The window manager (lisp/windows.lisp)
  draws the frame.
- A program never learns how much of its window is visible.
- The window manager reads the surface of a window and never writes to it.
- A window belongs to the thread that opened it. Its pixels are page frames that the substrate writes without
  a check.
- The thread that draws is the one that closes. Another thread may close only after that thread has ended.
- The list of windows, their order and the screen surface are touched with one lock held.
- A window can have a function that says in a few words what would be lost before a shutdown. Emma's says so
  when its text is not saved.

### Composition of the screen

- Nothing draws on the screen. The screen is put together on a surface of its size, out of sight, then copied.
- The layers, lowest first: the desk and the launcher's bar, the windows, the outline of a resize, the
  launcher's list, the pointer.
- Each change names the rectangle that it changed. Only those rectangles are put together again.
- The pointer is painted last, so it keeps no memory of what is under it.
- The topmost window whose inside covers a whole rectangle hides the rest.

### Focus and input

- The focus is the top. The window on top gets the keys, and a click brings a window to the top.
- Tab with Alt held brings the lowest window to the top. Every other key goes to the focused window.
- Alt with Tab skips minimized windows. With no window on the screen, it brings back the window that was
  minimized last.
- Alt+Up maximizes the focused window when it takes other sizes and is not maximized.
- Alt+Down gives a maximized window its size back, and minimizes any other window.
- Alt with `+` resizes the focused window larger by a step, and Alt with `-` resizes it smaller, through
  `size-step` (issue #744). A step is `+SIZE-STEP+` (32) pixels in each direction. It grows no further than
  leaves the window on the screen. It shrinks no smaller than the pointer may make it, 72 wide and
  `+LEAST+` high. `wish` tells the window's program, so a window of text snaps to whole rows and columns,
  as a pointer drag does. A window whose program gives it no other size does not see the key.
- Alt+Up and Alt+Down belong to the window manager, and no application uses them. Alt+Left and Alt+Right stay
  the terminal's and Ares's.
- Alt and Shift with an arrow move the focused window by a step, through `move-step` (issue #762). A
  step is `+SIZE-STEP+` (32) pixels in that direction, and `place` keeps the window on the screen, as it
  does for a drag by the title. The plain Alt arrows already belong to the window manager and to the
  terminal and Ares, so the move keys take Shift as well.
- Input comes to the window manager as calls in the device thread (lisp/input.lisp).
- The keyboard driver calls a function for every character, the pointer driver one for every change, in the
  device's order.
- A window gets a key, a button and its close box through functions that it was opened with, called in the
  device thread.
- The window manager calls a window's functions for keys, pointer, close box, size, and the bar's clock with
  the lock free.

### Presses and drags

- A window that asks for `:drag` gets the pointer position while its button stays down, also outside the
  window.
- A window that does not ask gets button down and up only.
- A move is a drag after three pixels, so a tremble does not highlight a character.
- While the button stays down and the pointer lies outside the window, a window-manager thread tells the
  window its drag again. It does this every 25 to 149 ms, faster the further out. This is how the window
  goes on by itself at rest (issue #161).
- `count-press` in the window manager holds the time and the place of the last press.
- A press within `*double-click*`, 500 ms, at the same place is the second or the third.
- A window that asked with `:click` gets `(:click x y count)` after the `(:pointer ...)` of the press.
- `*now*` gives the time of a press in the host tests.
- Two presses on the title change the size of a window that can change its size, as its box does.

### Carrying a text between windows

- The window manager hands on what the pointer carries, as a text (lisp/windows.lisp, `carry`).
- The program says what is carried while the left button is down that went down on its window.
- The window under the released button is told the text and the place, if it was opened to be told. The source
  window is told where it was let go.
- What is carried belongs to one press. A window that still has a press to take cannot carry, so that press
  carries nothing.
- `paint-pointer` draws the carried text right of the arrow, at (x+14, y+2), on a paper ground in the letters
  of the window manager. The arrow stays the last layer.
- The text is ink over a window that takes drops, and `*dim*` elsewhere.
- A long text keeps its end: `...` and the longest end that fits in 160 pixels (`+carried+`).
- `carried-box` puts the text 2 pixels left of the arrow when it does not fit before the right edge. At the
  lower edge the box goes up, so that it ends at the edge.
- `settle` updates `*carried*` as it updates `*shape*`. `pointer-damaged` covers the box of the text.
- A REPL, the debugger window and Emma take a dropped text. `clara.terminal:open-terminal` takes `:drop`, and
  a drop then goes through `paste`, as Ctrl-V does.
- Ares, Settings and the desk take no drop.

### The wheel

- The wheel is a new event for a window, and not arrow keys.
- Arrow keys would move the cursor of Emma and bring back an earlier form in a REPL window.
- The window under the pointer gets the steps, with the focus or without it.
- The list of applications, the bar and the desk do nothing with the wheel.
- A step is three rows in a terminal and in Emma, and six lines in Ares.
- A list moves its selection one line for a step: Jaid, Parker and Settings.
- A wheel wakes no thread that waits for the pointer.
- The steps go to the window in sequence with the moves of the pointer.

### The size and the place of a window

- The program gives the size of its window, because another size is another surface. `new-surface` is the
  program's call, like `close-window`.
- The window manager only sends a wish. A held edge, a box click, `resize-window` or a resize key
  names the size (issue #744).
- While an edge is held, the program is told the size of the outline (`size-told`), unless the mouse thread
  has a newer place that waits (`clara.input::pointer-waiting-p`).
- A size that was told already is not told again. At the release it is told once more if the window does not
  have it yet.
- The release ends `*sizing*`, not `new-surface`. A window with `:events t` keeps only the last
  `(:resize ...)`, by `post-last`.
- A REPL of 80 by 24 with 10,000 rows takes another number of columns in 70 to 80 ms on AArch64 with
  `NO_HVF=1`. So it follows the edge at 12 to 50 sizes a second.
- `open-window` places a window that nobody placed with `lie-on`, once for each axis, and each axis alone.
- At the place of its turn when the window and its frame lie on the screen. Else as far left or up as it must,
  `room - size - 1`, when it fits.
- Else at the place of the first turn, x 40 or y 64. The y grows by as much as the bar and the band grew.
- The program gets the wish through the function that opened the window (`:resize`). Until it answers, the
  window stays as it was.
- `new-surface` sets size and place with the lock of the screen held. A thread that saw the new size finds the
  new place.
- `window-size` and `window-position` take the window manager's lock, so each gives two values of one moment.
- A thread that holds the lock cannot ask. Nothing in lisp/windows.lisp asks with it held.
- Not taken: a session that waits for the place, and `new-surface` setting the place first.
- A maximized window lies in the corner under the bar. A window wished back lies where it was.
- The size before maximization is kept from the program's answer. A size of the program's own forgets it.
- A program that takes no other size gets no maximize box and no edges that resize. Its window can still be
  minimized.

### Edges, the outline and the boxes

- An edge is the frame line and four pixels outside it. Nothing is drawn: the pointer becomes an arrow that
  points both ways.
- All four edges and all four corners resize. `part-at` gives eight parts through `edge-part`: `:left`,
  `:right`, `:top`, `:bottom`, `:top-left`, `:top-right`, `:bottom-left` and `:corner`.
- The upper edge is also the 4 pixels above the band and its first 3 rows. A corner reaches 12 pixels
  (`+corner+`) along each of its two edges.
- The boxes of the band win: `part-at` looks at them before the edges. A new part goes into `part-at`,
  `picture` and `pointer-picture`.
- For a window that takes no other size, each of the eight parts moves the window.
- When the left or the upper edge moves, the opposite edge stays. `wish` takes `fixed`, two flags for the
  left and the upper edge, and `new-surface` keeps that edge where it is, also for another size.
- `*sizing*` is `(window part width height dx dy x y told)`. `x` and `y` are the place of the outline.
- The pointer is an arrow across for the side edges and down for the upper and lower edges. The corners have
  the two slants, `*slant-edge*` and `*slant-fill*` for the lower left and the upper right.
- An outline follows the pointer (`follow-edge`), at least 72 by 24 and never over the bar. The outline is a
  screen layer over the windows and under the pointer.
- The boxes are the letters `-`, `+` and `x`, in the title font, at the right end of the band, in that order.
- The band keeps 24 pixels beside the boxes, the narrowest window. A narrower window loses the minimize box
  first. The close box always stays.

### The bar and its titles

- A minimized window is off the screen, and its program is not told. The focus goes to the window below.
- Every window has a place in the bar, on the screen or minimized.
- The places lie between the button and the words of the bar, in one width, 144 pixels (`+slot+`) each at
  most.
- The places are narrower when there are more windows than the bar has room for, down to 48 pixels
  (`+narrow+`).
- `bar-places` gives the width of a place, the windows with a place of their own, and the windows that the
  last place stands for.
- With less room, the last place says `+N`. `slot-at` gives `:more` for it.
- A click on `+N` brings the next of its windows to the top (`next-of-more`): the one after the window with
  the focus among them, else the first.
- The `+N` place stands on the lit ground while one of its windows has the focus. Else it has no ground and
  ink letters.
- A bar with less than 48 pixels of room has no titles. `raise-window` brings a window back there.
- The titles stand in the order in which the windows were opened, so a title stays in its place until an older
  window closes.
- The bar reads `*made*`, the newest first (`bar-windows`), so there is no second list to keep in step.
- The title of the window with the focus stands on the lit ground of its band, in the band's letters.
- The titles of the other windows on the screen stand on the dim ground of their bands.
- The title of a minimized window stands on the bar's own ground.
- A click on a title brings its window to the top with the focus: `raise` for a window on the screen,
  `come-back` for a minimized one.
- A click on the title of the top window changes nothing. Reason: the `-` of the band minimizes, and a second
  click by mistake would undo the first.
- `minimized-windows` keeps its order, the window that has been away longest first.
- `raise`, `unlink` and `open-window` say `bar-damaged`, so the bar is drawn again when the focus moves.

### The clock of the bar

- The clock is at the right-hand end of the bar, the system name 16 pixels before it. With room for only one,
  the clock stays.
- `bar-words` keeps the name and the clock while each window can have a place of 72 pixels (`+fair+`) or
  more. Below that the name goes first, then the clock.
- So 8 windows on 800 pixels have places of 85 pixels and no name or clock. On 1280 pixels they have places of
  117 pixels, the name and the clock.
- The clock of the system says `Thu Nov 26 00:52`: no year, no seconds, the hour of twenty-four.
- `clara.windows:*clock*` holds the name of a function that makes a string of a time.
  `clara.windows:day-and-time` is the default.
- The clock is a function and not a FORMAT pattern, because a pattern cannot change hour 13 into 1 or leave
  out the date.
- The window manager has its own thread for the clock. It calls the function every second and draws the bar
  only when the words change.
- The function runs only in that thread, with no lock held. A failure leaves no clock and says so once on the
  serial port.
- START does not call the clock, so a function that never returns costs only the clock.
- The thread sleeps until the time is a multiple of `clara.windows::*beat*`, which is 1. START makes no thread
  when it is NIL, as under SBCL.

### Fonts

- The bar, the list and the titles use Sans at 13 pixels, line 16. The font is a world variable,
  `clara.windows:*font*`.
- The bar, the list and the titles take a font as the text windows do, for example `(list "Sans" 13 :bold t)`.
- The strips are as high as the letters need. `bar-height` and `item-height` give
  `(max 20 (+ 4 (label-height)))`, and `band-height` gives `(max 21 (+ 5 (label-height)))`.
- `button-width` gives `(max 112 (+ 16 (label-width "Applications")))`, kept in `*button-of*` with the letters
  that it was measured in.
- So Sans 13 and the console's letters give 20, 20, 21 and 112 as before, and a smaller font changes nothing.
  Sans 24 gives a bar of 33 rows.
- When the heights change, `redraw` moves each window by the change of the bar and the band. It wishes a
  maximized window the whole screen under the bar again.
- Without the file of the font, the console's letters stand in, reported once.
- A window of text keeps its font while it is open, unless a program changes it. `clara.terminal:set-font`,
  `clara.emma:set-font`, `clara.jaid:set-font` and `clara.parker:set-font` give an open window another font,
  keeping its columns and rows. Ctrl with `+` or `=` steps an open window to larger letters, and Ctrl with
  `-` to smaller (`next-size`, `step-font`). The sizes are the ones that Settings offers for a window's letters, from 9 to 24 pixels.
  The family, the bold, the italic and the lines stay. A size with no room on the screen is refused in
  words, and the window keeps its font. A window of the console's letters has no such sizes and keeps them.
  `clara.windows:*text-font*` stays the font of the next window.
- `clara.windows:*text-font*` is a list for `clara.type:font`, a font, or NIL for the console's letters.
- The variable is the window manager's, so `/home/init.lisp` can name it before the applications launch.
- `:font` in `clara.windows:launch` or `clara.terminal:open-terminal` sets one window's font. NIL gives the
  console's letters.
- A font that cannot be had is reported on the serial port, and the window opens in the console's letters.
- `*text-font*` starts as NIL. The console's letters are sharper at 8 by 16 than outlines. Outlines read well
  from 15 or 16 pixels.
- Which font the windows open in is Julio's decision.
- The first prompt and the kernel's fault report keep the console's letters.

### The launcher's list

- The list is in the order of definition until a line is moved.
- `move-up` and `move-down` move a line one place among the lines of its kind. Applications stay over the
  line, commands under it.
- `move-up` and `move-down` take `(name &optional kind)`, with kind NIL, `:application` or `:command`. Any
  other kind is an error.
- At start the window manager launches each name of `clara.windows:*opens*` that is an application, in its
  order (`open-first`). `*opens*` is `("REPL")` at first.
- When no name is an application, `open-first` launches the REPL, or the first application when there is no
  REPL.
- `start` calls `open-first` unless `*holding*` is true. `make-world` starts the window manager with
  `*holding*` true, and calls `open-first` after the carried settings are set.
- So after an upgrade the REPL opens after the home files load. An error says
  `world: what opens at the start could not be opened: ...`.
- The order is saved with the world, and in /home/settings.lisp as a form of `clara.windows::arrange`.
- `move` calls `keep` after the lock, and `keep` calls `*keeper*`. So each move writes /home/settings.lisp.
- A world that leaves for a newer system also writes the order in its account, but not as text.
- The window manager maps old names of system applications to the current names, for the order of the
  launcher's list only.
- A user's application of the old name wins. LAUNCH refuses an old name and lists the applications there are.
- Alt+Space opens the list with its first line picked, and closes it. A click on the button opens it with
  nothing picked.
- While `*menu*` is not NIL, `key-typed` gives each key to `menu-key` and to no window.
- Up and Down move the pick and wrap at the ends. Enter starts the application or command, or opens the
  category with its first application picked.
- Escape leaves the sub-list, or closes the list. Other keys do nothing.
- `paint-menu` draws the picked line on the lit ground with paper letters. `*picked*` and `*picked-sub*` hold
  the pick.
- Alt+Space comes through `clara.input` from the virtio and the USB keyboard. The first boot of each machine
  types it with QEMU's `sendkey`.

### Categories of the list of applications

- `clara.windows:*categories*` holds the categories and their applications.
- An application does not name its category, so a program can change all of it in one place.
- The four categories at the start are Development, Internet, Science and System.
- An application that no category names keeps a line of its own in the list.
- The pointer or a press opens a category. Its applications show at the side of the list.
- The categories are not in `clara.system::*settings*` and have no line, so the window of Settings does not
  list them.
- The variables of `clara.system::*settings*` and of each line of Settings go to the subsequent system at an
  upgrade (`kept-settings`).
- A saved world keeps `*categories*`. `/home/init.lisp` sets it for a new world, as for
  `clara.syntax:*colors*`.

### The terminal and the REPL window

- A terminal (lisp/terminal.lisp) is a window with a grid of cells and a stream. Its REPL is the console's
  REPL.
- Each REPL has a thread and a package, and shares the rest of the world.
- The serial port's thread and each REPL window's thread share the name "REPL" (`lisp_first_thread`,
  kernel/lisp/thread.c, issue #100).
- The application is the REPL (`clara.terminal:repl`). "The REPL" names the read, eval and print loop
  (lisp/repl.lisp).
- Keyboard Ctrl-C goes to the focused window. Its terminal stops its reader thread with
  CLARA:INTERRUPT-THREAD.
- Serial Ctrl-C goes to the thread that reads from the console.
- The terminal echoes a read line itself, not the console on the window's stream.
- With that echo, Backspace at the start of a row goes to the last cell of the row above.
- When a line fills its last row, the new row is `begun`: it starts only for the cursor.
- Enter in a begun row ends the line in that row (`end-begun-row`), so no empty row comes before the answer.
- Text that another thread writes into the begun row clears `begun`. A copy and a new layout see the line as
  one line.
- The REPL window gives no colours to kinds. Its rows mix answers and typed forms, and a string of an answer
  is not a string of a program.

### The lock of a terminal

- The thread that reads holds the terminal's lock from the first cell it draws for a key until the cursor and
  the hint are drawn and shown (`echo`, lisp/terminal.lisp).
- `typed-p` and `hint-p` look with the lock (`caught-up-p`), so a row that shows what was typed has its cursor
  and hint drawn too.
- This holds for as long as `echo` draws all that a key changes with the lock. docs/rules/testing.md says so
  where it says how the tests wait.

### Scrollback of the terminal

- A terminal keeps its rows. Page Up and Page Down show them.
- The current row is a string. A finished row joins a ring of strings. The ring keeps rows as drawn, not
  lines.
- The rows are in the heap, and the collector frees them with the terminal.
- `clara.terminal:*rows-kept*` limits the rows beyond the window. The default is NIL, which keeps every
  row until the heap runs short, and then the oldest go. A number still limits the rows to that count.
- Reason: with every row kept and no bound, a loop that prints without end used to fill the heap.
- A terminal that keeps every row asks `(cl::%heap-room)` once for each 256 rows (`keep-row`,
  `+room-check+`), never once for each row. Only a kernel has the primitive, so a host keeps every row
  with no cap.
- While the heap has no room to spare for a megabyte, the terminal caps the kept rows at however many it
  then holds, and the oldest go as new rows come. The cap lifts once the heap has room again.
- The keyboard thread handles Page Up and Page Down and draws the rows, under the writers' lock.
- While older rows show, a writer draws nothing. The view stays until its oldest row is no longer kept.
- Any other key shows the last rows first.
- The title of the window says whether it looks back, and how far: `<title> - 46 rows back`, and
  `<title> - first row` at the oldest kept row, where Page Up does nothing (`retitle`, issue #146).
- Back in the last rows, or while the window follows the cursor of a long line, the title is the one the
  window was opened with. `retitle` renames the window only when the words must change, so a typed line
  does not relight the title bar.

### Reflow of the terminal

- A window is as large as the wish, to the pixel. Text in cells fills from the upper left corner, and the rest
  stays blank.
- A terminal lays its rows out again at a new width. Each row says in `joined` whether its line continues in
  the next row.
- A tab is the spaces that its place needs at the width, not the ones it was written with. It goes to
  the next column that eight divides, or to the row's end, as it is written. A row's tab notes make this
  so at a new width (`collapse-row`). A row written over after a carriage return keeps what it said last.
- A row is kept without its spaces at the end. A row of only such spaces disappears at another width.
- Rows that fit the new width stay untouched, but all rows are read through.
- The places of the line being read, its form, the hint's parenthesis, the button-down point and the highlight
  are each a row number and column. Each moves with its text.
- A window that looks back still begins with the same text. The oldest kept row keeps its number.
- A line that fills its last row is that full row, and the next character begins a new row.

### Highlighting and the clipboard

- A drag of the left button highlights text. Ctrl-C copies, Ctrl-X cuts, Ctrl-V inserts.
- The clipboard is `clara.windows:clipboard`, one string for all windows. A saved world has it.
- Beside it, `clara.windows:*sought*` is the text that was looked for last in any window of Emma: a string, or
  NIL.
- Each program highlights for itself. The window manager knows a window only as pixels.
- A place is between the two nearest characters. A character is highlighted once the pointer passes its
  middle.
- In a REPL window Ctrl-C copies and clears a highlight. With no highlight it stops the computation.
- Shift with Ctrl-C copies and Shift with Ctrl-V pastes, in each window of text. In a REPL window Shift
  with Ctrl-C never stops a form, so Ctrl-C alone always stops a computation (issue #159).
- The keyboard driver says Shift first for Ctrl with a letter, with `+shift+` added to the control
  character. So Shift-Ctrl-C and Shift-Ctrl-V have codes of their own (issue #159).
- A key that types no character carries `+shift+` while Shift is held. Emma highlights with it. The
  terminal takes the Shift off, except for a REPL window's own line, where a movement key keeps it for a
  keyboard highlight (issue #760). Jaid, Parker, Settings, Ares and the launcher's list take the Shift off
  (issue #157).
- A terminal's highlight is two places in rows counted from the first row. It stays through scrolls and Page
  Up.
- The thread of the mouse draws the rows, with the writers' lock. One function says what each cell stands on.
- A third ring records whether a row's line continued in the next row.
- A continued row is copied to its last cell, spaces included, with no new line.
- In a REPL window Ctrl-X copies all of the highlight and cuts the part of the line being read (`line-part`,
  `+cut+`). What was printed stays.
- A printable key, Tab, Backspace or Delete takes out the highlighted part of the line (`type-over`). A
  printable key then goes in at that place.
- The thread of the keys records the highlighted text and its places (`hand-cut`). The reader cuts that text
  only when its line still has it at those places (`take-cut`). Only then it drops the Backspace or Delete that
  follows. Thus keys that wait for the reader lose no key, and no other text goes (issue #714).
- With an end of line among the keys that wait, nothing is cut.
- The highlight goes when the line changes and the highlight reaches past the start of the line. A cursor move
  keeps it.
- Ctrl-V types the clipboard where keys go, all of it, without the key limit.
- Ctrl-V leaves out what is not text, so a Ctrl-C or Ctrl-D cannot stop a form or close the window.
- The end of a highlighted line shows as the cell after its last character.
- The ground is 48 64 112, `clara.windows:*highlight*`. Ink has 8 to 1 on it, and the parenthesis colours 4 to
  1 or more.
- Two presses select a word. A word is a Lisp token, from `clara.syntax:word` at a position.
- The text between two blanks is not the word, because it takes the parentheses with a name.
- Three presses select a line, with all the rows that the line has in the window.
- Ctrl-A selects all only in Emma. A REPL window keeps every row until the heap runs short.
- Ctrl-V still types the clipboard a character at a time, so a line past `+line-limit+` (4096
  characters) is still cut there. `read-edited-line` now says so once, when it reads the line, instead
  of dropping the rest without a word (issue #164).
- Known limit: the line a REPL window reads is still one string made anew for each character, not a
  string with room left in it. `echo` and `read-edited-line` diff the line as it was against the line as
  it is, by length and content, so a line in one shared, mutable buffer would make the two alias and
  break that diff. Building a 4000-character line this way costs 2.4 ms against 0.03 ms for a buffer
  with room, about 30 times less than the 69.3 ms that going on from the character before already saves
  (issue #164).
- A REPL window's line has a keyboard highlight (issue #760). Shift with an arrow, Home or End extends a
  selection from where Shift first went down (`terminal-mark`). So does Shift with Ctrl-A, Ctrl-E, or Ctrl
  or Alt with an arrow for a word.
- The arrows up and down stay the history, not a selection. A plain movement key, or any other edit, drops
  the anchor (`keyed`). Ctrl-C and Ctrl-X copy and cut the highlight, and typing replaces it.
- The first prompt keeps Shift with an arrow as a plain move, with no highlight. `read-edited-line` strips
  the Shift bit before it dispatches there (issue #760).
- The first prompt has no pointer, so it highlights and copies nothing, but Ctrl-V types what was copied last
  (issue #163, `clara.console::paste`), for a world that had the window manager and left it with
  `(clara.windows:stop)`. lisp/windows.lisp hands the console the clipboard with `provide-clipboard`.

### Parentheses

- In a REPL window and in Emma a pair of parentheses has one of six colours by its level. Deeper than six
  starts again.
- An unopened closing parenthesis has the red of the console's alarms.
- The hint is a pale block under the opening parenthesis, while the character before the cursor closes that
  pair.
- In Emma the hint has three cases, in this order. First a closing parenthesis behind the cursor, then an
  opening one at the cursor, then an opening one behind it.
- For an opening parenthesis the hint is under its closing one (`paint`, `closes-at`, `closes-after`).
- When the closing one is below the window, `closing-below` goes through at most `+pair-lines+`, 2,000 lines
  below it.
- `closing-below` gives the place, `:open` when the text ends first, or `:far` at the limit.
- Measured for 2,000 lines at an aarch64 kernel: 13 ms with HVF, 247 ms without. Emma does it at each drawing
  on such a parenthesis.
- The hint shows only where the window shows its parenthesis.
- lisp/syntax.lisp, the package CLARA.SYNTAX, reads a text one character at a time as kernel/lisp/read.c does,
  and builds nothing. It goes by the standard readtable. In a REPL window `*live*` is T, and `scan` asks
  `*READTABLE*` for the work of each character, through `work-of` (issue #612).
- Parentheses in a string, comment, bars, after a backslash or in `#\(` do not count. CLARA.SYNTAX never
  fails.
- A character that does the work of `(`, `)`, `"`, `;`, `|`, `\` or `#` under `*READTABLE*` counts as that
  one. So a program's own `{` and `}`, given that work with `set-syntax-from-char`, colour and indent as
  parentheses in a REPL window (issue #612).
- A macro character of the program's own, from `set-macro-character`, reads what only its function knows.
  `scan` leaves it unknown: it counts as no parenthesis, and the parentheses around it still count.
- Emma and the first prompt keep the standard readtable, since `*live*` stays NIL for them, its default.
  The first prompt now colours a keyboard line's parentheses by that readtable too (issue #150). Its
  indentation still goes by the standard readtable, through the same `scan` and `things`.
- The state at a place is an immutable value: context, what the previous character began, and the open
  parentheses.
- Emma keeps the state at the end of each line above the cursor. It knows unchanged lines by shared conses,
  and reads the shown lines at each drawing.
- A REPL window colours one character added at the end of its line by going on from the state at the end
  of the line as it was, not by scanning the whole line again (`echo`, `scan`'s START, issue #164). It
  scans from the start for any other change.
- Reason: a full re-scan at every character grows with the square of the line's length. Going on from the
  character before stays flat: 72.6 ms fell to 3.3 ms at 4000 characters, measured outside the kernel.
- The console does the same for a keyboard line at the first prompt (`line-colours`, issue #150). It keeps
  `*scanned*` and `*scanned-at*`, its own end-state, and goes on from there for one character added at the
  end.
- `clara.repl:*begun*` says what the line being read continues from. Only the REPL knows what became
  of earlier lines.
- The terminal records where it drew each character of read lines, with rows counted from the first row.
- A terminal keeps for each row a list of the cells in other colours. Output of a form has no colours.
- The colours are `clara.syntax:*colors*`, `*stray*` and `*hint*`, each red, green and blue. NIL turns one
  off.
- Five of the six colours have a contrast of 7 to 1 or more against the paper. The purple has 6.96 to 1.
- A keyboard line at the first prompt shows these colours too (issue #150). The console already echoes
  such a line for itself (issue #318), and now scans it as it grows. The serial port shows none of this: a
  scan at every key there would slow the GC stress boot that types through this console.

### Indentation of a form

- `clara.syntax:indentation` lays out a line by the innermost form that is still open where the line begins.
- A form with a body has its body 2 columns in from the parenthesis, and what comes before the body 4 columns
  in.
- A call has the next line under its first argument when that argument is in the line of the name, and under
  the name when it is not.
- A list that begins with no name has the line under its first thing.
- The table `clara.syntax:*indents*` names the forms with a body: the name in small letters, without a
  package, and the count of things before the body.
- A name that is not in the table and begins with `def`, `with-` or `do-` has one thing before its body.
- Reason for a table: a text is laid out before it is evaluated, so the macro's `&body` is not asked.
- `cond` and `loop` have no body. The next line begins under what follows the name, or 2 columns in when
  nothing follows.
- A function of `flet`, `labels` or `macrolet` is laid out like a `defun` without the word: its parameters 4
  in, its body 2.
- Nothing is read. The text is gone through as `scan` does it (`things`, `thing-end`).
- Reason: the reader stops at a form that is not finished, and it interns what it reads.
- `indentation` gives the parenthesis as a second value. The terminal needs it to count in the window.

### Indentation in a REPL window

- In a REPL window the line is given the blanks as if they were typed (`first-blanks`, and BEGIN of
  `clara.console:read-edited-line`).
- The blanks are part of the line: Backspace removes them, the form is read with them, and the arrow up brings
  them back.
- The blanks are counted in the window, not in the text, because the prompts (`> `, `0] `, two blanks) have
  different widths.
- The terminal knows where it drew each parenthesis, and begins the line there on the screen (`under`).
- A row keeps 8 cells: the line gets no more blanks than leave that many.
- A line that goes on inside a string gets no blanks.
- A pasted line keeps its own blanks. `paste` puts a code (`+pasted+`) before each line after another, and
  that line loses its given blanks.
- Ctrl-D in a line that holds only its given blanks means that no more input is coming, as at the start of a
  line.
- The serial port gives a line no blanks, since a serial line cannot tell a paste from typing. The screen of
  the first prompt gives the blanks to a line that the keyboard types inside a form (issue #531), by the
  indentation in columns, since every line there sits behind a two-column prompt. `read-text-line` passes
  them as BEGIN only when the keyboard began the form (`*form-from-keyboard*`). The console hands the work to
  a function that lisp/terminal.lisp gives it (`provide-indent`), because syntax loads after the console. A
  line that wraps is the rare case it does not adjust for.

### Indent guides

- A guide is a line one pixel wide, down the left-hand edge of the cell under an opening parenthesis.
- A guide goes through each line under the parenthesis that begins with blanks there, and through a line of
  blanks only.
- A guide ends with the line that closes the parenthesis. So a line's guides are the parentheses open where it
  begins.
- The colour of a guide is `clara.syntax:*guide*`, (70 64 100), a little lighter than the paper (30 27 46) and
  darker than the hint.
- `clara.syntax:*guide*` NIL turns the guides off.
- A REPL window draws guides in the lines that it reads which are in a form.
- In a terminal a guide is a blank with a colour. The rows keep the colours of their cells through a scroll,
  Page Up and a redraw.

### The cursor of a line

- In a REPL window left and right move the cursor one character, and Home and End go to the ends of the line.
- Text goes in at the cursor. Backspace removes the character before it, Delete the character at it. Enter
  reads the whole line.
- These are Emma's keys with Emma's meanings.
- In a window Delete at the end of a line removes the character before the cursor, as Backspace does.
- Ctrl-A and Ctrl-E go to the ends of the line. Alt-Left and Alt-Right go to the start and the end of a word
  (`word-start`, `word-end`).
- A word is characters that are not a space, a tab, a new line or a parenthesis.
- Ctrl-K cuts to the end of the line, and Ctrl-W cuts the word before the cursor (`cut-out`). The cut text
  goes to `clara.windows:clipboard`.
- Ctrl-Y pastes as Ctrl-V does.
- A control character that types nothing goes to the function of the line only when the line echoes. Without
  echo it is dropped.
- Ctrl-Left and Ctrl-Right go by a word, as Alt-Left and Alt-Right do (RECALL in `read-text-line`).
- Ctrl-Up and Ctrl-Down are Up and Down: the history, in a REPL's line only.
- `read-edited-line` gives a code past `char-code-limit` to RECALL. The first prompt has a RECALL of its own
  with a screen (`line-recall`, issue #318). On the serial port, and with no screen, there is none, so a Ctrl
  arrow does nothing.
- A click on a character of the line puts the cursor before it. A click behind the end, in a row of the line,
  puts it at the end (`clicked-place`).
- The mouse thread hands the place to the reader as the key `+placed+`. The reader takes it only while the
  line is the same object.
- When the cursor's row is above the window, the window goes back to show it (`follow`, `followed`).
- The window shows the last rows again when the cursor comes back to them, and when the line is read.
- Every line read in a window has the cursor. The up and down arrows are a REPL's only.
- `clara.console:read-edited-line` moves the cursor only where something echoes for it.
- The line editor tells a stream how much of the line a key left unchanged, so a console key costs what it
  did.
- The line editor sends the terminal the line and the count of characters before the cursor, when either
  changes.
- The terminal finds the first difference, removes what it drew from there, and draws the new remainder.
- That one method covers characters at the end, characters inserted or removed, and history lines.
- The terminal redraws what follows a change, because colours of parentheses and row ends can change.
- A full window that a long line goes back through is drawn once, not once for every row.
- The hint follows the character before the cursor.
- The arrows pass a character that takes no cell. Backspace and Delete still remove one character.
- A history line has the cursor at its end.

### History of typed lines

- At a REPL prompt the up arrow brings the previous line and the down arrow the next, down to the line being
  typed.
- With text at the prompt, the arrows go only through the lines that begin with that text (`begins-with-p`,
  `next-entry`).
- Blanks at the start of either line do not count. With an empty prompt, the arrows go through all lines.
- The history keeps lines, not forms. A form comes back as its lines, the last first, because an end of line
  is not a space.
- An entry is a string, or a list of the string for a line that continued a form (`remember`).
- After Enter on a line that came back, the next line of the form starts with the line that followed it
  (`form-rest`, `+follows+`).
- A new form, Ctrl-C or a line that is typed fresh ends that.
- One list serves all windows. It is a variable of the world, so a saved world has it.
- Each line that Enter reads goes at once into `/home/history.txt` on the boot volume (`write-lines`,
  lisp/system.lisp).
- `write-lines` adds the line with `clara.fat::add-to-file` when the file is as this start wrote it last.
  Otherwise it writes the whole file.
- A failed write is said once in a start, and the window remembers the line all the same.
- The file has one line for each entry, the oldest first. A continued line starts with a tab, which a typed
  line cannot have.
- `take-lines` (lisp/system.lisp) reads the file at each start, also in a world that comes back from its
  image. The file wins over the list of the world.
- So a world that a newer system makes from the files has the history.
- A file that cannot be read leaves the list of the world. With no file and lines in the world, the start
  writes the file.
- The file can grow past `clara.terminal:*lines-kept*` in one world. The next start trims it and writes it
  again.
- The terminal keeps the history (lisp/terminal.lisp). The REPL knows nothing of it.
- The first prompt now keeps history too, for a line the keyboard types (issue #167). The serial port
  still keeps none.
- Only lines read while `clara.repl:*begun*` is set are kept. A program's lines are not kept.
- `clara.console:read-edited-line` asks an optional function about keys that type no character. A line it
  returns replaces the current one.
- A returned line holds only what could be typed, and goes to the window at once.
- During a read, `read-text-line` keeps the list at the first arrow (`asked`), the place in it (`at`), and the
  lines that the arrows left (`left`).
- Edits in a line that came back stay with that line while the read goes on.
- Only the line that Enter reads is added. The arrows see the lines that exist at the first arrow.
- A line equal to the line before it is not added, and an empty line is not added. A line given up with Ctrl-C
  was never read.
- `clara.terminal:*lines-kept*` is 1000. NIL keeps all lines. A thousand lines of forty characters take 221
  KiB of heap.
- `clara.terminal:history` reads and writes the lines as a copy, and refuses what is not a list of strings.

### The REPL

- The package is `CLARA.REPL` (issue #100), with `CLARA.LISTENER` as a nickname. A user file that names
  `clara.listener:*record*` still reads, because the nickname resolves to the same package.
- The REPL (lisp/repl.lisp) reads from `*standard-input*`. The substrate starts it again after an
  escaped condition.
- `answer-lines` (lisp/repl.lisp) handles a SERIOUS-CONDITION around a full turn, read included. It writes
  the error and continues with an empty line.
- `*` keeps its value after such a condition.
- `answer` and `obey` (lisp/repl.lisp) set the variable of their clause to NIL after they print the
  condition.
- The reason: the text of the condition lies at the end of the heap, and compiled code keeps a variable until
  its function returns.
- A Ctrl-C after Enter is for the form of the line. A REPL window stops the form in the debugger, with ABORT
  only.
- With `clara.repl:*debugger*` NIL, as at the console, the REPL says
  `error: interrupted from the keyboard`.
- The window tells the REPL that the line has its Enter (`clara.repl:*ended*`).
- The prompt reads by `*READTABLE*`. After `:preserve` is set at a prompt, the next form has to be typed in
  capitals.
- The system reads the files of applications and packages and defined.lisp by the standard readtable
  (`clara:with-standard-reader`). A plain `load` under `:PRESERVE` reads `defun` in small letters, and fails.

### The prompt forgets what a form left

- The REPL calls CLEAR-INPUT before it reads a line. So do the debugger and `%ask`.
- `(read-char)` at the prompt takes a line and uses one character. The rest is forgotten. SBCL's REPL reads
  its next form from that rest.
- The reason: the REPL makes forms of lines itself (`clara:read-typed`), so that a window colours and
  edits what is typed.
- A form that reads takes the next line. What stands behind it on its own line is the REPL's next form.

### The variables of a REPL

- A REPL sets ten variables: `*`, `**` and `***` hold the first value of each of the last three forms.
- `/`, `//` and `///` hold the lists of all their values.
- `+`, `++` and `+++` hold the forms, and `-` holds the form that is being evaluated.
- The macro `evaluated` in lisp/repl.lisp sets them. The console's prompt, a REPL window and the debugger
  all evaluate through it.
- `evaluated` is a macro, so the debugger's list of calls has no REPL call between the form and ANSWER.
- A form that fails moves `+` and leaves `*` and `/`, as SBCL's prompt does.
- `answer-lines` binds the ten to NIL when a REPL starts, as SBCL's top level does.
- A window is a thread with its own dynamic bindings, so `*` in one REPL window is that window's last value.
- A form that stopped in the debugger becomes `+` when it ends, after the forms typed in the debugger.
- SBCL sets `+` from `-` then, so it names the last debugger form twice. ClaraOS keeps the form itself.
- The ten are DEFVARs in lisp/boot.lisp, and are NIL where no REPL runs.

### Emoji in windows of cells

- An emoji of the picture kind takes two cells. The second holds `clara.draw:+taken+`, code 65535, so a
  place in the string is still a cell.
- A text-default emoji, a letter until it is told, takes one cell, its letter. It takes two only with
  U+FE0F after it, or a `clara.draw:+taken+` it already has (issue #254).
- `clara.draw:in-cells` makes the cell string of a text, `from-cells` the text again. Nothing is joined in
  cells.
- The terminal and the REPL use `in-cells`. The REPL wraps an emoji whole and deletes, highlights and copies
  it whole.
- The terminal keeps what joins a cell, the joiner and `U+FE0F`, in a note beside the cell's colour. A
  copy from the terminal gives back the text as it was written. A flag copies as its two letters, and a
  heart with `U+FE0F` keeps it. `clara.draw:in-cells` and `from-cells` do not keep a join.
- The terminal's display now draws such a run as one picture too (issue #763). This holds for program
  output and for a typed or pasted flag or skin-tone pair (`joins-of`, `draw-cell`, `draw-row`). `put`
  redraws the run when a typed run's last cell arrives. Only a sequence joined by a silent character
  alone (the U+200D family, `U+FE0F`), typed or pasted a character at a time, still shows one cell at a
  time. Its value and a copy of it stay faithful all the same.
- Jaid, Parker and Settings draw it the same way, with `fit` (and Settings' `fit-text`) cutting a row
  between two characters and never inside an emoji. Emma draws the same picture, across two cells, with
  `clara.draw:in-cells` (issue #249). The emoji's text is unchanged in the line, one character, as before.
  A place in the line and the cell it stands in are joined by the width of the characters before the place.
  So the cursor, a click and a highlight all count an emoji as two cells. The console before the window
  manager has no emoji.
- At the window's last column, Emma keeps the two cells of an emoji together (`row-text`, issue #765).
  When the cursor is not there, the last cell is blank, not a box, and the emoji waits for a scroll.
- The horizontal scroll of a long line (`go-near`) rounds to a place, never to the middle of an emoji's
  two cells (issue #765). So the emoji at the cursor always shows whole.
  manager has no emoji.
- Emoji, the seventh application, shows the pictures that stand by themselves in a grid. Enter or a click
  copies the pick, and Ctrl-V types it in any window (issue #251).

### The Settings application

- Settings is a window onto the variables of the system and holds nothing of its own. A change sets the
  variable as `setq` would.
- The window looks at its variables every second when idle (`clara.settings::*look*`) and draws only when a
  line changes.
- The system has 18 lines under System, Desktop, REPL, Ares and Highlight, in lisp/system.lisp.
- Under System: the time zone, the volume, "Newer systems from" and "Name server".
- Under Desktop: the letters of the bar and of a window, each with its size, bold and italic, the clock, and
  "Opens at the start".
- Under REPL: the rows that Page Up reaches and the typed lines remembered. Under Ares: "Page that it opens".
- Under Highlight: "Colour", the colour that highlighted text stands on (issue #160).
- Since #617, lisp/settings.lisp adds three lines of its own under a heading of their own, "This machine":
  the machine's name and the two site names. The new heading comes after the system's five, so the system's
  18 lines keep their earlier places.
- `clara.windows:define-setting` adds a line. It takes a name, a heading and a variable, and the keys
  `:value`, `:choices`, `:change`, `:says`, `:note`, `:read`, `:text`, `:application` and `:default`.
- A heading of its own goes after the system's headings. The same name and variable under the same heading
  replace the line in its place, and another heading moves it to the end.
- The default of a line is the value of its variable when `define-setting` first runs, or `:default`.
- An application's variable is a string with its package, as `"clara.ares:*home*"`, so the line exists before
  the file of the application is loaded.
- A typed `define-setting` goes into defined.lisp. Its variable goes into /home/settings.lisp and across an
  upgrade.
- `clara.windows:remove-setting` takes away each line of a name, in letters of either case, or only the line
  of that name and that variable. It writes /home/settings.lisp again.
- `remove-application` also takes the lines of that application. Parker's `unload` also takes each line whose
  variable has no package.
- `clara.syntax:*colors*`, `*stray*` and `*hint*` have no line. `clara.windows:*highlight*` has a line,
  "Colour" under "Highlight" (issue #160). All four are in `*settings*`, so they go into settings.lisp and
  across an upgrade.
- `clara.parker:*sources*` has a line for each source, under the heading "Package sources" at the end of the
  window (issues #746 and #117). A source line shows its address and its key, and Enter edits the two as one
  text, "address key". A line "(add a source)" adds one, and Delete takes the picked source out. The lines
  are built in `listed` from `clara.parker:*sources*`, not by `define-setting`, so the count follows the
  list. The list goes into /home/settings.lisp and across an upgrade, because `*sources*` is in `*settings*`,
  and each change writes the file (`keep`).
- The last part, "The list under Applications", lists each application and then each command, with
  "an application" or "a command" after the name.
- Ctrl+Up and Ctrl+Down move the picked name in its kind, and the name stays picked. On any other line, Ctrl
  with an arrow is the arrow.
- The plain arrows, Alt+Up and Alt+Down are not taken from the window manager.
- The window opens with `:resize t`. `resize` takes the pointer's size, at least 40 cells wide and two rows
  high, and keeps the picked line in sight.
- `open-panel` takes 62 columns and the rows that the screen has room for under the window (`rows-for`), at
  most all the lines.
- The launcher loads the file when Settings is first picked, like Emma, Jaid and Ares.
- The window uses the text-window letters when the screen has room for its 62 cells, else the console letters
  (`letters-for`).
- The last row names the variable and its purpose, for example
  `clara.sound:*volume*: how loud the machine is`.

### Lines and values of Settings

- The left and right arrows step through the values. The volume is one of 21, a size one of 16, from 9 to 24
  pixels.
- A change of the volume makes no sound, so a machine of the tests stays silent.
- Enter on a text line opens the last row for text, with the value that the variable has. A character,
  Backspace and Ctrl-V change it.
- Enter sets the value, and Escape or Ctrl-C leaves it. A text that is not good is refused, and the last row
  says why. An empty text sets NIL.
- "Newer systems from" takes only https. "Name server" takes an IPv4 or IPv6 address. "Page that it opens"
  reads the text as Ares reads a typed address.
- "Colour" takes three numbers from 0 to 255, red green and blue, and shows the colour that it reads back
  (`colour-from`, `colour-words`, issue #160).
- Enter on the line of Ares loads the file of Ares first.
- Bold and italic are lines of yes or no under each family of letters.
- Settings offers the whole hours and the zones of the world with a part of an hour: 40 values.
- The text of a zone is short, for example `5:30 ahead of Greenwich` (`zone-words`). The line has 28 cells.
- A foreign value shows as it is, and the first step goes to the nearest value of the line.
- `<` and `>` show in fixed cells when there is a value that way. The pointer clicks on them.
- `clara.windows:redraw` makes the letters again from `clara.windows:*font*` and draws the whole screen. Bar
  sizes go to 24 pixels, because the bar is as high as its letters need.
- A window keeps the `clara.windows:*text-font*` that it read when it opened, so that line affects only later
  windows.
- The line makes the font before it sets the variable. An error shows in the last row and sets nothing.

## Applications

An application is a name and a function that runs in a thread of its own, with windows that the window manager
gives it. The applications that come with the system are Emma, Jaid, Ares, Sara, Violet, Settings, Emoji and
the Console, each a file under `lisp/` that the launcher loads at the first launch.

### An application

- An application is a name and a function. To run it is to start a thread that calls the function.
- The thread's open windows close when the function returns or the thread stops. To stop the thread ends the
  application.
- A window opened to keep events queues them. Its program takes the next one with `next-event`.
- An application is a loop: wait, change its state, draw.
- One application starts another by its name, with arguments, and holds none of its symbols.
- An application uses only the language: OPEN for files, DIRECTORY for a directory. It knows nothing of disks
  or FAT.

### The file of an application

- An application that comes with the system is a file on the boot volume, not part of the world.
- The launcher knows each by a name and a file name, and loads the file at the first launch, in the
  application's thread.
- The last form of the file defines the application, under the launcher's name for it.
- The launcher loads an application inside CLARA:WITH-STANDARD-READER (`loaded-function`), with `*PACKAGE*`
  bound to COMMON-LISP-USER.
- The launcher notes the packages that the file made. To unload is to stop the threads and delete those
  packages.
- CLARA.WINDOWS:PACKAGE-APPLICATION knows which packages a file made.
- CLARA.WINDOWS:LOAD-APPLICATION loads a file without a launch.

### Emma, the editor

- The editor is Emma: `lisp/emma.lisp` and CLARA.EMMA.
- Emma's title is `Emma`, or `Emma - ` and the file's name when the text has a file.
- The text is a list of lines above the cursor (nearest first), the cursor's line as a string, and a list of
  lines below.
- A text window keeps the string of every row and draws only the rows that changed.
- On a scroll the rows that stay are copied as pixels.
- A file is lines, each with an end after it. The empty last line is not written.
- The editor evaluates forms in a thread of their own, waits, and stops it on Ctrl-C.
- While forms run, Emma takes Ctrl-C, a new size and the x, as Jaid does while it loads a file.
- The x of Emma gives the question up, then closes, as Escape and then Ctrl-Q do.
- A text that is not saved says so first.
- Emma, Jaid and Parker have the columns and rows that fit. The status row lies across the whole window at its
  lower edge.
- A window with no file says `With Ctrl: S saves, O opens, F and B find, R replaces, E evaluates, Q closes`.
  That is 76 of the 79 characters.
- In Emma Ctrl-Left and Ctrl-Right move by a word, through the ends of lines (`word-back`, `word-on`).
- Ctrl-Up and Ctrl-Down are Up and Down. All four Ctrl arrows end the highlight, as the plain arrows do.
- When the window does not show the other parenthesis of the hint's pair, the status row says where it is
  (`pair-words`).
- The words are `line N opens it: ` or `line N closes it: ` and how line N begins, without its blanks
  (`line-numbered`). N counts from 1.
- With no closing parenthesis, the row says `nothing closes it`, or `the next 2000 lines do not close it`.
- The words come after a question and the words about the last key, and before the name of the file.
- A row with no room for the place of the cursor cuts the line. At least `line N opens it:` and one more
  character stay.
- `paint` sets the slot `pair`, and `status` reads it. So the row is right only after `render`.

### Highlighting, cutting, copying and pasting

- In Emma the highlight goes from a mark at the button press to the cursor, which follows the pointer past the
  edges.
- In Emma Shift with an arrow, Home, End, Page Up or Page Down highlights from the mark to the cursor. A
  movement key without Shift clears the mark (issue #157).
- In Emma typed text replaces the highlight, Backspace and Delete remove it, and a cursor move ends it.
- In Emma the highlight stays after a copy.
- Ctrl-K cuts to the one clipboard. Ctrl-Y does what Ctrl-V does.
- Emma opens with `:drop t`, and `dropped` takes a dropped text. It goes into the answer of the status row as
  Ctrl-V does there, or to the replace prompt, or in at the cursor as `paste` does.
- Emma opens no file that is dropped on it.
- Jaid copies the selected name with its directory. Ares puts the clipboard into its address row.
- Known limit: Ares pages cannot be highlighted. Parker's list has nothing to copy.

### Finding text in Emma

- Ctrl-F asks `Find: ` in the status row (`ask`). Ctrl-G looks for the next place, and Ctrl-B for the one
  before.
- Before anything was looked for, Ctrl-B asks `Find: ` as Ctrl-F does, and then looks up.
- `look-for` is the one function that looks. The Enter of the question sets `clara.windows:*sought*`, and
  `look-for` does not.
- Reason: a look as you type must not change what Ctrl-G looks for.
- An empty answer looks for nothing.
- In the question, Backspace takes a character back, Ctrl-V adds the first line of what was copied, Escape
  gives up.
- `ask` calls its `:typed` function after each change of the answer. Escape, Ctrl-C and the x in the title go
  through `give-up`.
- The question keeps the cursor, the mark, `top` and `left` of the moment of the key. Each change of the
  answer puts them back and looks again.
- Enter puts them back and looks once more. Escape puts them back and leaves `*sought*` as it was.
- While the question is asked, the right end of the row says `N of M` or `not in the text`. It needs room
  for two blanks before it.
- A key that does not change the answer leaves those words: `key` does not clear `message` while the row asks.
- The question of Ctrl-F, Ctrl-B and Ctrl-R begins with the highlighted text when it lies in one line, else
  with `*sought*` (`first-answer`).
- Until the first key, such an offered answer has the colours of highlighted text (`editor-offered`,
  `render`).
- The first character or Ctrl-V takes the place of an offered answer, Backspace takes all of it away, and
  Enter takes it as it is.
- `clara.windows:*sought*` is one text for all the windows of Emma, a string or NIL.
- `found-in` is SEARCH from START, with `:test #'char-equal` when the look takes either case. `found-before`
  adds `:from-end t`.
- Reason: SEARCH took 0.51 s for 50 passes over 2,783 lines, and a loop of STRING-EQUAL took 1.79 s.
- Neither the line nor the answer is copied in small letters.
- A look is exact when the answer has a capital, by `upper-case-p` (`exact-p`). Else case is ignored.
- Emma knows only the capitals from `A` to `Z`: `upper-case-p` of `É` is NIL here, and T in SBCL.
- A forward look begins one character behind the start of what is highlighted, else at the cursor
  (`look-start`).
- Ctrl-B finds the last place that begins before the start of what is highlighted, else before the cursor.
- A forward look goes to the end, then from the start. The row then says
  `1 of 7, none further down: the first in the text`.
- Ctrl-B goes to the start, then from the end. The row then says
  `7 of 7, none further up: the last in the text`.
- Ctrl-F and Ctrl-G put the cursor behind the place, and Ctrl-B before it (`show-found`). All keys for a
  highlight act on it.
- A place is each column where the text begins, also where two places overlap: `aa` is in `aaa` two times.
- The count, the amber cells, Ctrl-G and Ctrl-B all use one walk of the places (`places-in`, `place-count`).
- After a look the row says `N of M`. After the Enter of the question it adds
  `: Ctrl-G finds the next one, Ctrl-B the one before`.
- A count of one says `the only one in the text`. None says `not in the text: ` and the text.
- A match lies in one line.
- A hidden match comes to the middle of the window (`to-the-middle`). A visible one stays where it is.
- A text that is not there leaves the cursor, the highlight and the window as at the key.
- The other places that the window shows stand on amber, `*places*`, (104 72 16).
- `place-cells` adds them to the cells of a row before `lit-cells`, so the highlight and the hint are over
  them.
- Ink on amber has 6.63 to 1. Amber has 2.02 to 1 against the paper, where the highlight has 1.67 to 1.
- The amber comes from `editor-found`. The next key that is not a key of the question clears it, and the wheel
  and a new size keep it.

### Replacing text in Emma

- Ctrl-R asks `Find: ` as Ctrl-F does. At Enter, when it found something, it asks `Replace with: `.
- An empty new text takes the places out. When nothing was found, the row says `not in the text: ` and the
  text.
- Then `replace-key` takes every key. Enter puts the new text in and goes to the next place. Ctrl-G passes the
  place.
- Ctrl-A puts it in here and in all the rest. Escape and the x in the title stop, with the place highlighted.
- Any other key changes nothing, and the row says the keys again.
- The row says `2 of 3: Enter replaces, Ctrl-G passes, Ctrl-A does the rest, Escape stops`, 75 characters with
  two numbers of two digits.
- At the end the row says `nothing replaced`, `1 place replaced` or `N places replaced`.
- The looking goes from `look-start` to the end of the text, then from its start up to that place (`stop`).
- A replacement before `stop` in its line moves `stop` by the difference of the two lengths.
- Each look begins behind what was put in, so a new text that holds the old one is not found again.
- Ctrl-G passes to the next column, so it comes to a place that begins inside the one passed.
- `replace-next` sets `editor-found` to each place, so the other places stand on amber. It is NIL when Ctrl-R
  ends.
- The count comes from `replace-words` on the text as it is at that key.
- Places that Ctrl-R replaced or passed neither count nor stand on amber (`to-come-p`), also when the new
  text holds the old one.
- While it goes, a click, the pointer and the wheel do nothing (`point`, `click`, `wheel`).
- Reason for the wheel: `render` moves the window back to the cursor at once, so a scroll would show nothing.
- Emma has no undo.

### Indentation, guides and kinds of text in Emma

- Emma's Enter begins the new line where the convention has it. The text after the cursor goes there without
  its leading blanks.
- After the line that closes the last open form, the new line begins at the margin.
- Outside every form, and inside a string, the new line begins as far in as the line before it.
- Tab lays out the cursor's line with the blanks of `clara.syntax:indentation` (`tab`, `lay-out`).
- `lay-out` makes the same call as Enter at column 0 of the line. It uses the state at the start of the line
  and the text from the open parenthesis.
- The cursor stays with the text of the line. A cursor in the blanks goes to their end.
- Outside every form, in a string and in a `#| |#` comment, Tab types spaces up to the next multiple of eight.
- Reason for the string: a layout there would change the string.
- With text highlighted, Tab lays out each line that has some of the highlight, and types nothing.
- A line where the highlight ends at column 0 has none of it. A highlighted line outside every form stays.
- A mark or a cursor moves with the text of its line. In the blanks it keeps its column, as far as the new
  blanks go.
- Emma counts the blanks of a line as spaces only. A tab character at the start stays, behind the new spaces.
- The text changes, and "not saved" shows, only when the blanks change.
- Emma draws guides in every line of an open form, long or short.
- Emma gives a colour to four kinds: a string, a comment, a keyword, and the first name of a form that has a
  body.
- `body-after` (`lisp/syntax.lisp`) knows the forms with a body. The indentation uses it also.
- `scan` tells a second function the pieces that have a kind.
- The parentheses and the kinds come from one pass over the text, so they cannot disagree.
- `clara.syntax:*tints*` is an alist from a kind to its red, green and blue.
- A kind with no entry has the colour of the text.
- The host tests hold the scanner against the reader of SBCL, with 6,000 random texts and a readtable that
  records each piece.

### Jaid, the file browser

- The file browser is Jaid: `lisp/jaid.lisp` and CLARA.JAID. Its title is `Jaid - ` and the directory.
- Jaid puts the asked directory before each name.
- The browser does not show the size of a file, since the language does not give it.
- Jaid lists the volumes above the first directories. The way up from a first directory leads there, and Enter
  goes into a volume.
- The way up from a first directory is there whenever the language tells of any volume, one is enough
  (`above`).
- The window is titled `Jaid` while it lists the volumes. For one volume the list says
  `1 volume: Enter opens`.
- Under SBCL with no volumes told, nothing is above a first directory.
- A volume shows by its number and size, and by its label when it answers to one: `2:/   33 MiB, called WORK`.
- Jaid looks at the volumes once a second (`look-at-volumes`), because no event comes for a volume.
- When the listed place was on a volume that is gone, Jaid goes to the volume list, to `/`, or to the one
  volume. Its last row says so.
- Jaid does not leave `/`, because `/` is always there.
- The window of Jaid draws again only after an event or a change.
- Jaid opens a name when the button comes up on the name that was picked already, not when it goes down.
- Each command key of Jaid is Ctrl and a letter.
- `*browsers*`, under `*browsers-lock*`, lists the open browsers. `open-browser` adds one, and `browse` takes
  it off when its window closes.
- After a change, `changed` posts `(:changed)` to each other browser that lists a changed directory, or one
  inside a directory that went.
- `changed` uses `clara.windows::post`, an internal function of the window manager.
- A browser answers `(:changed)` with `refresh` in its own thread. It keeps the picked name or its row.
- When its own directory is gone, `refresh` goes up to the nearest directory that is there.
- `transfer`, `rename` and Delete call `changed`.

### Copying and moving files in Jaid

- Ctrl-C copies the name of what is picked, and Ctrl-X does the same for a move.
- Ctrl-V copies the file of the last copied name into the listed directory.
- What was copied is one text for all windows. Only Jaid knows that a name was cut, while it is still the last
  copied text.
- Where a file of the name is there already, the last row asks, and only y replaces it.
- A file let go on a directory goes into it, elsewhere into the listed directory.
- On another volume a file is copied, on its own volume it moves.
- On its own volume a move renames the entry with RENAME-FILE (`rename-to`), so it needs no copy and no room.
- After y to replace, the move deletes the file that is there first, and renames then.
- A machine that stops between has the file that moves and not the one that it replaces.
- To another volume a move copies the file and then deletes the old one.
- `rename-to` gives a name without a type as `:type :unspecific`, and merges a relative name with
  `*default-pathname-defaults*` first.
- Reason for the merge: SBCL's RENAME-FILE merges a relative new name below the directory of the old one.
- The window that a file is let go on comes to the top.
- A directory is copied, cut and carried as a file is. A copy is `clara:copy-directory`.
- A directory copy that stops takes away what it made, so Jaid leaves no part of it at the new place.
- `transfer` catches a `storage-condition` of a directory copy as of a file copy: `~A is not copied: ~A`.
- A move to another volume calls `take-away` only after `clara:copy-directory` returns.
- On its own volume a directory moves by its entry. To another volume it is copied and then taken away
  (`take-away`).
- `take-away` goes from the innermost directories outwards, a file at a time, and each directory when it is
  empty.
- Jaid takes away an empty directory through `*remove-directory*`, the one place where jaid.lisp names the
  file system.
- Reason: the language has no function to remove a directory.
- A directory replaces nothing: the row says `there is ~A already` or `there is a directory ~A`.
- Jaid refuses a directory that would go into itself or into a directory in it: `~A does not go into itself`.
- The first directory of a volume is not copied: `the first directory of a volume is not copied from here`.
- Delete on a directory is refused.

### Ctrl-L in Jaid loads a file

- Ctrl-L in Jaid loads the file that is picked.
- A Lisp file is one whose name ends in `.lisp`, in letters of either case.
- The last row refuses any other file, and says what Ctrl-L wants.
- LOAD runs in a thread of its own, named "loading", as the forms of Emma's Ctrl-E do.
- Jaid waits for the thread and hears Ctrl-C, which interrupts it.
- The close box interrupts the load too, and the window closes after it. Jaid takes a new size during the
  load.
- The last row says "loaded" and the name, or the file's name and the error's words, or that the file was
  stopped.
- What a file evaluated before an error stays defined, as with LOAD at a prompt.
- What the file prints goes to the console, like the forms of Ctrl-E.
- Jaid does not read the list again after a load. A new file in the directory shows after Ctrl-R.

### Ctrl-N in Jaid renames a file

- Ctrl-N renames the file or the directory that is picked. Reason: F2 is two keys on a Mac's keyboard.
- The last row asks for the new name, and the answer begins as the current name, without the slash of a
  directory.
- The keys of the answer are those of Emma's questions. A character goes to the end. Backspace and Delete
  remove the last one.
- In the answer, Ctrl-V adds the first line of what was copied last, Enter ends it, and Escape and Ctrl-C
  leave it.
- A line under the place of the next character stands for the cursor. A long answer shows its end.
- The new name is in the listed directory. A slash in it is refused, with words that name Ctrl-X and Ctrl-V.
- A renamed directory is picked under its new name, and the row says `renamed box/ to crate/`.
- In the list of the volumes Ctrl-N says `a volume is not renamed from here`. On `../` it does nothing.
- Jaid looks first for something of the new name, and says so.
- Under SBCL, where the tests run Jaid, RENAME-FILE would replace the file.

### Ares, the web browser: pages

- Ares is `lisp/ares.lisp`, the package CLARA.ARES. The launcher loads it when picked. It is not a file of the
  world.
- Ares asks for pages by HTTPS only. An `http://` address in any place becomes `https://`.
- A page goes through `bytes-text`, `read-page`, `lay-page` and `paint`, with nothing kept between two pages.
- Bytes are UTF-8 unless the headers or the first thousand bytes say otherwise.
- A bad byte in UTF-8, and any other encoding, is read by the Windows table, one byte to a character.
- The tree follows the WHATWG's HTML Standard, 13.2. Nothing that a page says is an error.
- Known limit: no "active formatting elements" and no "foster parenting".
- An element kind is a keyword where the file names it, else a string. So no page makes a symbol.
- `lisp/host/pages.lisp` has more than three hundred pages with Chrome's trees (`document.write` parser),
  written by `tools/pagecheck.py`.
- Ares fetches no picture and runs no script. A form cannot be filled in or sent.

### Ares: layout

- Ares reads no style. An element looks as its kind looks: headings larger, lists marked, links underlined.
- Lines are pieces of text of one look, and rectangles for what is not text. Pieces of a line share a
  baseline.
- The space between two blocks is the larger of the two, not the sum.
- `measure` gives the least and most width of each table cell in one pass, before layout.
- A column takes its widest cell where room allows, else at least its longest word.
- Else words are cut, since a page cannot scroll sideways.
- Letters are Sans and Mono (`lisp/type.lisp`). Without a font, the console's letters stand in at one size.
- Ares keeps what was read of the page shown and of the twenty earlier pages. It lays each out again for the
  current width.
- The place in an Ares page is a number of pixels, so a new layout shows only near the same part.
- The Tab link stays picked after a new layout.

### Ares: fetches and windows

- Ares follows a redirect itself and resolves addresses as RFC 3986 says.
- `sendable` removes tabs and ends of lines from an address, and writes spaces and non-ASCII letters as `%`
  bytes.
- Ctrl-Left goes back, as Alt-Left. Ctrl-Right is the plain right arrow, which Ares ignores. Ctrl-Up and
  Ctrl-Down move the page.
- The welcome page of Ares (`*welcome*`) names Alt-Left or Ctrl-Left, and Alt-Right.
- A window fetches in its drawing thread. While a page comes, keys wait, and the bottom row says so first.
- A window keeps twenty pages as shown, so Back fetches nothing. Nothing outlasts a window.
- Limits: a page of more than four megabytes, more than ten redirects, and elements deeper than two hundred.
- Ares sends `ClaraOS` and its version to every server, as the system's fetch does.

### Sara, a small language model

- Sara is an application in `lisp/sara.lisp`, package CLARA.SARA, after Settings in the launcher's list.
- Its window shows a model that learns names, its progress and the names that it makes up.
- It follows the chapter "Building a MicroGPT in Common Lisp" of Mark Watson's *Loving Common Lisp*, after
  Karpathy's microGPT.
- Not taken: a Parker package, and functions with no window.
- Four headings, a row for each report and for each batch of names, and a status row.
- Space pauses and resumes, Enter makes five names now, Ctrl-Q closes.
- The loss shown is a recent loss: the previous value, with the last name's loss for a twentieth.
- Rows are drawn in cells, as in Settings, and only when their text changes.
- Closing the window ends the model. Nothing writes a model to a file. A saved world comes back without the
  window.

### The model of Sara

- The model and every number are the chapter's. The code is written for this system.
- One layer, sixteen numbers to a character, four heads, sixteen places: 4192 numbers.
- Initial numbers lie about 0.08 from zero.
- A character and its place are added and normalized. Then attention, a matrix four times the width, a cut
  below zero, and one back.
- Adam's rule uses a rate of 0.01 that falls linearly to zero, and 0.85, 0.99 and 1e-8.
- Names are made at temperature 0.5.
- Values of a sum are kept with the last one first (`*made*`), and GRADE goes back through them.
- A value has six slots: number, slope, the one or two source values, and the factor for each.
- The loss is the log of the summed values less the margin of the right character over the largest. This does
  not fail on a tiny share.
- Every number is a single float. Nothing is raised to a power.
- Chance comes through `*chance*`, RANDOM unless a test sets it.
- The application has its own random state, made as `(make-random-state t)` makes one.
- The model asks `*between*` between two characters whether to go on, so the window answers a key quickly.

### The names of Sara

- `lisp/names.txt` is makemore's `names.txt`, unchanged: 32,033 names of 2 to 15 letters a to z, 228,145
  bytes.
- Source: `https://github.com/karpathy/makemore` at `988aa59e4d8fefa526d06f3b453ad116258398d4`.
- Its SHA-256 is `0a30b5557f192f32ab962680889aac5f6fda0f4cecf40a6d0b5694f58ea8cc4d`.
- It is MIT, notice in `lisp/LICENSE.names` in the repository. It is replaced by hand.
- The build copies it to the system's directory as it copies `lisp/roots.pem`. READ-NAMES reads it from the
  start volume.
- A model keeps only the names that it will learn, in random order, and their total count.

### Violet, the IRC client

- Violet, the IRC client, has one window for one server.
- A row lists the conversations, and Ctrl-N and Ctrl-P go through them.
- A thread reads the connection. The window's thread draws and takes the keys.
- The reader gives each line to the window's thread through a list with a lock.
- Violet uses TLS by default, at port 6697.
- Plain IRC is only for the servers of `clara.violet:*plain*`, and that list is empty.
- A line that is not UTF-8 shows as Latin-1, because `read-link` binds `clara.net:*latin-1*` to T.
- `/account NAME` sets `clara.violet:*account*`, NIL at first. Then `/connect` asks for the password of the
  account and signs in with SASL PLAIN.
- Violet sends `CAP REQ :sasl` before `NICK` and `USER`. After a NAK, a 904 to 908, or a 001 first, Violet
  goes on without the sign-in.
- `/connect -p` asks for the password of the server. `PASS` is the first line that Violet sends, before
  `CAP REQ`.
- A password row shows one `*` for each typed character. The characters go into a fixed string of 300
  characters (`client-hidden`).
- Violet sends a password only through TLS. `/connect` refuses a host of `*plain*` with an account or with
  `-p`.
- Escape at a password row gives up the whole `/connect`, both questions (`give-up-connect`). Violet keeps the
  link that it has.
- `give-up-connect` overwrites the hidden string and the passwords typed for this `/connect`, and says
  `you gave up the /connect: Violet does not connect to HOST`.
- After Violet sends a password, `wipe` fills each string that held it with spaces.
- `send` binds `clara.net:*secret*` to its `secret` argument, so TLS and `clara.net` write zeros over their
  copies of a password.
- `clara.violet:*answers*` names the CTCP requests that Violet answers, `("PING" "VERSION")` at first. TIME is
  the third request that Violet knows.
- Violet answers TIME with the local date and time, year first and seconds last.
- A machine that does not know the time does not answer TIME.
- Violet answers one CTCP request each second at most, with a NOTICE to the sender. A request to a channel
  also goes back to the sender.
- A CTCP in a NOTICE is an answer and gets no answer. A CTCP request opens no conversation.
- The entry line has a cursor (`client-cursor`). Left, Right, Home and End move it.
- In the entry line, the code 127 is Delete, as in the text of Emma. Backspace is the code 8.
- `render` draws the cursor as a block, with the colours the other way round. A long line shows the part
  around the cursor.
- A trial of Violet against a real IRC network needs Julio's word.

### The Console and Settings

- The Console window asks `clara.unsafe:console-noted` each 100 ms.
- The window is a terminal with no input. It has the rows, Page Up, the wheel and the highlight of a terminal.
- Settings takes other sizes. Its band has a `+`, and its window shows the lines that its size has room for.

### Emoji, the pictures

- Emoji, the seventh application, is `lisp/emoji.lisp`, package CLARA.EMOJI, which exports nothing.
- `lisp/system.lisp` installs it after `lisp/terminal.lisp` has run, so it comes after Console and before
  Parker in the launcher list. The "System" category is now Jaid, Settings, Console, Emoji, Parker.
- The window shows the pictures that stand by themselves in a grid, ten wide. `(codes)` has 1,188 pictures,
  from `clara.draw::*emoji*`'s 1,424 less the 205 text-default emoji (issue #254), the 26 regional letters
  and the 5 skin tones. None of those three groups is a picture of its own.
- The arrows move the pick by a picture or by a row, and stay within the list. Enter or a click copies the
  pick, as the status row says, and the row then shows its code. Ctrl-V types the copy in any window, as
  the copy of Jaid does.
- There is no table of names and no search. The issue asks for neither, so the window shows only a picture
  and its code.

## Tests and CI

The tests are boots of real kernels under QEMU, host tests under SBCL, the sanitizers and the ANSI test suite.
`make test` runs the host tests of lisp/host/tests.lisp and the sessions of tools/boottest.sh, and `make ansi`
runs the suite. The CI workflows are in .github/workflows.

### Tests are boots

- `make test` runs lisp/host/tests.lisp under SBCL first.
- `make test` boots both architectures headless and reads the serial log.
- The boot test types over the serial port. The answer must match tools/session.txt to the byte.
- The first session of each `make test` machine saves its world. The second boot answers tools/resumed.txt.
- tools/language.txt is a third transcript, typed at a kernel after tools/format.txt.
  SBCL answers it in the host tests.
- A line `^A text` in a boot session is typed where a form reads a line (tools/boottest.sh).
- A window question in a boot session is answered with `^T`.
- tools/boottest.sh types a session line with two leading spaces only after a typed line.
  After a kernel line, it is the kernel's.
- tools/boottest.sh and the host tests replace the digits between braces before a `>` with `{...}`.
- tools/objects.txt checks that addresses differ and stay. tools/resumed.txt checks at a kernel that they are
  addresses.
- tools/session.txt types the keys of a line into a REPL window: a click, Ctrl-K, Ctrl-Y, a drag, Ctrl-X and a
  paste of 2,000 digits.
- That block presses no Enter in the window, so the history and the later checks of it stay as they are.
- `shows` and `lit` of the session compare all 16 pixel rows of a cell, so they fail on the cell with the
  cursor.
- `row-is` skips the three lowest pixel rows of each cell, where the cursor is drawn. `bar-in` finds the
  cursor.
- An entry that moves the pointer moves it back where it found it, because the entries after it move it by
  steps.
- A Ctrl-C into a form of the REPL at the serial port waits until the form runs (`^W ^spinning now`), and
  leaves the debugger with a typed line.
- tools/resumed.txt presses Ctrl-C in `(calm)`, its own function, which binds `clara.repl:*debugger*` to
  NIL. So the rows stay as they were.
- tools/session.txt types `0` into the window `Debugger: faulty` after the cursor stands behind `0] `,
  because the debugger clears typed-ahead input.
- A line typed into any window goes into the history that tools/resumed.txt and tools/upgrade.txt check. So
  the session takes that `0` out again.
- tools/session.txt launches "Faulty" again and types `0` into `Debugger: Faulty`. Then the thread ends with
  its error, the window goes, and the REPL has the focus.
- tools/network.txt looks for the plain bytes of a text with the mark after the send, with TLS and without.
  `still-holds` names the places that hold a word, and `card-pages` gives those places.
- `card-pages` waits until `card-hushed` is empty and `connection-out-held` is 0. Its places are the memory of
  the connection, each page of the card and, with TLS, the two pages of the session.
- The TLS entry also checks that the first 40 bytes of the record are zeros, because the record holds no
  plain bytes for the search to find.
- The boot does not look at the freed page of `say` and `write-text`, nor at the pieces of `write-secure`.
  The entry has no address for them, and the host test of a secret searches all the memory.
- tools/session.txt keeps one Ctrl-C entry for the debugger, `(spin)`, which shows the restarts CONTINUE and
  ABORT.
- tools/resumed.txt has the entries of RETURN and RESTART-FRAME, and a Ctrl-C into a loop for each kind of
  safe point with CONTINUE. Each loop gives a result that the entry knows.
- Its long sum, `(long-product)` of `(1- (ash 1 2800000))`, offers CONTINUE too (issue #742). Two more
  entries, `(long-print)` and `(long-read)`, print and read a long integer and offer CONTINUE as well
  (issue #753).
- Those Ctrl-C entries send `^C` on the serial port, because the windows of the resumed boot take the keys
  that QEMU sends.
- An entry that needs only a saved world goes into tools/resumed.txt, because the first boot of a machine
  has 300 s, or 450 s on x86_64 (`TIMEOUT=` in the Makefile), and CI is slower than the Mac.
- tools/stress.txt tests CONTINUE through a handler of KEYBOARD-INTERRUPT, because a debugger under a
  collection at every safe point is too slow for a boot.
- Its first form sets `clara.repl:*record*` and `clara.terminal::*keeper*` to NIL. A write to
  /home/defined.lisp or to /home/history.txt under a collection at every safe point is too slow for a
  boot. Without it, the line `(+ 40 2)` that the keyboard types there goes into /home/history.txt at
  Enter (issue #167), and that one write took 107 s.
- It defines `quick-stress-sum` (code for the processor) before `(cl::%collect-every 1)`. One form runs it,
  the handler makes a list of 5 lists, and the answer is `(T 5)`. It ran the machine's `stress-sum` as well
  until issue #750: one form in place of two makes the boot shorter, and the evaluator's half of the boot
  stresses the machine. Its reader, compiler and evaluator forms are texts in a variable, set before the
  collection is on; one typed form reads and evaluates them with `read-from-string` and `eval`, so the
  console reads few keys under the collection, whose time follows the heap, which grew (issue #750).
- A session function made with `*translate*` NIL is translated before the end of tools/session.txt, or
  `translate-all` in tools/resumed.txt answers more than 0.
- The entries of tools/resumed.txt come after its `translate-all`, and they translate their functions of the
  machine at their end.
- tools/session.txt types Ctrl-C into long sums, then `(plusp (cl::%collect))` frees their garbage.
- The reason: the x86_64 boots share one disk of 34 MiB, and a longer saved world leaves the upgrade boot no
  room.
- `echoed` in tools/boottest.sh reads the whole log with `grep -cxF` into /dev/null, and not with `grep -q`.
- The reason: where SIGPIPE is ignored, as on a CI runner, the writer of a pipe that its reader left says
  `printf: I/O error`.
- The readers of `check_session` read the whole log too. A pipe whose writer sends one small output in one
  write keeps its `head -1`.
- `stop_qemu` in tools/boottest.sh sends SIGTERM and looks every 0.1 s, for 5 s at most, whether QEMU is still
  there.
- Then it sends SIGKILL and says so. The reason: a QEMU whose main loop is stuck never handles SIGTERM.
- A boot that ends this way fails as before. The harness does not try the boot again.

### The host stand-in

- lisp/host/clara.lisp stands in for the substrate under SBCL, with SBCL threads and Gray streams.
- The host tests check that boot.lisp exports only Common Lisp names, and that each substrate name has a
  stand-in.
- The host's THREAD-ALIVE-P (lisp/host/clara.lisp) says that a thread is alive when MAKE-THREAD listed it and
  did not start it yet.
- Under SBCL, lisp/host/clara.lisp stands in for INVOKE-DEBUGGER, and `CLARA::*CALLS*` holds made-up calls.
- `clara::*places*` and the `clara::host-call-...` functions stand in for the variables of the calls.
- The host's MAKE-THREAD calls `clara::%thread-start` too, and the host has `clara::%own-thread`.
- The tests of the applications that fail set `clara.repl::*window-debugger*` to NIL. Else a thread waits
  in a debugger window.
- Under `sbcl --script`, `*DEBUG-IO*` is SBCL's own stream of standard input and standard error.
  So the host tests bind it.
- Under SBCL the machine is lisp/host/vm.lisp, which reports code that needs more stack than it claims.

### Host tests against SBCL and other references

- The host tests compare the output of lisp/arm64.lisp and lisp/x86-64.lisp with LLVM's assembler, byte for
  byte.
- The host tests read lisp/clos.lisp form by form into a package of its own, beside the SBCL object system.
- tools/objects.txt gets three answers: this file under SBCL, SBCL itself, and a kernel under `make test`.
- The host tests read the functions on sequences out of lisp/boot.lisp into a package of other symbols.
  They hold them against SBCL with calls that chance makes.
- The host tests compare the text of a float with SBCL's text of its power of ten (`any-float-with-a-power`).
- The host tests hold the model of Sara against a plain second model, which must give the same loss for a
  name.
- tools/fontcheck.c compares the system's font files with what FreeType reads.

### Host tests of made-up machines

- Under SBCL a checker reads written volumes without the file system, also after a stop at each write request.
- Under SBCL the tests check every pixel of drawings on a made-up machine.
- Under SBCL the tests compute every pixel of the screen from the windows.
  They compare the whole screen after each step.
- A random walk of 200 steps minimizes, restores and resizes windows.
- A walk of 1,400 random keys in Emma, with the seed 13, holds the editor against a second editor of the tests
  (`ref`).
- The walk picks a Ctrl arrow by the step number, so it draws the same random numbers as without it.
- Each threshold of the walk is half of the least count of the seeds 1 to 30 or less, at 1,400 steps. A
  comment above the checks, and `tools/host/emma-walk.lisp`, say how to set them again after a change to the
  keys of the walk. The walk is `emma-key-walk`, a function of the seed and the step count.
- One planted error for each counter makes its kind of step do nothing, and its check fails.
- `hinted` counts the steps with a hint (`+hint+`), not each step with a fourth of a tint. The fourth is also
  `+highlight+` and `+places+`, so a walk without hints could not fail the old count.
- `colored` must be above 3000, because a walk with no parenthesis, string or comment typed still gives 1616.
- Tab has five of its hundred steps, so each seed from 1 to 30 lays out at least seven lines (issue #733).
  Before, Tab had two, and the seed 16 laid out none, so it failed `(> *laid-out* 0)` (issue #721).
- `editor-tints` is the reference of Emma's colours: the hint by SBCL's reader, the other places by SBCL's
  SEARCH.
- `history-writes` counts the calls of `add-to-file` and `write-counted` while typed lines go into
  /home/history.txt.
- So a test tells a line added at the end from a write of the whole file. The texts alone do not tell them.
- A terminal with random sizes is compared with one that always had the last size.
- Under SBCL, tests make up a network behind a made-up card, with ARP, DHCP, DNS and a TCP file server.
- The made-up network checks every frame, and loses, spoils or reorders packets on request.
- The host tests give the other side of a connection 3 s of patience (`clara.net:*patience*`).
- The long fetch in records of 100 bytes has 10 s, because a busy computer can keep the made-up network quiet
  for 3 s.
- The DHCP check of a network with no answer counts questions, not the time. It sets `*patience*` to 10000,
  and the thread "the third question" sets it to 0 once the network heard three.
- The check sets `*patience*` and does not bind it, because the thread that ends it does not see a binding of
  the test thread. `unwind-protect` joins that thread and puts the old value back.
- A check that counts what a thread of the machine sends before a patience ends must not count on the time.
  With a delay of 0.1 s in each question, a patience of 250 ms heard only 2 questions.
- The made-up network translates IPv6 to IPv4 and back, with corrected checksums.
  Router, neighbour and ICMPv6 messages are native.
- On the made-up IRC server with TLS, a write with `clara.net:*secret*` leaves its plain bytes nowhere in the
  memory of the machine.
- Under SBCL a made-up sound card keeps every number. Tests compare every frame with fractions.
- Under SBCL the USB drivers run against made-up controllers of each kind, plus a made-up hub and disk.
- A test acts between the read of an xHCI port and the write after it: `(xhc-after-read xhc)` holds
  `(port . function)`.
- The USB tests fail on foreign memory, a command out of order, an off port, a wrong route, a repeated toggle,
  or two devices at one address.

### How host tests wait

- One look asks for a thread once. The thread of the check before may be there for the first question and gone
  for a second.
- `said-by-all` takes the text that a check expects.
  After its function returns, it waits while what was said is a beginning of that text.
- A text that has gone wrong is known at once, and one that stops short after five seconds.
- `check-said` hands the expected text to the check and to the wait, so that it is written once.
- What the threads write goes to a stream that can be read while they write, under a lock (`said-stream`).
- The checks of the hubs and the sticks wait for their text.
- The check of the sound card waits for its thread to end.

### Devices in the boots

- Boots use disks from tools/mkdisk.py, and the host FAT repair program must find nothing to repair.
- Each `make test` machine draws a picture, reads it back, and draws it again from its saved world.
- The boots take a window by its box and by its edge with QEMU's mouse.
- On a real kernel, QEMU's network and tools/serve.py on the host serve a signed release to fetch.
- QEMU writes the sound of each `make test` machine to a file. tools/heard.py describes it.
- Three `make test` machines have the UTM devices.
- Two more machines have a hub, a keyboard behind it, and disks that are plugged and pulled.

### The disks of the sessions

- tools/mkdisk.py accepts `--size` for FAT12, FAT16 and FAT32 volumes.
- For FAT12 and FAT16, mkdisk.py doubles the cluster size until the FAT type can count the clusters.
- A FAT12 volume has 4,084 clusters at most, so 48 MiB has clusters of 16 KiB.
- The tool rejects a size that makes clusters larger than 64 KiB.
- The first two AArch64 sessions use 48 MiB disks in the Makefile, as the network boot does.
- A USB disk of the tests and the disks without `--size` keep their sizes.
- tools/volumes.txt names the system volume, which is 46 MiB.
- tools/mkdisk.py `--label NAME` puts a label of 1 to 11 characters, from a space to a tilde, where `NO NAME`
  was in the first sector.
- A disk without `--label` is byte for byte as before. The root directory gets no entry for the label.
- The boot `aarch64-volumes` gets `build/work-labelled.img`, labelled `WORK`, so it reads a label at its
  start.
  The boot `manual` keeps `work.img` with no label.

### The other systems of the boots

- `build/system-other` and `build/system-broken` are the systems of `OTHERS` in the Makefile. The boots
  upgrade to them, start them beside the first, and try them.
- The rule of their kernels is a static pattern rule over `OTHERS`, so its targets and their objects are
  named, not intermediate.
- The reason: GNU make 3.81 with `-j` loops without end on a chain of pattern rules. It loops when it removed
  their files at the end of the last run.
- Make keeps such files and makes again one that is gone.
- So the two kernels of each other system and their objects, eight files, stay in `build/` after a run.

### The memory boot

- The boot `x86_64-memory` types tools/memory.txt, which checks that a full heap does not stay long.
- Before it measures `*short*`, the session stops the bar's clock. At the end of that entry
  `clara.windows:*clock*` is NIL.
- The reason: at the turn of a minute the bar draws a digit that it did not draw before. The font keeps that
  glyph at the end of a long heap.
- The session sets `*clock*` to a function that counts its calls, and waits until the clock's thread called it
  two times.
- After the second call, the redraw of the first call is complete, so the bar has no clock. One thread makes
  all the calls.

### Self-tests at every boot

- Every self-test text is compiled and run at every boot, and must give the evaluator's answer.
- The kernel's self-test reads where READ-FROM-STRING stops, a text read twice with a cons, and the same text
  read as written.
- The self-test also reads the clause types with a full stack.
- The test of a full stack is asked in the text that fills the stack already.
  A second such text costs some 3,700 collections in the boot that collects at every safe point.
- `integer_selftest` (kernel/lisp/lisp.c) checks 470 pairs of up to 1,536 bits against rules such as
  `(a + b) - b` is `a`.
- `rational_selftest` (kernel/lisp/lisp.c) checks 405 pairs, 225 at fifteen edges, and collects as it goes.

### Time limits of the boots

- The first boot of each AArch64 machine has 300 s.
- The first boot of x86_64 has 450 s, and so has the boot `x86_64-objects`.
- The boot that collects at every safe point is two boots, each in a CI job of its own.
- Each half has 3,000 s. Its 50 minutes go into the 60 minutes of the `boots` job, with the first boot, the
  build and the other steps.
- With the sanitizers, each half has 1,400 s multiplied by three, 4,200 s.
- The reason: 3,000 s times three is 150 minutes, and the sanitizer job has 90 minutes.
- With the 900 s of the first session, a sanitizer job has 85 minutes of boots in its 90 minutes.
- A sanitized boot that hangs takes seventy minutes to say so. It ends with its own report, and not as
  `cancel`.
- More time is the choice, over a smaller world for the evaluator.

### The boot that collects at every safe point

- The first half collects at each safe point of the evaluator.
- The second half collects at each safe point of compiled code and processor code, and then types the session.
- The file `\clara\stress` selects the half with its first words, `the evaluator` or `compiled code`.
- tools/boottest.sh writes the words into the disk image (`STRESS=`, tools/mkdisk.py `--stress`).
- Other words select the two halves in one boot, so a disk from an older session does the full boot.
- The first half collects at every call of the evaluator's self-test, through the heap that lisp/boot.lisp
  leaves.
- The cost of the boot is the collections times the heap that lisp/boot.lisp leaves.
- The calls and the heap grow with the language, with every definition in lisp/boot.lisp.
- The numbers in the line that the kernel writes are collections, not milliseconds.
- The limit is Julio's to choose.
- One way out is new parts of the language in a file that loads after the compiler, as lisp/format.lisp and
  lisp/loop.lisp do.
- Not built: parts of the language that load after the compiler, and lighter texts.
- A limit of collections for each text also removes a check.

### The undefined-behaviour sanitizer in the kernels

- `make test SANITIZE=undefined` builds both kernels with all checks of clang's `-fsanitize=undefined`.
  It runs the boots of `make test`.
- The handlers are in kernel/sanitize/undefined.c, one for each check. Each panics with the place and the
  fault.
- An example is `panic: undefined behaviour at kernel/main.c:25:54: 2147483647 + 1 is not a value of 'int'`.
- The first report stops the kernel (`-fno-sanitize-recover`).
- tools/boottest.sh ends a boot at a line that begins with `panic:`.
- The kernel is built with `-fno-wrapv`. Clang 20 and later wraps signed overflow on the kernel targets, and
  Ubuntu's clang 21 does not.
- A sanitized kernel is never released. kernel/sanitize/ is not a source directory of the Makefile, so the
  kernel name differs.
- The build links again when the kind changes, and a kernel of the wrong kind in build/esp stops the build.
- Objects of each kind go to their own directories.
- Every boot gets three times its time under the sanitizer (`PATIENCE`, tools/boottest.sh).

### The address sanitizer on the host

- `make sanitize` runs on the host the C that needs no machine: sums, ciphers, signatures, byte functions,
  console printing, the Lisp runtime.
- The kernel cannot run the address sanitizer, since the compiler has no kernel form of it for either target.
- tools/host/machine.c gives some sixty kernel functions: page frames, heap addresses, one thread at a time,
  a timer thread, the console on standard output.
- tools/host/machine.c answers as a machine with no screen, ports, PCI bus or power button.
- A free page frame is filled with a byte and poisoned. A heap frame is reachable only at its heap address.
- tools/host/world.c does what `new_world` does up to the code for the processor, which the host cannot run.
- world.c includes lisp.c whole, plus one function, so the order of `new_world` is written twice.
- Not seen there: a write from one heap object into the next, code for the processor, the image, drivers,
  pmm.c, vm.c, thread.c, the handoff.

### The CI workflows

- .github/workflows/sanitizers.yml runs both sanitizers on every pull request and push to main, on its own
  runners.
- sanitizers.yml runs the boots in the five parts of CI.
- The sanitizer jobs leave out the SBCL tests and the release layout.
- No sanitizer job is a required check of the ruleset on main.
- The sanitizer job has ninety minutes (`timeout-minutes` in sanitizers.yml).
- The limit of the sanitizer job is a decision for Julio. Julio changes sanitizers.yml.
- tools/ci-install.sh runs `apt-get update` and `apt-get install`. On a failure it waits twenty seconds,
  three tries in all.
- The six install steps of the four workflows call tools/ci-install.sh.
- After the third failure for an unknown package, tools/ci-install.sh writes an error annotation and prints
  `apt-cache policy`.

### The ANSI test suite

- `make ansi` runs Paul Dietz's ANSI test suite, 21,953 tests in 24 chapters.
- A workflow runs the suite on every pull request and on main.
- The suite is not part of `make test`.
- The suite is fetched, not kept. The Makefile names its commit.
- The Lisp under test is the host build of tools/host/machine.c without sanitizers, with tools/host/ansi.c as
  its last file.
- tools/host/ansi.c loads what `new_world` loads up to LOOP, without processor code, and then the file system.
  It reads and evaluates each record as a typed form.
- SBCL splits each file into forms and gives the list of tests. A test that ClaraOS never defines does not
  pass.
- Each chapter has its own process.
- A crash or hang costs only that chapter's process. The next process gets again the forms that ran no test.
- A test has one of seven results. For a condition the summary keeps what ClaraOS said.
- Only a test that passed in main's last good run and fails now fails the job. Main's artifact is the
  reference.
- A run on main is compared with nothing. The job is not a required check.
- The 22 decided tests fail: FORMAT.F and FORMATTER.F (eight), LOOP.1.40 to .43, OPEN.OUTPUT.30, OPEN.IO.30,
  EXP.ERROR.8 to .11, EXPT.ERROR.8 to .11.
- A time limit of a test in CI is Julio's to change.

### The harness of the ANSI suite

- tools/ansi/rt.lisp stands in for RT, the test package and the loader. tools/ansi/run.py does the loader's
  work.
- All else is the suite's own text.
- Nothing of Common Lisp is defined for the suite outside lisp/, and nothing in the tool makes a test pass.
- The suite's HANDLER-CASE and HANDLER-BIND are not given, because ClaraOS shadows no names.
- A form has twenty seconds, `*limit*` in tools/ansi/rt.lisp. Then a thread interrupts it.
- `same` in tools/ansi/rt.lisp is the suite's own EQUALP-WITH-CASE.
- `same` compares two arrays of another shape by their dimensions and their elements, as the suite's RT does.
- `same` compares two pathnames with EQUAL, the rule of the suite's own `equalp-with-case`.
- The suite marks the tests that expect a vector of element type NIL to be a string with
  `:nil-vectors-are-strings`.
- After a full heap the kernel refuses whatever is long until it collects again.
- The kernel's collector does not change for the suite. When it collects after a full heap is a decision of
  its own.

### The disk of the ANSI suite

- `make ansi` makes a FAT image of `sandbox/` with tools/mkdisk.py.
- The machine reads the image into page frames, and writes never reach the image.
- Reason: chapters run in parallel processes, and each must begin with the same volume.
- tools/ansi/disk.lisp stands in for the driver only (CLARA.DISK). The file system is the system's own.
- tools/ansi/rt.lisp binds `*DEFAULT-PATHNAME-DEFAULTS*` to `/sandbox/`.
- Four tests of streams need a directory that the files chapter makes.
- The form `LEFT` (tools/ansi/run.py) makes `scratch/` for the chapter `streams`, before the files of the
  chapter.

### Second runs and owed tests

- tools/ansi/rt.lisp runs each test when the suite defines it, so that a failure cannot stop a chapter.
  RT itself defines all tests first.
- `run` keeps a test that failed with an UNDEFINED-FUNCTION in `*again*`.
- `(again)` is the last record of each chapter. It runs those tests again and says "later" for each that
  passes.
- tools/ansi/run.py counts "later" as a pass, and the summary lists the tests.
- A test gets no second run for other failures. Reason: a second run makes OPEN.IO.30 pass from the file of
  its first run.
- The one exception is a flaky draw (`flaky-draw-p` in rt.lisp): ENCODE-UNIVERSAL-TIME.1 draws a day and a
  time zone before 1900 began in Greenwich about once in seventy runs, which the language refuses. `attempt`
  draws that test again, three draws at most, so a sound run does not fail the job (issue #748). The check is
  the exact words of the error, so only that draw is drawn again.
- When the process of the harness starts again, the runner gives the owed tests to the new process.
  The runner also gives it the tests of the earlier chapters.
- The new process reads the record of each owed test again and keeps the test.
- The harness records which tests wait, and knows nothing of Common Lisp for this.
- A second run that ends the program keeps its first result, and the summary names that test.

### `make run` and an older build

- tools/run.sh does not give a machine a build that is older than its system.
- The reason: a machine that upgraded over the network is ahead of the clone.
  The older build would replace the newer system.
- `OLDER=1` gives the older build all the same.
- tools/run.sh asks whether a file of the build is newer than the upgrade disk with `find -print -quit`.
  `find` stops at the first file, and no pipe has a reader that leaves early.

### The cost of a session

- tools/session-cost.py keeps a session for the figure of a day when it is `kept`: three of its lines that day
  worked in the repository, and a tenth of them did.
- The reason: a long session on another project that only looked at the repository counted in full.
- `PRICES` in tools/session-cost.py gives `claude-fable-5-1` a price of 0.25 for the cache reads.

## The website and the documents

The website has the manual, the milestones page and the published release. site/build.py builds the manual,
and .github/workflows/site.yml builds the release with each deployment. The rules of writing hold for the
manual, README, the community files and DESIGN.md.

### The manual

- site/build.py builds the manual, site/manual.html. `make test` types its prompt sessions at a kernel.
- The build compares the lists of definitions in the manual with the kernel tables in both directions.
  It stops on a difference.
- The build holds every form line of a `<pre>` block to 84 characters (`check_lines`, issue #747), because
  a box shows that much. A form line is one you type: the prompt `&gt; ` or a two-space continuation. A line
  that the kernel or a tool prints is not checked, because you cannot break it.
- A manual line ends with the answer in `<kbd class="answer">` (site/build.py), so `make test` asks the
  question.
- The manual launches a lesson of Sara and closes it with Ctrl-Q through `clara.windows:key-typed`.
  `join-thread` is in the same `let`.
- The model goes into its variable by `setq` after an empty `defvar`.
  Reason: a typed `defvar` goes into /home/defined.lisp and runs again in a new world.

### The release on the site

- The release is the system of main's newest commit.
- .github/workflows/site.yml builds the release with each deployment, because Pages replaces the whole site.
- There is one release, the newest, and no history.
- The secret key belongs to the deploy environment, which takes main only. A pull request cannot read it.
- `make release` lays out and signs. `make test` runs `make release-test` with a key that it makes.
- `make release` refuses a key whose public half is not in the source. It checks its layout before upload.
- A wrong or missing secret fails the job and keeps the site.

### How the documents are written

- The manual has one voice, from one rewrite.
- The manual follows the rule "Writing": 25 words in a sentence at most, no semicolon, no contraction.
- The community files keep their facts.
- A title names the change.
- A section of DESIGN.md that has the old name of an entry keeps its name.
- A change rewrites the system's messages in the area that it touches.
- The reason: a rewrite of all messages in one version would change each session and each transcript at one
  time.
- The three large documents are shortened first. Then the part that stays is rewritten.
