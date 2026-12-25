# Rules: The world and the system

This file has the rules for work on this part of ClaraOS: the world, saved images of the world, upgrades, a world made again, shutting down, releases at claraos.org, Parker and its packages, ASDF, Quicklisp.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The world and the system" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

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
