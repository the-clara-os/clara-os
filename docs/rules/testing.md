# Rules: Tests and CI

This file has the rules for work on this part of ClaraOS: `make test`, the sessions of tools/boottest.sh, the host tests, the sanitizers, the ANSI test suite, planted errors, CI workflows and their limits, timings, QEMU.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Tests and CI" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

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
- A session can wait for the kernel to say something before it goes on:
  `^W pattern`, for a kernel that will say nothing more by itself, a panic
  for one, which `PANICS=1` allows the boot once. `^M system_reset` after
  it starts the machine again the hard way.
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
- An entry of tools/language.txt does not call SVREF. The boot that
  types the file starts from the world that tools/session.txt saved,
  and that session defines an SVREF of its own. A check of SVREF goes
  into tools/session.txt, before that definition. An entry there has
  no `~E` and no `~G` of a float. The SBCL of the CI container (2.6.0)
  writes `~E` of 1.5d0 as `1.4999999999999997e+0`. Such a form goes
  into tools/format.txt, with a number that the two versions of SBCL
  write the same (2.5d0). Run `make host-test` in the container before
  a pull request that adds a float to a transcript.
- SBCL loads lisp/compiler.lisp, lisp/clos.lisp and lisp/format.lisp
  in the host tests. A call there of a function of this system's
  COMMON-LISP package, such as `cl::%own-place-p`, is behind `#+clara`:
  the package lock of SBCL refuses the name.
- tools/boottest.sh does not build. `make all` in the tree comes
  before a boot by hand, or the boot answers with the kernel of the
  last build.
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
