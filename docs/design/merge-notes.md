# The merge of 2026-12-25: what it decided

DESIGN.md got one section for each part of the system on 2026-12-25 (issue #695). Agents merged the
sections by date of this folder into those sections. This file has the notes of each merge: each conflict
between two old sections and how the merge decided it, each bullet that the merge removed, and each name
that is not in the source tree and stays in the text.

## substrate

- Conflict: the clock block for #57 said "A paused machine counts no time". kernel/timer.c holds the time
  against the machine's own clock across a pause, so the bullet is removed.
- Conflict: "The time is Greenwich time" against the later "a time zone of the firmware stays". kernel/timer.c
  keeps the firmware's time zone, so the bullet says that the time is Greenwich time under QEMU only.
- Merged: the two blocks on the region of code (address space and M16a) are one set of bullets. The repeat of
  "1 GiB at 32 TiB" appears one time.
- Merged: the Ed25519 block and the block on cryptographic arithmetic in C are one topic.
- Removed history: "since M16a", "Since M7", "since 0.0.348" and the issue numbers.
- Name kept: `*-unknown-windows` is a pattern for the targets `x86_64-unknown-windows` and
  `aarch64-unknown-windows` in the Makefile.
- Name kept: `arch_*` is a pattern for the prefix of the arch functions in kernel/kernel.h.
- Name corrected: `fb_fill` is not in the tree. The example of a subsystem prefix is now `fbcon_putc`
  (kernel/fbcon.c).

## heap

- Conflict: the image `FORMAT` is 8, 9, 11, 12, 13, 14 and 15 in the blocks. I kept 15, which
  kernel/lisp/image.c has (`#define FORMAT 15`). What the old formats added stays as one list.
- Corrected name: the image file `\clara\clara.image` is `/clara/clara.image`, as in `save-image`
  (lisp/boot.lisp).
- Merged: "The collector lets as much be made as is in use before it looks again" and the safe-point rule into
  one bullet.
- Merged: "An image is the heap word for word" and "An image is the heap as far as its last object".
- Removed: "The image layout changed for it" (the structure word). It is history. The rule on which system
  starts a world stays.

## evaluator

- Conflict: DEFMACRO made "a compiled function of one argument" (M14b). Kept the later rule: a function of a
  form and an environment.
- Conflict: `expand` calls a macro "with the form and NIL" (unclear). eval.c `expand` gives the environment
  when the slot holds T. Written that way.
- Removed: "Older worlds hold expanders of one argument, so `FORMAT` in image.c is 11". image.c has `FORMAT`
  15. Kept only that `expand` still takes such one-argument expanders.
- Conflict: "DECLAIM and PROCLAIM take SPECIAL and skip the rest". Later blocks add INLINE, NOTINLINE and
  `declaration`. Kept "take SPECIAL" and removed "skip the rest".
- Conflict: "A declaration that the system does not know gives no warning (#623)" against a later
  STYLE-WARNING for #623. Kept the STYLE-WARNING (boot.lisp has it).
- Changed: "Declarations other than SPECIAL change nothing" to "change no binding", because INLINE and
  NOTINLINE now reach the compiler macro rule.
- Removed: "Known limit: PSETF evaluates the forms of all its places before the first new value". The later
  `%psetq` block, for the same issue, corrects it.
- Conflict: "A text in DEFINE-MODIFY-MACRO goes where DEFMACRO puts one, which is nowhere yet". A later block
  keeps DEFMACRO texts (`body_text`). Removed "which is nowhere yet".
- Conflict: "A name never used gives 'SETF does not know the place'". The later block names the call for a
  place that no function writes, and `%setf-function` does so. Removed the old bullet.
- Conflict: MACROLET "sees outer MACROLETs and no variable" and "sees macros and symbol macros only". Merged
  into one bullet, no conflict.
- Removed: "Code for the processor came with M16a, behind the second pass" as history. The translator topic
  keeps the facts.
- Removed: "PROG and PROG* are there since 0.0.194". The PROG topic has the fact.
- Removed: "#310 and #311 change the words of a message" (unclear). The tree shows CLOS messages
  (lisp/clos.lisp), not this part, and no rule to write.
- Rewritten: "#330 gives an error" (unclear). lisp/boot.lisp shows SUBSEQ of a list. Written as the SUBSEQ
  rule.
- Rewritten: "#465 signals a PROGRAM-ERROR". eval.c and compiler.lisp show the HANDLER-CASE clause rule.
  Written as that rule under special operators.
- Removed: "#521 needs no change" as history with no rule.
- Removed history from: "where it ran 21,840", "(0.0.66)", "since M16b", "as before", "So none of the modify
  macros changed" (now "need no change").
- Kept both: stops_to_collect texts use names in COMMON-LISP-USER, and self-test texts that name a symbol
  there stop the boot. lisp.c reads the stops_to_collect texts in COMMON-LISP-USER, a different check.
- Name kept: `cond>`, `<special-operator`, `setq>` are parts of the printed text `#<MACRO COND>` and
  `#<SPECIAL-OPERATOR SETQ>`.
- Name kept: `place-with-variables` is a placeholder in an example form, not a name of the tree.

## reader-printer

- Conflict: the first block says the reader refuses `#C`. The complex number block reads it. I kept the later
  block.
- Conflict: "a token holds 255 characters at most" against "a token of any length". I kept the later block
  (`longer` and the heap in read.c).
- Removed: `read_long_integer`. The tree has no such function. `read_long_number` in read.c reads long
  integers and ratios, so the bullet names that function.
- Removed: "`#*` past 255 bits does not read back". Tokens now have any length, and read.c has no such limit.
- Removed: "a float reads in integers of up to 2,240 bits". float.c keeps 768 digits and has no such limit.
- Conflict: "a number with a point or an `e` reads as a single float" against `*READ-DEFAULT-FLOAT-FORMAT*`. I
  kept the later rule (float.c: the kind that USUAL says).
- Conflict: "a readtable is a structure with one slot". The macro character block adds `syntax`. The tree
  (lisp/boot.lisp) has the slots `letters` and `syntax`.
- Conflict: WITH-STANDARD-IO-SYNTAX binds fourteen, then twenty variables. The `*READ-DEFAULT-FLOAT-FORMAT*`
  block adds one. The tree binds all twenty-one, so the section says twenty-one.
- Removed: the bullets about absent standard variables ("not defined with their standard values", "told that
  it has no value", "what the system does without them"). None is absent now.
- Conflict: `*PRINT-CIRCLE*` "each round makes its own table" and "several rounds: find, count, store" against
  one record in `%CIRCLE` and two rounds. I kept the later block, which print.c confirms.
- Removed: "The pretty printer gives out no labels", the `cl::%shared-p` bullets, and the bullets about a
  PRINT-OBJECT method with labels from 1 and parts written twice. The tree has no `%shared-p`.
  lisp/pprint.lisp shares one table.
- Conflict: "a stream knows only whether it is at the start of a line" against "each stream counts its own
  column". I kept the later block and wrote the line start of a call from lisp/format.lisp (`%STREAM-COLUMN`).
- Removed: "ClaraOS writes without bars a few names that SBCL bars, such as `E#` and `.+SA2`". The later block
  says that in base 10 the printer bars a symbol as SBCL does (print.c, `as_sbcl_counts`).
- Merged: the PRINT-OBJECT bullets of the pretty printer (own stream) and of the later block (the method
  writes to the stream of the printer, the label stays the printer's).
- Removed: "A FORMATTER that compiles the directives at macro expansion is #467". It is an issue, not a
  decision.
- Removed: the issue references ("the first way of #468", "the second way of #460", "(#611)", "(#558)" and
  others).
- Kept name: `#\DIGIT_THREE` is the text that SBCL prints.
- Kept name: `<KIND` is part of the example form `#<KIND {address}>`.
- Kept name: `signals-error` and `printable-p` are names of the ANSI test suite.
- Kept name: `~<...~:>` and `~nR` are typed FORMAT text.

## data

- Conflict: SVREF of a vector that can grow. The adjustable vectors block says SVREF reads it, and the later
  TYPE-ERROR block makes SVREF a primitive. The tree decides: `p_svref` refuses all but a simple vector. I
  removed "SVREF reads it".
- Conflict: a vector of the element type NIL. The arrays block says it is no string, and a later block says it
  is a string. I kept the later block.
- Conflict: `:size` and the rehash arguments "do nothing". The later size block says `:size` sets the first
  places and the rehash arguments are checked. I kept the later block.
- Conflict: STRING of a string that is not simple. One block says STRING copies it, and the later block says
  `p_string` gives each string as it is. The tree (`p_string`) agrees with the later block. I kept the later
  block.
- Conflict: SUBSEQ past the end of a list. The NTH block says the part is what the list has. The first
  sequences block and the tree (`subseq` in lisp/boot.lisp) say it is an error. I removed the old bullet.
- Conflict: MAKE-SEQUENCE and MERGE refuse `(array t (*))`, `(simple-array character (*))`, a class and an
  `(or ...)`. The later block makes `%kind` ask `sequence-kind` and SUBTYPEP. The tree agrees. I removed the
  refusals and the bullet that SUBTYPEP is not asked.
- Conflict: "MAP makes only a list, a vector or a string". The bit vectors block says MAP makes a bit vector
  too. I removed the old bullet.
- Conflict: name conflicts in USE-PACKAGE, IMPORT and UNINTERN "offer no restart". The later block adds the
  restart `clara:resolve-conflict`. I kept the later block, and I removed the bullet "only Lisp can offer a
  restart".
- Conflict: "DEFPACKAGE drops `:size` and `:documentation`. DOCUMENTATION is not there." The tree
  (`%defpackage`) sets the DOCUMENTATION of the package from `:documentation`. I wrote what the tree does.
- Removed: "Packed bits are #496", an issue reference for work to come.
- Removed: "The way that asks SUBTYPEP about a type that `%kind` does not know is #501". A later block
  describes it.
- Removed: "EXPORT looks at the packages that use the package" as a separate bullet. The EXPORT bullets state
  it.
- Removed: the bullets with "since 0.0.N" for EVERY, SOME, REDUCE, MAP, CONCATENATE, REMOVE, ELT and COPY-SEQ.
  Other bullets state the same facts.
- Removed: "NCONC came as an operator of the method combinations", which is history.
- Removed: the duplicate bullets on %ARRAY and %ADJUSTABLE in the arrays block. "What an array is" states the
  facts.
- Names: the check reports no name that the tree does not have.

## numbers

- Removed: "There is no `*READ-DEFAULT-FLOAT-FORMAT*`". The tree has it (`lisp/boot.lisp`, a DEFVAR).
- Removed: "The quotient must be a fixnum" for float FLOOR. A later block says that all arithmetic takes every
  integer, and `float_divide` (builtin.c) makes the quotient with `lisp_integer_of_float`.
- Removed: "CEILING, ROUND, the float constants and DECODE-FLOAT are present". The topics on them say it.
- Removed: "ARITHMETIC-ERROR-OPERATION and ARITHMETIC-ERROR-OPERANDS are not there". A later block adds them.
- Removed: "a sum typed in a REPL window gets no Ctrl-C before it ends". The newest block and the manual say
  that the window manager runs during a sum, and that Ctrl-C stops a sum in a window.
- Conflict: IMAGPART of a real number. The complex-number block gives 0.0 for `(imagpart -0.0)`. The later
  block gives -0.0, `(* 0 number)`. I kept the later block. `p_imagpart` (builtin.c) agrees with it.
- Conflict: "A fixnum has 63 bits and a sign" and "A fixnum fits 62 bits and a sign". I kept 62 bits and a
  sign, which MOST-POSITIVE-FIXNUM shows. The LOGBITP bullet keeps only the sign rule.
- Merged: the two bullets on `(rem most-negative-fixnum -1)`, and the two on CONJUGATE, are one bullet each.
- Kept name: `__udivti3`, a function of the compiler run-time library that the kernel does not link.
- Kept name: `handle-reals`, a function of SBCL.

## objects

- Conflict: an old block says that methods of an earlier DEFGENERIC `:method` stay. A later block and
  `forget-own-methods` in lisp/clos.lisp say that they go. I kept "they go".
- Conflict: an old block says that lisp/clos.lisp is a file that SBCL cannot load. A later block says that it
  loads in SBCL. I kept the later block.
- Conflict: one block says that ERROR, WARN and the others refuse a function in place of a control string. A
  later block and `condition_of` accept a function. I kept "accept".
- Conflict: an old block says that a report runs also for an unprinted condition, with its errors as errors of
  MAKE-CONDITION. A later block says that its errors stay in `%said`. I kept the later block.
- Conflict: an old block says that COERCE converts no numbers. `made-of` in lisp/clos.lisp converts a real to
  a float and a number to a complex. I wrote what the tree does.
- Conflict: a block says that a call of no function, PARSE-INTEGER, COERCE and the fill pointer functions make
  plain errors. The tree makes TYPE-ERRORs for them. I wrote what the tree does.
- Conflict: an old block says that DEFVAR, DEFPARAMETER, DEFCONSTANT and DEFMACRO pass over their text.
  `%defined-text` in lisp/boot.lisp keeps it. I removed the bullet, because the other part of DOCUMENTATION is
  not in these blocks.
- Conflict: two blocks say that SUBTYPEP does not count out the lengths in an array shape. The later block of
  boxes does. I kept the boxes and removed the two bullets.
- Removed: "Nothing removes one method yet". REMOVE-METHOD exists in a later block.
- Removed: "Too few arguments to a generic function signal no PROGRAM-ERROR". `too-few` signals one now.
- Removed: "SLOT-VALUE and SLOT-EXISTS-P do not reach into a structure or a condition". A later block says
  that they do.
- Removed: "`(:HUGE bits)` is gone". It is history only.
- Removed: "Types of their own for the three are #489". It is an open issue, not a decision.
- Unclear mark: "The trace stays, as SBCL does". The tree (`%retraced` in lisp/boot.lisp) says that a DEFUN of
  a traced name keeps the trace. I merged it into that bullet and removed the mark.
- Merged: "Only a DEFCLASS class can have a subclass" and "STANDARD-CLASS is the only system class that
  DEFCLASS can extend" are two bullets in one topic.
- Merged: the global class number and `*epoch*` are one thing (`*epoch*` in lisp/clos.lisp).
- Kept name: `owner>` is part of the printed form `#<SLOT OWNER>`, not a name in the tree.
- Kept name: `specializer-direct-methods` is a name of the Metaobject Protocol. The bullet says that ClaraOS
  does not have it.

## files

- Kept name: `a*b.lisp` is an example file name in the text, not a name in the tree.
- Removed: "A file name is a string ... There are no pathnames." The Pathnames block replaces it.
- Removed: the bullet "REPLACES: the earlier rules for unreadable and skipped forms" with its unclear mark.
  The rules of the later blocks on /home stay.
- Removed: "A time zone is a whole number of hours" (unclear mark). The tree takes a ratio (`time-zone-p`).
- Removed: "SLEEP takes whole seconds". `lisp_p_sleep` in kernel/lisp/thread.c takes any real that is not
  negative. The tree contradicts the block.
- Removed: "A move is a copy and then a delete. Nothing is renamed." RENAME-FILE replaces it, and
  lisp/jaid.lisp calls `rename-file`.
- Removed: "Bytes do not go through a concatenated, an echo or a broadcast stream". A later block replaces it.
- Removed: "STREAM-ELEMENT-TYPE of an empty broadcast stream is CHARACTER". A later block gives T.
- Removed: "FINISH-OUTPUT and FORCE-OUTPUT write the file whole". The block "Files that grow" replaces it. The
  slot 7 function stays.
- Conflict: the blocks say "four" and then "eleven" functions of `clara:provide-files`. The tree has twelve
  keys (`:add` is the twelfth), so the part says twelve.
- Conflict: the block says the file stream vector has seven elements. The comment in lisp/boot.lisp says
  eight, and OPEN makes a vector of ten. The part gives no count. The comment above `%element-width` is out of
  date.
- Conflict: the old first line `;;; ClaraOS compiled file 1` against form 2. The tree has
  `;;; ClaraOS compiled file 2` (`%compiled-mark`), so the part says 2.
- Conflict: "Ten macros" in `%compile-time-macros` against DEFINE-SYMBOL-MACRO added later. The tree list has
  ten, with DEFINE-SYMBOL-MACRO, so ten stays.
- Kept version: "A LOAD of 0.0.240 does not have `%load-table` and `%load-array`" is a rule of the compiled
  file format.
- Merged: the two blocks on `*QUERY-IO*` and `*TERMINAL-IO*`, the two on REQUIRE, and the two on LOAD and the
  collector.

## devices

- Conflict: the USB keyboard block lists "a wheel" as not there, and a later block says that two fingers on a
  touchpad are the wheel. lisp/input.lisp has `send-wheel-to` and reads the wheel of virtio and USB mice, so
  "a wheel" is removed from the list.
- Merged: the two blocks on the request to the sound card (in a cleanup, as the disk does it) are one bullet
  pair.
- Moved: "The card has one MSI message" stays with HD Audio. The setup of MSI or the MSI-X table goes to PCI.
- Removed history: "since M21c", "M21c added an Intel driver", "now", "Since 0.0.346" and all issue numbers.
- Rewritten: "A boot from a USB disk was not tried" is now "Nobody has tried a boot from a USB disk".
- Kept in this part: "The network card's pages are its own" came in a devices block, under Virtio devices.

## network

- Removed: "The handoff reads the firmware clock once. The system counts on with ticks
  (`get-universal-time`)." The substrate's clock block replaces it: a driver reads the clock device of the
  machine.
- Merged: three blocks say that `clara.net:fetch` keeps plain HTTP for a local server. That fact appears one
  time.
- Merged: the TLS records block and the block on lines through TLS are one TLS topic.
- Removed history: "0.0.350 added `:pack`", "(added with M18a)" and the replaced decisions.
- Moved: "A silent DHCP server is reported once" goes from the IPv6 block to DHCP and DNS.
- Moved: the loopback bullets go to the card's thread, and the window bullets of lines through TLS go to reads
  and writes.

## world

- Conflict decided: "an image outlived the kernel that saved it" is replaced. The section keeps "a world is started only by the system that saved it".
- Conflict decided: "a save to the disk of `clara.fat:*volume*`" is replaced. The section keeps the boot volume, `clara.fat:*image-volume*` (the tree has it in `lisp/fat.lisp`).
- Conflict decided: "plain HTTP with the signature alone" is replaced. The section keeps "a release is fetched by HTTPS only, under the signature".
- Conflict decided: "Julio decides which scheme a port uses" is replaced by the later block: each Quicklisp address goes by HTTPS. The bullet is removed.
- Removed: "The installer needs two parts that the system does not have" (the Quicklisp package now gives the client part and the fetch function).
- Removed: "The first load was a trial with stand-ins in a file outside the repository, and not a port" (history, replaced by the package).
- Removed: "The address and the key came in one change" (history).
- Removed as history: "since M15a", "set since 0.0.31", "(0.0.51)", "(0.0.54)", "alternative (a) of decision 1 of pull request #683" and the issue numbers #111, #112 and #218. The facts of those bullets stay.
- Kept name: `clara.<subsystem>` is a pattern for the package names, not one name.
- Kept name: `\clara\clara.image` is a path on the ESP. The tree has `clara.image` in `kernel/boot.c` and `kernel/lisp/lisp.c`, and the check does not find the whole path.

## graphics

- Conflict: "the console font as the only text" is replaced by outline fonts. Kept "Outline fonts give text of
  any size with partial pixels" and the console 8 by 16 pictures.
- Conflict: "no serif font" is replaced by the third family, Serif. Kept "The third family is Serif" without
  "Since 0.0.60".
- Removed "The system directory grows from 4.2 MiB to 5.6": a size at one date, history. The size of the
  emoji file (1.4 MiB) stays.
- Rewrote "A font has had bold, italic ... since M18" in the present tense, without the milestone.
- Removed the issue numbers #254, #255, #257 and #258 from the emoji bullets.
- Names check: no names reported.

## windows

- Kept name: `define-setting` is not in the tree, and that is the fact: the bullet says that there is no `define-setting`.
- Conflict: "The window manager has no thread" (Input) against the later thread of the clock. I kept the clock's thread and removed "has no thread".
- Conflict: Settings had a time zone as "one of 27", and a later block has 40 values. I kept 40 (lisp/settings.lisp `*zones*`).
- Conflict: the old words "5 hours and 30 minutes ahead of Greenwich" against `5:30 ahead of Greenwich`. I kept the later text.
- Conflict: the bar with titles of minimized windows only. I kept the later rule: the title of every window, in the order of opening.
- Conflict: the hint followed the last character of the line. I kept the later rule: the character before the cursor.
- Conflict: one width of a terminal for as long as the window was open. I kept the later reflow at a new width.
- Conflict: the old name Listener for the REPL application. I kept the name REPL.
- Conflict: Delete in a window removed the last character. I kept the later rule, and the first prompt and serial port keep the old Delete.
- Conflict: a history line typed one character at a time. I kept the later rule: a returned line goes to the window at once.
- Merged: the two blocks on `new-surface` and the lock of size and place give one rule in one topic.
- Merged: the two blocks on the titles in the bar (minimized windows and all windows) give one topic.
- Merged: the outline layer of a resize goes into the list of screen layers.
- Merged: the two time zone blocks of Settings give two bullets in "Lines and values of Settings".
- Added from the tree: the bar's font is `clara.windows:*font*` (lisp/windows.lisp, default `(list "Sans" 13)`), as the Settings block names it.
- Moved: the shutdown question (one bullet) goes into "Windows and the window manager", and the kinds of text (one bullet) into the REPL topic.
- Kept: "Which font the windows open in is Julio's decision" without its issue number. The tree has `*text-font*` NIL, so the question stays open.
- Removed: issue numbers, versions and "since", "until" and "now" words of history, as the task says.

## applications

- Conflict decided: "the Editor, `lisp/editor.lisp` and CLARA.EDITOR" is replaced. The section keeps Emma, `lisp/emma.lisp` and CLARA.EMMA.
- Conflict decided: "Files, `lisp/files.lisp` and CLARA.FILES, title `Files in `" is replaced. The section keeps Jaid, `lisp/jaid.lisp` and CLARA.JAID.
- Conflict decided: "on its own volume it moves" and the later "Jaid's move still copies the file, on one volume as well" agree in the tree: `transfer` in `lisp/jaid.lisp` copies the file and then deletes the old one. The section keeps both, as "a move copies the file and then deletes the old one".
- Reworded: "Ctrl-Y is Ctrl-V under its old name" is now "Ctrl-Y does what Ctrl-V does", without the history.
- Reworded: "Jaid's other keys are Ctrl and a letter as well" is now "Each command key of Jaid is Ctrl and a letter", because the Ctrl-L bullet is in another topic.
- Removed as history: "as before" (Jaid with one volume), "until 0.0.50", "until 0.0.54" and the issue numbers #41, #45, #205, #333, #369, #370, #526, #688, #689 and #690. The facts of those bullets stay.
- Not changed: Sara is "after Settings in the launcher's list". The tree installs Sara after Settings (`lisp/terminal.lisp`), and the category Science of `clara.windows::*categories*` belongs to the windows part.
- Kept name: `988aa59e4d8fefa526d06f3b453ad116258398d4` is the commit of makemore from which `lisp/names.txt` comes, an outside value.
- Kept name: `0a30b5557f192f32ab962680889aac5f6fda0f4cecf40a6d0b5694f58ea8cc4d` is the SHA-256 of `lisp/names.txt`, an outside value.

## testing

- Conflict: the GC stress boot has `TIMEOUT=1500`, then 2,100 s in one boot, then two halves of 2,100 s each.
  Kept two halves of 2,100 s (the Makefile `STRESSED` line agrees).
- Conflict: the sanitized GC stress boot has 900 s or 1,500 s times three, then 1,400 s times three (4,200 s).
  Kept 4,200 s (the Makefile has `TIMEOUT=$(if $(SANITIZE),1400,2100)`).
- Conflict: the sanitizer job has sixty, then ninety minutes. Kept ninety (`timeout-minutes: 90` in
  sanitizers.yml).
- Conflict: the first boot has 180 s, then 300 s. Kept 300 s (the Makefile lines have `TIMEOUT=300`).
- Conflict: a form of the ANSI suite has ten, then twenty seconds. Kept twenty seconds.
- Conflict: the ANSI program has no files, then a disk. Kept the disk (topic "The disk of the ANSI suite").
- Conflict: `said-until` with a sleep of a fiftieth of a second and a string stream are replaced by the waits
  of `said-by-all` and by `said-stream`. Kept the later.
- Conflict: THREAD-ALIVE-P gives an error for a listed thread that did not start, then says alive. Kept alive.
- Conflict: sanitizers.yml runs "the boots in the four parts of CI". The Makefile and sanitizers.yml have five
  parts. Wrote five parts.
- Conflict: "A boot that hangs takes seventy-five minutes to say so" is for 4,500 s. With 4,200 s it is
  seventy minutes, as the Makefile comment says. Wrote seventy minutes.
- Removed "ends with its own report after eighty minutes": the number is for the 4,500 s boot, and no block or
  the tree gives the number for 4,200 s. Kept "ends with its own report, and not as `cancel`".
- Merged "Nothing of Common Lisp is defined for the suite outside lisp/" and "Nothing of Common Lisp is in the
  tool to make a test pass" into one bullet.
- Merged "The heap grows with every definition in lisp/boot.lisp" and "Both the calls and the heap grow with
  the language" into one bullet.
- Rewrote "Julio chose more time ... over a smaller world" as the decision "More time is the choice".
- Rewrote "did not change" for the USB disk and the disks without `--size` as "keep their sizes".
- Rewrote "A second run made OPEN.IO.30 pass" as the reason for no second run after other failures.
- Removed all issue numbers, the dates and "from #539".
- Names check: `kernel/main.c:25:54` stays: it is an example value in a sample panic message.
- Names check: `nil-vectors-are-strings` stays: it is a keyword of the ANSI suite, which is fetched and not in
  the tree.

## website

- Removed the issue numbers (#479 to #483, #694 to #696) from the bullets of the rewrites: they are history.
- Names check: no names reported.
