# Rules: Objects and the heap

This file has the rules for work on this part of ClaraOS: tagged objects, object layouts, the heap, the collector, a full heap, images of the heap (save and restore).

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Objects and the heap" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- Images (kernel/lisp/image.c, `clara:save-image` in lisp/boot.lisp). A
  world that was saved comes back as its heap and nothing else, so
  whatever a file in lisp/ knows of the machine it learns in its START,
  never in a DEFVAR's first value, which is evaluated once, in the world
  that is saved: START forgets what it knew, does not give back what it
  held, since that was another boot's, and is called at every boot,
  image or not. A change to what an object is in memory, to the tags, to
  `enum lisp_type`, to a struct of lisp.h or to `lisp_roots`, raises
  `FORMAT` in image.c in the same change, or an older image is taken for
  a heap that it is not. (An image is started by the system that saved it
  and by no other since 0.0.26, and every build is another system, so the
  number matters for an image that is carried to another build by hand
  and for nothing else; it is raised all the same.) So does a change to what code for the processor
  leans on, since a world holds its code: the order of the words of
  `struct lisp_machine`, what the functions that it names take and give,
  the numbers of machine.h, and how such code begins and what it keeps
  in which register (lisp/native.lisp, entry.S). A row can go anywhere in `lisp_primitives` and
  in the table of special forms: an image finds its functions in C by
  their names, so it is a name that must not change, and a function that
  is taken out makes older images refused. A new word in an object that
  holds an address of the kernel's is cleared in `settle`. To try an
  image by hand: `tools/boottest.sh <arch>`, then
  `NAME=<arch>-resumed DISK=build/boot-<arch>.img SESSION=tools/resumed.txt tools/boottest.sh <arch>`;
  `SPOIL=1` changes a byte of the image first, and `EXPECT=` is a line
  that the boot report has to have: give it with `SPOIL=1`, since a
  spoiled world that is resumed all the same shows only in answers that
  make no sense. The boot report says
  `lisp: the heap is an image` or `lisp: clara.image is not resumed:`
  and why; a world that came as an image skips the tests of the reader,
  the collector and the evaluator, which `(cl::%self-test)` at its prompt
  makes up for.
- What a change costs the boot that collects at every safe point is not
  seen where the Mac runs the machine itself: time a collection where it
  is emulated, `(time (dotimes (i 500) (cl::%collect)))` in a session
  with `NO_HVF=1`, on the kernel before and the kernel after, one boot
  after the other. A collection once got a seventh slower with nothing
  in heap.c changed: code that was added elsewhere had moved the
  collector's loop onto another page of the kernel than the function it
  called for every word, and QEMU's emulator pays for a call across a
  page (`llvm-nm build/esp/EFI/BOOT/BOOTAA64.EFI` has the addresses).
  Those calls are written into the loops since (`words_of`, `reach`,
  heap.c). When that boot is slower and the heap is not that much
  larger, look there before anywhere else. It came again with 0.0.90
  (issue #334): 884 bytes more of kernel/lisp/builtin.c put the end of
  a page into the middle of the collector's walk of the heap, and a
  collection was a tenth slower, emulated, since a loop whose code lies
  in two pages is slower there as a call across a page is. So
  `look_into_the_waiting` and `lisp_collect` have an alignment that
  keeps each of them within one page, for as long as they are no longer
  than it (heap.c): `llvm-nm -n` on the two kernels says where they
  begin and how long they are, and they are looked at after a change to
  that file. The 500 collections are the steady figure, within a boot:
  the next 500 of the same boot take as long. From one boot to the
  next they do not, 2,140 to 2,280 ms for one build on 2026-12-06 and
  2,440 to 2,540 in the table of issue #385, so two builds that are
  less than a twentieth apart are held against each other with seven
  boots of each or more before anything is written of it (issue #451
  was opened on five and closed on fifteen). That boot
  itself differs by 15 seconds of 300 from one run to the next on the
  Mac, so two builds are held against each other with several boots at
  once, each in a tree of its own, where they see the same weather.
  And when their lines agree on the collections that the texts took,
  `texts once more in`: until 0.0.117 a boot could stop collecting
  after the text that breaks a loop from the keyboard, and was shorter
  by what it was spared (issue #443), so a kernel older than that is
  held against a newer one by boots whose lines agree. It came a third
  time with 0.0.159, and no page had anything to do with it: the
  sixteenth type of object made the compiler write the collector's
  switch over the types as a jump through a table of addresses, and the
  emulator looks every such jump up. 300 collections took 1,870 ms
  where they had taken 1,430, and the boot a quarter longer, with
  nothing of that where the Mac runs the machine itself. How long an
  object is comes from a table since (`g_extent`, heap.c). After a new
  type, or a change to that file, `llvm-objdump -d` on the kernel must
  show no `br` between `lisp_heap_init` and `lisp_cons`.
- The Lisp runtime is kernel/lisp/, and lisp.h is its interface: the
  comment at its top says what a Lisp value is. In C a value is a `lisp`,
  one tagged word. Look at the tag (`lisp_is_cons`, `lisp_is_symbol`,
  `lisp_is`) before making a pointer of it: `lisp_as_cons` and its like
  check nothing. Every object comes from `lisp_alloc`, and
  `lisp_object_words` is the one place that knows how long an object is:
  a new type gets a name in `enum lisp_type` before LISP_FREE, a case
  there, its tag in `object_of` (heap.c), and a count in the census line
  of lisp.c. Every word after its header has to be a Lisp value, as it
  is for every type but strings and double floats, or the collector has
  to be told otherwise where it looks into an object
  (`look_into_the_waiting`).
- The collector (heap.c) runs at the evaluator's safe points, and where
  a function calls `lisp_collect` (the next rule has those places). It
  runs nowhere else: making an object never collects. So the runtime's
  C code may keep
  objects in local variables while it makes others, and nothing in
  kernel/lisp/ may come to a safe point (a call of `lisp_apply`,
  `lisp_eval` or `lisp_call`, or a wait) while it holds an object that
  nothing else points to: after the call the object is gone, freed by
  this thread or by another. The reader takes its text whole for that
  reason, and the functions that wait (thread.c) hold nothing but their
  arguments. A value the substrate has to find again belongs in
  `lisp_roots`, every word of which is a Lisp value, and not in a static
  variable; what the
  evaluator keeps is listed in `lisp_eval_roots`, and a static lisp
  added there has to hold a Lisp value at all times, also when it means
  nothing.
- From 0.0.287, two types of place call `lisp_collect`.
  - The first is the place where the exit of a STORAGE-CONDITION ends
    (issue #491). `lisp_exit_over` (eval.c) collects there. Its callers
    are `sf_handler_case`, the record of a handler in the machine
    (vm.c), and `top_level`. Each caller has the condition on the value
    stack or in `lisp_values`. A new place where an exit ends calls it
    also. Before the call, that place puts its objects where the
    collector finds them.
  - Do not move this collection to "the next safe point". A clause
    that is a constant comes to no safe point. Compiled code that
    calls only functions in C comes to none. An object that the
    program makes before the collection lies at the end of the full
    heap.
  - The second is a top level between two forms (issue #538). It calls
    `(cl::%collect-between)`. The listener and the debugger call it.
    LOAD does not (#671).
  - `lisp_collect` does nothing while a thread is away in a long sum
    (`lisp_heap_hold`). The collection comes at the first safe point
    after the sum is back. A function that calls `lisp_collect` cannot
    be sure of the collection.
- An object that a program makes while the heap is full lies at the
  end of the heap. The heap stays that long while something holds the
  object. When the heap stays long after a full heap, first find what
  holds its last object. Put a line in `sweep` that prints the last
  objects with a mark, and a line in `reach` that prints what reaches
  them. On 2026-12-23 these two lines found three holders in one hour:
  - The list of the values in `/`. The listener made it before the
    collection.
  - The variable of a clause in the compiled `answer`. Compiled code
    keeps a variable until its function returns. lisp/listener.lisp
    sets the variable to NIL.
  - Short free blocks. The walk of the heap listed them with the
    highest address first. `free_run` puts each block at the end of
    its list now.

  tools/memory.txt has the check. After each full heap, the heap at
  the next prompt is as short as it was.
- When the collector, the allocator or a fault report says that freed
  memory was used (`LISP_FREED`, 0x7deaddeadded, is what a freed word
  holds), something kept an object across a safe point. `(cl::%collect)`
  in a text of the self-test puts a collection where it is wanted, and
  `(cl::%collect-every 1)` has every safe point collect, which is what
  tools/stress.txt types: run it with
  `SESSION=tools/stress.txt NAME=stress tools/boottest.sh aarch64`.
- The listener collects between two forms when the forms made a
  quarter of the bytes in use (`(cl::%collect-between)`,
  lisp/listener.lisp, issue #538). The debugger does the same. A new
  top level that holds nothing of the form before calls it also.
