# Rules: Streams and files

This part of ClaraOS is streams and files. It covers file streams, pathnames, FAT volumes, disks, LOAD,
COMPILE-FILE, system construction, the time functions, and the work that `/home` keeps as text.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Streams and files" of `DESIGN.md` has the decisions.

## Disks: `lisp/disk.lisp`

- **`lisp/disk.lisp` is the driver for virtio disks and for USB disks.** It moves sectors of 512 bytes into
  and out of page frames, one request at a time. The USB side is under "Disks of USB" in this file.
- **Never give up a request that a device has (`ask`, issue #174).** `ask` makes the request and waits for
  its answer in the cleanup of an UNWIND-PROTECT, where a thread is neither stopped nor interrupted. The
  device writes into memory that the thread gives back as it leaves. The next request takes an answer
  that nobody took for its own. Each other thing that hands a device memory and waits does the same, as
  `clara.usb:in-turn` does.
- **The boot tests this, not the host tests.** Under SBCL a cleanup can be cut short. So the test is a step
  of `tools/session.txt`. It stops and interrupts a thread at the moment when the queue has a request with
  no answer.

## FAT volumes: `lisp/fat.lisp`

- **`lisp/fat.lisp` reads FAT volumes and hands the language its functions with `clara:provide-files`.**
  OPEN, LOAD, PROBE-FILE and DIRECTORY are in `lisp/boot.lisp` and ask those functions. The list is
  `%files` (see "Files since 0.0.200").
- **Give back on every way out what you took from `clara.unsafe:allocate-memory`.** Use UNWIND-PROTECT.
  Hold the volume's lock to look at a volume's table.
- **Take the volume of a name from `the-volume`, and hand it the name.** A name can say its volume (see
  "Volumes"). For a name that does not, `the-volume` gives `clara.fat:*volume*`, and only when START found
  it. A user binds that variable to a second volume. A saved world can hold a volume of an earlier start,
  with a disk and a page frame that are no longer its own.

## Disks of the host tests: `add-disk`, `make-fat-volume`

- **`add-disk` makes a disk of a vector of bytes.** It can fail, take its time, lose its interrupt or say
  nothing. It fails the run when it is asked in the wrong way, or given memory that was not handed out.
  With `vdev-watch` it also fails the run when it is asked without a lock.
- **`make-fat-volume` lays a tree of files out as a volume of any kind.** Its files can be in pieces, back
  to front, or wrong in the ways that its options say. `make-disk` puts volumes behind a table of
  partitions. Add a new case of what a disk can hold as a row or an option there.
- **`clara.host:allocated-pages` before and after says whether page frames were kept.**

## Disks of the boots: `build/scratch-<name>.img`, `DISK=`

- **The boot volume of a boot is a real disk, and the session writes files to it.** The disk for writing
  sectors that are nobody's is the last one, `build/scratch-<name>.img`. `tools/boottest.sh` makes it anew
  for every boot.
- **`DISK=file tools/boottest.sh <arch>` boots a copy of that disk.** So the file itself is never written
  to. `DISK=build/claraos.img` is the image that `make image` makes: a GUID partition table and a volume of
  the kind 32. Both sessions must pass there as well. The Mac puts `._` files beside the others, so a session
  shows a file or a pattern, not a whole directory.

## Writing files: `with-table`, `inspect-volume`

- **Write a file in an order that a machine can stop in at any moment.** First write its bytes into free
  clusters, then the table in every copy, then the entry in its directory. Only then give back the
  clusters of the file that was there before.
- **Change the table only inside `with-table`, with the volume's lock.** `with-table` takes what is held of
  the table to the disk at the end, and lets go of it when something fails.
- **The host's own checker looks at the volume after every boot.** `tools/boottest.sh` runs fsck_msdos on
  the Mac and fsck.fat on Linux.
- **Give a new way of writing a round in `inspect-volume`.** That host test reads a volume's bytes without
  the file system and says what is out of order. The test of a disk that stops at each request in turn
  says whether the order still holds.
- **Dirt that a test puts on a volume must not look like the name of a volume.** That is bit 3 of the byte
  at 11. A directory is read past such entries.

## LOAD: `%load`, `%load-text`

- **LOAD is Lisp, defined in `boot.lisp` over two functions in C.** They are `%load`, for the boot files,
  and `%load-text`, for a text with a name. `%load` also takes a name with `/clara/` before it, since those
  are the files of that directory. So a machine with no disk to read finds an application's file.
- **A text of the evaluator's self-test must not reach the file system.** This covers PROBE-FILE, DIRECTORY,
  and OPEN with a name that could be there. The texts run again in the GC stress boot, and there one
  lookup would take minutes on CI. PROBE-FILE, TRUENAME and OPEN refuse a wild name before they ask it.
  That is how the self-test holds their FILE-ERROR.

## Work kept as text: `record`, `load-home`, `/home/defined.lisp`

- **A REPL calls `clara.repl:*record*` with each typed form that went well.** It passes the text
  and the name of the package that it was read in. `clara.system::record` writes the forms that define
  something (`defining-p`) into `/home/defined.lisp`. That file is on the volume that the machine started
  from. The files are `lisp/system.lisp` and `lisp/repl.lisp`.
- **A world that this start made from the files loads `/home/init.lisp`, then that file, then
  `/home/settings.lisp`.** The list is `*home-files*`. It loads them a form at a time (`load-home`, from
  `settle`), each file in a thread that gets `*patience*`. So what a session defines at the top of a line
  goes to the disk of its boot. Every later boot that makes a world from that disk loads it: the upgrade
  boots and the stress boot.
- **`/home/settings.lisp` keeps what is set, and the system writes it whole (Julio's issues #218 and #108).**
  `keep-settings` writes it after a form that went well at a prompt, after a change in Settings or a move
  of the list, in `finish` and in `save-world`. It writes only when `settings-text` differs from
  `*settings-said*`, so a text that you write into the file stays until the world sets something.
- **The last form of `/home/settings.lisp` is `(clara.windows::arrange ...)` when the list was moved.** A
  resumed world takes the forms that it does not have (`catch-up`), as for `defined.lisp`.
- **Each text of `/home/settings.lisp` is read back before it goes into the file.** `setting-text-list`
  binds `*print-readably*` to NIL, because under SBCL a base string otherwise prints as `#A(...)`.
- **Pass over a form that cannot be read, by itself, wherever a text is gone through.** This covers
  `load-forms`, and `records` for `note`, `forget` and `pieces`. The reader says where the form ends
  (`end-of-unread`, READ-FROM-STRING with `*READ-SUPPRESS*`). Each new reader of such a text does the same.
  If not, a form that names a missing package costs the forms behind it again (Julio's issue #452).
- **Try again what was passed over when the rest of the file is loaded (`try-again`).** Read each form in
  its own package. See issues #269 and #475, and `DESIGN.md` has what was decided.
- **Evaluate a failed form again only when what was missing is there now.** Its condition must name what
  was missing (`wanting`, `arrived-p`, `ready-p`). That is a function, the value of a variable, a class, a
  type, a method combination, a structure, a type of condition or a package. A form that was not
  evaluated is read again in every round: one that cannot be read, and one whose package is not there. So
  a form that fails with an error of its own is evaluated once, and a form that waited for a name twice.
- **An error that says that a named thing is not there is a CELL-ERROR that keeps the name.** These are
  `missing` in `lisp/clos.lisp`, its twin in `lisp/host/objects.lisp`, and two errors in `lisp/boot.lisp`.
  `clara.clos::there-p` knows each kind of name. Send a new error of that kind through `missing` and give
  it a line in `there-p`. If not, the loader does not try its form again.
- **The report has what failed in the end, with the reason that it had last.** `tools/upgrade.txt` writes an
  `init.lisp` with a form before what it needs, and with one that cannot be read. `UPGRADED` has its lines.
- **A form takes the place of an earlier one with the same key (`key-of`).** The key is its first two words.
  For a DEFMETHOD it also has the words before the parameters and what each parameter is for. The methods
  of a generic function are so many definitions. So `tools/upgrade.txt` asks the remade world for all
  three of the methods that `tools/session.txt` types.
- **Type inside a PROGN each form of `tools/session.txt` that must not come back that way.** Such a form
  starts a thread, or redefines a function of the language.
- **Ask with `EXPECT=` for what a new world says of the text.** Those are the lines that begin with `home:`
  (`UPGRADED` in the Makefile).
- **Only add to the form of `defined.lisp`.** Every later system reads it, as it reads the manifest. It has
  forms, comments and `(cl:in-package "NAME")` lines, and nothing else.
- **The system reads `defined.lisp` with the standard reader, whatever a prompt has set.** That is
  `as-written` with `own`, and CLARA:WITH-STANDARD-READER (issues #509 and #510). Each reader of
  `defined.lisp` passes `own` (`own-p`). The system reads `init.lisp` as LOAD reads a file.
- **`record` writes a text as typed only when the standard reader gives the same form (`same-reading-p`).**
  If not, it writes the form as the printer writes it inside WITH-STANDARD-IO-SYNTAX (`kept`).
- **`note` puts a line before a form that needs the package of an application.** The line is
  `(clara.windows:load-application "NAME")` (`needs`, `needing`, issue #472). `taken-back` takes the line
  out for a REMOVE-APPLICATION.
- **A load of a file for the system wraps LOAD in CLARA:WITH-STANDARD-READER.** It also binds `*PACKAGE*` to
  COMMON-LISP-USER. `loaded-function` in `lisp/windows.lisp` and `bring` in `lisp/parker.lisp` do so.
- **You cannot test a readtable case under SBCL through CLARA:READ-AS-WRITTEN.** It binds its own readtable
  there. So `tools/upgrade.txt` types a definition under `:preserve` at a kernel.
- **Look at a text of `/home` with CLARA:READ-AS-WRITTEN, which evaluates nothing.** `records`, `note` and
  `load-forms` do. A form after `#.` in a definition runs when the definition is evaluated (`as-read`).
  Each other reader that looks at a text of `/home` reads it so.
- **A REPL reads with CLARA:READ-TYPED and keeps the reader's cons beside the text still to read.**
  This is `given` in `answer-lines` and in `debugger`. Whatever drops that text drops the cons with it.
- **`answer-lines` handles a SERIOUS-CONDITION around a full turn, with the read of the line (0.0.244).** A
  Ctrl-C that comes while the REPL reads does not leave the REPL.
- **READ-FROM-STRING says that it stopped behind the blank after a form.** So a piece that is cut out there
  has the blank (`form-end`, `trimmed`). `%READ-FROM-STRING` takes two arguments from a world that an older
  kernel saved, and answers those as it did.
- **A world is saved on the volume that the machine started from, whatever `clara.fat:*volume*` holds.**
  See `clara.fat:*image-volume*`.
- **In the host tests, a test that types definitions sets the start to `:resumed t`.** A world that was made
  loads them in a thread, and SBCL then warns that a function is defined a second time. `home-tree` gives a
  machine a `/home`, and `one-disk` gives a machine one disk.

## The disk of `tools/run.sh`: `tools/mkdisk.py`

- **Without `DISK=`, `tools/run.sh` keeps the machine's disk.** `python3 tools/mkdisk.py --systems <disk>`
  says which systems are on it. When the build's system is not there, the build goes along as
  `build/upgrade-<arch>.img`, a disk with `/clara/at-once` on it.
- **`tools/run.sh` never deletes anything of the machine's.** It puts aside a disk with no system that has
  a directory, one from before 0.0.26, under a name that it says (`-old`). It does the same with the disk
  when `FRESH=1` asks for a new one (`-before`).
- **The disk is `SIZE` MiB, 1024 unless that says otherwise.** `tools/mkdisk.py --size` makes a volume of
  the kind 32. It has the clusters that the overview's table gives such a size, eight sectors from 260 MiB
  on. A smaller disk is first made again that large, with its files, and the smaller one is put aside too
  (`-small`). `tools/mkdisk.py --grow` does that, then reads the new disk back and holds it against the old
  one. `SIZE=` leaves a disk as it is.
- **`tools/mkdisk.py` holds only the tables and the files of a volume in memory.** It reads a disk in place,
  so a disk that is mostly room costs what its files do. The disks of the tests are the same bytes as
  before. After a change there, `cmp` must say so of all nine kinds.
- **Try a change to `tools/run.sh` by hand, in a worktree of its own.** No boot of `make test` goes through
  its own disk. Run it twice with the same build, and once with another (a line added to a file of `lisp/`
  and taken out again). Run it with `FRESH=1`, with a disk of the old kind, and with a small one (`SIZE=`
  makes one). The small one must come back larger, with every file.
- **Five boots of `make test` start from disks that `--grow` made of the first sessions' disks.** They are
  300 MiB (`GROWN` in the Makefile). Three test such a disk: the resumed boot on AArch64, and the boots
  with UTM's devices on x86_64 and on the gic2 machine. Two need the room: aarch64-trial and x86_64-upgrade.

## Questions and the integer in a string: `%ask`, PARSE-INTEGER

- **`*TERMINAL-IO*` holds the stream of the terminal that a thread is at.** It has since 0.0.153, and
  `*QUERY-IO*` held it before. Now `*QUERY-IO*` is a synonym stream for it, where a question is written and
  its answer read. Julio's issues #222, #233 and #234, and `DESIGN.md` has what was decided.
- **Bind `*TERMINAL-IO*` wherever you bind `*STANDARD-OUTPUT*` and `*STANDARD-INPUT*`.** `lisp/console.lisp`
  puts its stream into `*TERMINAL-IO*` in `start`, beside those two. The REPL of `lisp/terminal.lisp` binds
  it to its window's stream. Each new place that runs a REPL does the same, or what a form asks there
  is asked on the console. Under SBCL, a file of the world that reads from it reads SBCL's own terminal
  unless it is bound. So a test binds `*TERMINAL-IO*` wherever it binds the other two.
- **Keep the definitions of `%ask` and of PARSE-INTEGER together, in their order.** Y-OR-N-P and
  YES-OR-NO-P are one function, `%ask`, in `lisp/boot.lisp` under "Streams". PARSE-INTEGER stands under
  "Characters, strings and vectors" with `%past-blanks`. SBCL's own functions are the second opinion on all
  three at every run ("The integer in a string" and "Questions" in `lisp/host/tests.lisp`).
- **The host tests read these groups out of `lisp/boot.lisp` by their lines.** They read from the line
  `(defun %past-blanks ` to the empty line after `(defun parse-integer `, with `%part-end`. They read from
  `(defun %ask ` to the empty line after `(defun yes-or-no-p `. Each group goes into a package of its own,
  and both sides get the same random calls. A function of the substrate that one of them comes to call gets
  a stand-in there, as `%make-condition` has.
- **The package shadows PARSE-INTEGER alone.** An integer is as long as its digits make it on both sides.
  The random calls must reach an integer that no fixnum holds at every run.
- **What the two questions write is SBCL's, to the character, but for the bell before YES-OR-NO-P.** So
  change a word there against SBCL. The terminal of SBCL's side gives a character at a time. It lets go of the
  rest of a line (`typed-lines`), as the real one does.
- **The evaluator's texts of questions are few on purpose.** They ask through a stream that keeps what is
  asked and gives the lines of a string (`asking`). In the GC stress boot, a first call of PARSE-INTEGER is
  some two hundred collections. A question asked twice is nearly six hundred, most of them the calls of a
  WRITE-STRING. A question that comes to the end of its input is 450 more for its END-OF-FILE alone, so no
  text has one.
- **A session answers a question with `^A`, and the manual with `<kbd class="answer">`.** The manual's rule
  is in `website.md`.

## Streams: `%STREAM`, `%input`, `%output`

- **`%STREAM` has twelve slots, and `kernel/lisp/print.c` reads the ninth and the tenth, `kind` and `of`.**
  `%STREAM` is in `lisp/boot.lisp`, "Streams". `print.c` writes a stream as `#<KIND {address}>`. A new slot, or one that
  moves, changes both files. Julio's issues #390 and #389, and `DESIGN.md`, "Streams that give characters
  and forms".
- **`of` holds more than the streams that a stream stands for.** A stream that OPEN made keeps a vector of
  eleven there (see "Bytes and the place of a stream"). A string stream that reads keeps the place where it began.
  One that writes to a string with a fill pointer keeps that string. FILE-POSITION reads all three. The
  printer writes `of` only when it is a symbol.
- **Begin each function that reads or writes with `%input` or `%output`.** They follow synonym and two-way
  streams to the stream that reads or writes (`%leads-to`). A new function for streams begins the same way.
- **Keep `%output`, `%input`, WRITE-STRING and FORMAT lean.** Every written string goes through them. One call
  more in one of them is one collection more for each string in the GC stress boot. One `eq` in FORMAT was
  600 collections in one text. Tell NIL from T there with `if`.
- **READ hands the reader a part of the stream's text (`%read`).** `%read` stands behind HANDLER-BIND in
  `lisp/boot.lisp`, because it binds a handler. `%READ-FROM-STRING` takes a sixth argument for it. With that
  argument, a text that stops short gives NIL and that argument, and signals nothing. A seventh names the
  stream, which the reader's condition keeps (STREAM-ERROR-STREAM).
- **READ's part end is `%text-part-end`, not `%part-end`.** `%part-end` is PARSE-INTEGER's, and the host
  tests read it.
- **Call CLEAR-INPUT before you read a line at a terminal.** The REPL, the debugger and `%ask` do. Each
  other reader of a line at a terminal does the same, or it takes what a form left unread.
- **The host tests run under `sbcl --script`.** There
  `*DEBUG-IO*` is a two-way stream of SBCL's standard input and standard error. `*ERROR-OUTPUT*` is
  standard error. Neither leads to `*TERMINAL-IO*` as at an SBCL prompt. So a host test of the debugger
  binds `*DEBUG-IO*` to `(make-synonym-stream '*terminal-io*)` beside the other three. A test that calls
  `clara.console:start` binds `*TERMINAL-IO*`, which `start` sets.
- **The evaluator's world has `lisp/boot.lisp` alone, where STREAM and SATISFIES are not exported.** A text
  of `evaluations` that prints one of them prints `COMMON-LISP::STREAM` there. It prints `STREAM` once
  `lisp/clos.lisp` is loaded. Such a text asks for the datum instead, or goes into `compilations`.
- **Put the texts about streams in `compilations` (`kernel/lisp/lisp.c`).** Four texts of 0.0.146 to
  0.0.151 are there, and a comment there says why. A text of `evaluations` costs the GC stress boot a
  collection for every call, some thousand for a text of that size. A text of `compilations` runs only in
  the two compiled passes, which stop at 200 and at 50 collections a text. A new text that only calls
  functions of `lisp/boot.lisp` goes there.
- **Count before a text goes into `evaluations`.** Use the program of `make sanitize` with a line in
  `eval_texts` that writes each text's collections. With 0.0.151, the sanitized kernel's stress boot took
  2,411 s of the 2,700 that it had on CI. It took 2,126 s on main the same day. The limit is 4,500 since #506.
  The boot costs the collections times the heap that `lisp/boot.lisp` leaves. The heap grows with every
  definition in the file.
- **Set a two-way custom `%stream`'s read lambda after `make-%stream` makes it.** Its read lambda can
  refer to the stream itself, to mark its own line fresh, so set it with `(setf (%stream-read stream)
  ...)` afterward. DRIBBLE's `talk` stream does this for `*DEBUG-IO*` (issue #758).

## The files of the world: `world` in `lisp.c`

- **Each other file in `lisp/` is the world, and each must load under SBCL as it stands.** Use the subset of
  Common Lisp that the evaluator has. Give no name of Common Lisp a new meaning (LISTEN is one). Reach the
  substrate only through CLARA and CLARA.UNSAFE.
- **The kernel loads them in the order of `world` in `lisp.c`.** First come the compiler, native, and the
  file of the machine's own processor. That file is arm64.lisp or x86-64.lisp, whose name is the machine's
  in `*features*`. Then come clos, format, console, draw, pci, virtio, usb, input and disk. Then
  come fat, type, random, net, hda, sound, syntax and repl. Last come windows, terminal, system, tls and
  parker. clos is the exception to the load under SBCL (see "The file lisp/clos.lisp under SBCL" in
  `objects.md`).
- **Put a new file into `world` and into `lisp/host/tests.lisp`, which loads the same files.** Put what its
  package exports into a list of names in the manual, or `make site` stops. A file that is an application
  is not in `world`, and the launcher loads it.
- **`lisp_main` looks first for each file that it starts and that a world can be without.** Such a world is
  one that an older kernel saved. `lisp_main` does so for CLARA.DRAW. A function in C that the files call goes on taking the
  arguments that it took, because such a world calls it the old way. EXPAND-BITS-32 has a ninth argument
  that it can do without.
- **What the files print as they start is part of the boot report.** A line of it stays under 100 characters
  too.
- **Test the logic of a file in the host tests.** Their machine is the one that `lisp/host/clara.lisp` makes
  up. There a device is a function put at an address or at a port, and a test looks at the bytes and the
  pixels. A boot only says that the interpreter runs the file.
- **To type at the console by hand, bytes and all, run `tools/run.sh` with `SERIAL=stdio` from a script.**
  Write to its standard input.

## Disks of USB: "Disks of USB" in `lisp/disk.lisp`

- **A disk of USB is a second kind of disk behind the four functions of the first.** `ask` hands a request
  to `usb-ask`, which runs in the controller's turn. A failed command is followed by the command that asks
  why, before the disk is told anything else. A disk that says that it is new or not ready yet is asked
  again (`usb-command`).
- **`lisp/disk.lisp` passes the fourth argument of `take-devices`.** That says that it takes devices
  itself, since it looks through the devices in its START. Without it, the second start of a world opened
  every disk twice.
- **`lisp/fat.lisp` hears of a disk that comes or goes while the machine runs (`*arrival*`, `*departure*`).**
  It adds the disk's volumes behind the others, or takes them out. It takes no lock to take them out,
  because it is called in the thread that a request of the disk waits for.

## The time of day: "The time of day" in `lisp/boot.lisp`

- **SBCL's DECODE-UNIVERSAL-TIME is the second opinion.** SBCL never loads that file. The host tests read the
  DEFUN out of the file into a package where the name is another symbol. They give both the same times and
  time zones. So the definition begins at the start of a line, ends at an empty one, and calls nothing that
  only this file has.
- **A file of the world always hands the time zone over.** Under SBCL, `clara:*time-zone*` is the
  stand-in's, and SBCL's own function knows nothing of it. So write `(decode-universal-time time
  clara:*time-zone*)`.
- **A text of `evaluations` binds `clara:*time-zone*` and does not read the world's.** `(cl::%self-test)` is
  typed in worlds where somebody has set it.
- **The account of a world that leaves always has the time zone.** That is `(:time-zone n)`, from `stand` in
  `lisp/system.lisp`. So the tests of the account write that line out.

## Volumes: `the-volume`, `volume-prefix`, `clara:copy-file`

- **A name that begins with a number and a colon, as `"2:/mine.lisp"`, is on the volume of that number.**
  The count starts from 1, in the order of `(clara.fat:volumes)`. Each other name is on
  `clara.fat:*volume*`, as it always was. Julio's issue #52, and `DESIGN.md` has what was decided.
- **Only `lisp/fat.lisp` reads the volume part of a name (`volume-prefix`).** `name-parts` passes over it.
  Each function there that takes a name hands it to `the-volume`, and a new one does too.
- **Only `names` gives NIL for a volume that is not there.** That makes PROBE-FILE and DIRECTORY say that
  there is no such file. Everything else gives an error that says which volumes there are.
- **`lisp/boot.lisp` takes a name apart at its slashes and knows nothing of volumes.** The exception is
  `%volume-named`: the first directory of a volume is in no directory.
- **`clara:volumes` and `clara:copy-file` are for what Common Lisp has no word for.** The file system hands
  them over with the rest (`provide-files :copy :volumes`, thirteen functions with `:remove`). Programs
  read what `volumes` says of a volume, so only add to it.
- **`copy-file` copies a piece at a time, and writes in the order of `put-file`.** `copy-clusters` reads some
  clusters into page frames and writes them, and `put-file` then writes the table and the entry (issue
  #193). So it is no new way of writing. It refuses two names that lead to one entry, however they are spelt
  (`same-file-p`). A move to another volume is a copy and then a delete. A file that was moved onto itself
  would be gone.
- **Take two volume locks only through `with-two-volumes`, in the order of `*numbered*`.** `copy-file` holds
  the locks of both volumes for the whole copy, so two copies the two ways cannot wait for each other.
  `put-file` with HELD does not take the lock: call it so only inside a held lock.
- **A label names a volume only through `volume-prefix` and `numbered-volume`.** A name that the system
  gives back says the number: `%volume-named` in lisp/boot.lisp turns a label into the first directory of its
  volume (issue #187).
- **The boot report says the label as it is on the volume, in quotes.** `take-disk` in lisp/fat.lisp adds
  ` "LABEL"` to the old line, and a volume without a label writes the old line. Do not make that line say
  whether the volume answers to the label, because a later disk can change that (issue #722).
- **A line of the boot report with a label of 11 characters has 92 to 99 characters.** That is under the 100
  of the boot report. No label part fits in 83 characters, because the rest of the line is 78 for a virtio
  disk and 83 or 85 for a USB stick.
- **`clara:copy-directory` notes each thing that it made in `made`, and a copy that stops takes only those
  away.** A new step that makes something must add it there, or a copy that stops leaves it (issue #723).
- **`clara:copy-directory` notes a directory only when the call that made it says so.** That call is
  `need-directory` of lisp/fat.lisp, through `(nth 9 cl::%files)`. Do not put a look before the call in its
  place, because a directory that another thread made meanwhile would then go.
- **An internal CLARA variable that `lisp/host/clara.lisp` shares needs a named exception in the
  consistency check, not a %-rename.** `lisp/host/tests.lisp` fails a non-% name in CLARA that is not
  external there. `*NEED-DIRECTORY*` and `*REMOVE-DIRECTORY*` keep the names the issue gives them, through
  a two-name whitelist in the check. That lets `clara:copy-directory` of the kernel share the two variables
  with the host copy (issue #738).
- **A file system that gives `clara:provide-files` no `:remove` cannot clean up a directory copy.** The
  caller then gets `... A part of the copy stays in ...`.
- **The boots try `clara:volumes` and `clara:copy-file`, because SBCL never loads `lisp/boot.lisp`.** The
  trials are `tools/volumes.txt` and the manual's section on a disk of one's own. Under SBCL
  `clara:copy-file` copies a file of the host's. `clara:volumes` says what a test told it
  (`clara.host:set-volumes`).
- **The tests of the file system have two volumes on one disk (`two-volumes`, `volume-holds`, `held`).**
- **A machine that `make run-*` gave a newer build has that build's disk as one more volume.** That volume
  cannot be written: `the disk ... cannot be written`.

## RENAME-FILE: `clara.fat:move-file`

- **RENAME-FILE (`lisp/boot.lisp`) asks `:rename`, the eighth function of CLARA:PROVIDE-FILES.** That
  function is `clara.fat:move-file`.
- **RENAME-FILE merges the new name with the old one first (MERGE-PATHNAMES).** So a new name without a type
  keeps the old type. A caller that wants no type says `:type :unspecific`, as Jaid's `rename` does.
- **MOVE-FILE writes the new entry before it deletes the old one. Keep that order.** A machine that stops
  between the two has the file under both names.
- **A directory that goes into another directory: the new entry, then `..`, then the old entry goes.** Keep
  that order (`set-parent`, issue #528). A test of a move of a directory reads `inspect-volume`, which
  checks `..`.
- **A root of the kind 32 is a file.** It grows by a cluster when a rename needs more entries than are free,
  and it keeps the cluster. The host test of the free bytes says so.
- **`tools/session.txt` asks RENAME-FILE on each machine of `make test`.** Those machines have volumes of the
  kinds 12, 16 and 32. `tools/volumes.txt` asks it across two volumes. `tools/boottest.sh` checks the
  volume after each session.

## Pathnames: `%pathname-of`, `%made-pathname`, `%file-name`

- **PATHNAME is a structure of eight slots.** It is in `lisp/boot.lisp`, "Pathnames". The slots are the six
  parts, the namestring, and whether the namestring reads back as the same pathname. Issue #423, and
  "Pathnames" in `DESIGN.md` has what Julio decided.
- **Three places in C know PATHNAME by its name and its length, so a new slot changes all three.**
  `print_structure` (`kernel/lisp/print.c`) writes `#P` and the seventh slot. It refuses under
  `*PRINT-READABLY*` when the eighth is NIL. `read_sharp` (`kernel/lisp/read.c`) calls PATHNAME for `#P`.
  `is_pathname` (`kernel/lisp/builtin.c`) is what EQUAL, EQUALP and the hash ask.
- **Make a pathname with `%pathname-of` or `%made-pathname`, never with `%new-pathname`.** Use
  `%pathname-of` when its parts come from a string. Use `%made-pathname` when a program gives them, as
  MAKE-PATHNAME and MERGE-PATHNAMES do. Both work the namestring out, and the second holds it against the
  parts. Change no pathname afterwards.
- **A function that takes the name of a file calls `%file-name` on it first.** That gives the string for the
  file system, of a string, a pathname or a stream that OPEN made. It merges it with
  `*DEFAULT-PATHNAME-DEFAULTS*` once that is bound. A function that answers with the name of a file answers
  with `(pathname name)`.
- **A file of the world that wants such an answer as a string calls NAMESTRING on it.** Jaid's `names-in`
  and `found` do. Under SBCL the pathnames are the host's. So the host tests put their own functions into
  `clara.jaid::*names*` and `*found*`.
- **Put a text of the self-test about pathnames into `compilations` (`kernel/lisp/lisp.c`).** PATHNAME costs
  some thirty calls, and each call is a collection in the first pass of the GC stress boot.
- **An answer of a session that has a file's name in it prints `#P"..."`.** A session that holds what
  DIRECTORY gives against strings maps NAMESTRING over it first. An `until` that compares a pathname with a
  string answers NEVER after its 400 looks.
- **`tools/language.txt` holds the functions that take a name apart, which SBCL answers alike.** Nothing
  there opens a file or asks DIRECTORY, because under SBCL those are the Mac's files. PATHNAME-HOST,
  `*DEFAULT-PATHNAME-DEFAULTS*` itself and USER-HOMEDIR-PATHNAME differ from SBCL by design, and stay out
  too.

## Files since 0.0.200: `%files`, `%true-name`, OPEN

- **The file system hands the language thirteen functions with `clara:provide-files`.** `%files` is that
  list, in that order (`lisp/boot.lisp`, "Files"). The twelfth is `:add`, since 0.0.349, and the thirteenth
  is `:remove` (issue #723). Put a fourteenth into the call in `lisp/fat.lisp`, into `%files`, and into
  `provide-files` of `lisp/host/clara.lisp`. The host tests
  call that last one. Issues #544, #542, #543, #547 and #541, and `DESIGN.md`, "Files: a disk for the suite
  ...".
- **PROBE-FILE, TRUENAME and DIRECTORY answer with the one name of a file (`%true-name`).** It is absolute,
  and each part is spelt as the disk spells it. It has the volume only for a file off the volume where a
  name without a volume is looked up. An answer of a session shows that name, whatever the entry asked by.
  Compare two names of a file by their truenames, not by their strings.
- **DIRECTORY walks the directories itself (`%walk`).** It asks the file system for one directory at a
  time. `*.*` and `*` list directories too, so a session that deletes what DIRECTORY found asks
  PATHNAME-NAME first.
- **A logical pathname is the PATHNAME structure with a string as its host.** `%logical-hosts` is a variable
  of the world, and SYS is in it from the start. A text of the self-test that defines a host binds
  `cl::%logical-hosts` around itself. An entry of `tools/language.txt` defines its host with SETF of
  LOGICAL-PATHNAME-TRANSLATIONS, which can be done twice.
- **EQUAL in C (`equal` in `kernel/lisp/builtin.c`) compares the version of two logical pathnames only.**
- **OPEN's `:if-exists` is `:error` when nothing is said, not the standard's `:new-version`.** That is
  decided, and two tests of the suite stop there. `:rename` keeps `name.bak`.
- **`lisp/fat.lisp` dates an entry by `clara:*time-zone*` through `zone`.** `zone` takes anything that is no
  time zone for Greenwich. A time zone is a number of hours from -24 to 24, whole or a ratio that comes to
  whole seconds (issue #209, 0.0.312). The host tests set that variable to nonsense and write a file.
- **A file is written at CLOSE, and whole when FINISH-OUTPUT or FORCE-OUTPUT asks (0.0.213).** So a session
  that looks for a file looks after the WITH-OPEN-FILE, or after one of the two.
- **`%file-name` takes `..` out of a name before a file system sees it (`%without-up`, 0.0.212).** A file
  function that gets its name another way must call it too.

## DRIBBLE, ED and INSPECT

- **DRIBBLE puts two streams of its own in the place of `*STANDARD-INPUT*` and `*STANDARD-OUTPUT*`.** It is
  in `lisp/boot.lisp`, since 0.0.228 (issue #586). The stream that reads marks the stream that writes as at
  the start of a line. Without that, an empty line follows each typed line in the file.
- **ED finds `CLARA.WINDOWS:LAUNCH` by name when it is called.** INSPECT and ED are in `lisp/clos.lisp`
  beside DESCRIBE. Emma's file loads at its first launch, so a file that loads at boot can name nothing of
  Emma's.

## System construction: COMPILE-FILE and compiled files

- **A compiled file is a text, and its first line is `%compiled-mark`.** That is in `lisp/boot.lisp`, and
  LOAD knows the file by it. A change to what COMPILE-FILE writes that an older LOAD cannot read gets the
  next number in that line. Since 0.0.207, issues #579 to #583, and `DESIGN.md`, "System construction:
  ...".
- **The first line of a compiled file says form 2 from 0.0.243.** LOAD accepts each number
  (`%compiled-text-p`), so a file of form 1 loads.
- **Keep the names and the arguments of `%load-object` and `%loaded`.** They are in every compiled file that
  holds an object without a text, and a file on somebody's disk calls them.
- **`%compile-time-macros` lists the macros that COMPILE-FILE evaluates as it meets them.** Put there each
  new macro that tells the rest of a file how it is read or expanded.
- **COMPILE-FILE writes symbols with `%dump-text`, not with the printer.** So every symbol has its package.
  What the printer writes for a number, a string, a character, a pathname and an array goes through PRIN1
  in the standard syntax.
- **LOAD without `:print` hands a source to the kernel (`%load-text`).** Its errors say the file and the
  line. Put a change to how a source is loaded into both ways: `%load-text` in C and `%load-forms`.
- **Nothing signals a STYLE-WARNING.** `*LOAD-VERBOSE*`, `*LOAD-PRINT*`, `*COMPILE-VERBOSE*` and
  `*COMPILE-PRINT*` start as NIL. So a session shows what it shows today.
- **The entries that compile and load a file are in `tools/session.txt`, under `/deep/er`.** They clean up
  after themselves. `tools/language.txt` has what SBCL answers alike without a file.
- **COMPILE-FILE expands the macros of a program in a form, from 0.0.241.** `%dump-expanded` compiles the
  form one time and reads each expansion from `*MACROEXPAND-HOOK*`. So each macro expansion of the
  compiler must go through that hook. The macros of the system and the compiler macros stay in the file as
  the source has them. Issues #607 to #609, and `DESIGN.md`, "Compiled files: macros in a form, ...".
- **`%dump-replaced` puts the expansions into a copy of the form, and not into a QUOTE.** A macro can put one
  form into its expansion two times, as code and as a constant.
- **`%compile-top-level` reads the forms in a PROGN, a LOCALLY, a MACROLET and a SYMBOL-MACROLET one at a
  time.** `%wrapped` puts each form back into the forms around it before COMPILE-FILE evaluates or writes
  the form.
- **A list or a simple vector that a form holds two times gets a label, `#1=` and `#1#` (`%dump-mark`).**
- **A hash table and an array of objects go into the file as calls of `%load-table` and `%load-array`.**
  These two keep their names and arguments, as `%load-object` does.
- **A text of the self-test in `kernel/lisp/lisp.c` writes a list that holds itself with `%dump-form`.** The
  session entries of issues #607 to #609 are in `tools/session.txt`, after the entry for `places.lisp`.

## Bytes and the place of a stream: `%bytes-p`, `%byte-end`

- **A stream that OPEN made keeps what it knows of its file in a vector of eleven, in its slot `of`.** The
  comment above `%element-width` (`lisp/boot.lisp`, "Files") lists the eleven. A stream of bytes has no
  text and no function to write with. So `%input` and `%output` refuse it, in words that name READ-BYTE
  and WRITE-BYTE. Issue #505, and `DESIGN.md`, "Bytes, and where a stream is".
- **A function for streams that also takes a stream of bytes asks `%bytes-p` before `%input` or
  `%output`.** READ-SEQUENCE, WRITE-SEQUENCE and FINISH-OUTPUT do so.
- **`%bytes-p` takes a second argument since 0.0.254 (issue #590).** It is true for the end that a program
  writes. An echo stream and a two-way stream have two ends.
- **`%byte-end` finds the stream of bytes behind a synonym, two-way, echo, concatenated or broadcast
  stream.** READ-BYTE and WRITE-BYTE hand the byte on to it. Give each new kind of stream that stands for
  others a branch in `%byte-end`.
- **`add-to-file` takes a list of parts `(from . to)` as FROM (issue #709).** It writes each part in its own
  sectors, and the table and the entry once. A caller lays out the sectors of the parts one after the other
  in its memory, each part `(mod from 512)` bytes into its first sector. Keep the parts in order and apart.
- **A place is counted in bytes, and in integers for a stream of bytes.** `%bytes-between` and
  `%character-at` go between the bytes and the characters of a text.
- **CLARA:PROVIDE-FILES takes `:read`, its ninth function.** It is `clara.fat:read-file`, which gives the
  file in page frames. `%file-bytes` copies them into a string and gives the frames back in an
  UNWIND-PROTECT. Each caller of that function must do so.
- **Change `tools/session.txt` and the manual's session when a stream of bytes changes.** SBCL never loads
  `lisp/boot.lisp`, so no host test reaches OPEN's streams. `tools/session.txt` writes and reads a file of
  bytes and moves a stream on every machine of `make test`. The manual's session does so on its own boot.

## Files of an application: `cursor-at`

- **An application works with a file only through the language.** That is OPEN, READ-LINE, PROBE-FILE,
  DIRECTORY and DELETE-FILE. So it only sees what `lisp/boot.lisp` makes of the file system on ClaraOS, and
  the boots test that side. `tools/session.txt` types a file into the editor, saves it, and reads it back
  at the serial port.
- **A session waits for the editor through the screen.** `cursor-at`, which
  `tools/session.txt` defines, looks for the cursor's bar at a cell of the focused window's surface. Keep
  what is typed between two waits under 64 events of the keyboard.

## The changes of 0.0.335 to 0.0.350

These rules came with issues #679, #671, #682, #675, #676, #153, #322, #166, #230, #529, #444, #448, #427,
#207, #681 and #236, with #674 and #141 for the tools. `DESIGN.md` has the decisions, "Violet, the clock,
files that grow ...".

- **SUBTYPEP keeps its answers for closed types (`*closed-names*`, `lisp/clos.lisp`).** Put a name into that
  list only when no definition of a program can change an answer about it.
- **LOAD gives the collector its turn after each form of a file on a disk and of a stream.** The system's own
  files load without that turn (`lisp_load_text` with BETWEEN 0). Keep it so, because the start of a new
  world must not become slower.
- **A check of the heap's length in `tools/memory.txt` must keep an object that fits in no gap of the
  heap.** An object of a size that the heap had before goes into its old place, and the check then sees no
  error.
- **Each stream counts its column in WRITE-STRING (`%stream-column`, `lisp/boot.lisp`).** The printer in C
  knows a stream by its number of slots (`kernel/lisp/print.c`). Change the two together.
- **The arrows of Settings go through `*zones*` (`lisp/settings.lisp`).** That list has the whole hours and
  the zones with a part of an hour.
- **DEFMETHOD calls ADD-METHOD and REMOVE-METHOD only when a program gave them a method.** That is
  `program-method-p` in `lisp/clos.lisp`. Without such a method, DEFMETHOD must call no generic function.
- **The console counts the rows that a line filled (`*joined*`).** It remembers a row that started only for
  the cursor (`*begun*`, `lisp/console.lisp`). It drops an escape sequence of the serial port. The clock
  says when a sequence is over (`byte-soon`). One wait for the event of the port does not, because a byte
  that came before can set that event. A session types such bytes before the windows start.
- **A window sets `clara.repl:*ended*` when it takes the Enter of a line.** After that, the REPL
  says `error: interrupted from the keyboard` for a Ctrl-C.
- **Put a request to the sound card in the cleanup of an UNWIND-PROTECT, as a request to a disk is.** Do the
  same for each new device that answers one request at a time.
- **The printer writes bars as SBCL does in base 10 (`as_sbcl_counts`, `kernel/lisp/print.c`).** In another
  base, it keeps the bars of the standard's rule. Compare a change there with SBCL on random names, and not
  only on the self-test.
- **The time is the firmware's time at the start plus the seconds of the machine's own clock.** That is in
  `kernel/timer.c` and `kernel/arch/*/clock.c`. A session stops the machine with a line `^P seconds`
  (`tools/boottest.sh`). A session cannot end with that line.
- **A stream that only added to its file sends the new bytes (`%send-bytes`, `%send-text`).** The FAT driver
  adds them (`add-to-file`). The stream writes the file whole when the count of the volume changed
  (`stamp`). After FILE-POSITION moved the place, and for `:io`, it sends only the part that it wrote over
  (item 10 of its state).
- **A change to `lisp/fat.lisp` that writes a directory must go through `write-directory`, which counts.**
  `clara.fat:write-file` has one value, and the streams call `write-counted` for the count.
- **`tools/session.txt` counts how many times a stream adds.** A check of what a file holds does not see a
  stream that writes its file whole each time.
- **`tools/run.sh` does not give a machine a build that is older than its system.** `OLDER=1` gives it all
  the same.
- **`tools/ansi/rt.lisp` says "owed" and "again", and `tools/ansi/run.py` gives the owed tests to a new
  process.** This is the record of the harness. It is not a place for Common Lisp that makes a test pass.

## Streams that read from other streams: `%more`, `%read-to`

- **A concatenated stream and an echo stream are text streams whose `%more` fetches from other streams.**
  That is in `lisp/boot.lisp`. They fetch one character at a time (`%pull`), and the rest of a line for READ
  and READ-LINE. So what nobody read stays with the stream underneath.
- **An echo stream writes in `%read-to`, when a character is read.** `end` says how far it has written.
- **A function that reads goes through `%more`, `%read-to` and `%in-reach`, and asks no stream for its
  kind.** Give a new kind of stream a row among the classes of `lisp/clos.lisp`.
