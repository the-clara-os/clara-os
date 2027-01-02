# Roadmap

ClaraOS grew in milestones until 2026-11-22. From that day, the work comes from the
[issues](https://github.com/the-clara-os/clara-os/issues) of the repository.

Each milestone had the size of one working session. A milestone was done when `make test` passed on both
architectures and this file said so. The shape of the system was decided on 2026-11-11: a C substrate under a
Lisp world that boots into a window manager. The milestones follow from that shape.

This file is the index of the finished work. Each entry has a title, a date and the version of that work.
The full text of each entry is in [docs/roadmap/](docs/roadmap/).

| File | What it has |
|---|---|
| [milestones.md](docs/roadmap/milestones.md) | The milestones M0 to M21. |
| [2026-11.md](docs/roadmap/2026-11.md), [2026-12.md](docs/roadmap/2026-12.md) and [2027-01.md](docs/roadmap/2027-01.md) | The work after the milestones. Each month has one file. |
| [loose-ends.md](docs/roadmap/loose-ends.md) | The open items of the milestones that are not issues. |
| [ideas.md](docs/roadmap/ideas.md) | Ideas for the tools and the infrastructure. |

How to add a piece of work:

- Each finished piece of work that changes the system bumps the patch version (`CLARA_VERSION` in
  `kernel/kernel.h`).
- Add its head below "Infrastructure, done:", in the form `- **Title** (2026-11-22, version 0.0.49).` Work that
  does not change the system has `issue #39; the system is as it was` in the place of the version.
- Add the same head with the full text to the file of its month in `docs/roadmap/`.
- `make site` builds the milestones page of <https://claraos.org> from the heads in this file. It refuses a
  head with a different form, a version with no entry, and a head with no text in `docs/roadmap/`.

Substrate:

- [x] **M0 boot** (2026-11-11, version 0.0.1).
- [x] **M1 console** (2026-11-12, version 0.0.2).
- [x] **M2 physical memory** (2026-11-12, version 0.0.3).
- [x] **M3 virtual memory** (2026-11-12, version 0.0.4).
- [x] **M4 exceptions and interrupts** (2026-11-13, version 0.0.6).
- [x] **M5 threads** (2026-11-14, version 0.0.7).

The Lisp runtime, in the substrate:

- [x] **M6a objects and reader** (2026-11-14, version 0.0.8).
- [x] **M6b evaluator** (2026-11-14, version 0.0.9).
- [x] **M6c collector and conditions** (2026-11-15, version 0.0.10).
- [x] **M7 Lisp in the driver's seat** (2026-11-15, version 0.0.11).

Devices and storage:

- [x] **M8 PCIe and virtio** (2026-11-16, version 0.0.12).
- [x] **M9 disk and files** (2026-11-17, version 0.0.13).
- [x] **M10 images** (2026-11-17, version 0.0.14).

The world:

- [x] **M11 drawing** (2026-11-17, version 0.0.16).
- [x] **M12 the window manager** (2026-11-18, version 0.0.17).
- [x] **M13 applications** (2026-11-18, version 0.0.18).

The compiler:

- [x] **M14a the compiler** (2026-11-18, version 0.0.19).
- [x] **M14b a compiled world** (2026-11-18, version 0.0.20).

Upgrades:

- [x] **M15a an upgrade in place** (2026-11-20, version 0.0.26).
- [x] **M15b work kept as text** (2026-11-20, version 0.0.27).
- [x] **M15c a world made again** (2026-11-20, version 0.0.28).
- [x] **M15d upgrades over the network** (2026-11-20, version 0.0.29).
- [x] **M15e shutting down** (2026-11-20, version 0.0.25).
- [x] **M15f HTTPS** (2026-11-20, version 0.0.30).

Code for the processor:

- [x] **M16a code for the processor** (2026-11-18, version 0.0.21).
- [x] **M16b a world for the processor** (2026-11-19, version 0.0.24).

The network:

- [x] **M17a the rest of a network** (2026-11-21, version 0.0.33).
- [x] **M17b a machine that listens** (2026-11-21, version 0.0.34).
- [x] **M17c IPv6** (2026-11-21, version 0.0.35).

Fonts:

- [x] **M18a outline fonts** (2026-11-21, version 0.0.36).
- [x] **M18b the window manager's letters** (2026-11-21, version 0.0.37).

Sound:

- [x] **M19a a sound card** (2026-11-22, version 0.0.38).
- [x] **M19b notes and voices** (2026-11-22, version 0.0.39).
- [x] **M19c files of sound** (2026-11-22, version 0.0.40).

Objects:

- [x] **M20a generic functions** (2026-11-22, version 0.0.41).
- [x] **M20b classes and instances** (2026-11-22, version 0.0.42).
- [x] **M20c objects in the system** (2026-11-22, version 0.0.43).

The devices of UTM's machine:

- [x] **M21a a USB controller** (2026-11-22, version 0.0.46).
- [x] **M21b keyboards and pointers of USB** (2026-11-22, version 0.0.47).
- [x] **M21c Intel's sound card** (2026-11-22, version 0.0.48).

Infrastructure, done:

- **CI** (2026-11-13, version 0.0.5).
- **User manual** (2026-11-17, version 0.0.15).
- **Work disks** (2026-11-19, version 0.0.22).
- **Work disks that macOS has open** (2026-11-19, version 0.0.23).
- **Releases at claraos.org** (2026-11-20, version 0.0.31).
- **MAKE-STRING** (2026-11-20, version 0.0.32).
- **A fix for restarts that hang on x86_64** (2026-11-22, version 0.0.44).
- **POSITION-IF, and FIND with :START** (2026-11-22, version 0.0.45).
- **A back-to-top link in the manual** (2026-11-22, issue #39; the system is as it was, and so is
  its version).
- **Listener renamed to REPL** (2026-11-22, version 0.0.49).
- **Editor renamed to Emma** (2026-11-23, version 0.0.50).
- **MOVE-UP and MOVE-DOWN for the list of applications** (2026-11-23, version 0.0.51).
- **Parker, and packages** (2026-11-23, version 0.0.52).
- **Ares, a web browser** (2026-11-24, version 0.0.53).
- **Files renamed to Jaid** (2026-11-24, version 0.0.54).
- **Disk space for the saved world** (2026-11-24, version 0.0.55).
- **REPL scrollback** (2026-11-24, version 0.0.56).
- **Rainbow parentheses** (2026-11-24, version 0.0.57).
- **Highlighting, cutting, copying and pasting** (2026-11-24, version 0.0.58).
- **REPL history** (2026-11-25, version 0.0.59).
- **Fonts for the text windows** (2026-11-25, version 0.0.60).
- **Website deployment retries** (2026-11-25, issue #102; the system is as it was, and so is its
  version).
- **Volumes** (2026-11-25, version 0.0.61).
- **Dependabot** (2026-11-25, issue #53; the system is as it was, and so is its version).
- **The directives of FORMAT** (2026-11-26, version 0.0.62).
- **The clock** (2026-11-26, version 0.0.63).
- **Settings** (2026-11-27, version 0.0.64).
- **Find in Emma** (2026-11-27, version 0.0.65).
- **Sanitizers** (2026-11-27, version 0.0.66).
- **Emoji** (2026-11-27, version 0.0.67).
- **Instances print with their address** (2026-11-28, version 0.0.68).
- **DEFGENERIC returns a function** (2026-11-28, version 0.0.69).
- **The class FIXNUM** (2026-11-28, version 0.0.70).
- **Method combinations** (2026-11-28, version 0.0.71).
- **CHANGE-CLASS** (2026-11-28, version 0.0.72).
- **SETF functions** (2026-11-28, version 0.0.73).
- **DEFMETHOD refuses the name of an ordinary function** (2026-11-29, version 0.0.74).
- **Keyword checks for generic function calls** (2026-11-29, version 0.0.75).
- **Metaobject protocol readers (CLARA.MOP)** (2026-11-29, version 0.0.76).
- **PRINT-OBJECT and `:report` for conditions** (2026-11-29, version 0.0.77).
- **Types** (2026-11-29, version 0.0.78).
- **A three-minute limit for the first boot** (2026-11-29, issue #213; the system is as it was, and
  so is its version).
- **A cursor in the REPL's line** (2026-11-29, version 0.0.79).
- **FIND and POSITION with an `:end` past the end of a list** (2026-11-29, version 0.0.80).
- **REMOVE, REDUCE, SORT and six more take strings and vectors** (2026-11-29, version 0.0.81).
- **COUNT, SEARCH and the -IF-NOT functions** (2026-11-29, version 0.0.82).
- **USB hubs** (2026-11-29, version 0.0.83).
- **EHCI and UHCI controllers** (2026-11-29, version 0.0.84).
- **USB sticks** (2026-11-29, version 0.0.85).
- **SHA-512, copy and fill let the other threads run** (2026-11-29, version 0.0.86).
- **The milestones page** (2026-11-30, issues #91 and #92; the system is as it was, and so is its
  version).
- **Community files** (2026-11-30, issue #94; the system is as it was, and so is its version).
- **A 45-minute limit for the CI job** (2026-11-30, issue #93; the system is as it was, and so is
  its version).
- **The TLS handshake waits for its next record** (2026-11-30, version 0.0.87).
- **Manual tables on a phone** (2026-11-30, issue #97; the system is as it was, and so is its
  version).
- **Minimizing, maximizing and other sizes** (2026-11-30, version 0.0.88).
- **A three-minute limit for the host tests** (2026-11-30, issue #122; the system is as it was, and
  so is its version).
- **Parallel CI jobs** (2026-11-30, issue #373; the system is as it was, and so is its version).
- **STRING-TRIM, STRING-LEFT-TRIM and STRING-RIGHT-TRIM** (2026-12-01, version 0.0.89).
- **ALPHA-CHAR-P, DIGIT-CHAR-P and the other character predicates** (2026-12-01, version 0.0.90).
- **Disk space for the power boot** (2026-12-02, issue #380; the system is as it was, and so is its
  version).
- **`*QUERY-IO*`** (2026-12-02, version 0.0.91).
- **PARSE-INTEGER** (2026-12-02, version 0.0.92).
- **Y-OR-N-P and YES-OR-NO-P** (2026-12-02, version 0.0.93).
- **The ANSI test suite** (2026-12-03, issue #381; the system is as it was, and so is its version).
- **Floats** (2026-12-03, version 0.0.94).
- **SQRT, EXP, LOG, SIN, COS, TAN and PI** (2026-12-04, version 0.0.95).
- **RANDOM and random states** (2026-12-04, version 0.0.96).
- **STRING< and the other string comparisons** (2026-12-04, version 0.0.97).
- **Hash tables** (2026-12-05, version 0.0.98).
- **LOOP with its keywords** (2026-12-05, version 0.0.99).
- **The options of DEFSTRUCT** (2026-12-05, version 0.0.100).
- **DECLAIM and PROCLAIM** (2026-12-05, version 0.0.101).
- **MAP and MAP-INTO** (2026-12-05, version 0.0.102).
- **ROTATEF, SHIFTF and PSETF** (2026-12-05, version 0.0.103).
- **PUSHNEW and ADJOIN** (2026-12-05, version 0.0.104).
- **Fill pointers and adjustable vectors** (2026-12-05, version 0.0.105).
- **The keywords of REDUCE** (2026-12-05, version 0.0.106).
- **`*LOAD-PATHNAME*`, MERGE-PATHNAMES, NAMESTRING and TRUENAME** (2026-12-05, version 0.0.107).
- **The FORMAT directives `~F`, `~E`, `~G` and `~$`** (2026-12-05, version 0.0.108).
- **NCONC of a list with itself** (2026-12-05, version 0.0.109).
- **DOTIMES, NTH and NTHCDR refuse a count that is no integer** (2026-12-05, version 0.0.110).
- **Bars for a symbol that could be a number** (2026-12-05, version 0.0.111).
- **HANDLER-BIND and restarts** (2026-12-06, version 0.0.112).
- **The reader's `#` syntax** (2026-12-06, version 0.0.113).
- **A thread stopped while it waits for a disk** (2026-12-06, version 0.0.114).
- **Field widths in kprintf** (2026-12-06, version 0.0.115).
- **A fix for a phantom press of the pointer** (2026-12-06, version 0.0.116).
- **The GC stress boot collects after an interrupt** (2026-12-06, version 0.0.117).
- **Longer limits for the GC stress boot and for a form of the ANSI suite** (2026-12-06, issues #359
  and #430; the system is as it was).
- **WINDOW-SIZE and WINDOW-POSITION take the window manager's lock** (2026-12-06, version 0.0.118).
- **Sara, a small language model** (2026-12-06, version 0.0.119).
- **The debugger** (2026-12-07, version 0.0.120).
- **Backtraces in the debugger** (2026-12-07, version 0.0.121).
- **The second value of READ-FROM-STRING** (2026-12-08, version 0.0.122).
- **A form after `#.` is evaluated once** (2026-12-08, version 0.0.123).
- **HANDLER-CASE clauses for OR, AND and NOT types** (2026-12-08, version 0.0.124).
- **Four host tests that failed by chance** (2026-12-08, issues #360, #363, #336 and #195; the
  system is as it was, and so is its version).
- **WITH-STANDARD-IO-SYNTAX** (2026-12-08, version 0.0.125).
- **FORMATTER, and a function as a control string** (2026-12-08, version 0.0.126).
- **ELT, FILL, REPLACE, SUBSTITUTE, MERGE and the other missing sequence functions** (2026-12-10,
  version 0.0.127).
- **MAKE-SEQUENCE** (2026-12-10, version 0.0.128).
- **MAKE-LIST** (2026-12-10, version 0.0.129).
- **CAAR to CDDDDR, each a place for SETF** (2026-12-10, version 0.0.130).
- **`*READ-SUPPRESS*`, and the loader of /home skips one form that it cannot read** (2026-12-10,
  version 0.0.131).
- **The loader of /home tries a skipped form again at the end of the file** (2026-12-10, version
  0.0.132).
- **README rewrite** (2026-12-10, issue #297; the system is as it was, and so is its version).
- **WRITE and WRITE-TO-STRING** (2026-12-10, version 0.0.133).
- **The kernel's TYPE-ERRORs name the type they wanted** (2026-12-10, version 0.0.134).
- **The older sequence functions signal a TYPE-ERROR for a non-sequence** (2026-12-10, version
  0.0.135).
- **A quicker COERCE** (2026-12-10, version 0.0.136).
- **GENSYM takes an argument, and GENTEMP** (2026-12-10, version 0.0.137).
- **CONSTANTP** (2026-12-10, version 0.0.138).
- **MOST-POSITIVE-FIXNUM and MOST-NEGATIVE-FIXNUM** (2026-12-10, version 0.0.139).
- **The prompt remembers its last values and forms** (2026-12-12, version 0.0.140).
- **APROPOS and APROPOS-LIST** (2026-12-12, version 0.0.141).
- **The 46 list functions that were missing** (2026-12-12, version 0.0.142).
- **Arrays of any shape, and a string that grows** (2026-12-12, version 0.0.143).
- **Vectors of bits** (2026-12-12, version 0.0.144).
- **TYPE-OF answers as SBCL does** (2026-12-12, version 0.0.145).
- **CONCATENATE joins sequences of any kind** (2026-12-12, version 0.0.146).
- **MAKE-SEQUENCE, MERGE, MAP and CONCATENATE take the same types** (2026-12-12, version 0.0.147).
- **The integer functions that were missing** (2026-12-12, version 0.0.148).
- **MACRO-FUNCTION** (2026-12-12, version 0.0.149).
- **USE-PACKAGE and UNUSE-PACKAGE** (2026-12-12, version 0.0.150).
- **EVERY and SOME over several sequences, NOTANY and NOTEVERY** (2026-12-12, version 0.0.151).
- **READ-CHAR, PEEK-CHAR and READ on streams** (2026-12-13, version 0.0.152).
- **`*TERMINAL-IO*`, and four streams that lead to it** (2026-12-13, version 0.0.153).
- **READTABLE-CASE** (2026-12-13, version 0.0.154).
- **Seventy-five minutes for the sanitized boot that collects at every safe point** (2026-12-13,
  issue #506; the system is as it was).
- **The printer variables, and `*READ-BASE*`** (2026-12-13, version 0.0.155).
- **`&environment` in the lambda list of a macro** (2026-12-13, version 0.0.156).
- **SPECIAL declarations** (2026-12-13, version 0.0.157).
- **Bignums** (2026-12-14, version 0.0.158).
- **Ratios** (2026-12-14, version 0.0.159).
- **Complex numbers** (2026-12-14, version 0.0.160).
- **`:default-initargs` in DEFINE-CONDITION** (2026-12-14, version 0.0.161).
- **Destructuring in the parameters of DEFTYPE** (2026-12-14, version 0.0.162).
- **Jaid loads a Lisp file** (2026-12-14, version 0.0.163).
- **RENAME-FILE, and Ctrl-N in Jaid** (2026-12-14, version 0.0.164).
- **The bar has the title of every window** (2026-12-14, version 0.0.165).
- **Lisp indentation and indent guides** (2026-12-14, version 0.0.166).
- **IMPORT, SHADOW, UNINTERN and nine more package functions** (2026-12-16, version 0.0.167).
- **The constants of the floats** (2026-12-16, version 0.0.168).
- **CHAR< and the other character comparisons** (2026-12-16, version 0.0.169).
- **CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR** (2026-12-16, version 0.0.170).
- **READ-SEQUENCE and WRITE-SEQUENCE** (2026-12-16, version 0.0.171).
- **Concatenated and echo streams** (2026-12-16, version 0.0.172).
- **LDB, DPB and the other byte functions** (2026-12-16, version 0.0.173).
- **ROUND, CEILING and the four that give a float** (2026-12-16, version 0.0.174).
- **Ctrl-C stops a long sum** (2026-12-16, version 0.0.175).
- **CI's install step tries three times, and says why it failed** (2026-12-16, issue #487; the
  system is as it was, and so is its version).
- **SETF of GETF** (2026-12-16, version 0.0.176).
- **Pathnames** (2026-12-16, version 0.0.177).
- **Byte streams and FILE-POSITION** (2026-12-16, version 0.0.178).
- **Structures that are lists or vectors** (2026-12-17, version 0.0.179).
- **The pretty printer** (2026-12-17, version 0.0.180).
- **DECODE-FLOAT and its family** (2026-12-17, version 0.0.181).
- **Room for the world on the small test disks** (2026-12-17, issue #564; the system is as it was,
  and so is its version).
- **FDEFINITION** (2026-12-17, version 0.0.186).
- **FIND-METHOD, REMOVE-METHOD, ADD-METHOD and ENSURE-GENERIC-FUNCTION** (2026-12-17, version
  0.0.185).
- **DOCUMENTATION and DESCRIBE** (2026-12-17, version 0.0.184).
- **Metaclasses** (2026-12-17, version 0.0.183).
- **ASIN, ACOS, ATAN and the hyperbolic functions** (2026-12-17, version 0.0.182).
- **More time for the manual's boot, more room for the upgrade boot** (2026-12-17, issues #563 and
  #539; the system is unchanged, and so is its version).
- **The keyword with an empty name** (2026-12-18, version 0.0.187).
- **SETF of SUBSEQ** (2026-12-18, version 0.0.188).
- **The property-list indicator of FIND-CLASS** (2026-12-18, version 0.0.189).
- **STRING-CAPITALIZE, the NSTRING functions and a part to change** (2026-12-18, version 0.0.190).
- **CALL-ARGUMENTS-LIMIT and three more constants** (2026-12-18, version 0.0.191).
- **LOOP goes through the symbols of a package** (2026-12-18, version 0.0.192).
- **REMPROP, COPY-SYMBOL and MAKUNBOUND** (2026-12-18, version 0.0.193).
- **PROG, PROG* and PROG2** (2026-12-18, version 0.0.194).
- **FLOATING-POINT-UNDERFLOW and FLOATING-POINT-INEXACT** (2026-12-18, version 0.0.195).
- **HASH-TABLE-SIZE and the rehash readers** (2026-12-18, version 0.0.196).
- **TRACE and UNTRACE** (2026-12-18, version 0.0.197).
- **LIST-LENGTH** (2026-12-18, version 0.0.198).
- **SPECIAL-OPERATOR-P and LOAD-TIME-VALUE** (2026-12-18, version 0.0.199).
- **A disk for the program that answers the ANSI suite** (2026-12-19, issue #400; the system is as
  it was).
- **OPEN takes every direction and every :IF-EXISTS** (2026-12-19, version 0.0.200).
- **MAKE-LOAD-FORM and MAKE-LOAD-FORM-SAVING-SLOTS** (2026-12-19, version 0.0.201).
- **Logical pathnames** (2026-12-19, version 0.0.202).
- **ENCODE-UNIVERSAL-TIME** (2026-12-19, version 0.0.203).
- **ENSURE-DIRECTORIES-EXIST, FILE-WRITE-DATE and FILE-AUTHOR** (2026-12-19, version 0.0.204).
- **TRUENAME, PROBE-FILE and DIRECTORY answer with one name for a file** (2026-12-19, version
  0.0.205).
- **DIRECTORY follows stars in directories** (2026-12-19, version 0.0.206).
- **STYLE-WARNING** (2026-12-19, version 0.0.207).
- **LOAD takes its keywords and any stream** (2026-12-19, version 0.0.208).
- **COMPILE-FILE** (2026-12-19, version 0.0.209).
- **PROVIDE, REQUIRE and `*MODULES*`** (2026-12-19, version 0.0.210).
- **WITH-COMPILATION-UNIT** (2026-12-19, version 0.0.211).
- **`..` in the name of a file** (2026-12-19, version 0.0.212).
- **FINISH-OUTPUT writes the file** (2026-12-19, version 0.0.213).
- **An OR of ranges as an element type** (2026-12-19, version 0.0.214).
- **Macro characters** (2026-12-19, version 0.0.215).
- **Twenty-nine ANSI tests that answered with other values** (2026-12-19, version 0.0.216).
- **A vector inside a backquote** (2026-12-19, version 0.0.217).
- **CCASE, CTYPECASE and `*BREAK-ON-SIGNALS*`** (2026-12-19, version 0.0.218).
- **DEFINE-SETF-EXPANDER, DEFINE-MODIFY-MACRO and the long form of DEFSETF** (2026-12-19, version
  0.0.219).
- **Compiler macros** (2026-12-19, version 0.0.220).
- **DEFINE-SYMBOL-MACRO** (2026-12-19, version 0.0.221).
- **`*MACROEXPAND-HOOK*`** (2026-12-19, version 0.0.222).
- **The two readers of ARITHMETIC-ERROR** (2026-12-19, version 0.0.223).
- **SLEEP with a part of a second** (2026-12-19, version 0.0.224).
- **A bound that names no part is a TYPE-ERROR** (2026-12-19, version 0.0.225).
- **MACHINE-TYPE, SOFTWARE-TYPE and the other environment functions** (2026-12-19, version 0.0.226).
- **GET-INTERNAL-RUN-TIME** (2026-12-19, version 0.0.227).
- **DRIBBLE, ED and INSPECT** (2026-12-20, version 0.0.228).
- **`*PRINT-CIRCLE*`** (2026-12-20, version 0.0.229).
- **LOOP rejects a loop that is not possible, with a PROGRAM-ERROR** (2026-12-20, version 0.0.230).
- **LOOP reads a type after a variable** (2026-12-20, version 0.0.231).
- **LOOP: NIL for a counter, MINIMIZE with MAXIMIZE, `it`, and a list with an atom at its end**
  (2026-12-20, version 0.0.232).
- **DEFCLASS and DEFGENERIC reject an incorrect form with a PROGRAM-ERROR** (2026-12-20, version
  0.0.233).
- **DEFCLASS before the superclass has a definition** (2026-12-20, version 0.0.234).
- **The call rejects a method that does not agree with its method combination** (2026-12-20, version
  0.0.235).
- **FORMAT: a width that is less than zero is no width** (2026-12-20, version 0.0.236).
- **DEFPACKAGE rejects a definition that is not possible** (2026-12-20, version 0.0.237).
- **A deleted package has no name** (2026-12-20, version 0.0.238).
- **CONTINUE for three package errors** (2026-12-20, version 0.0.239).
- **The declaration names of the standard, and a check in PROCLAIM** (2026-12-20, version 0.0.240).
- **COMPILE-FILE expands the macros of a program** (2026-12-21, version 0.0.241).
- **The forms in a MACROLET at the top level of a file** (2026-12-21, version 0.0.242).
- **A circular list, a hash table and an array in a compiled file** (2026-12-21, version 0.0.243).
- **A Ctrl-C while the listener reads a line** (2026-12-21, version 0.0.244).
- **A call of an object that is no function is a TYPE-ERROR** (2026-12-21, version 0.0.245).
- **FIND, POSITION and COUNT on a list that ends in an atom** (2026-12-21, version 0.0.246).
- **A function as the text of a condition** (2026-12-21, version 0.0.247).
- **A vector of the element type NIL is a string** (2026-12-21, version 0.0.248).
- **`*READ-DEFAULT-FLOAT-FORMAT*`** (2026-12-21, version 0.0.249).
- **VALUES, THE and APPLY are places** (2026-12-21, version 0.0.250).
- **A generic function with too few arguments** (2026-12-21, version 0.0.251).
- **MAKE-SEQUENCE, MERGE, MAP and CONCATENATE ask SUBTYPEP about a type** (2026-12-21, version
  0.0.252).
- **COERCE refuses a type with two kinds of vector** (2026-12-21, version 0.0.253).
- **READ-BYTE and WRITE-BYTE through the composite streams** (2026-12-21, version 0.0.254).
- **`(declaim (declaration name))`, and a warning for an unknown declaration** (2026-12-21, version
  0.0.255).
- **SLOT-VALUE on structures and conditions** (2026-12-21, version 0.0.256).
- **SUBTYPEP knows the ratios and the floats of a range** (2026-12-22, version 0.0.257).
- **A NOT of an AND of classes does not fill the heap** (2026-12-22, version 0.0.258).
- **A range of SINGLE-FLOAT or DOUBLE-FLOAT takes an end of its kind only** (2026-12-22, version
  0.0.259).
- **A definition that needs the package of an application is in a new world** (2026-12-22, version
  0.0.260).
- **The loader of /home evaluates a form that fails one time** (2026-12-22, version 0.0.261).
- **A definition from a prompt with another reader means the same after a restart** (2026-12-22,
  version 0.0.262).
- **The system reads its own files with the standard reader** (2026-12-22, version 0.0.263).
- **`~E` writes the subsequent power of ten when its digits round up** (2026-12-23, version
  0.0.264).
- **EVAL and LOAD take the forms at the top level one at a time** (2026-12-23, version 0.0.265).
- **A reader of a condition is a method** (2026-12-23, version 0.0.266).
- **ASDF 3.3.7 runs on ClaraOS, as a package** (2026-12-23, version 0.0.267).
- **CHAR-NAME gives the Unicode name of an ASCII character** (2026-12-23, version 0.0.268).
- **Conditions: two initargs for a slot, a class as a type, and a report that fails** (2026-12-23,
  version 0.0.269).
- **`(setf (find-class name) class)`** (2026-12-23, version 0.0.270).
- **STEP and FUNCTION-KEYWORDS, and four corrections to the symbols of COMMON-LISP** (2026-12-23,
  version 0.0.271).
- **EQUALP compares two hash tables by their entries, and two instances with EQ** (2026-12-23,
  version 0.0.272).
- **NIL is a name for a local function** (2026-12-23, version 0.0.273).
- **Of two `:allow-other-keys` in a call, the first one counts** (2026-12-23, version 0.0.274).
- **The reader: `#1A` of each vector, `#S` with a character as a slot name, and a label of any
  size** (2026-12-23, version 0.0.275).
- **PSETF evaluates one pair after the other** (2026-12-23, version 0.0.276).
- **DEFVAR, DEFPARAMETER, DEFCONSTANT and DEFMACRO keep their text** (2026-12-23, version 0.0.277).
- **SUBTYPEP knows the lengths in the shape of an array, and compares two FUNCTION types**
  (2026-12-23, version 0.0.278).
- **A read of an element of a vector of the element type NIL is an error** (2026-12-23, version
  0.0.279).
- **STRING gives a string as it is** (2026-12-23, version 0.0.280).
- **STREAM-ELEMENT-TYPE of a broadcast stream with no streams is T** (2026-12-23, version 0.0.281).
- **The pretty printer and PRINT-OBJECT give out the labels of `*PRINT-CIRCLE*`** (2026-12-23,
  version 0.0.282).
- **`()` in the place of a parameter is an empty pattern** (2026-12-23, version 0.0.283).
- **The reader takes a token of any length** (2026-12-23, version 0.0.284).
- **A name conflict has a restart** (2026-12-23, version 0.0.285).
- **The self-test asks for a collection after it makes two times the heap** (2026-12-23, version
  0.0.286).
- **After a full heap, the collector runs when a handler has the condition** (2026-12-23, version
  0.0.287).
- **The printer gives back the digits of an integer** (2026-12-23, version 0.0.288).
- **The kernel frees a page table that has no entries** (2026-12-23, version 0.0.289).
- **The listener collects between two forms** (2026-12-23, version 0.0.290).
- **The other threads run while a long sum runs** (2026-12-23, version 0.0.291).
- **The printer writes the space as `#\ `** (2026-12-23, version 0.0.292).
- **With `*print-readably*`, the printer writes a symbol for the standard readtable** (2026-12-23,
  version 0.0.293).
- **With `*print-readably*`, an array that `#nA` cannot write is an error** (2026-12-23, version
  0.0.294).
- **The reader accepts the text of a random state** (2026-12-23, version 0.0.295).
- **PRINT-UNREADABLE-OBJECT writes the spaces of the standard** (2026-12-23, version 0.0.296).
- **A keyword with no value is a PROGRAM-ERROR for MAKE-INSTANCE** (2026-12-23, version 0.0.297).
- **Too many arguments are a PROGRAM-ERROR when no method fits** (2026-12-23, version 0.0.298).
- **A shared slot gets an inherited initform** (2026-12-23, version 0.0.299).
- **A method is a STANDARD-OBJECT** (2026-12-23, version 0.0.300).
- **CLASS-NAME and `(setf class-name)` are generic functions** (2026-12-23, version 0.0.301).
- **ADD-METHOD and four more are generic functions** (2026-12-23, version 0.0.302).
- **The body of a DEFTYPE is in a block** (2026-12-23, version 0.0.303).
- **IMAGPART of a negative float is -0.0** (2026-12-23, version 0.0.304).
- **MAKE-STRING-OUTPUT-STREAM uses `:element-type`** (2026-12-23, version 0.0.305).
- **SXHASH gives two symbols of one name one code** (2026-12-23, version 0.0.306).
- **SXHASH gives 0.0 and -0.0 one code** (2026-12-23, version 0.0.307).
- **SUBTYPEP goes by the standard for two COMPLEX types** (2026-12-23, version 0.0.308).
- **EXPORT of a symbol that the package does not have is a PACKAGE-ERROR** (2026-12-23, version
  0.0.309).
- **EXPORT looks at the packages that use the package** (2026-12-23, version 0.0.310).
- **MAKE-CONDITION takes an OR and an AND of types** (2026-12-23, version 0.0.311).
- **A time zone can be a ratio** (2026-12-23, version 0.0.312).
- **DEFGENERIC removes the methods that its earlier form made** (2026-12-23, version 0.0.313).
- **SETF signals an UNDEFINED-FUNCTION for a place with no writer, and the ANSI harness runs a test
  again** (2026-12-23, version 0.0.314).
- **A `.` in a path is the directory that it is in** (2026-12-24, version 0.0.315).
- **Emma shows the kinds of a Lisp text in colours** (2026-12-24, version 0.0.316).
- **Two presses highlight a word, and three presses a line** (2026-12-24, version 0.0.317).
- **The wheel of a mouse moves a text** (2026-12-24, version 0.0.318).
- **The list of applications has categories** (2026-12-24, version 0.0.319).
- **The Console shows what the system says on the serial port** (2026-12-24, version 0.0.320).
- **DEFGENERIC says in its own words what a method combination does not take** (2026-12-24, version
  0.0.321).
- **A slot that the instances shared keeps its value in each instance** (2026-12-24, version
  0.0.322).
- **A place that no function writes is an undefined function, in one wording** (2026-12-24, version
  0.0.323).
- **DEFUN refuses a function `(setf car)`** (2026-12-24, version 0.0.324).
- **The text of a method names the class FUNCTION** (2026-12-24, version 0.0.325).
- **REINITIALIZE-INSTANCE says what it does** (2026-12-24, version 0.0.326).
- **SUBSEQ refuses a part past the end of a list** (2026-12-24, version 0.0.327).
- **HANDLER-CASE looks at the list after the type of a clause** (2026-12-24, version 0.0.328).
- **A method of PRINT-OBJECT writes to the line of the pretty printer** (2026-12-24, version
  0.0.329).
- **A broadcast stream and an echo stream know their column from the stream below** (2026-12-24,
  version 0.0.330).
- **A DEFUN of a traced name keeps the trace** (2026-12-24, version 0.0.331).
- **A deleted package takes no name** (2026-12-24, version 0.0.332).
- **`~E` with a width writes the digits of a small float** (2026-12-24, version 0.0.333).
- **A condition type that is defined again gets its new parents** (2026-12-24, version 0.0.334).
- **Quicklisp runs on ClaraOS, as a package** (2026-12-24, issue #358; the system is as it was).
- **SUBTYPEP keeps its answers for closed types** (2026-12-24, version 0.0.335).
- **The ANSI harness gives a new process the tests that wait for a second run** (2026-12-24, issue
  #674; the system is as it was).
- **LOAD lets the collector run after each form** (2026-12-24, version 0.0.336).
- **Each stream knows its column, and `~T` counts from it** (2026-12-24, version 0.0.337).
- **Settings selects a time zone with a part of an hour** (2026-12-24, version 0.0.338).
- **DEFMETHOD calls a program's method of ADD-METHOD** (2026-12-24, version 0.0.339).
- **Backspace on the console goes back to the row above** (2026-12-24, version 0.0.340).
- **The cursor after a line that fills its row** (2026-12-24, version 0.0.341).
- **The console drops the escape sequences of the serial port** (2026-12-24, version 0.0.342).
- **The close box of Emma answers while the row asks** (2026-12-24, version 0.0.343).
- **The close box of Emma answers while forms run** (2026-12-24, version 0.0.344).
- **A Ctrl-C after Enter gets an answer** (2026-12-24, version 0.0.345).
- **A stopped thread waits for the answer of the sound card** (2026-12-24, version 0.0.346).
- **The printer writes bars where SBCL writes them** (2026-12-24, version 0.0.347).
- **The time follows the machine's own clock** (2026-12-24, version 0.0.348).
- **`make run` does not give a machine an older build** (2026-12-24, issue #141; the system is as it
  was).
- **FORCE-OUTPUT adds to its file** (2026-12-24, version 0.0.349).
- **Violet, an IRC client** (2026-12-24, version 0.0.350).
- **The community files in the new voice** (2026-12-24, issue #480; the system is as it was).
- **Titles that name the change** (2026-12-24, issue #481; the system is as it was).
- **The user manual in the new voice** (2026-12-24, issue #479; the system is as it was).
- **Decisions with no change to the system** (2026-12-24, issues #672, #677, #482 and #483; the
  system is as it was).
- **The memory boot stops the bar's clock** (2026-12-25, issue #698; the system is as it was).
- **No empty row after a line that fills its row** (2026-12-25, version 0.0.351).
- **Bars around names that NFKC changes** (2026-12-25, version 0.0.352).
- **An `:io` stream sends only what changed** (2026-12-25, version 0.0.353).
- **Violet signs in with SASL** (2026-12-25, version 0.0.354).
- **A password for the IRC server** (2026-12-25, version 0.0.355).
- **Violet answers CTCP** (2026-12-25, version 0.0.356).
- **A cursor in the line that you type** (2026-12-25, version 0.0.357).
- **Lines that are not UTF-8 show as Latin-1** (2026-12-25, version 0.0.358).
- **Short documents: CLAUDE.md, ROADMAP.md and DESIGN.md** (2026-12-25, issues #696, #694 and #695;
  the system is as it was).
- **A fetch finds the end of the head** (2026-12-25, version 0.0.359).
- **No `printf: I/O error` in the log of a boot that passes** (2026-12-25, issue #314; the system is
  as it was).
- **A QEMU that does not stop gets SIGKILL** (2026-12-25, issue #522; the system is as it was).
- **More patience for the long fetch of the host tests** (2026-12-25, issue #362; the system is as
  it was).
- **session-cost.py keeps only the sessions that worked here** (2026-12-25, issue #379; the system
  is as it was).
- **EHCI takes a port back from its companion** (2026-12-25, version 0.0.360).
- **A volume that is gone** (2026-12-25, version 0.0.361).
- **A second start of USB keeps the sticks** (2026-12-25, version 0.0.362).
- **A click puts the cursor in the line** (2026-12-25, version 0.0.363).
- **Ctrl-X cuts from the line, and typing replaces the highlight** (2026-12-25, version 0.0.364).
- **Delete at the end of a line takes back a character** (2026-12-25, version 0.0.365).
- **Keys of a shell in a REPL window** (2026-12-25, version 0.0.366).
- **The window follows the cursor** (2026-12-25, version 0.0.367).
- **A file keeps the typed lines** (2026-12-25, version 0.0.368).
- **A form of several lines comes back line after line** (2026-12-25, version 0.0.369).
- **The arrows find the lines that begin with what you typed** (2026-12-25, version 0.0.370).
- **Decisions with no change to the system** (2026-12-25, issues #686, #693, #169 and #170; the
  system is as it was).
- **A key over a highlight works while keys wait** (2026-12-26, version 0.0.371).
- **A device that comes during a look at an xHCI port** (2026-12-26, version 0.0.372).
- **Bars around a name whose characters compose** (2026-12-26, version 0.0.373).
- **make -j with the goals of the boots ends under GNU make 3.81** (2026-12-26, issue #710; the
  system is as it was).
- **tools/run.sh reads to the end** (2026-12-26, issue #701; the system is as it was).
- **A check of its own for the append to the history** (2026-12-26, issue #707; the system is as it
  was).
- **A boot types the new keys into a REPL window** (2026-12-26, issue #706; the system is as it
  was).
- **Escape gives up the /connect** (2026-12-26, version 0.0.374).
- **TLS and the network wipe a password after they send it** (2026-12-26, version 0.0.375).
- **Find in Emma uses SEARCH** (2026-12-26, version 0.0.376).
- **Find in Emma is exact when you type a capital** (2026-12-26, version 0.0.377).
- **Find backwards in Emma** (2026-12-26, version 0.0.378).
- **Emma finds as you type** (2026-12-26, version 0.0.379).
- **Which match of how many, and the other matches on amber** (2026-12-26, version 0.0.380).
- **One text to find for all windows of Emma** (2026-12-26, version 0.0.381).
- **Replace in Emma** (2026-12-26, version 0.0.382).
- **The hint shows where a pair of parentheses ends** (2026-12-26, version 0.0.383).
- **Emma says where the other parenthesis is** (2026-12-26, version 0.0.384).
- **Tab lays out a line in Emma** (2026-12-26, version 0.0.385).
- **Ctrl with an arrow has a code of its own** (2026-12-26, version 0.0.386).
- **A stream of bytes sends each part that it wrote over** (2026-12-26, version 0.0.387).
- **clara:copy-file copies a piece at a time** (2026-12-26, version 0.0.388).
- **RENAME-FILE moves a directory into another directory** (2026-12-26, version 0.0.389).
- **Jaid moves a file on its own volume by its entry** (2026-12-26, version 0.0.390).
- **Ctrl-N renames a directory in Jaid** (2026-12-26, version 0.0.391).
- **Jaid copies, moves and carries a directory** (2026-12-26, version 0.0.392).
- **A window of Jaid sees what another one did** (2026-12-26, version 0.0.393).
- **The way up to the volumes is always there** (2026-12-26, version 0.0.394).
- **A volume answers to its label** (2026-12-26, version 0.0.395).
- **A backtrace shows a call as the caller wrote it** (2026-12-26, version 0.0.396).
- **The debugger shows the variables of a call by name** (2026-12-26, version 0.0.397).
- **Ctrl-C stops a form in the debugger** (2026-12-26, version 0.0.398).
- **A thread that fails waits in a debugger window** (2026-12-26, version 0.0.399).
- **The rules files in the new voice** (2026-12-26, issue #712; the system is as it was).
- **DESIGN.md compared with the code** (2026-12-26, issue #711; the system is as it was).
- **Comments name the limit of a USB change bit** (2026-12-27, issue #717; the system is as it was).
- **The DHCP check waits for the third question** (2026-12-27, issue #731; the system is as it was).
- **The walk of Emma's keys has room below each count** (2026-12-27, issue #721; the system is as it
  was).
- **Bars around a name only where SBCL writes them** (2026-12-27, version 0.0.400).
- **The boot report says the label of a volume** (2026-12-27, version 0.0.401).
- **A copy of a directory that stops takes away what it made** (2026-12-27, version 0.0.402).
- **How long a copy of a file blocks the writes** (2026-12-27, issue #724; the system is as it was).
- **The frames and the memory of what arrives forget a secret** (2026-12-27, version 0.0.403).
- **A boot looks for a secret in the memory of the network** (2026-12-27, issue #719; the system is
  as it was).
- **The names of the variables cost less heap** (2026-12-27, version 0.0.404).
- **A parameter whose cell is not made yet shows its argument** (2026-12-27, version 0.0.405).
- **The debugger refuses to set a variable that a closure copies** (2026-12-27, version 0.0.406).
- **A boot types a restart in the debugger window of an application** (2026-12-27, issue #728; the
  system is as it was).
- **The debugger returns from a call and starts it again** (2026-12-27, version 0.0.407).
- **Ctrl-C offers CONTINUE** (2026-12-27, version 0.0.408).
- **The bar grows with its letters** (2026-12-27, version 0.0.409).
- **A new window stays on the screen** (2026-12-27, version 0.0.410).
- **The pointer shows the text that it carries** (2026-12-27, version 0.0.411).
- **A REPL and Emma take a dropped text** (2026-12-27, version 0.0.412).
- **The Applications list works with the keys** (2026-12-27, version 0.0.413).
- **Alt with the arrows maximizes and minimizes** (2026-12-27, version 0.0.414).
- **All four edges and corners give another size** (2026-12-27, version 0.0.415).
- **A window follows its edge** (2026-12-27, version 0.0.416).
- **The windows share the room of the bar** (2026-12-27, version 0.0.417).
- **What you set is kept as text** (2026-12-27, version 0.0.418).
- **The order of the Applications list is kept as text** (2026-12-27, version 0.0.419).
- **Any file can add a line to Settings** (2026-12-27, version 0.0.420).
- **Settings takes text** (2026-12-27, version 0.0.421).
- **You choose what opens at the start** (2026-12-27, version 0.0.422).
- **move-up and move-down say which line** (2026-12-27, version 0.0.423).
- **Settings changes the order of the list** (2026-12-27, version 0.0.424).
- **Bold and italic in Settings** (2026-12-27, version 0.0.425).
- **The colours go across an upgrade** (2026-12-27, version 0.0.426).
- **The Settings window takes other sizes** (2026-12-27, version 0.0.427).
- **The letters of the bar up to 24 pixels** (2026-12-27, version 0.0.428).
- **Wait for the Faulty thread to end, not for its window to close** (2026-12-28, issue #751; the system is as it was).
- **Draw ENCODE-UNIVERSAL-TIME.1 again on a pre-1900 draw** (2026-12-28, issue #748; the system is as it was).
- **More Tab in the walk of Emma's keys, so every seed lays out lines** (2026-12-28, issue #733; the system is as it was).
- **Bars around a name of a digit and a cased letter beyond ASCII** (2026-12-28, version 0.0.429).
- **A test that a lost USB change does no harm** (2026-12-28, issue #735; the system is as it was).
- **A boot looks at the freed page of a secret send** (2026-12-28, version 0.0.430).
- **A test that a piece after a close begins gets zeros** (2026-12-28, issue #737; the system is as it was).
- **The manual's transcript lines fit the box** (2026-12-28, issue #747; the system is as it was).
- **The GC stress boot of compiled code reads its forms from a variable of texts** (2026-12-28, issue #750; the system is as it was).
- **The GC stress boot of the evaluator tests CONTINUE in the debugger** (2026-12-28, issue #741; the system is as it was).
- **Ctrl-C at a long product or division offers CONTINUE** (2026-12-28, version 0.0.431).
- **The compiler shares names of COMMON-LISP only** (2026-12-28, issue #739; the system is as it was).
- **The debugger steps from call to call** (2026-12-28, version 0.0.432).
- **A newer version that fails to load keeps the older one** (2026-12-28, version 0.0.433).
- **A source can be a directory of a volume** (2026-12-28, version 0.0.434).
- **What a package defines outside its own packages goes with it** (2026-12-28, version 0.0.435).
- **An application's file is read when the package is installed** (2026-12-28, version 0.0.436).
- **Parker's window asks the sources at Ctrl-R** (2026-12-28, version 0.0.437).
- **A package can need a version of another** (2026-12-28, version 0.0.438).
- **Ctrl-C copies the name of a package in Parker** (2026-12-28, version 0.0.439).
- **Parker's sources are kept** (2026-12-28, version 0.0.440).
- **A line in Settings for each package source** (2026-12-28, version 0.0.441).
- **A page that lists the packages** (2026-12-28, issue #118; the system is as it was).
- **The build makes a session that tries each package** (2026-12-28, issue #119; the system is as it was).
- **One key signs the systems and the packages** (2026-12-28, issue #111; the system is as it was).
- **The cursor at the first prompt** (2026-12-28, version 0.0.442).
- **Paste at the first prompt** (2026-12-28, version 0.0.443).
- **Emoji at the first prompt** (2026-12-28, version 0.0.444).
- **The console keeps one copy of the line helpers** (2026-12-28, version 0.0.445).
- **The console keeps the rows that leave the screen** (2026-12-28, version 0.0.446).
- **A line that goes on begins where its form has it** (2026-12-28, version 0.0.447).
- **`~T` counts the column of a line across calls** (2026-12-30, issue #202; the system is as it was).
- **YES-OR-NO-P rings a bell** (2026-12-30, version 0.0.448).
- **END-OF-FILE names its stream** (2026-12-30, version 0.0.449).
- **The report of a condition runs when the condition is written** (2026-12-30, version 0.0.450).
- **A structure slot holds its type** (2026-12-30, version 0.0.451).
- **FILE-POSITION moves a string stream that is written to** (2026-12-30, version 0.0.452).
- **MACHINE-VERSION and the names of the site** (2026-12-30, version 0.0.453).
- **INSPECT shows arrays, and DRIBBLE records warnings** (2026-12-30, version 0.0.454).
- **The type names that were there already** (2026-12-30, issue #306; the system is as it was).
- **A thread, a lock and an event have classes** (2026-12-30, version 0.0.455).
- **An object with no name shows its address** (2026-12-30, version 0.0.456).
- **OBJECT-AT finds the object at an address** (2026-12-30, version 0.0.457).
- **Structures and arrays break over lines** (2026-12-30, version 0.0.458).
- **The font of the windows of text stays** (2026-12-30, issue #175; the system is as it was).
- **An open window takes another font** (2026-12-30, version 0.0.459).
- **Rows as lines of text for fonts of many widths** (2026-12-30, version 0.0.460).
- **Styles for the text of a terminal** (2026-12-30, version 0.0.461).
- **A tab keeps its place at another width** (2026-12-30, version 0.0.462).
- **Emoji in Emma** (2026-12-30, version 0.0.463).
- **Emoji in Jaid, Parker and Settings** (2026-12-30, version 0.0.464).
- **The Emoji application** (2026-12-30, version 0.0.465).
- **A copy from a terminal keeps what joins an emoji** (2026-12-30, version 0.0.466).
- **An emoji that is a letter until told takes one cell** (2026-12-30, version 0.0.467).
- **Emoji sequences written without U+FE0F** (2026-12-30, version 0.0.468).
- **Characters that show nothing** (2026-12-30, version 0.0.469).
- **Highlighting with the keyboard in Emma** (2026-12-30, version 0.0.470).
- **Shift with Ctrl-C and Ctrl-V** (2026-12-30, version 0.0.471).
- **A line in Settings for the colour of the highlight** (2026-12-30, version 0.0.472).
- **A window follows a held pointer** (2026-12-30, version 0.0.473).
- **A REPL window keeps its rows while the heap has room** (2026-12-30, version 0.0.474).
- **The title of a REPL window says how far back it looks** (2026-12-30, version 0.0.475).
- **A pasted line is coloured as it comes** (2026-12-30, version 0.0.476).
- **The package and the thread of the REPL** (2026-12-30, version 0.0.477).
- **A removal takes back definitions in other packages** (2026-12-30, version 0.0.478).
- **Keys for the size of a window** (2026-12-30, version 0.0.479).
- **The cleanup of a directory copy at a kernel** (2026-12-30, version 0.0.480).
- **OUT shows the values that a frame returned** (2026-12-30, version 0.0.481).
- **Ctrl-C at a long read or print offers CONTINUE** (2026-12-30, version 0.0.482).
- **Emma keeps an emoji whole at the edge** (2027-01-01, version 0.0.483).
- **A flag or a joined emoji draws as one picture** (2027-01-01, version 0.0.484).
- **A REPL window highlights text with the keyboard** (2027-01-01, version 0.0.485).
- **Alt and Shift move a window by a step** (2027-01-01, version 0.0.486).
- **A highlight holds its place across a tab at another width** (2027-01-01, version 0.0.487).
- **DRIBBLE records the debugger's lines** (2027-01-01, version 0.0.488).
- **SUBTYPEP of a standalone VALUES type** (2027-01-01, version 0.0.489).
- **A saved world sheds its glyphs** (2027-01-01, version 0.0.490).
- **PRINT.SINGLE-FLOAT.4 is drawn again on an unlucky draw** (2027-01-01, issue #766; the system is as it was).
- **Method parameter congruence** (2027-01-01, issue #298; the system is as it was).
- **Classes that wait for a superclass** (2027-01-01, version 0.0.491).
- **CHANGE-CLASS of a class itself** (2027-01-01, version 0.0.492).
- **Readers of the metaobject protocol** (2027-01-01, version 0.0.493).
- **Slots get a class of their own** (2027-01-01, version 0.0.494).
- **Generic functions get a program's own class** (2027-01-01, version 0.0.495).
- **CLOS dependents** (2027-01-01, version 0.0.496).
- **HANDLER-CASE takes any type that TYPEP knows** (2027-01-01, version 0.0.497).
- **FORMATTER parses the control string once** (2027-01-01, version 0.0.498).
- **TRACE accepts more of the system's functions** (2027-01-01, version 0.0.499).
- **A macro character's function learns the form around it** (2027-01-01, version 0.0.500).
- **A comma inside a backquoted structure or array** (2027-01-01, version 0.0.501).
- **Parentheses follow the readtable in a REPL window** (2027-01-01, version 0.0.502).
- **ED opens the text that defined a function** (2027-01-01, version 0.0.503).
- **FMAKUNBOUND takes out a class's accessor too** (2027-01-01, version 0.0.504).
- **A full stack reaches HANDLER-BIND once** (2027-01-01, version 0.0.505).
- **RANDOM begins the first state from the device** (2027-01-01, version 0.0.506).
- **CHAR-UPCASE and CHAR-DOWNCASE reach beyond ASCII** (2027-01-01, version 0.0.507).
- **ALPHA-CHAR-P and DIGIT-CHAR-P reach beyond ASCII** (2027-01-01, version 0.0.508).
- **Colours for the parentheses at the first prompt** (2027-01-01, version 0.0.509).
- **History for the lines typed at the first prompt** (2027-01-01, version 0.0.510).
- **A leaning letter reaches into the cell beside it** (2027-01-01, version 0.0.511).
- **OUT shows the values that processor code returned** (2027-01-02, version 0.0.512).
