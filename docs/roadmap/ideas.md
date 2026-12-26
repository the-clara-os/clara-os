# Ideas for the tools and the infrastructure

These items were in ROADMAP.md until 0.0.350. No issue has them.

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
