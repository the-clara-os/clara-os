# Rules: The substrate

This part of ClaraOS is the C kernel. It has the UEFI handoff, the build, physical and virtual memory,
exceptions, interrupts and timers. It also has the clock of the machine, threads and locks in C, power and
panics.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The substrate" of `DESIGN.md` has the decisions.

## C, the build and the boot report

- **C11 freestanding with `-Werror`.** There is no libc. Never use `long`, because the targets are LLP64.
- **Architecture code only under `kernel/arch/<arch>/`.** All other code must compile for both targets.
- **Follow the specification for hardware and firmware tables.** Cite it when a number is not obvious.
- **Each observable change prints something on serial.** `tools/boottest.sh` greps the serial log for the
  last line of the kernel. A line of the boot report stays under 100 characters, the width of the screen
  under QEMU.
- **`kprintf` and `panic` are checked by the compiler like printf.** 64-bit values are `%llu` and `%llx`.
  Pointers are `%p`
  with a `void *`. A field is as wide as the format says, whatever the width (issue #243).
  `console_selftest` in `tools/host/machine.c` holds eighteen fields to what they must print, under the
  sanitizers (`make sanitize`). A new directive gets a row there.
- **Substrate code checks itself during boot (`pmm_selftest`).** It panics when a check fails, so
  `make test` covers it.
- **Run a check that needs a temporary change to the sources once, then take the change out.** Examples are
  a forced fault and an exhaustive loop. Read what `make` says before you trust such a run. A failed build
  leaves the previous kernel in `build/esp`, and the boot test then passes on a kernel without the change.
- **A new `arch_*` function needs a stub in `tools/host/machine.c`, or `make sanitize` does not link.**
  `make sanitize` builds the shared kernel C as a host program, and does not link `kernel/arch/`.
  `arch_processor` broke the link until a stub for it went into `tools/host/machine.c` (issue #617).
- **Under HVF, the AArch64 MIDR part reads 0.** On this Apple M4 Mac, `(machine-version)` under HVF
  (`-cpu host`) answers "Apple part 0x0": the maker reads correctly, 0x61 for Apple, but the part field
  gives 0. A table of Apple parts would help only on bare metal or where QEMU passes the true MIDR
  (issue #617).

## Memory

- **A physical address is a `uint64_t`.** `phys_ptr()` makes a pointer of one. This works because RAM is
  mapped at its own address (`kernel/vm.c`).
- **`vm_unmap` frees each table that has no entries after it removes a page (`drop_tables`, issue #536).**
  It does not free the root. A page that the kernel maps and then unmaps costs no page frame.
  `vm_selftest` counts the free frames before and after, and a caller can do the same. Before 0.0.289 each
  table stayed: one frame for each 2 MiB that the kernel mapped one time. Those frames lay between the
  frames of the heap and cut the free memory into pieces.
- **A pointer to a table entry is good only while you hold the lock.**

## Faults

- **The kernel reports a fault on serial and on the screen.** Read `build/boot-<arch>.log`. The report
  gives the place as an offset into the kernel image. This command
  names the function of that offset (no line number):
  `/opt/homebrew/opt/llvm/bin/llvm-symbolizer --relative-address --obj=build/esp/EFI/BOOT/BOOTAA64.EFI 0x3c20`
- **A new kind of protection gets a case in `fault_selftest`.** `fault_selftest` (`kernel/fault.c`)
  provokes, at each boot, the accesses that the address space must refuse. It uses the probes in
  `entry.S`.
- **Read the report of a fatal fault.** Force the fault with a temporary change, and run
  `MARKER='^exception[^s]\|^panic' TIMEOUT=20 tools/boottest.sh <arch>`. The marker is a grep pattern. Do
  not use a plain `xception`: it also matches the "exceptions:" line of the boot report and stops the boot
  before the fault.

## Interrupts

- **An interrupt handler does almost nothing.** It runs with interrupts off. It must not allocate page
  frames, map memory, print, take a lock or wait. The one exception is a report of what should never
  happen. The allocator, the page tables and the console each have a lock, and only a thread can wait for
  a lock.
- **A device interrupt is a message (`kernel/interrupt.c`).** The device writes a number to an address.
  `interrupt_message` hands one out. `arch_message` in each `arch/<arch>/interrupt.c` says which address and
  number: the local APIC on x86_64, and a GICv2m frame or the ITS on AArch64. Lisp gets the three as
  `clara.unsafe:message-interrupt`.
- **Try a change to messages on all four boots.** Each of the four boots of `make test` takes one of those
  ways. On the Mac the plain boot has the frame, and this command has the ITS:
  `NO_HVF=1 tools/boottest.sh aarch64 -machine gic-version=3`

## Threads and locks in C (`kernel/thread.c`)

- **Data that two threads can reach sits behind a `struct lock`.** Never hold a lock across `thread_sleep`,
  `thread_wait`, `thread_join` or `thread_safe_point`: it is a panic.
- **Wait in a loop.** A thread can wait for something other than a tick or a lock. It then puts itself on
  record with what it waits for, and calls `thread_wait`. The thread or interrupt handler that has the
  thing calls `thread_wake`. A wake says no more than "look again", so the waiter looks again, in a loop.
- **Lock order.** Take the lock of the page tables before the lock of the allocator, never after. The
  console takes no other lock.
- **Touch the state of the scheduler with interrupts off.** Write
  `int on = arch_interrupts_off(); ...; if (on) arch_interrupts_on();`. This is enough only because there
  is one processor.
- **A new kind of wait that a thread can sit in while the world is stopped ends with
  `thread_safe_point()`.** `thread_sleep` does the same.
- **After a change to the scheduler, break it on purpose and see that `thread_selftest` notices.**
  `thread_selftest` runs at each boot. `ROADMAP.md` lists the ways that were tried, under the slow test
  mode. One got through the first self-test, which never woke a sleeper while the world was stopped.

## Time

- **The time of day is the firmware clock plus the ticks.** The handoff reads the firmware clock
  (`kernel/boot.c`, `read_clock`). The ticks since then come from `kernel/timer.c`. The answer of
  `get-universal-time` is in `either` of the self-test, because a firmware need not have a clock.
- **GET-INTERNAL-RUN-TIME counts ticks per thread (since 0.0.227, issue #585).** `thread_tick`
  (`kernel/thread.c`) counts each tick for the thread that it finds running. `thread_run_ticks()` gives the
  count of the running thread. The host program counts the same way in `tools/host/machine.c`. A change to
  one goes to the other.
- **The seven functions of the environment are primitives in `kernel/lisp/builtin.c` (since 0.0.226, issue
  #584).**
- **SLEEP and `clara:wait-event` take a ratio or a float (since 0.0.224, issue #409).** `ticks_of`
  (`kernel/lisp/thread.c`) rounds each real number up to a tick.
- **A text that times SLEEP or `clara:wait-event` asks for a range, never for a count of ticks.** A
  collection between two readings of the clock adds ticks in the GC stress boot.

## Memory that survives a restart

- **RAM keeps its contents through a restart.** The firmware starts in it. OVMF of the EDK2 release of
  November 2025 is the one of Ubuntu 26.04, so CI has it. It takes the page frame at 0x812000 for a memory
  map when two words there have the right shape. It stood still for good when they were words of the Lisp
  heap.
- **The frame at 0x812000 is kept out of use.** `kernel/arch/x86_64/arch.c` names the frame
  (`arch_kept_frame`). `kernel/pmm.c` takes it out of use and clears it where the firmware map hands it
  over. The boot report then has a line "page frames: the one at ... is kept out of use". A machine with
  another firmware has no such line.
- **A machine does not come back: look low in memory first.** Look first at what you put low in memory by
  hand. This is a table, or a buffer at an address that the kernel chose.
- **Two QEMU tools find such faults.** QEMU can write words into the memory of a machine at each reset:
  `-device loader,addr=0x812000,data=0x20000017a5d0,data-len=8`, and a second one for 0x812008 with 0x268.
  This shows a firmware fault without a system. In the QEMU monitor, `pmemsave 0 0x20000000 "file"` saves
  the memory of a machine that stands still, with the name in quotes.

## Assembly and frames

- **Assembly lives only in `kernel/arch/<arch>/entry.S`.** On x86_64 it follows the Microsoft calling
  convention, like the C around it. Arguments go in rcx and rdx, with 32 bytes of home space above the
  return address. What the files of one architecture share is in its `arch.h`.
- **Shared code never looks inside a `struct frame`.** `struct frame` (`arch.h`) is what `entry.S` saves.
  It is also what a thread is while it waits. Shared code copies `arch_frame_size` bytes, and
  `arch_frame_init` fills in the frame of a new thread.
- **Registers in the frame and out of it.** A register that you add to the frame is switched with the
  rest. A register left out of it is shared by all threads.

## The handoff of the Lisp files (`kernel/boot.c`)

- **`lisp/*.lisp` goes to the directory of the system on the ESP.** That directory is
  \clara\<the system's name> (see the rule "Upgrades" in `world.md`). The handoff reads each file there
  but the kernels and the manifest into a `struct boot_file`. Of \clara itself it reads the image, when
  there is one, and the file `stress`.
- **The kernel loads `boot.lisp` itself.** It does this unless the world comes from an image. When the
  load fails, it panics with the file and the line. `(load "name.lisp")` loads any other file, from
  `boot.lisp` or from the prompt.

## Lisp threads (`kernel/lisp/thread.c`)

- **One Lisp thread at a time has the runtime.** Nothing in `kernel/lisp/` takes a lock. Between two safe
  points a thread is alone in the heap.
- **The variables of the evaluator in `eval.c` belong to the running thread.** Each variable that you add
  there is put away in `lisp_evaluator_out` and brought back in `lisp_evaluator_in`. It is reached in `reach` if
  it holds an object.
- **`g_cleaning` keeps an UNWIND-PROTECT cleanup going.** While it is not zero, the thread is in the
  cleanup of an UNWIND-PROTECT. Its safe points do not stop or interrupt it (`may_stop`). So
  `with-lock-held` always gives its lock back.
- **A C function waits through `wait()` in `thread.c`.** `wait()` gives the runtime up. It puts the thread
  in the queue of what it waits for, waits, and takes itself out. Then it calls `lisp_safe_point()`, and
  returns at once when that gives 0: the thread was told to stop, or Ctrl-C was typed. All of it runs in a
  loop, because a wake says only "look again".
- **A long C function works in pieces (issue #89).** Examples: a sum, a copy or a fill of a size
  that the caller gives. Between two pieces it comes to a safe point when `lisp_attention` is set
  (`between` in `unsafe.c`). Without that, no other thread runs for as long as it takes. A sound card that
  plays by the clock makes this heard.
- **Such a function holds no object across the pieces.** It returns when the safe point gives 0, with
  what it did so far done.
- **Change what an interrupt handler touches with interrupts off.** This is the count and the queue of an
  event. All else needs nothing, because the runtime belongs to the thread.
- **Kernel addresses in objects are multiples of eight.** Some objects hold a kernel address: a thread, a
  lock, an event. Such an object keeps it in a word that the collector takes for a fixnum.
