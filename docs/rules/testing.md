# Rules: Tests and CI

This part of ClaraOS is `make test` and the sessions of tools/boottest.sh. It is also the host tests, the
sanitizers, the ANSI test suite, planted errors, the CI workflows and their limits, timings and QEMU.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Tests and CI" of `DESIGN.md` has the decisions.

## tools/run.sh: devices and disks

- **tools/run.sh gives each machine a virtio keyboard, mouse and tablet.** Set `INPUT=` for none, or
  `INPUT="-device ..."` for others. `UTM=1` gives the USB controller, tablet, mouse, keyboard and Intel sound
  card that UTM gives a machine (see "UTM and USB machines").
- **tools/run.sh gives each machine a virtio network card, an RNG and a sound card.** The network card is on
  QEMU's own network (`NET=` for none). The RNG device makes numbers that nobody can guess (`RNG=` for none).
  The sound card has `SOUND=` for none (see the sound rules). So each boot of `make test` has all three. The
  first session asks for the machine's address, a random number and the time on all three machines.
- **The boot volume is a virtio disk with `bootindex=0`.** The firmware boots from it, whatever
  build/vars-<arch>.fd remembers. A boot that ends at the firmware's `Shell>` means that the firmware did not
  find that disk.
- **tools/mkdisk.py makes the disk from build/esp.** The disk is a FAT volume of any of the three kinds,
  behind either partition table or none (`--fat`, `--table`). `make run-*` uses build/disk-<arch>.img, made
  once and kept, with what the kernel wrote to it. A test boot uses build/boot-<name>.img, new each time.
- **Do not run tools/run.sh by hand without `DISK=`.** Without it, the script uses build/disk-<arch>.img and
  gives the machine a newer build as a second disk. The system on the disk takes that build as it starts
  (see the upgrade boots). So the disk that Julio runs from is another system afterwards. Give `DISK=` a file
  of your session, or use tools/boottest.sh, which always does. In another worktree, build/ is another
  directory, and nothing of his is touched.
- **tools/run.sh no longer passes QEMU `-no-reboot`.** So a machine that starts itself again does start
  again.

## `WORK=`: the user's own disk

- **`WORK=file` gives a machine a second disk, the user's own.** The manual has it in "A disk of your own".
  The script tools/run.sh puts it in front of the other arguments, behind the boot disk, the keyboard and
  the pointers on the bus. The reason: names are looked up on the first volume there. The
  script makes no such file, and stops when there is none.
- **tools/boottest.sh takes `WORK=` like `DISK=`.** The machine gets a copy, build/work-<name>.img. The next
  boot of that machine can take the copy, and the host checker examines it with the boot volume.
- **`make test` clears `WORK` (`test: export WORK :=`).** So a work disk that the environment names stays
  out of the tests. `make test` gives a work disk to the two manual boots, where the manual's section is
  typed.
- **tools/run.sh ejects a disk that is open in the Finder on the Mac (`release`).** It does this for a disk
  of either kind before it starts QEMU. QEMU does not start with an open disk, and says only that it failed to
  get a lock. The tool hdiutil lists an open file by the name that it had when it was opened. So the script
  compares the files with `-ef`, not by their names.
- **Try a change to `release` by hand.** No boot of `make test` goes that way. Use a scratch disk in /tmp,
  opened with `hdiutil attach`. Never use a mounted disk of Julio's.

## The boots of `make test`

- **`make test` boots twenty-three times.** There are three machines: x86_64, AArch64 with GIC version 3,
  and AArch64 with GIC version 2, whose files in build/ have the name aarch64-gic2. Each machine boots from a
  disk of another kind, and each boots twice. QEMU's hvf has no GIC version 2, and UTM uses version 3.
- **The first boot of each machine types tools/session.txt, and the second types tools/resumed.txt.** The
  first session ends when it saves the world. The second boot, with `-resumed` at the end of its name,
  starts from that image.
- **The other boots of `make test`, in their order:**
  - x86_64-utm, aarch64-utm and aarch64-gic2-utm, then x86_64-usb and aarch64-usb: see "UTM and USB
    machines".
  - x86_64-power and aarch64-power: what is done to a machine and not in it, each from the disk that its
    first session left (tools/power.txt, see "Sessions across a start").
  - x86_64-upgrade, aarch64-at-once and aarch64-trial: the upgrades (tools/upgrade.txt, tools/at-once.txt,
    tools/trial.txt). Each has the disk of another system beside its own.
  - aarch64-network: it fetches a signed release of another system by HTTPS from a web server on this
    computer, and upgrades to it (tools/network.txt).
  - aarch64-packages: it installs each package of `packages/` from the same server, launches each of its
    applications, and takes it out (build/packages.txt, made by `site/build.py --packages`, issue #119).
  - manual and manual-again: the boots for the user manual. They get what the manual shows of the prompt.
  - aarch64-volumes: a machine with two volumes (tools/volumes.txt).
  - x86_64-objects: the object system, in the world that the first x86_64 session saved (tools/objects.txt).
  - aarch64-format: the directives of FORMAT, in the world that the first AArch64 session saved. It types
    tools/format.txt and then tools/language.txt in the same session. The Makefile puts the two together in
    build/.
  - aarch64-stress and aarch64-stress-code: the two halves of the GC stress boot.
- **The trial and x86_64-upgrade start from the 300 MiB disks.** These are build/grown-aarch64.img and
  build/grown-x86_64.img. The trial's small disk (25 MiB then, 31 now) has no room for a second system with
  the sanitizer kernels. `make test SANITIZE=undefined` failed that way on CI when the system grew by two
  files. The plain build had half a megabyte left there.
- **The 34 MiB disk of the x86_64 boots was too small for the upgrade.** It left 0.38 MiB more than a
  kernel needs with the sanitizer kernels. That is less than the saved world's length varies by, and CI's job
  stopped there once (issue #539).
- **The serial port of each boot is QEMU's standard input and output.** The log is what the kernel printed.
  A FIFO gives the kernel what the session types.
- **tools/boottest.sh passes further arguments to QEMU.** That is how you try another machine:
  `tools/boottest.sh aarch64 -smp 4 -cpu max`.
- **tools/boottest.sh does not build.** Run `make all` in the tree before a boot by hand, or the boot uses
  the kernel of the last build.
- **The session of aarch64-volumes runs on the disk of the first boot.** So a planted error in
  lisp/boot.lisp needs a new first boot before aarch64-volumes can find it (issue #723).
- **The aarch64-packages boot types a made session, build/packages.txt (issue #119).** `python3 -I
  site/build.py --packages build/packages.txt` writes it from `packages/`, the way `--sessions` writes the
  manual's. For each package, in an order where a needed package comes first, it installs the package,
  launches each of its applications, and at the end takes them out in reverse. The answers follow from each
  file `package`, so a package that you add to `packages/` gets the boot with no hand-editing. The boot
  reuses the aarch64-network server and its test root, so it asks no host outside this computer.

## The parts of `make test` and the Makefile

- **`make test` is in five parts, each a target of its own (issue #373, five from 0.0.243).** `make
  test-x86_64`, `make test-aarch64` and `make test-aarch64-gic2` are the three machines. Each has its first
  session and each boot after it. `make test-aarch64-stress` and `make test-aarch64-stress-code` are the two
  halves of the GC stress boot. Each half has the first AArch64 session before it, for its disk.
- **A part takes nothing that another part made.** In CI each part has its own job, in a tree where only the
  build ran (see "CI: ci.yml"). A boot that starts from what another boot left goes into
  that boot's part. What a part needs of the build is among its prerequisites: the other systems, the stick.
- **A boot's line stands once in the Makefile, in a piece (`define`).** FIRST_X86_64, FIRST_AARCH64 and
  FIRST_GIC2 are the first sessions. AFTER_X86_64, AFTER_AARCH64 and AFTER_GIC2 are the boots after them.
  STRESS and STRESS_CODE are the two halves of the GC stress boot. `make test` and the parts are made of
  the pieces. So a new boot goes into the piece of its machine, and is in both. A new piece goes into
  `make test` and into a part.
- **`make test` runs the three first sessions first.** Then it runs the rest of each machine in turn, then
  the two halves of the GC stress boot. So a session that a change broke shows in the first minutes, and the
  first AArch64 session boots once.
- **After a change to the pieces, compare `make -n` of `make test` and of the parts.** Run `make -n test`
  and `make -n test-x86_64 test-aarch64 test-aarch64-gic2 test-aarch64-stress test-aarch64-stress-code`. The
  outputs differ only in what `make test` does before the boots and in two more first AArch64 sessions. The make tool
  prints a line from a piece on one line, where the recipe has it on several.
- **A rule that makes a file which a boot reads names its targets.** The static pattern rule of `OTHERS` does
  so (issue #710). GNU make 3.81 with `-j` loops on a chain of pattern rules whose intermediate files it
  removed at the end of the run before. A second `make -j4` used 98.8 % of a processor for 60 s and started
  nothing. Do not use `.NOTPARALLEL`: it stops all parallel work in 3.81.

## The GC stress boot

- **The GC stress boot is two boots from 0.0.243 (2026-12-21).** The first words of the file
  `\clara\stress` select the half:
  - `the evaluator` selects the texts in the evaluator. This is aarch64-stress, with the session
    tools/stress-evaluator.txt.
  - `compiled code` selects the texts in compiled code and in processor code. This is aarch64-stress-code,
    with the session tools/stress.txt.
  - Other words select the two halves in one boot, as before 0.0.243.
- **tools/boottest.sh writes the words into the disk image when `STRESS=` has them.** It uses tools/mkdisk.py
  `--stress`.
- **Put a new step of the GC stress boot into one half.** `more_asked` reads the half, and `new_world` runs
  it (kernel/lisp/lisp.c). Put the line of the step into the EXPECT of that half in the Makefile.
- **The disk of each half is the one that the first AArch64 session left.** It has two things for that boot.
  One is the saved world with a changed byte, which the kernel must refuse. The other is the file
  `\clara\stress`, which tools/session.txt writes.
- **`\clara\stress` makes the kernel repeat the evaluator self-test with a collection at every safe point.**
  The kernel loads boot.lisp again in `new_world`, before the rest of the world is in the heap. There a
  collection goes through 270 KiB, and later through everything. So a new text of the self-test costs least
  there.
- **Compiled code gets a collection before each of its first two hundred safe points in each text.** A safe
  point of compiled code is a call of a Lisp function or a backward jump (`compiler_selftest`,
  `lisp_compiled_watched`). With a collection at every safe point, the boot took three times as long on CI:
  435 s of its 600. Most of that time went to the recursive texts that fill the stack. A new safe point in
  vm.c gets a `watched()` before it.
- **Then the processor translates and runs the texts.** The collections are the same at the safe points of
  its code.
- **tools/stress.txt keeps its reader, compiler and evaluator forms as texts in a variable, which it sets
  before `(cl::%collect-every 1)`.** One typed form reads and runs them with the collector on:
  `read-from-string` for the reader, `eval` for the compiler and the evaluator, and the forms funcall code of
  the machine and of the processor. So this session tests all of them with a collection at each safe point, in
  code that nobody wrote for the test. The texts go in with the collector off, so the console reads few keys
  under the collection: each key it reads there costs a collection whose time follows the heap in use, which
  grew (issue #750). One short line is still typed on the keyboard with the collector on, so the key path of
  the console stays tested.
- **In tools/stress.txt, define and translate a function before `(cl::%collect-every 1)`.** Under a
  collection at each safe point, the DEFUN of `stress-sum` took 25 s and its translation 39 s (issue #725).
- **tools/stress.txt runs CONTINUE after Ctrl-C in one function, `quick-stress-sum` (code for the
  processor).** Two functions cost the boot more under the collection at each safe point (issue #750). The
  machine's code is still stressed by the evaluator half. That one-form repair did not bring the boot under
  its CI limit: the seconds went to the console reading the forms' keys under the collection, not to the
  Ctrl-C entry, so the forms moved into a variable as texts (above).
- **The evaluator half (tools/stress-evaluator.txt) tests CONTINUE in the debugger under the collection at
  each safe point.** The entry adds about 93 s to that boot, emulated on this Mac (issue #741). `spin-sum`
  prints its marker in its round 20 and turns the collection on after it. Two CI runs of pull request #752
  (2026-12-29) say why. With the collection on before the marker, a Ctrl-C of a slow runner came while
  `write-line` still worked, the debugger opened in the frame of WRITE-STRING, and the boot ran out of
  its 2,100 s. With the marker before the loop, the UBSan kernel had made fewer than 11 rounds at the
  Ctrl-C, and the entry answered `(T NIL)`. An entry that waits for a marker and then sends Ctrl-C prints
  the marker with the collection off, and its answer does not depend on how far a loop came. The compiled half tests CONTINUE through a handler, which is quicker. The evaluator half has the
  most room, so the debugger entry goes there.
- **tools/boottest.sh writes a time at each entry of a session to build/times-<name>.txt.** The seconds are
  counted from the kernel's first read. It is how to see where a long boot spends its seconds, entry by
  entry (issue #750).
- **The first form of tools/stress.txt tells the REPL to record nothing (`clara.repl:*record*`).** A
  form that goes into `/home/defined.lisp` with a collection at every safe point takes twenty seconds on an
  emulated machine, and a minute on CI.
- **The same form tells the terminal to write no typed line down (`clara.terminal::*keeper*`).** A line
  that the keyboard types at the first prompt goes into `/home/history.txt` at Enter (issue #167). The
  session types `(+ 40 2)` on the keyboard. With a collection at every safe point, that one write took
  107 s on the Mac, and the boot took 172 s against 79 s before. tools/stress-evaluator.txt types no line
  on the keyboard, so its first form is as it was. With the form, the boot takes 79 s again.
- **Read the seconds of a stress boot as well as its counts.** The counts of the boot report are for the
  self-test load, and they do not cover the session. With the write of that one line, the counts were
  equal and the line `boottest aarch64-stress-code: ok after 172s` was the only sign.
- **The stress boot asks for both lines of its boot report with `EXPECT=`.** The patterns have `;;` between
  them. In the line "boot.lisp once more in N, M texts once more in K", the numbers are collections, not
  milliseconds.
- **The log of each half has a count that does not depend on the load of the computer.** `grep -a
  'safe point' build/boot-aarch64-stress.log build/boot-aarch64-stress-code.log` gives the two
  numbers of each half's line, "boot.lisp once more in N" and "M texts once more in K". They count
  work and not seconds: two runs of one tree on a Mac under load gave numbers that were a few counts
  apart (156,538 and 156,543). A self-test text costs there by what it compiles, not by how long it
  takes to run. Main: boot.lisp 14,282, 838 texts
  146,667, and the code half 5,235 and 42,768. The merged tree before this repair: boot.lisp 15,730,
  839 texts 156,538, and the code half 5,255 and 43,391. After the repair: boot.lisp 15,805, 838
  texts 151,837, and the code half 5,234 and 42,235.
- **To try a change to the stress boot by hand, run `tools/boottest.sh aarch64` first.** The stress boot
  runs the kernel on its disk, which is the one that the first AArch64 session booted. Then give the stress
  boot `DISK=build/boot-aarch64.img`.

## A boot that fetches: `SERVE=` and `CERTS=`

- **`SERVE=directory` makes tools/boottest.sh start tools/serve.py.** It is a web server and a name server on
  one free port of this computer. A machine under QEMU reaches it at 10.0.2.2. In the session, `{{port}}` is
  that port, and `{{key}}` is what `KEY=` says.
- **`CERTS=directory` adds the same web server with TLS on another port, `{{secure}}`.** It uses the
  certificates of that directory, which tools/certs.py makes. The machine trusts their root from a disk, as a
  user would do it (`WORK=`, a disk with only the root). The TLS server is OpenSSL's, through Python. It is
  the one part of the TLS tests that nobody here wrote.
- **`{{roots}}` and `{{now}}` in a session.** `{{roots}}` is the count of certificates in lisp/roots.pem,
  which the system says when it first reads them. `{{now}}` is the time on this computer as the boot begins,
  counted as the machine counts it. A session compares the machine's clock with it, to a quarter of an hour.
- **The packets of such a machine are in build/packets-<name>.pcap.** It keeps the first 128 bytes of each
  packet (QEMU's `filter-dump`). Read it with `tcpdump -nn -ttt -r`. It is also in the artifact
  boot-reports-aarch64 of a CI run.
- **Read the packets first when a fetch from the test's own server fails.** The failures are "has sent
  nothing for 10 seconds" and "ended the connection before it had answered". The packets show which side
  went quiet (issues #96 and #248).
- **No test goes further than this computer.** When you try something by hand against the Internet, use the
  project's own website and repository and nothing else. The machine names ClaraOS to each web server that
  it asks.

## Sessions: tools/session.txt and its line kinds

- **tools/session.txt is what `make test` types at each kernel, and what the kernel must answer, to the
  byte.** It is typed over the serial port once the REPL reads from it. Lines that begin with `> `, or
  with two spaces for a form that continues, are typed. The other lines must come back. Change the file when
  what the kernel prints there changes.
- **`^C` alone on a line is Ctrl-C for the form on the line before it.** That form must be one that never
  ends, and that the session types once. The boot test waits for the kernel to echo that line before it types
  the Ctrl-C and the rest.
- **`^A text` is the text and Enter on the serial port, for a form that reads a line (issue #234).** It
  answers a question. It stands before the line on which the kernel asked, and that line ends with the echo
  of the answer. `^A` alone is Enter and nothing else.
- **`^M command` is a command for QEMU's monitor, sent at that moment.** Examples are `sendkey ctrl-c` and
  `mouse_move 30 20`. A session does not end with a `^M`.
- **`^T text` is the text and Enter on the keyboard, sent at that moment.** It waits for no echo.
- **After a line `^K`, the keyboard types the next line by `sendkey`.** It types when the kernel has printed
  the line before the `^K`. So that line must be one that occurs nowhere else.
- **A keyboard line is short: 64 events at most.** A key is four events, and eight with Shift.
- **A step sends at once, whatever the machine did with the line before.** So a Ctrl-C for a form typed in a
  window goes in its own step. Put it after a step in which that form says that it runs. `(busy)` of
  tools/session.txt signals the event that its step waits for, and then loops.
- **A Ctrl-C between the Enter of a line and its form gives up the line without a word.** A stopped form
  leaves "error: interrupted from the keyboard". Without that line, the rows after it are one higher than
  the later steps look for. The boot
  `<arch>-resumed` answered `(T T T NIL NEVER)` in two sanitizer jobs on 2026-12-06 (issue #444). There
  `(loop)` and its Ctrl-C went in one step, and a change had moved a collection to that Enter.
- **A step does not count on what a machine does in the 10 ms between two keys.** Where a collection falls is
  an accident of the build.
- **What a machine answered is in build/session-<name>.txt.** `SESSION=file tools/boottest.sh <arch>` types
  another session.
- **A session for a saved world starts with `(cl:in-package "COMMON-LISP-USER")`.** The first session
  leaves the REPL in the package BARE, which uses no other. There `(defun ...)` answers "the variable has
  no value". `DISK=build/boot-<arch>.img SESSION=file tools/boottest.sh <arch>` types at the saved world.
- **A boot that panics or faults fails at once.** It does not wait for the timeout.
- **tools/resumed.txt is the session for a world that came back.** What the first session defined must be
  there. What it left in the way must be gone: a held lock, a waiting thread, a package that uses no other.
  You can ask there for anything that a session of the first boot adds to the world.
- **`^W pattern` makes a session wait for the kernel to say something.** Use it for a kernel that will say
  nothing more by itself, for example a panic. `PANICS=1` allows the boot one panic. `^M system_reset` after
  it starts the machine again the hard way.
- **A `^W` for a line waits for words that no earlier line of that boot printed.** Otherwise the wait can
  end at the earlier line (issue #725).
- **A session function made with `*translate*` NIL is translated before the end of its session.**
  tools/resumed.txt asks `translate-all` near its start. So a function that tools/session.txt leaves for
  the machine makes it answer more than 0. The #725 entries of tools/resumed.txt come after that question,
  and they translate their two functions of the machine at their end (issue #725).
- **An entry that needs only a saved world goes into tools/resumed.txt.** The first boot of a machine has
  300 s in CI, or 450 s on x86_64, and main took 216 s of them (issue #725).
- **In the resumed boot, an entry sends Ctrl-C with `^C` on the serial port, not with `^M sendkey ctrl-c`.**
  The windows run there, and they take the keys that QEMU sends.
- **A session never says in which order the names of two systems come.** A system has the name of eight
  digits of its sources. They sort before "broken" and "other" for some builds, and after them for others.
  The session tools/trial.txt listed `/clara` whole and failed for each build whose digits began with c, d, e or f, one
  in four. Nobody saw it until 0.0.30 was one of them. Take the system's own name out of such a list, and ask
  for it by itself.

## Sessions across a start

- **A line `^R` lets a session go across a start.** Put it after the form that starts the machine again.
  What follows is typed at the kernel that comes up then. What the kernel says between "clara: starting the
  machine again" and its next prompt is not part of the transcript.
- **A session that ends with the machine off gets `MARKER='^clara: turning the machine off'`.** Nothing is
  typed to end it, and it can end with a `^M` line. The machine must be gone by itself ten seconds later.
  There is no screen to save.
- **tools/boottest.sh looks at the log once more when the machine is gone.** Such a machine can say its last
  line and go between two looks of the script. The boot x86_64-power failed that way once at 0.0.61, with the line in
  its log. To press the power button, use `^M system_powerdown`.

## The window manager in a session

- **With the window manager on, the keyboard belongs to the window, not the console.** So a session types
  into a window with a line `^T text`, which echoes nothing on the serial port. It sees the result in the one
  world. The sessions type `(k)`, a function that signals an event, and the form on the serial port waits
  for it.
- **tools/resumed.txt has no `^K`.** The second boot of each machine starts in the window manager.
- **Send one pointer step at a time and wait for it (`pointer-at`, `until`, in tools/session.txt).** QEMU
  sends a button through another device than a mouse move, each with its own thread.
- **`until` is 400 turns of `clara:wait-event` on `clara.input:pointer-changed`, 50 ms each, so about 20 s
  (tools/session.txt).** At a kernel `pointer-changed` carries 0 signals at rest and 2 at most after quick
  pointer moves, because QEMU joins pointer moves into few events. So the turns do not run out early, and the
  20 s stands (a trial of #749 measured this). A NEVER is a window that did not reach its state in 20 s, not
  turns spent on pending signals.
- **The `pasted` and `followed` entries say what they saw when a wait ends with NEVER (tools/session.txt,
  issue #749).** `waited` keeps `(FOLLOWED OK)` for a boot that passes, and on NEVER adds the wait in ms, the
  first cells of the row by `cell-char`, and the cursor's columns, so a CI log says why. The cause of the
  rare FOLLOWED NEVER is not found; #749 stays open.
- **A session that stops a thread in a window waits for the thread to end, not for the window to close.** A
  debugger window closes as its thread leaves, in the UNWIND-PROTECT of `window-debugger`, so the window can
  be gone while `clara:thread-alive-p` is still true. `(until (not (clara:thread-alive-p ...)))`, as the #728
  entries do, and read the window count after (tools/session.txt, issue #751).
- **The session first moves the pointer into the corner.** The screens differ: 1280 by 800 on x86_64 and 800
  by 600 on AArch64.
- **A line that a session waits for must be the only one with its text.** That is why a word in a list
  tells those lines apart.
- **A name that tools/session.txt defines reaches each later boot of that disk.** The work kept as text
  loads the definition again. A helper `seen` of the first session made `defclass` fail in
  tools/objects.txt, which has an accessor `seen` (issue #749, 2026-12-28). Before you add a DEFUN, a
  DEFMACRO or a DEFVAR to a session, `grep` the name in `tools/*.txt`. Run the boots of that disk too, not
  only the first boot.
- **A line typed into any window of a session goes into the history.** tools/resumed.txt and
  tools/upgrade.txt check that history. The `0` that tools/session.txt types in a debugger window has an
  entry after it that takes the line out again (issue #454).
- **An entry that moves the pointer moves it back where it found it.** The entries after it move the pointer
  by steps from there. The first x86_64 run of issue #706 failed so: the Emma entries said NEVER, and the boot
  ran out of its 300 s. Each form line that a `^M` line follows is unique in the session, because
  tools/boottest.sh waits for its echo with `grep -cxF`.
- **Hold a row with a line that you type against `row-is`, not `shows` or `lit`.** `shows` and `lit` compare
  all 16 pixel rows, so they fail on the cell with the cursor under it. `row-is` skips the three lowest pixel
  rows of each cell, and `bar-in` says where the cursor is (tools/session.txt, issue #706).

## What a session may make: heap and disk

- **A form of tools/session.txt makes nothing large.** An object in the heap does not move. So what stays
  and was made above a large object keeps the heap that long, and the saved world is that large. With
  integers of 67 million bits in the session, `(clara:save-image)` at its end wanted 71 MiB in one piece,
  and x86_64 had none. The long sums there are of four million bits, half a megabyte each. Ask
  `(clara.unsafe:heap-image)`, which says how long the heap is, before and after a new entry that makes
  something large.
- **The session's print of a long integer prints it a hundred times, on purpose. Do not shorten the list.**
  The break point keeps a thread on its way out from starting the next sum (`lisp_break_point`,
  kernel/lisp/eval.c). Only the clock shows it. Without that part, the printer's second pass runs to its end
  and the boot runs out of time. With a list of two, it took 37 s more and the boot passed.
- **The session collects after its long sums, with `(plusp (cl::%collect))`.** The sums leave the heap
  7 MiB longer. The collector runs only after the program has made as many bytes again as are in use.
- **Without that collection the first boot saved its world 1.7 MiB longer.** The definitions of the later
  entries lay behind those 7 MiB. The x86_64 boots share one disk of 34 MiB. The upgrade boot of `make test
  SANITIZE=undefined` then had no room for its second system. It said "the volume is full: 2412 clusters are
  wanted, and 2408 are free", in the first run of the checks of #537. `(room)` before such an entry and at
  the end of the session says how long the heap is.
- **An entry of tools/session.txt that makes a font of a new file keeps the saved world longer.** The
  check of issue #178 made `Sans` 21 bold italic there, and the world grew from 13,546 KiB to 14,197 KiB.
  With the other entries of that work it had 14,529 KiB. The boot x86_64-memory then said "there is no
  memory for an image of the heap: 5534 page frames side by side". It passed with 5,437 page frames. The
  check is now in tools/resumed.txt, the world has 13,788 KiB, and that boot asks for 5,349 page frames.

## tools/memory.txt: the full heap

- **tools/memory.txt is the session for a full heap.** The boot x86_64-memory types it on a machine of 128
  MiB (`MEM=128M`), in the world that the first x86_64 session saved. There a form fills the heap in seconds,
  also on an emulated processor. An entry that fills the heap goes there, not into tools/session.txt.
- **Try a new session in the world that its boot of `make test` starts from.** Use the `DISK=` of that
  boot. A session tried on a new disk only fails at each entry in `make test`. The package at
  the prompt of a new disk is COMMON-LISP-USER, and the saved world has a different package. So a session
  for a saved world starts with `(cl:in-package "COMMON-LISP-USER")`.
- **The first entry of tools/memory.txt measures the heap (`*short*`).** Each check permits 4 MiB more. An
  entry that keeps a large object says so, as `*half*` does at the end.

## Disk room with the sanitizer kernels

- **Run `make test-x86_64 SANITIZE=undefined` before a pull request that makes the kernels or the world
  larger.** `make test` boots no sanitizer kernel. A system with those kernels takes 0.8 MiB more of a disk.
- **The x86_64 upgrade boot ran out of disk first, and starts from the 300 MiB disk since issue #539.** At
  0.0.186 the first x86_64 session leaves 8.9 MiB of its 34 MiB free with the sanitizer kernels.
- **The first AArch64 sessions have disks of 48 MiB from 0.0.240 (issue #570).** The Makefile has
  `MKDISK="... --size 48"`. Before, 3.3 and 3.2 MiB of their 30 MiB stayed free, and 2.8 MiB at 0.0.229. Now
  20.1 and 20.6 MiB are free after the session, and 19.2 and 19.8 MiB with the sanitizer kernels.
- **`build/fsck-<name>.log` keeps the disk checker's line for each boot.**
- **Also run `make test-aarch64-gic2 SANITIZE=undefined` before such a pull request.** Its first boot saves
  the world on the FAT12 volume, and the first boot of `test-aarch64` saves it on the FAT16 one (`KINDS`,
  tools/mkdisk.py). Both had 24 MiB until the pretty printer's world (0.0.180, 13.8 MiB). It found 13.6 MiB
  of room on the FAT12 volume beside the sanitizer kernels. `make test` still had 0.7 MiB left there, and
  `make sanitize` boots no kernel. They had 30 MiB after that, and 48 MiB from 0.0.240 (issue #570).
- **`tools/mkdisk.py --size` accepts the kinds 12 and 16 too.** It doubles the clusters of such a volume
  until the kind can count them. So the FAT12 volume of 48 MiB has clusters of 16 KiB. The disks without
  `--size` did not change.
- **A FAT12 volume has fewer than 4,085 clusters.** That is 31.9 MiB with clusters of 8 KiB. Above that, its
  clusters must be twice as large.
- **A test stick is a FAT16 volume, and four files name its size.** The files tools/usb.txt, tools/volumes.txt, the
  Makefile's `EXPECT` and the manual's sample give 63488 sectors, 31 MiB, and 29 MiB of volume.
- **The boot `aarch64-network` has a disk of 48 MiB since 0.0.183 (`MKDISK="--size 48"`, Makefile).** It
  saves its world before it takes the other system, and the world's length depends on where a collection
  falls. Four runs left 7,110, 6,738, 6,016 and 1,252 clusters free on 34 MiB at one step. At that step the
  system on trial writes each kernel beside the one that it replaces, which needs 2,101. The last was
  `make test` with 0.0.183, and it said "the volume is full" there. A boot that fails so after a change that
  made the world no longer met that accident. `(room)` before each form of the session shows where the heap
  stays long.

## A boot that does not end

- **A failed boot leaves build/screen-<name>.png, and says where its processor was.** This holds for a
  machine that stands still and a kernel that stopped with a report. The script tools/boottest.sh asks QEMU for the
  screen, and twice for the registers, before it stops the machine. build/monitor-<name>.log has each
  register.
- **When a boot ran out of time and its serial log just ends, look at the screen and registers first.** A
  screen of 640 by 480 that says `Guest has not initialized the display (yet)` is a machine that went down.
  Its firmware has not come to its screen.
- **A processor outside the kernel image and the world's code is in the firmware.** The boot report gives
  the place of the image (`kernel image at`). The code that the world made is at 0x200000000000 and up. The
  screen and the registers showed the cause of the restarts that hang on x86_64 (ROADMAP.md, "A fix for restarts that
  hang on x86_64").

## Host tests

- **A reader error about a missing package far down lisp/host/tests.lisp means an open parenthesis.** This
  is when the host tests end with SBCL's "unhandled condition in --disable-debugger mode". Look further up
  for a parenthesis that was left open. Everything after it was read as one form, and none of it ran.
- **Call `stop-network` before the next test machine.** A test machine made while a thread of the machine
  before it still runs gets that thread's writes in its memory. `stop-network` ends the card's thread and
  waits for it.
- **SBCL loads lisp/compiler.lisp, lisp/clos.lisp and lisp/format.lisp in the host tests.** So a call there
  of a function of this system's COMMON-LISP package, such as `cl::%own-place-p`, is behind `#+clara`. The
  package lock of SBCL refuses the name.
- **A file of the world calls nothing that the machine does not have.** Under SBCL all of Common Lisp is
  there. So a function that the kernel's Lisp lacks passes each host test, and fails on the machine at its
  first call. On a path that no boot takes, that is never. CEILING in lisp/usb.lisp was one.
- **`called-names` checks the calls of each file of lisp/ (near the top of lisp/host/tests.lisp).** It reads
  each file as text. It compares the first item in each pair of parentheses with what lisp/boot.lisp,
  lisp/clos.lisp and the substrate define. A variable named like a Common Lisp function, first in its
  binding, looks like a call there. The few that the files bind and never call are in
  `*bound-and-never-called*`. Add a new one there, or give it another name.

## Threads in the host tests

- **Make what an UNWIND-PROTECT stops or gives back inside its form.** Put nothing between the making and
  the variable that the cleanup examines, because a thread can stop at any call. The editor made the thread
  of its forms three lines before the UNWIND-PROTECT that destroys it. An editor stopped while it drew left
  the forms running. That failed one run in three of the host tests on CI, and each run in the container,
  whose SBCL is older and slower.
- **A test that stops a thread waits for what shows the thread's progress, not for the thread.**
- **A check that counts what a thread of the machine sends before a patience ends ends the patience
  itself.** Do not count on the time. The DHCP check of "A network on which nobody says which address the
  machine has" waits until the network heard three questions, and then sets `clara.net:*patience*` to 0
  (issue #731). It sets the variable and does not bind it, because the thread that ends the patience does
  not see a binding. With a delay of 0.1 s in each question, the old check got 2 questions.
- **`eventually` is how the host tests wait.** It looks every millisecond for the first fifth of a second,
  then every five, five seconds in all. A run waits some 1,300 times, mostly for a millisecond or two. When
  it looked every five from the start, a run slept through six of its ninety seconds (0.0.79, issue #122).
- **A test that passed only because a wait was coarse has a race.** Give it the thing to wait for. Four
  kinds of race occurred, and each has its way:
  - What a terminal shows after a key: look with `typed-p` and `hint-p`, which look with the terminal's
    lock (`caught-up-p`). `echo` in lisp/terminal.lisp holds that lock from the first cell that it draws for
    a key until the window shows the cursor and the hint. Anything else that a key draws goes inside it, or a
    look falls between two of them again (issue #360).
  - What threads say: compare it with a text with `check-said`. It gives `said-by-all` or `said-until` the
    text to wait for. A line that a thread writes after the thing that the test waited for is not there yet
    when the test comes back (issue #336).
  - The last words of a thread are there when the thread has ended, not when it told somebody that it is
    done (issue #195).
  - One look asks a thing once. A thread that was there for the first question can be gone for the second
    (issue #363).
- **lisp/host/clara.lisp drops a thread that SBCL no longer has when you ask for the list of threads.**
  Under SBCL a thread can stop before it has run at all, and on CI one does. Such a thread never took itself
  off. The last check of the tests wants that list to hold only the thread that runs them.

## tools/language.txt and floats

- **An entry of tools/language.txt does not call SVREF.** The boot that types the file starts from the world
  that tools/session.txt saved, and that session defines its own SVREF. A check of SVREF goes into
  tools/session.txt, before that definition.
- **An entry of tools/language.txt has no `~E` and no `~G` of a float.** The SBCL of the CI container
  (2.6.0) writes `~E` of 1.5d0 as `1.4999999999999997e+0`. Such a form goes into tools/format.txt, with a
  number that the two versions of SBCL write the same (2.5d0). Run `make host-test` in the container before
  a pull request that adds a float to a transcript.

## UTM and USB machines

- **`UTM=1` makes a machine as UTM gives one, for tools/run.sh and tools/boottest.sh.** That is three boots
  of `make test`: x86_64-utm, aarch64-utm and aarch64-gic2-utm (tools/utm.txt). Each starts from the world
  that its first session saved, so in the window manager.
- **The USB controller of a UTM machine is the newest kind on AArch64.** On x86_64 it is the older kinds
  that QEMU's `-usb` gives: one EHCI and three UHCI.
- **The UTM session compares what Intel's card played with its one sound, in a line `^H about ...`.** Frame
  for frame is more than QEMU gives for that card, which drops what it cannot keep up with. The sound
  also checks that a long step lets other threads run (issue #89). It is a tone with the
  machine in one long step in the middle, `(clara.unsafe:sha-512 memory bytes)` over 16 MiB. The session
  counts the turns that another thread had meanwhile, because `^H about` would pass a gap.
- **The check works where the step takes four hundredths of a second or more.** That is each emulated
  machine, CI's too, and not the Mac's own processor. A sum over 64 MiB was that long on the Mac, and cost each emulated
  boot seconds.
- **To hear what a change does to a busy machine, play a two-second tone with 64 MiB summed half a second in.**
  Read tools/heard.py's lines for the file of that boot. It shows 2000 thousandths of a second unbroken, or a
  gap with the tone around it.
- **x86_64-usb and aarch64-usb have more USB (tools/usb.txt).** Each starts from the world that its first
  session saved. It has a hub, behind it the machine's one keyboard and a disk, and a second disk at the
  controller.
- **On x86_64 the hub is at a UHCI controller, and the second disk at the EHCI one.** QEMU's hub is of the
  slower kind. On AArch64 the second disk is at a port for the fastest devices, where a device comes up
  without a reset.
- **The USB disks are copies of build/stick.img.** tools/boottest.sh makes it and names it to QEMU when it
  gets `STICKS=`. Afterwards it checks the copies as it checks the boot volume.
- **What the kernel says when a disk is plugged in or pulled out is part of the session.** `{{hub}}` stands
  for the place of the hub, which `HUB=` gives, because it is not the same on the two machines.
- **A form that waits for a disk to come or go waits in a loop for the last thing that changes.** That is
  the volumes, and after a disk has gone, the devices too. Whoever takes devices is told before the device is
  let go. A wait by the clock counted the devices in between, one run in four.
- **QEMU names a USB device by QEMU's own port numbers (`port=1.3`), not the kernel's.** `nec-usb-xhci` has
  its ports for the fastest devices first. So QEMU's port 1 is the kernel's port 5.

## CI: ci.yml

- **CI (.github/workflows/ci.yml) runs `make`, `make test` and `make site` on Ubuntu.** It runs for each pull
  request and each push to main. `make test` runs in parts, each in its own job, all at once (issue #373).
- **The jobs of CI.** `host` has what needs no machine: `make host-test`, `make release-test` and `make
  site`. Five jobs have the boots: `x86_64`, `aarch64`, `aarch64-gic2`, `aarch64-stress` and
  `aarch64-stress-code`. Each runs the part of that name (`make test-x86_64` and so on). Each job builds for
  itself, on its own runner.
- **`build-and-boot` is the check that the ruleset asks for.** It is the last job. It waits for the others,
  and fails unless each one succeeded. It has `if: always()`, because a job skipped after a needed job failed
  counts as a check that passed. A failed part leaves the others to run to their ends. `gh run rerun <id>
  --failed` starts that part alone again, and `build-and-boot` after it.
- **Build without warnings under Ubuntu's clang and Homebrew's.** Ubuntu's clang and QEMU are older than
  Homebrew's. The runners have no hardware acceleration, so both machines are emulated there. So a boot
  check must not depend on how fast the machine is. The time that a boot gets is the one thing that does.
- **The tools that `make test` needs are listed at the top of the Makefile.** A job installs the ones that it
  needs in its first step: `host` without QEMU, the boots without SBCL. A new tool goes into both in the same
  change, and into sanitizers.yml when a boot needs it.
- **Try a change to tools/mkdisk.py or to how lisp/fat.lisp writes in the container first.** fsck.fat on
  Ubuntu is stricter than the Mac's fsck_msdos. See "The CI container".
- **The serial logs and screenshots of a run are in its artifacts, one for each part.** They are
  boot-reports-x86_64 and so on (`gh run download <id> -n boot-reports-aarch64`). The packets of the fetching
  boot are in the one of `aarch64`.

## CI: time limits

- **A limit of CI's is Julio's to change.** That holds for the minutes of a job, the times of the boots and
  the host tests' three minutes. When one stops a run and the change is not at fault, start the job again
  (`gh run rerun <id> --failed`). Put the figures on the issue of that limit, and ask him in the usual ways.
- **One run in three is on a slow runner, a quarter to a third slower than the others.** There the first
  x86_64 boot takes a minute and a half. It makes the world of the files and types all of tools/session.txt.
- **The first boot of each machine has five minutes from 0.0.243 (`TIMEOUT=300`, issue #626).** It had three
  (`TIMEOUT=180` in the Makefile's lines, issue #213). With 0.0.240 the first x86_64 boot took 173 s and 175 s
  on slow runners, and the first AArch64 boot took 138 s.
- **The first boot of x86_64 and the boot `x86_64-objects` have 450 s from 0.0.482 (`TIMEOUT=450`, Julio's
  pick of 2026-12-31).** On the slowest runner that was seen they took 273 s and 272 s of their 300 s. That
  runner compiled the compiler in 13,480 ms, and the runner of main's last run in 7,040 ms. The first boots
  of AArch64 keep 300 s (251 s at the most, issue #730).
- **The manual's first boot has three minutes too (issue #563, Julio's ask of 2026-12-17).** Its session
  grows with the manual. At 0.0.186 CI took 73 to 82 s of the 90 for it. A runner one tenth slower stopped
  the `aarch64` job in four runs of nine.
- **A timeout can be late and not wrong.** A boot that ends with `no 'clara: nothing more to do' after 90s of
  90s` was only late when its log has that line all the same. The second of the two processor places, taken a
  second apart, must also be where the kernel halts (`HLT=1` in monitor-<name>.log of the run's artifact).
  Then give its line in the Makefile more time.
- **Each job of the boots has sixty minutes from 0.0.482 (`timeout-minutes` in ci.yml, Julio's pick of
  2026-12-31).** It had forty-five (issue #93), which is what the one job had that ran everything until issue
  #373, and the `host` job keeps forty-five. It had thirty until 2026-11-30, and a slow runner came to need
  more.
- **The boot times of a part add up to fifty-five minutes at most.** That is each half of the GC stress boot
  with the first session before it. The twelve boots of AArch64 add up to thirty-seven minutes, and the
  eight boots of x86_64 to thirty-one.
- **The host tests end themselves after three minutes.** The watchdog is at the top of
  lisp/host/tests.lisp (two minutes until 0.0.88, issue #122). They take a minute and a half on the Mac, a
  hundred seconds on a quick runner and two minutes on a slow one. They grow by a second or two a day.
- **Time a new section of the host tests before you add it.** Marks of `get-internal-real-time` at the
  sections show where the seconds go. Put CI's log into the pull request, from the line `sbcl --script
  lisp/host/tests.lisp` to the line with the count.
- **Each half of the GC stress boot has 3,000 s from 0.0.482 (Julio's pick of 2026-12-31).** It had 2,100 s
  (issue #578). Its time increases with each language item in Lisp. A new language item makes the halves
  longer, and the limit stays. Issue #578 has the time of each part.
- **The history of the stress boot's limit.** At 900 s it stopped on slow runners from 2026-12-05. It had 1,500 s after that (issue #359, `TIMEOUT=`
  in its line of the Makefile), and used 1,170 s on a slow runner with 0.0.199. With 0.0.240 it used 1,998 s
  on a slow runner. From 0.0.243 it is two boots, each in its own job. With 0.0.482 the half for the
  evaluator ran out of its 2,100 s on a slow runner, at the last form of its session, and took 1,544 s in
  the next run. On the Mac that half took the same time as on main.
- **The sanitizer kernel's stress boot: each half has 1,400 s times three, 4,200 s, from 0.0.243.** With the
  900 s of the first session, that is 85 of the ninety minutes of its job. Before, the one boot had 900 s
  times three, and took 2,411 of those 2,700 s on a slow runner with 0.0.151. Then it had 1,500 s times
  three, 4,500 s, from issue #506 (Julio selected more time, 2026-12-13).
- **The half for compiled code is the nearest to its limit under the sanitizers.** With 0.0.240 the one boot
  used 1,880 s, and 2,874 s on a slow runner. In the run of 2026-12-21 the half for compiled code used
  2,289 s, and the half for the evaluator 786 s.
- **A `TIMEOUT` there times `PATIENCE` stays under the ninety minutes of the sanitizers' job.** That is
  `timeout-minutes` in sanitizers.yml, less five minutes for the job's other steps. If not, a boot that
  stands still ends as `cancel`.
- **The kind of runner is in the stress boot's log, in the line `the compiler compiled itself and boot.lisp
  in`.** It was 1,830 to 3,110 ms on nine of fourteen runs, where the boot took 300 to 470 s. It was 3,640 to
  4,140 on five.

## CI: tools/ci-install.sh

- **A workflow installs what it needs with `sh tools/ci-install.sh <packages>`, after its checkout.** The
  script tries `apt-get update` and `apt-get install` three times. A new install step calls the script too.
- **When apt knows no package of a name, run the job again.** The script says in an annotation that the
  runner came without Ubuntu's package sources (issue #487).

## The sanitizers: sanitizers.yml

- **The sanitizers run on each pull request and each push to main (issue #60, .github/workflows/sanitizers.yml).**
  The workflow has `ubsan` and `asan-ubsan`. None of their jobs is a check that the ruleset asks for (issue
  #241). Look at them all the same: `gh pr checks` lists them beside CI's.
- **Run both sanitizer checks after a change to C.**
- **`ubsan` is `make test SANITIZE=undefined`, in five jobs at once, one for each part (issue #373).** In one
  job they had come to take fifty minutes of its hour on a slow runner (issue #327). Both kernels are built
  with clang's checks for undefined behaviour and the functions that a failed check calls
  (kernel/sanitize/undefined.c). The boots of `make test` run on them, without the SBCL tests and without
  `make release`. Each boot has three times its time (`PATIENCE`).
- **A failed check is a panic that names the line, and ends its boot.** An example: `panic: undefined
  behaviour at kernel/main.c:25:54: 2147483647 + 1 is not a value of 'int'`.
- **A sanitizer kernel is another system.** It has other digits in its name and its objects in
  build/<arch>-undefined. So the two kinds are built in turn without `make clean`. The next plain `make` puts
  the released kernel back into build/esp, and `make screenshot` is for that one alone.
- **`asan-ubsan` is `make sanitize`: the C that needs no machine, as a program on this computer.** It has the
  address sanitizer and the one for undefined behaviour. It runs its self-tests in some twenty seconds: the
  sums, the ciphers and the signatures, string.c, console.c and kernel/lisp/. tools/host/machine.c makes up
  the machine.
- **A kernel function that kernel/lisp/ comes to call must also be in tools/host/machine.c.** If not, `make
  sanitize` does not link.
- **A self-test of the evaluator or the compiler has only `lisp/boot.lisp` and `lisp/compiler.lisp` loaded.**
  `typep` and the rest of `lisp/clos.lisp` are not in the world of `make sanitize`, so such a test must not
  call them.
- **What `new_world` does before it loads native.lisp is done again in tools/host/world.c and
  tools/host/ansi.c.** The order is the same. tools/host/ansi.c leaves native.lisp out and goes on to
  clos.lisp and format.lisp, as `new_world` does (see the ANSI test suite). A change to one is a change to
  the others.
- **A sanitizer report is a mistake in the C. Correct it there.** No check is switched off, and no function
  is marked for a sanitizer to skip, without Julio's word.
- **A `make sanitize` run that ends without a report and still not well counts too.** That is a self-test
  text with another answer, or a program that stands still. The threads there take turns at other moments
  than a kernel's. The first find of the program was no memory error but a race of the evaluator's. It
  failed one run in forty with ten at once (0.0.66, the text with AT-ONCE in kernel/lisp/lisp.c).
- **A failure of `make sanitize` that passes the next time is not chance until you run it many times at
  once.** Run a few rounds of this, half a minute each:

  ```
  for i in 1 2 3 4 5 6 7 8 9 10; do (ASAN_OPTIONS=detect_leaks=0 build/host/clara lisp/boot.lisp lisp/compiler.lisp kernel/lisp/self-test.lisp > /tmp/host-$i.log 2>&1; echo "$i: $?") & done; wait
  ```

- **What the address sanitizer sees, and what it does not see.** It sees the variables of a function and of
  the program, with a border around each. It sees a free page frame, and the heap's addresses where no frame
  is mapped. It does not see a heap object written from the one before it,
  since nothing lies between them. The collector panics at what that leaves when it comes by. It sees
  nothing that the host does not run: the substrate proper, processor code, the image, device registers.
  Those have the first kind of check only (issues #237, #238).
- **To see that a sanitizer still notices, plant an error in a copy of the tree.** This holds for each check
  here. ROADMAP.md has the cases that were tried, under "Sanitizers".
- **On Ubuntu `make sanitize` needs libclang-rt-dev, which `make test` does not.** In the container, first
  run `apt-get install -y --no-install-recommends libclang-rt-dev`.
- **A Mac has what `make sanitize` needs with Homebrew's llvm.** Its 16 KiB pages are no problem. The host's
  machine maps nothing: it copies a frame to the heap's address.

## The ANSI test suite: ansi.yml and `make ansi`

- **The ANSI test suite runs on each pull request and each push to main (issue #381,
  .github/workflows/ansi.yml).** It is one job, `ansi`, and not a check that the ruleset asks for (issue
  #401). Look at it all the same, and read its summary.
- **`make ansi` runs the suite of https://gitlab.common-lisp.net/ansi-test/ansi-test against ClaraOS's
  Lisp.** It says how many of its tests pass: 3,055 of 21,953 with 0.0.93.
- **The suite is not in the repository.** The target fetches it into build/ansi/suite, at the commit that
  the Makefile names (`ANSI_COMMIT`). So the first run needs the network and git. That line is moved by
  hand. In the container `make ansi` needs git too, which the list of CI's packages does not have.
- **SBCL reads and loads the suite first (tools/ansi/suite.lisp).** It says where each form of each file
  begins and ends, and which tests each chapter defines. That list is what ClaraOS is held to, whatever it
  comes to define itself.
- **The Lisp under test is the world as a program on this computer.** It is the program of `make sanitize`,
  without the sanitizers and with tools/host/ansi.c in the place of world.c. It loads boot.lisp, the
  compiler, both again compiled, clos.lisp, pprint.lisp, format.lisp, loop.lisp and a disk with the file
  system. Then it reads the records of a file, and evaluates each as a form at a prompt.
- **tools/ansi/run.py gives each chapter a process, as many at once as the computer has processors.** It
  hands each tools/ansi/rt.lisp, the files that the suite loads before its first chapter, and the chapter's
  own, a form to a record.
- **A chapter that needs what another chapter left on the disk gets the form from `LEFT` in run.py.**
  `streams` gets the form that makes `scratch/` (issue #593).
- **The program is also the quickest way to ask the language something without a boot.** It answers any
  records file:

  ```
  ANSI_RECORDS=<file> build/ansi/clara lisp/boot.lisp lisp/compiler.lisp lisp/clos.lisp lisp/pprint.lisp lisp/format.lisp lisp/loop.lisp tools/ansi/disk.lisp lisp/fat.lisp build/ansi/ansi.img
  ```

  A record is a line with a number and a count of bytes, that many bytes of text, and a newline.
  The file tools/host/ansi.c has what it answers. The program stops without disk.lisp and fat.lisp. Without the
  image it continues with no disk, and says so.
- **`make ansi` makes build/ansi/ansi.img of the suite's directory sandbox/ with tools/mkdisk.py (issue
  #400).** The program gets the image as one more file and keeps it in memory. tools/ansi/disk.lisp stands
  in for the driver, lisp/disk.lisp. The file system above it is the system's own lisp/fat.lisp.
- **A write changes memory, never the image (issue #593).** Each chapter's process begins with the same
  volume, and none finds what another wrote.
- **What lisp/fat.lisp comes to ask of CLARA.DISK must also be in tools/ansi/disk.lisp.** If not, the program
  stops as it starts.
- **rt.lisp runs each test with `/sandbox/` as `*DEFAULT-PATHNAME-DEFAULTS*`.** The suite's own harness
  does the same.
- **rt.lisp stands in for the suite's harness (RT), its test package and its loader, and nothing else.**
  These ask for more of Common Lisp than there is. The file rt.lisp gives the two packages, and a DEFTEST that runs its
  test at once by RT's rule. That rule compares the values of the form under EVAL with the values that the
  test names. Nothing else stands in for anything, and nothing is to.
- **Put a function that the suite's files need and ClaraOS lacks into the language, in lisp/.** A user has it
  there too. Never put it into rt.lisp or run.py, where it would make the count say more than is true.
- **The two exceptions are named at the top of run.py.** A form that only loads a file becomes that file's
  forms. The suite's own HANDLER-CASE and HANDLER-BIND are left out, because they need a package that
  shadows. With SHADOW in the language, that exception goes.
- **A test runs at its definition, and RT runs the tests after the load.** So a test can call a function
  that the suite defines later. `run` keeps each test that ended with an UNDEFINED-FUNCTION (`*again*`).
  `(again)`, the last record of a chapter, runs those tests a second time. The script run.py counts the answer "later"
  as a pass, and lists the tests in summary.md (issue #670).
- **Do not make the second run wider.** With a second run for each failure, OPEN.IO.30 passed because its
  first run made a file. SETF signals an UNDEFINED-FUNCTION for `(setf name)` when a place has no writer, and
  DEFUN.4 needs that. A process that starts again in the middle of a chapter has no second run for the tests
  before it (issue #674).
- **A form has twenty seconds.** Then a thread of rt.lisp's interrupts it as Ctrl-C would. A form that ends
  the program, or that does not come back within a minute, costs its chapter a process. The next process
  continues behind it.
- **What a run found is in build/ansi.**
  - summary.md is the job's summary, with the counts chapter by chapter. It also has what ClaraOS said to the
    largest number of failed tests.
  - results.txt has a line for each test.
  - records.txt has the forms that are no tests and failed. Read them first, because what they define is
    missing for each test after them.
  - chapters/ has what each process got and printed.

  `make ansi ANSI_CHAPTERS="cons strings"` runs those chapters alone.
- **The job fails for a run that does not end, and for a test that passed in main's last good run and fails
  now.** Each run leaves results.txt in an artifact, `ansi-results`. A run that is not on main fetches
  main's and compares with it. Its summary names the tests that pass now and did not, and those that no
  longer do. `make ansi ANSI_AGAINST=<such a file>` does the same by hand.
- **There is no list of tests in the repository, and do not make one.** Main's last run is the list. A pull
  request that takes a test away on purpose says so. Main's run after the merge is what the next one is held
  against.
- **A change to the language says in its pull request what the suite gained.** Its entry in ROADMAP.md gives
  the new count.
- **A run takes 45 seconds on a runner.** Until 0.0.109 it took forty seconds on the Mac and a minute and a
  half on a runner. Nearly all of that went to NCONC of a list with itself, which ClaraOS never came back
  from. It cost ten seconds in each chapter (issue #396).
- **A test near the twenty seconds of a form is a trap.** It passes on a quick machine and runs out of time
  on a slow one. Then the job fails, whatever the pull request changed. SUBTRACT.4 did that while a form had
  ten seconds (issue #430). FORMAT.F.38 did it from 0.0.125 to 0.0.135 (issue #470). It coerces a number
  some 80,000 times, and COERCE asked SUBTYPEP six times for each. Since 0.0.136 COERCE examines the object
  first, and the test takes 1.6 s in the container on the Mac.
- **Before you blame a change for a failed `ansi` job, read the summary's "No longer passing".** Also read
  its list of the slowest tests for one that comes near twenty seconds. One test is slow on each machine:
  GET-UNIVERSAL-TIME.3 waits five seconds for the clock.
- **A test that starts to pass and takes more than 5 s in the container is too slow.** The runner is
  approximately three times slower than the container on the Mac. Make the test quicker before the pull
  request opens. In the first commit for issue #668, SUBTYPEP-COMPLEX.8 took 8.6 s in the container. It ran
  out of its twenty seconds on the runner. It takes 2.2 s to 2.5 s since the second
  commit.
- **A test with random floats is the same kind of trap.** FORMAT.E.26 writes 20 such floats with `~E`. It
  failed in approximately one run in three from 0.0.249 to 0.0.263 (issue #635). To find the failure rate of
  such a test, run its body 300 times in the program from one state of RANDOM.
- **A test that fails on an unlucky draw is drawn again, three draws at most (rt.lisp, `attempt`,
  `flaky-draw-p`, issue #748).** ENCODE-UNIVERSAL-TIME.1 draws a day and a time zone before 1900 began in
  Greenwich about once in seventy runs, which the language refuses. The redraw is narrow: it fires only for
  the exact words of that error, so a real failure still fails. Add a test to `flaky-draw-p` only for a draw
  that the language is right to refuse, never to hide a defect.
- **`tools/ansi/run.py` redraws a test that fails a comparison on an unlucky draw, not only rt.lisp's
  tests that error (`DRAWN_AGAIN`, `redraw`, issue #766).** PRINT.SINGLE-FLOAT.4 draws a whole number
  from -10000000 to 10000000 and wants a fixed print width. `-10000000` prints `-1.0f7`, one character
  wider than the set allows, about one run in a thousand. The printer is right: Common Lisp wants the
  exponent form at 10^7 and above. `run.py` tries such a test again under `ANSI_AGAINST`, only when it
  regressed against main, and keeps the first run's logs. `rt.lisp`'s `flaky-draw-p` redraws only an
  error, so the two mechanisms are not one.
- **A test that fills the heap no longer needs a guard in `run`.** Eight tests ended with a
  STORAGE-CONDITION until 0.0.258, because SUBTYPEP filled the heap (issue #490). Until 0.0.286 the kernel
  refused each long object after a full heap, until the next collection. So the next tests did not get the
  words of their own errors, and `run` in rt.lisp collected after such a test. From 0.0.287 the collector
  runs when a handler has a STORAGE-CONDITION (issue #491).
- **You can start ansi.yml by hand only once it is on main.** Try a change to it before the pull request on a
  branch that has it in the place of sanitizers.yml. Use `-f against=<that branch>` for a run that compares
  with the run before.

## Dependabot

- **Dependabot (.github/dependabot.yml, issue #53) examines the actions of the four workflows every Friday.**
  It opens a pull request, labelled `chore`, when an action has a newer version than the workflow names. The
  workflows name an action by its major version. So the pull request is for the next major version, and the
  releases between run without a pull request (issue #198). CI, the sanitizers and the ANSI tests try a
  newer action of ci.yml, sanitizers.yml and ansi.yml on Dependabot's pull request.
- **A newer action of site.yml first runs in the Website run that the merge starts.** Nothing of that
  workflow can be tried before. Read what the action's release says has changed before the merge, and
  examine that run after it.
- **Anything else with a list of versions that Dependabot reads gets its entry in dependabot.yml in the same
  change.** Examples are a requirements file for the Python tools, a Dockerfile and a submodule.

## The CI container

- **To see a change as CI will before you push it, use a container, with Docker running.** Use a container of
  the Ubuntu release that the runners have, ubuntu:26.04, with the packages from the workflow. Copy the tree
  into it without build/, and run `make test` in it.
- **Check the runners' release in the first lines of a run's log (`Image: ubuntu-26.04`).** `ubuntu-latest`
  moves to the next release some day, so look there before you trust this rule. Another release has another
  QEMU and another firmware: a stall that only the 26.04 firmware has passed in a 24.04 container.
- **Do not share build/ with the container.** Its objects come from another compiler.
- **In zsh a glob that matches no file ends the whole command line before it runs.** A line that begins with
  `rm build/*x*` and goes on to `make test` and a `grep` of its log then shows the log of the run before.
- **Make the container print what a failed boot differed in before it ends, or start it without `--rm`.**
  Print the lines of test.log from the boot's command on, and the end of its build/boot-<name>.log. A boot
  that fails once can pass many times afterwards and leave nothing to read.
