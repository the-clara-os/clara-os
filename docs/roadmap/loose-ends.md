# Loose ends of the milestones

These items were in ROADMAP.md until 0.0.350. From 2026-11-22, open work is an issue of the repository. An item of this file becomes an issue when someone starts work on it.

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
  0.0.31 ("Releases at claraos.org", under the infrastructure that is done),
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

Releases at claraos.org, what the work left:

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
  memory. "A fix for restarts that hang on x86_64", above and below.)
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
  methods for (#299; there since 0.0.183 for classes, "Metaclasses", and what is left of it is #565, #566, #567 and #568). The
  half that asks was #72, and is there since
  0.0.76, in the package CLARA.MOP ("Metaobject protocol readers (CLARA.MOP)", above);
  what that half still lacks is #300. A class that is named as a kind
  of another has to find that one there: a class is not defined before
  the classes above it. `:documentation` of a slot is read and
  forgotten, and `:type` is kept and held against nothing; there is no
  `documentation` and no `describe`, which is #270. The other ways of putting methods together, and
  `:argument-precedence-order`, were #68, and are there since 0.0.71
  ("Method combinations", above). `change-class`,
  `update-instance-for-redefined-class` for a program to say what
  becomes of an instance, and `make-instances-obsolete` were #69, and
  are there since 0.0.72 ("CHANGE-CLASS",
  above). A function `(setf name)` that is no generic function, by
  DEFUN, FLET or LABELS, and such a name for FUNCTION and FBOUNDP, were
  #70, and are there since 0.0.73 ("SETF functions", above).
- The keywords of a call were not held against the methods. The standard
  has a generic function refuse a keyword that none of the methods which
  fit takes; here only MAKE-INSTANCE and REINITIALIZE-INSTANCE did that,
  for the keywords that fill slots and the ones that the methods of
  INITIALIZE-INSTANCE and SHARED-INITIALIZE take. Every method is made to
  take any keyword, as the standard has it, so a keyword that was typed
  wrongly in a call of some other generic function was passed over in
  silence where SBCL fails. That was #71, and since 0.0.75 such a call
  is refused ("Keyword checks for generic function calls", above). Whether the parameters
  of a method fit the generic function's is still asked by their number
  alone: #298.
- DEFGENERIC gave back what the generic function is, an object that
  could not be called, beside the function `#'area`, an ordinary one to
  CLASS-OF. That was #66, and since 0.0.69 the two are one, as in Common
  Lisp ("DEFGENERIC returns a function", above). What takes or gives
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
  ("PRINT-OBJECT and `:report` for conditions", above). A method was not told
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
  integer is FIXNUM, below INTEGER, as in SBCL ("The class FIXNUM", above). The class BIGNUM beside it is there since 0.0.158,
  with the integers that are of it ("Bignums", above): that was #265. And a DEFMETHOD made a generic function of
  an ordinary function of the user's own without a word, where the
  standard has it refused, and only a function of the system's was
  refused here. That was #75, and since 0.0.74 the method is refused
  until FMAKUNBOUND has taken the function away ("DEFMETHOD refuses the name of an ordinary function", above).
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

The restarts that hang on x86_64, what finding the cause took:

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
  "Find in Emma" above, with the issues for each). A file is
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
  its cursor since 0.0.79 ("A cursor in the REPL's line").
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
  it is ("Pathnames" and "Byte streams and FILE-POSITION", above). What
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
  (All of these are here since 0.0.152 and 0.0.153: "READ-CHAR, PEEK-CHAR and READ on streams" above.)
  `*query-io*` is there since 0.0.91 ("`*QUERY-IO*`"
  above), as the stream of the terminal itself. Everything that prints
  makes a string first, and
  a string stream keeps every string it was given until it is asked for
  them. DEFINE-CONDITION takes `:report` since 0.0.77 ("PRINT-OBJECT and `:report` for conditions", above), and what it says is made when the condition is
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
  since 0.0.156 and `(declare (special ...))` since 0.0.157 ("`&environment` in the lambda list of a macro" above). Hash tables are there
  since 0.0.98, but for what says how large one is (#425, there since 0.0.196). What is
  simply not there (`macro-function` is there since 0.0.149, `progv`
  since 0.0.157 and pathnames since 0.0.177): the
  functions on strings beyond `make-string`,
  `string=`, `string-equal`, `string-lessp`, `subseq`, `string-upcase`
  and `string-downcase`, and since 0.0.89 STRING-TRIM and its two
  relations ("STRING-TRIM, STRING-LEFT-TRIM and STRING-RIGHT-TRIM" above), and since 0.0.97 the
  twelve comparisons of strings, each with a part of either string
  ("STRING< and the other string comparisons" above). `string-upcase` and `string-downcase` take no
  `:start` and `:end`, and they, `char-upcase` and `char-downcase` know
  the letters of ASCII (issue #205). What kind of character a character
  is can be asked since 0.0.90, with the nine functions from
  ALPHA-CHAR-P to DIGIT-CHAR ("ALPHA-CHAR-P, DIGIT-CHAR-P and the other character predicates"
  above), of the letters and the digits of ASCII (issue #382);
  CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR are there since
  0.0.170. MAKE-STRING takes `:initial-element` and
  refuses `:element-type`, and MAKE-ARRAY a length or a list of one,
  `:initial-element`, and since 0.0.105 `:fill-pointer` and
  `:adjustable` ("Fill pointers and adjustable vectors" above; `:initial-contents`,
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
  PARSE-INTEGER is there since 0.0.92 ("PARSE-INTEGER"
  above), of the digits of ASCII (issue #382), and Y-OR-N-P and
  YES-OR-NO-P since 0.0.93 ("Y-OR-N-P and YES-OR-NO-P" above).
  The functions on sequences take a list, a string or a vector since
  0.0.81 ("REMOVE, REDUCE, SORT and six more take strings and vectors" above), and
  CONCATENATE joins any of them since 0.0.146 ("CONCATENATE joins
  sequences of any kind" above). FIND, POSITION and COUNT, each with its -IF and its
  -IF-NOT, and SEARCH have all their keyword arguments since 0.0.82,
  REDUCE all five since 0.0.106, and REMOVE with its two since 0.0.127,
  which brought the functions that were not there, each with all of
  its own: ELT, COPY-SEQ, FILL, REPLACE, MISMATCH, the SUBSTITUTEs, the
  DELETEs, REMOVE-DUPLICATES, STABLE-SORT and MERGE ("ELT, FILL, REPLACE, SUBSTITUTE, MERGE and the other missing sequence functions" above). MAKE-SEQUENCE is there since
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
  release: "A fix for restarts that hang on x86_64"). The stress boot, a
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

- An integer is as long as it needs to be since 0.0.158 ("Bignums" above): a fixnum of 63 bits, or a bignum
  in the heap. A division of two integers that does not come out even
  is a ratio since 0.0.159 ("Ratios" above). Floats are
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
