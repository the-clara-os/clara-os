# The milestones M0 to M21

The full text of each milestone entry of [ROADMAP.md](../../ROADMAP.md), as it was written at that time.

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
