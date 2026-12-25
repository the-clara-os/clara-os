# Rules: The substrate

This file has the rules for work on this part of ClaraOS: the C kernel: the UEFI handoff, the build, physical and virtual memory, exceptions, interrupts, timers, the clock of the machine, threads and locks in C, power, panics.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The substrate" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- C11 freestanding with `-Werror`; no libc; never `long` (LLP64 targets).
- Architecture-specific code only under kernel/arch/<arch>/. Everything else
  must compile for both targets.
- Hardware and firmware table layouts follow the specification; cite it when
  a number is not obvious.
- Every observable change prints something on serial; tools/boottest.sh
  greps the serial log for the kernel's last line. A line of the boot
  report stays under 100 characters, the width of the screen under QEMU.
- `kprintf` and `panic` are checked by the compiler like printf: 64-bit
  values are `%llu` and `%llx`, pointers are `%p` with a `void *`. A
  field is as wide as the format says, whatever the width (issue #243):
  `console_selftest` in tools/host/machine.c holds eighteen fields to
  what they have to print, under the sanitizers (`make sanitize`), and
  a new directive gets a row there.
- Substrate code checks itself during boot (`pmm_selftest`) and panics when
  a check fails, so `make test` covers it. A check that needs a temporary
  change to the sources (a forced fault, an exhaustive loop) is run once and
  taken out again. Look at what `make` says before trusting such a run: a
  build that fails leaves the previous kernel in build/esp, and the boot
  test then passes on a kernel that does not have the change.
- A physical address is a `uint64_t`; `phys_ptr()` makes a pointer of one,
  which works because RAM is mapped at its own address (kernel/vm.c).
- `vm_unmap` frees each table that has no entries after it removes a
  page (`drop_tables`, issue #536). It does not free the root. A
  pointer to an entry of a table is good only while the caller has the
  lock. A page that the kernel maps and then unmaps costs no page
  frame. `vm_selftest` counts the free frames before and after, and a
  caller can do the same. Before 0.0.289 each table stayed: one frame
  for each 2 MiB that the kernel mapped one time. Those frames lay
  between the frames of the heap, and they cut the free memory into
  pieces.
- A fault is reported by the kernel itself, on serial and on the screen:
  read build/boot-<arch>.log. The report gives the place as an offset into
  the kernel image, and
  `/opt/homebrew/opt/llvm/bin/llvm-symbolizer --relative-address --obj=build/esp/EFI/BOOT/BOOTAA64.EFI 0x3c20`
  names the function that offset is in (no line number).
- `fault_selftest` (kernel/fault.c) provokes the accesses the address space
  must refuse, at every boot, through the probes in entry.S. A new kind of
  protection gets a case there. To read the report of a fault that is not
  survived, force one with a temporary change and run
  `MARKER='^exception[^s]\|^panic' TIMEOUT=20 tools/boottest.sh <arch>`.
  The marker is a grep pattern; a plain `xception` also matches the boot
  report's own "exceptions:" line and stops the boot before the fault.
- An interrupt handler runs with interrupts off and must not allocate page
  frames, map memory, print, take a lock or wait, apart from reporting
  what should never happen. The allocator, the page tables and the console
  each have a lock, and a lock is something only a thread can wait for.
- Threads (kernel/thread.c). Data that two threads can reach sits behind
  a `struct lock`. Never hold one across `thread_sleep`, `thread_wait`,
  `thread_join` or `thread_safe_point`: it is a panic. A thread that has
  to wait for something else than a tick or a lock puts itself on record
  with what it waits for and calls `thread_wait`; whoever has it, a
  thread or an interrupt handler, calls `thread_wake`, which says no more
  than "look again", so the waiter looks, in a loop. The page
  tables' lock is taken before the allocator's, never after, and the
  console takes no other. The scheduler's own state is touched with
  interrupts off, as in `int on = arch_interrupts_off(); ...; if (on)
  arch_interrupts_on();`, which is enough only because there is one
  processor. A new kind of wait that a thread may sit in while the world
  is stopped ends with `thread_safe_point()`, like `thread_sleep`.
- `thread_selftest` runs at every boot. After a change to the scheduler,
  break it on purpose and see that the self-test notices: ROADMAP.md lists
  the ways that were tried, under the slow test mode. One of them got
  through the first version of the self-test, which is how it was found
  that the test never woke a sleeper while the world was stopped.
- A device's interrupt is a message (kernel/interrupt.c): the device
  writes a number to an address. `interrupt_message` hands one out, and
  `arch_message` in each arch/<arch>/interrupt.c says which address and
  number: the local APIC on x86_64, a GICv2m frame or the ITS on AArch64.
  Each of the four boots of `make test` takes one of those ways, so a
  change there is tried on all four: `NO_HVF=1 tools/boottest.sh aarch64
  -machine gic-version=3` is the ITS on the Mac, where the plain boot has
  the frame. Lisp gets the three as `clara.unsafe:message-interrupt`.
- The time of day is what the firmware's clock said in the handoff
  (kernel/boot.c, `read_clock`) and the ticks since (kernel/timer.c):
  `get-universal-time`, whose answer is in `either` of the self-test,
  since a firmware need not have a clock.
- RAM keeps what it holds when a machine is started again, and the
  firmware starts in it. OVMF of EDK2's release of November 2025, which
  is Ubuntu 26.04's and so CI's, takes the page frame at 0x812000 for a
  map of the memory when two words there are of the right shape, and
  stood still for good when they were the Lisp heap's.
  kernel/arch/x86_64/arch.c names the frame (`arch_kept_frame`), and
  kernel/pmm.c takes it out of use and clears it where the firmware's
  map hands it over: the boot report then has a line `page frames: the
  one at ... is kept out of use`, and a machine with another firmware has
  no such line. Whatever is put low in memory by hand, a table, a
  buffer at an address of the kernel's own choosing, is looked for
  there first when a machine does not come back. Two things that found
  it: QEMU writes words into a machine's memory at every reset
  (`-device loader,addr=0x812000,data=0x20000017a5d0,data-len=8`, and a
  second one for 0x812008 with 0x268), which shows a firmware's fault
  without a system; and `pmemsave 0 0x20000000 "file"` in QEMU's monitor
  saves the memory of a machine that stands still, the name in quotes.
- Assembly lives in kernel/arch/<arch>/entry.S and nowhere else. On x86_64
  it follows the Microsoft calling convention, like the C around it:
  arguments in rcx and rdx, 32 bytes of home space above the return
  address. What the files of one architecture share is in its arch.h.
- `struct frame` (arch.h) is what entry.S saves, and it is also what a
  thread is while it waits. Shared code never looks inside one: it copies
  `arch_frame_size` bytes, and `arch_frame_init` fills in a new thread's.
  A register added to the frame is switched with the rest; a register
  left out of it is shared by all threads.
- lisp/*.lisp is copied to the system's directory on the ESP,
  \clara\<the system's name> (upgrades, below), and the handoff
  (kernel/boot.c) reads every file there but the kernels and the manifest
  into a `struct boot_file`, and of \clara itself the image when there is
  one and the file `stress`. Unless the world is an image's, the
  kernel loads boot.lisp itself and panics when that fails, with the file
  and the line. Any other file is loaded by `(load "name.lisp")`, from
  boot.lisp or from the prompt.
- GET-INTERNAL-RUN-TIME since 0.0.227 (issue #585): `thread_tick`
  (kernel/thread.c) counts each tick for the thread it finds running,
  and `thread_run_ticks()` gives the running thread's count. The host
  program counts the same way in tools/host/machine.c: a change to one
  goes to the other. The seven functions of the environment since
  0.0.226 (issue #584) are primitives in kernel/lisp/builtin.c.
- SLEEP and `clara:wait-event` take a ratio or a float since 0.0.224
  (issue #409): `ticks_of` (kernel/lisp/thread.c) rounds any real
  number up to a tick. A text that times one asks for a range, never
  for a count of ticks: a collection between two readings of the clock
  adds ticks in a stress boot.
- Lisp threads (kernel/lisp/thread.c). One of them at a time has the
  runtime, and nothing in kernel/lisp/ takes a lock: between two safe
  points a thread is alone in the heap. The evaluator's variables in
  eval.c are the running thread's; whatever is added there is put away
  and brought back in `lisp_evaluator_out` and `lisp_evaluator_in`, and
  reached in `reach` if it holds an object. `g_cleaning` is one of them:
  while it is not zero the thread is in the cleanup of an UNWIND-PROTECT,
  and its safe points neither stop nor interrupt it (`may_stop`), so that
  `with-lock-held` always gives its lock back. A function in C that has to
  wait does it through `wait()` in thread.c, which gives the runtime up:
  it puts the thread in the queue of what it waits for, waits, takes
  itself out, and calls `lisp_safe_point()`, returning at once when that
  says 0: the thread was told to stop, or Ctrl-C was typed. All of it in
  a loop, because a wake says only "look again". A function in C that
  goes through as much memory as its caller says, a sum, a copy, a fill,
  does it in pieces and comes to a safe point between two of them when
  `lisp_attention` is set (`between` in unsafe.c; issue #89): without
  that, no other thread runs for as long as it takes, which a sound card
  that plays by the clock makes heard. Such a function holds no object
  across the pieces, and returns when the safe point says 0, with what
  it had done so far done. What an interrupt
  handler touches, an event's count and queue, is changed with
  interrupts off; everything else needs nothing, the runtime being the
  thread's. An object that holds an address of the kernel's (a thread, a
  lock, an event) keeps it in a word that the collector takes for a
  fixnum: only addresses that are multiples of eight.
