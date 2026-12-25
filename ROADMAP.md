# Roadmap

Each milestone is sized for one working session. A milestone is done when
`make test` passes on both architectures and this file says so. The shape
(DESIGN.md: a C substrate under a Lisp world, booting into a window manager)
was decided on 2026-11-11 and the milestones below follow from it.

Every finished piece of work, a milestone or an infrastructure item, bumps
the patch version (`CLARA_VERSION` in kernel/kernel.h), and its entry here
records the version it shipped as.

Substrate:

- [x] **M0 boot** (2026-11-11, version 0.0.1). Kernel as the UEFI application on both
  architectures; ExitBootServices with the memory-map retry; memory map,
  ACPI RSDP and GOP framebuffer captured; serial output (COM1, PL011);
  `kprintf`; QEMU run and headless test scripts; GPT/FAT32 image for UTM.
- [x] **M1 console** (2026-11-12, version 0.0.2). Spleen 8x16 bitmap font, converted from
  BDF by tools/bdf2c.py; a text console on the framebuffer (kernel/fbcon.c)
  that mirrors the serial port, with wrapping, tabs, three colours and
  scrolling that repaints only the cells that changed; `panic()`; any GOP
  pixel layout, through colour masks; `kprintf` arguments checked by the
  compiler; `make test` saves a screenshot of each architecture.
- [x] **M2 physical memory** (2026-11-12, version 0.0.3). A page-frame
  allocator built from the EFI map (kernel/pmm.c): one bit per 4 KiB frame,
  runs of adjacent frames on request, a self-test on every boot. `kmain`
  starts on a stack inside the kernel image; the memory-map snapshot is as
  large as the firmware says it must be; the handoff has its own file,
  kernel/boot.c. Every file in the ESP's `\clara` directory is read through
  the UEFI file protocol before ExitBootServices, lisp/boot.lisp being the
  first, for M6. Boot-services memory is counted but not reclaimed: that
  moved to M4, because the processor was still running on what the
  firmware had left in it.
- [x] **M3 virtual memory** (2026-11-12, version 0.0.4). The kernel's own
  page tables on both architectures, in 4 KiB pages: the walk in
  kernel/vm.c, the entry formats and the switch in
  kernel/arch/<arch>/mmu.c. RAM is mapped at its own address, and so are
  the screen and the device registers in use, each by name. The first
  megabyte is never mapped, and 64 TiB starting at 64 TiB are reserved for
  the Lisp heap. The kernel image is mapped section by section from its own
  PE headers: code cannot be written, data cannot be run. A guard page lies
  under the boot stack. The firmware's tables are out of use. The image was
  to be mapped high and is not: DESIGN.md, "The address space", says why.
- [x] **M4 exceptions and interrupts** (2026-11-13, version 0.0.6). The
  kernel's own exception vectors on both architectures, in place before
  anything else: a GDT, a TSS and an IDT on x86_64, a vector table at EL1
  on AArch64 (kernel/arch/<arch>/exception.c, entered through entry.S). A
  fault the kernel cannot survive is reported on the serial port and on
  the screen: what happened, in words, where in the kernel image, and
  every register. A stack overflow is reported like any other fault: on
  x86_64 a double fault has a stack of its own, and on AArch64 the kernel
  proper runs on SP_EL0 and every handler on SP_EL1. With the vectors and
  the page tables its own, the kernel takes boot-services memory into the
  page-frame allocator, overwriting it first, and no RAM can be run except
  the kernel image. Every boot provokes nine faults on purpose and checks
  how each one is reported (kernel/fault.c). The ACPI tables are read
  (kernel/acpi.c): the MADT for the local APIC and the I/O APICs on
  x86_64 and for the GIC on AArch64, version 2 or 3, and the GTDT for the
  timer's interrupt. A timer interrupts a hundred times a second on both,
  the local APIC's on x86_64, measured against the 8254, and the generic
  timer on AArch64 (kernel/arch/<arch>/interrupt.c, kernel/timer.c).
- [x] **M5 threads** (2026-11-14, version 0.0.7). Threads that take turns
  on the one processor (kernel/thread.c). A thread that is not running is
  the registers the exception entry saved for it, and a switch exchanges
  them for another thread's on the way out of an interrupt, so M4's entry
  code is all the switching code there is; a thread that has to wait
  raises an exception of its own to get there. A queue of the threads that
  are ready, a turn that lasts one tick, and an idle thread for when none
  can run. Sleep is counted in ticks, and the tick wakes the sleepers.
  Every thread has 64 KiB of stack over a guard page, and a fault report
  names the thread it happened in. Locks that queue their waiters: the
  page-frame allocator, the page tables and the console have one each.
  Stop-the-world for the collector: safe points, and a call that returns
  once every other thread is at one. Every boot sends three threads
  through all of it and stops the world under them.

The Lisp runtime, in the substrate:

- [x] **M6a objects and reader** (2026-11-14, version 0.0.8). The first
  part of the Lisp runtime, in kernel/lisp/. A Lisp value is a tagged
  64-bit word: a fixnum of 63 bits, a character, or the address of an
  object in the heap, with a tag of their own for conses and for symbols.
  Every object begins with a header word, so the heap can be walked from
  end to end; it lies in the region reserved for it, begins with NIL, and
  grows a page frame at a time (heap.c). Symbols live in packages, each
  with its internal and its external symbols: KEYWORD, COMMON-LISP and
  COMMON-LISP-USER are there from the start (symbol.c). A string holds
  Unicode code points, and text outside the heap is UTF-8. The reader
  (read.c) takes Common Lisp's syntax for lists, symbols with their
  packages and escapes, integers, strings, characters, vectors, quotes and
  comments, and refuses what this Lisp has no objects for yet, floats and
  ratios among them. The printer (print.c) writes what the reader reads
  back as the same object. The serial port is read as well as written:
  the kernel ends its boot by reading the forms typed there and printing
  each one back, until Ctrl-D. Every boot reads and prints some hundred
  texts, has some seventy refused, and walks the heap; `make test` types a
  session at each machine and compares the answers (tools/session.txt).
- [x] **M6b evaluator** (2026-11-14, version 0.0.9). The interpreter, in
  kernel/lisp/eval.c: it walks the forms as the reader made them. Thirty
  special forms, Common Lisp's own and the ones that define (`defun`,
  `defmacro`, `defvar` and their kin); lambda lists with optional, rest,
  keyword and auxiliary parameters, and in macros with lists that take an
  argument apart; closures over environments that live in the heap;
  special variables, bound in the symbol and put back on the way out;
  multiple values; `block`, `tagbody` and `catch`, with every non-local
  exit made by returning, never by jumping; macros, expanded once at each
  place, and backquote, which the reader now reads. An error says what
  went wrong, in words, and comes back to the prompt. An integer that
  leaves 63 bits is an error, not a wrong number. Some hundred functions
  in C (builtin.c), and the rest of the language in Lisp: lisp/boot.lisp,
  loaded from the ESP at startup, brings `cond`, `dolist`, `setf`,
  `defstruct`, `defpackage`, the list functions and their like. The Lisp
  world has a thread of its own with a megabyte of stack, and the
  evaluator stops a function that calls itself without end a few thousand
  calls deep. What it holds it keeps on a stack of its own, where M6c's
  collector will find it. Every boot evaluates two hundred texts and
  checks the answers, and the serial port evaluates what is typed.
- [x] **M6c collector and conditions** (2026-11-15, version 0.0.10). The
  collector, in kernel/lisp/heap.c: it marks every object that can be
  reached from what the substrate and the evaluator hold, exactly those,
  and sweeps the heap from end to end, with every other thread stopped.
  What it frees becomes free blocks, which the next objects go into; the
  heap ends where its last object does, and the page frames past that go
  back to the kernel. It runs at the evaluator's safe points, when enough
  has been made since the last time, and never inside an allocation. Freed
  memory is filled with a value that faults when it is followed, and what
  was used after it was freed is refused by the collector and by the
  allocator. An error is a condition now, an object with a type:
  `handler-case` takes the conditions that a clause names the type of,
  `unwind-protect` cleans up on every way out, `error`, `signal` and `warn`
  signal them, `define-condition` makes new types, and the substrate's own
  errors have Common Lisp's types where a program would tell them apart. A
  computation that fills the heap is stopped with an error, and Ctrl-C on
  the serial port stops one that does not end; the prompt comes back after
  either. A thread that comes to a safe point with a lock in its hands is
  a panic. Every boot puts the collector through 70000 objects and
  evaluates some 260 texts, and `make test` boots once more with a
  collection at every safe point of the evaluator.
- [x] **M7 Lisp in the driver's seat** (2026-11-15, version 0.0.11). Lisp
  threads over substrate threads (kernel/lisp/thread.c): each has the
  evaluator's stacks to itself and its own bindings of the special
  variables, one of them at a time has the runtime, and a turn ends at a
  safe point once a tick has gone by. Locks, events, `join-thread`,
  `destroy-thread` and `sleep`, under the names of Bordeaux Threads, in the
  package CLARA; a thread or an interrupt handler can end another thread's
  wait (`thread_wait`, `thread_wake`). The package CLARA.UNSAFE
  (unsafe.c): memory by its address, the I/O ports, page frames for a
  driver, and an interrupt as an event that a thread waits for, the timer's
  and the serial port's so far. Streams, in lisp/boot.lisp: the printer
  makes strings, and a stream is where they go. The console is Lisp
  (lisp/console.lisp): it sends to the UART through ports on one machine
  and memory on the other, draws the font on the framebuffer, and puts the
  lines together that are typed; the listener is Lisp too
  (lisp/listener.lisp). The substrate's console keeps the boot report and
  the kernel's last words, and the two hand the screen to each other.
  `read-from-string`, `#+` and `#-`. The same files load under SBCL, where
  lisp/host/ stands in for the machine, and `make test` begins with some
  five hundred checks of them there before it boots.

Devices and storage:

- [x] **M8 PCIe and virtio** (2026-11-16, version 0.0.12). The PCI bus, in
  Lisp (lisp/pci.lisp): the configuration space is where the ACPI MCFG
  table says, and every device on the first bus and behind its bridges is
  found and listed. A device's registers are mapped where they are, by a
  function of CLARA.UNSAFE. Devices interrupt by message (MSI-X) and never
  by a line: the substrate hands a driver an event, an address and a
  number (kernel/interrupt.c), from whichever of three controllers the
  machine has, the local APIC on x86_64, a GICv2m frame or the GIC's
  interrupt translation service on AArch64, and the interrupts' handlers
  are a table. The virtio transport of version 1 (lisp/virtio.lisp): the
  opening moves, and queues of buffers that driver and device share. On
  it, the driver for virtio's input devices (lisp/input.lisp): a thread
  for each device, the keys of a US keyboard as characters, with Shift,
  Ctrl, Caps Lock and keys that repeat while they are held, and one
  pointer that mice and tablets move. The console reads the keyboard along
  with the serial port, and shows a cursor while it reads a line. Page
  frames can be asked for at an aligned address. `make test` types on the
  keyboard and moves the mouse through QEMU's monitor, on four machines
  that take messages in the three ways, and the host tests put a PCI bus
  and a virtio device of their own making in front of the drivers.
- [x] **M9 disk and files** (2026-11-17, version 0.0.13). The driver for
  virtio's block devices (lisp/disk.lisp): a disk is a row of sectors of
  512 bytes, read and written a request at a time, into and out of page
  frames, by a thread that waits for the device's interrupt. The FAT file
  system, as far as reading it (lisp/fat.lisp): its volumes are found on a
  disk that is one from end to end, in a table of partitions of the old
  kind and in a GUID partition table; its tables of 12, 16 and 32 bits;
  directories with their long names, which are UTF-16, and their short
  ones; a file by its name, a string with a slash before each part, in
  letters of either case. So the volume that the firmware boots from is
  the first whose files can be seen. The language has files
  (lisp/boot.lisp): `open` and `with-open-file` to read one a line at a
  time, `probe-file`, `directory` with `*` in its pattern, and `load`,
  which takes a file from the disk when the file system has it and from
  what the boot handoff read when not; a file system says that it is there
  with `clara:provide-files`. An error in a file that is loaded says the
  file and the line, also when something handles it. `sort`,
  `string-equal` and `string-lessp`; text in memory becomes a string in
  one call. The machines of `make test` boot from a virtio disk on both
  architectures and have a second, empty one that the session writes to
  and reads back; the host tests put disks and volumes of their own
  making, of every kind and layout, in front of the two drivers, and a
  disk there looks at how it is asked.
- [x] **M10 images** (2026-11-17, version 0.0.14). The FAT file system is
  written as well as read (lisp/fat.lisp): a file goes whole into clusters
  that are free, the table chains them in every copy that a volume keeps of
  it, and an entry in a directory names the file, by a short name or, where
  that will not do, by a long one with a short one to stand in for it. A
  file takes the place of another, a directory grows when it is full, and a
  file can be deleted. The language writes files (lisp/boot.lisp): `open`
  for output, with `:if-exists`; `with-open-file`, which makes the file when
  its body ends and not when it fails; and `delete-file`. The world is saved
  (`clara:save-image`, kernel/lisp/image.c): the heap as it is at one
  moment, with what the substrate holds of it, goes into
  `\clara\clara.image` on the boot volume, and a machine that finds that
  file as it starts takes it for its heap and loads no Lisp. The console,
  the drivers and the listener start afresh, in a world where everything
  that was defined is defined. Threads do not come back, a lock that was
  held is free, and a special variable has the value it had outside every
  binding. An image outlives its kernel: the functions in C are found again
  by their names. One that is not whole, that comes from the other
  architecture, or that this kernel cannot run is refused, with the reason,
  and the world is made from the files. `string-upcase` and its kin, and a
  function that takes any number of arguments takes more than 255. The
  machines of `make test` boot from disks of their own, which
  tools/mkdisk.py makes, one of each kind of FAT, and each boots a second
  time from what its first boot saved; the host's own checker of FAT volumes
  looks at every disk that a kernel has written to, and the host tests at
  every volume with a checker of their own, also after a disk that stopped
  at each request of a write in turn.

The world:

- [x] **M11 drawing** (2026-11-17, version 0.0.16). A rasterizer, in Lisp
  (lisp/draw.lisp). It draws on surfaces, rectangles of pixels in memory:
  the screen is one, and a program makes others, of page frames.
  Rectangles, filled and in outline; text, in the console's font; pictures
  of one bit to the pixel; and copies, from one surface to another or
  within one, where the two parts may lie over each other. All of it is cut
  to what the surface has, and to the part of it that drawing is kept to
  for the time being, so what lies outside is not drawn and is no error. A
  surface remembers what was drawn on it, as a few rectangles that are
  joined where two make one, and showing it copies those to the screen and
  nothing else: a picture is put together out of sight, and seen when it is
  whole. A colour becomes a pixel by the masks that the firmware gave for
  the screen. The pixels are written by the substrate, a rectangle to the
  call: CLARA.UNSAFE has a function that fills one and a function that
  copies one, and the one that draws a glyph can leave the pixels around
  the glyph as they are and pass over its right-hand end. A surface that
  came back with a saved world is refused, its pixels having stayed behind.
  The host tests look at every pixel of each operation, at every place on a
  surface and around it, against a rule of their own, and every machine of
  `make test` draws a picture, reads its screen back, and draws the picture
  again from the world that it saved. The picture on the website is that
  screen: it carries the version it shows, and the site is not built from
  one of another version. The manual lists what every package of the world
  exports, held against the files.
- [x] **M12 the window manager** (2026-11-18, version 0.0.17). Windows
  (lisp/windows.lisp): each is a surface that its program draws on, in a
  frame with its title, and they lie over one another on a desk. The
  screen is put together out of sight, the desk, the windows from the
  lowest up, the launcher's list and the pointer over them all, and only
  the rectangles that have changed are put together again and copied to
  it. The window on top has the focus: what is typed goes to it, a click
  brings a window to the top, its title is where it is taken hold of and
  moved, and the box at the end of the title closes it. The keyboard and
  the pointer reach the window manager as calls from their drivers, a
  character or a change at a time, and a window is told of its keys, of
  the buttons on its inside and of its close box by functions that it was
  opened with. A launcher along the top of the screen lists the
  applications that are defined and starts the one that is picked, in a
  thread of its own, whose windows are closed when it ends. The first
  application is the listener in a window (lisp/terminal.lisp): a
  terminal, which is a window with cells and a stream, and the console's
  own listener reading from it, a thread to the window and one world for
  them all. Ctrl-C in a window stops what that window computes: any
  thread can be interrupted the way the one at the serial port is
  (`clara:interrupt-thread`). The console lends the screen, goes on with
  the serial port, and has the screen back when the window manager stops.
  A world that is saved while the window manager runs boots straight into
  it. `lisp-implementation-type` and `lisp-implementation-version` say
  what the system is, which the launcher's bar shows. Found on the way and
  mended: values that left a loop by RETURN lost all but the first of
  them. The host tests hold every pixel of the screen against a rule of
  their own after everything that is done to it, and every machine of
  `make test` types into a window on QEMU's keyboard, moves, launches and
  closes with QEMU's mouse, saves the world there, and starts again in the
  window manager, whose screen is the picture on the website.
- [x] **M13 applications** (2026-11-18, version 0.0.18). A text editor
  (lisp/editor.lisp) and a file browser (lisp/files.lisp), the first two
  applications after the listener. Neither is part of the world that the
  kernel loads: each is a file on the boot volume that the launcher lists
  by a name, loads when it is first picked, in the thread that is to run
  it, and unloads again when asked, which stops it wherever it runs and
  deletes the packages that its file made; the next launch loads the file
  as it is by then. Any file can be installed that way, and an application
  is launched with arguments, which is how the browser opens a file in the
  editor. The editor keeps a text as its lines around the cursor's, reads
  and writes files whole through the language, moves by the arrows, Home,
  End and the page keys and by a click, cuts lines and puts them back, and
  evaluates its text as LOAD would, in a thread that Ctrl-C stops. The
  browser lists a directory, goes into directories and back, opens files
  and deletes them. Both draw a window of cells a row at a time, and only
  the rows that changed. What they stand on is new as well: the keys that
  type no character, the arrows and the function keys among them, reach
  whoever has the keyboard, as codes past the last that a character can
  have, and Alt with a key adds to its code; a window can keep what happens
  to it, keys, buttons and its close box, for its program to take in a
  thread of its own (`next-event`); a window can be given another title;
  Alt and Tab brings each window to the top in turn. The language has
  `destructuring-bind`, `delete-package`, `list-all-packages` and
  `char-code-limit`, and LOAD finds a file of `\clara` by its whole name
  on a machine that has no disk to read it from. The boot that has the
  collector run at every safe point does its work before the world is
  loaded, where a collection is short, when a file on its volume asks for
  it. The host tests hold every cell of both windows against a rule of
  their own, and the editor against a second editor that is written there
  the slow way, over 700 keys as they come; every machine of `make test`
  types a file into the editor on QEMU's keyboard, places the cursor with
  its mouse, saves, evaluates, opens that file from the browser, unloads
  the editor, installs an application from a file that it wrote, and ends
  its second boot with the editor and the browser on the screen, which is
  the picture on the website.

The compiler:

- [x] **M14a the compiler** (2026-11-18, version 0.0.19). A compiler,
  written in Lisp (lisp/compiler.lisp), and the machine that runs what it
  makes, in the substrate (kernel/lisp/vm.c). `compile` makes a function
  that the evaluator walks the forms of into one that the machine carries
  out instruction by instruction: every variable in a slot that is known
  by its number, no frame in the heap for a binding, a loop a jump. It
  means what it meant: the whole language is compiled, every special form,
  lambda lists with all their kinds of parameters, closures, special
  variables, several values, the non-local exits and the conditions, and
  compiled functions and the evaluator's call one another, with an exit, a
  THROW or a condition passing through both. A compiled function is three
  or four times as quick where it counts and calls, and can call itself
  twice as deep. `disassemble` lists its instructions, `compiled-function-p`
  and `function-lambda-expression` say what a function is, `time` how long
  a form took. A world that is saved keeps its compiled functions. Code is
  looked at before the machine is given it, and refused when it points
  where it should not. Every boot compiles the four hundred texts of the
  evaluator's self-test and holds what compiled code makes of them against
  what the evaluator made, and one boot of `make test` does it once more
  with a collection wherever compiled code comes to a safe point, up to
  two hundred times a text. Under SBCL the
  compiler runs on a second machine, written in Lisp, and SBCL itself says
  what a form means: some 180 forms that were written and four hundred
  that are made at random have to give the same compiled. Found on the way
  and mended: the editor made the thread that evaluates its text a step
  before the form that stops that thread when the editor is stopped, so an
  editor that was stopped while it drew left the forms running. The host
  test of it lost that race one run in three on CI, which is how main
  came to fail there after M13 was merged. And the pointer: its place was
  read in one step and written in another, by the thread of whichever
  device had moved it, so a mouse and a tablet that acted in the same
  instant could undo each other. A session of the boot test lets a button
  go on the one and moves the other at once, and one run on CI ended with
  the pointer where it had been. The place is read and written in one
  step now, and the host tests have two devices move the pointer two
  thousand times each at the same moment.
- [x] **M14b a compiled world** (2026-11-18, version 0.0.20). Whatever is
  typed or loaded is compiled before it runs. Once the compiler is there,
  `eval` and `load` hand it every form, so a `defun` gives a compiled
  function at the prompt, in a file and in the editor, and so does a
  `lambda` wherever it stands. A machine that starts from the files has
  the compiler compile itself: lisp/boot.lisp and lisp/compiler.lisp are
  loaded once for the evaluator to walk, which is how the compiler first
  runs, and once more through the compiler, and after them the files of
  the world, which are never walked. That takes a quarter of a second,
  and some four where the machine is emulated. When it is done the heap is
  gone through, and a function that the evaluator would still have to
  walk is a panic. A world that is saved holds 929 functions and 36 macros
  of the machine's and none of the evaluator's, in 880 KiB where it took
  1450, and a machine that starts from one compiles nothing. Macros are
  compiled: a macro is a function of the form that calls it, it sees the
  variables where it was defined, and the macros of a MACROLET see those
  of the MACROLET around them. Then the machine was made quicker where the
  time went. The commonest functions in C, twenty from `car` to `svref`,
  have an instruction each, which does the work without a call and calls
  whatever the name has come to mean once the function is defined again;
  a safe point is a look at one word; and compiled code calls compiled
  code without going through the evaluator's door. Where the processor
  runs the code itself, `(fib 30)` took 100 ms and takes 80, five million
  additions 150 and 70, a million items pushed, reversed and mapped over
  530 and 120, and a small function is compiled in a tenth of a
  millisecond where it took seven. Every boot from the files compiles the
  texts of the self-test three times now: by the compiler that the
  evaluator walks, with a collection at the safe points of compiled code
  on one boot, and by the compiler that has compiled itself, with the
  answers that the evaluator gave each time. Found on the way and mended.
  The evaluator kept the clause that had last taken a condition and the
  place of the last GO where the collector looks, so the functions of
  every self-test since M6c stayed in the heap, 27 of them. And the boot
  test spoiled a saved world by looking for its eight letters at the start
  of a sector, which the kernel has among its own constants: this build
  put those at the start of a sector, a byte of the kernel was turned over
  in place of one of the world, and the boot that has to refuse the world
  resumed it. The tool looks at what follows the letters now. And under
  SBCL a thread that was stopped before it had begun to run, with nobody
  waiting for it, stayed on the list of threads for good. Closing a window
  stops its thread in just that way, and the runner of CI was slow enough,
  on the first run of this milestone, for one such thread not to have had
  a turn yet: the last check of the host tests, which wants every thread
  gone, failed there and nowhere else. Tried by itself it happened 2991
  times in 3000. The list lets go of a thread that SBCL no longer has.

Upgrades:

- [x] **M15a an upgrade in place** (2026-11-20, version 0.0.26). A newer
  ClaraOS came to a machine as another disk, and what was on the old one
  went with it: the files that were written there and the world that was
  saved. The upgrade is now done by the system that is running. A system
  is a directory on the disk, `/clara/<name>`, named by its version and
  eight digits of its build, with its Lisp files, its kernels and a
  manifest that lists them with their sums; the kernel reads the files of
  its own directory and no others, so a second system lies beside the
  first. `(clara.system:upgrade)` takes the system that another disk of
  the machine holds, the one that `make image` makes, attached as one
  more VirtIO drive: file by file, each held against the manifest, into a
  directory of its own, with everything else on the disk left as it is.
  Then the machine starts again and the newer system is tried: the
  firmware starts the old kernel, which starts the new one in place of
  itself, once. When the new system has come to its prompt it puts its
  kernels where the firmware looks and takes the old directory away; when
  it has not, the next start is the old system's, in the world it saved,
  and it says so. A machine can stop at any moment of all that and still
  start. Every start is counted on the disk by the handoff before it is
  known how it goes, and a saved world that did not come to its prompt is
  passed over at the next start, which is the key that was missing for a
  world that does not start. The same count says which volume the machine
  was started from, wherever its disk is on the bus. `make run-*` keeps
  its disk from one build to the next and hands the machine each newer
  build as a second disk to take at once, and the manual's way of putting
  a newer ClaraOS into UTM is this one. Directories can be made and taken
  away (`clara.fat:make-directory`). A world is started by the system
  that saved it and by no other, so what was defined at a prompt does not
  come across an upgrade yet: that is M15b and M15c.
- [x] **M15b work kept as text** (2026-11-20, version 0.0.27). What is
  defined at a prompt was in the heap and nowhere else, so it lasted as
  long as the world it was defined in, and a world that was saved is of no
  use to another system: after an upgrade it was gone. The work is now
  kept as text as well, which every system reads, in a directory that is
  the user's and that no upgrade touches: `/home`, on the disk that the
  machine starts from, which a system makes when it is not there.
  `/home/defined.lisp` is written by the listeners, the one on the serial
  port and the ones in windows: each form that defines something, as it
  was typed, comments and all, once it has been evaluated, with a form
  that defines a name again in the place of the earlier one, and the
  package that forms are read in said between them. `/home/init.lisp` is
  the user's to write. A world that is made from the files loads the two,
  a form at a time: a form that fails is said in the report and passed
  over, a file that does not come to an end is stopped after a minute,
  and after two starts in a row that did not come to a prompt nothing of
  it is loaded. So an upgrade ends in a world that has what was defined
  in the one before it, the functions, the macros, the structures, the
  packages and the variables as their forms give them, and so does a
  start that had to pass a saved world over. A world is saved on the disk
  that the machine started from, wherever names are looked up at the
  moment. The image stays what makes a machine start quickly.
- [x] **M15c a world made again** (2026-11-20, version 0.0.28). An upgrade
  ended in a world that had the definitions of the one before it, from
  the text, and nothing else of it; that world was not saved, so every
  later start made it again; and nothing said what was missing. Now the
  world that is leaving writes an account of itself for the system that
  is to take its place, as the machine is started again to try it: which
  functions and variables there are in the packages that are the user's,
  and of the variables the values that can be written as text. The system
  that comes makes its world from its own files, starts the window
  manager when it was running, loads the text of `/home`, gives the
  variables the values that they had come to, saves the world without
  anybody asking, and says what it found, by name: which variables have
  their values, which held something that is no text and are as their
  forms make them, and which names of the old world are not defined in
  the new one. `(clara.system:report)` says it again. A world also knows
  which text it has, so a start in a saved world loads what the two files
  have that the world has not: what was defined after the world was
  saved, on a machine that then stopped without saving, is there at the
  next start, with an image or without one. A saved world that does not
  come to its prompt is kept the first time and replaced the second, by
  the world that was made in its place. The language has `do-symbols`. No
  converter from one layout of the heap to another was needed: the old
  system writes text, and the new one reads it.
- [x] **M15d upgrades over the network** (2026-11-20, version 0.0.29). A
  newer ClaraOS is fetched, and not carried on a disk. ClaraOS has a
  network for that, as much of one as fetching takes: a driver for
  virtio's network card, and over it ARP, IPv4, UDP, DHCP, DNS, TCP and
  HTTP, each as far as a machine needs it that asks and does not serve
  (lisp/net.lisp). `(clara.net:fetch-text "http://...")` fetches a file,
  and the machine asks the network for its address the first time
  something wants one. A release is a system's directory on a web server
  with a signature of its manifest beside it; `(clara.system:upgrade :from
  "http://.../")` asks which system is the newest there, takes it when it
  is newer than the one that runs, holds the manifest against the
  signature with the key that the system has, and every file against the
  manifest, and from there on it is the upgrade of M15a: tried at the
  next start, and the old system there until the new one has come to its
  prompt. There is no TLS: what arrives is believed for its signature and
  not for the road it came by, and the kernel checks Ed25519 signatures,
  in C. `tools/release.py` makes a key, signs, and lays a release out.
  `make run-*` gives every machine a network card. Two things are not
  decided here and are empty: where ClaraOS is published, and the key
  that it is signed with, without which nothing is taken over the
  network.
- [x] **M15e shutting down** (2026-11-20, version 0.0.25). A machine that
  runs ClaraOS was stopped from outside, by leaving QEMU or with UTM's
  button, and that was the plug pulled: the system was not told, and what
  the world held that was not saved was gone. Shutting down is now
  something that the system does itself, and starting again with it. It is
  asked to at a prompt, `(clara.system:shut-down)` and
  `(clara.system:start-again)`; in the window manager, by `Shut Down` and
  `Restart` at the end of the launcher's list; or by the machine's power
  button, which is what a host presses when it wants a machine to stop,
  `system_powerdown` to QEMU and Request power down in UTM. It asks the
  windows whether their programs hold something that would be lost, and
  goes no further while one says so, an editor whose text is not saved for
  one: that window comes to the top, and whoever asked is told. Then it
  saves the world unless it was told not to, stops the window manager and
  with it the applications, has every disk put what it was given where it
  lasts, and turns the machine off or starts it again. The substrate does
  the last step by what ACPI's table of fixed hardware says of the machine:
  PSCI on AArch64, the sleep state S5 and the reset register on x86_64,
  with the two facts that only the DSDT has searched for in its bytes,
  since nothing here interprets them. The firmware's own service for it is
  not called, and DESIGN.md says why. The power button is looked at four
  times a second, by a thread. A machine that has no way of being turned
  off is told so in its boot report, and after a shutdown it is saved,
  stopped and left for the host. `make test` has two more boots for it,
  one for each kind of processor, which refuse to shut down over an
  editor's text, start again into the world that was saved on the way, and
  go by themselves when the power button is pressed. Starting again is how
  an upgrade ends, so M15a has that half of it to stand on.
- [x] **M15f HTTPS** (2026-11-20, version 0.0.30). What M15d fetched came
  over a road that anybody on it can read and change, which is no way to
  publish a system. An address that begins with `https://` is now fetched
  over a connection that is kept closed: TLS 1.3 (lisp/tls.lisp). The
  other side shows a certificate, and the machine holds it against the
  name that was asked for, against the day, and against the certificates
  that signed it, up to one that the system trusts: the authorities that
  sign for the web, Mozilla's list, a file of the system
  (lisp/roots.pem), to which `(clara.tls:trust ...)` adds. `(clara.net:fetch-text
  "https://claraos.org/")` fetches the website. A release is fetched by
  HTTPS and from no other kind of address; its signature stays under
  that. The arithmetic is in C, each piece held against the examples of
  its standard at every boot: SHA-256 and SHA-384, HMAC, AES-128 in
  Galois/Counter Mode, X25519, numbers of thousands of bits to a power,
  and signatures on the curves P-256 and P-384. Two things that such a
  connection needs came with it: the time of day, from the firmware's
  clock (`get-universal-time`), and numbers that nobody can guess, from
  virtio's device for them (lisp/random.lisp, `clara.random:below`).

Code for the processor:

- [x] **M16a code for the processor** (2026-11-18, version 0.0.21). The
  processor runs a compiled function itself, when it is asked to. What the
  compiler makes are instructions for a machine that the kernel plays, and
  lisp/native.lisp makes of those the instructions of AArch64 or of
  x86-64, the machine's one after the other. (This had stood under
  "Later" as code for the processor behind the compiler's first pass. It
  is behind the second, and DESIGN.md says why.) The processor does alone
  what a function spends its time on: its variables and constants, the
  stack, jumps, calls and returns, and the instructions for the commonest
  functions in C with the arguments that they usually get. Every other
  instruction is left to the machine of vm.c, which does that one
  instruction when it is called for it, so records, exits, cleanups,
  bindings and every error are written once for both ways of running a
  function. A call keeps on the value stack what the machine's call keeps
  there, and nothing that the collector has to find is in a register at a
  safe point, so the collector was not taught anything. One such function
  calls another without the kernel in between, by a routine in each
  entry.S, with the arguments left where they were pushed. The code is not
  in the heap, whose memory can be written and so cannot be run: it lies
  in a region of its own, mapped to be run and written only through the
  addresses that its page frames have as RAM, and the collector frees a
  piece of it when it frees the object that the heap has for it. It names
  no address of the kernel's: one register reaches a struct with the words
  that it reads and the functions that it calls, and the kernel tells the
  translator where each of them is. So a world that is saved holds its
  code, and the image has a new format: a world that 0.0.20 saved is
  refused once, and the machine starts from the files. The translation is
  written once, for a processor that lisp/native.lisp makes up, and
  lisp/arm64.lisp and lisp/x86-64.lisp each write that one's instructions
  for a real one; a machine loads its own. In this version nothing is
  translated unless somebody asks: `(clara.native:translate 'name)` for a
  function, `clara.native:*translate*` for whatever is compiled from then
  on. Every boot from the files has the texts of the self-test compiled,
  translated and run by the processor, on all three machines, with the
  evaluator's answers, and no code may be left when they are over; one
  boot has the collector run at the safe points of such code; a world is
  saved with translated functions in it and has to run them when it comes
  back; and what the two files write for each instruction is LLVM's
  assembler's, byte for byte, in the host tests. Where the processor runs
  the code itself, `(fib 32)` takes 210 ms on the machine and 30
  translated, five million additions 70 and 20, and a million items
  pushed, reversed and mapped over 100 either way, since the world's own
  functions are not translated yet.
- [x] **M16b a world for the processor** (2026-11-19, version 0.0.24).
  Translating is the rule and no longer asked for: whatever is compiled is
  translated before it is run, what is typed, what is loaded and the
  system itself, so that a machine which starts from the files, or from a
  world that was saved, runs on its processor through and through, as it
  has run on the kernel's machine since M14b. lisp/native.lisp and the
  processor's file are loaded right after the compiler has compiled
  itself, and then everything that is there is translated, the language,
  the compiler and the translator, by going through the heap for every
  function (`clara.native:translate-all`); the files of the world after
  that are translated a form at a time as they are compiled. It is checked
  like the last time: when the world is loaded, a compiled function that
  the processor does not run is a panic. The kernel's machine stays, for
  the instructions that the processor's code leaves to it, for what is
  compiled while `clara.native:*translate*` is NIL, and as the witness
  that the texts of the self-test are run on, twice, before the translator
  is loaded. Functions of the two kinds call each other, and
  `clara.native:translate` now reaches the functions that were made of a
  code before it was translated. Before all that, the code became shorter
  and quicker by what the last milestone had left. A value that would be
  pushed and taken off again stays where it is, a local variable, a
  constant or a register, until an instruction takes it as its argument. A
  comparison whose value is only wanted by the jump after it is one
  comparison and one jump of the processor's. The way to the machine is
  written once for a function, and an instruction that can fail calls it
  in three instructions where it had ten of its own. And a cons, a cell
  and a closure are made by a function in C that the code calls as it
  stands. Where the processor runs the code itself, `(fib 35)` takes 750
  ms on the machine and 70 translated, fifty million additions 610 and
  70, and a million items pushed, reversed and mapped over 60 and 50; the
  code of `fib` is 560 bytes on AArch64 where it was 732. Translating what
  is there takes 100 ms and the rest of the world 90 where compiling it
  took 60, and where x86-64 is emulated 2.1 s and 2.3 s where it was 0.7;
  the code of the world is 700 KiB, and a saved world 3.2 MiB where it was
  2.2. A world that 0.0.23 saved is refused once, since the code leans on
  three more functions of the kernel's, and the machine starts from the
  files. CASE compares symbols and integers with EQ, an instruction, where
  it called EQL and MEMBER, which the translator spent its time in.

The network:

- [x] **M17a the rest of a network** (2026-11-21, version 0.0.33). The
  network of M15d was as much of one as fetching a file takes, and what
  it left out showed as patience running out. A machine now hears what
  others say about its packets, and says such things itself (ICMP): one
  that is told that a machine cannot be reached has its error at once
  and not ten seconds later; it answers when it is asked whether it is
  there, and `(clara.net:ping "10.0.2.2")` asks another machine. The
  address that the network gave is kept: when half the time is over for
  which it was given, the machine asks the server whether it may keep
  it. Every name server that the network named is asked, the next one
  when one cannot say or says nothing, and by TCP when an answer came
  cut short; a name is asked for again when what was said of it no
  longer holds. And a connection sends more than a request. What is to
  be sent waits in memory of the connection's; as much of it is on its
  way as the other side has room for and as this side dares; a piece
  that is lost goes out again, at once when the other side says three
  times that it lacks it, and after a while that grows when it says
  nothing; a piece is as long as the other side says that it takes, and
  shorter when the way turns out to be narrower. The thread of the card
  looks after that, and after a connection that is over, until both
  sides have said that they are done. The numbers that a connection
  counts its bytes from, that an answer has to have and that a question
  is asked from are no longer worked out from the clock: they come from
  the device that makes numbers which nobody can guess.
- [x] **M17b a machine that listens** (2026-11-21, version 0.0.34). The
  machine takes connections, where it only opened them. `(clara.net:serve
  7 'shout)` has it take the ones that other machines open to its port 7,
  as many at once as it is told, and hand each to the function, in a
  thread of its own, as a stream: READ-LINE gives what the other side
  says, a line at a time, and what is written to the stream goes to the
  other side. When the function returns the connection is over, and an
  error that it ends in is kept for `(clara.net:serving)` to show.
  `(clara.net:connect "claraos.org" 80)` is the same stream for a
  connection that the machine opens, and `clara.net:with-connection`
  closes it. Nothing is taken at any port until somebody says so, and
  `clara.net:stop-serving` ends it. A machine reaches itself, at its own
  address and at 127.0.0.1, without a frame on the wire, which is how a
  function is tried before another machine is there. A world that is
  saved while it takes connections takes them again when it is started.
  Under QEMU, whose network lets nothing in, `FORWARD=8007:7 make
  run-aarch64` hands on what connects to a port of the computer. There is
  no web server: what is served this way is in the open, and the half of
  TLS that a server speaks is not written.
- [x] **M17c IPv6** (2026-11-21, version 0.0.35). Addresses of 128 bits
  beside the ones of 32. When something first wants the network, the
  machine makes itself an address that goes no further than its own
  network, out of its card's address, and asks the routers what the
  network is; from what a router answers it makes its address on that
  network, and knows the way out, which addresses are its neighbours',
  and who knows names. It finds a neighbour's card by asking the
  neighbours, answers when it is asked for its own, and says and hears
  over ICMPv6 what it does over ICMP. Above that nothing changed but the
  addresses: a ping, a connection, a port that takes connections, a
  question for a name and a file by HTTP or by HTTPS go over either
  kind, `http://[fec0::2]:8000/` is how such an address is written where
  a machine's name stands, and a certificate can be for one. A name is
  asked for the kinds of address that the machine has itself; the
  machine goes by IPv6 first when its own address is one of the
  Internet's and by IPv4 otherwise, and tries the next address when
  nothing takes the connection at the first. `(clara.net:addresses)`
  lists what the machine has, and `clara.net:*ipv6*`, set to NIL, keeps
  it from speaking IPv6 at all. On a network where no DHCP server answers
  and a router does, the machine gets by with IPv6 alone. An address of
  that kind is a list of eight numbers in the language, which has no
  number of 128 bits.

Fonts:

- [x] **M18a outline fonts** (2026-11-21, version 0.0.36). Letters as
  shapes, at any size, where there was one font of 8 by 16 pixels.
  lisp/type.lisp reads a font file of the kind that most are, TrueType:
  which glyph a character has, how far a glyph moves on, its outline of
  straight lines and curves, also where it is put together of other
  glyphs, and where the lines of a font lie. A glyph is drawn by bringing
  its outline to the size, cutting its curves into straight pieces, and
  working out for every pixel how much of it the shape covers, in whole
  numbers, the language having no others. That is the pixel's shade, and
  the pixel takes that much of the colour of the text, so an edge that
  slants or bends comes out smooth. Laying a colour over pixels by their
  shades is the one thing that the substrate was given for it
  (`clara.unsafe:blend-shades-32`), and `clara.draw:draw-shades` draws any
  such picture. `(clara.type:font "Sans" 24)` is a font;
  `clara.draw:draw-text` and `text-width` take one as their last argument,
  and are what they were without. Two families come with the system, Sans
  and Mono, each upright, bold, italic and bold italic: the Go fonts of
  Bigelow & Holmes, eight files of 1.3 MiB between them, under a BSD
  license like the console's Spleen. `:bold` and `:italic` pick the file,
  `:underline` and `:strike` draw a line, and a name that is no family's
  is the name of a file, so a font of the user's own is drawn in from the
  disk that it lies on. The system's own are among the files that the
  handoff reads into memory, like its Lisp (`clara.unsafe:system-file`),
  so they are there on a machine with no disk that is known. The picture
  of a glyph is made when its character is first drawn in a font, and
  kept; a font comes back with a world that was saved, and finds its file
  again. All of it is held against three things that this code did not
  make: areas that the host tests work out in fractions, for shapes and
  for every glyph of font files that they put together byte by byte; what
  FreeType reads of the eight files, to every point of every outline; and
  FreeType's own pictures, from which these differ by a shade in 255 on
  the average.
- [x] **M18b the window manager's letters** (2026-11-21, version 0.0.37).
  The bar along the top of the screen, the list of the applications and
  the titles of the windows are written in the font Sans, at 13 pixels, in
  the places and at the heights that they had. `clara.windows:*font*` says
  which font it is, or NIL for the console's letters; and those are what a
  machine has whose system came without the files, with a line that says
  so. What is inside a window is its program's to draw, and the listener,
  the editor and the file browser draw the console's letters in their
  cells, as they did.

Sound:

- [x] **M19a a sound card** (2026-11-22, version 0.0.38). The machine
  plays sound. lisp/sound.lisp is the driver for virtio's sound card,
  which under QEMU hands what it is given to the sound of the computer
  that it runs on, and `make run-*` gives every machine one. Sound is
  numbers, how far the cone of a loudspeaker is pushed out or drawn in,
  said 48000 times a second for the left side and for the right. The
  card takes them a hundredth of a second at a time, and a thread keeps
  it supplied: it adds up what is sounding for the next hundredth, hands
  that over, and sleeps until the card has room again, or, when there is
  nothing to play, until somebody plays something. `(clara.sound:tone 440
  500)` is a tone that goes round 440 times a second, for half a second,
  and `(clara.sound:beep)` the sound that says "here". A tone has one of
  five shapes, a sine, a square, a triangle, a sawtooth or noise; it is
  as loud as it is asked to be and lies between the two sides where it
  is asked to; and it comes up and goes down over a few thousandths of a
  second, since a wave that is there at once is heard as a click. What
  is played returns at once: `clara.sound:wait` waits for the end,
  `clara.sound:stop` lets go of what is sounding, and
  `clara.sound:*volume*` is how loud the machine is. All of it is worked
  out in whole numbers, the language having no others, and all of it is
  Lisp, which the processor runs: nothing was added to the substrate. A
  machine without a sound card plays nothing and says so as it starts,
  and every function gives NIL there, so that a program which beeps is
  the same program on it. The tests have a card of their own making,
  which keeps every number that it is given, and hold those against a
  rule that works each one out by itself; and every machine of `make
  test` has a card whose sound QEMU writes into a file, which
  tools/heard.py describes, and which has to be what the session says.
- [x] **M19b notes and voices** (2026-11-22, version 0.0.39). Music. A
  note has a name, its letter and its octave: `c4` is the C in the
  middle of a piano, `f#3` and `bb5` the black keys above an F and below
  a B. `(clara.sound:play '(c4 d4 e4 (c4 e4 g4 2) rest))` plays a list
  of them one after the other, each for a step, of which `:tempo` says
  how many there are to the minute; a list in the list is the notes that
  sound together, a number at its end how many steps they last, and REST
  a step of nothing. From one key to the next a pitch is the twelfth
  root of two times as much, with the A at 440, worked out to a
  thousandth of a time a second. Up to sixteen things sound at once,
  added up, and what comes to more than the card's numbers hold stays at
  their ends. `clara.sound:together` has whatever is played inside it
  begin in the same frame, which is what keeps a melody and its bass
  together.
- [x] **M19c files of sound** (2026-11-22, version 0.0.40).
  `(clara.sound:play-file "/home/chime.wav")` plays a file of sound of
  the commonest kind, a WAVE file: plain numbers of 8 or 16 bits, on one
  side or two, at any pace from 1000 to 192000 frames a second, which is
  brought to the card's by going through the file's frames faster or
  slower than the card takes them. A file is somebody else's, so every
  piece of it is held against its length, and one that is no such file
  is refused, in words that say what it is instead. What macOS's own
  converter makes of its system sounds comes out of the card to the
  byte.

Objects:

- [x] **M20a generic functions** (2026-11-22, version 0.0.41). The first
  half of Common Lisp's object system, the part that programs are
  written with. A generic function is a function whose behaviour is put
  together from methods, each written for arguments of some classes:
  `(defmethod area ((shape circle)) ...)` is what `area` does for a
  circle, and a call runs the methods that fit the arguments it was
  given, the most specific first. The classes that the language begins
  with are there under the standard's names, from `t` down to `integer`,
  `string`, `null` and `function`; a type that `defstruct` made is a
  class, and so is a type of condition; and a method can be for one
  particular object, `(eql 0)`. Several parameters of a method can each
  name a class. A method calls the next one that fits with
  `(call-next-method)`, and a word before its parameters says when it
  runs: `:before` the others, `:after` them, or `:around` all of them.
  What the methods that fit come to for arguments of some classes is
  worked out once, when such arguments first arrive, and kept until a
  method or a class changes. lisp/clos.lisp is all of it, in Lisp, with
  structures, lists and closures for what it keeps; the substrate was
  given one function for it, which says what an object is. Its names
  are symbols of COMMON-LISP, as they are in any Common Lisp.
- [x] **M20b classes and instances** (2026-11-22, version 0.0.42).
  `defclass` makes a class of a name, the classes that it is a kind of,
  and its slots. A slot says which keyword fills it, what it begins
  with otherwise, the names of the functions that read it and write it,
  which are generic functions and written with SETF, and whether the
  instances have it each or between them. A class can be a kind of
  several: the classes above it are put in one order by the standard's
  rule, and a class whose definitions ask for orders that cannot both
  be had is refused. `make-instance` makes an instance and hands it to
  `initialize-instance`, for a method of a program's own to do what
  else a new instance needs, and refuses a keyword that fills no slot
  and that no such method takes, which finds the keyword that was typed
  wrongly. `slot-value` reads a slot by its name; a slot without a
  value, and a slot that is not there, are generic functions for a
  class to answer. And a class can be defined again, as a function can,
  with instances of it in the world: the classes below it follow, and
  each instance has the slots of the new definition the next time it is
  used, with the values that it had for the ones that stay.
- [x] **M20c objects in the system** (2026-11-22, version 0.0.43). What
  ties the two into the rest. An instance is written by a method of
  `print-object`, wherever it is written: the printer, which is C and
  goes through an object twice, asks Lisp for the text of every instance
  that it comes to, between its rounds. `with-slots` and
  `with-accessors` make the names of slots stand for the slots, by
  `symbol-macrolet`, which the evaluator and the compiler learned for
  it. SETF writes with a function `(setf name)` for a place that it
  knows no other way, which is how an accessor is written and what
  `(defmethod (setf name) ...)` defines. A class is a type: `typep`,
  `type-of`, `typecase` and `etypecase` are new with it. What is typed
  of all this is kept as text like any definition, each method of a
  generic function by itself, and a world that is saved keeps its
  classes, its methods and its instances. It is held against the one
  object system that nobody here wrote, SBCL's: a transcript of some two
  hundred forms is answered by lisp/clos.lisp under SBCL, by SBCL's own,
  and by a kernel that `make test` types it at, and has to come out the
  same three times; and classes, methods and redefinitions that chance
  picks are given to both systems under SBCL, which have to agree call
  for call.

The devices of UTM's machine:

- [x] **M21a a USB controller** (2026-11-22, version 0.0.46). lisp/usb.lisp
  is the driver for a USB controller of the newest kind, xHCI, which is
  what UTM gives a machine and what QEMU has as `nec-usb-xhci` and
  `qemu-xhci`. The controller is stopped, reset, given its memory and an
  interrupt, and started; what hangs from each of its ports is reset,
  given a slot and an address, asked what it is, and set up; and the
  report names it. Driver and controller hand each other work through
  rings: one of commands, one for every endpoint of a device that is
  spoken to, and one of events, which the controller writes. A request to
  a device (`clara.usb:control`) is three entries of the device's own
  ring and waits for what the controller says of them, and
  `clara.usb:listen-at` has the controller ask an endpoint for its next
  report again and again and calls a function with each. One thread for
  each controller takes in what it says, and everything that speaks to a
  controller runs in that thread or before it is started, so nothing
  there needs a lock. A device that is plugged in while the machine runs
  arrives the same way, and one that is pulled out is let go of, with its
  slot and its memory. A controller of an older kind is named in the
  report and left alone, and so is what hangs from a hub. The host tests
  have a controller of their own making with devices at its ports, which
  reads the rings as the specification has a controller read them.
- [x] **M21b keyboards and pointers of USB** (2026-11-22, version 0.0.47).
  A keyboard, a mouse or a tablet that hangs from such a controller is
  the machine's like one of virtio's (lisp/input.lisp): what is typed
  goes where the other keyboard's goes, with the same keys, Shift, Ctrl,
  Alt, Caps Lock and a key that types again while it is held, and the
  pointer is the one that every mouse and tablet moves. Such a device
  says in a description what its reports are made of, and that is what
  is read: a keyboard is known by saying that it has keys, and not by
  the report that keyboards mostly have; a tablet is told from a mouse by
  saying where its pen is, and not how far it moved; and a device that
  numbers its reports can be a keyboard and a mouse at once. Each has a
  thread of its own, as the virtio ones have, which the controller's
  thread hands its reports to. `make test` has three more boots, a
  machine of each of its three kinds with the devices that UTM gives one
  (`UTM=1`, tools/utm.txt), started from the world that its first
  session saved: what is typed on the USB keyboard reaches the
  listener's window, Ctrl-C stops a form there, and the mouse drags the
  window by its title.
- [x] **M21c Intel's sound card** (2026-11-22, version 0.0.48). The card
  that UTM gives a machine, which Intel calls High Definition Audio and
  QEMU `intel-hda`, is played on like virtio's: lisp/hda.lisp is its
  driver, and lisp/sound.lisp asks it for the few things that the two
  cards do differently. The driver takes the controller through its
  reset, speaks to the codec at the other end of its link through two
  rings, finds the way through the codec, from a socket that something
  was wired to back to the part that takes numbers off the link, sets
  every part on that way up, and gives the stream that plays a ring of
  thirty-two periods. This card plays by the clock, which virtio's does
  not: it goes round its ring whether the driver has written the next
  period or not. So a period that was played is made silent again, the
  driver writes two periods on from where the card is and three more
  ahead, and a driver that comes too late is heard as a gap and never as
  what was played before: the sound goes on behind the gap with nothing
  of it lost. Such a card interrupts by a message of the older kind
  (MSI), which lisp/pci.lisp learned for it. The three new boots play a
  tone on that card, and what QEMU recorded of it is held to what the
  tone is like and not to every frame (`^H about`, tools/heard.py), since
  QEMU itself drops some of what such a card plays when it falls behind.
  The host tests have a controller and codecs of their own making, which
  play a period when a test says so: every number that is played is held
  to the rule that virtio's card is held to, with the driver on time,
  too late, and across the end of the ring.

The website, <https://claraos.org>, is built from this file by
site/build.py: the milestone list above, with its version numbers, is what
the page shows, so keep the form of those entries.

Infrastructure, done:

- **CI** (2026-11-13, version 0.0.5). .github/workflows/ci.yml builds both
  kernels on Ubuntu and boots them under QEMU, for every pull request and
  every push to main, then builds the website; the serial logs and a
  screenshot of each machine are kept with the run. The Makefile and
  tools/run.sh find the compiler and the firmware on Ubuntu as they do
  under Homebrew. The website takes its version from kernel/kernel.h, since
  a version no longer has to belong to a milestone. The ruleset on main
  has required the check, `build-and-boot`, since the workflow was merged.

- **User manual** (2026-11-17, version 0.0.15). The website has a second
  page, site/manual.html: how to build ClaraOS, start it under QEMU and in
  UTM, work at its prompt, use the language as far as it goes, read and
  write files, save the world, run threads, look at the machine, and what to
  do when something goes wrong, with every name that the system defines at
  its end, by subject. It is held to the kernel: site/build.py stops when
  the kernel defines a name that the manual lists nowhere, or the manual
  lists one that is gone, and `make test` types what the manual shows of the
  prompt at a kernel, before and after the machine is started again from the
  world it saved, two more boots. tools/mkdisk.py makes its partition of the
  kind for plain data, as macOS does for the UTM disk, so that the host
  opens a machine's disk like any other and files can be carried to it and
  back.

- **A disk of the user's own** (2026-11-19, version 0.0.22). `WORK=file`
  gives the machine of `make run-*` a second disk (tools/run.sh): a file
  that no build makes again, attached behind the boot disk, so that names
  are still looked up on the system's volume. A file that is not there is
  said before anything else is done, with the line that makes one. The
  manual has a section for it under Files, "A disk of your own": making
  the volume with tools/mkdisk.py, binding `clara.fat:*volume*` to read
  and write there, carrying a file across, setting the variable so that
  the Editor and the file browser work there, loading a file of one's own
  on a newer system, and what to mind. `make test` types that at the
  manual's machine, which has such a disk, and at the same machine started
  again, which has to find the file there; tools/boottest.sh takes `WORK=`
  like `DISK=`, boots with a copy, and has the host's checker look at that
  volume too. A work disk that the environment names stays out of `make
  test`. One mend in the file system came with it, since the section
  teaches the variable: a volume that a variable had kept from an earlier
  start, in a world that was saved, was used as it was, with the disk and
  the page frame of that time. On the machine a lookup through it read
  memory that was no longer its own and failed on what it found there, and
  under the host tests a file written through it went to the disk. No name
  is looked up on such a volume now, nor on what is no volume
  (`the-volume`, lisp/fat.lisp).

- **A disk that is open on the Mac** (2026-11-19, version 0.0.23). A work
  disk that macOS had made, a `.dmg` of a gibibyte, would not start with
  `WORK=` once it had been opened in the Finder, which the manual invites:
  QEMU does not start with a disk that the host has open, and says only
  that it failed to get a lock, so the file looked like the wrong kind of
  file. tools/run.sh now looks whether the boot disk or the work disk is
  open there, ejects it, says so, and starts the machine; when the disk
  cannot be ejected, because something on the Mac is using it, it says
  that and starts nothing. The manual names a `.dmg` among the disks that
  do, says that a disk left open is ejected, and has the lock in its table
  of what goes wrong.

- **ClaraOS, published** (2026-11-20, version 0.0.31). The newest ClaraOS
  is at `https://claraos.org/releases/`, and a machine takes it from
  there: `(clara.system:upgrade)` on a machine with no other disk that
  holds a system says where it looks, asks which system is the newest,
  and takes it when it is newer than the one that runs and signed with
  the key whose public half the system has. The address and that half
  are in lisp/system.lisp now (`clara.system:*releases*`,
  `clara.system:*release-key*`). The secret half is Julio's, on his
  computer, and a secret of the environment that the website is deployed
  from, `github-pages`, which takes deployments from main and from
  nowhere else. The website's workflow (.github/workflows/site.yml) runs
  for every change to the system as well as to the site, builds both
  kernels, and has `make release` lay the system out beside the pages,
  sign it, and hold what it laid out against the public half in the
  source, as a machine will: with another key in the secret, or with
  none, the job fails, and the site stays as it was. A system without a
  key asks for nothing, where it used to ask and then refuse. `make
  release-test`, which `make test` begins with, runs `make release` with
  a key that it makes: the release has to be laid out when that key is
  the one to go by, and refused when it is held against the system's.
  And a build no longer goes wrong when its sources go back to what they
  were at an earlier build (below).

- **MAKE-STRING** (2026-11-20, version 0.0.32). `(make-string length
  :initial-element character)` makes a new string of that many
  characters, which `(setf (char string index) character)` then changes a
  place at a time. Until now a string of a length had to be written by a
  loop into a string stream, or put together with CONCATENATE and cut
  with SUBSEQ, as the editor does for its blanks. It is one object of the
  size that it is to have, made by a function in C, `%make-string`, under
  a definition in lisp/boot.lisp, the way MAKE-ARRAY stands on
  `%make-vector`. With no `:initial-element` every place holds the
  character of code 0, which is what SBCL fills a string with, so that a
  form gives the same string on the machine and under the host tests.
  `:element-type` is refused: there is one kind of character. The
  evaluator's self-test has five texts for it, which every boot from the
  files also compiles and translates, and the manual shows it at the
  prompt, where `make test` types it. Mistakes that were planted, one at
  a time, and that a boot noticed by a text that gave another answer:
  the last place left as it was, every place filled with a letter
  whatever was asked for, anything taken for a character, no limit to
  the length, a function in C of one argument, a string of spaces when
  nothing is said, and the name left out of what boot.lisp exports.
  Without the look at whether the heap has the room, the machine ran out
  of memory at the text that asks for four thousand million characters,
  which is a panic.

- **A page frame that the firmware reads** (2026-11-22, version 0.0.44).
  An x86_64 machine that was told to start again sometimes said so and
  was never heard from again: the boot of `make test` that upgrades, at
  its second start, on CI and nowhere else. Once in the first run of
  M17's pull request, where it was put down as unexplained, and then
  twice running on main, at a commit that had changed two documents. It
  was the firmware, in memory that the system had left as it was. OVMF
  looks into the page frame at 0x812000 whenever a machine starts, for
  what a loader of another kind (IGVM) would have left there, a map of
  the memory and a count of the processors, and takes the words in it
  for such a map when the second is not 0 and the third is small. As
  EDK2 was from 2025-09-29 to 2025-12-10 (its commits 5e8db785e4 and
  e4f99a8554), which its release of November 2025 is and with it the
  OVMF of Ubuntu 26.04, the firmware's own map hands that frame to the
  system as free memory, low in RAM, where the allocator looks first. In
  a world that was made from the files it became part of the Lisp heap.
  RAM keeps what it holds when a machine is started again, so the next
  start read words of the heap as the machine's memory, put the 64-bit
  window of the PCI bus at 0x200000800000000 on a processor that has 40
  bits of address, and went round for good in the driver of the host
  bridge, which holds its windows against the map of the address space in
  a loop that does not look at whether it was answered. The kernel names
  that frame now (`arch_kept_frame`, kernel/arch/x86_64/arch.c), and the
  allocator takes it out of use for good where the firmware's map calls
  it free, and clears it (kernel/pmm.c): what the later firmware has a
  system do, by keeping the frame to itself in its map. The boot report
  says so in a line of its own on a machine with that firmware, and has
  no such line elsewhere. The allocator's self-test keeps a frame of its
  own choosing in the same way at every boot, and wants it out of use,
  empty, and not handed out. A boot that runs out of time now says where
  its processor was, with the picture of its screen (tools/boottest.sh,
  build/monitor-<name>.log). And the notes had CI on Ubuntu 24.04, with
  QEMU 8.2, where it has been on 26.04 and QEMU 10.2 since its first
  run: the container that stands in for it is of that release now
  (CLAUDE.md). What was measured and tried is in this entry's group
  below.

- **POSITION-IF, and FIND with :START** (2026-11-22, version 0.0.45).
  FIND, FIND-IF and POSITION took a list and `:test`; they and
  POSITION-IF, which is new (issue #63), now look into a list, a string
  or a vector, at the part that `:start` and `:end` name, for the first
  element that passes or with `:from-end` for the last, and at what
  `:key` makes of each element. The four are one function in
  lisp/boot.lisp, `%seek`, which walks a list once and asks for its
  length only when a part of it is named, and which has its test written
  into its loops and not called, since a call for every element is what
  a long list would cost. A part that is not there is an error in the
  words of SUBSEQ's, also where what is looked for comes before the end
  that was named: that one case SBCL lets pass for a list, and the manual
  said that it is an error here, until 0.0.80 ("A part past the end of a
  list", below, which settled issue #82 SBCL's way). The answers of the evaluator's
  self-test are SBCL's, taken from a list of 63 forms that was typed at
  both, which the kernel answered as SBCL did the first time it was
  booted, the errors apart: eleven texts, which every boot from the files
  also compiles and translates. The manual shows the four at the prompt,
  where `make test` types them. What asked for it is a calculator of
  Julio's, which looks for the last sign in what was typed and for a
  point behind it: its file was loaded from a copy of his disk and that
  function called, on this system. Mistakes that were planted, one at a
  time, and that a boot noticed by a text that gave another answer,
  twenty-one of them: an end past the length let through; a start that is
  no number; a start or an end one place late, in a list and in a string;
  the first taken for the last, and the last for the first; the place
  given for the element, and the element for the place; a search from the
  end that begins past it, or stops one short; no `:key` for an item, or
  for a predicate; the arguments of the test the other way round; a
  list's end not looked at when its start is 0; a string's end taken on
  trust; anything at all looked into; no test when none is named; and the
  name left out of what boot.lisp exports.

- **The manual's way back to its top** (2026-11-22, issue #39; the system
  is as it was, and so is its version). Once the first screen of the user
  manual has gone by, a sun comes up at the lower right of the window with
  the console font's arrow in it, and a click on it leads to the top of
  the page; the browser's way back then leads to where the reader was. It
  is a link and a few rules of the manual's style sheet, with no script:
  its box reaches from two screens down to the end of the page, and the
  link keeps to the bottom of the window while the box is under it. Looked
  at in Chrome, in Firefox and in Safari's engine, as wide as a desk and
  as a phone, light and dark, and the link tried in the first and the
  last: out of sight at the top, a click leads to the top, and Back to the
  place before. Found on the way: the id `listing` was in the manual
  twice, so the two links to the list of the system's files led into the
  compiler's chapter; `make site` now stops at an id that is there twice
  and at a link into a page that names none. And three of the manual's
  tables were wider than a phone's window, which was issue #97 ("The
  manual's tables in a phone's window", below).

- **The Listener is the REPL** (2026-11-22, version 0.0.49). The first
  application, the prompt in a window, was named Listener and is named
  REPL (issue #40): in the list under `Applications`, on its window, for
  its thread, and as a function, `clara.terminal:repl`, which was
  `clara.terminal:listener`. `(clara.windows:launch "REPL")` opens
  another; the old name is no application now, and LAUNCH says so with
  the names that there are. Nothing leaned on the name: the window manager
  launches the first application that is defined, whatever it is called,
  and what a world carries to a newer system says that the window manager
  ran and names no window. What the application runs kept its name, the
  listener: lisp/listener.lisp with the package CLARA.LISTENER, and the
  thread at the serial port. Whether those follow is issue #100. The
  sessions of `make test`, the manual's transcripts and the host tests ask
  for the new name wherever they asked for the old one. A copy of the
  disk of Julio's machine, which ran 0.0.48 with the window manager, was
  started with this system beside it, as his next `make run-aarch64` does:
  it took the system, made its world again of `/home/defined.lisp`, and
  came up with one REPL window, his nine commands in the list and his
  calculator, which was launched. None of his files names the
  application. Mistakes that were planted, one at a time: the window's
  title left as it was, and the name in the launcher's list, both of which
  the host tests noticed, and the second a kernel as well, by three lines
  of its session; the old name left in what the package exports, and the
  function left under its old name, at either of which the host tests
  stop before their first check.

- **The Editor is Emma** (2026-11-23, version 0.0.50). The text editor
  was named Editor and is named Emma (issue #41): in the list under
  `Applications`, for its threads, as its file, lisp/emma.lisp, which was
  lisp/editor.lisp, and as its package, CLARA.EMMA, which was
  CLARA.EDITOR, so that its function is `clara.emma:edit`. The file and
  the package went with the name because they are the application's and
  nobody else's, where the REPL's listener is the serial port's as well;
  the file and the package of Julio's own calculator go by its name too.
  The names inside the file say what it is, an editor, and stayed, and so
  did the word wherever a document means the thing and not its name.
  `(clara.windows:launch "Emma" "/notes.txt")` opens a file; the old name
  is no application now and the old package is not there, and LAUNCH says
  so with the names that there are. The file browser launches it by the
  new name. A window of Emma's is titled `Emma`, and `Emma - ` and the
  name of its file once the text has one (Julio, while it was being
  renamed: "in the window title, i would like it to say `Emma - <name of
  open file>`"), where the title was the file's name alone: from when a
  file is read or a text is saved under a name, and not for a file that
  could not be read. The window manager cuts a title short where the
  window is narrower, as before. The file browser's title stayed as it
  was, `Files in ` and the directory, until that application was renamed
  in its turn (0.0.54, below). The
  manual's chapter is "Emma, the editor", under the id that it had,
  `editor`, so that a link to it leads where it led. The sessions of
  `make test`, the manual's transcripts and the host tests ask for the
  new names and titles wherever they asked for the old ones, and the
  titles are written out there, never made by the function that is
  tested. A copy of the disk of Julio's machine, which ran 0.0.48 with
  the window manager, was started with this system beside it, as his next
  `make run-aarch64` does: it took the system, made its world again of
  `/home/defined.lisp`, and came up with one REPL window, Emma in the
  list, his nine commands and his calculator; `/init.lisp` opened under
  the title `Emma - /init.lisp`. None of his files names the editor. His
  calculator did not launch in the world that was made again, and that
  is its file as it stood that night and not the system: two parentheses
  out of place in `/galculator.lisp`, which the world that he had saved
  does not show, having the function from an earlier load. With the two
  put right in the copy it launched. Mistakes
  that were planted, one at a time, in copies of the tree: the
  application defined under its old name, installed under it, installed
  with the old name of its file, and launched by the browser under it;
  the package left with its old name; and of the title, the file's name
  alone when a file is read, when a text is saved, and when the window is
  opened, the name kept for a file that could not be read, the old name
  for a text with no file, and another sign between the two parts. The
  host tests noticed all eleven, and passed with a comment changed, which
  was the control.

- **The launcher's list, rearranged** (2026-11-23, version 0.0.51). A
  line of the list under `Applications` can be moved (issue #42, "Perhaps
  `move-up` and `move-down` functions"): `(clara.windows:move-up
  "Galculator")` and `clara.windows:move-down` take the line of that name
  one place up or down, among the lines of its kind, and answer with the
  names of that kind as they stand then. An application stays over the
  line across the list and a command under it; the first of a kind moved
  up, and the last moved down, stay where they are; a name that the list
  does not have is an error that says what it has. A list that is open
  stays open and shows the move. Three things follow from a list that can
  be put in another order. What the window manager launches as it starts
  is the application that was defined first, the REPL, where it was the
  first of the list: each application has a number for that. The order is
  the world's: a world that is saved has it. And a world that leaves for
  a newer system writes it into its account, `(:applications ...)` and
  `(:commands ...)`, once a line was moved, and the system that comes puts
  its list in that order when the text has defined what the user had in
  it, with a name that the old world did not have behind the name that it
  is defined after; it says so in its report. A list that nobody moved a
  line of is not in the account, and is the newer system's to order. The
  manual has a section, "The order of the list". What it left: whether
  the first of the list should be what opens at the start (issue #107);
  the order is not text, so a world that is made of the text alone, with
  no account, has every name where it was first defined (issue #108); and
  of an application and a command of one name it is the application that
  moves (issue #109). `make test` passed on the Mac and in a container of
  Ubuntu 26.04, the host tests with 16182 checks and all nineteen boots:
  the boot that upgrades moves three lines before its upgrade and has to
  find them where they were moved to after it, and after one more start
  the REPL's window, although Emma stands first by then. A copy of the
  disk of Julio's machine, which ran 0.0.50 with the window manager, was
  started with this system beside it, as his next `make run-aarch64` does
  it, and with a copy of `~/clara-work.dmg`: it took the system, made its
  world again of `/home/defined.lisp`, and came up with his four
  applications and eleven commands in the list. Three calls took
  Galculator to the top and two took `Save Image` two places up; the
  world that was saved there started again with that order and one REPL
  window; and a second upgrade from there, to a system that the tests
  build, carried the order across and said so. Mistakes that were
  planted, one at a time, in copies of the tree, forty of them: in how a
  line moves (not at all, the other way, with the lines beside it lost,
  round the end of the list), in what is noted and what is painted, in
  which of two lines of one name moves, in what START launches, in how an
  order is put back (a name twice, a name in other letters, what it does
  not name) and in the account (its two lines the other way round, one
  of them missing, names as they print, a line that is no names, the
  order put back before the text is loaded). The host tests noticed all
  forty, and passed with a comment changed, which was the control.

- **Parker, and packages** (2026-11-23, version 0.0.52). Something can be
  added to a ClaraOS that runs (issue #43, "A package management system
  for ClaraOS where new packages and applications can be installed"). A
  package is a name, a version and files of Lisp: files that are loaded
  when it is installed, and applications for the list under
  `Applications`. Parker installs them (lisp/parker.lisp, the package
  CLARA.PARKER): an application with a window that lists what is
  installed and what can be had, where Enter installs the package that is
  picked, or puts a newer version in its place, and Delete takes it out;
  and at a prompt `clara.parker:available`, `install`, `installed`,
  `update` and `uninstall`. Packages are published the way the system is,
  and beside it, at `https://claraos.org/packages/`: the directory
  `packages/` of the repository, laid out with an index of what there is,
  which is signed with the key of the releases, by the workflow that
  publishes the release (`make release PACKAGES=`, `python3
  tools/release.py packages`). A machine fetches by HTTPS and in no other
  way, holds the index against its signature and every file against the
  index, and writes nothing before it has every file. The place is
  `clara.parker:*sources*`, which can name others, each with its key. The
  first package is `sun`, the sun of ClaraOS over its horizon, in a
  window: a file that is loaded and an application. What is installed is
  a directory of the disk, `/packages/<name>`, which no upgrade writes
  to. The disk says what is installed, and a world follows it: one that
  is made from the files loads every package, before the text of `/home`;
  one that came back as an image takes what was installed since it was
  saved and lets go of what was taken out; after two starts that did not
  come to a prompt none is loaded; and each start says what it did, in
  lines that begin with `packages:`, which the report keeps. What a
  package defined is not written into the account of a world that leaves
  for a newer system: that system has it from the disk. The manual has a
  chapter, "Packages", and DESIGN.md a section. What it left: the key
  (issue #111); a newer version that does not load (#112); a machine
  without a network (#113); what a file defines outside a package of its
  own (#114); an application's file, which nothing tries before it is
  picked (#115); the window, which asks as it opens (#116); the sources,
  which are a variable and no text (#117); a page of the website that
  lists the packages (#118); the boot of the tests, which installs one
  package by its name (#119); and versions, of which a package that
  needs another names none and a source has one (#120). `make test`
  passed on the Mac and in a container of Ubuntu 26.04, the host tests
  with 16670 checks, of which Parker's are 159, and all nineteen boots,
  in fourteen minutes there, with the stress boot at 208 s. The boot
  that fetches a release is first given the repository's packages by the
  test's web server: it refuses a source by plain HTTP, one without a
  key and one whose index another key signed, installs `sun`, launches
  its application in a window, replaces it by a newer version, upgrades
  the system, comes up with the package loaded into the world that was
  made again, and takes it out. What it costs: the stress boot where the
  machine is emulated took 213 s with Parker and 208 s without, side by
  side on the Mac; and the host tests take 76 seconds there where they
  took 72. They took 114 at first, of the 120 that they are given:
  Ed25519 is big numbers under SBCL, an eighth of a second to sign and as
  long to hold a signature, and a machine on the made-up network takes as
  long to make. So one machine of Parker's tests fetches over that
  network, the tests that are about signatures sign in earnest, and the
  others have a list for a web server and a rule of their own for a
  signature. On CI the host tests took 78 to 90 seconds before this. A
  copy of the disk of Julio's machine, which ran the published 0.0.51
  with the window manager, was started with this system beside it, as his
  next `make run-aarch64` does it, and with a copy of `~/clara-work.dmg`:
  it took the system, made its world again of the seventeen forms of
  `/home/defined.lisp`, and came up with the list in the order that he
  had moved it into, Parker behind Files and before Galculator, and with
  his eleven commands; the world that it saved started again, loaded his
  `init.lisp` from the copy of the work disk, and opened Galculator and
  Parker; and a second upgrade from there, to a system that the tests
  build, carried all of it again. The step of the website's workflow
  that signs was run by hand with a key made for it: it laid out the
  release and the packages and held both against the key, and with a key
  that is not the system's, or with no secret, it laid out nothing.
  Mistakes that were planted, one at a time, in copies of the tree, 157
  of them: in what an index says and leaves out (a name, a version, each
  line of a package, what makes one whole), in what is asked of a source
  and held against what (the road, the key, the signature, the sums, the
  memory that is given back), in what is written to the disk and in which
  order, in what a world is given and what is taken from it, in what a
  start does for each kind of world and what it says, in what is
  installed with what, replaced by what and refused, in the window (its
  rows, its keys, the pointer, what it says while it fetches), and in the
  places where lisp/system.lisp calls on it. The tests of Parker noticed
  155. The two that got through were the control, a comment changed, and
  a letter allowed in a version, which changes nothing that a machine
  could show: the numbers of a version are read by a function that
  refuses a letter itself. A first round had let five through. Three
  became tests: the name of an application that is none, a file of
  `/packages` whose name is a package's and one letter more, and a world
  on a machine whose disk is not known. One was that letter. And one was
  better than the code, which was changed to it: with no source named,
  the window says so as it opens.

- **Ares, a web browser** (2026-11-24, version 0.0.53). A window that
  shows a page of the web and goes where its links lead (issue #44, "A web
  browser"): lisp/ares.lisp, the package CLARA.ARES, an application that
  the launcher loads when it is picked, like Emma, and the fourth in its
  list, before Parker. `(clara.windows:launch "Ares" "claraos.org")` goes to a page from
  a prompt; with no address the window shows a page that Ares has of
  itself and asks nobody. A row at the top of the window has the address,
  and takes another after Ctrl-L or a click; Tab picks the next link and
  Enter follows it, as a click on a link does; Alt with an arrow, or
  Backspace, goes back and on again through the last twenty pages, which
  the window keeps as it showed them; Ctrl-R asks again; the arrows, Page
  Up, Page Down, the space bar, Home and End move the page. Every page is
  asked for by HTTPS and by nothing else: an address that is written with
  `http://` is asked for with `https://` in its place. What arrives goes
  through four steps. Its bytes are read as text, UTF-8 unless the page
  says otherwise. The text is read into a tree of elements by the rules
  that browsers read a page by (the HTML Standard, 13.2), so that a page
  which leaves out what pages leave out is here what it is elsewhere. The
  tree is laid out as lines of text for the width of the window, an
  element as its kind looks: headings, paragraphs, lists with their marks
  and numbers, tables with columns as wide as what is in them, text as it
  is typed, links, and letters that are bold, slanted, underlined, struck
  through, smaller or raised. And the lines are drawn in the system's two
  fonts. Nothing that a page says about its looks is read, no picture is
  fetched, which stands as the words that the page has for it, no script
  is run, and a form shows its fields and cannot be sent.
  `clara.net:fetch` has a keyword, `:any`, with which whatever a web
  server answers is taken as it is, and three more values: the address
  that answered, the number of the answer, and the lines of its head. The
  manual has a section, "Ares, the web browser", and DESIGN.md has one.
  What it left: style sheets (issue #123); pictures (#124); scripts
  (#125); forms (#126); a page that is on its way holds its window
  (#127); nothing outlasts a window, no addresses that are kept and no
  list of where it was (#128); what is no page is not kept (#129); a
  table's cell across rows, and where a cell's lines stand (#130); the
  two rules of reading a page that are left out (#131); nothing picks the
  link before (#132); where a link leads is said only for the one that
  Tab picked (#133); the wheel of a mouse, which nothing reads (#134);
  web servers that speak only TLS 1.2 (#135); pages that are written in
  other ways than UTF-8 (#136); and what Ares says of itself to a web
  server (#137). `make test` passed on the Mac and in a container of
  Ubuntu 26.04, the host tests with 17756 checks, of which Ares's are
  442, and all nineteen boots. The boot that fetches a release is given a
  few pages by the test's web server (tools/pages): it launches Ares at
  them by HTTPS, by way of an address that leads on to another, follows a
  link and goes back with the keys, and lays the first page out at its
  prompt, where the lines are the ones that the host tests make of the
  same page; it takes 50 s in the container. The manual's transcript
  launches Ares with no address. What it costs: the stress boot nothing,
  since the file is not in the world (198 s in the container, 208 s with
  Parker); the host tests four seconds, 80 on the Mac where they took 76,
  of the 120 that they are given (issue #122). What holds the reader of
  pages to the rules is Chrome: lisp/host/pages.lisp has 312 pages, each
  with the tree that Chrome 158 makes of it, written by tools/pagecheck.py
  and by nobody's hand, and the reader makes the same of every one. The
  parser that is asked is the one that reads a page as it arrives
  (`document.write`): the quicker one behind `DOMParser`, asked first,
  differed from the standard, and from this reader, in two corners, the
  name of a character before an `=` in what a tag says once another name
  with its semicolon stands behind it, and white space that is written by
  name before a page's first word. What was tried by hand, at a kernel:
  ten pages of the web as they are, fetched with curl and given to the
  machine on a second disk, claraos.org and its manual among them, an
  article of Wikipedia, the front page of Hacker News and a specification
  of 640 KiB. All were read and laid out with nothing outside the page;
  the largest took 50 ms to read and 180 ms to lay out where the machine
  is virtualized; and the window was looked at with each. That is how two
  things were found that no test had asked for: a link that shows
  nothing, as a link around a drawing does, had its whole address for a
  label, and in a column of a table that was measured without it, a
  letter to the line; it has the words that it or something in it has for
  itself now, or the last step of its address, and is measured with them.
  Nothing was fetched from the Internet with Ares: it names ClaraOS to
  every web server that it asks, so the first pages of the web that it
  shows are Julio's to open. A copy of the disk of Julio's machine, which
  ran the published 0.0.52 with the window manager, was started with this
  system beside it, as his next `make run-aarch64` does it, and with a
  copy of `~/clara-work.dmg`: it took the system, made its world again of
  the seventeen forms of `/home/defined.lisp`, loaded the package that he
  has installed, and came up with the list in his order, Ares behind
  Files, and his eleven commands; Ares and Galculator opened; the world
  that it saved started again, ran his `Load Init` and `Load Galc`, and
  opened both; and a second upgrade from there, to a system that the
  tests build, carried all of it again. Mistakes that were planted, one
  at a time, in copies of the tree, 304 of them: in the names and numbers
  of characters, in how an address is taken apart, read from another and
  sent, in bytes as text, in every list and rule of the reader, in how
  words go onto lines and lines under each other, in lists, tables, links
  and what stands for pictures and fields, in what is fetched and what it
  is taken for, in what the window draws, moves and keeps, in every key
  and in the pointer, and in the two other files that changed. The tests
  noticed 300. The four that got through change nothing that a page could
  show: the order in which the table of names is made, a cell as a wall
  where a table is one around every cell, the rows that stay when the
  page moves by exactly a window, and an item of a list among what ends
  unasked, which only a list in small letters over a word would show. A
  first round had let 43 through. Thirty-odd became tests or pages for
  Chrome: a form feed as white space, a capital Z, bytes of Windows and a
  byte that begins two before another that does, kinds of address that
  begin with a digit or a colon, what is raised and lowered, a page
  narrower than a letter, a size taken of the size that there is, a list
  in a list, a heading of a column in its middle, a cell at the top of
  its row whatever the cell before it left, a script among what is shown,
  the bar at the window's right, the colours of the link that is picked,
  a rectangle where the page has it, a link where its letters are and
  nowhere else, a click where the window has moved, the part of a page
  that is fetched, what cannot be gone on to, an address that is longer
  than its row, and what a web server says of a page's kind in capitals
  and with more behind it. And three showed code that did nothing, which
  went: closing what ends unasked before closing everything, a guard
  against white space at the beginning of a line that another guard
  already was, and white space forgotten at the end of a line that the
  same guard never looks at.

- **Files is Jaid** (2026-11-24, version 0.0.54). The file browser was
  named Files and is named Jaid (issue #45): in the list under
  `Applications`, for its threads, as its file, lisp/jaid.lisp, which was
  lisp/files.lisp, and as its package, CLARA.JAID, which was CLARA.FILES,
  so that its function is `clara.jaid:browse`. The file and the package
  went with the name as Emma's did, and the names inside the file say
  what it is, a browser, and stayed, like the word wherever a document
  means the thing and not its name. A window of Jaid's is titled `Jaid -
  ` and the directory that it lists, `Jaid - /clara/`, where the title
  was `Files in /clara/`: that is the form that Julio asked for when the
  editor became Emma, taken here without his having said it of this
  window. `(clara.windows:launch "Jaid" "/clara/")` opens a directory.
  The old name is no application now and the old package is not there:
  LAUNCH says so with the names that there are, the first session of
  `make test` asks for exactly that, and the manual's table of what goes
  wrong has a row for it, which names the three applications that have
  been renamed. One thing is kept of an old name. A world that leaves for
  a newer system writes the order of the launcher's list into its account
  once a line was moved (0.0.51), in the names that it knows; a 0.0.53
  says `"Files"`, which nothing here is called, and the browser would
  have gone back behind Emma wherever its user had put it. So the window
  manager has the names that the system's applications had before
  (`clara.windows::*former-names*`, one line: the Listener and the Editor
  were renamed before a list could be put in another order) and reads
  such a name as the one that the application has now, unless the world
  has an application of the old name, which is then what was meant. The
  manual's chapter is "Jaid, the file browser", under the id that it had,
  `browser`, and its section on what an upgrade carries says where a
  renamed application stands. The sessions of `make test`, the manual's
  transcripts and the host tests ask for the new names and the new title
  wherever they asked for the old ones, with the titles written out.
  `make test` passed on the Mac and in a container of Ubuntu 26.04, the
  host tests with 17765 checks and all nineteen boots. A copy of the disk
  of Julio's machine, which ran 0.0.53 with the window manager and a list
  whose commands he had moved, was started with this system beside it, as
  his next `make run-aarch64` does it, and with a copy of
  `~/clara-work.dmg`: it took the system, made its world again of
  `/home/defined.lisp`, and came up with one REPL window, Jaid where
  Files had stood, his eleven commands in his order and his calculator,
  which launched. None of his files names the browser, its file or its
  package. The world that was saved there started again the same, his
  two commands that load a file ran, and a second upgrade from there, to
  a system that the tests build, carried the order across. On a second
  copy Files was moved to the top of the list under 0.0.53 and the world
  saved: after the upgrade Jaid stood at the top. Mistakes that were
  planted, one at a time, in copies of the tree, twenty: the application
  defined under its old name, installed under it, installed with the old
  name of its file, and installed behind Ares; the package left with its
  old name; of the title, the old words, another sign between its two
  parts, the name alone, a title that stays when the directory changes,
  and a window opened under the name alone or under the name as it was
  asked for, without the slash; and of an older system's order, no old
  name known, the two names the other way round, the order taken as it
  is written, the old name read also where something has it and only
  where something has it, in its own letters only, read for a command
  too, a command of the old name in the way, and both names kept. The
  host tests noticed all twenty, and passed with a comment changed, which
  was the control.
- **Room for the saved world** (2026-11-24, version 0.0.55). A world that
  had been worked in for three hours could not be saved a second time,
  and its machine could be neither shut down nor started again (issue
  #140): a file is written beside the one that it replaces, the world had
  come to 30422 clusters of 512 bytes, 14.9 MiB, and the disk that
  tools/run.sh made for a machine, 35 MiB, had 14.4 for the second copy.
  Julio chose both of the ways that were put to him. A world that has no
  room beside the one that was saved before goes where that one was: the
  older one is taken away first (`put-file` in lisp/fat.lisp, and
  `write-image`, which `clara:save-image` writes through), and a machine
  that stops between the two starts from its files and from /home. Any
  other file is written beside the one before it, as it was. A world
  that has no room even so is not saved, nothing is touched, and the
  error has the two sizes: `the world takes 14.6 MiB, and the disk that
  it is saved on has room for 10.2 MiB, even with the world that was
  saved before gone: files have to go from that disk, or the machine
  needs a larger one`. A machine that was asked to stop and could not
  save says in a second line how it goes without saving (`finish` in
  lisp/system.lisp), which nothing said. And a machine's disk has 1024
  MiB (`SIZE=`, tools/run.sh), room for the largest world that a machine
  of 512 MiB can save, twice. tools/mkdisk.py makes a volume of any size
  for that (`--size`, with the clusters that the overview's table gives
  the size) and puts the files of a disk on a larger one (`--grow`),
  which it reads back and holds against the old one; tools/run.sh does
  that to a disk that is smaller than `SIZE` when the machine is next
  run, and keeps the old one (`-small`). The tool holds no volume in
  memory any more, only its tables and its files, and reads a disk in
  place: a disk of a gibibyte is made in a second and takes 8 MiB of the
  host, and the disks of the tests are the same bytes as before, of all
  nine kinds (`cmp`). The manual has "Room for a world" and "A larger
  disk" under "Saving the world", two rows in its table of what goes
  wrong and `SIZE=` among the ways to run a machine; DESIGN.md has the
  decision under Images. In `make test` the session of the two boots that
  stop a machine (tools/power.txt) fills the volume until the world has
  no room beside the older one, has a world refused that has no room at
  all, and starts the machine again in a world that went where the older
  one was, which the power button then saves once more; and three boots
  start from disks of 300 MiB that `--grow` made of the first sessions',
  one of each kind of volume, with the host's checker behind each. The
  host tests have a volume of 400 clusters for the same, and a disk that
  stops at every request of a save, with room for both worlds, with
  exactly that, and without: 17837 checks, in the 80 s on the Mac that
  they took before. `make test` passed on the Mac and in a container of
  Ubuntu 26.04, the host tests and all nineteen boots, and in that
  container tools/run.sh made a small disk larger under Linux's shell. A
  save takes 30 to 40 ms on a disk of 1024 MiB under hvf, where it takes
  20 to 30 on one of 35, and counting the free clusters of such a disk
  30. By hand, in a scratch tree, tools/run.sh: twice with
  the same build, with `FRESH=1` and `SIZE=`, a small disk with a file
  and a saved world on it made larger, and larger again by `SIZE=2048`, a
  size that is no number, a move that was stopped between its two steps,
  a disk whose saved world the table has too few clusters for, which is
  left as it is and said so, and a disk of the kind from before 0.0.26.
  A copy of the disk of Julio's machine as it stood that afternoon
  (0.0.54, 35 MiB, its world saved), with copies of its firmware's
  variables and of `~/clara-work.dmg`, run as his next `make run-aarch64`
  runs it: the disk came back with 1024 MiB and the small one beside it,
  the machine started in the world that 0.0.54 had saved, took this
  system, made its world again of his text, with his eleven commands in
  his order and the package that he had installed, and saved it; macOS's
  own reading of the small disk and of the larger one made of it
  (`hdiutil attach`, `diff -r`) found the same 51 files on both. A copy
  of his disk from the moment it stopped saving, made larger, went
  through the upgrade that was waiting on it. At this system's prompt on
  a disk of 35 MiB, a world of 15.2 MiB was saved twice, started again
  in, and shut down with, which are the three things that his machine
  refused. The disk that `make image` makes for UTM, made larger by
  hand, started and saved; UTM itself was not tried. Mistakes that were
  planted, one at a time, in copies of the tree, seventeen: the older
  world first every time, or never; a world with no room tried all the
  same; the two comparisons off by one; a size not rounded up; the older
  world not spoken of; every file written like a world, and a world like
  any file; the free clusters counted from the wrong one; the older
  world's entry kept, its clusters kept, its clusters given back twice,
  its deleted entry changed; a machine that stops although its world was
  not saved; and the line that says how to go without saving, with its
  two forms the other way round and not said at all. The host tests
  noticed all seventeen, and passed with a comment changed. One more was
  planted for the boots, since the host tests cannot see it (their
  machine has 4 MiB of memory, and a volume of the kind 32 is 33): the
  count of free clusters that such a volume keeps, not kept in step when
  the older world goes first. Linux's checker refused the volume of the
  boot that fills one on x86_64. macOS's said `Free space in FSInfo block
  (8565) not correct (8564)` and ended well, so that boot passed on the
  Mac: tools/boottest.sh now takes that checker's question, `Fix?`, for
  a finding, the boot fails on the Mac as well, and none of the nineteen
  volumes of a whole run has such a question. What it left is issue #142:
  the disk that `make image` makes for UTM is 64 MiB as before, and
  nothing but a line typed by hand makes a larger one of it.
- **The REPL looks back** (2026-11-24, version 0.0.56). What left a REPL
  window by its top was gone (issue #46: "Let the REPL scroll up,
  infinitely preferably"). A terminal keeps what its rows say now
  (lisp/terminal.lisp): the row that is being written as a string, and
  the finished ones in a ring of strings. Page Up shows the rows before
  the ones that the window shows, a window's worth less one, as far back
  as the first, and Page Down the rows after them, down to the last. What
  is written meanwhile is written and not drawn, and the window goes on
  showing what it showed, so what a form prints can be looked at while it
  goes by; any other key brings the last rows back, where it is typed.
  The two keys are the window's own and never reach its stream: they are
  heard in the thread of the keyboard, which draws the rows with the lock
  that a writer has, since the thread that reads there is the one that
  computes. `clara.terminal:*rows-kept*` says how many rows are kept
  beyond the window, 100000 unless it says otherwise, and NIL for all of
  them; every terminal goes by it as a row is finished, and
  `clara.terminal:clear` forgets them all. It is not all of them from the
  start, which the issue would rather have, because the rows are in the
  heap: with NIL, a machine of 128 MiB had its heap full after 227124
  lines of 81 characters, about a minute of a loop that writes, and from
  then on its prompt answered `the heap is full` to every form, the one
  that clears the window among them, until the window was closed by its
  box, which gave the machine back; with 100000 the same machine wrote
  400000 such lines and answered as before. Writing costs what it cost:
  20000 rows of thirty characters take 4.85 s in a window of 80 by 24
  under hvf, where 0.0.55 takes 4.82, and 100000 take 24.8 s, where it
  takes 25.0. The memory is the price: 100000 rows of thirty characters
  are 13 MiB, the heap of a world that was 5 MiB long is 33 with them,
  and that world is 34.0 MiB when it is saved, where it was 6.9, and 32.3
  with the window closed again, so the disk of 35 MiB that the tests'
  machines have no longer holds it. The screen of the first prompt,
  before there are windows, keeps nothing, as before. The manual says it
  under "The prompt", "Windows" and "Text in a window", whose transcript
  asks for the variable, and in a row of its table of what goes wrong;
  DESIGN.md has the decision under Windows. The host tests go back and
  forth in a terminal of three rows and hold its pixels against what the
  rows say: with rows written meanwhile, with a line that is read, with
  2, 0, NIL and no number in the variable and a smaller number under a
  window that looks back, a ring that grows and one that comes round, a
  terminal of one row, and the REPL itself; 17909 checks, in 82 s on the
  Mac where they took 80. The first session of `make test` types a form
  that prints sixty rows into the REPL's window by QEMU's keyboard, then
  Page Up, Page Down, Page Up and a line, and holds the pixels of the
  window's rows against the same letters drawn beside them, on all three
  machines of that session. `make test` passed on the Mac, the host tests
  and all nineteen boots; the container of Ubuntu was not run. Mistakes
  that were planted, one at a time, in copies of the tree, forty-nine:
  the window's first row off by one, a page that is a whole window, the
  two keys the other way round, a key that is handed on, a key that
  leaves the window looking back, rows drawn or pixels moved while it
  looks back, the place not moved with a row, or not held to the rows
  there are, the cursor drawn or not taken away or not put back, the
  spaces kept, the string not made blank, the limit one more and one
  less, 0 for all, a negative number and what is no number taken as they
  come, the ring's oldest place not moved, not brought round, its count
  not lowered, a row put or read past its end or from its start, a longer
  ring with the old order, or one place longer, a row that went still
  held, CLEAR keeping the rows, the place, the ring, the oldest place or
  the string, a character not kept, kept at the start of the row, or the
  wrong one, the row that is being written left out, the rows drawn from
  the last, or over what was there, a window that goes back before the
  first row or on past the last, rows not shown, a new row that keeps
  nothing, another default and another first ring. The host tests noticed
  all of them, and passed with a comment changed. Three of them they
  could not have noticed as first written, which is why they have a ring
  that grows while its oldest row is not at its start, a CLEAR with a row
  half written, and a count of the places that still hold something. By
  hand, at a kernel under QEMU: a terminal of the session's own, paged by
  QEMU's keyboard, with rows written under it, 3 and NIL in the variable,
  and CLEAR. A copy of the disk of Julio's machine as it stood that
  afternoon (0.0.55-8183adea, 1024 MiB), with a copy of
  `~/clara-work.dmg`: it took this system at once, made its world again
  of his text, 17 forms, the package that he had installed, his list in
  his order and two variables with their values, came up with one REPL
  window, and that window went back and forth by QEMU's keyboard as the
  session's does; the world that it saved is 7.0 MiB, and 1009 MiB of the
  disk are free. On Julio's own keyboard nothing was typed. What it left
  is in the issues: #144, how many rows are kept; #145, the world that is
  saved with them; #146, that nothing says when a window looks back;
  #147, the screen of the first prompt; and a line each on #134, the
  wheel, which has something to move here now, and on #99, since a window
  that changes its width has rows of the old one.
- **Parentheses in colours** (2026-11-24, version 0.0.57). What was typed
  at a REPL's prompt and what Emma showed was in one colour, and which
  parenthesis closed which was for the eye to count (issue #47:
  "parentheses should be matched using a variety of colors, to assist
  with authoring common lisp code. Also a phantom hint block cursor
  should appear at the starting matching parentheses for further
  assistance"). The parentheses that belong together are in one colour
  now, by their level, which is how many pairs a pair lies within: six
  colours from the outermost pair on, and from the first again for a pair
  that lies deeper, so that no two neighbours in a row of closing ones
  are alike. One that closes nothing is red. And the hint: while the
  character before the cursor is a closing parenthesis, at a prompt the
  one that was typed last, the one that opens it has a block under it in
  a paler shade, in whichever row of the window that is, also when it was
  typed lines ago. lisp/syntax.lisp is a new file of the world, the
  package CLARA.SYNTAX, and says which parentheses count: it goes through
  a text the way the reader does (kernel/lisp/read.c) and makes nothing
  of it, so one in a string, in a comment of either kind, between two
  bars, after a backslash or in `#\(` is none; and what it knows at a
  place of a text is a value that it goes on from, so a text is gone
  through in pieces and only as far back as it has changed. A terminal
  (lisp/terminal.lisp) echoes a line that is read for itself, where
  `clara.console:read-edited-line` wrote it to the window's stream. The
  listener says what the line goes on from while it reads one
  (`clara.listener:*begun*`), since only it knows what became of the
  lines before, and the terminal remembers where it drew each character
  of the lines that it read, the row by its number. Its rows keep their
  colours with what they say, so Page Up shows them as they were typed.
  And Backspace at the start of a row goes back to the last cell of the
  row above there, which it did not: the row that was finished is the
  one that is being written again. Emma (lisp/emma.lisp) keeps what is
  known at the end of each line above the cursor's from one drawing to
  the next, tells the lines that are still the same by the conses that
  the list of them shares with the one before, and goes through the
  lines in sight at every drawing. The colours are three variables,
  `clara.syntax:*colors*`, `*stray*` and `*hint*`, each colour its red,
  green and blue, and NIL does without. What it costs, under hvf: a
  drawing of Emma's window, 24 rows of lisp/net.lisp, takes 0.20 ms
  where 0.0.56 takes 0.08, and a key with its drawing 0.23 where it took
  0.12; a character typed at a prompt 0.016 ms where it took 0.009; and
  20000 rows of thirty characters written to a window take 5.1 s as
  before, with parentheses in them or without, since what is written is
  not gone through. The screen of the first prompt, before there are
  windows, shows none of this, and neither does the serial port. The
  manual says it under "Parentheses" in the chapter of the windows, with
  two transcripts, the colours and what `clara.syntax:scan` says of a
  text, and in "Keys", "Text in a window" and "Emma, the editor";
  DESIGN.md has the decisions under Parentheses. The host tests hold
  what lisp/syntax.lisp says against what SBCL's reader makes of the
  same text, through a table of their own that notes where each list
  begins and ends: 21 texts that were written to be hard, 4000 made of
  the characters that matter as they come, and the text of the editor
  after each of 700 keys, whose window is held against it cell by cell.
  In a terminal of ten columns and three rows they type lines and forms
  of several lines and look at every cell: the colours, the hint coming
  and going, a row that has moved up or out, Page Up and Page Down,
  Backspace across a row in a window that is full and in one that is
  not, what is written over what was typed, CLEAR under a hint, and the
  rings as they grow and come round. 18219 checks, in 85 s on the Mac
  where they took 83, and in 89 s under the SBCL of Ubuntu 26.04 in the
  container. The first session of `make test` asks a kernel about a text
  what the tests ask SBCL, types a form into the REPL's window and two
  lines into Emma's by QEMU's keyboard, with Enter and without, and holds
  the rows against the same letters drawn beside them in the colours of
  their levels, on all three machines of that session. `make test` passed
  on the Mac, the host tests and all nineteen boots; the boots were not
  run in the container. Mistakes that were planted, one at a time, in
  copies of the tree, 149: in what counts, a string or a comment or bars
  that are not known, do not end or end too soon, a backslash that is
  nothing, `#\(` that counts, a `#` that takes too much or too little,
  the level not going up or not coming down, the wrong one of two that
  open, a state that is changed or made anew, and the colours past their
  last, one off, or too few; in the terminal, a row's colours not kept,
  not moved, not let go or kept in the old order when the ring grows,
  what is written over keeping its colour, the hint not taken away,
  drawn while nobody reads, while the window looks back, in a row above
  the window or over what the cell says by now, the lines of a form
  forgotten, kept without end or the other way round, a place one line
  or one character off, the row above taken back without what it said,
  still kept, still counted or not drawn, and the listener saying
  nothing or saying it for good; in Emma, what is known kept too long or
  not at all, a line above that changed between two drawings, lines that
  do not end, the hint for the wrong character, in the wrong row or
  column, out of the window, and a row whose colours alone changed left
  as it was. The tests noticed all of them, and passed with a comment
  changed. Twelve of them got through at one time or another, eleven as
  the tests were first written and one after a test was changed. Eleven
  are noticed by tests that were written for them: a ring that grows
  while its oldest row is not at its start, a hint with the window
  looking back at a row that has a parenthesis in the same place, one
  for a line that fills its row, one whose cell is written over, one
  while nobody reads, CLEAR under a hint, a form of three lines, the
  cells of one line and no more, a line above Emma's window that changed
  between two drawings, and the places of what is open after lines that
  were gone through one at a time. The twelfth was a line of the code
  that nothing needed, which is gone, like a rule for `,@` that no text
  could tell from its absence. By hand,
  at a kernel under QEMU: the screens of a REPL with a nested form of
  six lines and of Emma on lisp/listener.lisp, looked at. A copy of the
  disk of Julio's machine as it stood that evening (0.0.56-f2288f36),
  with a copy of `~/clara-work.dmg`: it took this system at once, made
  its world again of his text, 17 forms, the package that he had
  installed, his list in his order and two variables with their values,
  and came up with one REPL window, where a form of two lines typed by
  QEMU's keyboard had its colours and its hint in the row above; Emma
  showed his `/galculator.lisp`, 322 lines, in them. The world that it
  saved is 7.1 MiB, and 1009 MiB of the disk are free. On Julio's own
  keyboard nothing was typed. What it left is in the issues: #150, the
  screen of the first prompt has no colours; #151, nothing says where the
  opening parenthesis is when it is out of the window; #152, nothing
  points from an opening one to the one that closes it; #153, Backspace
  at the start of a row at the first prompt; #154, which colours, and how
  the hint looks; and a line each on #77, since the hint goes by the last
  character for as long as the cursor is at the end of the line, and on
  #106, which can stand on what lisp/syntax.lisp knows of strings and
  comments.
- **Highlighting, cutting, copying and pasting** (2026-11-24, version
  0.0.58). Text that a window showed could be read and typed again, and
  nothing else (issue #48: "Let user highlight text and cut, copy, and
  paste across the window manager"). The pointer highlights it now: its
  left button goes down at one place, and the text from there to where
  the pointer is moved with the button held stands on a blue ground, as
  the text is read, over as many lines as lie between. Ctrl-C copies it,
  Ctrl-X cuts it, and Ctrl-V puts in what was cut or copied last, in the
  window that it was copied in or in any other: there is one such text
  for all of them, `clara.windows:clipboard`, a string that a program
  reads and sets. The window manager (lisp/windows.lisp) knows nothing
  of what a window says, so what it gives is the moves of the pointer: a
  window that asks (`:drag`, or `:events t :drag t` for a window that
  keeps what happens to it) is told where the pointer is while the left
  button is down that went down on its inside, also outside the window,
  once it is three pixels from where the button went down, so that a
  click is not a drag. A window that does not ask is told what it was
  told before. In a REPL window, and in any terminal
  (lisp/terminal.lisp), what is highlighted is two places in the rows,
  each row by its number, so it stays with its rows as they move up and
  while Page Up and Page Down are typed with the button held, which is
  how more than a window's worth is highlighted. Ctrl-C copies there
  while something is highlighted, and the highlight goes with that, so
  that the next Ctrl-C stops what the window computes, as the key always
  did with nothing highlighted; Ctrl-X copies too, since nothing that
  was written can be taken out; and Ctrl-V types what was copied, all of
  it, without the characters that are no text: a line of it that has an
  end is read as it stands, and its last waits for Enter. A row says now
  whether its line went on in the next one, in a third ring beside what
  the rows say and their colours, so a line that was too long for a row
  is copied as the one line that it is, with the spaces at the end of
  its rows. In Emma (lisp/emma.lisp) what is highlighted is the text
  from a mark to the cursor, which goes where the pointer goes, past the
  window's edges too; what is typed takes its place, Backspace and
  Delete take it out, a key that moves the cursor ends it, Ctrl-K cuts
  to the same text that Ctrl-X does, and Ctrl-Y is Ctrl-V. Jaid
  (lisp/jaid.lisp) copies the name that is picked, with its directory,
  at Ctrl-C, and Ares (lisp/ares.lisp) takes what was copied into the
  row of its address at Ctrl-V, as Emma does into its status row, a
  line of it. The end of a line that is highlighted shows as the cell
  behind the line. The ground is `clara.windows:*highlight*`, 48 64 112.
  What it costs, under hvf: 20000 rows of thirty characters written to a
  window take 5.1 s, as 0.0.57 takes, and so do 10000 lines of a hundred
  characters, each two rows of which the first goes on, with something
  highlighted or without; a move of the pointer that changes one row of
  what is highlighted takes 0.10 ms, and one that changes all 24 rows of
  a window 0.72 ms; 79977 rows that are highlighted are 3.3 million
  characters, put together in 60 ms; a hundred forms of twenty
  characters that Ctrl-V types are read and evaluated in 0.16 s; and one
  line of 20000 characters takes 2.9 s and is read as its first 4096,
  which is what a line that is typed was always held to (#164). The
  manual says it under "Highlighting, cutting, copying and pasting" in
  the chapter of the windows, with a transcript of the clipboard and of
  the colour, in "A window of your own" for `:drag`, and in "Keys", "Text
  in a window", "Emma, the editor", "Jaid, the file browser" and "Ares,
  the web browser"; DESIGN.md has the decisions under Highlighting,
  cutting, copying and pasting. The host tests move the pointer of their
  made-up screen: over two windows of which one asked for the moves,
  with a hand that is not still, onto the desk and onto the other
  window, with the window gone while its button is held; over a terminal
  of ten columns and three rows, where they look at every cell: dragged
  both ways, past what a row says and under the last row, with Page Up
  held, across a row that went on, by a tab and by a line that was
  typed, with rows written under the highlight and rows that are no
  longer kept, CLEAR, a line that is being read with its parentheses and
  its hint, and what a reader is handed when Ctrl-V types; and over
  Emma, whose text and window are held against the second editor of the
  tests, which learned the pointer and the three keys the slow way, a
  text in one string and a place a count of characters, over 700 keys
  and drags as they come, of which 66 had something highlighted and 41
  took it out. 18399 checks, in 84.7 s on the Mac where main takes 84.5
  with its 18219. The first session of `make test` presses and moves QEMU's
  mouse over a form in the REPL's window, lets go, copies it with Ctrl-C
  and types it again with Ctrl-V and Enter, and in Emma highlights a
  word of a line, cuts it with Ctrl-X and puts it back with Ctrl-V, and
  holds the rows against the same letters drawn beside them, some on the
  highlight's ground, on all three machines of that session. `make test`
  passed on the Mac, the host tests and all nineteen boots; the
  container of Ubuntu was not run. The first run of CI then failed in
  that session on x86_64: the step that looks at Emma's row after the
  button has come up read the window's pixels once, while Emma was
  drawing the row again, which the slower machine showed. It waits for
  the row now, like the steps around it, and so does an older step, of
  Page Up, which waited for the window's first row and then read its
  last, which the repaint may not have come to: with eight machines at
  once on the Mac one boot in eight failed there, and none of
  twenty-four since. Mistakes that were planted, one at a
  time, in copies of the tree, 91: in the window manager, the slack one
  less and one more or counted from the last place, the window still
  held when the button comes up or when it goes, a move that is none
  told, the place the wrong way round or counted from the screen's
  corner, every move kept, a move kept by a window that did not ask,
  what is no text copied, and a colour of four parts, of 300, or another
  when none is said; in the terminal, a cell that counts at its left
  edge, the row's number one off or without where the window is, no cell
  for the end of a line, a row that goes on highlighted as far as it
  says, copied with a new line or without its spaces, not kept as such,
  or every row kept as one, a row that was ended by a character, by a
  tab or by what was typed not said to go on, the third ring not grown,
  the ground always paper, the hint on the highlight's, a row drawn
  without it, what is written not highlighted, the rows not drawn again,
  the highlight left when it is copied, the key handed on, nothing
  copied over something, Ctrl-X not copying, Ctrl-V typing a Ctrl-C or a
  rubout, leaving a tab out, held to the limit, the wrong way round,
  handed on, or leaving the window looking back, a click that leaves the
  highlight, a button that comes up beginning anew, a row that says
  nothing highlighted, a place under the last row, the row that is being
  written with its spaces, a drag one way only, a move with no button,
  CLEAR leaving the highlight or the place, and the first or the last
  row copied whole; in Emma, the two ends the wrong way round, no new
  line or a line too many in what is copied, the text not said to have
  changed, the mark left when its text goes, when another text comes or
  where a form went wrong, the cursor behind what went, nothing said
  when nothing is highlighted, Ctrl-V, a character, a new line and a tab
  beside what is highlighted, Ctrl-X copying only, Ctrl-C cutting,
  Backspace taking a character more and Delete no highlight, an arrow,
  Page Up or Ctrl-K leaving the highlight, a key leaving the place where
  the button went down, a click leaving the highlight or putting the
  cursor between two characters, the status row beginning one, a place
  that is the character under the pointer, the end of a line not shown,
  a parenthesis without its colour on the highlight, the highlight not
  moved with the window's left edge, Ctrl-K's text the editor's alone or
  added to what somebody else copied, and all that was copied in the
  status row; Jaid copying a name without its directory, the way up, or
  saying nothing, and Ares taking all that was copied, or nothing. Five
  got through at first. One was a mistake that took the highlight away
  when the button came up, which the tests and the session could not
  see, since they copied before they let go: they let go first now, as
  a hand does. Three more have a test each since, a click that is on a
  character while a place is between two, a move with no button, and a
  window that keeps what happens to it and did not ask for the moves;
  and the fifth was a line of the code that nothing needed, which is
  gone. All 91 were noticed after that. By hand, at a kernel under
  QEMU: the screen of a REPL and of Emma with text highlighted across
  lines, looked at. A copy of the disk of Julio's machine as it stood
  that evening (0.0.57-a3f47944), with a copy of `~/clara-work.dmg`: it
  took this system at once, made its world again of his text, 17 forms,
  the package that he had installed, his list in his order and the
  variable that had changed, and came up with one REPL window, where a
  form typed by QEMU's keyboard and what it printed were highlighted by
  QEMU's mouse, copied, and typed again by Ctrl-V; his Galculator, which
  keeps what happens to its window and asked for no moves, opened as
  before; and in Emma on his `/galculator.lisp` the first two lines were
  highlighted and copied to the letter, the file left as it was. On
  Julio's own keyboard and mouse nothing was typed or moved. What it
  left is in the issues: #156, what a page says in Ares; #157, nothing
  is highlighted with the keyboard; #158, a double click, and all of a
  text; #159, the keys, and Ctrl-C in a REPL window; #160, the colour;
  #161, a window does not go on by itself while the pointer is held
  outside it; #162, the name of a package in Parker; #163, the screen of
  the first prompt; #164, a long line that is pasted; and a line each on
  #77, since a line at a prompt is still changed at its end and nowhere
  else, on #99, since the rows say where a line went on now, and on
  #149, whose double click is #158's.
- **The REPL remembers** (2026-11-25, version 0.0.59). A line that was
  typed at a REPL's prompt was gone once it was read, and a form was
  evaluated a second time by typing it a second time (issue #49: "Command
  history function, with up and down arrow lookup"). The lines are
  remembered now (lisp/terminal.lisp). While a line is read in a REPL
  window, the arrow up puts the line that was read before it at the
  prompt, as it was typed and in its colours, the arrow up again the one
  before that, as far back as the oldest, and the arrow down the line
  after, down to the one that was being typed, which is as it was left.
  So is every line that the arrows pass: what is typed into a line that
  came back stays in it until Enter reads one of them, and that one is
  the newest line from then on. What is remembered is lines, so a form of
  several lines comes back as those, the last one first. There is one
  list for all the REPL windows, as there is one world: a line that was
  typed in one window comes back in another, in a window that is opened
  later, and in one that sat at its prompt meanwhile, since the lines are
  the ones that there are when the first arrow asks. A line is not
  remembered a second time right after itself, and one that says nothing
  not at all; nor is a line that was given up, or one that a program
  read, where the arrows mean nothing. `clara.terminal:history` gives the
  lines, the newest first, and SETF makes other ones of them;
  `clara.terminal:*lines-kept*` says how many are kept, 1000 unless it
  says otherwise, and NIL for all of them. The list is in the heap, so a
  world that is saved has it, and the world that a newer system makes of
  the files begins without it. The line editor that every prompt shares,
  `clara.console:read-edited-line`, learned one thing for this: a
  function that it asks about a key that types no character, and whose
  line it puts in the place of the one that is there, by taking that one
  back a character at a time and typing the other. So a window echoes a
  line that comes back as it echoes one that is typed, and such a line
  holds what could have been typed and nothing else. What it costs, under
  hvf: a line of 40 characters comes back and goes again in 0.7 ms, one
  of 200 in 8 ms, one of 1000 in 0.15 s, and one of 4096, the longest
  that a prompt reads, in 2.3 s, for the two reasons that #164 gives for
  a long line that is pasted; remembering a line takes 23 millionths of a
  second with a thousand lines there; and a thousand lines of forty
  characters are 221 KiB of the heap. The screen of the first prompt and
  the serial port remember nothing and have no arrows, as before. The
  manual says it under "Windows", with the two keys, in "Keys", in "Text
  in a window", whose transcript reads and sets the lines, and in a row
  of its table of what goes wrong; DESIGN.md has the decisions under
  History. The host tests give the line editor a function of their own
  and look at what it sends to a stream; and in a terminal of ten columns
  and three rows they press the arrows and look at every cell: a line
  that comes back with its colours and its hint, the oldest and the
  newest that there is, the other keys that type nothing, a line that was
  begun, a line that was changed and left, one that was given up, one
  that a program reads, a line that is longer than a row in a window that
  is full, an arrow that is typed ahead, a line that was read in another
  window while this one sat at its prompt, the number of lines at 3, 0,
  NIL and what is no number, and lists that SETF refuses. Then the arrows
  among other keys as they come, 60 lines of up to 16 keys, against a
  second way of keeping the lines, a row of slots with a place in it:
  what is read, what is remembered, what the rows say and what the window
  shows have to be that second way's. 18467 checks, in 84.6 s on the Mac
  where main takes 84.5 with its 18416; the new ones take 0.45 s of that.
  The first session of `make test` presses the arrows of QEMU's keyboard
  in the REPL's window: up twice, down, up again and Enter, which reads
  that line a second time; then a line that is begun, left for the one
  before it and come back to, which goes on from where it was; and asks
  for the lines at the serial port, on all three machines of that
  session. The session of the world that came back asks for them again,
  and has the arrow up and Enter read the newest of them in the window
  that the start opened; and the session of the upgrade asks before it,
  where there are seven, and in the world that the newer system made,
  where there are none. `make test` passed on the Mac, the host tests and
  all nineteen boots, before the session of the upgrade had its two
  lines, and that boot passed by itself with them; the container of
  Ubuntu was not run. Mistakes that were planted, one at a time, in
  copies of the tree, 46: in the line editor, the old line left where it
  was, or one character of it, as many taken back as the other line is
  long, the other line's first character over and over, or one character
  short, the function asked with an empty line, with the wrong key, about
  every key, or when there is none, a line with nothing in it taken for
  no line, no rubout for what is taken back, and a tab that comes back as
  a tab; in the lines, another number, one line less and one more than
  may be kept, the newest going in place of the oldest, 0 and a negative
  number taken as they come, the list itself handed out or kept, given
  lines not held to the number, what is no string taken, the lines gone
  when a list is refused, SETF giving something else, a line that says
  nothing or a line of spaces remembered, a line remembered right after
  itself, or never again once it was typed, or as another string only,
  the newest put last, and no limit; in the arrows, the two the other way
  round, the arrow left taken for the arrow up, any key past the arrow
  down taken for it, the lines asked for at every arrow or when the
  prompt is written, the line that is left forgotten or not kept, either
  way, an arrow with no line to go to kept all the same, a program's line
  with arrows, a line not remembered, and the line before it remembered
  in its place. The host tests noticed all of them, and passed with a
  comment changed. Four were planted at a kernel as well, for the first
  session to notice: the arrows the other way round, a line that is not
  remembered, and an arrow down that forgets the line that it left, or
  does not keep it. The last of them got through the session as it was
  first written, which never went up again after it had gone down; it
  does now, and notices all four. By hand, at a kernel under QEMU: a form
  of three lines read again with the arrows, three presses and Enter for
  each of its lines; a line of 200 characters brought back over three
  rows of a REPL's window after a short one had come and gone, looked at;
  the number of lines at 2, at 0 and at what is no number, and two lists
  that SETF refuses; the arrow up at the first prompt, which does
  nothing, and the three bytes of an arrow on the serial port, which type
  `[A` into the line. A copy of the disk of Julio's machine as it stood
  that night (0.0.58-b49e5bcd), with a copy of `~/clara-work.dmg`: it
  took this system at once, made its world again of his text, 17 forms,
  the package that he had installed, his list in his order and the
  variable that had changed, and came up with one REPL window and no
  lines; there a form typed by QEMU's keyboard was read again by the
  arrow up and Enter, and a second one by up, up, down and Enter, each
  remembered once; his Galculator opened as before. On Julio's own
  keyboard nothing was typed. What it left is in the issues: #166, an
  arrow key on the serial port types `[A` into the line; #167, no line
  comes back at the first prompt; #168, the lines are not written down,
  and a world that is made again has none; #169, one list for all the
  windows; #170, how many lines, and which; #171, a form of several lines
  comes back a line at a time; #172, nothing finds a line by what it
  says; and a line each on #77, since a line that came back is changed at
  its end like any other, and on #164, since a long line comes back at
  the pace at which one is pasted.
- **The letters of a window** (2026-11-25, version 0.0.60). A font has been
  a family at a size, bold, italic, underlined or struck through, since M18,
  for whatever draws, and Ares writes a page that way. The windows that are
  grids of text had none of it: the REPL's, Emma's, Jaid's and Parker's were
  cells of the console's letters, 8 by 16, and the families were two (issue
  #51: "Add more system fonts, bold, italic, underline, strikethrough, font
  sizes, etc."). Those windows are written in any font now, and there are
  three families. Text in cells is a way of drawing beside a line of text
  (lisp/draw.lisp, lisp/type.lisp): `clara.draw:draw-cells` draws a string a
  character to the cell, and `cell-width` and `cell-height` say how large a
  cell is, the console's without a font, and with one as high as a line of
  it and as wide as the widest of the characters from the space to the tilde
  moves on, which in Mono is every character's width. A character stands in
  the middle of its cell and is cut at the cell's edges, so that one cell
  can be drawn again and the cells beside it stay as they are, which is how
  a window draws. The terminal, Emma, Jaid and Parker draw through that,
  each in the font that its window was opened in, and a window is as large
  as its cells. `:font` says the font of one window, through
  `clara.terminal:open-terminal` or `clara.windows:launch`, and
  `clara.windows:*text-font*` the font of every window that is told nothing:
  a list of what `clara.type:font` is told, or a font, or NIL for the
  console's letters. `clara.windows:*font*`, for the bar and the titles, is
  said the same way now, with a style when one is wanted. As the system
  comes the new variable is NIL, and the windows are in the console's
  letters as they were; a window keeps its font for as long as it is open;
  and a font that cannot be had is said on the serial port, and the window
  opens in the console's letters. The third family is Serif: four files of
  Charter, 145 KiB together, with the Latin letters of western Europe. Their
  table says how far the letters reach below the baseline as that distance,
  where a number below nought is meant, and the reader takes either. So a
  system has 47 files where it had 43, and the report's line is `type: 12
  files of outlines came with the system, for the fonts Sans, Mono and
  Serif`. One thing changed for the console's letters as well: a cursor that
  is taken away in a terminal draws its cell again from what the row says,
  where it painted two rows of paper, since its bar lies over the foot of a
  letter there, and a `g` of a font has one. The manual says it under
  "Fonts", with a section "Text in cells" and its transcript, under
  "Windows", with "The letters of a window" and its transcript, in what it
  says of Emma, of Jaid and of a terminal, in a row of its table of what
  goes wrong, and in its lists of names; DESIGN.md has the decisions under
  "The letters of a window". What it costs, under hvf: 240 lines of 79
  characters, written to a terminal of 80 by 24, take 60 ms in the console's
  letters, 70 in Mono at 13, 90 in Mono at 16, and 100 in its italic, most
  of whose letters are cut at their cells, and in Serif at 16; and how wide
  the cells of a font are is found in under 10 ms, once for a font at a
  start. The host tests hold a string in cells against a rule of their own
  at every pixel, on a surface and around it, in the console's letters, in
  two fonts of one width, of which the italic has letters that reach over
  both sides of their cells, in one whose letters differ in width, with a
  line under it, and in Serif with a line under it and through it; in fonts
  that they make up, for a line under the text that lies below its cells,
  for the room between two lines, for letters that are higher and reach
  lower than their lines, and for the widest character at either end of the
  ones that are asked; a cell that is drawn again by itself, which changes
  nothing; the four files of Serif against what FreeType reads of them, to
  every point of every outline, and a descent of either sign. Then a
  terminal of ten columns and three rows in Mono at 15 pixels, bold, some of
  whose letters reach out of their cells: what is written and what moves up,
  what Page Up brings back, a line that is typed with its parentheses in
  their colours and the hint in the row above, Backspace across the start of
  a row, the cursor over a letter with a foot, what the pointer highlights
  by those cells, and what Ctrl-C copies; a terminal that is told nothing
  and one that is told NIL; the REPL at the size that its font gives it, by
  the variable and by `:font`. And Emma, Jaid and Parker in that font, each
  cell against the text, with clicks and drags at pixels where the console's
  cells would be other ones, a text that moves by one row either way, and a
  question in the status row. 18608 checks, in 87.8 s on the Mac where main
  takes 85.5 with its 18467: the new ones take 1.7 s of that, and the four
  files of Serif held against FreeType a quarter of a second more. The first
  session of `make test` opens a terminal in Mono and in Serif, bold, italic
  and underlined, and counts the pixels of its window that are the ink's and
  the ones that lie between that and the paper, which have to be the numbers
  that the same forms give under SBCL; it launches the REPL by what the
  variable says, Emma by `:font` and Jaid by the variable again, and closes
  each by its own key. The session of the world that came back opens a
  terminal in a font that came back with the world. `make test` passed on
  the Mac, the host tests and all nineteen boots; the container of Ubuntu
  was not run. Mistakes that were planted, one at a time, in copies of the
  tree, with the host tests after each, 133: 31 in what lisp/type.lisp
  gained, 7 in lisp/draw.lisp, 9 in lisp/windows.lisp, and the rest in the
  four windows, where every place that asks how large a cell is was given
  the console's 8 or 16 in its turn, 49 places, and every place that draws
  the console's letters. Seventeen got through the tests as they were first
  written, and each has its test now: the widest character at either end of
  the ones that are asked; a letter that reaches over the top of its cell,
  over its foot, or over its left side and no other; a line through the text
  that lies above the cells; a row with the feet of letters in it that moves
  up, whose place has to be blank to its last row of pixels; the pointer in
  the last row of pixels of a cell, in a terminal and in Emma, and at a
  place across that is another cell by the console's; the middle of a cell
  that is 12 pixels wide, where the tests' cells of 9 have theirs at the
  same 4 as the console's 8; a text in Emma that moves by one row, and one
  whose line reaches the last cell; a click in Jaid's last row of names; and
  a row of Parker's list that is not the one that is picked. Two showed a
  test in the code that nothing needed, of a line that lies wholly outside
  its cells, and those are gone. Three change nothing that can be seen: a
  width that is kept and never read, and the width and the height of what is
  made blank when a line is taken back across the start of a row, which is
  blank by then. The first round counted seven of the seventeen as noticed
  that were not: every run of the host tests prints a line with the word
  error in it, from a file that is there to fail, and the script that plants
  took any such line for a finding. It goes by the tests' own word now.
  Eight machines at once on the Mac, the first session on x86_64 and on
  emulated AArch64 and the session of the world that came back on both: 24
  of 24 boots pass. By hand, at a kernel under QEMU: seven terminals side by
  side with the same four lines, in the console's letters, in Mono at 13, at
  16, bold at 15 and italic at 14, in Sans at 12 and in Serif at 15, looked
  at as a picture: Mono reads well from 15 pixels on and is paler than the
  console's letters at 13, the italic's cuts do not show, and Sans and Serif
  are spaced, a letter to the cell. And a copy of the disk of Julio's
  machine, which ran 0.0.59-598173c4, took this system at once, with its 17
  forms, its package, its list and its variable, opened Galculator, and
  opened a REPL in Mono at 16 pixels, which on a screen of 800 by 600 has 75
  columns and lies over the right-hand edge when it is not the first window
  (#183). Not tried: UTM, and a keyboard of flesh. Found on the way, and not
  put right: a thread that is stopped while it reads the disk leaves every
  read after it refused, Ctrl-C at a prompt among the ways (#174). What it
  left, as issues: #175, the windows of text open in the console's letters
  until they are told a font; #176, a window keeps the font that it was
  opened with; #177, letters of more than 16 pixels are cut off in the bar,
  the list and the titles; #178, a letter that leans out of its cell is cut
  at the cell's edge; #179, Sans and Serif come out spaced in a window of
  text; #180, the letters of a page in Ares are Sans, whatever is said;
  #181, Serif has the Latin letters of western Europe and no others; #182, a
  terminal has one font for all that it says; #183, a window as wide as the
  screen has room for lies over its edge when it is not the first; and #174,
  the disk that a stopped thread leaves refusing, which is a bug and was
  always there.

- **A deployment that waits and tries again** (2026-11-25, issue #102; the
  system is as it was, and so is its version). The website's workflow
  uploads the site as an artifact of its run, and its last step, the
  deployment, asked GitHub for the run's artifacts a quarter to half a
  second later and gave up when the one named `github-pages` was not among
  them. In the workflow's first 28 runs it always was. In the 28 since, it
  was not ten times, six of them in the last nine runs and the last three
  one after the other, so that 0.0.60 was published an hour and forty
  minutes after its merge. Nothing here had changed: the same two actions,
  asking as soon after the upload as before. GitHub's list is behind, and
  for everybody (actions/deploy-pages#451, where others measured it up to
  six seconds behind in one repository and 46 seconds once in another).
  Now the deployment waits ten seconds, is tried again thirty seconds
  after it failed, and a third time a minute after that, and only the
  third try fails the job. And the artifact is named after the attempt of
  its run, `github-pages-1`. A run that is started again keeps the
  artifacts of its attempts, and both times that a failed job was run
  again here, for 0.0.49 and for 0.0.60, the second attempt was given a
  list of one artifact and published it: the first attempt's, minutes
  old, its own not being listed yet (the number in the deployment's log
  is the first attempt's). After a wait both would be listed, and the
  deployment stops at two of one name. Checked: the file as YAML, its
  twelve steps read back; what `outcome`, `continue-on-error`, the
  `success()` that an `if` begins with and `github.run_attempt` mean, in
  GitHub's documentation; in the sources of both actions at v5, that the
  name is only what the list is searched by, the deployment being made
  with the artifact's number; and a repository that deploys an artifact
  of another name with the same two versions (mozilla/addons-server, its
  run 45674407321). Not tried, since nothing of that workflow can be
  before the merge: any of it running. No linter read the file. The first
  run is the one that this merge starts, which publishes 0.0.60-756088c7
  once more. What it left is issue #185: the wait and the two further
  tries are there for GitHub's list alone, with numbers that were picked,
  and go when the deployment asks more than once or takes the artifact's
  number.

- **Volumes** (2026-11-25, version 0.0.61). A machine with a second disk
  had a second volume that a variable reached, `clara.fat:*volume*`, set
  or bound at a prompt, and Jaid listed the volume that the variable
  held and no other (issue #52: "Be able to select other volumes in Jaid
  and the ability to copy/move files between volumes. Being able to drag
  and drop files between volumes."). Now a name says which volume it is
  on, by a number and a colon before everything else: `"2:/mine.lisp"`
  is on the second, in the order of the boot report, whatever the
  variable holds and in every thread, and a name that says nothing is
  where it always was. The file system reads that part of a name
  (lisp/fat.lisp, `the-volume`), so OPEN, LOAD, PROBE-FILE, DIRECTORY
  and DELETE-FILE take such names as they stand, Emma opens and saves a
  file of the second volume when she is given its name, and what was
  copied in one window is a name that means the same file in every
  other. The language has two functions more, in CLARA:
  `(clara:volumes)`, the volumes that there are, each as the name of its
  first directory and what is known of it, how large it is, whether the
  machine was started from it, whether it is the one for the names that
  say nothing, and whether it cannot be written; and `(clara:copy-file
  from to)`, a file that holds what another holds, byte for byte, text
  or not, on its own volume or on another, in place of one that was
  there, and never onto itself, by whichever two names. In Jaid the
  volumes are a list above the first directories: the way up from the
  first directory of a volume leads there when the machine has more than
  one, with each volume's size and words for the system's, for the one
  that `/` is and for one that cannot be written, and Enter goes into
  the one that is picked. Ctrl-V puts a copy of the file whose name was
  copied last into the directory that is listed, Ctrl-X is Ctrl-C for a
  file that Ctrl-V is to move, and where a file of the name is already
  the last row asks before anything is replaced. And the pointer carries
  a file: moved with its button held on a name, it is said to carry it,
  and let go on a directory, in that window or in another window of
  Jaid's, the file is put there, a copy of it on another volume, and the
  file itself on its own. That is a thing of the window manager's now
  (lisp/windows.lisp): `(clara.windows:carry window text)` is what a
  program's window has the pointer carry, a text, while its button is
  down, and a window that was opened with `:drop` is told what was let
  go on it, and where. A name in Jaid is opened when the button comes up
  on it, and no longer when it goes down, since what can be carried
  cannot be opened by taking hold of it. A machine with one volume shows
  what it showed. DESIGN.md has the decisions under "Volumes, and a file
  that goes from one to another"; the manual says it under "Files", "A
  disk of your own", whose transcripts are by such names now, "Jaid, the
  file browser", "A window of your own", with a transcript of what the
  pointer carries, in three rows of its table of what goes wrong, and in
  its lists of names. The host tests have two volumes on one disk of
  their own making: names of every kind looked up on both, with the
  variable holding the other volume, none, and one of an earlier start;
  files written, deleted and directories made by such names; a volume
  that is not there, to each function; files copied both ways, within a
  volume, onto other files and into the place of one in their own
  directory, one of 3000 bytes that are no text, and one with nothing in
  it; every pair of the names that the two volumes then hold against
  whether they are one file; what each volume holds afterwards, read
  without the file system; what the language is told of the volumes,
  with clusters of four sectors on one; a second disk that cannot be
  written, which is copied from and not to; a world that is to be saved
  under a name of another volume, which is refused; and a disk that
  stops at each request of a copy in turn, after which the file that was
  copied is whole and the other is what it was or what it was to be. The
  window manager is held to what three windows are told, one that takes
  what is let go, one that does not, and the one that it was carried
  from, with the pointer let go on each, on a band and on the desk, and
  to a window that keeps what happens to it, whose program cannot have
  the pointer carry anything while it has a button to take. Jaid is
  driven on two directories of the host's that stand for two volumes:
  the list of them and what its rows say, the way up and back, Ctrl-C
  and Ctrl-V with the question and both answers, Ctrl-X and Ctrl-V, what
  is refused and in which words, a file that the machine has no memory
  for, and the pointer of the made-up screen, which takes a name from
  one window to the other, to a directory of its own window, to the way
  up, and back into its own row. 18785 checks, in 87 s on the Mac, where
  main takes 86 with its 18678. `make test` has a twentieth boot,
  aarch64-volumes (tools/volumes.txt, 13 s on the Mac), in the world
  that the first AArch64 session saved, with a second disk: it asks
  which volumes there are, writes, reads, loads and finds files by names
  that say their volume, copies one that is no text to the other volume
  and holds the two against each other by their sums, is refused a copy
  onto the same file and to a volume that is not there, opens a file of
  the second volume in Emma and saves it there, and then has two windows
  of Jaid's, one on each volume, where QEMU's mouse carries a file from
  the one and lets it go on the other, and on a directory of its own
  volume, Ctrl-X and Ctrl-V move one to where a file of that name is
  already, with the question answered, and the way up lists the two
  volumes; the host's checker looks at both volumes afterwards. The
  manual's transcripts of a disk of one's own and of what the pointer
  carries are typed at its two boots. `make test` passed on the Mac, the
  host tests and all twenty boots, and in a container of Ubuntu 26.04,
  CI's release, where the new boot takes 17 s and fsck.fat finds both of
  its volumes in order. Mistakes that were planted, one at a time, in
  copies of the tree, with the host tests after each, 87: 27 in what
  lisp/fat.lisp gained, 11 in lisp/windows.lisp and 49 in
  lisp/jaid.lisp. Six got through the tests as they were first written.
  Five have their test now: two names that come to the same place of two
  directories, which are two files; a name that says its volume while
  the variable holds no volume of this start; how large a volume is
  whose clusters are more than a sector; a size in KiB; and a text of
  two lines that is let go, which is a name as far as its first line.
  One showed a condition in the code that nothing needed, the longest of
  several volumes that a name could begin with, and that is gone. Two
  change nothing that can be seen. One of the six had counted as
  noticed: the one check that failed in its run was of a sound card,
  which reads the card's last line before it is all written, once in 80
  runs with seven at a time (#195). And six in lisp/boot.lisp, which
  SBCL never loads, each built in a copy of the tree and booted: the
  session of the volumes noticed five, and the first session the sixth.
  The first whole `make test` of this version failed at x86_64-power
  with the machine's last line in its log: tools/boottest.sh looked at
  the log and then at the machine, which had said the line and gone in
  between. It looks at the log once more now when a machine that turns
  itself off is gone; with five seconds put between the two looks, the
  boot failed the same way every time before that and passes after. A
  copy of the disk of Julio's machine, which ran 0.0.60-756088c7, with a
  copy of his work disk, took this system at once, with its 17 forms,
  its package, its list and its variable. His own `copy-file`, in
  `init.lisp`, which binds `clara.fat:*volume*` around
  `clara.fat:read-file` and `write-file`, and the commands of his
  launcher that push and pull two files with it, did what they did, and
  so did the two that load a file from either volume; Galculator opened.
  That machine has three volumes, the third being this build's own disk,
  which `tools/run.sh` hands a machine with a newer build: Jaid lists it
  as `3:/ 33 MiB, cannot be written`, and a copy to it says `the disk
  00:06.0 cannot be written`. Found on the way, and put right: a file
  that the machine has no memory for is no error to the language but a
  STORAGE-CONDITION, which nothing that takes errors takes, so Jaid's
  thread would have ended and its window gone; it says `... is not
  copied:` and the machine's words in its last row. Not tried: UTM, a
  keyboard and a mouse of flesh, and a file of more than some hundred
  KiB. What it left, as issues: #187, a volume is named by its number
  and not by its label; #188, a directory is not copied, moved or
  carried; #189, what is let go is copied to another volume and moved on
  its own; #190, the pointer shows nothing of what it carries; #191, no
  window but Jaid's takes what is let go on it; #192, a window of Jaid's
  does not notice what another one did; #193, a file is copied through
  memory, whole; #194, the way up to the volumes is there only on a
  machine with more than one; and #195, the check of the sound card's
  last words.

- **Dependabot** (2026-11-25, issue #53; the system is as it was, and so
  is its version). .github/dependabot.yml has Dependabot look at the
  actions that the two workflows use, every Friday, and open a pull
  request when one of them has a newer version than the workflow names:
  the lines that Julio's other repositories have for it. Actions are the
  one thing here that it can read. The tools in Python use what Python
  comes with, there is no Dockerfile and no submodule, and the fonts and
  the list of roots are files. The four actions are named by their major
  version and each is on its newest, `actions/checkout` and
  `actions/upload-artifact` on 7, `actions/upload-pages-artifact` and
  `actions/deploy-pages` on 5, so the merge opens no pull request, and
  the first one comes with the next major version of one of them. Its
  pull requests carry `chore`, where Dependabot would otherwise make two
  labels of its own in the repository. CI tries a newer action of ci.yml
  on such a pull request; one of site.yml is first run by the Website
  run that its merge starts. Checked: the file read back as YAML, and
  its entry the same as the one in those repositories, where Dependabot
  has opened pull requests with it, but for the label; what `labels` and
  a `directory` of `/` mean, in GitHub's reference for the file; the
  newest release of each of the four actions, asked of GitHub; and what
  the tools in Python import. Not tried, since Dependabot reads the file
  on main: Dependabot itself. What it left is issue #198: with an action
  named by its major version, the releases in between run here without a
  pull request.
- **The directives of FORMAT** (2026-11-26, version 0.0.62). FORMAT knew
  five directives, `~A ~S ~D ~%` and `~~`, with nothing between the tilde
  and the character, and refused every other control string in the words
  of Julio's issues #56, "FORMAT does not know the directive #\2 in
  \"~23@a\"", which his calculator said, and #81, "FORMAT does not know
  the directive #\{ in \"~{~a:~10t~a~%~}~%\"". Both strings give what
  they should now, and so does the rest of what the standard has for
  FORMAT, as far as the system has the objects to write: parameters
  (numbers, a character after a quote, `V` for an argument and `#` for
  how many are left) and the two modifiers; `~A ~S ~W` in fields; `~D ~B
  ~O ~X` with widths, signs and commas; `~R` in any radix, in words (`~R`,
  `~:R`) and in Roman numerals (`~@R`, `~:@R`); `~C`; `~% ~& ~| ~~` so
  many times, and a tilde at the end of a line; `~T`, to a column; `~*`,
  which says which argument comes next; `~?`, another control string;
  `~(` to `~)`, the case of letters; `~[` to `~]`, one part of several;
  `~{` to `~}`, again and again, in its four kinds; `~^`, which leaves;
  `~P`; and `~<` to `~>`, a field with its parts spread out. What ERROR,
  WARN and SIGNAL say is written by the same directives.
  It is a file of the world, lisp/format.lisp (the package CLARA.FORMAT,
  which exports nothing), the fourth that a machine loads, some 860
  lines: a control string is taken apart into strings and directives,
  with what stands between a `~[`, `~{`, `~(` or `~<` and its end inside
  the directive, and gone through; the text is made in a string stream
  and handed over whole. The five stay in C and cost what they did:
  `%FORMAT` gives the character that it stopped at when a control string
  has more than the five, FORMAT in lisp/boot.lisp then asks the function
  that the file handed over (`clara:provide-format`, a new name in
  CLARA), and until the file is loaded the five are all there is, with
  the error that there always was. A condition's text, which C makes,
  takes the same way (`format_in_lisp`, kernel/lisp/builtin.c): C calls
  FORMAT. Nothing of what an object is has changed, so an image's number
  has not. DESIGN.md has what was decided ("The directives of FORMAT"),
  the manual a chapter with a table of them ("Text by a pattern").
  What it does not do: `~F ~E ~G` and `~$`, since there are no numbers
  with a fraction (issue #200; they are there since 0.0.108, "Numbers
  with a fraction, written by a pattern" below), and the pretty printer's `~_ ~I ~/ ~:T`
  and `~<` to `~:>`, since there is none (issue #201; they are there
  since 0.0.180, "The pretty printer" below); they are refused
  as an unknown directive is. `~T` counts from where a call began to
  write when the call did not begin the line, because a stream does not
  know its column (issue #202). `~B ~O ~X` and `~R` write what is no
  integer as `~A` does, with the integers inside it in tens, where
  Common Lisp writes those in the radix, because the printer has no
  `*print-base*` (issue #203; they are in the radix since 0.0.155, "The
  printer goes by its variables" below). A control string is a string: no function,
  and no FORMATTER to make one (issue #204; both are there since
  0.0.126, "A function where a control string goes, and FORMATTER"
  below). And `~(` knows the letters
  that `char-upcase` knows, which are those of ASCII (issue #205). A loop
  whose body takes no argument, `(format nil "~{x~}" '(1))`, goes round
  until Ctrl-C or until the memory is full, as in any Common Lisp.
  What it costs, at a kernel that the Mac runs itself: ten thousand
  calls of `(format nil "~A, ~A, ~A" 1 2 3)` take less than a hundredth
  of a second, as before, since the five are C's; of `(format nil
  "~{~A~^, ~}" '(1 2 3))` 70 milliseconds, seven millionths of a second
  a call; of `(format nil "~10A|~5D" "abc" 42)` 40; and of `(format nil
  "~:D" 1234567)` 20. A control string with a sixth directive is taken
  apart at every call, and nothing is kept of it.
  How it was checked. SBCL's own FORMAT is the second opinion, the piece
  of the tests that nobody here wrote. tools/format.txt, 157 forms of
  which 46 are refused, is answered three times, by the file under SBCL
  to the letter, by SBCL's FORMAT, and by a kernel (aarch64-format, the
  twenty-first boot of `make test`, four seconds in the world that the
  first AArch64 session saved): the kernel gave the file's answers at
  its first boot, to every form. The host tests also give both sides ten
  thousand control strings that chance writes, with every directive but
  `~W`, three deep, and arguments that fit; three hundred thousand of
  them were run once by hand and came to no difference, with 6512
  refused by both. Writing those found, in the order in which they
  came: a loop with nothing in it but a tilde at the end of a line,
  which has a body and was taken for one that has none; an argument
  that was to be a control string or a list, and that SBCL does not
  look at when the loop never goes round; a body that came as an
  argument and was never gone through, so that the loop did not end,
  which was a mistake of this file's and not a difference; and three
  times a piece of the generator's own that took fewer arguments than
  it was given. Where the file is not SBCL on purpose it is asked
  alone: the nine directives that are left out, what is no integer in
  a radix, a list that is asked for before the loop, and a number that
  is asked for where it is not used. tools/session.txt has, on all three
  machines, a control string with six directives, a `~&` on a stream in
  the middle of a line, a condition whose text needs the file, at a
  HANDLER-CASE and at the top, and `~F` refused; the manual's chapter is
  typed at its two boots; and a text of the self-test asks for a
  condition with an unknown directive, which is answered alike before
  the file is loaded and after, and with a collection at every safe
  point. Eighty mistakes were planted in the file, one at a time, each
  in a copy of the tree, with the host tests cut after the section: 71
  were noticed, and the nine that were not were things that no form had
  asked about (a parameter left out at the end, a `V` that finds NIL, a
  least padding below nought, `~@*` without a number, what a `~:@{`
  leaves of the arguments, a `~^` with a parameter in a body that came
  as an argument, three parameters of `~^` of which two are the same,
  and the two numbers of a `~:;` in a field). The transcript has eight
  forms more for them, and all eighty are noticed. Seven more were
  planted in the kernel's side (kernel/lisp/builtin.c, lisp/boot.lisp),
  each built and booted, and all seven were noticed: three by the new
  text of the self-test as the kernel started, four by the first
  session.
  A copy of the disk of Julio's machine, which ran 0.0.61-4d08143c, with
  a copy of his work disk beside it, took the build at once and came up
  as 0.0.62 with its 17 forms: his own `ls` and `print-columns`, the six
  commands that push, pull and load his two files, and his calculator,
  loaded, launched and clicked, did what they did before, and the two
  control strings of his issues gave their text there.
  `make test` on the Mac, the host tests with 29241 checks (18785
  before; the two minutes that they are given are no nearer: 88 seconds
  with the new ones and 88 without) and all twenty-one boots, and the
  same in a container of Ubuntu 26.04, CI's release, whose SBCL is 2.6.0
  where the Mac's is 2.6.10 (950 seconds there; the new boot 7, and the
  boot that collects at every safe point 213).

- **The clock** (2026-11-26, version 0.0.63). The window manager's bar
  says the day and the time at its right-hand end, `Thu Nov 26 00:52`, as
  Julio's issue #57 asks: "Time and date on the window manager, perhaps on
  the top bar, far right". What the system is, which stood at that end,
  stands before it, 16 pixels away, and a screen with room for one of the
  two has the clock. The words are a function's: `clara.windows:*clock*`
  holds one that makes a string of a time, the seconds since 1900 began in
  Greenwich, or the name of one, which is `clara.windows:day-and-time` as
  the system comes; NIL is a bar without a clock. A thread of the window
  manager's own, named `clock`, asks the function every second and has the
  bar put together again when it says something else, which the system's
  own does once a minute. A function that fails leaves the bar without a
  clock and is said to have failed once, on the serial port; one that
  never comes back costs the clock and nothing else, since nothing but
  that thread calls it.
  The time is the one that there was, the firmware's clock in the handoff
  and the ticks since, which is Greenwich's. Where the machine stands is
  `clara:*time-zone*`, a new name in CLARA: the hours that the place is
  behind Greenwich, as Common Lisp counts a time zone, 0 until somebody
  says otherwise. The language has `decode-universal-time` and
  `get-decoded-time` for it (lisp/boot.lisp), which go by that variable
  when they are told no time zone. The time zone stays with a world that
  is saved, and goes across an upgrade in the account of the world that
  leaves (`(:time-zone 5)`, lisp/system.lisp), since every newer build
  that `make run` hands a machine makes its world anew. Nothing of what an
  object is has changed, so an image's number has not. DESIGN.md has what
  was decided ("The clock"), the manual a section ("The clock") with what
  to type.
  What it does not do. A time zone is a whole number of hours, there being
  no ratios (issue #209, done in 0.0.312),
  and it is the same number in summer and in
  winter until it is changed by hand (issue #208). Nothing puts a
  time together: there is no `encode-universal-time` (issue #210). A
  machine that is paused counts no time and is behind afterwards, by eight
  seconds after eight seconds of QEMU's `stop`, until it is started again
  (issue #207): the firmware's clock is read once. And what the clock
  says, the hour of twenty-four, no year, no seconds, and that it stands
  after the system's name, were picked here and are Julio's to change
  (issue #211).
  What it costs, at a kernel that the Mac runs itself: the system's clock
  makes its words in 10 millionths of a second, and a thousand times told
  with other words each time, the bar put together again every time, take
  70 milliseconds. So the thread costs a hundred thousandth of each
  second. `decode-universal-time` takes 0.2 millionths.
  How it was checked. SBCL's own `decode-universal-time` is the second
  opinion on the one in lisp/boot.lisp, which SBCL never loads: the host
  tests read the definition out of the file into a package where the name
  is another symbol, and give both the edges in every time zone, the days
  around six ends of February and of a century, and twenty thousand times
  that chance picks; a million and a half were given once by hand, with
  every day of four hundred years among them, and came to no difference.
  Seven texts of the self-test have the same at every boot, walked,
  compiled and translated. The window manager's tests have no thread for
  the clock: they tell the time themselves, a time of their choosing, and
  hold every pixel of the bar against a rule of their own, in the
  console's letters and in letters of outlines, at the five widths at
  which something comes or goes, under the pointer, beside a window, with
  the launcher's list open, after a stop and in a world that came back.
  That the thread wakes by itself is tried where the time is real, in the
  world that each of the three machines saved and started again, which
  has one thread more than it had: tools/resumed.txt gives the window
  manager another clock and waits for the bar's words to be that clock's
  with nobody telling it, gives the system's own back, and holds the
  pixels of the bar against the day and the time. tools/session.txt takes
  a time apart and asks the clock for two times, which waits for nothing;
  tools/upgrade.txt sets the time zone before its upgrade and finds it
  after; and the manual's section is typed at its two boots. The firmware of QEMU's two machines says no time zone,
  2047 in the word for it, which a temporary line in the handoff printed
  on both.
  Forty-six mistakes were planted in the three files, one at a time, each
  in a copy of the tree, with the host tests cut after the section that
  the mistake belongs to. Of the first forty-five, 44 were noticed; the
  one that was not was the words that RESUME forgets, which START forgets
  once more when it runs, so a world that comes back on a machine without
  a screen has a test now, which notices. The forty-sixth is the same
  line in START, and nothing can notice that one: STOP and RESUME have
  forgotten the words before it, as they have the windows and the rest of
  what START begins with. Two checks that had noticed by ending the run,
  one of them after its two minutes, fail in seconds now. Nine more were
  planted in the system itself, each copy built and booted: three were
  noticed by the new texts of the self-test as the kernel started, two by
  the first session, two by the session of the world that came back, and
  one by the upgrade's. The ninth, a bar that is called dirty and not put
  together, is put together by the next window that draws: that one is
  the host tests' to notice, and they do.
  A copy of the disk of Julio's machine, which ran 0.0.61-4d08143c, with
  a copy of his work disk beside it, took the build at once and came up
  as 0.0.63 with its 17 forms: his `ls` and `print-columns`, the commands
  that push, pull and load his two files, and his calculator, loaded and
  launched, did what they did before, and with the time zone set to 5 the
  bar said the time on his wall, `Thu Nov 26 02:14`.
  `make test` on the Mac, the host tests with 29353 checks (29241
  before) and all twenty-one boots, and the same in a container of Ubuntu
  26.04, CI's release, whose SBCL is 2.6.0 where the Mac's is 2.6.10 (960
  seconds there, 950 before; the first x86_64 boot 74, and the boot that
  collects at every safe point 212). The container's first run found what
  the Mac could not. Debian's SBCL calls itself `SBCL 2.6.0.debian`, six
  characters more than the Mac's, and what the Lisp is called is the
  system's name in the host tests: a desk of the new tests, 360 pixels
  wide, had no room for it beside the clock, and a check said so. The
  desk is as wide as the name needs now.
  CI's limits, which this slice ran into. Main's run for the merge before
  it was cancelled at the thirty minutes that a job has, in its last
  boot, on a slow runner; started again, it passed in 25m26s. On that
  runner the host tests had taken 118 of their 120 seconds (issue #122)
  and the first x86_64 boot 88 of its 90 (issue #93). So this slice adds
  nothing to either. The rule of the tests for the bar is worked out for
  a pixel of the bar and no longer for every pixel of the screen, which
  takes as much off the host tests as the new sections, half a second
  together, put on: 86.4 and 86.3 seconds with them on the Mac, 86.2 and
  86.8 without, run in turn. And nothing that waits, and no function that
  has to be compiled for the purpose, is typed at a first boot: the two
  lines that tools/session.txt has for the clock ask it for two times.

- **Settings** (2026-11-27, version 0.0.64). A window that lists what there
  is to set of the system, which Julio's issue #58 asks for: "A settings
  application to manipulate various aspects of ClaraOS, both in the system
  and the desktop". It is an application in a file of its own,
  lisp/settings.lisp, which the launcher loads when `Settings` is first
  picked, like Emma, Jaid and Ares, and it stands in the list after them.
  The window has nine lines under three headings, each with what it is
  set to now. System: the time zone, from 12 hours behind Greenwich to 14
  ahead, and how loud the machine is, from 0 to 100 in fives. Desktop: the
  letters of the bar, the list and the titles, the console's or a family,
  and their size, from 9 to 16 pixels; the letters of a window of text and
  their size, from 9 to 24; and the clock, the day and the time or none.
  REPL: how many rows a window keeps for Page Up and how many typed lines
  it remembers, so many or all. The arrows up and down, Page Up, Page
  Down, Home and End pick a line, and the arrows to the left and to the
  right give it the value before the one that it has, or the one after: a
  line shows a `<` and a `>` where there is a value that way, and a click
  on either does what the arrow does. The last row names the variable
  that the picked line sets, as a form names it, and says what it is for.
  Ctrl-Q and the close box close the window.
  The window holds nothing of its own. A line sets a variable of the
  system's, the one that a form at a prompt sets, and says what the
  variable holds: what was set at a prompt shows in the window within a
  second, since the window looks again when nothing has happened to it
  for that long, and a value that is none of a line's own, 37 for how
  loud, is said as it is and goes to the nearest of the line's at the
  first arrow. Letters that the machine has no file of are not set, and
  the last row says why not. The window itself is in the letters of the
  windows of text when the screen has room for its 62 cells in them, and
  in the console's when it has not: `Sans` at 13 pixels makes them 806
  pixels wide, on a screen of 800, and this is the window in which
  letters that came out too large are made smaller.
  Two things of the system changed for it. `clara.windows:redraw` makes
  the letters of the bar, the list and the titles again of what
  `clara.windows:*font*` says and puts the whole screen together in them,
  so another font shows at once, where it took a stop of the window
  manager, which ends every application, and a start. And what was set
  goes across an upgrade: lisp/system.lisp has the six variables besides
  the time zone, each with the value that the system came with, and the
  account of a world that leaves names the ones that hold something
  else, with their values where a text can say them, in the two forms
  that it had for a variable of the user's. So the system that comes
  gives them their values by the code that was there, says them by name
  in its report, and says of a clock that was a function that the
  variable is as it makes it; it then has the screen put together again,
  the letters of the bar having been made before the account was read.
  It goes by the variable and not by the window: what was set at a prompt
  goes across like what was set there. Nothing of what an object is has
  changed, so an image's number has not. DESIGN.md has what was decided
  ("Settings"), the manual a section ("Settings") and what `redraw` is
  for ("Windows").
  What it does not do. A colour has no line, and does not go across an
  upgrade (issue #214); nor has the order of the launcher's list (issue
  #215), anything that is said as text, such as where releases come from
  (issue #216), or letters that are bold or slanted (issue #220). The
  list of lines is the application's own, and nothing else adds to it
  (issue #217). What was set is not kept as text, so a world that is
  made from the files for another reason than an upgrade has the
  system's own values (issue #218). A window that is open keeps the
  letters that it opened in (issue #176), the bar's letters end at 16
  pixels (issue #177), and a time zone is a whole number of hours that
  knows no summer (issues #208 and #209, the second done in 0.0.312).
  The lines, their words and
  their values were picked here and are Julio's to change (issue #219).
  What it costs. Nothing as a machine starts: the file is not in the
  world. A window that is open and left alone puts its nine lines into
  words once a second and draws nothing when they say what they said: a
  thousand such looks took 20 and 30 milliseconds at a kernel that the
  Mac runs itself, so an open window costs some 25 millionths of each
  second.
  How it was checked. The host tests drive the window without its
  thread, on a desk that is narrower than the window, and look at the
  variable after every key and at the cells of the rows that the key
  changed, against rows that are written out there a second time: the
  keys that pick, past the headings and at both ends; every line through
  its values, at both ends of them and from a value that is none of
  them; the letters of the bar on the whole screen, pixel for pixel, in
  the console's letters and in two families; a family without a file,
  which is refused; a window in the letters that another one set, and
  one in the console's where the desk has no room for those; the pointer
  on a line, on both marks and beside them, on a heading and under the
  lines, and through the window manager; windows of four rows and of
  one, which follow the picked line; the application
  in its own thread, which takes its keys and shows what was set
  elsewhere without being told; `redraw` with the launcher's list open,
  with letters that cannot be had, and without a window manager; the
  account of a world in which four of the six were set, and a start
  that reads such an account and finds the bar in the letters that it
  names. One test holds the list of the window against the list of the
  account. At a kernel, tools/upgrade.txt launches the window in the
  world that the first x86_64 session saved, presses its keys and
  clicks its `>`, upgrades, and finds how loud the machine is and the
  letters of the bar in the world that the newer system made, with the
  line of the report that says so; the manual's section and the
  `redraw` of its "Windows" are typed at its two boots.
  Eighty-five mistakes were planted in the four Lisp files, one at a
  time, each in a copy of the tree, with the host tests cut after the
  account's section. Eighty-three were noticed. The two that were not
  were keys that come to a heading, Page Down in a window of four rows
  and End on a list that ends in one, which nothing had pressed: both
  have a test now, and are noticed. Eight more were planted in the
  system itself, each copy built and booted on AArch64 with the first
  session and the upgrade's: six were noticed by the upgrade's session,
  an account that says nothing of what was set, a world that arrives and
  is not shown, a `>` and an arrow that do nothing, an arrow that picks
  a heading, a `redraw` that keeps its letters, and one by the first
  session, a list without `Settings`. The eighth, a variable that is
  written down although it is as the system came, no boot can notice,
  since both systems of `make test` are built of one source and came
  with the same; the host tests do.
  A copy of the disk of Julio's machine, which ran 0.0.61-4d08143c, with
  a copy of his work disk beside it, took the build at once and came up
  as 0.0.64 with its 17 forms: his commands in the order that he gave
  them, `ls`, the six that push, pull and load his two files, his list
  of records, and his calculator, loaded and launched, did what they did
  before. The world on that disk had never been told a time zone. In
  the window of the settings on that copy the time zone became 5, the
  volume 95 and the letters of the bar Mono at 14 pixels, the bar said
  the time on his wall, and the world was saved; a system of the same
  sources under another name was then put beside it, and the world that
  that one made had all three, by name in its report, with the rest.
  `make test` on the Mac, the host tests with 29616 checks (29353
  before; most of the difference is the names that the new file calls,
  each of which is held against what the machine has) and all twenty-one
  boots, and the same in a container of Ubuntu 26.04, CI's release, whose
  SBCL is 2.6.0 where the Mac's is 2.6.10 (970 seconds there, 960
  before; the first x86_64 boot 74, the upgrade's 40, and the boot that
  collects at every safe point 218).
  CI's limits, which this slice had to stay clear of. Main's run for the
  merge before it passed on a slow runner in 26m17s, with the host tests
  at 118 of their 120 seconds (issue #122) and the first x86_64 boot at
  89 of its 90 (issue #213). So the file is not in the world, and no line
  of a first session is new: a machine loads the file when the window is
  first opened, and the session that opens it is the upgrade's, which has
  300 seconds and took 29 on the Mac and 40 in the container. The tests
  of the window took 2.6 seconds as they were first written, when they
  looked at every cell of the window, on a desk of 520 pixels, after
  every key. On a desk that is narrower than the window, which lies over
  its left edge, and looking at the rows that a key changed, they take
  half a second. The whole of the host tests, run in turn with main's,
  twice: 89.6 and 89.3 seconds on main, 88.8 and 88.8 with this, so on
  the Mac the new tests could not be told from one run to the next.
  The slice's own run on CI was on a slow runner too, and said
  otherwise. It passed, in 26m29s, with the first x86_64 boot at 89
  seconds again and the host tests ending 120.3 seconds after their
  command was written out, where their watchdog ends them at 120:
  nothing was left. So the host tests were made quicker in the same
  pull request, by what a profile of them showed. `wrong-pixels` asked
  for the list of the windows, which copies it, and measured every name
  of the launcher's list, for each pixel of each look at a screen, some
  two hundred looks a run. It asks once a look now (`menu-facts`), and
  for what the bar says as well, which takes 1.3 seconds off a run on
  the Mac: 88.0 and 88.2 seconds before, 86.5 and 86.9 after, run in
  turn. Eleven mistakes planted afterwards in what the window manager
  draws, the list, the bar, a frame, the pointer, were all noticed. A
  scratch array of 32-bit numbers in the host's copy of a rectangle,
  which the profile also pointed at, was tried and gained nothing.
- **Finding** (2026-11-27, version 0.0.65). Emma finds text, which Julio's
  issue #59 asks for: "Add ability to find text in Emma editor". Ctrl-F
  asks `Find: ` in the row under the text, and Enter looks for what was
  typed there, from the cursor to the end of the text and then from the
  start of the text down to the cursor. What is found is highlighted,
  with the cursor behind it, and a line that the window did not show
  comes to the middle of it. Ctrl-G looks for the same once more from
  there, and asks as Ctrl-F does while nothing was looked for. A letter
  is found in either case, every other character is itself, and what is
  looked for lies in one line. The row says what came of a look when
  that is not plain to see: `Ctrl-G finds the next one` after Ctrl-F has
  found one of several, `none further down: the first in the text` when
  the looking began again at the start, `the only one in the text` when
  there is no other, and `not in the text: ` with what was looked for,
  in which case nothing moves.
  What is found is highlighted by the mark and the cursor that the
  pointer highlights with, so nothing new is drawn for it, and what is
  done to anything that is highlighted is done to it: Ctrl-C copies it as
  the text has it, and a character or Ctrl-V takes its place, which with
  Ctrl-G for the next one is how one thing is put where another was.
  The words that a window with no file begins with name the key, and
  say `Ctrl-O opens` where they said `Ctrl-O opens a file`, to make room
  for it: `Ctrl-S saves, Ctrl-O opens, Ctrl-F finds, Ctrl-E evaluates,
  Ctrl-Q closes`, 73 characters of the 79 that a window of 80 columns
  has room for. Nothing of what an object is has
  changed, so an image's number has not. DESIGN.md has what was decided
  ("Finding"), and the manual a passage in Emma's section, two rows in
  the table of its keys and one among the things that go wrong.
  What it does not do. Nothing is found backwards (issue #223) or while
  it is typed (issue #224), nothing tells a capital from a small letter
  (issue #225), and no key puts one text in the place of another (issue
  #226). One place is highlighted, and nothing says how many there are
  (issue #227). What was looked for is its window's and goes with it
  (issue #228). The keys, what the row says and where the window goes
  were picked here and are Julio's to change (issue #229). And the close
  box of a window whose row is asking something does nothing, which was
  so before any of this and is met more often now that the row asks more
  (issue #230).
  What came up beside it. The machine has neither `char-equal` nor a
  `string-equal` for a part of a string, which is why the editor makes
  small letters of both strings and has a loop of its own for where one
  begins in the other: the comparisons of characters that are not there
  are issue #231, and those of strings #232, which are there since
  0.0.97 ("The comparisons of strings" below). And the functions that
  Julio has typed since the last slice, from Practical Common Lisp, call
  `parse-integer` and `y-or-n-p`, which are not there either (issues
  #233 and #234), behind `*query-io*`, which is his own #222: all three
  are there since 0.0.93 ("Where a question is asked", "The integer in a
  string" and "Questions", below).
  What it costs. Nothing until a key asks for it. A look through all of
  lisp/net.lisp, 2783 lines and 130 KiB, takes 3.6 thousandths of a
  second at a kernel that the Mac runs itself, and each line is copied
  in small letters as it is come to, so a look leaves as much to collect
  as it went through. A look that finds something looks once more from
  there, to say whether that is the only one, which is a second pass
  through the text only when it is.
  How it was checked. The host tests press the keys in a window of three
  rows over a file of six lines and look at every cell after each: what
  is highlighted, where the cursor and the window are and what the row
  says, for what is found further down, from the start again, with no
  other in the text, and not at all; for capitals in the text and in the
  question; for what begins at the cursor and what the cursor stands in
  the middle of; for a question that is given up, one with no answer,
  and one that Ctrl-V answers; for what is typed over what was found; and
  for a line that is longer than the window is wide. A second window has
  a text with nothing in it, something longer than any line, one that
  lies over the next, and two in one line. The application in its own
  thread takes the keys from the window manager. And in the walk of
  seven hundred keys as they come, the editor is held against the second
  one of the tests, which keeps the text as one string and has SBCL's
  SEARCH look through it: there things are looked for that some line
  has, in capitals, or that none has, and looked for again, and the two
  have to agree on the text, the cursor, the window, what is highlighted
  and what the row says. At a kernel, tools/volumes.txt presses Ctrl-F
  and Ctrl-G on QEMU's keyboard in the window that Emma has open on a
  file of the second volume, with capitals for what the text has small,
  and holds the cells that are highlighted against letters that it draws
  beside them, three times: the first place, the next, and the first
  again.
  The walk found a mistake of this change's own that the checks written
  for the keys had not. A line that comes to the middle of the window
  moves the rows outside the drawing, and a row was copied with the bar
  of the cursor that was drawn in it, which then stood where no cursor
  was, eleven times in the seven hundred steps. Whatever moves the rows
  takes the cursor away first now (`lift-cursor`), as the drawing always
  did, and a check draws the window before the key that brings the line
  up, since a cursor that was never drawn leaves nothing behind.
  Sixty-nine mistakes were planted in lisp/emma.lisp, one at a time,
  each in a copy of the tree, with the host tests cut after the editor's
  sections. Sixty-eight were noticed. The one that was not is no mistake
  that shows: a cursor that was taken away and is still counted as drawn
  has its row drawn once more than it has to be. Four of the sixty-eight
  ended the run with an error of SBCL's and not with a failed check,
  which counts: an index past the end of a line, a window that begins
  above the first line of the text. One case was written wrongly the
  first time, with a parenthesis too many, and noticed for that: it was
  planted again as it was meant. A line that comes to a third of the way
  down the window, and not to its middle, was noticed by the walk alone,
  a window of three rows having one row for both: a window of two rows
  is looked at now, and notices it as well. Six more were planted in the
  system itself, each copy built and booted on AArch64 with the first
  session and then with tools/volumes.txt: each of the two keys given
  another code, capitals in the question that find nothing, nothing
  highlighted, the cursor before what was found, and no beginning again
  at the start. All six were noticed there, and a seventh copy with a
  comment changed and nothing else passed.
  A copy of the disk of Julio's machine, which ran 0.0.64-e3c254ea, with
  a copy of his work disk beside it, took the build at once and came up
  as 0.0.65 with its 20 forms: `ls`, the six commands that push, pull
  and load his two files, his list of records, to which one was added,
  and his calculator, loaded and launched, did what they did before, and
  the three functions that he has written since for reading a record at
  a prompt are defined there. Emma opened his `/galculator.lisp`, 367
  lines, and `Find: Defun lihp` came to `(defun lihp ()` in line 32, in
  the middle row of the window, with `the only one in the text` under
  it.
  `make test` on the Mac, the host tests with 29671 checks (29616
  before) and all twenty-one boots, in 636 seconds (632 before), and the
  same in a container of Ubuntu 26.04, CI's release, whose SBCL is 2.6.0
  where the Mac's is 2.6.10 (988 seconds there, 970 before; the first
  x86_64 boot 76, the boot of the volumes 18, and the boot that collects
  at every safe point 219). The keys were pressed once more by hand at
  an x86_64 kernel, in the world that its first session saved: found,
  the next, the third, the first again, typed over, and not found.
  CI's limits, which this slice had to stay clear of. Main's run for the
  merge before it had the host tests at 114 of their 120 seconds (issue
  #122) and the first x86_64 boot at 83 of its 90 (issue #213), on a
  runner that was not of the slowest kind. The host tests: their
  sections on the editor take 2.65 seconds on main, took 2.67 with the
  new checks, and take 2.63 now that the walk works the colours of the
  window out once a step and not twice (`editor-wrong` gives them as a
  second value), three runs each. The whole of the tests, run in turn
  with main's, twice: 87.6 and 87.6 seconds on main, 87.7 and 88.7 with
  this; and in the other order, since the last of four had been the
  slowest, 88.4 and 88.3 with this and then 88.3 and 88.5 on main. The
  first boot: no line of a first session is new, and the keys are
  pressed in tools/volumes.txt, whose boot took 17 of its 90 seconds on
  CI. But a first session loads Emma's file twice, and the file is six
  functions longer: at an x86_64 kernel that the Mac emulates, as CI
  does, a load takes 0.62 seconds where it took 0.56, four loads each.
  That is some 0.12 seconds of a first boot on the Mac and some 0.17 on
  a slow runner, and it cannot be told from one boot to the next: in the
  container the first x86_64 boot, run in turn with main's, twice, took
  80.8 and 80.4 seconds on main and 79.7 and 80.5 with this.

- **Sanitizers** (2026-11-27, version 0.0.66). The C of ClaraOS is run
  with the compiler's sanitizers in it, which Julio's issue #60 asks for:
  "Add sanitizer tests for the C portions, similar to the tests used in
  hash and clicklisp. This can go in a separate workflow i think. Or
  another job in CI." Those two are programs, and are built with
  `-fsanitize` and run as they are. This C is a kernel, so it takes two
  ways (DESIGN.md, "Sanitizers").
  `make test SANITIZE=undefined` builds both kernels with every check
  that `-fsanitize=undefined` stands for, and with the functions that a
  failed check calls (kernel/sanitize/undefined.c), which say what was
  about to happen, the way panic says it, and stop the machine: `panic:
  undefined behaviour at kernel/lisp/builtin.c:204:18:
  9223372036854775806 + 2 is not a value of 'int64_t' (aka 'long
  long')`. The boots of `make test` are the test, with the same
  sessions, without the tests under SBCL and the laying out of a
  release, where no C of the kernel's runs. Such a kernel is another
  system: the file is one of its sources, so its name has other digits,
  its objects are in build/x86_64-undefined and build/aarch64-undefined,
  and the two kinds are built in turn without anything being compiled
  twice. Every boot has three times its time (`PATIENCE`,
  tools/boottest.sh).
  `make sanitize` builds the C that needs no machine as a program on the
  computer that builds the system, with the address sanitizer and the
  one for undefined behaviour: the sums, the ciphers and the signatures,
  string.c, console.c and kernel/lisp/, each file as it stands, on a
  machine that tools/host/machine.c makes of that computer, and the
  world as far as it comes without code for a processor
  (tools/host/world.c): the collector's test, boot.lisp, the evaluator's
  texts, both once more with a collection at every safe point, the
  compiler and its texts, with a collection at the safe points of
  compiled code, and the compiler compiled by itself.
  .github/workflows/sanitizers.yml runs both on every pull request and
  every push to main, as two jobs, `ubsan` and `asan-ubsan`.
  What they found. The kernels: nothing. No boot of `make test` brings
  the C of either kernel to anything that C leaves undefined, under
  either compiler. The program on the host: no report of either
  sanitizer, and one wrong answer. Of ten that ran at once, one in some
  forty had a text of the self-test give another answer than it should,
  or stand still: the three threads that add to a total under a lock.
  The threads of the host's machine take their turns at other moments
  than a kernel's, and one of them had lost its turn in the middle of
  expanding WITH-LOCK-HELD. The evaluator puts the expansion of a macro
  call in the call's place, in the body of the function, which the
  threads share. The second thread expanded the call as well, put its
  expansion there, and was in the middle of evaluating it when the first
  thread finished its own and put that there in turn. From then on
  nothing held the second thread's expansion but the C that was walking
  it, which the collector does not look at; the next collection freed
  it, and the thread went on in what was left: it never came to
  RELEASE-LOCK. A kernel does the same, on both processors, when the
  moments are those, which a text makes them:
  `(defmacro at-once (&body body) (clara:thread-yield) `(progn ,@body))`,
  a function `(at-once (clara:thread-yield) (cl::%collect) 'all-of-it)`
  and two threads that call it gave `(2320 ALL-OF-IT)` at an AArch64
  kernel and `(432472 ALL-OF-IT)` at an x86_64 one, where the first
  thread's answer is whatever the freed list had come to hold. A world
  that is in use is compiled, and compiled code has no call to replace,
  so this was the evaluator's alone: the texts of a kernel's own
  self-test, at every start that makes a world, at the moments that a
  kernel has, which had not brought it out once. Since 0.0.66 the call
  is replaced by the first thread that has expanded it, the other
  evaluates what it finds in its place (kernel/lisp/eval.c, `eval_car`),
  and that text is one of the evaluator's, 482 where there were 481.
  With it, ten at once, 120 runs: none failed.
  Three things were found by reading and are issues: `kprintf` writes a
  field of more than 23 characters past its buffer, which nothing asks
  it for (#243); no test has the reader refuse a token of more than 255
  characters (#242); and Homebrew's clang takes a signed sum that does
  not fit to wrap around on the kernel's targets, where Ubuntu's does
  not (#244), which is why the kernels that check themselves are built
  with `-fno-wrapv`.
  Checked, by planting. In a kernel, one piece of undefined behaviour to
  a copy of the tree, built and booted, 24 kinds on AArch64 and seven of
  them on x86_64, each with the line that the panic has to name: sums,
  differences and products that do not fit, a negative and a quotient
  that do not, division by zero, four kinds of shift, an index past its
  array and one below it, a load and a store through a null pointer, a
  pointer that is not aligned, an object too small for what is read
  from it, an offset that wraps a pointer and one added to a null
  pointer, code that is declared never to be reached, a function called
  through a pointer to another kind, a bool that is 2, the zero bits of
  0, an array of no items, a pointer assumed to be aligned that is not.
  One was not noticed at first, the shift of a 1 into and past the sign:
  that is the check which `-fwrapv` takes out. And in four places, on
  both processors: the handoff, while the firmware still has the
  machine; the timer's interrupt handler; a function of Lisp's in C,
  which the evaluator's texts call as the kernel starts; a thread of the
  Lisp world. On the host, fourteen mistakes, each to a copy of the tree
  with `make sanitize` run in it. The address sanitizer stopped a write
  past a variable of a function and a read past one of the program's,
  both through pointers, in the kernel's own `memset` and `memcpy`; a
  read of a page frame that had been freed; a write to the heap's
  addresses past its last frame. The sanitizer for undefined behaviour
  stopped an index past the S-box of AES, one past the printer's digits,
  the field of 30 characters in `kprintf`, a shift by 32, a sum of
  fixnums without its check, a load through a null pointer. The host's
  machine stopped a frame that was freed twice. The self-tests stopped
  two before a sanitizer could: a `memcpy` that writes one byte more,
  which SHA-512 noticed, and a string written one character past its
  end, into the header of the next object, which the collector noticed;
  that last one is what no sanitizer sees here, since the objects of
  the heap lie side by side. One went through, the reader with room for
  nine more characters in a token than `token` has (#242). And the fix
  of the evaluator taken out again: the new text failed on the host and
  at both kernels.
  Measured, in the container of Ubuntu 26.04, where both machines are
  emulated as on CI, the two runs side by side: `make test` takes 1015
  seconds, 864 of them its 21 boots, and `make test SANITIZE=undefined`,
  which is the boots alone, 1358, of which the boots are 1289. So a boot
  takes half as long again. The boot that collects at every safe point,
  which is the collector's C from end to end, takes 528 seconds where it
  took 255, and the other twenty take 761 where they took 609; the first
  x86_64 boot 91 where it took 80, the one that fetches by HTTPS 70
  where it took 51. Three times its time is room enough for each. On
  the Mac, with those two containers running beside it: `make test` 668
  seconds, and the checked boots 684, the first x86_64 boot 86 where it
  took 66. `make sanitize` takes 19 seconds on the Mac and 22 in the
  container, the build with it; forty runs of the program there, ten at
  once, all came to their end. Not tried before the pull request: the
  program on x86-64, which CI's runner is the first to run, and the
  workflow itself.
  What it left: the address sanitizer is not in the kernels, which need
  a second memory for it and a compiler that has the kernel's kind of
  it for neither target (#237); the world on the host ends before code
  for a processor (#238); nothing is fuzzed, as hash's parser is (#239);
  nothing looks for memory that is read before it is written (#240);
  neither job is a check that the ruleset on main asks for (#241).
- **Emoji** (2026-11-27, version 0.0.67). An emoji is a picture in its
  own colours wherever a text is a line, and in the REPL, which is the
  first part of Julio's issue #62, "Emoji support across the system". The
  language had the characters from its first day, a string holds any
  code of Unicode and a file is UTF-8, and the screen showed a box for
  each. The pictures are a font's, a fourth family beside Sans, Mono and
  Serif: `Emoji`, which is Twemoji, the emoji that Twitter drew, as the
  font that Mozilla made of them, fonts/Twemoji.Mozilla.ttf, 3,689
  pictures in 1.4 MiB, the emoji of Unicode 14. A text in any font has
  its emoji from there, at the font's size and on its baseline, and a
  text in the console's letters has them two letters wide.
  A picture is glyphs of the font laid over each other, each in a colour
  of the font's palette (lisp/type.lisp reads the tables "COLR" and
  "CPAL"), and is made and kept like a letter: the shades of each layer
  and the pixel of its colour, laid on in their order by the function
  that lays a letter on. In a line of text, characters that the font has
  one picture for between them are that picture, which it says in its
  table "GSUB": the two letters of a country are its flag, a hand and one
  of the five colours of skin the hand in that colour, people and the
  character that joins them a family, a digit and the frame of a key the
  key, 2,298 such rows. A character that only says how another is shown,
  the joiner and the sixteen that pick a form, shows nothing by itself;
  U+FE0F after a character that a font of letters has makes it the
  picture, and without it the character is the font's, so the trade mark
  sign in a page is a letter. That is the bar, the titles of the windows
  and the launcher's list, a page in Ares, and whatever a program draws
  with `clara.draw:draw-text`.
  In cells an emoji takes two, its own and the next, and nothing is
  joined there. Which characters are emoji is Unicode's list, a table of
  1,424 characters in lisp/draw.lisp that tools/emoji.py makes, asked
  with `clara.draw:emoji-p`; `clara.draw:in-cells` makes of a text the
  string that stands in cells, with `clara.draw:+taken+`, the code
  65535, in the second cell of every emoji and without the characters
  that show nothing, and `clara.draw:from-cells` the text of it again;
  and `clara.draw:draw-cells` draws the picture of an emoji that has
  `+taken+` after it across the two cells. A terminal lays what is
  written to it and typed in it out that way, the REPL's among them: an
  emoji that a row has one cell left for begins the next row, the key
  that takes a character back takes both cells, what the pointer
  highlights and Ctrl-C copies is whole emoji, as the text was written,
  and half an emoji that is written over takes the other half with it.
  No key types one: `(code-char 128640)`, `#\U+1F680`, the serial port,
  and Ctrl-V for one that was copied.
  Emma, Jaid, Parker and Settings are not taught: an emoji there is the
  box that it was, in one cell, and is kept as it is. So is the screen
  before the window manager has it. The system's directory is 5.6 MiB
  where it was 4.2. Nothing of what an object is has changed, nor a
  function in C, so the format of an image is the one it was.
  The second opinions are FreeType's and HarfBuzz's. `fontcheck colours`
  (tools/fontcheck.c) prints what FreeType reads of a file's pictures:
  3,689 glyphs in colours, 33,179 layers, and a sum over every layer's
  glyph and colour, which the host tests come to as well, beside the
  file's row of facts. What a row of characters comes to was held
  against HarfBuzz 15.1.0 by hand, for every line of Unicode 17's
  emoji-test.txt, 5,225 sequences: `hb-shape --no-glyph-names
  --no-positions --no-clusters --preserve-default-ignorables
  --text-file=...`, and a cut copy of the host tests that wrote what
  `clara.type::joined` and `index` come to for the same lines. Not one
  differed; 3,669 of them are one glyph, and the rest are written
  without their U+FE0F, which the font has no row for, or are newer
  than the font. Twenty-two of those lines are in the host tests with
  HarfBuzz's glyphs. The rest of the tests is on files that they put
  together, with every pixel held against a rule: a picture's layers and
  their colours, one that shows in part, one in the colour of the text;
  what a file may say wrongly of its colours, which is refused, and of
  its layers and lists, which then show and join nothing; a line of text
  in a font and in the console's letters, with a character from each
  font, several that are one picture, and the ones that show nothing;
  cells in both kinds of letters, with and without `+taken+`; and a
  terminal's rows as they are written, wrapped, scrolled, highlighted,
  copied, typed and taken back, in the console's letters and in Mono.
  A kernel and SBCL count the same pixels of one face at 32 pixels to
  the em, 856 of which 492 are all of its yellow (tools/resumed.txt, on
  all three machines), and the last form of that session opens a window
  of emoji, which the picture on the website shows.
  A hundred and five mistakes were planted in lisp/draw.lisp,
  lisp/type.lisp and lisp/terminal.lisp, one at a time, in copies of the
  tree, with the host tests up to the end of the terminal's section after
  each. Ninety-seven were noticed. Six of the others showed what the
  tests had not asked: a picture that is said to have the layer after
  the last of the file's, a colour one past the palette, a flag whose
  region is spelt out, U+FE0F after a character that the text's font
  has, a character from the code 8192 on that both fonts have, and what
  is highlighted beside a cell that is nobody's. Each has its check now
  and is noticed, and so is a seventh, by which U+FE0F is taken with the
  character before it or left to show nothing by itself, which comes to
  the same picture. The one that is left is a guard in the terminal's
  `put` that nothing leads to at present.
  Measured: sixty pictures at 16 pixels to the em are made in less than
  a tick of the clock where the processor is the computer's own, and a
  row of five characters that is one picture is found in 20 millionths
  of a second. The handoff reads the font too quickly to tell: three
  x86_64 boots of this build and three of the one before said "the
  machine is ours" between 1.35 and 1.40 seconds after QEMU was started,
  but for one of the older build's at 1.71. What costs is the code. A
  world that is made of the files has 2,831 functions to compile where
  it had 2,775, and where x86_64 is emulated that takes 11.4 to 11.6
  seconds where it took 11.0 to 11.2: four tenths of a second of the
  first boot of every machine, and on a slow runner of CI the first
  x86_64 boot had one second left of its ninety (issue #213). So the
  check of a terminal in two fonts, which the first session had, is
  tools/resumed.txt's now, whose boots take ten seconds. Typed, compiled
  and run it was three quarters of a second of the first x86_64 boot by
  a clock on every form of the session, of which the running is an
  eighth of a second. That should leave the boot a little shorter than
  it was; whole boots of the two builds in turn differ by less than
  their noise, which is a second. The host tests have 29,830 checks where
  they had 29,671, and three sections that take two tenths of a second
  each on the Mac, the file's facts, the emoji and the terminal; a whole
  run takes 88.2 and 88.5 seconds where main's took 88.7 and 88.9.
  `make test` on the Mac, with a container running beside it, takes
  643 seconds, the first x86_64 boot 62; in a container of
  Ubuntu 26.04, where both machines are emulated as on CI, `make`,
  `make test` and `make site` take 995 seconds, the first x86_64 boot
  75 and the boot that collects at every safe point 222, which is what
  they took before.
  What it left: Emma shows a box for an emoji (#249), and so do Jaid,
  Parker and Settings (#250); no key types one (#251); in cells nothing
  is joined, and a terminal does not keep the characters that show
  nothing (#252); the screen before the window manager shows a box
  (#253); thirteen characters that Mono has letters for are pictures in
  a terminal (#254); the pictures are those of Unicode 14 (#255); the
  font is a quarter of every system (#256); a sequence that is written
  without its U+FE0F is not one picture (#257); and, found beside it,
  the characters that are there to be passed over and are no part of
  emoji are still a box (#258).
- **The address of an instance** (2026-11-28, version 0.0.68). An instance
  is written with the address at which it lies, `#<ACCOUNT
  {400000141968}>`, which is Julio's issue #65: two instances of a class
  looked the same wherever they were written, `(#<ACCOUNT> #<ACCOUNT>)`,
  unless the class had a method of `print-object`, and `:identity t` of
  `print-unreadable-object` was taken and added nothing. That keyword
  now writes the address of the object that it is given, in hexadecimal
  between braces and last before the `>`, the way SBCL writes one, with
  a space before it when something stands there. The method of
  `print-object` for `standard-object` asks for it, and so can a method
  of a program's own, for an instance or for a structure: `#<AUDITED
  Gray {4000003AD318}>`. The address is the object's own for as long as
  it is there, since nothing in the heap moves and a world that was
  saved comes back with every object where it was: two objects never
  show the same one, and one shows the same every time. An integer or a
  character is a word by itself, lies nowhere and gets none. The
  substrate has one function more for it, `%ADDRESS`
  (kernel/lisp/builtin.c), and the printer in C writes the same number
  after the type of a structure that it can ask nobody about, so that an
  error of the substrate's says which instance it met: `CAR wants a
  list, and #<STANDARD-OBJECT {400000141968}> is not one`. A class, a
  generic function and a method are written as they were, and so is
  what the printer writes by itself, a function, a thread, a lock.
  The issue had two ways, the address and a number counted for each
  class, and DESIGN.md says why it is the address. Its price is paid in
  the tests: an address is another on every machine and at every boot,
  so nothing that is compared can have one. tools/boottest.sh takes
  whatever digits stand between braces before a `>` for `{...}`, in the
  session and in what the kernel said, and the host tests do the same
  for tools/objects.txt. A session writes `#<BOX {...}>`; the manual
  writes the addresses that a screen showed, and is held to everything
  but the digits. What is to be known of an address is asked in Lisp,
  with an answer that has none in it. That two objects differ and one
  stays the same is asked of their texts, in tools/objects.txt, which
  has sixteen forms more, for an instance, for a method with
  `:identity` and with every pair of the two keywords, for a structure,
  and for the order in which the four things are evaluated. That the
  digits are the address is asked against FORMAT's `~X`: under SBCL for
  three hundred objects in whose addresses every digit comes up, and at
  a kernel for an instance, for the printer's own text of it, and after
  a collection (tools/resumed.txt, on all three machines). Under SBCL
  the address is not SBCL's, whose collector moves objects and their
  addresses with them: lisp/host/objects.lisp hands out numbers that an
  object keeps. A text of the kernel's self-test showed a structure as
  the printer writes it, and now holds what stands before and after the
  address; one more text asks `%ADDRESS` what the others take for
  granted, that NIL is where the heap begins.
  Fifty-five mistakes were planted, one at a time. Forty were in
  lisp/clos.lisp, the stand-in, the tests' own comparison and the
  transcript, each with the host tests up to the end of the object
  system's section after it, two seconds a case; thirty-seven were
  noticed. Two showed what the tests had not asked: a wrong letter for
  the digit fifteen, which no address of the tests had, and braces with
  nothing between them. Both have their check now and are noticed. The
  third cannot show: a comparison that holds an answer against itself.
  Fifteen were in builtin.c, print.c and tools/boottest.sh, each in a
  built copy of the tree with four boots after it, and all were
  noticed: the five in `%ADDRESS` and three in the printer by the
  self-test, which stops the boot, the three in the printer's digits by
  tools/resumed.txt alone, and the four in the boot test by the
  sessions.
  Measured: a world that is made of the files has 2,833 functions to
  compile where it had 2,831, and the self-test one text more, 556 for
  555. The kernel's own figure for loading the world, where x86_64 is
  emulated, is 10.6 to 10.8 seconds on this build and 10.8 to 11.1 on
  the one before, three boots of each in turn, so there is nothing to
  see; a text is some seven thousandths of a second of such a boot, by
  what the four passes take for all of them. On main's last run of CI
  the first x86_64 boot had taken 89 seconds of its ninety and the host
  tests 117.3 of their 120 (issues #213 and #122), so the first session
  has one form fewer: the error of the substrate's with an instance in
  it is asked in tools/resumed.txt, whose boots take ten seconds, and
  more closely there, with its digits held against `%ADDRESS`. The host
  tests have 29,850 checks where they had 29,830; the object system's
  section takes 0.82 seconds on the Mac where it took 0.80, five runs
  of each in turn, and nothing was taken off for that. `make test` on
  the Mac, with a container running beside it, takes 650 seconds, the
  first x86_64 boot 63 and the boot of the transcript 23; in a
  container of Ubuntu 26.04, where both machines are emulated as on CI,
  `make`, `make test` and `make site` take 992 seconds, the first
  x86_64 boot 75 and the boot that collects at every safe point 224,
  which is what they took before. `make sanitize` passes in 20 seconds
  and the boots on checked kernels in 641. Copies of Julio's two disks
  took the build at once, with the 21 forms of his `/home/defined.lisp`,
  and two instances that were made there showed the same two addresses
  after a start in the world that it saved.
  What it left: what the printer writes by itself has no address, two
  functions without a name look alike, and so do two locks, and a
  method is written without one (#260); and nothing takes an
  address that was written back to its object (#261).
- **A generic function is a function** (2026-11-28, version 0.0.69). What
  `defgeneric` gives back can be called, and is the function that the
  name has, which is Julio's issue #66. It gave back an object that
  said what the generic function is, beside an ordinary function
  `#'area` that handed its arguments on: `(funcall *g* 3)` failed with
  "is not a function", `functionp` said NIL of what `typep` called a
  FUNCTION, and a method for `generic-function` was never chosen for
  `#'area`, which was a plain FUNCTION to `class-of`. In Common Lisp the
  two are one object, and here they are now: `(eq *g* #'area)`.
  The generic function is the function that is called under its name,
  and it carries a structure with what a generic function keeps, its
  methods among it. A function has a word for that (`struct
  lisp_function`, kernel/lisp/lisp.h), and the substrate two functions
  that read and write it (`%FUNCTION-STRUCTURE`,
  `%SET-FUNCTION-STRUCTURE`, kernel/lisp/builtin.c). Of a function that
  carries a structure `%TYPE-OF` says the structure's type, so
  `class-of` says STANDARD-GENERIC-FUNCTION, a kind of GENERIC-FUNCTION
  and that a kind of FUNCTION; and the printer leaves it to
  `print-object` as it leaves an instance, so `#'area` is written as
  what `defgeneric` gave back was, `#<STANDARD-GENERIC-FUNCTION AREA
  (1)>`. A call does not look at the word, and is what it was.
  `no-applicable-method` and `no-next-method` are handed the function
  where they were handed the structure, so a method of either can be
  written for one generic function, `(eql #'area)`. A name has a
  generic function when its function is one, and nothing is kept on
  the name's property list any more: a name that was given the function
  of another, `(setf (symbol-function 'alias) #'area)`, has its methods
  added to that one, as in SBCL. Where the printer can ask nobody, in
  an error of the substrate's, a generic function is `#<FUNCTION AREA>`.
  DESIGN.md ("Objects") has the other ways, and why it is this one.
  An image is laid out differently for the word (`FORMAT` 7,
  kernel/lisp/image.c), which no machine notices: a world is started
  by the system that saved it and by no other.
  The tests. tools/objects.txt has eighteen forms more, which
  lisp/clos.lisp under SBCL, SBCL's own object system and a kernel
  answer alike: the issue's own; `funcall`, `apply` and `mapcar` of
  what `defgeneric` gave back; `typep`, `class-of` and `type-of`; a
  method for `generic-function` beside one for `function`; the same
  function from a second `defgeneric`; a method of
  `no-applicable-method` and one of `no-next-method` for one generic
  function; a function `(setf name)`; a second name for a generic
  function; and a `defun` over the name, after which the variable
  still holds the generic function and calls it. Under SBCL the
  function that carries is one of SBCL's own objects that can be
  called (lisp/host/objects.lisp), another object than the function
  that it was made of, which holds the file to using what it is given
  back. Four checks ask lisp/clos.lisp alone: that what takes a generic
  function says so when it is handed something else, that a function
  which carries another structure is none, and that the structure,
  should the printer come to one, is written like the function. The
  self-test has five texts for the substrate's part
  (kernel/lisp/lisp.c): the two functions, `%TYPE-OF`, a call, a second
  function of the same code that carries nothing, what cannot be given
  a structure, the printer asking for such a function wherever it
  comes to it, and what it writes where nobody can be asked. And
  tools/resumed.txt, on all three machines, has what only a kernel can
  say: that a generic function comes back from a world that was saved
  as what it was, and an error of the substrate's with one in it.
  Twenty-four mistakes were planted, one at a time, and all were
  noticed. Fourteen were in lisp/clos.lisp and the stand-in, each with
  the host tests up to the end of the object system's section after
  it: the transcript noticed the ones that hand out the structure, the
  checks of lisp/clos.lisp alone the three that only they can, and the
  rest stopped the file from loading. Ten were in lisp.h, builtin.c,
  print.c and the one function of lisp/clos.lisp that only a kernel
  runs, each in a built copy of the tree with the first boot after it,
  and the resumed one where that was what should notice: the self-test
  stopped eight boots, one of them the resumed one, where the texts
  are evaluated in a world that has the object system, and
  tools/resumed.txt found the other two.
  Measured: a world that is made of the files has 2,836 functions to
  compile where it had 2,832, on AArch64, and the self-test five texts
  more, 561 for 556. The heap of such a world, at its first prompt and
  after a collection, has 2,944 KiB in use where it had 2,918: that is
  the word that every function has now, some 3,300 of them. The
  kernel's own figure for loading the world, where x86_64 is emulated,
  is 10.4 to 10.6 seconds on this build and 10.6 to 11.0 on the one
  before, three boots of each in turn, and the boot takes 61 to 62
  seconds where it took 62: nothing to see. On main's last run of CI
  the first x86_64 boot had taken 88 seconds of its ninety and the host
  tests 117.4 of their 120 (issues #213 and #122), so time was taken
  off both. The first session has one form fewer: what `class-of` says
  of eight objects is asked in tools/resumed.txt, in a world that came
  back, where the generic function among them is one that was saved.
  And the host tests ask the instances of classes that are defined
  again their three hundred questions by a function of three numbers
  in each world, where each question was a form with a `handler-case`
  in it, which SBCL compiles before it evaluates it: the object
  system's section takes 0.63 seconds on the Mac where it took 0.82,
  three runs of each in turn, with twenty-five checks more, 29,875 for
  29,850. A mistake planted in how an instance follows its class at a
  call is noticed by those questions as it was before. `make test` on
  the Mac, with a container and the checked boots running beside it,
  takes 636 seconds, the first x86_64 boot 63 and the boot of the
  transcript 24; in a container of Ubuntu 26.04, where both machines
  are emulated as on CI, `make` and `make test` take 997 seconds, the
  first x86_64 boot 75, the boot of the transcript 39 and the boot that
  collects at every safe point 221, which is what they took before.
  `make sanitize` passes in 19 seconds and the boots on checked kernels
  in 641. A copy of the disk of Julio's machine, which ran 0.0.64, with
  a copy of his work disk took the build at once, with the 21 forms of
  his `/home/defined.lisp`; a generic function that was defined there
  was called through a variable, and was the same function after a
  start in the world that it saved.
  What it left: `find-method`, `remove-method`, `add-method` and
  `ensure-generic-function` are not there, so a method that was defined
  by mistake stays (#263; the four are there since 0.0.185). And a
  method of `print-object` for
  `function` is asked for a generic function only, when the methods
  before it call on, and never for an ordinary function, which the
  printer writes itself: that is of #73's family, and is said there.
- **The class of an integer** (2026-11-28, version 0.0.70). The class of
  an integer is FIXNUM, with INTEGER above it, which is Julio's issue
  #67. It was INTEGER, and there was no class FIXNUM, so `(defmethod
  half ((n fixnum)) (ash n -1))` was answered with "there is no class
  named FIXNUM". SBCL takes that method, and so do CCL, ECL and ABCL,
  which were asked beside it: the class of 5 is FIXNUM in all four. M20
  had kept to the classes that the standard names, where FIXNUM is a
  type and no class, and the price was a program that those four take
  and that was refused here.
  FIXNUM is a row in the table of the classes that the language begins
  with (lisp/clos.lisp), below INTEGER, so the classes above a 5 are
  FIXNUM, INTEGER, RATIONAL, REAL, NUMBER and T, as SBCL has them: a
  method for INTEGER fits a 5 as it did, and one for FIXNUM comes
  before it. The substrate says INTEGER of every integer as before
  (`%TYPE-OF`), and `class-of-kind` makes the class FIXNUM of that, for
  `class-of` and for a call alike. Every integer is one, since there
  are no larger integers yet. `type-of` is the name of the class, so
  it says FIXNUM, and `print-unreadable-object` with `:type t` writes
  `#<FIXNUM>`. `typep` had a line of its own for the name, which is
  gone: FIXNUM is a class to it like any other. Nothing in C changed.
  DESIGN.md ("Objects") has what was decided, and why the other way
  before.
  The tests. tools/objects.txt has thirteen forms more, which
  lisp/clos.lisp under SBCL, SBCL's own object system and a kernel
  answer alike: the class of 5, of 0, of a negative integer, of the
  largest integer and of the smallest; that it is the class which
  `find-class` gives for the name, another than INTEGER's, and one
  that is built in; the issue's method, and what it gives for a 10 and
  a -9 and that it is no method for a string; a generic function with a
  method for each of the six classes, every one of which calls on, so
  that a call says the order they stand in; a method for FIXNUM given
  to a generic function that had answered for an integer before, and
  one for FIXNUM and INTEGER to one of two arguments, which comes
  before the one for INTEGER and INTEGER; `typep` with the name, with
  the class itself and inside `or`, `and` and `not`; `typecase`; and
  `type-of` of a negative integer, which SBCL calls FIXNUM too. What
  the two systems put differently is asked of lisp/clos.lisp alone
  (lisp/host/tests.lisp): the type of 5, of 1 and of 0, where SBCL
  says `(INTEGER 0 4611686018427387903)` and BIT, that there is no
  class BIGNUM, and the classes above FIXNUM as the file keeps them;
  and a check asks SBCL for its side of that, so that the lines which
  say so stay true. tools/resumed.txt, on all three machines,
  asks for the class of 5 in a world that came back, and the manual's
  session on types shows the class, the type and the issue's method.
  Nineteen mistakes were planted, one at a time, and all were noticed.
  Sixteen were in lisp/clos.lisp, the stand-in and the transcript,
  each with the host tests up to the end of FORMAT's section after it:
  an integer of the class INTEGER, or T; a character that is a FIXNUM;
  FIXNUM below RATIONAL, below T, above INTEGER; a `typep` that says
  yes to everything for the name, or no; a call that goes by INTEGER
  where `class-of` says FIXNUM, and the other way round; a `type-of`
  that says INTEGER; a method for FIXNUM that comes after the one for
  INTEGER; a form in the transcript that SBCL answers differently. The
  transcript noticed fifteen, and the sixteenth, FIXNUM below NUMBER
  and INTEGER in that order, which no order of the classes satisfies,
  stopped the file from loading. Three of them were planted again in a built
  copy of the tree, with five boots after each: the boot of the
  transcript and the manual's stopped at all three, and
  tools/resumed.txt at the one where an integer is of the class
  INTEGER.
  The host tests' time. On the last two runs of CI on a slow runner the
  host tests had taken 117.4 and 117.8 of their 120 seconds (issue
  #122), so thirteen forms and two checks could not simply be added. A
  form of the transcript, and of the tests that chance writes, is given
  to lisp/clos.lisp and to SBCL's own object system, and SBCL compiled
  each one for each. The ones for lisp/clos.lisp are now evaluated by
  SBCL's interpreter (`answer-of`, `sb-ext:*evaluator-mode*`): the file
  itself is compiled as it was, and a form asks the same of it either
  way. The object system's section takes 0.51 seconds on the Mac where
  it took 0.64 on main and 0.67 with the new forms compiled, three runs
  of each in turn, with fifteen checks more, 29,890 for 29,875. The
  forms for SBCL's own object system stay compiled, as its users' are:
  with those interpreted too the section takes 0.33 seconds, but SBCL
  then answers one form of the transcript differently, where the next
  `make-instance` fills a slot again that the instances share and that
  was made unbound. All sixteen mistakes above were planted with the
  interpreter in place.
  Measured: the world has no function more, 2,836 on AArch64, and the
  self-test no text more, 561, so the first boots do what they did.
  `make test` on the Mac, with a container running beside it, takes 643
  seconds, the first x86_64 boot 63 and the boot of the transcript 23,
  where it took 24; in a container of Ubuntu 26.04, where both machines
  are emulated as on CI, `make` and `make test` take 1,007 seconds, the
  first x86_64 boot 75, the boot of the transcript 42, where it took 39,
  and the boot that collects at every safe point 224. Under the SBCL of
  that container, which is CI's, the object system's section of the host
  tests takes 0.56 seconds where it took 0.70, three runs of each in
  turn. `make sanitize` passes in 20 seconds; the boots on checked
  kernels were left to CI, since nothing in C changed but the version.
  A copy of the disk of Julio's machine, which ran 0.0.69, with a copy
  of his work disk took the build at once, with the 21 forms of his
  `/home/defined.lisp`, his commands, his calendar and Galculator; the
  issue's forms were typed there, and the method for FIXNUM was still
  there, and called, after a start in the world that it saved.
  What it left: there is no class BIGNUM beside FIXNUM, since nothing
  is a bignum yet. ClaraOS refuses a method for it, and `(typep 5
  'bignum)` is an error (#265).
- **Method combinations** (2026-11-28, version 0.0.71). The methods of a
  generic function can be put together in other ways than the standard
  one, which is Julio's issue #68. `(defgeneric total (thing)
  (:method-combination +))` was answered with "which is not here yet",
  a method with `+` before its parameters was refused, and there was
  no `define-method-combination`. All three are taken now, and with a
  second method for NUMBER that gives 100, `(total 5)` is 105, as in
  SBCL. The nine combinations that Common Lisp has built in are there,
  `+`, `and`, `append`, `list`, `max`, `min`, `nconc`, `or` and
  `progn`, with `:most-specific-last`; `define-method-combination` in
  its short form (`:operator`, `:identity-with-one-argument`) and in
  its long form (groups of methods by patterns or by a function,
  `:order`, `:required`, `(:arguments ...)`, `(:generic-function ...)`,
  `call-method`, `make-method`); `method-qualifiers`,
  `invalid-method-error` and `method-combination-error` for the body of
  a long form; and `(:argument-precedence-order ...)` in `defgeneric`,
  which the same issue named. `nconc` came with them, in
  lisp/boot.lisp: it is one of the nine operators and was not there.
  Every combination but STANDARD makes a form of the methods that fit,
  `(+ (call-method one) (call-method other))`, which is evaluated once
  for each list of methods that a call comes to and kept under that
  list (`combined`, lisp/clos.lisp); STANDARD is put together of
  closures as it was, and a call there does what it did. Three things
  are not as in SBCL, on purpose. A method whose words before its
  parameters have no place in the combination of its generic function
  is refused when it is defined, as it was for STANDARD, where SBCL
  waits for the call. A `defgeneric` without `:method-combination` is
  STANDARD also for a generic function that had another, where SBCL
  leaves it. And a `defgeneric` lets go of the methods that have no
  place under the combination it names, where SBCL keeps them and
  fails at every call that one of them fits: nothing here takes a
  method away, and a world that is made again of what was typed
  refuses them too. A combination that is defined again is followed by
  the generic functions that have it. Nothing in C changed but two
  rows of the self-test, for `nconc`. DESIGN.md ("Objects") has what
  was decided, and the other ways.
  The tests. tools/objects.txt has 73 forms more, 348 in all, which
  lisp/clos.lisp under SBCL, SBCL's own object system and a kernel
  answer alike: the issue's forms; `:around` methods around a
  combination of the short form, `next-method-p` and `call-next-method`
  in a method of one, one method by itself with two values, under `+`
  and under `list`; each of the nine, by two methods for an integer;
  the most specific method first and last; a method for one particular
  object; a function that SETF writes with; a short form with an
  operator of its own, with the name as the operator, and defined
  again with another; what `defgeneric` and `define-method-combination`
  refuse; a long form with `:around` methods and a `make-method`, in
  which a method that calls on with another argument is followed; its
  groups by a function, by patterns with `*`, in either order, with a
  group that has to have a method and has none; `(:arguments ...)` with
  every kind of parameter, and `(:generic-function ...)`; the two ways
  for a body to refuse; a combination that is defined again in the
  other form, twice, with a method of the old one left each time,
  which the call names; `call-method` and `make-method` where they
  mean nothing; and the order of three arguments of three classes,
  named twice and then left out. What the two systems put differently
  is asked of lisp/clos.lisp alone (lisp/host/tests.lisp), with SBCL's
  side beside it where a line says what SBCL does: the method that is
  refused when it is defined; the `defgeneric` that goes back to
  STANDARD and lets go of the methods without a place, and leaves one
  that it cannot ask about; the options that SBCL takes twice or
  without knowing them; a variable of `(:arguments ...)` for an
  argument that the generic function has no parameter for, which SBCL
  makes NIL where the standard has what the variable says itself; and
  what is kept under a list of methods, and when it is let go. Chance
  writes methods for two generic functions with LIST, the most
  specific first and last, and for one with a long form of four
  groups, 40 definitions with the words before the parameters picked
  from nine, and 80 calls, which the two systems answer alike. How a
  `define-method-combination` and a method with a combination's name
  before its parameters are kept as text is asked beside the other
  definitions. tools/resumed.txt, on all three machines, defines a
  generic function with `+` in a world that came back, for an instance
  that came back with it, and asks for what only this system does: the
  method that is refused, and the two that are gone after a
  `defgeneric`. The manual has a section of its own ("How methods are
  put together") whose sessions are typed at a kernel, and after a
  start in the world that they saved its three generic functions
  answer as before.
  Eighty-one mistakes were planted in lisp/clos.lisp and the transcript,
  one at a time, each with the host tests up to the end of the object
  system's section after it, two seconds a case, and eighty were
  noticed. In the patterns of a group: a `*` that takes nothing, none
  for a single word, a pattern whose end takes more words. In the
  groups: every method in the first, a function that is not asked, the
  other order by default, a `*` taken for a function, `:order` and
  `:required` not read, a `:description` refused, anything taken for a
  group. Where a method is defined: `:around` refused and anything
  taken, under each of the three kinds of combination, no check at
  all, the words of another kind in the error, a function that is not
  there yet taken for a no. In the short form: the order the other way
  and never the other way, the `:around` methods the least specific
  first, one method always and never through the operator, `:around`
  methods called without a method that gives a value, a method without
  a place passed over and called, the operator always LIST, `:operator`
  and `:identity-with-one-argument` not read, any option taken. In the
  long form: the two orders exchanged and any order taken, a group
  that has to have a method not asked, a method without a place passed
  over, a text before a declaration left in the body, the generic
  function handed over as its structure, what `defgeneric` wrote not
  handed on. In the form: a `make-method` that keeps the arguments it
  was made with, a `call-method` that forgets what comes next. In
  `(:arguments ...)`, ten: each kind of variable one place off, always
  there, without what it says itself, or forgotten. In what is kept:
  kept under nothing, kept across a new method, kept across a
  combination that is defined again, and a combination that is defined
  again and not followed. In `defgeneric`: the combination left as it
  was, the methods without a place kept, every method let go, what was
  kept not let go, the function made before the checks, an option
  twice, STANDARD with options, any option and no option for a short
  form, a name that is no combination taken for STANDARD. In the order
  of the arguments: the places turned round, names that need not be
  all of them, the precedence lists and the methods left in the old
  order. Among the ten: LIST without its operator for one method, `+`
  always through it, no NCONC. And a name of the system's defined as a
  combination, the three functions for a body saying nothing and
  taking anything, `call-method` and `make-method` taken anywhere, no
  class for a combination, and an answer in the transcript that SBCL
  does not give. The one that was not noticed is the declarations of a
  long form's body left out of what it comes to, which changes nothing
  that can be seen here: the kernel reads a declaration and does
  nothing with it. Six of the eighty-one were planted again in a built
  copy of the tree, and three more in `nconc`, which SBCL never loads,
  with boots after each. The three in `nconc` stop the first boot at
  the self-test, in five seconds. Of the six, the boot of the
  transcript at an AArch64 kernel stopped at all, tools/resumed.txt at
  the two that only this system does, a method that is taken where it
  should be refused and a `defgeneric` that leaves the combination,
  and the manual's sessions at two. Listing the mistakes before
  planting them found five forms of the transcript that could not have
  told a wrong answer from a right one, and they were changed until
  they could: an `:around` method that should not be called has to do
  without `call-next-method` to show that it was not; a method behind
  a `make-method` has to give back its argument to show that another
  argument reached it; `(:generic-function ...)` has to be asked
  whether it is a function; the three arguments whose order is named
  have to be of three classes, with the methods defined in another
  order than the right one; and a text has to stand before a
  declaration.
  The host tests' time. On the last runs of CI on a slow runner the host
  tests had taken 117.4 and 117.8 of their 120 seconds (issue #122), so
  73 forms, the methods at random and some forty checks could not
  simply be added. The forms that chance writes for both systems
  (`both`), and the classes at random before them, are now interpreted
  for SBCL's own object system too, as the forms for lisp/clos.lisp
  have been since 0.0.70 (`*theirs-compiled*`, `answer-of`): what they
  ask is which classes can be put in an order and which methods run,
  and compiling each of those forms for SBCL was a third of what they
  took. The forms of the transcript stay compiled for SBCL, for the one
  that it answers differently when it is interpreted. The object
  system's section takes 0.51 seconds on the Mac where it took 0.51 on
  main, three runs of each in turn, and 0.55 for 0.54 under the SBCL of
  CI's container, with 242 checks more, 10,081 for 9,839; with
  everything compiled as before, the first 70 forms of the transcript
  by themselves took it to 0.57 on the Mac. The whole of the host tests
  has 30,133 checks for 29,890, and takes 89 seconds on the Mac.
  Measured: the world has 55 functions more, 2,891 on AArch64, and the
  self-test two texts more, 563. Where x86_64 is emulated on the Mac
  the world is loaded in 10.63 seconds where main's is in 10.50, by the
  kernel's own figure (10.65, 10.61 and 10.62 against 10.61, 10.54 and
  10.36, the two builds booted in turn): that is lisp/clos.lisp, a
  quarter longer than it was. CI's first x86_64 boot had a second or
  two of its ninety left on a slow runner (issue #213), so six small
  checks went from tools/session.txt to tools/resumed.txt, where a boot
  takes seconds: a form of that kind takes 0.023 seconds there (forty
  of them, typed at an emulated kernel, took 0.93), which is 0.14 for
  the 0.12. The boot takes 60 to 62 seconds on the Mac before and
  after. A call: at an AArch64 kernel that the Mac runs itself, 100,000
  calls of a generic function with `+` and two methods take 20
  milliseconds, as many as of one with one method the standard way,
  where the standard way with two methods of which the first calls on
  takes 40; with LIST and a method for one particular object, where
  what the methods come to is looked up under their list at every
  call, they take 120. At an emulated x86_64 kernel the first call of
  `(total 5)`, which evaluates the form, takes 10 milliseconds and the
  next ones none that the clock shows, and 100,000 of them take 360
  where a generic function with one method takes 210. `make test` on
  the Mac takes 647 seconds with a container running beside it, the
  first x86_64 boot 62 and the boot of the transcript 23, as before,
  with 348 forms for 275. In a container of Ubuntu 26.04, where both
  machines are emulated as on CI, `make` and `make test` take 1,014
  seconds, the first x86_64 boot 75 as on main, the boot of the
  transcript 46 where it took 42, and the boot that collects at every
  safe point 224, as it did. `make sanitize` passes in 20 seconds, and
  `make test SANITIZE=undefined` in 651 on a copy of the tree, with the
  C as it is now and before the last change to lisp/clos.lisp. A copy
  of the disk of Julio's machine, which ran 0.0.69, with a copy of his
  work disk took the build at once, with the 21 forms of his
  `/home/defined.lisp`, his commands, his calendar and Galculator. The
  issue's forms and the manual's long form were typed there and
  written into that file; they answered after a start in the world
  that it saved, where a `defgeneric` of TOTAL without the option then
  left it with no method; and they were there again, 28 forms, in a
  world that a further upgrade made of the text.
  What it left: a `defgeneric` that is evaluated again keeps the methods
  that the earlier one defined with `:method`, where SBCL takes them
  away, which was so before and is why the transcript has no such form
  (#268, done in 0.0.313). A form that is typed again stands in the
  text that is kept
  where the first one stood, before what it now needs: a `defgeneric`
  that names a combination which was defined after it is passed over
  when a world is made again of that text, as a class is that was made
  a kind of a later one (#269). What `:documentation` says is
  forgotten, in `define-method-combination` too, and there is no
  `documentation` and no `describe` (#270). And what `defgeneric`
  writes after the name of a combination of the long form is refused
  at the first call, as in SBCL, but in the substrate's words (#271).
- **An instance that is given another class** (2026-11-28, version
  0.0.72). `change-class` is there, which is Julio's issue #69, and with
  it the three of its family that the issue names:
  `update-instance-for-different-class`,
  `update-instance-for-redefined-class` and `make-instances-obsolete`.
  `(change-class *a* 'savings)` was answered with "the function
  CHANGE-CLASS is not defined". Now the account is a SAVINGS, the same
  object as before, with its owner, its balance and a rate of 2, as in
  SBCL. An instance that is given another class keeps the slots that
  both classes have, by name, a slot that the instances of the old
  class had between them among them; what the new class has besides is
  new to it, and begins as the class says or as a keyword after the
  class says; and what it had besides is dropped. Then
  `update-instance-for-different-class` is called with the instance as
  it was and as it is, which is where a program's methods have their
  say: the instance as it was is a second instance, of the old class,
  with the old slots. An instance whose class was defined again was
  brought up to it before, and that now ends in a call of
  `update-instance-for-redefined-class` with the names of the slots
  that are new, the names of the ones that went and what those held, so
  that a method can carry something over from a slot that went.
  `make-instances-obsolete` has the instances of a class, and of the
  classes below it, go through that once more. A change or an update
  that does not go through, over a keyword that nothing takes, an error
  in a method or in the form for a slot's first value, leaves the
  instance as it was, and an update is tried again at the next look,
  both as in SBCL: until now a form for a first value that failed left
  an instance with its new slots empty. Three things are not as in
  SBCL, on purpose, each as the standard has it: the names that the two
  generic functions are told come in the order of the class's slots,
  where SBCL has them the other way round; a slot that went without a
  value is among the ones that went; and a slot that stays without a
  value still has none, where SBCL fills it. One thing was found on the
  way and put right: REINITIALIZE-INSTANCE held its keywords against
  the methods of INITIALIZE-INSTANCE in place of its own, so a keyword
  of a method of REINITIALIZE-INSTANCE was refused, and one that only a
  new instance takes was taken. Nothing in C changed. DESIGN.md
  ("Objects") has what was decided, and the other ways.
  The tests. tools/objects.txt has 122 forms more, 470 in all, which
  lisp/clos.lisp under SBCL, SBCL's own object system and a kernel
  answer alike: the issue's forms; a change to a class below, back to
  the one above, and with keywords for a new slot and for one that was
  kept; a slot without a value that both classes have, with a first
  value in the new class; a slot that the instances shared and each
  then has, with a value and without one, and the other way round;
  methods of `update-instance-for-different-class` before, after and
  around, which see the classes of the two instances, the old slots of
  the one and the new ones of the other, and a keyword of such a
  method; a keyword that nothing takes, with `:allow-other-keys`, and
  one without a value; a keyword of a method of SHARED-INITIALIZE; a
  method that fails after it has written to the instance, and a form
  for a first value that fails, after each of which the instance is
  what it was; what cannot be given another class and what is no
  class; `:default-initargs`, which are MAKE-INSTANCE's alone; a method
  of `change-class` itself; the methods of a generic function before
  and after; and a change to the class that the instance has. For a
  class that is defined again: nothing until the instance is looked at;
  the three lists that a method is told; no call when the slots are the
  ones that were there, and one when their order is another; what an
  `:after` method sees of the instance; a value carried over from two
  slots that went; a class that is defined twice between two looks;
  keywords for a call by hand; a form for a first value that fails,
  and a method that fails, twice, with what the instance held handed
  to it again the third time; `make-instances-obsolete` by a class and
  by a name, for the instances of the class and of a class below it and
  none of a class above, with a slot that was written kept; a class
  that is defined again elsewhere, which tells nobody; a call of a
  generic function, which brings an instance up, and CLASS-OF, which
  does not; an instance that waits and is given another class; a class
  that nothing has looked at since a class above it was defined again,
  as the class that an instance is given; and what
  REINITIALIZE-INSTANCE takes. What the two systems put differently is
  asked of lisp/clos.lisp alone (lisp/host/tests.lisp), with SBCL's
  side beside it where a line says what SBCL does: a class that is
  given another class, which is refused here and which SBCL goes
  through with; the instance as it was, kept by a method; the order of
  the names, and a slot that went without a value; a slot that stays
  without one, which SBCL fills; and an instance that is made after
  its class was told that its instances are obsolete, which SBCL
  brings up as it is made. Chance gives the instances of the classes
  that are defined again another class of the thirty, fifty times,
  with a class defined again before every fifth and
  `make-instances-obsolete` before every seventh, and after each the
  instance and one other say their class, the methods that run for
  them and every slot with what it holds, which the two systems answer
  alike. The manual has a section of its own ("An instance that is
  given another class") and a second session under "A class that is
  defined again", both typed at a kernel.
  Forty-seven mistakes were planted in lisp/clos.lisp, one at a time,
  each with the host tests up to the end of the object system's section
  after it, two seconds a case, and all were noticed. In the change: a
  slot that is kept not copied, one that was shared not copied, what is
  new worked out from the old instance's own slots alone, a slot
  without a value counted as new, the instance as it was made of the
  new class or with the new values, the generic function not called or
  called without the keywords, the class given back in place of the
  instance, a name that drops the keywords, a class that is not worked
  out anew, a class taken for an instance, any kind of class and any
  kind of object taken. In putting back: nothing put back, the class
  not, the values not, after a change; nothing, the names alone, the
  values alone, after an update. In the keywords: not looked at, the
  methods of one of the two generic functions alone, of none, of
  INITIALIZE-INSTANCE for REINITIALIZE-INSTANCE and the other way
  round, `:allow-other-keys` not heeded, not handed on to
  SHARED-INITIALIZE, the words of an error. In bringing up: every slot
  among the ones that went, a slot without a value in what they held,
  the value before the name, a kept slot among the new ones, the lists
  the other way round, the generic function not called. In
  `make-instances-obsolete`: the number left as it is, the class's own
  mark alone looked at, every class above marked as well, the mark not
  set or not looked at, a new vector at every number, the class given
  back for a name and the number for a class. One more was written
  down and not planted, `change` without the look that brings the
  instance up: the call of `change-class` has done that before
  `change` is reached, as any call of a generic function does, and the
  look is there for a method of `change-class` that makes the instance
  wait again. Writing the list found that the form with the keyword
  that has no value could not be answered in this file's words while a
  method with `&key` runs first, which fails in SBCL's own, and it was
  typed for two classes that have no such method. Six of the forty-seven
  were planted again in a built copy of the tree, with boots after
  each, and a seventh copy was left as it was. The boot of the
  transcript at an AArch64 kernel stopped at all six; the manual's
  sessions stopped at the four that they have a form for, a change that
  is not put back, a slot that is not kept, the generic function not
  called for an instance that is brought up, and the keywords not handed
  on; and the copy that was left alone passed all three boots.
  What SBCL does was asked of SBCL first, and three of its answers were
  not expected. It keeps the instance as it was where the standard lets
  it, on the stack: a method that keeps it has something that cannot
  be looked at afterwards, and an error that names it, an unbound slot
  read in a method, ends SBCL 2.6.10 with a memory fault when the error
  is written. It goes through with `change-class` for a class, which is
  an instance of a class with STANDARD-OBJECT above it, and has lost
  the class. And right after `make-instances-obsolete` it brings a new
  instance up as it is made, and one that is given a class of that
  family twice. The transcript keeps away from all three.
  The host tests' time. The object system's section takes 0.44 seconds
  on the Mac where it took 0.48 on main, three runs of each in turn,
  with 305 checks more; the whole of the host tests has 30,438 checks
  for 30,133. The 122 forms, the checks beside them and the changes at
  random had taken it to 0.58, of which SBCL's compiler was the larger
  part: the forms of the transcript were compiled for SBCL's own object
  system, 348 of them until now, for one that it answers otherwise when
  it is interpreted. They are interpreted for it now, as the forms for
  lisp/clos.lisp have been since 0.0.70 and the ones that chance writes
  since 0.0.71, and that one form is compiled, by a piece of its text
  (`*compiled-for-theirs*`): the transcript takes 0.09 seconds where it
  took 0.21, and no other of the 470 forms is answered otherwise.
  Under the SBCL of CI's container, 2.6.0, the section takes 0.52, 0.52
  and 0.55 seconds where main's takes 0.55, 0.56 and 0.55, and every
  check passes there, the ones of SBCL's side among them.
  The transcript's boot. In CI's container, where x86_64 is emulated as
  on CI, the boot that is typed the transcript took 58 seconds of its
  90 with the 470 forms, where it had taken 46 with 348: 25 seconds from
  the files to the prompt, 21 for the forms that were there and 13 for
  the new ones, a tenth of a second a form, which is some 80 seconds on
  a slow runner. So that boot starts from the world that the first
  x86_64 session saved, since this version, as the boot for FORMAT's
  transcript starts from the AArch64 one, and the transcript begins with
  `(cl:in-package "COMMON-LISP-USER")` for it: 47 seconds in the
  container, and 10 on the Mac where it took 25. Three names that
  tools/session.txt has defined are there when the transcript is typed,
  `tank`, `depth` and `lit`, and the forms that define them again
  answer as they did.
  Measured: the world has 14 functions more, 2,905 on AArch64, and
  lisp/clos.lisp 1,836 lines for 1,687. Where x86_64 is emulated on the
  Mac the world is loaded in 10.76, 11.13 and 10.79 seconds where
  main's is in 10.84, 10.70 and 10.69, by the kernel's own figure, the
  two builds booted in turn: a difference that is within what one boot
  differs from the next, and some 0.05 seconds by the length of the
  file. CI's first x86_64 boot had a second or two of its ninety left
  on a slow runner (issue #213), so four small checks went from
  tools/session.txt to tools/resumed.txt, where a boot takes seconds,
  some 0.09 seconds of typing there. `make test` on the Mac takes
  644 seconds, the first x86_64 boot 61 as before. In a container of
  Ubuntu 26.04 `make` and `make test` took 1,025 seconds with the
  transcript's boot still from the files, the first x86_64 boot 75 as
  on main and the boot that collects at every safe point 226; the host
  tests, the transcript's boot from the saved world and `make site`
  were run there again after that change. A copy of
  the disk of Julio's machine, which ran 0.0.69, with a copy of his
  work disk took the build at once, with the 21 forms of his
  `/home/defined.lisp`, his six commands that push, pull and load, his
  three records, his calendar, and Galculator and Calendar in the list
  of applications; none of his files has one of the four names. The
  issue's forms were typed there, and after a start in the world that
  it saved the account was still a SAVINGS, and was given another
  class and brought up once more.
  What it left: a slot that the instances of a class had between them,
  and that each has for itself once the class is defined again, begins
  as the new definition says where Common Lisp has it keep what the
  slot held, which was so before and is why no form of the transcript
  about a class that is defined again has such a slot (#273).
  `change-class` keeps such a value.
- **A function of the name (SETF name)** (2026-11-28, version 0.0.73).
  `(defun (setf third-of) (value list) ...)` is there, which is Julio's
  issue #70, and with it the three other forms that the issue shows:
  `#'(setf third-of)`, `(fboundp '(setf third-of))`, and an FLET or a
  LABELS that makes such a function for the forms inside it. The four
  were answered with "(SETF THIRD-OF) cannot be the name of a function",
  "is not the name of a function" and "FBOUNDP wants a symbol", and
  answer as SBCL does now. COMPILE and DISASSEMBLE take such a name as
  well, since they take the name of a function. Until now the function
  that SETF writes a place with was a generic function or nothing, made
  by DEFGENERIC, DEFMETHOD or the accessor of a class. It lived in a
  symbol of its own that the name keeps, and that is where the new forms
  put theirs and look for it: nothing changes for the machine, which has
  no instruction that knows of such a name, and a place is written by
  the call of a symbol's function like any other. The function has the
  name as it was written, `#<FUNCTION (SETF THIRD-OF)>`, DEFUN gives
  that name, and the block around its body is called `third-of`. A
  function of FLET's or of LABELS' comes before the one that everybody
  has, for a SETF inside the form and for FUNCTION there, and a function
  that was made inside goes on calling it. A macro cannot have such a
  name.
  What a place says that no function writes. A place whose name has
  been written as `(setf name)` where a function is named, in a DEFUN,
  an FLET or a `#'`, says "the function (SETF NAME) is not defined",
  which is what a call says and what SBCL says of every such place. A
  place whose name never was says "SETF does not know the place", as
  before (#276). FBOUNDP makes nothing of a name that it is asked
  for. `(fboundp 5)` says "FBOUNDP wants the name of a function" where
  it said "a symbol", and COMPILE "a symbol or (SETF symbol)".
  How it is made. `lisp_setf_symbol` (eval.c) is the one place that
  knows the symbol of such a name, and makes it; `cl::%setf-name`, which
  lisp/boot.lisp had in Lisp, is that function now. The evaluator's
  DEFUN, FUNCTION, FLET and LABELS and FBOUNDP go through it, and the
  compiler's four through `known-as` (lisp/compiler.lisp), the one place
  where that file names something of the substrate's that begins with a
  %, under `#+clara`: under SBCL such a function is known by its name,
  which is what SBCL's FDEFINITION takes and what SBCL's SETF asks for,
  so the tests there hold the compiler to SBCL's own answers. The name
  of a function, and of code, is a symbol, `(setf symbol)` or NIL from
  here on. One place took it for a symbol without looking,
  `clara.native:translate-all`, which a function of such a name that was
  made while nothing was translated would have stopped.
  How it was checked. 17 texts of the evaluator's self-test and 3 of the
  ones for COMPILE, which every boot from the files evaluates, compiles
  three ways and has the processor run: the issue's forms, the block,
  one of FLET before the one that everybody has, two of LABELS that call
  each other, the place outside the form, and what is refused, in the
  words of each form. Under SBCL the compiler is given the same forms
  and held to what SBCL makes of them, and the transcript of the object
  system has an accessor's function by `#'(setf cork)`, a DEFUN beside
  it and an FLET over it, answered alike by lisp/clos.lisp, by SBCL's
  own object system and by a kernel. The session of a world that came
  back types a function of that name while nothing is translated, has
  everything translated, lists its instructions by its name and calls
  one of FLET's in its place; the manual's own session has the issue's
  forms, and asks for the function again after a start from the saved
  world. The host tests have 30,521 checks for 30,439.
  34 mistakes were planted, one at a time in a copy of the
  tree, in eval.c, builtin.c, vm.c, lisp/boot.lisp, lisp/compiler.lisp,
  lisp/native.lisp and the machine of the tests, and each was noticed,
  by a boot or by the host tests, with a copy that was left alone
  passing both. Writing them down first showed three that nothing would
  have noticed: the name of the symbol itself, FBOUNDP making a symbol,
  and DISASSEMBLE by such a name; and two were first noticed by nothing,
  that one and the look in `translate-all`, since the texts of the
  self-test are read in a package that is gone before anything is
  translated. They have their forms in tools/resumed.txt.
  Measured. Where x86_64 is emulated on the Mac, the kernel's clock says
  19.62 seconds at the first form that is typed where main's says 19.43,
  three boots of each in turn, which differ by 0.3 among themselves: the
  compiler compiles itself and lisp/boot.lisp in 1.65 seconds for 1.60,
  and the processor runs the texts in 1.74 for 1.67. The texts were 24
  at first, then ten longer ones with HANDLER-CASE around each refusal,
  which cost more than the 24 had, and are 20 short ones now. CI's first
  x86_64 boot had a second or two of its ninety left on a slow runner
  (issue #213), so six checks that ask nothing of a first boot went from
  tools/session.txt to tools/resumed.txt, some 0.14 seconds of typing on
  the Mac and more where typing is dearer. The world has three
  functions more, 2,908 on AArch64; lisp/compiler.lisp has 1,440 lines
  for 1,410, and the self-test 507 texts for the evaluator where it had
  490.
  `make test` on the Mac takes 640 seconds, the first x86_64 boot 61 as
  before; after that run the session of a world that came back got its
  forms about the translator and a line of the manual's session was
  broken in two, and the five boots that type those were run again.
  In a container of
  Ubuntu 26.04 `make test` took 1,010 seconds, the first x86_64 boot 75 as
  on main, the boot that is typed the transcript 47 and the boot that
  collects at every safe point 227.
  Both sanitizers were run, since C changed: `make sanitize` ended
  without a report, and the twenty-one boots of `make test
  SANITIZE=undefined` passed in 652 seconds on the Mac.
  A copy of the disk of Julio's machine, which ran 0.0.69, with a copy
  of his work disk took the build at once, with the 21 forms of his
  `/home/defined.lisp`, his six commands that push, pull and load, his
  three records, his calendar, and Galculator and Calendar in the list
  of applications; none of his files has a place that a function
  writes. The issue's forms were typed there, and after a start in the
  world that it saved the function `(setf third-of)` was still there.
  What it left: FDEFINITION is not there, and the two functions of
  `clara.native` that take a function or a symbol take no such name
  (#275, there since 0.0.186; FMAKUNBOUND, which was left with them,
  came with 0.0.74, below); what a place says that no function writes,
  above
  (#276); a function `(setf car)` is taken and never called, since a
  place that DEFSETF knows is written its way (#277); and SETF
  does not see a macro of MACROLET in a place, which is older and was
  met here (#278).
- **A name has one function** (2026-11-29, version 0.0.74). A DEFMETHOD
  or a DEFGENERIC for a name that has an ordinary function, or a macro,
  is refused, which is Julio's issue #75: "AREA is an ordinary function
  or a macro: FMAKUNBOUND takes it away first". Until now the function
  that a DEFUN had defined went without a word, and the first sign of
  it was a call that no method fitted; only a function of the system's
  was refused. SBCL refuses the same two forms, "AREA already names an
  ordinary function or a macro", which is what the standard asks for.
  FMAKUNBOUND came with it, since the issue's own words are that
  refusing wants a way to take a function away first:
  `(fmakunbound 'area)` takes the function of a name away, or its macro,
  or its generic function with all its methods, `(fmakunbound '(setf
  area))` does that for a function that SETF writes with, and either
  gives the name back. A name of the system's is refused, "CAR is a
  function of the system's, and cannot be taken away", and so is what
  is no name of a function. The other way round nothing changed: a
  DEFUN for a name that has a generic function is taken, where SBCL
  takes it with a warning. Of the three choices that the issue lays out,
  to refuse, to warn and to leave it, this is the first.
  Two things that follow from it. A class whose definition names an
  ordinary function for one of its slots, by `:reader`, `:writer` or
  `:accessor`, is refused before anything of it is changed: it failed
  half way before, for a function of the system's, with the class
  defined and some of its readers. And what is kept as text follows
  the world: `(fmakunbound 'area)` typed at a prompt takes out of
  /home/defined.lisp the DEFUN or the DEFMACRO of that name, its
  DEFGENERIC and every DEFMETHOD of it, as the window manager's two
  functions take out what defined an application, so a world that is
  made of the text has no function there either and takes the method
  that was refused before.
  How it is made. `refuse-function` in lisp/clos.lisp, which
  `ensure-generic` asks before it makes a generic function and
  `ensure-class` for the names of the readers and writers; FMAKUNBOUND
  in lisp/boot.lisp over a function of the substrate's, `%FMAKUNBOUND`,
  which goes through `lisp_set_function` so that an instruction which
  stands for a function in C knows; and a third clause in `taken-back`
  (lisp/system.lisp), with a key that stands for every key that begins
  with its text, for the methods of one name.
  How it was checked. The transcript of the object system has the
  issue's forms and the way on, a function of the name `(setf name)`
  among them, answered alike by lisp/clos.lisp, by SBCL's own object
  system and by a kernel; the host tests ask lisp/clos.lisp alone for
  what SBCL puts differently, a macro, which SBCL has lost by the time
  it has refused the method, and the class that is refused whole, where
  SBCL leaves it defined; they type the forms into a `/home/defined.lisp`
  that has a DEFUN, a DEFMACRO, a DEFGENERIC and methods of that name
  and of names that begin alike; four texts of the evaluator's
  self-test are about FMAKUNBOUND, with names in no package, since a
  name of the self-test's own package is the system's; and the manual's
  session has the issue's forms.
  Eight mistakes were planted, one at a time: four in lisp/clos.lisp,
  which the host tests noticed, and four in builtin.c and
  lisp/boot.lisp, each in a copy of the tree that was built and booted,
  which the self-test noticed.
  The refusal found one thing by itself. The transcript of the object
  system is typed in the world that the first x86_64 session saved, and
  it defined two generic functions, `depth` and `lit`, under names that
  tools/session.txt gives to ordinary functions: the first whole run
  refused both there, where a boot from the files and both systems
  under SBCL took them. They are `deepness` and `aglow` now.
  What it left: what FMAKUNBOUND does not take out of the text, a
  function that a DEFCLASS made for a slot among it (#308). FDEFINITION
  and the two functions of `clara.native` that take no such name are
  still #275 (there since 0.0.186).
- **The keywords of a call** (2026-11-29, version 0.0.75). A call of a
  generic function with a keyword that none of the methods takes is
  refused, which is Julio's issue #71: `(deposit *a* 10 :nte "rent")`
  says "DEPOSIT does not take the keyword argument :NTE for these
  arguments", and the balance stays what it was, since the look comes
  before any method runs. Until now the keyword went through in
  silence, where an ordinary function refuses one and SBCL stops the
  call with "Unknown &KEY argument: :NTE". A call may have the keywords
  of all the methods that fit it and the ones that DEFGENERIC names
  after &KEY; `:allow-other-keys t` in the call lets any through, the
  first time that the call says it, and so does &ALLOW-OTHER-KEYS in
  one of those methods or in the DEFGENERIC; a method with &REST and no
  &KEY is given what the call has and has no say. An odd number of
  arguments where keywords and values come in turn says "DEPOSIT got an
  odd number of keyword arguments", which a method's function said of
  itself before, `#<FUNCTION (LAMBDA (ACCOUNT AMOUNT &KEY NOTE
  &ALLOW-OTHER-KEYS))>`.
  The rule is the standard's (7.6.5), and it is asked wherever the
  generic function or one of the methods that fit says &KEY. SBCL asks
  only where the generic function's own parameters say it: a generic
  function that DEFGENERIC gave `&rest` and nothing else takes any
  keyword there, whatever its methods say, and is held to its methods
  here. A generic function that a DEFMETHOD makes, there being none,
  has the method's parameters without the method's keywords now,
  `(thing &key)`, as in SBCL, so the keywords of the first method are
  not everybody's. And the six generic functions of the language's own
  that take keywords for an instance, INITIALIZE-INSTANCE,
  SHARED-INITIALIZE, REINITIALIZE-INSTANCE, CHANGE-CLASS and the two
  that begin with UPDATE-INSTANCE-FOR, say `&key &allow-other-keys` as
  the standard writes them: what they may be given is asked of the
  slots as well, where an instance is made or changed.
  How it is made. `effective` in lisp/clos.lisp puts a function around
  what the methods that fit come to, which looks at the arguments after
  the ones that have parameters (`check-keys`); only where
  `accepted-keys` gives a list, so a generic function without keywords
  is called as before, and what a call comes to is kept for the classes
  of its arguments as before.
  How it was checked. The transcript of the object system has 30 forms
  for it, answered alike by lisp/clos.lisp, by SBCL's own object system
  and by a kernel: the issue's forms, the keywords of two methods that
  both fit, a method for one object, a combination of the short form,
  parameters that can be left out before the keywords, `:allow-other-keys`
  with a true value, with NIL, and twice, a keyword that is no symbol,
  and a CALL-NEXT-METHOD with other keywords, which nothing looks at
  again in either. The one thing that SBCL puts differently is asked of
  lisp/clos.lisp alone in the host tests, with SBCL's answer beside it.
  The manual's session has the issue's forms.
  25 mistakes were planted in lisp/clos.lisp, one at a time. The host
  tests noticed 20, and the five that they did not notice each got a
  form in the transcript: two keywords that are not known, of which the
  first is the one to name; a keyword that is written `((:with stuff))`;
  and a method of a program's with `&key` for SHARED-INITIALIZE,
  REINITIALIZE-INSTANCE and UPDATE-INSTANCE-FOR-REDEFINED-CLASS, beside
  a keyword that fills a slot.
  What it left: whether the parameters of a method fit the generic
  function's is asked by their number alone, so a method with `&key`
  is taken for a generic function that has neither `&key` nor `&rest`
  (#298); a function that is no generic function goes by any
  `:allow-other-keys` of a call and not by the first (#309); and
  REINITIALIZE-INSTANCE says of a keyword that it refuses that an
  instance cannot be made (#311).
- **What a class is made of** (2026-11-29, version 0.0.76). A program can
  ask a class, a generic function, a method and a slot what they are
  made of, which is the first of the two halves of Julio's issue #72,
  the metaobject protocol: `(clara.mop:class-precedence-list (find-class
  'savings))`, `(clara.mop:class-slots ...)`,
  `(clara.mop:slot-definition-initargs slot)`,
  `(clara.mop:generic-function-methods #'withdraw)`,
  `(clara.mop:method-specializers method)`. There are 22 such functions,
  the readers of the protocol under the names that it gives them, in a
  package of their own, CLARA.MOP, as SBCL has them in SB-MOP. Until now
  the answers were there as internal functions of CLARA.CLOS, which the
  issue shows, and those give what a class last worked out and not what
  it is once a class above it was defined again; the new ones ask the
  class as it is now, say "5 is not a class" of what is none, and give
  a list that is the caller's own. For a class: the classes that it was
  defined as a kind of, its precedence list, the slots of its own
  definition and the slots of an instance, and what `:default-initargs`
  says, with the form as it was written. For a slot: its name, the
  keywords that fill it, the form that it begins with and the function
  that evaluates it, whether each instance has it or the class, what
  `:type` said, and the names of the functions that read and write it.
  For a generic function: its name, its parameters, its methods in the
  order in which they were defined, how they are put together, and the
  order in which the classes of its arguments count. For a method:
  what it is for, its parameters and its generic function, beside
  METHOD-QUALIFIERS, which was there. A slot is written `#<SLOT
  OWNER>`, and a method combination `#<METHOD-COMBINATION STANDARD>`.
  The half that was left is the larger by far, as the issue says:
  classes of classes and the generic functions under them, which change
  how the object system works (#299; classes of classes are there
  since 0.0.183, "Classes of classes"). Of the half that asks, what a
  class does not know is not there, the classes below it and the methods
  that are for it, and a few readers that have nothing to read here
  (#300).
  How it is made. A slot keeps four things more: the form beside the
  function, the type, and the names of its readers and writers
  (`slot-form`, `ensure-class`, lisp/clos.lisp); a default of
  `:default-initargs` is the keyword, the form and the function, where
  it was the keyword and the function. The 22 are functions over the
  readers of the file's structures, and the package is made by a second
  DEFPACKAGE in the file; site/build.py, which holds the manual's lists
  of names against what the packages export, reads such a form now.
  How it was checked. The transcript of the object system asks both
  object systems and a kernel 19 forms: SBCL's own is given the same
  form with `sb-mop:` in the place of `clara.mop:`, and has to answer
  alike. What the two put differently is asked of lisp/clos.lisp alone
  in the host tests, with SBCL's answer beside it: the order of the
  slots, of the methods and of a slot's keywords, a method for one
  object, the slots of a structure's type, and that every list is the
  caller's own, which the tests write into. The manual has a section
  with a session and a table of the 22.
  30 mistakes were planted in lisp/clos.lisp. The host tests noticed 28
  at once; the two that they did not got their checks, that the slots
  of an instance do not say which functions read them, and that the
  list of a slot's keywords is the caller's own like the others.
  What it left: the second half of the protocol (#299), and the readers
  that are not there (#300).
- **What the printer asks about** (2026-11-29, version 0.0.77). A method
  of PRINT-OBJECT for a type of condition is asked, and a type of
  condition can say in its own words what its conditions say, which is
  Julio's issue #73: `(defmethod print-object ((c low-fuel) stream) ...)`
  writes `#<LOW-FUEL at 3>` at the prompt, in a list, for `~A` and `~S`
  and in the line of an error, and `(:report (lambda (c stream) ...))`
  in DEFINE-CONDITION, which was refused, gives "error: the tank is
  empty at 0". The two things that the issue names as of the same
  family are there as well. A method for STRUCTURE-OBJECT is asked for
  every structure that has none of its own, one for T for those and for
  every condition, and, from the comment on the issue, one for FUNCTION
  for every function that is no generic function. An integer, a list, a
  string and a symbol are still the printer's own, whatever method
  there is.
  A report is a string, or a function of the condition and a stream, as
  a LAMBDA form or by its name; the types below say the same until one
  has a report of its own; and a method of PRINT-OBJECT for the type
  comes before it. Its words are made when the condition is made, as
  the words of a SIMPLE-CONDITION always were, and are what the
  condition says from then on: `~A` writes them, and `~S` writes
  `#<EMPTY-TANK "the tank is empty at 0">`, the type and the words in
  quotes, where SBCL writes the type and an address.
  How it is made. In the printer (print.c) a condition goes to Lisp when
  its type's name has the mark that a structure's type has, or the name
  of a type above it, which the printer finds by the parents that
  DEFINE-CONDITION leaves on the name; and the names STRUCTURE-OBJECT,
  FUNCTION and T have the mark for every structure, every function and
  all of them, looked at only where somebody can be asked.
  lisp/clos.lisp puts the mark there when a method is defined
  (`asked-for-p`). The method of that file for everything, which a
  program's method hands on to, makes the printer's own words without
  asking the printer for what it would hand back: a new function of the
  substrate's, `%PLAIN`, is the printer with nobody to ask. The report
  is lisp/boot.lisp's: `%report` on the name of the type, and
  MAKE-CONDITION makes the text.
  How it was checked. The transcript of the object system has 28 forms
  for a method for a type of condition and for `:report`, a type below
  either, a type that was there before the method, and a method that
  comes before a report, answered alike by lisp/clos.lisp, by SBCL's own
  object system and by a kernel. What a method for STRUCTURE-OBJECT,
  for FUNCTION and for T does only a kernel's printer can show: under
  SBCL such a method would be asked for everything that SBCL itself
  writes. The session of a world that came back has one form that
  defines the three, looks, and puts everything back as it was, and
  one for a condition that is written to be read and for a method that
  hands on. Eight texts of the evaluator's self-test are the report in
  its three forms, a type below one, a type that is defined again
  without it, and the printer's part with a function of the text's own
  in the place of PRINT-OBJECT. The manual's sessions have the issue's
  forms.
  15 mistakes were planted, in print.c, builtin.c, lisp/boot.lisp and
  lisp/clos.lisp, each in a copy of the tree that was built and booted:
  the self-test noticed eleven, the session of a world that came back
  two, the first session one, and the transcript at a kernel one.
  One of them, the file's own method for everything putting the mark on
  T, was a mistake of the first draft that no test under SBCL could
  show: every condition was then written for a person as it is written
  to be read back, and the evaluator on the Mac said so before a boot
  did.
  What it left: a method of PRINT-OBJECT is not told whether it writes
  for a person or to be read back (#301; `*PRINT-ESCAPE*` tells it since
  0.0.155); what a report says is made
  when the condition is made and not when it is written (#302);
  DEFINE-CONDITION takes no `:default-initargs` (#303); and a method
  for FUNCTION is written `#<STANDARD-METHOD PRINT-OBJECT #'T>`, since
  the list of its classes begins with FUNCTION (#310).
- **Types** (2026-11-29, version 0.0.78). The rest of what Common Lisp
  has for types, which is Julio's issue #74, all four of its pieces.
  TYPEP knows the types of numbers and of arrays: `(integer 0 9)`, with
  `*` and `(0)` for its ends, `(rational ...)` and `(real ...)`, `(mod
  10)`, `(unsigned-byte 8)`, `(signed-byte 8)` and `bit`; `(vector
  character 3)`, `(vector t)`, `(simple-vector 3)`, `(array t (*))`,
  `(string 3)`, `simple-string`, `simple-array`; and `(cons integer
  string)`. `(deftype digit () '(integer 0 9))` gives a type a name,
  with parameters when it is to take arguments. `(check-type n digit "a
  digit")` stops with "the value of N is 70, which is not a digit", an
  error of the type SIMPLE-TYPE-ERROR, which is new with it and holds
  the value and the type for a handler. `(coerce "abc" 'list)` makes a
  list, a string or a vector of another sequence, a character of a
  string or a symbol of one letter, and a function of a name or a
  LAMBDA form. And `(subtypep 'digit 'integer)` says whether every
  object of one type is of another, with a second value that says
  whether it is known.
  SUBTYPEP is the piece that has to reason about all the others, and
  it does it with sets: a type is made into the set of its objects,
  and one type is inside another when nothing is in the first and
  outside the second. So it has an answer where types are put together,
  `(subtypep '(and integer (not (integer 0 9))) '(or (integer * -1)
  (integer 10)))` is T and T, and it says that it does not know where
  it cannot: what a function of SATISFIES would say, and two classes
  that a class of a program's may one day be below both of. A type
  means what it means in Common Lisp, also where the system has less:
  INTEGER is not inside FIXNUM, VECTOR not inside SIMPLE-VECTOR, REAL
  not inside INTEGER, although every integer here is a FIXNUM and every
  array a simple vector.
  How it is made. Everything is in lisp/clos.lisp, where TYPEP was.
  `canonical` makes one form of a type as it is written, a name, a
  list, a class or a name of DEFTYPE's, and the four go by that form.
  A set has seven parts: ranges of integers, the characters, the
  keywords and the other symbols as the ones that are in or the ones
  that are out, the conses as products, the arrays by what they hold
  and how long they are, and everything else by classes.
  How it was checked. SBCL's own SUBTYPEP and TYPEP are the second
  opinion. The transcript of the object system has 25 forms, some 130
  questions, answered alike by lisp/clos.lisp, by SBCL and by a kernel.
  The host tests give both SUBTYPEPs 2000 pairs of types that chance
  writes, four deep, and both TYPEPs 300 such types with 24 objects of
  every kind: where both are certain they have to say the same, and
  lisp/clos.lisp may not be the one that does not know. With 120,000
  pairs, run once by hand, they were both certain 119,452 times and
  said the same every time, lisp/clos.lisp alone was certain 548
  times, and SBCL alone never. Three names are not among what chance
  writes, which the two put differently: STRING, of which SBCL has
  more kinds than a vector of characters; SEQUENCE, which a class of a
  program's can be a kind of there; and GENERIC-FUNCTION, which is a
  kind of STANDARD-OBJECT there. Those, and what is known here and not
  there or the other way, are asked alone with SBCL's answer beside
  them. Asking them found the one mistake that chance did not: two
  types that cannot be said in full, `(array t 2)` and `(array t 3)`,
  came to one form and were one type for it.
  60 mistakes were planted in lisp/clos.lisp. The host tests noticed 54
  at once. One of the six others was no mistake, a copy of a list that
  no call could reach, which is gone; the five that were mistakes got
  their forms in the transcript and in the checks beside it.
  What it left: what SUBTYPEP does not know, a range of REAL or
  RATIONAL beyond its integers and an array of more than one dimension
  (#304); CHECK-TYPE stops and offers no new value to store, since there
  are no restarts (#305); the names of types that are not there,
  STANDARD-CHAR and COMPILED-FUNCTION among them (#306); and DEFTYPE's
  parameters are a function's, which take no list apart (#307).
  Measured, for the five pieces from 0.0.74 to 0.0.78 together, which
  came in one pull request. lisp/clos.lisp has 2,612 lines for 1,837,
  and the world 2,991 functions for 2,909 on x86_64. Where x86_64 is
  emulated on the Mac, the world loads in 11.5 seconds for 10.95, and
  the kernel's clock says 20.50 seconds at the first form that is typed
  for main's 19.75, three boots of each in turn, which differ by 0.3
  among themselves: three quarters of a second, of which the larger
  object system is 0.55 and the 13 new texts of the self-test 0.1. The
  texts were heavier at first, 0.85 seconds in all, and were written
  again to define as little as shows the thing. CI's first x86_64 boot
  had a second or two of its ninety left on a slow runner (issue #213),
  where a form that is typed costs a tenth of a second: so ten checks
  that ask nothing of a first boot went out of tools/session.txt, three
  that tools/resumed.txt had already and seven that it has now. The
  host tests have 32,996 checks for 30,521, and take the same 89
  seconds on the Mac, the two side by side. The transcript of the
  object system has 595 forms for 475; the boot that is typed it takes
  9 seconds on the Mac, and 69 in a container of Ubuntu 26.04, where
  main's takes 47 of its ninety. A form is a tenth of a second there
  and more on a slow runner, so that boot is given three hundred
  seconds now, like the other long sessions (`TIMEOUT=300` in the
  Makefile's line).
  `make test` on the Mac takes 660 seconds with the sanitizers' boots
  and the container's run beside it, the first x86_64 boot 63, and 61
  by itself, as on main. In a container of Ubuntu 26.04 `make test` took
  1,067 seconds, with the Mac's own runs beside most of it: the first
  x86_64 boot 76 for main's 75, and the boot that collects at every
  safe point 240.
  Both sanitizers were run, since C changed: `make sanitize` ended
  without a report, and the twenty-one boots of `make test
  SANITIZE=undefined` passed in 683 seconds on the Mac.
  A copy of the disk of Julio's machine, which ran 0.0.69, with a copy
  of his work disk took the build at once, with the 21 forms of his
  `/home/defined.lisp`, his three records, his calendar with the 29th in
  brackets, and Galculator and Calendar in the list of applications;
  none of his seven files has a generic function, a class, a type in a
  list or a keyword of a call that any of this looks at. The issues'
  forms were typed there, and after a start in the world that it saved
  a type of condition with a report was still there and his six
  commands that push, pull and load ran.
- **Three minutes for a first boot** (2026-11-29, issue #213; the system
  is as it was, and so is its version). CI's run for the merge of 0.0.74
  to 0.0.78 failed in its first boot, and failed there again when it was
  started again: x86_64 had not said its last line when its ninety
  seconds were over (46240142504, both attempts). Nothing was wrong with
  either boot. When tools/boottest.sh gives a boot up it asks where the
  processor is, twice, a second apart: both times it was running at the
  first and halted at the second. Both logs end with the kernel's last
  line, and held against tools/session.txt afterwards, the way the
  script does it, both have each of its 228 forms answered as written.
  The same tree had passed half an hour before, on the pull request's
  run, where that boot took 66 seconds.
  The two runners were of the slow kind, and no slower than that kind
  has been: the compiler compiled itself in 3.40 and 3.38 seconds on
  them, and in 3.41 and 3.39 on the two runs of the day before where the
  boot took 89 and 88. Twelve of the 35 first x86_64 boots of CI since
  2026-11-26 were on a runner of that kind, the two of this run among
  them. What grew is the system. The world has 2,996 functions for the
  2,837 of 0.0.69 and is made of the files in 24.9 and 25.5 seconds on
  such a runner for 23.7, and the compiler is held to 593 texts for 561.
  The 26 checks that the slices since took out of tools/session.txt,
  for what each added by the Mac's clock, did not make up for that
  there. So a run on such a runner fails from here on, whatever its
  change: one run in three.
  A first boot is given 180 seconds now, on each of the three machines
  (`TIMEOUT=180` in the Makefile's three lines), which is the second of
  the three ways of issue #213. Every other boot has what it had, 90
  seconds unless its line says otherwise. The price: a first boot that
  stands still is found a minute and a half later. A kernel that checks
  itself is given three times that, as with every time of its boots
  (`PATIENCE`). The first session is still no place for what another
  boot can show: it is typed at three machines in every run, and the
  job had thirty minutes (issue #93; forty-five since 2026-11-30).
  Checked: `make -n test` differs from main's in those three lines and
  in nothing else, with `SANITIZE=undefined` and without. CI's failure
  was made to happen in a container of Ubuntu 26.04 with CI's QEMU,
  held to 0.55 of a processor (`docker run --cpus=0.55`), which is
  slower than a slow runner: the first line of `make test` as main has
  it ended there with `no 'clara: nothing more to do' after 90s of
  90s`, and the line as it is now passed after 149 seconds, with the
  session answered as written and the volume in order. (Held to 0.7 of
  a processor that boot takes 87 seconds there, with either line.) The
  same line, typed a session whose one form never comes back, `(loop)`,
  ended after 180 seconds of 180, with the processor at one address at
  both looks. `make test` on the Mac takes 670 seconds, with one boot of
  another piece of work beside it for a minute, its 32,996 host checks
  and 21 boots, the first x86_64 boot 62; a run
  of it beside that container had stopped at the host tests, in the
  check of the sound card's last words that issue #195 is about. Not
  run: the kernels that check themselves, since no C changed; the pull
  request's own Sanitizers run boots them.
- **The cursor of a line** (2026-11-29, version 0.0.79). A line that was
  typed at a REPL's prompt was changed at its end and nowhere else: to
  change a word in the middle of it, what stood behind the word was taken
  back with Backspace and typed again (issue #77: "Left and right arrow
  should move the cursor left and right in the REPL."). The line has a
  cursor that moves now. The arrows left and right take it through the
  line a character at a time, and Home and End to the line's two ends;
  what is typed goes in where it stands, Backspace takes out the
  character before it and Delete the one that it stands at, and Enter
  reads the whole line wherever it is. So a line that the arrow up
  brought back is changed anywhere in it, and Ctrl-V types what was
  copied where the cursor stands. The hint for a closing parenthesis goes
  by the character before the cursor, as it does in Emma, and no longer
  by the last one of the line. Any line that is read in a window has the
  cursor, a program's as well as a listener's; the first prompt and the
  serial port are as they were, and Delete there still takes the last
  character back, which in a window it no longer does.
  The line editor that every prompt shares,
  `clara.console:read-edited-line`, keeps the place of the cursor with
  the line, and tells whoever echoes for it both whenever either has
  changed: the line as it is, and how many of its characters stand
  before the cursor. The function that it asks about a key which types
  no character gives a line and a place, which is how an arrow moves the
  cursor (lisp/terminal.lisp says what the arrows mean, since their
  codes are lisp/input.lisp's). The terminal keeps the line as its rows
  show it and brings the rows to the new one from the first character at
  which the two differ: what stands behind that is taken back, from the
  line's end, and drawn again, since a character that goes into the
  middle of a line can give every parenthesis behind it another colour,
  and can move the place where a row ends. A character at the end of a
  line is still one cell drawn. A line that is longer than a row goes
  back through its rows and forward again, and a window that is full is
  drawn once for that. A line that the arrows up and down bring back
  stands in the other's place at once, where it was typed a character at
  a time until 0.0.78.
  In a window Delete takes out the character that the cursor stands at,
  as in Emma, where it took the last one back like Backspace; that code
  is what the Backspace key of a terminal on the serial port sends, so
  where nobody echoes for a line it is Backspace still. The arrows pass
  a character that takes no cell, the one that says "as a picture"
  behind an emoji, so each arrow moves the cursor by something that the
  row shows.
  Checked under SBCL, where the terminal is told lines and places
  without a thread to wait for: the bar under the cursor's cell and the
  rows around it, pixel by pixel, for a character that goes in and out
  in a row, across the end of a row, in a window that is full, in a line
  of more rows than the window, while the window looks back, after CLEAR
  and under a highlight; the hint and the colours as the cursor and the
  parentheses move; emoji that move on by a cell and into the next row;
  and a count of what one call takes back, draws and draws again, since
  nothing that the window shows says whether a character at the end of a
  line is still one cell drawn. A walk of 12 lines through 16 changes
  each holds every step against a string and a number: what the rows
  say, where each character is remembered, the colour of every
  parenthesis, the cursor, the hint, and all thirty cells of the window.
  The walk of keys that 0.0.59 brought has the arrows left and right,
  Home, End and Delete among its keys now, and the line editor is
  checked by itself for what it tells whoever echoes. The host tests
  have 33,077 checks for 32,996.
  Sixty mistakes were planted in the two files, a copy of the tree
  each: the tests noticed 57, and the three that got through, a space
  that was not typed, a Delete that moved the cursor back, and a line
  that began with the cursor of the one before, each got a check and
  were noticed then. Six more were planted at a kernel, built and typed
  the first session and the resumed one. The session of the world that
  came back noticed four, an arrow left that moves nothing, a character
  that goes in at the line's end, an End that moves nothing and a bar
  that stays at the line's end; the first session noticed the two others
  where the arrow up brings lines back, parentheses that keep the
  colours they had and a line of which only the last character is drawn
  again.
  tools/resumed.txt presses the arrows in the REPL's window of the world
  that came back: the arrow up, the arrow left twice, `list (` typed
  before the `k` of the line that came back, End, the parenthesis that
  closes it, and Enter, with the row held against its letters and
  colours and the cursor's bar looked for under the `k`. The picture on
  the website shows that line, so its words say so.
  Measured under hvf, in a window of 80 columns. A character at the
  start of a line of 40 characters, which draws all of them again, takes
  0.15 ms, of 200 characters 0.8 ms, of 1000 characters 4 ms, and of
  4096, the longest that a prompt reads, 17 ms. A line that comes back
  and goes again takes 0.2 ms at 40 characters, 0.8 ms at 200, 4 ms at
  1000 and 18 ms at 4096, where it took 0.7 ms, 8 ms, 0.15 s and 2.3 s
  typed a character at a time. The terminal holds the line against the
  one before it at every key, to find where they differ: 4096 characters
  typed one after another take 1.36 s where they took 1.20 s (issue
  #164). The world has 3,010 functions for 2,996 on x86_64, and where
  that machine is emulated on the Mac it is loaded in 11.66 seconds for
  11.50, three boots of each in turn: nothing went out of the first
  session for that, since a first boot has three minutes now (issue
  #213).
  The host tests wait in another way. `eventually`, which waits for
  what another thread has to do, looked every five milliseconds, 1,301
  times in a run with 3,562 sleeps between its looks: it looks every
  millisecond for the first fifth of a second now, and every five from
  then on. With nothing else changed that took the Mac's run from 88.0
  seconds to 81.7. With the new checks, which cost 0.6 seconds, the run
  takes 82.4 seconds on the Mac for main's 87.4, and 84.6 for 90.3 in a
  container of Ubuntu 26.04 under CI's SBCL, where the two runs that
  failed on main the night before had 116.3 and 117.0 seconds of their
  120 (issue #122). Sixteen whole runs at eight at once passed with it.
  The first commit of this piece looked through the line at every key
  on the console as well, to find how much of it a stream had to be
  told. The boot that collects at every safe point types 1,052
  characters there (tools/stress.txt), and every turn of that look was
  a collection: the boot took 723 seconds on CI for main's 410, of its
  900, and the same boot of the kernel that checks itself was still
  running when its job's hour was over. On the Mac it had taken 74
  seconds for main's 38, which nobody had held against main's. The line
  editor says how much of the line a key leaves as it was now; a key at
  the end of a line on the console calls what it called in 0.0.78, and
  that boot takes 38 seconds again. The host tests count that the line
  is not looked through there. Thirty-one mistakes were planted in that
  path as it is now: the tests noticed 29, and a line that has no limit
  and a Backspace that takes the rest of the line with it each got a
  check.
  `make test` on the Mac takes 665 seconds by itself, with its 21 boots,
  the first x86_64 boot 62, where it took 708 with the first commit.
  With that commit, in a container of Ubuntu 26.04 on the tree of
  before the entry above, it passed with the first x86_64 boot at 76
  seconds, as on main; and eight machines at once, four of x86_64 and
  four of AArch64 without hvf, were typed the first session, and then
  three times the session of the world that came back, which is the one
  with the arrows in it: 24 of 24.
  A copy of the disk of Julio's machine, which ran 0.0.78, with a copy
  of his work disk took the build at once, with the 21 forms of his
  `/home/defined.lisp`, his three records, his calendar with the 29th in
  brackets, and Galculator and Calendar in the list of applications. In
  its REPL window the arrow up, the arrows left and the keys above made
  `(list (k))` of `(k)`, and it was read. After a start in the world
  that it saved, his six commands that push, pull and load ran. His
  `/home/init.lisp` ends inside a list there, as his own 0.0.78 says of
  it too, so its `ls` is not defined in a world that is made anew. On
  Julio's own keyboard nothing was typed.
  What it left is in the issues: #316, a click does not put the cursor
  where the pointer is; #317, what is highlighted of the line that is
  being typed is not cut, nor typed over; #318, the cursor does not move
  at the first prompt, nor on the serial port; #319, what Delete does in
  a window; #320, the cursor moves by a character and not by a word, and
  nothing cuts to the end of the line; #321, a cursor in a row that has
  left the window is not seen; #322, no cursor is seen behind a line
  that ends in the last cell of a row, which was always so; and a line
  each on #164, #157, #166 and #252.

- **A part past the end of a list** (2026-11-29, version 0.0.80). FIND,
  FIND-IF, POSITION and POSITION-IF refused a list whose `:end` lay past
  its last element, also when what was looked for came before that:
  `(position 1 '(1 2 3) :end 4)` was an error, where SBCL says 0 (issue
  #82, which laid the two ways out; 0.0.45 had taken one rule for
  lists, strings and vectors, at the price of a walk for a list's
  length). A list is walked now and never measured. `%seek` in
  lisp/boot.lisp goes from the list's first element and stops at what it
  looks for, and when it comes to the list's end before the part's,
  before the `:start` or before an `:end` that was named, that is the
  error, in the words it had: `(1 2 3) has no part from 0 to 4`. What
  cannot name a part of any list, a start or an end that is no number,
  a start below 0, an end before the start, is refused before the walk,
  in the same words. With `:from-end` the last element that passes is
  asked for, so the walk goes through the whole part and the part has
  to be there, which is SBCL's answer too. A string and a vector know
  their length and are as they were: a part that they have not got is
  an error at once, and `%part-end`, which measures, is theirs alone
  now. A list with a part named is walked once where it was walked
  twice.
  The evaluator's self-test has the form of the issue, an end at the
  list's end and a start at it, which pass, and four that are refused:
  a walk that runs off the list before it finds anything, the same from
  the end, an end before the start, and an end that is no number. The
  manual says what a list's part is under "Numbers, text and lists".
  SUBSEQ of a list was never held to its part, and still is not: it
  gives what the list has, where SBCL refuses (issue #330). And a
  list that ends in something else than NIL is walked to its last cons
  without a word, as before, where SBCL refuses it (issue #335).

- **Strings and vectors where a list went** (2026-11-29, version
  0.0.81). REMOVE, REMOVE-IF, REMOVE-IF-NOT, EVERY, SOME, REDUCE,
  REVERSE, NREVERSE and SORT took a list, and a string or a vector was
  an error from CAR; SUBSEQ took a string or a list (issue #83). They
  take any of the three now. Each has the two ways written out in
  lisp/boot.lisp, under "Sequences": a list is walked, a string or a
  vector is read by its places, and anything else is refused in the
  function's name, `REVERSE takes a list, a string or a vector, and 5
  is none`. What makes a sequence makes one of the kind it was given:
  `(remove #\a "banana")` is `"bnn"`, `(reverse (vector 1 2 3))` a new
  vector. SORT and NREVERSE change a string or a vector where it is and
  give that same one, which Common Lisp allows and SBCL does: a program
  that sorts a vector and then looks at the vector, and not at what
  SORT gave, is common. A list they leave as it was, as before. SORT
  keeps the order of what its predicate does not tell apart in a vector
  too, which SBCL's SORT of a vector does not. SUBSEQ of a vector is
  held to its part like SUBSEQ of a string.
  REDUCE of nothing, with no `:initial-value`, calls its function with
  no arguments, as Common Lisp says: `(reduce #'+ '())` is 0 where it
  was NIL (issue #294, a bug that the same loop for a vector would have
  had to be given on purpose), and `(reduce #'max '())` is an error.
  REMOVE and REMOVE-IF-NOT no longer wrap their test in a function that
  is called for every element, and REMOVE-IF no longer makes its list
  twice.
  The keyword arguments are what they were: `:test` for REMOVE (issue
  #329), `:initial-value` for REDUCE (issue #293, whose other keywords
  are there since 0.0.106), `:key` for SORT,
  and EVERY and SOME take one sequence (issue #328; several since
  0.0.151).

- **COUNT, SEARCH and the -IF-NOT functions** (2026-11-29, version
  0.0.82). FIND-IF-NOT, POSITION-IF-NOT, COUNT, COUNT-IF, COUNT-IF-NOT
  and SEARCH are there, and FIND, POSITION and COUNT take `:test-not`
  (issue #84). The first five and the four that were there are one
  function, `%seek`, which is told what is asked for, the element, its
  place or how many, and whether an element passes when the test says
  yes or when it says no: so each of them looks into a list, a string or
  a vector, at the part that `:start` and `:end` name, at what `:key`
  makes of an element, and from the end with `:from-end`. COUNT goes
  through its whole part, so a list has to have all of it, as in SBCL.
  `:test` and `:test-not` in one call are refused, as SBCL refuses
  them. SEARCH gives the place where one sequence begins in another, the
  first or with `:from-end` the last, with `:start1`, `:end1`,
  `:start2`, `:end2`, `:key`, `:test` and `:test-not`, each sequence a
  list, a string or a vector: it reads both by their places, so a list
  is copied into a vector first. The standard says of the -IF-NOT
  functions and of `:test-not` that they are on their way out; programs
  have them, and one of them is a calculator of Julio's, whose file on
  his disk asks POSITION-IF-NOT for the last character of a line that
  is no digit, with `:from-end`.
  Checked, for the three pieces from 0.0.80 to 0.0.82 together, which
  are one change to one part of lisp/boot.lisp. SBCL never loads that
  file, and its functions are the second opinion on these all the same:
  the host tests read the part of the file that is headed Sequences,
  and SUBSEQ, into a package where the names are other symbols, as they
  read DECODE-UNIVERSAL-TIME, with the four functions of the substrate
  that the part calls made of SBCL's, and give both the same 20,000
  calls that chance makes: sequences of the three kinds, short and of
  few different elements, so that things are found, counted and taken
  out often; numbers, letters, and lists that are EQUAL and never EQL;
  the keyword arguments at random; parts that are not there, places
  that are no places and now and then what is no sequence. Two answers
  are the same when they are the same things of the same kinds or both
  errors; a string or a vector that was given has to be the same on
  both sides afterwards, and given back or not on both, which is what
  says that SORT and NREVERSE work where SBCL's do. SBCL's SORT of a
  vector is asked as STABLE-SORT. What the functions here refuse and
  SBCL takes is left out: REMOVE's and REDUCE's other keyword arguments,
  a second sequence for EVERY and SOME, and a part of a list that SUBSEQ
  is asked for and the list has not got. That takes 0.07 seconds
  of the host tests' run, which has 53,097 checks for 33,077.
  Before that test was written, the same was done by hand with the
  evaluator as a program on the Mac, built as `make sanitize` builds it
  with a `world.c` that answers the forms of a file, and SBCL beside it:
  a million forms at random gave no difference, and a first hundred and
  forty written by hand gave nine, all of them known: a second sequence
  for EVERY, SUBSEQ of a list past its end, a list that ends in
  something else than NIL, and REMOVE of nothing, which SBCL answers
  with the list it was given.
  The evaluator's self-test has 14 texts for the three pieces, 48 forms
  with SBCL's answers, a form or two for each function on a list and on
  a string or a vector, and what each refusal says: 529 texts for 517.
  They are few on purpose, and their sequences short. The boot that
  collects at every safe point has the evaluator walk lisp/boot.lisp,
  where every call, of a function in C too, and every turn of a loop is
  a collection, some seven for an element of a sequence. A first set of
  23 texts with some hundred and thirty forms, which carried what the
  host tests carry now, and a test in the loops that called EQ and NOT
  for every element, took that boot from 248 seconds to 264 where the
  Mac emulates the machine as CI does (`NO_HVF=1`); under the Mac's own
  processor it was 37 seconds for 36, which says nothing. The test calls
  nothing but what it is given now, and `%seek` is told what is asked
  for by two flags and not by a name that it compares: the 510 texts
  that were there take 46,660 collections on the Mac's own build of the
  evaluator where they took 46,353. With the 14 texts that boot takes
  258 seconds where the Mac emulates the machine, for main's 248 and 253
  in two runs, and the pass of the evaluator over its texts in it 51
  seconds for 43. Little of that is the texts: under the Mac's own
  processor the pass counts 43,088 collections for main's 42,200
  (emulated, the count moves by thousands from one run to the next, with
  the texts that have threads in them). It is the file. lisp/boot.lisp
  is a tenth longer, 1,644 lines for 1,486, the evaluator has 307 KiB in
  use once it has walked the file for 278, and every collection of that
  pass goes through all of it. Under the Mac's own processor that boot
  takes 39 seconds for both. The world has 3,021 functions for 3,009,
  and is loaded in 11.72 seconds for 11.71 where the Mac emulates x86_64
  and in 6.87 for 6.91 where it emulates AArch64, a boot of each.
  The check that the evaluator stops to collect without being asked had
  to change with it. It made 5000 lists and looked whether a collection
  had come; one is due when as much has been made as was in use, and
  with lisp/boot.lisp a tenth longer the evaluator had more than 5000
  lists' worth in use, so that every boot from the files stopped there
  with a panic. It makes lists by the thousand now until the collection
  comes, and gives up at twice what was in use and a megabyte more.
  Mistakes were planted in lisp/boot.lisp, one at a time, 97 of them:
  a vector walked as a list; a string that comes out a vector; a start
  or an end one late, in a list, in a string, in SEARCH; the first
  taken for the last and the last for the first; a count that stops at
  the first; `:test-not` not taken, and -IF-NOT that is -IF; the place
  for the element; a part past a list's end let through, and one that
  is there refused; the length asked for again; a list that comes out
  the other way round; REDUCE of nothing that is NIL again; a vector
  that is not sorted or turned where it is; what is not told apart
  changing places; and the rest of that kind. The host tests' section
  noticed 93, all but three that end in an error either way, with
  other words, and the names left out of what the file exports, which
  the test of the names notices; the evaluator's texts noticed 91, those
  four among them. Each is noticed by one or the other.
  The manual has the nine and SEARCH under "Numbers, text and lists",
  with five lines at the prompt that `make test` types, and what a
  list's part is; "Where it stops short" says what is left.
  `make test` on the Mac takes 677 seconds by itself, with its 21
  boots, and main's 667 an hour later: the boots are 398 seconds for
  401, each within a second of main's, the first x86_64 boot 62 and
  the boot that collects 39 in both, under the Mac's own processor.
  `make screenshot` and `make site` after it. In a container of Ubuntu
  26.04 with CI's compiler, QEMU and SBCL, `make`, `make test` and `make
  site` pass in 1,077 seconds, the first x86_64 boot at 76 seconds and
  the boot that collects at 255; a first run of it had stopped in the
  host tests, at a check of a mouse that is plugged in, which read what
  was said before the second line of it was written (issue #336):
  nothing of this change is in that check.
  `make sanitize` passes without a report, and the kernels that check
  themselves were built and booted through the first AArch64 session
  and the boot that collects, in 39 and 53 seconds, without one.
  A copy of the disk of Julio's machine, which ran 0.0.78, with a copy
  of his work disk took the build at once, with the 24 forms of his
  `/home/defined.lisp`, his three records, his calendar with the 29th
  in brackets, and Galculator and Calendar in the list of
  applications; what his calculator asks POSITION-IF-NOT was answered
  there, and four functions of it that look into a string answered as
  before. After a start in the world that it saved, his six commands
  that push, pull and load ran. The two functions of the calculator
  that call POSITION-IF-NOT still stop one line earlier, at
  STRING-RIGHT-TRIM (issue #197), and would stop at DIGIT-CHAR-P next
  (issue #334): both are there since 0.0.90 ("The ends of a string" and
  "What kind of character a character is", below). None of his files
  defines one of the six new names.
  On Julio's own keyboard nothing was typed.
  What it left is in the issues: #328, EVERY and SOME take one
  sequence, and NOTANY and NOTEVERY are not there (settled with 0.0.151,
  below); #329, the keyword
  arguments of REMOVE; #330, SUBSEQ of a list past its end; #331,
  what CONCATENATE makes of a vector among lists (settled with 0.0.146,
  below); #332, ELT, COPY-SEQ and
  the other functions on sequences that are not there; #333, Emma's own
  loop where SEARCH would do; #334, DIGIT-CHAR-P and its kin, which
  Julio's calculator asks for (settled with 0.0.90, below); #335, a list that ends in something
  else than NIL; and #336, the check of the host tests that the
  container met.
- **What hangs from a hub** (2026-11-29, version 0.0.83). A USB device
  that hangs from a hub is found, as one that hangs from a port of the
  controller is (issue #86: "What hangs from a hub is not found, only
  the hub"). A hub is a device with an interface of the class 9 and
  ports of its own (lisp/usb.lisp, "Hubs"): it says how many, the ports
  are given power, and each is looked at by the function that looks at
  a controller's port, which takes a place now, a port of a controller
  or of a hub. What differs is how a port is asked and reset, in a
  register there and by a request to the hub here. A device says where
  it is by the ports that lead to it, `00:02.0 port 5.2` for the second
  port of the hub at port 5: in the report, in
  `clara.usb:device-place`, and in the name of a keyboard, and
  `clara.usb:device-hub` is the hub that it hangs from. A controller of
  the newest kind is told that way when it gives the device its
  address, four bits for every hub, and is told of a hub that it is
  one, with its number of ports, before anything behind it is spoken
  to; of a slower device behind a hub of the fast kind it is told which
  hub turns the packets round. A hub says at its one endpoint that
  something happened at a port, and goes on saying so until the change
  is taken back, so that endpoint is asked again only when the ports it
  named have been looked at. A device that is plugged into a hub while
  the machine runs arrives, one that is pulled out is let go of, and a
  hub that is pulled out takes what hangs from it along, the farthest
  first. Hubs behind hubs are followed, five in a row, which is as far
  as the specification goes. A hub of the fastest kind is named and
  left; its ports for slower devices are a hub of their own, which is
  found. What does not start behind a hub has its port switched off, so
  that it does not answer in the place of the next device.
- **USB controllers of the older kinds** (2026-11-29, version 0.0.84). A
  keyboard, a mouse or a tablet at a USB controller of the kind EHCI or
  UHCI is the machine's (issue #87: "The older kinds are named in the
  report and left alone"). Those are what a machine has that UTM
  emulates as x86_64, and what QEMU's `-usb` gives one, so such a
  machine needs no device added by hand any more. lisp/ehci.lisp drives
  the controller for devices of the fast kind and lisp/uhci.lisp the
  ones for the slower kinds. Each is the controller and nothing else: a
  way to an endpoint, packets handed over, and how they went, under the
  same names in both; lisp/usb.lisp has what a request, an address and a
  report are, once for the two. A controller of the kind EHCI is
  started first and takes the ports that it shares with the others; a
  port whose device turns out to be slow is handed on, and the
  controller beside it finds the device. Such controllers have an
  interrupt line and no message to send, and this system takes
  messages: their interrupts stay off, and the controller's thread
  looks by itself, a hundred times a second while a keyboard or a mouse
  is listened to, and four times a second at the ports, which is how a
  device that is plugged in is found. A request is waited for by the
  controller's own count of frames, so it takes a thousandth or two of
  a second and not a tick. Hubs and disks are at them as at the newest
  kind, but for a slower device behind a hub of the fast kind at a
  controller of the kind EHCI, which is refused in words. UHCI has its
  registers at I/O ports; on a machine without them it does not start,
  and says so. `UTM=1` gives an x86_64 machine these controllers, as
  UTM does, so the x86_64 boot of `make test` with UTM's devices is
  typed at through them.
- **Disks of USB** (2026-11-29, version 0.0.85). A disk that hangs from
  a USB controller, a stick, is a disk (issue #88: "it is not among the
  disks, and its files cannot be reached"). It is among
  `(clara.disk:disks)` under the name of its place, its sectors are
  read and written, and its FAT volume is a volume with a number, which
  a name can say and Jaid shows. lisp/disk.lisp has a second kind of
  disk for it: an interface of the class 8 that is told what to do in
  the commands of SCSI, over two endpoints that carry bytes in bulk,
  which lisp/usb.lisp opens at a controller of any of the three kinds
  (`clara.usb:carry-at`, `clara.usb:carry`). Whatever speaks to the disk
  runs in the thread of its controller (`clara.usb:in-turn`), and the
  thread that asked waits. A disk that is there when the machine starts
  comes after the machine's own disks, so names are looked up where
  they were. One that is plugged in while the machine runs is found,
  with its volumes, and says so; one that is pulled out is gone with
  its volumes, and says that; what is asked of it afterwards is an
  error. A disk that cannot be written says so and refuses a write; one
  that does not know how to put what it holds where it lasts holds
  nothing back; and one that has just been plugged in fails its first
  command to say that it is new, and is asked again. What a shutdown
  does for a disk, it does for these. `make test` has two more boots,
  x86_64-usb and aarch64-usb (tools/usb.txt): a hub, behind it the
  machine's one keyboard and a disk, and a second disk at the
  controller, which on x86_64 is the three kinds of the older
  controllers at work. A file is read from each disk and a thousand
  lines are written to each and read back, a third disk is plugged in
  behind the hub, read, and pulled out, and the host's own program
  looks at every volume afterwards.
- **A long step lets the other threads run** (2026-11-29, version
  0.0.86). The sum of megabytes no longer keeps every other thread
  waiting (issue #89: "Intel's Card Leaves a Gap While the Machine Is
  Busy"). `clara.unsafe:sha-512`, `clara.unsafe:copy-memory` and
  `clara.unsafe:fill-memory-32` go through their memory in pieces, 64
  KiB of a sum and a megabyte of a copy or a fill, and between two
  pieces they come to a safe point when something waits: another thread
  whose turn it is, the collector, a Ctrl-C (kernel/lisp/unsafe.c,
  `between`). The tone of two seconds with the sum of 64 MiB half a
  second into it, which had 70 thousandths of a second of nothing in it
  on Intel's card, is 2000 thousandths unbroken. A thread that wakes
  every hundredth of a second had its turn eleven times in the eleven
  hundredths that the sum took, where it had none. Of the three ways
  that the issue named this is the third: the card's five hundredths
  ahead are what they were, so a sound begins as soon as before. A step
  that is stopped in the middle, by Ctrl-C or with its thread, has done
  what it had done: a copy is half made then. The three boots with
  UTM's devices play their tone with a sum of 16 MiB in the middle, and
  count the turns of a second thread meanwhile.
  Checked, for the four pieces from 0.0.83 to 0.0.86 together, of which
  the first three are one change to lisp/usb.lisp. Each driver was at a
  real kernel before the host tests had a controller for it, and came up
  on its first boot: a hub with a keyboard and a disk behind it at the
  controller of the newest kind, a disk at the one of the kind EHCI, and
  the same hub with what hangs from it at the one of the kind UHCI,
  where QEMU's EHCI had handed it on. The host tests then got what they
  lacked: a controller of each of the two older kinds, a hub and a disk
  of USB that are made up, and a controller of the newest kind that
  holds the driver to the way that leads to a device. They are 53,645
  checks (53,097 before) and take two seconds more, 83.6 for 81.8 on
  the Mac. Three things that the first version had wrong were found by
  them and by nothing else: a device that did not start went on
  answering at its address, and the next one was given the same; the
  start of the disks spoke to a disk of USB from its own thread while
  the controller's thread ran, and lost its answers one run in two; and
  at the second start of a world every disk of USB was opened twice. 71
  mistakes were planted in the three drivers, lisp/disk.lisp and
  lisp/fat.lisp, one at a time, against the USB section alone, in six
  seconds each. 66 were noticed. Of the other five, three got a check
  (a request that asks for no bytes, a second sector that cannot be
  read, how many commands three hundred sectors take), one got a disk
  that refuses once to give its answer, and one showed that
  lisp/uhci.lisp took the change at a port back in two places, of which
  one was an accident; all five are noticed now. The check of the long
  step was held against a kernel without the change: the second thread
  had none of its turns in eleven hundredths of a second there, and 35
  of 35 where the machine is emulated with it.
  `make test` on the Mac: 53,645 host checks and the 23 boots in 726
  seconds (665 with 21 boots before), the first x86_64 boot 62 seconds,
  as before, the two new boots 6 each, and the boot that collects 40;
  `make screenshot`, `make site`, and `make sanitize` without a report.
  The two new boots ten times over, after one of them had failed once:
  its session counted the devices a moment after the volume of a disk
  that was pulled out had gone, which is before the device is let go
  of, and waits for both now. The checked boots of `make test
  SANITIZE=undefined` and the build on Ubuntu 26.04 are the pull
  request's own runs this time: no container was started beforehand.
  Julio's machine was running, from his clone, on 0.0.82: copies of its
  disk and of his own (`cp -c`) took 0.0.86 at once, with 31 forms of
  `/home/defined.lisp`, three records, the calendar with the 29th in
  brackets, and Galculator and Calendar among the applications; one
  form of his was passed over, a MAKE-SEQUENCE, which is issue #340 and
  was so before; and after a second start his six commands that push,
  pull and load ran. None of his files asks anything of USB.
  What the pull request's first runs found. The boots that check
  themselves stopped at aarch64-trial: "the disk has 5962 KiB free, and
  the system 0.0.86-broken takes 6093". A system with such kernels is
  213 KiB larger than a plain one, the two new files and the longer ones
  are in it twice by then, and the disk of 25 MiB that the first AArch64
  session leaves had 131 KiB too little. That boot starts from the
  larger disk now, as the resumed one does; the plain build had 500 KiB
  to spare there, which the next file would have used up. The build
  with its boots was cancelled at its thirty minutes, in the boot that
  collects at every safe point, on a runner that took 116 of the host
  tests' 120 seconds (80 on the runner of main's last run) and 92 for
  the first x86_64 boot (67): issues #93 and #122 are about those two
  limits, and no run was needed to see that main's own tree would have
  come within a minute of both there. What this change adds to that
  boot was then measured, late: emulated on the Mac it takes 274
  seconds for main's 255, since every collection there goes through a
  world that three drivers have made a sixteenth larger. The check of
  the long step went from 64 MiB to 16 and from two sums to one, which
  gives the three boots with UTM's devices their time back.
  By hand, at kernels under QEMU: a keyboard plugged into a port of the
  controller of the kind EHCI and pulled out, and one behind the hub at
  the controller of the kind UHCI, typed on and pulled out; a hub
  plugged into a port of the fast controller, which hands it on, pulled
  out, and a keyboard into the same port, which is the fast
  controller's again; a controller of the kind UHCI on an AArch64
  machine, which says that the machine has no I/O ports; a disk pulled
  out while a form held its volume; and `(clara.input:start)` typed at
  a prompt with a disk of USB there. UTM itself was not started, as
  before, and nothing was tried on a machine that is no QEMU: no hub of
  the fast kind, no hub of USB 3 and no stick of another make than
  QEMU's was there to try.
  What QEMU does, found by trying. Its hub is of the slower kind, so at
  the older controllers it is always handed on, and nothing of QEMU's
  can stand behind a hub of the fast kind. Its keyboard, mouse, tablet
  and disk are of the fast kind where the port takes that, and its disk
  of the fastest at a port of `nec-usb-xhci` that is for those, where
  it comes up without a reset. `-usb` on the machine `q35` is one
  controller of the kind EHCI at 00:1d.7 and three of the kind UHCI at
  00:1d.0 to 00:1d.2, each with two of its six ports; none of them has a
  message to send. A port is named to QEMU by its own count (`port=1.3`
  for the third port of the hub at the first), which at `nec-usb-xhci`
  is not the controller's: the kernel's port 5 is QEMU's port 1. QEMU
  takes a port back from the slower controller when its device is
  pulled out. A disk of QEMU's says that it is new by failing its first
  command but the one that asks what it is.
  What it left is in the issues: #341, an interrupt line for the older
  controllers; #342, a port that was handed on comes back by QEMU's
  doing; #343, hubs of the fastest kind; #344, a slower device behind a
  hub of the fast kind at a controller of the kind EHCI; #345, the kinds
  of disk that are not read; #346, a stick that is pulled out while it
  is in use; #347, memory above 4 GiB at the older controllers; #348, a
  controller of the kind UHCI on a machine without I/O ports; #349, a
  start at the prompt leaves the disks of the first; #350, other steps
  that keep every thread waiting; and #351, starting the machine from a
  stick.

- **A page for the milestones** (2026-11-30, issues #91 and #92; the system
  is as it was, and so is its version). The front page listed the forty
  milestones in two narrow columns, and two of them had no room there:
  `the window manager's letters` and `keyboards and pointers of USB` went
  on to a second line, with the dot of each between its two lines, and a
  code of four characters, `M18b`, touched the words after it. The list
  also ended where the milestones do, at 0.0.48: the 46 versions beside
  them and since were in this file and nowhere on the website. The list
  has a page of its own now, site/milestones.html, which is
  https://claraos.org/milestones.html, and the front page says how many
  milestones are finished and leads there, from the row of links under
  its first words and from "Where it is". The page has both lists of this
  file: the milestones, group by group, and the entries under
  "Infrastructure, done", under the day of each, every one with its
  version, or with the issue that it settled when it left the system as
  it was. A row stays one line where the window has the room, which it
  has on a desk. Where it has not, what the piece is called goes on below
  itself, and the dot, the code and the version stay with the first line.
  The groups are in one column on a narrow window and in two on a wide
  one, read down the first and then down the second.
  site/build.py makes the second list as it makes the first, and stops at
  an entry there that begins in another form than `- **Title**
  (2026-11-22, version 0.0.49)` or `(2026-11-22, issue #39; ...)`. It
  holds the versions as well: the kernel's has to be in an entry, none in
  two, no entry ahead of the kernel, and no number missing between two
  that are recorded, so a version cannot go by without a line on that
  page. And a link from one page of the site to another has to name a
  page that is built.
  Checked: the 90 entries of the two lists give 0.0.1 to 0.0.86 once
  each. The pages were looked at in Chrome as wide as a desk, a tablet
  and a phone, light and dark, the rows that go on to a second line among
  them, and the lists in Firefox. Ten mistakes were planted in copies of
  the tree, one each, and `make site` stopped at every one with a line
  that names it: a version in the kernel that no entry has, one version
  in two entries and the number that is then missing, an entry ahead of
  the kernel, a milestone that is not done any more, an entry without its
  version, one that names neither a version nor an issue, the heading of
  the second list under another name, a link to a page that there is not,
  and a link into a page to an id that nothing has. Not looked at: the
  page in Ares at a kernel, which reads no style sheet. The parts of a
  row have a space between them for it, where the front page's list had
  none, so a row is words there and not one word.

- **What GitHub asks of a community** (2026-11-30, issue #94; the system
  is as it was, and so is its version). The six things that GitHub's list
  of community standards found missing. CODE_OF_CONDUCT.md is the
  Contributor Covenant, version 2.0, as GitHub offers it, with one
  sentence of this project's: what is reported goes through "Report
  content", which GitHub has in the menu of every comment, issue and pull
  request, since the project publishes no address. CONTRIBUTING.md is a
  page on how something is reported and what a pull request has to pass,
  and names CLAUDE.md as the long version. SECURITY.md says that ClaraOS
  fixes forward, the newest version being the only one that is looked
  after; that a vulnerability is reported in private, with GitHub's form,
  which was switched on for the repository with this change (private
  vulnerability reporting); and what counts as one: what comes from
  outside the machine, and not what a form at the prompt can do.
  ACCESSIBILITY.md says what the aim is, what works, what does not yet
  and where a barrier is reported, and names an issue for each thing
  that does not: #355, the list of applications is not reached with the
  keys, and #356, nothing reads out what a window shows, are new, beside
  #97, #157, #177 and #214. The templates are
  .github/ISSUE_TEMPLATE/bug.md and feature.md, which set the label, the
  type and the assignee and ask three questions and two, and
  .github/pull_request_template.md. README.md leads to the four
  documents. Checked: what the documents say of the system, sentence by
  sentence, against the manual, lisp/windows.lisp, kernel/main.c and
  DESIGN.md; the two templates have the keys that GitHub asks of one,
  `name` and `about`, and names of more than three characters. What
  GitHub's own list makes of all six can be seen only once they are on
  main.

- **Forty-five minutes for CI's job** (2026-11-30, issue #93; the system
  is as it was, and so is its version). `timeout-minutes` of the job in
  .github/workflows/ci.yml is 45, where it was 30: the first of the three
  ways of issue #93, which Julio picked. On the slow kind of runner, one
  run in three, the job did not fit any more. Both runs of 0.0.83 to
  0.0.86 on such a runner were stopped at thirty minutes (46335885337,
  and the first attempt of 46342191807): every boot before the last had
  passed after 18m24s, and the last, the boot that collects at every safe
  point, was not done 640 and 671 seconds into its 900. The same commit
  passed in 24m1s when it was started again on another runner, with that
  boot at 434 seconds. Main's own tree had not been through that boot on
  such a runner either: until issue #213 its runs there ended at the
  first boot's ninety seconds. That boot is the last of `make test` and
  has fifteen minutes of its own, so a job in which every boot keeps to
  its time is over after some thirty-five, and forty-five leave ten for
  the steps around them. The price: a job that stands still is found a
  quarter of an hour later. The other two ways of the issue, a cheaper
  stress boot and two jobs side by side, are not built (the jobs came
  with issue #373, below), and that boot's
  own 900 seconds are the next limit that a larger world comes to on such
  a runner. Checked: the workflow differs in that line and in the comment
  above it, and the pull request's own run is under the new limit, since
  a pull request runs the workflow as its branch has it.

- **A greeting waits for its record** (2026-11-30, version 0.0.87). Now
  and then a fetch by HTTPS ended with `... has sent nothing for 10
  seconds`, of a server that had answered at once (issue #96): CI showed
  it once, in the boot that fetches, and on the Mac one fetch in a
  hundred thousand did. While the two sides greet each other the machine
  looked for the next record, and when none was there whole it waited
  for more to arrive than there was; how much there was it counted after
  it had looked. When the thread that takes what arrives had its turn
  between the look and the count, the server's answer was in the count,
  and the machine waited for more, of a server that had said all it had
  to say until it was answered. It waits for the record itself now
  (`next-record` in lisp/tls.lisp, where `wait-more` was): `wait-for` is
  handed the look, as it is for a line and for the end of a head, so
  whatever has arrived by the time of a look is found by it, and nothing
  is counted. That is the second of the issue's three ways. The first, a
  count that is taken before the look, mends the same turn and leaves a
  count that the next change has to keep in the right place.
  The host tests bring the turn about, where chance took a hundred
  thousand fetches: around one fetch they define `take-record` again, so
  that the first look of the greeting says that no record is there, and
  says it only when the made-up network has heard that the machine has
  all of its greeting.
  And a boot that fetches keeps its packets (tools/boottest.sh, `SERVE=`):
  build/packets-<name>.pcap has the first 128 bytes of each packet that
  went over the machine's wire, by QEMU's `filter-dump`, CI keeps the
  file with the logs, and a boot that fails says where it is. Whether
  CI's failure was this one could not be read from its logs, which do
  not say which side went quiet, and the same holds for issue #248,
  which is not mended here: a fetch without TLS that took an answer
  which had arrived for missing.
  Checked: the turn at a kernel, as the issue's transcript has it.
  `take-record` is defined again at the prompt so that it sleeps a second
  whenever it finds no whole record during a greeting, which gives the
  other thread its turn there. The kernel of 0.0.86 then ends each of two
  fetches with `10.0.2.2 has sent nothing for 10 seconds`, and the kernel
  of 0.0.87 fetches both, with the sleep in each. Two thousand fetches of
  one small file by HTTPS at the new kernel, one after the other, ended
  with no error, and the packets of that boot have two thousand
  connections. The new check of the host tests fails where the wait is
  the old one, lisp/tls.lisp of 0.0.86 under these tests: the fetch gives
  `10.0.2.2 has sent nothing for 3 seconds`, three seconds being what the
  tests give the other side. Where it passes it takes 18 thousandths of a
  second, on the network of the fetch before it. It was first written
  with a network of its own, and in that form the host tests ran eight at
  once, five rounds with nothing beside them: every check of the network
  and of TLS passed in all forty runs, and two runs failed one check
  each, the same one both times, of the hint of a parenthesis, which
  looks before the hint is drawn (issue #360). As it is now, the check
  was run two hundred times over in each of five runs of the tests, every
  one of them beside three others on a Mac that its battery had made
  slow: a thousand times, and it never failed.
  What those runs met besides, in main's tests as they are, with twelve
  of them at once to be sure that it is so without this change: a long
  fetch in records of 100 bytes runs out of the tests' three seconds on a
  computer that is busy enough, five runs in twelve (issue #362), and a
  check of Emma's asks for a thread twice in one look, one run in twelve
  (issue #363). And eight at once take 112 to 115 seconds of the tests'
  own 120 on the Mac by now: a round with browsers at work beside it was
  ended by that limit in six of its eight runs (issue #122).
  `make test` on the Mac: 53,646 host checks and the 23 boots in 702
  seconds, for 700 on main's tree the same hour, and no boot took longer
  than main's: the first x86_64 boot 63 seconds for 64, the boot that
  fetches 12 for 12, the boot that collects 41 for 42. The packets of the
  boot that fetches are 1.2 MB, 11,066 packets, and `tcpdump` reads them.
  `make screenshot` and `make site`. In a container of Ubuntu 26.04, with
  CI's QEMU (10.2.1) and SBCL (2.6.0): `make`, `make test` and `make
  site`, the first x86_64 boot 78 seconds of its 180, the boot that
  fetches 56 of 300, with its packets kept there as well, and the boot
  that collects 397 of 900; and the host tests once more there with the
  check as it is now.
  Copies of Julio's two disks (`cp -c`) took 0.0.87 at once, with 33
  forms of `/home/defined.lisp`, four variables, the time zone and the
  order of the launcher's list as they were, and after a second start his
  six commands that push, pull and load ran.

- **The manual's tables in a phone's window** (2026-11-30, issue #97; the
  system is as it was, and so is its version). In a window 390 pixels
  wide the user manual was 529 pixels wide, and could be pushed sideways.
  Four of its 33 tables reached past the window, the first one under
  "Under QEMU" and the one of the types among them, whose first columns
  are kept on one line, and so did five names of the lists at its end,
  the longest of them `clara.mop:generic-function-argument-precedence-order`,
  which were not there when the issue was written; at 320 pixels ten
  tables did, and 31 names and pieces of code. Below 40rem, which is 640
  pixels, a row of a table is two lines now: what is explained, and under
  it, a little to the right, the explanation, the third of the issue's
  three ways. A table that scrolled in a box of its own, the first way,
  would have had its sentences read through a slit, and columns that
  break, the second, leave the second column a hundred pixels beside the
  longest piece of code. In the same windows a piece of code that is
  longer than a line breaks where it has to, and a name in a list of
  names stays whole as long as a line has room for all of it. Above 40rem
  nothing is changed: the tables stand side by side from 641 pixels on,
  where the narrowest second column has 212 pixels.
  ACCESSIBILITY.md loses the line that named this issue.
  Checked: a browser was asked how wide the page is
  (`document.documentElement.scrollWidth`), Chrome in a frame of each
  width and Safari's engine in a window of it. On main the page is 529
  pixels wide in Chrome and 542 in Safari's engine, at 390 pixels and at
  320. With the change it is as wide as the window and no wider, in
  Chrome at 320, 360, 375, 390, 414, 430, 480, 560, 600 and 640 pixels,
  where every row is two lines, and at 641, 680, 768, 1024 and 1280,
  where all 33 tables stand side by side; in Safari's engine at 320,
  375, 390, 430 and 640, and at 641 and 1024. The front page and the
  milestones' page are as wide as the window at 320 and at 390, as they
  were. Looked at in Chrome, light and dark, in Firefox and in Safari's
  engine, 390 pixels wide and 320: the first table, the one of what the
  system needs of a machine, the one of what goes wrong, with its row of
  headings, and the lists of names, where the names of CLARA.MOP that
  are longer than a line break inside their own box. Pictures of the
  first 20,000 pixels of the page, 1280 pixels wide and 641, are the
  same as main's to the byte. Not tried: a screen reader, which a
  browser may no longer tell that a table is one once its rows are laid
  out as blocks (issue #361).

- **Minimizing, maximizing and other sizes** (2026-11-30, version 0.0.88).
  Julio's issue #99: "In the Window Manager, allow windows to be
  maximized, minimized, and resized." The band of a window has two boxes
  more beside the one that closes it, in the letters of the title: `-`
  minimizes the window, which leaves the screen while its program goes
  on, and whose title stands in the bar from then on, after
  `Applications`, where a click brings the window back; `+` maximizes it,
  as large as the screen under the bar, and gives it the size and the
  place again that it had. The right-hand edge of a frame, its lower edge
  and the corner between them take hold of its size: the pointer is an
  arrow that points both ways there, an outline goes with it while the
  button is down, and the window has that size when the button comes up.
  The functions do the same from a prompt: `minimize-window`,
  `maximize-window`, `restore-window`, `resize-window`, with
  `window-size` and `minimized-windows` to ask, and `raise-window` brings
  back a window that was minimized.
  The size of a window is its program's to give (DESIGN.md has why): the
  window manager says which size is wished for, by the function that the
  window was opened with (`:resize`), or as `(:resize width height)` for
  a window that keeps what happens to it, and the program answers with
  `new-surface`. A window whose program takes no other size is as it was,
  with the one new box that minimizes it. The REPL and every terminal
  take any size: they have the columns and rows that there is room for,
  and at another width the lines are put together from the rows, which
  say since 0.0.58 where a line went on, and laid out again, with what
  the terminal remembers of places told where its text is now: the line
  that is being typed, the hint, what is highlighted, the row that a
  window which looks back begins with. Emma, Jaid and Parker have the
  rows and columns that there is room for, and Ares lays its page out
  again, of what was read of it, which a page keeps for that. Settings
  keeps its size.
  Calls that are Julio's, each with an issue: no key does any of it
  (#365); the left edge and the top take hold of no size (#366); a window
  is as it was while its edge is dragged, and an outline shows the size
  (#367); the titles in the bar share its room, and a screen without room
  has none (#368); in Ares the window is at the same part of a page that
  is laid out anew, not at the same line (#369); Settings keeps its size
  (#370); at another width a tab is the spaces that it was, and a row
  that was written back over loses the place of the next character
  (#371).
  Checked: the host tests have the boxes, the bar's places, the outline
  and the pointer's four pictures in their rule for every pixel of the
  screen, each said there a second time, and a walk of 100 steps at
  random that minimizes, brings back, wishes and answers, at once, later
  and with other sizes. A terminal that was given sizes at random between
  what was written and typed is held against one that had the last size
  all along, its rows and every pixel, and the same for 2,000 pairs once,
  outside the tests; a window of Ares that was given another size is
  held, pixel for pixel, against one that was opened at that size and
  went to the page. Of 72 mistakes that were planted one at a time, the
  tests noticed 66 and, with six checks more, all of them. The three
  first boots take a window by its boxes and by its edge with QEMU's
  mouse, on a screen of 800 by 600 pixels and on one of 1280 by 800, and
  the manual's new transcripts are typed at a kernel like the others.
  `make test` on the Mac: 53,964 host checks and the 23 boots in 732
  seconds, for 708 on main's tree the same hour. The first boots take 70,
  44 and 58 seconds for main's 62, 39 and 53, which is the twelve new
  steps of the session; every other boot is within a second of main's,
  the one that collects at every safe point at 41 for 41. The host tests
  take 89 seconds on the Mac for main's 86 (issue #122 has what CI says).
  At a kernel, 20,000 rows are laid out again in two or three hundredths
  of a second. In a container of Ubuntu 26.04 with CI's QEMU 10.2.1 and
  SBCL 2.6.0: `make`, `make test` and `make site`, the 23 boots in 1,174
  seconds, the first x86_64 boot 84 of its 180, the boot that collects
  266 of its 900, and the host tests 92 seconds for main's 88. Copies of
  Julio's two disks (`cp -c`) took 0.0.88 at once from 0.0.86, with 33
  forms of `/home/defined.lisp`, four variables, the time zone and the
  order of the launcher's list as they were; his Galculator and his
  Calendar open with the one box that minimizes, say that they keep their
  size when they are asked for another, and are minimized and brought
  back. Looked at: the pointer's three pictures at an edge, the outline
  while an edge is held, two titles in the bar, a REPL that is maximized,
  and the picture for the website. Not tried: Julio's own trackpad on
  QEMU's window, and UTM.

- **Three minutes for the host tests** (2026-11-30, issue #122; the system
  is as it was, and so is its version). lisp/host/tests.lisp ends its own
  run when it has taken too long, for a driver that waits for a device
  which never answers. It did so after two minutes, and on CI the tests
  had come to take most of those with nothing wrong: 78 to 90 seconds on
  2026-11-23, 117.4 on a slow runner a week later with the tests as main
  had them, and 121.9 on the slowest runner so far with the tests of
  0.0.88 (46559307010), from the line `sbcl --script lisp/host/tests.lisp`
  to the line with the count. That run passed with about a second to
  spare, the watchdog counting from its own start; the next on such a
  runner would have failed or passed by the second, whatever its change.
  The watchdog waits three minutes now, the second of the issue's four
  ways, which Julio picked. A run that waits for what never comes is
  still ended, a minute later than it was, and says `still running after
  three minutes`. The tests are no quicker for it: they take 89 seconds
  on the Mac and 92 in a container of Ubuntu 26.04, and have grown by a
  second or two a day on CI, so the third minute is room for a month or
  two at that pace. The issue's other two ways are still open, the
  arithmetic of the stand-in and several SBCLs at once: issue #375.
  Checked: a copy of the file's first forms and a form that never ends
  after them is ended after 180 seconds with that line and status 1; the
  host tests pass on the Mac and in the container as before, 53,964
  checks.

- **CI in several jobs at once** (2026-11-30, issue #373; the system is as
  it was, and so is its version). CI ran `make test` in one job: the host
  tests, then the twenty-three boots one after the other, every machine
  emulated. Each piece of work added to it, and the runs of the job that
  passed at once took 14 to 20 minutes on 2026-11-21 and 17 to 31.5 on
  the 30th, of its forty-five (issue #93): that is how long a pull request
  waited for its check. Now the parts of `make test` run at once, each in
  a job of its own, on a runner of its own, the second of the issue's four
  ways, which Julio picked. The job `host` has what needs no machine: the
  tests of the Lisp files, the build laid out as a release, and the
  website. Four jobs have the boots, in four parts, each of which the
  Makefile has as a target: `make test-x86_64`, `make test-aarch64` and
  `make test-aarch64-gic2` are the three machines, each with its first
  session and every boot after it, seven, twelve and three boots, and
  `make test-aarch64-stress` is the boot that collects at every safe
  point, the longest thing that CI does, with the first AArch64 session
  before it for the disk that it starts from. A part runs in a tree where
  nothing but the build has run, and takes nothing that another part
  made. In the Makefile a boot's line stands once, in a piece, and `make
  test` and the parts are both made of the pieces, so the two cannot come
  to boot different things. `make test` boots what it booted, twenty-three
  times, in another order: the first sessions of the three machines, so
  that a session which a change broke says so within minutes, then the
  rest of each machine in turn, and the boot that collects last, as
  before. The check that the ruleset on main asks for is still
  `build-and-boot`: a job of that name waits for the others, and fails
  unless every one of them succeeded. It runs whatever became of them,
  since a job that is passed over when one that it needs has failed
  counts as a check that passed. A part that fails leaves the others to
  run to their ends, and is started again by itself. The kernels that
  check themselves have the same four jobs
  (.github/workflows/sanitizers.yml), where their one job had taken fifty
  minutes of its hour on a slow runner (issue #327): the boot that
  collects has an hour to itself there.
  Every job keeps the limit that the one job had, forty-five minutes and
  the hour, which no job comes near now (issue #376), and installs the
  tools that it needs, `host` without QEMU and the boots without SBCL.
  What it costs: every job installs and builds for itself, some forty
  seconds, the first AArch64 session boots in two jobs, and make prints a
  boot's line on one line where the recipe had it on several. The other
  ways of the issue have issues of their own: hardware acceleration on
  the runners, which is untried (#374), and less to do, in the boot that
  collects (#359) and in the host tests (#375).
  Checked: `make -n test` runs the lines that it ran, each once, and the
  four parts together run those without what `make test` does before the
  boots and with one more first AArch64 session, under make 3.81 and
  4.4.1, with `SANITIZE=undefined` as well. Each part passed in a copy of
  the tree of its own in which nothing had been built, the four at once
  on the Mac, in 239, 250, 115 and 120 seconds. `make test` on the Mac:
  741 seconds with the build, 53,964 host checks and the 23 boots. And a
  run of the workflow on GitHub, on a branch in which one boot of the
  machine with the older interrupt controller was made to fail
  (46573615917): that job failed after two minutes, the other four ran to
  their ends and passed, and `build-and-boot` failed. The run was over
  after 9m49s: `host` 2m30s, with the host tests at 95 seconds, `x86_64`
  6m5s on a runner of the slow kind (its first boot 100 seconds),
  `aarch64` 9m5s, and `aarch64-stress` 9m41s, with the session at 74
  seconds and the boot that collects at 442. On the slowest runner so far
  that boot took 685 seconds (46559307010, where the one job took 31m33s),
  which makes its job some fourteen minutes.

- **The ends of a string** (2026-12-01, version 0.0.89). STRING-TRIM,
  STRING-LEFT-TRIM and STRING-RIGHT-TRIM are there (issue #197, which
  is Julio's and names the third, and issue #289, which has the other
  two). Each gives a string without the characters at its ends that are
  in a bag: at both ends, at the start, at the end. They are one
  function in lisp/boot.lisp, `%trim`, which is told which ends to look
  at, goes inwards from each until it comes to a character that is not
  in the bag, and looks no further. The bag is a list, a string or a
  vector of characters, and what is trimmed may be a symbol or a
  character, which stand for a string as they do for STRING. A character
  is held against the bag with CHAR=, as in SBCL, so what is in the bag
  and is no character is refused when the look comes to it, in the words
  that CHAR= has for it: `(string-trim '(" ") line)`, a list of a string
  where a character was meant, says `CHAR-CODE wants a character, and
  " " is not one` (the name is CHAR-CODE's because CHAR= is a line of
  Lisp over it, issue #231; since 0.0.169 CHAR= is in C, and the name
  is its own). A bag that is no sequence is refused before
  anything is looked at, in the name of the function that was called:
  `STRING-RIGHT-TRIM takes the characters to take off as a list, a
  string or a vector, and 5 is none`. With nothing to take off, what
  comes back is the string that was given and no copy, which Common Lisp
  allows and SBCL does.
  SBCL's own three are the second opinion, at every run of the tests:
  the host tests read `%trim` and the three out of the file, as they
  read the functions on sequences, and give both sides the same 5,000
  calls that chance makes, a bag of the three kinds and a string of its
  characters and one more, now and then an empty bag, something in it
  that is no character, a symbol, a character, or what is no bag or no
  string at all. Of those calls 363 are refused on both sides, 2,450
  give the string itself and 739 leave nothing of it. The evaluator's
  self-test has six texts, three with answers and three refusals; they
  are few because a call of FIND is some forty collections in the boot
  that collects at every safe point. The manual has the three under
  "Numbers, text and lists", and in its list of names.

- **What kind of character a character is** (2026-12-01, version 0.0.90).
  ALPHA-CHAR-P, ALPHANUMERICP, UPPER-CASE-P, LOWER-CASE-P, DIGIT-CHAR-P
  and DIGIT-CHAR are there (issue #334), and with them BOTH-CASE-P,
  GRAPHIC-CHAR-P and STANDARD-CHAR-P, which the issue did not name and
  which are the rest of what Common Lisp has of the kind. They are
  functions in C, beside CHAR-UPCASE and CHAR-DOWNCASE
  (kernel/lisp/builtin.c), which adds nothing to lisp/boot.lisp, the
  file that the boot that collects at every safe point walks.
  A capital is a character that CHAR-DOWNCASE changes and a small letter
  one that CHAR-UPCASE changes: the five that ask about letters go by
  the two functions that change the case and have no table of their
  own, so they know the letters of ASCII, as those do, and will know
  whatever letters those come to know (issue #205). A letter beyond
  ASCII is none until then: `(alpha-char-p #\é)` is NIL where SBCL says
  T, and the manual says so under "Where it stops short", beside
  `(string-upcase "é")`. DIGIT-CHAR-P gives what a character is worth as
  a digit, or NIL: the ten digits of ASCII, and in a radix above ten its
  letters, in either case, `(digit-char-p #\a 16)` being 10. The radix
  is the second argument, from 2 to 36, and 10 when there is none;
  DIGIT-CHAR goes the other way and gives a capital for a letter, and
  NIL for what the radix has no digit for. GRAPHIC-CHAR-P is true of the
  codes from 32 to 126 and of every code from 160 on, which is SBCL's
  rule, and STANDARD-CHAR-P of the 95 that ASCII has of those and of the
  end of a line. What is no character is refused, `ALPHA-CHAR-P wants a
  character, and "a" is not one`, and so are a radix that is none,
  `DIGIT-CHAR-P wants a radix, an integer from 2 to 36, and 37 is not
  one`, and a digit's worth below 0.
  The evaluator's self-test has twelve texts: what the digits and the
  letters are worth in the radixes 2, 8, 10, 16 and 36, with the
  characters that stand beside them, the digit of a worth at the edges
  of a radix, the letters with the characters before `A`, after `Z`,
  before `a` and after `z`, the edges of what is written with ink and of
  the standard characters, a letter and a digit from beyond ASCII, and
  five refusals: 547 texts for 529, with the six of the trims. The
  session of a world that came back does what the calculator does, in
  one form: the blanks off the end of a line, and then the last
  character that is no digit. The manual has five forms under "Numbers,
  text and lists" and the nine names in its list.
  SBCL cannot run C, so it is the second opinion on these by hand, and
  was on 2026-12-01, with the evaluator built as a program on the Mac
  (as `make sanitize` builds it) and a file of forms given to both: each
  of the seven predicates for each of the 128 characters of ASCII,
  DIGIT-CHAR-P for each of those in every radix from 2 to 36, DIGIT-CHAR
  for every worth from 0 to 39 in every radix, the two case predicates
  against CHAR-UPCASE and CHAR-DOWNCASE, GRAPHIC-CHAR-P and
  STANDARD-CHAR-P up to the code 1500, and some ninety single forms,
  refusals among them. The answers were SBCL's but for the letters and
  digits beyond ASCII.
  Checked. 79 mistakes were planted one at a time, 56 in the C and 23
  in `%trim` and its three: the evaluator's texts noticed each of the 56
  and 20 of the 23, and the host tests all 23. `make test` on the Mac:
  723 seconds with the build, 58,984 host checks and the 23 boots, where
  main took 736 half an hour before, every boot within three seconds of
  main's. A run before that one stopped in the first session of the
  machine with the older interrupt controller, at a check of the window
  manager's that nothing of this touches and that the same session
  passed 24 times of 24 afterwards (issue #386); and the manual's two
  boots ran once more after two lines of its new transcript were made to
  fit their box.
  `make sanitize` without a report. The kernels that check themselves
  (`make test SANITIZE=undefined`) went through every boot, but not in
  one run: the power boot of AArch64 stopped it twice, 5 pages and 21
  short of the room that its session takes for granted, and passed at a
  third try; the boots after it were run by themselves. That is the
  edge of issue #380, on which main stands as well: asked in a start of
  the first session's world, main had 62 and 19 KiB more than half a
  world free on that disk and this build 46 and 2, the world being some
  tens of KiB larger or smaller from run to run and the four copies of
  the two kernels on the disk some 40 KiB longer than main's. The
  figures are on the issue, and the session takes room only when there
  is more than it needs since ("Room for the power boot", below). A copy
  of the disk of Julio's machine, which ran 0.0.88, with a copy of his
  work disk took the build at once, with the 33 forms of his
  `/home/defined.lisp`, his three records and the eight applications.
  The two functions of his calculator that take the blanks off a line
  and look for its last term answered there, and after a start in the
  world that it saved, where his six commands that push, pull and load
  ran; the third, behind the key for the sign, goes on to stop at
  STRING= with `:end1` once its term has four characters or more (issue
  #232). On Julio's own keyboard nothing was typed.
  What it costs the tests. The texts are 547 for 529, and the boot that
  collects at every safe point goes through some 1,300 collections more
  of 49,500 for them, of which a thousand are the trims' calls of FIND.
  And it met the kernel's layout: emulated, that boot took 8% to 9%
  longer than main's, in each of four boots beside it, and neither the
  texts nor the functions were the reason. A kernel with the
  same nine functions under names that nothing calls, and no text for
  them, was as slow; one with as many bytes more of data and no code was
  not; and one with a whole page of code more was as quick as main. The
  884 bytes of the nine functions had moved the collector, and the end
  of a page had come to lie in the middle of its walk of the heap, where
  the emulator goes from one piece of translated code straight to the
  next only within a page (CLAUDE.md, "What a change costs the boot that
  collects at every safe point": M20 had met the same thing in a call).
  500 collections took 2,700 ms where main's took 2,440 to 2,540,
  emulated; where the Mac runs the machine itself that boot took 41 to
  45 seconds with each kernel. `look_into_the_waiting` and
  `lisp_collect` (kernel/lisp/heap.c) now begin at addresses that keep
  each of them within one page, whatever comes to lie before them: 2,450
  to 2,490 ms for the 500 collections, and that boot in 460 seconds
  beside main's 464, four at once on the Mac. What that leaves is issue
  #385.
  What it left is in the issues: #382, a letter that has no other case
  and the digits of other scripts, which no table of cases will tell;
  #383, CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR; #384, the loops
  of their own that the files of the world have for what these functions
  and STRING-TRIM do; #385, the loops of the kernel that an emulator
  runs slower across the end of a page, of which the collector's two
  are seen to; #386, the check of the window manager's that a run met;
  and a line each on #205, #231, #232, #306 and #380.

- **Room for the power boot** (2026-12-02, issue #380; the system is as
  it was, and so is its version). The session of the two boots that stop
  a machine (tools/power.txt) fills its volume until half a world's room
  is left, so that a world has no room there beside the one that was
  saved before, and it took for granted that more than that was free. On
  the disk of the kernels that check themselves it often is not: the two
  kernels lie there twice and are 170 KiB longer each, the room over
  half a world was 62 and 19 KiB in two runs of main and less with
  0.0.90, and
  the world that the first session saves is some tens of KiB larger or
  smaller from run to run. A run in which less was free asked for a
  negative number of pages and failed there: on CI once for main, in the
  run of #377's merge, and on the Mac twice of two for 0.0.90. The
  session now takes what is free over half a world, which may be
  nothing: `take-room` then writes a file of no bytes, through one page,
  since no pages cannot be had, and every answer after it is what it
  was, the file being there either way. That is the second of the
  issue's three ways, which Julio picked.
  Checked: the two boots as `make test` runs them, where the volume has
  room, 696 KiB and 9.9 MiB over half a world, which is then the size of
  the file; the same two from a disk that a session before them had
  filled until 100 KiB less than half a world was free, where the file
  has no bytes and the boot goes on to save its world where the older
  one was; with the kernels that check themselves, four first sessions
  and the power boot after each, with 14,808, -208, 2,468 and 54,304
  bytes over half a world, of which all four passed; a session that
  takes no room where there is room fails on x86_64, at four answers;
  and `make test` on the Mac, 730 seconds with the 23 boots.

- **Where a question is asked** (2026-12-02, version 0.0.91). `*QUERY-IO*`
  is there (issue #222, which is Julio's): the stream of the terminal
  that a thread is at, where a program writes what it has to ask of
  whoever sits there and reads the answer, wherever `*STANDARD-OUTPUT*`
  and `*STANDARD-INPUT*` have been made to lead meanwhile. At the first
  prompt it is the console's stream, which the console puts there when
  it starts (`start` in lisp/console.lisp), as it puts it into the other
  two; a REPL in a window binds it to the window's stream beside those
  two (lisp/terminal.lisp). Until the console has started it is the
  substrate's console, which takes text and gives no line
  (lisp/boot.lisp). A thread that is no listener's has the console for
  its terminal, as it has it for its output (issue #391).
  It holds the terminal's stream and is no stream of a kind of its own:
  Common Lisp has it lead to `*TERMINAL-IO*` through a stream that
  stands for a variable, and neither is here (issue #389, settled with
  0.0.153, below: both are here now;
  DESIGN.md, "Questions, and the integer in a string", has the other way
  that was looked at, one stream that follows the other two, and why a
  question would be lost in a string with it). So it and
  `*STANDARD-OUTPUT*` are one stream at a prompt.
  The host tests hold the console to it on the machine that is made up:
  after `start` the three variables are one stream, and a line that is
  typed while the other two lead into strings is read from
  `*QUERY-IO*`, echoed, and what is written there is sent. In a REPL's
  window a form that reads a line from `*QUERY-IO*` gets the line that
  is typed in the window next, which is the form's and not the prompt's
  and is not remembered. The session of a world that came back asks a
  question in the REPL's window, with the answer typed on the keyboard,
  and looks at the row of the window that shows both, and then asks one
  at the serial port's prompt while the window manager has the keyboard:
  the listener there has the console's stream, the window its own, and
  the two are not the same. Since it types something else into that
  window, the words beside the picture of the website say so.

- **The integer in a string** (2026-12-02, version 0.0.92). PARSE-INTEGER
  is there (issue #233). It gives the integer that is written out in a
  string and, as a second value, where it stopped looking: blanks, a
  sign when there is one, digits, and blanks. `:radix` says what the
  digits are, from 2 to 36, with the letters for the digits from ten on
  in either case; `:start` and `:end` name the part of the string to
  look at. A string that holds anything else is a PARSE-ERROR, which
  says which of two things it is, `PARSE-INTEGER found no integer in
  "seven"` or `PARSE-INTEGER found more than an integer in "7x"`; with
  `:junk-allowed` the string may go on with anything, the look stops
  behind the last digit, and a string that does not begin with an
  integer gives NIL. What is wrong with the call is a plain error and no
  PARSE-ERROR: `PARSE-INTEGER takes a string, and 42 is not one`,
  `PARSE-INTEGER takes a radix, an integer from 2 to 36, and 37 is not
  one`, `"42" has no part from 3 to 2`.
  It is Lisp, in lisp/boot.lisp under "Characters, strings and vectors",
  with `%past-blanks`, which says where the blanks end: a blank is the
  space, the tab, and the three characters that end a line or a page,
  the five that SBCL's passes over and no others. The digits are added
  up with the sign, below zero for a number that begins with a minus, so
  `-4611686018427387904` is read, the least integer that there is, which
  a sum that changed its sign at the end would stop one short of; an
  integer that the 63 bits have no room for is the error of the
  arithmetic, never a wrong number. The digits are ASCII's (issue #382).
  SBCL's own is the second opinion at every run of the tests: the host
  tests read the two definitions out of the file, and `%part-end` with
  them, into a package where `+`, `*` and `-` refuse a result of more
  than 63 bits, as the kernel's do, and give them and SBCL's the same
  20,000 calls that chance makes: blanks, a sign, digits of the radix
  and blanks, any of them there or not, now and then something after
  them, a string of anything, a part of the string, junk allowed or
  not, and what is no string, no radix or no place in a string. Of
  those calls 8,277 are refused on both sides, 1,894 of them because the
  integer has more than 63 bits, 2,015 give NIL, 3,400 stop before the
  end of the string and 1,608 give an integer below zero. The
  evaluator's self-test has ten texts for it, the manual three forms
  under "Numbers, text and lists", and the name is in its list of
  numbers.

- **Questions** (2026-12-02, version 0.0.93). Y-OR-N-P and YES-OR-NO-P
  are there (issue #234). Each writes its question to `*QUERY-IO*`, a
  control string of FORMAT with its arguments, reads a line there in
  answer, and gives T or NIL: Y-OR-N-P for a line that begins with a `y`
  or an `n`, YES-OR-NO-P for the word, `yes` or `no`, with spaces around
  it or without, both in either case. Any other line is told what to
  type, and the question is asked again. They are one function in
  lisp/boot.lisp, `%ask`, under "Streams".
  They ask as SBCL's do, to the character: at the start of a line the
  question, a space, and `(y or n) ` or `(yes or no) `; and for a line
  that is no answer `Please type "y" for yes or "n" for no.` So
  `(y-or-n-p "Ripped [y/n]: ")`, as Practical Common Lisp writes it,
  shows `Ripped [y/n]:  (y or n) ` here as it does there. An answer is a
  line, where SBCL's Y-OR-N-P reads a character and lets go of the rest
  of its line (issue #390; a stream gives characters since 0.0.152, and
  a question still takes a line): the first character of the line
  decides. There is no bell before YES-OR-NO-P (issue #392). At the
  end of what there is to read a question is END-OF-FILE, which says no
  more than its name (issue #393), and Ctrl-C gives it up.
  SBCL's own two are the second opinion at every run of the tests. The
  host tests read the three definitions out of the file and ask both
  sides the same 3,000 questions with the same lines typed, which chance
  picks, each on a terminal that is made up: here a stream of two
  functions, there one that gives a character at a time and lets go of
  the rest of a line. What is written has to be the same to the
  character, but for SBCL's bell. Of those questions 898 are answered
  with yes, 588 with no, 1,143 come to the end of what was typed, 371
  cannot be asked, and 1,168 are asked more than once.
  The evaluator's self-test has four texts, which ask through a stream
  that keeps what is asked and gives the lines of a list: 561 texts for
  547, with the ten of PARSE-INTEGER. A question at a kernel
  wants somebody to answer it, so a session of the boot test has a line
  for that: `^A text` is typed on the serial port where a form reads a
  line (tools/boottest.sh), and in the manual a line of the machine's
  ends with the answer in `<kbd class="answer">`, of which site/build.py
  makes that line. The manual has a section, "Asking a question", whose
  transcript `make test` asks and answers: Y-OR-N-P with a line that is
  no answer first, YES-OR-NO-P, and the `prompt-read` of Practical
  Common Lisp with PARSE-INTEGER behind it.
  Checked. 66 mistakes were planted one at a time, 37 in PARSE-INTEGER
  and `%past-blanks`, 27 in `%ask` and the two questions, and one each
  where the console and the REPL put their stream into `*QUERY-IO*`:
  the host tests noticed all of them but one, which is none, the end of
  the line after `for no.`, since the question begins a line of its own
  either way; the evaluator's texts noticed 54 of the 64 that are in
  lisp/boot.lisp. A first round found two that the host tests let pass,
  a character too many among the blanks and a radix of 1, and chance
  was given the characters that stand beside the blanks, and two checks
  were written. `make test` on the Mac: 720 seconds with the build,
  82,013 host checks and the 23 boots, where main took 718 just before,
  with 58,984, and every boot is within two seconds of main's; and 740
  an hour later, on the tree as it is committed, when the same Mac took
  a quarter longer for everything, with every boot within two seconds of
  main's again but one (x86_64-power, 14 for 8).
  The host tests passed under Ubuntu's SBCL as well, 2.6.0, in a
  container of the release that CI runs, where the Mac has 2.6.10: the
  words of the two questions are held against whichever SBCL runs the
  tests. `make sanitize` without a report. The kernels that check
  themselves were not booted on the Mac this time: the Sanitizers'
  workflow boots them on the pull request.
  A copy of the disk of Julio's machine, which ran 0.0.90, with a copy
  of his work disk took the build at once, with the 88 lines of his
  `/home/defined.lisp`, and every function and every variable of the
  world before was defined in the new one. His `add-cds` and
  `prompt-for-cd`, which are Practical Common Lisp's and are what the
  three issues came of, ran there after a second start, with the answers
  typed on the serial port: two records asked for and added to the three
  that his list had, `8 or so` a rating of 8, a line with nothing in it
  one of 0, and `maybe` asked again. On Julio's own keyboard nothing was
  typed.
  What it costs the tests. The host tests take what main's take, 86
  seconds on the Mac, and the two new sections a few hundredths of a
  second of that. The texts are 561 for 547. The program of `make
  sanitize` counts the collections of the pass that has one at every
  safe point, and counted 62,550 for main's 61,500, three times each:
  some 1,100 more for the fourteen texts. A first call of PARSE-INTEGER
  is 190 collections in a world where nothing was called before, the
  least integer 180, and a question that is asked twice 570, most of
  them the calls that a WRITE-STRING is made of. The first set of texts
  was seventeen and cost more than twice that: a question through a
  string stream and one that came to the end of its input were among
  them, whose END-OF-FILE alone is 450 collections in the making. The
  lines now come from a list, and that question went. lisp/boot.lisp is
  83 lines longer, 54 of them definitions, and the heap that the
  evaluator walks 11 KiB larger of 317. Nothing of the kernel's code
  moved: `lisp_collect` and
  `look_into_the_waiting` begin where they began, and 500 collections
  took 2,470 ms for main's 2,490, emulated.
  The boot that collects at every safe point, emulated, four at once on
  the Mac, two of main's and two of this build's, three times. With the
  seventeen texts: 386 and 391 seconds for main, 402 and 404 for this
  build. With the fourteen, while other things ran on the Mac: 416 and
  434, and 432 and 439. And with nothing beside them: 481 and 482, and
  488 and 488. So it costs that boot six or seven seconds, 1.3%, all of
  them before its prompt: the session after it took the same 450
  seconds with either build. What that boot counts in its pass of texts
  goes from 44,000 collections to 52,000 from one boot to the next of
  one build, since some texts wait for a thread and turn round
  meanwhile, so the count of a boot says nothing of fourteen texts, and
  the seconds do.
  What it left is in the issues: #389, `*TERMINAL-IO*`,
  `*ERROR-OUTPUT*` and the other streams that Common Lisp names
  (0.0.153, below);
  #390, the characters that a stream does not give, READ-CHAR and
  its relations (0.0.152, below); #391, a thread that is no listener's asks on
  the console; #392, no bell before YES-OR-NO-P; #393,
  END-OF-FILE says its name and nothing more; and a line on #382, the
  digits of other scripts in PARSE-INTEGER.
- **The ANSI test suite** (2026-12-03, issue #381; the system is as it
  was, and so is its version). `make ansi` runs the test suite that the
  implementations of Common Lisp hold themselves to against the Lisp
  that ClaraOS has, and says where the language stands: with 0.0.93,
  3,055 of the suite's 21,953 tests pass, 13.9%. The suite is fetched at
  the commit that the Makefile names, SBCL says which forms and which
  tests it has, and the Lisp world answers its forms as a program on the
  computer (tools/host/ansi.c), a chapter to a process, with a harness
  that stands in for the suite's own (tools/ansi/rt.lisp) and nothing
  else that stands in for anything; DESIGN.md has why ("The ANSI test
  suite"). A workflow, ANSI Tests, runs it on every pull request and on
  main in two minutes and shows the counts in its summary. How many
  tests pass fails nothing; a test that passed on main and no longer
  does fails the job. A run is held against what main's last run left
  as an artifact, so nothing in the repository lists the tests.
  Of the other tests, 668 give other values than they name, 586 of them
  the tests that ask whether a symbol of Common Lisp is there; 15,569
  end with a condition or are not read; one runs out of its ten seconds;
  and 2,660 are never defined, where a macro of the suite's that makes
  several did not go well. The chapter with the most is
  data-and-control-flow, 582 of 1,428, then sequences with 539 of 3,287,
  misc with 376 of 740 and objects with 340 of 862; hash-tables has
  none of its 167, and printer 2 of 2,446. What stands in the way of the
  most, by what ClaraOS says: HANDLER-BIND, with which the suite asks
  whether a call signals its error, 2,387 tests (issue #397); LOOP's
  keywords, 2,213 for FOR alone (#285); what the reader does not know
  after a `#`, 1,514 (#398); ratios and floats, 907 (#282, #280);
  ASSERT, 632 (#399); COPY-SEQ, 554 (#332); and two keywords of
  MAKE-ARRAY, 808. The summary of every run has that list as it then is.
  Checked: the same 3,055 on the Mac, in a container of Ubuntu 26.04 and
  on a runner, which has the other processor, and every test with the
  same end in all three, run after run. Three runs on GitHub from a
  branch that had the workflow in the place of sanitizers.yml, since a
  new one is started by hand only once it is on main: the first with
  nothing to be held against, the second held against the first, with
  no test more and none fewer, and the third with a MAPCAN that gives
  nothing planted in format.lisp, which named 95 tests that no longer
  passed and one that now did, and failed. Planted forms through the
  runner: a test and a form that run out of time; a test that the
  program never comes back from, after which the chapter went on in a
  second process that was handed the DEFVAR before it again; a program
  that ended in the middle of a record, twice in one chapter; a test
  whose name is written with a backslash; a form that is not read.
  `make sanitize` and `make site` as before, and `make -n test` prints
  what it printed: nothing that `make test` builds or boots has changed.
  What it left is in the issues: #396, NCONC never gives back a list
  that is joined to itself, which is how the suite makes its circles,
  and costs every chapter ten seconds; #397, #398 and #399, the three
  lines above that had no issue; #400, the suite is answered by a
  program and not by a kernel; #401, what fails the job, its limits and
  which suite, which are Julio's to say; and #402, the 82 tests that
  are answered with other values (64 of them pass since 0.0.219, and
  the other 18 have issues of their own).
- **Floats** (2026-12-03, version 0.0.94). A number can be a float
  (issue #280): a single one, `1.5`, `1e7`, or a double one, `1.5d0`,
  the binary32 and the binary64 of IEEE 754, which are SBCL's
  SINGLE-FLOAT and DOUBLE-FLOAT. The reader reads them, to the nearest
  float of however many digits; the printer writes them with the fewest
  digits that read back as the same float; `+`, `-`, `*`, `/`, `1+`,
  `1-` and the six comparisons take them, with an integer or with each
  other; FLOOR, TRUNCATE, MOD and REM take them; ABS does, and is in C
  now; FLOAT and FLOATP are new, and NUMBERP is true of one. EQL and
  EQUAL know two double floats of the same bits for the same number.
  FLOAT is a class below REAL, with SINGLE-FLOAT and DOUBLE-FLOAT below
  it; TYPEP, SUBTYPEP, TYPECASE and COERCE know them, with their ranges,
  and SHORT-FLOAT and LONG-FLOAT as other names of the two. A result too
  large for its kind is a FLOATING-POINT-OVERFLOW, a division by zero a
  DIVISION-BY-ZERO, and zero by zero a
  FLOATING-POINT-INVALID-OPERATION, so there are no infinities; one too
  small is the nearest float. DESIGN.md has what was decided ("Floats"):
  both kinds; a single float in a word and a double one in the heap;
  the sums in integers, in one file (kernel/lisp/float.c), and not by
  the processor; and SBCL's answer to the bit, also where it is not the
  best arithmetic, as in FLOOR.
  SBCL was asked, of the evaluator as a program on the computer: 120,000
  forms that chance wrote, a sum, a difference, a product or a quotient
  of two numbers or of three, the six comparisons, FLOOR, TRUNCATE, MOD
  and REM with one argument and with two, FLOAT, ABS, `1+`, `1-`, EQL,
  EQUAL, MAX and MIN, and floats to read and to write, with numbers out
  of every corner: SBCL's own text of bits at the ends of both formats,
  the small floats that have fewer bits, powers of two and their
  neighbours, the two zeroes, integers around 2^24, 2^53 and 2^62, and
  tokens of up to forty digits. Each form says the kind of its error.
  4,392 answers were other than SBCL's, none of them for the floats'
  sake: in 4,346 SBCL's answer has an integer larger than a fixnum, or
  a ratio, where this Lisp refuses; in 36 a sum begins with two integers
  whose result is one of those there; and in 10 the quotient of a FLOOR
  or a TRUNCATE is no fixnum here, where what is left over is too large
  there. Then 12,000 more with a collection at every safe point, 36,000
  of the first once more under the address sanitizer and the one for
  undefined behaviour, and 12,000 compiled, with the same counts each
  time. Every power of two of both formats with the float before it and
  the one after it, as SBCL writes them, 6,910 tokens, is read and
  written back as it stands, and so are 1,200 tokens of up to 255
  characters, with exponents of up to twenty digits. SBCL's own reader
  was held against exact arithmetic before any of it, with 8,000 tokens
  and 3,000 that lie next to half way between two floats, the small
  floats among them: it reads to the nearest float, so that is what was
  built.
  Mistakes were planted one at a time, 81 in the C (float.c, builtin.c,
  print.c, read.c, heap.c) and 22 in lisp/boot.lisp and lisp/clos.lisp.
  The texts and the host tests notice all but two, the two limits that
  keep the reader's whole numbers within their room, without which the
  same tokens are still refused or read as zero. Of the first round 25
  went unnoticed, and the 23 of them that change an answer each got a
  text or a line of tools/objects.txt: a bit that is lost where two numbers are
  lined up, the carry and the lower half of a product, what is left of a
  division, a float against an integer far from it, the ends of what
  reads as a float, a last digit that lies half way, and the ends of a
  range in a type.
  The types are asked of both systems: the names of the float types are
  among what chance writes for the 2,000 pairs of both SUBTYPEPs, floats
  are among the objects of the 300 TYPEPs, and tools/objects.txt asks
  for the classes, methods for them, ranges, COERCE and SUBTYPEP.
  What it costs. The kernels are 24 and 30 KiB longer, the float code
  with its long whole numbers for reading and writing. 500 collections
  at a first prompt, emulated, took 2,590 and 2,580 ms with main's
  kernel and 1,990 and 2,140 with this one: `lisp_collect` and
  `look_into_the_waiting` begin where they began in their pages, the
  second 632 bytes long for 560 on AArch64 and 640 for 624 on x86_64,
  and what else a collection goes through lies otherwise in the longer
  kernel, and better. The boot that collects at every safe point,
  emulated, four at once on the Mac: 519 and 522 seconds for main, 461
  and 463 for this build. The evaluator has 24 texts more and the reader
  31: the pass that collects at every safe point came to 62,677
  collections for main's 62,554, and loading lisp/boot.lisp to 2,262 for
  2,198 (`make sanitize` counts them, and is steady to fifty).
  `make test` on the Mac took 730 seconds, and 729 the run before;
  main's took 821, with other work on the Mac beside it. Every boot is
  within two seconds of main's but three that main's run was slow at.
  The ANSI test suite: 3,197 of its 21,953 tests pass with 0.0.94, where
  3,055 did; 144 pass that did not, MAX, MIN, INCF and DECF with a
  float, FLOAT and FLOATP, and tests that stopped at a float in their
  form. 56 more are answered now, with "not known" where the suite
  wants an answer: the subtypes of a range of floats (issue #304). And
  two no longer pass, RATIO-AND-FLOAT-ARE-DISJOINT and
  COMPLEX-AND-FLOAT-ARE-DISJOINT: each asks nothing unless one of its
  two types is a class that the language begins with, which FLOAT now
  is, and RATIO and COMPLEX are no types here (#306).
  What it left is in the issues: #404, the sums are done in integers
  and not by the processor; #405, ROUND, CEILING and the four that give
  a float; #406, DECODE-FLOAT and what else takes a float apart (there
  since 0.0.181); #407,
  the constants; #408, `*READ-DEFAULT-FLOAT-FORMAT*`; #409, SLEEP with a
  fraction of a second; #410, DOTIMES and NTH take a float for a count;
  #411, a name that could be a number is written without bars, which
  was so before; #412, REALP, SIGNUM, GCD and other functions for
  numbers that are not there (there since 0.0.148, below); #413, SBCL is asked of the C by hand and
  not at every run; and lines on #281, where a power with a float in it
  waits, on #304 and on #306.
- **Roots, powers and angles** (2026-12-04, version 0.0.95). The
  functions whose answer is no fraction (issue #281): SQRT, EXP, LOG
  with one number or with a base, SIN, COS and TAN, the constant PI,
  ISQRT, and EXPT with a float as the number or as the power, which it
  refused since 0.0.94. Each gives a single float for an integer or a
  single float and a double float for a double one. The root or the
  logarithm of a number below zero, and a power of one that is no whole
  number, are errors that say that there are no complex numbers; a
  result too large is a FLOATING-POINT-OVERFLOW and the logarithm of
  zero a DIVISION-BY-ZERO, as in SBCL.
  The steps are SBCL's and the arithmetic is ours (DESIGN.md, "Roots,
  powers and angles"): SBCL makes a double float of its number, asks the
  C library, and makes a single float of the answer; kernel/lisp/float.c
  stands where the library does and gives the nearest double float,
  worked out in integers to 192 bits, with 2 / pi to 1,408 bits for an
  angle of any size. `lisp_float_function` and `lisp_float_power` are
  what kernel/lisp/builtin.c calls. DEFCONSTANT compares the value that
  a constant has with EQL and no longer with EQ, in the evaluator and in
  compiled code: `pi` is a double float, and lisp/boot.lisp is loaded
  twice.
  How it was checked. The evaluator as a program on the Mac was given
  75,000 calls that chance wrote, one function to a call, integers,
  single and double floats from the edges of both formats, angles next
  to a whole number of quarter turns and up to the largest float, powers
  that come out even, and SBCL was given the same. Every answer that is
  a single float was SBCL's. Of the double floats 958 differed, each by
  one in its last place, and each time a
  second opinion in exact arithmetic (whole numbers of Python's, to 640
  bits, written apart from the C) said that ours was the nearest float
  and no further than half a last place from the truth: 816 of 2,734
  tangents, 56 of 2,843 sines, 45 of 2,726 cosines, 28 of some 10,400
  powers, 13 of 7,082 of EXP, and no root and no logarithm. That is
  Apple's C library, which SBCL asks on the Mac.
  With the SBCL of CI's image, whose C library is glibc, 60,000 of the
  calls: 35 of 2,181 tangents, 30 powers, 9 sines, 5 cosines, 4 of EXP
  and a logarithm, ours the nearest each time; and where SBCL on the Mac
  and ClaraOS make an error of a result that is too large, SBCL there
  answers with an infinity. The
  same calls with a collection at every safe point and with the
  sanitizers gave the same answers. 59 mistakes were
  planted one at a time, 33 in float.c, 21 in builtin.c and 5 in
  lisp/boot.lisp, and the forms of the evaluator's texts noticed 55.
  The other four change no answer that was found: a remainder that is
  carried wrongly below the 85th bit, a whole number of ln 2 that is cut
  off and not rounded, a quarter turn more that is passed over, and the
  natural logarithm in the place of the one to the base 2 for an
  integer, which SBCL's own answers do not tell apart in 300,000 tries.
  Both kernels found what the program on the Mac had not, on their
  first boot: a result read in the argument list of the call that fills
  it, which the Mac evaluates from the left and they from the right.
  The evaluator has 11 texts more, the edges on both processors at every
  boot, and one for DEFCONSTANT; tools/session.txt types seven of the
  functions at every first prompt, and the manual's session a dozen.
  What it costs. The kernels are 18.5 KiB on AArch64 and 24.5 on x86_64 longer. 500 collections at a
  first prompt, emulated, took 1,990 ms
  for main's 1,980, with `lisp_collect` and `look_into_the_waiting`
  where they were in their pages. The boot that collects at
  every safe point, emulated, four at once on the Mac: 528 and 529
  seconds for main, 532 and 533 for this build. The
  pass that collects at every safe point came to 63,578 collections for
  main's 62,704, with this entry's texts and the next one's, and loading
  lisp/boot.lisp to 2,269 for 2,262. Where the
  Mac runs the code itself, EXP and SIN take some 1.2 millionths of a
  second, LOG 1.5 and a power 3.3, a dozen times and more what a sum of
  two double floats takes; SQRT and RANDOM are as quick as a sum.
  The ANSI test suite: 3,230 of its 21,953 tests pass with 0.0.96, where
  3,197 did, and none that passed no longer does. 26 of the 33 are this
  entry's: SIN, COS and TAN 6 to 10 each, EXP.1 to EXP.3, EXPT.22 to
  EXPT.27, LOG.1 and LOG.2. The others of those functions stop at LOOP
  with FOR or at COMPLEX.
  `make test` on the Mac took 728 seconds, 82,064 checks of the host
  tests and 23 boots.
  What it left is in the issues: #415, ASIN, ACOS, ATAN and the
  hyperbolic functions (there since 0.0.182); and lines on #404, what a call costs in
  integers, on #413, the calls that chance writes and the second
  opinion, which are not in the repository, and on #306, the three
  errors that stand where a complex number would.
- **Numbers by chance** (2026-12-04, version 0.0.96). RANDOM,
  MAKE-RANDOM-STATE, RANDOM-STATE-P and `*RANDOM-STATE*` (issue #283).
  `(random 6)` is an integer from 0 to 5 and `(random 1.0)` a float from
  0 up to 1, each as likely as any other, from the state in
  `*RANDOM-STATE*` or the one that is given. A state is an object, a
  structure of the type RANDOM-STATE, and the numbers are made of it by
  a rule, xoshiro256** (DESIGN.md, "Numbers by chance"): a copy of a
  state, `(make-random-state)` or `(make-random-state state)`, draws the
  same numbers again, and a world that was saved comes back with its
  states. `(make-random-state t)` begins a new one from 256 bits of the
  machine's entropy device, which lisp/random.lisp hands over
  (CLARA:PROVIDE-ENTROPY, the one new name outside COMMON-LISP), and
  from the clock on a machine without the device. `clara.random:below`
  is what it was, and is still what a key is made with.
  How it was checked. A state begun from the number 1 draws 7, 540522,
  0.5741057 and 0.39132860204190445d0, and a xoshiro256** written in
  Python gives the same: that is one of the evaluator's five texts.
  The 13 planted
  mistakes that are in the rule and in the functions around it were all
  noticed. The host tests ask lisp/random.lisp for the eight
  numbers with a device and without one, tools/session.txt draws from a
  state that the device began at every first prompt, on all three
  machines, and the manual's session does.
  The ANSI test suite: 7 of the 33 are this entry's, RANDOM-STATE-P.2
  and .3, MAKE-RANDOM-STATE.1 to .4, and MISC.466.
  What it left is in the issues: #416, the first state of a world
  begins from the clock, also where there is a device.
- **The comparisons of strings** (2026-12-04, version 0.0.97). STRING<
  and its relations, and a part of either string for all of them (issue
  #232). The language had STRING=, STRING-EQUAL and STRING-LESSP for two
  whole strings; STRING/=, STRING<, STRING>, STRING<=, STRING>=,
  STRING-NOT-EQUAL, STRING-GREATERP, STRING-NOT-GREATERP and
  STRING-NOT-LESSP are new, and all twelve take `:start1`, `:end1`,
  `:start2` and `:end2`. `(string= "(-5)" "(-" :end1 2)`, which the key
  for the sign in Julio's calculator stopped at as the file was on
  2026-12-01, is T. The twelve are one routine in C
  (kernel/lisp/builtin.c, `compare_strings`), which reads the keywords
  itself, so that a call with two strings and nothing else costs what it
  did (DESIGN.md, "The comparisons of strings"). The ten that say which
  string comes first answer with the place where the two differ, in the
  first string's own count.
  One answer of before is another now: STRING-LESSP goes by the small
  letter and no longer by the capital, as SBCL does, so `[`, `\`, `]`,
  `^`, `_` and the backquote come before every letter where they came
  after. SORT with STRING-LESSP puts a name that begins with `_` first.
  How it was checked. SBCL cannot run this C, so the program that
  answers forms (`make build/ansi/clara`) and SBCL were given the same
  203,000 calls that chance wrote, of all twelve, with strings, symbols
  and characters, parts that are there and parts that are not, keywords
  twice, strangers among them and an odd number of them: the answers
  were SBCL's but for 17, each a keyword that came twice with a second
  value that is no index, which SBCL refuses and nobody here looks at.
  71 mistakes were planted in the routine, in the twelve lines that say
  which function is which and in their rows of the table, one at a
  time, and the evaluator's texts notice every one; the first set of
  texts let 13 pass, which is what the second half of them is for.
  The evaluator's texts are 31 more, 632 for 601, and the manual's
  session has four forms more. What it costs: nothing that was
  measured. `make test` on the Mac took 729 s where main's took 733
  the same hour, every boot within two seconds of main's; 500
  collections on an emulated machine take 1,970 to 1,980 ms with either
  kernel, and the collector's two loops lie where their alignment puts
  them; the routine is 336 bytes of code on AArch64 and 448 on x86_64,
  and the texts with a collection at every safe point are 63,698
  collections where main's are 63,642.
  The ANSI test suite: 3,266 of its 21,953 tests pass, where 3,230 did,
  and none that passed has stopped: the 36 are the three tests of the
  order of evaluation for each of the twelve functions. Of the suite's
  other 96 tests of these functions none ends with a wrong answer: they
  stop at HANDLER-BIND for a warning (#397), at MAKE-ARRAY's
  `:element-type`, at LOOP (#285) and at COPY-SEQ.
  What it left is in the issues, and none of them is new: #333 has a
  line about the loop of lisp/emma.lisp that says where one string
  begins in another (`found-in`), which STRING-EQUAL with a part does
  now, and #205 one about the letters beyond ASCII, where STRING-EQUAL
  takes a capital and its small letter for two characters and SBCL for
  one.

- **Hash tables** (2026-12-05, version 0.0.98). A table of keys, each
  with a value, that finds a key without going through the others
  (issue #284, the first of eleven that came of Julio's microGPT, #313,
  and are one pull request: this entry and the ten after it).
  MAKE-HASH-TABLE with `:test`, EQ, EQL, EQUAL or EQUALP by its name or
  as the function; GETHASH, which gives a second value that says
  whether the key was there, and its SETF, so `(incf (gethash k h 0))`
  and `(push x (gethash k h))` are places like others; REMHASH, CLRHASH,
  MAPHASH, HASH-TABLE-COUNT, HASH-TABLE-TEST, HASH-TABLE-P,
  WITH-HASH-TABLE-ITERATOR and SXHASH. EQUALP came with them, since a
  table can be asked to go by it. A table is written as
  `#<HASH-TABLE :TEST EQUAL :COUNT 2 {...}>`, is of the type and the
  class HASH-TABLE, and is in a world that was saved as it was.
  It is a structure that C knows (kernel/lisp/builtin.c), and no new
  type of object, so an image of before is read as it was; DESIGN.md
  has why, and what a key's number is made of ("What a small language
  model asked for"). What goes through a table goes through a list of
  its pairs that is made at that moment, so a table may be changed
  while it is gone through. `:size` and the two rehash arguments are
  read and do nothing.
  What was left: what says how large a table is, weak keys, a test of
  a program's own, and the order that a table is gone through in, which
  is not SBCL's (#573).

- **LOOP with its keywords** (2026-12-05, version 0.0.99). `(loop for x
  in list collect (* x x))` (issue #285). A LOOP with a word among its
  forms was refused; it is done by a new file of the world,
  lisp/loop.lisp, which the LOOP of lisp/boot.lisp hands such a loop to
  (CLARA:PROVIDE-LOOP), as FORMAT hands a control string to
  lisp/format.lisp. What is there: NAMED; WITH, with AND; FOR and AS
  over numbers (FROM, UPFROM, DOWNFROM, TO, UPTO, DOWNTO, BELOW, ABOVE,
  BY), IN and ON a list with BY, ACROSS a vector or a string, `=` with
  THEN, BEING THE HASH-KEYS or HASH-VALUES OF a table with USING, and
  several of them stepped at once with AND; REPEAT; DO; COLLECT,
  APPEND, NCONC, SUM, COUNT, MAXIMIZE and MINIMIZE, each with INTO or
  without, and under their names that end in -ING; WHEN, IF and UNLESS
  with AND, ELSE, END and IT; WHILE, UNTIL, ALWAYS, NEVER, THEREIS and
  RETURN; INITIALLY and FINALLY; LOOP-FINISH; a list of variables that
  takes a list apart; and a type after a variable, which is read and
  not held.
  A loop becomes a BLOCK, LETs, a TAGBODY and SETQs. The file loads
  under SBCL too, so the tests run what it makes of a loop on SBCL and
  hold the answer against SBCL's own LOOP. The files that are loaded
  before it, lisp/boot.lisp, the compiler, lisp/native.lisp, the two
  processors' files, lisp/clos.lisp and lisp/format.lisp, keep to the
  plain LOOP: a loop with keywords in one of them is an error that
  names lisp/loop.lisp. A world that was saved by an older system has
  no such file loaded and is made again by an upgrade, as always.
  What was left: `for s being the symbols of` a package (#422, there
  since 0.0.192).

- **The options of DEFSTRUCT** (2026-12-05, version 0.0.100). The name
  of a structure can be a list, the name and options (issue #286):
  `(:conc-name prefix)`; `(:constructor name)`, as often as it comes,
  and with a list of arguments for a function that takes them by their
  order, `&optional`, `&key` and `&aux` among them; `(:copier name)`
  and `(:predicate name)`, with NIL for none; `(:include name)`, with
  another default for a slot of the type that is included;
  `(:print-function f)` and `(:print-object f)`; a string of
  documentation before the slots; and `:read-only t` after a slot's
  default, which leaves out what writes the slot. A structure that
  includes another has that one's slots first and is one of its type
  as well: the other's predicate says yes to it, the other's readers
  read it, TYPEP knows, and a method for the other is called with it.
  The two print options are a method of PRINT-OBJECT, so they want the
  object system, and a structure that includes one with such a method
  is written by it.
  What was left: the `:type` of a slot is read and not held (#420).
  `:type`, `:named` and `:initial-offset`, for a structure that is a
  list or a vector, were refused by name until 0.0.179 (#421).

- **DECLAIM and PROCLAIM** (2026-12-05, version 0.0.101). A file that
  begins with `(declaim (optimize (speed 3)))` loads (issue #287).
  PROCLAIM takes a declaration and DECLAIM is the macro for several:
  SPECIAL makes its variables special, as a DEFVAR without a value
  does, and every other declaration, OPTIMIZE, INLINE, NOTINLINE, TYPE,
  FTYPE and whatever else begins with a name, is read and passed over,
  since nothing here would do anything with it. What is no declaration,
  a 5, is refused.

- **MAP and MAP-INTO** (2026-12-05, version 0.0.102). MAP calls a
  function with an element of each of its sequences, as far as the
  shortest goes, and makes a LIST, a VECTOR or a STRING of what it
  gave, or nothing for NIL; MAP-INTO puts it into a sequence that is
  there (issue #288). The sequences are lists, strings and vectors, in
  any mixture. They are Lisp, in lisp/boot.lisp under "Sequences",
  and the host tests give them and SBCL's the same calls that chance
  writes, with the other functions on sequences.

- **ROTATEF, SHIFTF and PSETF** (2026-12-05, version 0.0.103). Three
  macros on places (issue #290): PSETF sets several places at once,
  each to a value that was worked out before any of them was written;
  ROTATEF gives each place the value of the next and the last the
  first's; SHIFTF does the same with a new value for the last, and
  gives back the one that fell out. A place is whatever SETF knows,
  and what leads to it, the vector and the index of an AREF, is worked
  out once and in the order that it is written in.

- **PUSHNEW and ADJOIN** (2026-12-05, version 0.0.104). ADJOIN puts a
  thing into a list that has not got it, and PUSHNEW does so with the
  list in a place (issue #291). Both take `:test` and `:key`; the key
  is asked of the new thing too, as the standard says.

- **A vector that grows** (2026-12-05, version 0.0.105). MAKE-ARRAY
  takes `:fill-pointer` and `:adjustable` (issue #292). A vector with a
  fill pointer is as long as that says, for LENGTH, the printer and
  every function on sequences, and has the places behind it for AREF.
  VECTOR-PUSH puts an element at the fill pointer and moves it on, or
  gives NIL when the vector is full; VECTOR-PUSH-EXTEND gives the
  vector twice the places first; VECTOR-POP takes the last element
  off; FILL-POINTER reads it and its SETF sets it; ADJUST-ARRAY gives a
  vector another count of places; ARRAY-HAS-FILL-POINTER-P and
  ADJUSTABLE-ARRAY-P say which kind a vector is. MAKE-ARRAY also takes
  a list of one dimension, `(make-array '(3))`, which Julio's #338
  stopped at.
  Such a vector is a structure of its fill pointer and a simple vector
  behind it, which C knows where it reads a vector (DESIGN.md). It is
  a VECTOR and no SIMPLE-VECTOR to TYPEP; SVREF reads one all the same,
  where SBCL refuses.
  What was left: `:initial-contents`, `:element-type`, a string with a
  fill pointer, and arrays of more than one dimension (#424).

- **The keywords of REDUCE** (2026-12-05, version 0.0.106). `:key`,
  `:from-end`, `:start` and `:end`, beside `:initial-value` (issue
  #293). With none of the four REDUCE runs the loop that it ran; with
  one it reads the part by its places. From the end the function gets
  the element first and what it has so far second, as the standard
  says. A part that a sequence has not got is an error, in a list too,
  where SBCL walks the list as far as it goes.

- **The file that is being loaded** (2026-12-05, version 0.0.107).
  `*LOAD-PATHNAME*` and `*LOAD-TRUENAME*` hold the name that LOAD was
  given and the name under which the file was found, while the file
  loads, and NIL otherwise; MERGE-PATHNAMES fills in what a name has
  not got from another, the volume, the directory and what follows the
  last point; NAMESTRING and TRUENAME are there, and
  `*DEFAULT-PATHNAME-DEFAULTS*`, which is empty (issue #295). So
  `(merge-pathnames "names.txt" *load-truename*)` in a file names the
  file that lies beside it. Every one of them is a string where Common
  Lisp has a pathname: a file's name on ClaraOS is a string, and
  stays one (DESIGN.md).
  What was left: pathnames, and the functions that take a name apart
  (#423), which 0.0.177 has.

- **Numbers with a fraction, written by a pattern** (2026-12-05,
  version 0.0.108). FORMAT has `~F`, `~E`, `~G` and `~$` (issue #200,
  which waited for floats): a float with so many digits after the
  point, with a power of ten, as whichever of the two fits, and as
  money, each with its parameters, the width of a field, the digits,
  the scale, what fills a field that is too narrow and what pads one,
  and `@` for a sign. An integer is written as the single float it
  makes, `(format nil "~,2F" 1)` is `1.00`, and what is no number as
  `~A` writes it.
  They write what SBCL writes, to the character: the digits come from
  the printer's routine in kernel/lisp/float.c, which stops at a place
  and rounds there as SBCL's does (CLARA:FLOAT-TO-DIGITS, a new name of
  the package CLARA), and lisp/format.lisp makes the text of them as
  SBCL's FORMAT does (DESIGN.md has why it is SBCL's reading and no
  other).
  How the eleven were checked.
  SBCL was the second opinion throughout. The program that answers
  forms (`make build/ansi/clara`) and SBCL were given the same forms,
  and where the two differed the form went into an issue or the
  difference into DESIGN.md. 199 of those forms are a file now,
  tools/language.txt, with what ClaraOS answers beside each: the host
  tests read every form of it under SBCL, once as SBCL has the
  language and once with the LOOP of lisp/loop.lisp in SBCL's place,
  and hold both answers against the file; a machine is asked the same
  forms after tools/format.txt, in the boot `aarch64-format`, which has
  five minutes for them. MAP, MAP-INTO and REDUCE with its keywords
  joined the calls that chance writes for the functions on sequences.
  The digits of a float at a place were held against SBCL's for 2,100
  floats, the smallest and the largest among them, and 2,500 FORMATs
  with `~F`, `~E`, `~G` and `~$` that chance wrote against SBCL's
  FORMAT, and the host tests go on writing them. The evaluator's texts
  are 20 more, 652 for 632, and tools/session.txt makes a table and a
  vector that grows, saves the world, and reads them in the world that
  came back; a file there is loaded under a name in capitals and says
  both of its names.
  61 mistakes were planted, one at a time, in the routine of the
  digits, the tables in C, lisp/format.lisp, lisp/loop.lisp and the new
  functions of lisp/boot.lisp. The forms let 8 pass at first, and nine
  forms were written for those: the files' forms notice 60 now, and
  the last, `*LOAD-TRUENAME*` as the name that was given, is noticed by
  the session's file in capitals.
  Two tests that were there changed. tools/network.txt held the length
  of this version's name, "after 13 b", and 0.0.108 is a character
  longer than every version before it: the text is held as far as the
  number now. tools/resumed.txt asked for the error of `~,2F`, which
  is no error any more.
  What it costs.
  The world before a file of it is loaded is a quarter larger, 506 KiB
  of heap for 404, since lisp/boot.lisp is 106 KB for 81, and that is
  paid where a machine is emulated: 500 collections take 2,100 to 2,120
  ms for 1,920 to 1,930, and the boot that collects at every safe
  point, emulated, four at once, 354 and 359 s for 313 and 313, with
  twenty texts more to go through (66,774 collections under the
  sanitizers for 63,698). The collector's two loops lie where their
  alignment puts them, each within a page, so it is the heap and not
  the layout. The kernel is 23 KB larger on AArch64 and 27 KB on
  x86_64, and lisp/loop.lisp is 18 KB that a world loads. The host
  tests take 88 s as they did, with 82,587 checks for 82,073.
  `make test` on the Mac took 736 s where main's took
  727 the same hour, every boot within a second of main's but the
  boot that collects, 44 s for 40. A copy of Julio's machine's disk
  and of his work disk took the build as its system and answered a
  LOOP, a table, a vector that grows and `~,2F`.
  The ANSI test suite: 4,960 of its 21,953 tests pass, where 3,266
  did, and none that passed has stopped. The 1,694 are most of all
  the suite's own tests of LOOP (iteration, 593 for 63) and what it
  wrote with a LOOP and could not be read before (symbols, 463 for 49;
  sequences, 774 for 539), then hash tables (82 of 167, for none),
  structures (84 for 22), numbers (309 for 236), pathnames (49 for 1)
  and the printer (33 for 2).
  One thing came of the runners: their SBCL, 2.6.0, writes `~E` and
  `~G` otherwise than 2.6.10, which lisp/format.lisp follows
  ("529.9999999999999d-16" for "530.0d-16"), and 141 of the FORMATs
  that chance wrote failed there. The host tests ask the SBCL that
  runs them how it writes five floats: where it writes them as 2.6.10
  does, the four directives are held against its FORMAT, and where it
  does not, against the answers of tools/format.txt alone, with a line
  that says so.
  What it left is in the issues: #420, the type of a slot of a
  structure; #421, structures that are lists or vectors; #422, the
  symbols of a package in a LOOP (there since 0.0.192); #423, pathnames; #424, what
  MAKE-ARRAY does not take; #425, what a hash table does not say (its size is there
  since 0.0.196). The
  two forms of Julio's #338 that were refused are answered now, and
  the issue is his to close.

- **A list joined to itself** (2026-12-05, version 0.0.109). `(nconc x
  x)` never came back (issue #396): NCONC looked for the last cons of
  its last argument too, and by then that list led round to its own
  start. Its last argument is not walked now, and may be anything. An
  empty list after a list that ends in something else takes that end
  off, `(nconc (list* 1 2 3) nil)` is `(1 2)`, which is the standard's
  account of NCONC and SBCL's answer; it was `(1 2 . 3)`. The ANSI
  suite makes its circular lists that way, in a file that every chapter
  loads, so each of the 24 processes of `make ansi` waited ten seconds
  there.

- **A count is an integer** (2026-12-05, version 0.0.110). `(dotimes
  (i 2.5) ...)` went round three times, `(nth 1.0 list)` was the second
  element and `(nthcdr 1.5 list)` two steps along, since a float is a
  number that `<` takes (issue #410, from 0.0.94). The issue named a
  check or leaving it, and this is the check. DOTIMES hands a count
  that is not written out as an integer through %TIMES when the loop
  begins, a function in C, and says "DOTIMES counts up to an integer,
  and 2.5 is not one". NTH, NTHCDR, `(setf (nth ...))` and NTH-VALUE
  take an integer that is not negative and say so under their own
  names; a number below zero was no step at all, so `(nth -1 list)`
  was the first element, where SBCL refuses. Each refusal is a
  TYPE-ERROR with the count for its datum, as SBCL's is. SUBSEQ of a
  list refuses a start or an end that is no integer, and a start below
  zero. Nothing else of lisp/boot.lisp counts up to a number that it
  was handed, and the other functions on sequences refused a float for
  a place already. DESIGN.md has what was decided, and why the look of
  DOTIMES is in C.

- **A name that could be a number** (2026-12-05, version 0.0.111).
  `'|1E|` was written `1E`, which another Common Lisp may read as a
  number or refuse (issue #411). The printer asks the standard's rule
  for a potential number now (2.3.1.1 of the HyperSpec;
  `lisp_potential_number`, kernel/lisp/read.c), so `|1E|`, `|1/|`,
  `|+.E2|`, `|1/2/3|`, `|1_000|` and `|^2|` have their bars, as in
  SBCL, and `1+`, `1-`, `E1`, `/5` and `1EX` have none.
  How the three were checked.
  SBCL was asked the same forms as the program that answers forms
  (`make build/ansi/clara`): 110 of NCONC and of a float, a number
  below zero and other things where a count is wanted, of which seven
  differ: three ask for what is not there, MAKE-LIST, ELT and a count
  for LAST; two are parts of a list that #330 has; `(nthcdr 0 'a)` is
  A here, where no step looks at nothing, and an error there; and a
  float for a parameter of FORMAT is refused here and taken there.
  Then 45 of a float or a number below zero for a place in a
  sequence, of which one differs, the third argument of
  VECTOR-PUSH-EXTEND, which is not looked at here; and names. Every
  name of up to four characters out of `0 1 + - . / ^ _ E X *`, 16,104
  of them, is written by both alike. With `#` for a twelfth character
  4,631 of 22,620 differ, each with a `#` after its first character,
  where SBCL writes bars; and of 48,000 longer names that chance wrote
  45 differ, where SBCL writes bars around a name with two letters
  side by side before its first digit, which is no potential number
  (#427).
  tools/language.txt has 26 forms more, 225 for 199, which the host
  tests read under SBCL and a machine answers in the boot
  `aarch64-format`; the evaluator's texts are three more, 655 for 652,
  and the printer's eleven, with two that held `1E` and `1/` without
  bars; the manual says the three in its sessions, which a machine is
  asked. 28 mistakes were planted, one at a time, in the new C and
  Lisp: the printer's texts stop the kernel at twelve, the forms of
  tools/language.txt answer otherwise at eleven, three never come back,
  and with two no world starts, since the compiler does not load.
  What it costs.
  A loop whose count is not written out as an integer has two
  instructions more where it begins, 21 for 19 in `(dotimes (i n)
  (list i))`, and none more in a round; `(dotimes (i 8) ...)` is the
  same 19. The boot that collects at every safe point, emulated, four
  at once: 513 and 515 s for main's 511 and 511, with three texts more
  (67,132 collections under the sanitizers for 66,727). A function in
  Lisp in the place of %TIMES, and the look written out into the loop,
  were measured the same way first and took 2% each. 500 collections
  take 2,150 to 2,160 ms for 2,130, with a heap of 509 KiB for 506
  before a file is loaded, and the collector's two loops lie where
  they lay. The kernel is 2.5 KB larger on AArch64 and 3.5 KB on
  x86_64. The host tests take 90 s as they did, with 82,614 checks for
  82,587, and 82,606 under the runners' SBCL in CI's container.
  `make test` on the Mac took 751 s where main's took 748 the same
  hour, every boot within a second of main's.
  The ANSI test suite: a run takes 45 and 35 seconds on a runner
  where it took 98, and the form that makes the suite's circular lists
  is no longer among those that did not go well. No test passes that did
  not: NCONC.5, the suite's own test of #396, ends with a condition
  where it ran out of time, since it asks with LIST-LENGTH (#428, there since 0.0.198). The
  count is 4,960 of 21,953, as it was, when SUBTRACT.4 gets through
  its ten seconds, which it has done in three runs of five on a
  runner, with this change and without: it did not in the first run
  here, and the job failed by it (#430), and it did in the second.
  The sanitizers: the first session of the aarch64 machine, with the
  kernel that checks itself, failed in the first two runs here, each
  time at another line of the window manager's part, and passed when
  the job was run again. The one is #386, the size of a window read
  before its place, which no runner had met. The other is new, #431:
  a button that comes up on QEMU's tablet while its mouse moves can
  reach the window manager as a press that nobody made, and that
  press opened the launcher's list, which the click on a window's
  title in the bar then closed. Neither is in what this changes. With
  a wait planted where each gives way, the session fails with the
  runs' own lines three times of three, and without the waits 73
  boots of it passed on the Mac, emulated, half with main's kernel and
  half with this one, in the Mac's build and in the runners'. Whether
  a runner meets the two more often with this kernel than with main's
  was not found out: some fifty runs before this had met neither.
  What it left is in the issues: #427, the names that SBCL writes
  between bars and the standard's rule does not; #428, LIST-LENGTH (there since 0.0.198),
  with which a program asks whether a list leads back into itself, is
  not there; #430, the test of the suite that takes all of its ten
  seconds; #431, the press that nobody made; a line on #386, which a
  runner met; and a line on #205, since the letters of the rule are
  ASCII's.

- **Handlers that are called, and restarts** (2026-12-06, version
  0.0.112). HANDLER-BIND, RESTART-CASE, RESTART-BIND,
  WITH-SIMPLE-RESTART, WITH-CONDITION-RESTARTS, INVOKE-RESTART and
  INVOKE-RESTART-INTERACTIVELY, FIND-RESTART, COMPUTE-RESTARTS,
  RESTART-NAME, the five functions ABORT, CONTINUE, MUFFLE-WARNING,
  USE-VALUE and STORE-VALUE, CERROR, ASSERT, BREAK, INVOKE-DEBUGGER and
  `*DEBUGGER-HOOK*` are there (issue #397; ASSERT was #399, and the new
  value of CHECK-TYPE #305). A function that HANDLER-BIND bound is
  called where the condition was signalled, before anything is left,
  for an error of the substrate's as for one of ERROR's, and takes the
  condition by leaving. WARN offers MUFFLE-WARNING, CERROR and ASSERT
  offer CONTINUE, and CHECK-TYPE offers STORE-VALUE, which stores the
  value and looks at the place again. There is no debugger yet (#354):
  INVOKE-DEBUGGER calls the function in `*DEBUGGER-HOOK*`, and then
  says the condition and takes the restart ABORT, which a listener
  offers around every form. So BREAK says "break: " and what it was
  told and gives the form up, and `(abort)` gives it up without a word.
  DESIGN.md has what was decided: the two kinds of handler in one
  order, why an error that C signals reaches a function a little
  later, and what stands in a debugger's place.

- **What follows a `#`** (2026-12-06, version 0.0.113). The reader takes
  a number after the `#`, and reads `#.`, `#nR`, `#n=` and `#n#`, `#S`,
  `#n(` and `#1A` (issue #398). `#.form` is the value of the form,
  evaluated once the text of the form around it is all there, and
  refused while `*READ-EVAL*` is NIL, a new variable. `#3r201` is an
  integer in a base from 2 to 36. `#1=` names an object and `#1#` is
  that object again, inside itself too. `#S(point :x 3 :y 4)` is a
  structure, made by the constructor that DEFSTRUCT gave its type.
  `#5(1 2)` is a vector of five, and `#1A(1 2)` a vector. What needs a
  kind of object that is not there is refused by its name, `#*`, `#C`,
  `#P` and `#2A`, and all of it is read past where `#+` or `#-` leaves
  it out. A listener says an error that came up while it read, a form
  after `#.` that failed, and drops the text, as it does with a text
  that cannot be read.
  How the two were checked.
  SBCL was the second opinion. The program that answers forms (`make
  build/ansi/clara`) and SBCL were given the same forms, 393 of them,
  and ClaraOS alone 38 more that end SBCL's run or are this system's
  own: BREAK, INVOKE-DEBUGGER, `(abort)` and `(continue)` with nothing
  around them, and what is in a package of ClaraOS's. 59 of the 393
  answers differ, and each is of one of these kinds. What a condition or
  a restart says is in this system's words; SBCL has restarts of its own
  in every list of them, and writes a restart, a function, a backquote,
  the type of a vector and its features otherwise. On purpose, with the
  reason in DESIGN.md: WARN writes on standard output, `#.(values)` is
  NIL, a form after `#.` in a text that stops short is not evaluated,
  `(invoke-restart 5)` is a CONTROL-ERROR, and a `#n#` inside a `#.` for
  an object that is not all read yet is refused. In an issue: `#*`
  (#433), `#C` (#437), `#P` (#423), `#2A` (#424), a clause of
  HANDLER-CASE for a type put together of several (#436), a list that
  leads into itself and is printed (#439, done in 0.0.229), the second value of
  READ-FROM-STRING, which is older than this (#441), and CAADR and CDDR
  as a place, which two of the forms used (#339).
  tools/language.txt has 62 forms more, 287 for 225, which the host
  tests read under SBCL and a machine answers in the boot
  `aarch64-format`; tools/objects.txt has four of the STORE-VALUE of
  CHECK-TYPE, which both object systems answer under SBCL; and the host
  tests ask the question that the restart asks when somebody chooses it,
  and hold a listener to what it says of `(abort)`, of an error in a
  form after `#.` and of a function in `*DEBUGGER-HOOK*`. No form of
  those files may come to SBCL's debugger, which ends the run, so BREAK,
  `(abort)` with nothing around it and the functions in
  `*DEBUGGER-HOOK*` are in tools/session.txt, which every machine is
  asked at its first prompt, and ASSERT with places is in the
  evaluator's texts. Those are 11 more, 666 for 655, and the reader's
  are four more that it reads and prints back, 156 for 152, and 30 more
  that it refuses, 107 for 77. The manual has two sections more, "Going
  on after an error" and "What a `#` begins", whose sessions a machine
  is asked.
  97 mistakes were planted, one at a time, in the new C and Lisp, each
  held against the forms of the transcripts and the self-tests under the
  sanitizers. The tests let 29 pass at first, most of them in what a
  restart is for: the innermost of two with one name, a restart that
  belongs to another condition, one that is no longer in force, and what
  ABORT, CONTINUE and INVOKE-DEBUGGER do when there is nothing to take.
  17 forms were written for tools/language.txt and two texts for the
  evaluator, four texts were made longer, and the reader refuses two
  more. All 97 are noticed now: a form of the transcripts answers
  otherwise for 58, the evaluator's texts alone for 13, the reader's
  texts stop the kernel at 15, five never come back, five are a fault or
  freed memory that the sanitizers' build says, and the host tests'
  question notices the last.
  Three things were found on the way. `eval_car` has a frame for every
  form inside a form, and with the test for the new exit written into it
  a function called itself 3108 deep where main's goes 3456: what it
  does after something went wrong is in functions of their own now, and
  the depth is 3454 for 3456 on AArch64 and 2702 for 2704 on x86_64. The
  reader kept the package that it reads in, while a feature is read in
  KEYWORD, in a variable in C, where a form after `#.` in the feature
  could do away with it and the collector take it: the reader holds it
  now, and a text has such a form. And the collector's self-test stopped
  the kernel with the reader's new texts, "the heap grew from 3734752 to
  3734800 bytes", which was the test's own assumption and no leak
  (DESIGN.md): it fills the free blocks that the reader's self-test left
  before it counts.
  What it costs.
  Compiled code costs what it did. At a first prompt, 200,000 rounds of
  each: an ERROR that a HANDLER-CASE takes, 60 ms for main's 70, and an
  error of CAR's 50 for 50. A HANDLER-BIND that is entered and left with
  nothing signalled takes 30 ms for the 200,000, 0.15 µs each, and a
  RESTART-CASE that nobody invokes the same; an ERROR that a function of
  HANDLER-BIND's takes by a THROW takes 90 ms, an error of CAR's that
  goes the same way 100, a restart that is invoked 70, and a WARN that
  is muffled 280 ms.
  The evaluator pays where it walks a form, since it looks for a
  condition from C where it leaves a call or a special operator: 40
  million rounds of a loop that it walks take 3.9 s for main's 3.5 in
  the host's program, a tenth more, and 3.55 s without the two looks. A
  machine walks boot.lisp, the texts of its self-test and the compiler
  until that has compiled itself and boot.lisp, which takes 160 to 170
  ms for main's 150, with boot.lisp 326 lines longer.
  The boot that collects at every safe point, emulated, four at once:
  541 and 543 s for main's 510 and 512, with 11 texts more for the
  evaluator, 11 for the compiler and 34 for the reader. The 31 s are in
  what such a boot evaluates once more before its first prompt with a
  collection at every safe point, boot.lisp and the evaluator's texts:
  76,724 collections for 69,102, each over a heap of 576 KiB for 509.
  What the session asks after that takes 351 s in both. 500 collections
  take 2,130 and 2,220 ms for 2,120 and 2,080, with that heap of 576 KiB
  for 509 before a file is loaded: boot.lisp has 294 functions and
  macros for 260.
  The kernel is 25 KB larger on each architecture, 708,608 bytes for
  683,008 on AArch64. The host tests have 82,750 checks for 82,614, and
  82,742 under the runners' SBCL in CI's container, where they take 92
  s. `make test` on the Mac took 765 s where main's took 753 the same
  hour: the x86_64 boot, which is emulated, 75 s for 72, the boot that
  collects at every safe point 49 for 46, the upgrade 37 for 35, and
  every other boot within a second of main's.
  The ANSI test suite, in the run on the pull request: 6,062 of 21,953
  tests pass, 27.6%, where 4,960 did. 1,102 pass that did not, and none
  no longer does. Structures have 643 for 84 and conditions 509 for 47,
  symbols 26 more, streams 11, hash tables 8, and nine other chapters
  two to seven. HANDLER-BIND stood in the way of 2,505 tests and a `#`
  that the reader did not know of 1,536. What stands there now is
  WITH-STANDARD-IO-SYNTAX with 1,847 (#395, there since 0.0.125), `#*`
  with 911 (#433), FORMATTER with 757 (#204, there since 0.0.126),
  COPY-SEQ with 681 (#332) and two keywords
  of MAKE-ARRAY with 580 and 451 (#424). A run takes 29 s on a runner
  where main's took 32.
  Two jobs failed in the first run on the pull request, neither by a
  fault in what this changes. The suite's first run was on a runner
  where every slow test took about twice its time, 49 s in all, and
  SUBTRACT.4 ran out of its ten seconds (#430): run again, it took 5.9
  s and the job passed. The job `aarch64-stress` failed twice. First
  the first session of its machine answered NEVER to `(pointer-at 0 0
  0)`, the first of the three steps that let a button go and move the
  pointer at once. Its log showed no more. What fits is the mouse's
  thread writing the place with the button that it had read as down,
  after the tablet's thread had said that it came up (#431), which
  leaves the pointer with a button down that nobody holds until the
  next move, twenty seconds too long for the step. Run again, that
  session passed, and the boot that collects at every safe point was
  stopped at its 900 s with two forms of its session to go, on a
  runner of the slow kind: the compiler compiled itself there in 4,130
  ms, where it takes 2,110 on the kind that main's last run met. On
  such a runner that boot had taken 887 s the day before with the
  system as it was (run 47567012562 of #429), and this adds 6% to it.
  In the two runs after, on commits that changed these documents
  alone, a runner of that kind (4,050 ms both times) let it through in
  889 s once and stopped it once more, a form further on. The limit is
  Julio's, and issue #359 has these figures, where that pass spends
  its collections, and the ways.
  Those two runs had a failure of their own, one each, in the
  sanitizers' aarch64 jobs: the second boot answered
  `(T T T NIL NEVER)` where tools/resumed.txt looks at the rows of the
  window after a question. The step before typed `(loop)` in the
  window and sent Ctrl-C at the same moment, and the Ctrl-C reached
  the window when its thread had taken the Enter and not yet begun the
  form. The line is given up without a word then, where a loop that is
  stopped leaves "error: interrupted from the keyboard", so every row
  after it stood one higher than the step looks for. The step is M12's
  and the look at the rows #394's, and 31 boots of the sanitized
  kernel had passed it on the runners since: with this change, four of
  six.
  What the change moved is a collection. The collector runs when as
  much has been made again as was in use, so where it falls in a
  session is an accident of the build, and with this one it falls
  where the window's thread takes that Enter. On the Mac, with QEMU's
  clock tied to the instructions that the machine runs (`-icount`), 16
  ns for each, main's kernel passed the step five times of five and
  this one failed five of five. A look at where the processor is,
  asked of QEMU again and again through such a boot, finds the
  collector at work between the Enter and the end of the step with
  this kernel, and after the loop was stopped with main's; and this
  kernel passes once a collection is forced in a step before. A
  collection takes 10 ms there, emulated on the Mac, which the runners
  are slower than, and QEMU puts 30 between the Enter and the C of the
  Ctrl-C.
  So the three sessions wait now. The window is given `(busy)`, which
  signals the event that its step waits for and loops then, and the
  Ctrl-C goes in a step of its own after that. The sanitized kernel
  passes so at each speed of that clock at which the old step failed.
  What is left of #444 is the window: whether it should say something
  for a line that it gives up after its Enter.
  Counting them text by text showed one thing more, which is older
  than this: after the text that breaks a loop from the keyboard that
  pass no longer collects at every safe point, for seven texts in most
  boots and for all that follow in one of four (#443). The texts that
  came with these two pieces stand before it.
  What it left is in the issues: #433, bit vectors and `#*`; #437,
  complex numbers and `#C`; #434, a stack or a heap that is full is not
  shown to a function of HANDLER-BIND's; #435, CCASE, CTYPECASE and
  `*BREAK-ON-SIGNALS*`; #436, a clause of HANDLER-CASE for a type put
  together of several; #438, `&ENVIRONMENT` and MACROEXPAND with an
  environment, for want of which RESTART-CASE does not see a macro of
  MACROLET's; #439, `*PRINT-CIRCLE*`; #440, the two texts in which a
  form after `#.` is evaluated more than once; #441, the second value of
  READ-FROM-STRING, which is older than this; #443, the boot that
  collects at every safe point and no longer does after a break from
  the keyboard, which is older too; #444, a window that gives a line
  up without a word when a Ctrl-C comes after its Enter and before its
  form, which no session asks of it any more; and lines on #424
  (`#nA`), #423
  (`#P`), #354 (where a debugger goes), #339 (CAADR, and CDDR as a
  place), #359 (the stress boot's 900 s) and #431 (the pointer's race).

- **A read that is stopped** (2026-12-06, version 0.0.114). A thread
  that is stopped while it waits for a disk, by `clara:destroy-thread`,
  by `clara:interrupt-thread` or by Ctrl-C at its prompt, is stopped
  when the disk has answered (issue #174). Until now it left its
  request with the device, and the next request took that answer for
  its own: the first read after it came back as if it had gone well,
  with sectors that the device had not written yet, every read after
  that was refused with "its answer is 255" until the machine was
  started again, and the device wrote into page frames that had been
  given back. `ask` in lisp/disk.lisp makes a request and waits for its
  answer in the cleanup of an UNWIND-PROTECT, where a thread is neither
  stopped nor interrupted, as a disk of USB is waited for; DESIGN.md
  has why that way of the issue's four.
  How it was checked. tools/session.txt has a step that every machine
  is asked at its first prompt: a thread reads a directory in a loop,
  the listener waits until the disk's queue has a request that is not
  answered, stops the thread, and does it again with an interrupt; then
  it reads the directory itself. Both first sessions answer it,
  AArch64 and x86_64. Main's kernel does not: with the stop alone the
  listener's read gives an empty list and the next one is refused, and
  the whole step ends that kernel with an exception in the listener's
  thread, a read of address 16, twice at the same place. The host tests
  cannot show it, since SBCL may cut a cleanup short; they pass as they
  were.
  What it costs: a stop waits for one request, under a millisecond with
  a disk that answers and `clara.disk:*patience*` with one that does
  not. The boot that collects at every safe point, emulated, four at
  once: 427 and 428 s for main's 427 and 428.
  Left as it is: the sound card asks its device in the same way
  (`request` in lisp/sound.lisp), which was read and not tried.

- **A field of any width** (2026-12-06, version 0.0.115). `kprintf`
  pads a number to the width that its format says without writing past
  anything (issue #243): `put_num` in kernel/console.c had 24
  characters for the digits and for what fills the field, so a width
  above 23 wrote on the stack, which nothing in the kernel asked for.
  What fills the field goes to the console a character at a time now,
  and the buffer holds the digits alone.
  How it was checked. The program of `make sanitize` has a self-test of
  the console, `console_selftest` in tools/host/machine.c: eighteen
  fields, each held to the characters that it has to print, with and
  without a sign, filled with zeroes and with spaces, 72 characters
  wide at the most. With main's `put_num` the sanitizer stops it at the
  first field of 24, "index 24 out of bounds for type 'char[24]'".
  500 collections, emulated, take 2,170 and 2,190 ms for main's 2,160
  and 2,160, and `lisp_collect` and `look_into_the_waiting` begin on a
  page of their own in both kernels. The AArch64 kernel is 4,096 bytes
  smaller, 704,512 for 708,608, and the x86_64 one as long as it was.

- **A press that nobody made** (2026-12-06, version 0.0.116). The
  buttons of the pointer are read where they are written, with the
  pointer's lock held, and the window manager hears the pointer's
  changes in the order in which they happened (issue #431, the second
  of its five ways, Julio's choice): `move-pointer` in lisp/input.lisp
  puts each change into a list in that step, and `tell-pointer`, in the
  thread that finds nobody telling, tells them until the list is
  empty. Before, a mouse that moved while the tablet let a button go
  could read the button down, and write and tell it after the tablet
  had said that it came up. A first session of CI failed by that four
  times in two days, in each of the three steps that let a button go
  and move at once, the last time on main after the merge of #445.
  How it was checked. A host test has the tablet press and let go a
  thousand times while the mouse moves four thousand, and holds what
  the function heard against it: a thousand presses, the place never
  further left than before, and the last thing heard is where the
  pointer is. With main's lisp/input.lisp it hears 998 presses. And the
  issue's two waits, planted in the two threads, 20 ms before the
  tablet takes a button's release in and 60 ms before the mouse moves
  the pointer: this piece's first AArch64 session passes, three times
  of three. Main's, with the 60 ms between its reading of the buttons
  and its move, does not get past the session's first step of the
  pointer, twice of two: the mouse writes back "no button" after the
  tablet's press, and the step waits for a button without end.
  DESIGN.md has the ways that were not taken.

- **A thread that is interrupted goes on collecting** (2026-12-06,
  version 0.0.117). The boot that collects at every safe point does so
  to the end of its self-test (issue #443): `attend` in
  kernel/lisp/eval.c sets the word that a safe point looks at again
  when it returns for a break from the keyboard or for a thread that
  is told to stop, while every safe point is to collect or the
  compiler's self-test watches. Before, the pass no longer collected
  after its text that breaks a loop from the keyboard, for seven texts
  in most boots and for all that followed in some, and such a boot was
  shorter by what it was spared.
  How it was checked. The kernel's own line of that boot: the texts of
  the self-test took 73,073 and 73,074 collections where main's kernel
  took 72,682 and 72,689 in the same four boots, emulated on the Mac
  and four at once, and the issue has the seven texts one by one. The
  boot took 492 and 494 s for main's 494 and 496: what it does more is
  under 1%, and less than what one boot differs from the next. 500
  collections, emulated, take 2,180 ms for main's 2,160, and `attend`,
  `lisp_collect` and `look_into_the_waiting` begin where they began in
  main's kernel.

- **Twenty-five minutes for the boot that collects, twenty seconds for
  a form of the ANSI suite** (2026-12-06, issues #359 and #430; the
  system is as it was). Two limits that a slow runner met with nothing
  wrong in the change, both Julio's choices of the issues' ways. The
  boot that collects at every safe point has `TIMEOUT=1500` in its line
  of the Makefile, for 900: it took 886 to 889 s on a slow runner, was
  stopped twice on 2026-12-06, and the piece above takes away the luck
  of the boots that were spared collections. Its job has forty-five
  minutes. The kernel that checks itself keeps what it had, 900 three
  times over (`PATIENCE`), 2,700 s: with 1,500 that boot would have had
  more than its job's hour, and one that stands still would have ended
  as `cancel` with nothing said. A form of the ANSI suite has twenty
  seconds, for ten (`*limit*` in tools/ansi/rt.lisp): SUBTRACT.4 takes
  seven to twelve on a runner and failed the job every other run.
  What CI said of the first commit, where the boot's line still had
  1,500 for both kernels: all twelve checks passed at once. The boot
  that collects met a slow runner, 4,110 ms for the compiler to
  compile itself, and took 891 s, with 73,063 collections for the
  texts; on such runners it took 886 to 894 s before and was stopped
  twice. With the kernel that checks itself it took 1,778 s on a runner
  of 6,350 ms, for 1,763 to 1,770 s on such runners before. The ANSI
  suite counts 6,062 of 21,953 as on main, none gained and none lost,
  SUBTRACT.4 took 12.3 s, and the run 61 s for main's 36: the one form
  that runs out of time, FORMAT.F.38, has ten seconds more.
  Not built: a cheaper boot (the function that fills the stack left
  out of that pass, 3%), and a test that ran out of time asked again
  alone.

- **A window's size and its place are read with the lock** (2026-12-06,
  version 0.0.118). `clara.windows:window-size` and
  `clara.windows:window-position` take the window manager's lock (issue
  #386, the second of its three ways, Julio's choice). `new-surface`
  gives a window its size and, some forms later, its place, with that
  lock held, and the two functions read without it: a thread that was
  given the processor in between saw a window of the new size where
  the old one lay. The first session of a boot, which waits for the
  size of the window that it maximized and then asks for its place,
  answered `(MAXIMIZED OK (60 300) OK)` by that three times in six
  days, once on each of the three machines, the last time on the Mac's
  x86_64 on 2026-12-06. The session is as it was.
  How it was checked. A host test holds the lock and has another
  thread ask for the size, and one more for the place: neither is
  answered within 20 ms, and both are once the lock is free. With the
  lock taken out of either function the test says which of the two
  answered early. And the issue's wait, 120 ms planted in `new-surface`
  between the size and the place: this piece's first AArch64 session
  passes three times of three, and main's with the same wait fails
  three times of three, each time with the line above.
  The boot that collects at every safe point took 465 and 465 s for
  main's 468 and 470, emulated on the Mac and four at once, with 73,075
  and 73,071 collections for the texts for main's 73,075 and 73,068.
  500 collections, emulated, take 2,150 and 2,140 ms, as main's do, the
  two kernels are as long as main's, and `attend`, `lisp_collect` and
  `look_into_the_waiting` begin where they began in main's kernel.
  DESIGN.md has the ways that were not taken.

- **Sara, a small language model** (2026-12-06, version 0.0.119). The
  fifth application that is a file, lisp/sara.lisp, in the launcher's
  list after Settings (issue #313): a window in which a language model
  of the smallest kind learns names, a character at a time, and makes
  up names of its own as it goes. It is Andrej Karpathy's microGPT as
  the chapter "Building a MicroGPT in Common Lisp" of Mark Watson's
  *Loving Common Lisp* has it: one layer, four heads, 4192 numbers,
  Adam's rule, a thousand names to a lesson. The code is written for
  this system. The names are the 32,033 of Karpathy's makemore,
  lisp/names.txt, 223 KiB more in every system, under the MIT license
  in lisp/LICENSE.names. The window says how many names the model has
  learned from, how wrong it was about the last one and of late, and
  what it makes up after every hundredth; Space has it wait, Enter has
  it make up names now, Ctrl-Q closes. At a prompt the model is
  `clara.sara:read-names`, `make-model`, `learn` and `make-up`. A
  lesson takes 17.8 s on the Mac, 18 ms a name, and half a second to a
  second a name where the processor is emulated.
  How it was checked. Under SBCL the model is held against a second
  one of the tests' own, in plain numbers and the chapter's way, which
  has to be wrong about a name by the same; the slope of every number
  against what the loss does when the number moves; Adam's first step;
  a name that is learned in forty times; the window cell by cell, and
  its keys, also in the middle of a name; the application in its
  thread. 42 mistakes planted in lisp/sara.lisp one at a time are each
  found. The tests found one of the first draft's own: a guess that
  was sure and wrong gave the character that came a share of nothing,
  and the logarithm of that would have ended the lesson with an error;
  the loss is worked out another way now, which is a number whatever
  the guess.
  What the manual shows of Sara is typed at a kernel: a lesson that is
  launched and closed again with Ctrl-Q as soon as its window is there,
  and a model that learns from two names at a prompt. The first
  transcript left the lesson in its window, and the boot that types the
  manual took 83 s of its minute and a half on CI's slow runners, where
  it had taken 66 to 70 s, with a lesson of ten names and with one of
  two alike. The lesson's length was not what cost the time: the lesson
  learned in its thread beside the lines that were typed after it, the
  two shared the processor, and each collected with all the names
  alive. Typed in the manual's own session, emulated on the Mac, the
  chapter took 5.2 s that way and takes 2.3 s; the boot takes 31 s
  there for main's 29. A model keeps the names that it will come to
  and no others since then: with a lesson's window open, 200
  collections took 1,810 ms emulated while it kept all 32,033, and
  take 1,280 ms, for 870 without the window.
  That transcript also made the names and the model in a `defvar`
  each, which is written down in /home/defined.lisp and evaluated again
  by a machine that is started again: there Sara's file is not loaded
  yet, `clara.sara:` could not be read, and that form and everything
  after it in the file was passed over. No transcript asked for what
  came after it, so the boot passed. The model goes into its variable
  with `setq` now, the manual says why, and what the loader does after
  a form that it cannot read is issue #452.
  The boot that collects at every safe point took 454 and 455 s for
  main's 458 and 459, emulated on the Mac and four at once, with 73,072
  and 73,072 collections for the texts for main's 73,072 and 73,073.
  500 collections at a first prompt, emulated, took 2,170 to 2,260 ms
  in seven boots for main's 2,140 to 2,280 in seven, and 420 to 450 ms
  in eight for main's 420 to 430 where the Mac's processor runs the
  machine; the next 500 of a boot and 2,000 after them take as long on
  both. Every symbol of the two kernels lies where it lies in main's,
  `attend`, `lisp_collect` and `look_into_the_waiting` among them, the
  kernels are as long, and the heap in use at a first prompt is 3,710
  KiB in both. (The first five emulated boots of each had the branch's
  500 above main's, by two in a hundred, and issue #451 was opened for
  that; ten more boots of each put the two builds inside what one
  build's boots differ by, and the issue is closed.)
  DESIGN.md has what was chosen, and what else each choice could have
  been.

- **The debugger** (2026-12-07, version 0.0.120). A form that fails in a
  REPL window stops where it failed, in a debugger made after SBCL's
  (issue #354, the first of its two pieces): it says what happened and
  in which thread, lists the restarts in force with their numbers and
  names, and waits at the prompt `0] `. A number or a name invokes a
  restart, and a name can be shortened to any beginning that no other
  has; RESTART, ERROR, TOPLEVEL and TOP, HELP and `?` are the debugger's
  own words; anything else is a form, evaluated with what the form that
  failed had bound, and one that fails in its turn stops a level deeper,
  at `0[2] `. BREAK stops there and CONTINUE goes on from it, and the
  STORE-VALUE of CHECK-TYPE asks for its form. The console gives a form
  up with "error: " as it did, since what types at it may be a script,
  until `(setq clara.listener:*debugger* t)`: where the debugger is
  entered was Julio's choice. The debugger's lines are a listener's
  lines, so a REPL window edits them, colours their parentheses and
  keeps them in its history, and what is defined there is kept as text.
  INVOKE-DEBUGGER and BREAK come to it through `CLARA:PROVIDE-DEBUGGER`,
  after the function in `*DEBUGGER-HOOK*`. Ctrl-C and a stack or a heap
  that is full do not stop there, and a thread that is not at a prompt
  has no debugger.
  How it was checked. Under SBCL the debugger is given what is typed in
  a string and held to every line that it writes: the restarts' list
  with names of several lengths, a name that two restarts have, a
  restart without a name, one whose report fails and one named HELP;
  numbers, names, beginnings of names and ambiguous ones; forms over
  several lines, forms that fail three levels deep, and what is recorded
  of them; the function in `*DEBUGGER-HOOK*` first, and not for BREAK;
  Ctrl-C at its prompt and the end of input; and a REPL window that a
  failing form is typed into, cell by cell. At a kernel, the first
  session of every machine turns the console's debugger on and goes
  through it, and types `(car 7)` into the REPL window, where nothing
  had to be turned on. The manual has a chapter, typed at a kernel like
  the others.
  Not built: the calls that led to an error (BACKTRACE and the frames,
  the second piece of the issue, which is the next entry); a form
  that Ctrl-C stopped, which could stop in the debugger and go on
  (#453); and a debugger for a thread that is not at a prompt (#454).
  DESIGN.md has what was chosen, and what else each choice could have
  been.

- **The calls that led to an error** (2026-12-07, version 0.0.121). The
  debugger knows which function was called with what, the innermost
  call first (issue #354, the second of its two pieces, in the same
  pull request as Julio asked). The innermost stands under the
  restarts, `(TANK 3)`, and its number begins the prompt. BACKTRACE
  lists the calls, all or as many as it is told, DOWN and UP, FRAME and
  BOTTOM look at another and PRINT shows the one that is looked at;
  each has a short name, as in SBCL. `(clara:backtrace)` gives the list
  to a program.
  How. Behind the variables of every compiled call lies one word of the
  value stack that says where the call came from, so the calls of a
  thread are a chain, and `g_call` is its beginning (kernel/lisp/eval.h,
  vm.c). Code for the processor pushes the word where a function begins
  and keeps nothing else: every way from it into C that can come to
  call Lisp says whose call it is. A condition that comes up in a
  function in C is handed to the functions of HANDLER-BIND before the
  call is left, so the function that failed is still the innermost when
  the debugger looks. A function in C is no call on the list, and a
  function that the evaluator walks leaves none: a world that is loaded
  has no such function.
  What it costs. One word a call: a function that calls itself runs
  16,379 deep as code for an AArch64 processor where it ran 21,840,
  and as deep as before on x86-64 and in the machine in C, where
  another stack ends first. 5 KiB more of translated code in a boot, of
  449 and 536. A saved world of an older kernel is made anew (FORMAT 9).
  500 collections, emulated, took 2,251 ms where main's kernel took
  2,208, the mean of seven boots of each, which is no finding: main's
  own boots were anywhere from 2,140 to 2,340. The collector's two
  functions lie where they lay. The boot that collects at every safe
  point, emulated, two of each build at once, took 838 and 841 s where
  main's took 832 and 835: the two texts more are 712 of its 100,649
  collections.
  How it was checked. Two texts of the evaluator's ask at every boot
  what the calls are: each kind of parameter, a function in C that
  fails under a function that makes no record, arguments that are
  refused, and a thread of its own, in the machine and as code for the
  processor; with either of the two new calls of the handlers taken out
  of vm.c that boot panics. Under SBCL the calls are made up, with the
  debugger's own way in among them, and every command is held to its
  lines: the ends of the list, a number that is none, a level deeper
  and back, a short name before a restart of that beginning, a line
  that is cut, an argument that cannot be written. The first session of
  every machine lists the calls of a function that divides by zero, of
  a method and of a function without a name, and goes through them to
  both ends and past each, the listener's own outermost call at the
  far one; the REPL window shows the call under the restarts. The manual's chapter has a part on the
  calls, typed at a kernel.
  Not built: a call's own variables, by name and for a form that is
  typed there (#456); a call as it was made, without the defaults that
  it took (#457); returning from a call, starting it again and stepping
  (#458). DESIGN.md has what was chosen, and what else each choice
  could have been.

- **Where READ-FROM-STRING stops** (2026-12-08, version 0.0.122). The
  second value of READ-FROM-STRING is one further when a blank follows
  the form, as under SBCL, since READ takes that character along with
  the form (issue #441): `(read-from-string "abc def")` gives ABC and 4,
  where it gave 3. `:end` and `:preserve-whitespace` are taken, and
  with the second it stops at the end of the form, as it did. `:start`
  and `:end` count characters, and the reader sees no more of the
  string than what lies between them.
  How. The function in C behind it, `%READ-FROM-STRING`, takes the end,
  whether a blank is to be taken, and how the text is read, which the
  piece after this one is for. With the two arguments that it took it
  answers as it did: a world that an older kernel saved calls it so.
  One character is taken, and not all the blanks that there are.
  What reads a text form by form went on working as it was: the place
  where a form ends was looked for behind the blanks already
  (`form-end`, lisp/system.lisp), and Emma goes past blanks before each
  form.
  How it was checked. SBCL 2.6.10 and the program that answers forms
  (`make build/ansi/clara`) were given the same 85 forms: the answers
  are the same but for seven, which differ in how a condition is
  written or need WITH-INPUT-FROM-STRING (#390). The kernel's self-test
  asks where it stops at every boot, with a string of more bytes than
  characters among its texts and with each end out of bounds;
  tools/language.txt has two entries, which a machine answers and SBCL
  reads; and tools/resumed.txt says 8 where it said 7.
- **A form after `#.` is evaluated once** (2026-12-08, version 0.0.123).
  Two texts had it evaluated again (issue #440). A definition that is
  typed at a prompt is kept as text, and the system read that text
  again, with what stands after a `#.` in it, whenever it looked for a
  definition: with `(defun stamp () '#.(incf *times*))` kept,
  `*times*` went up with every definition that was typed after it. And
  a `#+` whose own feature has a `#.` in it and does not hold, with the
  beginning of another form behind it on the line, had the feature's
  form evaluated once for each line that followed. Both are evaluated
  once now.
  How. For the second, the reader remembers. A listener holds a cons
  beside the text that is still to be read and reads with
  `CLARA:READ-TYPED`; the reader keeps there, in the order of the text,
  what each form after `#.` gave, each structure that a `#S` made, and
  whether the form after each `#+` or `#-` was there, and takes them
  from it when the text comes back longer (`again` and `keep`,
  kernel/lisp/read.c). The pass that evaluated nothing first cannot be
  made right for that text, since what a feature comes to is not known
  without evaluating; it stays for a reader that brings no cons,
  READ-FROM-STRING and LOAD, and decides a `#+` as READ does until it
  has passed a form that Lisp would run for. For the first, the system
  reads what it keeps with `CLARA:READ-AS-WRITTEN`, which gives the
  form of a `#.` in the place of its value and evaluates nothing. A new
  world that loads `/home/defined.lisp` evaluates each definition once,
  and a form after `#.` with it.
  What somebody sees besides. A form after `#.` at a prompt is
  evaluated when its line has been typed, as under SBCL, where it was
  when the whole form had been: what it did is done when the rest of
  the form is given up. A definition whose `#.` fails in a new world is
  one form that was passed over, and the forms after it are loaded,
  where the file ended there. And the listener's own call in a
  backtrace has the cons behind the text, `(NIL)`.
  How it was checked. The issue's texts are typed at a kernel in
  tools/language.txt, which SBCL reads too, and the manual's are typed
  at one. The kernel's self-test reads a text twice with a cons, with a
  `#.`, a `#S` and a feature that is worked out, and looks at what the
  cons holds after each read; it reads the same texts as they are
  written, and asks what the first pass evaluates. The host tests type
  the texts at a listener and at the debugger's prompt, with Ctrl-C and
  a text that cannot be read in between, and for the system they keep a
  definition with a `#.`, replace it, take it out and load it into a
  new world, counting what was evaluated.
- **A clause of HANDLER-CASE for several types** (2026-12-08, version
  0.0.124). `(handler-case (error "x") ((or type-error simple-error) ()
  'both))` answers BOTH (issue #436). A clause is for the name of a
  type of condition, for T or NIL, or for an OR, an AND or a NOT of
  those, 16 deep; the form is refused where it begins for any other
  type, in words that say what is taken.
  How. C decides such a type alone (`condition_type` and `covers`,
  kernel/lisp/eval.c; the machine asks `clause_type` where it begins a
  HANDLER-CASE, vm.c). No Lisp is called to find a clause, so a stack
  or a heap that is full still finds its own, which the listeners live
  on. That is why HANDLER-CASE did not become a macro over
  HANDLER-BIND, the way that the issue names, and why TYPEP is not
  asked: a type that only TYPEP knows, SATISFIES, MEMBER, EQL, a name
  of DEFTYPE's, stays refused (#464).
  What the three cost. The AArch64 kernel is 718,848 bytes where it
  was 707,072, and the heap holds 582 KiB after boot.lisp where it
  held 577. 500 collections, emulated, took 2,166 ms where main's
  kernel took 2,153, the mean of seven boots of each, which is no
  finding: main's own boots were anywhere from 2,130 to 2,260. The
  collector's two functions lie where they lay in their page, one
  page further on. The boot that collects at every safe point,
  emulated, two of each build at once, took 417 and 418 s where
  main's took 418 and 415: the 18 texts more are 2,315 of its 102,973
  collections. A second text that fills the stack would be some
  3,700 more, so the clause for several types is asked for in the
  text that filled the stack already.
  How it was checked. SBCL and the program that answers forms were
  given the same 54 forms: they differ where a type needs TYPEP, where
  a name is no type at all, which is refused here before anything is
  evaluated, and in a clause without a lambda list, which is taken
  here and is older than this (#465). The kernel's self-test
  has a clause for each kind of type, a stack that is full, the depth
  that is taken and one more, and eight types that are refused, as the
  evaluator answers them and as compiled code does; the host tests ask
  the machine of lisp/host/vm.lisp the same, and nine forms are held
  against SBCL as compiled code. tools/language.txt has two entries,
  and the manual one.
  Mistakes were planted in the three, one at a time and each in a copy
  of the tree, 45 of them. Six passed at first. One was a branch that
  could never be taken, which is gone. Five showed a test that asked
  too little: of the depth of a type, of Ctrl-C at the debugger's
  prompt, of a kept definition behind a feature that is worked out, of
  a package whose name is worked out, and of a first pass that decided
  a feature which it could not know. Each has its test now, and all 45
  are noticed.
  DESIGN.md has what was chosen, and what else each choice could have
  been.
- **Four checks of the host tests wait for what they look at**
  (2026-12-08, issues #360, #363, #336 and #195; the system is as it
  was, and so is its version). Each of them looked at what a thread
  does before the thread had done all of it, and failed a run now and
  then with nothing wrong; the first failed main's CI on 2026-12-08. A
  look at a terminal after a key is taken with the terminal's lock,
  which the thread that reads has until the cursor and the hint are
  drawn (`caught-up-p`, under `typed-p` and `hint-p`). What threads
  say is waited for as the text that the check expects (`check-said`):
  for the mouse that is plugged in, and for fifteen checks of the hubs
  and the sticks, which slept a fiftieth of a second after their test
  and do not sleep now. The sound card's last line is read when its
  thread has ended. And the look for Emma's thread asks for it once.
  How it was checked. A delay was planted where the second of the two
  things is done, in a copy of main's tree and in a copy of this one:
  30 ms before the hint is drawn, 50 ms before a device's line is
  said, 50 ms before the card's line is said. Main's tests fail with
  each: in 8 checks that look at a hint, the issue's four among them;
  in 10 that read what devices say, the issue's and nine that are
  written like it; and in the card's one. This tree's pass with each.
  For the fourth the test's own question was answered as the issue
  says it was, with a thread that has ended and then with none: main's
  check fails as in the issue, and this tree's passes. The host tests
  take 92 seconds on the Mac, where they took 90, with ten thousand
  checks more for 0.0.126.
  DESIGN.md has which way was taken for each, and what the others
  were.
- **WITH-STANDARD-IO-SYNTAX** (2026-12-08, version 0.0.125). The macro
  is there (issue #395). The forms in it are read and written as a
  system reads and writes that nobody has told anything, in the
  package COMMON-LISP-USER and with `*READ-EVAL*` true, whatever is
  bound around them. Those are the two that are here of the
  twenty-one variables that Common Lisp binds in it. What the other
  nineteen would say, this printer and this reader do in the
  standard's way whatever is bound, but for one: an object that cannot
  be read back is written as `#<...>`, where the standard's printer
  refuses it there, `*PRINT-READABLY*` being true. The nineteen are
  #468, and are bound in the macro as they come. (Fourteen of the
  twenty-one are here since 0.0.155, and the printer refuses such an
  object there.)
  What it brings. The ANSI suite has the macro around every test of
  FORMAT and around a good part of the printer's and the reader's:
  6,790 of its 21,953 tests pass where 6,063 did, 727 more, and none
  that passed no longer does (a run of this tree without FORMATTER, in
  CI's container on the Mac). One of the 727 passes only where the
  computer is quick: FORMAT.F.38 takes 16.6 s of its twenty there, and
  runs out of time on a runner as it does on main, so a runner counts
  one less. Most of its time is COERCE (#470).
  How it was checked. SBCL 2.6.10 and the program that answers forms
  were given the same forms. The kernel's self-test has two texts, and
  tools/language.txt four entries, which a kernel answers and SBCL
  too; the manual has one. Five mistakes were planted in the macro,
  one at a time and each in a copy of the tree: a package that is not
  bound, a `*READ-EVAL*` that is not, another package, NIL where T
  belongs, and values that are set and not put back. The self-test
  noticed all five, and tools/language.txt the one that it was given
  as well.
- **A function where a control string goes, and FORMATTER**
  (2026-12-08, version 0.0.126). `(format nil (lambda (stream a b)
  (format stream "~A-~A" a b)) 1 2)` answers `"1-2"`, and so does
  `(format nil (formatter "~A-~A") 1 2)` (issue #204). FORMAT takes a
  function for its control string and calls it with the stream and the
  arguments. `~?`, `~@?` and `~{~}` take one where they take a control
  string as an argument, and a `~@?` and a `~{~}` go on with the
  arguments that it gives back. FORMATTER makes such a function of a
  control string: one that writes what FORMAT would write, and gives
  back the arguments that the control string did not come to.
  How. The plain way of the issue's two: the function hands its
  control string to lisp/format.lisp at every call. So it is no
  quicker than the string, a mistake in the control string is an error
  at the call and not where the macro is expanded, and a `~T` in it
  counts from where the function began to write (#202). Taking the
  control string apart when the macro is expanded is #467.
  ERROR, WARN, CERROR, SIGNAL, BREAK and ASSERT, which make a
  condition of a control string, refuse a function there as they did
  (#469).
  A function that is called for a `~?` or a `~{~}` writes to a string
  stream of the directive's own, which begins as far into a line as
  the call is, so that the call knows what was written and the
  function knows whether a line begins.
  What the tests found. The control strings that chance writes are
  now and then given a function for a control string that is an
  argument, and SBCL did not come back from one of them: SBCL 2.6.10
  never returns from `(format nil "~@?~:*~a" (formatter "~a") 1 2)`.
  It looks for the place of a `~:*` or a `~:P` by the list that the
  function gave back, which is the rest of another list than its own
  when the function was called with APPLY. The same strings showed
  that the `~:P` of lisp/format.lisp would look as long with such a
  list, before any of this was committed: so FORMAT here goes on with
  its own arguments, as many as the function left, and
  `(format nil "~@? tr~:@P, ~:*~A and ~A" (formatter "~D") 1 2)` is
  `"1 try, 1 and 2"`.
  What it brings. 7,352 of the suite's 21,953 tests pass, 562 more
  than with 0.0.125 and 1,289 more than main's 6,063, and none that
  passed no longer does: the suite has 650 tests of FORMATTER, twins
  of its tests of FORMAT, and 548 of them pass. What stands in the way
  of the other 102 is not FORMATTER: GENSYM with an argument (#462)
  for 42 of them, and what stops their FORMAT test for the other 60.
  What it costs. A function of FORMATTER's takes what a control string
  with a sixth directive takes: 100,000 calls of `(format nil
  (formatter "~A, ~A, ~A") 1 2 3)` take 640 ms on a machine that the
  Mac runs itself, and the string in its place, which C does alone, 20.
  The AArch64 kernel is 721,408 bytes, 2,560 more than main's, which
  is the self-test's six texts and the words of one refusal: no code
  of C changed. boot.lisp has three definitions more, and the heap
  holds 586 KiB after it where it held 582. 500 collections, emulated,
  seven boots of each kernel in turn: 2,215 ms against main's 2,210,
  both between 2,140 and 2,350, with the collector's two functions at
  the places where main has them. The boot that collects at every
  safe point, emulated, two of each build at once: 469 and 470 s
  against main's 466 and 467, for 75,205 collections in the 692 texts
  where main has 74,289 in its 686. Where the Mac runs the machine
  itself, as `make test` does, that boot took 53 to 57 s over five
  runs against main's 53 and 54 over four; with the lines of two boots
  of each stamped as they arrived, both builds come to every part
  within half a second of each other, so the seconds are what one run
  differs from the next by.
  How it was checked. SBCL's own FORMAT and FORMATTER are the second
  opinion. tools/format.txt has 25 forms more, 209 in all, which the
  file answers under SBCL, SBCL's FORMAT answers, and a kernel
  answers; tools/language.txt has four entries for FORMAT with a
  stream and a function, and tools/session.txt two, on all three
  machines: one writes to the terminal, and one goes back over an
  argument that a function took, which SBCL cannot be asked. The ten
  thousand control strings of chance have functions among their
  arguments, and ten thousand more are given to a function as
  FORMATTER makes it here and to the one that SBCL's FORMATTER makes,
  with arguments too many: both have to write the same text and give
  the same arguments back. The kernel's self-test has four texts more,
  and one with new words, in a world without lisp/format.lisp and in
  one with it.
  28 mistakes were planted, one at a time and each in a copy of the
  tree: eleven in FORMAT and FORMATTER of lisp/boot.lisp, one in C's
  words and sixteen in lisp/format.lisp. Each was noticed by the check
  that it was given to. Five were given to the transcripts as a
  kernel's Lisp answers them as well, and one passed there: with a
  `~@?` that goes on with the list which a function gave back, both
  transcripts are answered as they are written, since they can hold no
  form that SBCL does not come back from. tools/session.txt has that
  form now, and a kernel with the mistake never answers it.
  DESIGN.md has what was chosen, and what else each choice could have
  been.

- **The functions on sequences that were not there** (2026-12-10, version
  0.0.127). ELT, COPY-SEQ, FILL, REPLACE and MISMATCH are there;
  SUBSTITUTE and NSUBSTITUTE, each with its -IF and its -IF-NOT; DELETE
  with its two; REMOVE-DUPLICATES and DELETE-DUPLICATES; STABLE-SORT and
  MERGE (issue #332). Each takes a list, a string or a vector, and has
  all the keyword arguments that Common Lisp gives it. REMOVE, REMOVE-IF
  and REMOVE-IF-NOT have theirs now, `:key`, `:start`, `:end`, `:count`,
  `:from-end` and `:test-not` (issue #329): DELETE is the same function.
  `(elt sequence index)` is a place for SETF, and SORT takes `:key nil`,
  which it refused.
  How. They are Lisp, eighteen functions more in lisp/boot.lisp. What
  takes elements out or puts others in their place looks at a sequence
  by its places, a list copied into a vector first as SEARCH has it, and
  marks what goes; a REMOVE or a DELETE of the whole sequence, which is
  how the system's own files call them, goes through it once and copies
  nothing. DELETE and DELETE-DUPLICATES give a new sequence and leave
  the one that they were given as it is, which the standard lets them
  do, and NSUBSTITUTE, FILL and REPLACE change theirs where it is, a
  list too. ELT of a place that a sequence has not got is a TYPE-ERROR,
  in a list too, where NTH gives NIL. What is no sequence is refused in
  the function's name, with a TYPE-ERROR.
  What the boot that collects at every safe point showed. With every
  function written the one way, by places, that boot took 481 and 483
  s, emulated, against main's 454, a sixteenth more, with 84,162
  collections in the self-test's texts for main's 75,204. Counted text
  by text on both builds, most of those were in texts that were there
  before: a refusal's TYPE-ERROR was made by MAKE-CONDITION, which
  looks through the slots of the type for every argument, some 470
  collections for each refusal that a text asks for; and REMOVE made a
  vector of every list, and DEFSTRUCT's expansion calls REMOVE-IF, 90
  collections more for each DEFSTRUCT. So a refusal's condition is made
  by the primitive that WARN's is made by (`%type-error`), a twentieth
  of that, and a REMOVE of the whole sequence goes through it once, as
  it did before it had keywords. NTHCDR's and MAKE-RANDOM-STATE's
  refusals were made the long way too, and are made the short way now:
  the text that asks `(make-random-state 5)` took 777 collections and
  takes 22. That took 6,500 collections out, and a hundredth off the
  boot: 494 and 497 s against main's 470 and 473 on a slower evening, a
  twentieth more. What is left is not in the count. With the lines of
  the boot stamped as they arrived, where the Mac runs the machine
  itself, two boots of each build: the evaluator's pass takes 15.5 and
  15.3 s against main's 12.9 and 12.7, a fifth more for a twenty-eighth
  more collections, 82,144 for 79,327, and the rest of the boot 52.2 s
  against 51.3 and 51.1. Every collection of that pass goes through
  what boot.lisp left in the heap, 671 KiB where it was 586, a seventh
  more: the boot pays for the size of the file.
  What it brings. Of the ANSI suite's 1,622 tests of these functions,
  told by the first word of their names, 864 pass where 55 did:
  SUBSTITUTE with its two 219 of 407 and NSUBSTITUTE with its two 210
  of 397, REMOVE and DELETE with their two 95 of 145, where 27 passed,
  the two -DUPLICATES 43 of 68, MISMATCH 99 of 156, REPLACE 64 of 101,
  FILL 22 of 54, ELT 15 of 69, COPY-SEQ 10 of 33, MERGE 65 of 124,
  STABLE-SORT 12 of 34 and SORT 10 of 34, where 5 passed. The entry of
  0.0.132 has the suite's count for the six pieces together, and what
  the other tests stop at.
  How it was checked. SBCL's own functions are the second opinion. The
  host tests read the part of lisp/boot.lisp that is headed Sequences
  into a package of their own, and give it and SBCL the same calls that
  chance makes: 30,000 calls of 42 functions, where they were 20,000 of
  22, with sequences of the three kinds, parts that are sometimes not
  there, counts, keys, tests either way round, and now and then
  something that is no sequence. Where SBCL and this differ on purpose
  the test says so: SBCL's DELETE uses up what it is given, and its SORT
  of a vector is not stable. tools/language.txt has 40 entries for
  these, which SBCL and a kernel answer alike, the refusals with their
  words; the kernel's self-test has two texts; and the manual's lines
  are typed at a kernel.
- **MAKE-SEQUENCE** (2026-12-10, version 0.0.128). `(make-sequence
  'string 3 :initial-element #\.)` is `"..."` (issue #340). A kind of
  sequence is known by its name: LIST, NULL and CONS make a list,
  VECTOR and SIMPLE-VECTOR a vector, STRING and SIMPLE-STRING a string,
  and a list that begins with one of the last four may say what the
  elements are and how many, as `(vector character 3)`, which is a
  string. A length in the type has to be the length that is asked for,
  NULL is of no elements and CONS of one at least. MERGE asks the same
  function for the kind that it is to make. Any other type is refused,
  with a TYPE-ERROR that says so: `(array t (*))` and `(simple-array
  character (*))` among them, which name a vector and a string in
  Common Lisp.
  The standard's way is to ask SUBTYPEP, which is in lisp/clos.lisp and
  is loaded after this file; MAP and CONCATENATE have shorter lists of
  their own, and #474 has the four side by side.
  How it was checked. The calls that chance makes have MAKE-SEQUENCE and
  MERGE among them, with types that cannot hold what they are given and
  types that are none; tools/language.txt has nine entries, and the
  self-test's text of refusals two of its forms. 45 of the ANSI suite's
  85 tests of MAKE-SEQUENCE pass, where none did.
- **MAKE-LIST** (2026-12-10, version 0.0.129). `(make-list 3
  :initial-element 0)` is `(0 0 0)` (issue #447). What is no count, an
  integer that is not negative, is refused with a TYPE-ERROR before a
  cons is made. tools/language.txt has four entries, the self-test two
  forms, and the manual one line. 14 of the ANSI suite's 21 tests of it
  pass, where none did.
- **Every name from CAAR to CDDDDR, each a place** (2026-12-10, version
  0.0.130). The 28 functions of two, three and four letters between the
  C and the R are there, where seven were (issue #339): CAADR and
  CDDDDR, which the issue names, and nineteen more. Each is a place for
  SETF, and FOURTH with them, which was the one of FIRST to FOURTH that
  was none: `(setf (cddr l) l)`, which the issue was refused with `SETF
  does not know the place (CDDR L)`, makes the ring. SETF has the places
  from a table, the writer and the reader of the cons for each name, and
  asks it after the places that have a writer of their own, so those
  cost what they did. What is in the place is evaluated once, as
  for any place.
  How it was checked. tools/language.txt has twelve entries, which SBCL
  answers the same: trees of sixteen, eight and four leaves are read
  through every one of the 28 names and written through every one of
  them; the self-test has a text for the readers and the places. Of the
  ANSI suite's 208 tests that are named for one of the 28, 56 pass
  where four did. 96 stop at a CAR or a CDR of what is no list, a
  TYPE-ERROR of the kernel's that has no expected type (#476), and 56
  are tests of a wrong number of arguments, which end at
  WRITE-TO-STRING (#477).
- **A form of /home that cannot be read is passed over by itself, and
  `*READ-SUPPRESS*`** (2026-12-10, version 0.0.131). A world that is made
  anew loads `/home/defined.lisp`, and a form in it that names a symbol
  of an application's package, `(defvar *names*
  (clara.sara:read-names))`, cannot be read there: the application's
  file is loaded when it is first launched. The loader stopped at such a
  form and passed over everything after it (issue #452). Now it passes
  over that form, says so with the reader's reason, and loads what
  comes after:
  `home: /home/defined.lisp is loaded, 7 forms of it, and 1 was passed
  over:`, the form's beginning, and `no package has the name before the
  colon, at line 18, column 18`. It is the first of the issue's four
  ways. A form that is typed again still takes the place of the one
  that it was, behind such a form too, and FMAKUNBOUND takes out what
  stands behind it.
  How. The reader knows where a form ends that it makes nothing of: it
  leaves out the form behind a `#+` that way. `*READ-SUPPRESS*` is
  Common Lisp's name for asking it to, and the variable is there:
  while it is true, READ-FROM-STRING gives NIL and where the form ends,
  and nothing after a `#.` is evaluated. The loader asks for the end of
  a form that it could not read. The prompt, LOAD and the system's own
  readers do not ask the variable, so that one which somebody left true
  costs them no form, and the prompt still takes the form that sets it
  back. WITH-STANDARD-IO-SYNTAX binds it, the third of the standard's
  twenty-one (#468 has eighteen left). What is left out or passed over
  is held to nothing that only a form which is kept has to keep to: a
  number after a `#` that takes none or that has more digits than any
  can mean, a `#2(` with three items, a colon in the name of a `#:`, a
  comma with no backquote around it and a dot where no dot goes were
  refused behind a `#+` as well, and are passed over now, as SBCL
  passes over them.
  What is still not there: the definition itself. `*names*` is not
  bound in the new world until its form is typed again, which the
  issue's other ways are about (#472).
  How it was checked. The host tests load files of both kinds with
  forms that cannot be read, in a new world and in one that comes back,
  and hold the report line by line; the upgrade boot of `make test`
  has such a form in the `init.lisp` that it writes, on both
  architectures, and expects the report's lines; tools/language.txt has
  nine entries for the variable, which SBCL answers the same; the
  self-test has a text; and the issue's own session was typed at a
  kernel, with the launcher, Sara and a second start. The ANSI suite
  has 161 tests named for the variable, and 153 of them pass, where two
  did. Its first run found the number of many digits, which was still
  refused in a form that is passed over, in eleven of them.
- **What was passed over is tried again when the rest of the file has
  been loaded** (2026-12-10, version 0.0.132). A form that is typed again
  takes the place of the form that it was, and can then stand before
  something that it needs: a class before the class above it, a generic
  function before the way its methods are put together (issue #269).
  A world made of the text lost such a form, and what it lost was said
  in the report. Now what was passed over is tried again at the end of
  the file, in the file's order, each form read in its own package,
  round after round for as long as a round takes one of them. It is the
  second of the issue's three ways. A form is tried again only when
  another has gone well since it failed, so a file in which nothing
  goes well after a failure is loaded as before, and the report has
  what failed in the end, once, with the reason that it had last.
  What it costs. A form that fails with forms after it may be evaluated
  a second time, and what it did before it failed it then does again
  (#475). The minute that a file is given is for the rounds too.
  How it was checked. The host tests have files whose forms stand in
  the wrong order, a chain of three, a form in a package that a form
  further down makes, and forms that never go well, and count how
  often each form was tried; the upgrade boot has a form before what it
  needs; and the issue's session was typed at a kernel: `(reach 5)` is
  5 and `(find-class 'crate)` a class in the world after the next
  start, where main lost both.
  What the six pieces cost together, 0.0.127 to 0.0.132, which are one
  commit. lisp/boot.lisp has 57 definitions more, 327 for 270, and the
  heap holds 671 KiB after it where it held 586: 20,286 conses for
  17,197. The AArch64 kernel is 724,480 bytes, 3,072 more than main's,
  which is the self-test's four texts and what the reader gained. 635
  functions are translated for the processor, 499 KiB of code, where it
  was 578 and 458. The boot that collects at every safe point,
  emulated, two of each build at once: 494 and 497 s against main's 470
  and 473, for 77,664 collections in the 696 texts where main has
  75,205 in its 692; the entry of 0.0.127 has where the seconds go. 500
  collections in the loaded world, emulated, seven boots of each kernel
  in turn and three times in a boot: 2,270 ms against main's 2,190 at
  the middle of the 21, main's between 2,160 and 2,260 and this tree's
  between 2,210 and 2,350 but for two, with the collector's functions
  at the places where main has them. Calls, where the Mac runs the
  machine itself, the middle one of three boots of each kernel:
  3,000,000 of `(remove 3 l)` on a list of eight take 830 ms where they
  took 790, since the keywords are looked for at every call; REMOVE-IF
  670 for 610, REMOVE of a vector 920 for 890 and of a string of
  fourteen characters 1,720 for 1,660; a million SORTs of a list of
  five 1,070 ms for 1,010. REVERSE, FIND and a SETF of THIRD take what
  they took. A refusal of NTHCDR's takes 1.6 µs where it took 3.6, and
  one of REVERSE's 0.87 for 0.77, a TYPE-ERROR now. Of the new ones, a
  call on a list of eight: ELT 40 ns where NTH takes 17, DELETE 270,
  REMOVE with a `:count`, by places, 470, REMOVE-DUPLICATES 500,
  SUBSTITUTE 690, and a SETF of CDDR 8. `make test` took 788 s, which
  is what main's tree took two evenings before (789), so the boots side
  by side are the ones to go by.
  What the ANSI suite says of the six together. 8,673 of its 21,953
  tests pass where 7,351 did, in CI's container on the Mac: 1,322 more,
  and none that passed no longer does. One of them is FORMAT.F.38,
  which passes only where the computer is quick (#470). 1,071 are tests
  of what is new: there are 2,097 of those by the first word of their
  names, and 1,132 pass where 61 did. The other 251 are mostly tests of
  something else that called COPY-SEQ (86), MAKE-LIST (29) or ELT (20)
  on the way, and the 42 tests that each name is a symbol of
  COMMON-LISP's. Of the 965 that do not pass, 306 stop at `#*` (#433),
  129 at a keyword argument of MAKE-ARRAY's (#424), 114 at a TYPE-ERROR
  of the kernel's, which has no expected type (#476), 65 at GENSYM with
  an argument (#462), 48 at a CONCATENATE that is to make a vector or a
  simple string (#474) and 14 at COMPLEMENT or CONSTANTLY (#459). 247
  end with other values, and 233 of those are tests of errors: the
  suite asks WRITE-TO-STRING about every error that it tests, and
  WRITE-TO-STRING is not there (#477).
  How the six were checked together. The host tests have 103,653
  checks under SBCL 2.6.10 where main's have 93,452, and 103,645 in
  CI's container. 94 mistakes were planted, one at a time and each in a
  copy of the tree: 69 in lisp/boot.lisp, fifteen in lisp/system.lisp,
  seven in kernel/lisp/read.c and three in kernel/lisp/builtin.c. Each
  was given to one check, the kernel's self-test (33), the calls that
  chance makes (27), the transcripts as a kernel's Lisp answers them
  (19) or the host tests (15), and 93 were noticed by it. The one that
  passes spells the type that a count was expected to be, `(integer 1)`
  for `(integer 0)`: nothing that is refused as a count is of the one
  and not of the other. The first round had 95, and seven passed. Two
  had been given to the calls of chance, which cannot see them, and
  went to the transcripts, which do. Three showed what no check asked:
  a first argument of MISMATCH that is no sequence, a form that is
  tried again in a later round though nothing has gone well since it
  last failed, and what is counted when a world that comes back loads
  the forms that are new to it. Each has its check now. One was no
  mistake, and came off the list.
  DESIGN.md has which way was taken for each, and what the others were.

- **README rewrite** (2026-12-10, issue #297; the system is as it was, and
  so is its version). The README now opens with what ClaraOS is, a
  picture and how to try it. The 175-line block that followed is short
  sections with headings: what's inside, build and test, UTM, the
  repository's layout, and the licenses in a table. The website's front
  page got the same treatment. CLAUDE.md has a new rule, "Writing":
  use the active voice and write for the people who read it. The manual,
  CONTRIBUTING.md, SECURITY.md, ACCESSIBILITY.md, DESIGN.md, this file
  and the system's own messages still have the old voice. How I checked
  it: every command, path and link in the README against the Makefile,
  tools/run.sh and the manual, and `make site` builds the front page.
- **WRITE and WRITE-TO-STRING** (2026-12-10, version 0.0.133). Both
  print an object the way their keyword arguments say (issue #477).
  `(write-to-string '(1 "a" #\b))` is `"(1 \"a\" #\\b)"`, and with
  `:escape nil` it is `"(1 a b)"`.
  - WRITE-TO-STRING takes `:escape`. WRITE takes `:escape` and
    `:stream`, and returns the object. `:escape` is true unless you say
    otherwise, so the text is PRIN1's.
  - Both refuse every other keyword with a PROGRAM-ERROR. Each of those
    keywords stands for a printer variable, and ClaraOS has none of them
    yet (#468). This is the first of the issue's three ways.
  - The ANSI suite calls WRITE-TO-STRING on every condition it catches.
    Of its 2,782 tests named for an error, 36 passed.
  - How I checked it: tools/language.txt has four entries for the two,
    which SBCL answers the same, and the kernel's self-test has a text.
- **The kernel's TYPE-ERRORs name the type they wanted** (2026-12-10,
  version 0.0.134). `(car 5)` signals a TYPE-ERROR, and a handler can
  now ask it for both halves (issue #476): `(type-error-datum c)` is 5,
  and `(type-error-expected-type c)` is `LIST`. Asking for the type used
  to be an error of its own.
  - Every refusal in C names its type beside its words: `lisp_wants("a
    list", "LIST", x)`. The kernel's five files of primitives call
    `lisp_wants` 92 times.
  - `lisp_type` reads the type from a text, as Common Lisp writes it:
    `"(INTEGER 0)"`, `"(OR STRING SYMBOL CHARACTER)"`. A `#` stands for
    a number that C worked out, so `(char "abc" 3)` wanted `(INTEGER 0
    (3))`.
  - The type is exact. The function refuses everything outside it and
    takes everything inside it.
  - Where Common Lisp has no name for what a function wants, the type is
    NIL, which no object is of. Sixteen of the calls can answer that
    way: for a lock, an event, a list of strings and the like. Types of
    their own for a thread, a lock and an event are #489.
  - A list that ends with something other than NIL is refused for that
    end. `(length '(1 2 . 3))` names the 3, as SBCL does.
  - DOTIMES and RANDOM made their TYPE-ERRORs by hand, and name a type
    now. A `*GENSYM-COUNTER*` that is no count was a plain error, and is
    a TYPE-ERROR now.
  - This is the first of the issue's ways. The second, NIL for every
    refusal, is used only where the first has no name.
  - How I checked it: 130 wrong calls, each asked whether its object is
    of the type it names. 113 of them are TYPE-ERRORs, and none of those
    is. The other 17 are plain errors (#492) or call a function that is
    not there yet. tools/language.txt has six entries, the self-test two
    texts and the manual one line.
- **The older sequence functions signal a TYPE-ERROR for a
  non-sequence** (2026-12-10, version 0.0.135). `(find 1 5)` is a
  TYPE-ERROR with SEQUENCE for its type, as `(remove 1 5)` already was
  (issue #473). It was a plain error.
  - FIND, POSITION and COUNT with their -IF and -IF-NOT, SEARCH, SUBSEQ,
    MAP and MAP-INTO now refuse through `%none`, like the newer sequence
    functions.
  - They all use the same words: `FIND takes a list, a string or a
    vector, and 5 is none`.
  - A wrong `:start` or `:end` is still a plain error from every
    sequence function. That was the second half of the issue, and it is
    #488 now.
  - How I checked it: tools/language.txt has three entries, which ask
    fourteen calls for the object and the type. The self-test's texts
    hold the new words. The suite's ten tests of this pass.
- **A quicker COERCE** (2026-12-10, version 0.0.136). `(coerce 123
  'short-float)` asked SUBTYPEP six questions before it made the float
  (issue #470). COERCE now looks at the object first, so a number is
  asked about the float types and nothing else.
  - 81,910 calls of `(coerce i 'short-float)` take 0.20 s on the Mac,
    where they took 10.44 s.
  - FORMAT.F.38 of the ANSI suite makes that many floats. It takes 1.6 s
    in CI's container, where it took 14.6 s. A runner takes up to three
    times as long, which is far from the twenty seconds a form has.
    SUBTRACT.4 takes 0.81 s, where it took 4.3 s.
  - This is the first of the issue's four ways. SUBTYPEP itself is as
    slow as it was.
  - How I checked it: tools/objects.txt has one more entry for COERCE,
    with the float types that the change touches, and SBCL answers it
    the same.
- **GENSYM takes an argument, and GENTEMP** (2026-12-10, version
  0.0.137). `(gensym "ROW")` makes a symbol like `#:ROW41`, and `(gensym
  7)` makes `#:G7` (issue #462). GENSYM took no argument.
  - A string replaces the `G` for that call, and the counter goes up. An
    integer that is not negative is the name's number, and the counter
    stays. GENSYM refuses anything else with a TYPE-ERROR.
  - GENTEMP makes a symbol in a package: `T` or your prefix, then a
    number. It skips a name the package already has. It counts on its
    own, so `*GENSYM-COUNTER*` stays where it is.
  - How I checked it: tools/language.txt has six entries, and a seventh
    that it shares with CONSTANTP. SBCL answers them the same. The
    self-test has three texts.
- **CONSTANTP** (2026-12-10, version 0.0.138). `(constantp 'pi)` is T
  (issue #461). CONSTANTP tells you whether a form always has the same
  value.
  - It answers T for an object that is its own value, for a symbol whose
    value cannot change (T, NIL, a keyword, a name that DEFCONSTANT
    defined) and for `(quote object)`. It answers NIL for every other
    form, which the standard allows.
  - The function is in C, where a symbol's mark of a constant is
    (`LISP_CONSTANT`).
  - Its second argument is an environment. NIL is the only one there is
    (#438).
  - How I checked it: tools/language.txt has two entries, the self-test
    a text, and the manual two lines that `make test` types at a kernel.
- **MOST-POSITIVE-FIXNUM and MOST-NEGATIVE-FIXNUM** (2026-12-10, version
  0.0.139). The two constants say how far an integer goes:
  4611686018427387903 and -4611686018427387904 (issue #266). They are
  two DEFCONSTANTs in lisp/boot.lisp. tools/objects.txt asks for the
  class of each by its name now, and tools/language.txt has an entry.
  - **What the seven cost together.** 0.0.133 to 0.0.139 are one commit.
    - lisp/boot.lisp has three functions more, 330 for 327, two
      constants and a variable. The heap holds 674 KiB after it, where
      it held 671: 20,392 conses for 20,286.
    - The AArch64 kernel is 730,112 bytes, 5,632 more than main's. That
      is the texts of the types, the self-test's five new texts and the
      code that reads a type.
    - 638 functions are translated for the processor, 500 KiB of code,
      where it was 635 and 499.
    - The GC stress boot, emulated, two of each build at once: 527 and
      526 s against main's 524 and 523. It makes 78,144 collections in
      the evaluator's 701 texts, where main makes 77,656 in its 696.
    - 500 collections in the loaded world, emulated, seven boots of each
      kernel in turn and three times in a boot: 2,270 ms against main's
      2,300 at the middle of the 21. The collector's functions are at
      the places where main has them.
    - `make test` took 783 s.
  - **What calls cost.** The Mac runs the machine itself here, and each
    figure is the middle one of three boots of each kernel.
    - A refusal from C that a handler takes, `(car 5)`: 0.37 µs, where
      it took 0.28. The kernel builds the type now.
    - FIND's refusal of a non-sequence: 0.90 µs, where it took 0.83.
    - GENSYM: 146 ns, where it took 137.
    - COERCE of an integer to a SINGLE-FLOAT: 0.92 µs, where it took 84.
    - PRIN1-TO-STRING of a short list, SUBSEQ of a string and FIND in a
      list of eight take what they took.
    - The new ones: WRITE-TO-STRING of a short list 97 ns, where
      PRIN1-TO-STRING takes 87. CONSTANTP 4 ns. GENSYM with a string 175
      ns. GENTEMP 0.4 µs.
  - **What the ANSI suite says of the seven together.** 10,435 of its
    21,953 tests pass in CI's container on the Mac, where main's run in
    CI counted 8,672: 1,763 more, and none that passed stopped passing.
    - 1,246 of the 2,782 tests named for an error pass, where 36 did.
    - 1,309 of the gained tests ended with other values on main. Most
      are tests of an error that passed once WRITE-TO-STRING was there.
    - 453 ended with a condition on main: all 182 that asked a
      TYPE-ERROR for its type, 170 of the 184 that called CONSTANTP, 72
      of the 280 that gave GENSYM an argument, twelve of WRITE's and
      WRITE-TO-STRING's own tests, the ten that gave a sequence function
      a non-sequence, three of the 125 that asked for a fixnum limit,
      two of GENTEMP's eight, and the two that bind `*GENSYM-COUNTER*`
      to something that is no count.
    - One ran out of time: FORMAT.F.38.
    - The chapters that gained most: sequences 350, cons 274, structures
      249, types-and-classes 137, printer 135, strings 109 and numbers
      95.
    - What still stops tests that got further: 170 of the tests that
      gave GENSYM an argument stop at MAKE-ARRAY's `:element-type` now
      (#424). 113 of those that asked for a fixnum limit need larger
      integers. 38 tests give WRITE or WRITE-TO-STRING a keyword that
      waits for its variable (#468). Eight of CONSTANTP's fill the heap
      (#490).
    - The slowest test is GET-UNIVERSAL-TIME.3, which waits for the
      clock, at 3.8 s. FORMAT.F.44 takes 1.9 s and FORMAT.F.38 1.6 s.
  - **How I checked the seven together.**
    - The host tests have 103,689 checks under SBCL 2.6.10, where main's
      have 103,653, and 103,681 in CI's container.
    - `make sanitize` runs the self-test's 701 texts under the
      sanitizers.
    - I planted 37 mistakes, one at a time, each in a copy of the tree.
      The first round noticed 31. The other six showed what no check
      asked: the type in an integer's refusal, the type of a bad
      `*GENSYM-COUNTER*`, an environment given to CONSTANTP, a name that
      GENTEMP's package already has, GENTEMP's own words, and GENTEMP's
      one value. Each has a check now, and all 37 are noticed.
    - I ran the suite once with a harness that prints what a failed test
      got. No test of an error failed because a refusal named a type
      that its object is of.
  - **What the suite found, and what I left.**
    - With CONSTANTP there, eight tests reach a SUBTYPEP that fills the
      heap (#490). They end with a STORAGE-CONDITION, as they ended with
      an error before.
    - After a full heap the kernel refuses whatever is long until it
      collects again (#491). Four tests that ran after the first of the
      eight lost the words of their own error that way. The suite's
      harness now collects after a test that ends with a
      STORAGE-CONDITION (`run` in tools/ansi/rt.lisp). The kernel's
      collector is as it was.
    - Still open: a wrong bound's plain error (#488), types for a
      thread, a lock and an event (#489), other refusals that are plain
      errors (#492), two `:allow-other-keys` in one call (#309),
      DO-EXTERNAL-SYMBOLS, where GENTEMP's five tests stop (#422), and
      the printer's variables (#468).
  - DESIGN.md says which way I took for each issue, and why.
- **The prompt remembers its last values and forms** (2026-12-12,
  version 0.0.140). Type `*` and you get the value of the last form you
  typed (Julio's issue #326). `(+ 1 2 3 4 5)` answers 15, and `(setq x
  *)` then sets X to 15.
  - A listener sets ten variables. `*`, `**` and `***` hold the first
    value of each of the last three forms, and `/`, `//` and `///` the
    lists of all their values. `+`, `++` and `+++` hold the forms, and
    `-` the form that is being evaluated.
  - A form that fails becomes `+` and leaves `*` and `/` as they were,
    as at SBCL's prompt.
  - Every listener has its own ten: the console, each REPL window, and
    the debugger with the window it stopped in. They are DEFVARs in
    lisp/boot.lisp, bound again by each listener.
  - How I checked it: the host tests run the listener and the debugger
    on strings, seven checks. tools/session.txt types the variables at
    every kernel, the self-test has a text, and the manual shows them at
    the prompt.
- **APROPOS and APROPOS-LIST** (2026-12-12, version 0.0.141). `(apropos
  "make-hash")` writes `MAKE-HASH-TABLE (fbound)` (Julio's issue #432).
  It finds every symbol whose name contains the string.
  - Capitals don't matter. A symbol or a character can stand for the
    string.
  - With a package as its second argument, it looks at the symbols you
    can reach in that package. With none, it looks at every package.
  - APROPOS writes a symbol to a line, with ` (bound)` after one that
    has a value and ` (fbound)` after one that has a function, as SBCL's
    does. APROPOS-LIST gives the symbols as a list. Both sort them by
    name.
  - How I checked it: the self-test has a text with a package of five
    symbols, tools/session.txt asks both functions at every kernel, and
    the manual shows APROPOS at the prompt.
- **The 46 list functions that were missing** (2026-12-12, version
  0.0.142). `(union '(1 2) '(2 3))` is `(3 1 2)`, and `(subst 'x 'b '(a
  (b c)))` is `(A (X C))` (issue #459). Every function of the standard's
  chapter on conses is there now but LIST-LENGTH (#428, there since 0.0.198).
  - Trees: COPY-TREE, TREE-EQUAL, SUBST, SUBST-IF, SUBST-IF-NOT and
    SUBLIS, and NSUBST, NSUBST-IF, NSUBST-IF-NOT and NSUBLIS, which
    write into the tree.
  - Lists as sets: UNION, INTERSECTION, SET-DIFFERENCE,
    SET-EXCLUSIVE-OR, their four N relations, and SUBSETP.
  - Association lists: ACONS, PAIRLIS, COPY-ALIST, ASSOC-IF,
    ASSOC-IF-NOT, RASSOC, RASSOC-IF and RASSOC-IF-NOT.
  - The rest: MEMBER-IF and MEMBER-IF-NOT; BUTLAST, NBUTLAST, LDIFF,
    TAILP, REVAPPEND and NRECONC; MAPL, MAPLIST and MAPCON;
    GET-PROPERTIES and REMF; FIFTH to TENTH, which SETF writes.
  - LAST takes a count. MEMBER, ADJOIN, ASSOC and PUSHNEW take
    `:test-not`. COMPLEMENT and CONSTANTLY are there, because the
    suite's tests of lists call them.
  - A tree is walked in a loop along its CDRs, so a list of 20,000
    elements costs no stack.
  - One answer differs from SBCL's: `(butlast '(1 2 . 3) 0)` is `(1 2)`,
    as the standard's own definition has it, where SBCL answers `(1 2 .
    3)`.
  - **What the three cost together.** 0.0.140 to 0.0.142 are one commit.
    - lisp/boot.lisp has 398 functions and macros, where it had 330. The
      heap holds 774 KiB after it, where it held 674: 23,936 conses for
      20,392.
    - The AArch64 kernel is 736,256 bytes, 6,144 more than main's. That
      is the self-test's nine new texts. No code in C changed, and every
      function of the kernel lies where main has it, the collector's
      too.
    - 706 functions are translated for the processor, 540 KiB of code,
      where it was 638 and 500.
    - The GC stress boot, emulated, two of each build at once: 477 and
      480 s against main's 467 and 465. It makes 84,811 collections in
      the evaluator's 710 texts, where main makes 78,152 in its 701, and
      each collection goes through a heap that is a seventh larger.
    - `make test` took 787 s.
  - **What the ANSI suite says of the three together.** 11,714 of its
    21,953 tests pass in CI's container on the Mac, where main's run in
    CI counted 10,435: 1,279 more, and none that passed stopped passing.
    - The chapter on conses passes 1,763 of its 1,882 tests, where it
      passed 634.
    - 1,227 tests stopped at one of these names on main, and 1,190 of
      them pass. The others got further and stop at something else:
      eight at REALP and two at SIGNUM (#412), five at ARRAYP and two at
      `:element-type` (#424), three at COPY-READTABLE (#460), two at
      LIST-LENGTH (#428, there since 0.0.198), two at a ratio (#282), and thirteen at
      something of their own.
    - The chapters that gained most: cons 1,129, symbols 57, sequences
      41, data-and-control-flow 24, environment 13 and misc 10.
    - 119 tests of the chapter on conses still do not pass. 45 need
      `*UNIVERSE*` or `*MINI-UNIVERSE*`, which the suite could not
      define here. 23 need `&ENVIRONMENT` (#438), thirteen LIST-LENGTH
      (#428, there since 0.0.198), ten SETF of GETF (#494), eight REALP (#412) and six
      MACRO-FUNCTION (#485). Six need larger integers, three a ratio
      (#282), two `:element-type` (#424) and one CALL-ARGUMENTS-LIMIT.
      Two give other values: ENDP takes what is no list, and one test
      asks whether every function of the chapter is there.
  - **How I checked the three together.**
    - The host tests have 133,912 checks under SBCL 2.6.10, where main's
      have 103,689, and 133,904 in CI's container. 30,000 of the new
      ones are calls of 72 list functions that chance makes, each given
      to lisp/boot.lisp's function and to SBCL's.
    - tools/language.txt has 63 entries more, which SBCL and a kernel
      answer the same.
    - `make sanitize` runs the evaluator's 710 texts under the
      sanitizers.
    - I planted 64 mistakes, one at a time, each in a copy of the tree.
      The first round had 62 and noticed 57. Two had gone to a check
      that cannot see them, and the kernel's transcript notices both.
      Three showed what no check asked: whether NSUBST writes into a
      subtree, a key for SUBLIS, and the order of APROPOS-LIST's answer.
      Each has a check now. I planted two more for the new checks, and
      all 64 are noticed.
  - **What I left.** LIST-LENGTH is #428 (there since 0.0.198), and REALP is not there (#412).
    `(setf (getf plist indicator) value)` was no place then (#494). It
    is one since 0.0.176.
  - DESIGN.md says what I chose where the standard leaves room, and why.
- **Arrays of any shape, and a string that grows** (2026-12-12, version
  0.0.143). `(make-array '(2 3) :initial-element 0)` makes a grid, and
  `(aref grid 1 2)` reads it (issue #424). MAKE-ARRAY took one dimension
  and three keywords.
  - MAKE-ARRAY takes `:initial-contents`, `:element-type`,
    `:displaced-to` and `:displaced-index-offset` now, and up to seven
    dimensions.
  - An array holds anything, characters or bits. `:element-type
    'character` makes a string, `:element-type 'bit` a vector of bits,
    and any other type an array that holds anything.
  - The commonest types of numbers upgrade by name. `(make-array 8
    :element-type 'fixnum)` takes 0.3 microseconds, where asking
    SUBTYPEP took 57.
  - A string can have a fill pointer. VECTOR-PUSH-EXTEND gathers text in
    it, and every function that takes a string reads it as far as the
    fill pointer goes.
  - ARRAYP, ARRAY-DIMENSIONS, ARRAY-DIMENSION, ARRAY-RANK,
    ARRAY-TOTAL-SIZE, ARRAY-ELEMENT-TYPE, UPGRADED-ARRAY-ELEMENT-TYPE,
    ARRAY-IN-BOUNDS-P, ARRAY-ROW-MAJOR-INDEX, ROW-MAJOR-AREF,
    ARRAY-DISPLACEMENT, SIMPLE-VECTOR-P and SIMPLE-STRING-P are new,
    with the three limits.
  - ADJUST-ARRAY gives an array other dimensions and keeps each element
    at its subscripts. MAP-INTO fills a vector past its fill pointer.
  - The reader takes `#2A((1 2) (3 4))` and `#0A5`, and the printer
    writes them.
  - An array that is no simple vector or string is a structure of seven
    slots beside its elements (kernel/lisp/builtin.c). It replaces the
    two-slot structure of a vector that grows.
  - Came along: displaced arrays, which the suite's helpers make;
    `:element-type` for MAKE-STRING; and PACKAGE-USED-BY-LIST (#486, its
    first way), which the suite asks before it deletes a package that a
    newly passing test leaves behind.
- **Vectors of bits** (2026-12-12, version 0.0.144). `#*1011` is a
  vector of four bits, and `(bit-and #*1100 #*1010)` is `#*1000` (issue
  #433).
  - BIT and SBIT read a bit, and SETF writes one. BIT-AND, BIT-IOR,
    BIT-XOR, BIT-EQV, BIT-NAND, BIT-NOR, BIT-ANDC1, BIT-ANDC2, BIT-ORC1,
    BIT-ORC2 and BIT-NOT work on arrays of bits of any shape.
  - BIT-VECTOR-P and SIMPLE-BIT-VECTOR-P are new, with the class
    BIT-VECTOR and the type SIMPLE-BIT-VECTOR.
  - A vector of bits is a sequence. SUBSEQ, REMOVE and COPY-SEQ of one
    make one, and MAKE-SEQUENCE, MAP, MERGE and COERCE make one by the
    name BIT-VECTOR.
  - Two vectors of bits are EQUAL when their bits are, and an EQUAL hash
    table finds one by its bits.
  - A bit takes a word of memory. Packing them is #496.
- **TYPE-OF answers as SBCL does** (2026-12-12, version 0.0.145).
  `(type-of "the dog ran quickly")` is `(SIMPLE-ARRAY CHARACTER (19))`,
  and `(type-of 100193)` is `(INTEGER 0 4611686018427387903)` (Julio's
  issue #325). They were STRING and FIXNUM.
  - An integer is `(INTEGER 0 4611686018427387903)`, BIT for a 0 or a 1,
    and FIXNUM below zero.
  - An array says what it holds and how long each dimension is:
    `(SIMPLE-VECTOR 2)`, `(VECTOR T 3)`, `(SIMPLE-BIT-VECTOR 3)`,
    `(SIMPLE-ARRAY T (2 2))`.
  - T is a BOOLEAN and a keyword a KEYWORD. `#\a` is a STANDARD-CHAR,
    and a compiled function a COMPILED-FUNCTION. Anything else is the
    name of its class, as before.
  - Two answers still differ. A character past ASCII is a CHARACTER,
    where SBCL says EXTENDED-CHAR: there is one kind of character here.
    A string that is not simple is `(VECTOR CHARACTER 3)`, where SBCL
    adds `(NOT SIMPLE-ARRAY)`.
  - The type forms know bits and shapes: `(array bit)`,
    `(simple-bit-vector 3)`, `(array t (2 *))`, `(array * nil)`.
    SUBTYPEP knows an array that is no vector by its number of
    dimensions. BASE-CHAR, STANDARD-CHAR, EXTENDED-CHAR and
    COMPILED-FUNCTION are types.
  - **What the three cost together.** 0.0.143 to 0.0.145 are one commit,
    the second of the pull request.
    - lisp/boot.lisp has 431 functions and macros, where the first
      commit had 398 and main 330. The heap holds 849 KiB after it,
      where main's holds 674: 26,052 conses for 20,392.
    - The AArch64 kernel is 765,952 bytes, 35,840 more than main's.
    - 739 functions are translated for the processor, 563 KiB of code,
      where main has 638 and 500.
    - The GC stress boot, emulated, two of each build at once: 514 and
      516 s against main's 476 and 479. It makes 94,806 collections in
      the evaluator's 727 texts, where main makes 78,144 in its 701 and
      the first commit made 84,811 in its 710. Each collection goes
      through a heap that is a quarter larger than main's.
    - 500 collections in the loaded world, emulated, seven boots of each
      kernel in turn and three times in a boot: 2,260 ms against main's
      2,210 at the middle of the 21. The loaded world holds 4,074 KiB at
      its first prompt, where main's holds 3,968. `lisp_collect` begins
      on a page boundary in both kernels, so where its code lies is not
      what differs.
    - `make test` took 805 s.
  - **What calls cost.** Three boots of each kernel where the Mac runs
    the machine itself, with a loop of a million calls or more for each
    figure. AREF of a vector, LENGTH, STRING=, EQUAL and STRINGP take
    what they took. `(make-array 8 :initial-element 0)` takes 65 ns
    where it took 55, and SUBSEQ of a vector 120 ns where it took 100.
    TYPE-OF of a string takes 180 ns where it took 55, since it makes a
    list now. `(typep v '(vector t))` takes 0.2 microseconds where it
    took 15: TYPEP knows T and the commonest types of numbers by name
    too. MEMBER takes 44 ns where it took 63, and ASSOC 32 where it took
    48, since the first commit rewrote both. New: AREF with two
    subscripts and AREF of a vector of bits take 12 ns each,
    VECTOR-PUSH-EXTEND of a character 120 ns, and BIT-AND of two arrays
    of 64 bits 5.8 microseconds.
  - **What the ANSI suite says.** 14,121 of its 21,953 tests pass in
    CI's container on the Mac. The first commit of this pull request
    counted 11,714 and main 10,435: 2,407 more than the first commit,
    and none that passed stopped passing.
    - The chapter on arrays passes 1,253 of its 1,356 tests, where it
      passed 282.
    - The chapters that gained most over the first commit: arrays 971,
      sequences 924, strings 112, reader 70, packages 58 and
      data-and-control-flow 55.
    - 103 tests of the chapter on arrays still do not pass. 62 need
      `&ENVIRONMENT` (#438). 18 need the suite's own variables,
      `*UNIVERSE*` and two more. Seven need larger integers, seven
      LOGNAND, LOGEQV or their like (#412), and three EVERY with more
      than one sequence (#328). Two are #309, and the other four are one
      each.
  - **How I checked the three together.**
    - tools/language.txt has 35 entries more. SBCL on the Mac, the older
      SBCL in CI's container and a kernel answer each the same.
    - The host tests have 134,028 checks under SBCL 2.6.10, and 134,020
      in CI's container. Chance now writes types of bits and of shapes
      for both SUBTYPEPs, and the objects that both TYPEPs are asked
      about include vectors of bits and arrays of two dimensions.
    - The kernel's self-test has 17 texts more for the evaluator, 727 in
      all, and `make sanitize` runs them under the sanitizers. The
      reader's self-test has the new syntax.
    - I planted 77 mistakes, one at a time, each in a copy of the tree.
      The first round had 66 and noticed 60. Two were behind a form that
      answers the same whether it stored or refused. One was in the
      string functions, for a string with unused room past its fill
      pointer. One was the class BIT-VECTOR's row. Two were where the
      host tests did not ask: TYPEP and TYPE-OF of an array that is not
      simple. Each has a check now. I planted eleven more for the code
      that came later, and one of those needed a new host check. All 77
      are noticed.
  - **What I left.**
    - CONCATENATE makes a string of strings or a list of lists (#474,
      #331). 147 tests stop there now, where 80 did. 22 of them want a
      vector of bits. (Settled with 0.0.146 and 0.0.147, below.)
    - MAP takes no `(bit-vector 6)` (#474; it does since 0.0.147), and a
      vector of the element type NIL is no string.
    - #486 stays open for UNUSE-PACKAGE, USE-PACKAGE and
      PACKAGE-USE-LIST. 114 tests stop at one of them. (They are there
      since 0.0.150, below.)
    - #496 is new: a vector of bits takes a word for each bit.
  - DESIGN.md says what an array is and what I chose, and why.
- **CONCATENATE joins sequences of any kind** (2026-12-12, version
  0.0.146). `(concatenate 'list '(1) (vector 2))` is `(1 2)` (issue
  #331). It was `(1 . #(2))`: CONCATENATE handed its sequences to
  APPEND, and a vector became the end of a dotted list.
  - CONCATENATE takes lists, strings, vectors and vectors of bits
    together, and makes a list, a vector, a string or a vector of bits.
  - `(concatenate 'string "a" '(#\b))` is `"ab"`. Strings alone still go
    to `%string-append`, which copies each of them whole.
  - CONCATENATE is in the sequences part of lisp/boot.lisp now, where
    the host tests hold it against SBCL's own.
- **MAKE-SEQUENCE, MERGE, MAP and CONCATENATE take the same types**
  (2026-12-12, version 0.0.147). One function, `%kind`, says for all
  four what a type makes (issue #474, the first of its four ways).
  - MAP and CONCATENATE take NULL, CONS, `(string 2)`, `(bit-vector 6)`
    and `(vector * 3)` now, and hold a length in the type against what
    they make.
  - `(map '(vector character) ...)` makes a string, as MAKE-SEQUENCE
    does. It made a vector of characters.
  - MAP refuses a type before it calls its function. It called first.
  - All four still refuse `(array t (*))`, a class and an `(or ...)`.
    That is #474's second way, and #501 has it.
- **The integer functions that were missing** (2026-12-12, version
  0.0.148). `(gcd 12 18)` is 6, and `(logbitp 3 10)` is T (issue #412).
  - REALP, RATIONALP, COMPLEXP, SIGNUM, GCD, LCM, INTEGER-LENGTH,
    LOGCOUNT, LOGBITP and LOGTEST are new.
  - So are LOGANDC1, LOGANDC2, LOGORC1, LOGORC2, LOGNAND, LOGNOR and
    LOGEQV, and BOOLE with its sixteen constants.
  - NUMERATOR, DENOMINATOR and CONJUGATE answer for an integer or a
    float, as the issue asked.
  - All are Lisp, in lisp/boot.lisp.
  - An answer past the 63 bits is an ARITHMETIC-ERROR: `(gcd
    most-negative-fixnum)` and `(lcm most-positive-fixnum 2)`.
  - GCD met a bug: `(rem most-negative-fixnum -1)` is an error and
    should be 0 (#499). GCD steps around it.
  - BYTE, LDB, DPB and their five relations are #497.
- **MACRO-FUNCTION** (2026-12-12, version 0.0.149). `(macro-function
  'when)` is a function of a form and an environment, and
  `(macro-function 'car)` is NIL (issue #485).
  - `(setf (macro-function name) function)` makes a macro of a function.
  - A macro function refuses a wrong number of arguments with a
    PROGRAM-ERROR. 105 tests of the suite ask that.
  - DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER, DEFCONSTANT, LAMBDA,
    MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and HANDLER-CASE are special
    operators here, and macros in the standard. Each has a macro
    function now. `(lambda ...)` expands to `(function (lambda ...))`,
    and a form of the other eight to itself under a second name,
    `%DEFUN` for DEFUN, which is a special operator of its own.
  - MACROEXPAND-1 expands those nine now. It left them as they were.
  - MACRO-FUNCTION makes a new function at each call for a macro of
    DEFMACRO's, and takes an environment that it does not use (#438).
  - SPECIAL-OPERATOR-P is still missing (#500, there since 0.0.199).
- **A package can use another after it is made** (2026-12-12, version
  0.0.150). `(use-package "PLAY" "GAMES")` gives GAMES the external
  symbols of PLAY, and `(unuse-package "PLAY" "GAMES")` takes them away
  (issue #486).
  - USE-PACKAGE, UNUSE-PACKAGE and PACKAGE-USE-LIST are new, in C beside
    PACKAGE-USED-BY-LIST.
  - PACKAGE-ERROR is a condition, with PACKAGE-ERROR-PACKAGE. A name
    that finds no package signals it, and so does deleting a package
    that another one uses. Both were plain errors.
  - USE-PACKAGE refuses a package whose external names would mean two
    symbols in the using package. It offers no restart, and takes a list
    one package at a time.
  - IMPORT, SHADOW, UNINTERN and nine more are #498.
- **EVERY and SOME over several sequences, NOTANY and NOTEVERY**
  (2026-12-12, version 0.0.151). `(every #'< '(1 2) (vector 2 3))` is T
  (issue #328). A second sequence was an argument too many.
  - The four take any number of sequences, of any kinds together, and
    stop at the end of the shortest.
  - NOTANY and NOTEVERY are new.
  - **What the six cost together.** 0.0.146 to 0.0.151 are one commit.
    - lisp/boot.lisp has 459 functions and macros, where main has 431.
      The heap holds 903 KiB after it, where main's holds 849: 27,531
      conses for 26,052.
    - The AArch64 kernel is 775,680 bytes, 9,728 more than main's.
    - 768 functions are translated for the processor, 580 KiB of code,
      where main has 739 and 563.
    - The GC stress boot, emulated, two of each build at once: 582 and
      580 s against main's 547 and 546. It makes 100,025 collections in
      the evaluator's 735 texts, where main makes 94,801 in its 727.
    - `make test` took 810 s.
  - **What the ANSI suite says.** 14,876 of its 21,953 tests pass in
    CI's container on the Mac, where main counts 14,121: 755 more, and
    none that passed stopped passing.
    - The chapters that gained most: sequences 174,
      data-and-control-flow 147, numbers 126, misc 104 and packages 97.
    - The chapter on packages passes 216 of its 500 tests, where it
      passed 119.
    - What stands in the way of the most tests now: COPY-READTABLE
      (335), `&environment` (308, #438), an integer past 63 bits (246),
      and the suite's own lists of objects, `*MINI-UNIVERSE*` and
      `*UNIVERSE*` (418 together).
  - **How I checked the six together.**
    - tools/language.txt has 11 entries more. SBCL on the Mac, the older
      SBCL in CI's container and a kernel answer each the same.
    - The host tests have 134,150 checks under SBCL 2.6.10, and 134,142
      in CI's container. Chance calls 45 sequence functions 30,000
      times, in SBCL's version and in lisp/boot.lisp's. CONCATENATE,
      NOTANY and NOTEVERY are among the 45 now, EVERY and SOME get one
      to three sequences, and MAP gets types of bits and types with a
      length.
    - The kernel's self-test has eight texts more for the evaluator, 735
      in all, and one more for the compiler. `make sanitize` runs them
      under the sanitizers.
    - I planted 38 mistakes, one at a time, each in a copy of the tree.
      The checks noticed 36. Two hid behind a self-test text that
      answered the same either way. The text asks more now, and all 38
      are noticed.
  - **What I left.**
    - #497: BYTE, LDB, DPB and their five relations. 80 tests stop at
      one of them.
    - #498: IMPORT, SHADOW, UNINTERN and nine more package functions.
      166 tests stop at one of them, 67 at PACKAGE-NICKNAMES alone.
    - #499: `(rem most-negative-fixnum -1)` is an error.
    - #500: SPECIAL-OPERATOR-P. Nine tests. There since 0.0.199.
    - #501: the four functions that make a sequence refuse a class and
      an `(or ...)`. 12 tests.
  - DESIGN.md says what I chose for each of the six, and why.
- **A stream gives characters and forms** (2026-12-13, version 0.0.152).
  `(with-input-from-string (in "12 (a b) the rest") (list (read in)
  (read in) (read-line in)))` is `(12 (A B) "the rest")` (issue #390). A
  stream gave lines and nothing smaller.
  - READ-CHAR, UNREAD-CHAR, PEEK-CHAR, READ-CHAR-NO-HANG, LISTEN and
    CLEAR-INPUT are new. So are READ, READ-PRESERVING-WHITESPACE,
    WITH-INPUT-FROM-STRING and WITH-OPEN-STREAM.
  - They read any stream: a string's, a file's, the console's, a
    window's and a connection's.
  - MAKE-STRING-INPUT-STREAM takes a start and an end. WRITE-STRING and
    WRITE-LINE take `:start` and `:end`. WITH-OUTPUT-TO-STRING writes to
    a string of the program's that has a fill pointer.
  - READ hands the reader 512 characters at a time and on to the end of
    their line, and twice as many when the form goes on. The reader in C
    turns its whole string into UTF-8 at every call, so a long text read
    whole for each form would cost its length times its forms.
  - READ passes over a form that cannot be read. The next READ reads
    what follows it.
  - A form that reads at the prompt waits for the next line. The prompt
    forgets what the form left unread of it, and so do the debugger and
    a question.
  - STREAM-ERROR-STREAM gives the stream of an END-OF-FILE or a
    READER-ERROR. For a string that READ-FROM-STRING read, it is a
    stream of the rest of that string.
- **`*TERMINAL-IO*`, and four streams that lead to it** (2026-12-13,
  version 0.0.153). `(with-output-to-string (*standard-output*) (warn
  "low fuel") (princ "kept"))` is `"kept"`, and the warning goes to the
  terminal (issue #389). The warning was in the string.
  - `*TERMINAL-IO*`, `*DEBUG-IO*`, `*ERROR-OUTPUT*` and `*TRACE-OUTPUT*`
    are new. `*TERMINAL-IO*` holds the terminal's stream, which
    `*QUERY-IO*` held. `*QUERY-IO*` and the other three are synonym
    streams for it.
  - WARN writes to `*ERROR-OUTPUT*`, the debugger speaks on
    `*DEBUG-IO*`, and TIME writes to `*TRACE-OUTPUT*`.
  - T for a stream names `*TERMINAL-IO*`. It named `*STANDARD-OUTPUT*`.
    The T of FORMAT is `*STANDARD-OUTPUT*` as before.
  - MAKE-SYNONYM-STREAM, MAKE-TWO-WAY-STREAM and MAKE-BROADCAST-STREAM
    are new, with their accessors. So are OPEN-STREAM-P, INPUT-STREAM-P,
    OUTPUT-STREAM-P, INTERACTIVE-STREAM-P, STREAM-ELEMENT-TYPE and
    CLEAR-OUTPUT.
  - STRING-STREAM, FILE-STREAM, SYNONYM-STREAM, TWO-WAY-STREAM and
    BROADCAST-STREAM are types, and classes below STREAM.
  - A stream prints as `#<STRING-STREAM {...}>`. It printed as a
    structure, with all its text.
  - Writing to a closed stream is an error. It wrote.
  - **What the two cost together.** 0.0.152 and 0.0.153 are one commit.
    - lisp/boot.lisp has 497 functions and macros, where 0.0.151 has
      459. The heap holds 966 KiB after it, where 0.0.151's holds 903:
      29,600 conses for 27,531.
    - The AArch64 kernel is 785,920 bytes, 10,240 more than 0.0.151's.
    - 818 functions are translated for the processor, 615 KiB of code,
      where 0.0.151 has 768 and 580.
    - `make test` took 813 s.
  - **What the GC stress boot pays, and what I did about it.**
    - With the streams' texts in the evaluator's table, the evaluator's
      pass made 113,453 collections, where 0.0.151 makes 100,025 and
      main 94,801.
    - A text of that table costs a collection for every call in the
      evaluator's pass. The two passes for compiled code stop at 200 and
      at 50 collections a text, and a text of the compiler's table
      (`compilations`, kernel/lisp/lisp.c) runs in those alone. Eleven
      of the thirteen new texts are in the compiler's table, and so are
      four texts of 0.0.146 to 0.0.151: they call functions of
      lisp/boot.lisp and ask nothing new of the evaluator.
    - FORMAT called `eq` once for every string that it made, 600
      collections in one text. It asks with `if` now. `%output`,
      WRITE-STRING, WRITE-LINE and PRINT lost a call each the same way.
    - The pass makes 97,046 collections in 733 texts now.
    - Emulated, two of each build at once: 568 and 570 s against main's
      524 and 526.
    - **The sanitized kernel's stress boot is near its limit on CI.** It
      has 2,700 s. It took 2,126 s on main (0.0.145) and 2,411 s with
      0.0.151, both on 2026-12-12 on slow runners, and 1,232 s on a fast
      one. By collections and heap, 0.0.153 costs that boot 4% more than
      0.0.151: about 2,500 s on a runner that slow.
    - What that boot costs is the collections times the heap that
      lisp/boot.lisp leaves. The heap grows with every definition in
      that file: it is 966 KiB now and was 849 on main. Moving texts
      does not change that. The limit is Julio's to change (DESIGN.md,
      "Twenty-five minutes for the boot that collects at every safe
      point").
  - **What the ANSI suite says.** 15,236 of its 21,953 tests pass in
    CI's container on the Mac, where 0.0.151 counts 14,876: 360 more,
    and none that passed stopped passing.
    - The chapters that gained most: streams 230, reader 86, symbols 28,
      environment 8 and printer 5.
    - The chapter on streams passes 295 of its 803 tests, where it
      passed 65. The reader's passes 445 of its 673, where it passed
      359.
    - What stands in the way of the most tests of the chapter on streams
      now: the suite's own DEF-OPEN-TEST and DEF-OPEN-PROBE-TEST, which
      have a pathname in their lambda lists (145, #423), READ-SEQUENCE
      and WRITE-SEQUENCE (102), concatenated and echo streams (67), `#P`
      (61) and a file of bytes (26).
  - **How I checked the two together.**
    - tools/language.txt has 21 entries more. SBCL on the Mac, the older
      SBCL in CI's container and a kernel answer each the same.
    - The host tests have 134,253 checks under SBCL 2.6.10, and 134,245
      in CI's container. They run the listener and the debugger with
      forms that read, and a question with text typed ahead of it.
    - The kernel's self-test has thirteen texts more: two for the
      evaluator, 733 in all, and eleven in the compiler's table. `make
      sanitize` runs them under the sanitizers.
    - `make test` types the manual's new section at a kernel, with a
      line typed in answer to `(list (read) (read-line))`.
    - I planted 60 mistakes, one at a time, each in a copy of the tree.
      The checks noticed 58. Two passed: a part of READ that did not
      grow, and a question that kept what was typed ahead of it. A list
      of 300 lines and an `n` typed ahead of an answer notice them now,
      and all 60 are noticed.
  - **What I left.**
    - #503: concatenated and echo streams. 70 tests stop there, 67 of
      them in the chapter on streams.
    - #504: READ-SEQUENCE and WRITE-SEQUENCE. 102 tests.
    - #505: FILE-POSITION, FILE-LENGTH and FILE-STRING-LENGTH, READ-BYTE
      and WRITE-BYTE, STREAM-EXTERNAL-FORMAT, and a file that is opened
      for bytes. 55 tests. 0.0.178 has them.
    - #463: `(declare (special ...))`. 11 tests of the chapter on
      streams stop there.
    - READ-DELIMITED-LIST goes with the readtable (#460). Eight tests.
    - #506: the time that the sanitized stress boot has on CI.
  - DESIGN.md says what I chose for the two, and why.
- **A readtable says what becomes of a name's letters** (2026-12-13,
  version 0.0.154). `(let ((*readtable* (copy-readtable))) (setf
  (readtable-case *readtable*) :preserve) (read-from-string "Zebra"))`
  is `|Zebra|` (issue #460). There were no readtables.
  - `*READTABLE*`, COPY-READTABLE, READTABLEP, READTABLE-CASE with its
    SETF and the type READTABLE are new. So is READ-DELIMITED-LIST.
  - A readtable says one thing: `:UPCASE`, `:DOWNCASE`, `:PRESERVE` or
    `:INVERT`. The reader asks it for every symbol. The printer writes a
    symbol so that the same readtable reads it back.
  - Every character still means what the reader in C takes it to mean.
    That is the second of the issue's two ways, the object first.
    Since 0.0.215 a readtable says what single characters mean too.
  - WITH-STANDARD-IO-SYNTAX binds `*READTABLE*` to the standard
    readtable, which nothing changes. LOAD binds `*READTABLE*` as it
    binds `*PACKAGE*`.
  - **What it cost.**
    - lisp/boot.lisp has 503 functions and macros, where 0.0.153 has
      497. The heap holds 978 KiB after it, where 0.0.153's holds 966.
    - The AArch64 kernel is 792,576 bytes, 6,656 more than 0.0.153's.
    - `make test` took 809 s.
    - The GC stress boot's first pass, emulated, makes 96,964
      collections in 733 texts, where 0.0.153 makes 96,962: the three
      new texts are in the compiler's table.
    - Two emulated boots of each build at once take 584 and 584 s,
      against main's 532 and 532. For 0.0.153 it was 568 and 570 against
      524 and 526. By that, and by the heap, this version costs the boot
      1% more than 0.0.153.
    - CI gave 0.0.153's sanitized stress boot a fast runner: 1,095 s of
      its 2,700. #506 has what a slow one takes.
  - **What the ANSI suite says.** 15,340 of its 21,953 tests pass in
    CI's container on the Mac, where 0.0.153 counts 15,236: 104 more,
    and none that passed stopped passing.
    - The chapters that gained most: the printer's 58 (1,438 of its
      2,446 tests pass), the reader's 40 (485 of 673) and 6 of the
      symbols'.
    - Of the 484 tests that stopped at a readtable in 0.0.153, 98 pass.
      124 run to their end and print otherwise than the test wants: they
      bind `*PRINT-BASE*`, `*PRINT-RADIX*`, `*PRINT-CASE*` or
      `*PRINT-LENGTH*` (#468). 90 stop at the class PATHNAME, 51 at the
      pretty printer's functions, 30 at the six functions of #507 and 18
      at a keyword of WRITE-TO-STRING (#468).
  - **How I checked it.**
    - tools/language.txt has 14 entries more. SBCL on the Mac, the older
      SBCL in CI's container and a kernel answer each the same.
    - The kernel's self-test has three texts more, all in the compiler's
      table. `make sanitize` runs them under the sanitizers.
    - `make test` types the manual's new session at a kernel.
    - The host tests make 134,282 checks under SBCL 2.6.10 and 134,274
      under SBCL 2.6.0 in CI's container, and none fails. They ask SBCL
      the transcript from a package of their own, where one new entry
      printed a symbol with its package. That entry prints keywords now.
    - A session of the new entries at a kernel found one whose line
      broke inside a string. A kernel is typed a new line there, and the
      string had a comment in it. The string has no blank now.
    - I planted 26 mistakes, one at a time, each in a copy of the tree.
      The self-test noticed 23 and the transcript one. Two passed: a
      `(copy-readtable nil)` that copied the current readtable, and a
      `*READTABLE*` that was the standard readtable itself. The
      self-test's third text asks for both now, and notices all 26.
  - **What I left.**
    - #507: SET-MACRO-CHARACTER, GET-MACRO-CHARACTER, the three
      functions for what a `#` begins, and SET-SYNTAX-FROM-CHAR. 33
      tests stop at one of them. Settled in 0.0.215.
    - #468: `*PRINT-CASE*` and the other variables of the printer. The
      printer writes a name as `*PRINT-CASE*` would at `:UPCASE`.
  - DESIGN.md says what I chose for readtables, and why.
- **Seventy-five minutes for the sanitized boot that collects at every
  safe point** (2026-12-13, issue #506; the system is as it was). Julio
  chose more time over a smaller world for the evaluator.
  - The boot's line in the Makefile has `TIMEOUT=1500` for both kernels.
    The kernel that checks itself had 900 there. With the three times
    that its boots are given (`PATIENCE`) that is 4,500 s, for 2,700.
  - The sanitizers' job has ninety minutes, for sixty.
  - Why: the boot took 2,411 s of its 2,700 on a slow runner at
    0.0.151, and 2,126 s on main the same day. By collections and heap
    it takes about 2,530 s at 0.0.154 on such a runner. Fast runners
    take half: 909 s at 0.0.154.
  - DESIGN.md has what was decided, and what was not built.
- **The printer goes by its variables, and the reader by `*READ-BASE*`**
  (2026-12-13, version 0.0.155). `(let ((*print-base* 16) (*print-radix*
  t)) (prin1-to-string '(255 face)))` is `"(#xFF |FACE|)"` (issue #468).
  The printer had no variables. It wrote every object as the standard's
  values of them ask.
  - Ten variables are new: `*PRINT-ESCAPE*`, `*PRINT-READABLY*`,
    `*PRINT-BASE*`, `*PRINT-RADIX*`, `*PRINT-CASE*`, `*PRINT-GENSYM*`,
    `*PRINT-ARRAY*`, `*PRINT-LEVEL*`, `*PRINT-LENGTH*` and
    `*READ-BASE*`. So are the condition PRINT-NOT-READABLE and
    PRINT-NOT-READABLE-OBJECT.
  - Each variable came with the code that reads it. That is the first of
    the issue's three ways.
  - WRITE and WRITE-TO-STRING take a keyword for each of the nine.
    PRIN1, PRINC, PRINT, FORMAT and the prompt write by the variables
    too.
  - `~X`, `~O`, `~B` and `~nR` write the integers inside a list in their
    own base: `(format nil "~X" '(255 ten))` is `"(FF TEN)"` (#203).
    `~W` writes as WRITE does.
  - The printer calls a method of PRINT-OBJECT with the nine bound to
    how it wrote at that object. `*PRINT-ESCAPE*` tells the method
    whether it writes for a person (#301).
  - WITH-STANDARD-IO-SYNTAX binds fourteen of the standard's twenty-one
    variables. `*PRINT-READABLY*` is true inside it, as the standard
    says. So `(with-standard-io-syntax (prin1-to-string #'car))` signals
    PRINT-NOT-READABLE, where it gave `"#<FUNCTION CAR>"`.
  - Printing a structure that holds itself no longer overflows the
    kernel's stack (#508). The printer writes `#` for a structure that
    lies 64 deep.
  - **Three things keep the standard's values**, whatever a program
    sets.
    - The words of a condition. The system makes them when it makes the
      condition.
    - The debugger's own lines. A form that you type there prints by the
      variables.
    - The keys of saved definitions and the account for the next system
      (lisp/system.lisp).
  - **What it cost.**
    - lisp/boot.lisp has 506 functions and macros, where 0.0.154 has
      503. The heap holds 1,001 KiB after it, where 0.0.154's holds 978.
    - The AArch64 kernel is 818,176 bytes, 25,600 more than 0.0.154's.
    - `make test` took 816 s.
    - The GC stress boot's first pass, emulated, makes 97,043
      collections in 733 texts, where 0.0.154 makes 96,964: the sixteen
      new texts are in the compiler's table.
    - Two emulated boots of each build at once take 562 and 557 s,
      against main's 501 and 504. For 0.0.154 it was 584 and 584 against
      532 and 532. That is 11% more than main, where 0.0.154 took 10%
      more. CI's sanitized boot has 4,500 s since #506.
  - **What the ANSI suite says.** 15,649 of its 21,953 tests pass in
    CI's container on the Mac, where 0.0.154 counts 15,340: 309 more.
    None that passed stopped passing.
    - The chapters that gained most: the printer's 284 (1,722 of its
      2,446 tests pass), 12 of the symbols' and the reader's 10 (495 of
      673).
    - Of the 166 tests of the printer's chapter that ran to their end in
      0.0.154 and printed otherwise than the test wants, 136 pass. Of
      the 148 that stopped at a keyword of WRITE or WRITE-TO-STRING, 139
      pass. 724 of the chapter's tests still do not pass: 326 stop at
      the pretty printer (#201), 132 at an integer past a fixnum, 69 at
      a ratio, and 54 at the suite's list of every kind of object, which
      it cannot make here.
  - **How I checked it.**
    - tools/language.txt has 20 entries more. SBCL on the Mac, the older
      SBCL in CI's container and a kernel answer each the same.
    - The kernel's self-test has sixteen texts more, all in the
      compiler's table. `make sanitize` runs them under the sanitizers.
    - `make test` types the manual's new session at a kernel.
      tools/session.txt enters the debugger while `*PRINT-READABLY*` is
      true and the base is 16.
    - The host tests make 134,353 checks under SBCL 2.6.10 and 134,345
      under SBCL 2.6.0 in CI's container, and none fails.
    - I planted 71 mistakes, one at a time, each in a copy of the tree.
      The checks noticed 62. Nine passed, and DESIGN.md names them. The
      checks ask more now, and notice all 71.
  - **Where it differs from SBCL.**
    - A variable takes any value, and the printer counts a wrong one as
      the standard's. SBCL refuses the binding. WRITE's keywords refuse
      a wrong value here too.
    - The printer refuses a text before it writes any of it. SBCL writes
      the part before the object.
    - A condition's words keep the standard's values. SBCL makes them
      when it prints the condition, by the values of that moment.
    - A name that could be a number in base ten gets bars in every base:
      `|7|` under base 2, where SBCL writes `7`.
    - Under base 16 a name of hex digits and one more letter gets bars:
      `|DEEP|`. SBCL writes `DEEP` without them and `|BEG|` with them.
    - An array below the last level is `#`, as the standard says. SBCL
      writes `#2A#`.
    - Under `*PRINT-READABLY*` the printer refuses a hash table. SBCL
      writes `#.(MAKE-HASH-TABLE)`.
  - **What I left.**
    - #509: the system writes a definition down as you typed it. One
      that you type while `*READ-BASE*` is 8 means something else after
      a restart.
    - #510: a `setq` of `*READ-BASE*` at a prompt reaches the files that
      the system loads for itself. Jaid fails to start then.
    - `*PRINT-CIRCLE*` is #439 (done in 0.0.229), `*READ-DEFAULT-FLOAT-FORMAT*` is #408,
      and the pretty printer's five variables are #201. The suite has
      170 tests that name one of the seven and do not pass.
  - DESIGN.md says what I chose for the printer's variables, and why.
- **A macro can ask where its form stands** (2026-12-13, version
  0.0.156). `(defmacro meaning (form &environment e) `'(,(macroexpand-1
  form e)))` sees the macros of a MACROLET around its call (issue
  #438). The evaluator refused `&environment` by name.
  - A macro asks with `&environment` at the top of its lambda list.
    MACROEXPAND-1, MACROEXPAND and MACRO-FUNCTION take what it gets.
  - A macro's function takes a form and an environment, as the
    standard says. `(funcall (macro-function 'when) form nil)` works.
  - SETF, INCF, DECF, PUSH, PUSHNEW, POP, PSETF, ROTATEF, SHIFTF and
    REMF take a place that is a call of a local macro or a name of
    SYMBOL-MACROLET, and write the place that it expands to (#278).
  - A function or a macro of FLET, LABELS or MACROLET hides the writer
    that SETF knows for its name. SETF expands the macro's call, and
    writes the function's place with `(setf name)`.
  - RESTART-CASE sees a local macro that comes to a call of ERROR, and
    offers its restarts to that condition.
  - A macro of MACROLET in compiled code sees the macros and the symbol
    macros around it.
  - CONSTANTP, TYPEP and FIND-CLASS take an environment and do not look
    at it. Anything else in that place is a TYPE-ERROR.
- **A declaration can make a name special** (2026-12-13, version
  0.0.157). `(let ((*level* 2)) (declare (special *level*)) (level))`
  binds `*level*` dynamically for the body, where `level` reads it
  (issue #463). The evaluator refused the declaration by name.
  - `(declare (special name))` in a LET, a LAMBDA, a DEFUN, LOCALLY and
    every other body binds the name dynamically there, or makes the
    name mean the dynamic variable.
  - PROGV binds a list of symbols that is worked out when it runs.
  - DOLIST, DOTIMES, DO and DO* take a declaration about their
    variables. A tag in the body of DOLIST or DOTIMES is one to GO to.
  - SYMBOL-MACROLET refuses a name that its body declares special, with
    a PROGRAM-ERROR.
  - **What the two cost.**
    - lisp/boot.lisp has 560 functions and macros, where 0.0.155 has
      555. The heap holds 1,008 KiB after it, where 0.0.155's holds
      1,001.
    - The AArch64 kernel is 834,048 bytes, 15,872 more than 0.0.155's.
    - `make test` took 824 s.
    - A function still calls itself 3,454 deep walked, 5,645 compiled
      and 16,379 as code for the processor.
    - The GC stress boot's first pass, emulated, makes 103,299
      collections in 737 texts, where 0.0.155 makes 97,040 in 733.
    - Two emulated boots of each build at once take 638 s each,
      against main's 614 and 616: 4% more, where 0.0.155 took 11% more.
      CI's sanitized boot has 4,500 s since #506.
  - **What the ANSI suite says.** 16,110 of its 21,953 tests pass in
    CI's container on the Mac, where 0.0.155 counts 15,649: 461 more.
    None that passed stopped passing.
    - What still stops the tests that name an environment or a special
      declaration is an operator that is not there: PROG, CCASE,
      DEFINE-SETF-EXPANDER, DEFINE-MODIFY-MACRO, DEFINE-COMPILER-MACRO.
    - The suite's largest causes now: 278 tests stop at an integer past
      a fixnum, 196 at a ratio and 186 at a complex number.
  - **How I checked the two together.**
    - tools/language.txt has 50 entries more. SBCL and a kernel answer
      each the same, compiled and walked.
    - The kernel's self-test has five texts more. `make sanitize` runs
      them under the sanitizers.
    - `make test` types the manual's new session at a kernel.
    - The host tests make 134,476 checks under SBCL 2.6.10 and 134,468
      under SBCL 2.6.0 in CI's container, and none fails.
    - I planted 100 mistakes in the new code, one at a time, and ran
      the self-test, the transcripts and the host tests on each. The
      first round passed 27 of them: nine in the evaluator's special
      declarations, three in what an environment shows, four in what C
      refuses, six in the compiler and five in lisp/boot.lisp. The
      fifth text and 18 of the entries are for those. A second round
      found each of the 100 noticed by what the repository runs.
  - **Where the two differ from SBCL.**
    - At the top level a macro gets NIL for its environment. SBCL hands
      it an object there.
    - A walked macro of MACROLET sees the variables and functions
      around it. The standard leaves that undefined.
  - **What I left.**
    - #511: DEFINE-SYMBOL-MACRO (four tests of the suite).
    - #512: `*MACROEXPAND-HOOK*` (one test).
    - #513: DEFINE-SETF-EXPANDER, GET-SETF-EXPANSION,
      DEFINE-MODIFY-MACRO and the long form of DEFSETF (32 tests).
    - #514: compiler macros (18 tests).
    - #515: PROG and PROG* (28 tests; there since 0.0.194).
    - #516: `()` is refused where a lambda list takes a list apart.
    - CCASE and CTYPECASE are #435 already.
  - DESIGN.md says what I chose for the two, and why.
- **An integer is as long as it needs to be** (2026-12-14, version
  0.0.158). `(expt 2 100)` is 1267650600228229401496703205376, and
  `(fact 21)` is 51090942171709440000. Both were an ARITHMETIC-ERROR:
  an integer had 62 bits and a sign. Julio asked for bignums, without
  an issue.
  - An integer that fits a word is a fixnum, as before. A longer one is
    a bignum, an object in the heap. `+`, `-`, `*`, FLOOR, TRUNCATE,
    MOD, REM, the comparisons, ABS, ASH, the LOG functions, GCD, LCM,
    ISQRT, INTEGER-LENGTH and EXPT take both, and give whichever the
    answer is.
  - The reader takes an integer of any number of digits, in any base,
    and the printer writes one. A name and a float keep the reader's
    255 characters. #242 asked for a test of that limit, and the
    self-test has five rows for it.
  - EQL, EQUAL, EQUALP, CASE and the hash tables compare two bignums as
    numbers. EQ does not: they are two objects.
  - FLOAT gives the nearest float to a bignum. A comparison of an
    integer with a float rounds nothing. FLOOR and TRUNCATE of a float
    give an integer of any length.
  - BIGNUM is a class below INTEGER, beside FIXNUM (#265). TYPE-OF says
    `(INTEGER 4611686018427387904)` of a bignum above zero and BIGNUM
    of one below, as SBCL does. `(integer 0)` and `(unsigned-byte 64)`
    are exact types.
  - `(rem most-negative-fixnum -1)` is 0 (#499), `(abs
    most-negative-fixnum)` is 4611686018427387904, and GCD and LCM
    answer past the fixnums.
  - PARSE-INTEGER, FORMAT's `~D`, `~B`, `~O`, `~X` and `~R`, RANDOM and
    GENSYM's counter take an integer of any length.
  - `clara.unsafe:memory-64` reads and writes all 64 bits.
  - **What it costs.**
    - lisp/boot.lisp has 558 functions and macros, where 0.0.157 has
      560: INTEGER-LENGTH and the loop of GCD are in C now. The heap
      holds 1,007 KiB after it, where 0.0.157's holds 1,008.
    - The AArch64 kernel is 902,656 bytes, 68,608 more than 0.0.157's.
    - `make test` took 852 s, where 0.0.157's took 824.
    - A function still calls itself 3,454 deep walked, 5,645 compiled
      and 16,379 as code for the processor.
    - The self-test in C leaves 2.7 MiB for the first collection of
      every boot.
    - The GC stress boot's first pass, emulated, makes 103,874
      collections in 745 texts, where 0.0.157 makes 103,299 in 737.
    - Two emulated boots of each build at once take 651 s and 652 s,
      against main's 622 and 629: 4% more, as 0.0.157 took. Small jobs
      of mine ran beside all four. CI's sanitized boot has 4,500 s
      since #506.
  - **What the ANSI suite says.** 16,365 of its 21,953 tests pass in
    CI's container on the Mac, where 0.0.157 counts 16,110.
    - 256 tests pass that did not: 121 in the chapter on the printer,
      88 in the one on numbers, and the rest in ten others.
    - One test that passed does not: BIGNUM-AND-RATIO-ARE-DISJOINT. The
      suite asks SUBTYPEP there only when one of the two names is a
      class. Neither was, so the test passed without a question. BIGNUM
      is a class now, the suite asks, and RATIO is none until #282.
    - CI's ANSI job holds a run against main's last one, so it fails
      on this commit for that one test. The ratios come next in the
      same pull request.
    - The suite's largest causes now: 196 tests stop at a ratio, 100 at
      the function COMPLEX and 97 at `#C`.
  - **How I checked it.**
    - The kernel has a self-test in C for the new integers. It makes
      470 pairs of them by a chance that is the same at every boot, and
      holds each sum against the others by rules: `(a + b) - b` is `a`,
      a quotient times its divisor and what is left over are the
      dividend, the digits of `a` spell `a`. It runs at every boot and
      under the sanitizers.
    - I planted 55 mistakes in kernel/lisp/integer.c, one at a time.
      The self-test stops the boot at 53. The other two change no
      answer.
    - A scratch tool asked a build 12,000 questions that chance wrote
      and compared the answers with Python's integers. None differed.
    - tools/language.txt has 56 entries more. SBCL and a kernel answer
      each the same, compiled and walked.
    - The kernel's self-test has 15 texts more for the reader and the
      printer, eight more for the evaluator and six more for the
      compiler alone. `make sanitize` runs them under the sanitizers.
    - `make test` types the manual's new session at a kernel.
    - The host tests make 134,535 checks under SBCL 2.6.10 and 134,527
      under SBCL 2.6.0 in CI's container, and none fails.
    - One run of `make test` hung in the boot `aarch64-trial`: QEMU did
      not come back from a reset, and tools/boottest.sh waited for it
      without a limit (#522). The kernel has no part in that. The
      runs before and after passed.
  - **Where it differs from SBCL.**
    - `(expt 3 (expt 2 70))` and `(ash 1 (expt 2 70))` are a
      STORAGE-CONDITION here, at once. SBCL signals a SIMPLE-ERROR.
    - `(code-char (expt 2 70))` and `(ash 0 (expt 2 70))` are NIL and 0
      here. SBCL refuses both.
    - A bignum where a count or an index goes gets the answer that the
      largest fixnum gets, which is NIL in places where SBCL signals a
      TYPE-ERROR.
  - **What I left.**
    - #518: a sum on very long integers holds the machine, and Ctrl-C
      does not stop it. A product of two integers of a million digits
      takes 7 seconds.
    - #519: a million digits take seconds to multiply and most of a
      minute to print. SBCL takes a fifth of that, or less.
    - #520: a name or a float of more than 255 characters is refused.
    - #521: `#*` with more than 255 bits is printed and not read back.
      Main has that too.
    - Ratios are #282 and complex numbers #437.
  - DESIGN.md says what I chose, and why.
- **A division that does not come out even gives a ratio** (2026-12-14,
  version 0.0.159). `(/ 7 2)` is 7/2, `1/2` is read and written, and
  `(expt 2 -3)` is 1/8. All three were errors. Julio's issue #282, which
  the microGPT of #280 came upon: `(- 1 (/ step steps))` is 999/1000 now.
  - A ratio is two integers of any length with no divisor in common, an
    object in the heap. `+`, `-`, `*`, `/`, the comparisons, MAX, MIN,
    ABS, SIGNUM, FLOOR, TRUNCATE, MOD and REM take one, and a sum of
    rationals is exact.
  - NUMERATOR, DENOMINATOR and RATIONALP know it. RATIONAL gives the
    rational that a float is, and RATIONALIZE the simplest one that the
    float stands for: `(rational 0.1)` is 13421773/134217728 and
    `(rationalize 0.1)` is 1/10.
  - A ratio that meets a float in a sum is made the nearest float of
    that kind. A comparison rounds nothing: a third is not 0.33333334.
  - EXPT of a rational to an integer is exact. SQRT, EXP, LOG, SIN, COS
    and TAN take a ratio, and so does a power: `(expt 4 1/2)` is 2.0.
  - The reader takes a ratio in any base, `#x1/A`, and of any number of
    digits. `1/0` fails the read. The printer writes one in
    `*PRINT-BASE*`, and with `*PRINT-RADIX*` as `#x1/A` or `#10r1/2`.
  - EQL, EQUAL, CASE and the hash tables compare two ratios as numbers.
    EQUALP says that 1/2 and 0.5 are the same.
  - RATIO is a class below RATIONAL, beside INTEGER, and a type. A range
    takes a ratio for an end: `(rational 1/3 2/3)`.
  - LOG of an integer or a ratio goes by the steps of SBCL 2.6.10 now.
    `(log 5134327459162675120 2d0)` ended in 79 on 0.0.158, where SBCL
    has 795.
  - **What it costs.**
    - boot.lisp has 555 functions and macros, where 0.0.158's has 558:
      RATIONALP, NUMERATOR and DENOMINATOR are primitives now. The heap
      holds 1,006 KiB after it, where 0.0.158's holds 1,007.
    - The AArch64 kernel is 939,008 bytes, 36,352 more than 0.0.158's.
    - `make test` took 868 s, where 0.0.158's took 852.
    - A function calls itself 3,453 deep walked, where it went 3,454,
      and 5,645 deep compiled and 16,379 as code for the processor, as
      it did.
    - The GC stress boot's first pass, emulated, makes 104,079
      collections in 748 texts, where 0.0.158 makes 103,874 in 745.
    - A collection took 30% longer where the machine is emulated, until
      I found why. RATIO is the sixteenth type of object, and with it
      the compiler wrote the collector's switch over the types as a
      jump through a table of addresses, which QEMU's emulator looks up
      every time. The GC stress boot took 962 s emulated, against
      main's 774 and 777. Where the Mac runs the machine itself it took
      79 and 80 s, against main's 75 and 76, so nothing showed there.
    - The collector reads how long an object is from a table now
      (kernel/lisp/heap.c). 300 collections take 1,260 to 1,310 ms
      emulated, where main's take 1,440 to 1,460.
    - Two emulated boots of each build at once take 723 s and 724 s
      now, against main's 794 and 794: 9% less, with 8% more
      collections to make. CI's sanitized boot has 4,500 s since #506.
  - **What the ANSI suite says.** 16,611 of its 21,953 tests pass in
    CI's container on the Mac, where 0.0.158 counts 16,365.
    - 246 tests pass that did not: 92 in the chapter on numbers, 53 in
      the one on objects, 24 in the one on types and classes, and the
      rest in nine others.
    - None that passed on 0.0.158 stopped.
      BIGNUM-AND-RATIO-ARE-DISJOINT passes again, so CI's ANSI job has
      nothing to hold against this commit.
    - Of the numbers, the suite's largest causes now are the complex
      ones: 122 tests stop at `#C`, 117 at the function COMPLEX and 50
      at the class COMPLEX (#437).
  - **How I checked it.**
    - The kernel has a self-test in C for the rationals. It holds 405
      pairs against rules: `(a + b) - b` is `a`, `(a / b) * b` is `a`,
      the float of `a` is no further from it than the floats on either
      side. It runs at every boot and under the sanitizers.
    - I planted 68 mistakes in the code for ratios, one at a time. The
      self-tests at the start of a boot stop 40, and the evaluator's
      and the compiler's texts stop 25. Three change no answer. Four
      passed at first, in EQUALP and in LOG close to 1, and the texts
      ask for those now.
    - A scratch tool asked a build 14,000 questions that chance wrote
      and compared the answers with Python's fractions. None differed.
    - tools/language.txt has 215 entries more. SBCL 2.6.10, SBCL 2.6.0
      and a kernel answer each the same, compiled and walked.
    - The kernel's self-test has 18 texts more for the reader and the
      printer and seven more that the reader refuses, three more for
      the evaluator and six more for the compiler alone. `make sanitize`
      runs them under the sanitizers.
    - `make test` types the manual's session at a kernel, where the
      text that the reader refuses is `1/0` now.
    - The host tests make 134,756 checks under SBCL 2.6.10 and 134,748
      under SBCL 2.6.0 in CI's container, and none fails.
  - **Where it differs from SBCL.**
    - `(sqrt -1/4)`, `(log -1/2)` and `(expt -8 1/3)` are errors here
      and complex numbers there (#437).
    - SUBTYPEP says "not known" of two ranges of rationals, where SBCL
      is certain (#304).
    - `(typep 0.5 '(single-float 1/3))` is T here. SBCL refuses that
      end (#524).
    - ARITHMETIC-ERROR-OPERATION and ARITHMETIC-ERROR-OPERANDS are not
      there (#523).
  - **What I left.**
    - #523: ARITHMETIC-ERROR-OPERATION and
      ARITHMETIC-ERROR-OPERANDS.
    - #524: a range of SINGLE-FLOAT or DOUBLE-FLOAT takes an end
      that SBCL refuses.
    - #409 and #209: SLEEP takes whole seconds, and a time zone is a
      whole number of hours. A ratio can say both now (#209, done in
      0.0.312).
    - Complex numbers are #437.
  - DESIGN.md says what I chose, and why ("Ratios").
- **The square root of -4 is a complex number** (2026-12-14, version
  0.0.160). `(sqrt -4)` is `#C(0.0 2.0)`, `#C(1 2)` is read and written,
  and `(* #C(0 1) #C(0 1))` is -1. All three were errors. Julio's issue
  #437.
  - A complex number is a real part and an imaginary one: two rationals,
    two single floats or two double floats, an object in the heap.
    `(complex 1 2)` makes one, and of two rationals with nothing
    imaginary it gives the rational itself: `(complex 1 0)` is 1.
  - `+`, `-`, `*`, `/`, `=` and ZEROP take one, and a sum of complex
    numbers with rational parts is exact. What puts numbers in an order
    wants a real number: `<`, MAX, FLOOR and FLOAT refuse one.
  - REALPART, IMAGPART, CONJUGATE, PHASE, CIS, COMPLEXP and REALP know
    it. ABS says how far one is from zero, and SIGNUM gives the number
    at its angle that is 1 away from zero.
  - SQRT, LOG, EXP and EXPT take complex numbers and give them: `(log
    -1)` is `#C(0.0 3.1415927)` and `(expt -8 1/3)` is `#C(1.0
    1.7320508)`. A complex number with rational parts to an integer is
    exact: `(expt #C(0 1) 2)` is -1.
  - The steps are those of SBCL 2.6.10, so a single float comes out as
    SBCL's does.
  - EQL and EQUAL compare two complex numbers part by part. EQUALP says
    that `#C(1 2)` and `#C(1.0 2.0)` are the same number.
  - COMPLEX is a class below NUMBER, beside REAL, and `(complex
    single-float)` is a type. TYPE-OF says `(COMPLEX RATIONAL)` of
    `#C(1 2)`. UPGRADED-COMPLEX-PART-TYPE is new, and COERCE makes a
    complex number.
  - **What it costs.**
    - boot.lisp has 556 functions and macros, where 0.0.159's has 555.
      The heap holds 1,017 KiB after it, where 0.0.159's holds 1,006.
    - The AArch64 kernel is 959,488 bytes, 20,480 more than 0.0.159's.
    - `make test` took 864 s, where 0.0.159's took 868.
    - A function calls itself 3,453 deep walked, 5,645 deep compiled
      and 16,379 as code for the processor, as it did.
    - COMPLEX is the seventeenth type of object. The collector reads
      its length from the table that 0.0.159 brought, and has no jump
      through a table of addresses.
    - The GC stress boot's first pass, emulated, makes 105,696
      collections in 767 texts, where 0.0.159 makes 104,079 in 748.
      Two emulated boots of each build at once take 769 s and 777 s,
      against main's 828 and 829: 7% less, with 9% more collections
      to make.
  - **What the ANSI suite says.**
    - 16,903 of its 21,953 tests pass in CI's container on the Mac,
      where 0.0.159 counts 16,611.
    - 292 tests pass that did not: 162 in the chapter on numbers, 38 in
      `misc`, 24 in the one on objects, 16 each in those on sequences
      and on types and classes, and the rest in seven others. None that
      passed on 0.0.159 stopped.
    - Of the numbers, the suite's largest causes now are the limits of
      the floats (107 tests stop at five constants, #407), what takes a
      float apart (68 at FLOAT-RADIX, #406, there since 0.0.181), BYTE
      (45, #497), ROUND and
      CEILING (35, #405) and ATAN and ASIN (30, #415, there since
      0.0.182).
  - **How I checked it.**
    - The kernel's self-test has 20 texts more for the evaluator, 12
      for the reader and the printer, and seven that the reader
      refuses. `make sanitize` runs them under the sanitizers.
    - I planted 76 mistakes in the code for complex numbers, one at a
      time. The self-test stopped 50 and tools/language.txt 12. 14
      passed at first, in EQUALP and its table, the sign of a zero, and
      numbers too large or too small for their squares. Five texts ask
      for those now and stop 11. Three change no answer.
    - A scratch tool wrote 8,000 questions and SBCL 2.6.10 answered
      them. All 4,000 with rational parts or single floats agree. Of
      the 4,000 with double floats 39 differ, each in the last digit of
      a double float.
    - tools/language.txt has 20 entries more. SBCL 2.6.10, SBCL 2.6.0
      and a kernel answer each the same, compiled and walked.
    - The host tests make 134,795 checks under SBCL 2.6.10 and 134,787
      under SBCL 2.6.0 in CI's container, and none fails.
  - **Where it differs from SBCL.**
    - SIN, COS and TAN refuse a complex number (#525). SBCL has them,
      by the hyperbolic functions, which are #415. (Both are there
      since 0.0.182.)
    - The class of `#C(1.0 2.0)` is COMPLEX here. SBCL has classes of
      its own below COMPLEX for the two kinds of floats.
    - SUBTYPEP says "not known" of `(subtypep 'complex '(member #C(1
      2)))`, where SBCL is certain that it is not. It is never certain
      of a wrong answer.
    - A double float of SQRT, LOG, EXP, EXPT, ABS, CIS or PHASE can
      differ from SBCL's in its last digit, since SBCL has what the C
      library of its computer says.
    - `#2C(1 2)` is refused. SBCL reads it as `#C(1 2)`.
  - **What I left.**
    - #525: SIN, COS and TAN of a complex number (there since 0.0.182).
    - ASIN, ACOS, ATAN and the hyperbolic functions are #415 (there
      since 0.0.182). float.c has the arc tangent of two numbers now,
      for PHASE.
    - ROUND and CEILING are #405, and `*READ-DEFAULT-FLOAT-FORMAT*`
      is #408.
  - MAX and MIN refuse a lone argument that is no real number. `(max
    'a)` was A.
  - DESIGN.md says what I chose, and why ("Complex numbers").
- **A type of condition says what a key is when none is given**
  (2026-12-14, version 0.0.161). `(define-condition low-ink (error)
  ((left :initarg :left)) (:default-initargs :left 0))` was refused.
  Julio's issue #303.
  - A `low-ink` that is made without `:left` has 0. MAKE-CONDITION,
    ERROR, SIGNAL, WARN and CERROR all give it.
  - The form is evaluated each time such a condition is made. A type
    below can say another, and then the form above is not evaluated.
  - A key that fills no slot is refused when a condition is made, as
    MAKE-CONDITION refuses one that is given. SBCL passes over both.
  - The evaluator's self-test has three texts more, and
    tools/language.txt ten entries more that SBCL answers the same.
  - DESIGN.md says what I chose, and why ("Default initargs of a
    condition").
- **A parameter of DEFTYPE can take a list apart** (2026-12-14, version
  0.0.162). `(deftype pair-of ((first second)) (list 'cons first
  second))` was an error, and `(pair-of (integer string))` is a cons of
  an integer and a string now. Julio's issue #307.
  - The parameters of DEFTYPE are a macro's: a list among them takes
    an argument apart, and `&key`, `&aux`, `&body`, `&whole` and
    `&environment` are taken.
  - A parameter that can be left out is `*` when it is, inside a list
    as well, as in SBCL.
  - DEFTYPE binds them with DESTRUCTURING-BIND, so the wrong number of
    arguments is that form's error.
  - **What the two cost.** boot.lisp has 557 functions and macros, where
    0.0.160's has 556, and the heap holds 1,023 KiB after it, where
    0.0.160's holds 1,017. The AArch64 kernel is 961,024 bytes, 1,536
    more. `make test` took 869 s, where 0.0.160's took 864. A function
    calls itself as deep as it did.
    - The GC stress boot's first pass makes 120,913 collections in 770
      texts, where 0.0.160 makes 105,696 in 767. Of the 15,217 more,
      the three new texts make 5,961. MAKE-CONDITION makes 7,099 in the
      texts that were there: it asks the types above a condition's own
      for their defaults each time one is made. DEFINE-CONDITION's
      longer expansion makes the other 2,150. DESIGN.md says what I
      tried against the 7,099.
    - Two emulated boots of each build at once take 847 s and 862 s,
      against main's 878 and 881: 3% less than main, where 0.0.160 was
      7% less.
  - **What the ANSI suite says.** 16,953 of its 21,953 tests pass in
    CI's container on the Mac, where 0.0.160 counts 16,903. The 50 that
    pass now are in the chapter on conditions: the suite defines three
    of its conditions with `:default-initargs`. None that passed on
    0.0.159 stopped.
  - **How I checked them.**
    - The evaluator's self-test has three texts more, for the
      defaults. `make sanitize` runs them under the sanitizers.
    - tools/language.txt has 41 entries more: ten for the defaults and
      31 for DEFTYPE. SBCL 2.6.10, SBCL 2.6.0 and a kernel answer each
      the same, compiled and walked.
    - The host tests make 134,848 checks under SBCL 2.6.10 and 134,840
      under SBCL 2.6.0 in CI's container, and none fails. Eleven are
      new, for DEFTYPE.
    - I planted 14 mistakes, one at a time. The self-test stopped six
      and tools/language.txt six. Two passed: an entry asks for one
      now, and the other changes no answer.
    - `make test` failed once. An entry of mine in tools/language.txt
      used `*tally*`, which tools/session.txt has as a hash table in
      the world that the session of the transcripts starts from. The
      entry says `*inked*` now.
  - DESIGN.md says what I chose, and why.
- **Jaid loads a Lisp file** (2026-12-14, version 0.0.163). Ctrl-L in
  Jaid loads the file that is picked, when its name ends in `.lisp`, as
  `load` at a prompt would. Julio's issue #247.
  - The last row says that the file is loaded, or what went wrong in
    it. A directory and a file of another kind are not loaded, and the
    row says so.
  - LOAD has a thread of its own, as the forms of Emma's Ctrl-E have.
    Ctrl-C stops a file that does not end, and so does the close box,
    after which the window closes. Any other key is dropped meanwhile.
  - What the file prints goes to the console, as with Ctrl-E.
- **A file gets another name** (2026-12-14, version 0.0.164).
  `(rename-file "/notes.txt" "list.txt")` renames a file, and Ctrl-N in
  Jaid asks for the new name of the file that is picked. The manual
  said "A file cannot be renamed". Julio's issue #105.
  - RENAME-FILE is the language's, and lisp/fat.lisp does it
    (`clara.fat:move-file`): the file gets a new entry for the clusters
    that it has, and then the old entry is deleted. Nothing is copied,
    so a file of any size is renamed at once.
  - A new name without a directory is in the directory of the old one.
    With one, the file goes into that directory, on the same volume. A
    directory is renamed where it is.
  - Where there is something of the new name already, nothing is
    renamed. The file's own name in other letters is a new name.
  - In Jaid the last row asks, with the name that the file has to begin
    with. What is typed goes behind it, Backspace takes the last
    character away, Ctrl-V adds what was copied last, Enter renames,
    and Escape leaves the file as it was.
  - **What the two cost.** boot.lisp has 558 functions and macros,
    where 0.0.162's has 557, and the heap holds 1,027 KiB after it,
    where 0.0.162's holds 1,023. The kernel is as large as it was.
    `make test` took 883 s, where 0.0.162's took 869. The GC
    stress boot's first pass makes 120,905 collections, where
    0.0.162's makes 120,906.
  - **How I checked the two together.**
    - The host tests make 134,990 checks under SBCL 2.6.10 and
      134,982 under SBCL 2.6.0 in CI's container, and none fails.
      142 are new: MOVE-FILE on volumes of the kinds 12, 16 and
      32, a disk that stops at every request of a rename, and the two
      keys.
    - A disk that stops while a file is renamed leaves the file under
      the old name, under the new one or under both, at each of the
      requests that the three renames of that test make.
    - tools/session.txt has 18 entries more. The machines of `make
      test` type them on volumes of the three kinds: RENAME-FILE at a
      prompt, and Ctrl-L and Ctrl-N in a window of Jaid's.
      tools/volumes.txt has two more, for a second volume.
    - The manual's session renames a file at a kernel.
    - `make test` passes in 883 s, and `make sanitize` in
      108 s.
    - The ANSI suite passes 16,955 of its 21,953 tests in CI's
      container, two more than 0.0.162: RENAME-FILE.ERROR.1 and
      SYMBOL-RENAME-FILE. None that passed stopped.
    - I planted 32 mistakes in lisp/fat.lisp, lisp/boot.lisp and
      lisp/jaid.lisp, one at a time. The host tests stopped 28 and the
      kernel's sessions four. Two passed at first: a window that gets
      another size while a file loads, and a file that Ctrl-N names as
      it is named, in other letters. A host check and an entry of
      tools/session.txt ask for those now.
    - One run of the host tests failed in the stand-in for threads
      (lisp/host/clara.lisp): MAKE-THREAD puts a thread on the list
      before SBCL has one for it, and THREAD-ALIVE-P of such a thread
      was an error. It says that the thread is alive now.
  - **What I left.**
    - Jaid still moves a file on its own volume by copying it (issue
      #526).
    - Jaid renames no directory (issue #527), and RENAME-FILE
      keeps a directory in the directory that it is in (issue
      #528).
    - Emma loses a click on its close box while Ctrl-E runs forms
      (issue #529). I found that when I wrote Jaid's loop, which
      takes the click.
    - What a loaded file prints goes to the serial port (issue #391).
  - DESIGN.md says what I chose, and why ("Jaid loads a file, and a
    file gets another name").
- **The bar has the title of every window** (2026-12-14, version
  0.0.165). The bar had the titles of the windows that were minimized.
  It has the title of every window now, and a click on one brings its
  window to the top, however many windows lie over it. Julio's issue
  #419.
  - The titles stand in the order in which the windows were opened. A
    title stays where it is while the windows come to the top and leave
    it.
  - The title of the window that has the focus stands on the lit ground
    of its band, and in its letters. The titles of the other windows on
    the screen stand on the dim ground, and the title of a window that
    was minimized on the bar's own.
  - A click on the title of a window that was minimized brings it back,
    as before. A click on the title of the window that is on top
    changes nothing.
  - **What it cost.** lisp/windows.lisp has 111 functions, where
    0.0.164's has 110. The kernel is as large as it was, and the heap
    holds 1,027 KiB after boot.lisp, as before. `make test` took 895 s,
    where 0.0.164's took 883. The GC stress boot's first pass makes
    120,917 collections, where two runs of 0.0.164 make 120,905 and
    120,929.
  - **How I checked it.**
    - The host tests hold every pixel of the screen against a rule
      after each thing that they do. The rule has the bar's titles in
      their order and each on its ground now (`bar-places`,
      `bar-rule`). They make 135,008 checks under SBCL 2.6.10 and
      135,000 under SBCL 2.6.0 in CI's container, and none fails. 18
      are new.
    - The walk of random steps over the desk clicks titles in the bar,
      and counts the clicks that bring a window to the top. It is 200
      steps long now, from a seed with which it comes to every kind of
      step. I tried 25 seeds at that length: no pixel was wrong at
      any of the 2,500 looks.
    - tools/session.txt has six entries more. The three machines of
      `make test` click a title of a window that lies under another,
      and the title of one that was minimized, and look at the ground
      of each title on the screen.
    - `make test` passes in 895 s, and `make sanitize` in 113 s.
    - I planted 19 mistakes in lisp/windows.lisp, one at a time. The
      host tests stopped 18. One passed: a place of 7 to 12 pixels got
      a ground. The test of narrow places has places of 10 pixels now,
      and stops it.
    - That test failed in CI's container the first time. SBCL's name
      is longer there, and left the bar less room. The bar says a name
      of the tests' own in that test now, as it does for the walk.
  - **What I left.**
    - With many windows the titles share the bar's room and are cut
      short, and a narrow screen has none (issue #368). Every window
      has a title there now, so that comes sooner.
    - No key goes through the titles (issue #365).
  - DESIGN.md says what I chose, and why ("The bar has the title of
    every window").
- **A line begins where its form has it, and guides** (2026-12-14,
  version 0.0.166). In a REPL window a line that goes on inside a form
  begins where Lisp's convention has it, and in Emma Enter does the
  same. A faint line leads down from each parenthesis that is still
  open, through the blanks under it. Julio's issue #324.
  - A form with a body has its body 2 columns in, and what comes before
    the body 4. A call has its next line under its first argument. A
    list that begins with no name has it under its first thing.
  - `clara.syntax:*indents*` is the table of the forms with a body, and
    `clara.syntax:*guide*` the colour of the guides.
  - The blanks are the line's own: Backspace takes them back, and the
    form is read with them. A line inside a string gets none, and a
    line that is pasted keeps its own.
  - **What it cost.** lisp/syntax.lisp has 21 functions, where 0.0.165's
    has 5, and is 14 KiB longer. lisp/terminal.lisp is 6 KiB longer and
    lisp/emma.lisp 3. The files that the loader hands the kernel are 20
    KiB more, and the kernel is as large as it was. A line that a window
    reads goes through the text of its form once more, for its first few
    things, and Emma goes through each row once more when it draws. The
    GC stress boot's first pass makes 120,908 collections, where
    0.0.165's makes 120,917, and one run differs from the next by about
    30. `make test` took 882 s, where 0.0.165's took 895.
  - **How I checked it.**
    - The host tests make 135,360 checks under SBCL 2.6.10 and 135,352
      under SBCL 2.6.0 in CI's container, and none fails. 352 are new.
    - A table has 110 texts and where the line after each begins
      (`begins-at`): forms with a body, calls, lists of things, `cond`
      and `loop`, the functions of `flet`, strings, comments, and forms
      inside forms.
    - A terminal with room for the blanks reads forms of two and three
      lines: the blanks that the line is given, its guides, Backspace
      through the blanks, Ctrl-D, a string, prompts of other widths
      before the lines, a paste, and no colour for the guides. The tests
      that typed forms of several lines into the terminal of 10 columns
      hold the 2 blanks that it has room for.
    - Emma's tests press Enter in forms with a body, calls and lists, in
      the middle of a line, in a string and behind a comment, and look
      at the guides in a window that shows the text from further right
      and further down.
    - `editor-guides` asks SBCL's reader where the guides of an editor's
      window are, and `editor-wrong` holds every cell against that. The
      second editor of the tests does Enter the slow way, from the start
      of the text. The walk of 700 random keys has to come by more than
      1,200 guides and more than 15 lines that Enter began inside a form
      (on the Mac 2,476 and 34), and the two editors were never apart.
    - tools/session.txt has two entries more. The three machines of
      `make test` type a form of two lines into the REPL window and into
      Emma, and look at the blanks, the guide and the history. The
      machines that start from the image have the two lines in their
      history, and go past them with the arrow up (tools/resumed.txt).
    - The manual's new examples are typed on a kernel with the rest of
      it.
    - `make test` passes in 882 s, and `make sanitize` in 106 s.
    - I planted 45 mistakes in lisp/syntax.lisp, lisp/emma.lisp,
      lisp/terminal.lisp and lisp/console.lisp, one at a time, and the
      host tests notice each. Two passed at first: a list of things
      whose next line always began behind its parenthesis, and a first
      argument that counted whatever line it stood in. The table has
      texts for both now.
  - **What I left.**
    - No key of Emma lays out a line that is there already (issue #530).
    - The console of the first prompt and the serial port give a line no
      blanks (issue #531).
  - DESIGN.md says what I chose, and why ("A line begins where its
    form has it, and guides").
- **Packages take symbols in and give them back** (2026-12-16, version
  0.0.167). IMPORT, SHADOW, SHADOWING-IMPORT, UNINTERN, UNEXPORT,
  RENAME-PACKAGE, PACKAGE-NICKNAMES, PACKAGE-SHADOWING-SYMBOLS,
  FIND-ALL-SYMBOLS, DO-EXTERNAL-SYMBOLS, DO-ALL-SYMBOLS and
  WITH-PACKAGE-ITERATOR are there, and DEFPACKAGE takes `:shadow`,
  `:shadowing-import-from`, `:import-from`, `:intern`, `:size` and
  `:documentation`. Julio's issue #498.
  - A package keeps a list of its shadowing symbols, and a saved world
    holds it: the image's format is 15, and a world that 0.0.166 saved
    is made anew from the files.
  - IMPORT and UNINTERN refuse what would leave a name standing for two
    symbols, with a PACKAGE-ERROR, as USE-PACKAGE does. None of the
    three offers a restart (issue #532).
  - COMMON-LISP, CLARA and CLARA.UNSAFE keep their symbols. Those
    three, KEYWORD and COMMON-LISP-USER keep their names.
  - A DEFPACKAGE that names a symbol or a package that is not there
    makes no package.
- **The constants of the floats** (2026-12-16, version 0.0.168).
  MOST-POSITIVE-SINGLE-FLOAT, LEAST-POSITIVE-NORMALIZED-DOUBLE-FLOAT,
  SINGLE-FLOAT-EPSILON and 29 more: eight for each of the four kinds
  that Common Lisp names. A short float is a single float here and a
  long one a double. Julio's issue #407.
- **Characters are compared twelve ways** (2026-12-16, version
  0.0.169). CHAR/=, CHAR>, CHAR<=, CHAR>=, CHAR-EQUAL, CHAR-NOT-EQUAL,
  CHAR-LESSP, CHAR-GREATERP, CHAR-NOT-GREATERP and CHAR-NOT-LESSP are
  there, and with CHAR= and CHAR< they take one character or more.
  Julio's issue #231.
  - The twelve are in C. CHAR= and CHAR< were Lisp over CHAR-CODE, so
    a wrong argument is refused in CHAR='s name now. The self-test's
    text for STRING-LEFT-TRIM with a list of a string expects that.
  - The six that pass over the case know the letters of ASCII (issue
    #205).
- **CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR** (2026-12-16,
  version 0.0.170). `(character "a")` is `#\a`, `(char-name #\Space)`
  is `"Space"`, and `(name-char "newline")` is `#\Newline`. Julio's
  issue #383.
  - The names are the reader's and the printer's. A character that ink
    shows has none, where SBCL gives Unicode's.
- **READ-SEQUENCE and WRITE-SEQUENCE** (2026-12-16, version 0.0.171).
  READ-SEQUENCE fills a string, a vector or a list with the characters
  that a stream has next, and says how far it came. WRITE-SEQUENCE
  writes one. Both take `:start` and `:end`. Julio's issue #504.
- **Concatenated and echo streams** (2026-12-16, version 0.0.172).
  MAKE-CONCATENATED-STREAM makes a stream that reads its streams one
  after the other, and MAKE-ECHO-STREAM one that writes what is read
  from it to a second stream. CONCATENATED-STREAM-STREAMS,
  ECHO-STREAM-INPUT-STREAM and ECHO-STREAM-OUTPUT-STREAM say what the
  two are made of, and both are classes. Julio's issue #503.
  - They fetch a character at a time, so what nobody has read stays
    with the stream underneath.
  - An echo stream writes a character when it is read, and not when
    PEEK-CHAR looks at it or after UNREAD-CHAR has put it back.
- **Bytes of an integer** (2026-12-16, version 0.0.173). BYTE, LDB,
  DPB, LDB-TEST, MASK-FIELD, DEPOSIT-FIELD, BYTE-SIZE and
  BYTE-POSITION are there, and SETF writes LDB and MASK-FIELD. Julio's
  issue #497.
- **ROUND, CEILING and the four that give a float** (2026-12-16,
  version 0.0.174). ROUND goes to the nearest integer, and from halfway
  to the even one. CEILING goes up. FFLOOR, FCEILING, FTRUNCATE and
  FROUND give the quotient as a float. All six take integers, ratios
  and floats. Julio's issue #405.
  - 760 forms come to SBCL's answers, to the last digit and the sign of
    a zero.
- **Ctrl-C stops a long sum** (2026-12-16, version 0.0.175). A product
  or a division of integers of a million digits, and the printing or
  the reading of one, gives up when Ctrl-C is typed at the console's
  prompt. Before, it ran to its end. Julio's issue #518.
  - The long loops of kernel/lisp/integer.c ask once a row whether the
    thread was told to stop. That is the first of the four ways that
    the issue names, and Julio's to confirm.
  - A thread on its way out starts no sum after that one, and makes no
    room for the digits of one.
  - It is no safe point. The other threads wait for the sum as they
    did. The window manager is one of them, so a sum that was typed in
    a window does not hear Ctrl-C (issue #533).
  - **What the nine cost.**
    lisp/boot.lisp has 545 functions and macros, where 0.0.166's has
    509, and is 22 KiB longer. The kernel is 37 KiB larger for x86_64
    and 35 for AArch64, and the system's directory 93 KiB. The self-test
    has 14 texts more. The GC stress boot's first pass makes some
    121,400 collections, where 0.0.166's makes 120,916. Four of those
    boots at once on the Mac, two of each system, took 596 s and 598 s,
    where 0.0.166's took 572 s and 576 s. `make test` took 909 s, where
    0.0.166's took 882. A sum that nobody stops pays nothing that I can
    measure. Three products of an integer of 954,243 digits take 15.0 s,
    and 14.9 s on 0.0.166, and one run differs from the next by more.
    Three divisions, three prints and three reads take the same on both,
    to a tenth of a second.
  - **How I checked the nine together.**
    - The host tests make 135,644 checks under SBCL 2.6.10 and 135,636
      under SBCL 2.6.0 in CI's container, and none fails. 284 are new.
    - tools/language.txt has 132 entries more. SBCL answers each as it
      is written there, and a kernel of `make test` types them. The
      tests run a form more than once in one world, so an entry that
      makes packages deletes them before it ends.
    - The self-test has 14 texts more, seven for the evaluator and seven
      that are compiled first. Each of the eight additions has one at
      least.
    - 760 forms of ROUND, CEILING and the four that give a float, fixed
      ones and ones that chance wrote, come to SBCL's answers.
    - The ANSI suite passes 17,914 of its 21,953 tests in CI's
      container, where 0.0.166 passes 16,955: 959 pass that did not, and
      none is lost. A run before it counted one less: one test's answer
      depends on the run.
    - tools/session.txt has nine entries more. The three machines of
      `make test` start a product, a division, a GENSYM, a print and a
      read of long integers, each in a loop, and type Ctrl-C. A variable
      shows afterwards that no sum came to its end, and the last entry
      collects: what the sums leave kept the heap 7 MiB longer, and
      the first boot saved its world 1.7 MiB longer.
    - I took each look out of kernel/lisp/integer.c in turn, and the
      break point's part for a thread on its way out, and booted each of
      the six. Two passed at first. Without the break point's part, the
      print that ran to its end took 37 s more: the session prints one
      integer a hundred times now, and that boot runs out of its time.
      That print left x86_64 no memory to save its world, which is why
      the digits look before they make room. Without that look the
      x86_64 boot fails, and the AArch64 one does not. And with that
      look, nothing missed the one between two rows of the digits: the
      session stops a GENSYM now, which asks for the digits once.
    - I planted 43 mistakes in kernel/lisp/builtin.c,
      kernel/lisp/float.c and lisp/boot.lisp, one at a time: 12 in the
      packages, 4 in the constants, 6 in the characters, 5 in the
      sequences, 5 in the streams, 5 in the bytes and 6 in the rounding.
      Four passed at first: a DEFPACKAGE that left its package behind, a
      symbol that FIND-ALL-SYMBOLS listed twice, a line that took more
      from the stream underneath than its own, and another wording for
      WRITE-SEQUENCE's refusal. tools/language.txt has entries for the
      first three now, and the self-test holds the wording. The
      self-test notices 35 of the 43, and tools/language.txt 8.
    - The manual's new examples are typed on a kernel with the rest of
      it.
    - `make test` passes in 909 s, and `make sanitize` in 115 s.
    - The first run of the checks on GitHub failed in one job of
      twelve, the x86_64 kernels that check themselves, at the upgrade
      boot: its disk was four clusters short. `make test-x86_64
      SANITIZE=undefined` failed there on the Mac too, 40 clusters
      short, where 0.0.166 passes. With the session's collection it
      passes, and the six mistakes that I planted in the long sums are
      noticed as before.
  - **What I left.**
    - A name conflict offers no restart (issue #532).
    - EXPORT does not look at the packages that use the package (issue
      #534, done in 0.0.310). I put the check in, and the world did not
      load:
      lisp/clos.lisp exports NUMBER from COMMON-LISP after
      lisp/compiler.lisp has read a `number` of its own.
    - The other threads wait while a long sum runs (issue #533).
    - A long list of long integers fills the heap while it is printed,
      as on 0.0.166 (issue #535).
    - After a primitive filled the heap, x86_64 has no page frames for
      an image of it (issue #536). The session came to it before
      the digits looked first, and I did not find where the frames
      are.
    - What is kept after a long computation lies behind it, and the
      world is saved that long, as on 0.0.166 (issue #538).
    - The upgrade boot of the x86_64 kernels that check themselves has
      about 1.5 MiB left on its disk, and these nine versions took 1.1
      (issue #539).
    - A letter beyond ASCII has no case for CHAR-EQUAL either (issues
      #205 and #382), DEFPACKAGE keeps no `:documentation` (issue
      #270), and READ-SEQUENCE reads no bytes (issue #505; it reads
      them since 0.0.178).
  - DESIGN.md says what I chose, and why ("Packages, characters,
    streams, bytes and rounding, and a long sum that Ctrl-C stops").
- **CI's install step tries three times, and says why it failed**
  (2026-12-16, issue #487; the system is as it was, and so is its
  version). A runner that starts without Ubuntu's package sources
  failed a job in eleven seconds with "Unable to locate package". The
  six install steps of the four workflows run tools/ci-install.sh now.
  - The script runs `apt-get update` and `apt-get install`, and tries
    again after twenty seconds, three times in all.
  - After the third failure it writes an error annotation. When apt
    knows no package of a name, the annotation says that the runner has
    no source for these packages and that the job is to be run again,
    and `apt-cache policy` shows the sources.
  - The issue names three ways, leave it, try again and say what it
    was. I took the last two together, and that is Julio's to confirm.
  - I ran the script in throwaway containers of CI's image. With the
    sources as they are it installs at the first try. With none it tries
    three times, writes the annotation and fails. With sources that come
    back before the second try it warns once and installs. With an
    install that fails for another reason it says that apt knows every
    package by name.
  - On GitHub ci.yml, sanitizers.yml and ansi.yml ran from a probe
    branch, which is deleted. The install step of all eleven jobs
    passed, in 6 to 40 s, where the five of main's last CI run took 9 to
    31. site.yml puts the website out, so I did not start it. Its step
    is the same line, and runs first when this is merged.
- **SETF of GETF** (2026-12-16, version 0.0.176). `(setf (getf plist
  indicator) value)` sets a property of the list in a place. Before, it
  stopped with "SETF does not know the place". Julio met that with the
  `update` function in the third chapter of Practical Common Lisp, and
  the chapter runs to its end now. Issue #494.
  - SETF writes the value into the list when the list has the
    indicator. When it has not, SETF writes the place with a longer
    list, which begins with the indicator and the value.
  - INCF, DECF, PUSH, PUSHNEW, POP, ROTATEF, SHIFTF, PSETF and REMF take
    such a place, and so does a field of LDB. A GETF can stand inside
    a GETF.
  - SETF evaluates the forms inside the place first, then the
    indicator, the default and the new value, each once. It does not
    use the default. INCF and PUSH read with it.
  - SETF knows GETF by name (`%setf` and `%place`, lisp/boot.lisp).
    That is the first of the issue's three ways. DEFINE-SETF-EXPANDER,
    the second, stays issue #513.
  - **What it cost.** lisp/boot.lisp has two functions more. The
    self-test's new text makes the kernel 1.5 KiB larger for x86_64
    and 2.5 KiB for AArch64. The
    GC stress boot's first pass makes some 121,640 collections, where
    0.0.175's makes 121,400. Four of those boots at once on the Mac,
    two of each system, took 689 s and 689 s, where 0.0.175's took
    686 s and 695 s. `make test` took 917 s, and
    `make test-x86_64 SANITIZE=undefined` passes.
  - **How I checked it.**
    - I typed the chapter's 39 forms at a kernel. 0.0.175 stops at the
      call of `update`. 0.0.176 answers every form as the book has it.
    - A copy of Julio's machine's disk took 0.0.176 as an upgrade. The
      new world loaded his `update` from /home/defined.lisp, and his
      call set both ratings.
    - tools/language.txt has 14 entries more. SBCL 2.6.10 on the Mac
      and SBCL 2.6.0 in CI's container answer each as it is written
      there, and a kernel of `make test` types them.
    - The self-test has one text more, which the kernel compiles
      first. It also holds what SBCL cannot be asked: a GETF of FLET
      is no such place.
    - The host tests make 135,660 checks under SBCL 2.6.10 and
      135,652 under SBCL 2.6.0 in CI's container, and none fails.
    - The ANSI suite passes 17,926 of its 21,953 tests in CI's
      container, where 0.0.175 passes 17,914. The twelve that pass now
      are SETF-GETF.1 to .5, SETF-GETF.ORDER.1 and .2, INCF-GETF.1 and
      .2, PUSH-GETF.1, PSETF.33 and ROTATEF.33. None is lost.
    - I planted 22 mistakes in lisp/boot.lisp, one at a time, and
      booted each. The self-test notices 17 and the new entries of
      tools/language.txt five. One passed at first: a GETF with four
      arguments was taken for a place. An entry holds both wrong
      lengths now.
  - DESIGN.md says what I chose, and why ("SETF of GETF").
- **Pathnames** (2026-12-16, version 0.0.177). The name of a file is
  an object now: `(pathname "/home/notes.txt")` answers
  `#P"/home/notes.txt"`, and you take it apart with
  `pathname-directory`, `pathname-name` and `pathname-type`. Before,
  a name was a string and nothing took it apart. Julio is working
  through Practical Common Lisp at the prompt, and its chapters on
  files need pathnames. Issue #423.
  - PATHNAME, PATHNAMEP, MAKE-PATHNAME, PARSE-NAMESTRING and the six
    functions that give a part: the host, the device, the directory,
    the name, the type and the version. The device is the volume,
    `"2"` in `2:/mine.lisp`.
  - NAMESTRING, FILE-NAMESTRING, DIRECTORY-NAMESTRING, HOST-NAMESTRING
    and ENOUGH-NAMESTRING write a pathname, or a part of it, as a
    string. The printer writes `#P"..."`, and the reader reads it.
  - MERGE-PATHNAMES fills in the name, the type and the version too,
    and puts a relative directory below the other one's.
  - WILD-PATHNAME-P and PATHNAME-MATCH-P know `*`, `**` and a star
    inside a name.
  - OPEN, LOAD, PROBE-FILE, TRUENAME, DIRECTORY, DELETE-FILE and
    RENAME-FILE take a string, a pathname or a stream that OPEN made.
    PROBE-FILE, TRUENAME, DIRECTORY, MERGE-PATHNAMES and RENAME-FILE
    answer with pathnames, and `*LOAD-PATHNAME*` and `*LOAD-TRUENAME*`
    hold them. A program that used such an answer as a string calls
    NAMESTRING on it now.
  - `*DEFAULT-PATHNAME-DEFAULTS*` begins empty. Bind it to a
    directory, and every file function merges its names with it.
  - RENAME-FILE merges the new name with the old one, so `(rename-file
    "/notes.txt" "list")` names the file `list.txt`. Until 0.0.176 the
    new name took the old directory alone.
  - FILE-ERROR and FILE-ERROR-PATHNAME: a file that is not there, a
    file that is there already, a wild name where one file is wanted,
    and whatever the file system refuses, in its own words.
  - The class PATHNAME, below T. LOGICAL-PATHNAME is a class with
    nothing in it, and TRANSLATE-LOGICAL-PATHNAME gives a pathname
    back: there are no logical pathnames (#542).
  - USER-HOMEDIR-PATHNAME is `#P"/home/"`.
  - DESIGN.md says what I chose, and why ("Pathnames").
- **Bytes, and where a stream is** (2026-12-16, version 0.0.178).
  `(open name :element-type '(unsigned-byte 8))` gives a stream of
  bytes, and FILE-POSITION says where a stream is in its file and
  moves it. Before, a file was text and a stream could only go
  forward. Issue #505.
  - READ-BYTE and WRITE-BYTE, and READ-SEQUENCE and WRITE-SEQUENCE on
    a stream of bytes. The element type is any type of integers that
    has a size. An integer takes one, two, four or eight bytes, the
    lowest first.
  - FILE-POSITION and FILE-LENGTH count bytes, and integers for a
    stream of bytes. The text of a file is UTF-8, so `é` counts two.
    A stream that is written to writes over what is there once you
    move it back.
  - FILE-STRING-LENGTH says how many bytes a string takes in a file,
    and STREAM-EXTERNAL-FORMAT answers `:utf-8` for a file.
  - FILE-POSITION counts the characters of a string stream, and
    answers NIL for a stream with no place.
  - OPEN takes `:element-type` and `:external-format`, and makes the
    file for a stream that reads when `:if-does-not-exist` says
    `:create`.
  - The file system hands the bytes of a file over through a ninth
    function of CLARA:PROVIDE-FILES, `:read`.
  - **What both cost.** lisp/boot.lisp has 79 functions and macros more, 675
    in all, and is 872 lines longer. The kernel is 6.5 KiB larger for
    AArch64 and 7 KiB for x86_64.
    - The GC stress boot's first pass makes 8,012 collections for
      boot.lisp, where 0.0.176's makes 6,176, and 122,699 for the
      self-test's texts, where 0.0.176's makes 121,634.
    - 500 collections take 2,020 to 2,140 ms emulated, where
      0.0.176's take 1,950 to 2,010: the heap that boot.lisp leaves is
      larger. The collector's own code lies where it lay.
    - Four of those boots at once on the Mac, two of each system, took
      668 s and 668 s, where 0.0.176's took 607 s and 610 s: 10%
      more.
    - `make test` took 936 s, and `make test-x86_64 SANITIZE=undefined`
      passes. With the kernels that check themselves, a system takes
      15,483 clusters of the x86_64 boots' disk and its two kernels
      4,863, where 0.0.175's took 15,355 and 4,826 (#539).
    - A megabyte of bytes takes 200 ms to write a byte at a time and
      160 ms to read with READ-SEQUENCE, on the Mac's own processor.
  - **How I checked both.**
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
  - DESIGN.md says what I chose, and why ("Bytes, and where a stream
    is").
- **Structures that are lists or vectors** (2026-12-17, version 0.0.179).
  `(defstruct (stretch (:type list) :named) from to)` makes a
  structure that is a plain list: `(make-stretch :from 1 :to 5)` gives
  `(STRETCH 1 5)`. Before, DEFSTRUCT refused `:type`, `:named` and
  `:initial-offset` by name. Issue #421.
  - `(:type list)`, `(:type vector)` and `(:type (vector bit))`, or
    any other type of elements. The readers are NTH or AREF, SETF
    writes through them, and the copier is COPY-SEQ.
  - `:named` puts the name in front of the slots, and the predicate
    looks for it there. A structure without it has no predicate.
  - `(:initial-offset 2)` leaves two elements free in front.
  - `:include` takes another structure of the same `:type`. Its
    elements come first, its name and its free elements among them.
  - `(:conc-name nil)` and `:conc-name` alone make each reader the
    slot's own symbol.
  - A slot can have the name of a constant, a keyword or a special
    variable. The constructor that takes keywords gives such a slot a
    variable of its own.
  - DEFSTRUCT refuses an option that it does not know. Before, it
    passed over one.
  - **What it costs.** lisp/boot.lisp has six functions more and is 139
    lines longer.
    - The GC stress boot's first pass makes 8,236 collections for
      boot.lisp, where 0.0.178's makes 8,012, and 122,926 for the
      self-test's texts, where 0.0.178's makes 122,710.
    - My first version made 10,272 and 125,057: every constructor
      bound a new variable for each slot, and the readers came out of
      closures. Now a slot keeps its own name as the variable unless
      CLARA:VARIABLE-KIND says that the name is a constant or special.
  - **How I checked it.**
    - I asked SBCL 43 forms before I wrote the first function. 38
      answer alike. Three differ because an array of single floats or
      of small integers is a plain vector here, one because SBCL
      writes a function another way, and one is longer than the tool
      reads.
    - tools/language.txt has 13 entries more. SBCL 2.6.10 on the Mac
      and SBCL 2.6.0 in CI's container answer each as it is written
      there, and a kernel of `make test` types them.
    - The self-test has one text more, which the kernel compiles: the
      five kinds of structure, and four refusals.
    - The host tests make 135,790 checks under SBCL 2.6.10 and 135,782
      under SBCL 2.6.0 in CI's container, and none fails.
    - The ANSI suite passes 18,583 of its 21,953 tests in CI's
      container, where 0.0.178 passes 18,271: 312 more, and none
      fewer. The chapter on structures passes 1,293 of 1,394 where it
      passed 981.
    - I planted 37 mistakes, one at a time, in lisp/boot.lisp, and
      built and booted each. Four passed at first. One of them was
      another way to write the same thing, and I took it for the
      code. I added an entry and a refusal until the self-test or the
      entries noticed the other three.
    - `make test` passes, 23 boots. `make sanitize` passes.
  - DESIGN.md says what I chose, and why ("A structure with a `:type`
    is a list or a vector, and only its own functions know").
- **The pretty printer** (2026-12-17, version 0.0.180).
  `(write-to-string list :pretty t :right-margin 20)` breaks a list
  that is too long for its line, and FORMAT has the directives that
  lay a text out: `~W`, `~_`, `~I`, `~:T`, `~/name/` and `~<` to
  `~:>`. Before, FORMAT refused them and WRITE refused `:pretty t`.
  Issue #201.
  - `*PRINT-PRETTY*`, `*PRINT-RIGHT-MARGIN*`, `*PRINT-MISER-WIDTH*`,
    `*PRINT-LINES*` and `*PRINT-PPRINT-DISPATCH*` are there. WRITE and
    WRITE-TO-STRING take a keyword for each, and
    WITH-STANDARD-IO-SYNTAX binds them.
  - `*PRINT-PRETTY*` starts NIL, so the system writes everything as it
    did until somebody asks. PRIN1, PRINC, PRINT, WRITE, FORMAT and
    the prompt go by it.
  - PPRINT, PPRINT-FILL, PPRINT-LINEAR and PPRINT-TABULAR write a
    list. PPRINT-LOGICAL-BLOCK, PPRINT-POP,
    PPRINT-EXIT-IF-LIST-EXHAUSTED, PPRINT-NEWLINE, PPRINT-INDENT and
    PPRINT-TAB lay out a text of a program's own.
  - SET-PPRINT-DISPATCH, PPRINT-DISPATCH and COPY-PPRINT-DISPATCH keep
    the table that says which function writes an object of which
    type.
  - The printer writes a list as PPRINT-FILL does, a vector the same
    way, and `(quote x)` as `'x`. It writes anything else on one line.
  - It is a new file of the world, lisp/pprint.lisp, 830 lines: the
    algorithm of XP as SBCL has it, so a text breaks here where it
    breaks in SBCL.
  - **What it leaves.** A layout for code (#558), a method of
    PRINT-OBJECT that writes to the printer's line (#559), structures
    and arrays over several lines (#560), and the column of a stream
    that is no string stream (#561). `*PRINT-CIRCLE*` is #439 (done in
    0.0.229; the pretty printer's own labels are #620).
  - **What it costs.**
    - The world loads in 850 ms where 0.0.179's loads in 820. It has
      146 functions and 3 macros more. lisp/boot.lisp has three
      functions more, and the heap holds 12 KiB more after it.
    - The GC stress boot's first pass makes 8,236 collections for
      boot.lisp, as 0.0.179's does, and 122,969 for the self-test's
      texts, where 0.0.179's makes 122,926.
    - Printing without the pretty printer takes what it took: 1.5 µs
      for a list of four, and 0.5 µs for a FORMAT that C does. A
      control string that lisp/format.lisp does takes 6.2 µs where it
      took 5.7: the file looks through every control string once more.
    - A list of twenty numbers takes 54 µs to write over three lines,
      and 0.6 µs on one line without the pretty printer.
    - While `*PRINT-PRETTY*` is true, C does no FORMAT: `"~A and ~S"`
      takes 8 µs where it takes 0.5.
  - **How I checked it.**
    - I asked SBCL 2.6.10 124 forms. 122 answer alike. The two others
      are a refusal in other words, and a method that SBCL writes
      another way.
    - tools/language.txt has 66 entries more, tools/format.txt 55
      and tools/objects.txt one. SBCL 2.6.10 on the Mac and SBCL 2.6.0
      in CI's container answer each as it is written there, and a
      kernel of `make test` types them. The host tests also give the
      entries of tools/format.txt to lisp/format.lisp under SBCL, with
      SBCL's pretty printer behind it.
    - The self-test has two texts that said there is no pretty
      printer. They now say what the printer does before
      lisp/pprint.lisp is loaded.
    - The host tests make 138,766 checks under SBCL 2.6.10 and
      138,758 under SBCL 2.6.0 in CI's container, and none fails.
      One check is new: no file of the world defines a function for
      itself under a name of Common Lisp's. My first version named a
      function ROOM, and `(room)` was an error until the ANSI suite
      said so.
    - The ANSI suite passes 18,929 of its 21,953 tests in CI's
      container, where 0.0.179 passes 18,583: 346 more, and none
      fewer. The chapter on the printer passes 2,242 of 2,446 where
      it passed 1,919.
    - I planted 90 mistakes, one at a time, in lisp/pprint.lisp,
      lisp/format.lisp, lisp/boot.lisp and kernel/lisp/print.c, and
      built and booted each. 83 were noticed at first. Six passed
      until I sharpened an entry or added one. One gave the same error
      by another road, and I took it out.
    - `make test` passes, 23 boots. `make sanitize` passes.
  - DESIGN.md says what I chose, and why ("The pretty printer").
- **A float taken apart** (2026-12-17, version 0.0.181).
  `(decode-float 10.0)` gives 0.625, 4 and 1.0: the fraction of a
  float, its power of two and its sign. Before, no function took a
  float apart. Issue #406.
  - DECODE-FLOAT gives the three as floats, and INTEGER-DECODE-FLOAT
    as integers: 10485760, -20 and 1.
  - SCALE-FLOAT multiplies a float by a power of two. FLOAT-SIGN gives
    1.0 with the sign of a float, or a second float with that sign.
  - FLOAT-DIGITS is 24 or 53. FLOAT-PRECISION is how many bits this
    float has. FLOAT-RADIX is 2.
  - Each answers what SBCL 2.6.10 answers. A zero has the power 0 and
    keeps its sign. A float smaller than the usual ones has fewer
    bits. SCALE-FLOAT gives the nearest float where bits go, and a
    FLOATING-POINT-OVERFLOW where the answer is too large.
  - They are seven functions in kernel/lisp/builtin.c, 130 lines, on
    the parts that kernel/lisp/float.c already gave.
  - **What it leaves.** FLOATING-POINT-UNDERFLOW and
    FLOATING-POINT-INEXACT are no types of condition here, so a
    program cannot name one in a handler around SCALE-FLOAT (#562, there since 0.0.195).
  - **What it costs.**
    - The kernel is 8,192 bytes larger on AArch64. The world
      has no function in Lisp more.
    - `(decode-float x)` takes 12 ns for a single float and 75 for a
      double one, whose answer is two double floats more in the heap.
      `(scale-float x 3)` takes 11 and 46. `(float x 1d0)` takes 34.
    - The GC stress boot's first pass makes 8,236 collections
      for boot.lisp, as 0.0.180's does, and 123,456 for the
      self-test's texts, where 0.0.180's makes 122,969.
  - **How I checked it.**
    - I asked SBCL 2.6.10 157 forms, and all answer alike. SBCL 2.6.0
      in CI's container answers 18 of them otherwise: it cuts off the
      bits that SCALE-FLOAT loses where 2.6.10 rounds, its processor
      makes an infinity where the Mac's stops, and it reads 1.0e-45 as
      zero. The self-test has those cases, and only a kernel answers
      it.
    - I made 6,000 floats by chance, of every size and half of them
      scaled to where the smallest or the largest floats are, and
      asked both for every function of each. No answer differs.
    - tools/language.txt has 35 entries more. SBCL 2.6.10 on the Mac
      and SBCL 2.6.0 in CI's container answer each as it is written
      there, and a kernel of `make test` types them.
    - The self-test has three texts more: two that the evaluator
      walks, and one that the kernel compiles.
    - The host tests make 138,808 checks under SBCL 2.6.10 and
      138,800 under SBCL 2.6.0 in CI's container, and none fails.
    - The ANSI suite passes 19,022 of its 21,953 tests in CI's
      container, where 0.0.180 passes 18,929: 93 more, and none fewer.
      The chapter on numbers passes 1,215 of 1,444 where it passed
      1,132: 68 of its tests stopped at FLOAT-RADIX alone.
    - I planted 34 mistakes, one at a time, in
      kernel/lisp/builtin.c and kernel/lisp/float.c, and built and
      booted each. The self-test or the entries noticed 31. Two
      stopped the kernel at the self-test, and one does not compile.
    - `make test` passes, 23 boots. `make sanitize` passes.
  - DESIGN.md says what I chose, and why ("A float taken apart").

- **Room for the world on the small test disks** (2026-12-17, issue
  #564; the system is as it was, and so is its version). The first
  boot of each AArch64 machine saves its world on a small volume, one
  of the kind FAT16 and one of the kind FAT12 (`KINDS`,
  tools/mkdisk.py). Both had 24 MiB. The pretty printer made the
  world 0.6 MiB longer, and beside the kernels that check themselves
  the FAT12 volume had no room for it any more. CI's Sanitizers
  stopped there for 0.0.180 and for 0.0.181: "the world takes 13.8
  MiB, and the disk that it is saved on has room for 13.6 MiB".
  - `make test` did not show it. With its kernels 0.7 MiB were left
    on the FAT12 volume and 1.0 MiB on the FAT16 one, and the world's
    length differs by 0.2 MiB from run to run. `make sanitize` boots
    no kernel.
  - Both kinds have 30 MiB now, 61,440 sectors. On the kind 12 that
    is 3,837 clusters of 8 KiB, and such a volume has 4,084 at most.
  - A stick of the tests is a volume of the kind 16. It has 63,488
    sectors now, 31 MiB, and its volume 29 MiB. tools/usb.txt,
    tools/volumes.txt, the Makefile and the manual's sample say so.
  - **What it leaves.** The FAT32 volume of the x86_64 boots is as it
    was, 34 MiB. With the kernels that check themselves its upgrade
    boot has about 0.65 MiB left, where it had 1.5 MiB at 0.0.175
    (#539, which has the ways). The manual's boot has 90 seconds, and
    one slow runner of CI took more (#563).
  - **How I checked it.**
    - With the kernels that check themselves, the first boot of
      `make test-aarch64-gic2` fails on the Mac as it does on CI. With
      the larger volume it passes, and 5.8 MiB are left after the
      world is saved.
    - `make test-aarch64-gic2 SANITIZE=undefined` passes, 3 boots,
      and `make test-x86_64 SANITIZE=undefined` passes, 7 boots.
    - `make test` passes, 23 boots. 6.7 MiB are left on the FAT12
      volume and 6.8 MiB on the FAT16 one.
    - macOS's checker of volumes finds a disk of each kind in order.
  - CLAUDE.md has the rule: run `make test-aarch64-gic2
    SANITIZE=undefined` before a pull request that makes the world
    larger.

- **FDEFINITION** (2026-12-17, version 0.0.186).
  `(fdefinition '(setf third-of))` gives the function of a name of two
  words, and `(setf (fdefinition name) function)` gives a name a
  function. Before, SYMBOL-FUNCTION was the only way from a name to its
  function, and it takes a symbol. Issue #275.
  - For a symbol FDEFINITION is SYMBOL-FUNCTION, a macro and a special
    operator among it. A name without a function is an
    UNDEFINED-FUNCTION with that name, and what is no name of a
    function a TYPE-ERROR.
  - `clara.native:translate` and `clara.native:translated-p` take
    `(setf name)` now: they ask FDEFINITION.
  - FMAKUNBOUND, which the issue names too, came with 0.0.74.
  - Checks: 26 forms asked of SBCL 2.6.10 first, all alike; they are
    26 new entries in tools/language.txt. 3 checks in
    lisp/host/tests.lisp ask `clara.native:translate` and
    `translated-p` by name. The ANSI suite passes 19,397 of 21,953
    tests (0.0.185: 19,372): 25 more, none fewer. 8 planted mistakes,
    all noticed. The world loads in 860 ms (0.0.185: 880). With the
    kernels that check themselves, `make test-x86_64` and
    `make test-aarch64-gic2` pass.

- **FIND-METHOD, REMOVE-METHOD, ADD-METHOD and
  ENSURE-GENERIC-FUNCTION** (2026-12-17, version 0.0.185).
  `(remove-method #'area (find-method #'area nil (list (find-class
  'string))))` takes out a method that was defined by mistake, and
  `(ensure-generic-function 'volume)` gives the generic function of a
  name, the one that is there or a new one. Before, the four were not
  there, and such a method stayed until another took its place.
  Issue #263.
  - FIND-METHOD takes the classes as classes, as names of classes, or
    as `(eql object)`, and gives NIL for no method when its fourth
    argument is NIL.
  - REMOVE-METHOD and ADD-METHOD give the generic function. A method is
    one of one generic function at a time: ADD-METHOD refuses a method
    of another, and `clara.mop:method-generic-function` gives NIL for a
    method that was taken out or that another took the place of.
  - ENSURE-GENERIC-FUNCTION takes `:lambda-list`,
    `:argument-precedence-order`, `:documentation` and
    `:method-combination`, and changes only what a keyword names. A
    generic function that it made without a lambda list takes the
    parameters of its first method.
  - DEFMETHOD and ADD-METHOD go one way now (`check-method` and
    `install-method` in lisp/clos.lisp).
  - Checks: 91 forms asked of SBCL 2.6.10 first. 93 new entries in
    tools/objects.txt, which SBCL's own object system answers alike,
    and 13 checks that ask lisp/clos.lisp alone. The ANSI suite passes
    19,372 of 21,953 tests (0.0.184: 19,322): 50 more, none fewer. 34
    planted mistakes, all noticed. The world loads in 880 ms (0.0.184:
    870). With the kernels that check themselves, `make test-x86_64`
    and `make test-aarch64-gic2` pass.

- **DOCUMENTATION and DESCRIBE** (2026-12-17, version 0.0.184).
  `(documentation 'postage 'function)` gives the text that DEFGENERIC
  wrote about a generic function, and `(describe #'postage)` writes what
  the function is: that text, its parameters and its methods. Before, a
  definition's text was read and forgotten, and neither function was
  there. Issue #270.
  - The object system keeps a text in the six places where a definition
    writes one: a class, a slot, a generic function, a method, both
    forms of DEFINE-METHOD-COMBINATION, and the `:description` of a
    group of methods in the long form.
  - A function has its text at the head of its body. The compiler
    keeps it with the function's code, so a kernel, which compiles what
    is typed or loaded, has it too. DEFSTRUCT, DEFTYPE and DEFPACKAGE
    keep theirs.
    `(setf (documentation object kind) text)` writes one for any of
    them, and for a name as a VARIABLE, a SETF or a COMPILER-MACRO.
  - DOCUMENTATION, its SETF function and DESCRIBE-OBJECT are generic
    functions that a program writes methods for.
  - DESCRIBE writes in this system's words: a line that says what the
    object is, the text of its definition under it, and what it is made
    of: the slots of an instance and what each holds, the classes above
    a class, the methods of a generic function, what a symbol names.
  - COMMON-LISP exports VARIABLE, STRUCTURE, COMPILER-MACRO and TYPE
    now, the kinds that DOCUMENTATION is asked for.
  - A session of the boot test can show a line of the kernel's that
    begins with two spaces, as DESCRIBE writes them (tools/boottest.sh):
    such a line is typed only where it goes on with a typed form.
    Before, every such line was typed.
  - Not there, and in an issue: DEFVAR, DEFPARAMETER, DEFCONSTANT and
    DEFMACRO keep no text (#569).
  - Checks: 99 forms asked of SBCL 2.6.10 first. 55 new entries in
    tools/objects.txt and 29 in tools/language.txt, which SBCL answers
    alike. 41 checks ask lisp/clos.lisp alone, for DESCRIBE's words and
    for what SBCL does otherwise, and 8 ask the compiler. The ANSI
    suite passes 19,322 of 21,953 tests (0.0.183: 19,229): 93 more,
    none fewer. 32 planted mistakes: 31 noticed at first, and the last
    after a new entry. The world loads in 870 ms, as before. With the
    kernels that check themselves, `make test-x86_64` and
    `make test-aarch64-gic2` pass.

- **Classes of classes** (2026-12-17, version 0.0.183).
  `(defclass ticket () (...) (:metaclass tallied))` makes a class that
  is an instance of TALLIED, a kind of STANDARD-CLASS that the program
  defined, and the program writes methods for how such a class works.
  Before, `:metaclass` was refused and STANDARD-CLASS could have no
  class below it. Issue #299.
  - A class of classes has slots of its own, which each of its classes
    then has: `(made (find-class 'ticket))`. Any other option of a
    DEFCLASS with `:metaclass` goes to it as a keyword.
  - The object system calls these for a class of such a class, and a
    program writes methods for them: `clara.mop:validate-superclass`,
    MAKE-INSTANCE, ALLOCATE-INSTANCE, `clara.mop:finalize-inheritance`,
    `clara.mop:compute-class-precedence-list`,
    `clara.mop:compute-slots`,
    `clara.mop:compute-effective-slot-definition`,
    `clara.mop:compute-default-initargs`,
    `clara.mop:slot-value-using-class` and its SETF,
    `clara.mop:slot-boundp-using-class`,
    `clara.mop:slot-makunbound-using-class`,
    `clara.mop:ensure-class-using-class`.
  - MAKE-INSTANCE makes a class from keywords, of STANDARD-CLASS or of
    a class below it, and REINITIALIZE-INSTANCE defines one again.
    `clara.mop:ensure-class` is what DEFCLASS with `:metaclass` comes
    to.
  - New beside them: `clara.mop:class-prototype`,
    `clara.mop:class-finalized-p`, COMPUTE-APPLICABLE-METHODS.
  - A class of STANDARD-CLASS itself never goes through those generic
    functions. What it pays, in nanoseconds on this Mac, before and
    after: SLOT-VALUE 90 and 98, its SETF 96 and 106, a call of a
    generic function 166 and 172, a reader 276 and 276,
    `(make-instance 'speck :size 3)` 1,590 and 1,740,
    `(make-instance class)` 1,060 and 1,200. For a class with
    `:metaclass`: SLOT-VALUE 610, a reader 800, MAKE-INSTANCE 4,400.
  - Not there, and in issues of their own: classes of slots (#565),
    classes of generic functions and of methods (#566), a class that
    is defined again with another `:metaclass` (#567), and the
    dependents (#568). CLASS-DIRECT-SUBCLASSES was #300 already.
  - The boot `aarch64-network` of `make test` has a disk of 48 MiB,
    where it had the usual 34. The world that it saves before it takes
    the other system is up to 3 MiB longer from one build to the next,
    by where a collection falls. With this build the system on trial
    found 1,252 clusters free where each kernel wants 2,101 beside the
    one that it replaces; with 0.0.182, 7,110 were free there (#539).
  - Checks: tools/objects.txt has 82 new entries (692 in all), which
    lisp/clos.lisp under SBCL, SBCL's own object system and a kernel
    answer alike; 26 more checks ask lisp/clos.lisp alone where SBCL
    does otherwise. Host tests: 139,388 checks under SBCL 2.6.10,
    139,380 under SBCL 2.6.0, none failed. The ANSI suite: 19,229 of
    21,953 (0.0.182: 19,134), 91 of the 95 more in its chapter on
    objects. Planted mistakes: 63, of which the host tests noticed 62
    at first and the last after a new check. `make test`: 23 boots
    pass. `make sanitize` and the two kernels with UBSan pass.

- **The arcs and the hyperbolic functions** (2026-12-17, version
  0.0.182). `(asin 1)` is 1.5707964, half of pi, and `(atan 1 -1)` is
  2.3561945, the angle of the point that lies 1 up and 1 to the left.
  Before, the nine names were not there, and SIN, COS and TAN refused
  a complex number. Issues #415 and #525.
  - ASIN, ACOS and ATAN give the angle of a sine, a cosine and a
    tangent. ATAN of two real numbers gives the angle of a point, from
    minus pi to pi.
  - SINH, COSH and TANH are the hyperbolic sine, cosine and tangent,
    and ASINH, ACOSH and ATANH go the other way.
  - A rational or a single float gives a single float, and a double
    float a double one, the nearest to the true answer.
  - What leaves the real numbers is a complex number: `(asin 2)` is
    `#C(1.5707964 -1.3169578)`, and `(acosh 0.5)` is `#C(0.0
    1.0471976)`.
  - Each of the nine takes a complex number, and so do SIN, COS and
    TAN now: `(sin #C(1 2))` is `#C(3.1657784 1.9596009)`. The sign of
    a zero says on which side of a cut a float lies.
  - `(atanh 1)` is a DIVISION-BY-ZERO, and `(sinh 100.0)` a
    FLOATING-POINT-OVERFLOW.
  - The functions of a double float are 205 lines in
    kernel/lisp/float.c, to 192 bits. The steps around them are SBCL's,
    367 lines in kernel/lisp/builtin.c.
  - **What it leaves.** Nothing of its own. 14 tests of the ANSI suite
    on these functions stop at the suite's `*MINI-UNIVERSE*`, which has
    no value until #549, #550 and #263 are done (they are, since
    0.0.188).
  - **What it costs.**
    - The kernel is 15,360 bytes larger on AArch64 and 19,968 on
      x86_64. The world has no function in Lisp more.
    - A call takes 1.2 µs for SINH and COSH, 1.4 for TANH, 1.8 for
      ASIN and ACOS, 2.0 for ATANH, 2.1 for ATAN and ACOSH, 2.8 for
      ATAN of two numbers and 3.4 for ASINH. SIN takes 2.0. Of a
      complex number TANH takes 3.4 µs, ATANH 3.9, ASIN 7.0 and SIN
      7.8.
    - The GC stress boot's first pass makes 8,236 collections for
      boot.lisp, as 0.0.181's does, and 123,548 for the self-test's
      texts, where 0.0.181's makes 123,456.
  - **How I checked it.**
    - I asked SBCL 2.6.10 calls that chance writes, 10,000 of a real
      number and 8,000 of a complex one, of every size and at every
      edge: next to 1, next to zero, far out, zeros of either sign. No
      single float differs, and no call is an error on one side alone.
    - Exact arithmetic judged the 3,067 answers of ours that are a
      real double float: Python's `decimal` with 70 digits. Each is
      the nearest double float. SBCL's is the float beside it for 223
      of them.
    - Of a complex number, 439 answers in double floats differ from
      SBCL's, by one to three last places. The steps are the same, and
      each function in them is the nearest float here.
    - 3,600 calls whose parts are zeros of either sign, 1, 2, a half
      and very small and very large numbers answer as SBCL's do.
    - tools/language.txt has 431 entries more. SBCL 2.6.10 on the Mac
      and SBCL 2.6.0 in CI's container answer each as it is written
      there, and a kernel of `make test` types them. 41 forms more
      stay out. The two SBCLs answer 40 of them differently: their C
      libraries round some double floats otherwise, and SBCL 2.6.0's
      processor makes an infinity where the Mac's stops. A kernel
      answers 23 of those as SBCL 2.6.10 does and 17 as SBCL 2.6.0
      does. All three refuse the last one.
    - The self-test has twelve new texts that the evaluator walks and
      one that the kernel compiles. The text that held SIN to its
      refusal of a complex number is gone.
    - The host tests make 139,248 checks under SBCL 2.6.10 and
      139,240 under SBCL 2.6.0 in CI's container, and none fails.
    - The ANSI suite passes 19,134 of its 21,953 tests in CI's
      container, where 0.0.181 passes 19,022: 112 more, and none
      fewer. The chapter on numbers passes 1,318 of 1,444 where it
      passed 1,215, and 171 of its 185 tests on these twelve
      functions.
    - I planted 84 mistakes, one at a time, in kernel/lisp/float.c
      and kernel/lisp/builtin.c, and built and booted each. The
      self-test or the entries noticed 69 at first, and five more
      after I gave the self-test a text more: numbers far out, and
      two answers that lie next to halfway between two floats. Six
      do not compile. Three give the same answers by another road.
      One reads the sign of a zero that a number is divided by, and
      none of the 3,600 calls made that zero negative.
    - `make test` passes, 23 boots. `make sanitize` passes. With the
      kernels that check themselves, `make test-x86_64
      SANITIZE=undefined` passes, 7 boots, and `make
      test-aarch64-gic2 SANITIZE=undefined`, 3 boots.
  - DESIGN.md says what I chose, and why ("The arcs and the hyperbolic
    functions").

- **More time for the manual's boot, more room for the upgrade boot**
  (2026-12-17, issues #563 and #539; the system is unchanged, and so is
  its version). Two boots of the tests stopped CI jobs on runs where
  nothing was wrong. Each gets headroom with one line of the Makefile.
  - **The manual's first boot has three minutes**, as the first boot
    of each machine has (`TIMEOUT=180`). It had the usual 90 seconds.
    The boot types every session of the manual, 724 forms at 0.0.186,
    and CI's runners took 73 to 82 s for it. A runner one tenth
    slower stopped the `aarch64` job: four runs of nine on #557. The
    boot itself is no slower than it was: emulated on the Mac it
    takes 38 to 39 s, and took 37 s with 0.0.178.
  - **The x86_64 upgrade boot starts from the 300 MiB disk**,
    build/grown-x86_64.img, which the boot `x86_64-utm` uses too. It
    started from the first session's 34 MiB disk. An upgrade needs
    room for two systems, the saved world, and each new kernel beside
    the one it replaces. With the kernels that check themselves, that
    step had 3,246 clusters free on the Mac where a kernel wants
    2,468: 0.38 MiB to spare. The saved world's length varies by more
    than that from run to run (#538), and CI's Sanitizers stopped
    there once on #557, with 1,933 free. The same step has 266 MiB
    free now.
  - **What I chose.**
    - #563 names three ways. I took the time. Two boots of half the
      manual each would cost every run a second start from the files,
      25 s on CI, and each half keeps growing.
    - #539 names four ways. I took the fourth, the larger disk for
      this one boot, as `aarch64-trial` has it. The first session's
      disk stays 34 MiB, so the manual, tools/volumes.txt and the
      host tests name its size as before, and four boots still start
      from it.
  - **What it leaves.** With the kernels that check themselves, the
    first AArch64 session leaves 3.3 MiB free on its 30 MiB disk and
    the first gic2 session 3.2 MiB (issue #570). The first x86_64
    session leaves 8.9 MiB.
  - **How I checked it.**
    - `make test-x86_64 SANITIZE=undefined` passes, 7 boots, and
      `make test-aarch64 SANITIZE=undefined`, 12 boots. The upgrade
      boot takes 99 s there, where main's takes 100 s.
    - In a scratch tree, a line in `settle` (lisp/system.lisp) says
      how many clusters are free before a system on trial writes its
      kernels. `aarch64-at-once` has 16.1 MiB there on its 34 MiB
      disk, and `aarch64-network` 11.8 MiB on its 48 MiB.
    - `make test` passes, 23 boots. `make -n test` and `make -n` of
      the four parts run the same boot lines.
  - CLAUDE.md's rules name the two new figures, and say which disk
    runs out next.

- **The keyword with an empty name** (2026-12-18, version 0.0.187).
  The reader takes `:||`, the keyword whose name has no characters, and
  `package::||` with it. Before, it stopped with "a colon with no name
  after it", so the printer wrote a keyword that the reader refused.
  Issue #549.
  - Two bars with nothing between them are a name. A colon with nothing
    after it is still refused, and so is `|KEYWORD|:`, where the bars
    stand before the colon.
  - `package:||` asks for an external symbol of that name, as every
    `package:name` does. `::||` is refused, as `::a` is.
  - The ANSI suite's universe.lsp lists `:||` among its keywords. With
    SETF of SUBSEQ (0.0.188, below) its lists `*universe*` and
    `*mini-universe*` have a value for the first time.
  - Checks: 16 forms asked of SBCL 2.6.10 first; they are 16 new
    entries in tools/language.txt. `lisp_selftest` has four new rows
    in `forms` and three in `refused`. 4 planted mistakes, all noticed.

- **SETF of SUBSEQ** (2026-12-18, version 0.0.188).
  `(setf (subseq sequence start end) new)` writes the elements of `new`
  into that part of a list, a string or a vector, and gives `new`.
  Before, SETF stopped with "SETF does not know the place". Issue #550.
  - SETF changes as many elements as the shorter of the two has.
    REPLACE does the work, so a part that the sequence has not got is
    refused in REPLACE's words. You can leave the end out.
  - PSETF, ROTATEF and SHIFTF take such a place.
  - SUBSEQ has a writer that DEFSETF names, `%set-subseq`, as the other
    places of lisp/boot.lisp have one. There is no function `(setf
    subseq)`, and SBCL has none either.
  - Checks: 20 forms asked of SBCL 2.6.10 first, all alike; they are
    20 new entries in tools/language.txt. One compiled text in the
    self-test (`compilations`). 6 planted
    mistakes, all noticed.

- **The class of a name** (2026-12-18, version 0.0.189). FIND-CLASS
  keeps the class of a name on the symbol's property list. The
  indicator was CLASS, an external symbol of COMMON-LISP, which the
  standard forbids on its own symbols (CLHS 11.1.2.1.1). It is
  `clara.clos::%class` now. No issue: the ANSI suite showed it.
  - How it showed: with `*universe*` there (0.0.187 and 0.0.188,
    above), the suite finds the class of every type of condition. Its
    27 tests named SYMBOL-WARNING, SYMBOL-ERROR and the like read the
    property list of each name, and stopped passing.
  - Nothing else read that property: 18 places of lisp/clos.lisp, and
    no C.
  - Checks: the 27 tests pass again, and 46 more of that kind
    that failed on main for the same reason.

- **STRING-CAPITALIZE, the NSTRING functions and a part to change**
  (2026-12-18, version 0.0.190). STRING-CAPITALIZE, NSTRING-UPCASE,
  NSTRING-DOWNCASE and NSTRING-CAPITALIZE are there, and STRING-UPCASE
  and STRING-DOWNCASE take `:start` and `:end`. Issue #551.
  - A word is a run of letters and digits, and the part's first
    character begins one: `(string-capitalize "3d-printer")` is
    `"3d-Printer"`. The letters are those of ASCII.
  - An NSTRING function changes the string that you give it and gives
    it back. It refuses a symbol or a character.
  - All six are Lisp in lisp/boot.lisp, so a lambda list reads the
    keywords. The two functions in C are `%string-upcase` and
    `%string-downcase` now, and a call that names no part still goes to
    them.
  - Checks: 42 new entries in tools/language.txt, 39 of them answered
    alike by SBCL 2.6.10, and one compiled text in the self-test.
    11 planted mistakes, all noticed.

- **CALL-ARGUMENTS-LIMIT and three more constants** (2026-12-18,
  version 0.0.191). CALL-ARGUMENTS-LIMIT and LAMBDA-PARAMETERS-LIMIT
  are 4096, MULTIPLE-VALUES-LIMIT is 21, and LAMBDA-LIST-KEYWORDS lists
  the eight words of the standard. Issue #552.
  - 4096 fits the stack of every thread with room to spare. Measured at
    a kernel of this version: a call takes 50,000 arguments at the
    prompt and 32,768 in a new thread, a function of 16,384 parameters
    compiles and runs, and a call 5,000 functions deep still takes
    4,095 arguments.
  - Nothing refuses a call with more: it works until the stack is full,
    as before. That is the issue's first way.
  - lisp/boot.lisp loads twice, and a constant keeps its value: the
    DEFCONSTANT of the list gives the list that the name has already.
  - Checks: 12 new entries in tools/language.txt, all answered alike by
    SBCL, and one compiled text in the self-test. 4 planted mistakes, all
    noticed.

- **LOOP goes through the symbols of a package** (2026-12-18, version
  0.0.192). `(loop for s being the symbols of "CLARA" count s)` goes
  through every symbol that a package has by its name. PRESENT-SYMBOLS
  are the package's own, and EXTERNAL-SYMBOLS the ones it exports.
  Issue #422.
  - EACH stands for THE, IN for OF, and the singular for the plural.
    Without OF, LOOP takes the current package.
  - A package that is not there is a PACKAGE-ERROR.
  - lisp/loop.lisp lists the symbols with DO-SYMBOLS,
    DO-EXTERNAL-SYMBOLS and WITH-PACKAGE-ITERATOR, which SBCL has too:
    the host tests run every entry through that file under SBCL.
  - Checks: 24 new entries in tools/language.txt, all answered alike by
    SBCL, by SBCL with lisp/loop.lisp, and by ClaraOS. 6 planted
    mistakes, all noticed.

- **REMPROP, COPY-SYMBOL and MAKUNBOUND** (2026-12-18, version
  0.0.193). REMPROP takes a property off a symbol, COPY-SYMBOL makes a
  new symbol of the same name, and MAKUNBOUND takes the value of a
  variable away. Issue #554.
  - MAKUNBOUND refuses a constant: T, NIL, a keyword, a name of
    DEFCONSTANT. Inside a LET that binds the variable, it takes that
    binding's value, and the value from before is back after the LET.
  - `(makunbound '*count*)` typed at a prompt takes the DEFVAR or the
    DEFPARAMETER of that name out of /home/defined.lisp, as FMAKUNBOUND
    takes a DEFUN out. A world made of the text has no value for the
    variable either.
  - COPY-SYMBOL with a second argument copies the value, the function
    or the macro, and the property list. A special operator stays with
    its own name.
  - Checks: 29 new entries in tools/language.txt, 27 of them answered
    alike by SBCL, one compiled text in the self-test, and 4 checks in
    lisp/host/tests.lisp for the file. 9 planted mistakes, all
    noticed.

- **PROG, PROG* and PROG2** (2026-12-18, version 0.0.194). PROG binds
  variables as LET does and PROG* as LET* does, around the forms of a
  TAGBODY in a block named NIL. PROG2 gives the value of its second
  form. Issues #515 and #553.
  - The declarations that a PROG begins with stand where the variables
    are bound, as in DO.
  - Checks: 21 new entries in tools/language.txt, all answered alike by
    SBCL, and one compiled text in the self-test. 6 planted mistakes,
    all noticed.
  - All eight pieces from 0.0.187 on together: the ANSI suite passes
    20,217 of 21,953 tests (0.0.186: 19,397): 820 more, none
    fewer. The world loads in 840 ms (0.0.186:
    820). With the kernels that check themselves, `make
    test-x86_64` and `make test-aarch64-gic2` pass.

- **FLOATING-POINT-UNDERFLOW and FLOATING-POINT-INEXACT** (2026-12-18,
  version 0.0.195). The standard's other two conditions for floats are
  types now, below ARITHMETIC-ERROR, so a program can name one in a
  handler. Issue #562.
  - Nothing signals them. A result that is too small is still the
    nearest float, zero in the end, as in SBCL. That is the issue's
    first way.
  - Checks: 10 new entries in tools/language.txt, all answered alike by
    SBCL, and one compiled text in the self-test. 2 planted mistakes, both
    noticed.

- **How large a hash table is** (2026-12-18, version 0.0.196).
  HASH-TABLE-SIZE says how many keys a table has room for before it
  grows, and `:size` tells MAKE-HASH-TABLE how many to make room for.
  HASH-TABLE-REHASH-SIZE and HASH-TABLE-REHASH-THRESHOLD are there too.
  Issue #425.
  - A table has two keys to a place and doubles when it is full. So
    the size is twice its places, the rehash size is 2.0 and the
    threshold 1.0, for every table: the two readers say what a table
    does, not what MAKE-HASH-TABLE was told.
  - MAKE-HASH-TABLE refuses a `:size`, a `:rehash-size` or a
    `:rehash-threshold` that the standard does not allow.
  - What it leaves, of the issue's four things: the order of a table's
    keys (#573), weak keys (#574), and a test of a program's own
    (#575).
  - Checks: 15 new entries in tools/language.txt, all answered alike by
    SBCL, and one compiled text in the self-test. 10 planted mistakes,
    all noticed.

- **TRACE and UNTRACE** (2026-12-18, version 0.0.197). `(trace name)`
  shows every call of a function on `*TRACE-OUTPUT*`: a line with the
  arguments, and a line with the values when it comes back, each set in
  by how deep the call lies. `(untrace)` stops it. Issue #555.
  - A traced name has a function that writes the two lines around a
    call of the old one. A call goes through the name each time, so
    code that was compiled before the TRACE is shown too.
  - A function `(setf name)` and a generic function can be traced. The
    watcher of a generic function carries the same structure, so
    DEFMETHOD still finds the generic function, and a new method is
    traced with it.
  - The lines are SBCL's, character for character.
  - What it leaves: TRACE refuses a function of the system's
    (#576), and a DEFUN of a traced name ends its trace
    (#577).
  - Checks: 14 new entries in tools/language.txt, all answered alike by
    SBCL, and two compiled texts in the self-test. Each entry stands by
    itself and shows no traced call as text: the host tests run an
    entry in two packages of one world, and SBCL writes a call with
    the package of its name. 12 planted mistakes: the
    checks noticed 11 at first, and all 12 after one more check.

- **LIST-LENGTH** (2026-12-18, version 0.0.198). `(list-length list)`
  is the length of a list, and NIL for one that leads back into itself.
  Issue #428.
  - Two walks go along the list, one twice as quick as the other: they
    meet only in a list that goes round.
  - A list that ends in something other than NIL is a TYPE-ERROR, and
    so is what is no list.
  - Checks: 12 new entries in tools/language.txt, all answered alike by
    SBCL, and one compiled text in the self-test. 4 planted mistakes, all
    noticed.

- **SPECIAL-OPERATOR-P and LOAD-TIME-VALUE** (2026-12-18, version
  0.0.199). SPECIAL-OPERATOR-P is true of the standard's 25 special
  operators and of no other name. LOAD-TIME-VALUE, the one of the 25
  that was missing, is there. Issue #500.
  - PROGV and LOAD-TIME-VALUE are macros here, which the standard
    allows, and are true by their names.
  - DEFUN and eight more names are special operators here and macros to
    the standard. They answer to MACRO-FUNCTION, and SPECIAL-OPERATOR-P
    is false for them, as in SBCL. That is the issue's second way, with
    the third.
  - LOAD-TIME-VALUE evaluates its form once, when the code around it is
    made, where no variable of that code is in sight.
  - The self-test's text for the limits (0.0.191) compiled a function of
    4,095 parameters. The compiler is not compiled yet where that text
    runs, and it took half a minute where the machine is emulated: the
    first x86_64 boot went from 93 s to 128 s on the Mac, and CI
    stopped it at its 180 s. The text compiles 60 parameters now, and
    tools/language.txt has the function of 1,000.
  - Checks: 13 new entries in tools/language.txt, all answered alike by
    SBCL, and one compiled text in the self-test. 7 planted mistakes, all
    noticed.
  - All five pieces from 0.0.195 on together: the ANSI suite passes
    20,290 of 21,953 tests (0.0.194: 20,217): 73 more, none
    fewer. The world loads in 845 ms (0.0.186: 840). The
    first x86_64 boot takes 99 s on the Mac (0.0.186: 93).
    With the kernels that check themselves, `make test-x86_64` and
    `make test-aarch64-gic2` pass.

- **A disk for the program that answers the ANSI suite** (2026-12-19,
  issue #400; the system is as it was). 256 tests of the suite ended at
  "no disk". `make ansi` now makes a FAT image of the suite's directory
  `sandbox/` with tools/mkdisk.py and hands it to the program, which
  keeps it in memory.
  - tools/ansi/disk.lisp stands in for the driver, lisp/disk.lisp: it
    reads and writes sectors of that memory. Above it is the system's
    own lisp/fat.lisp, as on a machine.
  - Nothing that a test writes reaches the computer's disk. Every
    chapter runs in a process of its own and begins with the image as
    it was made.
  - tools/ansi/rt.lisp runs each test with `/sandbox/` as the directory
    that a name without one is in, as the suite's own harness does.
  - What it leaves: four tests of the chapter on streams want a
    directory that the chapter on files makes (#593).

- **OPEN takes every direction and every :IF-EXISTS** (2026-12-19,
  version 0.0.200). OPEN knows `:direction :io` and `:probe`, all eight
  values of `:if-exists`, and `:if-does-not-exist`. WITH-OPEN-FILE
  takes declarations. Issue #544.
  - A stream of `:io` reads and writes at one place, which
    FILE-POSITION moves. `:probe` gives a stream that is closed already.
  - `:overwrite` writes over the file from its beginning, and `:append`
    behind its end. `:rename` keeps the old file as `name.bak`.
    `:new-version` and `:rename-and-delete` do what `:supersede` does:
    no file system here keeps versions.
  - `:if-does-not-exist` is `:error` for a stream that reads and beside
    `:overwrite` and `:append`, `:create` for other output, and NIL for
    `:probe`, as the standard has it.
  - `:if-exists` is `:error` when OPEN is told nothing. The standard
    says `:new-version`, which would put a new file in the place of the
    old one here. SBCL signals an error too. Two tests of the suite stop
    there, OPEN.OUTPUT.30 and OPEN.IO.30.
  - What it leaves: FINISH-OUTPUT writes nothing before CLOSE (#589),
    an `:element-type` that is an OR of ranges is refused (#594), and a
    stream still holds its whole file (#545). 0.0.213 and 0.0.214
    settled the first two.
  - Checks: five new entries in tools/session.txt, three texts in the
    self-test and a session in the manual. 8 planted mistakes, all
    noticed.

- **MAKE-LOAD-FORM and MAKE-LOAD-FORM-SAVING-SLOTS** (2026-12-19,
  version 0.0.201). MAKE-LOAD-FORM is a generic function: it gives the
  form `(find-class 'name)` for a class, and refuses an instance, a
  structure and a condition until a method says otherwise.
  MAKE-LOAD-FORM-SAVING-SLOTS writes the two forms for an instance of a
  class that DEFCLASS or DEFSTRUCT made. Issue #556.
  - Nothing here compiles to a file (#581), so nothing of the system's
    calls them. Programs written for other Lisps define the methods.
    Since 0.0.209 COMPILE-FILE calls MAKE-LOAD-FORM.
  - ALLOCATE-INSTANCE makes a structure too, with NIL in every slot.
  - SLOT-VALUE does not reach into a structure (#592), so the form that
    fills one sets each slot by its place.
  - Checks: 11 new entries in tools/objects.txt, all answered alike by
    SBCL, and a session in the manual. 6 planted mistakes, all noticed.

- **Logical pathnames** (2026-12-19, version 0.0.202).
  `"SYS:SITE;NOTES.TXT"` names a file by a host that a program made up.
  LOGICAL-PATHNAME, LOGICAL-PATHNAME-TRANSLATIONS and its SETF,
  TRANSLATE-LOGICAL-PATHNAME, TRANSLATE-PATHNAME and
  LOAD-LOGICAL-PATHNAME-TRANSLATIONS are there, and the type
  LOGICAL-PATHNAME. Issue #542.
  - Every function that takes the name of a file translates a logical
    pathname first. A stream that was opened by one says so.
  - The host SYS is there from the start and leads to `/clara`.
    LOAD-LOGICAL-PATHNAME-TRANSLATIONS reads a host from
    `SYS:SITE;host.TRANSLATIONS`.
  - A name is logical when what stands before its colon is a host that
    is defined. A host cannot be a number, which a volume is.
  - Words of a logical pathname go into a file's name in small letters.
  - Other than SBCL: LOGICAL-PATHNAME-TRANSLATIONS gives pathnames and
    not the strings that were set, and `(pathname "ROWS:A/B")` is an
    error.
  - EQUAL holds two logical pathnames apart by their versions, as SBCL
    does. Other pathnames are still EQUAL whatever their versions.
  - Checks: 11 new entries in tools/language.txt, four compiled texts
    in the self-test, two entries in tools/session.txt and a session in
    the manual. 7 planted mistakes, all noticed.

- **ENCODE-UNIVERSAL-TIME** (2026-12-19, version 0.0.203). The time
  that a second, a minute, an hour, a day, a month and a year are, at a
  time zone or where `clara:*time-zone*` says. Issue #210.
  - A year below 100 is the one within fifty years of now.
  - The time zone can be a part of an hour. DECODE-UNIVERSAL-TIME still
    takes whole hours (#209, done in 0.0.312).
  - FILE-WRITE-DATE needed it, which is why it came now.
  - Checks: six new entries in tools/language.txt and one compiled text
    in the self-test. 4 planted mistakes, all noticed.

- **ENSURE-DIRECTORIES-EXIST, FILE-WRITE-DATE and FILE-AUTHOR**
  (2026-12-19, version 0.0.204). ENSURE-DIRECTORIES-EXIST makes the
  directories of a name that are not there. FILE-WRITE-DATE says when a
  file was written. FILE-AUTHOR is NIL: no file system here keeps who
  wrote a file. Issue #543.
  - lisp/fat.lisp dates what it writes, in the time of the place that
    `clara:*time-zone*` names, as a FAT volume has it. A file that gets
    another name keeps its date.
  - A machine without a clock writes the first of January 1980, the
    first day that an entry can say.
  - A time zone that is no number of hours counts as Greenwich: a file
    is written whatever the variable was set to.
  - Checks: two new entries in tools/session.txt, new checks in the
    host tests on what lisp/fat.lisp writes into an entry, and a
    session in the manual. 7 planted mistakes: the checks noticed 6 at
    first, and all 7 after one more check.

- **A file has one name** (2026-12-19, version 0.0.205). TRUENAME,
  PROBE-FILE and DIRECTORY answer with one name for a file, however it
  was asked for: every directory from the top of its volume, each spelt
  as the disk spells it. Issue #547.
  - The volume is said only for a file that is not on the volume that a
    name without one is looked up on. So the name of a file of the
    system's stays `/clara/boot.lisp`.
  - Two names of one file have EQUAL truenames.
  - What it leaves: a name with `..` in it finds no file (#588).
    0.0.212 settled it.
  - Checks: one new entry in tools/session.txt, and three answers there
    that changed. 3 planted mistakes, all noticed.

- **DIRECTORY follows stars in directories** (2026-12-19, version
  0.0.206). A star in a directory of a pattern stands for every
  directory that fits, and `**` for every directory below, at any
  depth. A pattern that ends in a slash gives the directories
  themselves. Issue #541.
  - DIRECTORY walks the directories itself and asks the file system for
    one directory at a time.
  - `*.*` lists the directories of a directory with its files, as `*`
    does.
  - A directory that is not there gives nothing, and no error.
  - The editor's list of a directory puts the directory's name as it
    was asked for before each name (lisp/jaid.lisp).
  - Checks: two new entries in tools/session.txt and two lines in the
    manual. 7 planted mistakes: the checks noticed 4 at first, and all
    7 after three more checks.
  - All eight pieces together: the ANSI suite passes 20,656 of 21,953
    tests (0.0.199: 20,290): 366 more, none fewer. The chapters on
    files and on pathnames pass whole. The host tests have 140,213
    checks. The world loads in 850 ms (0.0.199: 845). The first x86_64
    boot takes 95 s on the Mac, and main's 94 s on the same day. The
    boot that collects at every safe point, emulated, takes 927 and
    929 s, and main's 890 and 893 s: 4% more. 500 collections take as
    long on both kernels, and the world has 62 functions more. With
    the kernels that check themselves, `make test-x86_64` and
    `make test-aarch64-gic2` pass.

- **STYLE-WARNING** (2026-12-19, version 0.0.207). The one condition
  type of the standard that was missing: a kind of WARNING, for a
  remark about style. A program names it, signals it and builds types
  of its own on it. Issue #579.
  - Nothing of the system signals one: the compiler makes no remarks
    about style.
  - Checks: two new entries in tools/language.txt, a compiled text in
    the self-test, and an entry of tools/session.txt that muffles one. 1
    planted mistake, noticed.

- **LOAD takes its keywords and any stream** (2026-12-19, version
  0.0.208). `:verbose`, `:print`, `:if-does-not-exist` and
  `:external-format`, with `*LOAD-VERBOSE*` and `*LOAD-PRINT*`. A
  stream that is no file's is read to its end. Issue #580.
  - `:verbose` writes `; loading #P"/hello.lisp"`, and `:print` the
    values of each form behind a semicolon. Both variables start as
    NIL, as SBCL's do.
  - `:external-format` takes `:default` and `:utf-8`, which is how a
    file's text is read.
  - With `:print`, and for a compiled file, LOAD reads the forms one by
    one in Lisp, and an error does not say the line. Any other file is
    loaded by the kernel as before, and its errors say the line.
  - Checks: two new entries in tools/language.txt, one in
    tools/session.txt, a compiled text in the self-test and a session in
    the manual. 6 planted mistakes, all noticed.

- **COMPILE-FILE** (2026-12-19, version 0.0.209). COMPILE-FILE writes
  a compiled file, COMPILE-FILE-PATHNAME names it, and LOAD takes it.
  With them `*COMPILE-FILE-PATHNAME*`, `*COMPILE-FILE-TRUENAME*`,
  `*COMPILE-VERBOSE*` and `*COMPILE-PRINT*`. Issue #581.
  - A compiled file is a text, of the type `fasl`. The kernel compiles
    every form that it evaluates, so there is no code to keep. The
    first line says what the file is, and LOAD knows it by that line.
  - The forms are written as the reader took them, every symbol with
    its package. EVAL-WHEN is settled as the standard has it for a
    file.
  - An instance or a structure in a form goes in as the two forms that
    MAKE-LOAD-FORM gives, in the order that the standard asks for. The
    14 tests MAKE-LOAD-FORM.ORDER of the suite pass.
  - What it leaves: a macro is expanded when the file is loaded, so one
    that is there only at compile time is missing then (#607).
    MACROLET at the top level is one form (#608). A list
    that leads back into itself, a hash table and a function have no
    text in a compiled file (#609).
  - Checks: one new entry in tools/language.txt, one in
    tools/session.txt, a compiled text in the self-test and a session in
    the manual. 14 planted mistakes, all noticed.

- **PROVIDE, REQUIRE and `*MODULES*`** (2026-12-19, version 0.0.210).
  `(provide "name")` puts a name on `*MODULES*`, and `(require "name"
  "file.lisp")` loads the file unless the name is there. Issue #582.
  - Without a file, REQUIRE signals an error for a module that nothing
    provided. Nothing looks for a module on a disk, and Parker is not
    asked.
  - Letters of either case make different names, as in SBCL.
  - Checks: one new entry in tools/language.txt, one in
    tools/session.txt, and a compiled text in the self-test that
    WITH-COMPILATION-UNIT shares. 4 planted mistakes, all noticed.

- **WITH-COMPILATION-UNIT** (2026-12-19, version 0.0.211). It
  evaluates its forms as PROGN does and takes `:override`. COMPILE-FILE
  holds no warning back, so there is nothing to gather. Issue #583.
  - Checks: one new entry in tools/language.txt, and a form in an entry
    of tools/session.txt and in a text of the self-test. 2 planted
    mistakes, both noticed.

- **`..` in the name of a file** (2026-12-19, version 0.0.212). The
  file functions take a `..` out of a name together with the directory
  before it, before they ask the file system: `/letters/2026/../a.txt`
  is `/letters/a.txt`. Issue #588.
  - A name that leads above the top of its volume is a FILE-ERROR.
  - A pathname keeps its `:up`, and MERGE-PATHNAMES leaves it.
  - The directory before a `..` is not looked for: the name alone
    says where the file is.
  - Checks: an entry in tools/session.txt and a compiled text in the
    self-test. 3 planted mistakes, all noticed.

- **FINISH-OUTPUT writes the file** (2026-12-19, version 0.0.213).
  FINISH-OUTPUT and FORCE-OUTPUT write a file as it stands, and its
  stream stays open: a second stream reads what the first has written
  so far. Issue #589.
  - The file is written whole each time. A CLOSE with `:abort t`
    afterwards leaves it as it was written then.
  - What it leaves: a stream still holds its whole file (#545).
  - Checks: an entry in tools/session.txt. 2 planted mistakes, both
    noticed.

- **An OR of ranges as an element type** (2026-12-19, version
  0.0.214). OPEN takes an `:element-type` that is an OR of types of
  integers: the stream is as wide as the widest of them, and signed
  when one of them is. Issue #594.
  - Checks: an entry in tools/session.txt and a compiled text in the
    self-test. 3 planted mistakes, all noticed.

- **Macro characters** (2026-12-19, version 0.0.215). A program gives
  a character a function of its own, or the meaning of another
  character: SET-MACRO-CHARACTER, GET-MACRO-CHARACTER,
  MAKE-DISPATCH-MACRO-CHARACTER, SET-DISPATCH-MACRO-CHARACTER,
  GET-DISPATCH-MACRO-CHARACTER and SET-SYNTAX-FROM-CHAR. Issue #507.
  - A readtable has a table of what single characters mean. The reader
    in C asks it at every character (`meaning_under` in
    kernel/lisp/read.c). A readtable that was told nothing has no
    table, and the reader goes as it did.
  - The reader reads a text, and a function wants a stream. For a
    function of Lisp's the reader calls `%READER-MACRO`, which makes a
    stream that stands behind the character, and the reader goes on
    from where the function left that stream.
  - A character that is given the function of `(`, `)`, `'`, `"`, `;`,
    a backquote, a comma or `#` does that character's work in C.
    GET-MACRO-CHARACTER gives a name for each of the eight, as SBCL
    does.
  - The printer puts a name between bars when the readtable makes
    something else of one of its characters. PEEK-CHAR, READ and
    READ-DELIMITED-LIST go by the readtable. So do the prompt and LOAD.
  - 48 tests of the ANSI suite pass that did not: 37 on the reader, six
    that ask for the names, three of LOAD and COMPILE-FILE and two of
    PEEK-CHAR. The chapter on system construction passes whole. 82
    more tests of SET-SYNTAX-FROM-CHAR run and pass, under names that
    the count does not know: the suite names them by CHAR-NAME, which
    is `REVERSE_SOLIDUS` in SBCL for a character that has no name here.
  - What it leaves: what a function reads with READ knows nothing of
    the labels and of the backquote around it, the function gets a
    stream of the reader's making, and it may be called twice for one
    place (#611). The terminal and the editor colour parentheses by
    the standard characters (#612). A readtable that is set at the
    prompt reaches the files that the system loads for itself, as
    `*READ-BASE*` does (#510).
  - Checks: 36 new entries in tools/language.txt, all answered alike
    by SBCL; five in tools/session.txt, one of them a form that is
    typed over three lines under a readtable of the prompt's own;
    ten compiled texts in the self-test; a session in the manual. Of
    49 mistakes planted in the code one at a time, these notice 47,
    and the other two change no answer.

- **Twenty-nine tests that were answered otherwise** (2026-12-19,
  version 0.0.216). The ANSI suite has tests that ClaraOS evaluated to
  the end and answered with other values than they name. Issue #402.
  - COMPILE answers three values, as COMPILE-FILE does: the function or
    the name, whether anything warned, and whether anything warned that
    was no STYLE-WARNING.
  - MULTIPLE-VALUE-SETQ writes a name of SYMBOL-MACROLET's as SETF
    writes a place, and answers the first value when it has no
    variable.
  - INCF and DECF read the place after the amount is evaluated:
    `(incf x (setf x 1))` is 2.
  - COUNT with `:from-end` asks the test and the key about the last
    element first.
  - EXPORT takes a symbol that the package only inherits, which becomes
    one of the package's own first.
  - A method's parameters go with its generic function's in `&rest` and
    `&key` too (CLHS 7.6.4). CALL-NEXT-METHOD refuses arguments that
    other methods fit than fit the call's.
  - TYPE-OF gives the class itself when FIND-CLASS does not find the
    class under its name, and STRUCTURE-OBJECT is of the class
    STRUCTURE-CLASS.
  - 46 tests of the ANSI suite pass that did not: 29 of the issue's
    82, and 17 more that asked for the same things, eight of DEFMETHOD
    and ADD-METHOD, five of COUNT and four of the packages. 64 of the
    82 pass now.
  - What it leaves, of the issue's 82 tests: four of SLOT-EXISTS-P
    (#592), `DEFGENERIC.32` (#268, done in 0.0.313), `EXPORT.5` (#534,
    done in 0.0.310), `DCF-FUNS`,
    which wants GET-SETF-EXPANSION (#513), ten that want a vector of
    the element type NIL to be a string (#613), and
    `COERCE.ERROR.10` (#614).
  - Checks: 16 new entries in tools/language.txt, all answered alike
    by SBCL. They notice each of 17 mistakes planted in the code one
    at a time.

- **A vector inside a backquote** (2026-12-19, version 0.0.217). The
  reader takes a vector inside a backquote, with a comma in it or
  without one: `` `#(1 ,x) `` is the vector of 1 and the value of `x`.
  Issue #587.
  - The vector is read as the standard says it:
    `` `,(apply #'vector `(1 ,x)) ``. The evaluator and the compiler
    know nothing new, and both printers write the form back as
    `` `#(1 ,X) ``. With a number before it, `` `#3(a ,x) ``, the last
    item fills the rest when the form is evaluated.
  - A vector without a comma is made anew at every evaluation too, as
    SBCL makes it and as a list inside a backquote is. A structure and
    an array of several dimensions without a comma are the objects that
    a quote gives.
  - 16 tests of the ANSI suite pass that did not: the seven
    PRINT.BACKQUOTE.RANDOM tests, and nine of the types, whose lists
    the suite makes with a backquote that holds a vector.
  - What it leaves: a structure and an array of several dimensions
    with a comma in them inside a backquote are refused
    (#615).
  - Checks: nine new entries in tools/language.txt, all answered
    alike by SBCL; one in tools/session.txt, typed at a prompt and
    written by the pretty printer; eight texts for the reader and two
    for the evaluator in the self-test, and a compiled one. They
    notice each of 15 mistakes planted in the code one at a time.

- **CCASE, CTYPECASE and `*BREAK-ON-SIGNALS*`** (2026-12-19, version
  0.0.218). The three names of the chapter on conditions that were not
  there. Issue #435.
  - `(ccase place clause...)` and `(ctypecase place clause...)` are
    ECASE and ETYPECASE for a place, with the restart STORE-VALUE: what
    it is invoked with goes into the place, and the clauses are gone
    through again. The forms inside the place are evaluated once, as
    SBCL evaluates them, so the value goes where the key came from.
  - ECASE and ETYPECASE signal a TYPE-ERROR, as the standard says,
    where they signalled a SIMPLE-ERROR: the datum is the key, and the
    expected type is `(member key...)` or `(or type...)`. T and
    OTHERWISE in the place of a clause's keys are keys in ECASE and
    CCASE, which have no clause for the rest.
  - `*BREAK-ON-SIGNALS*` is a type, NIL at first. A condition of that
    type comes to BREAK before any handler is asked, whether SIGNAL,
    ERROR or WARN signals it or the kernel does, and CONTINUE goes on
    to the handlers. The variable is NIL while BREAK has the program.
  - 64 tests of the ANSI suite pass that did not: 32 of CCASE, 16 of
    CTYPECASE, 11 of ECASE and two of ETYPECASE, which wanted the
    TYPE-ERROR, and three of the symbols.
  - Checks: 16 new entries in tools/language.txt, all answered alike
    by SBCL; four in tools/session.txt, three of them in the debugger;
    two compiled texts in the self-test. They notice each of 20
    mistakes planted in the code one at a time.

- **Places of a program's own** (2026-12-19, version 0.0.219). A
  program says how a place of its own is read and written:
  DEFINE-SETF-EXPANDER, GET-SETF-EXPANSION, DEFINE-MODIFY-MACRO and the
  long form of DEFSETF. Issue #513; DESIGN.md, "Places of a program's
  own".
  - The issue's second way. SETF and the macros that read a place and
    write it ask for a program's expander first, and keep their own
    ways for the places of the language. INCF, PUSH, POP, ROTATEF,
    SHIFTF, PSETF, REMF, CCASE and the rest know a program's places
    without a change of their own.
  - GET-SETF-EXPANSION gives the five values of any place. For a place
    of the language's the form that writes it is a SETF of the place
    with its inner forms in variables, and for a name that only a
    function `(setf name)` writes it is a call of `#'(setf name)`.
  - The long DEFSETF takes its lambda list as a function's, with
    `&optional`, `&rest` and `&key`, and several new values. Its body
    stands in a block of the reader's name and closes over what is
    around the DEFSETF.
  - A text in a DEFSETF or a DEFINE-SETF-EXPANDER is what
    `(documentation name 'setf)` gives.
  - 34 tests of the ANSI suite pass that did not. The issue's 32 all
    pass, 30 of them newly, and with them `DCF-FUNS`, which #402 left
    for this, `DCF-MACROS` and two of DOCUMENTATION's for SETF.
  - What it leaves: `(values ...)`, `(the ...)` and `(apply ...)` are
    no places (#616).
  - Checks: 36 new entries in tools/language.txt, all answered alike
    by SBCL; one in tools/session.txt, a file that defines three
    places and is compiled by them; a compiled text in the self-test.
    They notice each of 27 mistakes planted in the code one at a time.
- **Compiler macros** (2026-12-19, version 0.0.220).
  DEFINE-COMPILER-MACRO and COMPILER-MACRO-FUNCTION, and a compiler
  that asks them. Issue #514; DESIGN.md, "Compiler macros".
  - The issue's second way. The compiler asks a name's compiler macro
    where it converts a call of the name's function for everybody,
    written `(name ...)` or `(funcall #'name ...)`, and compiles what
    the macro gives. A macro that gives the call back gets the call
    compiled.
  - It does not ask where a declaration says `(notinline name)`, nor
    for a function or a macro of FLET, LABELS or MACROLET.
    `(declaim (notinline name))` says it for the whole world, and
    `(declare (inline name))` takes that back for one body. Both
    declarations were read and dropped before.
  - A function `(setf name)` can have one. Its macro gets the call as
    the standard writes it, `(funcall #'(setf name) new ...)`, also for
    a SETF of the place.
  - A kernel compiles what is typed at the prompt, so a compiler macro
    counts there. The evaluator never asks one.
  - A compiler macro that signals an error makes its call fail when
    the call runs, as a macro's does. SBCL warns and compiles the call.
  - COMPILE-FILE evaluates a DEFINE-COMPILER-MACRO as it meets it and
    writes it into the compiled file, as it does a DEFMACRO. A compiled
    file holds forms, which LOAD compiles: the functions of the file
    are compiled by its compiler macros as the file is loaded.
  - 22 tests of the ANSI suite pass that did not: the 11 of
    DEFINE-COMPILER-MACRO, five of DOCUMENTATION, PROCLAIM.ERROR.4 and
    .5, and four of the symbols. The issue's 18 are among them.
  - Checks: 14 new entries in tools/language.txt, all answered alike
    by SBCL; eight in tools/session.txt, among them a file that is
    compiled by its own compiler macro; a compiled text in the
    self-test. They notice each of 22 mistakes planted in the code one
    at a time.
- **DEFINE-SYMBOL-MACRO** (2026-12-19, version 0.0.221). A name that
  stands for a form everywhere, as SYMBOL-MACROLET makes one for a
  body. Issue #511.
  - The issue's second way: a flag on the symbol beside the form on
    its property list. A name that is no symbol macro costs the
    evaluator the look at one bit, and only where no frame binds the
    name and it is not special.
  - The evaluator, SETQ and MACROEXPAND-1 know such a name, and the
    compiler asks MACROEXPAND-1. SETF, INCF, PUSH, ROTATEF, PSETQ and
    MULTIPLE-VALUE-SETQ write the form as a place, since they ask
    MACROEXPAND-1 too.
  - A binding hides it: LET, a parameter, SYMBOL-MACROLET.
  - A special variable or a constant cannot become a symbol macro,
    which is a PROGRAM-ERROR as in SBCL, and DEFVAR, DEFPARAMETER and
    DEFCONSTANT refuse a name that is one. SBCL's DEFCONSTANT takes
    such a name and makes it a constant.
  - MACROEXPAND-1 gives the form as it was written. The evaluator
    works on a copy, where it keeps the expansions of macro calls.
  - COMPILE-FILE evaluates a DEFINE-SYMBOL-MACRO as it meets it and
    writes it into the compiled file.
  - Five tests of the ANSI suite pass that did not: the three of
    DEFINE-SYMBOL-MACRO.ERROR, EVAL-AND-COMPILE-MACROS and the symbol.
  - Checks: 17 new entries in tools/language.txt, all answered alike
    by SBCL; 11 in tools/session.txt, among them a file that defines
    a name for a form and is compiled by it; a compiled text in the
    self-test. They notice each of 18 mistakes planted in the code one
    at a time.
- **`*MACROEXPAND-HOOK*`** (2026-12-19, version 0.0.222). The
  function that every expansion goes through. Issue #512; DESIGN.md,
  "`*MACROEXPAND-HOOK*`".
  - The issue's second way: every expansion calls the hook, with the
    function that expands, the form and the environment. MACROEXPAND-1
    and MACROEXPAND, the evaluator, and the compiler for a macro, a
    macro of MACROLET, a compiler macro and a name that stands for a
    form.
  - The variable holds the symbol FUNCALL to begin with, as in SBCL.
    While it holds that or the function, an expansion pays the look at
    one variable.
  - A kernel compiles what is typed, so a hook hears of a form's
    macros while the form is compiled, before it runs. A hook that is
    bound inside the form hears of what MACROEXPAND, EVAL and COMPILE
    expand under it.
  - One test of the ANSI suite passes that did not, the symbol.
  - Checks: 11 new entries in tools/language.txt, all answered alike
    by SBCL; 14 in tools/session.txt; two texts in the self-test, one
    of them for the evaluator alone. They notice each of 12 mistakes
    planted in the code one at a time.
- **The two readers of ARITHMETIC-ERROR** (2026-12-19, version
  0.0.223). A division by zero says which function divided and the two
  numbers it had. Issue #523.
  - The issue's first way: ARITHMETIC-ERROR has the slots OPERATION
    and OPERANDS, with ARITHMETIC-ERROR-OPERATION and
    ARITHMETIC-ERROR-OPERANDS to read them. /, FLOOR, TRUNCATE,
    CEILING, ROUND, their four kin with an F, MOD and REM fill both
    for a division by zero (`lisp_dividing` and
    `lisp_division_by_zero`, kernel/lisp/eval.c), and EXPT does for
    zero to a negative power.
  - The operation is the function that the program called, with the
    numbers it gave: `(floor 7 0)` says FLOOR and `(7 0)`, also for a
    ratio, a float and a complex number. SBCL says / for FLOOR and MOD
    of integers, its own inner numbers for a ratio, and NIL for a float
    on a Mac. For / of integers and for EXPT the two agree.
  - Every other arithmetic error answers NIL to both: an overflow, and
    the division by zero of `(log 0)`. SBCL 2.6.10 on a Mac says the
    same; SBCL 2.6.0 on Linux says LOG and `(0)`.
  - Nine tests of the ANSI suite pass that did not: seven of
    ARITHMETIC-ERROR and its two readers, and the two symbols.
  - Checks: 19 new entries in tools/language.txt, all answered alike
    by SBCL; five in tools/session.txt; one text in the self-test.
    They notice each of 16 mistakes planted in the code one at a time.
- **SLEEP with a part of a second** (2026-12-19, version 0.0.224).
  `(sleep 0.5)` waits half a second, where it was refused. Issue #409.
  - SLEEP takes a real number that is not negative: an integer, a
    ratio or a float. The timer counts a hundred ticks to a second,
    and a time between two ticks lasts until the later one: `(sleep
    1/3)` waits 34 ticks, and `(sleep 1/1000)` one.
  - A float is taken as the rational that it is (`ticks_of`,
    kernel/lisp/thread.c), so nothing is lost before the rounding.
  - `clara:wait-event` takes its milliseconds through the same
    function, and a part of a millisecond with them.
  - A time below zero, and what is no real number, are TYPE-ERRORs as
    before; the type they want is `(REAL 0 1099511627776)` now.
  - 12 tests of the ANSI suite pass that did not: SLEEP.2 to .13,
    which sleep a ratio or a float.
  - Checks: 15 new entries in tools/language.txt, all answered alike
    by SBCL; five in tools/session.txt; one compiled text in the
    self-test. Eight
    mistakes planted in the change were all noticed, seven by those
    and one, in what CLARA:WAIT-EVENT waits, by the session.
- **A bound that names no part is a TYPE-ERROR** (2026-12-19, version
  0.0.225). A program can tell a wrong `:start` or `:end` by its type.
  Issue #488, the half of #473 that stayed open.
  - The issue's second way: the condition is a TYPE-ERROR of the bound
    that is wrong. The start is one of the integers from 0 to the
    length; when it is, the end is the one that is wrong, and it had
    to be an integer from the start to the length. `(subseq "abc" 2
    5)` has the datum 5 and the type `(INTEGER 2 3)`, as ELT has the
    places of a sequence for its type.
  - SBCL signals a TYPE-ERROR for each as well, with the pair of
    bounds for its datum when the two do not fit, and one bound when
    it can be no index. A handler that asks for the type of condition
    sees no difference; one that reads the datum does.
  - Every function with `:start` and `:end` comes through `%no-part`
    (lisp/boot.lisp) or `no_part` (kernel/lisp/builtin.c), a string's
    part and the comparisons of strings. MAKE-STRING-INPUT-STREAM and
    PARSE-NAMESTRING have words of their own and the same condition.
    The words of every refusal are the ones that were.
  - A list that a function walks and never measures has no upper end
    in its type: `(INTEGER 0)`.
  - 24 tests of the ANSI suite pass that did not: 12 of FILL, eight of
    WRITE-SEQUENCE and four of READ-SEQUENCE. The issue named the
    first four.
  - Checks: 12 new entries in tools/language.txt with 108 forms, all
    answered alike by SBCL; four in tools/session.txt; one compiled
    text in the self-test. They notice each of 17 mistakes planted in
    the code one at a time.
- **Where a program runs** (2026-12-19, version 0.0.226). The seven
  functions of the environment that were not there. Issue #584.
  - The issue's first way: each answers from what the system knows.
    MACHINE-TYPE is `"ARM64"` or `"X86-64"`, the name that
    `*FEATURES*` has for the machine. SOFTWARE-TYPE and
    SOFTWARE-VERSION are `"ClaraOS"` and the kernel's version, as the
    two LISP-IMPLEMENTATION functions answer: the system is the
    software.
  - MACHINE-VERSION, MACHINE-INSTANCE, SHORT-SITE-NAME and
    LONG-SITE-NAME answer NIL, which the standard lets them. Nobody
    has told the system which processor it runs on, which computer
    that is or where it stands. Asking the processor and the owner is
    the issue's second way (#617).
  - All seven are primitives (kernel/lisp/builtin.c), and an argument
    is a PROGRAM-ERROR.
  - 21 tests of the ANSI suite pass that did not: two for each of the
    seven functions, and the seven symbols.
  - Checks: 10 new entries in tools/language.txt, all answered alike
    by SBCL; two in tools/session.txt; one text in the self-test, with
    an answer for each architecture. Seven mistakes planted in the
    change were all noticed.

- **GET-INTERNAL-RUN-TIME** (2026-12-19, version 0.0.227). How long
  the calling thread has been at work. Issue #585.
  - The issue's first way: the time of the thread that asks. Every
    tick of the timer counts for the thread that it finds running
    (`thread_tick`, kernel/thread.c), and the function gives that
    thread's count, in the units of GET-INTERNAL-REAL-TIME, a hundred
    to the second.
  - What a thread waited is not in it: asleep, for a lock, for a key
    or for its turn. The collector's work is in the time of the thread
    that it ran in.
  - A tick counts whole for the thread that it finds. Work that lasts
    is timed right to a tick or two; work that always ends between two
    ticks goes uncounted.
  - TIME still says the clock's time alone.
  - Five tests of the ANSI suite pass that did not: the four of
    GET-INTERNAL-RUN-TIME and the symbol.
  - Checks: eight new entries in tools/language.txt, all answered
    alike by SBCL, a sleep that costs no run time and a loop that
    does among them; one in tools/session.txt; one compiled text in
    the self-test. They notice each of four mistakes planted in the
    code one at a time.
- **DRIBBLE, ED and INSPECT** (2026-12-20, version 0.0.228). Three
  tools for a person at a prompt. Issue #586.
  - `(inspect object)` is a DESCRIBE that asks, at the prompt and on
    `*QUERY-IO*`. It numbers the parts of the object: the elements of
    a list or a vector, the slots of a structure or an instance, the
    entries of a hash table, what a symbol has. A number looks at a
    part, U goes back up, S with a number and a form sets a part, Q
    ends it.
  - `(dribble "file")` records the prompt that called it: for a
    window's prompt, that window. The record is two streams in the
    place of `*STANDARD-INPUT*` and `*STANDARD-OUTPUT*`, so the
    listener is as it was. The file is added to, as SBCL adds to it.
    `(dribble)` with no record open does nothing, where SBCL signals
    an error.
  - `(ed)` and `(ed "file")` open Emma in a thread and a window of its
    own, as the launcher does, and answer with the thread. The prompt
    does not wait.
  - What it leaves: `(ed 'name)` is refused, since nothing keeps the
    text that defined a function (#618). The debugger's
    lines and a warning are not in a record, and INSPECT shows no
    parts of an array of several dimensions (#619).
  - Nine tests of the ANSI suite pass that did not: the three symbols,
    INSPECT.ERROR.1 and .2, DRIBBLE.ERROR.1, ED.ERROR.1,
    DOCUMENTATION.FUNCTION.T.9, and CL-FUNCTION-SYMBOLS.1, which asks
    that every function of the standard is one: they all are now.
  - Checks: six new entries in tools/language.txt, all answered alike
    by SBCL; 13 in tools/session.txt: a record of two parts, an
    inspection that walks into a structure and sets a slot, and Emma
    opened twice. 21 mistakes planted in the change were all noticed,
    18 of them by the session.
- **`*PRINT-CIRCLE*`** (2026-12-20, version 0.0.229). The printer
  writes back what the reader takes since 0.0.113: `#1=` and `#1#`.
  Issue #439.
  - With the variable true, an object that is in a text more than once
    is written the first time, behind `#1=`, and is `#1#` after that.
    `(let ((x (list 1))) (list x x))` is `(#1=(1) #1#)`, and a list
    that is its own rest is `#1=(1 2 . #1#)`: it has an end, and it
    reads back as it was.
  - The printer in C goes through the object once before it writes,
    by the same steps and with nothing written, and keeps what it
    comes to in a table (kernel/lisp/print.c). Every round of a piece
    of writing does both, so the rounds agree.
  - What gets a label is what SBCL gives one: every object but a
    number, a character and a symbol that is in a package. So a
    string does, and a symbol in no package.
  - `*PRINT-CIRCLE*` starts as NIL. WRITE and WRITE-TO-STRING take
    `:CIRCLE`, WITH-STANDARD-IO-SYNTAX binds the variable to NIL, and
    what a condition says is written without labels, like the
    printer's other variables have it there.
  - The pretty printer gives out no labels. While the variable is
    true it asks the printer whether the outermost object holds
    something twice, and hands such an object over whole: one line,
    written as the printer writes a list.
  - What it leaves: the pretty printer's own labels, and a method of
    PRINT-OBJECT, whose parts are a text of their own (#620).
  - 25 tests of the ANSI suite pass that did not: the issue's three
    of PRINT.CONS, PRINT.VECTOR.CIRCLE.1 and PRINT.ARRAY.CIRCLE.1;
    PRINT.CONS.RANDOM.2, which writes lists that lead into themselves
    at random and reads them back; nine that bind the variable; eight
    of the pretty printer, which expect the text that the printer
    writes; WITH-STANDARD-IO-SYNTAX.5 and the symbol. PPRINT-POP.7 and
    .8 want labels inside a block (#620).
  - Checks: 30 new entries in tools/language.txt, all answered alike
    by SBCL; eight in tools/session.txt; one compiled text in the
    self-test, and two older ones that said the variable was not
    there. Of 21 mistakes planted in the change, these noticed
    20 at once; the 21st, a table that forgot what it held when it
    grew, passed until an entry stopped naming the object a third
    time.
  - All twenty-three pieces from 0.0.207 on together: the ANSI suite
    passes 21,174 of 21,953 tests (0.0.206: 20,656): 518 more, none
    fewer. The host tests have 140,665 checks. The first x86_64 boot
    takes 102 s on the Mac, and main's 96 s the same hour: the
    self-test has 37 texts more. The boot that collects at every safe
    point, emulated, takes 1,136 and 1,139 s, and main's 1,050 and
    1,056 s: 8% more, for 5% more collections in a world that has 113
    functions more. 500 collections take 2,410 ms, and main's 2,350,
    three boots of each: no more apart than one boot is from the next.
    With the kernels that check themselves, `make test-x86_64` and
    `make test-aarch64-gic2` pass. The last runs caught three things
    that the checks of the pieces had not: lisp/clos.lisp named
    functions of the kernel where SBCL reads it, a structure of the
    session had the name of a class in tools/objects.txt, and two
    examples of the manual had names of later examples.
- **LOOP rejects a loop that is not possible, with a PROGRAM-ERROR**
  (2026-12-20, version 0.0.230). LOOP accepted a loop that named a
  variable two times, collected `into` a variable of the loop, or gave
  its value in two clauses. Issue #596.
  - LOOP rejects each of these when it expands the loop: `LOOP: two
    clauses name the variable X`, `LOOP: INTO cannot gather into FOO,
    which is a variable of the loop already`, `LOOP: two clauses give
    the loop its value`. A pattern such as `(x . x)` is the same error.
    A hash table key and value with one name are the same error.
  - Each error of lisp/loop.lisp is a PROGRAM-ERROR, the second
    alternative of the issue and the behavior of SBCL. One function,
    REFUSE, signals them all.
  - ALWAYS, NEVER and THEREIS continue to go together. A clause that
    collects `into` a variable can be adjacent to them. LOOP rejects
    only two clauses that give the loop its value.
  - 38 more tests of the ANSI suite pass.
- **LOOP reads a type after a variable** (2026-12-20, version 0.0.231).
  `fixnum`, `float`, `t` and `nil` can be immediately after a variable,
  and each type can be after `of-type`. Issue #597.
  - A `with` variable that has a type and no value starts at the zero of
    the type. That is 0 for an integer type, 0.0 for `float`, 0.0d0 for
    `double-float`, and NIL for all other types. A list of types goes
    with a list of variables, `(a b c) of-type (fixnum float t)`.
  - A sum and a count with a type are numbers of that type. `sum i
    of-type double-float` with no items gives 0.0d0, and `count x into n
    float` counts in floats. MAXIMIZE and MINIMIZE keep the number that
    they got, as SBCL does.
  - LOOP does not compare a value with the type in other positions.
  - 16 more tests of the ANSI suite pass.
- **LOOP: NIL for a counter, MINIMIZE with MAXIMIZE, `it`, and a list
  with an atom at its end** (2026-12-20, version 0.0.232). Four small
  items of the standard. Issue #598.
  - `for nil from 10 to 15` counts and does not keep the number.
  - MINIMIZE and MAXIMIZE collect one value together, because the two
    keep a number.
  - `it` is the value of the test in the clause immediately after the
    test, and in no other position. After `and`, `it` is the variable of
    the program.
  - `for x in '(a . b)` is a TYPE-ERROR when the loop comes to the atom,
    as with ENDP. Before, the loop stopped with no message.
  - One item stays, by design: a counter that `finally` returns is the
    value that stopped the loop, 6 after `from 1 to 5`, as in SBCL.
    LOOP.1.40 to .43 want 5, and the suite identifies them as a problem
    in the text of the standard.
  - 12 more tests of the ANSI suite pass. With the two entries above,
    the iteration chapter passes 839 of 843.
  - Checks, for the three: 65 new entries in tools/language.txt, for
    which SBCL gives the same answers. lisp/loop.lisp in SBCL gives the
    same text for each error, character by character.
- **DEFCLASS and DEFGENERIC reject an incorrect form with a
  PROGRAM-ERROR** (2026-12-20, version 0.0.233). DEFCLASS accepted a
  slot or an option two times, and the errors of the object system were
  plain errors. Issue #599.
  - New errors of DEFCLASS: a slot two times. `:initform`,
    `:allocation`, `:type` or `:documentation` two times in a slot. A
    slot option with no value after it. `:default-initargs`,
    `:documentation` or `:metaclass` two times. A keyword two times
    after `:default-initargs`.
  - These errors and the older errors are PROGRAM-ERRORs, the first
    alternative of the issue. They are: An incorrect DEFCLASS or
    DEFGENERIC form. A DEFMETHOD or a reader for the name of a function
    that is not generic. A call with a keyword that no method accepts. A
    call with an odd number of keyword arguments.
  - lisp/clos.lisp signals them through WRONG-PROGRAM, the seventeenth
    function that lisp/host/objects.lisp gives SBCL for that file.
  - Two differences from SBCL: ClaraOS rejects `:allocation :nowhere`,
    and SBCL makes the class. A `:documentation` that is not a string is
    a plain error here and a TYPE-ERROR in SBCL.
  - 32 more tests of the ANSI suite pass: DEFCLASS.ERROR.1 to .22, nine
    of DEFGENERIC.ERROR and DEFMETHOD.ERROR.15.
- **A class before its superclass** (2026-12-20, version 0.0.234).
  ClaraOS rejected `(defclass kayak (vessel) ...)` until VESSEL had a
  definition. Thus the files of a program had only one possible
  sequence. Issue #600.
  - DEFCLASS makes the class, and the class waits. A stand-in has the
    position of the superclass in the direct superclasses. It is a class
    of the type CLARA.MOP:FORWARD-REFERENCED-CLASS, as in SBCL.
  - A class that waits has a name, and you can write methods for it.
    MAKE-INSTANCE of it, or of a subclass, is an error that names the
    superclass that is not there. CLARA.MOP:CLASS-FINALIZED-P gives NIL.
  - After you define the superclass, the subsequent use of the waiting
    class calculates its precedence list and its slots. It also does the
    checks that DEFCLASS did not do before. Thus that first use rejects
    a class sequence that is not possible, and a structure as the
    superclass.
  - A class that you define again with a superclass that is not there
    waits too. ClaraOS updates its instances when you can use the class.
  - What stays: FIND-CLASS of the name that is not there is an error,
    and SUBTYPEP rejects a class that waits. A class with `:metaclass`
    cannot wait (#621).
  - 4 more tests of the ANSI suite pass: DEFCLASS.FORWARD-REF.1 to .4.
- **The call rejects a method that does not agree with its method
  combination** (2026-12-20, version 0.0.235). A generic function with
  `+` or a different short combination rejected a method with other
  qualifiers at the definition of the method. Issue #601.
  - DEFMETHOD accepts the method, the first alternative of the issue. A
    call that the method is applicable to is an error that names it:
    `SUM has the method #<STANDARD-METHOD SUM (SYMBOL)>, with nothing
    before its parameters: it can be + or :AROUND`. A call that the
    method is not applicable to is correct.
  - The standard combination does the same for a method with a qualifier
    that is not `:before`, `:after` or `:around`, or with more than one
    qualifier.
  - REMOVE-METHOD removes such a method. A second DEFGENERIC continues
    to remove it.
  - 20 more tests of the ANSI suite pass: two for each of the nine short
    combinations, one more for `append`, and
    DEFINE-METHOD-COMBINATION-LONG.01.2.
  - Checks, for the three: 25 new entries in tools/objects.txt.
    lisp/clos.lisp in SBCL gives the same text for each answer, and the
    CLOS of SBCL gives the same answers. Four changed lines in
    tools/resumed.txt. A session in the manual for the class that waits.
- **FORMAT: a width that is less than zero is no width** (2026-12-20,
  version 0.0.236). ClaraOS rejected `(format nil "~vD" -5 42)`. Issue
  #602.
  - `~A`, `~S`, `~D`, `~B`, `~O`, `~X` and `~R` ignore a width that is
    less than zero, the third alternative of the issue. SBCL rejects it,
    and the suite wants the text.
  - FORMAT continues to reject a width step that is less than one,
    `~5,0A`.
  - `~F` in a field that is too narrow for a digit on each side of the
    point stays as SBCL writes it. Eight tests of the suite want a
    different text.
  - 34 more tests of the ANSI suite pass.
  - Checks: two in lisp/host/tests.lisp, with the other positions where
    lisp/format.lisp is different from SBCL by design.
- **DEFPACKAGE rejects a definition that is not possible** (2026-12-20,
  version 0.0.237). DEFPACKAGE accepted an option two times, and a name
  that two options put into the package. Issue #603.
  - These are PROGRAM-ERRORs, the first alternative of the issue:
    `:size` or `:documentation` two times. An option that DEFPACKAGE
    does not know. A name after two of `:shadow`,
    `:shadowing-import-from`, `:import-from` and `:intern`. A name after
    `:export` and `:intern`.
  - DEFPACKAGE examines the options before it makes the package. A
    definition that it rejects makes no package.
  - 11 more tests of the ANSI suite pass: DEFPACKAGE.13 to .23.
- **A deleted package has no name** (2026-12-20, version 0.0.238).
  PACKAGE-NAME gave the name that a package had before DELETE-PACKAGE.
  Issue #604.
  - DELETE-PACKAGE removes the name and the nicknames from the package,
    the first alternative of the issue. PACKAGE-NAME gives NIL, and a
    program can use that as the indication. The printer writes
    `#<PACKAGE (deleted)>`.
  - The symbols that had their home in the package have no home package,
    as in SBCL. SYMBOL-PACKAGE gives NIL, and the printer writes
    `#:NAME`.
  - What stays: INTERN, USE-PACKAGE, EXPORT and the reader accept a
    deleted package (#622).
  - 11 more tests of the ANSI suite pass: the eight DELETE-PACKAGE tests
    of the issue, DELETE-PACKAGE.5, PACKAGE-NAME.13 and
    PRINT.SYMBOL.PREFIX.8.
- **CONTINUE for three package errors** (2026-12-20, version 0.0.239).
  MAKE-PACKAGE, DEFPACKAGE and DELETE-PACKAGE gave only the ABORT
  restart. The standard wants an error that a program can continue from.
  Issue #605.
  - MAKE-PACKAGE with a name that a package has: CONTINUE gives that
    package. It does not add a nickname that a different package has.
  - DELETE-PACKAGE of a package that other packages use: CONTINUE
    removes it from each of them and deletes it. DELETE-PACKAGE of a
    name that no package has: CONTINUE deletes nothing and gives NIL.
  - DEFPACKAGE that imports a symbol from a package that has no symbol
    of that name: CONTINUE makes the symbol there and imports it. SBCL
    does the same.
  - The restart is there for a PACKAGE-ERROR and for no other error of
    the call. The MAKE-PACKAGE error for a name that a package has is a
    PACKAGE-ERROR. DELETE-PACKAGE continues to reject the five system
    packages, with no restart.
  - What stays: a name conflict in USE-PACKAGE, IMPORT and UNINTERN
    gives no restart (#532).
  - 7 more tests of the ANSI suite pass: MAKE-PACKAGE.ERROR.1 to .4,
    DEFPACKAGE.24 and .25, and DELETE-PACKAGE.6.
- **The declaration names of the standard, and a check in PROCLAIM**
  (2026-12-20, version 0.0.240). Eleven declaration names were not
  symbols of COMMON-LISP, and PROCLAIM accepted a declaration with a dot
  before its last item. Issue #606.
  - DECLARATION, DYNAMIC-EXTENT, FTYPE, IGNORABLE, IGNORE, OPTIMIZE,
    SPEED, SAFETY, SPACE, DEBUG and COMPILATION-SPEED are external in
    COMMON-LISP. INLINE and NOTINLINE, the other two names of the issue,
    were external from 0.0.220.
  - PROCLAIM wants a proper list: `(proclaim '(optimize . 3))` is a
    TYPE-ERROR. ClaraOS reads the declarations as before, and they have
    no effect.
  - What stays: a declaration that the system does not know gives no
    warning, and a name can be a type and a declaration (#623).
    DECLARATION.4 to .11 wait for that.
  - 18 more tests of the ANSI suite pass: eleven symbols and seven of
    PROCLAIM.ERROR.
  - Checks, for the four package and declaration entries: 21 new entries
    in tools/language.txt, for which SBCL gives the same answers. Six
    texts in the self-test. The self-test found that a restart of mine
    called TYPEP before lisp/clos.lisp loaded. Three lines in the
    package session of the manual.
  - Two issues about the tests go with these eleven. The disks of the
    first two AArch64 sessions are 48 MiB, because 30 MiB had only 2.8
    MiB free. tools/mkdisk.py accepts `--size` for FAT12 and FAT16, and
    makes the clusters larger when necessary (#570). The boot that
    collects at each safe point has 35 minutes with the usual kernels.
    It had 25 minutes, and used 19.5 minutes on a slow runner (#578).
  - All eleven entries together: the ANSI suite passes 21,377 of 21,953
    tests (0.0.229: 21,174). That is 203 more, and no test that passed
    on main fails. The host tests have 140,830 checks. The first x86_64
    boot is 102 s on the Mac, and the same boot of main is 106 s in the
    same hour. The boot that collects at each safe point, emulated while
    other checks operated, is 1,519 and 1,522 s. For main it is 1,499 s,
    and one boot stopped at its limit of 1,500 s. That is 1.4% more
    time, for 2.5% more collections in a world that has 16 more
    functions. 500 collections are 2,830 to 3,850 ms, and 3,020 to 3,830
    ms for main, three boots of each. The difference between the kernels
    is smaller than the difference between two boots. With the kernels
    that check themselves, `make test-x86_64` and `make
    test-aarch64-gic2` pass. Seven of 52 errors that I put into the code
    passed, and ten more transcript entries find them at this time.
    Three other errors stop the host tests with no message (#624).
- **COMPILE-FILE expands the macros of a program** (2026-12-21, version
  0.0.241). A compiled file kept each macro call, and LOAD expanded it.
  Thus a file did not load in a system that did not have the macro.
  Issue #607.
  - COMPILE-FILE compiles each form that names a macro of a program. It
    reads the expansions from `*MACROEXPAND-HOOK*` and writes the form
    with the expansions in it. This is the first alternative of the
    issue, and the compiler is the walker.
  - The macros of the system and the compiler macros stay in the file
    as the source has them. A form in a QUOTE stays as it is.
  - COMPILE-FILE does not evaluate the form of a LOAD-TIME-VALUE.
  - A form with an expansion that contains a function goes into the
    file as the source has it. A macro call that signals an error stays
    as the source has it too.
- **The forms in a MACROLET at the top level of a file** (2026-12-21,
  version 0.0.242). COMPILE-FILE read a MACROLET, a SYMBOL-MACROLET and
  a LOCALLY at the top level as one form. An EVAL-WHEN in them had no
  effect. Issue #608.
  - COMPILE-FILE reads the forms in the three one at a time, the first
    alternative of the issue. An EVAL-WHEN there has its effect at
    compile time and at load time, and it can call the local macros.
- **A circular list, a hash table and an array in a compiled file**
  (2026-12-21, version 0.0.243). COMPILE-FILE signaled an error for a
  source with a list that contains itself, and for a source with a hash
  table. Issue #609.
  - A list or a simple vector that a form contains two times has a
    label in the file, `#1=` and `#1#`. This is the first alternative
    of the issue.
  - A hash table and an array of objects go into the file as two forms.
    One makes the object, and one fills it.
  - The first line of a compiled file says form 2. LOAD accepts form 1
    too.
  - What stays: a function has no text in a compiled file.
  - Checks, for the three entries: four new entries in
    tools/session.txt and one changed text in the self-test. SBCL gives
    the same values for the transcripts of the three issues. It also
    gives the same values for local macros, a form in a QUOTE,
    LOAD-TIME-VALUE and an object that a form contains two times. The
    manual has the new rules in "Compiled files and modules".
  - More time for CI goes with these three entries. The first boot of
    each machine has 300 s, and had 180 s (#626). The GC stress boot is
    two boots, each in a CI job of its own. With 0.0.240 the one boot
    used 1,998 s of its 2,100 s on a slow runner. Each half has 2,100
    s.
  - A first load of ASDF 3.3.7 goes with them too (#358). 251 of its
    258 forms at the top level load. Four of the other seven are work
    for a port, and three are defects of ClaraOS (#627 and #628, done
    in 0.0.265 and 0.0.266; the port is the package `asdf`, 0.0.267). With
    temporary replacements for the seven, `asdf:load-system` loads a
    system of two files.
  - All three entries together: the ANSI suite passes 21,378 of 21,953
    tests in the container. These are the 21,377 tests of 0.0.240 and
    SUBTYPEP.AND.4, which stopped at the time limit in the CI run of
    main. The host tests have 140,844 checks. `make test` has 24 boots.
  - The times, emulated, with main in the same minutes. The first
    x86_64 boot is 140 s and 126 s, and 140 s and 125 s for main. The
    one GC stress boot of main is 1,378 s and 1,382 s. The first half
    is 623 s and 627 s, and the second half is 828 s and 830 s. The two
    halves together are 5% more than the one boot, because each half
    starts the kernel and loads the world. 500 collections are 2,480 ms
    in the two kernels, after the first boot of each. The collector is
    at the same address in the two kernels.
  - With the kernels that check themselves, `make test-x86_64` and
    `make test-aarch64-gic2` pass. A run of the two workflows on a
    probe branch did the five parts before the pull request.
  - I put 30 errors into the new code of lisp/boot.lisp, one at a time.
    The session entries found 20 of them. After more checks in the
    entries, they find 29. The one that stays is a compiler macro for a
    name that is a macro too. A stress boot with other words in
    `\clara\stress` does not pass: `REFUSE=` finds the lines of the
    other half.
  - Copies of Julio's two disks accept 0.0.243 as an upgrade, and the 13
    Lisp files on them load.
- **A Ctrl-C while the listener reads a line** (2026-12-21, version
  0.0.244). A sanitizer job of main failed: a Ctrl-C that came while
  the listener read a line left the listener.
  - `answer-lines` handles the condition around the full turn, writes
    the error and continues. `*` keeps its value.
- **A call of an object that is no function is a TYPE-ERROR**
  (2026-12-21, version 0.0.245). `(funcall 5)`, PARSE-INTEGER, COERCE
  and other functions signaled a plain error for a wrong argument.
  Issue #492.
  - The evaluator signals a TYPE-ERROR for the call, with the object
    and the type `(OR FUNCTION SYMBOL)`: the third alternative of the
    issue.
  - PARSE-INTEGER, the STRING-TRIM functions, NCONC, FMAKUNBOUND,
    COMPILE, COERCE and the `~{` of FORMAT signal a TYPE-ERROR.
  - `(endp 5)`, `(copy-list 5)`, `(values-list 5)` and `(svref "abc"
    0)` are TYPE-ERRORs. ClaraOS accepted them.
- **FIND, POSITION and COUNT on a list that ends in an atom**
  (2026-12-21, version 0.0.246). They walked such a list to its last
  cons and signaled nothing. Issue #335.
  - A walk that comes to the atom signals a TYPE-ERROR with the atom
    and the type LIST. A walk that stops before it gives its answer.
- **A function as the text of a condition** (2026-12-21, version
  0.0.247). ERROR, WARN, CERROR, SIGNAL, BREAK and ASSERT accepted a
  control string only. Issue #469.
  - They accept a function, such as one that FORMATTER makes.
- **A vector of the element type NIL is a string** (2026-12-21,
  version 0.0.248). The standard says that it is, and ten tests of the
  suite ask for it. Issue #613.
  - SUBTYPEP, TYPEP, STRINGP, SIMPLE-STRING-P, TYPE-OF, the printer and
    the string functions know such a vector as a string. That is more
    than the first alternative of the issue, which changes SUBTYPEP
    only.
  - `(make-string 0 :element-type nil)` makes one.
  - What stays: a read of an element of such a vector gives a NUL
    character (#630). STRING gives a copy of a string that is not
    simple (#631).
- **`*READ-DEFAULT-FLOAT-FORMAT*`** (2026-12-21, version 0.0.249). The
  variable was not there, and a number with no letter was a single
  float. Issue #408.
  - The reader, the printer and `~E` go by the variable.
    WITH-STANDARD-IO-SYNTAX binds it, and thus binds all twenty-one
    variables.
  - What stays: `~E` keeps the first power of ten when its digits round
    up to the subsequent power (#635, done in 0.0.264). FORMAT.E.26 makes its floats by
    chance, and it fails in approximately one run in three for this.
- **VALUES, THE and APPLY are places** (2026-12-21, version 0.0.250).
  SETF did not know the three places that the standard names. Issue
  #616.
  - Each has an expander in lisp/boot.lisp, the first alternative of
    the issue. PSETF, ROTATEF and SHIFTF take a VALUES place.
  - APPLY accepts each name that a function writes, and not only AREF,
    BIT and SBIT.
  - What stays: PSETF evaluates the forms of all its places before the
    first new value (#633).
- **A generic function with too few arguments** (2026-12-21, version
  0.0.251). The call signaled an error that was no PROGRAM-ERROR.
  Issue #591.
  - It is a PROGRAM-ERROR, and the words say "1 argument" for one: the
    second alternative of the issue.
- **The type of a new sequence** (2026-12-21, version 0.0.252).
  MAKE-SEQUENCE, MERGE, MAP and CONCATENATE knew a small number of type
  names. Issue #501.
  - The four functions ask SUBTYPEP about a type that they do not know
    by name: the first alternative of the issue. A class, a type of
    DEFTYPE and `(array t (*))` are examples.
- **A type with two kinds of vector** (2026-12-21, version 0.0.253).
  COERCE accepted such a type and made a vector of one kind. Issue
  #614.
  - COERCE and the four functions above signal a TYPE-ERROR for it: the
    first alternative of the issue.
- **Bytes through the streams that stand for others** (2026-12-21,
  version 0.0.254). READ-BYTE and WRITE-BYTE wanted a stream that OPEN
  made. Issue #590.
  - A concatenated stream, an echo stream, a two-way stream, a
    broadcast stream and a synonym stream hand bytes on. This is for
    the two functions and for READ-SEQUENCE and WRITE-SEQUENCE.
  - What stays: STREAM-ELEMENT-TYPE of a broadcast stream with no
    streams is CHARACTER (#632).
- **Declarations** (2026-12-21, version 0.0.255). A declaration that
  the system does not know gave no warning. A name was the name of a
  type and of a declaration. Issue #623.
  - `(declaim (declaration name))` makes a name a declaration. A
    declaration with a different name gets a STYLE-WARNING, one time
    for each name. That is the second alternative of the issue, with a
    STYLE-WARNING where the issue says WARNING: a file with such a
    declaration continues to compile.
  - DEFTYPE, DEFSTRUCT, DEFCLASS and DEFINE-CONDITION reject the name
    of a declaration, and PROCLAIM rejects the name of a type.
- **The slots of a structure and of a condition** (2026-12-21, version
  0.0.256). SLOT-VALUE and SLOT-EXISTS-P did not go into a structure or
  a condition. Issue #592.
  - SLOT-VALUE, its SETF, SLOT-BOUNDP, SLOT-EXISTS-P and WITH-SLOTS
    know the slots of a structure, and the slots that DEFINE-CONDITION
    gave a condition. This is the third alternative of the issue.
  - The suite: four tests of the chapter `streams` want a directory
    that the chapter `files` makes. The runner gives the chapter the
    form that makes it (#593, no version).
  - Checks, for these entries: 22 new entries in
    tools/language.txt, 13 in tools/session.txt, five in
    tools/objects.txt and one in tools/format.txt. One new text is in
    the self-test, and one text there changed. SBCL gives the answers
    of tools/language.txt, tools/objects.txt and tools/format.txt. The
    manual has each new rule.
  - All entries together: the ANSI suite passes 21,597 of 21,953 tests
    in each run in the container. These are the 21,377 tests of 0.0.243
    and 220 more. FORMAT.E.26 is one more test in approximately two
    runs of three (#635). The host tests have 140,901 checks.
    `make test` has 24 boots.
  - The times, emulated, with main in the same minutes. The first x86_64
    boot is 109 s and 108 s, and 103 s and 102 s for main: the session
    has 13 more entries. The half of the GC stress boot for the
    evaluator is 518 s and 526 s, and 501 s and 505 s for main.
    lisp/boot.lisp has 12% more collections there (12,730 and 11,372),
    and the texts have 0.5% more. The half for compiled code is 486 s
    and 484 s, and 481 s and 483 s for main. 500 collections are 2,410
    ms, and 2,380 ms for main. The kernel is 6 KiB larger, and the
    collector is 4 KiB higher in it.
  - With the kernels that check themselves, `make test-x86_64` and
    `make test-aarch64-gic2` pass.
  - I put 99 errors into the new code, one at a time: 77 in the Lisp
    files and 22 in the C. The new entries find 76 and 21. One of the
    other two changes nothing that a program can see. The new text of
    the self-test finds the second in the resumed boot.
  - Copies of Julio's two disks accept 0.0.256 as an upgrade, and the 13
    Lisp files on them load.
- **SUBTYPEP knows the ratios and the floats of a range** (2026-12-22,
  version 0.0.257). SUBTYPEP answered "not known" for two ranges of
  REAL, RATIONAL or a float type, and for a MEMBER of a string that is
  beside another type. Issue #304.
  - A set has the ratios, the single floats and the double floats of a
    type as spans. It has the two zeros of each kind of float apart. `(subtypep
    '(real 0 9) '(real 0 20))` is T and T.
  - A MEMBER or an EQL of any object has its place in a set. `(subtypep
    '(or (member "s") integer) 'integer)` is NIL and T.
  - SUBTYPEP takes a FUNCTION type with arguments. It knows that the
    type is in FUNCTION and in a type with the same text.
  - What stays: SUBTYPEP does not count out the lengths in the shape
    of an array of more than one dimension. It knows no more of two
    FUNCTION types. The two are #636.
- **A NOT of an AND of classes does not fill the heap** (2026-12-22,
  version 0.0.258). SUBTYPEP used all the memory for such a type, and
  ten tests of the suite ended with a STORAGE-CONDITION or without
  time. Issue #490.
  - SUBTYPEP makes its lists of classes short after each operation. A
    list that can have no object goes, and so does a list that another
    list contains.
  - There is no limit on the number of lists. The slowest of the ten
    tests, SUBTYPEP.AND.4, is 2.0 s in the container.
- **A range of SINGLE-FLOAT or DOUBLE-FLOAT takes an end of its kind
  only** (2026-12-22, version 0.0.259). `(typep 0.5 '(single-float 0
  1))` was T, and SBCL refuses that type. Issue #524.
  - An end is a float of the kind, such a float in a list, or `*`. Any
    other end is an error that says what to write.
  - FLOAT, REAL and RATIONAL take the ends that they took.
- **A definition that needs the package of an application is in a new
  world** (2026-12-22, version 0.0.260). A new world
  passed over a definition with a symbol of an application's package,
  because no launch loaded the
  application's file before. Issue #472.
  - The system writes a line `(clara.windows:load-application "NAME")`
    into `/home/defined.lisp` before such a definition. A new world
    loads the application's file there. This is the first alternative
    of the issue.
  - CLARA.WINDOWS:LOAD-APPLICATION loads the file of an application
    without a launch. CLARA.WINDOWS:PACKAGE-APPLICATION gives the
    application whose file made a package.
  - `clara.windows:remove-application` at a prompt removes the line.
- **The loader of /home evaluates a form that fails one time**
  (2026-12-22, version 0.0.261). The loader evaluated a form a second time when it
  failed and a later form went well, whatever the reason was. Issue
  #475.
  - The loader evaluates a form again only when its error names what
    was not there, and that is there by now. That is a function, the
    value of a variable, a class, a type, a method combination, a
    structure, a type of condition or a package. This is the first alternative of
    the issue.
  - An error for a name that is not there is a CELL-ERROR that keeps
    the name. That is so for a class, a type, a method combination, a
    structure and a type of condition. The words of the errors did not change.
  - The example of the issue gives 12 where it gave 22.
  - What it costs: the loader does not try a form again that signals an
    error of its own because something is not there.
- **A definition from a prompt with another reader means the same
  after a restart** (2026-12-22, version 0.0.262). `(defun ten () 10)`
  from a prompt with a `*READ-BASE*` of 8 gave 8 in its world and 10
  in a new world. Issue #509.
  - The system reads `/home/defined.lisp` with the standard reader,
    whatever a prompt set.
  - A definition goes into the file as the user typed it when the
    standard reader gives the same form. Otherwise it goes into the file as the
    printer writes it for that reader: `(DEFUN TEN NIL 8)`. This is the
    first alternative of the issue, for the forms that need it only.
  - `/home/init.lisp` stays the text of its writer, and the system
    reads it as LOAD reads a file.
- **The system reads its own files with the standard reader**
  (2026-12-22, version 0.0.263). After `(setq *read-base* 8)` at a
  prompt, an application failed to start, because the launcher read
  its file in base 8. Issue #510.
  - The launcher and Parker load a file in base ten, with a copy of
    the standard readtable, in COMMON-LISP-USER. This is the first
    alternative of the issue. A macro character that a prompt defined
    does not reach those files either.
  - CLARA:WITH-STANDARD-READER binds the variables of the reader for
    the forms in it, for a program that loads a file of its own.
  - Checks, for these entries: nine new entries in tools/objects.txt,
    which SBCL also answers, one in tools/session.txt and ten in
    tools/upgrade.txt. The upgrade boot types a definition in base 8 and one
    with the case `:preserve`, and launches an application in base 8.
    Then it asks the new world for the definitions. The host tests
    have new checks for each of the seven issues. The manual has each
    new rule.
  - All entries together: the ANSI suite passes 21,679 of 21,953 tests
    in the container. These are the 21,597 tests of 0.0.256 and 82
    more, all in the chapter `types-and-classes`. FORMAT.E.26 is one
    more test in approximately two runs of three (#635). The host tests
    have 141,029 checks. `make test` has 24 boots.
  - Chance wrote 10,500 pairs of types for the two SUBTYPEPs. Where
    the two are certain, they agree, with one exception: `(subtypep
    'package 'structure-object)` is T here, because a package is a
    structure here.
  - A copy of Julio's machine disk accepts 0.0.263 as an upgrade from
    0.0.206. `/home/init.lisp` loads 3 forms and `/home/defined.lisp`
    loads 61 forms, and the 13 Lisp files on the two disks load.
  - The first x86_64 boot is 105 s, and the two halves of the GC stress
    boot are 99 s and 66 s. I did not run main in the same minutes.
  - I did not run the kernels that check themselves on the Mac, and I
    planted no errors. This work changes no C, and CI runs the
    sanitizers.
- **`~E` writes the subsequent power of ten when its digits round
  up** (2026-12-23, version 0.0.264). `(format nil "~,2e" 9.996)` gave
  `"10.00e+0"`. The standard gives `"1.00e+1"`. Issue #635.
  - `~E` gets the power of ten after it has the rounded digits. The
    field and the digits of the power go with the power that it
    writes. `~G` does the same where it writes as `~E` does. This is
    the first alternative of the issue.
  - SBCL keeps the first power. The host tests ask lisp/format.lisp
    alone about such a float. Chance writes 4,000 floats near a power
    of ten. Each text must be the text of SBCL for the float, or for
    the power of ten when the float rounds up. The pieces that the two
    systems answer have no such float.
  - FORMAT.E.26 of the ANSI suite failed in approximately one run in
    three, and it stopped the ANSI job of #637 two times. Its body
    fails in 0 of 300 runs now, and in 102 of 300 runs with 0.0.263.
  - What stays: `~E` with a width and no digit count writes zeros for
    a float below 0.1, as SBCL does (#638).
- **EVAL and LOAD take the forms at the top level one at a time**
  (2026-12-23, version 0.0.265). `(eval '(eval-when (:execute)
  (defmacro seven () 7) (seven)))` was an error, because EVAL compiled
  the two forms as one. Issue #627.
  - EVAL, LOAD and the prompt evaluate each form before they compile
    the subsequent form. They do that for an EVAL-WHEN with `:execute`,
    a LOCALLY, a MACROLET and a SYMBOL-MACROLET. Before, they did that
    for a PROGN only. This is the first alternative of the issue.
  - The compiler gets each form inside the MACROLET, SYMBOL-MACROLET
    and LOCALLY forms around it again.
  - A form that is not correct fails in the words that it had.
- **A reader of a condition is a method** (2026-12-23, version 0.0.266).
  A `:reader` of DEFINE-CONDITION replaced a generic function of the
  same name, and DEFCLASS refused the name of such a reader. Issue
  #628.
  - DEFINE-CONDITION makes a method for each `:reader`, `:writer` and
    `:accessor` of a slot, as DEFCLASS does. This is the first
    alternative of the issue. `:writer` is new, and an `:accessor`
    had no SETF before.
  - DEFINE-CONDITION refuses a name that has an ordinary function, and
    it changes nothing then. Before, it replaced the function.
  - The conditions that the system defines before it loads the object
    system keep ordinary functions: TYPE-ERROR-DATUM is one.
  - CONDITION-27-READER-IS-GENERIC of the ANSI suite passes.
  - What stays: a type of condition with a second definition and
    other parents can keep its first class (#639).
- **ASDF 3.3.7 runs on ClaraOS, as a package**
  (2026-12-23, version 0.0.267). This is for issue #358, which stays
  open for Quicklisp.
  - `(clara.parker:install "asdf")` installs ASDF. `asdf:load-system`
    finds a system below `/home/common-lisp/`, compiles its files into
    `/home/.cache/common-lisp/`, and loads it after the systems that
    it needs.
  - tools/asdf-port.py makes packages/asdf/asdf.lisp from the file of
    the ASDF project, with 21 changes. Most changes put ClaraOS beside
    Mezzano, which ASDF supports. The 259 forms at the top level of
    the file load. Before 0.0.265, 251 of 258 loaded.
  - The system has one new variable. For a module that nothing
    provided, REQUIRE asks the functions of
    CLARA:*MODULE-PROVIDER-FUNCTIONS*, and ASDF puts a function there.
    `(require "wall")` loads the system `wall`.
  - What a package brings into a world leaves with it. Parker deletes
    a package of the language that uses another one before that one.
    It takes back what the files added to `*FEATURES*`, to `*MODULES*`
    and to CLARA:*MODULE-PROVIDER-FUNCTIONS*. Before, an uninstall of
    ASDF left 38 of its 40 packages.
  - What ASDF cannot do on ClaraOS: `uiop:run-program`, `uiop:quit`,
    an environment variable and a command line.
  - What stays: the port is 21 changes to a file of another project
    (#640), and Quicklisp (#358).
  - Checks, for these four entries: eight new entries in
    tools/language.txt, which SBCL also answers, four in
    tools/session.txt and six in tools/network.txt. The network boot
    installs ASDF from the web server of the test, loads a system with
    a dependency, and takes ASDF out again. The manual has each new
    rule, and a section "ASDF".
  - All four entries together: the ANSI suite passes 21,681 of 21,953
    tests in the container. These are the 21,680 tests of 0.0.263
    and CONDITION-27-READER-IS-GENERIC, and FORMAT.E.26 passes in each
    run. The host tests have 145,104 checks. `make test` has 24
    boots.
  - I put 26 errors into the new code, one at a time. The new
    checks find 25. The other one changed nothing: its condition could not be false, and I removed the condition.
  - The network boot is 86 s emulated, and 77 s with
    0.0.263. In CI that boot uses 135 s of its 300 s.
  - A copy of Julio's machine disk accepts 0.0.267 as an upgrade from
    0.0.206. `/home/init.lisp` loads 3 forms and `/home/defined.lisp`
    loads 61 forms, and the 13 Lisp files on the two disks load. The
    same copy gives the same answers with 0.0.263.
  - The first x86_64 boot is 106 s. The two halves of the GC stress
    boot are 103 s and 68 s. Emulated and side by side with 0.0.263,
    the halves are 578 s and 584 s (579 s and 579 s), and 618 s and
    616 s (621 s and 616 s).
  - The kernels that check themselves pass on the Mac: `make
    sanitize`, `make test-x86_64 SANITIZE=undefined` and `make
    test-aarch64-gic2 SANITIZE=undefined`.
- **A letter, a digit and a sign have a name**
  (2026-12-23, version 0.0.268). `(char-name #\a)` gave NIL. It gives
  `"LATIN_SMALL_LETTER_A"`. Issue #642.
  - CHAR-NAME gives the name of Unicode, with `_` for each space, for
    the 94 graphic characters of ASCII. NAME-CHAR and `#\` take these
    names in capital or small letters. SBCL has the same names. This
    is the first alternative of the issue.
  - The ANSI suite makes the names of 82 tests of its chapter `reader`
    from CHAR-NAME. With NIL, the names were not the names that the
    suite has, and the tests counted as not answered.
- **Conditions: two initargs for a slot, a class as a type, and a report
  that fails** (2026-12-23, version 0.0.269). Six corrections. Issue
  #643.
  - A slot of DEFINE-CONDITION keeps each `:initarg` that it has.
    Before, it kept the last one. The first keyword of a call that is
    one of them fills the slot.
  - MAKE-CONDITION and a clause of HANDLER-CASE take the class of a
    type of condition.
  - An error in the function of `:report` stays inside that function.
    The condition then says nothing, and its handlers get it. Before,
    the error replaced the condition.
  - WARN with a condition and more arguments signals a TYPE-ERROR, and
    MAKE-CONDITION of an object that is no type does also.
  - TYPE-OF does not read a slot of the condition. UNBOUND-SLOT has
    CELL-ERROR as its only direct supertype.
  - What stays: MAKE-CONDITION refuses an OR and an AND of types
    (#650, done in 0.0.311).
- **`(setf (find-class name) class)`** (2026-12-23, version 0.0.270).
  The place was not there. Issue #644.
  - The function gives a class one more name. With NIL it takes a name
    away, and the class stays as it is and keeps its CLASS-NAME. It
    refuses an object that is no class with a TYPE-ERROR. This is the
    first alternative of the issue.
  - A DEFCLASS for a name that lost its class makes a new class.
- **STEP and FUNCTION-KEYWORDS, and four corrections to the symbols of
  COMMON-LISP** (2026-12-23, version 0.0.271). Issue #645.
  - STEP is a macro. It evaluates its form to the end and gives the
    values of the form. A stepper is #458.
  - FUNCTION-KEYWORDS gives the keywords of a method, and if the method
    has `&allow-other-keys`.
  - `%ARRAY` is an internal symbol. COMMON-LISP has 978 external
    symbols.
  - `(fboundp 'declare)` is NIL.
  - A method combination is on the property list of its name below a
    symbol of CLARA.CLOS. Before, the key was the symbol
    METHOD-COMBINATION of COMMON-LISP.
  - SETF of GET takes a default value, and ignores it.
- **EQUALP compares two hash tables by their entries, and two instances
  with EQ** (2026-12-23, version 0.0.272). Issue #646.
  - Two hash tables are EQUALP when they have the same test and the
    same number of entries. Each key of the first one must also have
    an EQUALP value in the second one.
  - Two instances of a class of DEFCLASS are EQUALP only when they are
    EQ. Before, EQUALP went through their slots, as it does for a
    structure. This is the first alternative of the issue.
- **NIL is a name for a local function** (2026-12-23, version 0.0.273).
  The evaluator refused `(flet ((nil () 'a)) (nil))`. Issue #647.
  - FLET, LABELS and MACROLET take NIL and `(setf nil)` as a name. The
    evaluator and the compiler do the same. A DEFUN of NIL stays
    refused. This is the first alternative of the issue.
  - The TYPE-ERROR of FBOUNDP has `(OR SYMBOL (CONS (EQL SETF) (CONS
    SYMBOL NULL)))` as its expected type.
- **Of two `:allow-other-keys` in a call, the first one counts**
  (2026-12-23, version 0.0.274). `(paint 5 :allow-other-keys nil :colour
  1 :allow-other-keys t)` went through. It is a PROGRAM-ERROR now, as in
  SBCL. Issue #309.
  - The evaluator, the machine of compiled code and the check of the
    compiler look at the first `:allow-other-keys` of a call. A
    generic function does the same.
- **The reader: `#1A` of each vector, `#S` with a character as a slot
  name, and a label of any size** (2026-12-23, version 0.0.275). Issue
  #648.
  - `#1A` takes a bit vector and a vector with a fill pointer as its
    contents. `#S` takes a character as the name of a slot. A label
    `#n=` can have each number up to the largest FIXNUM.
  - The program that answers the ANSI suite compares two pathnames
    with EQUAL, as the function of the suite does
    (tools/ansi/rt.lisp). This change is in the tool, and not in the
    language.
- **PSETF evaluates one pair after the other**
  (2026-12-23, version 0.0.276). PSETF evaluated the forms of all its
  places before the first new value. Issue #633.
  - PSETF evaluates the forms of a place and then its new value, pair
    by pair, and writes all the places at the end. This is the first
    alternative of the issue.
  - PSETQ with a symbol macro among its variables goes through PSETF,
    as the standard says.
- **DEFVAR, DEFPARAMETER, DEFCONSTANT and DEFMACRO keep their text**
  (2026-12-23, version 0.0.277). `(documentation '*kept* 'variable)`
  gave NIL. Issue #569.
  - The four forms tell the function `%DEFINED-TEXT` the name, the kind
    and the text. DOCUMENTATION keeps the text. The evaluator and
    compiled code do the same. This is the first alternative of the
    issue.
  - A DEFMACRO with no text takes away the text of the definition
    before it. A variable keeps its text.
  - What stays: the functions, the macros and the variables of the
    system have no text. The system defines them before
    lisp/clos.lisp is there to keep one.
- **SUBTYPEP knows the lengths in the shape of an array, and compares
  two FUNCTION types** (2026-12-23, version 0.0.278). `(subtypep '(array
  t (2 3)) '(array t (2 *)))` gave NIL and NIL. Issue #636.
  - An array that is no vector is a product of sets of lengths, one
    set for each dimension. AND, OR and NOT of such types calculate
    with boxes of these sets. This is the first alternative of the
    issue.
  - SUBTYPEP compares two FUNCTION types by their arguments and their
    values, as SBCL 2.6.10 does. This is the second alternative of
    the issue. With `&rest` or `&key` in one of the two, the answer is
    NIL and NIL.
  - The host tests ask SBCL about 11 more shapes with lengths in the
    types that chance writes, and about 31 FUNCTION types, each
    against each.
- **A read of an element of a vector of the element type NIL is an
  error** (2026-12-23, version 0.0.279). `(aref (make-array 2
  :element-type nil) 0)` gave the character NUL. Issue #630.
  - AREF, ROW-MAJOR-AREF and ELT signal a TYPE-ERROR. This is the
    second alternative of the issue. The functions that read all of a
    string, and the printer, read the storage as before.
  - COERCE to such a type says that a vector of the type holds no
    element.
- **STRING gives a string as it is** (2026-12-23, version 0.0.280).
  `(string s)` gave a copy of a string with a fill pointer. Issue #631.
  - STRING gives the object for each string. The 24 callers in
    lisp/boot.lisp that need a simple string call `%NAME-STRING`.
    This is the first alternative of the issue.
- **STREAM-ELEMENT-TYPE of a broadcast stream with no streams is T**
  (2026-12-23, version 0.0.281). It was CHARACTER. Issue #632.
- **The pretty printer and PRINT-OBJECT give out the labels of
  `*PRINT-CIRCLE*`** (2026-12-23, version 0.0.282). A list with one
  object two times had a label from the printer only. Issue #620.
  - One piece of output has one table. The outermost call of the
    printer, or the outermost PPRINT-LOGICAL-BLOCK, makes the table.
    It runs one time to find the objects that are there two times,
    and one time to write. These are the first two alternatives of
    the issue.
  - A method of PRINT-OBJECT and the forms of a PPRINT-LOGICAL-BLOCK
    run two times while `*PRINT-CIRCLE*` is true. The text of the
    first time goes nowhere. SBCL does the same.
  - The labels have the order of the text, also when a method writes
    an object that has a method of its own.
  - The pretty printer breaks the lines of an object that has labels.
    Before, the printer wrote such an object on one line.
  - FORMAT writes each argument as a piece of its own, as SBCL does.
  - PPRINT-POP.7 and PPRINT-POP.8 of the ANSI suite pass.
- **`()` in the place of a parameter is an empty pattern**
  (2026-12-23, version 0.0.283). The kernel refused `(destructuring-bind
  (a () b) '(1 nil 2) ...)`. Issue #516.
  - `()` binds nothing, and it refuses an element that is not NIL as a
    list with too many elements. This is for DESTRUCTURING-BIND, for
    the parameters of a macro and for compiled code. This is the first
    alternative of the issue, and SBCL does the same.
- **A name and a float can have any number of characters**
  (2026-12-23, version 0.0.284). The reader refused a token of more than
  255 characters. Issue #520.
  - A token that is longer than the room of the reader continues in
    the heap. This is the first alternative of the issue.
  - A float gets the nearest value for all its digits. The reader
    keeps the first 768 digits, and it knows if a digit after them is
    not zero.
- **A name conflict has a restart** (2026-12-23, version 0.0.285).
  USE-PACKAGE, IMPORT and UNINTERN refused a second symbol of one name
  and offered no correction. Issue #532.
  - The three signal a `clara:name-conflict`, which is a
    PACKAGE-ERROR. The restart `clara:resolve-conflict` takes the
    symbol to keep. The debugger asks for the symbol. This is the
    first alternative of the issue.
  - The symbol that stays becomes a shadowing symbol of the package,
    and the function continues. USE-PACKAGE then finds the subsequent
    conflict.
  - What stays: EXPORT does not look for a conflict (#534, done in
    0.0.310).
- **The self-test asks for a collection after it makes two times the
  heap** (2026-12-23, version 0.0.286). The kernel stopped in the
  self-test when lisp/boot.lisp became approximately 100 lines longer.
  Issue #651.
  - The test made 20,000 lists and then asked if a collection
    occurred. That is 1,440,000 bytes, and a kernel of 0.0.267 has
    1,478,968 bytes in use at that point. The test passed by 39 KB.
  - The test now asks how much the heap has in use, and makes 30
    lists for each KiB. This is the first alternative of the issue.
    One function, `stops_to_collect`, has the two checks for the
    three places. Its texts leave no new symbol in COMMON-LISP-USER.
  - Checks, for these 19 entries: 20 new entries in
    tools/language.txt, which SBCL also answers, seven in
    tools/objects.txt and ten in tools/session.txt. One entry of
    tools/session.txt has a new answer. The self-test reads six more
    texts and evaluates five more. The manual has each new rule.
  - All 19 entries together: the ANSI suite passes 21,883 of 21,953
    tests in the container. These are the 21,681 tests of 0.0.267 and
    202 more. The host tests have 146,490 checks. `make test` has 24
    boots.
  - I put 26 errors into the new code, one at a time. The first run
    found 20, and one error did not compile. I wrote that error again,
    and I added five texts to the self-test for the other five. The
    checks find all 26.
  - A copy of Julio's machine disk accepts 0.0.286 as an upgrade from
    0.0.206. `/home/init.lisp` loads 3 forms and `/home/defined.lisp`
    loads 61 forms, and the 13 Lisp files on the two disks load.
    The same copy gives the same answers with 0.0.267, and three
    variables of Julio's files have their text for DOCUMENTATION.
  - The first x86_64 boot is 104 s. The two halves of the GC stress
    boot are 105 s and 68 s. Emulated, 500 collections are
    2,420 to 2,440 ms, and 2,410 to 2,470 ms with 0.0.267.
  - The kernels that check themselves pass on the Mac: `make
    sanitize`, `make test-x86_64 SANITIZE=undefined` and `make
    test-aarch64-gic2 SANITIZE=undefined`.
- **After a full heap, the collector runs when a handler has the
  condition** (2026-12-23, version 0.0.287). A program that handled a
  STORAGE-CONDITION had a heap that was almost full until the
  subsequent collection. The kernel refused each long object: a string
  of 100 characters, and the line that ROOM prints. Issue #491.
  - The exit of a STORAGE-CONDITION ends at a HANDLER-CASE or at a top
    level. The collector runs there (`lisp_exit_over`,
    kernel/lisp/eval.c). This is the first alternative of the issue.
    It is for each STORAGE-CONDITION, and not only for a full heap.
  - The condition lies at the end of the heap. The listener and the
    debugger let go of it after they print it, and they collect
    before the next prompt. Then the heap is as short as it was.
  - `run` in tools/ansi/rt.lisp does not collect after a test that
    ends with a STORAGE-CONDITION.
  - What stays: HANDLER-BIND does not get the condition of a full heap
    (#434).
- **The printer gives back the digits of an integer** (2026-12-23,
  version 0.0.288). A long list of long integers filled the heap while
  the printer wrote it, because the collector does not run in a
  function in C. Issue #535.
  - `lisp_give_back` (kernel/lisp/heap.c) frees one object that only
    its maker knows. The printer gives back the string of digits and
    the copy of the integer after it writes them
    (`lisp_integer_put`, kernel/lisp/integer.c). This is the second
    alternative of the issue.
  - `take` cuts an object from a free block. When the maker gives
    the object back, the two parts become one block again.
- **The kernel frees a page table that has no entries** (2026-12-23,
  version 0.0.289). After the heap was hundreds of megabytes long,
  x86_64 had no page frames side by side for an image of the heap.
  Issue #536.
  - The cause was in kernel/vm.c. The heap takes its page frames one
    at a time, and one table for each 512 of them. The tables stayed
    when the heap gave the frames back, and no run of free frames was
    longer than 2 MiB.
  - `vm_unmap` frees each table that has no entries (`drop_tables`).
    The self-test of the virtual memory counts the free page frames.
  - `(clara.unsafe:heap-image)` has two messages: one for a heap that
    is too full, and one for page frames that are not side by side.
    This is the second alternative of the issue.
- **The listener collects between two forms** (2026-12-23, version
  0.0.290). An object that a program kept after a long computation
  lay behind the garbage of that computation, and the heap stayed
  that long. Issue #538.
  - The listener and the debugger call `(cl::%collect-between)` before
    each prompt. It collects when the forms made a quarter of the
    bytes that the last collection left in use. This is the second
    alternative of the issue.
  - After a collection, a new short object goes into the free block
    of its length that has the lowest address. Before, it went into
    the highest. This is a part of the third alternative.
  - tools/session.txt has no `(cl::%collect)` after its long sums.
    The first session ends with a heap of 11,189 KiB and 653
    collections. With 0.0.286 and without that entry, it ends with
    12,091 KiB and 574 collections.
  - What stays: LOAD does not collect between two forms of a file
    (#671).
- **The other threads run while a long sum runs** (2026-12-23,
  version 0.0.291). A product of two integers of a million digits
  held all the threads for seconds. Issue #533.
  - A long sum gives the runtime to a thread that waits for it, one
    time in each tick of the clock (`lisp_thread_turn`,
    kernel/lisp/thread.c). This is the first alternative of the
    issue in a narrower form: the sum does not come to a safe point.
  - The collector does not run until the sum has the runtime again.
    A thread that made two times the bytes for a collection waits
    for the sum (`lisp_heap_safe_point`).
  - During a product of two integers of 2,097,152 bits, a second
    thread saw 539 of the 632 ticks of the clock. With 0.0.286 it saw
    none.
  - Ctrl-C in a window stops a sum now, because the thread of the
    windows runs. tools/session.txt types `(sum)` and Ctrl-C in a
    window.
  - What stays: a thread that makes many objects waits for the sum as
    before (#672).
  - Checks, for these five entries: a new boot of `make test`,
    x86_64-memory, has a machine of 128 MiB and types
    tools/memory.txt. It fills the heap four times, prints seven
    million digits and makes an image of the heap. tools/session.txt
    has four new entries for the threads, and one of them types a
    sum and Ctrl-C in a window. The self-test has four more texts and
    five more checks of the heap and of the page tables.
  - All five entries together: `make test` passes with 25 boots in
    1,164 s. The host tests have 146,492 checks. The ANSI suite passes
    21,883 of 21,953 tests in the container, the same tests as with
    0.0.286.
  - A kernel of 0.0.286 fails each new check of tools/memory.txt, and
    three of the four new entries of tools/session.txt.
  - I put 27 errors into the new code, one at a time. The first run
    found 25. I added two entries to tools/memory.txt for the other
    two, and the checks find all 27.
  - The entry that types a sum in a window found a defect of my
    first version. A request for a collection held each thread, and
    the listener makes such a request before each prompt.
  - A copy of Julio's machine disk accepts 0.0.291 as an upgrade from
    0.0.206. `/home/init.lisp` loads 3 forms and `/home/defined.lisp`
    loads 61 forms, and the 13 Lisp files on the two disks load.
  - The first x86_64 boot is 106 s. The two halves of the GC stress
    boot are 106 s and 69 s. Emulated, 500 collections are
    2,420 to 2,610 ms, and 2,410 to 2,520 ms with 0.0.286.
  - The kernels that check themselves pass on the Mac: `make
    sanitize`, `make test-x86_64 SANITIZE=undefined` and `make
    test-aarch64-gic2 SANITIZE=undefined`.
- **The printer writes the space as `#\ `** (2026-12-23, version
  0.0.292). The printer wrote the space by its name, `#\Space`. The
  standard wants the character itself for a graphic character (CLHS
  22.1.3.2). Issue #653.
  - `print_character` (kernel/lisp/print.c) writes the space as itself,
    as SBCL does. This is the first alternative of the issue.
  - The reader accepts `#\Space` as before. PRINT.CHAR.4 and
    PRINT.CHAR.10 of the ANSI suite pass.
- **With `*print-readably*`, the printer writes a symbol for the
  standard readtable** (2026-12-23, version 0.0.293). The printer wrote
  a symbol for the case of the current readtable. The standard readtable
  then read a different symbol from the text. Issue #654.
  - `letters_of` (kernel/lisp/print.c) answers `:upcase` and no table of
    changed characters while `*print-readably*` is true. This is the
    first alternative of the issue.
  - PRINT.SYMBOL.RANDOM.1 to .4 pass.
- **With `*print-readably*`, an array that `#nA` cannot write is an
  error** (2026-12-23, version 0.0.294). The printer wrote an array of
  the dimensions (0 2) as `#2A()`, and that text reads back as an array
  of the dimensions (0 0). Issue #655.
  - `print_array` signals PRINT-NOT-READABLE for a dimension of zero
    that is before a dimension that is not zero. This is the first
    alternative of the issue.
  - Without `*print-readably*` the text is `#2A()` as before.
    PRINT.ARRAY.2.21 to .2.23 pass.
- **The reader accepts the text of a random state** (2026-12-23, version
  0.0.295). The printer wrote `#S(RANDOM-STATE ...)`, and the reader
  refused that text. Issue #656.
  - `#S` finds a constructor for RANDOM-STATE that takes the slots by
    keywords (`%read-random-state`, lisp/boot.lisp). It does a check of
    each slot, and it refuses a text that is no state. This is the first
    alternative of the issue.
  - The state that the reader makes gives the same numbers as the state
    that the printer wrote. PRINT.RANDOM-STATE.1 passes.
- **PRINT-UNREADABLE-OBJECT writes the spaces of the standard**
  (2026-12-23, version 0.0.296). The macro left out the space after the
  type when its body wrote nothing, and the space before the identity.
  Issue #657.
  - The text has a space after the type and a space before the identity,
    as SBCL writes them: `#<NULL >` and `#<FOO {4000003AD318}>`. This is
    the first alternative of the issue.
  - An object with no address, such as a small integer or a character,
    gets the space and no identity: `#<FOO >`. SBCL writes `{0}` there.
  - PRINT-UNREADABLE-OBJECT.2 to .4 pass.
- **A keyword with no value is a PROGRAM-ERROR for MAKE-INSTANCE**
  (2026-12-23, version 0.0.297). MAKE-INSTANCE and CHANGE-CLASS signaled
  an error that was no PROGRAM-ERROR for a keyword with no value, and
  for a keyword that no slot takes. SHARED-INITIALIZE accepted the two.
  Issue #658.
  - The two errors are PROGRAM-ERRORs with the same words
    (`check-pairs`, lisp/clos.lisp). SHARED-INITIALIZE signals one for a
    keyword with no value, and for a key that is no symbol. This is the
    second alternative of the issue.
  - SBCL accepts a key that is no symbol in SHARED-INITIALIZE. The suite
    wants the error.
  - MAKE-INSTANCE.ERROR.2, CHANGE-CLASS.ERROR.3 and .4, and
    SHARED-INITIALIZE.ERROR.3 and .4 pass.
- **Too many arguments are a PROGRAM-ERROR when no method fits**
  (2026-12-23, version 0.0.298). A generic function that got too many
  arguments signaled a PROGRAM-ERROR only when a method was applicable.
  Issue #659.
  - When no method fits a call, the generic function counts the
    arguments before NO-APPLICABLE-METHOD (`too-many`, lisp/clos.lisp).
    A method that fits refuses too many arguments itself. The answers
    are those of the first alternative of the issue.
  - SBCL signals its error for no applicable method there, when the call
    is the first call of the function. CLASS-04.ERROR.5 passes.
- **A shared slot gets an inherited initform** (2026-12-23, version
  0.0.299). A subclass that made an inherited slot shared did not get
  the initform of the superclass. SHARED-INITIALIZE did not fill a
  shared slot with no value. Issue #660.
  - The cell of a shared slot gets the initform that the class
    precedence list gives it (`begin-shared`). SHARED-INITIALIZE and
    INITIALIZE-INSTANCE fill a shared slot with no value (`fill-slots`).
    This is the first alternative of the issue.
  - MAKE-INSTANCE does not fill a shared slot (CLHS 7.1.4): `make` binds
    `*made*` to the new instance for that. So a shared slot that a
    program emptied stays empty for a new instance.
  - CLASS-0211.1 and SHARED-INITIALIZE.5.1 to .5.3 pass.
- **A method is a STANDARD-OBJECT** (2026-12-23, version 0.0.300).
  STANDARD-OBJECT was not in the class precedence list of
  STANDARD-METHOD and of METHOD. Issue #661.
  - The two classes are below STANDARD-OBJECT, and a method stays a
    structure. This is the first alternative of the issue.
  - STANDARD-METHOD-CPL and TYPES.3 pass.
- **CLASS-NAME and `(setf class-name)` are generic functions**
  (2026-12-23, version 0.0.301). CLASS-NAME was an ordinary function,
  and `(setf class-name)` was no function. Issue #649.
  - Each is a generic function with one method for a class. The object
    system calls a function that is not generic, `class-proper-name`.
    This is the second alternative of the issue.
  - `(setf (class-name class) name)` changes the name that CLASS-NAME
    gives. It does not change the name that FIND-CLASS knows.
  - CLASS-NAME.2 and SETF-CLASS-NAME.1 pass.
- **ADD-METHOD and four more are generic functions** (2026-12-23,
  version 0.0.302). ADD-METHOD, FIND-METHOD, REMOVE-METHOD,
  METHOD-QUALIFIERS and FUNCTION-KEYWORDS were ordinary functions. Issue
  #662.
  - Each is a generic function with one method. The object system calls
    functions that are not generic: `added-method`, `found-method`,
    `removed-method`, `qualifiers-of` and `keywords-of`. This is the
    second alternative of the issue.
  - A method of a program for ADD-METHOD does not run when DEFMETHOD
    adds a method. In SBCL it runs.
  - ALL-STANDARD-GENERIC-FUNCTIONS-ARE-INSTANCES-OF-THAT-CLASS passes.
    It needs #649 too.
  - What stays: the object system does not call the generic functions
    (#676).
- **The body of a DEFTYPE is in a block** (2026-12-23, version 0.0.303).
  A RETURN-FROM with the name of the type was an error. Issue #663.
  - DEFTYPE puts its body into a block with the name of the type, as
    DEFUN does. This is the first alternative of the issue. DEFTYPE.16
    passes.
- **IMAGPART of a negative float is -0.0** (2026-12-23, version
  0.0.304). The standard defines the imaginary part of a real number as
  the number times 0. ClaraOS answered 0.0, as SBCL does. Issue #664.
  - `p_imagpart` (kernel/lisp/builtin.c) gives the float times 0. This
    is the first alternative of the issue, and ClaraOS differs from SBCL
    there.
  - COERCE of a float to a complex type keeps its answers:
    `(coerce -1.0 'complex)` is `#C(-1.0 0.0)`.
  - IMAGPART.4 and MISC.598 pass.
- **MAKE-STRING-OUTPUT-STREAM uses `:element-type`** (2026-12-23,
  version 0.0.305). The function accepted the argument and did not use
  it. Issue #665.
  - With an element type that upgrades to NIL, the string of the stream
    has the element type NIL. STREAM-ELEMENT-TYPE gives NIL, and a
    character that a program writes to the stream is a TYPE-ERROR. This
    is the first alternative of the issue.
  - SBCL makes a stream of characters there.
    MAKE-STRING-OUTPUT-STREAM.12 passes.
- **SXHASH gives two symbols of one name one code** (2026-12-23, version
  0.0.306). The code of a symbol did not come from its name. The
  standard wants one code for two symbols that are similar. Issue #666.
  - The code of a symbol comes from its name, as in SBCL (`HASH_SXHASH`,
    kernel/lisp/builtin.c). This is the first alternative of the issue.
  - A hash table does not use that code, and it keeps two such symbols
    apart as before. SXHASH.13 and SXHASH.15 pass.
- **SXHASH gives 0.0 and -0.0 one code** (2026-12-23, version 0.0.307).
  ClaraOS gave the two zeros two codes, as SBCL does, and the suite
  wants one. Issue #667.
  - SXHASH gives the two zeros of a float type one code, also in a
    complex number. This is the first alternative of the issue, and
    ClaraOS differs from SBCL there.
  - A hash table keeps the two zeros apart as before. SXHASH.17 to .19
    pass.
- **SUBTYPEP goes by the standard for two COMPLEX types** (2026-12-23,
  version 0.0.308). SUBTYPEP answered for two COMPLEX types as SBCL
  does, by the sets of numbers. One test of the suite also took
  approximately 20 seconds, which is its time limit. Issue #668.
  - `(complex a)` is a subtype of `(complex b)` in two cases: the two
    types of parts upgrade to the same type, or `a` is a subtype of `b`.
    `complex-inside` (lisp/clos.lisp) answers so. This is the first
    alternative of the issue with the second one.
  - So `(complex integer)` is no subtype of `(complex (real 0 1))`.
    TYPEP finds each number of the first type in the second, and SBCL
    answers T. An OR or an AND with COMPLEX types goes by the sets as
    before.
  - `plain-kinds` answers for the usual names of types with no call of
    SUBTYPEP. The 1,000 questions of the test took 760 ms, and they take
    40 ms now.
  - The first commit of the pull request was too slow for the runner of
    CI. The test took 8.6 s in the container on the Mac, and it ran out
    of its 20 seconds on the runner. The second commit has two more
    quick paths. `plain-kinds` also answers for `(unsigned-byte 8)` and
    its like. `complex-inside` has one more case with no question to
    SUBTYPEP. In that case the first part type has a kind of number by
    its name, and the second one has none of that kind. The test takes
    2.2 s to 2.5 s in the container now.
  - SUBTYPEP-COMPLEX.8 passes.
  - What stays: an OR or an AND with COMPLEX types goes by the sets
    (#677).
- **EXPORT of a symbol that the package does not have is a
  PACKAGE-ERROR** (2026-12-23, version 0.0.309). The error was no
  PACKAGE-ERROR. Issue #669.
  - `p_export` (kernel/lisp/builtin.c) signals a PACKAGE-ERROR with the
    same words and with the package. This is the first alternative of
    the issue. EXPORT.4 passes.
  - EXPORT looks at each symbol of a list before it exports one. A list
    with a symbol that it refuses changes nothing, as in SBCL.
- **EXPORT looks at the packages that use the package** (2026-12-23,
  version 0.0.310). EXPORT made a symbol external when a package that
  uses the package had a different symbol of that name. The name then
  stood for two symbols there. Issue #534.
  - EXPORT signals a `clara:name-conflict` with the package that uses
    (`export_conflict`). The restart `clara:resolve-conflict` takes the
    symbol to keep, as for USE-PACKAGE, IMPORT and UNINTERN. This is the
    first alternative of the issue.
  - The files of the world had four such conflicts with the names that
    lisp/clos.lisp exports from COMMON-LISP. lisp/compiler.lisp and
    lisp/native.lisp used `number` and `keyword` as the names of
    variables. The variables have different names now.
  - The check found a defect. `clara:with-standard-reader` bound
    `*read-default-float-format*` to a symbol `single-float` of a
    different package. It binds the symbol of COMMON-LISP now.
  - EXPORT.5 passes.
- **MAKE-CONDITION takes an OR and an AND of types** (2026-12-23,
  version 0.0.311). MAKE-CONDITION refused a type that is a list, with
  an error about SYMBOL-PLIST. Issue #650.
  - An OR makes a condition of its first type of condition. An AND makes
    a condition of its type that is below the others. This is the first
    alternative of the issue.
  - `(and simple-error type-error)` has no type below the others. The
    system then makes a type below each of them, one time, with a name
    that is in no package (`%joined-condition`, lisp/boot.lisp). The
    issue wanted a refusal there, and MAKE-CONDITION.4 needs a
    condition.
  - Each other list is a TYPE-ERROR. MAKE-CONDITION.3 and
    MAKE-CONDITION.4 pass.
- **A time zone can be a ratio** (2026-12-23, version 0.0.312).
  DECODE-UNIVERSAL-TIME and `clara:*time-zone*` took a whole number of
  hours only. India is five and a half hours ahead of Greenwich. Issue
  #209.
  - A time zone is a rational number of hours from -24 to 24 that comes
    to whole seconds, as the standard says: `-11/2` for India.
    DECODE-UNIVERSAL-TIME, the clock, the dates of files, the account of
    a world and Settings accept it.
  - Settings says such a zone in hours and minutes. Its arrows go to the
    nearest whole hour.
  - 20,000 time zones that chance selected give the same nine values as
    SBCL. DECODE-UNIVERSAL-TIME.4 and ENCODE-UNIVERSAL-TIME.3 pass.
  - What stays: the arrows of Settings cannot select a zone with a part
    of an hour (#675).
- **DEFGENERIC removes the methods that its earlier form made**
  (2026-12-23, version 0.0.313). A DEFGENERIC that a program evaluated
  again kept the methods of the `:method` options of the earlier form.
  Issue #268.
  - A generic function keeps a list of the methods that its DEFGENERIC
    made (`own`, lisp/clos.lisp). The subsequent DEFGENERIC removes them
    before it looks at its parameters, as SBCL does. A method of
    DEFMETHOD stays.
  - DEFGENERIC.31 and DEFGENERIC.32 pass.
- **SETF signals an UNDEFINED-FUNCTION for a place with no writer, and
  the ANSI harness runs a test again** (2026-12-23, version 0.0.314).
  The stand-in for the harness of the suite runs each test at its
  definition. Two tests call a function that the suite defines later.
  Issue #670.
  - `run` in tools/ansi/rt.lisp keeps each test that ended with an
    UNDEFINED-FUNCTION. `(again)` runs those tests after the last file
    of the chapter. tools/ansi/run.py counts a test that passes then as
    a pass, and the summary lists such tests. This is the first
    alternative of the issue in a narrower form.
  - SETF signals an UNDEFINED-FUNCTION for `(setf name)` when a place
    has no writer, with the same words as before. The standard makes
    such a place a call of the function `(setf name)`, and DEFUN.4 needs
    that error.
  - A second run for each failed test made OPEN.IO.30 pass by accident,
    because the first run made its file. So only an UNDEFINED-FUNCTION
    gets a second run.
  - DEFUN.4 and CLASS-04.ERROR.3 pass at their second run.
  - What stays: when a process of the harness starts again in the middle
    of a chapter, the tests before that have no second run (#674).
  - Checks, for these 23 entries: the self-test has 23 more texts.
    tools/language.txt has ten new entries, tools/objects.txt has ten
    and tools/session.txt has four. The manual types a time zone of
    `-11/2`.
  - All 23 entries together: `make test` passes with 25 boots in 1,192
    s. The host tests have 146,548 checks. The ANSI suite passes 21,931
    of 21,953 tests in the container: 48 tests pass that did not, and 0
    no longer pass.
  - The 22 tests that fail are FORMAT.F and FORMATTER.F (eight tests),
    LOOP.1.40 to .43, OPEN.OUTPUT.30, OPEN.IO.30, EXP.ERROR.8 to .11 and
    EXPT.ERROR.8 to .11. Each needs a change to an earlier decision.
  - I put 38 errors into the new code, one at a time. The first run
    found 35, and one error planted nothing. I added a self-test text
    and a host check for the other two, and the checks find all 38.
  - The checks found four defects of my first versions. A rename changed
    `#'class-named` also. MAKE-INSTANCE filled a shared slot. A second
    run for each failed test made OPEN.IO.30 pass. EXPORT exported the
    first symbols of a list before it refused a later one.
  - A copy of Julio's machine disk accepts 0.0.314 as an upgrade from
    0.0.206. `/home/init.lisp` loads 3 forms and `/home/defined.lisp`
    loads 61 forms, and the 13 Lisp files on the two disks load.
  - The first x86_64 boot is 106 s. The two halves of the GC stress boot
    are 111 s and 71 s. Emulated, 500 collections are 2,450 to 2,550 ms,
    and 2,440 to 2,590 ms with 0.0.291.
  - The kernels that check themselves pass on the Mac: `make sanitize`,
    `make test-x86_64 SANITIZE=undefined` and
    `make test-aarch64-gic2 SANITIZE=undefined`.
  - The second commit (the quick paths of #668): `make test` passes with
    25 boots in 1,195 s, and the host tests have 146,549 checks. The
    ANSI suite gives the same 21,931 of 21,953. The checks find six
    planted errors in the code of #668, and four of those are new. The
    kernels that check themselves, the 500 collections and the disk of
    Julio are from the first commit.
- **A `.` in a path is the directory that it is in** (2026-12-24,
  version 0.0.315). A path with the part `.` named a file that the disk
  did not have. The installer of Quicklisp makes such a path. Issue
  #680, found by the first load of Quicklisp (#358).
  - `%without-up` (lisp/boot.lisp) removes each `.` part from the name
    that goes to the file system. It removes a `..` part with the
    directory before it, as before. A pathname keeps its `"."`, as in
    SBCL.
  - Quicklisp, the first load (#358): `quicklisp.lisp` loads, 185 of 185
    forms. With two stand-ins in a file of the test, the program that
    answers the ANSI suite installs the client. ASDF 3.3.7 compiles and
    loads its 22 files. `(ql:quickload "alexandria")` loads the system.
    The stand-ins are the part for an implementation and a fetch from a
    folder of the computer. No test goes to the Internet.
  - What stays: the port of Quicklisp is not in this entry. The entry
    "Quicklisp runs on ClaraOS, as a package" has it (#358). The first
    `quickload` takes 52 s in that program (#681).
- **Emma shows the kinds of a Lisp text in colours** (2026-12-24,
  version 0.0.316). Emma showed the parentheses in colours and all other
  text in one colour. Julio's issue #106.
  - `scan` (lisp/syntax.lisp) tells a second function each piece that
    has a kind. The kinds are `:string`, `:comment`, `:keyword` and
    `:form`. A `:form` is the first name of a list that has a body, such
    as `defun`, `let` or `with-open-file`.
  - `clara.syntax:*tints*` has the colour of each kind, and
    `(clara.syntax:tint kind)` gives it. A program can change the list.
  - The window of the REPL shows the parentheses in colours, as before.
  - The host tests hold the pieces against the reader of SBCL for 6,000
    texts that chance makes.
- **Two presses highlight a word, and three presses a line**
  (2026-12-24, version 0.0.317). A second press of the button in a short
  time did the same as the first. Julio's issues #158 and #149.
  - The window manager counts the presses at one place that come within
    `clara.windows:*double-click*`, 500 ms. A window gets the count when
    OPEN-WINDOW had `:click`.
  - In a terminal and in Emma, two presses highlight the Lisp word under
    the pointer, and three presses highlight the line. Ctrl-A in Emma
    highlights the text of the file.
  - Two presses on the title of a window make the window as large as
    the screen, when the window can change its size. Two more make it
    as it was.
- **The wheel of a mouse moves a text** (2026-12-24, version 0.0.318).
  The system did not read the wheel. Two fingers on a touchpad come as
  the wheel. Julio's issues #134 and #149.
  - lisp/input.lisp reads the wheel of the virtio mouse, the virtio
    tablet and a USB mouse. `clara.input:send-wheel-to` names the
    function that gets the steps.
  - The window under the pointer gets the steps, with or without the
    focus, when OPEN-WINDOW had `:wheel`.
  - One step is three rows in a terminal and in Emma, and six lines in
    Ares. In Jaid, Parker and Settings, one step moves the selection one
    line. Sara has no text that moves.
- **The list of applications has categories** (2026-12-24, version
  0.0.319). The list had one line for each application. Julio's issue
  #104.
  - `clara.windows:*categories*` is a list of categories, each a name
    and the names of its applications. A category has one line in the
    list, with a mark at its right. The pointer on that line, or a
    press, opens the applications of the category at the side.
  - The categories are Development (REPL, Emma), Internet (Ares),
    Science (Sara) and System (Jaid, Settings, Console, Parker). An
    application that no category names has a line of its own.
  - With `nil` in the variable, the list is as it was.
  - The variable is not among the settings. A world that is saved keeps
    it, and `/home/init.lisp` can set it for a new world.
- **The Console shows what the system says on the serial port**
  (2026-12-24, version 0.0.320). Only a serial terminal showed that
  text. Julio's issue #245.
  - The kernel keeps the last 64 KiB that it sent to the console
    (`console_note`, kernel/console.c), and lisp/console.lisp adds what
    the Lisp side sends. `clara.unsafe:console-noted` reads the text
    from a position on.
  - The application Console shows the text in a window and follows it.
    It takes no input: each turn (`console-turn`, lisp/terminal.lisp)
    forgets the keys that the window got. Page Up, Page Down, the wheel
    and the highlight are those of a terminal.
- **DEFGENERIC says in its own words what a method combination does not
  take** (2026-12-24, version 0.0.321). The arguments after the name of
  a long-form combination went to its lambda list, and the error was the
  one of a function call. Issue #271.
  - DEFGENERIC holds the arguments against the lambda list of the
    combination (lisp/clos.lisp). Its PROGRAM-ERROR names the generic
    function, the combination and that lambda list.
- **A slot that the instances shared keeps its value in each instance**
  (2026-12-24, version 0.0.322). When a new DEFCLASS gave each instance
  its own slot, the slot began with its initial form. Issue #273.
  - The class keeps the shared slots of its earlier definition
    (`former`). An instance that comes up to the new definition gets the
    value that the instances shared, as the standard says (4.3.6.1). A
    shared slot that had no value stays without one.
- **A place that no function writes is an undefined function, in one
  wording** (2026-12-24, version 0.0.323). SETF had two wordings for
  such a place. Issue #276.
  - `(setf (name ...) value)` for a name with no writer signals an
    UNDEFINED-FUNCTION, "the function (SETF NAME) is not defined", and
    CELL-ERROR-NAME gives `(setf name)`. These are the words of any call
    of a function that is not there.
- **DEFUN refuses a function `(setf car)`** (2026-12-24, version
  0.0.324). DEFUN took the name, and SETF never called the function.
  Issue #277.
  - DEFUN, FLET, LABELS, DEFGENERIC and DEFMETHOD signal a PROGRAM-ERROR
    for such a `(setf name)`. The name is the system's, and SETF writes
    its place in a way of its own. `%own-place-p` (lisp/boot.lisp) is
    the test, and the evaluator, the compiler and the object system ask
    it.
  - A place of a program's own can have a writer of DEFSETF and a
    function `(setf name)`, as before. The writer comes first.
- **The text of a method names the class FUNCTION** (2026-12-24,
  version 0.0.325). The printer wrote a method with a parameter of the
  class FUNCTION with `#'T`, because it wrote the classes as one list.
  Issue #310.
  - The printer of a method writes the names one by one:
    `#<STANDARD-METHOD SHOW (FUNCTION T)>`.
- **REINITIALIZE-INSTANCE says what it does** (2026-12-24, version
  0.0.326). For an initarg that no slot and no method takes, the error
  said that the instance "cannot be made". Issue #311.
  - The error of REINITIALIZE-INSTANCE says that the instance "cannot be
    given new values" with that initarg.
- **SUBSEQ refuses a part past the end of a list** (2026-12-24, version
  0.0.327). SUBSEQ of a list gave the elements that there were. Issue
  #330.
  - SUBSEQ signals an error when the list ends before the start or the
    end of the part, and when the end is before the start. A vector had
    these errors already.
- **HANDLER-CASE looks at the list after the type of a clause**
  (2026-12-24, version 0.0.328). A clause could have anything in the
  place of its lambda list. Issue #465.
  - A clause has a list of one variable, or an empty list, after its
    type. For all else, the evaluator and the compiler signal a
    PROGRAM-ERROR with the same words.
  - `#*` with more than 255 bits (#521) is correct from 0.0.284. An
    entry of tools/language.txt reads 300 and 5,000 bits back.
- **A method of PRINT-OBJECT writes to the line of the pretty printer**
  (2026-12-24, version 0.0.329). The pretty printer gave such a method a
  stream of its own, so a block of the method did not know its column.
  Issue #559.
  - `write-parts` (lisp/pprint.lisp) calls PRINT-OBJECT with the
    stream of the pretty printer for a structure, an instance or a
    condition that a method writes. A block of the method breaks its
    lines below the object.
- **A broadcast stream and an echo stream know their column from the
  stream below** (2026-12-24, version 0.0.330). The pretty printer began
  its first line at column 0 on such a stream. Issue #561.
  - `%stream-column` asks the streams of a broadcast stream in their
    order and takes the first answer, as SBCL does. It asks the output
    stream of an echo stream.
  - A synonym stream and a two-way stream had the correct column
    before, because `%output` gives the stream that they lead to.
    `%stream-column` asks them now also when they are behind a
    broadcast stream or an echo stream.
  - What stays: the console, a window and a file do not know their
    column (#682).
- **A DEFUN of a traced name keeps the trace** (2026-12-24, version
  0.0.331). The new function had no trace, and `(trace)` did not list
  the name. Issue #577.
  - `%retraced` (lisp/boot.lisp) puts the trace on the new function.
    The evaluator calls it from DEFUN, and so does the form that the
    compiler makes of a DEFUN.
- **A deleted package takes no name** (2026-12-24, version 0.0.332).
  INTERN, USE-PACKAGE, EXPORT and the reader changed a package that was
  deleted. Issue #622.
  - The functions that change a package, or find a name in it, signal a
    PACKAGE-ERROR for a deleted package (`live`,
    kernel/lisp/builtin.c). The functions that only read a package
    answer as for an empty package.
  - The reader signals a READER-ERROR when `*package*` is a deleted
    package, and sets the variable to COMMON-LISP-USER, as SBCL does.
- **`~E` with a width writes the digits of a small float** (2026-12-24,
  version 0.0.333). With a width and no number of digits, `~E` wrote
  zeros for a float below 0.1. Issue #638.
  - `fraction-text` (lisp/format.lisp) counts the position of the last
    digit from the first digit of such a float.
    `(format nil "~7e" 5.0e-17)` is `"5.0e-17"`.
  - SBCL writes the zeros. The host tests hold such a float against its
    own value, and not against SBCL.
- **A condition type that is defined again gets its new parents**
  (2026-12-24, version 0.0.334). The class of the type kept the parents
  of the first DEFINE-CONDITION. A handler and a method then went by the
  old parents. Issue #639.
  - DEFINE-CONDITION gives the class of the type its new parents, and
    the conditions below it follow (lisp/clos.lisp).
  - Checks, for these 20 entries: the self-test has 11 more texts.
    tools/language.txt has 14 new entries, tools/objects.txt has four
    and tools/session.txt has 43. The host tests have 330 more checks.
  - All 20 entries together: `make test` passes with 25 boots in 1,246
    s. The host tests have 146,879 checks. The ANSI suite passes 21,931
    of 21,953 tests in the container: 0 tests pass that did not, and 0
    no longer pass. These changes are not for the suite.
  - I put 87 errors into the new code, one at a time. The first run
    found 77 of 85. The other eight showed two things. A synonym stream
    and a two-way stream had the correct column before 0.0.330. And a
    broadcast stream asked its last stream, where SBCL asks its streams
    in their order. I corrected the code and the texts. I added three
    entries of tools/language.txt, two of tools/session.txt and five
    host checks, and two more errors. The checks find all 87.
  - The checks found five more defects of my first versions. The
    evaluator took a DEFUN of `(setf car)` that the compiler refused.
    `%system-name-p` came after its first use in lisp/boot.lisp. Two
    older self-test texts used a deleted package. A name of a self-test
    text in COMMON-LISP-USER stopped the boot. And `make site` found a
    second `id="kinds"` in the manual.
  - Settings had no wheel in my first version. I found that when I
    wrote the entry of 0.0.318.
  - A copy of Julio's machine disk accepts 0.0.334 as an upgrade from
    0.0.206. `/home/init.lisp` loads 3 forms and `/home/defined.lisp`
    loads 61 forms, and the 13 Lisp files on the two disks load.
  - The first x86_64 boot is 124 s on the Mac, and 106 s with 0.0.314.
    The 43 new entries of the first session are the difference: with a
    session of one entry, that boot is 47 s, and 46 s with 0.0.314. The
    two halves of the GC stress boot are 113 s and 71 s, and 111 s and
    71 s with 0.0.314. Emulated, 500 collections are 2,540 to 2,560 ms,
    and 2,560 to 2,600 ms with 0.0.314.
  - The kernels that check themselves pass on the Mac: `make sanitize`,
    `make test-x86_64 SANITIZE=undefined` and
    `make test-aarch64-gic2 SANITIZE=undefined`.
  - The first load of Quicklisp ran in the program that answers the
    ANSI suite, with the files in a folder of the Mac. No ClaraOS
    machine asked a host of Quicklisp.
- **Quicklisp runs on ClaraOS, as a package** (2026-12-24, issue #358;
  the system is as it was). The first load of 0.0.315 was a trial with
  stand-ins. This is the port. Julio decided its scheme: HTTPS for each
  address, and plain HTTP only by a variable.
  - `(clara.parker:install "quicklisp")` installs the package, and
    `asdf` with it. `(clara.quicklisp:install)` installs Quicklisp in
    `/home/quicklisp/`. `(ql:quickload "alexandria")` fetches a library
    and loads it.
  - The package has no copy of Quicklisp. It fetches the quickstart file
    by HTTPS, and loads it only when its SHA-512 is the one that the
    package knows.
  - Quicklisp writes its addresses with `http://`. The package asks each
    of them by HTTPS. `clara.quicklisp:*plain-http*` names the hosts
    that plain HTTP is for, and it is empty.
  - Each new world loads the client from the disk. The system does not
    change, so its version stays 0.0.334.
  - A trial by hand asked the hosts themselves, by Julio's word for
    that one trial (2026-12-24). A ClaraOS machine on the Mac installed
    Quicklisp from `beta.quicklisp.org` in 3 s, and it loaded
    alexandria. It installed Ultralisp from `dist.ultralisp.org`, and
    it loaded split-sequence from that dist. The machine made 13
    connections to the two hosts, each one by HTTPS. A second start
    loaded the two libraries from the disk in 2 s.
  - What stays: the first `quickload` after the installation of a dist
    takes about one minute (#681). The client makes its index of the
    dist then. No test has a second dist.
  - Checks: the host tests have 12 new checks, with a quickstart file
    and a client of their own. tools/network.txt has six new entries.
    The network boot installs the package from the web server of the
    test, fetches by the rule, and takes the package out again. The
    manual has a section "Quicklisp".
  - A trial by hand ran the full installation in a kernel. It used the
    web server of the test with a copy of the files of Quicklisp. The
    installation took 2 s. The first `quickload` took 69 s, and the
    next one took 1 s. A second start loaded the client from the disk.
    No request left the Mac.
  - `make test` passes with 25 boots in 1,252 s. The host tests have
    146,891 checks. I put 45 errors into the package, one at a time.
    The first run found 44. No check had a second installation after
    one that failed. I added that check, and the second run found all
    45.
  - CI on the first commit passed, 14 checks of 14. In the kernel that
    checks itself, the boot with a collection at the safe points of
    compiled code took 3,166 s of its 4,200 s. On main it took 1,234 s.
    The runner made the difference. The two boots differ by 242
    collections in 47,948. The compiler compiled itself in 17.7 s
    there, and in 8.7 s on main.

Infrastructure, for sessions with budget left over:

- Read the UART base from ACPI (SPCR or DBG2) instead of assuming
  0x09000000 in kernel/arch/aarch64/arch.c.
- `make run-*` with a GDB stub and a debugging recipe for PE images.
- A slow test mode for the checks that were run once, by hand, most of
  them with temporary patches, and that `make test` does not run. From M2:
  every free frame allocated, written, read back and freed, which M4
  repeated with interrupts on; a stale map key on the first
  ExitBootServices; odd boot files (dot files, a subdirectory, an empty
  file, a 300 KB one, a long name, an accented name); 128 MiB and 4 GiB of
  memory; booting build/claraos.img instead of the ESP directory. From M3:
  `-cpu max` on both architectures. From M4: faults that are not survived,
  to read the report (a null pointer, a write to code, a jump to data, a
  stack that really overflows, an unknown instruction, a division by zero,
  an exception inside the report itself, a fault before the kernel's page
  tables exist); a software interrupt on a vector nothing asked for; four
  processors; AArch64 started at EL2; 500 ticks timed against the host's
  clock; how much processor time QEMU uses once the kernel has halted.
  (AArch64 without hvf and the accesses that must fault were on this
  list. `make test` runs both now.) From M5: the thread self-test a
  hundred times in one boot, on x86_64 (as it comes, with four processors,
  with `-cpu max` and 4 GiB) and on AArch64 (under hvf, the same with four
  processors and 4 GiB, emulated with GIC version 3, emulated with version
  2 and `-cpu max`); threads made until memory ran out, about 1800 in
  128 MiB, each asleep for a different time, then all joined and every
  frame back; four threads printing 1500 lines each, none of them mixed,
  and hundreds mixed once the console's lock was taken out; how often the
  idle thread wakes in a hundred ticks (a hundred times, two hundred under
  hvf); in a thread, a stack that really overflows and a null pointer, to
  read the report; a lock taken twice, a lock released by a thread that
  does not hold it, the world started by a thread that had not stopped it,
  an interrupt handler that tries to wait. And the self-test with the
  scheduler broken on purpose, to see that it notices: no lock around the
  shared total, no parking after a sleep, no end of turn on the tick, a
  register left out of a switch, a sleep one tick short, no guard page, a
  frame not given back by thread_join. From M6a: typing by hand through
  a FIFO, with backspace and Delete, a tab, lines that end in a carriage
  return, a line feed and both, Ctrl-D in the middle of a line and in the
  middle of a form, characters outside ASCII typed and taken back; 400
  forms pasted at once, 23 KB, none lost, on x86_64 and on AArch64; a
  string that never ends, typed until the 8 KiB the loop keeps were full;
  the session on the disk image with 4 GiB and four processors, and on
  x86_64 with `-cpu max`, 128 MiB and four processors; how much stack the
  deepest nesting takes; the whole of `make test` in an Ubuntu container.
  And the self-test and the session with the runtime broken on purpose,
  to see that they notice: a page too few mapped for the heap, a string
  one word short, a symbol made anew at every read, nothing inherited
  from the packages a package uses, a table that forgets its symbols when
  it grows, a printer that never writes bars, a reader that does not fold
  case, floats read as symbols, a dotted tail dropped, an integer too
  large let through, UTF-8 longer than it need be let through, no limit
  on nesting in the reader or in the printer, typed characters not
  echoed. From M6b: a second file in lisp/, loaded from the prompt, with
  a form in the middle that fails (the error names the file and the
  line, what came before it stays defined, `*package*` is what it was,
  and the name finds the file in either case); the same file deleted
  again, and gone from the ESP after `make`; a list that leads back into
  itself, printed into a string: 131073 characters, the last three of
  them dots; a loop of 100000 turns and `(fib 20)`; the session from the
  disk image with 4 GiB and four processors, on x86_64 with 128 MiB,
  `-cpu max` and four processors, and on AArch64 emulated with
  `-cpu max`. And the self-test with the evaluator broken on purpose, to
  see that it notices: LET that does not undo its special bindings, or
  binds in turn like LET*, or puts a special variable in a frame; no
  count of values set before a function in C; a block not marked as
  left; GO that does not move; a default computed where the parameters
  before it cannot be seen; `+` without its look at overflow; no check
  of the stack's depth, which ends in the guard page; EXPORT that leaves
  the rest of a table's cluster where it was; a macro call overwritten
  with its expansion; an unknown keyword argument let through;
  RETURN-FROM that does not keep its values; CATCH that takes a THROW to
  any tag; PRINC that writes like PRIN1; variables looked up among the
  local functions; `&rest` one argument short; closures without their
  environment; a boot.lisp that ends inside a form, and one with a form
  that fails. One got through the first version of the self-test: EVAL
  without the copy of its form, because the text that was to catch it
  had the macro call at the top of the form, where the evaluator leaves
  it alone anyway. From M6c: the heap filled on a machine of 128 MiB, by
  a list of vectors of 10000 items and by a list of ones, at the prompt,
  inside an UNWIND-PROTECT whose cleanup form calls a function, inside a
  HANDLER-CASE for STORAGE-CONDITION and inside one for ERROR, which
  must not take it (the prompt comes back each time, and ROOM shows a
  heap of 464 KiB again); Ctrl-C at an empty prompt, after three
  characters of a line, and at the prompt for the rest of a form; a
  Ctrl-C typed ahead of the form it was meant for, which stops the form
  before it; the session from the disk image with 4 GiB and four
  processors, on x86_64 with 128 MiB, `-cpu max` and four processors,
  and on AArch64 emulated with `-cpu max`; tools/stress.txt on x86_64,
  half a minute; the whole of `make test` in an Ubuntu container. And
  the boot and the stress session with the runtime broken on purpose,
  to see that they notice. The collector: without the value stack among
  what it starts from, without the bindings, without the values of the
  last form, without `lisp_roots`; that does not follow the last word of
  an object, or the first; that forgets an object which had no room to
  wait; a sweep that leaves the marks on, that fills nothing, that makes
  a free block a word short, that frees nothing; a block that stays in
  its list when it is taken; a heap that does not end where its last
  free run begins; a write into freed memory. The evaluator: a function
  being called that is not held, nor a list being taken apart, nor the
  exit under way during a cleanup; UNWIND-PROTECT that does not put the
  values back, or cleans up only when the form ends by itself; a type of
  condition that is not one of its parents; HANDLER-CASE that does not
  bind its variable, that stays in force after its form, that asks the
  outermost first; an evaluator that never collects, and one that never
  looks for Ctrl-C; PRINC that writes a condition like PRIN1; a
  condition made in C without its slot; MAKE-CONDITION without the
  defaults. And a thread that sleeps with a lock held. One got through:
  LOAD that leaves `*package*` changed when a form fails, which is older
  than this milestone and was only ever looked at by hand; the boot
  volume has a file with a mistake in it since, kernel/lisp/self-test.lisp,
  for a text to load. From M7: raw bytes typed at the console in Lisp
  through the standard input of tools/run.sh, with Delete and Backspace,
  tabs, lines that end in a carriage return, a line feed and both,
  characters outside ASCII typed and taken back, control characters,
  Ctrl-D in the middle of a line and of a form, Ctrl-C at an empty
  prompt, after three characters, at the prompt for the rest of a form,
  during `(loop)` and during `(sleep 100)`; 400 forms pasted at once, 24
  KB, none lost, on AArch64 and on x86_64; a write from the prompt into
  the kernel's code, to see the fault report take the screen back from
  the console in Lisp; the stress session emulated, on both
  architectures, 39 s and 57 s; the whole of `make test` in an Ubuntu
  container, with SBCL 2.2.9. And the boot, the stress session and the
  host tests with the code broken on purpose, to see that they notice.
  Threads: bindings that do not travel with their thread; a collector
  that does not look at the other threads; no turn for another thread at
  a tick; a lock that wakes nobody when it is released, and one that
  anybody can take; a thread that is told to stop and never looks, and a
  stop that a handler can take; a wake before the wait that is lost; a
  sleeper that the tick leaves marked as waiting; an event that wakes
  nobody. The unsafe package: 16 bits read as 8, 64 written as 32, a copy
  that always starts at the front, a bitmap with its rows mirrored, any
  address taken for mapped, a fill one word short, an interrupt that
  signals nothing, interrupts counted one by one, a negative integer
  refused. The reader and the streams: a top level inside another that
  sees the handlers outside it; READ-FROM-STRING one character off; `#+`
  that makes sense of what it leaves out, and one for which every
  feature is there; PRIN1-TO-STRING that writes like PRINC; a stream that
  does not know whether its line is fresh; a string stream with its
  parts back to front. The console and the listener, which the host
  tests caught and a boot mostly could not: UTF-8 with a wrong first
  byte; a new line without its carriage return; a scroll that keeps a
  row too many; no new row at the last column; Backspace that takes
  nothing back; a line feed after a carriage return taken for a line;
  Ctrl-C left a byte after the line is over; a colour in the wrong bits;
  a grid that begins at the screen's left edge; the values of a form on
  one line; a form that is not finished forgotten; Ctrl-C at the prompt
  ending the listener. Two got through the first version of the
  kernel's texts: a lock that wakes nobody and a lock that anybody can
  take, because the threads of the text never ran at the same time;
  `thread-yield` gives the processor up since, not only the runtime.
  From M8: the session on x86_64 with `-cpu max`, 128 MiB and four
  processors, and with 4 GiB; on AArch64 from the disk image with 4 GiB
  and four processors, and emulated with `-cpu max`; tools/stress.txt on
  x86_64, 52 s; a keyboard behind a PCI bridge (`-device pcie-root-port`),
  on x86_64 and with the ITS, where the device's number is 256; a machine
  with a keyboard and nothing else, and one with no input device at all
  (`INPUT=`), which says so and reads the serial port; a machine that
  takes no messages (`-machine gic-version=3,its=off`, emulated), where
  each input device is given up with the reason; a tablet's pen moved
  through QMP (`input-send-event` with `abs` events: the monitor that the
  boot test types at has only moves of a mouse), on both architectures; a
  key held for a second and a half (`sendkey a 1500`), which types 29
  times; the whole of `make test` in an Ubuntu container, with QEMU 8.2
  and SBCL 2.2.9, where the stress boot takes a minute. And the code
  broken on purpose, 104 ways. The substrate, by booting: an aligned run
  that begins anywhere; a map of the firmware's in which nothing is
  memory; a message with the next vector, the next interrupt, the next
  event or the next LPI in it, to a processor that is not there, or to
  the wrong register of a frame or of the ITS; vectors, a frame's
  interrupts and LPIs that are acknowledged and go nowhere; a source
  whose handler is not called, every device given the first source, the
  event of the next source signalled, an event that is not kept where the
  handler looks; registers mapped read-only, not mapped at all, memory
  taken for a device, a mapping where the heap is; the configuration
  space a page further on; a break from the keyboard that does nothing,
  or wakes nobody; drivers that are loaded and never started, or loaded
  in the wrong order; a frame's interrupt left as one of a level, or
  never switched on; an ITS without its collection, its queue, its tables
  or its switch, a device it is not told about, an LPI that is switched
  off, LPIs switched off as a whole, interrupt numbers of 13 bits. The
  Lisp files, by the host tests: 65 ways, among them an empty place read
  as zero, one function to a device, nothing behind a bridge, a list of
  capabilities without an end, half an address, messages never switched
  on or written to the wrong entry; a device that is not started afresh,
  asked for everything, taken though it is too old or does not agree; a
  queue of the wrong size, without its switch or its message, descriptors
  that do not chain, that are used twice or never free again, counts that
  do not go round; Shift, Ctrl and Caps Lock each wrong in two ways, keys
  that stay held or never repeat, buffers that do not go back to the
  device, a pointer off the screen, a button that stays down, a tablet
  whose least place is taken for 0; Ctrl-C from the keyboard always or
  never a character, the serial port read ahead of the keyboard, a cursor
  that shows when nobody reads, moves up with a row, or stays. Three got
  through, all in the substrate, and for a reason outside it: a frame's
  interrupt that is bound for no processor (GIC version 2) or routed
  nowhere in particular (version 3), because the firmware had sent every
  shared interrupt to the processor that boots before the kernel did, and
  an LPI changed without telling the redistributor, which QEMU's looks up
  again every time. Five of the breakages in Lisp were noticed by tests
  that never ended, which is why the host tests end themselves after two
  minutes now. From M9: the session from the disk image, a GUID partition
  table and a volume of the kind 32 that macOS makes, on AArch64 with
  4 GiB and four processors and on x86_64; on x86_64 with `-cpu max`,
  128 MiB and four processors; on AArch64 emulated with `-cpu max`;
  volumes that macOS made of the kind 12, behind a table of partitions,
  and of the kind 16, a disk from end to end that cannot be written, as a
  third and a fourth disk, each listed and a file on each the same as on
  the boot volume; the kernel's own image, 300 KiB, read from the volume
  and summed, against the sum on the host; a machine whose boot disk has
  no driver here (SATA), which says so, loads what the handoff read and
  finds no file otherwise; devices ahead of the boot disk on AArch64 with
  the firmware's variables as they were, which boots since the disk has a
  boot index; tools/stress.txt emulated, 90 s where it was 77; the whole
  of `make test` in an Ubuntu container, with QEMU 8.2 and SBCL 2.2.9.
  And the code broken on purpose, 117 ways. The drivers, by the host
  tests, 87 ways: what a device can do asked for though it has it not,
  never asked for, read from the wrong half; a read that is a write, the
  sector left out or in the wrong place, memory and an answer that the
  device may not write, one sector's memory for several, no look at the
  end of the disk or at the answer, no lock, a disk written that cannot
  be, asked again after it went silent, never told that there is work; 12
  bits with odd and even the wrong way round, an entry across the end of
  what is held of the table, 4085 and 65525 clusters taken for the kind
  below and 4084 for the one above, the root, the table and the clusters
  each a step from where they are, clusters counted from 1; the parts of a
  long name in the order of the disk, a long name for any short name or
  with a part missing, a checksum turned the other way, a character at the
  wrong place; deleted entries, the name of the volume, `.` and `..` kept;
  the upper half of a first cluster on every kind and on none; clusters
  taken to lie side by side, no end to one request, a whole cluster read
  where a file ends, a file one cluster short; names in the order of the
  disk, by the case of their letters, without the short ones; memory kept
  in each of the four places that give it back; every look that START has
  at a first sector and at the two tables of partitions; the upper four
  bits of 32 kept, one mark only for the end of a file, a root of the kind
  32 at cluster 2 whatever the volume says, the first table whatever it
  says; no lock on a volume. The substrate and boot.lisp, by booting, 30
  ways: text taken for UTF-8 unlooked at, or a byte short; STRING-EQUAL by
  the case of the letters or without a look at the lengths, STRING-LESSP
  the other way round; a text loaded without `*package*` bound, with no
  place for a condition that is handled, a byte short; a world without
  its disks or without its file system; SORT with its predicate the wrong
  way round, its halves in the wrong order, without its key; a `*` that is
  one character, a pattern that fits the beginning of a name, a directory
  without its slash; PROBE-FILE by the case of the letters; DIRECTORY back
  to front; OPEN for any direction, CLOSE that closes nothing; LOAD that
  never asks the file system, or gives its text no name. Eight got
  through at first, and the tests have what catches each since: a disk
  that gives up the moment it has to wait, because the disk of the tests
  answered at once, so that nothing ever waited for an interrupt there (it
  can take its time now, and can lose its interrupt); a long name without
  its first part; a file that holds what a directory would, used as one on
  the way to a name; a GUID partition table whose entries are not in the
  sector after its header; the upper four bits of an entry of 32 bits; a
  root of the kind 32 that is not at cluster 2; the lock of a volume,
  because threads under SBCL are too quick to catch each other with the
  table in hand (the disk of the tests looks whether who asks it holds the
  lock); and the page frames that a text keeps when it has been loaded,
  which no boot looked at, nor at those of READ-FROM-STRING (the
  evaluator's self-test counts them now). One still gets through and does
  no harm: LOAD that leaves the name of a boot file on the value stack,
  since whoever calls a function in C puts the stack back. The tests also
  found a mistake of their own on the way: the page frames of the machine
  that lisp/host/ makes up were handed out without a lock, to threads
  that, unlike those of ClaraOS, run at the same time.
  From M10: the two sessions on the disk image that macOS makes, a GUID
  partition table and a volume of the kind 32, with 4 GiB and four
  processors, and afterwards macOS's own driver reading the files that
  ClaraOS wrote there, the image of 1.6 MiB among them; a third boot, from
  the disk of a second, of a world that a saved world saved; the second
  session on x86_64 with 128 MiB, `-cpu max` and four processors; the image
  of AArch64 given to x86_64, which is refused by the machine it names; an
  image given to a kernel with a row put into the middle of its table of
  functions, which starts from it with every function in its place and the
  new one there, and that kernel's image given to the one without the row,
  which refuses it by the name of the function and passes the whole first
  session in a world made from the files; an image given to a kernel whose
  number for the layout of objects is another; half an image, a text under
  the image's name, and an empty file, each refused and each followed by a
  world from the files; how long a world of 1.5 MiB takes to save, two
  ticks; fsck.fat 4.2 on new and on used volumes of the three kinds, which
  found that tools/mkdisk.py named a volume in the first sector and not in
  the directory of the root; the whole of `make test` in an Ubuntu
  container, with QEMU 8.2, SBCL 2.2.9 and fsck.fat. And the code broken on
  purpose, 88 ways. The file system and the console, by the host tests, 59
  ways: the table written to one copy only, or eight sectors of it past its
  end; 12 bits with odd and even the wrong way round; the upper four bits of
  32 lost; a mark for a last cluster that is none; a search for free
  clusters that does not go round; a file without the mark at its end;
  clusters that are given back and stay marked; free clusters counted the
  other way, never, or into a sector that only sits where the count would;
  clusters and the sectors of a directory a step from where they are; a
  number that is taken, taken again; small letters without a long name; the
  halves of a character and of a first cluster the wrong way round; a size a
  byte short; an entry that is a directory's; a long name without its end,
  filled with zeroes, numbered upwards, without the mark on its last part,
  with the checksum of another name or one turned the other way, with an end
  it does not need; one free entry taken for as many as are wanted; deleted
  entries never used again; a place past the end of a directory; a directory
  that no longer ends, that grows into a cluster as it was left, whose new
  cluster is not chained or keeps its page frames; an entry changed or
  deleted in the wrong place; clusters kept by a file that went, that was
  replaced, or that never got its entry; the entry written before the table;
  a last sector not written; a table that is not taken to the disk, or
  thrown away unwritten; any name let through; no lock; a directory written
  over, deleted, or stood in for by a file; one cluster more or fewer than a
  volume has; the place of an entry taken for an address; a console that
  keeps the screen of the machine before. Five got through at first. One was
  a look that could never find anything, at whether a name that is a short
  name in capitals is taken, and is gone. One still gets through and does no
  harm: the table written before the file's bytes, since what has to come
  last is the entry. Three were the tests': the cluster a directory grew
  into was left full of bytes that pass for names of volumes, which a
  directory is read past; no file was deleted while the disk looked at who
  held the lock; and nothing started a console in a world that had known a
  screen. The substrate and boot.lisp, by booting twice, 29 ways: an image
  with the bindings of the thread that saves; a checksum that is not looked
  at; threads left running, locks left held, and the queues of a lock and of
  an event and the address of a thread left in an image, each of which the
  second session runs into; roots that are not brought back; a heap that
  comes back a word short, an image without its last page, and one that says
  it is longer than it is; the substrate's own forms read in the package the
  world was left in; a world that came as an image made again from the
  files; an image never looked for; more than 255 arguments refused; the
  functions in C put over what a world made of their names; GENSYM that does
  not count, STRING-UPCASE that makes small letters, UTF-8 of four bytes
  that begins like three, STRING-BYTES that counts characters; CLOSE that
  makes no file, a file made although the body that wrote it failed,
  `:append` that forgets what was there, a file written over without a word,
  DELETE-FILE that deletes nothing, the strings of a list joined one on top
  of the other, a text a byte short, a file opened for `:io`, SAVE-IMAGE
  that saves nothing. One got through at first, the heap that came back a
  word short, because the checksum was taken of the file: it is taken of the
  heap now, after the copy. And three of them showed a mistake that no case
  was looking for: an image that was refused after its heap had been copied
  left the page frames where they were, and the world made from the files
  then failed the heap's own test; they are given back, and the machine of
  `make test` that boots from a damaged image goes that way every time. The
  first real session found two more that the host tests could not, both
  older than this milestone: a function that takes any number of arguments
  refused more than 255, and so a string stream that had been written to 300
  times could not be read. The strings of a stream are joined by a function
  in C now, which takes them as a list, however many there are.
  From M11: the two sessions from the disk image that macOS makes, with
  4 GiB and four processors; a machine without a screen (x86_64 with
  `-vga none`), which says so, draws on a surface all the same and shows
  nothing; a machine of 128 MiB, where a surface of 8192 by 8192 pixels is
  refused as a STORAGE-CONDITION and one of 2048 by 2048 is made, filled,
  shown and freed; a world that 0.0.15 saved, started by this kernel: it has
  no CLARA.DRAW and starts without, loads draw.lisp from its prompt, draws,
  and the world that it saves then starts drawing by itself; how long
  drawing takes, in the hundredths of a second that the machine counts:
  under Apple's hypervisor 4 µs for a rectangle of 50 by 30 pixels, 22 µs
  for ten characters, a third of a millisecond to fill a surface of 800 by
  600 and copy it to the screen, and 80 ms to write as many pixels one at a
  time from Lisp; on x86_64, emulated, 50 µs, 280 µs, a millisecond and
  1.2 s; the manual's new chapter, as a browser shows it; the whole of
  `make test` in an Ubuntu container, with clang 18, QEMU 8.2 and SBCL
  2.2.9. And the code broken on purpose, 84 ways. lisp/draw.lisp, by the
  host tests, 67 ways: a rectangle not cut on one side, or cut a pixel
  late; one of no pixels taken for drawn; a surface of another boot, or one
  that was freed, taken for one to draw on; a pixel's address a pixel off,
  or by rows as long as the surface is wide; the part that drawing is kept
  to left narrowed, not put back after a failure, wider than what it lay
  in, a row short; damage that keeps what it should drop, joins rectangles
  of different heights or widths or ones that lie apart, never joins a
  second time, knows no limit, or makes the rectangle around them all too
  small; a screen that keeps damage, a surface that keeps none; damage
  given by its corners, taken and left where it was, counted past the
  edges; PIXEL a pixel past the end of a row, or with rows and columns
  changed over; a rectangle filled as wide as was asked, or from where it
  was asked; an outline without its lower edge, with its right edge
  outside, or of an empty rectangle; a copy of more than the first surface
  has, from the corner or to the corner whatever was cut, with one length
  of row for both surfaces, from a surface that nobody looked at; a bitmap
  and a glyph whose right-hand end is not passed over, or that begin with
  their first row whatever was cut; a bitmap with its colours changed over;
  text without the box, with every character the first, without its
  background, without its damage; the width of a text by the height of a
  character; a surface shown whole every time, always at the corner of the
  screen, with its damage left, or said not to have been shown; START that
  keeps the machine or the screen it knew, takes the colours to be where
  they usually are, or the rows to be as long as the screen is wide; a
  colour of any number, with all eight bits whatever a pixel has, with
  green and blue changed over, a mask counted from the bottom; a surface a
  page frame short, of any size, kept to nothing; one that is still a
  surface after it was freed, one that gives nothing back, a screen that
  can be freed. Two got through the first version of the tests: PIXEL with
  rows and columns changed over, which only a session noticed, the tests
  having read pixels of a surface that was all zeroes; and a screen that
  can be freed, which failed in the substrate all the same, in other words.
  The tests read a surface whose every pixel is another number since, and
  hold the words of each refusal. The substrate, by booting, 17 ways: a
  rectangle filled a row short, a pixel short in every row, with rows as
  long as it is wide; one copied with its rows always from the top or
  always from the bottom, its pixels always from the left or always from
  the right, with one length of row for both, from a place that is not
  looked at; a bitmap whose lowest bits are not passed over, and one with a
  pixel written where NIL says to leave it, of either kind; a rectangle
  that is not looked at for whether it is mapped, or for how long its rows
  are; EXPAND-BITS-32 with eight arguments and no more; a world without
  draw.lisp, and one in which drawing is never started. One got through at
  first: the rectangle of which only the first pixel is looked at for
  whether it is mapped, since the text that tried it began where nothing
  is; two texts begin in memory now and run off the end of it. And the
  tests found a mistake as they were written: the outline of a rectangle
  that has no width drew its left edge.
  From M12: the two sessions from the disk image that macOS makes, with
  4 GiB and four processors, and on x86_64 with 128 MiB, `-cpu max` and
  four processors; a machine without a screen (x86_64 with `-vga none`),
  where the window manager does not start, and says so when a window is
  asked for; a machine with no keyboard and no pointer (`INPUT=`), where it
  starts, and its window is typed in and moved by the functions that the
  drivers would call; the window manager started and stopped, a window
  opened, drawn on, moved and closed and a form typed into the listener's
  window on the keyboard, all with a collection at every safe point of the
  evaluator, 20 s; how long things take, in the hundredths of a second
  that the machine counts: under Apple's hypervisor half a millisecond for
  a line of 72 characters in a window of 80 by 24 cells that moves up a
  row for it, half a millisecond to move that window, and 50 µs to move
  the pointer; emulated on the same Mac, 5 ms, 4 ms and 0.75 ms; the
  manual's new chapter, as a browser shows it; the whole of `make test` in
  an Ubuntu container, with clang 18, QEMU 8.2 and SBCL 2.2.9. And the
  code broken on purpose, 105 ways. lisp/windows.lisp, by the host tests,
  57 ways: rectangles that are joined into less than both; the damage of a
  window without its band, or a column short, and that of the pointer too
  low by a third; a bar without its word, or with the system's name where
  there is no room; a frame that is never lit, or always, without its
  bottom line, with a side a column in; a title that runs into the box,
  and a box on a window that cannot be closed; a window that hides more
  than it covers, a band that is not counted as window, the topmost
  painted first, the pointer under the list, a screen that is put together
  and not shown, and a rectangle forgotten that was never painted; a
  window that can go above the bar, or is kept wholly on the screen; an
  old top that stays lit under a new window or a raised one, and a next
  one that is not lit after a close; a new window that is not the colour
  of paper, that keeps the damage of being made, that goes where the one
  before went; a window closed by a thread that is not its own, a surface
  that is not freed, a closed window that is still held; what was drawn,
  shown at the corner of the screen; a move that leaves the old picture;
  keys that go to the lowest window; the line of a frame taken for desk,
  the whole band taken for the box, the lowest window found under the
  pointer and not the topmost; a program told the place on the screen and
  not on its inside, not told of a button that comes up, or told at every
  move; a list read from the top of the screen, left open, opened by the
  whole bar; a click that does not raise, a box that calls at every click,
  a window of no thread that cannot be closed; a pointer that leaves a
  trail, a hold that outlasts the button, every move taken for a press; an
  application defined twice over, one that leaves its windows; keys that
  stay with the console, a console that keeps the screen, a stop that
  keeps the keys, the surface, the applications or the screen; a boot that
  keeps the windows of the machine before, that starts the window manager
  whatever the world says, or never. All were noticed. lisp/terminal.lisp,
  the console and the driver of the keyboards and pointers, by the host
  tests, 35 ways: a terminal that does not move its rows up, or leaves the
  last one as it was; a place that does not move on, no new row at the
  last column, a run of characters as long as the string; Backspace and a
  carriage return that do nothing, a tab that is one space; text that is
  drawn and not shown; a cursor that is never taken away, that shows when
  nobody reads, that is at the top of its cell; CLEAR that leaves the
  place; Ctrl-C that is always a character, or never, with what was typed
  ahead kept, with a line that waits not seen; a reading that goes on past
  the end of its line, or is never over; a listener that writes somewhere
  else, whose box does nothing, that says nothing first; a terminal of any
  size; a console that draws while the screen is lent, a screen that comes
  back as it was left, or to where the console was, or that was never
  lent; a loan that outlasts the machine; a line feed after a carriage
  return taken for a line, an echo on another stream; a failure in what is
  told of a key or the pointer that takes the driver down; the pointer
  told after whoever waits, or when nothing changed; keys that go to the
  console whatever was asked; a boot that keeps where they went. Three got
  through at first, and the tests have what catches each since: the last
  row left as it was after a scroll, because the row that the test wrote
  there was as long as the one before; the refusal of a terminal of no
  size, which the window under it refused in other words; and the loan of
  the screen that outlasts the machine. The substrate and the sessions, by
  booting, 13 ways: values that are lost on the way out of a loop; an
  interrupt that stops the thread for good, or is never looked at; a
  version that is the name; a world without the terminal; a boot that does
  not ask the window manager; and, for the sessions to notice on a real
  keyboard and mouse, a box that does nothing, a hold that does not move, a
  list that launches nothing, a stop that leaves the desk on the screen,
  keys that go nowhere; a cleanup that can be cut short, and a stop that
  is forgotten when it came during one. All were noticed, and one of them
  showed a mistake that no case was looking for. With the launcher broken,
  a listener's thread once ended holding the window manager's lock: Ctrl-C
  had reached it at the safe point before the call that gives a lock back,
  in the cleanup of an UNWIND-PROTECT, and the cleanup stopped there. DESTROY-THREAD
  could always do that to a thread, which then died with the lock; an
  interrupt leaves the thread alive to ask for the lock again. A thread is
  no longer stopped or interrupted in the middle of a cleanup. And before
  any of this, the first boot with windows found that values which leave a
  loop by RETURN lost all but the first, in the evaluator since M6b, where
  SBCL keeps them: the function that says which window the pointer is on
  gives two.
  From M13: the two sessions from the disk image that macOS makes, with
  4 GiB and four processors, and the first on x86_64 with 128 MiB,
  `-cpu max` and four processors; a machine whose file system was taken
  away at the prompt, with `(clara:provide-files)`, where the editor and
  the browser are loaded from the files that the handoff read, and the
  browser says that nothing is there; how long things take, in the
  hundredths of a second that the machine counts: under Apple's hypervisor
  one to load the editor's file and open its window, and four to read
  boot.lisp, 1100 lines, and show it; emulated on the same Mac, six and 43;
  the boot with a collection at every safe point, 23 s on the Mac while
  its collections went through the whole world and 15 s since they are
  made before the world is loaded; the manual's new chapter, as a browser
  shows it; the whole of `make test` in an Ubuntu container, with clang 18,
  QEMU 8.2 and SBCL 2.2.9. And the code broken on purpose, 131 ways.
  lisp/editor.lisp, by the host tests, 48 ways: a character that leaves the
  cursor where it was; a new line that is not counted, that is not
  indented, that is indented past the cursor; a line up that keeps the
  column whatever the line; the arrows that stop at the end of a line, or
  come out at the wrong end of the next; Backspace and Delete that join
  nothing, that leave the cursor at the start, that take the wrong
  character; Ctrl-K that always begins afresh, that always adds, that
  empties what it kept when there is nothing to take; a text put back
  without its new lines; a place past the end of a line; a file read
  without the line that ends it, with the cursor left where it was, with
  the old title; a text saved with its last line whatever that holds, and
  one that stays marked as changed; the line of an error counted from a
  comment, an error that does not move the cursor, forms that Ctrl-C does
  not stop, forms read in the package of whoever asks; rows that are not
  copied when the text moves, or copied the wrong way, or that keep their
  old place in what was drawn; a cursor that stays on the screen; a window
  that does not follow the cursor down, or along a line; rows drawn from
  their first column whatever is in sight; a status in the colours of the
  text, without the cursor of a question, without the place; Escape that
  gives nothing up, Enter that takes no answer for one; a text thrown away
  at the first asking, a refusal that is never taken back, or taken back
  after another key; a tab of eight spaces wherever it is, a page a row
  too long, Ctrl-S that asks for no name; a click that counts rows by the
  width of a cell, a button that comes up taken for a click, a click on the
  status row; a close box that closes whatever the text; an editor that a
  file it cannot read takes down. Two got through at first, and the tests
  have what catches each since: forms read in the package of whoever asks,
  which under SBCL is the same package unless the text says IN-PACKAGE, as
  the test's text now does; and Enter with no answer, which saved under no
  name and said so, where the test had only looked at the text.
  lisp/files.lisp, by the host tests, 27 ways: directories and files in one
  order, or in the order they came; a way up from the top; names with the
  directory before them; a directory above that is always the top; going up
  that picks the first name, a list that keeps its place; a title that
  stays; a file gone into like a directory, an editor launched without the
  name; a status that always has the keys; a name that is picked and looks
  like the others, a row that is drawn once and never again; a list that
  does not follow the pick, up or down, and a pick past the last name; any
  key that deletes, a list that is not read again after, a directory asked
  about like a file; Ctrl-R that loses the pick; a page a name too long, an
  arrow to the left that does nothing; a click that opens at once, one
  below the names, a button that comes up; a name without its slash that
  is no directory's; a directory that fails and takes the browser down.
  All were noticed. lisp/windows.lisp, by the host tests, 28 ways: a close
  box told once and for all; what happens kept without a limit, the newest
  first, never waited for, asked of a window that keeps nothing; a window
  of events without its box, a button told where it is on the screen; a
  title that the screen does not show, or that is anything; Alt and Tab
  that bring the second window up, that go to the window as well, that the
  screen does not show; an application launched without its arguments; a
  file loaded at every launch, or twice by two that launch at once; the
  packages of a file not noted, or forgotten when the file failed; a file
  that defines nothing and is not said; unloading that keeps the function,
  the threads or the packages, or does not wait for the threads; an
  application of the world's unloaded; one that is removed and stays in
  the list, a list that stays open while it changes; installing that takes
  the function away; a name found only as it is spelt; threads that are
  not noted. Two got through at first: the file that defines nothing, where
  the thread failed all the same, in other words, and the window that
  keeps nothing, which failed in the lock it does not have; the tests hold
  the words of both refusals since. The keys, by the host tests, 11 ways:
  up and down the other way round, Home for End, an Escape that types
  nothing, F11 for F12, two keys with one code, a key's code that a
  character could have; Alt that changes nothing, that stays down, the
  right Alt that is none; a line that takes every code for a character; the
  applications not installed. All were noticed. The substrate, by booting,
  17 ways: a deleted package that is still found, one that another uses and
  one of the system's deleted, no package listed; a list within a list not
  taken apart, &WHOLE that is nothing, a special variable that stays bound,
  a body that does not see the variables, one value where there are
  several; a whole name that is no name of a boot file, the directory's
  name in small letters only, any seven characters taken for it; a limit
  of the codes that is the highest code; and for the boot that collects at
  every safe point: a file that asks in vain, collections that are asked
  for and not made, boot.lisp not loaded again, the texts not evaluated
  again. One got through at first, boot.lisp not loaded again, since the
  line of the report counted the collections of both together; it counts
  them apart now, and the boot test wants thousands of the one and tens of
  thousands of the other. Trying these found two mistakes that no case was
  looking for. The boot test handed its patterns for the boot report to
  awk in a way that takes a backslash for awk's own, so a pattern with
  `\{5,\}` in it could never have matched: the patterns come from the
  environment now. And that boot runs the kernel that is on its disk, the
  one the first session of the machine was booted with: a kernel is tried
  there only after a first session of its own. From M14a: how long things
  take, under hvf, with `time` at the prompt (`(fib 30)` 390 ms walked
  and 110 ms compiled, five million additions in a loop 590 and 130, a
  million items pushed, reversed and mapped over 700 and 460); the pass
  over the 400 texts on x86_64 and on AArch64 emulated, 1.4 s each where
  hvf takes 0.4 s; the boot with the
  collector at every safe point emulated on the Mac, 108 s; the listing
  of functions with every kind of instruction in them, read by eye
  against the forms. And the machine and the compiler broken on purpose,
  143 times, in four copies of the tree at once. The machine, 68 ways,
  each tried by a boot: an instruction that does half of what it does or
  none of it, for most of the 47; a record that is not taken off, or is
  taken off when a GO from afar comes back to its tagbody; a block, a
  tagbody or a HANDLER-CASE that comes back with the bindings of what was
  left; a cleanup that keeps no values, forgets the exit, or begins with
  the bindings of its form still made; a function that returns with its
  bindings or its records left; arguments put in the wrong slots, the
  rest back to front, the last of two keywords and not the first; a
  function in C called with any number of arguments, or with the count of
  values left as it was; the checks of code, one by one. Ten got through
  at first. One was no mistake, a tag that a C variable held across a
  safe point, which the running function holds as well. One cannot be
  shown by a text: without the look at the stack before a call, the spare
  words past its end take what a frame of the usual size overruns by. The
  other eight each became a text, and five of them were of one kind, a
  single value taken from where the values of the form before it still
  lay. The compiler, 75 ways, each tried by the host tests and then by a
  boot: a shared variable that is no cell, or a cell that is never made;
  a function between two that is not handed a variable; LET and LET*,
  FLET and LABELS taken for each other; bindings and records left by a
  jump, and a word too many taken; nothing far, everything far, no
  barrier; a form with one value where it has several, in nine places; a
  default worked out too early, SUPPLIED-P asked too late; backquote
  without its depth, its splice, its dot; a list taken apart that may be
  too long or too short; an operand in the wrong bits of its word; the
  stack said to be a word shallower than it is. Sixty-three were noticed
  by the host tests and three more by the boot; of the nine that got
  through, three change nothing that can be seen (every exit the long
  way, a call counted too deep, a string before a body taken for a form
  of no effect) and six became forms of the host tests and texts of the
  kernel: a :NO-ERROR clause and a far block with words on the stack
  around them, a far block that is the last thing a function does, a
  local function under the name of a macro, a macro at the top that
  makes a DEFVAR. The machine under SBCL was too forgiving of one, a
  record left on the stack by a tagbody, which the kernel answered with a
  fault: it now knows where its records are, and says so when one is
  taken off while it is in force. Two more for the collector: the
  arguments of a call taken off the stack before the call, which every
  boot notices, and those of a MULTIPLE-VALUE-CALL, which only the boot
  with a collection at the safe points of compiled code does. From M14b:
  the same forms timed on the kernel of main and on this one, under hvf
  (the figures are in the entry of the milestone); the boot with the
  collector at every safe point emulated on the Mac, 61 s; what a world
  holds that main saved and that this one saved, 1449 KiB in 3159 and 879
  KiB in 1707; and a world that 0.0.19 saved, put on a disk beside the
  kernel of 0.0.20, which says that its objects are not laid out as they
  are here and makes the world from the files. And 69 mistakes
  planted, in four copies of the tree at once. The machine and the
  substrate, 51 ways, each tried by a boot: an instruction of the twenty
  that takes arguments it should leave to its function, forgets to look
  at the size of a sum, gives the wrong answer, leaves the values of the
  form before it or a word on the stack; the bit that says whether a name
  still means its function in C never looked at, never kept, taken for
  set in a world that was resumed, set for any function in C; a call of a
  compiled function with no safe point; the allocator, the interrupts and
  the collector's own count saying nothing of what they have for a
  thread; EVAL and LOAD that never reach the compiler, either of the two
  files not loaded a second time, a macro handed its subforms, a DEFMACRO
  that makes a function, the clause of a condition kept. The compiler, 18
  ways, each tried by the host tests and then by a boot: an instruction
  for any number of arguments, with one value where its function may give
  several, with the wrong count of what it takes off the stack; a macro
  that takes its own name apart, that has no block, that does not see the
  variables or the macros around it, that says DESTRUCTURING-BIND where
  it is the one that fails; the compiler not saying that it can evaluate.
  Twelve got through at first. Four of them were two holes in the new
  texts, which are closed. The texts that give `svref` another function
  called it with something that is no vector, which the instruction hands
  to the function whatever its bit says, so the bit was never what was
  tried: they call it with a vector now. And nothing looked at what an
  instruction leaves on the stack when it has called its function in the
  middle of a form. The other eight change nothing that can be seen and
  stay as they are: a stop, a thread that queues and a turn that waits,
  which are seen a tick later through the timer; a collection less in
  each text of the boot that collects at the safe points of compiled
  code; the look at an exit under way that a safe point still takes,
  which nothing comes to; an instruction that always calls its function,
  which is only slower; and two words of an exit that is over, the clause
  in compiled code and the place of a GO in the evaluator's, which hold a
  few conses until the next exit and no function. From M16a: four small
  programs timed on the machine and translated, under hvf (the figures
  are in the entry of the milestone); the code of `fib` for both
  processors read back by LLVM's disassembler, instruction by
  instruction; every instruction that the two files write held against
  LLVM's assembler, 86 of them, all the same; and how long the texts take
  translated where the machine is emulated, 3.3 s on x86-64 and 2.2 s on
  AArch64. And 113 mistakes planted, in four copies of the tree at once,
  twice over, the second time against the tests that the first time
  asked for. The translation, 72 ways, each tried by a boot: an
  instruction that takes the wrong variable, constant or closed-over
  value, leaves a word on the stack or takes one too many, jumps the
  other way or to the next place, forgets its safe point, forgets to look
  whether an exit is under way after a call, or to ask whether its name
  still means the function in C; an instruction for a function in C that
  takes arguments it should leave to the function, a list that is none, a
  sum that does not fit, a place past the end of a vector; a function
  that takes any number of arguments, does not look for room on either
  stack, leaves its variables as it found them, counts its bindings
  wrongly, never asks its records about an exit; the top of the stack not
  handed to the kernel or not taken back. The two processors' files, 18
  ways, by the host tests and two of them by a boot of x86-64: a register
  in the wrong half, a displacement or a jump that is a byte off, a
  condition turned round, a number written short. The kernel's part, 23
  ways, by a boot, and by two boots where a world has to come back: code
  that the processor is never told was written, or that is never freed;
  a record not kept from one instruction to the next, a place that a
  record names not gone to; arguments sorted over each other; a function
  that returns with its bindings left; no T; a function that is never
  entered by such code; the routine that calls, in both entry.S, not
  keeping the function, not looking whether a safe point has something,
  leaving the value where C left it; an image without its code. Twelve
  got through at first, and eight of them were holes, which are closed
  with a text each. Nothing counted what a form leaves on the stack, and
  a jump out of the middle of a form that dropped one word for six went
  unseen: the texts count the stack now, after every form that makes a
  record, takes values or is left from the middle (`%stack-depth`), which
  holds the machine to it as well. Nothing gave a vector a character for
  a place, which is a small number to code that does not ask. No
  function with a record was called by such code while its caller had a
  special variable bound, so a count of bindings that was half of what
  it should be undid the caller's and was not seen; nor one whose
  arguments C sorts out. Nothing called itself with as little in hand as
  a call can have, which is the one way to come to the end of the
  processor's own stack before the value stack's on AArch64. No call of
  a function came upon variables that held what an earlier call had left
  there, a list that was freed since: the collector follows such a word
  into memory that is no object, and a text now puts one there. And the
  answers were the same when the processor left every call, or every
  instruction, to C after all, which is correct and no quicker than the
  machine: the self-test now counts what is left to C while a function
  calls itself twenty thousand times and a loop adds, and on the stress
  boot that a loop without a call has a collection at each of its first
  fifty turns. The other four change nothing that can be seen: JUMP-IF-
  TRUE turned round, which no part of the compiler writes; the CAR of NIL
  left to the function, which is only slower; the stack cut back short
  when it is full, which every caller above puts right; and the
  processor's stack eight bytes off what the calling convention says on
  x86-64, which nothing in a kernel built without those instructions
  minds. From M16b: four small programs timed on the machine and on the
  processor, under hvf, with loads ten times as long as the clock's tick
  wants (the figures are in the entry of the milestone); the translator's
  two halves timed by themselves, on a function of 870 instructions and
  on one of 70, before and after CASE and before and after the assembler
  kept what it wrote, which is how it was known where the time went; the
  code of `fib` for AArch64 read back by LLVM's disassembler; 38 more
  rows of the two files' instructions held against LLVM's assembler; the
  stress boot timed line by line under hvf and emulated, for this
  version and for the one before it, built from the same sources in a
  copy. And 116 mistakes planted, in four copies of the tree at once,
  twice over. What is pending, 50 ways: pushed in the wrong order, not
  pushed where two ways through the code meet, before a call, a jump, a
  record or a closure; arguments in each other's registers; a variable
  fetched after it was set; a constant, a variable or a closed-over value
  off by one; a small integer written without its tag; a value dropped or
  kept one too many. A comparison written with its jump, 20 ways: the
  jump turned round, here or behind the function; the jump written twice;
  the name not asked whether it still means the function in C. The count
  of values, the sums, the way to the machine and what the assembler
  keeps, 30 ways. The world translated, and CASE, 15 ways. Twenty got
  through at first, and nine of them were holes in the texts, which three
  new texts close. No text read a variable, set it and read it again
  within one form, so a variable that was fetched after it was set went
  unseen. None compared with a number below zero that was written into
  the function. And no text gave another function to a name whose
  comparison is written with its jump: that way comes back with a value
  only then, since a comparison of what are no numbers is an error, and a
  jump that was turned round there, or left out, or a name that was not
  asked, changed nothing. The new text gives `<`, `null`, `eq` and `cons`
  other functions and calls a function that was compiled before, with
  numbers and with lists. (A fourth text asks how many values there are
  after a function that has an instruction of its own, wherever its value
  goes next; it closed nothing that was planted.) One more was a check that
  came too late: a start that translated only the translator was put
  right by the first `translate` of the self-test, which reaches every
  function, and passed; the count is taken right after TRANSLATE-ALL now.
  One was no mistake: the count of values was still written when the
  instruction that takes the value is one that something jumps to, which
  nobody reads either, and it is not written there any more. The other
  nine change nothing that can be seen: three pushes of what is
  pending where nothing ever is, before DISPATCH, SUPPLIED and under a
  NIP; the count of values not written before a DUP, after which the
  compiler always says how many there are; a function translated a second
  time and the second code thrown away; functions that nobody holds
  translated too; what the assembler wrote the first time not kept, which
  is only slower; and a function more in the world, which was the check
  of the harness itself. And the mistake that was not planted: every
  instruction taken for one that something jumps to, because
  `make-array` fills with 0 and 0 is true, left the code as long as it
  had been and every answer right, and was seen in the listing of `fib`.
  The host tests hold that code to a length now. From the disk of the
  user's own (0.0.22): tools/run.sh by hand
  with a file that is not there, with a `~` that the shell had left as it
  was written, and with `WORK=` empty; x86_64 and AArch64 emulated with
  GIC version 2 with such a disk, and AArch64 with a volume of 64 MiB that
  macOS made (hdiutil), each reading, writing and carrying a file across;
  a file typed into the Editor and saved while the variable was set, which
  was on the user's volume and not on the system's, with the file browser
  open there; a volume kept in a variable across a start from a saved
  world, which 0.0.21 looked a name up on; QEMU refusing a disk that macOS
  had open, and macOS opening one that QEMU had, which the manual warns
  of; and a work volume with a cluster of nobody's planted in its table,
  which the boot test's checker found. Seven mistakes planted, all
  noticed: the guard taken out of `the-volume`, and out of `names` alone
  (the host tests); no copy of the work disk for a boot, the copy made
  and not used, the work disk ahead of the boot disk on the bus, the disk
  not attached at all (the manual's two boots); and `make test` taking a
  work disk from the environment. From the disk that is open on the Mac
  (0.0.23): a copy of a `.dmg` of a gibibyte that macOS had made, with a
  file on it that 0.0.21 had written, which 0.0.22 listed, loaded, carried
  across and wrote beside; tools/run.sh by hand with a work disk that the
  Finder had open, which was ejected and the machine started, and the
  same with the boot disk; a work disk that a process on the Mac had its
  directory in, which stopped the script with what to do; and a disk that
  was opened under another name of its directory, /tmp for /private/tmp,
  which the first version missed because it held names against each
  other and not files. None of this is in `make test`: it needs a Mac and
  a disk in the Finder.

Shortcuts and loose ends, under the milestone that settles each one. A
session reads its own group before it starts. Since 2026-11-22 what a
session leaves to be done is an issue of the repository and is no longer
added here; what it measured, and what it checked by hand, still is. An
entry here becomes an issue when it comes up, and then says the issue's
number; the pull request that closes the issue takes the entry out.

M15a, an upgrade in place, what it left:

- UTM was not tried: a second VirtIO drive added for the upgrade and taken
  out after it, whether it has to come after the system's drive in UTM's
  list (the system finds its own volume by what the handoff wrote there,
  so it should not have to), and what UTM makes of a machine that starts
  itself again in the middle. A folder that UTM shares is still no way in.
- The handoff writes to the boot volume at every start, through the
  firmware's file system: `\clara\starts`, and `\clara\next` when a system
  is tried. A volume that the firmware cannot write to gets neither. Such
  a machine starts, never passes a world over, cannot be upgraded in
  place, and takes the first volume on the bus for its own. Nothing says
  so in the boot report.
- The old kernel stays in memory while the system that it started is
  tried: the firmware lists it as loaded, and the new kernel's allocator
  leaves those two mebibytes alone until the next start. And the old
  kernel's handoff is what starts the new one, so a kernel from before
  0.0.26 cannot be upgraded from at all: tools/run.sh puts a disk of that
  kind aside, under a name that it says, and starts from a new one.
- A system that was tried and failed keeps its directory, with a file
  `failed` in it, until an upgrade is asked for again or another system
  takes the old one's place. The disk has room for it, and nothing shows
  it but a listing of `/clara`.
- (Settled in M15b and M15c: what was defined comes across as text, the
  values of variables as far as they are text, the new world is saved in
  the place of the old system's, and the window manager is started in it
  when it was running. A saved world that does not come to its prompt a
  second time is replaced.)
- Sums are held when a system is taken from another disk, and not when a
  kernel is started: a file of the system's directory that went bad on the
  disk afterwards is read as it is.
- The upgrade takes any system that is not the one that runs, an older
  one as well, and says nothing about which is newer: `make run-*` after a
  `git checkout` of an older commit puts the older system on the disk.
- Both kernels are on the disk and both are replaced, the other
  processor's without ever having been started on this machine.
- `make test` builds its systems to upgrade to from the same sources under
  other names (build/system-other, build/system-broken), so what is tested
  is the mechanism and never a real difference between two versions. An
  upgrade from the release before to this tree would need that release
  built, which CI's one commit does not have.
- By hand, and in no test: tools/run.sh itself, which `make test` never
  runs without `DISK=`. A disk kept across a build and given the build as
  a second disk; the same build twice, which gives no second disk;
  `FRESH=1`; a disk from before 0.0.26, a copy of Julio's, put aside; a
  second machine on a disk that one is running from, which is refused
  with the reason where `lsof` is there to ask; and a work disk beside all
  of it, a copy of his, with his own file loaded from it.
- What was broken on purpose: 67 mistakes in lisp/fat.lisp,
  lisp/system.lisp, kernel/boot.c, kernel/lisp/image.c, kernel/sha512.c
  and the function that says what a start was, each run through the host
  tests or through the boots that upgrade. Five got through. Four became
  tests: a line of a manifest that is no file and reads like one; a count
  of free bytes that left the last cluster out; a directory that could
  not be entered in a full root, whose cluster has to be given back; and
  the count of starts, which a system on trial has to begin anew, seen
  only where a disk says "at once", so `make test` has a boot that goes
  that way (tools/at-once.txt). The fifth changes nothing: the length of
  a file is held against the manifest before its sum is, and no file has
  the right sum and the wrong length.
M15b, work kept as text, what it left:

- What takes a definition back is not written down, apart from the window
  manager's REMOVE-APPLICATION and REMOVE-COMMAND with a name that is
  written out (since 0.0.28): after DELETE-PACKAGE, or a SETF that takes
  a function's place, the form that defined the thing is still in the
  file, and a world that is made of the text has it again.
- What is written down is decided by a form's first word (DESIGN.md), so
  a good deal of what changes a world is not: a form inside another, a
  PROGN or a LET; a SETQ, and a SETF of a function or of a property; what
  was done to a package after its DEFPACKAGE, by EXPORT, IMPORT or
  USE-PACKAGE, so that a package which was put together by hand comes
  back as its DEFPACKAGE made it; what Ctrl-E evaluated in the editor,
  which is in the editor's file; and the forms of a file that was loaded,
  of which the LOAD is written down and nothing else.
- What is not a definition is not written down: in a world that is made
  of the text alone, a variable that was changed after its DEFVAR has the
  value that the form gives it, and a form that got its value by doing
  something does it again, or fails: a DEFVAR that opened a window is
  passed over in a world without a window manager. Across an upgrade the
  values come along and the window manager is started (M15c).
- The file keeps a definition where its name was first defined. A later
  version of it that leans on something which was defined in between, a
  macro for one, is loaded before that, compiled as a call of a function,
  and fails when it is called. The order of a session is not always an
  order that loads, and nothing here sorts it: the user moves the form in
  the file.
- (Settled in M15c: a world that came back as an image loads what the
  two files have that it has not.)
- A LOAD is written down as it was typed, and a name that does not say
  which volume it is on is looked up, in a new world, on the volume that
  the machine started from. A file that was loaded from a disk of the
  user's own, with `clara.fat:*volume*` set, is not found there, which the
  report says. Since 0.0.61 a name can say its volume, `(load
  "2:/mine.lisp")`, and that is found wherever the variable points, in
  every thread, so the editor and the file browser need no SETQ any more
  to reach a second disk. The volume has no name of its own yet: which
  disk is the user's is "the second" still, by its number, and a machine
  with more disks needs a mark on the volume (issue #187).
- The file is read and written whole for every form that is written down,
  and read a form at a time to find the one to replace. That is nothing
  for the hundreds of forms of a session and grows with the file; nothing
  makes it shorter but the user.
- A text that takes the kernel down, a fault and not an error, costs two
  starts, and the third has nothing of `/home` and says so. The file is
  not marked: once a start has come to its prompt the count begins anew,
  and the next world that is made from the files loads the text again.
  It is for the user to put the file right at that third start, or to
  save the world there.
- A file is given a minute (`clara.system:*patience*`), by the clock,
  whatever the machine: where a machine is emulated, an honest file that
  loads a great deal may be cut short. The variable is the world's, so a
  form of `init.lisp` can give `defined.lisp` longer, and nothing can
  give `init.lisp` longer but a world that was saved with another value.
- The two files are refused as the argument of a LOAD that stands at the
  top of either. A file that one of them loads, and that loads one of
  them, goes round until the stack is full or the minute is over.
- UTM was not tried: that `/home` is made and written on the drive that
  UTM made of the image. A second drive for the user's files was not
  tried there either (0.0.22): whether UTM keeps it apart from the
  system's drive when that is imported again. UTM turns an imported drive
  into a qcow2 file of its own, which the host does not open, so carrying
  files in and out by the host is QEMU's way only.
- A form of the text that fills the stack is passed over on ClaraOS, which
  the upgrade boot sees. Under SBCL a full stack in a thread ends the
  whole run, so the host tests have no such form.
- What was broken on purpose: 64 mistakes in lisp/system.lisp,
  lisp/listener.lisp, lisp/fat.lisp and lisp/boot.lisp, each run through
  the host tests, and through the upgrade boot or the manual's where only
  a kernel can tell. Seven got through. Five became tests: the package
  that a listener says a form was read in, which the test could not tell
  from the package afterwards; a variable and a function of one name,
  which are two entries of the file; a LOAD whose name is worked out, on
  the host and at a kernel; and a volume of an earlier start, which the
  file system has to forget and has to refuse as the place for a world.
  Two change nothing: the name that a form defines is printed in the
  form's own package, and any one package would do as long as it is the
  same for both forms; and a text that names a package which is not there
  is marked as not read to its end, where the name alone has the same
  effect.

M15c, a world made again, what it left:

- What counts as the user's is COMMON-LISP-USER and the packages that
  were made after the world was, apart from the ones called CLARA. So a
  function that the user added to a package of the system's is in no
  account, and a package of the user's that is called CLARA-something is
  taken for the system's.
- What comes across as a value: numbers, characters, strings, symbols and
  lists of those, up to 20000 parts and 64000 characters of text. Not a
  vector that is no string; not a structure, until the reader takes back
  the `#S(...)` that the printer writes; not a list that leads back into
  itself. Two variables that held one list hold two after the upgrade.
  The variables of the system's own packages are not carried at all: a
  setting like `clara.native:*translate*` or `clara.system:*patience*` is
  as the new system makes it, unless `init.lisp` sets it.
- The values are given back after the whole text is loaded. A form of the
  text that works something out from a variable sees the value that the
  variable's form gave it, and not the one that was carried.
- The account is written by the shutdown that starts the trial. A machine
  that is reset from outside after `(clara.system:upgrade :start-again
  nil)` leaves none, and neither does a system from before 0.0.28: the
  new system says that it has no account, and the world is the text's.
- The new system takes the old one's place before it loads the text
  (`commit`). A text that takes the new kernel down does not send the
  machine back to the old system: the count of starts is what catches
  it, and the third start has no text.
- A start in a saved world compares forms as text. A form that was only
  written differently counts as new and is evaluated again; a form that
  was taken out of a file stays defined in the world; and of `init.lisp`
  only what is new is evaluated, so that file is no script that runs at
  every start.
- A world that was made without the text, after two starts that went
  wrong, follows no text until `(clara.system:load-home)` is typed in it,
  and no later start says so again.
- The note of a saved world that was passed over is the length of its
  file and where it begins on the disk. Two worlds saved one after the
  other could have both numbers in common; nothing reads the file to
  tell them apart. And when the world that takes the place of one that
  does not start fails in the same way once it is saved, the two go
  round: every other start comes to its prompt.
- A world is saved without being asked after an upgrade and when a saved
  one failed twice, and at no other start. A machine whose world was
  never saved has no image, and makes its world at every start, as it
  did.
- What is said is kept in the world, the last four hundred lines of it,
  and `(clara.system:report)` writes all of them out at once.
- UTM was not tried.
- The stress boot writes nothing down: tools/stress.txt begins by telling
  the listener not to. With a collection at every safe point, writing one
  form into `/home/defined.lisp` took twenty seconds on the Mac's emulator
  and about a minute on CI, where the boot went from 249 s to 423 s of its
  600 with M15b. So the writing down is not tried under the collector's
  slow test, and what it costs grows with the file: every form reads the
  whole of it.
- By hand, and in no test: tools/run.sh from the seat, with a copy of
  Julio's work disk beside the machine's. A new disk, a function and a
  variable defined, the variable changed, a file written to `/home`, the
  window manager started, a shutdown; then another build, which the
  machine took as it started, and the new world had the function, the
  value, the file's form and the window manager; then the plug pulled
  after one more definition, and the start after it loaded that one from
  the text into the world that the upgrade had saved.
- What was broken on purpose: 105 mistakes in lisp/system.lisp,
  kernel/lisp/builtin.c and lisp/boot.lisp, each run through the host
  tests, and through the boot that upgrades, the one that fails, the
  manual's or a first boot where only a kernel can tell. Thirteen got
  through. Ten became tests: packages of the system's own in the account,
  two ways; an account written where names are looked up and not where
  the machine started; a value that does not read back as it was; a name
  that was a function there and is a variable here; a saved world told
  from another by its length alone, and by its place alone; a form that
  the world has in another package; and a world that is made keeping the
  report, and the knowledge of the text, of the one before it. One was a
  restriction that restricted nothing, a name that had to be written out
  before a removal was held against the file, and is gone. Two change
  nothing: a form that names a package is never among the forms that a
  world is said to have, so it is evaluated whether it is looked for
  there or not; and a world that does not note what it took out of the
  file finds at its next start that the file has nothing new.
- Once, the host tests ended with SBCL's "unhandled condition in
  --disable-debugger mode, quitting" and no line of their own, right
  after a test was edited, and passed when they were run again as they
  were, and in the two hundred runs after that, eighty of them one after
  the other for no other reason. What it was is not known. (It is since
  2026-11-21, when CI showed it again and with where it came from: under
  SBCL, `clara:destroy-thread` looked whether the thread was running and
  then told it to stop, and a thread that ended between the two had SBCL
  signal that there was nobody to tell. lisp/host/clara.lisp takes that
  for what it is now, a thread that needed no telling, and the same for
  `clara:interrupt-thread`. ClaraOS's own threads were never in it.)

M15d, upgrades over the network, what it left:

- ClaraOS was not published when this slice ended, and no machine took a
  release without being given an address and a key by hand. It is since
  0.0.31 ("ClaraOS, published", under the infrastructure that is done),
  with what Julio said to each of the three things that stood in the way
  (2026-11-20). Where: not at a place that answers plain HTTP, which is
  what this slice had asked for, with "Enforce HTTPS" switched off for
  the website ("we don't do that here"), but at
  `https://claraos.org/releases/`, the directory `releases` of what the
  site's workflow publishes, which M15f lets a machine fetch from. The
  key: he made one (`python3 tools/release.py key <file>`), its public
  half is in lisp/system.lisp, and the secret half is his and the
  publishing's. It says whose releases a machine takes over the network
  and nothing else: a system from a disk is held against its manifest
  and against no key, and somebody who publishes a ClaraOS of their own
  gives the variable the public half of their own key. And publishing:
  the website's workflow builds, signs and lays out a release for every
  change that is merged. What that left has a group of its own, below.
- No TLS was this slice's, and is M15f's. The entry had left two ways
  open, HTTPS in ClaraOS or a file that is trusted and a road that is
  not, and this slice took the second: what it built fetches by plain
  HTTP. That stays, for a web server on one's own computer; a release is
  no longer fetched that way.
- The network was the client's half of each protocol, and of that the
  part that fetching needs: no ICMP, an address that was asked for once
  and kept whatever the server said about how long it lasts, one name
  server and no TCP for an answer that is too long, a TCP that sent one
  piece and waited, every second without growing slower, and counted its
  bytes from a number that the clock gives away. All of that is M17a's.
  What is still not there has its group below, under M17a: one card, the
  first; no pieces of packets, in either direction; no window above 64
  KiB, no selective acknowledgement and no time stamps. This side never
  listens, which is M17b, and there is no IPv6, which is M17c. Pieces
  that come early are kept, sixty-four of them at most.
- HTTP: one file to a connection, which is closed after it. An answer
  that is sent in chunks is put together. Nothing is compressed, since
  nothing says that it may be. An address is followed three times when a
  server says that the file is somewhere else.
- The machine does not know the time. A release cannot be too old, and a
  key cannot have ended.
- `latest` is believed as far as its name goes (DESIGN.md), so somebody
  on the way can keep a machine from learning of a newer release, and
  can offer it any release that was once published and is newer than the
  one that runs.
- A fetch says nothing while it runs, and a release is a few megabytes: on
  a slow line the prompt stands still, and comes back with an error when
  nothing has arrived for ten seconds (`clara.net:*patience*`).
- Not tried: a web server on the Internet. Everything was fetched from
  this computer, through QEMU's network, and from a network that the
  tests make up. And UTM: its machine has a virtio network card on a
  network that it shares with the host, which should be this one.
- By hand, and in no test: tools/run.sh from the seat, with a web server
  on the Mac (`python3 -m http.server`) handing out the release that
  `make test` had laid out in build/releases: the machine asked for its
  address, fetched, was given the key, took the release, started again
  and came up as the other system. And `NET=`, which has to say `-nic
  none` to QEMU: left to itself, QEMU gives the AArch64 machine a card of
  its own.
- The thread that takes what arrives must never ask the network anything.
  It did: to answer a piece of a connection that it does not have, it
  asked who has the sender's address, and the answer to that was its own
  to take, so it stood still for ten seconds for every such piece. An
  answer now goes to the card that the packet came from. A test found
  it, and not a planted mistake.
- What was broken on purpose: 129 mistakes in lisp/net.lisp,
  lisp/system.lisp, kernel/ed25519.c, kernel/sha512.c and
  kernel/lisp/unsafe.c, each run through the host tests, a first boot, or
  the boot that fetches. One could not be built. Seventeen got through.
  Thirteen became tests: a frame whose padding is not cleared, and one
  that does not say whose it is; a question for an address that goes to
  one card and not to all; a card of an earlier start that still sends;
  a page that is written again while the card still has it; an answer to
  the beginning of a connection that is none; a machine on the same
  network that is reached by the way out; the end of a file that is not
  counted; the memory of a connection that grows and forgets what had
  come early; the end of an answer's head that falls between two pieces;
  a frame that the thread cannot answer, which must not end the thread;
  a disk that no longer goes before the network; and, in the kernel's
  own tests, a sum taken of pieces that end in the middle of a block. One
  was a line that did nothing, clearing twelve bytes that nothing ever
  writes, and is gone. Three change nothing that can be seen: whoever
  waits for something looks every twentieth of a second whether or not
  it is told that something arrived, so not telling costs time only; a
  signature whose number is exactly the order of the base point, which
  the check takes for too large, cannot be made to pass the rest of the
  check either; and a check that held only thirty-one of the thirty-two
  bytes of a signature's point against what it worked out would still
  refuse every signature that a test can make, since the point goes
  into the sum that the rest is worked out from.
- What the five milestones cost CI, on the first green run of each: the
  whole job 7m54s, 10m33s, 14m10s, 14m40s and 15m28s, of a limit that went
  from 15 minutes to 25. The boot that fetches takes 47 s there. The
  stress boot took 202 s, 249 s, 423 s, 371 s and 382 s of its 600: it
  grows with the world, since every form that its session types is
  compiled with a collection at every safe point, and a collection goes
  through a heap that now has the network and twice the system in it.
  The 423 s were the writing down, which that session no longer does. It
  is the boot to watch when more goes into the world. Twice that day a
  run stood in its first step, installing packages on the runner at 46
  kB/s, until the limit ended it: started again, each passed.
- The made-up network of the host tests answered every repeated
  acknowledgement by sending a whole window again, which made thirty
  thousand pieces of one lost piece in a second and looked like a fault
  of the machine's. A web server sends the one piece again, once, and so
  does it now.

M15e, shutting down, what it left:

- UTM was not tried. Its Request power down sends QEMU the same
  `system_powerdown` that the tests send, to the same kind of machine, and
  a ClaraOS that turns itself off should end the virtual machine there as
  it ends QEMU; that it does, and what UTM makes of a machine that starts
  itself again, is for somebody at a UTM window to see.
- The DSDT is searched and not read (kernel/acpi.c). "Off" is the first
  number after the name `_S5_`, and the power button of a machine without
  a PC's fixed hardware is in the first region of memory after the string
  `ACPI0013`. QEMU writes both that way, on both machines and with either
  version of the interrupt controller. A firmware that writes them another
  way is said to have no way of being turned off, or no button. The type
  of S5 is 0 on QEMU, so that the kernel shifts it to the right bits of
  the control register is not something a boot can notice.
- The button is asked for four times a second, by a thread. Its interrupt
  comes by a line on both machines, and no line is wired here (Devices, in
  DESIGN.md).
- Ctrl-D at the first prompt halts the machine as it always did, with
  nothing saved, and a machine that has halted is deaf to its power
  button: the host has to stop it. The tests end their sessions that way
  and look at the screen afterwards, which a machine that turned itself
  off does not have.
- What is asked before a shutdown is the windows, and of those only the
  ones that were given a function for it (`:unfinished`), which the editor
  is. A thread that computes, a program without a window, and a file that
  is open for writing and not closed yet are not asked and go with the
  machine: such a file is not written.
- A world is saved at every shutdown, as it is. One that was broken at the
  prompt is saved broken, and starts like that: `:save nil` is for the one
  who knows. One that does not come to its prompt is passed over (M15a),
  and replaced the second time (M15c).
- (Settled in M15b: a world is saved on the volume that the machine was
  started from, wherever `clara.fat:*volume*` points, so a shutdown with
  the variable set to a second disk no longer stops at SAVE-IMAGE.)
- tools/run.sh no longer starts QEMU with `-no-reboot`, under which a
  machine that started itself again ended QEMU instead. A kernel that
  resets the machine by a fault it cannot report, three faults in a row on
  x86_64, now starts again and again where it used to end QEMU.
- By hand, and in no test: `(clara.unsafe:power-off)` and
  `(clara.unsafe:reset)` straight from a prompt, on the three machines;
  the button pressed with nobody listening, which the kernel has to forget;
  and a session that pressed it twice. What a machine says when the
  substrate cannot turn it off is seen under SBCL only, where no machine
  can: every machine that the tests boot has a way.
- What was broken on purpose, to see that something notices: 66 mistakes
  in lisp/disk.lisp, lisp/windows.lisp, lisp/editor.lisp, lisp/system.lisp,
  kernel/acpi.c, the two power.c and the three functions in C, each run
  through the host tests or through the two boots of tools/power.txt. Four
  got through. Two became tests: a command taken out of the launcher's
  list that is not its first, and a second request to shut down while the
  first is saving the world. One draws nothing that differs, the line
  across a list without applications, which lies on the list's own edge.
  And one cannot be seen on these machines: the search for a device's
  registers in the DSDT stops at the next device's name, and QEMU's
  generic event device has its registers before any other is named.

M15f, HTTPS, what it left:

- UTM was not tried, as with the five before it. A machine there needs
  the device that makes numbers, which the manual says how to add when
  the report says that there is none; whether UTM gives a machine one by
  itself was not looked at.
- One of each, and no more: TLS 1.3; X25519 for the exchange of keys;
  AES-128 in Galois/Counter Mode with SHA-256. A server that speaks only
  an older TLS is refused in those words. One that wants another exchange
  of keys asks to begin again, which is refused too, and not answered
  with another: the curve P-256 is the one that every server has to have,
  and its arithmetic is there, for signatures, but with a number that is
  a secret it would have to take the same time whatever the number is,
  which it does not. The cipher of ChaCha20 and Poly1305 is not there
  either, nor AES-256.
- AES is written with its table of 256 bytes, so how long it takes
  depends a little on the key (DESIGN.md says why that is let be). The
  cipher that does not have that is the one in the point before.
- A certificate that was taken back by whoever signed it is still taken:
  nothing asks (no OCSP, no lists). Certificates are known that are
  signed with RSA's older padding or on the two curves, over SHA-256,
  SHA-384 or SHA-512, and that have keys of RSA's, from 2048 bits to
  4096, or on the two curves. Anything else is "signed in a way that is
  not known here": RSA's newer padding in a certificate, Ed25519, the
  curve of 521 bits, which one certificate of the list has its key on,
  and SHA-1, which three of the list's certificates are signed with, each
  by itself, where nothing checks it. What a
  certificate says that has to be understood is understood for four
  things (whether it may sign, what its key is for, its names, what it
  may be shown for); a certificate with anything else of that kind is not
  taken, limits on the names that a signer may sign for among them.
- The list of whom the system trusts is Mozilla's of 2026-11-05, 118
  certificates, the file that curl publishes (SHA-256 427c0642...7285).
  It is renewed by hand: `curl -o lisp/roots.pem
  https://curl.se/ca/cacert.pem`, and a look at what changed. A system
  has the list that it was built with until it is upgraded. Nothing
  takes a certificate out of the list short of editing the file, and
  what `clara.tls:trust` added is forgotten by a world that is made
  again: a line in `/home/init.lisp` is where it belongs.
- The clock is asked once, as the machine starts, and counted on from
  there with the kernel's ticks. Nothing sets it, nothing asks the
  network what time it is, and it has no zone: it is Greenwich's when the
  firmware's is, which QEMU's is. A file that the system writes is still
  dated 1980.
- The numbers that nobody can guess come from virtio's device and from
  nowhere else: not from the processor's own instruction for them, where
  it has one, and not from a pool that is kept. The numbers that TCP and
  DNS tell their exchanges apart by are still the ones of M15d, made by a
  rule from the time and a count.
- Every file is a connection of its own, greeted from the beginning:
  some thirty greetings for a system. Nothing comes back to a connection
  of before (the tickets for that are passed over), and nothing asks for
  two files over one. Where the machine is virtualized, a greeting and
  300,000 bytes after it take less than two hundredths of a second.
- A machine that is asked who it is says that it has no certificate, and
  what the server makes of that is the server's.
- A file whose length is not said has to be ended with the word that the
  connection is over. Python's web server does not say it unless it is
  told to, which tools/serve.py does; a web server that drops such a
  connection is refused, where a browser would take the file.
- The Internet was tried by hand, and no test goes there:
  https://claraos.org/ and a picture from it, the same from an address
  that begins with http://, which the website sends on, a file of the
  repository from github.com, which sends on to
  raw.githubusercontent.com, and that address itself. Those are
  certificates of two authorities, with keys of both kinds. The machine
  says "ClaraOS" and its version to every web server that it asks
  (User-Agent), which is why nothing else was asked.
- Found on the way, in M15d's code: the memory of a connection is moved
  to where there is more room by the thread that takes what arrives,
  while the thread that fetches reads it, or has just handed it to its
  caller. A connection has a lock for its memory now, and takes nothing
  more once the file is somebody's (`frozen`). Nothing had shown it. With
  TLS it shows: a long file over a closed connection fails under SBCL,
  whose threads really run at once, when the lock is taken out again.
- Found on the way, in M15a's tests: tools/trial.txt listed `/clara` with
  the system's own directory before the one named "broken", which is how
  the two sort for a system whose eight digits begin with 0 to b, and
  not for one whose digits begin with c to f. One build in four failed
  that boot. No commit on the way had been one of them; 0.0.30's first
  build was. One verdict of M15a's planted mistakes had rested on it
  (`:starts` always 0, in a copy of the tree whose digits began with c):
  planted again, with the session put right, it is noticed for what it
  is.
- The disk of the kind FAT12 that one machine of `make test` starts from
  was twelve megabytes, with clusters of four kilobytes, and the world is
  saved on it twice over for a moment. With this slice the world and the
  system no longer fitted: it is twenty-four megabytes now, with clusters
  of eight, which is as far as that kind goes with such clusters.
- Mistakes planted on purpose: 238, of which 66 in the arithmetic in C,
  held against the self-tests that a boot runs, 16 in what Lisp calls of
  it, in the clock and in what is started, held against a boot with its
  session, and 156 in the Lisp, held against the host tests. 29 got
  through at first. 22 of them became examples and tests: a
  multiplication that needs its topmost piece, which next to no numbers
  do and numbers just below a power of two do; a modulus with a zero
  before it; a signature whose second number is the order too much, and
  a key whose x is above the order, both made up for the purpose and
  both taken by OpenSSL where they are signatures; the session's sum
  with a key, whose key and bytes were of one length; a piece of a
  certificate that says it is longer than what it is in, a length
  without end, a date that is not Greenwich's and one of the last
  century, an authority that says outright that it is none; signatures
  of RSA's with one thing wrong in the block that they are made of, the
  word for the sum, a zero before the signature, dirt among the zeroes
  and the bit above the block; a greeting that goes on for longer than
  is kept, a word of an older TLS that is none, a half of the exchange
  of keys that makes nothing, a question about who the machine is that
  is asked wrongly, the beginning of a message in the record of the
  first one, the older way of signing with RSA where only the newer is
  allowed; a request that is longer than one piece of a connection; and
  an answer that ends in words while the connection under it stays
  open. Seven change nothing that can be seen: a whole block of SHA-256
  that waits is summed with what comes next, or at the end; a key that
  is no point of its curve gives sums that no signature fits, and no
  numbers can be made that tell; a sum above the order comes to the same
  in the multiplication; a signature with a zero in it, and one that
  comes to no point at all, are each refused by the check for the other;
  a number below another that is taken from an uneven stretch of
  numbers is wrong by one part in millions of millions; and a piece that
  arrives after the file was handed on arrives in an instant that no
  test can make.
- What it cost CI, on the first green run: 12m16s for the job, of its 25
  minutes; the boot that fetches 38 s, where M15d's had taken 47; the
  first boots of the three machines 43, 38 and 37 s; and the stress boot
  231 s of its 600, where M15d's had taken 382. That run's machine was
  plainly a faster one than the ones before it, so the two are not to be
  held against each other, and what the new files cost a boot there is
  not known from it. On the Mac the emulated first boot went from 31 s
  to 36.
- One more fault was mine and lasted an hour: what is said over a
  connection gave up with words of its own when the connection was no
  longer open, which it is not when the answer has already come and was
  too long. The host tests failed for it one time in two with six of
  them running at once, and never alone. They are run eight at once
  after a change to lisp/net.lisp now, three times.

ClaraOS, published, what it left:

- The workflow has not run. The environment `github-pages` takes
  deployments from main only, and its secret is read by nothing else, so
  the first run is the one that the merge of the pull request starts.
  What was tried instead, on the Mac: the script of the signing step,
  taken out of the workflow file as it is written there and run by bash
  with a key that was made for the purpose. With no secret it stops and
  says so; with a key that is not the system's, `make release` refuses,
  and nothing is in `_site/releases`; with a key whose public half
  `make release` was told to go by, the release is laid out and holds.
  The file with the key is gone afterwards each time. The build is CI's
  own, with the same packages, and `make release` runs in CI with every
  `make test` (`make release-test`). Not tried, since they cannot be before the
  merge: that the secret holds the key whose public half is in the
  source (if not, the step fails and the site stays as it was); the
  upload and the deployment with a directory `releases` in them; and how
  Pages hands out files that end in `.EFI`, `.pem` and `.sig`, or in
  nothing. The first thing to do after the merge: `(clara.system:newest)`
  on a machine, which has to name the system of main.
- No machine has taken a release from there. The first that can is one
  that runs an older system than the published one, so the next version
  is the first real upgrade over the Internet. Until then what is known
  is the two halves: a machine that takes a release by HTTPS from a web
  server on this computer (`make test`), and one that fetches pages and
  a picture from claraos.org (M15f, by hand).
- Only the newest release is there. A deployment puts the whole site in
  the place of the one before, and the release of the one before goes
  with it. Pages lets a file be kept for ten minutes by whoever fetched
  it on the way, so for that long after a deployment `latest` may name
  the release before, whose files are gone, or a file may be the one of
  the build before: the machine says that a file is not there, or is not
  what the manifest says, takes nothing, and has to be asked again
  later.
- What is published is main, as soon as it is merged, without waiting
  for the run of CI on main: the check that a pull request must pass is
  what stands before it, and behind it the trial that every machine
  gives a new system, which keeps the old one until the new one has come
  to its prompt. The kernels that are published are built by the
  website's job, and are not the files that CI booted: the same sources,
  and the same compiler as long as both jobs install the same packages.
  A release that waits for a green run on main, or is made of the very
  files that were booted, would be one workflow started by the other,
  and the site would wait a quarter of an hour for it. Julio was told of
  the two ways (2026-11-20, in the pull request and in the report); it
  is published at the merge until he says otherwise.
- A system's name says which sources it is, and not who built it: the
  system that the Mac builds from a commit and the one that is published
  from it have one name and kernels that differ. A machine that runs the
  one is told that it has the newest. And a deployment for a change to
  the site alone builds the same system again, with whatever compiler
  the runner has by then.
- One key, with no end and no successor. A machine takes what is signed
  with the key that its system has, so a new key reaches the machines by
  a release that is signed with the old one, which is only possible
  while the old one is there. Nothing says what happens when it is lost,
  or read by somebody else: every machine would have to be given the new
  half by hand, `(setq clara.system:*release-key* ...)`, or a system from
  a disk.
- `https://claraos.org/releases/` shows a browser nothing, a page that is
  not there: the directory has files and no page, and the manual names
  the address without linking to it.
- No test asks the place. The host tests look at what the two variables
  are, set both to NIL, and say where they look each time. A session
  that tells a machine to upgrade when no other disk has a system for it
  sets `clara.system:*releases*` first (tools/upgrade.txt,
  tools/at-once.txt), or has given the machine a name server that knows
  no name outside this computer (tools/network.txt, which so shows that
  the place is asked for: "there is no machine of the name
  claraos.org"). Nothing but that rule stops a new session from asking
  the real place: QEMU's network reaches the Internet.
- Found on the way, in M15a's Makefile, and mended: a build whose sources
  had gone back to what they were at an earlier build did not start. A
  Lisp file is changed, the system is built, the change is taken out
  again, and the system is built once more: its name is the earlier one
  again, the object with that name in it is still there, and older than
  the kernels of the build in between, so make did not link them again.
  They kept the other name, looked for their files in a directory that
  was gone, and the machine stopped with "boot.lisp did not load". Now
  the name is in a file, build/system.name, which is written when the
  name changes, and the object is made again when that file is newer;
  and the build stops when a kernel does not name the system whose
  directory it is copied into. Tried by hand in a copy of the tree: from
  that state, with nothing changed, with a Lisp file changed, and with
  the change taken out and the file as old as before. No test does it,
  since a test would have to change a source. make still goes by the
  second: a file that is put back in the second in which a build ended
  is not seen, which a script does and a person does not.
- By hand, and in no test, from a machine under tools/boottest.sh with a
  session of its own: a file of this repository of 568,718 bytes, more
  than either kernel, by HTTPS from raw.githubusercontent.com, held
  against its SHA-512; and `(clara.system:newest)` and
  `(clara.system:upgrade)` at the real place, which answered 404 for
  `/releases/latest`, as it must before anything is published.
- What was broken on purpose: 23 mistakes. Fifteen in lisp/system.lisp,
  in the order of what an upgrade over the network looks at, in what it
  says and when, and in the place and the key themselves: the host tests
  noticed thirteen, and the boot that fetches the other two, another
  address and a key with one digit changed, which is why its session
  names both in full. Eight in tools/release.py, the Makefile and the
  line that the Makefile reads the key from: `make release-test` noticed
  six. Two change nothing by themselves. Without the line that holds the
  release against the key once more, everything is laid out as before;
  that line speaks when the tool signs wrongly, which a planted wrong
  signature showed. And the count of the key's digits is only a clearer
  word for what the tool refuses anyway. The workflow file itself is
  held against nothing: a step that is left out of it is not noticed
  before a merge.
- What it cost CI, on its first green run: 17m09s for the job, the boot
  that fetches 54 s, and the stress boot 431 s of the 600 that it had.
  Publishing added nothing to that boot: the counts of its collections
  are within a hundredth of those of the run before, which was a commit
  of words alone and took 327 s, 14m39s for the job; and the first green
  run of M15f, earlier that evening, took 231 s, on a machine that was
  plainly a faster one. So the same work takes between 231 s and 431 s
  there, by the machine that a run is given, and what M15f's files cost
  that boot is now known: on a machine like the ones before it, 431 s
  where M15d's took 382. A machine a third slower than this run's would
  have run into the limit with nothing wrong. The stress boot has 900 s
  now, and the job 30 minutes where it had 25. That buys time and
  nothing else: the session is still the thing to make cheaper before
  more goes into the world.
- UTM: not tried, as before.

M17a, the rest of a network, what it left:

- Still not there. One card, the first that the machine has. No pieces
  of packets: one of IPv4's that was taken apart on the way is dropped,
  and the machine's own packets say of themselves that they are not to
  be taken apart. Of what ICMP can say, the machine hears that a
  packet did not arrive and that one was too long, and answers a ping;
  that a packet went round until its time was over, and that there is a
  better way than the one it took, it passes over. It does not answer a
  ping that was sent to everybody.
- A connection that is open is not ended by the word that the other
  side cannot be reached: that is believed of one that is beginning,
  whose number the word has to have, and anything later ends in the
  other side's silence, after as long as patience is.
- How fast a connection sends is found out roughly: ten pieces at first,
  one more for every word that more has arrived, half after a piece was
  lost, one after a silence, and never more than 64 KiB on their way.
  There is no stretch in which it grows slowly (RFC 5681 has one), the
  time that it waits for a word is a second that doubles, and is not
  measured (RFC 6298), small pieces are not kept back until there are
  more, and nothing is sent over a connection that is quiet to see
  whether the other side is still there.
- The server that gave the address is the only one that is asked whether
  the machine may keep it. When that server is gone the address is lost
  when its time is over, and the machine asks for one anew the next time
  that something wants the network; a connection that was open then
  goes on speaking from an address that is no longer its own, until
  the other side's silence ends it.
- A name is known by the first address that an answer has for it. A
  question says nothing of how long an answer this machine takes (EDNS),
  so an answer by UDP is 512 bytes at most, and anything longer is asked
  for again by TCP.
- What a real kernel was not seen to do, because QEMU's network does not
  bring it about: hearing by UDP that a port takes no questions (QEMU
  says nothing when the port of the host is closed, and the machine
  waits as long as patience is), hearing that a packet was too long, and
  asking whether it may keep its address, which QEMU gives for a day.
  Those three are tested against the network that the host tests make
  up, and against nothing else.

M17b, a machine that listens, what it left:

- Nothing keeps a connection closed that the machine takes: TLS here is
  the half that asks. So there is no web server in the system, since one
  would hand out its pages in the open, which is not how ClaraOS
  publishes anything (Julio, 2026-11-20, on plain HTTP: "we don't do that
  here"). A server's half of TLS 1.3 would need a certificate and a key
  of the machine's own, signatures made and not only checked, which the
  arithmetic in C does not do, and somewhere to keep the key. Whether
  that is wanted is Julio's to say; nothing of it is begun.
- A stream over a connection is lines of text, because that is what a
  stream is in this language: a function that writes a string and one
  that reads a line. So there are no bytes that are no text, a line is
  UTF-8 or an error, and one of more than 64 KiB is an error. Reading
  waits as long as `clara.net:*patience*` is and then fails; a function
  cannot wait for a line and for something else at once.
- What is written goes out as it is written: `write-line` is two
  segments, the text and the end of the line. Nothing gathers small
  pieces (Nagle's rule), which costs packets and no time.
- `close` ends a connection both ways: this side cannot say that it is
  done and go on listening.
- A port takes connections at every address that the machine has; there
  is no taking them from the machine itself only.
- UDP is not there for a program: the machine takes its packets for DHCP
  and for names, and nothing lets a function listen at a port of UDP's.
- A machine that begins connections and does not go on with them keeps
  a port busy: each such beginning holds one of the port's places, eight
  unless SERVE was told otherwise, for as long as patience is, and
  others are told meanwhile that there is no connection for them.
- `stop-serving` stops the threads that have connections, wherever each
  is: a function that was writing a file is stopped in the middle of it.
- The ports come back with a world that was saved, and the machine asks
  for its address as it starts for that, in a thread, so the line that
  says which address it has comes when it comes, between the lines of the
  boot report or after the prompt. A world that is made again, after an
  upgrade, takes no connections until a file of `/home` says so.
- Seen at a real kernel: a connection from outside, through the port that
  QEMU hands on, answered, and 300000 bytes sent to it (tools/network.txt,
  where the test's web server does the knocking, `/knock/`), on AArch64;
  and the machine speaking to itself, on all three machines
  (tools/session.txt). Not seen there: several connections at once, a
  port that is full, another side that goes quiet, a saved world that
  takes connections again; those are the host tests'. And UTM, where the
  machine is on a network that it shares with the Mac and should be
  reached at its address: untried.

M17c, IPv6, what it left:

- The machine does not ask whether somebody else on the network has the
  address that it makes for itself (RFC 4862 has it ask, and wait a
  second for an answer): two machines whose cards have the same address
  would both go on.
- The second half of its addresses is its card's address, the same on
  every network that the machine is ever on, which tells whoever sees
  both that it is the same machine. Addresses that do not give that away
  (RFC 8981, RFC 7217) are not made.
- It learns what a network is from the routers' own word and from
  nothing else. A network whose router says "ask a DHCP server for your
  address", or for who knows names, gives the machine neither: there is
  no DHCP for IPv6 here.
- One router, the first that said it is a way out, and no word about a
  better one is heard. What a neighbour said of its card is believed
  until the machine is started again: nobody is asked whether it is
  still so, and nothing is forgotten.
- Packets in pieces are dropped, as over IPv4, and none are made. What
  stands between the head of a packet and what it carries is passed
  over when it says how long it is, and the machine puts nothing there
  itself. It does not tell the network which addresses for many machines
  it listens to (MLD), which a switch may want to know before it hands
  the neighbours' questions on. How long a packet a router says the
  network takes is not looked at: pieces of a connection are 1380 bytes
  until somebody says that this was too long.
- Which address of a name is tried first is one rule out of the many of
  RFC 6724. When nothing answers at the first, the next is tried after
  as long as patience is, ten seconds, and not at the same time.
- A machine that comes onto a network without a router waits a second
  for one, the first time that something wants the network, and asks
  twice more, four seconds apart, in the background.
- What a router says later, a new network, an end to an old one, changes
  the machine's addresses without a word: `(clara.net:addresses)` shows
  them.
- Written out, an address of IPv4 inside one of IPv6 ("::ffff:10.0.2.2")
  is not read.
- Seen at a real kernel, under QEMU, whose network has a router: the
  address, the way out and who knows names; pings to the router's two
  addresses and to the machine itself; a file by HTTP and by HTTPS from
  the computer that QEMU runs on, by a name that has only an address of
  IPv6 and by the address between brackets; a connection of the
  machine's own to itself. Not seen there: a connection from outside by
  IPv6, since QEMU hands on a port by IPv4 only; an address of the
  Internet's own, and with it IPv6 going first; a network with IPv6
  alone; what a router said running out. Those are the host tests'. And
  not seen at all: UTM, and any network that is not made up.
- The boots that fetch need the computer that runs them to have IPv6 at
  all, at least to itself (::1): the test's web server listens there for
  what the machine sends to fec0::2.
- The line that the machine says about IPv6 names its address and the
  way out, and not who knows names, though it has that from the router
  too. Under QEMU the router names somebody only when the computer that
  QEMU runs on has a name server of IPv6 itself, so with it the line was
  one thing on the Mac and another in the Ubuntu container, and would
  have been another on the Mac from one network to the next. The
  container found it before CI did: every boot of `make test` was run
  there before the first push.

M17a to M17c, the three together, what checking them found:

- What was broken on purpose: 134 mistakes in lisp/net.lisp and
  lisp/tls.lisp, one at a time, each run through the host tests in a copy
  of the tree. Eighteen got through the first time, and each is a test
  now, or made one stricter: a name server that cannot say, after which
  the next has to be asked at once and not a second later; the answer to
  an earlier ping, which is no answer to this one; a server that says
  that the machine may not keep its address, which has to count before
  the time runs out by itself; the word that bytes have arrived which
  were never sent; a beginning that is said again every second and not
  after twice as long; the word that a machine cannot be reached, about
  a packet that another machine sent; a name server that is silent about
  addresses of IPv6, which must not cost the address of IPv4; a
  connection that both sides have ended, which has to be forgotten then
  and not when patience is over; threads that `stop-serving` has to
  stop, and not leave to their own patience; a side that says how long
  a piece it takes, to a machine that had not begun the connection; a
  function that goes on writing to a side that has given up; a router's
  word from an address that is not on this wire; a message of ICMPv6's
  whose checksum is wrong, and a packet of UDP's over IPv6 that has
  none; two ways of writing an address with one colon too many; and, two
  of them, what had come early and waits behind a gap while the machine
  makes room in front of it, which needed a network that loses pieces on
  their way to the machine before it showed. Two more were planted after
  that and change nothing that a test can see: whether a thread other
  than the card's goes by the card's note of where the packet came from
  that it is looking at, now that the note is read once (below); and
  the order in which a machine that begins to speak IPv6 writes down
  that it asked the routers and that it has an address, which the
  card's thread could read in between, a thousandth of a second wide.
- The network that the tests make up threw away what came early, which
  no machine does: so every piece after a lost one had to be sent again,
  the machine's quick way of sending a lost piece again had nothing to
  be quick for, and a lost piece cost a second. It keeps what comes
  early now, as the machine itself does, and a lost piece costs a tenth
  of that; two tests hold the machine to it.
- A fault that a test found, one run in several, and that was in the
  network of M15d as well: whoever sends a packet looked whether the
  card's thread had a note of where an answer to this address goes,
  read the note a second time to compare, and a third time to take the
  card from it, and by then the card's thread could have taken the note
  away. The packet then went to a card's address that was none, which is
  an error and no packet. It showed when a file had moved: the answer
  that says so and the second connection are to the same address at the
  same moment. The note is read once now, and by the card's thread only.
- Twice a boot stood still, and what it was is not known. Once in the
  Ubuntu container, in the boot that fetches, while eight runs of the
  host tests had the Mac to themselves: the same boot alone, and the
  whole of `make test` again on a quiet computer, passed. And once on CI,
  in the first run of this pull request: the x86_64 machine that
  upgrades was told to start again, a second time, said that it was
  starting again, and nothing more came from its serial port in the four
  minutes that were left, neither from the firmware nor from the system.
  That boot had not touched the network, these slices changed nothing in
  C, and the machine starts itself again by the same instructions as
  before; the same boot then passed fourteen times running in the
  container and twelve on the Mac, and the same commit passed on CI when
  the run was started again. Eleven runs of CI before this pull
  request had not shown it, so it is put down here as something that
  these slices may have brought about, and not as chance. A boot that
  does not get to its end now leaves a picture of its screen with its
  logs (tools/boottest.sh), since the serial port says nothing of a
  machine that stands still: the next time that picture tells a
  firmware that did not start the system from a system that reported a
  fault, and both from a machine that never went down. (What the second
  one was is known since 2026-11-22, when main showed it twice running:
  the firmware of Ubuntu 26.04, which CI has and that container did not,
  reading a page frame that the system had written to. These slices had
  not brought it about; a world that grows has more of its heap low in
  memory. "A page frame that the firmware reads", above and below.)
- What the three cost CI. The first run that passed took 13m18s where
  main's last had 12m21s, and its stress boot 281 s of its 900 where it
  had 251; the next took 20m18s, and its stress boot 549 s. The runner
  was slower that time, by a third for every other boot, and by twice
  for that one. The boot's own report said where: what it does before
  its session took what it takes on main, to the second, and the session
  took the rest. The session is typed with a collection at every safe
  point, which every call of a function in Lisp is, in every thread; and
  the card's thread had come to make a dozen such calls four times a
  second, on a machine that never used its network, to look at what time
  had brought about. An idle card's thread wakes once a second now,
  four times while the machine has an address to keep and twenty while
  there is a connection, and reads two words before it looks further.
  Measured as
  the note under "What a translated world costs CI" says, on the Mac
  with the machine emulated: 186 s before, 169 s after, 167 s with no
  network card at all, and 157 s for main the day before, so what is
  left is the world, which is larger by what lisp/net.lisp grew. That is
  a tenth of the boot on the Mac. On CI it is to be seen only between
  two runs on runners of the same speed, which is luck: after the
  change, one run took 13m59s and its stress boot 288 s, on a runner
  about as fast as the one that had taken 281 s before it; and the next
  took 18m29s and 466 s, on a runner on which every other boot took the
  seconds that it had taken in the run of 549 s. So the slow runner is
  most of that figure, and the thread was some eighty seconds of it.
  Main had been seen at 17m19s and 435 s on such a runner (#38), so the
  three slices cost CI about a tenth, by either kind of runner. The
  limits stay as they are, 900 s for that boot and thirty minutes for
  the job; 549 s and 20m18s are the most that either has been seen to
  take, and neither would have been without the thread.

M18a and M18b, fonts, what they left:

- Nothing fits an outline to the pixels. A font file has programs for
  that, one for each glyph, which are passed over, and nothing stands in
  for them: a stem lands between two columns of pixels as often as on
  one, so at 9 to 13 pixels the letters are softer than the console's,
  and two stems of one letter can differ in weight. What would mend it is
  the machine that runs those programs, some two hundred instructions and
  the tables that they use, or a rule of this system's own that moves
  the stems and the lines of a font onto whole pixels.
- No kerning: the Go fonts have no table of it (`kern`), and the newer
  table that most fonts have (`GPOS`) is not read. Every glyph moves on
  by a whole number of pixels, its own way rounded, so a line is not as
  wide as the font's units add up to, by half a pixel a letter at the
  most; letters at places between two pixels would want a picture of each
  glyph for each such place.
- One glyph to the character, in the order of the string: letters are not
  joined (ligatures), an accent that is a character of its own is not
  put on the letter before it, and nothing is written from right to left.
  Of the tables that say which glyph a character has, the forms 4 and 12
  are read and no other; a font that has only others is refused.
- Files of the other kind of outline (CFF, curves of the third degree,
  which most files have whose names end in `.otf`) are refused, and so
  are collections of several fonts in one file. A font whose outlines can
  be varied (`gvar`) is read as its plain self.
- A glyph of parts: a part's way across and up is taken as it is written,
  also where the file says that it is to be changed with the part
  (`SCALED_COMPONENT_OFFSET`); and where two parts lie over each other
  and go round opposite ways, which a part that is mirrored does, they
  leave a hole, since what a shape covers is summed with its sign, as
  FreeType sums it. The Go fonts have no such glyph, and none of parts at
  all: that half of the reader is held against the tests' own files, and
  was held once, by hand, against FreeType on fonts of the Mac's that do
  (below).
- A shade is laid over a pixel on the numbers as the pixel has them, not
  on the light that they stand for, so light letters on dark come out
  thinner than dark ones on light. And a pixel has one shade: the three
  parts of a pixel on a flat screen, which lie side by side, are not
  shaded each by itself.
- The pictures of the glyphs are in the heap, a word of 8 bytes for every
  shade, and a world that is saved holds the ones that were made by then,
  although the next start lets go of them: 7000 shades in six fonts when
  the first session of `make test` saves its world, 54 KiB. All fonts
  together keep 1048576 shades at the most, and then all of them let go.
  A vector of bytes would be an eighth of that, when the language has
  one. The world itself is larger by what lisp/type.lisp is, 163
  functions, most of them the readers and writers of its four
  structures: a world that the first session saves is 4604 KiB where
  main's is 3895, with 1444 KiB of code for the processor where that has
  1334, and is loaded from the files in 270 to 300 ms where that takes
  230.
- The system's fonts are read into memory by the handoff at every start,
  1.3 MiB of them, whether anything is drawn in them or not, and a system
  is that much more to copy or to fetch when a machine takes a newer one
  (the manifest holds every file against its sum). No boot of `make
  test` took longer for it on the Mac that could be told from one run to
  the next; "What the two cost CI", below, has what was measured.
- A family that has no file for a style gives the nearest that it has:
  nothing makes a bold or an italic of an upright. Sizes are whole
  pixels, from 4 to 400, and a glyph of more than a million pixels shows
  nothing.
- `clara.windows:*font*` is read when the window manager starts, and
  again by `clara.windows:redraw` (0.0.64), by which a change shows at
  once; until then it took STOP and START, which ends the applications. The
  bar, the list and the bands of the windows keep their heights, 20 and
  21 pixels: a font of more than 16 pixels is cut off there, and no font
  makes them lower (#177). The console itself, before the window
  manager and in a fault report, keeps its pictures of 8 by 16: it is the
  first thing that works and the last that should stop.
- A file is read once at a start, with a lock, and a font of it can be
  made by two threads at once, which then both make the same glyph: the
  second one's is kept, and nothing else is lost. A program that draws
  in one font from two threads at the moment when the fonts let go of
  their glyphs makes some of them twice.
- What was only checked by hand, with tools/fontcheck.c, which is not a
  part of `make test` because it needs FreeType on the computer. (1)
  FreeType's pictures against these, pixel by pixel, with nothing fitted
  to the pixels on either side: every character from 32 to 1279, which is
  Latin, Greek and Cyrillic, of all eight files at 9, 13, 16, 24 and 64
  pixels, some ten million pixels. They differ by 0.3 to 1.8 shades of
  255 on the average, by 23 at the worst, and by more than 16 in one
  pixel of ten thousand; no glyph moves on by another number of pixels
  than FreeType's own way rounded. The differences are where curves are:
  FreeType cuts a curve into pieces that lie up to a sixteenth of a pixel
  from it, and these lie within a sixty-fourth, which is why making them
  finer made the difference larger and not smaller. (2) The reader
  against FreeType on eight fonts of macOS that have glyphs of parts,
  Arial, Times New Roman, Verdana, Georgia, Courier New, Trebuchet MS,
  Comic Sans MS and Andale Mono, some 14 000 glyphs: every point of every
  outline is the same. That comparison found two rules that the first
  version did not have, and each has its test now: a glyph's points are
  moved to where the file says that its left edge lies, and a glyph of
  parts lies and moves on as the part does that it names for that. The
  fonts of macOS are not ours to put into the tests; the Go fonts, whose
  every outline the host tests hold against FreeType's sums, have neither
  case but for one glyph of the italics.
- Planted mistakes, 143 of them, each in a copy of the tree, with the
  host tests after it or, for the functions in C, a build and a boot: 115
  in lisp/type.lisp, 7 in what lisp/draw.lisp gained, 10 in
  lisp/windows.lisp and 11 in the substrate. 122 were noticed at once,
  and one did not build, was planted another way and was noticed. Twelve
  of the rest became tests: a number of two bytes that is read across the
  end of a file (a file is now cut at every length of its list of tables,
  with a device behind its last byte that fails the run when it is read);
  a table of characters without its last range; groups of more than one
  character in the form 12; a character whose glyph the file does not
  have; a part that lies elsewhere when it is drawn by itself; a line of
  text whose height is no whole number of pixels, and a glyph that moves
  on by a half; the cell that a row of a picture has to spare; a glyph of
  more parts than can be counted, none of them too deep; letters of
  another height in the window manager, and a name in its list that is
  wider than the button; and a kernel that does not start the fonts when
  it starts from a saved world, which every session passes by luck, the
  handoff having read the files to the same place as before, and which the
  report's line `type:` now tells. Eight change nothing that can be seen:
  four that have a piece go on into a row or a pixel that it only
  touches, where it adds nothing; a code past 65535 in the form 4, which
  the table's own last range answers; a font that keeps its glyphs when
  its file is read again, which START and FORGET have let go of by then;
  and two that take a check away where the bytes of the file, held
  against its length, refuse the same glyph a moment later.
- A fault of M17a's, found here and mended here, because eight more
  files to fetch made it show: a connection spoke from a port that was
  picked among 16384 with nothing asked but whether a connection of this
  machine's has it now. So a machine that opens many connections to one
  place, one after the other, sooner or later speaks from a port that a
  connection which is just over spoke from; the other side still
  remembers that one, takes the new beginning for a piece of it that has
  come late, and says nothing, and ten seconds later the machine says
  that the other side does not answer at its port. `aarch64-network`
  takes a system of 46 files from a web server over 55 connections, and
  failed that way on the Mac while it was being watched, at the last file
  but one. A machine that was made to speak from one port twice in a row
  gets no answer the second time, every time; and of 300 files fetched by
  HTTPS one after the other, main's kernel lost one in three runs of
  four, and this one none in four. A port now rests for two minutes after
  a connection spoke from it (`next-port`, `forget`, and a host test that
  has the device that makes numbers say the same number twice, which
  notices either half of the change taken out again). Over
  plain HTTP the same 300 lost none on either kernel: the test's web
  server lets go of such a connection at once, and of one that is kept
  closed a moment later.
- One run of `make test` in the Ubuntu container, of three, failed in
  `aarch64-network` before that was mended, while the Mac ran its own
  `make test` beside it. By where the difference lay, the machine did not
  say within the time that it gives itself that 10.0.2.2 takes no
  connection at its port 1; the log of that run went with its container,
  so that is read off the last line of what was printed and no more, and
  whether it was the same fault is not known. The same boot then passed
  twelve times there, ten of them one after the other with the Mac loaded
  in the same way. M17's group has that boot standing still once in the
  container on a loaded Mac: it is put down here because it was seen in
  this work, and not as chance.
- What the two cost CI. The system's directory is 3400 KiB where it was
  2012, and every boot reads it. The stress boot, where the machine is
  emulated, on the Mac, main and this at the same time: 190 s and 203 s.
  What that boot does before its session takes what it took, to the
  second but for seven more texts of the self-test, and the session,
  which is typed with a collection at every safe point in a world that
  is larger by lisp/type.lisp, takes the rest: a fifteenth. On CI the
  first run took 16m3s of the job's thirty minutes, and its stress boot
  365 s of its 900, on a runner between the two kinds that there are: its
  x86_64 boot took 48 s and its `aarch64-network` 53, where the fast kind
  has 44 and 40 to 45 and the slow 55 and 57. Main's stress boot has been
  seen at 251 to 263 s on the fast kind and at 435 to 466 on the slow, so
  365 s on one between them says no more than the Mac's two figures do,
  and nothing against them. No other boot took longer there than main's
  last run had it, which was on the slow kind. The second run was on the
  slow kind itself, its x86_64 boot 56 s as main's last: 19m38s, and the
  stress boot 502 s where main's had 466, a thirteenth more, which is
  what the Mac says. `aarch64-network` took 61 s where it had 57, for
  eight more files to fetch, and no other boot more than three seconds
  longer. That leaves the stress boot at more than half of its 900 s on
  a slow runner, as it was before this (466 s, and 549 s once in M17's
  runs), and the job at two thirds of its thirty minutes: nothing was
  done about either here, and "What a translated world costs CI" is
  still where the time of that boot is to be taken out.

M19a, M19b and M19c, sound, what they left:

- Nobody has heard it. What reaches QEMU's card is held against a rule to
  the last number, on three machines; and through the Mac's own sound a
  second of it takes a second, with the machine as quiet as it can be
  made, `clara.sound:*volume*` at 0, so that the Mac played nothing but
  nothing. Whether a tone sounds like a tone out of a loudspeaker, how
  loud a beep is beside whatever else the Mac is playing, and how long
  after a key the sound of it comes, are for whoever sits in front of it:
  `(clara.sound:beep)`, then `(clara.sound:play '(c4 e4 g4 (c5 2)))`.
- UTM is untried, like everything else there. It gives a machine a card
  of Intel's unless it is told otherwise, which has no driver, so the
  manual says to pick "Virtio Sound" in the machine's settings: UTM's
  program has that name in it, and that is all that is known. A driver
  for Intel's card is in "Later": its registers, the tree of parts that
  such a card has to be asked about, and an interrupt by a message of
  the older kind (MSI), which lisp/pci.lisp does not set up.
- One card, the first that is found, and of it the first stream that
  plays numbers of 16 bits on two sides at 48000 or 44100 frames a
  second. A card that has only other paces or other numbers is said and
  not played on. What a card has to tell by itself (a plug that was
  drawn, a period that came too late) is not asked for, and nothing is
  recorded: the stream that records is passed over.
- A card that gives nothing back for five seconds while it has something
  to play is given up, and so is one that says no to a period: the
  machine is without sound from then on, until it is started again.
  Nothing lets go of the stream and gets it ready anew, which is how the
  specification has a driver take back what a card holds.
- A note has one shape in time: up over 256 frames, level, down over
  512. Nothing dies away as a string does, nothing slides from one pitch
  to another or wavers, and nothing is louder at its beginning. A
  square and a sawtooth are their tables gone through at the pace of the
  pitch, so above a few thousand times a second they have tones in them
  that are not theirs (the corners fold back from half the card's pace);
  and a sine is the nearest of 1024 numbers, with nothing made between
  two of them, which leaves it with a thousandth of what is not sine.
- Sixteen voices at once and eight notes to a chord, and the one that
  would be one more is not played; `clara.sound:stop` stops everything,
  since what is played has no name to stop it by; nothing is played
  over and over without being asked each time; and there is no asking
  whether something still sounds, short of waiting for the end.
- What is played while something else plays begins up to four hundredths
  of a second late, the periods that the card already has, before what
  QEMU and the computer add. With the processor the computer's own the
  card was never seen to run dry in three seconds of a tone while the
  prompt counted, made lists or drew letters (a count kept by hand, of
  the times that every period came back at once): that is three short
  trials and no proof. Where the machine is emulated nobody looked.
- A file is read whole every time it is played, into page frames that
  lie side by side, and held until its last frame: nothing keeps a file
  that is played often. It is brought to the card's pace by the nearest
  frame before, with nothing made between two frames and nothing taken
  out first of a file that is quicker than the card, so such a file has
  tones in it that it did not have. Numbers of 24 or 32 bits, numbers
  with a point, and everything that is packed (MP3 and its kind) are
  refused.
- The card is told to stop three tenths of a second after the last
  sound (`clara.sound::*linger*`), on the word of QEMU's own code that
  what it has taken by then is still played. And a machine that is shut
  down while something plays cuts it off: `finish` in lisp/system.lisp
  does not wait for the card.
- Nothing in the system makes a sound by itself: no bell for a mistake
  at a prompt, nothing in the window manager, no click for a key. That
  is Julio's to say, and so is how loud a machine is when it starts
  (100).
- `tools/run.sh` picks where the sound goes from what QEMU says it has:
  CoreAudio on a Mac, and PipeWire, PulseAudio or ALSA elsewhere, of
  which only the Mac's was ever started. On a computer with none of them
  the machine has a card that plays into nothing.
- What tools/heard.py says of a boot's file is how long each stretch is,
  how often it turns and how far it goes on each side: a fingerprint,
  not every number. Every number is held under SBCL, and the two are
  tied by the same forms giving the same lines in both places. The
  manual's transcripts play as well, and only their answers are looked
  at.
- Mistakes that were planted in lisp/sound.lisp, one at a time, each
  tried against the tests of the sound alone: 187 of them, in how a card
  is asked and opened, in every table, in how a wave moves on and how a
  note comes up and goes down, in how voices are added up and brought
  back to 16 bits, in the card's thread, in what a note's name means, in
  how a list of notes is read, in stopping and waiting, and in how a file
  is read and brought to the card's pace. 170 were noticed at once.
  Ten of the others showed something that no test asked, and each has
  its test now: a step that ends one frame after a period does; a file
  that is longer than a period at another pace than the card's; a wave
  whose place in its table comes out even, which no pitch brings about
  in less than twenty seconds; a card that sends no message and is slow
  for it, which was given up as if it had said nothing; whoever waits
  while the card has all of a short sound and has played none of it; a
  card that fails with a file in hand, whose memory was kept; a card
  that gives a request back with nothing written into it; a rest of a
  shape that is none; a `together` inside another; and stopping when
  nothing sounds. Four showed code that did nothing, which is gone: a
  second look at a wave's shape, a look whether the queue of requests
  was full, the lowest number of noise kept out, and half of the rule
  for the period of nothing at the end. Three change nothing that can be
  seen: pi and the turn each off by a part in a hundred million, which
  the rounding takes back, and a card that would be told to stop in the
  instant in which something new is played, which no test can bring
  about on purpose. In the round after that, two more words about that
  last period, which had been added between the rounds, turned out to
  say nothing either, and went, and so did two conditions in the card's
  thread that could not be otherwise. Planted once more in the code as
  it is, 182 of them by then, those three get through and no other.
- What the three cost CI. The world has 1913 functions where it had
  1790, and the system's directory is 3370 KiB where it was 3326. The
  stress boot, where the machine is emulated, on the Mac, main and this
  at the same time: 184 s and 193 s. What that boot does before the
  world is loaded takes what it took, and its session, typed with a
  collection at every safe point in a world that is larger by
  lisp/sound.lisp, takes the rest, a twentieth. The card's thread does
  not wake by itself, so a boot that plays nothing pays nothing for it.
  The first session plays some two seconds of sound, and on the Mac its
  machines take a second longer for it, 24 s where main has 23. On CI
  the first run took 13m33s of the job's thirty minutes, on a runner of
  the fast kind, its x86_64 boot 45 s and its `aarch64-network` 44, and
  its stress boot 270 s of its 900, where main's has been seen at 251 to
  263 s on that kind: what the Mac's two figures say. In the Ubuntu
  container on the Mac the stress boot took 204 s.

M20a, M20b and M20c, objects, what they left:

- What is not there of the object system.
  Of the metaobject protocol, the half that changes how the object
  system works: one kind of class that DEFCLASS makes, `:metaclass`
  refused, nothing that is a generic function for a program to write
  methods for (#299; there since 0.0.183 for classes, "Classes of
  classes", and what is left of it is #565, #566, #567 and #568). The
  half that asks was #72, and is there since
  0.0.76, in the package CLARA.MOP ("What a class is made of", above);
  what that half still lacks is #300. A class that is named as a kind
  of another has to find that one there: a class is not defined before
  the classes above it. `:documentation` of a slot is read and
  forgotten, and `:type` is kept and held against nothing; there is no
  `documentation` and no `describe`, which is #270. The other ways of putting methods together, and
  `:argument-precedence-order`, were #68, and are there since 0.0.71
  ("Method combinations", above). `change-class`,
  `update-instance-for-redefined-class` for a program to say what
  becomes of an instance, and `make-instances-obsolete` were #69, and
  are there since 0.0.72 ("An instance that is given another class",
  above). A function `(setf name)` that is no generic function, by
  DEFUN, FLET or LABELS, and such a name for FUNCTION and FBOUNDP, were
  #70, and are there since 0.0.73 ("A function of the name (SETF
  name)", above).
- The keywords of a call were not held against the methods. The standard
  has a generic function refuse a keyword that none of the methods which
  fit takes; here only MAKE-INSTANCE and REINITIALIZE-INSTANCE did that,
  for the keywords that fill slots and the ones that the methods of
  INITIALIZE-INSTANCE and SHARED-INITIALIZE take. Every method is made to
  take any keyword, as the standard has it, so a keyword that was typed
  wrongly in a call of some other generic function was passed over in
  silence where SBCL fails. That was #71, and since 0.0.75 such a call
  is refused ("The keywords of a call", above). Whether the parameters
  of a method fit the generic function's is still asked by their number
  alone: #298.
- DEFGENERIC gave back what the generic function is, an object that
  could not be called, beside the function `#'area`, an ordinary one to
  CLASS-OF. That was #66, and since 0.0.69 the two are one, as in Common
  Lisp ("A generic function is a function", above). What takes or gives
  a generic function is still missing: `find-method`, `remove-method`,
  `add-method` and `ensure-generic-function`, so a method that was
  defined by mistake stays, unless FMAKUNBOUND takes the generic
  function away with all its methods (0.0.74). This is #263, and the
  four are there since 0.0.185.
- A condition was written by the printer as before, whatever method of
  PRINT-OBJECT was written for its type: the printer asked for structures
  only. DEFINE-CONDITION refused `:report`. And a method of PRINT-OBJECT
  for STRUCTURE-OBJECT or for T was not asked for a structure: the mark
  is on the name of a type, and was put there only by a method for that
  type's own class. That was #73, and all three are there since 0.0.77
  ("What the printer asks about", above). A method was not told
  whether it writes for a person or to be read back: #301, and
  `*PRINT-ESCAPE*` tells it since 0.0.155.
- Types. TYPEP knew the classes, ATOM, KEYWORD and BOOLEAN, and
  OR, AND, NOT, MEMBER, EQL and SATISFIES. Not `(integer 0 9)`, not
  `(unsigned-byte 8)`, not `(vector ...)`, and there was no SUBTYPEP,
  CHECK-TYPE, DEFTYPE or COERCE. Those were #74, and are there since
  0.0.78 ("Types", above); what SUBTYPEP does not know is #304, what
  CHECK-TYPE and DEFTYPE do not do #305 and #307, and the names of
  types that are not there #306. The class of a generic function's
  metaobject, of a method and of a class is one that is called built in
  here, as a type of condition is: CLASS-OF a class that DEFCLASS made is
  the class STANDARD-CLASS, which is itself of the class BUILT-IN-CLASS.
- Two calls that DESIGN.md or the pull request (#64) has, and nothing
  above. The class of 5 was INTEGER, and there was no class FIXNUM to
  write a method for. That was #67, and since 0.0.70 the class of an
  integer is FIXNUM, below INTEGER, as in SBCL ("The class of an
  integer", above). The class BIGNUM beside it is there since 0.0.158,
  with the integers that are of it ("An integer is as long as it needs
  to be", above): that was #265. And a DEFMETHOD made a generic function of
  an ordinary function of the user's own without a word, where the
  standard has it refused, and only a function of the system's was
  refused here. That was #75, and since 0.0.74 the method is refused
  until FMAKUNBOUND has taken the function away ("A name has one
  function", above).
- What a call costs, on the Mac, where the processor runs the machine
  itself, a million calls each: a generic function with one method 150
  ns, where an ordinary function is under 10; with a :BEFORE method and a
  CALL-NEXT-METHOD 390; with two arguments whose classes count 270; the
  reader of a slot 240 and the writer 350; SLOT-VALUE 80, where the
  reader of a structure's slot is 10; TYPEP 150; and an instance is made
  in a microsecond, a structure in a tenth of that. Where the time goes:
  every call makes a list of its arguments and the method is applied to
  it; what is kept is looked up in a list, by the class; and a slot is
  found by going through the names of the class's slots. A function for
  each generic function that takes its arguments as they come, when all
  of them have to be there, would save the list; and a method that reads
  a slot could know where the slot lies for the class that it was last
  called with.
- An application that is unloaded leaves its methods behind where they
  are methods of a generic function of somebody else's, PRINT-OBJECT or
  INITIALIZE-INSTANCE for a class of its own: the method holds the class,
  the class its name, and the name what was defined under it, so that
  much of the application stays in the heap, and one more of it with
  every load. Nothing of the system's is such an application yet.
  `clara.windows:unload-application` would have to ask lisp/clos.lisp to
  let go of the methods for the classes of the packages that it deletes,
  which means going through the symbols of the other packages for their
  generic functions: nothing lists them.
- Threads. One thread at a time has the runtime, and loses it at a call,
  so two threads can each find the same instance behind its class and
  each bring it up, the slots that are new getting their first values
  twice, and a program's method of UPDATE-INSTANCE-FOR-REDEFINED-CLASS
  its call twice; an instance that one thread gives another class has
  its class, its names and its values written one after the other
  (`change`, since 0.0.72), and a thread that looks at it in between
  brings it up as if its class had been defined again, which the first
  thread then writes over; and what a generic function keeps is read, added to and written
  back in three steps, of which another thread's addition can be lost,
  which costs a second working out and nothing else. A class that is
  defined again while another thread makes instances of it is not
  thought through.
- A type of condition or a structure's type that is defined again after
  its class was first asked for keeps the class that was made then: the
  types above a condition are read once. A method for the type goes on
  fitting; the order of the classes above it is the old one.
- The printer goes through an object three times when it comes to an
  instance, and Lisp runs between the first and the second. A method of
  PRINT-OBJECT that changes what is being printed can leave the second
  round with other instances than the first found: what has no text then
  is written as its type between `#<` and `>`, since 0.0.68 with its
  address, and nothing is written
  past the length that was counted. A method that prints the object it
  was given, by `~S` of itself, goes round until the stack is full, which
  is an error like any other. And an error of the substrate's own cannot
  ask at all: `CAR wants a list, and #<STANDARD-OBJECT {40000012A458}> is
  not one`.
- What was checked by hand and by planted mistakes. 132 mistakes were put
  into lisp/clos.lisp, the printer, the evaluator, the compiler,
  lisp/boot.lisp, lisp/system.lisp and the collector, one at a time, and
  each tree given to the host tests or to a boot. Eleven got through at
  first. One of those showed a fault and not a gap: a slot that the
  instances share was given its first value again by every new instance
  that found it without one, where the standard gives it when the class
  is defined and at no other time. Closing another showed a second: the
  methods of PRINT-OBJECT were asked for the last instance of a list
  first, so that the first one to fail was not the one that was heard
  of. Seven were things that nothing asked, and each got a form in
  tools/objects.txt or a check beside it; one is asked by the first
  session, which the boot that I gave it to does not type. Two change
  nothing that can be seen (a structure that is noted is also written in
  a round whose text is thrown away; a second method is not called while
  an exit is under way, with or without the look that says so).
- What it costs the tests. The world has 2105 functions where it had
  1913, and is loaded in 320 ms where it took 290, on the Mac. The stress
  boot, where the machine is emulated, on the Mac, main and this side by
  side: 209 s for main and 266 s for this at first, a quarter more, which
  was two things and neither of them the object system. A text of the
  self-test left a function behind that held a symbol of the texts' own
  package, and so the package, until lisp/clos.lisp was loaded. And a
  collection had become a seventh slower with nothing in heap.c changed:
  the code that was added before it in the kernel had moved the
  collector's loop onto another page than the function that it called
  for every word, and QEMU's emulator pays for every call across a page.
  Where the Mac's processor runs the machine itself the two kernels
  collect at the same pace, so only a collection timed where it is
  emulated showed it (CLAUDE.md has the recipe). Those calls are now
  written into the loops, which makes a collection a seventh quicker
  than main's, emulated, with the heap a tenth larger: 189 s for the
  stress boot, against main's 209. `make test` has one boot more,
  x86_64-objects, 21 s on the Mac, where x86_64 is emulated. In the
  Ubuntu container on the Mac the stress boot took 162 s, where it took
  204 s at M19. On CI the first run took 14m46s of the job's thirty
  minutes, on a runner between the two kinds (x86_64 in 53 s, where the
  quick kind has 42 to 45 and the slow 55), and its stress boot 246 s of
  its 900; main's last run, on a quick runner (x86_64 in 42 s), had
  13m14s and 261 s. The new boot took 33 s there.
- UTM is untried, like everything else there, and so is the object
  system on a machine with more than the tests' half gigabyte of memory.

M21a, M21b and M21c, the devices of UTM's machine, what they left:

- What was still to be done was in four issues, and is done (versions
  0.0.83 to 0.0.86, under "Infrastructure, done"): what hangs from a hub
  (#86); the older kinds of USB controller, which are what UTM gives a
  machine that it emulates as x86_64 (#87); a disk of USB (#88); and the
  gap that Intel's card left while the machine was busy in one long step
  (#89).
- UTM itself is untried. Everything was booted under QEMU, with the
  devices that UTM's source gives a machine of the kind `virt`
  (Configuration/UTMQemuConfiguration+Arguments.swift there:
  `nec-usb-xhci` with `usb-tablet`, `usb-mouse` and `usb-kbd` at it, and
  `intel-hda` with `hda-duplex`), which is what `UTM=1` asks tools/run.sh
  for. A machine in UTM also has a second controller, for devices of the
  computer that are handed on to it, with nothing at its ports until one
  is: it should be named in the report with 0 devices.
- What was checked by hand, and is no part of `make test`. The whole
  first session and the second, typed at machines whose keyboard and
  pointers are USB: x86_64, AArch64 under Apple's hypervisor, AArch64
  emulated with GIC version 2, and the first session with version 3
  emulated, where a message goes by the translation service; with
  `nec-usb-xhci` and with `qemu-xhci`. A tablet's place, which is how UTM
  moves the pointer and which QEMU's monitor cannot send: by QEMU's other
  socket (`input-send-event`), to the middle of the screen, to its far
  corner with a button down, and back. A mouse plugged into a running
  machine and pulled out, and a second keyboard plugged in, typed on, and
  pulled out, after which the first was typed on. A disk of USB at a port
  of the fastest kind, which is found and named. Intel's card as
  `intel-hda` and as `ich9-intel-hda`, with each of QEMU's three codecs,
  on all three machines. And a tone of two seconds with the machine busy
  in one step half a second into it, the sum of 64 MiB: 550 thousandths
  of tone, 70 of nothing, 1450 of tone on Intel's card, with one turn
  more than the 880 of the whole, and 2000 unbroken on virtio's.
- What QEMU does, found by trying or read in its source. `nec-usb-xhci`
  has its four ports for the fastest devices first, so UTM's three hang
  from the ports 5, 6 and 7. The fourth device at one controller is put
  behind a hub of QEMU's own making (hw/usb/bus.c), so a machine for
  plugging things in by hand begins with one device. `mouse_move` in the
  monitor is a distance and never a place. `intel-hda` knows a register
  by where it begins and gives nothing for the middle of one; it sends
  the codec nothing more after an answer until that answer's flag has
  been taken back, and nothing at all while the count of answers before
  it says so is 0; it starts a stream at the beginning of its list
  whenever the stream is run, where a real one goes on; and its codec
  drops what it holds when it has fallen behind (hw/audio/hda-codec.c,
  "drop buffer"). A file that QEMU writes of what such a card played is
  frame for frame what the machine wrote when it is written at the
  card's own pace (`out.frequency=48000`), and has every number a little
  off when it is not.
- What was planted. 245 mistakes in lisp/usb.lisp, lisp/input.lisp,
  lisp/hda.lisp, lisp/sound.lisp and lisp/pci.lisp, one at a time, each
  tree given to the part of the host tests that is about it. Twenty got
  through at first. Five because the devices of the tests were kinder
  than a real one, and are no longer: the controller spoke of a port
  whenever something happened there, also when the last change had been
  left standing; the card said that a period was done whenever one was,
  began a stream at the start of its ring without being reset, answered
  for a codec without having been reset itself, and had a part that says
  nothing of its own answer with its group's word. Nine were things that
  nothing asked: a device swapped for another before anything looked; a
  port tried again after a device that did not start; a second way of
  setting an interface up; how many bytes an endpoint's packets have; an
  item of the long kind whose bytes would be items; a part with more
  than four sources; a way through a codec that leads round in a circle;
  a codec that is no sound and has a socket all the same; and a socket
  that only takes sound in. Four pointed at lines that nothing needs,
  which were taken out: a page cleared before every word of it is
  written, a port's changes taken back twice, a size of ring chosen
  where any will do, and periods made silent in a stream that is never
  started again. And two change nothing that can be seen: a name read
  from the first byte of its text, whose first two bytes are no letters,
  and one report taken at a look, where every report wakes the thread
  once. A second round of 242, with those four lines gone, let the same
  two through and two that the changes had only half closed, which were
  closed then.
- What no test would have found, and reading did: the driver for USB
  called CEILING, which SBCL has and the machine has not, where a
  controller is given the pages that it wants for itself, and QEMU's
  wants none. The host tests now read every file of the world as text
  and hold what it calls against what the machine has, some five
  thousand names.
- What it costs the tests. The host tests have 16107 checks, where they
  had 10718, about five thousand of them the names above. The three new
  boots take 7, 9 and 10 seconds on the Mac and 8, 11 and 11 in the
  container that stands in for CI, where everything is emulated; each
  played its tone there to the frame, though it is not held to that.
  The world has two more files to load.
- What it costs CI. The pull request's first run was on the slowest
  runner so far, whose first boot, x86_64, took 68 s where a quick one
  takes 41: the job took 21m55s of its thirty minutes and the stress
  boot 467 s of its 900, and the three new boots 9, 12 and 12 s. The
  run of #76 on a runner nearly as slow, which changed two documents,
  had 20m29s, 62 s and 437 s: by the first boot the two are the same
  boot for boot, so the drivers cost the stress boot nothing that can be
  told, and the job the three boots and the longer host tests. That
  runner leaves eight minutes of the limit (issue #93).

A page frame that the firmware reads, what finding it took:

- What CI runs on. `ubuntu-latest` has been Ubuntu 26.04 since the first
  run of this repository, 2026-11-13: clang 21.1, QEMU 10.2.1, and OVMF
  2025.11-3ubuntu7.3, which is EDK2's release of November 2025. A run's
  log says so in its first lines (`Image: ubuntu-26.04`), and nobody had
  read them: the notes said 24.04, clang 18 and QEMU 8.2, and the
  container that stood in for CI on the Mac was of 24.04, in every entry
  of this file that names one. That container's OVMF is of February
  2024, and Homebrew's QEMU 11 brings a firmware that is not of the three
  months either: neither can stand still this way, and both passed as
  often as they were asked.
- How often. On CI, three times in the thirty-six runs that had that
  boot: once on a runner of the quick kind, whose x86_64 boot took 37 s,
  and twice on the slowest, 55 s and 63 s. In a container of Ubuntu 26.04
  on the Mac, which emulates x86_64 at the pace of the slow ones, the
  boot that upgrades stood still 37 times in 65 with 0.0.43, eight of
  them running at once, and 0 times in 48 with 0.0.44 under the same
  load. It is
  always the second start of that boot: the first is made from a world
  that was saved, and the second from one that was made from the files,
  whose heap has that frame.
- What a stalled machine said, once the boot test asked: a screen of 640
  by 480 that says `Guest has not initialized the display (yet)`, which
  is a machine that went down and whose firmware has not come to its
  screen; and a processor in long mode with page tables at 0x1f801000,
  outside the kernel's image. Its memory, saved with `pmemsave 0
  0x20000000 "file"` in QEMU's monitor (the name in quotes, or the
  monitor divides by it), had the rest. The processor was in the
  firmware's core, the image at the top of RAM, in the function that
  looks an address up in the map of the address space
  (CoreSearchGcdMapEntry, by the signature `gcdm` that it compares),
  asked for 0x10000000000, the first address that 40 bits do not have,
  by the driver of the PCI host bridge (the image with `phbg` in it), in
  the loop of AddMemoryMappedIoSpace that goes from one piece of the map
  to the next and never ends when a piece is not found. The window that
  it was checking began at 0x200000800000000; the firmware's own notes of
  the machine, a block of the hand-off that begins with the GUID
  dec9b486-1f16-47c7-8f68-df1a41888ba5, had that base and the size of
  32 GiB that goes with the old way of placing it; and the copy that the
  firmware keeps of QEMU's table of memory (`etc/e820`, 40 bytes) was
  whole and right. So the base had come from somewhere else, and EDK2's
  source says from where: PlatformIgvmMemoryMapFind
  (OvmfPkg/Library/PlatformInitLib/Igvm.c). The frame at 0x812000 held
  0x20000017a5d0, 0x268, 0 and then more words of a Lisp heap, freed
  ones among them, and the firmware's arithmetic done again on those
  words gives 0x20000017a838000 for the end of RAM and
  0x200000800000000 for the window, to the digit.
- The firmware by itself. QEMU can write words into a machine's memory
  at every reset, the first one included, which shows the fault without
  a system: `-device loader,addr=0x812000,data=0x20000017a5d0,data-len=8
  -device loader,addr=0x812008,data=0x268,data-len=8` on a machine with
  no disk. Ubuntu 26.04's firmware then says nothing on its serial port
  for as long as it is left, and comes to its boot manager in two
  seconds without the two devices; Ubuntu 24.04's and Homebrew's come to
  it in two seconds either way.
- Why one start in two, and not all or none. The words have to pass for
  the first entry of a map: 24 bytes of which the second word is not 0,
  the third has nothing in its bits 4 to 15, and its upper half is 0.
  Whether the heap's object at the start of that frame is of that shape
  goes with what the world allocated before it, and that with the pace
  of the machine, since threads take turns by the clock. The pattern
  that the allocator writes over boot-services memory before it frees it
  does not pass, and neither does a frame of zeroes, which is what a
  machine has at 0x812000 when it is switched on.
- Mistakes that were planted in the allocator, one at a time, and that
  its self-test stopped the boot at: a frame kept and not cleared (`was
  kept with 7777777737773777 still in it`), cleared and not taken out of
  use, taken out of use and still counted as free, and a frame that is
  in use kept all the same (each `was not kept, or was kept twice`).
  What no self-test can see is whether the frame that is kept is the one
  that this firmware reads. That was tried the other way round: with the
  two calls that keep it taken out of 0.0.44, and nothing else changed,
  the boot that upgrades stood still 13 times in 24 in that container.
- A ClaraOS before 0.0.44 on that firmware can still stand still at the
  restart that takes it to a newer one, since it is the old system that
  leaves the frame as it is. The manual says what to do then: end QEMU
  and start the machine once more, which starts with empty memory, and
  the newer system is tried at that start.
- Ubuntu's package is as it was, and nobody there has been told: issue
  #79. The stall itself was issue #78.

No milestone yet, to be picked up when they start to matter:

- Code for the processor, what it is still long and slow by. An
  instruction is translated with a look at the one after it and at what
  has not been pushed yet, and no further: a value lives in a register
  from the instruction that makes it to the next one, and every argument
  of a call is written to the stack. An instruction that stands for a
  function in C looks every time whether its name still means that
  function, three instructions of the processor's, where once between two
  calls would do. `*`, a binding, the values of a form and every record
  go to the machine, by the function's one way there. `(fib 35)` is ten
  times as quick as on the machine; a compiler that kept values in
  registers across instructions would be twice that again. What makes
  lists gains little: a million conses cost what the allocator and the
  collector take for them, which is C either way.
- Code for the processor, what translating costs. Translating a function
  takes five times as long as compiling it, 0.06 ms against 0.01 for a
  small one where the processor runs the code itself: the translator makes
  a list for every instruction of the processor's, and the two files that
  write them go through each list with `cadr` and `caddr`, with `get` for
  every register and with `ash` and `logand`, which are calls. Writing
  bytes into a vector as they are made, and the processor's instructions
  as numbers, would take most of that away. A typed form is translated
  before it is run, so the prompt pays it for every line, a tenth of a
  millisecond; with a collection at every safe point it is seconds, which
  is why tools/stress.txt types all but one of its forms with
  `*translate*` NIL.
- Code for the processor, what is not said. A function whose code would
  be longer than a megabyte is not translated on AArch64, where a jump
  that depends on a condition reaches no further: `translate` signals an
  error for it, and with `*translate*` it is left to the machine in
  silence; were it a function of the world's files, the start from the
  files would panic at its check, and none is near that. `disassemble`
  lists the machine's instructions and says that a function is
  translated; the processor's own are listed by
  `tools/processor-code.sh`, under SBCL and with LLVM, and by nothing on
  ClaraOS. `(room)` says nothing of the memory that code takes; the boot
  report does. A fault in such code is reported with its address and the
  words "code that the Lisp world made for the processor", and not with
  the function that it is in. `(let ((clara.native:*translate* nil))
  (defun ...))` at the prompt translates the function all the same, since
  the form is compiled before the LET binds anything; the manual says so,
  and a way to say "not this one" in the function itself is not there.
- Code for the processor, its memory. The region of the code is searched
  from its beginning for a free piece whenever one is free, which is a
  walk over every piece, a thousand in a new world and one more for every
  form that is typed: 2000 functions compiled and translated one after the
  other took 120 ms, the search among it, and it is to be looked at when a
  world has ten times as many. Its page frames go back to the kernel when
  the last piece is freed and when an image is made, and not in between.
  A function keeps the compiler's instructions beside the processor's,
  for the listing and for the machine; a world that never ran on the
  machine could do without half of them, the ones that the processor's
  code never leaves to it. Code is made of the instructions that a
  function has when it is translated: whoever changes those afterwards,
  which `clara.unsafe:compiled-function-code` lets him do, has changed
  what the machine would run and not what the processor does.
- Code for the processor, what nothing tries. The machine has an
  instruction that no part of the compiler writes, JUMP-IF-TRUE: its case
  in vm.c and its translation are tried by nothing. On x86-64 the
  processor's stack is kept a multiple of 16 bytes at every call into C,
  in a function and in the piece that leaves an instruction to the
  machine, as the calling convention has it, and nothing here would
  notice if it were not: the kernel is built without the instructions
  that care. Two threads that translate the same function at the same
  moment: the second looks again before it hands its code over, and that
  was read and not run. The bytes that the two files write for each
  instruction are held against what LLVM's assembler wrote for the same,
  by hand, 124 rows of the host tests' table now: a new instruction is
  one more line of `llvm-mc` (CLAUDE.md). And UTM: under QEMU's hvf the
  code runs on the Mac's own processor, which is what UTM uses.
- What a translated world costs CI, where both machines are emulated.
  Emulated on the Mac, x86-64 starts from the files in 33 s where it took
  30: translating what is there 2.1 s, the rest of the world 2.3 s where
  compiling it took 0.7, and the texts on the processor 1.5 s where they
  took 3.1 while the world they call was the machine's. The boot that
  collects at every safe point takes 19 s under hvf where it took 14, and
  emulated on the Mac 132 s where it took 102, timed line by line. Two
  things there were found by timing and not by thought. The collections
  at the safe points of the processor's code, fifty to a text, were all
  used up by the compiler, which is such code now, before the text had
  run a step: they begin when a function is made of what the compiler
  made (`lisp_native_watched`, vm.c), and that round runs before the rest
  of the world is loaded, 9400 collections where there were 900, because
  the functions of lisp/boot.lisp that a text calls are counted now. And
  the session at the end took 23 s under hvf where it had taken 8: every
  form that is typed there was translated with a collection at every
  call of the translator's. It types one translation now, of a function
  that the machine ran until then, 17 s of the 132, and compiles the rest
  for the machine. What CI's own runner makes of it is in the run of the
  pull request: read `ok after` there.

- The compiler. A form that is not what it should be fails when the code
  comes to it, with the evaluator's words, and nothing says so when the
  function is compiled: there are no warnings. A DEFVAR counts for what is
  compiled after it has been evaluated, so a function that is compiled
  before the DEFVAR of a variable binds that variable like any other, as
  under any Common Lisp, and unlike the evaluator, which looks at every
  call. The lambda list of a compiled function has its parts in Common
  Lisp's order, and the evaluator takes them in any. A compiled function
  takes any number of keyword arguments, and the evaluator's stops at 64.
  The errors of a list that is taken apart are a PROGRAM-ERROR as the
  evaluator's are, apart from the one for a keyword that is not known,
  which is a plain ERROR with the same words. Backquote makes every list
  anew, as the evaluator does, where a compiler may share what never
  changes. There are no tail calls: a function that calls itself last
  still goes deeper. Code is 8 bytes an instruction. That code uses its
  stack as it says is taken on the compiler's word (DESIGN.md), and a
  mistake there is a mistake in the kernel: the machine under SBCL counts
  the words and says so, the kernel's does not. A RETURN-FROM or a GO from
  one thread to a block of another's leaves that thread by its top, which
  is a panic for compiled code as it is for the evaluator's.
  Since M14b. The call is where the time of compiled code goes: a function
  is entered through some thirty lines of C that look at its lambda list
  each time, so a function of two lines, the reader of a structure's slot
  or `cadr`, costs as much to call as a long one. Putting such a function
  into its caller needs an answer to what happens when it is defined
  again, as the twenty instructions have one. Those twenty are a list in
  vm.c and in lisp/compiler.lisp: `length`, `list`, `logand`, `ash` and
  `char` are still calls, and a function of the twenty that is defined
  again is a call for everybody from then on. lisp/boot.lisp and
  lisp/compiler.lisp are loaded twice when a machine starts from the
  files, so nothing at their top level may count on being said once, and
  such a start takes a quarter of a second longer than it did, four
  seconds where the machine is emulated: compiling in the build would
  save that and wants a cross-compiler (DESIGN.md). EVAL compiles whatever
  it is given, also `(+ 1 2)` at the prompt, and TIME counts that in. The
  evaluator is still there, for the two files, for the substrate's own
  forms and for `(cl::%self-test)`, which evaluates its texts on top of a
  compiled boot.lisp in a world that was resumed; its DEFUN and DEFMACRO
  make what they always made, so a macro is one of two things, a lambda
  list with a body or a function of a form, and `expand` in eval.c looks
  which. A macro of MACROLET cannot use the variables of the function it
  is written in, where the evaluator let it. MACRO-FUNCTION is there since
  0.0.149 and gives a function that calls the macro, not the macro's own
  code, so nothing lists the instructions of a macro. The boot with a collection
  at every safe point now compiles each form that tools/stress.txt types
  under the collector, compiler and all, which nothing did before, and is
  quicker all the same: emulated on the Mac it takes 61 s, where it took
  110 s before M14a and 133 s after. On CI it took 127 s of its 600, in a
  run of five and a half minutes of its fifteen, where the runs of M14a
  took seven to nine minutes and that boot 215 to 328 s; a start from the
  files spends 3 s there on the two files and 1.1 s on the world.

- Applications. An application that fails, in its file as it is loaded or
  later, says so on the console, which is the serial port while the windows
  have the screen: its window goes, or never comes, and nothing on the
  screen says why. The launcher loads a file in the thread of the
  application, and LAUNCH waits for the window, so a click on a name in the
  list holds the pointer still for as long as the file takes to load, a
  hundredth of a second under a hypervisor and some tenths where the
  machine is emulated. The packages of an application are the ones that
  were not there before its file was loaded: a file that another thread
  loads at that moment is counted with it, and a file that adds to a
  package that was there leaves that behind when it is unloaded. Unloading
  deletes packages and nothing else: a function that the file defined in
  COMMON-LISP-USER stays, and so does whatever of the application something
  else still holds, a thread that it started for one. An application is
  installed with the whole name of its file, `/clara/editor.lisp`, and on a
  machine without a disk that has a driver the file is the one that the
  handoff read, as it was at boot. There is no list of what an application
  needs: a file that leans on another has to load it. The windows that an
  application had open do not come back with a saved world, though whether
  its file was loaded does. Nothing but the pointer opens the launcher's
  list, moves a window or closes one; Alt and Tab is the window manager's
  one key.
- The editor. A text is strings in the heap, one to the line, and a
  character that is typed makes a new string of its line: a line of many
  thousands of characters is slow to type in, and a file of many megabytes
  does not fit. There is no undo. What is looked for is found forwards,
  at Enter, a letter in either case, and one place at a time (0.0.65,
  "Finding" above, with the issues for each). A file is
  read and written as its lines: one that does not end in a new line has
  one after it was saved, and whether its lines ended in a carriage return
  as well is kept only because the carriage return stays in the line, where
  it shows as a box, as a tab does. A name is typed whole, with nothing to
  complete it, and nothing says that a file is open in another window. The
  forms of Ctrl-E are read from a copy of the text and evaluated in a thread
  of their own, which the editor looks at every 20 ms; what they print goes
  to the console, and while they run every key but Ctrl-C is dropped. The
  line of an error is the line where the form begins, found by passing over
  blanks and comments of the one kind, `;`. The window is the size it was
  opened with, and a line longer than the window is wide moves all rows
  sideways. Left to the keys that the keyboard has: there is no way to the
  start or the end of the text but by pages.
- The file browser. It shows names, and neither sizes nor dates: the
  language's DIRECTORY gives names and nothing else, and the browser asks
  the language. It reads a directory when it comes to it and when it is
  told to, and does not notice what is written meanwhile. Every file opens
  in the editor, which refuses what is no text. It makes no directories and
  deletes none, as nothing in the system does yet, and renames nothing
  (issue #105). Since 0.0.61 it lists every volume, and copies and moves
  files, though no directories (issue #188); that a window
  does not notice what was written meanwhile is issue #192.
- Keys. A key that types no character is a code from CHAR-CODE-LIMIT on,
  and whoever is handed codes has to pass over the ones it does not know:
  the console does, for a line, and so do the two applications. The
  function keys and Insert are handed on and nothing uses them. Ctrl and
  Shift change nothing about an arrow. The keypad's keys are their digits
  whatever Num Lock says. At the first prompt and on the serial port a line
  is still edited with Backspace alone (#318); in a window the arrows move
  its cursor since 0.0.79 ("The cursor of a line").
- Windows that keep what happens to them (`:events`) hold up to 1024
  things, and what happens past that is dropped without a word. Such a
  window always has a close box. A program is told of a button that goes
  down or comes up on its inside, and not of the pointer moving there, nor
  of the wheel. A window is the size it was opened with.
- A terminal keeps no memory of what it shows: text that has moved off its
  top is gone, nothing can be marked or copied, and its window cannot be
  drawn again in another size.
- The boot that has a collection at every safe point does its work before
  the world is loaded, when its volume has a file `\clara\stress`: boot.lisp
  again and the evaluator's texts again, in a heap of 270 KiB. What it does
  at the prompt afterwards, a few forms and a line on the keyboard, still
  goes through the whole world at every collection, and so does a session
  that somebody types by hand with `(cl::%collect-every 1)`. The files of
  the world, the console and the drivers and the windows, are never
  evaluated under it but for what those few forms touch.
- The host tests of the two applications. The editor and the browser are
  tested under SBCL on the host's own files, in a directory under /tmp that
  the run makes and deletes: OPEN, PROBE-FILE and DELETE-FILE are SBCL's
  there, and DIRECTORY, which gives pathnames under SBCL, is replaced by a
  function of the tests' (`clara.jaid::*names*`). So the one line of the
  browser that asks the language is tested by the boots alone, and so is
  everything that lisp/boot.lisp does between an application and the file
  system. An application that the launcher loads from its file is tested
  there with files that the tests write; the editor and the browser
  themselves are loaded by the tests, as the other files of lisp/ are.

- Windows. The windows that were open when a world was saved do not come
  back: the window manager starts with one listener, whatever was open.
  One lock is held for everything that is done to the screen, and what a
  window is told is called in the thread of the keyboard or of the mouse:
  a function there that takes long, LAUNCH for one, which waits for the
  application's window, holds that device up. QEMU sends the buttons of
  its mouse through another device than its moves, the tablet, each with a
  thread of its own, so a burst of both from a script can be handled out
  of order; a person is slower than that. A window whose thread ended
  without closing it, one that a thread opened at no launcher's bidding
  and then finished, stays on the screen: its close box closes it, if it
  has one, and CLOSE-WINDOW from anybody. CLOSE-WINDOW is refused to every thread but the
  window's own while that one lives, also where it would do no harm.
  Ctrl-C in a window forgets what was typed ahead of it. The cursor of a
  terminal shows while its thread reads, whether or not its window has the
  focus. What is drawn on the screen itself while the window manager runs,
  by `clara.draw:show` or on the screen as a surface, is painted over when
  a window moves there. The surface that the screen is put together on is
  as large as the screen, page frames side by side, 469 of them for 800 by
  600, and a rectangle that changes is painted from the desk up unless one
  window takes in all of it: how long that takes on a large screen, or on
  a real display, has not been measured. Ctrl-D on the serial port halts
  the machine with its windows open. A world that an older kernel saved
  starts without the window manager, as one from before 0.0.16 starts
  without what draws, and its console and its driver for the keyboard are
  the older ones as well: whether the files of lisp/, loaded at its
  prompt, bring the window manager in has not been tried. A world that was
  saved before 0.0.18 has the window manager of its day, whose launcher
  knows the listener and nothing of applications in files: the editor and
  the browser are on its volume and not in its list. Nor has the window
  manager been tried in UTM, where the keyboard and the tablet of virtio
  have to be added by hand, and neither have the editor and the browser:
  whether Alt and Tab and the arrows arrive there as they do from QEMU's
  monitor is for a person at a keyboard to say.

- Drawing. A surface is one thread's at a time: what drawing is kept to
  and what was drawn on are the surface's own, and nothing locks them, so
  two threads that draw on one surface get in each other's way, and a
  surface that one thread frees while another draws on it is memory that
  is written to after it was given back. The window manager keeps a
  window's surface to the thread that opened the window for that reason.
  What can be drawn is rectangles, outlines a pixel thick, text
  in the console's font and, since M18a, in fonts of outlines at any size,
  pictures of one bit to the pixel that are 62 pixels wide at most,
  pictures in shades, and copies. There are no lines but along a row or a
  column, no curves but a letter's, and no scaling of a picture. A colour
  lets what is under it show through only by the shades of such a
  picture. Text is drawn a glyph to the call of the substrate. A surface is
  page frames side by side, 469 of them for a screen of 800 by 600, and
  needs that many free in a row; it is never made larger or smaller. The
  collector knows nothing of that memory: a surface that nobody holds any
  more keeps its page frames until the machine stops, unless it was freed.
  A pixel that a program keeps in a variable is of the screen it was made
  for, and a world that is saved on one machine and started on another
  whose screen has its colours elsewhere shows the wrong ones. The damage
  of a surface is eight rectangles at most, and then the one around them
  all, so a change in two corners costs a copy of everything between. SHOW
  copies when it is called: nothing waits for the display to be between two
  pictures, there being no such signal from a framebuffer. PIXEL and a copy
  from the screen read the framebuffer, which a real display is slow at.
  The functions of CLARA.UNSAFE that write rectangles look whether the
  memory is mapped, not whose it is. START called a second time in one boot
  leaves the surfaces of the first unusable, with their memory. A world
  that was saved before 0.0.16 has no CLARA.DRAW, and starts without:
  `(load "draw.lisp")` and `(clara.draw:start)` at its prompt bring it in,
  and a world that is saved after that starts it by itself.
- The user manual. What is checked is its transcripts and its lists of
  names. Its prose is not: a sentence that was true when it was written
  stays until somebody reads it again. Three things in it are shown and not
  typed, since a machine answers them in its own way: the boot report, the
  line that says a heap is an image, and the reasons for which an image is
  refused, which are the kernel's words copied by hand. What each function
  of a package takes and gives is prose as well; only its name is compared
  with the files. Nothing in it shows a picture that was drawn, only the
  forms that draw one. The transcripts are typed at AArch64 only. The
  steps for UTM are as they were worked out from its source, and have not
  been followed in UTM itself. The page is one long page, without a search
  and without a place of its own for each function.

- Images. One file is looked for, `\clara\clara.image` on the volume that
  the firmware booted from, and SAVE-IMAGE writes where names are looked up,
  the first volume of the first disk: the two are the same volume as long as
  the boot disk is first on the bus. The firmware reads the image whole
  before the kernel starts, and the kernel copies it into the heap: for a
  moment the machine holds it twice, and a boot takes as long as the reading
  does. An image is as long as the heap, the free blocks in it included,
  since nothing moves: 1.5 MiB where 750 KiB are in use. Whether an image is
  one that this kernel can run is a number in image.c, raised by hand when
  lisp.h changes what an object is in memory; nothing notices when that is
  forgotten. An image from the other architecture is refused although most
  of a world would run there. A world that was saved in a state that does
  not start, with CAR redefined for one, starts like that at every boot
  until the file is deleted from outside, in the firmware's shell or on the
  host: there is no key to hold that says "from the files". The files of
  `\clara` are read at every boot and stay in memory, also when the world
  came from an image, for the boot at which an image is refused and for
  LOAD; without them and without an image the kernel panics, there being no
  world to start. An event comes back with the count it had. What a driver
  held when the world was saved, page frames and the registers of its
  device, is forgotten and not given back, which is right for another boot
  and means that a START called a second time in one boot still leaves the
  first one's behind.
- Disks. The block device of virtio was the one disk with a driver, and
  a disk of USB is the second since 0.0.85: UTM's drive has to be on its
  VirtIO interface, and with NVMe the machine boots and sees no disk; a
  machine that starts from a drive of USB was not tried (issue #351).
  One request is under way on a disk at a
  time, and whoever made it waits with the disk's lock: there is no queue
  of requests, and nothing is read ahead or kept. A disk that leaves a
  request unanswered for ten seconds (`clara.disk:*patience*`) is asked
  nothing more until the machine starts again, the request being still in
  its queue. A sector is 512 bytes; a disk that would rather be asked for
  larger blocks is not asked what it would like. Nothing tells a disk to
  put what it holds back on its platters: the driver does not ask for
  that part of virtio, and a device then has to have written what it
  answers for, which QEMU's does. A disk that arrives, leaves or changes
  its size while the machine runs is not noticed.
- lisp/virtio.lisp gives a device one interrupt for all its queues, asks
  for what its driver names among the bits 0 to 31 and for nothing else a
  device offers (no indirect descriptors, no event index, no packed
  queues), never tells a device to hold its interrupts back, and does not
  look at the bit by which a device says that it has to be started
  afresh. A device from before version 1 is refused, and so is one that
  insists on what was not asked for.
- Files. FAT is the one file system. Names
  are looked up on the first volume that START found, in the order of the
  disks on the PCI bus: the kernel does not know which disk it was booted
  from, and with the boot disk first on the bus, as QEMU and UTM have it,
  that is the ESP. Another volume is reached by binding
  `clara.fat:*volume*`, or, since 0.0.61, by a name that says its number,
  `"2:/mine.lisp"`; one
  that START did not find is refused. A
  name has no `.` and no `..` in it. Letters match whatever their case as
  far as ASCII goes, where FAT means every alphabet; a short name outside
  ASCII is in an alphabet that the volume does not name, and shows as
  question marks. An entry's dates and its marks for hidden and system
  files are not read: the `._` files that macOS leaves on a volume show
  like any other. Every lookup reads its directories from the disk again,
  whole, and of the table eight sectors are held. A file is read whole,
  into page frames side by side, so a file larger than the largest run of
  free frames cannot be read, and there is no reading from the middle of
  one. Of a volume's tables the first is read, or the one the volume
  names; a table of partitions of the newer kind is taken as it is, its
  checksums unread and its second copy unused; partitions inside an
  extended partition of the old kind are not looked for. What a volume
  says of whether it was left in order is not read.
- Writing files. A file is written whole, from page frames that hold all of
  it: there is no writing at the end of a file or in its middle, and a file
  that takes the place of another needs room for both until its entry has
  changed, all but a world that is saved, which goes where the one before
  it was when there is no room for both (0.0.55, above). Directories are
  found and not made, and nothing is renamed; a file is copied, whole,
  since 0.0.61, and moved by a copy and a delete. There is no clock, so
  every file is of the first of January 1980. A
  volume is not marked as in use while it is written to, so nothing tells
  whoever mounts it next that a write was cut short; what is left then is
  clusters that belong to no file, for a program that mends volumes to give
  back. A free cluster is looked for from where the last search ended, an
  entry of the table at a time, and of the table eight sectors are held and
  written back to every copy when the next eight are wanted. The count of
  free clusters that a volume of the kind 32 keeps is kept in step when it
  is there, and not looked at. A short name is made of the letters of ASCII;
  any other letter becomes a `_` in it, and a name in small letters that
  would fit a short name gets a long one, where other systems set two bits.
- Files in the language. Since 0.0.177 the name of a file is a
  pathname, and since 0.0.178 a stream can be of bytes and says where
  it is ("Pathnames" and "Bytes, and where a stream is", above). What
  is still open:
  - OPEN opens for reading or for writing, and not for both. `:if-exists`
    knows `:error`, `:supersede`, `:append` and NIL, and
    `:if-does-not-exist` `:error`, `:create` and NIL (#544).
  - A stream to read from has the whole file, read when it was opened.
    A stream to write to keeps what it is given, in memory, until CLOSE
    makes the file of it. A stream of bytes takes them one at a time
    (#545).
  - There is no FILE-WRITE-DATE, FILE-AUTHOR or
    ENSURE-DIRECTORIES-EXIST (#543).
  - DIRECTORY knows `*` in the last part of its pattern only (#541).
  - PROBE-FILE gives the last part of a name as the disk has it and the
    directories as they were asked for, so one file has several
    truenames (#547).
  - LOAD looks on the disk first: a file in the root of the volume with
    the name of a boot file takes its place.
- The disks of `make test`. A machine boots from build/boot-<name>.img,
  which tools/mkdisk.py makes of build/esp for every first boot: a volume of
  the kind 32 behind a GUID partition table for x86_64, one of the kind 16
  behind a table of partitions of old for AArch64, and one of the kind 12
  that is the whole disk for AArch64 with GIC version 2. A second boot gets
  a copy of the disk that the first one left. They take 12 to 36 MiB each,
  some 170 MiB of build/ after a run. tools/mkdisk.py is this repository's
  own reading of the format, like lisp/fat.lisp: what keeps the two honest
  is the firmware, which boots from the one and reads what the other wrote,
  the host's checker, fsck_msdos on macOS and fsck.fat on Linux, and by hand
  the image that macOS makes, which `make image` still needs macOS for. The
  second disk is build/scratch-<name>.img, a mebibyte of zeroes that
  tools/boottest.sh makes anew for every boot, for sectors that are
  nobody's. A session cannot show all of a directory: on the image that
  macOS makes there are `._` files beside the others, and the session has to
  pass there too. `make run-*` boots from build/disk-<arch>.img, which is
  made again when build/esp has something newer: a world that was saved
  there starts again at the next run, and is gone after the next build.
- The evaluator's self-test must not come near the file system, since
  its texts are evaluated again from the prompt with a collection at
  every safe point, where finding one file is thousands of calls. So
  what OPEN, PROBE-FILE and DIRECTORY do without a file system, on a
  machine without a disk, is only looked at by hand.

- A device interrupts by message or not at all. One whose interrupt is a
  line cannot be heard: which line goes where is written in the DSDT, in
  a bytecode the kernel has no interpreter for, so the pins of the I/O
  APICs stay masked. MSI-X is what the PCI code knows, and plain MSI is
  not. There are 32 interrupts for devices, and one that was handed out
  is never given back. With an ITS: the kernel takes a device's number
  there to be its bus, device and function, which the IORT table could
  say otherwise and is not read; a device has 32 events, 16 devices can
  have any, and every event goes to the one processor. Of several GICv2m
  frames the first is used. The trigger mode that ACPI gives for the
  timer's interrupt is still not applied.
- GIC version 2 stays (it was to be decided at M8). Its GICv2m frame is
  how a device interrupts under Apple's hypervisor too, where the GIC is
  of version 3, and the emulated boot with version 2 is the only one that
  takes that way on CI, which has no hypervisor: without it the frame
  would go untested there.
- No interrupt arrives for a character on the serial port. The timer's
  tick takes in what the port holds, so a character waits up to 10 ms,
  and what arrives meanwhile has to fit in the UART's FIFO: 16
  characters on the PL011, or 32, by its revision, and 14 on the 16550
  as it is set up. QEMU holds the rest back; a real serial line would
  lose it. What has been taken in and not read waits in 256 bytes, and a
  Ctrl-C behind more typing than that is not seen until some of it has
  been read.
- CLARA.UNSAFE. A write to memory that is mapped read-only is a fault
  that stops the machine; only an address where nothing is mapped is
  caught and made an error. `memory-64` reads and writes all 64 bits
  since 0.0.158; before, it gave an error for a value that does not fit
  in a fixnum, 62 bits and a sign, and a driver read such a register as
  two halves. `map-memory` maps a device where it is, so one
  whose registers lie at 64 TiB or above cannot be mapped: those are the
  heap's addresses, and on x86_64 the lower half of the address space
  ends at 128 TiB anyway. The firmware puts 64-bit registers that high
  when the processor has 47 or more bits of physical address, and no
  machine at hand has. What was mapped stays mapped, and nothing checks
  that an address belongs to a device, only that it is not memory.
- The PCI bus. Only the first range of buses of segment 0 is looked at.
  The addresses of a device's registers are the ones the firmware gave
  it, and a device the firmware left without any has none; nothing sizes
  a base address register. Bridges lead where the firmware numbered the
  buses. A device that arrives or leaves while the machine runs is not
  noticed. Registers behind I/O ports are told apart and not used.
- Keyboards and pointers. The keys type what a keyboard of the United
  States has on them, and nothing else can be chosen. Alt, the arrows
  and the function keys type nothing. At the first prompt a line is still
  edited with Backspace alone (#318); in a REPL window the arrows left and
  right move its cursor since 0.0.79. Caps Lock has no light: the queue that would carry it
  to the device is not set up. A mouse's wheel is ignored. The pointer is
  drawn by the window manager, and by nothing while that does not run. Every device
  costs a Lisp thread, a megabyte of stack and 644 KiB. `clara.input:start`
  is for the boot: called again, it opens the devices afresh and leaves
  the old threads and their memory behind.
- The console reads the keyboard ahead of the serial port: what is typed
  on both at once is not read in the order it was typed. Its cursor is a
  bar in the two lowest rows of a cell, and when it sits on a character,
  after a carriage return, it takes those rows of the character with it
  when it goes.
- The machines of `make test` have a virtio keyboard, mouse and tablet
  (tools/run.sh, `INPUT=`). The boot volume is a virtio disk with
  `bootindex=0`, which the firmware goes by whatever its variables in
  build/vars-<arch>.fd remember: a device ahead of the disk on the bus
  used to send the firmware to its own shell until that file was
  deleted, and no longer does. The boot test's keyboard is QEMU's
  `sendkey`, 0.1 s a key, and a line for it has to fit the 64 events of
  the device's queue.

- One Lisp thread at a time has the runtime, and gives it up only at a
  safe point or to wait. The evaluator comes to a safe point at every
  call and every GO, and nowhere else: a function in C that takes long
  holds every Lisp thread up meanwhile, the collector with them, and
  neither Ctrl-C nor `destroy-thread` stops it: the LENGTH of a list that
  leads back into itself still runs for good. A second processor would
  be of no use to Lisp as it is.
- The Lisp threads take turns of one tick in the order they asked, with
  no priorities, like the substrate's. A Lisp thread costs a megabyte of
  stack and 644 KiB for the evaluator whatever it does, and
  `make-thread` is an error when the machine has no such memory left.
- A thread is not stopped and not interrupted in the middle of the
  cleanup of an UNWIND-PROTECT: that waits until the cleanup is done. So a
  cleanup that never ends, one that waits for what does not come, makes a
  thread that nothing stops.
- A lock that a thread holds when it ends stays held. A lock cannot be
  taken twice by its holder, there is no wait for one with a limit, and
  there are no condition variables: an event does for what they would.
  `join-thread` on a thread that failed or was stopped signals a plain
  ERROR. The thread that reads from the console cannot be destroyed.
- The collector no longer stops the world, the runtime being one
  thread's at a time. `thread_stop_the_world` and the safe points of
  kernel/thread.c are still there and run in the thread self-test at
  every boot; nothing else calls them. They can go, or stay for what
  does not evaluate.
- A stream takes strings and gives lines, a file's as well, and a file
  that is written is strings until it is closed. There is no
  `read-char`, no `read` from a stream and no `with-input-from-string`
  (issue #390), no `*error-output*` or `*terminal-io*` (issue
  #389), and `write-string` takes no `:start` and `:end`.
  (All of these are here since 0.0.152 and 0.0.153: "A stream gives
  characters and forms" above.)
  `*query-io*` is there since 0.0.91 ("Where a question is asked"
  above), as the stream of the terminal itself. Everything that prints
  makes a string first, and
  a string stream keeps every string it was given until it is asked for
  them. DEFINE-CONDITION takes `:report` since 0.0.77 ("What the printer
  asks about", above), and what it says is made when the condition is
  made (#302); a condition of a type that has nothing to say prints as
  its type and its slots.
- HANDLER-CASE is the one way to handle a condition. There is no
  HANDLER-BIND, no restart and no debugger, and a clause names a type by
  its name and not as `(or ...)`. An error that nothing handles ends the
  evaluation and is printed. WARN does not look whether what it is given
  is a WARNING. Of the substrate's own errors, the ones a program is
  likely to tell apart have Common Lisp's types; Ctrl-C is
  CLARA:KEYBOARD-INTERRUPT; every other is a plain ERROR.
- What the language does not have yet, and refuses where it could be
  misread. LOOP has its
  keywords since 0.0.99, and goes through the symbols of a package
  since 0.0.192. DEFSTRUCT has its options since 0.0.100, and the ones
  that make a structure a list or a vector since 0.0.179; the type of
  a slot is read and not held (#420). `&environment` is there
  since 0.0.156 and `(declare (special ...))` since 0.0.157 ("A macro
  can ask where its form stands" above). Hash tables are there
  since 0.0.98, but for what says how large one is (#425, there since 0.0.196). What is
  simply not there (`macro-function` is there since 0.0.149, `progv`
  since 0.0.157 and pathnames since 0.0.177): the
  functions on strings beyond `make-string`,
  `string=`, `string-equal`, `string-lessp`, `subseq`, `string-upcase`
  and `string-downcase`, and since 0.0.89 STRING-TRIM and its two
  relations ("The ends of a string" above), and since 0.0.97 the
  twelve comparisons of strings, each with a part of either string
  ("The comparisons of strings" above). `string-upcase` and `string-downcase` take no
  `:start` and `:end`, and they, `char-upcase` and `char-downcase` know
  the letters of ASCII (issue #205). What kind of character a character
  is can be asked since 0.0.90, with the nine functions from
  ALPHA-CHAR-P to DIGIT-CHAR ("What kind of character a character is"
  above), of the letters and the digits of ASCII (issue #382);
  CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR are there since
  0.0.170. MAKE-STRING takes `:initial-element` and
  refuses `:element-type`, and MAKE-ARRAY a length or a list of one,
  `:initial-element`, and since 0.0.105 `:fill-pointer` and
  `:adjustable` ("A vector that grows" above; `:initial-contents`,
  `:element-type`, more than one dimension and a string that grows are
  #424);
  what is wrong with an argument of either is said
  under the name of its function in C, `%MAKE-STRING` and `%MAKE-VECTOR`,
  and a length that is no length is called an index there.
  FORMAT has its directives since 0.0.62 (lisp/format.lisp, "The
  directives of FORMAT" above), the ones for numbers with a fraction
  since 0.0.108, and the pretty printer's since 0.0.180 (#201). A time is taken apart since
  0.0.63 (DECODE-UNIVERSAL-TIME and GET-DECODED-TIME, "The clock" above),
  in whole hours of a time zone (issue #209, done in 0.0.312) and
  without daylight saving
  time (#208), and not put together: ENCODE-UNIVERSAL-TIME is issue #210.
  PARSE-INTEGER is there since 0.0.92 ("The integer in a string"
  above), of the digits of ASCII (issue #382), and Y-OR-N-P and
  YES-OR-NO-P since 0.0.93 ("Questions" above).
  The functions on sequences take a list, a string or a vector since
  0.0.81 ("Strings and vectors where a list went" above), and
  CONCATENATE joins any of them since 0.0.146 ("CONCATENATE joins
  sequences of any kind" above). FIND, POSITION and COUNT, each with its -IF and its
  -IF-NOT, and SEARCH have all their keyword arguments since 0.0.82,
  REDUCE all five since 0.0.106, and REMOVE with its two since 0.0.127,
  which brought the functions that were not there, each with all of
  its own: ELT, COPY-SEQ, FILL, REPLACE, MISMATCH, the SUBSTITUTEs, the
  DELETEs, REMOVE-DUPLICATES, STABLE-SORT and MERGE ("The functions on
  sequences that were not there" above). MAKE-SEQUENCE is there since
  0.0.128 and MAKE-LIST since 0.0.129. MEMBER, ASSOC and ADJOIN take
  `:test` and `:key`, and EVERY and SOME take several sequences since
  0.0.151, with NOTANY and NOTEVERY. MAP and MAP-INTO are
  there since 0.0.102. SUBSEQ of a list gives what the list has of
  a part that it has not all of (issue #330). SETF knows the places
  that boot.lisp lists with DEFSETF, the ones DEFSTRUCT adds, and
  every name from CAAR to CDDDDR since 0.0.130. `eq` and `eql` are one
  function. The twelve comparisons of characters take any number of
  them since 0.0.169. A file in lisp/ that needs what is not here loads
  under SBCL and not here: only a boot tells.
- What `#+` and `#-` leave out still has to be syntax that the reader
  knows, apart from its symbols, numbers and characters, which are
  passed over, and since 0.0.131 a number after a `#` that takes none,
  the items of a `#3(`, the colons in the name of a `#:`, a dot and a
  comma with no backquote around it. A `#<` is refused there, as in
  SBCL.
- Packages can be made, used, exported from and deleted. USE-PACKAGE and
  UNUSE-PACKAGE are there since 0.0.150, and IMPORT, SHADOW, UNINTERN
  and the nine others of #498 since 0.0.167. No function offers a
  restart for two symbols of one name (#532);
  `export` does not look whether the name is taken in a package that uses
  this one (#534, done in 0.0.310); and nothing stops `(defun car ...)`
  from replacing CAR.
- Letters fold to upper case in the reader, and the printer tells the two
  cases apart, for ASCII only: `é` stays as it is where SBCL makes `É` of
  it. A character has one of the ten names in read.c, or `U+` and its
  code point.
- The console in Lisp writes a character at a time, some forty calls of
  the evaluator for each, and its lock is taken once for every string. It
  draws its cells with CLARA.UNSAFE and a pixel of its own making, and not
  with lisp/draw.lisp: a terminal in a window does, a row of characters to
  the call.
  It has one colour. It scrolls by copying every row of pixels up, and
  so does the substrate's console since M7: that reads the framebuffer,
  which a real display is slow at. When the kernel reports a fault while
  the screen is the Lisp console's, it clears the screen first, not
  knowing where that console left off; and whatever else the substrate
  prints meanwhile goes to the serial port alone.
- Ctrl-C that is typed right behind the end of a line can reach the
  evaluator before the console has read it: the line is given up as it
  should be, without the `^C` that shows it. A condition that comes all
  the way out of the listener starts the listener again, and what was
  typed of a form so far is lost.
- READ-FROM-STRING writes its whole string out as UTF-8 for the reader,
  into page frames, every time it is called, and the listener calls it
  once for every form and once more for every line of a form that is
  not finished: a form of very many lines is read in time that grows
  with the square of them.
- lisp/host/ is a stand-in, not the machine. Under SBCL a thread is
  preempted anywhere, memory is 4 MiB at one address, nothing is mapped
  read-only, and the Lisp is all of Common Lisp. The host tests say that
  the console and the listener do what they should with the bytes and
  the pixels; whether the interpreter runs them is for the boot to say.
  The names in boot.lisp are checked there by reading the file as text:
  a definition counts when its line begins with `(defun ` or its like.
  The kernel's own texts are evaluated before the console is loaded, so
  the console and the listener have no self-test at boot but the
  session.
- CI has SBCL 2.6.0, the Mac 2.6.10, and the Ubuntu 24.04 container that
  stood in for CI on the Mac until 0.0.44 has 2.2.9 (CI was never of that
  release: "A page frame that the firmware reads"). The stress boot, a
  collection at every
  safe point, takes 18 s on the Mac, two minutes there when AArch64 is
  emulated, and between two and five on CI, 132 s to 294 s on four runs of
  nearly the same kernel, of the ten that the boot test gives it. With the
  window manager in the world (0.0.17) it is 19 s on the Mac, two and a
  half minutes in the container, and 331 s on CI, where the kernel before
  took 227 s. It grew
  with the world, since each of those collections went through the whole
  heap. Since 0.0.18 the kernel makes them before the world is loaded,
  34 000 of them in a heap of 270 KiB, when the boot volume asks for it,
  and that boot is 15 s on the Mac, 100 s in the container and 145 s on
  CI, whatever is added to the world; a text in the kernel's self-test that goes round a
  thousand times still costs seconds there, since every call of a function
  in Lisp is a safe point, FORMAT's among them.
- lisp/font.lisp and kernel/font.c hold the same glyphs, one for each
  console, from the one generator.

- An integer is as long as it needs to be since 0.0.158 ("An integer is
  as long as it needs to be" above): a fixnum of 63 bits, or a bignum
  in the heap. A division of two integers that does not come out even
  is a ratio since 0.0.159 ("A division that does not come out even
  gives a ratio" above). Floats are
  there since 0.0.94 ("Floats" above), with the four sums, the
  comparisons, FLOOR, TRUNCATE, MOD, REM, ABS, FLOAT and FLOATP. What
  else a float is given to has an issue each: SQRT, EXP, LOG, SIN, COS,
  TAN and a power with a float in it are there since 0.0.95, and RANDOM
  since 0.0.96; the arcs and the hyperbolic functions (#415, there
  since 0.0.182), what
  takes a float apart (#406, there since 0.0.181),
  `*READ-DEFAULT-FLOAT-FORMAT*` (#408) and
  SLEEP (#409). ROUND, CEILING and the four that give a float are there
  since 0.0.174, the constants since 0.0.168, and a field of an
  integer's bits since 0.0.173. The other functions for numbers that #412
  listed are there since 0.0.148. FORMAT writes a
  number with a fraction since 0.0.108.
- The evaluator's limits. A function can call itself about 2700 deep on
  x86_64 and 3460 on AArch64, on the Lisp thread's megabyte of stack,
  less 48 KiB that the evaluator leaves for the reader, the printer and
  an interrupt; then, or when the 65536 slots of the value stack are
  full, it is the error "the stack is full". 8192 special variables
  bound at once, 20 values, 64 keyword arguments in a call, 255 bytes in
  the text of an error. Lists still nest 64 deep at most for the reader
  and the printer (`LISP_DEPTH`).
- The printer stops after 65536 objects, with three dots, which is what
  ends a list that leads back into itself. With `*print-circle*` true
  such a list is written with labels and has an end (0.0.229, #439). Nine of the other printer variables are here since 0.0.155
  ("The printer goes by its variables" above), and the pretty printer's
  five since 0.0.180 ("The pretty printer" above).
- The reader refuses `#.`, `#nR`, `#*`, `#C`, `#P`, `#S` and `#n=`, and a
  vector inside a backquote. (A vector inside a backquote is read since
  0.0.217, "A vector inside a backquote" below.)
- DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER, DEFCONSTANT, LAMBDA,
  MULTIPLE-VALUE-BIND and HANDLER-CASE are special forms here and macros
  in Common Lisp, so MACROEXPAND-1 leaves them as they are.
- The collector goes through the whole heap every time, and no Lisp
  thread runs meanwhile, so its time grows with what is in use; nothing
  has measured it.
  Nothing moves, so free memory is in pieces: a short free block serves
  only an object that fits it, and the heap gives page frames back to
  the kernel only from its end, where one object that stays keeps the
  heap as long as it is.
- Making an object never collects, so memory can still run out for good
  inside a function in C, between two safe points, and then the kernel
  panics. The evaluator stops a computation when a collection leaves
  less than a sixteenth of the machine's memory, and MAKE-ARRAY, FORMAT
  into a string and string concatenation look before they make
  something large. What remains is a function in C that makes very many
  small objects at one go: APPEND with lists of millions, for one.
- The collector has room for 4096 objects that wait to be looked into.
  When more wait, a vector of that many things for one, it walks the
  heap to find the rest, once more for every time the room runs out.
- A macro whose function changes the form it was given can leave the
  evaluator with a list in its hands that the collector has freed: a
  form is held through the function it belongs to, not by itself.
  Common Lisp leaves that undefined; here it can end in a fault.
- The values of the last form and the last exit stay where the
  collector finds them until others take their place: some twenty
  objects that can live longer than they have to.
- Every word of an object that goes into a free block is read first, to
  see that nothing has written there since the collector freed it.
- kernel/lisp/self-test.lisp, a file with a mistake in it, is on every
  boot volume, because the evaluator's self-test loads it at every boot.
- NREVERSE of a list makes a new list, MAPC makes one and drops it, and a function
  with keyword parameters looks its keywords up by name at every call.
  How fast the interpreter is has not been measured.

- The first megabyte of RAM is never handed out or mapped. Frame 0 would
  look like a failed allocation, a null pointer has to fault, and x86 needs
  memory below 1 MiB to start the other processors, which this roadmap does
  not do yet.
- The allocator finds free frames with a linear scan of its bitmap, lowest
  address first. A long run on a fragmented machine reads the whole
  bitmap, and there is no way to ask for an aligned run, such as 2 MiB for
  a large page.
- The allocator goes by the type of each region in the EFI map and ignores
  the attribute bits; QEMU and UTM set none that matter. `pmm_free` takes
  any frame the bitmap covers that is in use, holes that are not RAM
  included: it trusts its caller.
- The page tables use 4 KiB pages only, about 2 MiB of tables for each GiB
  of RAM, and vm_unmap leaves an emptied table where it is.
- All RAM is mapped writable at its own address, free frames and the
  firmware's leftovers included, so a stray write that lands in RAM is not
  caught.
- The screen is mapped like RAM. A real display wants write-combining (the
  PAT on x86_64, a non-cacheable attribute on AArch64); under QEMU and UTM
  it makes no difference.
- Runtime-services code is mapped as data. Nothing calls UEFI runtime
  services; calling one would need that memory executable.
- Five-level paging on x86_64 is written but has never run: OVMF leaves it
  off, even with `-cpu max`.
- A fault report gives the place as an offset into the kernel image, and
  `llvm-symbolizer` turns that into the name of the function (CLAUDE.md
  has the command). It cannot give the line: the objects carry their line
  numbers in CodeView form, and the link keeps none of it. The report has
  no backtrace either, so it says where the fault was and not how the
  kernel got there.
- Only the processor that boots is set up. The others stay where the
  firmware left them, parked on x86_64 and never started on AArch64. The
  GDT, the TSS, the exception stacks, the interrupt controller's
  per-processor part and the timer are all set up for one. The scheduler
  counts on it: with interrupts off the running thread is alone, and that
  is all the locking kernel/thread.c has. A second processor needs a real
  lock under the queues and a running thread of its own.
- The threads that are ready take turns in the order they became ready,
  with no priorities: a thread that wakes waits for every thread ahead of
  it, a tick each at most.
- Time is a count of ticks, a hundred a second, and nothing finer: there
  is no clock to read between two ticks, and `thread_sleep` comes out up
  to one tick short. On x86_64 the length of a tick is measured once, at
  boot, over a single tick of the 8254, and comes out a few parts in a
  thousand apart from one boot to the next.
- The timer interrupts a hundred times a second whether or not anything
  is waiting for it, because turns and sleeps both hang on the tick. An
  idle machine wakes that often for nothing.
- The console's lock covers one call of kprintf, kputs or kputc. A line
  put together from several calls can be split by another thread's line,
  and `fbcon_set_color` changes the colour for everybody. A handler, a
  fault report and a panic cannot wait, so they print without the lock,
  into the middle of a thread's line or of a scroll if it comes to that.
- On x86_64 an interrupt is handled on the stack of the thread it
  interrupts, so a thread's 64 KiB have to hold the handlers too. On
  AArch64 the handlers have their own stack.
- The exception stacks, 16 KiB each, have no guard page: the spare stack
  for double faults on x86_64 and the handlers' stack on AArch64.
- AArch64 at EL2 stops with a message: the kernel does not know how to
  step down to EL1. QEMU starts there with `virtualization=on`, which UTM
  sets when it emulates AArch64 instead of virtualizing it.
- x86_64 with the local APIC in x2APIC mode stops with a message. The
  firmware leaves that mode off on the machines at hand.
- On x86_64 the timer is measured against the 8254, and the kernel stops
  when there is none. The HPET, the ACPI timer and the time-stamp counter
  are not used.
- A non-maskable interrupt on x86_64 is reported like a fault and stops
  the machine; the pin it arrives on is left as the firmware set it. On
  AArch64 asynchronous aborts (SError) stay masked.
- The handlers do not save the floating-point and vector registers,
  because nothing in the kernel uses them (`-mgeneral-regs-only`), and a
  thread switch moves only what the handlers save. Floats in Lisp did
  not change that: their sums are done in integers (0.0.94, "Floats"
  above; issue #404 is about the processor's own).
- The ACPI tables are read where the firmware put them, and the kernel
  faults if that is not RAM it mapped. Only the XSDT is followed, and
  there is no interpreter for the bytecode in the DSDT, which is where a
  machine describes how its devices' interrupt lines are wired.
- QEMU's hvf has no GIC version 2, which is why `make test` boots AArch64
  a second time, emulated.
- None of M4 to M12 has been booted in UTM itself. UTM runs AArch64
  under hvf with GIC version 3, four processors and 4 GiB, and that was
  checked with Homebrew's QEMU 11 from the disk image; UTM brings QEMU
  10.0 and a display device of its own. Whether its machine takes
  messages through a GICv2m frame, as Homebrew's does under hvf, or
  through an ITS, is not known; the kernel drives both. UTM gives a
  machine a USB keyboard, mouse and tablet, for which there is no driver:
  the roadmap had it that UTM provides virtio's, and it does not unless
  they are added by hand, `-device virtio-keyboard-pci` and
  `-device virtio-tablet-pci` among the machine's QEMU arguments
  (README.md). Without them, and without a serial device, there is
  nowhere to type. Its drive has to be on the VirtIO interface for the
  kernel to see a disk, and to save a world on it.
- The console has glyphs for ASCII only (kernel/font.c), and so has
  whatever is written in its cells: a terminal, the editor and the file
  browser. A character outside it takes one cell, with the font's sign
  for a glyph it does not have. The fonts of outlines (M18a) have Latin,
  Greek and Cyrillic letters, and nothing draws in them yet where text is
  typed.
- A string takes 32 bits for every character, whatever the characters
  are.
- On AArch64 `arch_early_init` switches the PL011's FIFOs on, and leaves
  the rest of the UART as the firmware set it up.
- The handoff does not give back a memory-map buffer that turned out too
  small, or the pages of a boot file it failed to read: a few pages, at
  most once per boot.
- When ExitBootServices fails for good, the handoff says so through the
  firmware's console, which the specification no longer promises will work
  by then.
- CI covers Ubuntu only, 26.04, with clang 21 and QEMU 10.2 where the Mac
  has clang 23 and QEMU 11, another build of the firmware, and fsck.fat
  for the checker of volumes where the Mac has fsck_msdos. Nothing builds
  or boots on macOS except by hand.
  The boot with a collection at every safe point is emulated there, and
  is the longest of the nine.
- `make image` needs macOS (hdiutil), so CI neither builds nor boots the
  disk image that UTM gets.
- site/boot.png, on the website, is build/screen-aarch64-resumed.png, the
  end of the session that a world which was saved answers, as `make
  screenshot` copies it after `make test`, with the version that the
  machine named written into the file. The website is not built from a
  picture of another version than the kernel's, so a change of version
  takes those two commands, and the repository gets a picture of some
  16 KiB with each. The words beside the picture in site/index.html, for
  whoever cannot see it, say what the session's end shows, and are changed
  by hand when tools/resumed.txt ends in another way.
- Where the logo, site/sun.png, came from and under what license is not
  recorded.
- www.claraos.org has no DNS record; only the bare domain reaches the
  website.
- claraos.org has not been verified for the GitHub organization (the Pages
  API shows no protected domain state). Verifying it is what stops someone
  else from claiming the name on GitHub Pages if the site is ever switched
  off.
