# Rules: The world and the system

This part of ClaraOS is the world and the system around it. It covers saved images of the world, upgrades,
a world made again, the shutdown, releases at claraos.org, Parker and its packages, ASDF and Quicklisp.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The world and the system" of `DESIGN.md` has the decisions.

## Saved images: `write-image` and room on the volume

- **Only a world replaces its old copy in place.** Every file is written beside the one that it replaces
  (`put-file` in `lisp/fat.lisp`). A world goes where the one before it was, but only when the volume has
  no room for both (`write-image`, which `clara:save-image` writes through). The older world's entry and
  clusters go first. A stop before the newer world has its entry leaves a machine that starts from its
  files. Write nothing else that way, because a file that is half there is worse than one that is not
  written (issue #140, `DESIGN.md`, Images).
- **When there is no room, touch nothing, and give both sizes to a tenth of a mebibyte.** Round one up and the other down, so that they never read the same. `finish` in
  `lisp/system.lisp` adds how the machine stops without a save, because nothing else says it at that moment.
- **To fill a volume at a prompt, use `clara.unsafe:allocate-memory` and `clara.fat:write-file`.**
  `tools/power.txt` does it. It leaves half a world's room, or takes nothing when the volume has less than
  that free already. The disk of the kernels that check themselves often has less (issue #380). To make a
  world larger than what is left, put a string in a variable. Set the variable to NIL again to make the
  world small, since an image is made after a collection.
- **Ask for the end of a "no room" message, not for all of it.** Its numbers differ from machine to machine.
- **The host tests have a small volume and a disk that stops.** `world-of` and `world-on` give a volume of
  400 clusters. A disk there stops at every request of a save, both ways. Their machine has 4 MiB of
  memory, so no world there is larger than that. A volume of the kind 32 is 33 MiB at the least, so one
  world never fills it.
- **The host's checker holds `note-free` to account after the boots that fill a volume on x86_64.** A
  volume of the kind 32 keeps that count of its free clusters.
  The checker of macOS ends well when that count is all that it would change, and says `Fix?`.
  `tools/boottest.sh` takes that question for a finding.
- **Read a COMMON-LISP internal with `cl::` inside the CLARA section of `lisp/boot.lisp`.** `save-image`
  is in that section, so a bare `%before-save` there reads `CLARA::%before-save`, not the
  `COMMON-LISP::%before-save` that the DEFVAR made. A runtime "has no value" error is the sign.

## The system's name and directory: `$(SYSTEM)`, `build/system.name`

- **A build has a name, `$(SYSTEM)`.** The Makefile makes it from the version and eight digits worked out
  from `SYSTEM_SRCS`. That list has all the sources of the two kernels and of `lisp/`. Add each new kind of
  source that goes into a kernel or onto the boot volume to that list. The files are the Makefile,
  `tools/system.py`, `kernel/system.c` and `kernel/boot.c`.
- **The name is also the system's directory on the boot volume.** Both kernels have the name
  (`clara_system`). The directory holds the system's files, a second copy of its kernels and its
  `manifest`. The kernel reads its own directory and no other.
- **Never write the digits of a system's path by hand.** They change with every edit. In Lisp, ask
  `(clara.system:system-file "boot.lisp")`. A session writes `{{system}}` and `{{version}}`, and
  `tools/boottest.sh` fills them in. The manual shows such a name only in a `<pre>` that nothing types.
- **`/clara/<name>` in LOAD still finds a file of the system among the files that the boot read.** An
  application that is installed by a bare name is a file of the system's directory
  (`clara.windows:*application-directory*`).
- **`make build/system-other/stamp` makes a second system.** It uses the same sources under the name
  `<version>-other`, as `build/system-other/esp`, for two links. A name that begins with `broken` gets a
  boot.lisp that is no Lisp.
- **Never put `.SECONDARY:` in the Makefile.** With it, make does not relink a kernel when the system's
  name changes. The kernel then looks for a directory that the build did not make.
- **`build/system.name` holds the name, and each product of the name depends on it.** Without
  `.SECONDARY:` the same failure came when the name went back to one that was built before. A change to a
  Lisp file that was built and taken out again does that, and the old object is older than the kernels.
  So `build/system.name` is written only when the name changes, and the object with the name in it
  depends on that file. The rule that fills the system's directory stops the build when a kernel does not
  name that system. Make each other thing that comes from the name depend on that file too.

## The handoff: `kernel/boot.c`

- **The handoff works with files before a line of Lisp runs.** It uses the firmware's file system, so it
  holds when the Lisp does not start.
- **`\clara\starts` counts the starts that did not come to a prompt.** The handoff writes the count plus
  one, with a number of this start's own behind it. `clara.system::came-to-prompt` deletes the file. After
  one such start, the image is not read (`image_passed_over`).
- **`\clara\next` names a system to try.** It says "try <name>". The old kernel's handoff turns that into
  "tried <name>", then has the firmware load and start the new system's kernel in its place
  (`start_system`). When it finds "tried" at a later start, it writes "failed <name>". Lisp sees all of
  that as `(clara.unsafe:start-state)`.
- **Try a change to the handoff on both architectures.** Their firmware is not the same program. Use the
  `-upgrade`, `-at-once` and `-trial` boots of `make test`.

## Upgrades: `take` and `settle` in `lisp/system.lisp`

- **`take` copies in an order that lets a machine stop anywhere.** It copies a system's directory from
  another volume and holds each file against the manifest (`take-file`, `clara.unsafe:sha-512`). It copies
  the manifest last, and then writes `/clara/next`. The host tests look at the volume after each refusal.
- **`settle` is what a start does about the system.** `start` calls it. A system on trial takes the old
  one's place (`commit`). A failed trial is said and marked. A disk that says `/clara/at-once` is taken
  from at once. Then the start has come to its prompt.
- **Upgrades use `clara.fat`, never OPEN or WITH-OPEN-FILE.** Under SBCL those two are the host's.
- **Only add to the form of the manifest.** Every older system that upgrades to a newer one reads it. A
  reader passes over a line that it does not know.
- **Host test helpers for upgrades: `system-tree`, `two-disks`.** `system-tree` makes a system's directory
  with a right manifest or a wrong one. `two-disks` makes a machine with its own disk and another.
  `clara.host:set-start-state` sets what the kernel says of the start.

## A world made again: `carry`, `make-world`, `tell`, `know`

- **At the shutdown, the world that leaves writes `/clara/carried` when `/clara/next` names a system to
  try.** That is `carry`, in `finish`.
- **`make-world` makes a world from the files in a fixed order.** The order is the window manager (when
  the account says that it ran, with `*holding*` true), the text (`load-home`), the account (`arrive`),
  what `clara.windows:*opens*` names (`open-first`), and the save. `catch-up` is what a start does for a
  world that came as an image.
- **`carry` takes its list from `kept-settings`.** That is `*settings*` and the variable of each line of
  Settings. So `clara.system:*releases*` goes across an upgrade, and `*release-key*` does not.
- **A line about how a world came to be what it is begins with `home:` or `world:`.** It goes through
  `tell`, which keeps it for `(clara.system:report)`.
- **Only add to the form of the account.** The next system reads it, as it reads the manifest. It has forms
  of keywords and strings, one to a line.
- **Call `know` for each file of `/home` that you load or write.** A world knows the text that it has
  (`*known*`). Without `know`, the next start in that world evaluates the forms again.
- **In the host tests, a start with `:resumed t` keeps what the test before left.** Such a world goes on
  in the same SBCL. What the test before left in `*known*` and `*follows*` is what that world knows. A
  test that needs other values sets them. `trial-disk` gives a machine a system on trial, with an account
  and a `/home`.
- **Give a test machine its screen after its disks, with `new-desk :machine nil`.** The screen of the
  machine before is memory that belongs to the disk by then. A window manager that draws there writes
  into the volume's table.
- **A line that you wait for with `^W` comes once in the whole log.** So the world of `tools/trial.txt`
  that stands still says a different thing the second time.

## Releases: `take-release`, `kernel/ed25519.c`

- **Keep the checks of a system in `take`, once, for both sources.** `take` copies a system through a
  function that reads a file of it by name, from a volume or from a web server (`from-volume`,
  `take-release`). The files are `tools/release.py` and `lisp/system.lisp`.
- **C checks a signature, in `kernel/ed25519.c`.** It holds itself against the examples of RFC 8032 at
  every boot. `python3 tools/release.py constants` works out the numbers that are written there.
- **Under SBCL, `clara.host:ed25519-sign` signs what a test offers.** The host test helpers `release` and
  `machine-and-releases` use it. No key is in the repository. `make test` makes one for the run, in `build/`.

## Publication at claraos.org: `*releases*`, `*release-key*`, `make release`

- **The place and the public key are in `lisp/system.lisp`.** They are `clara.system:*releases*`,
  `https://claraos.org/releases/`, and `clara.system:*release-key*`. `DESIGN.md` has what was decided.
- **Keep the form of the `defvar` line of `*release-key*`.** The Makefile reads the public half from that
  line with sed. The line starts with `(defvar *release-key* "`, then the 64 digits.
- **The secret half is Julio's alone. Never read it, also not with a tool.** It is a file on his computer,
  and the secret RELEASE_KEY of the environment `github-pages`.
- **`make release KEY=<file> RELEASES=<directory>` lays out the build as a release.** It uses no other key
  than the one whose public half is in the source. It holds what it laid out against that half. With
  `PACKAGES=<directory>` it does the same for the packages of `packages/` (see "Packages at claraos.org").
- **Put the work of `.github/workflows/site.yml` into `make release`.** The workflow runs `make release`,
  and you cannot try the workflow before a merge. `make release-test` runs it with a key of its own, at
  the beginning of `make test`. `PUBLIC=` on the command line says which half to go by. The environment
  does not.
- **Change the step of the workflow as little as possible, and try its script by hand.** Take the script
  out of the file and run it with bash. Give it `RUNNER_TEMP`, a `RELEASE_KEY` from a key that
  `tools/release.py key` made, and `PUBLIC=` on the `make release` line. Remove the scratch directory
  `_site` from the tree afterwards.
- **No test asks claraos.org, and nothing that you type does without need.** `lisp/host/tests.lisp` sets
  both variables to NIL once it has looked at them. QEMU's network reaches the Internet. So
  `(clara.system:upgrade)` at a machine with no other disk that holds another system asks claraos.org. First set
  `clara.system:*releases*` to NIL (`tools/upgrade.txt`, `tools/at-once.txt`) or to the test's web
  server. Or give the machine the test's name server, which knows no name outside this computer
  (`tools/network.txt`).

## Shutdown: `leave`, `finish`, `kernel/acpi.c`

- **`leave` is the one procedure behind each way to ask for a shutdown.** `finish` is its second half, in a
  thread of its own. The thread that asked can be an application's, and it can stop on the way.
- **Add each new shutdown step to `finish`.** Put it in the order that `DESIGN.md` gives, and give it a
  line in the host tests. Their machine stays on whatever it is told. Their disk says at every request
  whether the window manager still runs (`vdev-watch`).
- **A test hears a new thread with `said-by-all`.** What a new thread writes goes where
  `*standard-output*` points outside every binding.
- **The substrate has three power functions: `clara.unsafe:power-off`, `reset` and `power-button`.** Each
  architecture finds its way in `arch_power_init`, from ACPI's FADT. It says what it
  found in the line `power:` of the boot report. The files are `lisp/system.lisp`,
  `kernel/arch/<arch>/power.c` and `kernel/acpi.c`.
- **Try a change to the DSDT search on all three machines.** `acpi_sleep_type` and `acpi_device_memory`
  search the bytes of the DSDT for two facts. Each machine has a DSDT of its own.
- **Only an `:unfinished` function asks anything before a shutdown.** A program that holds work that would
  be lost gives its window an `:unfinished` function, as `lisp/emma.lisp` does. Nothing else asks.

## Names of Common Lisp in the files of the world

- **Never give a function of the world a name of Common Lisp.** This holds also for a name that the
  kernel's own COMMON-LISP does not export. Under SBCL the name is the symbol of COMMON-LISP, which is
  locked. RESTART is one, so the functions are `clara.system:start-again` and `clara.unsafe:reset`.
- **`lisp/pprint.lisp` does not load under SBCL, so nothing locks a name there.** Its `room` was ROOM on the
  kernel and made `(room)` an error. The host tests find each `defun`, `defmacro`, `defvar` or `defstruct` at the
  start of a line whose name is external in SBCL's COMMON-LISP. A name in the file's own
  `(export '(...))` passes.

## Parker: `lisp/parker.lisp`

- **Parker is the last file of `world`.** Its application is defined there like the REPL's, and it is the
  last of the system's applications in the launcher's list. It is the package CLARA.PARKER, for Julio's
  issue #43. `DESIGN.md` has what was decided.
- **Parker takes a package as `take` takes a release.** It holds the index against its signature and every
  file against the index (`ask`, `fetch-files`). A source is HTTPS or a directory of a volume (issue #113):
  `volume-source-p` tells them apart, and `source-fetch`/`source-fetch-text` read either. A volume read is in
  `(clara.system::on-volume ((clara.system:boot-volume)) ...)`, so a bare path finds the boot disk and a
  `N:/` path its own volume. The signature check is the same for both roads.
- **Only add to the form of the index.** Every ClaraOS that there has been reads it. `entry-line` passes
  over a line that it does not know. A package with a line that it knows and that is wrong is left out
  (`whole-p`). `described` in `tools/release.py` holds what is published to the same rules, so a change to
  what a line may say is a change to both. `oldest <name> <version>` is such a later line (issue #120): a
  Parker from before it does not start with "needs ", so it passes over it; this one reads a floor into
  `entry-leasts`, and `plan` holds a needed package to it.
- **On the disk, write the file `package` last and delete it first (`write-tree`, `erase-tree`).** Fetch
  every file before you write the first. A stop then leaves a directory that says of no package that it is
  installed, never one that says so and lacks a file. `put-fresh` writes a package that no older one is on
  the disk for; `put-newer` replaces an older one (issue #112).
- **A newer version loads before the older one's files go (issue #112, `put-newer`).** It is written into
  `/packages/<name>+/` (a name `name-p` refuses, so `on-disk` never takes it for a package), loaded from
  there, and only then put in the older one's place: `erase-tree` the real directory, `write-tree` the
  fetched memory into it. A load that fails re-brings the older version from its untouched files and says
  the newer one did not load. The real directory goes 1.0.0 to absent to the new version, never a half one,
  so the `stops-while` check still holds. Needing room for both copies at once is the cost of the road.
- **A world follows what the disk says is installed (`follow`).** `lisp/system.lisp` calls it at every
  start, before the text of `/home`, through `clara.system::*parker*`. `lisp/parker.lisp` sets that
  variable as it loads. The call gives `:start`, with `:made`, `:resumed` or `:bare`, and `:packages`.
  `:packages` are the language packages that belong to an installed package and not to the user
  (`user-packages`).
- **`*loaded*` is what a world has.** It is a variable of the world like any other. What a start says of
  packages goes through `clara.system::tell`, so the report has it, and begins with `packages: `.
- **What a package brings into a world leaves with it (0.0.267, for ASDF).** `bring` records the language
  packages that the files made, and what they added to `*FEATURES*`, `*MODULES*` and
  `clara:*module-provider-functions*` (`added`). `unload` deletes the packages with `delete-packages`,
  which deletes a package that uses another one before that one. `take-back` removes the three additions.
- **A language package stays only when a package that is not the installed package's uses it.** Parker
  says so. The host test package `kit` makes two language
  packages, a feature, a module and a function for REQUIRE.
- **`*sources*` is kept, like a line of Settings (issue #117).** `lisp/parker.lisp` adds it to
  `clara.system::*settings*` as it loads, with the value that the system comes with. So a source that a user
  adds goes into /home/settings.lisp and across an upgrade, as `clara.system:*releases*` does, and `carry`
  and `arrive` need no change. Settings has a line for each source (issue #746, `docs/rules/windows.md`).
- **An install notes what it defines outside its own packages, on the disk beside the package (issue #114,
  issue #754).** `bring` takes `:verify`, true only from `settle-in`. Under it, `bound-now` and
  `defined-outside` walk every package of the world. They find each function, macro or variable that one of
  its own symbols did not have before. `settle-in` writes them to `/packages/<name>/defined` with
  `write-defined`, naming each symbol's package. A removal reads that file (`take-back-disk-definitions`)
  and makes each name unbound, so the record outlasts the install's world. A removal after a start that
  reloaded the package still takes the definitions back. A package that the install itself made is left out
  of the look, since it goes with the package whole. Only the install looks for new definitions, not each
  start's load. A scan of every package on each of a start's loads cost the host tests about a quarter of
  their time (issue #114). That is because COMMON-LISP-USER grows over a run. Over 39 packages, the
  install's own look costs about 10 ms at a kernel, far under its 1 s budget (issue #754). `unload` prefers
  the world's own record (`take-back-definitions`) when this world made it, and the disk file otherwise. The
  world's record removes by the function object, so a replaced definition stays. A definition with a package
  prefix, or after `in-package`, is tracked too, in a package that was there before the install.
- **An install reads each application's file to its end; a start does not (issue #115).** The same `:verify`
  of `bring`: `read-whole` reads the file with the standard reader in COMMON-LISP-USER and evaluates nothing,
  so a file that cannot be read refuses the package at the install, not only at the pick.
- **Parker's window asks at Ctrl-R, not on open (issue #116).** `run` no longer calls `ask-sources` as it
  starts; the window opens with what is installed, and the status row's "Ctrl-R asks again" tells the user.
  `open-view` never asked, so only the application's own loop and the launch tests changed.
- **Ctrl-C in Parker's window copies the picked package's name (issue #162).** Into
  `clara.windows:clipboard`, as Jaid does; the status row says "copied <name>".

## The tests of Parker: "Parker" in `lisp/host/tests.lisp`

- **The helpers: `published`, `installed-tree`, `parker-machine`, `not-installed`.** `published` is what a
  web server has of a source, signed with the tests' key, or wrong in the ways that its options say.
  `installed-tree` is what a disk has of a package. `parker-machine` is a machine with such a disk on such
  a network, started as its state says. `not-installed` is what a refusal leaves, which must be nothing,
  on the disk and in the world.
- **Name in `forget-world` each language package that a test package makes.** Under SBCL one world serves
  all machines, and `forget-world` takes those packages away between machines. It also makes unbound the
  symbols of COMMON-LISP-USER that a test package defined there (`LEFT-BEHIND`, `*LEFT-VAR*`, issue #114).
- **`source-node` lays a volume source out as a disk tree (issue #113).** A directory `source` with `index`,
  `index.sig` and `<name>/<version>/<file>`, signed the tests' quick way; set `clara.parker:*sources*` to
  `(("/source/" *public*))`. Nothing is asked of the network, so `asked-count` stays 0.
- **No host test loads the file of an application.** LOAD there is the host's, so `clara.parker::*load*`
  gets a function that reads the machine's disk. The launcher loads an application's file with LOAD.
- **The boot tries applications, in `tools/network.txt`.** It installs `sun` from the test's web server and
  launches its application. It replaces it with a newer version (`packages-newer` in the Makefile, the same
  package under a higher number). It upgrades the system and takes the package out.
- **A package that you add to `packages/` needs no hand-written lines in a session (issue #119).** The
  aarch64-packages boot types build/packages.txt, which `site/build.py --packages` makes from `packages/`:
  it installs, launches and takes out each package. `docs/rules/testing.md` has it.
- **No test asks the place where packages are published.** `lisp/host/tests.lisp` takes
  `clara.parker:*sources*` away once it has looked at it. Set that variable before you type
  `clara.parker:available`, `install` or `update`, or type Ctrl-R in Parker's window, which is what asks now
  (issue #116). Or use the test's name server, which knows no name outside this computer.

## Packages at claraos.org: `packages/`

- **`python3 tools/release.py packages` lays out `packages/` for claraos.org.** The release's key signs it
  through `make release PACKAGES=<directory>`. The website's workflow runs that, and `make release-test`
  tries it with a key of its own. The directory is made anew each time, so it never holds anything else.
- **A change to `packages/` alone bumps no version of the system.** A package has its own version, in the
  first line of its file `package`. A machine that has the package takes a change only when that number
  is higher (`clara.parker:update`).

## ASDF: `packages/asdf`, `tools/asdf-port.py`

- **Do not edit `packages/asdf/asdf.lisp`.** `python3 -I tools/asdf-port.py <asdf.lisp> packages/asdf/asdf.lisp`
  makes it from the file that the ASDF project publishes. `EDITS` in that tool lists each change with its
  reason. The file of the ASDF project is not in the repository. ASDF is the package `asdf`, for issue
  #358.
- **For a new version of ASDF, change `VERSION` and `SHA256`.** The tool stops when a change does not find
  its text, and when the file is not the version that `VERSION` and `SHA256` name. Correct each change
  that stops, and give `packages/asdf/package` the new version.
- **ClaraOS goes beside Mezzano in ASDF.** ASDF supports Mezzano, and most changes put `clara` beside
  `mezzano` in a feature test. For UIOP, ClaraOS is an operating system of its own (`:os-clara`) and not a
  Unix. So UIOP deletes a directory tree in Lisp and runs no `rm`.
- **REQUIRE asks the functions of `clara:*module-provider-functions*` for a module that nothing provided.**
  See `lisp/boot.lisp`, 0.0.267. ASDF puts `module-provide-asdf` there.
- **`tools/network.txt` tries ASDF.** It installs the package from the test's web server. It loads a system
  with a dependency from `/home/common-lisp/`. It takes the package out again before the upgrade.

## Quicklisp: `packages/quicklisp`

- **No file of Quicklisp goes into the repository.** Quicklisp is the package `quicklisp`, for issue #358.
  `DESIGN.md` has the decisions.
- **`(clara.quicklisp:install)` loads the quickstart file only when its SHA-512 is `*quickstart-sum*`.**
  For a new quickstart file, change the sum and give `packages/quicklisp/package` a new version.
- **Each address of Quicklisp goes by HTTPS (`clara.quicklisp:address`).** Plain HTTP is only for the hosts
  of `clara.quicklisp:*plain-http*`, and that list is empty. This is Julio's decision of 2026-12-24. Do not
  change the default.
- **The client learns ClaraOS from `local-init/clara.lisp` in its own directory.** That file calls
  `clara.quicklisp:adopt`, which loads `client.lisp` of the package. A method in `client.lisp` is for a
  function of the client whose default does not work on ClaraOS.
- **The package reads and writes with `clara.fat` and `clara.unsafe`, not with OPEN.** The host tests have
  a made-up disk, and `clara.quicklisp::*load*` is their function that reads it.
- **No test asks a host of Quicklisp.** The host tests have their own quickstart file and client
  ("Quicklisp" in `lisp/host/tests.lisp`). `tools/network.txt` installs the package from the test's web
  server, and fetches from that server by the rule. A trial of the full installation by hand uses that
  server with a copy of the files of Quicklisp. In that copy, each address leads to a name that ends in
  `.test`.
- **A trial by hand against the hosts of Quicklisp or Ultralisp needs Julio's word each time.** Julio
  permitted one trial on 2026-12-24, and `DESIGN.md` has the results.
