# Rules: Objects and the heap

This part of ClaraOS is the tagged objects, their layouts, the heap, the collector, a full heap, and heap
images (save and restore).

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Objects and the heap" of `DESIGN.md` has the decisions.

## Images (`kernel/lisp/image.c`, `clara:save-image`)

- **Learn the machine in START, never in a DEFVAR.** A saved world comes back as its heap and nothing else.
  A DEFVAR's first value is evaluated once, in the world that you save. So a file in `lisp/` learns what it
  knows of the machine in its START. START is called at every boot, image or not. START forgets what it
  knew and does not give back what it held, because that belonged to another boot.
- **Raise `FORMAT` in `image.c` when the memory shape changes.** Raise it in the same change. This covers
  what an object is in memory, the tags, `enum lisp_type`, a struct of `lisp.h` and `lisp_roots`. If not,
  an older image is taken for a heap that it is not. Since 0.0.26 only the system that saved an image
  starts it, and each build is another system. So the number matters only for an image that you carry to
  another build by hand. Raise it all the same.
- **Raise `FORMAT` also for a change to what processor code leans on.** A world holds its code. This covers
  the order of the words of `struct lisp_machine` and what the functions that it names take and give. It
  covers the numbers of `machine.h`. It covers how such code begins and what it keeps in which register
  (`lisp/native.lisp`, `entry.S`).
- **A package or file rename needs no new `FORMAT` (issue #100).** `lisp_image_load`
  (`kernel/lisp/image.c`) already refuses an image whose `image->system` differs from `clara_system`, and
  a rename changes the system's source digits. So an older image is refused by its system name, not by
  `FORMAT`.
- **Names of C functions must not change.** An image finds its C functions by their names. So a row can go
  anywhere in `lisp_primitives` and in the table of special forms. When you take a function out,
  older images are refused.
- **Clear in `settle` each new word of an object that holds a kernel address.**
- **Try an image by hand.** Run `tools/boottest.sh <arch>`, then
  `NAME=<arch>-resumed DISK=build/boot-<arch>.img SESSION=tools/resumed.txt tools/boottest.sh <arch>`.
  `SPOIL=1` changes a byte of the image first. `EXPECT=` is a line that the boot report must have. Give
  `EXPECT=` with `SPOIL=1`, because a spoiled world that resumes all the same shows only in answers that
  make no sense.
- **Read the boot report for the image state.** It says `lisp: the heap is an image`, or
  `lisp: clara.image is not resumed:` and the reason. A world that came as an image skips the tests of
  the reader, the collector and the evaluator. Type `(cl::%self-test)` at its prompt to run them.

## Speed of the collector on the GC stress boot (`heap.c`)

- **Time a collection where the machine is emulated.** The Mac with its own hypervisor does not show what
  a change costs the GC stress boot. In a session with `NO_HVF=1`, run
  `(time (dotimes (i 500) (cl::%collect)))` on the kernel before and the kernel after, both at the same
  time, each in its own tree.
- **The time of 500 collections follows the heap in use, about one to one.** Measure the heap in use
  (`(cl::%room)`, size minus free) before you look for a cause in the layout. The names of the variables
  added 8.0% to the heap and 8.7% to the time, with the collector at the same addresses (issue #729).
- **When the GC stress boot is slower and the heap is not much larger, look first at calls across a page.**
  QEMU's emulator pays for a call across a page of the kernel. New code elsewhere once moved the
  collector's loop onto another page than the function that it called for each word. A collection got a
  seventh slower with no change in `heap.c`. Those calls are now written into the loops (`words_of`,
  `reach`). `llvm-nm build/esp/EFI/BOOT/BOOTAA64.EFI` has the addresses.
- **Keep `look_into_the_waiting` and `lisp_collect` in one page each.** In 0.0.90 (issue #334),
  `kernel/lisp/builtin.c` grew by 884 bytes. A page end then fell into the walk of the heap. An emulated
  collection was a tenth slower, because a loop whose code lies in two pages is slow there. So the two
  functions have an alignment that keeps each in one page, while each is not longer than a page
  (`heap.c`). After a change to `heap.c`, run `llvm-nm -n` on the two kernels to see where they begin and
  how long they are.
- **Compare two builds that are less than a twentieth apart with seven boots of each or more.** Do this
  before you write anything about it. The 500 collections are steady within a boot: the next 500 of the
  same boot take as long. From one boot to the next they are not. One build took 2,140 to 2,280 ms on
  2026-12-06, and the table of issue #385 has 2,440 to 2,540. Issue #451 was opened on five boots and
  closed on fifteen.
- **Run the boots of two builds at the same time.** On the Mac the GC stress boot varies by 15 seconds of
  300. So run several boots at once, each in its own tree, where they see the same weather.
- **Check that the lines agree on `texts once more in`.** Until 0.0.117 a boot could stop collecting after
  the text that breaks a loop from the keyboard. That boot was shorter by what it did not collect (issue
  #443). So compare a kernel older than 0.0.117 with a newer one only by boots whose lines agree on the
  collections that the texts took.
- **After a new type or a change to `heap.c`, `llvm-objdump -d` on the kernel must show no `br` between
  `lisp_heap_init` and `lisp_cons`.** In 0.0.159 the sixteenth type of object made the compiler write the
  collector's switch over the types as a jump through a table. The emulator looks up each such jump. 300
  collections took 1,870 ms where they had taken 1,430, and the boot took a quarter longer. The Mac with
  its own hypervisor showed none of it. The length of an object now comes from a table (`g_extent`,
  `heap.c`).

## Values and objects (`kernel/lisp/lisp.h`)

- **`lisp.h` is the interface of the runtime.** The Lisp runtime is `kernel/lisp/`. The comment at the top
  of `lisp.h` says what a Lisp value is. In C a value is a `lisp`, one tagged word.
- **Look at the tag before you make a pointer.** Use `lisp_is_cons`, `lisp_is_symbol` or `lisp_is` first.
  `lisp_as_cons` and its like check nothing.
- **A new type of object.** Each object comes from `lisp_alloc`. `lisp_object_words` is the one place that
  knows the length of an object. A new type gets a name in `enum lisp_type` before LISP_FREE and a case in
  `lisp_object_words`. It also gets its tag in `object_of` (`heap.c`) and a count in the census line of
  `lisp.c`.
- **Each word after the header is a Lisp value.** This is true for each type but strings and double floats.
  For another exception, tell the collector where it looks into an object (`look_into_the_waiting`).

## The collector (`heap.c`)

- **The collector runs only at the evaluator's safe points and where a function calls `lisp_collect`.**
  The section "Places that call `lisp_collect`" has those places. Making an object never collects.
  So the C code of the runtime may keep objects in local variables while it makes others.
- **Hold no unreferenced object across a safe point.** A safe point is a call of `lisp_apply`, `lisp_eval`
  or `lisp_call`, or a wait. Nothing in `kernel/lisp/` may come to one while it holds an object that
  nothing else points to. After the call the object is gone, freed by this thread or by another. For this
  reason the reader takes its text whole, and the functions that wait (`thread.c`) hold only their
  arguments.
- **Keep a value that the substrate must find again in `lisp_roots`, not in a static variable.** Each word
  of `lisp_roots` is a Lisp value.
- **A static `lisp` in `lisp_eval_roots` always holds a Lisp value.** `lisp_eval_roots` lists what the
  evaluator keeps. A static `lisp` that you add there must hold a Lisp value at all times, also when it
  means nothing.

## Places that call `lisp_collect` (since 0.0.287)

- **The end of the exit of a STORAGE-CONDITION (issue #491).** `lisp_exit_over` (`eval.c`) collects there.
  Its callers are `sf_handler_case`, the record of a handler in the machine (`vm.c`), and `top_level`. Each
  caller has the condition on the value stack or in `lisp_values`. A new place where an exit ends calls
  `lisp_exit_over` also. Before the call, that place puts its objects where the collector finds them.
- **Do not move this collection to "the next safe point".** A clause that is a constant comes to no safe
  point. Compiled code that calls only C functions comes to none. An object that the program makes before
  the collection lies at the end of the full heap.
- **A top level between two forms calls `(cl::%collect-between)` (issue #538).** The REPL and the
  debugger call it (`lisp/repl.lisp`). It collects when the forms made a quarter of the bytes in use.
  LOAD does not call it (#671). A new top level that holds nothing of the form before calls it also.
- **A start ends with one collection (`lisp_main`, `kernel/lisp/lisp.c`).** Do not remove it. A start
  drops objects, and the fonts let go of the glyphs that a saved world came with (`clara.type:start`).
  Without the collection, the first application that loads its file makes its functions at the end of the
  heap. The heap then stays that long, and the power boot of the kernel that checks itself has no room
  to save the world.
- **`lisp_heap_hold` delays the collection.** `lisp_collect` does nothing while a thread is away in a long
  sum. The collection comes at the first safe point after the sum is back. So a function that calls
  `lisp_collect` cannot be sure of the collection.

## A full heap

- **Find the holder of the last object.** An object that a program makes while the heap is full lies at
  the end of the heap. The heap stays that long while something holds the object. So when the heap stays
  long after a full heap, find what holds its last object. Put a line in `sweep` that prints the last
  objects with a mark, and a line in `reach` that prints what reaches them.
  On 2026-12-23 these two lines found three holders:
  - The list of the values in `/`. The REPL made it before the collection.
  - The variable of a clause in the compiled `answer`. Compiled code keeps a variable until its function
    returns. `lisp/repl.lisp` sets the variable to NIL.
  - Short free blocks. The walk of the heap listed them with the highest address first. `free_run` now
    puts each block at the end of its list.
- **`tools/memory.txt` has the check.** After each full heap, the heap at the next prompt is as short as it
  was.
- **`*rows-kept*` NIL means the heap is the limit, not an arbitrary number.** A terminal that keeps every
  row asks `(cl::%heap-room)` once for each 256 rows and caps the kept rows while a megabyte no longer
  fits, so a loop that prints without end cannot fill the heap. The old default, 100000, was an arbitrary
  guard (issue #144). `tools/memory.txt` writes 3000 rows and checks that fewer than 1000 stay kept while
  the heap never fills.
- **After a fill "until a megabyte no longer fits", make no long object in a session.** The room that
  stays is from nothing to a megabyte, and the memory of the machine decides it. A string of 100,000
  characters fitted in the released kernel and not in the kernel that checks itself. An object of 32
  words or fewer always fits (`lisp_heap_room`).
- **A full heap keeps no reserve for HANDLER-BIND, unlike a full stack (issue #434).** A full stack gives
  a HANDLER-BIND function a reserve once, through `take_reserve` (eval.c). A full heap has only what a
  collection frees: the existing STORAGE-CONDITION path, with no separate room set aside.

## Freed memory that was used

- **`LISP_FREED` means that something kept an object across a safe point.** A freed word holds
  `LISP_FREED` (0x7deaddeadded). The collector, the allocator or a fault report can show it.
- **Make collections happen where you want them.** `(cl::%collect)` in a text of the self-test puts a
  collection at that place. `(cl::%collect-every 1)` makes each safe point collect, and `tools/stress.txt`
  types it. Run the GC stress boot with `SESSION=tools/stress.txt NAME=stress tools/boottest.sh aarch64`.
