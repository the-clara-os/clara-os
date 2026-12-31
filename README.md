# ClaraOS

[![CI](https://github.com/the-clara-os/clara-os/actions/workflows/ci.yml/badge.svg)](https://github.com/the-clara-os/clara-os/actions/workflows/ci.yml)

ClaraOS is a small operating system for x86_64 and AArch64, written so that
you can read it from the first instruction up. A C kernel boots the machine
and hosts a Common Lisp runtime. Everything above that is Lisp: the drivers,
the file system, the window manager, the applications, and the compiler that
compiles all of them, itself included.

It isn't a Unix, and it doesn't try to run Linux software.

![The ClaraOS desktop: a REPL, the Emma editor, the Jaid file browser and two smaller windows](site/boot.png)

[Website](https://claraos.org) ·
[User manual](https://claraos.org/manual.html) ·
[Milestones](https://claraos.org/milestones.html) ·
[Design](DESIGN.md) ·
[Roadmap](ROADMAP.md)

## Try it

You need macOS or Linux. The build doesn't install anything on your
computer: it makes a disk image, and QEMU boots it.

On macOS with [Homebrew](https://brew.sh):

```sh
brew install llvm lld qemu sbcl
git clone https://github.com/the-clara-os/clara-os
cd clara-os
make run-aarch64
```

On Ubuntu, install the packages listed under
[Build and test](#build-and-test) instead of running the `brew` line.

A QEMU window opens with the machine's screen, and your terminal becomes its
serial port. Both show the boot report and end at a `>` prompt. Type Lisp at
either one:

```lisp
> (mapcar #'1+ '(1 2 3))
(2 3 4)
> (clara.windows:start)
T
```

The second form starts the window manager in the QEMU window. Click
**Applications** in the top bar to open the editor, the file browser or the
web browser. Then try a few more forms:

```lisp
(clara.windows:launch "Ares" "claraos.org")     ; browse the web
(clara.windows:launch "Emma" "/notes.txt")      ; edit a file
(clara.net:fetch-text "https://claraos.org/")   ; fetch a page over TLS 1.3
(disassemble '(lambda (x) (* x x)))             ; see what the compiler makes
(clara.sound:play '(c4 d4 e4 c4 c4 d4 e4 c4 e4 f4 (g4 2) e4 f4 (g4 2)) :tempo 480)
(clara.system:shut-down)                        ; save your world and power off
```

The next boot picks up where you left off, windows included. The
[user manual](https://claraos.org/manual.html) covers the rest, from your
first form at the prompt to windows and packages of your own.

## What's inside

**A kernel that owns the machine.** ClaraOS is its own UEFI application. The
firmware loads `BOOTX64.EFI` or `BOOTAA64.EFI`, and from `efi_main` on the
kernel runs on its own stack, page tables and exception vectors and stops
using the firmware. It's freestanding C11 with no libc. It schedules
threads on a 100 Hz timer, and when something faults it tells you what
happened in plain words and prints every register.

**Common Lisp all the way up.** The kernel holds the core of the runtime:
the heap and its garbage collector, the reader, the printer and an
evaluator. The rest of the language is Lisp code. Together they cover a
growing subset of Common Lisp: closures, macros, multiple values,
structures, conditions and restarts, CLOS with method combinations, `loop`,
`format`, hash tables and floats. CI runs the ANSI Common Lisp test suite on
every pull request, and more than 15,600 of its 21,953 tests pass so far.

**A compiler that compiles itself.** Everything you type or load goes
through a compiler written in Lisp. It produces bytecode for a small virtual
machine in the kernel, then translates that into native AArch64 or x86-64
code, which runs calls and arithmetic about ten times faster. When ClaraOS
boots from source, the compiler compiles itself and then the rest of the
system.

**Drivers written in Lisp.** Lisp code reads and writes device memory, uses
I/O ports and handles interrupts. That covers the console on the serial port
and the screen, PCI, the virtio keyboard, mouse, tablet, disk, network card
and sound card, Intel HD Audio, and USB: xHCI, EHCI and UHCI controllers
with hubs, keyboards, mice, tablets and storage.

**Files, and a world you can save.** ClaraOS reads and writes FAT volumes,
so `(directory "/*")`, `(load "/hello.lisp")` and `with-open-file` work as
you'd expect. `(clara:save-image)` writes the whole Lisp heap to the disk,
and the next boot starts from it with everything you defined still there.

**A desktop.** The window manager gives you a launcher, a clock, and windows
you can move, resize, minimize and maximize. It draws text in TrueType fonts
at any size, with color emoji. These applications come with it:

| Application | What it does |
| --- | --- |
| REPL | A Lisp prompt in a window, with history, scrollback and a debugger modeled on SBCL's. |
| Emma | A text editor with syntax colours, rainbow parentheses, find, and cut, copy and paste. |
| Jaid | A file browser. Copy and move files between directories and volumes with the keyboard or by dragging. |
| Ares | A web browser for text: headings, lists, tables and links over HTTPS. It loads no images, scripts or style sheets. |
| Settings | Your time zone, the volume and the fonts. |
| Violet | An IRC client. It connects to a server with TLS and shows the channels and the private conversations in one window. |
| Sara | A tiny language model. It's a GPT with 4,192 parameters that learns names one character at a time and makes up new ones while you watch: Andrej Karpathy's microGPT, rewritten for ClaraOS from the Common Lisp version in Mark Watson's *Loving Common Lisp*. |
| Console | What the serial console says, in a window. |
| Emoji | A grid of the pictures. Arrows move, Enter or a click copies the one you pick, and Ctrl-V types it in any window. |
| Parker | The package manager. |

**A network stack.** ClaraOS speaks ARP, IPv4, UDP, DHCP, DNS, TCP, HTTP and
TLS 1.3, and it checks certificates against the web's certificate
authorities. The ciphers and signatures live in the kernel, and every boot
tests them against the test vectors in their standards.

**Upgrades that fail safely.** Every merge publishes a signed release at
<https://claraos.org/releases/>. `(clara.system:upgrade)` fetches the newest
one, checks its Ed25519 signature, installs it beside the running system and
restarts into it. If the new system never reaches its prompt, the machine
boots the old one again. Your files stay where they are, and what you
defined at the prompt carries over. The same form takes a system from a
second disk when the machine has one.

**Packages.** Parker installs packages from <https://claraos.org/packages/>.
Pick one in its window or run `(clara.parker:install "sun")`. A package can
add an application to the launcher, functions for your own programs, or
both. The package `asdf` is ASDF 3.3.7 for ClaraOS: after
`(clara.parker:install "asdf")`, `(asdf:load-system "name")` loads a
system from `/home/common-lisp/`. The package `quicklisp` is Quicklisp
for ClaraOS: after `(clara.parker:install "quicklisp")` and
`(clara.quicklisp:install)`, `(ql:quickload "alexandria")` fetches a
library by HTTPS and loads it. Ultralisp installs as a second dist.

**Sound.** `(clara.sound:tone 440 500)` plays a tone,
`(clara.sound:play '(c4 e4 g4 (c5 2)))` plays notes by name, and
`(clara.sound:play-file "/home/chime.wav")` plays a WAV file. The mixer is
Lisp too, and it does all its work in integers.

ClaraOS is at version 0.0.x and changes almost every day.
[Milestones](https://claraos.org/milestones.html) lists every version and
what it added. [docs/roadmap/](docs/roadmap/) has the details of each one,
and [DESIGN.md](DESIGN.md) explains how each part of the system is built.

## Build and test

clang cross-compiles both kernels as PE/COFF and lld links them, so you
don't need a GNU toolchain.

On macOS:

```sh
brew install llvm lld qemu sbcl
```

On Ubuntu:

```sh
sudo apt install clang lld make qemu-system-x86 qemu-system-arm ovmf \
    qemu-efi-aarch64 netcat-openbsd sbcl python3 dosfstools
```

You only need SBCL for the tests.

| Command | What it does |
| --- | --- |
| `make` | Builds both kernels and the boot files into `build/esp`. It takes a few seconds. |
| `make run-aarch64` | Boots ClaraOS in a QEMU window with the serial port on your terminal. On Apple silicon QEMU virtualizes the processor, so it starts at once. |
| `make run-x86_64` | The same on x86_64. QEMU emulates the processor, so the firmware takes a few seconds. |
| `make test` | Runs the Lisp tests under SBCL, then boots both architectures without a window. It types a scripted session at each prompt and compares the answers. It takes about fifteen minutes. |
| `make test-x86_64` | Runs one machine's boots alone. The others are `test-aarch64`, `test-aarch64-gic2`, `test-aarch64-stress` and `test-aarch64-stress-code`. CI runs the five in parallel. |
| `make test SANITIZE=undefined` | Runs the same boots on kernels built with clang's undefined-behavior checks. A failed check panics and names the line. |
| `make sanitize` | Runs the C that needs no machine as a program on your computer, under the address and undefined-behavior sanitizers. On Ubuntu it also needs `libclang-rt-dev`. |
| `make ansi` | Runs the ANSI Common Lisp test suite against ClaraOS's Lisp and writes the results to `build/ansi/summary.md`. The first run needs git and a network connection to fetch the suite. |
| `make image` | Builds `build/claraos.img`, a raw GPT and FAT32 disk for UTM. macOS only. |
| `make site` | Builds the website into `build/site`. |
| `make screenshot` | After `make test`, updates `site/boot.png`, the picture at the top of this page. |
| `make release KEY=my.key RELEASES=releases` | Lays the build out as a signed release, the way the website's workflow publishes it. Add `PACKAGES=<directory>` to lay out the packages as well. |

`make test` does more than boot. It saves a world and resumes it, shuts
down and restarts, upgrades from a second disk and from a web server, falls
back from an upgrade that doesn't boot, installs a package, and types every
transcript in the user manual to check that the manual still tells the
truth.

When you run ClaraOS yourself, `Ctrl-C` at the prompt stops a form that
doesn't end, and `Ctrl-A` `X` in the terminal quits QEMU without shutting
down. QEMU keeps each machine's disk in `build/`, as `disk-aarch64.img` or
`disk-x86_64.img`, so your files and your saved world survive between
runs. When you rebuild, the system on that disk upgrades itself to the new
build the next time it starts. A few variables change the machine:

| Variable | What it does |
| --- | --- |
| `FRESH=1 make run-aarch64` | Starts over with a new disk. The old one stays in `build/` under another name. |
| `SIZE=4096 make run-aarch64` | Gives the machine a disk of that many MiB instead of 1024, and keeps your files. |
| `WORK=~/clara-work.img make run-aarch64` | Adds a second disk that is yours alone. The manual's "A disk of your own" explains how to make one. |
| `MEM=1G make run-aarch64` | Gives the machine that much memory instead of 512 MiB. |
| `NET= make run-aarch64` | Leaves out the network card. `SOUND=` does the same for the sound card. |

## Run it in UTM

The [user manual](https://claraos.org/manual.html#utm) has these steps too,
with more detail for when something doesn't work.

1. Run `make image` on macOS. It makes `build/claraos.img`.
2. In UTM, create a new machine. Choose Virtualize on Apple silicon (the
   machine is AArch64) or Emulate (x86_64), and operating system Other.
   Skip the ISO and leave "UEFI Boot" checked. 512 MiB of memory is plenty.
3. Remove the drive UTM created. Under Drives, import `build/claraos.img`
   with the **VirtIO** interface. That's the only kind of disk ClaraOS has
   a driver for. With NVMe the machine still boots, but it sees no disk and
   no files.
4. Add a Serial device in "Built-in Terminal" mode. ClaraOS prints there
   and you can type there.
5. Start the machine. The display and the serial window both show the boot
   report and end at a prompt.

The keyboard, the pointer and sound need no setup. ClaraOS has drivers for
the USB keyboard, mouse and tablet that UTM gives a machine, and for its
Intel sound card.

UTM copies the image into the virtual machine, and that copy is the
machine's disk from then on. To upgrade, add the newer `build/claraos.img`
as a second VirtIO drive, start the machine and run
`(clara.system:upgrade)`. The manual's chapter
[A newer ClaraOS](https://claraos.org/manual.html#upgrade-utm) walks you
through it. `utmctl start ClaraOS` starts the machine from your terminal.

## Repository layout

| Path | What's there |
| --- | --- |
| `kernel/` | The architecture-independent C and the UEFI handoff (`boot.c`). |
| `kernel/arch/` | One directory per architecture, with the only assembly and the only MMIO addresses. |
| `kernel/lisp/` | The Lisp runtime: objects, the heap, symbols and packages, the reader, the printer, the evaluator and the bytecode machine (`vm.c`). |
| `kernel/sanitize/` | The handlers a `SANITIZE=undefined` kernel calls when a check fails. A normal kernel has none of it. |
| `lisp/` | The Lisp sources: the rest of the language, the compiler, CLOS, the drivers, the file system, fonts, the network, sound, the window manager and the applications. The build copies them onto the boot volume. |
| `lisp/host/` | The tests that run the same Lisp files under SBCL, on a simulated machine. |
| `fonts/` | The console font and the TrueType fonts. |
| `packages/` | The packages published at <https://claraos.org/packages/>, one directory each. |
| `site/` | The website: the front page, the user manual and the milestones. `site/build.py` fills them in from the repository. |
| `tools/` | The scripts that run QEMU, make disks, drive the boot tests and build releases. |

## Contributing

Bug reports are as welcome as code. [CONTRIBUTING.md](CONTRIBUTING.md)
explains how to report a problem and how to get a change merged. Please
report a vulnerability the way [SECURITY.md](SECURITY.md) describes, not in
a public issue. [ACCESSIBILITY.md](ACCESSIBILITY.md) lists what gets in the
way of using ClaraOS and its website today. The
[code of conduct](CODE_OF_CONDUCT.md) applies to all of it.

## License

ClaraOS is free software under the GPL-3.0. See [LICENSE](LICENSE).

It also ships other people's work, each under its own license:

| What | Who made it | License |
| --- | --- | --- |
| Spleen, the console font | Frederic Cambus | BSD 2-Clause, in [fonts/LICENSE.spleen](fonts/LICENSE.spleen) |
| The Go fonts | Bigelow & Holmes | BSD 3-Clause, in [fonts/LICENSE.go](fonts/LICENSE.go) |
| Charter | Matthew Carter drew it for Bitstream, and Bitstream gave it to the X Consortium | The notice in [fonts/LICENSE.charter](fonts/LICENSE.charter) |
| [Twemoji](https://github.com/twitter/twemoji), the emoji, unchanged in the form of Mozilla's [twemoji-colr](https://github.com/mozilla/twemoji-colr) font | Twitter and others | CC BY 4.0 for the pictures. Both licenses are in [fonts/LICENSE.twemoji](fonts/LICENSE.twemoji) |
| [lisp/names.txt](lisp/names.txt), the names Sara learns from, unchanged from [makemore](https://github.com/karpathy/makemore) | Andrej Karpathy | MIT, in [lisp/LICENSE.names](lisp/LICENSE.names) |
