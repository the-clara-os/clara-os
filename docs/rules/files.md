# Rules: Streams and files

This file has the rules for work on this part of ClaraOS: streams, file streams, pathnames, FAT volumes, disks, LOAD, COMPILE-FILE, system construction, time functions, the work kept as text in /home.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Streams and files" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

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
- LOAD is Lisp since boot.lisp defines it, over two functions in C:
  `%load`, the boot files, and `%load-text`, a text with a name. `%load`
  takes a name with `/clara/` before it as well, since those are the files
  of that directory: an application's file is found on a machine with no
  disk to read. A text
  of the evaluator's self-test must not reach the file system (PROBE-FILE,
  DIRECTORY, OPEN with a name that could be there): the texts run again
  with a collection at every safe point, and one lookup would take
  minutes on CI.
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
    the volume changed (`stamp`). After FILE-POSITION moved the place,
    and for `:io`, it sends only the part that it wrote over (item 10
    of its state). A change to lisp/fat.lisp that writes a directory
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
- A stream that reads from other streams is a text stream whose `%more`
  fetches from them (lisp/boot.lisp): a concatenated stream and an echo
  stream. They fetch one character at a time (`%pull`), and the rest of
  a line for READ and READ-LINE, so that what nobody read stays with the
  stream underneath. An echo stream writes in `%read-to`, when a
  character is read, and `end` says how far it has written. A function
  that reads goes through `%more`, `%read-to` and `%in-reach`, and asks
  no stream for its kind. A new kind of stream gets a row among the
  classes of lisp/clos.lisp.
