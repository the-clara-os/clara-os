# ClaraOS: working notes for Claude

Read DESIGN.md and ROADMAP.md first. Work comes from the issues of the
repository (Julio, 2026-11-22: "I want to transition into issues based
work"): `gh issue list` says what is open. One session is one slice, and a
slice is an issue, the one that Julio names, or a part of it when it is too
large for a session: say which, build it, finish with `make test` green on
both architectures, bump the patch version, update ROADMAP.md, and open the
pull request. Julio reviews and merges it.

Pull requests (Julio, 2026-11-12: "feel free to create the PR straight away
in github"). Work on a `julio/<topic>` branch off main. Never `git commit`
here: commits must be signed, and the local key needs Julio at the
keyboard. `python3 tools/api-commit.py <message-file>` sends the working
tree to GitHub as one commit that GitHub signs, creating the branch there
if needed, and moves the local branch onto it. Then `gh pr create --base main`
with a title in his style, `feat(m3): Virtual Memory`, and a body that says
what changed, how it was checked, every decision that departs from the
roadmap, and `Closes #N` for each issue that it settles, so that the merge
closes it. Never merge, and never push to main. The pull request is built and
booted once more on Ubuntu (.github/workflows/ci.yml), in several jobs at
once: watch that run with `gh pr checks --watch`, and the slice is not
finished until it passes. The ruleset on main requires one check of it,
`build-and-boot`, before a merge: the job that waits for all the others.

Writing (Julio, 2026-12-10, after reading the website and the README:
"EVERYTHING is written in this weird passive voice. I want everything
written in an active voice", and "Written material is supposed to be
engaging to the reader, in this case humans"). People read what you write
here: the README, the website, the manual, commit messages, pull requests,
issues, ROADMAP.md entries and the messages the system prints. Write all
of it for them.

- Use the active voice. Name who or what acts and let it act: "ClaraOS
  reports the fault", "Run `make test`", "You can save the world with
  `(clara:save-image)`". Say "you" to the reader.
- Call a thing by its usual name: "the GC stress boot", "USB hubs", "open
  issues". Don't describe it with a clause in its place ("the boot that
  collects at every safe point", "what hangs from a hub", "what it left").
- Keep one idea to a sentence. Split a sentence that grows a third
  "which" or "and what".
- Open with what the thing is and why a reader would care. Then use
  headings, short paragraphs, lists and code blocks. Never leave a screen
  of unbroken prose.
- Keep a commit or pull request title under 70 characters and make it
  name the change, in Title Case after the prefix: `feat(lisp): Add
  FORMATTER and WITH-STANDARD-IO-SYNTAX`. When one pull request settles
  several issues, name what they have in common, not every piece. The
  body says what changed, why, and how you tested it, in short paragraphs
  or bullets. A pull request with one commit lands on main under that
  commit's own headline, so write the first line of the message file for
  tools/api-commit.py the same way.
- Most of this file, DESIGN.md and ROADMAP.md still have the old voice.
  Don't imitate it. When you change a passage, rewrite that passage in
  the new voice.
- The manual has the new voice since issue #479. Keep it there: a
  sentence has 25 words at most, no semicolon and no contraction, and a
  heading names its topic. The `id` of a heading does not change.
- The title of a ROADMAP.md entry names the change (issue #481): "USB
  hubs", not "What hangs from a hub". The milestones page shows it.
- A message that the system prints (issue #482): when you change an
  area, rewrite the messages of that area in the new voice. Change the
  sessions (tools/*.txt), the transcripts of the manual and the host
  tests that show them in the same pull request. Do not rewrite the
  messages of an area that the change does not touch.

Cost: `tools/session-cost.py` adds up what the day's Claude Code sessions in
this repository have cost, at list prices; run it when a slice is finished
and report the figure. The money goes on context, not on tool calls: every
message sent after five idle minutes re-sends the whole conversation at full
price, so start each slice in a fresh session instead of continuing a long
one. Before a large slice, say what it is likely to cost.

Build with `make` (Homebrew's llvm and lld under /opt/homebrew/opt when they
are there, otherwise clang and lld-link from the PATH; `LLVM=` and `LLD=`
name other directories). `make test` runs the host tests of the Lisp
files under SBCL (`make host-test`, a minute and a half), then boots both
architectures headless under QEMU, twenty-five boots in some ten minutes,
types a session at each kernel, and saves what each screen shows to
build/screen-<name>.png; look at those images when a change touches the
display. `make run-aarch64` and `make run-x86_64` open a QEMU window with
serial on the terminal; `make image` produces the UTM disk.

Rules:

- C11 freestanding with `-Werror`; no libc; never `long` (LLP64 targets).
- Architecture-specific code only under kernel/arch/<arch>/. Everything else
  must compile for both targets.
- Hardware and firmware table layouts follow the specification; cite it when
  a number is not obvious.
- Every observable change prints something on serial; tools/boottest.sh
  greps the serial log for the kernel's last line. A line of the boot
  report stays under 100 characters, the width of the screen under QEMU.
- Small readable code over frameworks. Abstract after the second
  architecture works, not before.
- `kprintf` and `panic` are checked by the compiler like printf: 64-bit
  values are `%llu` and `%llx`, pointers are `%p` with a `void *`. A
  field is as wide as the format says, whatever the width (issue #243):
  `console_selftest` in tools/host/machine.c holds eighteen fields to
  what they have to print, under the sanitizers (`make sanitize`), and
  a new directive gets a row there.
- kernel/font.c is generated. Change tools/bdf2c.py or the font and run
  `make font`; never edit it by hand.
- The version is `CLARA_VERSION` in kernel/kernel.h. Every finished piece
  of work bumps the patch number in the same change, and its ROADMAP.md
  entry records the version, which `make site` holds it to (the website,
  below). Work that leaves the system as it was, a
  page of the website or a document, bumps nothing, and its entry names
  the issue: the number is the system's, a new one is published as a
  release at the merge (below), and every machine that is told to upgrade
  would take a system that differs from its own in the name alone. The
  picture on the website goes with a new version
  (Julio, twice on 2026-11-17, about a caption that named an older version
  than the page: "this text is still out-of-sync with the version we're
  on"): after the last `make test` of the change, `make screenshot` makes
  site/boot.png of build/screen-aarch64-resumed.png and writes the version
  into it, and `make site` stops when the picture is of another version
  than the kernel's. When tools/resumed.txt ends in another way, or types
  something else into the REPL's window, the words beside the picture
  in site/index.html, its `alt`, are changed by hand.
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
- A driver is a file in lisp/ like the console: it finds its device among
  `(clara.pci:devices)`, maps registers with `clara.pci:map-registers`,
  asks for its interrupt with `clara.pci:message-interrupt` (a message of
  the device's table, or the one message of a device that has no table),
  shares
  memory from `clara.unsafe:allocate-memory` with the device, and has a
  thread that waits for the interrupt's event. A virtio device goes
  through lisp/virtio.lisp. lisp/host/tests.lisp has a PCI bus and a
  virtio device of its own making (`attach-bus`, `add-input`): a new
  driver gets its device there, and its registers are not readable until
  the driver has mapped them, as on the machine. The host machine refuses
  what the kernel refuses, an address that is not a multiple of the
  access and a value that does not fit.
- tools/run.sh gives every machine a virtio keyboard, mouse and tablet
  (`INPUT=` for none, `INPUT="-device ..."` for others; `UTM=1` for the
  USB controller, tablet, mouse and keyboard and the sound card of
  Intel's that UTM gives a machine, below), and its boot
  volume as a virtio disk with `bootindex=0`, which is what the firmware
  boots from whatever build/vars-<arch>.fd remembers. A boot that ends at
  the firmware's `Shell>` means the firmware did not find that disk. The
  disk is a file that tools/mkdisk.py makes of build/esp, a FAT volume of
  any of the three kinds behind either table of partitions or none
  (`--fat`, `--table`): build/disk-<arch>.img for `make run-*`, made once
  and kept from then on, with whatever the kernel wrote to it; and for a
  boot of the tests build/boot-<name>.img, new every time. Run by hand
  without `DISK=`, tools/run.sh works on the first of those: it gives the
  machine a newer build as a second disk, which the system on the disk
  takes as it starts (upgrades, below), so the disk that Julio runs from
  is another system afterwards. Give it `DISK=` and a file of the
  session's own, or use tools/boottest.sh, which always does. In another
  worktree build/ is another directory, and nothing of his is touched.
- `WORK=file` gives a machine a second disk, the user's own (the manual,
  "A disk of your own"): tools/run.sh puts it in front of the other
  arguments, which is behind the boot disk and the keyboard and pointers
  on the bus, since names are looked up on the first volume there. It
  makes no such file and stops when there is none. tools/boottest.sh
  takes `WORK=` like `DISK=`: the machine gets a copy,
  build/work-<name>.img, which the next boot of that machine can be given
  and which the host's checker looks at with the boot volume. `make test`
  clears the variable (`test: export WORK :=`), so a work disk that the
  environment names stays out of it, and gives one to the manual's two
  boots, where the manual's section is typed. A disk of either kind that
  is open on the Mac, in the Finder, is ejected by tools/run.sh before
  QEMU is started (`release`), because QEMU does not start with one and
  says only that it failed to get a lock. hdiutil lists an open file as it
  was named when it was opened, so the script asks whether that is the
  same file (`-ef`) and does not hold the names against each other. No
  boot of `make test` comes that way: after a change there, try it by
  hand with a scratch disk in /tmp, opened with `hdiutil attach`, and
  never with a disk of Julio's that is mounted.
- Disks and files. lisp/disk.lisp is the driver for virtio's disks, and
  for the disks of USB (below, under USB):
  sectors of 512 bytes, into and out of page frames, one request at a
  time. A request that a device has is never given up: `ask` makes it
  and waits for its answer in the cleanup of an UNWIND-PROTECT, where a
  thread is neither stopped nor interrupted, since the device writes
  into memory that the thread gives back as it leaves, and an answer
  that nobody took is taken by the next request for its own (issue
  #174). Whatever else hands a device memory and waits does the same,
  as `clara.usb:in-turn` does. The host tests cannot show it: under
  SBCL a cleanup can be cut short, so the test is a step of
  tools/session.txt, which stops and interrupts a thread at the moment
  when the queue has a request that is not answered.
  lisp/fat.lisp reads FAT volumes on them, and hands the language
  its two functions with `clara:provide-files`; OPEN, LOAD, PROBE-FILE
  and DIRECTORY are in lisp/boot.lisp and ask those. Whatever a function
  there takes from `clara.unsafe:allocate-memory` it gives back on every
  way out, with UNWIND-PROTECT, and whatever looks at a volume's table
  holds the volume's lock. Whatever looks a name up takes its volume from
  `the-volume`, which it hands the name, since a name can say its volume
  (below, under volumes), and which gives `clara.fat:*volume*` for a name
  that does not, and only when START found it:
  a user binds that variable to a second volume, and a world that was
  saved can hold a volume of an earlier start, with a disk and a page
  frame that are no longer its own. The host tests have the other side:
  `add-disk` makes a disk of a vector of bytes, which can fail, take its
  time, lose its interrupt or say nothing, and which fails the run when
  it is asked in the wrong way, given memory that was not handed out, or
  (`vdev-watch`) asked without a lock; `make-fat-volume` lays a tree of
  files out as a volume of any kind, with its files in pieces, back to
  front, or wrong in the ways its options say, and `make-disk` puts
  volumes behind a table of partitions. A new case of what a disk can
  hold is a row or an option there. `clara.host:allocated-pages` before
  and after says whether page frames were kept. The boot volume of a
  boot is a real disk, and the session writes files to it; the disk for
  writing sectors that are nobody's is the last one,
  build/scratch-<name>.img, which tools/boottest.sh makes anew for every
  boot. `DISK=file tools/boottest.sh <arch>` boots a copy of that disk,
  so the file itself is never written to: `DISK=build/claraos.img` is
  the image that `make image` makes, a GUID partition table and a volume
  of the kind 32, and both sessions have to pass there as well: macOS
  puts `._` files beside the others, so a session shows a file or a
  pattern, not a whole directory.
- Writing files (lisp/fat.lisp). A file is written in an order that a
  machine can stop in at any moment: its bytes into free clusters, then
  the table, in every copy, then the entry in its directory, and only
  then are the clusters of the file that was there before given back.
  Whatever changes the table does it inside `with-table`, which takes
  what is held of the table to the disk at the end and lets go of it when
  something fails, and with the volume's lock. After every boot
  tools/boottest.sh has the host's own checker look at the volume
  (fsck_msdos on the Mac, fsck.fat on Linux), and the host tests have
  `inspect-volume`, which reads a volume's bytes without the file system
  and says what is out of order: a new way of writing gets a round there,
  and the test of a disk that stops at each request in turn says whether
  the order still holds. What a test puts on a volume as dirt must not
  look like the name of a volume, bit 3 of the byte at 11: a directory is
  read past those.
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
- Room for a world (issue #140; DESIGN.md, Images). Every file is
  written beside the one that it replaces (`put-file` in lisp/fat.lisp),
  and a world is the one file that goes where the one before it was when
  the volume has no room for both (`write-image`, which is what
  `clara:save-image` writes through): the older world's entry and
  clusters go first, and a stop before the newer one has its entry
  leaves a machine that starts from its files. Nothing else may be
  written that way: a file that is half there is worse than one that is
  not written. When there is no room even so, nothing is touched and the
  error has the two sizes, to a tenth of a mebibyte, the one rounded up
  and the other down so that they never read the same. `finish` in
  lisp/system.lisp adds how the machine is stopped without saving, which
  is said nowhere else at that moment. To fill a volume at a prompt,
  `clara.unsafe:allocate-memory` and `clara.fat:write-file` (tools/power.txt
  does it, and leaves half a world's room, or takes nothing when the
  volume has less than that free already, as the disk of the kernels that
  check themselves often has: issue #380); to make a world larger than
  what is left, a string in a variable, and NIL there again makes it
  small, since an image is made after a collection. The numbers of such a
  message differ from machine to machine, so a session asks for its end
  and not for all of it. The host tests have a volume of 400 clusters for
  the same (`world-of`, `world-on`), and a disk that stops at every
  request of a save, both ways. Their machine has 4 MiB of memory, so
  no world there is larger than that, and a volume of the kind 32, which
  is 33 MiB at the least, is never full for one: what such a volume
  keeps of its free clusters (`note-free`) is held to account by the
  host's checker after the boots that fill a volume on x86_64. macOS's
  checker ends well when that count is all that it would change, and
  says `Fix?`; tools/boottest.sh takes the question for a finding.
- LOAD is Lisp since boot.lisp defines it, over two functions in C:
  `%load`, the boot files, and `%load-text`, a text with a name. `%load`
  takes a name with `/clara/` before it as well, since those are the files
  of that directory: an application's file is found on a machine with no
  disk to read. A text
  of the evaluator's self-test must not reach the file system (PROBE-FILE,
  DIRECTORY, OPEN with a name that could be there): the texts run again
  with a collection at every safe point, and one lookup would take
  minutes on CI.
- The compiler (lisp/compiler.lisp) and its machine (kernel/lisp/vm.c).
  A compiled function means what the evaluator makes of its forms, and
  that is tested, not hoped: `compiler_selftest` (lisp.c) has every text
  of `evaluations` compiled and run at every boot from the files, and what
  comes back has to be the evaluator's answer. So a change to the
  evaluator, to builtin.c or to boot.lisp that gets a row in `evaluations`
  is tried compiled by that row; a text that has to differ once it is
  compiled goes into `compiled`, with what it gives then; and what only
  makes sense with a compiler, COMPILE and its kin, a function of one kind
  calling one of the other, goes into `compilations`, which the evaluator
  is given once the compiler is loaded. A new special form in eval.c gets
  a converter in `*special-forms*` and a generator, with the same count of
  parts: the host tests hold the two tables against each other. The texts
  are gone through four times at such a boot: by the evaluator; compiled
  by the compiler while the evaluator still walks it; compiled by the
  compiler once it has compiled itself and boot.lisp (`new_world`); and
  compiled and then translated, so that the processor runs them itself
  (`native_selftest`), with `compilations` in the last three. A text of
  `compilations` whose answer is another once it is translated, a listing,
  has a row in `translated`. So a text leaves nothing behind that
  the next round trips over: one that gives a function of the system's
  another meaning puts the old one back in an UNWIND-PROTECT.
- A compiled world. Once lisp/compiler.lisp has said that it is there
  (`clara:provide-compiler`), EVAL compiles the form it is given and LOAD
  every form that it reads (`lisp_eval_form`, eval.c), so whatever is
  typed or loaded is the machine's. `lisp_evaluate` in C is still the
  evaluator: the texts of the self-test go to it, so `(defun ...)` in a
  text of `compilations` makes a function that is walked, and `(eval
  '(defun ...))` a compiled one. lisp/boot.lisp and lisp/compiler.lisp are
  loaded twice when a machine starts from the files, walked and then
  compiled, the compiler first, so every form at the top of those two
  bears being evaluated twice: what lasts is in a DEFVAR, and nothing
  there adds to what the first load made, a PUSH onto a list, a counter.
  While compiler.lisp is loaded the second time the compiler is partly
  walked and partly compiled, and each definition has to work with either
  kind of every other. A file of the world is never walked: it is
  compiled a form at a time as it is loaded, so a macro stands before the
  first function that uses it, as in any file that is compiled. When the
  world is loaded, `new_world` goes through the heap and panics if a
  function or a macro is left that the evaluator would walk
  (`lisp_heap_functions`): something that the first load of one of the
  two files put into a table and the second did not replace, or something
  that is held from outside the heap, on the value stack, in the bindings,
  in `lisp_values` or in `g_unwind`. An exit that is over leaves nothing
  in `g_unwind`: the collector looks there, and a clause that stayed held
  on to its function and to all that the function's symbols lead to.
- EVAL and LOAD take the forms at the top level one at a time since 0.0.265
  (issue #627). These are the forms of a PROGN, an EVAL-WHEN with
  `:execute`, a LOCALLY, a MACROLET and a SYMBOL-MACROLET, and the expansion
  of a macro. `evaluate` in lisp/compiler.lisp does it for the two, and
  `top-level-parts` says which forms a form holds.
  - `evaluate` compiles each form inside its MACROLET, SYMBOL-MACROLET and
    LOCALLY forms again (`wrapped`). A form of the four types that is not
    correct goes to the compiler whole, and fails in its usual words.
  - `evaluate` itself calls the code of a form. A function between the two
    puts a frame into each backtrace, and the debugger entries of
    tools/session.txt count the frames.
  - `%compile-top-level` in lisp/boot.lisp has the same steps for
    COMPILE-FILE. A change to the steps of one is a change to the two.
  - The entries for EVAL are in tools/language.txt, which SBCL also answers.
    The entry for LOAD is in tools/session.txt, after the entry for a
    compiled file of form 1. It loads a source, the same source with
    `:print`, and its compiled file.
- A macro that compiled code makes is a function of the kind LISP_MACRO
  whose code is a compiled function of the whole form and of the
  environment that the form stands in (`convert-expander` in
  lisp/compiler.lisp, `expand` in eval.c); the evaluator's own has a
  lambda list and a body there. The compiled one takes its form apart
  with `destructure-bindings`, which is told who is doing it, for what an
  error says: the words are the ones of `bind` in eval.c, and the texts of
  `evaluations` about macros hold the two to one answer.
- MACRO-FUNCTION (lisp/boot.lisp) gives a function of a form and an
  environment. A macro that compiled code made is one, and so is one
  that `(setf (macro-function name) function)` made: the function is the
  macro's code, with T where the evaluator's own macro has its
  environment (`lisp_make_macro` in eval.c, `OP_DEFMACRO` in vm.c).
  `expand` calls such a macro with the form and the environment of the
  form, and MACRO-FUNCTION gives the same function back
  (`lisp_macro_function`). For a macro that the evaluator made it makes
  a closure that calls `%expand`, a new one at every call. Do not keep
  that closure where a world holds on to it, on a property list or in a
  table: the self-test makes macros while the evaluator still walks
  functions, and `new_world` panics over a walked function that is left.
- An environment, what a macro gets after `&ENVIRONMENT`, is a structure
  of two lists in the shape that the compiler keeps them
  (`lisp_make_environment` in eval.c, `environment` in
  lisp/compiler.lisp): the functions, `(name :MACRO . function)` or a
  function of FLET's, and the variables, `(name :SYMBOL-MACRO . form)`
  or a variable. `lisp_macroexpand_1`, `lisp_macro_in` and
  `lisp_environment` read those lists, so a change to what the compiler
  keeps in `env-functions` or `env-variables` changes the three with
  it. A walked macro finds its environment under its arguments: `expand`
  puts it there and `bind` reads `argv[-1]`, so a new caller of
  `apply_closure` for a macro puts one there too. SETF and RESTART-CASE
  ask for their environment: a macro in lisp/boot.lisp that expands a
  form of its caller's hands MACROEXPAND the environment. What SETF
  knows of a name (`%writer`, `%inside`) holds only where no function
  of FLET or LABELS and no macro of MACROLET has the name: ask `%known`
  and not the property list.
- `(declare (special name))` is in the evaluator an entry of a frame of
  variables whose value is `LISP_UNBOUND`: `lookup_variable` gives NULL
  for it, and the caller goes to the symbol. A special form that binds
  asks `special_declarations` of its body once and hands that to
  `bind_variable`; one that only has a body calls `declarations(body,
  &env)`. A new form that binds does both. In the compiler it is
  `(name . :special)` among `env-variables`, and `bind-name` takes the
  names of `body-specials`. A macro in lisp/boot.lisp that binds a
  variable around a body puts the body's declarations at the binding
  (`%split-body`), as DOLIST, DOTIMES and DO do: the suite asks that a
  declaration there is about the loop's variable.
- `bind` in eval.c takes eight arguments, which is what the registers of
  AArch64 hold. With a ninth the frame of `apply_closure` was 112 bytes
  for 96, and a walked function called itself 3272 deep where it had
  3454 (0.0.157). What `bind` can work out itself, as the list that a
  macro's arguments were spread from, it is not handed.
- Nine names that the standard calls macros are special forms here:
  DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER, DEFCONSTANT, LAMBDA,
  MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and HANDLER-CASE. The standard
  wants a macro definition for each, so the last field of a row of
  `specials` says what MACROEXPAND-1 makes of a form: `AS_ITSELF`
  nothing, `AS_FUNCTION` `(function form)`, which is LAMBDA's, and
  `AS_TWIN` the same form under a second name, the name after a `%`,
  internal in COMMON-LISP. The second name has a row of its own at the
  end of the table, with the same C function and `AS_ITSELF`: give it
  the first name's function object, and MACROEXPAND never ends.
  lisp/compiler.lisp adds the second names to `*special-forms*` where
  the substrate made their symbols, and the host tests hold a second
  name's row against its first name's. A new special form that the
  standard calls a macro gets `AS_TWIN`, a second row, and its name in
  the compiler's list of eight.
- The machine's instructions are a table in vm.c, with the enum above it
  in the same order, and a list in lisp/compiler.lisp, `*operations*`,
  which says for each what it does to the depth of the stack and what its
  operands are; lisp/host/vm.lisp is the same machine a second time, in
  Lisp. A new instruction goes into all of them in the same change, at the
  end, and raises `FORMAT` in image.c: a world that was saved holds its
  code. Code for the processor leaves a new instruction to the machine
  without being told (below), unless it makes a record or binds a special
  variable: then its name goes into `plain-p` of lisp/native.lisp. `check` in vm.c looks at every operand of code before it is made a
  function, by the kinds that the table gives them; it looks at an
  instruction's number before it uses it for anything.
- The instructions from `OP_CAR` on stand for a function in C, each under
  that function's name. One more of them is a row in both tables, a line
  `ONE` or `TWO` in vm.c, the name in the list of lisp/compiler.lisp that
  gives the symbols their `instruction`, and a place in the manual's
  sentence that names them. The line in vm.c says which arguments the
  instruction takes for itself and what it gives for them, which has to
  be what the function in builtin.c gives; anything else it leaves to the
  function (`known:`), which says what is wrong in its own words. It does
  its work only while its bit of `g_original` is set, and
  `lisp_set_function` is what keeps those bits: nothing else gives a
  symbol its function once the evaluator has started, and the host tests
  count the places in the sources that do.
- vm.c keeps what it holds on the value stack, like eval.c, which it
  shares its state with through eval.h: across `lisp_apply` and
  `safe_point` nothing that the collector has to find is in a C variable
  alone. The stress boot has the collector run at every safe point of
  compiled code, so that whatever does is found. A record on the stack is six words that
  the collector takes for values, so an address in one is a multiple of
  eight.
- Code for the processor (lisp/native.lisp, kernel/lisp/native.c, the two
  routines at the end of each entry.S). Translating is the rule
  (`clara.native:*translate*` is true): whatever the compiler makes is
  translated before it is run, and a world is the processor's through and
  through. lisp/native.lisp and the processor's file are loaded right
  after the compiler has compiled itself, as code for the machine; then
  `clara.native:translate-all` goes through the heap for every function
  that the machine still runs (`clara.unsafe:untranslated-code`),
  translates it, its own first, and has every function entered by the
  processor (`clara.unsafe:native-functions`). Nothing has to be done for a
  new file of the world: it is translated a form at a time as it is
  compiled. What must not be is a compiled function in the heap that the
  machine runs once the world is loaded: `new_world` panics at that, as
  it does at one that the evaluator would walk. The machine of vm.c stays:
  it does the instructions that this code leaves to it, it runs what is
  compiled while the variable is NIL, and the texts are run on it twice
  before the translator is loaded.
- What the compiler made is translated an instruction at a time, and an
  instruction is the machine's unless `instruction` or `known` in
  lisp/native.lisp writes it out: `(flush)` and `machine-step` have vm.c
  do that one instruction (`lisp_native_step`), by the piece of code that
  every function has for that behind it (`step-piece`). So a new
  instruction is right there without a line, and gets one only to be
  quick. What is written out does what the case in vm.c does, to the
  word: the same test of the arguments, the same count of values, the
  stack as deep afterwards. Where it finds arguments that it cannot do, it
  goes to the machine (`to-machine`) with the arguments on the stack as
  the machine would have found them, so nothing is changed before the
  last test has passed, and a sum that did not fit is taken back first.
  Every word of the kernel's is reached through :RT, by a number from
  `where`, and never by an address: a saved world's code has to be good
  for a kernel that lies somewhere else.
- A value that the machine would push is not pushed until it has to be
  (`*pending*`): `(:local n)`, `(:const n)` and `(:closed n)` are still to
  be fetched, and `(:reg)`, always the oldest, is in :A and nowhere else.
  An instruction that is written out takes its arguments with
  `arguments`, which brings them into :A and :B and pushes the rest, and
  says `result` when what it made is in :A. Everything else begins with
  `(flush)`. Nothing is pending where two ways through the code meet,
  which is at the instructions that `targets` finds, at a call, at a jump,
  or anywhere that the collector can look: nothing that it has to find is
  in a register across `:call-lisp`, a jump backwards or an instruction of
  the machine's, and :A to :F mean nothing after `:call-lisp`. The three
  functions in C that make an object (`:cons`, `:cell`, `:closure`) are
  no safe point and are called with what is in the registers. A
  comparison whose value only the next instruction wants, a JUMP-IF-NIL
  that nothing else jumps to, is written with it as one (`jump-after`,
  `*taken*`); and an instruction that stands for a function in C does not
  write that it made one value when the next one takes the value off the
  stack for itself (`value-made`): an instruction that reads the count of
  values, or leaves the value where it is, must not be put on that list.
- `machine` in vm.c is the machine three ways: a call from its arguments
  to its return (CALL), and for a call that the processor is in the
  middle of one instruction (STEP) or the way out when an exit is under
  way (UNWIND), each of which says where the code goes on. The place that
  a record names, `pad`, is the number of an instruction to the machine
  and a count of bytes into the code to the processor, which
  lisp/native.lisp writes into the instruction's word (`:word`); wherever
  the machine sets `pc` to one, it sets `landed`. A call of the
  processor's keeps the innermost record and the count of bindings in two
  words after its local variables, when its code makes either, and has
  no such words otherwise (`hidden`, `LISP_NATIVE_HIDDEN`): whoever makes
  such a call's variables, `machine` for a call from C, the code itself
  for a function of required parameters, `lisp_native_arguments` for any
  other, makes those two.
- `struct lisp_machine` (lisp.h) is all that such code knows of the
  kernel. `g_sp`, `g_unwind`, `g_bound`, `lisp_values`, `lisp_attention`
  and `g_original` are words of it under the names they always had. A
  word that the code is to read goes there, into the table of
  NATIVE-LAYOUT in native.c and into the stand-in of lisp/host/vm.lisp
  with the same number: the host tests hold the names of the two against
  each other. The two routines in entry.S take their few numbers from
  machine.h, which native.c holds against the structs.
- The code lies outside the heap (native.c): pieces in a region that is
  mapped to be run, written only by `put`, through the address that a
  page frame has as RAM. The heap's object for a piece is a LISP_NATIVE,
  and the collector's sweep frees the piece with it. What is written is
  followed by `arch_code_written`, or AArch64 goes on running what was
  there before.
- The two processors (lisp/arm64.lisp, lisp/x86-64.lisp) write the
  instructions of the processor that lisp/native.lisp makes up and lists
  at its top. A new one of those is written in both files, and gets a row
  in the host tests with the bytes that LLVM's assembler writes for it,
  for both: `echo 'add x9, x20, #32' | llvm-mc -triple=aarch64
  -show-encoding`, and `-triple=x86_64` with `leaq 32(%rbx), %r10`. How
  long an instruction is must not depend on where a label lies, and the
  first twenty bytes of a function's code are the same count on both
  (`NATIVE_LEAVE`, `NATIVE_FAST`). `sh tools/processor-code.sh arm64
  '(lambda (n) (+ n 1))'` shows what is made of a form, read back by
  LLVM.
- The processor's self-test is `native_selftest` (lisp.c), which runs
  when the language, the compiler and the translator are translated and
  before the rest of the world is loaded: the texts once more, which has
  to make code and has to send the processor into it; a function that
  calls itself and a loop that adds, of which next to nothing may be left
  to C (the answers are right, too, when every call and every instruction
  goes the long way, and then it is no quicker than the machine);
  functions of the machine's and of the processor's that call each other,
  with exits through both, and one of the machine's made the processor's
  with a closure that was made of it before; a loop and a function that
  calls itself, which have to stop for the collector; and at the end as
  many pieces of code in use as before the texts. On the stress boot
  there is a collection before the first fifty safe points that such code
  comes to after a function has been made of what the compiler made
  (`lisp_native_watched`, `lisp_p_make_compiled_function`): the compiler
  is such code too, and would use them up before a text had run. A loop
  without a call has to have one at each of its first fifty turns. A new
  place where code for the processor comes to a safe point gets a
  `watched_native()`. What that boot costs was guessed wrongly three
  times before it was measured (ROADMAP.md, "What a translated world costs
  CI"): to see where its time goes, start it with `NO_HVF=1` and print the
  time whenever build/boot-<name>.log has a new line. A form that is
  typed with a collection at every safe point is translated with one at
  every call of the translator's, which is seconds: tools/stress.txt
  types one translation and compiles its other forms for the machine.
- The way to the machine of an instruction that is written out, when its
  name was given another function, comes back with a value: for a
  comparison that was written with its jump, the jump is made there
  (`to-machine`). Only a text that gives such a name another function
  comes that way, since a comparison of what are no numbers is an error:
  `compilations` has one, which puts the names right with
  `cl::%set-symbol-function` and not with SETF, which is Lisp and
  compares while it expands.
  Under SBCL nothing of it runs: the tests there translate every function
  that the compiler's forms make, for both processors, and look at what
  can be seen without running it.
- A fault in such code says "code that the Lisp world made for the
  processor" where the kernel's would name a place in the image. On
  AArch64 x19 is `lisp_machine`, x20 the top of the value stack, x21 the
  call's local variables, with the function itself in the word under
  them, x22 its constants and x23 NIL; on x86_64 those are r15, rbx, rsi,
  r14 and rdi.
- Four things of the kernel's Lisp that lisp/native.lisp ran into. A file
  of the world is compiled a form at a time, so a DEFVAR has to stand
  before the first function that binds the variable, or the function
  binds a variable of its own and nobody sees the value. A call takes a
  word of the stack for each argument: `(apply #'vector items)` is not
  how a vector of thousands is made. `make-array` fills a vector with 0,
  here and under SBCL, and 0 is true: a vector of flags is made with
  `:initial-element nil`. (Without it every instruction counted as one
  that something jumps to, nothing stayed pending, the code was as long
  as before and every test passed: the host tests now hold the code of
  `fib` to a length.) And a variable that the compiler or the translator
  looks at counts when a form is compiled, which for a form that is typed
  is before any of it runs: `(let ((clara.native:*translate* nil)) (defun
  ...))` translates the function, and a SETQ on a line of its own, or the
  LET around a COMPILE or a LOAD, does not.
- The compiler counts the stack: every `emit` moves `*depth*` by what the
  table says, and `gen` puts it right after a form, whichever way the
  form's branches went. What code says it needs of stack is the deepest
  that got. The kernel's machine believes that; the one under SBCL counts
  the words and fails the run when code needs more, so a new generator is
  tried there first. Where the depth is not known as the code is written,
  the values of a form on the stack, no jump may leave: the forms there
  are converted behind a barrier (`behind`), and an exit from them goes by
  a tag and a record.
- compiler.lisp is in the world, so it is written in what the evaluator
  has, loads under SBCL as it stands, and names nothing of the substrate's
  that begins with a %, but for `cl::%setf-name` in `known-as` and
  `cl::%environment` in `environment`, under `#+clara` (below, under a
  function that SETF writes with; an environment is the substrate's to
  make): what
  compiled code needs done is an instruction, or a function of the
  compiler's own package (`key-tail`). What the
  compiler has to write into a form that it rewrites are three forms of
  its own, `%call`, `%fail` and `%raise`. Under SBCL a macro is expanded by
  SBCL, so the forms of the host tests keep to the special forms, to
  functions, and to the macros whose expansions are plain: WHEN, UNLESS,
  AND, OR, COND, DOLIST, DOTIMES, RETURN, and INCF and PUSH of a variable.
  SETF of anything else, CASE and LOOP with keywords are SBCL's own
  business there. A form in `same` is evaluated by SBCL too, so it cannot
  bind a name of Common Lisp's as a function.
- What DISASSEMBLE writes is in a session and in the manual, and a line
  of a session that begins with two spaces is one that is typed: a line of
  a listing begins with its number.
- `make test` boots twenty-three times. Three machines, x86_64, AArch64 with GIC
  version 3, and AArch64 emulated with GIC version 2, whose files in build/
  are named aarch64-gic2, each from a disk of another kind, and each twice:
  the first boot is typed tools/session.txt, which ends by saving the world,
  and the second, named with `-resumed` at its end, starts from that image
  and is typed tools/resumed.txt. Then each of the three once more from
  that world with the devices that UTM gives a machine (`UTM=1`,
  tools/utm.txt; below, under USB), and a machine of each processor with
  a hub, a keyboard behind it and disks of USB (x86_64-usb, aarch64-usb,
  tools/usb.txt; below, under USB). Then AArch64 two more times for the
  GC stress boot, which is two boots from 0.0.243 (2026-12-21). The
  first words of the file `\clara\stress` select the half:
  - `the evaluator` selects the texts in the evaluator. This is
    aarch64-stress, and its session is tools/stress-evaluator.txt.
  - `compiled code` selects the texts in compiled code and in processor
    code. This is aarch64-stress-code, and its session is
    tools/stress.txt.
  - Other words select the two halves in one boot, as before 0.0.243.
  tools/boottest.sh writes the words into the disk image when `STRESS=`
  has them (tools/mkdisk.py `--stress`). Put a new step of the GC stress
  boot into one half (`more_asked` and `new_world`, kernel/lisp/lisp.c),
  and put its line into the EXPECT of that half in the Makefile. The
  disk of each half is the one that the first AArch64 session left, with two things on it
  for that boot: the saved world with a byte changed, which the kernel has
  to refuse, and the file `\clara\stress`, which tools/session.txt writes and
  which makes the kernel load boot.lisp again and repeat the evaluator's
  self-test with a collection at every safe point, in `new_world`, before
  the rest of the world is in the heap: a collection goes through 270 KiB
  there and through everything later, so that is where a new text of the
  self-test costs least. The texts are then compiled and run once more
  with a collection before the first two hundred safe points that
  compiled code itself comes to in each text, a call of a function in
  Lisp or a jump backwards (`compiler_selftest`, `lisp_compiled_watched`):
  with one at every safe point, that boot took three times as long on CI,
  435 s of its 600, most of it in the texts that call themselves until
  the stack is full. A new place where vm.c comes to a safe point gets a
  `watched()` before it. That boot then has the texts translated and run
  by the processor, with the same done at the safe points of its code.
  tools/stress.txt then types a few forms with the collector still at it,
  one of them on the keyboard. Its first form tells the listener to write
  nothing down (`clara.listener:*record*`): a form that is written into
  `/home/defined.lisp` with a collection at every safe point takes twenty
  seconds where the machine is emulated, and a minute on CI. Each of those forms is compiled under the
  collector, by a compiler that the processor runs, and read by a console
  that it runs: that session is where the processor's code is tried with
  a collection at every one of its safe points in code that nobody wrote
  for the test. One of its forms translates a function there; the others
  are compiled for the machine, which runs them among the processor's. Both lines of the
  boot report are asked for with `EXPECT=`, whose patterns have `;;`
  between them. That boot runs the kernel that is on its disk, which is
  the one the first AArch64 session booted: to try a change there by
  hand, run `tools/boottest.sh aarch64` first and give the stress boot
  `DISK=build/boot-aarch64.img`. Before that one, two boots for what is
  done to a machine and not in it, x86_64-power and aarch64-power, each
  from the disk that its machine's first session left (tools/power.txt,
  below, under shutting down), three for upgrades, x86_64-upgrade,
  aarch64-at-once and aarch64-trial (tools/upgrade.txt, tools/at-once.txt,
  tools/trial.txt), each with the disk of another system beside its own.
  The trial and x86_64-upgrade start from the 300 MiB disks,
  build/grown-aarch64.img and build/grown-x86_64.img. The trial's small
  disk, 25 MiB then and 31 now, has no room for a second system with
  kernels that check themselves: `make test SANITIZE=undefined` failed
  that way on CI when the system grew by two files, and the plain build
  had half a megabyte left there. The 34 MiB disk of the x86_64 boots
  left the upgrade 0.38 MiB more than a kernel wants with those
  kernels, less than the saved world's length varies by, and CI's job
  stopped there once (issue #539). Then come
  one that fetches a signed release of another system by HTTPS from a web
  server on this computer and upgrades to it (aarch64-network,
  tools/network.txt), and two boots for the user
  manual, named manual and manual-again: what the manual shows of the prompt
  is typed at them, one for a machine with two volumes, aarch64-volumes,
  which is typed tools/volumes.txt (below, under volumes), and one for the
  object system, x86_64-objects, in the world that the first x86_64
  session saved, which
  is typed tools/objects.txt (below, under the object system), and one for
  the directives of FORMAT, aarch64-format, in the world that the first
  AArch64 session saved, which is typed tools/format.txt (below, under
  the directives of FORMAT) and after it, in the same session,
  tools/language.txt (below, under what a small language model asked
  for): the Makefile puts the two together in build/. The serial
  port of each is QEMU's standard input and
  output: the log is what the kernel printed, and a FIFO feeds it what the
  session types. QEMU's hvf has no version 2, and UTM uses version 3.
  tools/boottest.sh passes any further arguments on to QEMU, which is how to
  try another machine: `tools/boottest.sh aarch64 -smp 4 -cpu max`.
- The boots of `make test` are in five parts, each a target of its own
  (issue #373, and five from 0.0.243): `make test-x86_64`, `make test-aarch64` and `make
  test-aarch64-gic2` are the three machines, each with its first session
  and every boot after it. `make test-aarch64-stress` and `make
  test-aarch64-stress-code` are the two halves of the GC stress boot, each
  with the first AArch64 session before it for its disk. CI runs each part in a job of its own,
  all five at once, in a tree where nothing but the build has run (below).
  So a part takes nothing that another part made: a boot that starts from
  what another boot left goes into that boot's part, and what a part needs
  of the build is among its prerequisites (the other systems, the stick).
  In the Makefile a boot's line stands once, in a piece (`define`):
  FIRST_X86_64, FIRST_AARCH64 and FIRST_GIC2 are the first sessions,
  AFTER_X86_64, AFTER_AARCH64 and AFTER_GIC2 the boots after them, and
  STRESS and STRESS_CODE the two halves of the GC stress boot. `make test` and the parts are made of the
  pieces, so a new boot goes into the piece of its machine and is in both;
  a new piece is put into `make test` and into a part. `make test` runs the
  three first sessions, then the rest of each machine in turn, then the
  two halves of the GC stress boot: a session that a change broke says so in the first
  minutes, and the first AArch64 session boots once. To see that the two
  still run the same lines after a change there: `make -n test` and `make
  -n test-x86_64 test-aarch64 test-aarch64-gic2 test-aarch64-stress
  test-aarch64-stress-code` differ in what `make test` does before the
  boots and in two more first AArch64 sessions, and in nothing else. make prints a line that comes out
  of a piece on one line, where the recipe has it on several.
- A system and its directory (the Makefile, tools/system.py,
  kernel/system.c, kernel/boot.c). A build has a name, `$(SYSTEM)` in the
  Makefile: the version and eight digits worked out from `SYSTEM_SRCS`,
  which are all the sources of the two kernels and of lisp/. A new kind of
  source that goes into a kernel or onto the boot volume goes into that
  list. The name is in both kernels (`clara_system`) and is the name of
  the directory on the boot volume that holds the system's files, its
  kernels a second time and its `manifest`; the kernel reads its own
  directory and no other. So a path of a system's file has digits in it
  that change with every edit: Lisp asks `(clara.system:system-file
  "boot.lisp")`, a session writes `{{system}}` and `{{version}}`, which
  tools/boottest.sh fills in, and the manual shows such a name only in a
  `<pre>` that nothing types. `/clara/<name>` in LOAD still finds a file
  of the system's among what was read at boot, and an application that is
  installed by a bare name is a file of the system's directory
  (`clara.windows:*application-directory*`). `make build/system-other/stamp`
  makes a second system of the same sources under the name
  `<version>-other`, as build/system-other/esp, for two links; a name that
  begins with `broken` gets a boot.lisp that is no Lisp. The Makefile must
  never have `.SECONDARY:`: with it make does not relink a kernel when
  the system's name has changed, and the kernel then looks for a
  directory that the build did not make. The same happened without it
  when the name went back to one that had been built before, a change to
  a Lisp file that was built and taken out again: the object of that
  name was still there, and older than the kernels. So the name is in
  build/system.name, which is written only when the name is another, the
  object with the name in it depends on that file, and the rule that
  fills the system's directory stops the build when a kernel does not
  name that system. Whatever else is made from the name depends on that
  file too.
- What the handoff does with files (kernel/boot.c), all of it through the
  firmware's file system and before a line of Lisp runs, so that it holds
  when the Lisp does not start. `\clara\starts` counts the starts that did
  not come to a prompt: the handoff writes the count plus one, with a
  number of this start's own behind it, and `clara.system::came-to-prompt`
  deletes the file. After one such start the image is not read
  (`image_passed_over`). `\clara\next` is a system to try: "try <name>",
  which the old kernel's handoff turns into "tried <name>" before it has
  the firmware load and start the new system's kernel in place of itself
  (`start_system`), and into "failed <name>" when it finds "tried" at a
  later start. What Lisp knows of all that is `(clara.unsafe:start-state)`.
  A change there is tried on both architectures, whose firmware is not the
  same program: the `-upgrade`, `-at-once` and `-trial` boots of
  `make test`.
- Upgrades (lisp/system.lisp). `take` copies a system's directory from
  another volume, each file held against the manifest (`take-file`,
  `clara.unsafe:sha-512`), the manifest last, and then writes
  `/clara/next`: that order is what lets a machine stop anywhere, and the
  host tests look at the volume after each refusal. `settle` is what a
  start does about the system, from `start`: a system on trial takes the
  old one's place (`commit`), a failed trial is said and marked, a disk
  that says `/clara/at-once` is taken from at once, and then the start has
  come to its prompt. It uses `clara.fat` and never OPEN or
  WITH-OPEN-FILE, which under SBCL are the host's. The manifest's form is
  read by every older system that upgrades to a newer one, so it is only
  ever added to: a reader passes over a line it does not know. In the host
  tests `system-tree` makes a system's directory with a right manifest or
  a wrong one, `two-disks` a machine with its own disk and another, and
  `clara.host:set-start-state` what the kernel says of the start.
- Work kept as text (lisp/system.lisp, lisp/listener.lisp). A listener
  calls `clara.listener:*record*` with every form that was typed and went
  well, its text and the name of the package it was read in.
  `clara.system::record` writes the ones that define something
  (`defining-p`) into `/home/defined.lisp` on the volume that the machine
  was started from, and a world that this start made from the files loads
  `/home/init.lisp` and then that file (`load-home`, from `settle`), a
  form at a time, each file in a thread that is given `*patience*`. So
  what a session defines at the top of a line is written to the disk of
  its boot, and is loaded by every later boot that makes a world from
  that disk: the upgrade boots and the stress boot. A form that cannot
  be read is passed over by itself, wherever the text is gone through
  (`load-forms`, and `records` for `note`, `forget` and `pieces`): the
  reader says where it ends (`end-of-unread`, READ-FROM-STRING with
  `*READ-SUPPRESS*`), and whatever goes through such a text does the
  same, or a form that names a package which is not there costs the
  forms behind it again (Julio's issue #452). What was passed over is
  tried again when the rest of the file has been loaded, each form read
  in its own package (`try-again`; issues #269 and #475; DESIGN.md has
  what was decided). A form that was evaluated and failed is evaluated
  again only when its condition names what was missing and that is
  there by now (`wanting`, `arrived-p`, `ready-p`): a function, the
  value of a variable, a class, a type, a method combination, a
  structure, a type of condition or a package. A form that was not
  evaluated is read again in every round: one that cannot be read, and
  one whose package is not there. So a form that fails with an error of
  its own is evaluated once, and a form that waited for a name is
  evaluated twice. An error that says that something with a name is not
  there is a CELL-ERROR that keeps the name: `missing` in lisp/clos.lisp
  with its twin in lisp/host/objects.lisp, and two errors in
  lisp/boot.lisp. `clara.clos::there-p` knows each kind of name. A new
  error of that kind goes through `missing` and gets a line in
  `there-p`, or the loader does not try its form again. The report has
  what failed in the
  end, with the reason that it had last; tools/upgrade.txt writes an
  init.lisp with a form before what it needs and one that cannot be
  read, and `UPGRADED` has its lines. A form takes the
  place of an earlier one with the same key (`key-of`), its first two
  words, and for a DEFMETHOD also the words before its parameters and
  what each parameter is for: the methods of a generic function are so
  many definitions, and tools/upgrade.txt asks the world that was made
  again for all three of the ones that tools/session.txt types. A form of
  tools/session.txt that must not come back that way, one that starts a
  thread or redefines a function of the language's, is typed inside a
  PROGN. What a new world says of the text, the lines that begin with
  `home:`, is asked for with `EXPECT=` (`UPGRADED` in the Makefile). The
  file's form is read by every later system, like the manifest's: forms,
  comments and `(cl:in-package "NAME")` lines, and nothing else. The
  system reads defined.lisp with the standard reader, whatever a prompt
  has set (`as-written` with `own`, CLARA:WITH-STANDARD-READER; issues
  #509 and #510). It reads init.lisp as LOAD reads a file. Whatever
  reads defined.lisp passes `own` (`own-p`). `record` writes a text as
  it was typed only when the standard reader gives the same form
  (`same-reading-p`). Otherwise it writes the form as the printer
  writes it inside WITH-STANDARD-IO-SYNTAX (`kept`). `note` puts a line
  `(clara.windows:load-application "NAME")` before a form that needs
  the package of an application (`needs`, `needing`; issue #472), and
  `taken-back` takes the line out for a REMOVE-APPLICATION. Whatever
  loads a file for the system wraps the LOAD in
  CLARA:WITH-STANDARD-READER and binds `*PACKAGE*` to COMMON-LISP-USER:
  `loaded-function` in lisp/windows.lisp and `bring` in lisp/parker.lisp.
  A readtable case cannot be tested under SBCL through
  CLARA:READ-AS-WRITTEN, which binds its own readtable there:
  tools/upgrade.txt types a definition under `:preserve` at a kernel.
  The
  text is looked at with CLARA:READ-AS-WRITTEN, which evaluates nothing
  (`records`, `note`, `load-forms`): a form after `#.` in a definition
  runs when the definition is evaluated (`as-read`), and whatever else
  reads a text of `/home` to look at it reads it so. A listener reads
  what is typed with CLARA:READ-TYPED, and keeps the cons that the
  reader fills beside the text that is still to be read (`given` in
  `answer-lines` and in `debugger`): whatever drops that text drops the
  cons with it. `answer-lines` handles a SERIOUS-CONDITION around a full
  turn, and the turn includes the read of the line (0.0.244). A Ctrl-C
  that comes while the listener reads does not leave the listener. READ-FROM-STRING says where it stopped behind the blank
  after a form, so a piece that is cut out there has the blank
  (`form-end`, `trimmed`). `%READ-FROM-STRING` takes two arguments from
  a world that an older kernel saved, and answers those as it did. A world
  is saved on that volume too, whatever `clara.fat:*volume*` holds
  (`clara.fat:*image-volume*`). In the host tests `home-tree` gives a
  machine a `/home` and `one-disk` a machine with one disk; a test that
  types definitions sets the start to `:resumed t`, since a world that
  was made loads them in a thread, and SBCL then warns that a function is
  defined a second time.
- A world made again (lisp/system.lisp). The shutdown (`finish`) has the
  world that is leaving write `/clara/carried` when `/clara/next` says
  that a system is to be tried (`carry`). `make-world` is what a start
  does for a world that it made from the files: the window manager when
  the account says that it ran, the text (`load-home`), the account
  (`arrive`), and the save, in that order; `catch-up` is what it does for
  a world that came as an image. A line about how a world came to be
  what it is begins with `home:` or `world:` and goes through `tell`,
  which keeps it for `(clara.system:report)`. The account's form is read
  by the next system, like the manifest's: forms of keywords and strings,
  one to a line, only ever added to. A world knows the text that it has
  (`*known*`), and whatever loads or writes a file of `/home` says so
  with `know`, or the next start in that world evaluates the forms
  again. In the host tests a start that is `:resumed t` is a world that
  goes on in the same SBCL: what the test before it left in `*known*` and
  `*follows*` is what that world knows, and a test that means something
  else sets them. `trial-disk` there gives a machine a system on trial,
  with an account and a `/home`. A machine of the tests has a screen
  only when `new-desk :machine nil` gave it one after its disks: the
  screen of the machine before is memory that is the disk's by then, and
  a window manager that draws there writes into the volume's table. A
  line that a session waits for with `^W` comes once in the whole log, so
  the world of tools/trial.txt that stands still says a different thing
  the second time.
- The network (lisp/net.lisp). A frame is put together in a page frame
  of the card's by `send-frame`, which calls FILL with the address where
  what the frame carries begins and wants its length back; each protocol
  wraps the FILL of the one above it (`send-packet`, `send-datagram`,
  `segment-out`). FILL runs with the card's lock held, so it writes bytes
  and nothing else: whatever has to ask the network something first, who
  has an address, does that before. Numbers on the wire have their
  highest byte first (`two`, `four`, `put-two`), and a checksum is
  `clara.unsafe:internet-sum`, folded. What arrives is handled in the
  card's thread (`take`), which never waits for an answer, since it is
  the one that would have to take it: it answers what is answered at
  once and goes on. Whoever waits for something does it with `ask-until`,
  which looks, asks again every second and gives up after `*patience*`.
  START forgets the card of an earlier start. Under SBCL the card is
  `add-net` and the network at the other end of its wire `new-network`: a
  thread that answers for ARP, DHCP and DNS and serves files, holds every
  frame that the machine sends against checksums that it works out in
  its own way, and has accidents when it is told to (`:drop`, `:spoil`,
  `:swap`, `:lose-opening`, `:mute`). Whatever the machine learns to send
  gets its check there, and a new way for the other side to go wrong an
  option. That network must not answer every repeated acknowledgement
  with everything again: it did, and one lost piece became thirty
  thousand in a second, which looked like a fault of the machine's.
- What a connection sends (lisp/net.lisp, "What a connection sends").
  The bytes lie in page frames of the connection's (`out`) until the
  other side has said that it has them, and the card's thread sends them:
  `heard-of` when the other side says how far it has them, `tend` when
  time has passed, both by way of `pump` and `again`. Those run with the
  connection's lock held, because the bytes move in that memory, so
  nothing in them may wait for the network: they bind `*waits*` to NIL,
  under which `station-of` signals an error for an address that nobody
  has claimed yet, having sent the question. Whoever puts bytes into a
  connection asks for the other side's card before it takes the lock
  (`say-bytes`). The card's thread has the global `*patience*` and
  `*again*` and not the caller's bindings, so a connection carries the
  ones of whoever last used it (`lend`): a new function that waits on a
  connection lends first. What goes wrong in `tend` has nobody to be
  told and is kept in `card-trouble`, which the tests want to be NIL
  where they look. The lists of a card that several threads change
  (connections, listeners, echoes, what is known) are changed with
  `card-book` held, and nothing is called while it is.
- In the host tests the made-up network has a port 9, where everything
  that the machine sends is kept (`network-sunk`, `sent-whole`), and
  options for what the machine has to bear as a sender: `:lose-pieces`,
  `:room`, `:longest`, `:narrow`. It fails the run when the machine
  sends more than there was room for. `:unreachable`, `:names-closed`,
  `:cut`, `:ttl`, `:lease-time` and `:renewals` are the other side of
  ICMP, of the name servers and of an address that is kept. A test that
  binds `clara.net:*again*` to something small has to do so around
  `begin`, which is where a connection takes its first wait from.
- A machine that listens (lisp/net.lisp, "A connection as a stream" and
  "A machine that listens"). The ports are `*doors*`, a variable of the
  world's: START finds them there after a saved world came back, and the
  host tests' `stop-network` empties the list, so that the next machine
  is another world (`new-network :doors` hands one a list). The card's
  thread answers a beginning (`answer-beginning`, the state `:answered`)
  and starts the connection's thread when the other side has answered
  that (`admit`): the user's function never runs in the card's thread. A
  stream reads with `next-line`, which takes from the front of the
  connection's memory (`taken`, `pack`) with the connection's lock, and
  tells the other side when that made room; it writes with `write-text`,
  which is `say-bytes` told not to wait. A packet for the machine itself
  goes by `send-inside` to the card's thread and never by the wire
  (`own-p`), so nobody asks which card has an address of the machine's
  own: `say-bytes` does not.
- In the host tests a machine of the made-up network opens connections to
  the machine: `call-machine port :say ... :end t`, a `call`, which the
  network's thread moves along (`call-step`), and which can lose the
  machine's answers and pieces, go quiet, or begin and not go on. Its
  sender keeps to the room that the machine says it has, so what a test
  wants said to a machine that has stopped reading is handed to the call
  afterwards (`call-say`). `clara.net:*patience*` for a connection that
  the machine took is the card's thread's and the function's thread's,
  which is the global value: a test sets it with SETQ and puts it back.
- At a real kernel, `SERVE=` also has QEMU hand on a port of this
  computer to the machine's port 7007 (`FORWARD=`, tools/run.sh), and
  the test's web server speaks to the machine through it when it is
  asked for `/knock/<text>`, answering with what the machine said. A
  session asks `(clara.net:serving)` after such a knock, when the
  machine's function is known to be done, and never right after a
  connection of the machine's own to itself, where the function may
  still be on its way out. `with-connection` gives the values of its
  body, and READ-LINE has two.
- IPv6 (lisp/net.lisp). An address is a number (IPv4) or a list of eight
  numbers (IPv6): compare two with EQUAL and never with `=`, look one up
  with `:test #'equal`, and ask `(consp address)` only where a packet is
  put together or taken apart. `source-for` says which address the
  machine speaks from to another, `own-p` whether an address is the
  machine's, `station-of` which card a packet goes to, each for both
  kinds. Whatever is added above the packets takes its addresses as they
  come and is tried over both. What a router said is kept with the time
  until which it holds (`hold`), and `keep-six`, from `tend`, lets go of
  it. `up` waits `*router-wait*` for a router, a second; the host tests
  set that to 0, since most of their networks have no router, and a test
  that wants to hear one calls `up-with-routers`.
- In the host tests a network speaks IPv6 when it is made with `:six t`
  (`:prefix`, `:router-time`, `:prefix-time`, `:prefix-flags`, `:names6`,
  `:six-closed`). Its web server, name servers and callers know only
  IPv4: `network-heard-six` turns what the machine sends by IPv6 into the
  same thing over IPv4 and binds `*six*`, under which
  `packet-to-machine` sends the answer back by IPv6, and a connection
  remembers that it came that way (`served-six`, `call-six`;
  `call-machine port :six t`). So a new thing that the network serves is
  written once, for IPv4, and a test only has to ask for it by an
  address of IPv6. What only IPv6 has is in `network-heard-control-six`.
- What a line of a session shows must not depend on the computer that
  the boot runs on, or on that computer's network. Who knows names by
  IPv6 did: QEMU's router names somebody only when the host has a name
  server of IPv6 itself. So the machine does not say it, and a new line
  that says something of the network is held against the container
  below before it is pushed, as every change to the network is.
- A thread that wakes by itself, the card's for one, is paid for by
  every boot: in the stress boot each call of a function in Lisp is a
  collection, in every thread, and a dozen calls four times a second in
  a thread that had nothing to do were a tenth of that boot on the Mac,
  and perhaps what made it twice as long once on a slow runner of CI
  (ROADMAP.md, "What the three cost CI", has what was measured and what
  was not). What such a thread does when there is nothing to do is
  read a word or two and go back to sleep, and it sleeps as long as it
  can: `take` wakes once a second on a machine without an address, and
  whoever gives it more to look after signals its event.
- A port that a connection spoke from rests for two minutes
  (`card-spoken`, `next-port`, `forget`): the other side remembers a
  connection that is over, by its addresses and ports, and says nothing
  to a new beginning from the same port. Picked at random with nothing
  but the connections of the moment looked at, a port came up twice in
  fifty connections to one place one time in ten, and `aarch64-network`
  failed some runs in a hundred with "does not answer at its port" where
  nothing was wrong with the other side. When a boot fails with those
  words at a server of the test's own, that is where to look first; a
  machine made to speak from one port twice shows it at once
  (`(setf (symbol-function 'clara.net::next-port) (lambda (card) 50123))`
  and two fetches).
- `card-answering`, the card's note of where the packet came from that
  it is looking at, is the card's thread's, and `answering-card` is the
  one place that reads it, once. Whatever the card's thread writes that
  another thread reads is read once into a variable: between two calls a
  thread can lose its turn, under SBCL at any instruction, and the note
  is gone.
- The made-up network keeps what the machine sends early, behind a gap,
  as a machine does (`served-early`, `call-early`): one that threw it
  away made every lost piece cost the machine a second, and hid that the
  machine's quick resending had never run.
- At a real kernel QEMU's network has a router, so every machine there
  says two lines when it comes onto the network, and the sessions and
  the manual show both. The test's web server listens at ::1 as well,
  which is where QEMU hands what the machine sends to fec0::2, and its
  name server gives a name that begins with `six.` an address of IPv6
  and no other. A computer without IPv6 to itself cannot run those boots.
- When the host tests end with SBCL's "unhandled condition in
  --disable-debugger mode" and a reader's error about a package that does
  not exist, somewhere far down lisp/host/tests.lisp, look for a
  parenthesis that was left open further up: everything after it was read
  as one form, and nothing of it was evaluated. A machine of the tests
  that is made while a thread of the machine before it still runs gets
  that thread's writes in its memory: `stop-network` ends the card's
  thread and waits for it before the next machine is made.
- A boot that fetches something: `SERVE=directory` has tools/boottest.sh
  start tools/serve.py, a web server and a name server on one free port
  of this computer, which a machine under QEMU reaches at 10.0.2.2.
  `{{port}}` in the session is that port, and `{{key}}` what `KEY=`
  says. With `CERTS=directory` the same web server is there once more,
  on another port, `{{secure}}`, where it keeps its connections closed
  with the certificates of that directory, which tools/certs.py makes;
  the machine is told to trust their root from a disk, which is how a
  user would do it (`WORK=`, a disk made of the root alone). The web
  server there is OpenSSL's, by way of Python: the one piece of the tests
  of TLS that nobody here wrote. `{{roots}}` is how many certificates
  lisp/roots.pem has, which the system says when it first reads them, and
  `{{now}}` what time it is on this computer as the boot begins, counted
  as the machine counts it: a session holds the machine's clock against
  that, to a quarter of an hour. What goes over the wire of such a
  machine is kept in build/packets-<name>.pcap, the first 128 bytes of
  each packet (QEMU's `filter-dump`; `tcpdump -nn -ttt -r` reads it),
  and is in an artifact of a run of CI, boot-reports-aarch64. A fetch that
  fails with `has
  sent nothing for 10 seconds`, or with `ended the connection before it
  had answered`, at the test's own server is looked at there first: the
  packets say which side went quiet (issues #96 and #248).
  tools/run.sh gives every machine a virtio network card on QEMU's
  own network (`NET=` for none), the device that makes numbers which
  nobody can guess (`RNG=` for none) and a sound card (`SOUND=` for
  none; below, under sound), so every boot of `make test` has all
  three, and the first session asks for the machine's address, a number
  and the time on all three machines. No test goes further than this
  computer. When something is tried by hand against the Internet, it is
  the project's own website and repository and nothing else: the machine
  names ClaraOS to every web server that it asks.
- A release (tools/release.py, lisp/system.lisp). `take` copies a system
  by way of a function that reads a file of it by name, from a volume or
  from a web server (`from-volume`, `take-release`): what a system is
  held against as it is taken is in `take`, once, for both. A signature
  is checked in C (kernel/ed25519.c), which holds itself against the
  examples of RFC 8032 at every boot; `python3 tools/release.py constants`
  works out the numbers that are written there. Under SBCL
  `clara.host:ed25519-sign` signs what a test then offers
  (`release`, `machine-and-releases`). No key is in the repository:
  `make test` makes one for the run, in build/.
- Where ClaraOS is published (DESIGN.md has what was decided). The system
  has the place and the public half of the key in lisp/system.lisp:
  `clara.system:*releases*`, `https://claraos.org/releases/`, and
  `clara.system:*release-key*`. The Makefile reads that half from its
  `defvar` line with sed, so the line keeps its form: `(defvar
  *release-key* "` at the start of a line, and the 64 digits. The secret
  half is Julio's alone: a file on his computer, which is never read, by
  a tool either, and the secret RELEASE_KEY of the environment
  `github-pages`. `make release KEY=<file> RELEASES=<directory>` lays
  the build out as a release, with no other key than the one whose half
  is in the source, and holds what it laid out against that half; with
  `PACKAGES=<directory>` it does the same for the packages of packages/
  (below, under packages). It is what .github/workflows/site.yml runs, and that workflow cannot be
  tried before a merge, so whatever it is to do goes into `make
  release`, which `make release-test` runs with a key of its own, at the
  beginning of `make test` (`PUBLIC=` on the command line says which
  half to go by; the environment does not). Change the step of the
  workflow itself as little as possible, and try its script by hand when
  you do: take it out of the file and run it with bash, with
  `RUNNER_TEMP`, `RELEASE_KEY` from a key made with `tools/release.py
  key`, and `PUBLIC=` on the `make release` line. A scratch directory
  `_site` in the tree is yours to take away afterwards.
- No test asks the place where ClaraOS is published, and nothing typed
  by hand does without need. lisp/host/tests.lisp sets both variables
  to NIL once it has looked at them. A session that types
  `(clara.system:upgrade)` at a machine with no other disk that holds
  another system would ask claraos.org, since QEMU's network reaches the
  Internet: such a session sets `clara.system:*releases*` first, to NIL
  (tools/upgrade.txt, tools/at-once.txt) or to the web server of the
  test, or has given the machine the test's name server, which knows no
  name outside this computer (tools/network.txt).
- A connection that is kept closed (lisp/tls.lisp; DESIGN.md has what was
  decided). The arithmetic is C, a file to each kind (kernel/sha256.c,
  hmac.c, aes.c, the X25519 of ed25519.c, bignum.c, ecdsa.c), each with a
  self-test in kmain that holds it against the examples of its standard,
  and each a function of CLARA.UNSAFE on bytes of memory (unsafe.c). The
  stand-ins in lisp/host/clara.lisp are the same arithmetic in SBCL's big
  numbers, written from the standards and not from the C; the host tests
  hold them against the same examples. After a change to the C, build
  those files for the host with a `panic` of your own and a `main` that
  reads numbers, and hold what they give against Python's big numbers on
  a few thousand cases made at random: that was done once, in /tmp, and
  found nothing, which is what it is for. A table of numbers there is not
  typed: it is worked out, by a script, and pasted.
- lisp/net.lisp knows of TLS that there are seven functions for it
  (`clara.net:*secure*`: the seventh, `:pack`, is for a stream of lines,
  since 0.0.350), which lisp/tls.lisp hands over as it is loaded,
  after lisp/system.lisp, whose volume it reads the system's list from.
  Whoever reads the memory of a connection holds the connection's lock:
  the thread that takes what arrives moves that memory to where there is
  more room. And nothing is sent with that lock held, since sending may
  have to ask the network something that only that thread can take the
  answer to. So an error in lisp/tls.lisp is `refuse`, with the number
  that the other side is to be told, and the telling is done by whoever
  opened the connection, once the error has come that far and the lock is
  let go. Everything of a connection that is a secret is in one page
  frame, at the places that the constants name, and that page is wiped
  before it goes back. One record is taken at a time, and no more than
  the greeting needs: the keys change after some messages, and a record
  that was opened with the keys of before is a record that does not open.
  What a greeting waits for is the next record itself (`next-record`),
  which `wait-for` looks for again whenever something arrives, as it
  looks for a line or for the end of a head, and never more bytes than a
  count said there were: between a look that found nothing and the
  count, the thread that takes what arrives has its turn, and what it
  put there in between is then taken for old. That was one fetch in a
  hundred thousand that waited ten seconds for an answer which had
  arrived (issue #96). A new function that waits on a connection hands
  `wait-for` a test that looks at the thing it wants.
- The tests of TLS (lisp/host/tests.lisp). The made-up network's web
  server keeps connections closed at the ports that `:secure` names, 443
  when nothing is said, with its own half of TLS 1.3, written there from
  the RFC on the arithmetic of host/clara.lisp. `certificate` makes a
  certificate with whatever a test wants in it or wrong with it,
  `kept-closed` gives what a fetch gives and what the machine told the
  other side, and `shown` the same for a server that shows the
  certificates it is given. What the other side can get wrong is an
  `:accident`, a keyword that `tls-greet` or `tls-answer` knows: a new
  way of being wrong gets a keyword there, and a row in one of the two
  tables with the words that the machine says and the number that it
  tells the other side. The machine trusts what `:trusted` says and
  reads no list from a disk (`trust-only`); one test reads lisp/roots.pem
  itself and has every certificate in it that signed itself in a way
  which is known here check its own signature. The device that makes
  numbers is `add-numbers`, which makes them by a rule so that a test
  that fails fails again. A turn of the threads that chance brings once
  in a hundred thousand fetches is brought about there: the test of
  issue #96 defines `clara.tls::take-record` again around a fetch, so
  that the first look of the greeting says that no record is there, and
  says it only when the network has heard that the machine has all of
  its greeting (`served-heard`). With a wait for more bytes than there
  are at that moment, the fetch ends with `has sent nothing for 3
  seconds`.
- After a change to lisp/net.lisp or lisp/tls.lisp, run the host tests
  eight at once, three times over (`sbcl --script lisp/host/tests.lisp`,
  eight of them started together, and the last line of each). Under SBCL
  the threads of the machine and of the made-up network really run at
  once, and a fault that needs one of them to lose its turn at one
  particular call shows when the computer is busy and not otherwise: one
  such failed one run in two that way, and no run alone.
- lisp/roots.pem is the list that curl publishes of Mozilla's, as it is,
  so that its sum is the published one: `curl -o lisp/roots.pem
  https://curl.se/ca/cacert.pem`, and never the file that Homebrew keeps
  under /opt/homebrew/etc, to which macOS adds the certificates of the
  computer's own keychain. The handoff does not read it into memory
  (kernel/boot.c, `of_the_system`); the system reads it from its volume
  when something is first fetched by HTTPS.
- The time of day is what the firmware's clock said in the handoff
  (kernel/boot.c, `read_clock`) and the ticks since (kernel/timer.c):
  `get-universal-time`, whose answer is in `either` of the self-test,
  since a firmware need not have a clock.
- A session never says in which order the names of two systems come. A
  system is named by eight digits of its sources, which sort before
  "broken" and "other" for some builds and after them for others:
  tools/trial.txt listed `/clara` whole, and failed for every build whose
  digits began with c, d, e or f, one in four, which nobody saw until
  0.0.30 was one of them. Take the system's own name out of such a list,
  and ask for it by itself.
- A boot that does not get to its end, a machine that stands still or a
  kernel that stopped with a report, leaves build/screen-<name>.png like
  one that passed, and says where its processor was: tools/boottest.sh
  asks QEMU for the screen, and for the registers twice, before it stops
  the machine (build/monitor-<name>.log has every register). Look at
  both before anything else when a boot ran out of time and its serial
  log just ends. A screen of 640 by 480 that says `Guest has not
  initialized the display (yet)` is a machine that went down and whose
  firmware has not come to its screen; a processor that is not in the
  kernel's image, whose place the boot report gives (`kernel image at`),
  nor in the code that the world made (0x200000000000 and up), is in the
  firmware. Three times an x86_64 machine that was told to start again
  said so and was never heard from again, and those two things are what
  said why (ROADMAP.md, "A fix for restarts that hang on x86_64").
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
- A session can wait for the kernel to say something before it goes on:
  `^W pattern`, for a kernel that will say nothing more by itself, a panic
  for one, which `PANICS=1` allows the boot once. `^M system_reset` after
  it starts the machine again the hard way.
- tools/run.sh, without `DISK=`: the machine's disk is kept, and
  `python3 tools/mkdisk.py --systems <disk>` says which systems are on it.
  When that is not the build's, the build goes along as
  build/upgrade-<arch>.img, a disk with `/clara/at-once` on it. A disk
  with no system that has a directory, one from before 0.0.26, is put
  aside under a name that is said (`-old`), and so is the disk when
  `FRESH=1` asks for a new one (`-before`): nothing of the machine's is
  ever deleted there. The disk is made of `SIZE` MiB, 1024 unless that
  says otherwise (`tools/mkdisk.py --size`, a volume of the kind 32 with
  the clusters that the overview's table gives such a size, eight sectors
  from 260 MiB on); one that is smaller is made again that large first,
  with its files (`tools/mkdisk.py --grow`, which reads the new disk back
  and holds it against the old one), and the smaller one is put aside
  too (`-small`). `SIZE=` leaves a disk as it is. tools/mkdisk.py holds
  nothing of a volume in memory but its tables and its files, and reads a
  disk in place, so a disk that is mostly room costs what its files do;
  the disks of the tests are the same bytes as before, which
  `cmp` says of all nine kinds after a change there. No boot of `make
  test` goes through tools/run.sh's own disk, so after a
  change it is run by hand, in a worktree of its own: twice with the same
  build, once with another (a line added to a file of lisp/ and taken out
  again), with `FRESH=1`, with a disk of the old kind, and with a small
  one (`SIZE=` makes one), which has to come back larger with every file.
  Five boots of `make test` start from disks that `--grow` made of the
  first sessions' (300 MiB, `GROWN` in the Makefile). Three test such a
  disk: the resumed boot on AArch64 and the boots with UTM's devices on
  x86_64 and on the gic2 machine. Two need the room: aarch64-trial and
  x86_64-upgrade.
- Shutting down (lisp/system.lisp, kernel/arch/<arch>/power.c,
  kernel/acpi.c). `leave` is the one procedure behind every way of asking,
  and `finish` its second half, in a thread of its own, since the thread
  that asked may be an application's and stopped on the way: whatever is
  added to a shutdown goes into `finish`, in the order that DESIGN.md
  gives, and gets a line in the host tests, whose machine stays on
  whatever it is told and whose disk says at every request whether the
  window manager still runs (`vdev-watch`). What a new thread writes goes
  where `*standard-output*` points outside every binding, so a test hears
  it with `said-by-all`. The substrate's three functions are
  `clara.unsafe:power-off`, `reset` and `power-button`; each architecture
  finds its way in `arch_power_init`, from ACPI's FADT, and says in the
  boot report's line `power:` what it found. Two facts are searched for in
  the bytes of the DSDT (`acpi_sleep_type`, `acpi_device_memory`): a
  change there is tried on all three machines, since each has a DSDT of
  its own. A program that holds what would be lost gives its window an
  `:unfinished` function, as lisp/emma.lisp does, and nothing else is
  asked before a shutdown.
- A session can go across a start: a line `^R` after the form that starts
  the machine again, and what follows is typed at the kernel that comes up
  then. What the kernel says between "clara: starting the machine again"
  and its next invitation is no part of the transcript. A session that
  ends with the machine turning itself off is given
  `MARKER='^clara: turning the machine off'`: nothing is typed to end it,
  it may end with a `^M` line, the machine has to be gone by itself ten
  seconds later, and there is no screen to save. Such a machine can say
  its last line and be gone between two looks of tools/boottest.sh at
  its log, so the script looks once more when the machine is gone
  (0.0.61: x86_64-power failed that way once, with the line in its log). To press the power
  button: `^M system_powerdown`. tools/run.sh no longer passes QEMU
  `-no-reboot`, so a machine that starts itself again does.
- A function in a file of the world cannot have a name of Common Lisp's,
  also one that the kernel's own COMMON-LISP does not export: under SBCL
  the name is the symbol of COMMON-LISP, which is locked. RESTART is one,
  which is why it is `clara.system:start-again` and `clara.unsafe:reset`.
  lisp/pprint.lisp is not loaded under SBCL, so nothing is locked for
  it: its `room` was Common Lisp's ROOM on the kernel, and `(room)` an
  error. The host tests look through every file of the world for a
  `defun`, a `defmacro`, a `defvar` or a `defstruct` at the start of a
  line whose name is external in SBCL's COMMON-LISP and is not in the
  file's own `(export '(...))`.
- The pretty printer (lisp/pprint.lisp, the package CLARA.PPRINT, issue
  #201; DESIGN.md has what was decided). It is SBCL's
  src/code/pprint.lisp in this Lisp, function for function: change a
  function there only with SBCL's beside it.
  - SBCL cannot load the file, since every name that it exports is
    SBCL's own. Its second opinion is SBCL's pretty printer, through
    the transcripts: tools/language.txt for the functions and
    tools/format.txt for the directives. lisp/format.lisp under SBCL
    calls SBCL's pretty printer.
  - An entry binds `*PRINT-PRETTY*` and `*PRINT-RIGHT-MARGIN*` itself.
    SBCL starts the first T and ClaraOS NIL.
  - No entry has a list that begins with a function's or a macro's
    name. SBCL lays such a list out as code, and ClaraOS does not
    (#558).
  - An answer with a new line in it is shown as the list of its lines
    (`pp-lines`, which both transcripts define).
  - The self-tests run before lisp/pprint.lisp is loaded. Their texts
    can say what lisp/boot.lisp does without it, and no more.
  - A session of the manual cannot show an answer with a line that
    begins with two blanks: tools/boottest.sh takes such a line for
    more of the form before it. So no session there shows what
    `~I` or PPRINT-INDENT does, and the transcripts do.
  - While `*PRINT-PRETTY*` is true, FORMAT is not done in C
    (`%FORMAT`), and PRIN1-TO-STRING in C asks Lisp for the text
    (`%PRETTY-TEXT`). A change to how an object is written has to hold
    on both roads.
  - A new file of the world goes into `world[]` in kernel/lisp/lisp.c,
    `files[]` in tools/host/ansi.c and `ANSI_LISP` in the Makefile.
    One that exports from COMMON-LISP also goes into site/build.py and
    into `has` in lisp/host/tests.lisp ("What the files of the world
    call").
- The launcher's list has applications and, under a line, commands
  (`clara.windows:define-command`): a command is a function that is called
  in a thread of its own and that nothing waits for, where LAUNCH waits
  for an application's window. The tests' desk has the commands that a
  test gives it and no others (`new-desk :commands`), like its
  applications; `*defined-commands*` are the ones that the files defined.
- The order of that list (Julio's issue #42) is the order of
  `*applications*` and of `*commands*`, which `clara.windows:move-up` and
  `move-down` change a place at a time, each by making a new list
  (`exchanged`) and never by changing the one that is there: the tests
  hand in lists of their own. Nothing leans on where an application
  stands. START launches the one with the lowest `number`
  (`first-defined`), which is the REPL, and not the first of the list. A
  list that is open while its order changes is painted again where it is
  (`rearranged`); it is not shut, as it is by what makes it longer or
  shorter. `*arranged*` says that the order is the user's, which it is
  once a line has moved. `clara.windows::arrangement` gives such an order
  to lisp/system.lisp, which writes it into the account of a world that
  leaves, `(:applications "REPL" ...)` and `(:commands ...)`, and
  `clara.windows::arrange` puts it back in the world that is made again
  (`in-order`: the account's names in their order, and what it does not
  name behind the name that it was defined after). Those two are the
  system's, like the account, and are not exported. `new-desk` of the
  tests makes the order nobody's again. A session that moves a line does
  it where no later line of the session clicks on the list by its place:
  tools/upgrade.txt does, before and after its upgrade.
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
- lisp/boot.lisp is the part of the language written in Lisp, on top of
  the special forms (eval.c) and the functions in C (builtin.c). It is
  read in COMMON-LISP: a new definition there also goes into the `export`
  list at the top of the file, or no other package can call it, and a
  helper that nothing else should use has a name that begins with %. A
  macro's body runs when the macro is first used, so the order of the
  file matters only for what runs while it loads, DEFSETF for one. That
  is so the first time, when the evaluator walks the file; it is loaded a
  second time, compiled, once there is a compiler (a compiled world,
  above). Its last two parts are read in CLARA and in CLARA.UNSAFE. The host tests
  read the file as text and hold its names against SBCL's: keep a
  definition's `(defun ` and its like at the start of a line. CASE there
  compares a key that is a symbol or an integer with EQ, which compiled
  code does without a call; what a macro of this file expands into is
  what every file of the world runs, so it is worth a look at the
  instructions (`disassemble`).
- Sequences (lisp/boot.lisp, "Sequences"; Julio's issues #82, #83 and
  #84; DESIGN.md has what was decided). What takes a sequence takes a
  list, a string or a vector and has both ways written out: a list is
  walked, a string or a vector is read by its places with AREF, and
  anything else is refused in the function's own name (`%by-kind`).
  FIND, POSITION and COUNT, each with its -IF and its -IF-NOT, are one
  function, `%seek`, which is told what is asked for and whether an
  element passes when the test says yes or when it says no; the test is
  a macro in its loops (`%passes`), which calls nothing but what it was
  given, not EQ and not NOT either. What makes a sequence makes one of
  the kind it was given (`%like`), and SORT and NREVERSE change a string
  or a vector where it is. What takes elements out or puts others in
  their place looks at the sequence by its places, a list copied into a
  vector first, and marks what goes (`%without-some` for REMOVE and
  DELETE, `%substitute`, `%once` for the duplicates, `%kept`; issue
  #332): a part has to be there for those, in a list too. A REMOVE or
  a DELETE of the whole sequence with no :COUNT, which is what the
  files of the world call, goes through it once and makes no vector
  of a list (`%without`): a call of REMOVE on a list costs a twentieth
  more than before the keywords, and with a vector for every list each
  DEFSTRUCT was 90 collections more in the boot that collects. DELETE and
  DELETE-DUPLICATES leave what they are given alone; NSUBSTITUTE, FILL
  and REPLACE change it where it is.
  Every function on sequences refuses what is no sequence with a
  TYPE-ERROR in its own name. Call `%none` for that: `%by-kind` and
  `%sequence` do, and since issue #473 so do `%seek`, `%vector-of`,
  `%map` and SUBSEQ. A wrong `:start` or `:end` is still a plain error
  (issue #488).
  Make a TYPE-ERROR that has words with `%type-error`, here and
  wherever this file refuses an argument. Don't write `(error
  'simple-type-error ...)`: MAKE-CONDITION looks through the slots of
  the type for every argument. In the GC stress boot that costs some
  470 collections for each refusal that a text of the self-test asks
  for, and `%type-error` costs a twentieth of that. One place, `%kind`,
  says which types name a kind of sequence for MAKE-SEQUENCE, MERGE, MAP
  and CONCATENATE; a size of NIL asks it about the type alone, before
  the size is known, which is how MAP refuses a type before it calls
  its function.
  `%kind` knows the names by sight. For each other type it asks
  `%kind-asked` (lisp/clos.lisp), after that file loads (issues #501
  and #614, since 0.0.252). SUBTYPEP says which kind the type is
  (`sequence-kind`). A type with two kinds of vector is a TYPE-ERROR
  (`several-kinds-p`), and COERCE asks the same function. Do not add a
  name to `%kind` for a type that SUBTYPEP knows.
  A list is never asked for its length where a
  walk will do: that it has not got a part shows when the walk comes to
  its end first, so `%part-end`, which measures, is for strings and
  vectors. SBCL never loads this file and is the second opinion on
  these functions all the same: the host tests read the part of the
  file from the line `;;; Sequences` to the line `;;; Numbers`, and
  SUBSEQ, into a package where the names are other symbols, and give
  both the same 30,000 calls that chance makes (lisp/host/tests.lisp,
  "Sequences"). So a function on sequences belongs in that part of the
  file; a new one goes into the `:shadow` list there and into
  `call-at-random`, the test says how many functions were asked
  (`(check 45 (length asked))`), and a function of the substrate that
  the part calls gets a stand-in beside the five that are there;
  `%type-error`, which is this file's own from before that part, has
  one too. What
  DELETE and DELETE-DUPLICATES give is held against SBCL's, and not
  what they leave of their argument. What the
  functions refuse and SBCL takes is left out of what chance makes, and
  what an error says is not compared: the evaluator's texts have the
  words, and one form or two for each function on a list and on a
  vector, with SBCL's answers. Those texts are few on purpose. The boot
  that collects at every safe point has the evaluator walk boot.lisp,
  where every call, of a function in C too, and every turn of a loop is
  a collection, some seven for an element of a sequence, and every
  collection there goes through the whole of boot.lisp, so that a
  tenth more of the file is a tenth more for each of them. Time that
  boot on main's build and on the branch's after a change to this file
  (`NO_HVF=1`, where CI is: the Mac's own processor hides it), and
  when it is slower, see first which part of the boot it is, with the
  lines of an accelerated boot stamped as they arrive: the evaluator's
  pass is from the heap's line to "a collection at every safe point".
  With issue #332 the file's heap grew by a seventh, 671 KiB for 586,
  and that pass took a fifth more for a twenty-eighth more
  collections, while the session that is typed afterwards took what it
  did: what a collection costs there, and not how many there are. The
  count is the second thing to look at, the collections of each text
  on both builds (the program of `make sanitize` with a line in
  `eval_texts` that writes how many a text took). There the same
  change had a REMOVE that made a vector of every list and a refusal
  that made its condition the long way, 6,500 collections in texts
  that were there before, and taking them out was worth a hundredth of
  the boot.
- Lists (lisp/boot.lisp, "Lists"; issue #459; DESIGN.md has what I
  decided). Every function of the standard's chapter on conses is there
  but LIST-LENGTH (#428, there since 0.0.198). Keep these in mind when you change that part:
  - The host tests read it into a package of their own and give each
    function and SBCL's the same 30,000 calls that chance makes. A new
    function there needs a call in `list-call-at-random`
    (lisp/host/tests.lisp), and the check at the end counts the
    functions: 72.
  - The part borrows `%passes`, `%test` and `%size` from Sequences and
    `%known` and `%place` from Places. The host tests read those five by
    name, and make `%local-in` themselves. Tell them when the part needs
    another.
  - A set function's answer is held as a set, because Common Lisp
    promises no order. Give chance only tests that are equivalences
    there (EQL, EQUAL, `=`).
  - `(butlast '(1 2 . 3) 0)` is `(1 2)` here and `(1 2 . 3)` in SBCL.
    Chance never asks for it.
  - A tree function walks along the CDRs in a loop and calls itself only
    for a CAR. tools/session.txt hands each a list of 20,000 elements.
  - MEMBER and ASSOC keep loops of their own. The system calls them
    often, and a call costs a collection in the GC stress boot's first
    pass.
- The prompt's variables (lisp/listener.lisp, lisp/boot.lisp; Julio's
  issue #326). A listener sets `*`, `**`, `***`, `/`, `//`, `///`, `+`,
  `++`, `+++` and `-` for every form.
  - `evaluated` is a macro on purpose. A function there puts a call of
    the listener's into every list of calls that the debugger shows, and
    tools/session.txt and the manual count those calls.
  - `answer-lines` binds all ten, so each listener has its own. The
    debugger runs inside a listener and shares that listener's.
  - `(cl::%self-test)` can run at a prompt, where the ten are set. A
    text of the self-test that reads one binds it first.
- APROPOS and APROPOS-LIST (lisp/boot.lisp; Julio's issue #432) are
  Lisp: they upcase every name and call SEARCH. That is thousands of
  calls for a whole world, so a text of the self-test asks about a
  package of its own with five symbols. tools/session.txt asks about
  the whole world once, where the functions are compiled.
- Arrays (kernel/lisp/builtin.c, lisp/boot.lisp, "Arrays"; issues #424
  and #433; DESIGN.md has what I decided). A simple vector and a simple
  string are objects of their own. Every other array is a structure of
  the type %ARRAY beside its elements: one with a fill pointer, one that
  can grow, one of bits, one with more or fewer dimensions than one, one
  that is displaced.
  - builtin.c names the seven slots, and lisp/boot.lisp makes the
    structure (`%array`). Change both together, and raise `FORMAT` in
    image.c.
  - C reads every array through `lisp_array`, which gives the storage,
    the first element's place, the total and the fill pointer. It trusts
    no slot: Lisp can put anything into a structure, so it cuts an array
    down to what its storage has. A new function in C that takes a
    vector or an array calls it.
  - There are four kinds of element: T, CHARACTER, BIT, and NIL for an
    array that can hold nothing. The storage is a simple string for
    CHARACTER and a simple vector for the others. A vector of bits keeps
    each bit as a fixnum.
  - A function in C that takes a string calls `lisp_plain` on its
    argument first. A string with a fill pointer, or a displaced one,
    becomes a simple string with the characters that count. Without it
    the function refuses such a string as no string at all.
  - The reader makes `#*` and `#nA` in C (`read_bits`, `read_array`,
    `lisp_make_array`). The type of the structure is the value of
    %ARRAY, and whichever of C and lisp/boot.lisp comes first makes that
    list.
  - AREF with two arguments is the machine's instruction, with a quick
    path for a simple vector. Any other count of subscripts is a call
    of the function in C.
  - UPGRADED-ARRAY-ELEMENT-TYPE knows BIT, CHARACTER, BASE-CHAR and
    STANDARD-CHAR by name and asks SUBTYPEP for anything else. Before
    lisp/clos.lisp is loaded there is no SUBTYPEP, and any other type is
    T: a text of the self-test names its element types by those four.
    lisp/boot.lisp exports those names, or a program's `'base-char`
    would be another symbol than the file's.
  - The commonest types of numbers are known by name too
    (`%number-type-p` in lisp/boot.lisp, `number-type-p` in
    lisp/clos.lisp, which hold the same list): FIXNUM, SINGLE-FLOAT,
    `(unsigned-byte 8)`. SUBTYPEP takes about 20 microseconds, and
    MAKE-ARRAY asked it three times: 57 microseconds for an array of
    FIXNUMs, against 0.3 by name. tools/session.txt asks what each
    upgrades to at every kernel. Change the two lists together.
  - The type algebra in lisp/clos.lisp has six kinds of array: strings,
    vectors of anything and vectors of bits, each simple or not. It
    knows a vector by its length and any other array by its number of
    dimensions. A type that names a length inside a shape, `(array t (2
    3))`, is exact for TYPEP and a guess for SUBTYPEP.
  - The ANSI harness compares arrays as the suite's own RT does (`same`
    in tools/ansi/rt.lisp): a vector by its elements up to the fill
    pointer, any other array by its dimensions and its elements.
  - Ask both SBCLs before a form goes into tools/language.txt: the one
    on the Mac and the one in CI's container. They answered three forms
    of UNION differently (issue #459), and each was right.
  - No form of tools/language.txt may come to a float that is too large
    for its kind. SBCL signals a FLOATING-POINT-OVERFLOW where the
    processor stops for one, on the Mac and on CI's runners. CI's
    container on a Mac is ARM Linux, where the processor does not stop,
    and SBCL answers with an infinity: `(sqrt (expt 10 100))` and `(expt
    2.0 (expt 2 70))` did. Such a form goes into the evaluator's texts
    (kernel/lisp/lisp.c), where the answer is this Lisp's own.
  - The same goes for what the two SBCLs answer differently, the Mac's
    2.6.10 and the container's 2.6.0. I found these with the ratios:
    - a float divided by zero, `(/ 1/2 0.0)`, which does not stop the
      processor there either;
    - a float smaller than the usual ones: SBCL 2.6.0 reads `1e-45` as 0
      and writes such a float another way;
    - a LOG or a power that is a double float, whose last digit is the C
      library's: `(log 1/3 2d0)` differs between the two;
    - `0/0`, which SBCL 2.6.0 reads as 0, and `(/ 0 1/2 0)`, which is 0
      there;
    - `(float 33554435/2)`, which SBCL 2.6.0 rounds the wrong way.
    Ask both SBCLs for a new entry before it goes in, and the kernel
    compiled and walked. An entry's answer has one line for each value,
    and a string with a line break in it has two.
- Counts (lisp/boot.lisp; Julio's issue #410; DESIGN.md has what was
  decided). DOTIMES hands a count that is not written out as an integer
  through %TIMES when the loop begins, a function in C (builtin.c) that
  gives an integer back and refuses anything else. What stands in that
  macro is what every loop of the world compiles and runs. A function
  in Lisp in that place, and the same look written out into the loop,
  each cost the boot that collects at every safe point 2%: the first is
  a safe point at the start of every loop that runs, and the second is
  four forms more that the session of that boot compiles and translates
  for each of its two loops. Measure that boot, four at once, before
  anything is added to the macro. NTH, NTHCDR and the place that SETF
  writes walk with %NTHCDR, which refuses a count that is no integer,
  or is below zero, under the name that it was called by, and is
  written without a macro, which the evaluator would work out again at
  every call. What they and %TIMES refuse is a TYPE-ERROR with the
  count for its datum, as it is in SBCL. The evaluator's texts hold what
  DOTIMES says, and tools/language.txt what NTH and NTHCDR say: a text
  that ends in an error is the dearest kind for that boot, and one more
  of them is not put there for words that the transcript holds.
- A name between bars (kernel/lisp/print.c, `needs_bars`; Julio's issue
  #411; DESIGN.md has what was decided). The printer puts bars around a
  name that the reader would not read back as that symbol, and around
  one that could be a number to another Lisp. `lisp_potential_number`
  (read.c) is the standard's rule for that (2.3.1.1 of the HyperSpec),
  in base ten, and stands beside `lisp_number_syntax`, which says what a
  number is here. Whatever the one calls a number the other has to call
  a potential number: a new kind of number, a ratio or another radix,
  changes both, and the reader's texts in lisp.c hold the edges of
  both. The rule is the standard's and not SBCL's own routine, which
  puts bars around a few names more (issue #427): a change is held
  against SBCL with names that chance writes, and those few are what
  differs.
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
- The ends of a string, and what kind of character a character is
  (Julio's issues #197 and #334; DESIGN.md has what was decided).
  STRING-TRIM and its two relations are one function, `%trim`, in
  lisp/boot.lisp under "Characters, strings and vectors", and SBCL's own
  are the second opinion on them as on the sequences: the host tests
  read the file from the line `(defun %trim ` to the empty line after
  `(defun string-right-trim ` into a package of their own and give both
  sides the same 5,000 calls that chance makes (lisp/host/tests.lisp,
  "The ends of a string"). So the four definitions stay together, with
  no empty line among the last three, and a function of the substrate
  that `%trim` comes to call gets a stand-in there, as `%substring` has.
  A call of FIND is some forty collections in the boot that collects,
  which is why the evaluator's texts trim short strings. The functions
  that say what kind of character a character is are in C
  (kernel/lisp/builtin.c, `CHARACTER_PREDICATE` and the two for digits),
  where SBCL cannot be asked at every run: after a change there, build
  the evaluator as a program (`make sanitize` builds one) and hold it
  against SBCL for every character of ASCII and every radix, as
  ROADMAP.md says it was done. The evaluator's texts have the edges, the
  characters that stand beside the letters and beside the digits.
  `capital` and `small` ask `lower` and `upper`, the two functions that
  change a letter's case, and have no table of their own: whoever
  teaches those two more letters (issue #205) has taught the five
  predicates that ask about letters as well, and the text that says that
  a letter beyond ASCII is none changes with it. DIGIT-CHAR-P does not
  go by them: a digit is one of ASCII's, whatever the letters are.
- The comparisons of strings (Julio's issue #232; DESIGN.md has what was
  decided). STRING= and its eleven relations are one routine in C,
  `compare_strings` in kernel/lisp/builtin.c, and each of the twelve is a
  line of `COMPARISON` that says which outcomes are a yes (`LESS`, `SAME`,
  `MORE`), whether a capital and its small letter are one character
  (`FOLD`), and whether the answer is T or the place where the strings
  differ (`TRUTH`). The routine reads the keywords itself, from the
  arguments after the two strings, so a row of `lisp_primitives` for one
  of them takes two arguments or more (`LISP_MANY`), and a call with two
  strings looks at no keyword. What it refuses it refuses in the words
  that the evaluator has for a function in Lisp and that `%part-end` has
  for a part: keep the three in step. SBCL cannot be asked at every run:
  after a change there, build the program that answers forms
  (`make build/ansi/clara`) and hold it against SBCL with forms that
  chance writes, as ROADMAP.md says it was done, and plant mistakes for
  the evaluator's texts to notice. Those texts have one form for each
  outcome of each function, the six characters between ASCII's two
  alphabets, which is where going by the small letter and going by the
  capital differ, and an index that is counted from the start of the
  string and not of the part. The six with a word for a name fold with
  `lower`: whoever teaches `lower` and `upper` more letters (issue #205)
  has taught these as well.
- What a small language model asked for (Julio's issues #200, #284 to
  #288, #290 to #293 and #295; DESIGN.md has what was decided). Eleven
  pieces of the language, and what holds for whoever changes one:
  - A hash table is a structure that C knows by the name of its type,
    HASH-TABLE (kernel/lisp/builtin.c, `hash_table`), and lisp/boot.lisp
    makes it. Both files name the order of its slots, so change both
    together. The collector and the image know nothing of it. An array
    that is no simple vector or string is such a structure too, and has
    a rule of its own below (Arrays). The number of a key for EQ and
    EQL is where the object lies, which holds because nothing in the
    heap moves and an image is read back to its addresses: a collector
    that moves objects, or an image that is read to another place, has
    to make every table's places again.
  - The number of a key for EQUAL and EQUALP (`hash`) has to be the same
    for two keys that the test takes for one, so whatever `equalp` in
    that file is taught, `hash` is taught too: it looks at a number's
    worth, at letters without their case, and at no more of a list
    than its first elements, which is allowed.
  - LOOP with a word among its forms is lisp/loop.lisp's, loaded after
    lisp/format.lisp. The files before it in `world` (kernel/lisp/lisp.c),
    and lisp/boot.lisp itself, keep to the plain LOOP, DO, DOLIST and
    DOTIMES, as they keep to the five directives of FORMAT; a loop with
    keywords there is an error at the boot, which is how it is
    noticed. The file loads under SBCL and uses only what loads there;
    its own loops are plain. A new clause goes into `expand` and what
    it calls, into the comment at the top of the file, into the
    manual's table, and gets forms in tools/language.txt, where SBCL's
    LOOP answers them and so does what the file makes of them, run by
    SBCL. LOOP rejects a loop that is not possible through `refuse`,
    with a PROGRAM-ERROR when it expands the loop (issue #596), and not
    with a plain ERROR. An entry of tools/language.txt that starts with
    `error: LOOP ` has the text, and the file in SBCL must give the same
    text, character by character. The tags of the TAGBODY are symbols of
    CLARA.LOOP, and
    LOOP-FINISH in lisp/boot.lisp is a GO to one of them, `end`.
  - tools/language.txt is a transcript like tools/format.txt, typed at a
    kernel after it and answered by SBCL in the host tests
    (lisp/host/tests.lisp, "The language, where SBCL is the second
    opinion"). A form there is one whose answer SBCL prints the same
    way, to the character, or refuses where the kernel refuses; what
    the two put differently is not for that file (the order of a
    table's keys, a pathname, the value of PROCLAIM), and goes into a
    text of the evaluator or a session. Its forms run one after the
    other in one world, on both sides, so a structure that one form
    defines is there for the next. The host tests ask SBCL for a form
    more than once, so a form that makes a package deletes it before it
    ends, the package that uses another first, and no form counts on a
    package of the form before it. A form with DECLAIM changes SBCL
    itself for the rest of the run unless it is undone: the tests bind
    SBCL's policy around the file, and a new kind of declaration there
    wants the same care. A new form: type it and what should come
    back, and the host tests and the boot say what each side answers.
  - The evaluator's texts (kernel/lisp/lisp.c) run first in a world that
    has lisp/boot.lisp and nothing else: no TYPEP, no object system, no
    FORMAT beyond the five and no LOOP with keywords. A text for one of
    these pieces keeps to that, which is why the print options of
    DEFSTRUCT and every loop are in tools/language.txt.
  - DEFSTRUCT keeps what a type is made of on the property list of its
    name (`%STRUCTURE`, `%SLOTS`, `%INCLUDES`), and four places walk
    `%INCLUDES`: `%structure-p` in C (`included`), the printer's look
    for what writes a structure (kernel/lisp/print.c), `implied-class`
    in lisp/clos.lisp, and DEFSTRUCT itself. An option that is not
    done is refused by its name, not passed over. A structure with a
    `:type` is a list or a vector and has none of the three: its
    layout is under `%TYPED`, and no place but DEFSTRUCT reads it.
  - A constructor of DEFSTRUCT binds a slot under the slot's own
    name. Only a name that CLARA:VARIABLE-KIND calls a constant or
    special gets a new symbol: one for every slot cost the GC stress
    boot 2,260 collections for lisp/boot.lisp alone (#421).
  - MAP, MAP-INTO and REDUCE stand in the part of lisp/boot.lisp that is
    headed Sequences, which the host tests read into a package of
    their own and hold against SBCL's with calls that chance writes: a
    function of the substrate that one of them comes to call gets a
    stand-in there (lisp/host/tests.lisp, "Sequences"), and a new
    keyword gets its chances in `call-at-random`.
  - `~F`, `~E`, `~G` and `~$` are SBCL's functions, step for step
    (lisp/format.lisp, "Numbers with a fraction", after SBCL's
    `src/code/target-format.lisp` and the FLONUM-TO-STRING of its
    `print.lisp`), on the digits that CLARA:FLOAT-TO-DIGITS gives,
    which is SBCL's FLONUM-TO-DIGITS in C (`lisp_float_digits` in
    kernel/lisp/float.c, the printer's own routine with a place to stop
    at). Under SBCL the stand-in for that function is SBCL's
    (lisp/host/clara.lisp), so the host tests hold the Lisp against
    SBCL at every run, with the forms of tools/format.txt and with
    control strings that chance writes (`any-float` and
    `float-parameters`), and they do not hold the C: after a change to
    `lisp_float_digits`, build the program that answers forms and give
    it and SBCL's function the same floats and places, the denormals
    and four hundred places among them, as ROADMAP.md says it was
    done. The printer's digits come from the same routine with no
    place, so a mistake there shows in every float that is printed.
  - Since 0.0.177 a file's name is a pathname as well as a string
    ("Pathnames", below): MERGE-PATHNAMES and TRUENAME give pathnames,
    and NAMESTRING gives the string.
- Questions, and the integer in a string (Julio's issues #222, #233 and
  #234; DESIGN.md has what was decided). `*TERMINAL-IO*` holds the stream
  of the terminal that a thread is at (since 0.0.153; `*QUERY-IO*` held
  it before), and `*QUERY-IO*` is a synonym stream for it, where a
  question is written and its answer read: lisp/console.lisp puts its
  stream into `*TERMINAL-IO*` in `start`, beside `*STANDARD-OUTPUT*` and
  `*STANDARD-INPUT*`, and the REPL of lisp/terminal.lisp binds it to its
  window's stream beside those two. Whatever comes to run a listener
  somewhere of its own does the same, or what a form asks there is asked
  on the console; and under SBCL a file of the world that reads from it
  reads SBCL's own terminal unless it is bound, so a test binds
  `*TERMINAL-IO*` wherever it binds the other two. Y-OR-N-P and
  YES-OR-NO-P are one function, `%ask`, in
  lisp/boot.lisp under "Streams", and PARSE-INTEGER stands under
  "Characters, strings and vectors" with `%past-blanks`. SBCL's own are
  the second opinion on all three at every run: the host tests read the
  file from the line `(defun %past-blanks ` to the empty line after
  `(defun parse-integer `, and `%part-end` with it, and from
  `(defun %ask ` to the empty line after `(defun yes-or-no-p `, each
  into a package of its own, and give both sides the same calls that
  chance makes (lisp/host/tests.lisp, "The integer in a string" and
  "Questions"). So the definitions of a group stay together in that
  order, and a function of the substrate that one of them comes to call
  gets a stand-in there, as `%make-condition` has. An integer is as long
  as its digits make it on both sides, so the package shadows
  PARSE-INTEGER alone, and chance has to come to an integer that no
  fixnum holds at every run. What the
  two questions write is SBCL's to the character, the bell before
  YES-OR-NO-P apart, so a word that is changed there is changed against
  SBCL; the terminal of SBCL's side gives a character at a time and lets
  go of the rest of a line (`typed-lines`), as the one it asks at does.
  The evaluator's texts ask through a stream that keeps what is asked
  and gives the lines of a string (`asking`). They are few on purpose:
  where every safe point is a collection, a first call of PARSE-INTEGER
  is some two hundred of them and a question that is asked twice nearly
  six hundred, most of them the calls that a WRITE-STRING is made of; a
  question that comes to the end of its input is 450 more for its
  END-OF-FILE alone, which is why no text has one.
  A session answers a question with `^A`, and the manual with
  `<kbd class="answer">` (below).
- Streams (Julio's issues #390 and #389; DESIGN.md has what was decided,
  "Streams that give characters and forms").
  - `%STREAM` (lisp/boot.lisp, "Streams") has eleven slots.
    kernel/lisp/print.c reads the ninth and the tenth, `kind` and `of`,
    and writes a stream as `#<KIND {address}>`. A slot more, or one that
    moves, changes both files.
  - `of` holds more than the streams that a stream stands for. A stream
    that OPEN made keeps a vector of seven there (below, "Bytes and
    the place of a stream"). A string stream that reads keeps the place
    where it began, and one that writes to a string with a fill pointer
    keeps that string. FILE-POSITION reads all three. The printer
    writes `of` only when it is a symbol.
  - Every function that reads or writes begins with `%input` or
    `%output`. They follow synonym and two-way streams to the stream
    that reads or writes (`%leads-to`). A new function for streams
    begins the same way.
  - `%output`, `%input`, WRITE-STRING and FORMAT are what every written
    string goes through. A call more in one of them is a collection more
    for each string in the GC stress boot: one `eq` in FORMAT was 600
    collections in one text. Tell NIL from T there with `if`.
  - READ hands the reader a part of the stream's text (`%read`, which
    stands behind HANDLER-BIND in lisp/boot.lisp because it binds a
    handler). `%READ-FROM-STRING` takes a sixth argument for it: with
    one, a text that stops short gives NIL and that argument, and
    signals nothing. A seventh names the stream, which the reader's
    condition keeps (STREAM-ERROR-STREAM). `%part-end` is
    PARSE-INTEGER's, and the host tests read it, so READ's is
    `%text-part-end`.
  - The listener, the debugger and `%ask` call CLEAR-INPUT before they
    read a line. Whatever else reads a line for itself at a terminal
    does the same, or it takes what a form left unread.
  - The host tests run under `sbcl --script`. There `*DEBUG-IO*` is a
    two-way stream of SBCL's standard input and standard error, and
    `*ERROR-OUTPUT*` is standard error: neither leads to `*TERMINAL-IO*`
    as at an SBCL prompt. A host test of the debugger binds `*DEBUG-IO*`
    to `(make-synonym-stream '*terminal-io*)` beside the other three,
    and one that calls `clara.console:start` binds `*TERMINAL-IO*`,
    which `start` sets.
  - The evaluator's world has lisp/boot.lisp alone, where STREAM and
    SATISFIES are not exported. A text of `evaluations` that prints one
    of them prints `COMMON-LISP::STREAM` there and `STREAM` once
    lisp/clos.lisp is loaded. Such a text asks for the datum instead, or
    goes into `compilations`.
  - The texts about streams are in `compilations` (kernel/lisp/lisp.c),
    with four texts of 0.0.146 to 0.0.151, and a comment there says why.
    A text of `evaluations` costs the GC stress boot a collection for
    every call, some thousand for a text of that size. A text of
    `compilations` runs in the two compiled passes alone, which stop at
    200 and at 50 collections a text. A new text that only calls
    functions of lisp/boot.lisp goes there. Count before a text goes
    into `evaluations` (the program of `make sanitize` with a line in
    `eval_texts` that writes each text's collections): the sanitized
    kernel's stress boot took 2,411 s of the 2,700 that it had on CI
    with 0.0.151 (4,500 since #506), and 2,126 s on main the same day.
    What that boot costs is the
    collections times the heap that lisp/boot.lisp leaves, and the heap
    grows with every definition in the file.
- Readtables (Julio's issue #460; DESIGN.md has what was decided,
  "Readtables: the object first").
  - READTABLE is a structure of one slot (lisp/boot.lisp, "Readtables").
    kernel/lisp/read.c (`lisp_letters`) and kernel/lisp/print.c
    (`print_structure`) know it by its name and that slot. A slot more
    changes the three.
  - The reader asks `*READTABLE*` once for each form (`lisp_read`), and
    the printer once for each object that has a name in it
    (`print_name`). Whatever else makes a symbol of a token calls
    `letters_as_asked` first, and whatever else writes a name goes
    through `print_name`.
  - WITH-STANDARD-IO-SYNTAX binds `*READTABLE*` to
    `%standard-readtable`. READTABLE-CASE's SETF and COPY-READTABLE
    refuse to change that one.
  - A text of the self-test, an entry of tools/language.txt or a test
    that changes a readtable's case binds `*READTABLE*` to a copy first.
    Every form that is read after it would be read by the change.
- The printer's variables and `*READ-BASE*` (Julio's issue #468;
  DESIGN.md has what was decided, "The printer's variables and
  `*READ-BASE*`").
  - Whatever prints asks the nine once, with `lisp_print_how`
    (kernel/lisp/print.c), and gives every round of the printer the same
    `struct lisp_print_how`. The substrate's own words go through
    `lisp_print` and `lisp_princ`, which ask no variable.
  - A tenth variable of the printer changes all of these together: the
    structure in kernel/lisp/lisp.h, `lisp_print_plainly`,
    `lisp_print_how` and `lisp_print_bind` in print.c, `%plainly` and
    `%written` in lisp/boot.lisp, `plainly` in lisp/listener.lisp, and
    WITH-STANDARD-IO-SYNTAX. A method of PRINT-OBJECT sees it when
    `left_to_lisp` notes it too (`LISP_FOUND_...`).
  - Lisp that makes the words of a condition wraps the FORMAT in
    `%plainly`. The words keep the standard's values of the nine.
  - lisp/system.lisp makes every text that it keeps or compares with
    `standard-text` or `as-text`, never with a bare `format nil`. A
    `*PRINT-LEVEL*` of 1 makes one key of two methods.
  - The debugger writes its own lines inside `plainly`. A form that is
    typed there prints by the variables.
  - A text of the self-test, an entry of tools/language.txt or a test
    binds a variable of the printer or `*READ-BASE*` with LET, and never
    sets it. Every form after a `setq` would be read or printed by it.
    The manual's session sets `*print-base*` and sets it back two lines
    later, to show what a prompt does.
  - A LET in a host test does not reach another thread. The system
    loads a file of /home in a thread of its own: a test of what that
    thread writes sets the variable with
    `(setf (sb-ext:symbol-global-value ...))` and sets it back, as a
    `setq` at a prompt does.
  - The host's thread object writes itself by a method of its own
    (lisp/host/clara.lisp). So only a kernel shows whether the debugger
    names its thread while `*PRINT-READABLY*` is true: tools/session.txt
    enters the debugger that way.
- Floats (Julio's issue #280; DESIGN.md has what was decided). A float
  is a single one, 32 bits in the upper half of an immediate word
  (`LISP_SINGLE`, lisp.h), or a double one, an object of the type
  `LISP_DOUBLE` whose one word after the header is 64 bits and no Lisp
  value. kernel/lisp/float.c is the one place that does anything with
  the bits, and it does it in integers: the kernels are built with
  `-mgeneral-regs-only`, no handler saves a floating-point register and
  no thread switch moves one, so nothing in the kernel says `float` or
  `double`, in a declaration or in a constant. A number is taken apart
  there (`unpack`), worked on, and put together (`pack`), which is the
  one place that rounds; whatever lost bits on the way says so in the
  lowest bit of its fraction. A new function on floats is written from
  those, and gives what SBCL gives to the bit: where SBCL's answer is
  several rounded steps, as FLOOR's is, the steps are SBCL's
  (src/compiler/float-tran.lisp of its sources says which), and not the
  better arithmetic. What SBCL makes an error of is one here, by what
  the function returns (`enum lisp_float_error`), so no function makes
  an infinity or a "not a number", and nothing else has to know of them.
  EQL is not EQ: two double floats of the same bits are two objects, and
  what compares numbers or keys compares them with `eql` (builtin.c), as
  EQUAL does. The functions in C that take a number take a float as well
  and say `NUMBER(x)`; the ones that count or index go on saying
  `INTEGER(x)`. After a change to float.c, or to how builtin.c uses it,
  build the evaluator as a program and hold it against SBCL with forms
  that chance writes, numbers at the edges of both formats among them,
  tokens of many digits, and every kind of error by its type, with and
  without a collection at every safe point and with the sanitizers:
  ROADMAP.md says how it was done and what counts as agreeing, since
  SBCL had integers and ratios that were not here then (issue #413 is
  about having that done at every run). The evaluator's texts hold the
  edges on both processors at every boot, and are few on purpose; the
  reader's and the printer's texts have the forms of a float;
  tools/session.txt types a few at every first prompt, through code for
  the processor too, which leaves a float to the functions in C; and
  tools/resumed.txt asks for a double float that the first session left
  in the world. In lisp/boot.lisp the line `;;; Numbers` is where the
  host tests stop reading the sequences; ABS is in C, and EXPT hands a
  power with a float in it to the substrate (below). In lisp/clos.lisp the
  floats of a type are the form `vague`, a class and a range as it was
  written, which `form-set` counts out as spans since 0.0.257, and
  `class-set` says that REAL is RATIONAL and the two kinds
  of float, that FLOAT is those two and that RATIONAL is the integers
  and the ratios, which no list of classes says;
  the names of the float types are among what chance writes for
  SUBTYPEP and TYPEP in the host tests, and a MEMBER of a float is not,
  being one object of endlessly many alike to a set.
- Roots, powers and angles (Julio's issue #281; DESIGN.md has what was
  decided). SQRT, EXP, LOG, SIN, COS, TAN, a power with a float in it,
  and since 0.0.182 the arcs and the hyperbolic functions (Julio's issue
  #415) are worked out in the second half of kernel/lisp/float.c, for a
  double float and as the nearest double float: `lisp_float_function`
  and `lisp_float_power`. A number in the making there is a `struct great`,
  192 bits and a power of two, whose products and quotients cut off and
  never round; `great_pack` is the one way out, to pack. The names that
  begin with `big_` are the kernel's own (kernel/bignum.c). The steps
  around a function are in builtin.c and are SBCL's, from
  src/code/irrat.lisp of its sources, read before anything there is
  changed: what an integer is made first (a single float for EXP, SIN,
  COS and TAN, a double one for SQRT and LOG), which logarithm is
  divided by which, and that an answer is made a single float at the
  end unless a double float was given. A function that is added gets
  its steps from that file in the same way, as ASIN, ACOS, ATAN and the
  six hyperbolic ones did. What they do with a complex number, and with
  a real one whose answer is complex, is SBCL's COMPLEX-ASIN,
  COMPLEX-ATANH, COMPLEX-TANH and their kin, written out in builtin.c
  (`complex_arcsine`, `complex_arctanh`, `complex_tanh`): a single
  float of theirs is SBCL's bit for bit, so a sum in them stays of the
  kind that SBCL does it in, and `arc_of_quotient` is the one place
  where a division by a float zero goes on, as half of pi. Never read a
  result in the argument list of the call that fills it,
  `made(f(x, &bits), bits)`: the kernels' targets evaluate arguments
  from the right and the Mac's from the left, so the program of `make
  sanitize` passed and both kernels answered 0.0 (it happened). After a
  change to these functions, hold the evaluator as a program against
  SBCL with calls that chance writes, as ROADMAP.md says it was done: a
  single float that differs is a mistake; a double float differs where
  SBCL's C library gave the float beside the nearest, and which of two
  is the nearest is asked of exact arithmetic, never of SBCL. Four of
  the evaluator's texts are such answers on purpose, `(sin 4.0d0)`,
  `(expt 3.0d0 34)`, `(acos 0.5d0)` and `(asinh 1.0d300)`: they are
  right as they stand. SBCL 2.6.0 in CI's container does not stop at
  `(atanh 1)` or at a SINH that is too large, where SBCL 2.6.10 on the
  Mac and a kernel do: such a form goes into the evaluator's texts and
  not into tools/language.txt. DEFCONSTANT compares
  with EQL (`lisp_eql`, lisp.h), in the evaluator and in vm.c, because
  `pi` is a double float and boot.lisp is loaded twice.
- Numbers by chance (Julio's issue #283; DESIGN.md has what was
  decided). RANDOM, MAKE-RANDOM-STATE, RANDOM-STATE-P and
  `*RANDOM-STATE*` are in lisp/boot.lisp under "Numbers by chance", which
  stands after the conditions because its DEFVAR makes a state while the
  file loads. A state is a structure of the type RANDOM-STATE with eight
  slots, the halves of four words of 64 bits, and the rule that draws is
  in C: `%RANDOM` and `%RANDOM-SEED` (builtin.c, xoshiro256** and
  SplitMix64). `(cl::%begun-random-state 1 nil)` is a state that draws
  the same numbers on every machine, for a test: the evaluator's text
  has its first numbers, which a xoshiro256** written anywhere else
  gives as well. Nothing else that a session, the manual or a text
  shows may be a number that was drawn: ask whether it is below its
  limit. `(make-random-state t)` asks lisp/random.lisp for 256 bits
  through what CLARA:PROVIDE-ENTROPY was given, and goes by the clock
  where that is nothing or fails; lisp/host/clara.lisp has the stand-in,
  and RANDOM under SBCL is SBCL's own. A key is never made with RANDOM:
  a state comes back with a saved world (`clara.random:below` is for
  keys).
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
- The directives of FORMAT (lisp/format.lisp, the package CLARA.FORMAT,
  Julio's issues #56 and #81; DESIGN.md has what was decided). The
  substrate does five, `~A ~S ~D ~%` and `~~` with nothing between the
  tilde and the character (`format` in builtin.c), and `%FORMAT` gives a
  character in place of a string when a control string has anything
  else: FORMAT in lisp/boot.lisp then asks the function that the file
  handed over (`clara:provide-format`, `cl::%formatter`), which does the
  whole control string, the five too. So the five are in two places, and
  a change to what one of them writes is a change to both: the same
  argument has to come to the same text whether its control string has a
  sixth directive or not. What a condition says takes the same way from
  C (`condition_of`, `format_in_lisp`), which calls FORMAT itself. A
  directive is a clause of `obey`; one that has an end is also in the
  strings of letters in `read-pieces` and `read-clauses`. An error there
  is worded with the five and nothing else: the function must not need
  itself to say what is wrong. Whatever leaves in the middle, a `~^`, goes
  by THROW, so what a directive has put in the job for a while, another
  stream, another list of arguments, it puts back after its CATCH or in
  an UNWIND-PROTECT. boot.lisp, the compiler, lisp/native.lisp, the
  processors' files and lisp/clos.lisp are loaded before the file, so a
  control string that runs while those load keeps to the five, and none
  of them calls a function that FORMATTER made; any other file may use
  them all.
- A function where a control string goes (issue #204; DESIGN.md has
  what was decided). FORMAT in lisp/boot.lisp calls one with the stream
  and the arguments, and FORMATTER there makes one of a control string
  (`%format-left`): it asks the file's function, whose second value is
  the arguments that the control string left, writes the text, and
  gives those back. In lisp/format.lisp a function that is the argument
  of a `~?` or a `~{~}` is called by `call`, with a string stream of
  its own that begins as far into a line as the job is. Where the
  directive goes on with what the function left, a `~@?` and a `~{~}`
  that is not a `~:{~}`, it is `call-on`, which takes from what was
  given back how long it is and goes on with so many of the job's own
  arguments: the job's `rest` is a tail of its `all` at all times, and
  `~:*` and `~:P` find their place by that. A directive that takes a
  control string from its arguments takes a function there too. What
  makes a condition of a control string does not: `condition_of` in C
  refuses a function for ERROR, SIGNAL and WARN, and `%said` in
  lisp/boot.lisp has nothing to say for one (#469).
- The tests of FORMAT. SBCL's own FORMAT is the second opinion, as its
  object system is for lisp/clos.lisp. tools/format.txt is a transcript
  that is answered three times: by the file under SBCL, to the letter;
  by SBCL's FORMAT, which has to fail where the answer is an error and
  to give the same text otherwise; and by a kernel, aarch64-format of
  `make test`. Its forms are `(format nil ...)`, and a function of
  FORMATTER's that is called with a string stream of the form's own;
  nothing else writes to a stream, since FORMAT in the package that
  asks the file is a stand-in that makes a string, and FORMATTER there
  one that does what lisp/boot.lisp's does (`our-formatter`). So every
  answer is text, or an error that the file words itself. A new
  directive, or another way for one to be wrong,
  gets its forms there: type the form and what should come back, and the
  host tests say what each side answers when that is not it. The control
  strings that chance writes (`any-directive` and what it calls in
  lisp/host/tests.lisp) are given to both sides with arguments that fit:
  a new directive gets a piece there, with exactly the arguments that it
  takes, since a loop that takes nothing goes round for good on both
  sides and the run then ends at its three minutes. No piece is a `~W` or
  another directive of the pretty printer's: Common Lisp refuses one in
  a control string that has a `~:;` anywhere between a `~<` and its
  `~>`, and both sides do. A control string that is an argument is now and
  then a function that does what it says (`string-or-function`), the
  same one for both sides; one for a `~@?` stands last in a list of its
  own, `~{~@?~}`, because SBCL never comes back from a `~:*` or a `~:P`
  that follows a function's `~@?` among the same arguments, its own
  FORMATTER's included (2.6.10), and the run would end at its three
  minutes. Ten thousand control strings more are given to the function
  that stands for FORMATTER's and to the one that SBCL's FORMATTER
  makes, with arguments too many, and both have to give those back.
  Where the file is not SBCL on purpose it is asked
  alone, in the checks under that heading. What only a kernel has is in
  tools/session.txt, on all three machines: a condition's text by way of
  C, a `~&` on a stream that is in the middle of a line, FORMAT and
  a function of FORMATTER's that write to the terminal, and a `~:P` and
  a `~:*` after a function's `~@?`, which no transcript that SBCL
  answers can hold. And
  `(cl::%self-test)` is typed in a world that has the file
  (tools/resumed.txt), where the texts of `evaluations` were first run
  without it: a text there about FORMAT gives one answer both times, so
  it keeps to the five, or to an error that both word alike, and it
  calls no function of FORMATTER's, which has nothing to work with
  until the file is loaded.
- WITH-STANDARD-IO-SYNTAX (lisp/boot.lisp, issue #395) binds the
  variables of the reader and the printer: all twenty-one of the
  standard's since 0.0.249, when `*READ-DEFAULT-FLOAT-FORMAT*` came
  (issue #408). A variable of either that is added is bound
  there to the value that the standard gives it, in the same change,
  with a form in tools/language.txt that binds it otherwise around the
  macro.
- `*READ-DEFAULT-FLOAT-FORMAT*` has one reader in C and one in Lisp.
  `lisp_float_usual` (kernel/lisp/read.c) says if a number with no
  letter is a double float. The reader and the printer ask it. `~E`
  asks `marker-of` (lisp/format.lisp). Do not read the variable at a
  third place. A value that is no float type means SINGLE-FLOAT, and
  nothing signals an error for it.
- `~E` writes the subsequent power of ten when the digits of a float round
  up to it (issue #635, 0.0.264). `(format nil "~,2e" 9.996)` is
  `"1.00e+1"`, and SBCL writes `"10.00e+0"`. `fraction-text`
  (lisp/format.lisp) gives a fifth value when the digits rounded up.
  `exponential` gets the power and the room of the field after it has that
  value. `~G` does the same where it writes as `~E` does. A directive that
  asks for no digit at all, `~,0,,0E`, stays as SBCL writes it.
  - The digits of such a float begin with 95 or more. An entry of
    tools/format.txt has no such float for `~E` or `~G`, because SBCL
    answers that file too. Chance gives the `~E` and `~G` pieces no such
    float (`any-float-with-a-power`, lisp/host/tests.lisp).
  - The checks for these floats ask lisp/format.lisp alone. Chance writes
    4,000 floats near a power of ten. Each text must be the text of SBCL for
    the float, or for the power of ten when the float rounds up.
    tools/session.txt has the entry for a kernel.
- A text of the self-test (`evaluations`, kernel/lisp/lisp.c) has two
  rules since 0.0.256.
  - It gives the same answer in a world with lisp/boot.lisp only and in
    a full world. The first boot runs it in the first, and
    `(cl::%self-test)` runs it in the second (tools/resumed.txt).
    `(make-sequence '(array t (*)) 2)` was an error in the first and a
    vector in the second, and the resumed boot stopped.
  - It does not read the name of a type that COMMON-LISP does not
    export at that time. `%TYPE-OF` exports INTEGER the first time that
    it answers with it. A text that reads `integer` before that makes
    a second symbol, and each later text prints `COMMON-LISP:INTEGER`.
    Every first boot then stops. FUNCTION is external from the start.
- An entry of tools/language.txt does not call SVREF. The boot that
  types the file starts from the world that tools/session.txt saved,
  and that session defines an SVREF of its own. A check of SVREF goes
  into tools/session.txt, before that definition. An entry there has
  no `~E` and no `~G` of a float. The SBCL of the CI container (2.6.0)
  writes `~E` of 1.5d0 as `1.4999999999999997e+0`. Such a form goes
  into tools/format.txt, with a number that the two versions of SBCL
  write the same (2.5d0). Run `make host-test` in the container before
  a pull request that adds a float to a transcript.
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
- How an instance is written (kernel/lisp/print.c, builtin.c). The printer
  goes through an object twice and cannot call Lisp in between, so the
  functions that make a string for Lisp go through it three times when
  it comes to a structure whose type's name has `cl::%printed` on its
  property list, or to a function that carries one (above): once to
  note those structures, then
  `cl::%object-text` is asked for each, and twice with the texts in place
  (`ask_for_texts`). What is on the value stack there stays on it while
  Lisp runs. `lisp_print` and `lisp_princ` ask nobody and write such a
  structure as its type and its address between `#<` and `>`,
  `#<STANDARD-OBJECT {40000012A458}>`: that is what an error of
  the substrate's shows, and what the texts of the self-test see. A text
  that gives `cl::%object-text` a function puts back what was there, and
  `#'not` when nothing was, never a function of its own: such a function
  holds a symbol of the text's package, the package stayed in the heap
  with all that the texts had defined until lisp/clos.lisp was loaded,
  and every collection of the stress boot up to there went through it.
  (What showed it: with lisp/clos.lisp left out of `world`, the kernel
  stops with "48 of its functions and macros are still the evaluator's to
  walk".)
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
- PRINT-UNREADABLE-OBJECT writes a space after the type and a space
  before the identity, also when its body writes nothing, as SBCL
  does. An object with no address, such as a small integer or a
  character, gets the space and no braces: `#<FOO >`, where SBCL
  writes `{0}` (issue #657, 0.0.296).
- The printer and `*print-readably*` (issues #653 to #655, 0.0.292 to
  0.0.294). The printer writes the space as `#\ `. While
  `*print-readably*` is true, it writes a symbol for the standard
  readtable (`letters_of`, print.c). An array with a dimension of zero
  before one that is not zero is then a PRINT-NOT-READABLE.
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
- The self-test's own package is the system's (`CLARA.SELF-TEST`), so a
  name that a text defines there is a name of the system's. TRACE
  refuses a function of the system's, and DEFUN refuses `(setf name)`
  for a place of the system's (issues #577 and #277). A text that
  needs a name of a program's own writes it in no package: one time
  with a label of the reader, `#1=#:name`, and then as `#1#`. Such a
  text does not put its names into COMMON-LISP-USER. A function that
  stays there
  is one that the evaluator walks, and the boot stops with "functions
  and macros are still the evaluator's to walk".
- A function `(setf name)` for a place of the system's is refused
  (issue #277, 0.0.324). `%own-place-p` (lisp/boot.lisp) is the one
  test. The evaluator asks it in `define` and `local_functions`
  (`place_of_its_own`, eval.c), the compiler in `function-name`, and
  the object system in `refuse-function`. `%system-name-p` stands
  before it in the file, because the evaluator calls it at the first
  `(defun (setf ...))` of lisp/boot.lisp. A place that no function
  writes says "the function (SETF NAME) is not defined", an
  UNDEFINED-FUNCTION (issue #276, 0.0.323).
- What the compiler does at a DEFUN, the evaluator does too. The
  program that answers the ANSI suite walks a DEFUN that is typed at
  it, and a kernel compiles one. A DEFUN of a traced name calls
  `%retraced` from `define` (eval.c) and from the form that `c-defun`
  makes (issue #577, 0.0.331). The check of a clause of HANDLER-CASE is
  in `sf_handler_case` and in `c-handler-case`, with the same words
  (issue #465, 0.0.328).
- SBCL loads lisp/compiler.lisp, lisp/clos.lisp and lisp/format.lisp
  in the host tests. A call there of a function of this system's
  COMMON-LISP package, such as `cl::%own-place-p`, is behind `#+clara`:
  the package lock of SBCL refuses the name.
- A deleted package (issue #622, 0.0.332). `live` (builtin.c) signals
  the PACKAGE-ERROR for the functions that change a package or find a
  name in it. A function that only reads a package answers as for an
  empty one. The reader refuses to read a name into a deleted
  `*package*` and sets the variable to COMMON-LISP-USER (read.c). A
  text or an entry that asks FIND-SYMBOL of a deleted package gets the
  error.
- `~E` with a width and no number of digits writes the digits of a
  float below 0.1, where SBCL writes zeros (issue #638, 0.0.333). The
  host tests hold such a float against its own value (`exact-of`). The
  pieces that chance writes keep floats below 0.1 out of `~E` with a
  width only. It is the second place where FORMAT and SBCL differ,
  after #635.
- A condition type that is defined again (issue #639, 0.0.334).
  SBCL refuses to make a condition of a type below it, "obsolete
  structure". An entry about the conditions below goes into
  tools/session.txt, and tools/language.txt asks only about the type
  itself.
- The kinds of a text (issue #106, 0.0.316). `scan` (lisp/syntax.lisp)
  is the one pass that finds the parentheses and the kinds. The host
  tests hold it against the reader of SBCL (`read-kinds`,
  `scanned-kinds`). A new kind gets its entry in `*tints*`, in `*kinds*`
  of the tests and in `editor-tints`, which every check of Emma's
  window uses.
- Presses and the wheel (issues #158, #149 and #134, 0.0.317 and
  0.0.318). The window manager counts the presses (`count-press`) with
  the time of `milliseconds`. The host tests give that time themselves
  (`*now*`, `*press-gap*`): two presses of one check are a double click
  only when the check wants one. A window gets `(:click x y count)`
  and `(:wheel steps)` when it asked with `:click` and `:wheel`. An
  application that has something to move takes the wheel. One step is
  three rows in a terminal and Emma, six lines in Ares, and one line
  of the selection in Jaid, Parker and Settings. In a session,
  `^M mouse_move 0 0 1` is one step of the wheel away from the hand.
- The list of applications has categories (issue #104, 0.0.319).
  `*menu*` is T, or the name of the category whose applications show.
  The desk of the host tests has no categories (`new-desk`,
  `:categories`), so the older checks see the flat list. A session
  that launches an application goes through its category: the pointer
  on the line of the category, then the press on the application.
- The Console (issue #245, 0.0.320). The ring of the kernel
  (`g_log`, console.c) has each byte that `put_char` sends.
  lisp/console.lisp tells it the text that the Lisp side sends by
  itself (`clara.unsafe:note-console`). A new path to the serial port
  tells the ring too, or the window does not show its text.
- tools/boottest.sh does not build. `make all` in the tree comes
  before a boot by hand, or the boot answers with the kernel of the
  last build.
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
- A function that SETF writes with, `(setf name)`, lives in a symbol that
  the name keeps under `cl::%setf`, and that keeps the name under
  `cl::%setf-of` (Julio's issue #70; DESIGN.md has what was decided).
  `lisp_setf_symbol` in eval.c is the one place that makes that symbol,
  and `cl::%setf-name` is the same in Lisp. Whatever takes the name of a
  function takes `(setf name)` through it: `define`, `sf_function` and
  `local_functions` in eval.c, `p_fboundp`, `c-defun`, `c-function`,
  `c-flet` and `c-labels` (`known-as`, lisp/compiler.lisp), COMPILE and
  DISASSEMBLE (`%function-symbol`, lisp/boot.lisp), and lisp/clos.lisp
  (`function-symbol`). A new form or function that takes such a name
  goes the same way, and gets a row in `evaluations` beside the others.
  The function has the name as it was written, a list: `fn->name` and
  the name of code are a symbol, `(setf symbol)` or NIL, so what reads
  either looks before it takes it for a symbol (`translate-all`,
  lisp/native.lisp, did not, and no boot from the files noticed: what
  the texts of the self-test define is gone before anything is
  translated, so tools/resumed.txt types such a function while nothing
  is translated, and has everything translated after it). An error
  names the function by that list
  too, `undefined_function` in eval.c, which is given the symbol. `%setf`
  calls the symbol when the name has one as the form is expanded, also
  when it has no function yet, so that a function of FLET's is called;
  and has `%setf-function` look for it when the form runs otherwise,
  with the error of a call of a function that is not defined. The two
  paths say the same from 0.0.323 (issue #276): "the function (SETF
  NAME) is not defined", an UNDEFINED-FUNCTION with that name.
  FBOUNDP makes no symbol. DEFSETF comes first:
  a reader with a writer of that kind never gets as far. After it comes
  the table of the places that are the car or the cdr of what another
  reader gives (`%inside`, lisp/boot.lisp): the names from CAAR to
  CDDDDR that have no writer of their own, and FOURTH (Julio's issue
  #339). `(setf (cddr l) v)` is `(%set-cdr (cdr l) v)`, so a place of
  that kind is a line of the table and no function. Under SBCL the
  compiler knows such a function by its name, which SBCL's FDEFINITION
  takes and SBCL's SETF asks for.
- FDEFINITION (lisp/boot.lisp, Julio's issue #275, 0.0.186) is the way
  from a name of either kind, a symbol or (SETF symbol), to its
  function, for a file of the world too: lisp/native.lisp asks it and
  names nothing that begins with a %. Its SETF goes through
  `%set-symbol-function`, as SYMBOL-FUNCTION's does.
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
- SYMBOL-MACROLET is in the evaluator (`sf_symbol_macrolet`, a frame of
  the kind SYMBOL_MACROS) and in the compiler (`c-symbol-macrolet`, a
  variable that is `(:symbol-macro . form)`). `lookup_variable` says that
  a name stands for a form by the lowest bit of the address it returns,
  and not through a variable of its caller's: `eval_car` has a frame on
  the stack for every form inside a form, and with one more word in it
  a function called itself 3110 deep where it had 3456. Look at that
  line of the boot report after any change there.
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
- The other files in lisp/ are the world, and each has to load under
  SBCL as it stands: the subset of Common Lisp that the evaluator has,
  no name of Common Lisp's given a new meaning (LISTEN is one), and the
  substrate only through CLARA and CLARA.UNSAFE. The kernel loads them
  in the order of `world` in lisp.c (the compiler, then native and the file
  of the machine's own processor, arm64.lisp or x86-64.lisp, whose name
  is the machine's in `*features*`, then clos, which is the exception
  above, then format, and then the console, draw, pci,
  virtio, usb, input, disk, fat, type, random, net, hda, sound, syntax, the
  listener, windows, terminal, system, tls and parker), and
  lisp/host/tests.lisp loads the same files: a new one goes into both, and what its package exports goes into
  a list of names in the manual, or `make site` stops. A file that is an
  application is not in `world`, and the launcher loads it (below). What `lisp_main`
  starts of a file that a world may be without, a world that an older
  kernel saved, it looks for first, as it does for CLARA.DRAW; and a
  function in C that the files call goes on taking the arguments it took,
  since such a world calls it the old way: EXPAND-BITS-32 has a ninth that
  it can do without. What they print while they start is part of the boot
  report, and a line of it stays under 100 characters too. Its logic is
  tested there, on the machine that lisp/host/clara.lisp makes up: a
  device is a function put at an address or at a port, and a test looks
  at the bytes and the pixels. A boot only says that the interpreter runs
  the file. To type at the console by hand, bytes and all, run
  tools/run.sh with `SERIAL=stdio` from a script and write to its
  standard input.
- The console in Lisp (lisp/console.lisp) and the substrate's (fbcon.c)
  draw the same cells with the same glyphs, kernel/font.c and
  lisp/font.lisp, both from `make font`. A change to one grid or one
  colour is a change to both. The screen changes hands by
  `clara.unsafe:take-screen` and `give-screen`; a fault report takes it
  back and clears it, which `SESSION=` with a form that writes into the
  kernel's code shows.
- Drawing (lisp/draw.lisp, the package CLARA.DRAW). A surface is where
  some pixels are and how they are laid out; the pixels are page frames,
  or the framebuffer. Whatever draws asks `inside` first, which cuts a
  rectangle to what can be drawn on and refuses a surface that was freed
  or that is of another boot (`*machine*`, made anew by START); hands the
  substrate a rectangle that lies wholly within the surface; and ends with
  `drawn`, which keeps the damage and is the T that it gives back. The
  loops over pixels are in C (unsafe.c: FILL-RECTANGLE-32,
  COPY-RECTANGLE-32, EXPAND-BITS-32), which looks whether every pixel it
  is to touch is mapped and no further: a wrong rectangle from Lisp lands
  in somebody's memory. The host tests hold each operation against a rule
  that is written out there (`expected`), at every place on a surface and
  around it (`sweep`), and say which one failed by its name: a new
  operation gets a sweep, and a new way of joining damage a look at the
  test that draws at random and wants every pixel that changed inside the
  damage. A picture of a surface there is its rows as strings, a character
  to the pixel. tools/session.txt defines `picture`, and tools/resumed.txt
  ends by drawing it in a window: that screen is the picture on the
  website, so the last forms of that session, and what it types into the
  REPL's window, are what the front page shows. The console does not draw with this file, and writes over what is
  shown.
- Fonts of outlines (lisp/type.lisp, the package CLARA.TYPE; DESIGN.md has
  what was decided). A font is a TrueType file at a size. Every byte of a
  file is asked for by its place, through `u8` and `u16`, which hold the
  place against the file's length: nothing there reads memory by an
  address of its own making, since a file is somebody else's. A file that
  is no font is refused when a font is first made of it (`read-tables`
  holds every table against the file), and a glyph that cannot be read
  shows nothing and is no error (`shape`), so that a window keeps its
  other letters. Places are whole numbers of 256ths of a pixel; `nearest`
  rounds a half upwards, and the tests round the same way (`nearest-of`).
  Where a piece of an outline leaves a row or a pixel (`cover`, `across`)
  is worked out from the piece's two ends each time and never from the
  cut before it: that is what makes the parts add up to the whole, and a
  sum that is off by one is a streak across the row. A change to how a
  place is rounded, or to how fine a curve is cut (the 16 in `bend`), is
  a change to `at-size` and `pieces-of` of the tests in the same commit.
  The loops there call nothing but the twenty functions that have an
  instruction of their own (`+`, `-`, `*`, the comparisons, `svref`):
  `abs`, `min`, `max` and `zerop` are calls, and are written out.
- START is called at every boot, by `lisp_main`, before the window
  manager's RESUME, which writes its letters in a font: it forgets where
  the files were. A font that came back with a world that was saved finds
  its file again when it is next used (`live`), and makes its glyphs
  again. What is read and made for a font is kept beside it and not in it
  (`*made*`, a `kept` for each font that was used): a structure prints
  with all that it holds, and a font that held the pictures of its glyphs
  filled the REPL's window when it was the value of a form. The
  fonts that come with the system are `fonts/*.ttf`, which the
  Makefile puts into the system's directory (`FONTS`, and so into
  `SYSTEM_SRCS`) and the handoff reads into memory with the system's Lisp
  files; `clara.unsafe:system-file` gives the place of one. A font that
  is added gets its license beside it, its family in
  `clara.type::*families*`, and its row in `*font-facts*` of
  lisp/host/tests.lisp, which fail when a file of fonts/ has none.
- The tests of the fonts (lisp/host/tests.lisp, "Fonts of outlines").
  What a shape covers of a pixel is worked out there with fractions
  (`covered-of`, `shade-of`), and `furthest` says by how many shades a
  picture is off: 0 for straight edges on whole pixels, 1 at the most
  otherwise. `font-file` puts a font file together, with `plain-glyph`
  and `joined-glyph` for its glyphs, and with options for what is wrong
  with it; `*made-outlines*` says what each glyph of the tests' own font
  is, and a glyph that is added there is added to both lists.
  `put-watched` puts a file among the system's with a device behind its
  last byte that fails the run when it is read: a test of a file that is
  cut short uses it. `*font-facts*` is what FreeType says of each file of
  fonts/, units, lines and three sums over every character, advance and
  point; `label-rule` is what a string of the window manager's shows, in
  either kind of letters, and `new-desk :letters t` a desk whose letters
  are outlines.
- tools/fontcheck.c is FreeType's word on a font file, the one piece of
  those tests that nobody here wrote. It is built by hand, on a computer
  that has FreeType, and is no part of `make test`:
  `cc -o build/fontcheck tools/fontcheck.c -I/opt/homebrew/opt/freetype/include/freetype2 -L/opt/homebrew/opt/freetype/lib -lfreetype`.
  `build/fontcheck facts fonts/*.ttf` prints the rows of `*font-facts*`.
  After a change to the reader, hold it against FreeType on fonts that
  have what the Go fonts lack, glyphs of parts above all: `fontcheck
  points <file>` prints a sum for each glyph, the same sums are a dozen
  lines of Lisp over `clara.type::outline`, and macOS has such fonts in
  /System/Library/Fonts/Supplemental (Arial, Times New Roman). That is how
  two rules were found that no test of ours had asked for: where a
  glyph's left edge lies, and which part a glyph of parts takes its place
  from. After a change to the pictures, `fontcheck shades` prints
  FreeType's, to hold these against pixel by pixel; ROADMAP.md has the
  figures to expect. Finer pieces of a curve make the difference from
  FreeType larger, not smaller: FreeType's are the coarser.
- `clara.unsafe:blend-shades-32` (unsafe.c) lays a colour over pixels by
  their shades. The numbers in its texts of the self-test, and in the host
  test that draws on a screen of five, six and five bits, were worked out
  by a script from the rule, each part to the nearest: they are the same
  numbers in both places, so the function in C and its stand-in in
  lisp/host/clara.lisp are held to one answer. tools/session.txt counts
  the pixels of two letters, `(130 156)`: a change to the pictures that
  is meant changes that line on all three machines, and the same form
  under SBCL has to give the same.
- Sound (lisp/sound.lisp, the package CLARA.SOUND; DESIGN.md has what was
  decided). What a program asks for is a voice, which `begin` adds to the
  card's list with the card's lock held. Everything else is the card's
  thread's (`serve`, `turn`), the only one that speaks to the device once
  START has opened it: a request and its answer, a period handed over, a
  period taken back. Time is frames and never the clock: a voice is at a
  frame, and `mix-period` works out the next 480, so a machine plays the
  same numbers however late the thread comes to it. The boots lean on
  that, so nothing there may go by when something happens: no fading by
  the clock, no voice that begins "now". The loops that go round once a
  frame (`render`, `render-noise`, `sound-file`) call nothing but what has
  an instruction of its own, like the fonts'. And a card with nothing to
  play costs nothing: its thread waits without a time, since every boot
  pays for a thread that wakes by itself.
- A change to what a frame comes to, a shape, the way up and down, how
  loud, how a file's pace is brought to the card's, is a change to the
  rule of the tests in the same commit (`up-at`, `wave-at`, `voice-at`,
  `burst` in lisp/host/tests.lisp): the rule works every frame out by
  itself, in fractions, and is what DESIGN.md says, written down a second
  time. It also changes the lines that begin with `^H` in
  tools/session.txt and tools/resumed.txt, and the same lines in the host
  tests, where `said-of` says of numbers what tools/heard.py says of a
  file: the three are held to one answer. Take the new lines from a boot
  (`python3 -I tools/heard.py build/sound-aarch64.wav`), and look whether
  they are what the forms should give before writing them down: a stretch
  turns once for every time its wave goes round, so a tone turns its
  pitch times its length.
- The card of the tests (`add-sound`, `new-sound`) keeps what it is given
  to play (`played`; `sounded` waits for the machine to be quiet first).
  It fails the run when the driver asks out of the order that the
  specification gives, tells the stream what it never offered, or hands
  it more periods than it said it would. `:paced` has it play a period
  when a test says so (`sound-on`, `play-out`), which is how something is
  made to happen at a frame that the test knows: the driver has mixed
  four periods, no more and no fewer, when the card has four. `:refuse`,
  `:silent`, `:mute`, `:stuck`, `:verdict` and `:streams` are the ways for
  a card to be wrong, or another card. Several things whose numbers a
  test wants are played inside `together`: calls that are apart begin
  when the card's thread gets to each. `stop-sound` ends the card's
  thread before the next machine is made, as `stop-network` does, and a
  test that makes a machine by hand after a sound waits for the card to
  be stopped first (`vdev-stage`), or that thread asks a machine that is
  gone, and says so in the middle of the output. `clara.sound::*linger*`
  is 20 there, and `*patience*` is set and not bound where the card's
  thread is to see it.
- At a real kernel tools/boottest.sh gives every machine a card whose
  sound QEMU writes into build/sound-<name>.wav (`SOUND=capture`, which
  `make test` exports, so that a `SOUND=` of the environment stays out of
  it; `SOUND= tools/boottest.sh` is a machine with no card). The file has
  the frames that the machine sent and no others: nothing for the time in
  which nothing is played, and no gap where the machine was late. A
  session says what is to be heard in lines that begin with `^H`, one for
  every stretch of sound as tools/heard.py says it, and every stretch
  that was played has to be among them. So a session waits for the end of
  each sound before the next (`clara.sound:wait`), since two that overlap
  begin at a moment that no session knows; it waits before it ends, or the
  machine is gone before the last period is; and it does not stop a sound
  that is playing, whose length would be the moment's. What the manual
  shows of sound is typed too, and only its answers are held.
- Nobody hears any of this. No test plays through the computer's own
  sound, and a check by hand that does,
  `SOUND="-audiodev coreaudio,id=sound -device virtio-sound-pci,audiodev=sound,streams=1" tools/boottest.sh aarch64`,
  sets `clara.sound:*volume*` to 0 in the first form of its session: the
  computer is Julio's, and it may be the middle of his night. Such a boot
  says whether a second of sound takes a second there and whether the
  card runs dry while the machine is busy, and nothing about how it
  sounds, which is his to say.
- What QEMU's card does, found by trying it: it is there from QEMU 8.2
  on (CI's is 10.2); with `streams=1` it has the one stream that plays,
  and QEMU does not complain of a microphone that the host cannot give;
  a period comes back when QEMU has taken it, which is before it is
  heard; the count of bytes still to play that comes back with it is 0
  on 8.2; and the lengths in the head of the file that QEMU writes are
  only filled in when QEMU ends by itself, so tools/heard.py goes by the
  length of the file.
- USB (lisp/usb.lisp; DESIGN.md has what was decided). Everything that
  speaks to a controller runs in the controller's thread, or in START
  before that thread exists: `control`, `listen-at`, `carry`, a command, a
  look at a port. Whoever takes devices (`take-devices`, under a name)
  is called from there and may ask a device things; what it does with a
  report it does in a thread of its own, since a report is handed over in
  the controller's thread, which has other devices to hear. Whatever
  speaks to a device from another thread, at any time after the start,
  goes through `in-turn`: lisp/disk.lisp's START is such a thread, since
  the controllers' threads run by then, and a disk that it opened itself
  lost the controller's answers to the other thread, one run in two. A
  ring is written with the lap's bit last, by `ring-put`, and nothing else
  writes one. What a command is told goes through `fill-input` and
  `fill-endpoint`, which write every word of the contexts that the flags
  name: the page is one for all commands, and the controller reads no
  context that the flags do not name. A function there cannot be called
  LISTEN, nor a part of a
  card STREAM: both are Common Lisp's, and SBCL refuses the file.
- A place is a port of a controller (the hub is NIL) or of a hub, and
  `look`, `arrive`, `place-look`, `place-raise` and `place-off` take one:
  whatever is added for a port is added for both, and for the three
  kinds of controller. A hub's endpoint is asked again by `look-around`
  and nowhere else, after the ports that it named have been looked at:
  asked at once, a hub answers at once with the same news, and the
  thread never gets to the ports. What did not start has its port
  switched off (`place-off`), or it answers in the place of the next
  device. The waits that the specifications ask for are variables
  (`*power*`, `*rest*`, `*watch*`, and `*hold*`, `*rest*`, `*power*` in
  the files of the older kinds), which the tests set to a thousandth of
  a second: a new wait is one of them, and not a number.
- The two older kinds of controller (lisp/ehci.lisp, lisp/uhci.lisp) are
  the controller and nothing else, with the same functions under the
  same names: `open-controller`, `ports`, `frame`, `port-look`,
  `port-reset`, `port-off`, `open-pipe`, `close-pipe`, `submit`,
  `outcome`, `cancel`, `reset-toggle`. lisp/usb.lisp calls them through
  the macro `older`, and a function that one file gets the other gets.
  Their interrupts stay off: this system takes interrupts that are
  messages, and those controllers have a line. So `serve` looks at such
  a controller by itself (`poll`, `*watch*`), which every boot with one
  pays for, and `older-run` waits for packets by the controller's own
  count of frames first. Whatever waits there for the controller has to
  end when the controller does nothing at all, by a count of looks or by
  `settle`: a loop that waited for the frames alone never ended at a
  controller that counts none. Every address that they are given has 32
  bits (`low-memory`, and the check in `submit`).
- The controllers of the tests (`add-xhci`, `add-ehci`, `add-uhci`,
  `new-usb`, `new-usbs` in lisp/host/tests.lisp) are the other side of
  the rings, the queues and the packets. The one of the newest kind
  fails the run
  when the driver gives a command to a controller that it did not start,
  names memory that is not its own, tells it of a device or an endpoint
  that cannot be, names a device by a way that leads through no hub the
  controller was told of or without the hub that turns a slower device's
  packets round, switches a port off by writing its register back as it
  read it, or leaves the page of a device that is gone in the table. It
  speaks of a port when a change there is news, as a real one does: a
  change that the driver left standing is spoken of once, and the next
  device that is plugged in is never heard of. It
  looks at an endpoint's ring when the doorbell was rung and not before,
  as a real one does: one that looked whenever a test had a report read
  an entry that the driver was in the middle of writing, one run in
  three. The ones of the older kinds begin a frame when the driver reads
  the register that counts frames (the one of the kind EHCI also at a
  read of its status) and at no other time, for the same reason, and
  fail the run for memory that is not the driver's, a list that leads
  nowhere it should, a packet at the pace of another kind of device, an
  interrupt switched on, and a controller that the firmware still has.
  Every device (`usb-keyboard`, `usb-mouse`, `usb-tablet`, `usb-hub`,
  `usb-stick`, `make-udev`) answers requests with what it was made with,
  and fails the run when two of them answer at one address or when a
  packet has the mark of the one before it; `:refuses`, `:mute`, a
  controller's `:stuck`, `:silent`, `:mute`, `:wide`, `:scratch`,
  `:deaf`, `:firmware`, and a stick's `:read-only`, `:bad`, `:plain`,
  `:garbled`, `:lost`, `:quiet` are the ways for each to be wrong, or
  another kind. `usb-report` is something typed or moved, `usb-plug` a
  device put into a port of a controller or, with NIL, pulled out, and
  `hub-plug` the same at a port of a hub. A key that a test types is
  let go of in the next line, or it repeats into every later check.
  `xhc-history`, `ehc-history` and `uhc-history` are what the driver had
  a controller do, in order, and a test of what a start comes to holds
  it to the whole list. What the threads of a machine say is read with
  `said-until` in a `check-said`, which waits for a test and then for
  the text that the check expects (issue #336); a variable
  that a controller's thread is to see, `*patience*` for one, is set and
  not bound. A name of the tests may be taken already: `utf-16` was, and
  a second definition failed fifteen checks two thousand lines further
  down, and `bytes-of` was, which ended the run in the certificates. The
  new checks cost the host tests two seconds, of the two minutes that
  they had then (issue #122): time a new machine of the tests before
  adding it.
- Disks of USB (lisp/disk.lisp, "Disks of USB"). A second kind of disk
  behind the four functions that the first has: `ask` hands a request to
  `usb-ask`, which runs in the controller's turn. A command that fails is
  followed by the one that asks why, before anything else is told the
  disk, and a disk that says it is new or not ready yet is asked again
  (`usb-command`). lisp/disk.lisp says that it takes devices with the
  fourth argument of `take-devices`, since it looks through the devices
  itself in its START: without it, the second start of a world opened
  every disk twice. A disk that comes or goes while the machine runs is
  told to lisp/fat.lisp (`*arrival*`, `*departure*`), which adds its
  volumes behind the others or takes them out, and takes no lock for the
  second: it is called in the thread that a request of the disk waits
  for.
- Keyboards and pointers of USB (lisp/input.lisp). What a device's
  reports are made of is read from its description (`read-fields`), and
  a report is gone through by those fields (`usb-report`); nothing there
  knows the report that keyboards mostly have. `fields-of` in the tests
  says what a description comes to, and a new kind of item or a device
  that describes itself in another way gets a line there. A key is a
  number of the page of keys, which `*usage-keys*` turns into the key
  that the rest of the file knows: a key that is added to
  `key-character` is added to that table too. What QEMU's monitor cannot
  do is tried by hand after a change there: a tablet's place, by QEMU's
  other socket (`-qmp unix:...`, the command `input-send-event` with
  events of the type `abs`), and a keyboard that is plugged in while the
  machine runs (`^M device_add usb-kbd,bus=usb-bus.0,id=more`, `^M
  device_del more`; the fourth device at one controller is put behind a
  hub of QEMU's own making, which is looked behind). A disk that is
  plugged in and pulled out is in tools/usb.txt.
- Intel's sound card (lisp/hda.lisp; DESIGN.md has what was decided). A
  register of the controller is read and written as what it is, one, two
  or four bytes: QEMU's knows a register by where it begins, and gives
  nothing for the middle of one. The word of switches of a stream holds
  what happened in its top byte, where a bit is taken back by writing
  it: what is written there is the switches and those bits, on purpose.
  The codec is asked through `ask`, which takes the answer's flag back
  each time. Whatever changes when a period is written or which period
  is made silent (`advance`, `next-period`, `hand-over`, `+margin+`,
  `+ahead+`) is a change to what a machine sounds like when it is busy,
  and the test of the driver that comes too late says what: its gaps are
  counted in periods.
- The card of the tests for it (`add-intel`, `new-intel`) is a
  controller and codecs (`plain-codec`, `long-codec`, `modem-codec`, each
  a list of parts as they say what they are). It plays a period only
  when a test says so (`intel-on`; `intel-sounded` plays until the
  machine has nothing more, giving the driver time after each period;
  `intel-at-once` plays several before the driver can do anything), and
  what it has played is numbers, held to the same rule as virtio's
  card's (`burst`, `same-sound`), after two periods of nothing. It fails
  the run when a stream is started before every part on the way has
  been told what it needs to be told, when a register is taken for
  more or fewer bytes than it has, and when a codec is spoken to through
  a controller that the driver has not taken through its reset: it
  begins as a firmware leaves one. Where QEMU's card is kinder than a
  real one, this one is the real one: a stream that was not reset goes on
  where it stopped, and the card says that a period is done only when the
  flag of the last one was taken back.
- A file of the world calls nothing that the machine has not. Under SBCL
  everything of Common Lisp is there, so a function that the kernel's
  Lisp lacks passes every host test and fails on the machine when it is
  first called, which on a way that no boot takes is never: CEILING was
  one, in lisp/usb.lisp. The host tests read every file of lisp/ as text
  and hold what stands first in a pair of parentheses against what
  lisp/boot.lisp, lisp/clos.lisp and the substrate define (`called-names`,
  near the top of lisp/host/tests.lisp). A variable with the name of a
  function of Common Lisp's that stands first in its binding looks like a
  call there: the few that the files bind and never call are in
  `*bound-and-never-called*`, and a new one is either added there or
  given another name.
- A machine as UTM gives one: `UTM=1` for tools/run.sh and
  tools/boottest.sh, which is three boots of `make test` (x86_64-utm,
  aarch64-utm, aarch64-gic2-utm, tools/utm.txt), each from the world that
  its machine's first session saved, so in the window manager. The USB
  controller of such a machine is of the newest kind on AArch64 and, on
  x86_64, the older kinds that QEMU's `-usb` gives that machine: one of
  the kind EHCI and three of the kind UHCI. What
  Intel's card played is held to what the one sound of that session is
  like, in a line `^H about ...`: frame for frame is more than QEMU
  gives for that card, which drops what it cannot keep up with. That
  sound is a tone with the machine in one long step in the middle of it,
  `(clara.unsafe:sha-512 memory bytes)` over 16 MiB, and the session
  counts the turns that another thread had meanwhile, which is the check
  that such a step lets other threads run (issue #89): `^H about` would
  pass a gap. The check means something where the step takes four
  hundredths of a second or more, which is every emulated machine, CI's
  among them, and not the one that the Mac's own processor runs: 64 MiB
  were that long there too, and cost every emulated boot seconds. To
  hear what a change does to a machine that is busy, play a tone of two
  seconds with 64 MiB added up half a second into it, and read
  tools/heard.py's lines for the file of that boot: 2000 thousandths of
  a second unbroken, or a gap and the tone around it.
- Two machines with more of USB: x86_64-usb and aarch64-usb
  (tools/usb.txt), each from the world that its machine's first session
  saved, with a hub, behind it the machine's one keyboard and a disk, and
  a second disk at the controller. On x86_64 that puts the hub and what
  hangs from it at a controller of the kind UHCI, since QEMU's hub is of
  the slower kind, and the second disk at the one of the kind EHCI; on
  AArch64 the second disk is at a port for the fastest devices, where a
  device comes up without a reset. The
  disks are copies of build/stick.img, which tools/boottest.sh makes and
  names to QEMU when it is given `STICKS=`, and looks at afterwards as it
  looks at the boot volume. What the kernel says by itself when a disk is
  plugged in or pulled out is part of the session, with `{{hub}}` for
  the place of the hub, which `HUB=` says, since it is not the same on
  the two machines. A form there that waits for a disk to come or to go
  waits in a loop for the last thing that changes, the volumes, and
  after a disk has gone for the devices as well: whoever takes devices
  is told before the device is let go of, and a wait by the clock
  counted the devices in between, one run in four. In QEMU a device is
  named by the ports of QEMU's
  own counting (`port=1.3`), which are not the kernel's: `nec-usb-xhci`
  has its ports for the fastest devices first, so QEMU's port 1 is the
  kernel's port 5.
- Windows (lisp/windows.lisp, the package CLARA.WINDOWS). Nothing there
  draws on the screen: what changes what the screen should show calls
  `damaged` with the rectangle, and `settle` puts the dirty rectangles
  together again on `*back*` and shows them (`compose`), all with `*lock*`
  held. A window's surface is its thread's to draw on; this file only
  copies from it. What a window is told (its KEY, POINTER, DRAG and CLOSE
  functions) and what a click launches are called after the lock is let
  go, in the thread of the keyboard or the mouse, which is where
  `key-typed` and `pointer-moved` run (`clara.input:send-keys-to`,
  `send-pointer-to`); `pointer-moved` is in one thread at a time since
  0.0.116, the thread of the mouse or the tablet that found nobody
  telling, and hears every change of the pointer in its order
  (`tell-pointer`, lisp/input.lisp). A new layer goes into `compose` and into
  `should-show` of the host tests, and a new part of a frame into
  `paint-window`, `part-at` (which `window-at` asks) and the tests' `window-rule`: the tests hold
  every pixel of the screen against that rule after each thing they do
  (`new-desk`, `wrong-pixels`), and a walk of random steps does it 160
  times. What is the same for every pixel of one look, the windows that
  there are, what the launcher's list has (`menu-facts`) and what the
  bar says (`bar-says`), where the titles of the windows stand and on
  which ground (`bar-places`) and which picture the pointer is (`pointer-picture`),
  `wrong-pixels` asks for once and hands to the
  rules: asked for each pixel, it was more than a second of every run. START is for a user and RESUME for the boot: `lisp_main` calls
  RESUME, having looked for the package, and RESUME starts the window
  manager when `*running*` was true in the world that was saved. A
  terminal (lisp/terminal.lisp) is a window with cells and a stream; the
  REPL, the listener in a window (`clara.terminal:repl`), is its
  application, the first that is defined, which START launches. That is
  the application's name, in the launcher's list, on its window and for
  its thread (Julio's issue #40; it was the Listener until 0.0.49). What
  reads, evaluates and prints there and at the serial port is still the
  listener (lisp/listener.lisp, the package CLARA.LISTENER), and the
  thread at the serial port is still named so. Ctrl-C there is
  `clara:interrupt-thread`. A terminal keeps what its rows say (issue
  #46): `line` is the row that is being written, `kept` a ring of the
  finished ones (`keep-row`, `kept-row`), and `back` how many rows before
  the last ones the window shows, which Page Up and Page Down change in
  the thread of the keyboard (`scroll`, with the terminal's lock). Whatever
  draws a character checks `back` first, and whatever changes what a row
  says changes `line` as well as the pixels: the tests hold the pixels
  against the rows after going back and forth (`rows-show-p`). What
  the bar, the list and the titles say goes through `label`, which writes
  halfway up a strip in the window manager's letters: the font that
  `clara.windows:*font*` names, which START makes and `redraw` makes again
  (`*letters*`), or the
  console's when that is NIL or the font cannot be had. The strips keep
  their heights, so a rule of the tests for a new piece of text takes its
  place from `label-rule`.
- Minimizing, maximizing and other sizes (Julio's issue #99; DESIGN.md has
  what was decided). A window that is minimized is in `*minimized*` and
  not in `*windows*`, and its `open` is NIL: whatever goes through the
  windows there are and means all of them goes through both (`unfinished`
  does, `close-window`, `rename-window`, `stop`), and `present` is the
  check for a function that takes either, where `on-screen` is for one
  that needs the window on the screen. The bar has the title of every
  window, on the screen or minimized (Julio's issue #419; DESIGN.md has
  what was decided): `bar-windows` reads them from `*made*`, in the order
  in which they were opened, and `slot-width`, `slot-at`, `paint-desk`
  and `press` go by that list, in the room that `bar-words` leaves. The
  title of the window that has the
  focus is lit there, so what changes a title, the list or the window
  on top says `bar-damaged` (`raise`, `unlink`, `open-window`, `minimize`,
  `come-back`, `rename-window`, `close-window`). The tests' `bar-places`
  gives each title its place and its ground, and `bar-rule` holds the
  bar's pixels against them. A session that clicks a title counts the
  places from the first window that was opened (tools/session.txt,
  `bar-is`). The boxes of a
  band are `window-boxes`, worked out by `boxes` when the window is opened
  and whenever it has another width, and `paint-window` and `part-at` go
  by that list alone, so a new box is a line of `boxes`, of `sign` and of
  `press`. The size of a window is its program's to give: nothing in
  lisp/windows.lisp makes a surface for a window that is open but
  `new-surface`, which the program calls; what the pointer, the box and
  `resize-window` do is `wish`, which keeps where the window is to lie
  (`window-wish`) and gives back a function that tells the program, to be
  called once the lock is free, like everything that a window is told.
  `new-surface` moves the window to the wish's place, notes what it was
  before it was maximized (`window-kept`) or forgets it, and lets go of an
  edge that the pointer has (`*sizing*`). The outline of an edge that is
  held is a layer in `compose`, and whatever ends `*sizing*` says
  `outline-damaged` while it still holds. The pointer's picture is
  `*shape*`, which `settle` sets from what is under the pointer (`shape`)
  before it puts anything together: nothing else sets it, and a new
  picture is a pair of bitmaps, a line of `picture` and a line of the
  tests' `pointer-picture`, whose `around` holds every edge against what
  lies around its fill. The tests' rule has each of these a second time:
  `box-signs`, `bar-places`, `edge-rule` and `pointer-shape`,
  `outline-rule`. `wrong-pixels` asks for the bar's places and the
  pointer's picture once for a look, as for the windows; `box-signs` is
  asked only for a pixel of a band, since it makes a list. A test that
  clicks in the bar where the titles are says what the bar's name is
  (`*bar-name*`), or the places are as wide as SBCL's version is long.
  A terminal takes any size (`resize` in lisp/terminal.lisp, which the
  window is opened with): it has the cells that there is room for, the
  rest is paper, and at another width `lay-out` puts the lines together
  from the rows (`any-row`, `joined`, `spare-p` for the cell that an emoji
  left to nobody) and lays each out again (`wrapped`). Whatever the
  terminal remembers as a row by its number and a column has to be in
  `remembered-rows` and be handed to `moved` at the end of `lay-out`: the
  cells of the line that is read, of the lines before it, `point`,
  `match`, `pressed`, `marked`; a new such place that is left out points
  into other text after the first resize. The terminal's surface, columns
  and rows are other ones afterwards, so nothing there keeps one of them
  outside the structure, and everything that draws has the lock. In the
  tests, a terminal that was given sizes at random is held against one
  that had the last size all along (`rows-of`, `size-of`, the pixels of
  both), `face-says-rows-p` holds every cell and the margins of a window
  against its rows, and `lines-of` says what the lines are, which no size
  changes. Emma, Jaid, Parker and Ares each have a `resize` that their
  `happened` calls for `(:resize width height)`: a new surface, columns
  and rows, `shown` made anew, the status row's ground down to the lower
  edge and across (`margins-wrong` in the tests), and the list or the
  text begun no further down than leaves the window full. Ares's `resize`
  lays the page out again for the new width (`laid-again`), of what was
  read of it, which a page keeps for that (`page-tree`, set by `lay-page`:
  a page that is made in another way has to have one), and `show-page`
  does the same for a page that the window goes back to; the tests hold
  such a window against one that was opened at that size (`surface-bytes`).
  An application that is given the ability opens its window with `:resize
  t` and answers every wish with `new-surface`, with the size that it
  takes.
  tools/session.txt opens a terminal of its own for it (`*wide*`), writes
  a line of 180 characters, and takes the window by its box, by its edge
  and by the box that minimizes with QEMU's mouse, and by its title in
  the bar; it leaves the REPL's window alone, whose lines the later
  sessions count. What a step expects there goes by the screen that the
  machine has (`wide`, `laid`): 800 by 600 pixels on AArch64 and 1280 by
  800 on x86_64, which the first x86_64 boot of this piece found out. And
  a move of QEMU's mouse and a button are each waited for (`pointer-at`)
  before the next is sent: the machines have a mouse and a tablet, each
  with a thread, and a move and a press that were sent in one step came
  in the other order on x86_64, where the press then landed before the
  move. A button that comes up may share a step with the move after it,
  where nothing is held that the move would take along. Until 0.0.116
  such a step could end in a press that nobody made, when the mouse's
  thread gave way to the tablet's between reading the buttons and
  telling the window manager (issue #431): `(BACK NEVER T)`, or a
  `pointer-at` of such a step that answered NEVER, in all three of
  them between 2026-12-05 and 2026-12-06. The buttons are read where
  they are written since, and the window manager hears the changes in
  their order (`move-pointer`, `tell-pointer`, lisp/input.lisp), so a
  session that fails there now is looked into and not run again. Until
  0.0.118 the size of a window could be read a moment before its place
  (issue #386), and a first session answered `(MAXIMIZED OK (60 300)
  OK)` by it, once on each of the three machines. `window-size` and
  `window-position` take `*lock*` since, which `new-surface` holds from
  the size to the place, so a session that fails there now is looked
  into as well. A function that reads what another thread writes under
  `*lock*` in more than one step takes the lock too, and is therefore
  never called with it held: a lock is not taken twice.
  Each step of a
  session costs the first boots about a third of a second, whatever it
  does: the twelve of this piece are seven seconds of the first x86_64
  boot. These tests look at whole screens, which is what costs
  there: their screens are small and their walks short, three seconds
  of the run on the Mac, where they took eight as they were first
  written. With them the host tests took 121.9 seconds on a slow runner
  of CI, of the two minutes that they had, and Julio gave them three
  (issue #122, below, under CI).
- Parentheses (lisp/syntax.lisp, the package CLARA.SYNTAX, Julio's issue
  #47; DESIGN.md has what was decided). `scan` goes through a text the way
  kernel/lisp/read.c reads one, so what the reader takes for a string, a
  comment or a name is changed in both, and the tests' second opinion is
  SBCL's reader behind a table of their own (`read-parentheses`): a new
  case goes into the list of texts there that were written to be hard. A
  state is never changed, since whoever keeps one keeps it for a text
  that has not changed: Emma's `states`, beside `known`, the lines that
  they are of, and a terminal's `start`. In a terminal a row's colours
  are `tints` and `tinted`, kept in step with `line` and `kept` wherever
  those change (`keep-row`, `old-row`, CLEAR, the rings as they grow);
  `put` with no ink takes the colours of the cells that it writes; and
  whatever draws a row from what it says draws its colours (`repaint`,
  `draw-cell`). The hint is drawn and taken away with the cursor,
  `show-cursor` and `hide-cursor`, around everything that draws. `echo`
  is how a line that is read there is echoed, called by
  `clara.console:read-edited-line`, and what it remembers of where a
  character was drawn is a row by its number (`count`), not by its place
  in the window. The listener binds `clara.listener:*begun*` around the
  line that it reads; a line that is read with the variable NIL is some
  program's, begins a text of its own and is not remembered. In Emma,
  `paint` works out the cells of the rows in sight that are not ink on
  paper, and `shown` holds a row's text with them, so a row whose colours
  alone have changed is drawn again. In the tests the colours are written
  out (`*levels*`, `+stray+`, `+hint+`), `row-tinted-p` and the fourth
  argument of `wrong-cells` name the cells that are in them, and
  `editor-tints` asks SBCL's reader about the editor's whole text: a text
  that a test types into an editor has to be Lisp as far as it goes, or
  the run fails with that. A session holds a row against letters that it
  draws beside it (`shows`, with the cells in other colours after the
  text), and sees the hint by typing with `^M sendkey` and no Enter.
- Where a line begins, and the guides (Julio's issue #324; DESIGN.md has
  what was decided). lisp/syntax.lisp says how far in a line begins that
  goes on inside a form (`indentation`), from the names in `*indents*`,
  and where the guides of a line are (`guides`). It reads nothing: it
  goes through the text as `scan` does (`things`, `thing-end`), so a
  change to what `scan` takes for a string, a comment or a name is made
  there too, and a new form with a body is a line in `*indents*` and a
  case in the tests' table (`begins-at`). In a terminal the blanks are
  the line's own: `begin` works them out with the guides
  (`first-blanks`, `under`), `clara.console:read-edited-line` begins the
  line with them (BEGIN), and they are counted as the form stands in the
  window, behind whatever prompt each line has. A guide there is a blank
  that has a colour, so everything that keeps and draws the colours
  keeps and draws the guides, and nothing else may give a blank a
  colour. `paste` puts `+pasted+` before a line that follows another,
  and that line loses the blanks it was given. In Emma `enter` is the
  key, `paint` adds the guides of each row (`guide-cells`), and `render`
  draws them after the row's cells. The serial console and the screen of
  the first prompt give no blanks. In the tests `+guide+` is the colour,
  a blank whose tint is `+guide+` is a guide to `row-tinted-p`, the
  fifth argument of `wrong-cells` names the guides, `editor-guides` asks
  SBCL's reader where they are, and `ref-plain-key` does Enter the slow
  way. A row of a terminal that has the cursor in one of its blanks is
  not looked at with `typed-p`: that cell has the cursor's bar. A
  session names a guide as a tint without a level, `(column nil)`.
- Highlighting, cutting, copying and pasting (Julio's issue #48; DESIGN.md
  has what was decided). What was cut or copied is
  `clara.windows:clipboard`, one string for all the windows, which a
  program sets with SETF. Nothing else of it is the window manager's but
  the moves of the pointer: a window that was opened with `:drag` is told
  where the pointer is while the left button is down that went down on
  its inside (`*held*`, and `+slack+` for a hand that is not still), in
  the thread of the mouse, and a window with `:events t :drag t` keeps
  `(:drag x y buttons)`, one for all the moves that nobody took
  (`post-last`). A window that did not ask is told nothing new. A program
  highlights for itself. In a terminal a place is `(row . column)`, the
  row by its number like the cells of a line that is read (`row-number`),
  `marked` is two places in the order of the text, and whatever draws a
  cell asks `ground` what the cell stands on: a new way of drawing there
  goes through `draw-cell` or `draw-row`, or does what `relight` does for
  `put`, or what is highlighted is drawn over on paper. `joined` is the
  third ring, kept in step with `kept` and `tinted` wherever those change
  (`keep-row`, `old-row`, CLEAR, the rings as they grow): it says that a
  row's line went on in the next, which `new-row` is told by whoever
  starts a row for a character that had no room, and what is copied goes
  by it. `pointed` and `dragged` run in the thread of the mouse and draw,
  with the terminal's lock, as `scroll` does in the keyboard's. What
  Ctrl-V types goes to `keys` whole, past `+keys-limit+`, without the
  characters that are no text. In Emma what is highlighted is the text
  from `mark` to the cursor (`marked`), `paint` adds its cells
  (`lit-cells`), and whatever changes the text, or moves the cursor by a
  key, sets `mark` to NIL, or the mark is a place that the text no longer
  has: `take-marked`, `read-in`, the keys of `moving-p`. `pressed` is where
  the button went down, and any key takes it away, for the same reason.
  In the tests `+highlight+` is the ground, `lit-p` a row of the terminal
  with cells on it, `editor-tints` says what is highlighted by counting
  characters through the whole text, and `ref-point`, `ref-drag` and
  `ref-key` are the pointer and the keys of the second editor: a key that
  has to do with what is highlighted is taught to `ref-key` and to the
  walk. An expectation there that names a row with the cursor in it ends
  before the cursor's cell, as for the colours. A session presses and
  moves QEMU's mouse a step at a time and holds a row against `lit`
  (tools/session.txt), which draws the same letters with some of them on
  the highlight's ground. It waits for every row that it looks at
  (`until`, with all the rows of one look in its test), also where the
  row should be as it was: the window's own thread may be drawing the
  row at that moment, text first and colours after, and a slower machine
  shows it. The first run of CI for #48 failed on a row that was read
  once, right after a button had come up.
- History (Julio's issue #49; DESIGN.md has what was decided). The lines
  that a listener read in a terminal are `clara.terminal::*history*`, the
  newest first, one list for all the windows, which a program reads and
  sets with `clara.terminal:history`, a copy both ways. Nothing changes
  that list where it is: `remember` and `set-history` make another one,
  with `*history-lock*` held, since a window that goes through the lines
  holds on to the list that it found (`older` in `read-text-line`, taken
  at the first arrow up, and `newer` for the lines that the arrows have
  left, as they were left). A line is remembered in `read-text-line` and
  nowhere else, and only a listener's, one that was read while
  `clara.listener:*begun*` was a string. `clara.console:read-edited-line`
  knows nothing of any of that: it asks RECALL about a key that types no
  character, and a line that RECALL gives stands in the place of the one
  that is there, through the one function that every change to a line
  goes through, `becomes` (below, under the cursor of a line). In the
  tests a listener's line
  that an earlier test typed is among the lines, so a test that looks at
  them sets them first, and the section ends with none; that an arrow
  did nothing is seen by typing a character after it, since a row that
  shows what it showed says nothing of whether the key was read; and the
  walk of keys holds the arrows against a row of slots, which is taught
  whatever the arrows learn. A session presses them with `^M sendkey up`
  and waits for a row that differs from what the row showed before. The
  lines of a session's world are the ones that it typed into a REPL's
  window, by `^T` or by `sendkey` and `ret`: tools/session.txt asks for
  them once and tools/resumed.txt again, in the world that came back, so
  a line that is typed into such a window before either changes both
  lists.
- The cursor of a line (Julio's issue #77; DESIGN.md has what was
  decided). `clara.console:read-edited-line` keeps the line and how many
  of its characters stand before the cursor (`point`), and whatever
  changes either goes through `becomes`, which tells ECHO the two, the
  line as it is and the place, and nothing of what changed. Without ECHO
  the cursor is the line's end, the stream is written a rubout and a
  character at a time as far as the two lines differ, and Delete does
  what Backspace does, since the Backspace key of a terminal on the
  serial port sends that code; with ECHO it takes out the character that
  the cursor stands at. `becomes` is told how many of the line's first
  characters are as they were, and a key at the end of a line calls
  nothing there that it did not call before a line had a cursor:
  `alike` is for a line that RECALL gives where nobody echoes. The boot
  that collects at every safe point types tools/stress.txt on that
  console, a thousand characters, and every call of a function in Lisp
  and every turn of a loop is a collection there. A look through the
  line at every key, which the first commit of 0.0.79 had, took that
  boot from 410 seconds to 723 on CI, and the same boot of the kernel
  that checks itself past its job's hour. After a change to what a key
  at the first prompt goes through, hold the time of aarch64-stress-code
  against main's on the Mac before CI does it (that session was in
  aarch64-stress before 0.0.243). RECALL is asked with the key, the
  line and the place, and gives a line and a place, two values; what it
  gives is typed (`typeable`) unless it is the line itself. The codes of
  the arrows are lisp/input.lisp's, which is loaded after
  lisp/console.lisp, so what an arrow means is said by `read-text-line`
  in lisp/terminal.lisp: left, right, Home and End for any line that is
  read in a window, up and down for a listener's. In the terminal,
  `echoed` is the line as the rows show it, `cells` where each of its
  characters was drawn, the last one first, and `point` the cell of the
  character that the cursor stands before, or NIL at the line's end.
  `echo` takes back what stands behind the characters that the two lines
  begin with alike (`take-back`, from the line's end, with the window
  drawn once afterwards when rows came back into it: `later`) and draws
  what the new line has there (`gain`), each parenthesis in the colour
  that one `scan` of the whole line gives it. A new way of changing a
  line is another line handed to `becomes`: nothing draws a character of
  a line but `gain`, and nothing takes one back but `take-back`, or
  `cells` no longer say where the line is. `show-cursor` draws the bar
  at `point` when the window shows its row, the hint is for the
  character before the cursor, and CLEAR and `begin` forget `point` with
  `cells`. The arrows pass a character that takes no cell (`shows-p`,
  `leftwards`, `rightwards`). In the tests `echoed` tells the terminal a
  line and a place as the line editor would, after `begins`, with no
  thread and nothing to wait for; `line-shows-p` holds the rows against
  strings with the bar under the cursor's cell (`cell-barred-p`), which
  `row-shows-p` cannot, an expectation of whose row ends before the
  cursor; `work` counts what one call takes back, draws and draws again,
  which is how the tests know that a character at the end of a line is
  still one cell drawn; the walk of lines and places holds every step
  against a string and a number; and the walk of keys has the arrows
  left and right, Home, End and Delete among its keys. A key that the
  line editor learns is taught to both walks. tools/resumed.txt presses
  the arrows in the REPL's window of the world that came back, whose
  prompt is in its fourth row by then, and types into the middle of a
  line that the arrow up brought back: the line that it reads is one
  more for tools/upgrade.txt to count, and the picture on the website
  shows it, so its `alt` in site/index.html says so.
- Text in cells, and the letters of a window (Julio's issue #51; DESIGN.md
  has what was decided). `clara.draw:draw-cells`, `cell-width` and
  `cell-height` are text a character to the cell: in the console's letters
  without a font, and through lisp/type.lisp with one (`draw-cells` and
  `cell-width` there, which `provide-fonts` hands over with the other three
  functions). A cell of a font is as wide as the widest of the characters
  from the space to the tilde moves on, which is kept beside the font
  (`kept-wide`) and goes when the fonts let go of their glyphs. A character
  is cut at its cell: `draw-cells` draws a glyph whose picture lies within
  its cell as it is, and any other under `with-clip`, and the two ways have
  to come to the same pixels, since a window draws now a row and now one
  cell of it. The terminal, Emma, Jaid and Parker each keep `font`, `wide`
  and `high` in their structure from when the window opens, and draw every
  string with `clara.draw:draw-cells` and that font: none of the four names
  `clara.font:+width+` or `clara.draw:draw-text` any more, and a new piece
  of drawing there asks the structure how large a cell is. A cursor that is
  taken away in a terminal draws its cell again from what the row says
  (`hide-cursor`), because the bar lies over the foot of a letter that has
  one. How many columns and rows a window has is in the structure as well,
  and is another number after the window was given another size (above). Which font is `clara.windows:*text-font*`, which
  `clara.windows:text-font` reads as a window opens, in the thread that
  opens it, and `:font` for one window, where NIL is the console's letters;
  `font-said` is what makes a font of that variable and of `*font*`. As the
  system comes it is NIL, so every session and the picture on the website
  are in the console's letters.
- In the tests `*cell-font*` is the font that the windows of a test are
  written in, and whatever holds cells against what they should show goes by
  it (`cell-size`, `cell-pixel`, `cell-shows-p`, `bar-at-p`, `wrong-cells`,
  `pointer-in`): bind it with LET around the checks. `*terminal*`, `*out*`
  and `*face*` are set with SETQ there, and so is
  `clara.windows:*text-font*` where an application's thread is to read it,
  since a thread that SBCL starts sees nothing of a LET. `new-desk :fonts`
  puts files of fonts/ among the system's. The font of those tests is Mono
  at 15 pixels, bold, because some of its glyphs reach out of their cells
  (`reaches-out-p`): cells in a font whose glyphs all fit say nothing about
  the cut. An expectation that names the row with the cursor in it ends
  before the cursor's cell, as everywhere. tools/resumed.txt opens a
  terminal in two fonts and counts the pixels of its window, numbers that
  the same forms give under SBCL: that was the first session's until
  0.0.67, and cost the first x86_64 boot most of a second that it had not
  got then (issue #213). tools/session.txt launches the REPL, Emma and Jaid in
  a font; it unloads Emma again, since the session of the world that came back
  wants no package of hers there. The files of Serif say how far their
  letters reach below the baseline as a distance, 236, where a number below
  nought is meant, and `fit` takes either: `*font-facts*` has what FreeType
  reads, the number as it stands.
- Emoji (lisp/draw.lisp, lisp/type.lisp, lisp/terminal.lisp, Julio's issue
  #62; DESIGN.md has what was decided). Which characters are emoji is the
  table `clara.draw::*emoji*`, which `python3 -I tools/emoji.py
  emoji-data.txt` prints from Unicode's file
  (https://www.unicode.org/Public/17.0.0/ucd/emoji/emoji-data.txt): it is
  pasted and never typed, and a table of another Unicode changes the
  count that the host tests and the manual say, 1,424. It says how many
  cells a character takes, so it does not follow the font. The pictures
  are the family Emoji, fonts/Twemoji.Mozilla.ttf, and one rule says
  which font a character of a text is drawn in, written twice:
  `next-glyph` for a text in a font and `next-letter` for one in the
  console's letters (lisp/type.lisp). A change to one is a change to the
  other, and to the rules that the tests hold every pixel against
  (`row-pixel`, `cells-pixel`, `glyph-over`). A string with no character
  from the code 8192 on never comes there (`clara.draw::plain-p`): it is
  drawn the way it always was, so what is changed of that way is tried
  with both kinds of string. A font file of pictures that is added, or
  put in the place of this one, gets its rows in `*font-facts*` and
  `*font-colours*` (`build/fontcheck facts` and `colours`), and its
  sequences are held against HarfBuzz: the sample in the host tests, each
  line of it from `hb-shape --no-glyph-names --no-positions --no-clusters
  --preserve-default-ignorables -u 1F1FA,1F1F8 <file>`, and by hand every
  sequence of Unicode's emoji-test.txt, with `--text-file` and a cut copy
  of the host tests that writes what `clara.type::joined` and `index`
  come to for the same lines (ROADMAP.md, "Emoji", has what came of it).
  A string that stands in cells has `clara.draw:+taken+` after each
  emoji, and `clara.draw:draw-cells` draws a picture only for an emoji
  that has it: a window of cells takes part by making its rows with
  `clara.draw:in-cells` and by giving text back through `from-cells`,
  and one that does neither shows a box, as it did. In the terminal,
  whatever writes a row goes through `put`, which blanks the half of an
  emoji that is left when the other is written over; whatever may come
  to the last cell of a row with an emoji asks `make-room` first; and
  whatever takes cells for text asks `whole`, so that half an emoji is
  never highlighted or copied. In the tests `cells-show-p` and
  `pair-shows-p` are what a row with emoji is held against, the first
  with SHORT for a row that has the cursor in it; `new-pictures` is a
  machine with a made-up font of pictures under the family's file name,
  and `picture-font` that file, right or wrong in the ways its options
  say. Making a picture under SBCL takes milliseconds, and the host
  tests' seconds are counted (issue #122): a test that wants to know
  whether the font has a picture asks `clara.type::layers-of`, and makes
  the few that it looks at. tools/resumed.txt counts the pixels of a
  face, `(856 492)`, and the host tests ask the same form: a change to
  the pictures that is meant changes that line on all three machines.
  Its last form opens the window of emoji that the picture on the
  website shows, so what it writes there is in the `alt` of
  site/index.html. A function there cannot be called ROOM, which is
  Common Lisp's, and a session cannot call MAP, which the kernel's Lisp
  has not.
- The clock (lisp/windows.lisp, Julio's issue #57; DESIGN.md has what was
  decided). What the right-hand end of the bar says is `*time*`, the words
  that the function of `clara.windows:*clock*` made of a time, and before
  them `*name*`: `paint-desk` draws the two from the right, and `bar-says`
  of the tests is the same rule written a second time, so a change to
  where either stands is a change to both. Only `tell-time` changes the
  words, with the lock, and it calls the bar dirty from the button on. The
  function is called outside the lock and only in the clock's thread
  (`keep-time`, `*timekeeper*`), never by START: a world that was saved
  with a clock that does not come back has to start. The thread asks the
  function every second (`clara.windows::*beat*`, the seconds that it
  sleeps until, is 1), which costs a hundred thousandth of the second and
  is what lets a time zone that was set show at once. It is paid for by
  every boot that runs the window manager, and the boot that collects at
  every safe point runs none: should one ever, the clock is the first
  thing to be given a longer beat there. With NIL for the beat START
  makes no thread, and that is how lisp/host/tests.lisp runs. A thread
  that woke by SBCL's clock would draw on a test's screen in the middle of
  a check, so there the tests tell the time themselves, a time of their
  choosing, and say what the bar should be saying in `*bar-clock*`. No
  host test waits for a second to be over, since the host tests' seconds
  are counted (issue #122): that the thread wakes by itself is
  tools/resumed.txt's to show, on all three machines, in the world that
  came back, whose boots take seconds. It is not tools/session.txt's:
  that session is typed at three machines, and on a slow runner of CI the
  first x86_64 boot took 175 s of the 180 s that a first boot had (issue
  #626: a first boot has `TIMEOUT=300` in the Makefile's lines from 0.0.243),
  so nothing that waits, and no function that has to be compiled for it,
  goes into that session for a thing that another boot can show. A
  session never shows the time. It holds the bar against
  `clara.windows::*time*` (`bar-shows`, defined in tools/resumed.txt, inside
  a PROGN) and the words against `(clara.windows:day-and-time
  (get-universal-time))`, inside `until`, since a minute can end between
  two looks. And one more thread runs with the window manager: a count of
  threads in a session is one higher than it was before 0.0.63.
- The time of day (lisp/boot.lisp, "The time of day"). SBCL never loads
  that file, and has a DECODE-UNIVERSAL-TIME of its own, which is the
  second opinion: the host tests read the DEFUN out of the file into a
  package where the name is another symbol, and give both the same times
  and time zones. So the definition begins at the start of a line and ends
  at an empty one, and calls nothing that is only this file's. Under SBCL
  `clara:*time-zone*` is the stand-in's, which SBCL's own function knows
  nothing of: a file of the world hands it over, `(decode-universal-time
  time clara:*time-zone*)`, and never leaves the time zone out. A text of
  `evaluations` binds the variable and does not read the world's:
  `(cl::%self-test)` is typed in worlds where somebody has set it. The
  account of a world that leaves always has the time zone (`(:time-zone
  n)`, `stand` in lisp/system.lisp), so the tests of the account write
  that line out.
- A thread that is stopped while it reads the disk, by
  `clara:destroy-thread` or by a Ctrl-C, is stopped when the disk has
  answered (issue #174, since 0.0.114; before that it left the disk
  refusing every read after it). A session still closes an application by
  its own key, `(clara.windows:key-typed 17)`, and 4 for a REPL, and waits
  for the window to go before its next form: `clara.windows:launch` comes
  back when the window is open, and Jaid is reading its directory then.
- With the window manager running, the keyboard is the window's and not
  the console's. So a session types into a window with a line `^T text`,
  which echoes nothing on the serial port, and sees what came of it in the
  one world: the sessions type `(k)`, a function that signals an event
  which the serial port's form waits for. The second boot of each machine
  starts in the window manager, so tools/resumed.txt has no `^K`. QEMU
  sends a button through another device than a move of the mouse, each
  with a thread of its own, so a session sends one step at a time and
  waits for it (`pointer-at`, `until`, both defined in tools/session.txt);
  the screens differ, 1280 by 800 on x86_64 and 800 by 600 on AArch64, so
  the session first runs the pointer into the corner; and a line that is
  waited for must be the only one of its text, which is why those lines
  are told apart by a word in a list.
- What several devices share, the pointer for one, is read and written
  with its lock held from the reading to the writing: every device has a
  thread of its own, and a thread can lose its turn at any call. The
  pointer's place was read, worked on and written back in three steps
  once, and a move of the mouse was undone by a button of the tablet in
  the same instant, one boot of CI in ten.
- Keys (lisp/input.lisp). What a keyboard hands on is a code: a
  character's, or for a key that types none a code from `char-code-limit`
  on (`clara.input:+up+` and its like, `+f1+` and the eleven after it), and
  with Alt held `clara.input:+alt+` more. Whoever takes codes passes over
  the ones it does not know, and never hands one to `code-char` without
  looking: `clara.console:read-edited-line` does that for every prompt.
  The window manager keeps one for itself, Alt and Tab, in `key-typed`. A
  session sends such keys by QEMU's monitor, `^M sendkey up`, `^M sendkey
  alt-tab`, `^M sendkey ctrl-s`.
- What an UNWIND-PROTECT is there to stop or to give back is made inside
  its form, with nothing between the making and the variable that the
  cleanup looks at: a thread can be stopped at any call. The editor made
  the thread of its forms three lines before the UNWIND-PROTECT that
  destroys it, and an editor that was stopped while it drew left the forms
  running: one run in three of the host tests on CI, and every run in the
  container, whose SBCL is older and slower. A test that stops a thread
  waits for what says how far the thread has come, not for the thread to
  be there. `eventually`, which is how the host tests wait, looks every
  millisecond for the first fifth of a second and every five from then
  on, five seconds in all: a run waits some 1,300 times, mostly for a
  millisecond or two, and slept through six of its ninety seconds when it
  looked every five from the start (0.0.79; issue #122). A test that
  passed only because a wait was that coarse has a race, and is given the
  thing to wait for. Four kinds of it have been met, and each has its
  way. What a terminal shows after a key is looked at with `typed-p`
  and `hint-p`, which look with the terminal's lock (`caught-up-p`):
  `echo` in lisp/terminal.lisp has that lock from the first cell that
  it draws for a key until the cursor and the hint are drawn and the
  window has shown them, and whatever a key comes to draw besides goes
  inside it, or a look falls between two of them again (issue #360).
  What threads say is held against a text with `check-said`, which
  gives `said-by-all` or `said-until` the text to wait for: a line that
  a thread writes after the thing that the test waited for is not there
  yet when the test comes back (issue #336). The last words of a thread
  are there when the thread has ended, and not when it has told
  somebody that it is done (issue #195). And one look asks a thing
  once: a thread that was there for the first question can be gone for
  the second (issue #363). Under SBCL a thread can be stopped before it
  has run at all,
  and on CI one is: lisp/host/clara.lisp lets go of a thread that SBCL no
  longer has when the list of threads is asked for, since such a thread
  never took itself off, and the last check of the tests wants that list
  to hold the one thread that runs them.
- A window that is opened with `:events t` keeps what it is told, and its
  program takes it with `clara.windows:next-event`, in its own thread:
  `(:key code)`, `(:pointer x y buttons)`, `(:close)`, and `(:drag x y
  buttons)` when it asked for the moves. That is how an
  application is written: a loop that waits, changes what it holds, and
  draws. The close box is told once until the program has taken it.
- Applications in files (lisp/emma.lisp, lisp/jaid.lisp, lisp/ares.lisp,
  lisp/settings.lisp, lisp/sara.lisp).
  They are in lisp/, so the build puts them on the boot volume, and they
  are not in
  `world` of lisp.c: the last lines of lisp/terminal.lisp install them
  (`clara.windows:install-application`), and the launcher loads the file
  when the application is launched and has no function. The file's last
  form is its `define-application`, under the same name. What the file's
  package exports goes into a list of the manual like any other file's,
  and lisp/host/tests.lisp loads the file itself, next to the others,
  which is why an application has a function there without the launcher.
  `unload-application` stops the threads and deletes the packages that
  were new after the load; a file that puts its definitions somewhere
  else leaves them behind. One application starts another by its name,
  `(clara.windows:launch "Emma" name)`, and holds none of its symbols:
  the package may not be there when the file is read.
  A new one is named in more places than its file: the line of
  lisp/terminal.lisp that installs it; in lisp/host/tests.lisp the files
  that are loaded at the top and the checks of the launcher's list; the
  lists of applications in tools/session.txt, network.txt, upgrade.txt
  and resumed.txt; in the manual its six lists of applications, the
  listing of the system's files, the sentences that count the
  applications, a section of its own and the names of its package; and
  README.md, which lists the applications in a table.
- The editor is Emma (Julio's issue #41; it was the Editor until 0.0.50):
  that is the application's name, in the launcher's list and for its
  threads, and its file and its package go by it, lisp/emma.lisp and
  CLARA.EMMA, where they were lisp/editor.lisp and CLARA.EDITOR. The
  names inside the file and in the tests say what it is and stayed: the
  struct `editor`, `open-editor`, `editor-wrong`. The title of its
  window is `title`'s to say and nobody else's: `Emma` for a text with no
  file, and `Emma - ` and the name of the file once there is one (Julio,
  the same day: "in the window title, i would like it to say `Emma -
  <name of open file>`"). The host tests and the sessions write such a
  title out; none of them calls `title` for what it expects.
- The file browser is Jaid (Julio's issue #45; it was Files until 0.0.54),
  the same way: lisp/jaid.lisp and CLARA.JAID, where they were
  lisp/files.lisp and CLARA.FILES, with the names inside the file and in
  the tests as they were (the struct `browser`, `open-browser`,
  `browser-wrong`), and a window titled `Jaid - ` and the directory that
  it lists, by a `title` of its own.
- An application of the system's that is renamed gets a line in
  `clara.windows::*former-names*`, the old name and the new one. The
  account of a world that leaves an older system says the order of the
  launcher's list in the names of that system, and `arrange` reads them
  through `present-name`: without the line the application is one that
  the account does not name, and goes back behind the name that it was
  defined after, wherever its user had put it. That is all an old name
  is kept for. Nothing is launched by one, and a session or a test that
  asks for the old name has to be told that there is no such application.
- An application is written so that the tests can drive it without its
  thread: `open-editor` makes the window and the state, `key`, `point` and
  `happened` change the state, `render` draws, and `run` is the loop that
  the launcher's thread sits in. The same in lisp/jaid.lisp. A window of
  cells is drawn a row at a time, by `shown`, the strings that were drawn
  last: whatever changes what a row shows has to make the string another,
  or set the row's place to NIL, and what moves pixels moves `shown` with
  them (`scroll`). In the tests, `wrong-cells` holds every cell of such a
  window against the rows it should show, `editor-wrong` and
  `browser-wrong` say which rows those are, and `ref-key` is a second
  editor, kept as a plain list of lines: a key that the editor learns is
  taught to `ref-key` in the same change, and to the walk of random keys
  below it. Under SBCL the files are the host's, in a directory that the
  tests make under /tmp and delete (`scratch`, `write-scratch`), and the
  one function that lists a directory is replaced by `host-names`
  (`clara.jaid::*names*`): SBCL's DIRECTORY gives pathnames.
- Volumes (Julio's issue #52; DESIGN.md has what was decided). A name
  that begins with a number and a colon is on the volume of that number,
  `"2:/mine.lisp"`, counted from 1 in the order of `(clara.fat:volumes)`,
  and any other name is where it always was, on `clara.fat:*volume*`.
  lisp/fat.lisp is the one place that reads that part of a name
  (`volume-prefix`): `name-parts` passes over it, and every function there
  that takes a name hands it to `the-volume`, as a new one does. `names`
  alone gives NIL for a volume that is not there, which is what makes
  PROBE-FILE and DIRECTORY say that there is no such file; everything else
  is an error that says which volumes there are. lisp/boot.lisp takes a
  name apart at its slashes and knows nothing of this, but for
  `%volume-named`: the first directory of a volume is in no directory.
  The language has two functions for what Common Lisp has no word for,
  `clara:volumes` and `clara:copy-file`, which the file system hands over
  with the rest (`provide-files :copy :volumes`, seven functions now).
  What `volumes` says of a volume is read by programs and only ever added
  to. `copy-file` reads a file whole and writes it whole, so it is
  `put-file`'s order and no new way of writing, and it refuses two names
  that lead to one entry (`same-file-p`), however they are spelt: a move
  is a copy and then a delete, in whoever moves, and a file that was
  moved onto itself would be gone. SBCL never loads lisp/boot.lisp, so
  the two are the boots' to try (tools/volumes.txt, and the manual's
  section on a disk of one's own); under SBCL `clara:copy-file` copies a
  file of the host's, and `clara:volumes` says what a test told it
  (`clara.host:set-volumes`). The tests of the file system have two
  volumes on one disk (`two-volumes`, `volume-holds`, `held`). A machine
  that `make run-*` handed a newer build has that build's disk as one
  more volume, which cannot be written: `the disk ... cannot be written`.
- What the pointer carries (lisp/windows.lisp, `carry`; the same issue).
  `*held*` has a fifth place for it, a text, which the program of the
  window says while the left button is down that went down there, and
  which goes with the press. When the button comes up, `pointer-moved`
  tells the window that it is on the inside of (`:drop`, `(:drop x y
  text)`), then the window that the text came from, through its DRAG with
  the buttons as they are, none, and then the button as ever (`let-go`,
  and `call` after it): a test holds the three to that order. `carry`
  gives NIL to a window that still has a `(:pointer ...)` to take
  (`behind-p`), so a program that is behind the pointer cannot give this
  press what an earlier one took hold of. A window that never calls
  `carry` is told nothing new.
- Jaid's two keys for a file (issues #247 and #105; DESIGN.md has what
  was decided). Ctrl-L loads the file that is picked when its name ends
  in `.lisp`, with LOAD in a thread named "loading" (`load-file`), as
  Emma's Ctrl-E has "evaluating". Ctrl-N asks for its new name
  (`rename-picked`, `answer-key`, `rename`), and RENAME-FILE renames it.
  - A question that wants words is `browser-asking` with
    `browser-answer`, beside `browser-asked`, which wants a y. `status`
    shows it first. Whatever leaves `asked` leaves `asking` too: a
    button that goes down on a name, a file that is let go.
  - The tests of Ctrl-L are in the first browser of
    lisp/host/tests.lisp, and take their three files away again. SBCL's
    LOAD writes where in a file an error was to the global
    `*error-output*`, so the test puts another stream there meanwhile
    (`*errors-of-threads*`).
  - The tests of Ctrl-N are in a browser of their own, after
    `clara.jaid::*found*` is `host-found`: `rename` asks it, and SBCL's
    PROBE-FILE gives a pathname.
  - In a session, `^T` types its text and then Enter. A `sendkey ret`
    after it is one Enter more: mine opened the renamed file in Emma.
- RENAME-FILE (lisp/boot.lisp) asks the eighth function of
  CLARA:PROVIDE-FILES, `:rename`, which is `clara.fat:move-file`.
  - RENAME-FILE merges the new name with the old one first
    (MERGE-PATHNAMES), so a new name without a type keeps the old type.
    A caller that wants no type says `:type :unspecific`, as Jaid's
    `rename` does.
  - MOVE-FILE writes the new entry before it deletes the old one, so a
    machine that stops between the two has the file under both names.
    Keep that order.
  - A root of the kind 32 is a file. It grows by a cluster when a
    rename needs more entries than are free, and keeps the cluster: the
    host test of the free bytes says so.
  - tools/session.txt asks RENAME-FILE on each machine of `make test`,
    which have volumes of the kinds 12, 16 and 32, and tools/volumes.txt
    asks it across two volumes. tools/boottest.sh checks the volume
    after each session.
- Jaid and volumes (lisp/jaid.lisp). The directory `""` is the list of
  the volumes, above every first directory: `above` says where the way up
  leads, which is nowhere on a machine with one volume, so nothing that
  such a machine shows has changed. `volume-of` and `whole-name` say
  which volume a name is on, by what the language says of the volumes,
  and never by reading the name for a number: under SBCL the two volumes
  of the tests are two directories of the host's, named `one/` and
  `two/` under a `*default-pathname-defaults*` of the test's. `*found*`
  is PROBE-FILE, which gives a pathname under SBCL, so the tests put
  `host-found` there, as they put `host-names` into `*names*`. A question
  of the last row is `asked`, its words and what y does, for a file that
  is to be deleted and for one that would be replaced. `pressed` is the
  name that the button went down on and whether letting go of it there
  opens it, and the first move takes it away: what is carried is not
  opened. `put` is where a file comes to a directory, by Ctrl-V and by
  the pointer, and `transfer` the copy, and the delete after it for a
  move. In the tests `browser-events` does to a browser what happened to
  its window, as its thread would, and `browser-pointer` moves the
  made-up screen's pointer to a place of its window. tools/volumes.txt
  starts in the world that the first AArch64 session saved, so `until`,
  `pointer-at`, `shows` and `cursor-at` are there, and defines `says`, a
  row of the window on top with its colours either way round; the sizes
  that it expects of the volumes are those of that boot's disks.
- Settings (lisp/settings.lisp, the package CLARA.SETTINGS, Julio's issue
  #58; DESIGN.md has what was decided). The application holds nothing: a
  line of `*lines*` is a variable of the system's with its words, a
  function that reads it, the values that the window can give it, in
  their order, and a function that sets it. A new line goes into
  `*lines*`, its variable into `clara.system::*settings*`
  (lisp/system.lisp), which is what takes it across an upgrade, and both
  into the tables of the tests (`*setting-names*`, `*setting-rows*`,
  `*setting-notes*`): a test holds the two lists against each other, and
  a check at the top of lisp/host/tests.lisp writes the six variables out
  with the values that the system comes with. The tests are then run by
  a system that came with the console's letters for its bar, which is
  what their desks have, so that an account there says nothing of the
  bar until a test has set it. A variable of that list is one whose
  value a text can say, or the account says only that it was set. What a
  line sets has to hold at once, or the line's note says when it will:
  `clara.windows:redraw` is what makes the window manager read `*font*`
  again, and whatever else START comes to read of a variable is read
  again there. A line makes a font before it sets a variable to it
  (`to-be-had`), so that what cannot be had is said in the window and not
  on the serial port. The window is in the console's letters when the
  screen has no room for it in the windows' own (`letters-for`): whatever
  is set in it, it has to be legible afterwards, so a new line whose
  values make a window larger is tried at its largest. The layout is
  `+name+`, `+back+` and `+value+`, with the `>` three cells before the
  end of a row, and `setting-row` of the tests is the same rule written a
  second time. The window looks at
  its variables every `*look*` milliseconds, a thousand, which the tests
  make five: no host test waits for a second to be over. The desk of
  those tests is narrower than the window, which lies over its left
  edge, and they look at the picked row, at the rows that a key changed
  and at the status, and at every row only where a test asks for that
  (`panel-all-wrong`): as they were first written they looked at every
  cell, on a desk of 520 pixels, after every key, and took 2.6 seconds
  of the two that CI had to spare there then (issue #122); they take half a
  second. tools/upgrade.txt is where a kernel runs the file: it launches
  the window, presses its keys and its `>`, and finds what was set in
  the world that the newer system makes.
- Sara (lisp/sara.lisp, the package CLARA.SARA, Julio's issue #313;
  DESIGN.md has what was decided, and what else each choice could have
  been). A small language model that learns names in a window: the
  model and the numbers of the chapter that the issue names, in this
  system's own code. What chance gives it comes through `*chance*`, and
  every test of it draws from a chance that is counted
  (`counted-chance` in lisp/host/tests.lisp): no test of it waits on
  luck. What a test holds is a count, an order, a comparison, or a loss
  as the model itself has it, never the digits of a float written out.
  The model is held against `plain-loss` of the tests, the same sums in
  plain numbers and the chapter's way: a change to what the model is
  goes into both, and one that the plain numbers should not have is a
  mistake. A number that can come out as nothing is not divided by and
  not given to LOG: a share can be too small for a float, which is why
  the loss of a guess is worked out as it is (`surprise`). The lesson
  asks its window between two characters (`*between*`), so that a key
  waits a character long and not a name; whatever else a lesson comes
  to do for long asks the same way. lisp/names.txt is makemore's file,
  unchanged, and is replaced by hand like the fonts and the roots: its
  SHA-256 is in DESIGN.md, its license in lisp/LICENSE.names, and the
  tests and the manual count its names. A model keeps only the names
  that it will come to (`given` is how many there were): what a window
  keeps alive, every collection of the machine goes through for as long
  as the window is open. What the manual shows of Sara is typed at an
  emulated kernel on CI, where a name takes up to a second, in the boot
  that types the whole manual. That boot had a minute and a half then,
  and has three minutes since issue #563. It took
  66 to 70 s on CI's slow runners before Sara and 83 s with a lesson
  left learning in its window, of ten names and of two alike: a thread
  that learns shares the processor with the lines that are typed after
  it, and both collect with whatever it keeps alive. So the transcript
  closes the window as soon as it has seen it, Ctrl-Q through
  `clara.windows:key-typed` and `join-thread` on what `launch` gave, in
  one `let`, and nothing leaves a thread learning behind it. What a
  chapter's transcript adds to that boot is measured where it is typed,
  in the manual's own session (the time and `(room)` typed before and
  after the chapter in a copy of build/manual-first.txt, `NO_HVF=1`),
  not at a first prompt, and read in the log of a slow runner
  (`boottest manual: ok after`, where `compiled itself and boot.lisp
  in` says 4,000 ms or more) before a pull request's description is
  called done. And no transcript makes something of an application's in
  a `defvar`: a `defvar` typed at a prompt is written down in
  /home/defined.lisp and evaluated again by the machine that the manual
  starts again, before the application's file is loaded, where
  `clara.sara:` cannot be read and everything after it in the file is
  passed over with it; and one that launches opens its window there.
  The model goes into its variable with `setq`. The second boot's log
  says what it loaded and what it passed over (`home:` in
  build/boot-manual-again.log), and no line of a session asks: read it
  after a change to what the manual types. The window's rows
  are `lesson-rows` of the tests, written a second time, and the keys
  are tried in the middle of a name as well, through the window's own
  events.
- Finding (lisp/emma.lisp, Julio's issue #59; DESIGN.md has what was
  decided). `look-for` is the one place that looks: from the cursor to
  the end of the text and then from its start, a line at a time
  (`found-in`, which is handed both strings in small letters), and what
  it finds is the text from `mark` to the cursor, like what the pointer
  highlights, so nothing new is drawn for it. What it gives back is the
  words of the status row, and `key` and `ask-to-find` are where they are
  put there: a new thing for the row to say of a look is a string there,
  in `ref-find` of the tests, which words it a second time, and in the
  manual's table. A line that the window does not show is brought to its
  middle by `to-the-middle`, which moves the rows outside `render`: so it
  calls `lift-cursor` first, as `render` does, and whatever else comes to
  move the rows does too, or the bar of the cursor is copied with its row
  and stays where no cursor is. The walk of keys found that, eleven times
  in seven hundred steps, where the checks that were written for the key
  had not: a check there draws the window (`render`) before the key that
  it is about, since a cursor that was never drawn leaves nothing behind.
  In the tests `ref-find` is the second opinion: the text as one string,
  which SBCL's SEARCH looks through with `char-equal`. The walk looks for
  a few characters of a line that it picks, in capitals, or for what no
  line has, presses Ctrl-G after every other one, and counts what came of
  it, so a change to the keys of the walk is followed by a look at those
  counts. The words that an editor with no file begins with name five
  keys in 73 characters, of the 79 that a window of 80 columns has room
  for: a sixth key means fewer words for the others. A boot presses the
  two keys in tools/volumes.txt, where Emma has a file of two lines open,
  and holds the row against `lit`, with a string that ends before the
  cursor's cell. It is not tools/session.txt's to show, which had no
  seconds for it on x86_64 then (issue #213). That session pays for the
  file all the same: it launches Emma, unloads it and launches it again, on
  all three machines, so what is added to lisp/emma.lisp is compiled
  six times a run of `make test`. The six functions of finding made a
  load 0.06 seconds longer where x86_64 is emulated, 0.62 for 0.56
  (`(time (load (clara.system:system-file "emma.lisp")))` in the world
  that the first session saved, on the kernel before and the kernel
  after).
- Pathnames (issue #423; DESIGN.md has what I decided, "Pathnames").
  - PATHNAME is a structure of eight slots (lisp/boot.lisp,
    "Pathnames"): the six parts, the namestring, and whether the
    namestring reads back as the same pathname. Three places in C know
    it by its name and its length: `print_structure`
    (kernel/lisp/print.c) writes `#P` and the seventh slot, and refuses
    under `*PRINT-READABLY*` when the eighth is NIL; `read_sharp`
    (kernel/lisp/read.c) calls PATHNAME for `#P`; and `is_pathname`
    (kernel/lisp/builtin.c) is what EQUAL, EQUALP and the hash ask. A
    slot more changes all of them.
  - Make a pathname with `%pathname-of` when its parts come from a
    string, and with `%made-pathname` when a program gives them, as
    MAKE-PATHNAME and MERGE-PATHNAMES do. Both work the namestring out,
    and the second holds it against the parts. Never call
    `%new-pathname`, and change no pathname afterwards.
  - A function that takes the name of a file calls `%file-name` on it
    first, which gives the string for the file system: of a string, a
    pathname or a stream that OPEN made, merged with
    `*DEFAULT-PATHNAME-DEFAULTS*` once that is bound. A function that
    answers with the name of a file answers with `(pathname name)`.
  - A file of the world that wants such an answer as a string calls
    NAMESTRING on it. Jaid's `names-in` and `found` do. Under SBCL the
    pathnames are the host's, so the host tests put their own functions
    into `clara.jaid::*names*` and `*found*`.
  - A text of the self-test about pathnames goes into `compilations`
    (kernel/lisp/lisp.c). PATHNAME costs some thirty calls, and each
    call is a collection in the GC stress boot's first pass.
  - No text of the self-test reaches the file system. PROBE-FILE,
    TRUENAME and OPEN refuse a wild name before they ask it, which is
    how the self-test holds their FILE-ERROR.
  - An answer of a session that has a file's name in it prints
    `#P"..."`. A session that holds what DIRECTORY gives against
    strings maps NAMESTRING over it first: an `until` that compares a
    pathname with a string answers NEVER after its 400 looks.
  - tools/language.txt holds the functions that take a name apart,
    which SBCL answers alike. Nothing there opens a file or asks
    DIRECTORY: under SBCL those are the Mac's files. PATHNAME-HOST,
    `*DEFAULT-PATHNAME-DEFAULTS*` itself and USER-HOMEDIR-PATHNAME
    differ from SBCL by design, and stay out too.
- Files since 0.0.200 (issues #544, #542, #543, #547 and #541;
  DESIGN.md has what I decided, "Files: a disk for the suite ...").
  - The file system hands the language twelve functions with
    `clara:provide-files`, and `%files` is that list in that order
    (lisp/boot.lisp, "Files"). The twelfth is `:add`, since 0.0.349.
    A thirteenth goes into lisp/fat.lisp's call, into `%files` and
    into `provide-files` of lisp/host/clara.lisp, which the host tests
    call.
  - PROBE-FILE, TRUENAME and DIRECTORY answer with the one name of a
    file (`%true-name`): absolute, each part spelt as the disk spells
    it, the volume only for a file that is not on the volume that a
    name without one is looked up on. An answer of a session shows
    that name, whatever the entry asked by. Compare two names of a
    file by their truenames, not by their strings.
  - DIRECTORY walks the directories itself (`%walk`) and asks the file
    system for one directory at a time. `*.*` and `*` list directories
    too: a session that deletes what DIRECTORY found asks
    PATHNAME-NAME first.
  - A logical pathname is the PATHNAME structure with a string as its
    host. `%logical-hosts` is a variable of the world, and SYS is in it
    from the start. A text of the self-test that defines a host binds
    `cl::%logical-hosts` around itself, and an entry of
    tools/language.txt defines its host with SETF of
    LOGICAL-PATHNAME-TRANSLATIONS, which can be done twice.
  - EQUAL in C compares the version of two logical pathnames and of no
    others (`equal` in kernel/lisp/builtin.c).
  - OPEN's `:if-exists` is `:error` when nothing is said, and not the
    standard's `:new-version`: that is decided, and two tests of the
    suite stop there. `:rename` keeps `name.bak`.
  - lisp/fat.lisp dates an entry by `clara:*time-zone*` through
    `zone`, which takes anything that is no time zone for Greenwich.
    A time zone is a number of hours from -24 to 24, whole or a ratio
    that comes to whole seconds (issue #209, 0.0.312). The host tests set that variable to nonsense and write
    a file.
  - A file is written at CLOSE, and whole when FINISH-OUTPUT or
    FORCE-OUTPUT asks (0.0.213): a session that looks for a file looks
    after the WITH-OPEN-FILE or after one of the two.
  - `%file-name` takes `..` out of a name before a file system sees it
    (`%without-up`, 0.0.212). A file function that gets its name
    another way has to call it too.
- DRIBBLE, ED and INSPECT since 0.0.228 (issue #586). DRIBBLE is in
  lisp/boot.lisp: two streams of its own in the place of
  `*STANDARD-INPUT*` and `*STANDARD-OUTPUT*`; the one that reads marks
  the one that writes as at the start of a line, or every typed line
  is followed by an empty one in the file. INSPECT and ED are in
  lisp/clos.lisp beside DESCRIBE. ED finds `CLARA.WINDOWS:LAUNCH` by
  name when it is called: Emma's file is loaded at its first launch,
  so nothing of Emma's can be named in a file that is loaded at boot.
- `*PRINT-CIRCLE*` since 0.0.229 (issue #439). The printer in C gives
  out the labels (`met` and `rest_met` in kernel/lisp/print.c): every
  round goes through the object twice, once with nothing written
  (`p->noting`) and once to write. A change to what the printer goes
  into, or to where it stops, holds for both passes or the labels are
  wrong; a new place where an object may stand goes through
  `print_nested`. A part of an object's own text, a name or a
  namestring, goes through `print_object` and gets no label. A
  test of a list that leads back into itself under `*PRINT-PRETTY*`
  binds `*PRINT-LENGTH*` or `*PRINT-LEVEL*`, so that a mistake ends.
- One piece of output has one table of labels since 0.0.282 (issue
  #620). The table is in a record that `CL::%CIRCLE` holds
  (`lisp_circle_record`, kernel/lisp/print.c).
  - The outermost call makes the record and runs two times: `written`
    in kernel/lisp/builtin.c for the printer, and `as-a-piece` in
    lisp/pprint.lisp for a PPRINT-LOGICAL-BLOCK. The first run finds,
    and the second run writes.
  - A call inside finds `%CIRCLE` bound and uses the record. Each call
    has a number, and each round of a call has a number
    (`lisp_circle_next`). `met_by_all` decides with the two numbers if
    a second look at an object is a second occurrence.
  - A method of PRINT-OBJECT and the forms of a block run two times
    while `*PRINT-CIRCLE*` is true. A test with a method that counts
    its calls must know this.
  - Lisp asks with `%CIRCLE-MET` and `%CIRCLE-REST`. A new function
    that writes parts of an object calls them, or the object gets no
    label there.
  - `%CIRCLE` is an internal symbol. As an external symbol it fails
    NO-EXTRA-SYMBOLS-EXPORTED-FROM-COMMON-LISP of the ANSI suite.
- GET-INTERNAL-RUN-TIME since 0.0.227 (issue #585): `thread_tick`
  (kernel/thread.c) counts each tick for the thread it finds running,
  and `thread_run_ticks()` gives the running thread's count. The host
  program counts the same way in tools/host/machine.c: a change to one
  goes to the other. The seven functions of the environment since
  0.0.226 (issue #584) are primitives in kernel/lisp/builtin.c.
- A wrong `:start` or `:end` is a TYPE-ERROR since 0.0.225 (issue
  #488). A function in Lisp that refuses a bound calls `%no-part`, or
  `%wrong-bound` when it has words of its own (lisp/boot.lisp); one in
  C calls `no_part` (kernel/lisp/builtin.c). Never `error` or
  `lisp_fail` for a bound. The datum is the bound that is wrong and
  the type the integers it could have been.
- A text of the self-test cannot print REAL: lisp/clos.lisp exports
  it, and the self-test runs before that, so it prints as
  `COMMON-LISP::REAL` there and as `REAL` in the host program, which
  tools write the answers from.
- SLEEP and `clara:wait-event` take a ratio or a float since 0.0.224
  (issue #409): `ticks_of` (kernel/lisp/thread.c) rounds any real
  number up to a tick. A text that times one asks for a range, never
  for a count of ticks: a collection between two readings of the clock
  adds ticks in a stress boot.
- A division by zero says who divided since 0.0.223 (issue #523). A
  function in C that divides calls `lisp_dividing(a, b)` with the two
  numbers the program gave before it begins, and the code that finds
  the zero calls `lisp_division_by_zero()` (kernel/lisp/eval.c), which
  fills OPERATION and OPERANDS when the record is the running
  primitive's. A new dividing primitive does the same; a function in
  Lisp makes the condition itself, as EXPT does (lisp/boot.lisp).
  ARITHMETIC-ERROR's two readers are written by hand: the substrate
  makes an overflow with no slots, and they answer NIL for it.
- `*MACROEXPAND-HOOK*` since 0.0.222 (issue #512; DESIGN.md,
  "`*MACROEXPAND-HOOK*`"). Whatever expands calls the hook: in
  kernel/lisp/eval.c `hooked()` says whether there is one and
  `through_hook` calls it; in lisp/compiler.lisp `expand-with` and
  `expand-symbol` do. A new way to expand goes through one of them.
  `%hooked-expansion` (lisp/boot.lisp) is walked before the world is
  compiled: it binds the variable back to FUNCALL around its own COND,
  or expanding that COND comes back to it without end.
- DEFINE-SYMBOL-MACRO since 0.0.221 (issue #511). A symbol has a third
  flag, `LISP_SYMBOL_MACRO` (kernel/lisp/lisp.h), beside special and
  constant, and its form under the property `%symbol-macro`. Whatever
  reads or sets a variable that no frame binds asks `symbol_macro_of`
  first (kernel/lisp/eval.c: `eval_car`, `sf_setq`,
  `lisp_macroexpand_1`); the compiler asks MACROEXPAND-1
  (`convert-variable`, `c-setq`). Whatever makes a symbol special
  refuses one with the flag (`define_variable`, `sf_defconstant`,
  `OP_DEFVAR`, `OP_DEFCONSTANT`).
- Declarations since 0.0.255 (issue #623). DESIGN.md has the decisions
  in "Declarations (#623, 0.0.255)". A symbol has a fourth flag,
  `LISP_DECLARATION` (kernel/lisp/lisp.h). A declaration with such a
  name says nothing and gets no warning.
  - The ten names of the standard have the flag from the start
    (kernel/lisp/eval.c). `%mark-declaration` gives it to a name that
    PROCLAIM gets with DECLARATION, to the name of a type, and to a
    name after its one STYLE-WARNING.
  - The evaluator (`declarations`, kernel/lisp/eval.c), the compiler
    (lisp/compiler.lisp) and PROCLAIM give a declaration with no flag
    to `%unknown-declaration` (lisp/boot.lisp). Nothing else says the
    warning.
  - Each form that defines a type calls `%no-declaration` first, and
    PROCLAIM asks `%names-type`. A new form that defines a type does
    the same.
  - An entry about the warning goes into tools/session.txt. SBCL
    signals a WARNING for such a declaration, and the host twin of
    `no-declaration` (lisp/host/objects.lisp) does nothing.
  - EVAL and LOAD compile in a full world, so the check of the
    evaluator runs there only for `(cl::%self-test)`. One text of the
    self-test holds it, the one with `sloth-623`.
- A vector of the element type NIL is a string since 0.0.248 (issue
  #613). Its storage is a string of NUL characters (`string_of_nothing`,
  kernel/lisp/builtin.c). STRINGP, TYPEP, TYPE-OF, the printer and the
  string functions know it as a string. In the canonical form of
  lisp/clos.lisp, STRING and SIMPLE-STRING are an OR of the characters
  and `no-element`. BASE-STRING is the characters only. A write is an
  error, and CHAR refuses such a vector (`no_characters`). A read of
  an element with AREF, ROW-MAJOR-AREF or ELT is a TYPE-ERROR since
  0.0.279 (`nothing_to_read`, issue #630). The functions that read all
  of a string, and the printer, read the storage.
  - The text of an error must not show such a vector. The printer
    writes its NUL characters, and the log of the boot becomes a binary
    file. tools/boottest.sh then stops with `file: unbound variable`,
    because its `grep` answers "Binary file".
- The slots of a structure and of a condition since 0.0.256 (issue
  #592). `plain-kind` says if a class is one of the two, and
  `plain-slot` does the operation (lisp/clos.lisp). SLOT-VALUE, its
  SETF, SLOT-BOUNDP, SLOT-MAKUNBOUND, SLOT-EXISTS-P and WITH-SLOTS go
  through them. A condition of the system has no slots by name. A new
  operation on a slot asks `plain-kind` before it wants a standard
  object.
- Compiler macros since 0.0.220 (issue #514; DESIGN.md, "Compiler
  macros"). `convert-cons` (lisp/compiler.lisp) asks `compiler-expand`
  about a call of a function for everybody and `compiler-expand-funcall`
  about `(funcall #'name ...)`, after the functions and macros in sight
  and the special forms, before the macros of the world. A new way to
  convert a call asks them too. A body's `notinline` and `inline` go
  into the environment's `notinline` slot through `declare-inlining`,
  which `convert-body` and `convert-function` call: a form with a body
  of its own converts it with one of the two. `INLINE` and `NOTINLINE`
  are exported symbols of the language now; the other names of
  declarations are not, and the code that reads them compares nothing.
- Places of a program's own since 0.0.219 (issue #513; DESIGN.md,
  "Places of a program's own"). A name's expander is under `%expander`
  and comes before `%writer`, `%inside` and the rest in `%setf` and
  `%place` (lisp/boot.lisp). `%place` gives such a place as
  `(%expanded-place reader stores writer)`: a macro that takes a place
  apart with `%place` writes what it got with SETF and with nothing
  else, or a program's place is read where it should be written.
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
- A vector with a comma in it inside a backquote is
  `` `,(apply #'vector `(...)) `` since 0.0.217 (issue #587; DESIGN.md,
  "A vector inside a backquote"). The reader makes the form
  (`backquoted_vector`, kernel/lisp/read.c) and both printers write it
  back as a vector (`vector_in_backquote` in kernel/lisp/print.c,
  `vector-in-backquote` in lisp/pprint.lisp): change the three together.
- Since 0.0.216 (issue #402): a method's parameters have to go with its
  generic function's in `&rest` and `&key` too (`goes-with-p`,
  lisp/clos.lisp; CLHS 7.6.4), also the methods of the system's own
  files, which are refused as the file loads. CALL-NEXT-METHOD with
  arguments works out the fitting methods twice (`other-arguments`).
  COMPILE answers three values, and the self-test prints every value of
  a text. A text of the self-test cannot use the object system, which
  is loaded after it: such a check goes into tools/language.txt or
  tools/objects.txt.
- Macro characters since 0.0.215 (issue #507; DESIGN.md, "Macro
  characters"). A readtable is a structure of two slots, the letters and
  `syntax`, a table of what single characters mean; kernel/lisp/read.c
  (`readtable`, `meaning_under`, `entry_of`) and kernel/lisp/print.c
  (`needs_bars`) know both slots and the shape of an entry, which the
  comment over "Readtables" in lisp/boot.lisp spells out: change the
  three together, and keep C taking a readtable of one slot, which a
  world of an older kernel has. Every place of read.c that asks what a
  character is asks `meaning_of` or one of `blank`, `escapes` and
  `ends_token`: a new comparison with `'('` or `';'` there is a mistake.
  The reader calls `%READER-MACRO` for a function of Lisp's and takes
  `(place)` or `(place value)` back, or anything else for a text that
  stops short. Nothing in lisp/boot.lisp keeps a closure that a DEFVAR
  made at load time: the file is loaded twice, the first time walked, and
  `new_world` panics over a walked function that is left. That is why
  the eight standard macro characters have functions with names
  (`%standard-macros`). A function of a macro character may be called
  more than once for one place in a text, so a test never counts its
  calls.
- System construction since 0.0.207 (issues #579 to #583; DESIGN.md
  has what I decided, "System construction: ...").
  - A compiled file is a text. Its first line is `%compiled-mark`
    (lisp/boot.lisp), and LOAD knows the file by it. A change to what
    COMPILE-FILE writes that an older LOAD cannot read gets the next
    number in that line.
  - `%load-object` and `%loaded` are in every compiled file that holds
    an object without a text. They keep their names and arguments: a
    file on somebody's disk calls them.
  - `%compile-time-macros` lists the macros that COMPILE-FILE evaluates
    as it meets them. A new macro that tells the rest of a file how it
    is read or expanded goes there.
  - COMPILE-FILE writes symbols with `%dump-text`, and not with the
    printer, so that every symbol has its package. What the printer
    writes for a number, a string, a character, a pathname and an array
    goes through PRIN1 in the standard syntax.
  - LOAD without `:print` hands a source to the kernel (`%load-text`),
    whose errors say the file and the line. A change to how a source is
    loaded goes into both ways, `%load-text` in C and `%load-forms`.
  - Nothing signals a STYLE-WARNING, and `*LOAD-VERBOSE*`,
    `*LOAD-PRINT*`, `*COMPILE-VERBOSE*` and `*COMPILE-PRINT*` start as
    NIL: a session shows what it shows today.
  - The entries that compile and load a file are in tools/session.txt,
    under `/deep/er`, and clean up after themselves.
    tools/language.txt has what SBCL answers alike without a file.
  - COMPILE-FILE expands the macros of a program in a form from 0.0.241
    (issues #607 to #609, and DESIGN.md, "Compiled files: macros in a
    form, ..."). `%dump-expanded` compiles the form one time and reads
    each expansion from `*MACROEXPAND-HOOK*`. Thus each macro expansion
    of the compiler must go through that hook. The macros of the system
    and the compiler macros stay in the file as the source has them.
  - `%dump-replaced` puts the expansions into a copy of the form, and it
    does not go into a QUOTE. A macro can put one form into its
    expansion two times, as code and as a constant.
  - `%compile-top-level` reads the forms in a PROGN, a LOCALLY, a
    MACROLET and a SYMBOL-MACROLET one at a time. `%wrapped` puts each
    form back into the forms around it before COMPILE-FILE evaluates or
    writes the form.
  - A list or a simple vector that a form contains two times has a
    label in the file, `#1=` and `#1#` (`%dump-mark`). A hash table and
    an array of objects go into the file as calls of `%load-table` and
    `%load-array`. These two keep their names and arguments, as
    `%load-object` does.
  - The first line of a compiled file says form 2 from 0.0.243. LOAD
    accepts each number (`%compiled-text-p`), thus a file of form 1
    loads.
  - A text of the self-test in kernel/lisp/lisp.c writes a list that
    contains itself with `%dump-form`. The session entries for these
    three issues are in tools/session.txt, after the entry for
    `places.lisp`.
- Bytes and the place of a stream (issue #505; DESIGN.md has what I
  decided, "Bytes, and where a stream is").
  - A stream that OPEN made keeps what it knows of its file in a
    vector of eight, in its slot `of`. The comment above
    `%element-width` (lisp/boot.lisp, "Files") lists the eight. A stream
    of bytes has no text and no function to write with, so `%input` and
    `%output` refuse it, in words that name READ-BYTE and WRITE-BYTE.
  - A function for streams that takes a stream of bytes as well asks
    `%bytes-p` before it calls `%input` or `%output`, as READ-SEQUENCE,
    WRITE-SEQUENCE and FINISH-OUTPUT do.
  - `%bytes-p` takes a second argument since 0.0.254 (issue #590): true
    for the end that a program writes. An echo stream and a two-way stream
    have two ends. `%byte-end` finds the stream of bytes behind a
    synonym, two-way, echo, concatenated or broadcast stream. READ-BYTE
    and WRITE-BYTE hand the byte on to it. A new kind of stream that
    stands for others gets a branch in `%byte-end`.
  - A place is counted in bytes, and in integers for a stream of
    bytes. `%bytes-between` and `%character-at` go between bytes and
    characters of a text.
  - CLARA:PROVIDE-FILES takes `:read`, its ninth function:
    `clara.fat:read-file`, the file in page frames. `%file-bytes`
    copies them into a string and gives the frames back in an
    UNWIND-PROTECT, as every caller of that function has to.
  - SBCL never loads lisp/boot.lisp, so no host test reaches OPEN's
    streams. tools/session.txt writes and reads a file of bytes and
    moves a stream on every machine of `make test`, and the manual's
    session does on its own boot. Change both when a stream of bytes
    changes.
- What an application does with a file it does with the language: OPEN,
  READ-LINE, PROBE-FILE, DIRECTORY, DELETE-FILE. So it only ever sees what
  lisp/boot.lisp makes of the file system, on ClaraOS, and that side is
  tested by the boots: tools/session.txt types a file into the editor,
  saves it and reads it back at the serial port. A session waits for the
  editor through the screen: `cursor-at` (defined there) looks for the
  cursor's bar at a cell of the focused window's surface. What is typed
  between two waits stays under 64 events of the keyboard.
- Packages (lisp/parker.lisp, the package CLARA.PARKER, Julio's issue #43;
  DESIGN.md has what was decided). Parker is a file of `world`, the last,
  and its application is defined there like the REPL's, the last of the
  system's in the launcher's list. A package is taken as a release is: HTTPS only, the
  index against its signature, every file against the index
  (`ask`, `fetch-files`). The index's form is read by every ClaraOS that
  there has been, so it is only ever added to: a line that `entry-line`
  does not know is passed over, and a package with a line that it knows
  and that is wrong is left out (`whole-p`). `described` in
  tools/release.py holds what is published to the same rules, so a
  change to what a line may say is a change to both. On the disk the
  file `package` is written last and deleted first (`take`, `erase`), and
  every file is fetched before the first is written.
- The disk says what is installed, and a world follows it (`follow`).
  lisp/system.lisp calls it at every start, before the text of `/home`,
  through `clara.system::*parker*`, which lisp/parker.lisp sets as it is
  loaded: `:start`, with `:made`, `:resumed` or `:bare`, and `:packages`,
  the names of the packages of the language that are an installed
  package's and so not the user's (`user-packages`). What a world has is
  `*loaded*`, a variable of the world's like any other. What a start says
  of packages goes through `clara.system::tell`, so the report has it,
  and begins with `packages: `.
- What a package brings into a world leaves with it (0.0.267, for ASDF).
  `bring` records the packages of the language that the files made, and what
  they added to `*FEATURES*`, to `*MODULES*` and to
  `clara:*module-provider-functions*` (`added`). `unload` deletes the
  packages with `delete-packages`, which deletes a package that uses another
  one before that one. `take-back` removes the three additions. A package of
  the language stays only when a package that is not the package's uses it,
  and Parker says so. The package `kit` of the host tests makes two packages
  of the language, a feature, a module and a function for REQUIRE.
- The tests of Parker (lisp/host/tests.lisp, "Parker"). `published` is
  what a web server has of a source, signed with the tests' key, or wrong
  in the ways its options say; `installed-tree` what a disk has of a
  package; `parker-machine` a machine with such a disk on such a network,
  started as its state says; `not-installed` what a refusal leaves, which
  has to be nothing, on the disk and in the world. Under SBCL the world
  is one for all machines, so the packages of the language that a test's
  package makes are named in `forget-world`, which takes them away
  between machines. LOAD is the host's there: `clara.parker::*load*` is
  given a function that reads the machine's disk, and an application's
  file, which the launcher loads with LOAD, is never loaded by a host
  test. That is the boot's to try: tools/network.txt installs `sun` from
  the test's web server, launches its application, replaces it by a
  newer version (`packages-newer` in the Makefile, the same package under
  a higher number), upgrades the system and takes it out. A package that
  is added to packages/ gets its lines there.
- No test asks the place where packages are published, as none asks the
  place of the releases. lisp/host/tests.lisp takes
  `clara.parker:*sources*` away once it has looked at it. A session that
  types `clara.parker:available`, `install` or `update`, or launches
  Parker, whose window asks as it opens, has set that variable first, or
  has the test's name server, which knows no name outside this computer.
- What claraos.org has of packages is the directory packages/, laid out
  by `python3 tools/release.py packages` and signed with the release's
  key: `make release PACKAGES=<directory>`, which the website's workflow
  runs and `make release-test` tries with a key of its own. The
  directory that is laid out is made anew each time, so it is never one
  that holds anything else. A change to packages/ alone is no change to
  the system and bumps no version of it: a package has its own version,
  in the first line of its file `package`, and a machine that has the
  package takes a change only when that number is higher
  (`clara.parker:update`).
- ASDF is the package `asdf` (packages/asdf, for issue #358). Do not edit
  packages/asdf/asdf.lisp. `python3 -I tools/asdf-port.py <asdf.lisp>
  packages/asdf/asdf.lisp` makes it from the file that the ASDF project
  publishes. `EDITS` in that tool lists each change with its reason. The
  file of the ASDF project is not in the repository.
  - The tool stops when a change does not find its text, and when the file
    is not the version that `VERSION` and `SHA256` name. For a new version
    of ASDF, change those two, correct each change that stops, and give
    packages/asdf/package the new version.
  - ASDF supports Mezzano, and most changes put `clara` beside `mezzano` in
    a feature test. For UIOP, ClaraOS is an operating system of its own
    (`:os-clara`) and not a Unix. Thus UIOP deletes a directory tree in
    Lisp, and runs no `rm`.
  - REQUIRE asks the functions of `clara:*module-provider-functions*` for a
    module that nothing provided (lisp/boot.lisp, 0.0.267). ASDF puts
    `module-provide-asdf` there.
  - tools/network.txt installs the package from the web server of the test.
    It loads a system with a dependency from `/home/common-lisp/`, and it
    takes the package out again before the upgrade.
- Quicklisp is the package `quicklisp` (packages/quicklisp, for issue
  #358). DESIGN.md has the decisions. The repository has no file of
  Quicklisp, and none goes in.
  - `(clara.quicklisp:install)` fetches the quickstart file and loads it
    only when its SHA-512 is `*quickstart-sum*`. For a new quickstart
    file, change the sum and give packages/quicklisp/package a new
    version.
  - Each address of Quicklisp goes by HTTPS (`clara.quicklisp:address`).
    Plain HTTP is only for the hosts of `clara.quicklisp:*plain-http*`,
    and that list is empty. This is Julio's decision of 2026-12-24. Do
    not change the default.
  - The client learns ClaraOS from `local-init/clara.lisp` in its own
    directory. That file calls `clara.quicklisp:adopt`, which loads
    client.lisp of the package. A method in client.lisp is for a
    function of the client whose default does not work on ClaraOS.
  - The package's file reads and writes with `clara.fat` and
    `clara.unsafe`, and not with OPEN. The host tests have a made-up
    disk, and `clara.quicklisp::*load*` is their function that reads it.
  - No test asks a host of Quicklisp. The host tests have a quickstart
    file and a client of their own (lisp/host/tests.lisp, "Quicklisp").
    tools/network.txt installs the package from the web server of the
    test, and fetches from that server by the rule. A trial of the full
    installation by hand uses that server with a copy of the files of
    Quicklisp. In that copy, each address leads to a name that ends in
    `.test`.
  - A trial by hand against the hosts of Quicklisp or Ultralisp needs
    Julio's word each time. Julio permitted one trial on 2026-12-24,
    and DESIGN.md has the results.
- The changes of 0.0.335 to 0.0.350 (issues #679, #671, #682, #675,
  #676, #153, #322, #166, #230, #529, #444, #448, #427, #207, #681 and
  #236, with #674 and #141 for the tools). DESIGN.md has the decisions,
  "Violet, the clock, files that grow ...".
  - SUBTYPEP keeps its answers for closed types (`*closed-names*`,
    lisp/clos.lisp). Put a name into that list only when no definition
    of a program can change an answer about it.
  - LOAD gives the collector its turn after each form of a file on a
    disk and of a stream. The system's own files load without that turn
    (`lisp_load_text` with BETWEEN 0). Keep it so: the start of a new
    world must not become slower. A check of the heap's length in
    tools/memory.txt must keep an object that fits in no gap of the
    heap. An object of a size that the heap had before goes into its old
    place, and the check then sees no error.
  - Each stream counts its column in WRITE-STRING (`%stream-column`,
    lisp/boot.lisp). The printer in C knows a stream by its number of
    slots (kernel/lisp/print.c). Change the two together.
  - The arrows of Settings go through `*zones*` (lisp/settings.lisp):
    the whole hours and the zones with a part of an hour.
  - DEFMETHOD calls ADD-METHOD and REMOVE-METHOD only when a program
    gave them a method (`program-method-p`, lisp/clos.lisp). Without
    one, DEFMETHOD must call no generic function.
  - The console counts the rows that a line filled (`*joined*`) and
    remembers a row that started only for the cursor (`*begun*`,
    lisp/console.lisp). It drops an escape sequence of the serial port.
    The clock says when a sequence is over (`byte-soon`). One wait for
    the event of the port does not: a byte that came before can set that
    event. A session types such bytes before the windows start.
  - A window sets `clara.listener:*ended*` when it takes the Enter of a
    line. The listener says `error: interrupted from the keyboard` for a
    Ctrl-C after that.
  - A request to the sound card is in the cleanup of an UNWIND-PROTECT,
    as a request to a disk is. Do the same for each new device that
    answers one request at a time.
  - The printer writes bars as SBCL does in base 10 (`as_sbcl_counts`,
    kernel/lisp/print.c). In a different base, it keeps the bars of the
    standard's rule. Compare a change there with SBCL on names that
    chance makes, and not only on the self-test.
  - The time is the firmware's time at the start plus the seconds of
    the machine's own clock (kernel/timer.c, kernel/arch/*/clock.c). A
    session stops the machine with a line `^P seconds`
    (tools/boottest.sh). A session cannot end with that line.
  - A stream that only added to its file sends the new bytes
    (`%send-bytes`, `%send-text`), and the FAT driver adds them
    (`add-to-file`). The stream writes the file whole when the count of
    the volume changed (`stamp`), after FILE-POSITION moved the place,
    and for `:io`. A change to lisp/fat.lisp that writes a directory
    must go through `write-directory`, which counts.
    `clara.fat:write-file` has one value, and the streams call
    `write-counted` for the count. A check of what a file holds does not
    see a stream that writes its file whole each time. For that,
    tools/session.txt counts how many times a stream adds.
  - tools/run.sh does not give a machine a build that is older than
    its system. `OLDER=1` gives it all the same.
  - tools/ansi/rt.lisp says "owed" and "again", and tools/ansi/run.py
    gives the owed tests to a new process. This is the record of the
    harness. It is not a place for Common Lisp that makes a test pass.
- Violet, the IRC client (lisp/violet.lisp, the package CLARA.VIOLET,
  issue #236, 0.0.350). It is the sixth application in a file, and the
  sessions and the manual write the six names.
  - A thread reads the connection (`read-link`) and gives each line to
    the thread of the window through `inbox`, with the lock of the
    client. Only the thread of the window draws.
  - A session that asks about Violet waits for the thread of the window
    first: `said` and `known` in tools/network.txt wait until the thread
    has its client. A slow runner asked before that, and the boot failed.
  - TLS is the default, at the port 6697. Plain IRC is only for the
    servers of `clara.violet:*plain*`, and that list is empty. This is
    Julio's scheme for Quicklisp (2026-12-24). Do not change the
    default.
  - `(clara.net:connect name port :secure t)` gives a stream of lines
    through TLS. A session of TLS has a lock (lisp/tls.lisp): one thread
    reads while a different thread writes.
  - A connection that a program reads as a stream of lines (`lines`,
    lisp/net.lisp) keeps its connection when bytes come that the window
    has no room for. A fetch ends the connection there. Do not make the
    two the same: a fetch finds a file that is too long this way.
  - A package that uses COMMON-LISP must not define a function with a
    name of Common Lisp. SBCL refuses the file in the host tests: the
    function `room` of the first version did this.
  - No test connects to a real IRC network. tools/serve.py is an IRC
    server with TLS and without it, and `{{irc}}` and `{{irc-plain}}`
    in a session are its ports. The made-up network of the host tests
    has one too (`irc-server`, lisp/host/tests.lisp). A trial by hand
    against a real network needs Julio's word.
- Ares, the web browser (lisp/ares.lisp, the package CLARA.ARES, Julio's
  issue #44; DESIGN.md has what was decided). It is an application in a
  file, installed by the last lines of lisp/terminal.lisp like Emma, so
  it is in the launcher's list of applications, which the sessions and
  the manual write out. A page goes through four steps, each
  a function of what the one before made: `bytes-text`, `read-page`,
  `lay-page`, `paint`; a change belongs to one of them, and so does its
  test. Every page is asked for by HTTPS (`secure`): nothing in that file
  hands `clara.net:fetch` an address that begins with `http://`, and what
  is sent of an address has been through `sendable`, so that a page's
  link cannot write a line of its own into a request.
- The reader (`read-page` and what it calls) follows the rules that
  browsers read a page by, the WHATWG's HTML Standard, 13.2, and the lists
  at its top are that standard's lists: which kinds end a paragraph,
  which end by themselves, which a tag cannot close an element across. A
  change there is held against a browser, not against what seems right.
  lisp/host/pages.lisp has the pages and the tree that Chrome makes of
  each; add the page that a change is about, with an empty tree, and run
  `python3 tools/pagecheck.py --write`, by hand, on a computer that has
  Chrome: it is no part of `make test`. The two places where the reader
  is not the standard's are written down in the tests with the trees
  that it makes. That file cannot hold a return or a character of the
  code 0; the tests make such pages themselves.
- The kind of an element is a keyword for a kind that lisp/ares.lisp
  names anywhere, and the name as a string for any other (`tag-of`): what
  a page writes is never interned. So a kind that gets a clause of its
  own becomes a keyword by being written there, and code that looks at a
  kind compares with `same-tag` or `in`, never with `string=`. Under SBCL
  far more keywords exist than on the machine, so a kind that the file
  does not name is a keyword in the host tests and a string at a kernel:
  what `lay` does with an element must not depend on which, which is why
  the clause for a string stands behind the ones that look at what a tag
  said.
- Laying out (`lay` and what it calls). Whatever makes a line goes
  through `add-piece` and `end-line`, and whatever leaves space through
  `more-gap`, which keeps the largest. `measure` runs the same code with
  nothing laid out, to find how wide a cell is at the least and at the
  most: a new kind of element that makes something other than pieces
  looks at `laying-measuring` before it makes it, or a table's cells are
  laid out twice. The tests have `page-wrong`, what is out of order in
  any page that was laid out (a piece outside the page, over another, or
  not as wide as its text), `broken`, a second way of breaking words into
  lines, and a page of everything that is laid out at every width: a new
  kind goes into that page.
- The window. `draw` draws and `render` draws and shows; the tests call
  `draw` after each key and hold the surface against what drawing
  everything anew gives (`ares-wrong`) and, where they say so, against
  the page (`ares-unruly`), and `render` only where they look at the
  screen (`screen-wrong`): showing a window on the tests' desk takes
  twenty milliseconds under SBCL, and the host tests' seconds are
  counted (issue #122). A window fetches through `clara.ares::*take*`, where
  the tests put a function that hands out a list of pages (`*ares-web*`);
  one test calls the real one, on the made-up network. Whatever the
  window keeps of what it drew (`view-shown`, the two rows) is set to NIL
  by what changes it, or the window shows the page of before.
- No test asks the Internet, and nothing typed by hand does: Ares names
  ClaraOS to every web server. The boot that fetches (tools/network.txt)
  has the test's name server, and launches Ares at the pages of
  tools/pages, which the Makefile puts beside the release that
  tools/serve.py hands out; the lines that the first of those pages comes
  to at the prompt are the ones that SBCL makes of it, so a change to how
  a page is laid out changes that line of the session. The manual's
  transcript launches Ares with no address, since the machines that the
  manual is typed at reach the Internet: with none, Ares shows the page
  that it has of itself and asks nobody.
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
- A safe point is `safe_point()` in eval.h, a look at `lisp_attention`,
  and `attend()` in eval.c is the call behind it. Whatever brings about
  something for a thread to see at a safe point sets that word: the
  allocator when it is time to collect, a thread that queues for the
  runtime, whoever stops or interrupts a thread, an interrupt. `attend`
  clears it before it looks at anything, and what is still to be answered
  when it returns sets it again. The timer sets it at every tick, so a
  place that forgets to shows as a wait of up to a hundredth of a second
  and not as a machine that hangs: what finds it is a test that wants the
  thing seen at once, like the loop of `new_world` that makes lists in
  less than a tick and has to collect.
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
- When the collector, the allocator or a fault report says that freed
  memory was used (`LISP_FREED`, 0x7deaddeadded, is what a freed word
  holds), something kept an object across a safe point. `(cl::%collect)`
  in a text of the self-test puts a collection where it is wanted, and
  `(cl::%collect-every 1)` has every safe point collect, which is what
  tools/stress.txt types: run it with
  `SESSION=tools/stress.txt NAME=stress tools/boottest.sh aarch64`.
- Evaluating is coming to a safe point: `lisp_apply` is one, and so is
  GO. So across any call of `eval_car`, `progn`, `lisp_eval` or
  `lisp_apply`, an object that has to survive is on the evaluator's value
  stack (`*g_sp++ = x`, or `lisp_push` in a loop, which looks for room),
  not in a C variable: the frame a special form made, the arguments so
  far, a list being built. Forms need no pushing; they hang from the
  function being called. Whatever a function pushes or binds it gives
  back on every way out (`g_sp = base`, `unbind(bound)`):
  `lisp_evaluate` panics when the stacks are not where they were.
- After every one of those calls, look at `g_unwind.to` (or
  `lisp_unwinding()` outside eval.c) and return when it is set: a
  RETURN-FROM, a GO, a THROW or a condition is on its way out, and the
  value in hand means nothing.
- Report an error from C with `return lisp_fail("... ~S ...", x)`. ~S
  and ~A take a `lisp`, ~Z takes a C string. Say what went wrong in
  words, the way the fault reports do. `lisp_fail` makes a condition of
  the type ERROR. Where a program would want to tell the error apart,
  `lisp_fail_as("UNBOUND-VARIABLE", "NAME", x, "...")` makes one of a
  type that lisp/boot.lisp defines, with a slot or with NULL for none.
  A full stack or heap is a STORAGE-CONDITION, which no handler for
  errors takes.
- Make a TYPE-ERROR in C with `lisp_type_error(x, lisp_type("INTEGER"),
  "...", ...)`, never with `lisp_fail_as`: the condition needs both what
  was given and the type that was wanted (issue #476). `lisp_type` reads
  a type from a text, as Common Lisp writes it: `"LIST"`, `"(INTEGER
  0)"`, `"(OR STRING NULL)"`. A `#` in the text stands for the next
  `int64_t` argument: `lisp_type("(INTEGER 0 (#))", length)`. The
  object must not be of the type you name: a handler counts on that,
  and so do the ANSI suite's tests of errors.
- A package can be deleted (`delete-package`): it leaves the list that
  names are looked up in, and its symbols and what they hold go when
  nothing points to them any more. The five that the substrate holds in
  `lisp_roots` are refused, and so is one that another package uses. An
  object of a deleted package is still a package, so whatever has one in a
  variable can ask about it. It has
  no name and no nicknames from 0.0.238. PACKAGE-NAME gives NIL, and a
  program can use that as the indication. The symbols that had their
  home there have no home package (`lisp_disown`, symbol.c), and the
  printer writes `#<PACKAGE (deleted)>`. From 0.0.332 (issue #622), the
  functions that change a package or find a name in it refuse it, and
  the reader reads no name into it: a thread whose `*package*` it is
  gets a READER-ERROR, and COMMON-LISP-USER for its package.
- MAKE-PACKAGE and DELETE-PACKAGE are functions of lisp/boot.lisp that
  call the primitives `%make-package` and `%delete-package`. Each gives
  a CONTINUE restart with its PACKAGE-ERROR (issue #605). DEFPACKAGE
  gives one for a symbol that is not there (`%symbol-in`). Each CONTINUE
  does what SBCL does, and tools/language.txt has the answers. A restart
  in lisp/boot.lisp gets the type of its condition from the substrate
  (`%package-error-p`: `%of-type` of `%condition-type`). It must not
  call TYPEP, which comes with lisp/clos.lisp. The self-test texts run
  before that file loads, and one of them stopped the first boot because
  of this. `:test` in RESTART-CASE wants the name of a function, not
  `#'name`. DEFPACKAGE examines all its options before it makes the
  package (`%defpackage`, `%apart`), and an error there is a
  PROGRAM-ERROR (`%wrong-package`, issue #603).
- A package uses another after it is made (`use-package`,
  `unuse-package`, builtin.c). USE-PACKAGE refuses a package that offers
  a name which the using package has for another symbol, before it
  changes anything. It takes a list one package at a
  time, and refuses KEYWORD. A name conflict is a `clara:name-conflict`
  since 0.0.285 (issue #532): the functions in C are `%USE-PACKAGE`,
  `%IMPORT` and `%UNINTERN`, and USE-PACKAGE, IMPORT and UNINTERN of
  lisp/boot.lisp call them in a RESTART-CASE with the restart
  `clara:resolve-conflict`. The condition is defined in the part of
  lisp/boot.lisp for CLARA, and the two names are also in the export
  list of lisp/host/clara.lisp: the host tests compare the two lists.
  What is wrong with a package is a
  PACKAGE-ERROR, from C with `lisp_fail_as("PACKAGE-ERROR", "PACKAGE",
  package, ...)` and from Lisp with `%package` in lisp/boot.lisp: the
  ANSI suite handles it by name.
- What changes the symbols of a package is in C as well (`p_import`,
  `p_shadow`, `p_shadowing_import`, `p_unexport` and `p_unintern` in
  builtin.c, on `lisp_import`, `lisp_unintern`, `lisp_unexport` and
  `lisp_intern_own` in symbol.c). What only reads is Lisp in
  lisp/boot.lisp, over `%PACKAGE-PART`. A package keeps its shadowing
  symbols in `shadowing`, which the image holds: `shadows` asks, and a
  check for two symbols of one name passes over a symbol that is on
  the list. IMPORT and UNINTERN refuse such a pair before they change
  anything. `may_lose` keeps the symbols of COMMON-LISP, CLARA and
  CLARA.UNSAFE, and `may_take` keeps a stranger out of KEYWORD: a new
  function that takes a symbol out of a package, or puts one in, asks
  them first. EXPORT looks at the packages that use the
  package (issue #534, 0.0.310), and the files of the world must make
  no conflict. lisp/clos.lisp exports names from COMMON-LISP after
  the world loads other files. A file that comes before lisp/clos.lisp
  does not use one of those names, not for a variable either:
  lisp/compiler.lisp had `number` and `keyword`. The kernel stops with
  the conflict when a file does. EXPORT looks at each symbol of a list
  before it exports one, so a list that it refuses changes nothing. DEFPACKAGE looks up what its
  options name in other packages before it makes the package.
- A stream that reads from other streams is a text stream whose `%more`
  fetches from them (lisp/boot.lisp): a concatenated stream and an echo
  stream. They fetch one character at a time (`%pull`), and the rest of
  a line for READ and READ-LINE, so that what nobody read stays with the
  stream underneath. An echo stream writes in `%read-to`, when a
  character is read, and `end` says how far it has written. A function
  that reads goes through `%more`, `%read-to` and `%in-reach`, and asks
  no stream for its kind. A new kind of stream gets a row among the
  classes of lisp/clos.lisp.
- The comparisons of characters, CHARACTER, CHAR-INT, CHAR-NAME and
  NAME-CHAR are in C (builtin.c): `compare_characters` is one loop for
  the twelve. CHAR-NAME and NAME-CHAR go by `lisp_character_names`
  (read.c), the reader's and the printer's table. A new name goes
  there, once. The 94 graphic characters of ASCII have the names of
  Unicode since 0.0.268 (`lisp_graphic_names`, issue #642). The ANSI
  suite makes names of tests from CHAR-NAME, and they must be the names
  that SBCL makes.
- FLOOR, CEILING, TRUNCATE and ROUND, the four with an F before them,
  MOD and REM are one function in builtin.c (`quotient_and_remainder`),
  which is told the way to round (`enum lisp_rounding`) and what to
  give. For floats, `lisp_float_whole` rounds the quotient, and what is
  left over is the number less the divisor times that, as in SBCL. Hold
  a change there against SBCL with forms that chance writes, and look
  at the sign of a zero.
- LDB and MASK-FIELD are places by a property of the name, `%deposits`,
  which names the function that puts the bits back (`%setf` and
  `%place`, lisp/boot.lisp). A byte specifier is a cons of the size and
  the position.
- GETF is a place by its name (`%getf-place-p`, with a branch in
  `%setf` and one in `%place`, lisp/boot.lisp; issue #494). `%putf`
  writes the value into the list when the list has the indicator, and
  gives a longer list when it has not. SETF writes the place inside
  with what `%putf` gives. Keep the order: the forms inside the place,
  the indicator, the default, the new value. SBCL refuses an FLET of
  GETF, so the self-test alone holds that such a GETF is no place.
  DEFINE-SETF-EXPANDER is not there (#513).
- SUBSEQ is a place by a writer that DEFSETF names (`%set-subseq`,
  lisp/boot.lisp; issue #550, 0.0.188). SETF hands the writer the
  place's arguments and then the new value, so its third argument is
  the end or the new sequence: it tells them apart by whether a fourth
  is there. REPLACE does the work. There is no function `(setf
  subseq)`, as SBCL has none.
- The keyword with an empty name is `:||` (kernel/lisp/read.c; issue
  #549, 0.0.187). `read_token` notes a bar after the last colon in the
  token's `named`, and `read_symbol` refuses a colon that neither a
  character nor a bar follows. A row of `refused` that tests the bars
  before a colon names a package that takes any name: `|KEYWORD|:`.
  With another package the row is refused for the package's sake, and
  passes whatever the reader does with the bars.
- The class of a name is the property `clara.clos::%class` of the
  symbol (lisp/clos.lisp, 0.0.189). No property of a symbol of
  COMMON-LISP has an indicator that is external in COMMON-LISP or in
  KEYWORD, or that COMMON-LISP-USER can reach: the ANSI suite reads the
  property list of every such symbol (its tests SYMBOL-<name>). A new
  property there gets an indicator that begins with % in COMMON-LISP,
  or a symbol of the file's own package.
- The six functions on the case of a string are Lisp (lisp/boot.lisp,
  `%recase`; issue #551, 0.0.190). The two functions in C are
  `%string-upcase` and `%string-downcase`, for a call that names no
  part. A text of the self-test that needs a function in C to fail
  inside a function of Lisp uses CHAR-UPCASE (`CALLS_NAMED` in
  kernel/lisp/lisp.c): STRING-UPCASE fails two functions further down
  now.
- A DEFCONSTANT of lisp/boot.lisp whose value is a list gives the list
  that the name has already when it has one (LAMBDA-LIST-KEYWORDS,
  issue #552): the file loads twice, and a second list of the same
  elements is another value, which DEFCONSTANT refuses.
- MAKUNBOUND is in C beside BOUNDP (kernel/lisp/builtin.c, issue #554).
  A form `(makunbound 'name)` at a prompt takes the DEFVAR and the
  DEFPARAMETER of that name out of /home/defined.lisp (`taken-back`,
  lisp/system.lisp), as `(fmakunbound 'name)` takes a DEFUN out.
- LOOP's clause for the symbols of a package (lisp/loop.lisp,
  `for-symbols`; issue #422) calls nothing that SBCL has not: the host
  tests run every entry of tools/language.txt through that file under
  SBCL. A text of `compilations` cannot test LOOP, which loads later.
- A text of `compilations` is compiled whole before any of it runs: a
  LET of a variable that a DEFVAR of the same text makes special binds
  a lexical variable. Put such a LET inside an EVAL.
- A text of `compilations` runs before the compiler is compiled: what
  it compiles, the evaluator compiles. A function of 4,095 parameters
  took half a minute there on an emulated machine, in every first boot
  (0.0.194, where CI stopped the first x86_64 boot at its 180 s). Keep
  what such a text compiles small, and put the large case into
  tools/language.txt, which is typed at a world that is compiled. Time
  the first x86_64 boot against main's after new texts
  (`tools/boottest.sh x86_64`, two minutes).
- The self-test holds an answer of up to 511 characters: a text whose
  answer is longer fails at every boot. And its texts are read in
  CLARA.SELF-TEST, a package of the system's: what treats the system's
  names another way, as TRACE and FMAKUNBOUND do, is tested there with
  symbols of no package (`make-symbol`).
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
- SPECIAL-OPERATOR-P (lisp/boot.lisp, issue #500, 0.0.199) is true of
  the standard's 25 names alone. A new special form of eval.c that the
  standard calls a macro needs a MACRO-FUNCTION, or the function calls
  it a special operator.
- A hash table is a structure of three slots, which kernel/lisp/builtin.c
  asks for by that number (`HASH_SLOTS`). HASH-TABLE-SIZE is twice the
  places (issue #425, 0.0.196). A fourth slot needs the change in C.
- GCD, LCM and the functions on an integer's bits are Lisp in
  lisp/boot.lisp ("Numbers"), on LOGAND, LOGIOR, LOGXOR, LOGNOT, ASH,
  REM and two primitives, `%GCD` of two integers and INTEGER-LENGTH
  (kernel/lisp/integer.c). `%integer` refuses an argument that is no
  integer in the name of the function that got it. No answer is too
  large for an integer: one that no fixnum holds is a bignum.
- Integers of any length (no issue; Julio asked for bignums on
  2026-12-13; DESIGN.md has what I decided, "Integers of any length").
  - An integer is a fixnum when 62 bits and a sign hold it, and
    otherwise a bignum, an object of the type `LISP_BIGNUM`: never both.
    Everything in kernel/lisp/integer.c gives its answer in that one
    form (`made`), and EQL, EQUAL, EQUALP, the hash tables and CASE rely
    on it. Two bignums that are the same number are two objects: EQL
    says they are the same (`lisp_eql`), EQ does not. Code that asks
    `==` of two integers is right for fixnums only.
  - `lisp_is_integer` takes both kinds and `lisp_is_fixnum` one.
    `lisp_fixnum_value` is for a word that was seen to be a fixnum. In
    builtin.c `INTEGER(x)` takes fixnums only and refuses the rest
    (`no_fixnum`): it is for a count, an index, a code, where no object
    is that large. `ANY_INTEGER(x)` takes every integer, and is what a
    function of numbers wants.
  - A function of integer.c takes integers of either kind and returns
    NIL after failing, with the error under way: DIVISION-BY-ZERO, or
    the STORAGE-CONDITION of an integer that the heap has no room for
    (`room_for`). `lisp_integer_divide` says 0 instead. Check every
    result before the next step, as `sum_of` in builtin.c does.
  - A result is made as long as it can come out and cut with
    `lisp_shorten`. Nothing in integer.c reaches a safe point, so it
    holds on to nothing. Keep a safe point out of that file unless
    every pointer in it is made safe first.
  - The other threads run during a long sum, from 0.0.291 (issue
    #533). A long loop comes to `lisp_break_point` (eval.c) one time
    for each row. There, a thread that waits for the runtime gets it
    if a tick went by (`lisp_thread_turn`, thread.c). The collector
    does not run while a sum is away (`lisp_heap_hold`, heap.c),
    because the sum has objects in variables of C.
  - A sum must not read data that a different thread can change. If
    all threads share one variable, keep its value across the turn.
    `lisp_break_point` does this for `g_division`.
  - A thread waits for the sum only after it made two times the bytes
    for a collection (`lisp_heap_safe_point`). A function that asks
    for a collection during the sum gets it after the sum, and
    continues. Examples are `(cl::%collect)`, the listener before a
    prompt, and the exit of a STORAGE-CONDITION.
  - My first version stopped each thread after such a request. The
    listener at the serial port asks before each prompt. Then the
    thread of the windows waited, and Ctrl-C in a window did not stop
    a sum. The tests with threads of the session did not find this.
    The entry that types `(sum)` in a window found it. To test the
    threads during a sum, type the sum in a window: the threads of a
    real machine are there.
  - The loops of integer.c that go through one integer for every piece
    of another, in `lisp_integer_multiply`, `divide_sizes`,
    `lisp_integer_read` and `digits_of`, ask `given_up()` once
    a row. When it says yes they return as after any failure: Ctrl-C at
    the console, or a stop, has the thread on its way out
    (`lisp_break_point`, eval.c, which is no safe point). A new loop of
    that kind asks too. A thread that is on its way out gets a yes at
    once, because the printer goes through an object twice.
    `digits_of` asks before it makes room as well. Nothing is
    collected inside a primitive, and the printer goes on to the next
    integer of a list after one gave up: a list of a hundred long
    integers left hundreds of megabytes, and x86_64 could not save its
    world after it. A function that makes megabytes before its loop
    asks first.
  - A function in C gives back an object that it made for itself
    (`lisp_give_back`, heap.c, issue #535). Do this when the object
    can be long and one primitive can call the function many times.
    `lisp_integer_put` and `lisp_integer_digits` give back the string
    of digits and the copy of the integer. Give back only an object
    that nothing else saw. No pointer to it can be on the value stack,
    in a different object, or in a variable that the function uses
    afterwards. Give the objects back in the opposite order of their
    creation. Then the free block that they came from is one block
    again.
    tools/session.txt types Ctrl-C into a sum of each kind. Each sets
    `*sum*` if it comes to an end, and it must not.
  - The instructions of kernel/lisp/vm.c and the code for the processor
    (lisp/native.lisp) add, subtract and compare fixnums themselves and
    call the primitive for anything else, an overflow included. The
    compiler folds no constants and rewrites no EQL into EQ, so it knows
    nothing of the two kinds. `word-of` in lisp/native.lisp takes
    integers of up to 60 bits.
  - The reader takes an integer of any number of digits from the text
    itself (`read_long_number` in read.c). A ratio that long is read
    there too, and each part of a complex number is read as any other
    number. A token keeps 255 characters in the reader
    (`LISP_TOKEN_MAX`) and continues in the heap since 0.0.284
    (`longer`, issue #520): a name and a float can have any length. A
    float keeps 768 digits and a mark for a digit after them that is
    not zero (kernel/lisp/float.c).
  - The printer asks `lisp_integer_digits` for the digits and writes the
    sign itself. FORMAT's `~D`, `~B`, `~O`, `~X` and `~R` go through
    the printer, so they take any integer.
  - An image (kernel/lisp/image.c) knows the type: a new type of object
    is a new `FORMAT` there.
  - Where the tests are: kernel/lisp/lisp.c has `integer_selftest`,
    which makes 470 pairs of integers by a fixed chance and holds every
    sum on them against the others by rules (`integer_rules`), at every
    boot, in the ANSI program and under the sanitizers; rows of `forms`
    and `refused` for the reader; rows of `evaluations` at the ends of
    the fixnums, and six of `compilations`. tools/language.txt types 56
    forms at a kernel, with answers that are SBCL's. A new function of
    integer.c gets a rule in `integer_rules`: I planted 55 mistakes in
    integer.c and the rules noticed the 53 that change an answer.
- Ratios (issue #282; DESIGN.md has what I decided, "Ratios").
  - A ratio is an object of the type `LISP_RATIO` that holds two
    integers: no divisor in common, the lower one 2 or more, the sign on
    the upper one. What comes out with 1 below is the integer, so no
    rational has two forms, and EQL, EQUAL, the hash tables and CASE
    rely on that. `lisp_rational(top, bottom)` makes a rational of any
    two integers, the lower one not zero. Nothing else outside
    kernel/lisp/rational.c makes a ratio.
  - `lisp_is_rational` takes integers and ratios, `lisp_is_integer`
    integers alone. Code that takes whatever is no float for an integer
    is wrong since 0.0.159. The reader's `lisp_number_syntax` says
    which of `enum lisp_number` a token is: no number, an integer, a
    ratio or a float.
  - A function of rational.c takes rationals of either kind and returns
    NIL after failing, with the error under way.
    `lisp_rational_compare` says 0 then, and
    `lisp_rational_divide_whole` and `lisp_ratio_float` say 0. Check
    every result before the next step.
  - Nothing in rational.c reaches a safe point. A greatest common
    divisor makes an integer at every step, so a sum of long ratios
    leaves tens of kilobytes behind. A loop in C over many of them has
    to collect where it holds on to nothing, as `rational_selftest`
    does: without that the self-test grew the heap to 15 MiB, and the
    first session's saved world no longer fit its disk.
  - A ratio and a float: `float_bits` makes the nearest float, and
    `order` compares the two as the rationals that they are. EQUALP and
    its hash go by `lisp_ratio_double`, which says whether a ratio is a
    double float exactly and makes nothing in the heap.
  - LOG and RATIONALIZE follow SBCL's steps, so that the answers are
    SBCL's: LOG in src/code/irrat.lisp and RATIONALIZE in
    src/code/target-float.lisp of SBCL 2.6.10. The source is on the Mac
    under /opt/homebrew/Cellar/sbcl. Read it before changing either: I
    followed an older LOG from memory first, and it differed in the last
    digit of a double float. float.c has `LISP_FLOAT_LOG1P` for LOG.
  - The reader makes a ratio of a token in `read_ratio`, and of a longer
    one in `read_long_number`. A sign under the line, a second slash
    and a point make a symbol, as in SBCL, and the printer writes such a
    name between bars. `print_rational` writes both kinds of rational.
  - In lisp/clos.lisp RATIO is a row of the classes, `class-set` knows
    the ratios as a set of their own, and `bound` takes a ratio for the
    end of a range of RATIONAL, REAL or FLOAT. `rational` is not among
    the names that the file exports: the kernel has the function, and
    the host tests refuse a name that is exported twice.
  - An image (kernel/lisp/image.c) knows the type: `FORMAT` is 13.
  - Where the tests are: kernel/lisp/lisp.c has `rational_selftest`,
    405 pairs held against `rational_rules`, at every boot, in the ANSI
    program and under the sanitizers; rows of `forms` and `refused`;
    three rows of `evaluations` and six of `compilations`.
    tools/language.txt types 215 forms at a kernel. The ANSI program
    runs the reader's rows and the two self-tests in C, and not
    `evaluations` or `compilations`: `make sanitize` and a boot run
    those. `chance_integer` takes `INTEGER_PIECES` pieces at the most:
    one more wrote past its buffer, and only the stack protector of the
    host program said so.
  - Planted mistakes: 68, one at a time, with a scratch tool. The
    self-tests at the start stop 40, `evaluations` and `compilations`
    25, and three change no answer. The first round let four through,
    which says where the rows were thin: EQUALP of a ratio and a float
    that are not the same number, and LOG of a ratio close to 1. A row
    that asks for a LOG or a power asks in double floats too: a single
    float hides a lost digit.
- Complex numbers (issue #437; DESIGN.md has what I decided, "Complex
  numbers").
  - A complex number is an object of the type `LISP_COMPLEX` that holds
    two real numbers of a kind: two rationals, two single floats or two
    double floats. `lisp_complex(real, imaginary)` in builtin.c makes one
    of any two real numbers, by COMPLEX's rule, and gives the rational
    itself for two rationals with nothing imaginary. Nothing else makes
    one, so no complex number is a rational, and EQL, EQUAL, the hash
    tables and CASE rely on that. It returns NIL when a part is NIL, so
    the steps before it need no check of their own.
  - `lisp_is_real` takes integers, ratios and floats, and `is_number` in
    builtin.c those and complex numbers. `NUMBER(x)` lets a complex
    number in and `REAL(x)` does not: a function that puts numbers in an
    order, or takes one apart, wants `REAL`. A function that used
    `NUMBER` and then took its argument for a float or a rational is
    wrong since 0.0.160.
  - `sum_of` sends a sum with a complex number in it to `complex_sum`,
    whose steps are SBCL's (TWO-ARG-+, -, * and / in src/code/numbers.lisp
    of SBCL 2.6.10). `sum_after` is `sum_of` for numbers that a step
    before may have failed to make. Do not use it, or
    `float_function_after`, on an argument that Lisp handed in: NIL would
    pass without an error.
  - SQRT, LOG, EXP, ABS, PHASE and a power follow SBCL's steps in
    src/code/irrat.lisp (COMPLEX-SQRT, COMPLEX-LOG, CSSQS, REAL-EXPT, and
    the cases of EXPT, which are in lisp/boot.lisp as `%complex-power`).
    Read the source before changing one: which case a pair of numbers
    takes decides the last digit of a float.
  - float.c has the arc tangent of two numbers
    (`lisp_float_arctangent`) and the root of a sum of two squares
    (`lisp_float_hypotenuse`), each to the nearest double float. ATAN is
    a function since 0.0.182 (issue #415), and calls the first.
  - The reader makes a complex number of `#C` and a list of two real
    numbers (`read_sharp` in read.c), and the printer writes each part
    through `print_object`.
  - In lisp/clos.lisp COMPLEX is a row of the classes. A set of types
    has an eighth part for the complex numbers, three bits: 1 for
    rational parts, 2 for single floats, 4 for double ones.
    `complex-kinds` makes those bits of the type of the parts, and the
    form `(complex bits)` is the type. `complex` is not among the names
    that the file exports: the kernel has the function.
  - An image (kernel/lisp/image.c) knows the type: `FORMAT` is 14.
  - The tests: 20 rows of `evaluations` in lisp.c, 12 rows of the
    reader's and seven that it refuses, 20 entries of
    tools/language.txt and ten checks in lisp/host/tests.lisp.
    - A row's answer is under 511 characters (`struct text`, lisp.c).
    - A row of `evaluations` runs before lisp/clos.lisp is loaded,
      where the name of a type that C made prints with its package:
      ask for `(symbol-name (type-error-expected-type c))`.
    - tools/language.txt asks for no double float of ABS, EXP, LOG,
      EXPT, CIS or PHASE: SBCL has the C library's answer there, and
      the last digit can differ. It does not ask for `(imagpart
      -0.0)`, which SBCL 2.6.0 and 2.6.10 answer differently.
    - An entry's answer is one line. A newline in a printed string
      breaks the tool's count of answers.
  - Planting: 76 mistakes, one at a time. The self-test stopped 50 and
    tools/language.txt 12, all of lisp/clos.lisp's among them, since
    the rows of `evaluations` run before that file is loaded. 14
    passed at first, which says where the rows were thin: EQUALP of
    two complex numbers and its table, the sign of a zero, a single
    float beside a double one, and double floats near 1d300 and
    1d-200, whose squares are too large or too small. Five rows ask
    for those now. Three change no answer.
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
- A new special form is a function `sf_name(args, env)` in eval.c and a
  row in `specials`: how many subforms it takes, and whether it passes on
  the values of a form inside it. A new function in C is a `PRIMITIVE` in
  builtin.c and a row in `lisp_primitives`: its name, external in
  COMMON-LISP unless it begins with %, and how many arguments it takes.
  `lisp_wants("a list", "LIST", x)` is the TYPE-ERROR for an argument of
  the wrong kind: the words for a person, then the type for a program.
  Name the type exactly: everything the function refuses there is
  outside it, and everything it takes is inside. Pass NULL where Common
  Lisp has no name for what you want (a lock, a list of strings): the
  condition then names NIL, the type that nothing is of.
  `lisp_wants_type` takes a type that you worked out with `lisp_type`,
  and `lisp_wants_end(list, end)` refuses a list that ends with
  something other than NIL. A function that calls a function it was given is written in
  Lisp, in boot.lisp, so that C never holds a list across the call. A
  name that begins with `CLARA:` or `CLARA.UNSAFE:` is in that package;
  the functions of thread.c and unsafe.c are declared in lisp.h with
  `LISP_PRIMITIVE` and have their rows in the same table. Whatever goes
  into CLARA or CLARA.UNSAFE needs its stand-in in lisp/host/clara.lisp
  in the same change, and a name in COMMON-LISP has to be Common Lisp's:
  the host tests read the tables and fail otherwise.
- Nothing in C writes to the console for Lisp. The printer makes a
  string (`PRIN1-TO-STRING`, `%FORMAT`), and the function that writes,
  which is Lisp, in boot.lisp, hands it to a stream. `kprintf` is for the
  boot report and for a panic: once the console in Lisp has the screen,
  what the substrate prints goes to the serial port only.
- A Lisp form that is not what it should be must not take the kernel
  down. In eval.c `car` and `cdr` give NIL for anything but a cons; use
  them, or look with `lisp_is_cons` first, wherever a form's shape is not
  yet known.
- `lisp_selftest` (kernel/lisp/lisp.c) runs at every boot: new syntax gets
  a line in `forms`, with the text and its print, and whatever has to be
  refused gets one in `refused`. It reads in a package of its own, so
  that its symbols do not stay in COMMON-LISP-USER. `eval_selftest` runs
  after boot.lisp is loaded: anything new in the evaluator, in builtin.c
  or in boot.lisp gets a line in `evaluations`, a text and what
  evaluating it gives, the values with a space between them or `error: `
  and the text of the error. Every wrong answer is printed before the
  panic. `collector_selftest` runs before boot.lisp is loaded, and a text
  that has to do with what the evaluator holds calls `(cl::%collect)`
  in the middle. A text whose answer depends on the machine, its ports
  or its screen, goes into `either`, with both answers. The texts are
  evaluated again with a collection at every safe point, and every call
  of a function in Lisp is one, so a text that goes round a thousand
  times costs seconds where the machine is emulated. After the texts the
  evaluator has to collect without being asked, which it does when as
  much has been made as was in use: `eval_selftest` makes lists by the
  thousand until it has, and no fixed number of them, since what is in
  use grows with boot.lisp and with the texts (5000 lists were enough
  until 0.0.79, and were not once boot.lisp was a tenth longer).
  Threads in a text
  have to be made to overlap, with `clara:thread-yield` or an event:
  left alone, each finishes within its first turn. After a change to
  eval.c, look at how deep a function can call itself, in the boot
  report: when the compiler stops inlining a function on that path, a
  third of the depth is gone. After a change to the runtime, break it on
  purpose and see that the boot notices, and after a change to a file in
  lisp/ that the host tests do; ROADMAP.md lists what was tried, under the
  slow test mode. Doing that for the evaluator found a text that could
  not fail. When a source is patched for such a check, delete the object
  that was built from it before `make`, and the kernel image with it:
  make goes by the second, and a patch written in the second of the last
  build is not built, or built and not linked, so the check passes on
  the kernel that was there before.
- kernel/lisp/self-test.lisp is a file with a mistake in it, which the
  build puts on the boot volume beside lisp/boot.lisp and the evaluator's
  self-test loads. A text that needs a file to load finds one there.
- tools/session.txt is what `make test` types at each kernel over the
  serial port once the listener reads from it, and what the kernel has to
  answer, to the byte. The lines that begin with `> `, or with two spaces
  for a form that goes on, are typed; the others have to come back.
  Change it when what the kernel prints there changes. A line that is
  `^C` and nothing else is Ctrl-C, for the form in the line before it,
  which has to be one that never ends and that the session types once:
  the boot test waits for the kernel to echo that line before it types
  the Ctrl-C and the rest. A line `^A text` is the text and Enter typed
  on the serial port like the lines after a prompt, for a form that reads
  a line, the answer to a question (issue #234): it stands before the
  line on which the kernel asked, which ends with the echo of the answer,
  and `^A` alone is Enter and nothing else. A line `^M command` is a command for QEMU's
  monitor, sent at the same moment, and a line `^T text` is that text and
  Enter typed on the keyboard then, with no echo waited for (`sendkey ctrl-c`, `mouse_move 30
  20`), and after a line `^K` the next line is typed on the keyboard, by
  `sendkey`, once the kernel has printed the line before the `^K`, which
  therefore has to be one that comes nowhere else. A line for the
  keyboard is short, 64 events at most, a key being four and eight with
  Shift, and a session does not end with a `^M`. What a step sends so
  goes at once, whatever the machine has made of the line before. So a
  Ctrl-C for a form that was typed in a window goes in a step of its
  own, after a step in which that form has said that it runs: `(busy)`
  of tools/session.txt signals the event that its step waits for and
  loops then. A Ctrl-C that reaches a window after the Enter of a line
  and before its form gives the line up without a word, where a form
  that is stopped leaves "error: interrupted from the keyboard", and
  the rows after it are one higher than the later steps look for. The
  boot `<arch>-resumed` answered `(T T T NIL NEVER)` so in two
  sanitizer jobs on 2026-12-06, when `(loop)` and its Ctrl-C went in
  one step and a change had moved a collection to that Enter (issue
  #444). Where a collection falls is an accident of the build, so a
  step does not count on what a machine gets done in the 10 ms
  between two keys. What a machine answered is in
  build/session-<name>.txt, and `SESSION=file tools/boottest.sh <arch>`
  types another session. A boot that panics or faults fails at once,
  without waiting for the timeout. tools/resumed.txt is the session for
  a world that came back: what the first session defined has to be
  there, and what it left in the way, a lock that was held, a thread that
  waited, a package that uses no other, has to be out of it. Whatever a
  session of the first boot adds to the world can be asked for there.
- A form of tools/session.txt makes nothing large. An object in the heap
  does not move, so what stays and was made above a large object keeps
  the heap that long, and the world is saved that large. With integers
  of 67 million bits in the session, `(clara:save-image)` at its end
  wanted 71 MiB in one piece, and x86_64 had none. The long sums there
  are of four million bits, half a megabyte each.
  `(clara.unsafe:heap-image)` says how long the heap is: ask it before
  and after a new entry that makes something large.
- The listener collects between two forms when the forms made a
  quarter of the bytes in use (`(cl::%collect-between)`,
  lisp/listener.lisp, issue #538). The debugger does the same. A new
  top level that holds nothing of the form before calls it also.
- tools/memory.txt is the session for a full heap. The boot
  x86_64-memory types it on a machine of 128 MiB (`MEM=128M`), in the
  world that the first x86_64 session saved. There a form fills the
  heap in seconds, also on an emulated processor.
  Try a new session in the world that its boot of `make test` starts
  from, with the `DISK=` of that boot. I tried this session on a new
  disk only. The package at the prompt of a new disk is
  COMMON-LISP-USER, and the saved world has a different package. The
  first `make test` failed at each entry. A session for a saved world
  starts with `(cl:in-package "COMMON-LISP-USER")`.
  Its first entry measures the heap (`*short*`), and each check
  permits 4 MiB more. An entry that keeps a large object says so, as
  `*half*` does at the end. An entry that fills the heap goes there
  and not into tools/session.txt.
- Until 0.0.289 the session collected after its long sums, with
  `(plusp (cl::%collect))`. The sums leave the heap 7 MiB longer, and
  the collector runs only after the program made as many bytes again
  as are in use. Without that entry, the definitions of the
  subsequent entries lay behind those 7 MiB, and the first boot saved
  its world 1.7 MiB longer. The x86_64 boots share
  one disk of 34 MiB, and the upgrade boot of `make test
  SANITIZE=undefined` then had no room for its second system: "the
  volume is full: 2412 clusters are wanted, and 2408 are free", in the
  first run of #537's checks. `(room)` before such an entry and at the
  end of the session says how long the heap is.
- Run `make test-x86_64 SANITIZE=undefined` before a pull request that
  makes the kernels or the world larger. `make test` boots no kernel
  that checks itself, and a system with those kernels takes 0.8 MiB
  more of a disk. The upgrade boot ran out of the x86_64 disk first,
  and starts from the 300 MiB disk since issue #539. At 0.0.186 the
  first x86_64 session leaves 8.9 MiB of its 34 MiB free with those
  kernels. The first AArch64 sessions were next: 3.3 and 3.2 MiB of
  their 30 MiB stayed free, and 2.8 MiB at 0.0.229. They have disks of
  48 MiB from 0.0.240 (issue #570, `MKDISK="... --size 48"` in the
  Makefile). 20.1 and 20.6 MiB are free after the session, and 19.2 and
  19.8 MiB with those kernels. `build/fsck-<name>.log` keeps the line of
  the disk checker for each boot.
- The boot `aarch64-network` has a disk of 48 MiB (`MKDISK="--size
  48"`, Makefile) since 0.0.183. It saves its world before it takes the
  other system, and how long that world is depends on where a
  collection falls: four runs left 7,110, 6,738, 6,016 and 1,252
  clusters free on 34 MiB at the step where the system on trial writes
  each kernel beside the one that it replaces, which wants 2,101. The
  last of them was `make test` with 0.0.183, and it said "the volume is
  full" there. A boot that fails so after a change that made the world
  no longer has met that accident: `(room)` before every form of the
  session shows where the heap stays long.
- Run `make test-aarch64-gic2 SANITIZE=undefined` before such a pull
  request as well. Its first boot saves the world on the FAT12 volume,
  and the first boot of `test-aarch64` on the FAT16 one (`KINDS`,
  tools/mkdisk.py). Both had 24 MiB until the pretty printer's world
  (0.0.180, 13.8 MiB) found 13.6 MiB of room on the FAT12 volume beside
  the kernels that check themselves; `make test` still had 0.7 MiB
  left there, and `make sanitize` boots no kernel. They had 30 MiB after
  that, and have 48 MiB from 0.0.240 (issue #570). `tools/mkdisk.py
  --size` accepts the kinds 12 and 16 too, and makes the clusters of
  such a volume two times as large until the kind can count them. Thus
  the FAT12 volume of 48 MiB has clusters of 16 KiB. The disks without
  `--size` did not change. A stick of the tests is
  a volume of the kind 16, so
  tools/usb.txt, tools/volumes.txt, the Makefile's `EXPECT` and the
  manual's sample name its size: 63488 sectors, 31 MiB, and 29 MiB of
  volume. A FAT12 volume has fewer than 4,085 clusters, which is 31.9
  MiB with clusters of 8 KiB: after that its clusters have to be twice
  as large.
- The session's print of a long integer prints it a hundred times, and
  that is its point. The break point keeps a thread on its way out from
  starting the next sum (`lisp_break_point`, kernel/lisp/eval.c), and
  only the clock shows it: without that part the printer's second pass
  runs to its end, and the boot runs out of its time. With a list of two
  it took 37 s more and the boot passed. Do not shorten the list.
- Whatever a session leaves to be done gets an issue before the session
  ends (Julio, 2026-11-22, of the calls at the end of M20's summary: "Make
  them into GitHub issues"): a shortcut, a provisional decision, a limit,
  a call that Julio may want changed, something that it found wrong and
  did not put right. Saying it in the summary at the end, or in the pull
  request, is not enough; the next session starts from the issues. One
  issue for each thing that can be closed by itself, written like the
  ones that are there (#65 to #75 were the first): a title of the kind
  `CLOS - CHANGE-CLASS`, one of his labels (`feature`, `bug`, `chore`),
  Julio as the assignee, and a few lines that say what happens now, what
  SBCL answers where it is a matter of the language, why it was left,
  where the change goes, and which documents describe it as it is. What
  a kernel answers is typed at one and not written from memory: a session
  with the answers in it passes only when the kernel says exactly that
  (`NAME=probe SESSION=file tools/boottest.sh aarch64`, five seconds).
  Look whether the issue is there already (`gh issue list --search`), and
  file it with `gh issue create --body-file`. A record is no work and no
  issue: what was measured, and what was checked by hand, goes into
  ROADMAP.md under its milestone as before. What ROADMAP.md holds as
  still to be done from before that day stays there until it comes up, in
  a session or because Julio asks for it: it becomes an issue then, its
  entry says the number, and the pull request that closes an issue takes
  out what ROADMAP.md says of it. Before starting an issue, read the
  group of the milestone that it belongs to there.
- The website, https://claraos.org, is site/index.html, with the user
  manual and site/milestones.html beside it, filled in by
  site/build.py from ROADMAP.md, kernel/kernel.h (the version)
  and the console font (`make site`, then open build/site/index.html), and
  published by .github/workflows/site.yml on every push to main that touches
  them, the system, or packages/: the same workflow builds the system of
  that commit and publishes it beside the pages, as the release at
  `https://claraos.org/releases/` (above), and the packages at
  `https://claraos.org/packages/`. GitHub lists what the workflow
  uploaded some time after it has taken it, so the deployment waits ten
  seconds and is tried up to three times, and the artifact is named after
  the attempt of its run, which is what lets a run that failed be run
  again (issues #102 and #185). Look at that run after every merge that
  starts it, beside CI's: when it failed, the site and the release are
  still those of the merge before, and `gh run rerun <id> --failed` runs
  it again. The front page counts the milestone
  entries of ROADMAP.md, and site/milestones.html (Julio's issues #91 and
  #92: the list was too long for the front page, and no version after
  the milestones showed anywhere) lists them and, under the day of each,
  the entries under "Infrastructure, done": so keep the form of both. An
  entry of the second list begins `- **Title** (2026-11-22, version
  0.0.49).`, or, when it left the system as it was, `- **Title**
  (2026-11-22, issue #39; the system is as it was, and so is its
  version).`, and the page shows the issue where the version would be.
  `make site` stops at an entry that begins another way, and holds the
  versions: the kernel's has to be in an entry, none in two, no entry
  ahead of the kernel, no number missing between two that are recorded.
  So a bump without its entry stops CI, and nothing is added to that page
  by hand. A row of the lists is a dot, the milestone's code where there
  is one, what the piece is called and its version, and what a row is
  called may go on to a second line, below itself: look at the page as
  narrow as a phone after a change to its style (Chrome's window is never
  narrower than 500 pixels, so a narrow page is looked at in a frame of a
  wider one). A link from one page of the site to another has to name a
  page that is built, or `make site` stops as it does for an id.
- The user manual is site/manual.html, the second page of the website
  (Julio, 2026-11-17: it "should have everything a user needs to operate
  ClaraOS, from installation to command line operations", and "should be
  updated constantly as features are introduced"). So a change that gives
  a user something to type, or something else to see, changes the manual
  in the same pull request: a new function or macro, a new message, a new
  key, another way to start the machine, a limit that went or came. Two
  things see to part of that. `make site` stops when the kernel defines a
  name that is in none of the manual's lists (the elements of the class
  "names", at its end), or when a list has a name that nothing defines:
  put a new name where its subject is, and say what it is for in the
  chapter that it belongs to, since the list alone only names it. The
  same goes for what the package of a file in lisp/ exports, which has a
  list with `data-package` for each package. `make site` also stops when
  a link of a page into itself names an id that is not there, or an id is
  there twice: a browser goes to the first of two, which is how the two
  links to the list of the system's files came to lead into the
  compiler's chapter. And
  what the manual shows of the prompt, every `<pre class="session">`, is
  typed at a kernel by `make test`, with the ones of the class
  "session again" typed after the machine was started again from the world
  that the first ones saved: an answer that the kernel no longer gives
  fails the boot named manual. Such a transcript is in the order of the
  page, one world from top to bottom, so what an example defines is
  there for every example after it, and a new example takes names that
  no other example has (`*heard*` and `area` were names of later
  examples, 0.0.229); `&lt;`, `&gt;` and `&amp;` are
  written as in any HTML; a form that goes on has two spaces before its
  next line, and goes on there when its line would be longer than 84
  characters, which is what a box shows of a line on the page; a line
  that is `<kbd>Ctrl-C</kbd>` and nothing else is the
  key, after a form that is typed once in the whole manual; what a line
  of the machine's ends with in `<kbd class="answer">` is typed in answer
  to it, where a form reads a line (site/build.py makes the boot test's
  `^A` of it), so a question that the manual shows is asked; and what a
  machine answers differently from another, its devices, its memory, a
  time, belongs in a `<pre>` without the class, which nothing types. To
  try it: `python3 -I site/build.py --sessions build`, then
  `NAME=manual SESSION=build/manual-first.txt tools/boottest.sh aarch64`
  and
  `NAME=manual-again DISK=build/boot-manual.img SESSION=build/manual-again.txt tools/boottest.sh aarch64`.
  The prose is nobody's to check but the writer's: read the chapter that
  a change touches, and look at the page as it is built
  (build/site/manual.html), not only at its source. A table there has
  two columns, what is explained and the explanation, and in a window
  narrower than 40rem a row is two lines, the second cell under the
  first, and code that is longer than a line breaks where it has to
  (issue #97): a third column has no place in that. Nothing of the page
  reaches past a window of 320 pixels but a transcript, which scrolls in
  its box. After a change to a table, to a list of names or to the style
  sheet, ask a browser how wide the page is in such a window
  (`document.documentElement.scrollWidth`, in a frame of a wider page,
  as for the milestones' page above): the widest thing was a name in a
  list, not a table, by the time the tables were mended.
- What GitHub asks of a community (Julio's issue #94) is six files, and
  each says of the project what is so, which makes it a thing to keep
  true: a change that makes a sentence of one untrue changes the sentence
  in the same pull request. CODE_OF_CONDUCT.md is the Contributor
  Covenant 2.0 as GitHub offers it, with the way to report filled in
  (GitHub's "Report content", since no address is published): leave its
  words alone. SECURITY.md says that the newest version alone is looked
  after (Julio: "fix forward"), that a vulnerability is reported with
  GitHub's form, and what counts as one: when the system comes to take
  something new from outside the machine, it goes into that list.
  ACCESSIBILITY.md has two lists, what works and what does not yet, the
  second with an issue for each line: a key, a setting or a way to reach
  a window that comes or goes changes them, and a line goes out with the
  pull request that closes its issue. CONTRIBUTING.md is this file in a
  page, for a person: what a pull request has to pass is said there too.
  The templates, .github/ISSUE_TEMPLATE/bug.md and feature.md and
  .github/pull_request_template.md, are for the website's forms:
  `gh issue create --body-file` and `gh pr create --body-file` pass them
  by, and an issue of a session's is written as before.
- CI (.github/workflows/ci.yml) runs `make`, `make test` and `make site` on
  Ubuntu for every pull request and every push to main, `make test` in
  parts, each in a job of its own and all of them at once (issue #373):
  `host` has what needs no machine, `make host-test`, `make release-test`
  and `make site`, and five jobs have the boots, `x86_64`, `aarch64`,
  `aarch64-gic2`, `aarch64-stress` and `aarch64-stress-code`, each with the part of that name
  (`make test-x86_64` and so on, above). Every job builds for itself, on a
  runner of its own. `build-and-boot`, the check that the ruleset asks
  for, is one more job, the last: it waits for the others, and fails
  unless every one of them succeeded. It has `if: always()` because a job
  that is passed over when one that it needs has failed counts as a check
  that passed. A part that fails leaves the others to run to their ends,
  and `gh run rerun <id> --failed` starts that part alone again, and
  `build-and-boot` after it. Ubuntu's clang and
  QEMU are older than Homebrew's, and the runners have no hardware
  acceleration, so both machines are emulated there: the code has to build
  without warnings under both compilers, and a boot check must not depend
  on how fast the machine is. The time that a boot is given is the one
  thing that does: one run in three is on a runner that takes a quarter
  to a third longer than the others, where the first x86_64 boot, which
  makes the world of the files and is typed all of tools/session.txt,
  takes a minute and a half. So the first boot of each machine was given three
  (`TIMEOUT=180` in the Makefile's lines, issue #213). It has five minutes
  from 0.0.243 (`TIMEOUT=300`, issue #626). With 0.0.240 the first x86_64
  boot was 173 s and 175 s on slow runners, and the first AArch64 boot
  was 138 s. The manual's
  first boot has three minutes too (issue #563, Julio's ask of
  2026-12-17). Its session grows with the manual: at 0.0.186 CI took 73
  to 82 s of the 90 for it, and a runner one tenth slower stopped the
  `aarch64` job in four runs of nine. A boot that ends
  with `no 'clara: nothing more to do' after 90s of 90s` was late and not
  wrong when its log has that line all the same, and when the second of
  the two places of its processor, which are asked for a second apart,
  is where the kernel halts (`HLT=1` in monitor-<name>.log of the run's
  artifact): then its line in the Makefile is given more time. Each job
  has forty-five minutes (`timeout-minutes`, issue #93: what the one job
  had that ran everything until issue #373, thirty until 2026-11-30,
  which a slow runner came to need more than): the times that the boots
  of a part are given add up to forty minutes at most. That is each half
  of the GC stress boot with the first session before it. The twelve
  boots of AArch64 add up to thirty-seven minutes.
  The host tests end themselves after three minutes (the watchdog at the
  top of lisp/host/tests.lisp; two until 0.0.88, issue #122): they take a
  minute and a half on the Mac, a hundred seconds on a quick runner and
  two minutes on a slow one, where they have grown by a second or two a
  day. Time a new section of them before it is added (marks of
  `get-internal-real-time` at the sections say where the seconds go),
  and put what CI's log says into the pull request: from the line `sbcl
  --script lisp/host/tests.lisp` to the line with the count. A
  limit of CI's is Julio's to change, the minutes of a job, the times of
  the boots and the host tests' three minutes alike: when one stops a
  run and
  nothing is wrong with the change, start the job again (`gh run rerun
  <id> --failed`), put the figures on the issue of that limit, and ask
  him with the ways that there are. The boot that collects at every
  safe point was the nearest to its limit: 887 of its 900 s on a slow
  runner on 2026-12-05, and the day after twice stopped there, with
  two forms of its session to go and with one, and once through in 889.
  It had 1,500 s after that (issue #359, `TIMEOUT=` in its line of the
  Makefile), and used 1,170 s on a slow runner with 0.0.199. It has
  2,100 s from issue #578, because its time increases with each language
  item in Lisp. With 0.0.240 it used 1,998 s on a slow runner. From
  0.0.243 it is two boots, each in a job of its own, and each half has
  2,100 s. A new language item makes the halves longer, and the limit
  stays. The kernel that checks itself had 1,500 s multiplied by
  three, 4,500 s, from issue #506 (Julio selected more time,
  2026-12-13). From 0.0.243 each half has 1,400 s multiplied by three,
  4,200 s. With the 900 s of the first session, that is 85 of the ninety
  minutes of its job. With 0.0.240 the one boot used 1,880 s, and 2,874 s
  on a slow runner. In the run of 2026-12-21 the half for compiled code
  used 2,289 s and the half for the evaluator used 786 s. Thus the half
  for compiled code is the nearest to its limit there. The numbers in the line of
  that boot, "boot.lisp once more in N, M texts once more in K", are
  collections and not milliseconds. Issue #578 has the time of each
  part. It had 900 three times over, and the boot took
  2,411 of those 2,700 s on a slow runner with 0.0.151. A `TIMEOUT`
  there times `PATIENCE` has to stay under the ninety minutes of the
  sanitizers' job (`timeout-minutes` in sanitizers.yml), with five
  minutes for the job's other steps, or a boot that stands still ends
  as `cancel`. What
  kind a runner was is in that
  boot's own log, in the line `the compiler compiled itself and
  boot.lisp in`: 1,830 to 3,110 ms on nine of fourteen runs, where the
  boot took 300 to 470 s, and 3,640 to 4,140 on five. The
  tools `make test` needs are listed at the top of the Makefile, and a
  job installs the ones that it needs in its first step, `host` without
  QEMU and the boots without SBCL; a new one goes into both in the same
  change, and into sanitizers.yml when a boot needs it. fsck.fat there
  is stricter than
  the Mac's fsck_msdos, so a change to tools/mkdisk.py or to how
  lisp/fat.lisp writes is tried in the container below before it is
  pushed. The serial logs and screenshots of
  a run are in its artifacts, one for each part of the boots,
  boot-reports-x86_64 and so on (`gh run download <id> -n
  boot-reports-aarch64`), and so are the packets of the boot that fetches
  (above), in the one of `aarch64`.
- A workflow installs what it needs with `sh tools/ci-install.sh
  <packages>`, after its checkout. The script tries `apt-get update` and
  `apt-get install` three times. When apt knows no package of a name, it
  says in an annotation that the runner came without Ubuntu's package
  sources (issue #487): run such a job again. A new install step calls
  the script too.
- The sanitizers (issue #60; .github/workflows/sanitizers.yml, on every
  pull request and every push to main, `ubsan` and `asan-ubsan`, none of
  their jobs a check that the ruleset asks for, issue #241: look
  at them all the same, `gh pr checks` lists them beside CI's). The first
  is `make test SANITIZE=undefined`, in five jobs at once, one for each
  part of the boots as in CI (`make test-x86_64 SANITIZE=undefined` and so
  on, issue #373; in one job they had come to take fifty minutes of its
  hour on a slow runner, issue #327): both kernels built with clang's
  checks for undefined behaviour and with the functions that a failed
  check calls (kernel/sanitize/undefined.c), and the boots of `make test`
  on them, without the tests under SBCL and without `make release`. A
  check that fails is a panic that names the line, `panic: undefined
  behaviour at kernel/main.c:25:54: 2147483647 + 1 is not a value of
  'int'`, and ends its boot. Such a kernel is another system, with other
  digits in its name and its objects in build/<arch>-undefined, so the two
  kinds are built in turn without `make clean`; the next plain `make`
  puts the kernel that is released back into build/esp, and `make
  screenshot` is for that one alone. Every boot has three times its time
  (`PATIENCE`). The second is `make sanitize`: the C that needs no
  machine, as a program on this computer, with the address sanitizer and
  the one for undefined behaviour, running its self-tests in some twenty
  seconds: the sums, the ciphers and the signatures, string.c, console.c
  and kernel/lisp/, on a machine that tools/host/machine.c makes up. Run
  both after a change to C. A function of the kernel's that kernel/lisp/
  comes to call has to be in tools/host/machine.c as well, or `make
  sanitize` does not link, and what `new_world` does before it loads
  native.lisp is done once more in tools/host/world.c, in the same
  order, and in tools/host/ansi.c, which leaves native.lisp out and
  goes on to clos.lisp and format.lisp as `new_world` does (the ANSI
  test suite, below): a change to one is a change to the others. A
  report is a mistake
  in the C and is put right there. No check is switched off, and no
  function is marked for a sanitizer to pass over, without Julio's word.
  A run of `make sanitize` that ends without a report and still not
  well, a text of the self-test with another answer, a program that
  stands still, is as much to go by: the threads there take their turns
  at other moments than a kernel's do, and what the program found first
  was no access to memory but a race of the evaluator's, one run in
  forty with ten of them at once (0.0.66, the text with AT-ONCE in
  kernel/lisp/lisp.c). When it fails once and passes the next time, that
  is not chance until it has been run many times at once: `for i in 1 2
  3 4 5 6 7 8 9 10; do (ASAN_OPTIONS=detect_leaks=0 build/host/clara
  lisp/boot.lisp lisp/compiler.lisp kernel/lisp/self-test.lisp >
  /tmp/host-$i.log 2>&1; echo "$i: $?") & done; wait`, a few rounds of
  it, half a minute each.
  What the address sanitizer sees: the variables of a function and of the
  program, with a border around each; a page frame that is free; the
  heap's addresses where no frame is mapped. What it does not: one object
  of the heap written into from the one before it, since nothing lies
  between them (the collector panics at what that leaves, when it comes
  by); and nothing of what the host does not run, the substrate proper,
  code for a processor, the image, a device's registers, which have the
  first way only (issues #237, #238). To see that either still
  notices, plant something in a copy of the tree, as for every check
  here: ROADMAP.md has the cases that were tried, under "Sanitizers". On
  Ubuntu `make sanitize` needs libclang-rt-dev, which `make test` does
  not: in the container below, `apt-get install -y --no-install-recommends
  libclang-rt-dev` first. A Mac has what it needs with Homebrew's llvm,
  and takes its pages of 16 KiB in its stride: the host's machine maps
  nothing, it copies a frame to the heap's address.
- The ANSI test suite (issue #381; .github/workflows/ansi.yml, on every
  pull request and every push to main, one job, `ansi`, not a check that
  the ruleset asks for, issue #401: look at it all the same, and read its
  summary). `make ansi` runs the suite that the implementations of Common
  Lisp hold themselves to, https://gitlab.common-lisp.net/ansi-test/ansi-test,
  against the Lisp that ClaraOS has, and says how many of its tests pass:
  3,055 of 21,953 with 0.0.93. The suite is not in the repository. The
  target fetches it into build/ansi/suite, at the commit that the
  Makefile names (`ANSI_COMMIT`), so the first run needs the network, and
  git; that line is moved by hand. SBCL reads and loads the suite and
  says where every form of every file begins and ends and which tests
  each chapter defines (tools/ansi/suite.lisp): that list is what ClaraOS
  is held to, whatever it comes to define itself. The Lisp is the world
  as a program on this computer, the one of `make sanitize` without the
  sanitizers and with tools/host/ansi.c in the place of world.c:
  boot.lisp, the compiler, both once more, compiled, clos.lisp,
  pprint.lisp, format.lisp and loop.lisp, a disk with the file system
  (below), and then the records of a file, each read and evaluated
  as a form at a prompt is. tools/ansi/run.py gives every chapter a
  process, as many at once as the computer has processors, and hands it
  tools/ansi/rt.lisp, the files that the suite loads before its first
  chapter, and the chapter's own, a form to a record. A chapter that
  wants what a different chapter left on the disk gets the form for it
  from `LEFT` there. `streams` gets the form that makes `scratch/`
  (issue #593). The program
  answers any such file, which is also the quickest way to ask the
  language something without a boot: `ANSI_RECORDS=<file> build/ansi/clara
  lisp/boot.lisp lisp/compiler.lisp lisp/clos.lisp lisp/pprint.lisp
  lisp/format.lisp lisp/loop.lisp tools/ansi/disk.lisp lisp/fat.lisp
  build/ansi/ansi.img`,
  where a record is a line with a number and a count of bytes, so many
  bytes of text, and a newline (tools/host/ansi.c has what it answers).
  The program stops without disk.lisp and fat.lisp, and goes on without
  the image: it then has no disk, and says so.
  The disk (issue #400). `make ansi` makes build/ansi/ansi.img of the
  suite's directory sandbox/ with tools/mkdisk.py. The program is handed
  the image as one more file and keeps it in memory.
  tools/ansi/disk.lisp stands in for the driver, lisp/disk.lisp, and
  the file system above it is the system's own lisp/fat.lisp. A write
  changes memory and never the image: every chapter's process begins
  with the same volume, and none finds what another wrote (issue
  #593). What lisp/fat.lisp comes to ask of CLARA.DISK has to be in
  tools/ansi/disk.lisp too, or the program stops as it starts. rt.lisp
  runs each test with `/sandbox/` as `*DEFAULT-PATHNAME-DEFAULTS*`,
  as the suite's own harness does.
  rt.lisp stands in for the suite's harness (RT), its package of tests
  and its loader, which ask for more of Common Lisp than there is: the
  two packages, and a DEFTEST that runs its test at once by RT's own
  rule, the values of the form under EVAL against the values that the
  test names. Nothing else stands in for anything, and nothing is to. A
  function that the suite's own files ask for and that ClaraOS lacks is
  put into the language, in lisp/, where a user has it too, and never
  into rt.lisp or run.py, where it would make the count say more than is
  so. The two exceptions are named at the top of run.py: a form that
  only loads a file is that file's forms, and the suite's own
  HANDLER-CASE and HANDLER-BIND are left out, which need a package that
  shadows; with SHADOW in the language that one goes.
  A test runs at its definition, and RT runs the tests after the load.
  So a test can call a function that the suite defines later. `run`
  keeps each test that ended with an UNDEFINED-FUNCTION (`*again*`).
  `(again)`, the last record of a chapter, runs those tests a second
  time. run.py counts the answer "later" as a pass and lists the tests
  in summary.md (issue #670). Do not make the second run wider: with a
  second run for each failure, OPEN.IO.30 passed because its first run
  made a file. SETF signals an UNDEFINED-FUNCTION for `(setf name)`
  when a place has no writer, and DEFUN.4 needs that. A process that
  starts again in the middle of a chapter has no second run for the
  tests before it (issue #674).
  A form has twenty seconds, after which a thread of rt.lisp's interrupts
  it as Ctrl-C would. A form that ends the program, or that the program
  does not come back from within a minute, costs its chapter a process,
  and the next one goes on behind it.
  What a run found is in build/ansi: summary.md, which is the job's
  summary, with the counts chapter by chapter and what ClaraOS said of
  the most tests that did not pass; results.txt, a line for every test;
  records.txt, the forms that are no tests and did not go well, which
  are the first to read, since what they define is missing for every
  test after them; chapters/, what each process was handed and printed.
  `make ansi ANSI_CHAPTERS="cons strings"` runs those chapters alone.
  The job fails for one thing besides a run that does not come to its
  end: a test that passed in main's last run that went well and does not
  pass now. Every run leaves results.txt in an artifact, `ansi-results`;
  a run that is not on main fetches main's and is held against it, and
  its summary names the tests that pass now and did not, and those that
  no longer do. `make ansi ANSI_AGAINST=<such a file>` is the same by
  hand. So there is no list of tests in the repository, and none is to
  be made: main's last run is the list. A pull request that takes a test
  away on purpose says so, and main's run after the merge is what the
  next one is held against. A change to the language says in its pull
  request what the suite gained by it, and its entry in ROADMAP.md the
  new count.
  How long a run takes. Until 0.0.109 a run took forty seconds on the
  Mac and a minute and a half on a runner. Nearly all of that went to
  one form of the suite's that ClaraOS never came back from, NCONC of a
  list with itself, which cost ten seconds in every chapter (issue
  #396). Since then a run takes 45 seconds on a runner.
  A test that comes near the twenty seconds a form has is a trap: it
  passes on a quick machine and runs out of time on a slow one, and
  then the job fails whatever the pull request changed. SUBTRACT.4 did
  that while a form had ten seconds (issue #430). FORMAT.F.38 did it
  from 0.0.125 to 0.0.135: it coerces a number some 80,000 times, and
  COERCE asked SUBTYPEP six times for each (issue #470). Since 0.0.136
  COERCE looks at the object first, and the test takes 1.6 s in the
  container on the Mac. One test is slow on every machine:
  GET-UNIVERSAL-TIME.3 waits five seconds for the clock. So read the
  summary's "No longer passing" before you take a failed job for the
  change's doing, and read its list of the slowest tests for one that
  comes near twenty.
  SUBTYPEP-COMPLEX.8 was such a test in the first commit of the pull
  request for issue #668. It took 8.6 s in the container on the Mac,
  and it ran out of its twenty seconds on the runner. The runner is
  approximately three times slower than that container. So a test that
  starts to pass and takes more than 5 s in the container is too slow.
  Make it quicker before the pull request opens. The test takes 2.2 s
  to 2.5 s since the second commit.
  A test with floats that chance makes is a trap of the same type.
  FORMAT.E.26 writes 20 such floats with `~E`, and it failed in
  approximately one run in three from 0.0.249 to 0.0.263 (issue #635).
  To find the rate of such a test, run its body 300 times in the
  program from one state of RANDOM.
  A test that fills the heap. Eight tests ended with a
  STORAGE-CONDITION until 0.0.258, because SUBTYPEP filled the heap
  (issue #490). Until 0.0.286 the kernel refused each long object
  after a full heap, until the subsequent collection. The next tests
  did not get the words of their own errors, and `run` in rt.lisp
  collected after such a test. From 0.0.287 the collector runs when a
  handler has a STORAGE-CONDITION (issue #491), and `run` has no
  guard.
  In the container `make ansi` needs git as well, which the list of
  CI's packages does not have.
  The workflow can only be started by hand once it is on main; a change
  to it is tried before the pull request on a branch that has it in the
  place of sanitizers.yml, with `-f against=<that branch>` for a run that
  is held against the one before.
- Dependabot (.github/dependabot.yml, issue #53) looks at the actions of
  the four workflows every Friday and opens a pull request, labelled
  `chore`, when one has a newer version than the workflow names. The
  workflows name an action by its major version, so that is the next
  major one, and the releases in between run without a pull request
  (issue #198). CI, the sanitizers and the ANSI tests try a newer action
  of ci.yml, of sanitizers.yml and of ansi.yml on Dependabot's pull
  request. One of site.yml is first
  run by the Website run that the
  merge starts, since nothing of that workflow can be tried before: read
  what the action's release says has changed before the merge, and look
  at that run after it. Whatever else comes to have a list of versions
  that Dependabot reads, a requirements file for the tools in Python, a
  Dockerfile, a submodule, gets its entry in that file in the same
  change.
- To see a change the way CI will before pushing it, with Docker running:
  a container of the Ubuntu release that the runners have, ubuntu:26.04,
  with the packages from the workflow, a copy of the tree without build/,
  and `make test` in it. Which release that is stands in the first lines
  of a run's log (`Image: ubuntu-26.04`), and `ubuntu-latest` moves to
  the next one some day: look there before believing this line. Another
  release has another QEMU and another firmware. This file said 24.04
  until 0.0.44, where CI had been on 26.04 from its first run, and a
  stall that only the firmware of 26.04 has (above) passed fourteen times
  in that container and was written down as unexplained. In zsh a
  pattern that matches no file ends the whole command line before it
  runs: a line that begins with `rm build/*x*` and goes on to `make test`
  and a `grep` of its log then shows the log of the run before. build/
  itself must not be shared with the container: the objects in it come
  from another compiler.
  Have the container print what a failed boot differed in before it ends
  (the lines of test.log from the boot's command on, and the end of its
  build/boot-<name>.log), or start it without `--rm`: a boot that failed
  once and passed twelve times afterwards left nothing to read.
