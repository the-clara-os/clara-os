# ClaraOS build. Needs clang, lld and qemu with EDK2 firmware, SBCL for the
# tests of the Lisp files on the host, Python for the disks that the
# machines boot from and for the web server that one of them fetches a
# signed release from, and the host's checker of FAT volumes for what a
# kernel has written to one: macOS has it, fsck_msdos, and elsewhere it is
# fsck.fat of the dosfstools. QEMU is 8.2 or newer: that is the first to
# have the sound card that every machine of the tests is given.
#   macOS:  brew install llvm lld qemu sbcl
#   Ubuntu: apt install clang lld make qemu-system-x86 qemu-system-arm ovmf qemu-efi-aarch64 netcat-openbsd sbcl
#           python3 dosfstools
# `make sanitize`, which is no part of `make test`, needs the libraries of
# clang's sanitizers besides: Homebrew's llvm has them, and on Ubuntu they
# are libclang-rt-dev.
# `make ansi`, which is no part of it either, needs git besides, for the
# ANSI test suite, which it fetches.
# Homebrew keeps llvm and lld out of the PATH, so they are looked for where it
# puts them; anywhere else clang and lld-link come from the PATH. LLVM= and
# LLD= name other directories.
LLVM   ?= $(wildcard /opt/homebrew/opt/llvm/bin)
LLD    ?= $(wildcard /opt/homebrew/opt/lld/bin)
SBCL   ?= sbcl
CC     := $(if $(LLVM),$(LLVM)/)clang
LD     := $(if $(LLD),$(LLD)/)lld-link
BUILD  := build
ESP    := $(BUILD)/esp/EFI/BOOT

CFLAGS := -std=c11 -O2 -g -Wall -Wextra -Werror \
          -ffreestanding -fno-builtin -fno-stack-protector -fno-stack-check \
          -mno-stack-arg-probe -mgeneral-regs-only -fshort-wchar -Ikernel
LDFLAGS := /nologo /subsystem:efi_application /entry:efi_main /nodefaultlib /debug:dwarf

ASFLAGS := -g -Ikernel -Wa,--fatal-warnings

COMMON_SRCS := $(filter-out kernel/system.c,$(wildcard kernel/*.c kernel/lisp/*.c))
HEADERS     := $(wildcard kernel/*.h kernel/lisp/*.h kernel/arch/*/*.h)
BOOT_FILES  := $(BUILD)/boot-files.stamp

# A kernel that checks itself while it runs. SANITIZE=undefined builds both
# kernels with the compiler's checks for undefined behaviour in them, every
# one that -fsanitize=undefined stands for, and with the functions that a
# failed check calls (kernel/sanitize/undefined.c), which say what was about
# to happen and stop the machine. Everything else is as it is without:
# `make test SANITIZE=undefined` is the same boots and the same sessions,
# and whatever any of them brings the C of the kernel to do that C leaves
# undefined ends its boot with a panic that names the line. Such a kernel
# is slower in what it does in C, the collector most of all: where both
# machines are emulated the boots take half as long again, and the one
# that collects at every safe point twice as long. So every boot is given
# three times its time (tools/boottest.sh, PATIENCE=). What `make test` does
# before the boots is left out, the tests of the Lisp files under SBCL and
# the laying out of a release: no C of the kernel's runs in either. A newer
# clang takes the sum of two integers that does not fit to wrap around on
# these targets, as Microsoft's compiler does, and leaves a check out for
# it; this build says that it is undefined, which is what C says
# (-fno-wrapv).
#
# Its objects are in directories of their own, build/x86_64-undefined and
# build/aarch64-undefined, so nothing is compiled a second time when the
# two kinds of kernel are built in turn. And it is another system: the file
# above is one of its sources, so the digits of its name are others, the
# kernels are linked again when the name changes (build/system.name,
# below), and the build stops when a kernel in build/esp is not the one
# that it was asked for.
SANITIZE ?=
ifeq ($(SANITIZE),undefined)
CFLAGS      += -fsanitize=undefined -fno-sanitize-recover=undefined -fno-wrapv
COMMON_SRCS += kernel/sanitize/undefined.c
KIND        := -undefined
export PATIENCE ?= 3
else ifneq ($(SANITIZE),)
$(error SANITIZE=$(SANITIZE): the kernel is built to check itself for "undefined", or without SANITIZE as it is released)
endif

# What this build is called: its version, and eight digits that are worked
# out from every source that goes into it (tools/system.py), so that the
# same sources are the same system wherever they are built, and a change to
# any of them is another one. Both kernels have the name in them
# (kernel/system.c), and the Lisp files of the system, with a copy of the
# kernels and a list of what there is, are in the directory of that name
# on the boot volume, \clara\<name>: a kernel starts with the files that it
# was built with, and a newer system can be put beside the one that runs
# (lisp/system.lisp).
VERSION     := $(shell sed -n 's/^\#define CLARA_VERSION "\(.*\)"/\1/p' kernel/kernel.h)
FONTS       := $(wildcard fonts/*.ttf)
SYSTEM_SRCS := $(sort kernel/system.c $(COMMON_SRCS) $(HEADERS) kernel/lisp/self-test.lisp \
                 $(wildcard kernel/arch/*/*.c kernel/arch/*/*.S lisp/*.lisp) lisp/roots.pem lisp/names.txt $(FONTS))
SYSTEM      := $(VERSION)-$(shell python3 -I tools/system.py id $(SYSTEM_SRCS))
BOOTDIR     := $(BUILD)/esp/clara/$(SYSTEM)

.PHONY: all test host-test sanitize ansi image font site screenshot release release-test clean FORCE
all:

# The name of this build, in a file that is written when the name is not
# the one that the file says, and left alone otherwise. The object that
# has the name in it is made again when the file is newer, and the kernels
# are linked again then. Without it a build went wrong whose sources had
# gone back to what they were at an earlier build, a change to a Lisp file
# that was taken out again: the object of that name was still there, and
# older than the kernels of the build in between, so they were not linked
# again, kept that build's name, and looked for their files in a directory
# that was no longer there.
$(BUILD)/system.name: FORCE
	@mkdir -p $(BUILD)
	@[ "$$(cat $@ 2> /dev/null)" = "$(SYSTEM)" ] || echo "$(SYSTEM)" > $@
FORCE:

# The systems that the boots of `make test` take from a second disk. Their
# kernels and the objects of their names are made by a rule that names
# each of them, so they are not intermediate files: make keeps them, and
# makes again one that is gone. When make deleted them at the end of a run,
# as it does intermediate files, GNU make 3.81 with -j looked at
# build/system-other/stamp without end and started nothing (issue #710).
OTHERS := other broken

# $(1) arch  $(2) clang target  $(3) extra CFLAGS  $(4) EFI file name  $(5) lld machine
define ARCH_RULES
$(1)_OBJS := $$(patsubst kernel/%,$(BUILD)/$(1)$(KIND)/%.o,$$(basename $(COMMON_SRCS) $$(wildcard kernel/arch/$(1)/*.c kernel/arch/$(1)/*.S)))
$(BUILD)/$(1)$(KIND)/%.o: kernel/%.c $(HEADERS)
	@mkdir -p $$(dir $$@)
	$(CC) $(CFLAGS) --target=$(2) $(3) -c $$< -o $$@
$(BUILD)/$(1)$(KIND)/%.o: kernel/%.S $(HEADERS)
	@mkdir -p $$(dir $$@)
	$(CC) $(ASFLAGS) --target=$(2) -c $$< -o $$@
$(BUILD)/$(1)$(KIND)/system-%.o: kernel/system.c $(HEADERS) $(BUILD)/system.name
	@mkdir -p $$(dir $$@)
	$(CC) $(CFLAGS) --target=$(2) $(3) -DCLARA_SYSTEM='"$$*"' -c $$< -o $$@
$(ESP)/$(4): $$($(1)_OBJS) $(BUILD)/$(1)$(KIND)/system-$(SYSTEM).o
	@mkdir -p $$(dir $$@)
	$(LD) $(LDFLAGS) /machine:$(5) /out:$$@ $$^
$(foreach other,$(OTHERS),$(BUILD)/system-$(other)/esp/EFI/BOOT/$(4)): $(BUILD)/system-%/esp/EFI/BOOT/$(4): $$($(1)_OBJS) $(BUILD)/$(1)$(KIND)/system-$(VERSION)-%.o
	@mkdir -p $$(dir $$@)
	$(LD) $(LDFLAGS) /machine:$(5) /out:$$@ $$^
all: $(ESP)/$(4)
endef

$(eval $(call ARCH_RULES,x86_64,x86_64-unknown-windows,-mno-red-zone,BOOTX64.EFI,x64))
$(eval $(call ARCH_RULES,aarch64,aarch64-unknown-windows,,BOOTAA64.EFI,arm64))

# The boot handoff reads the files in the system's directory on the ESP:
# what is in lisp/ now, and nothing that was there before and has gone
# since. The file that the evaluator's self-test loads goes with them, and
# so do the two kernels, a second time: a system is its directory, which is
# what another machine takes when it is given this disk to upgrade from.
# The manifest is written last, and is what says that a system is whole.
# A kernel that names another system than the directory it is put in would
# look for its files somewhere else, and find none: the build stops there.
$(BOOT_FILES): lisp $(wildcard lisp/*.lisp) lisp/roots.pem lisp/names.txt $(FONTS) kernel/lisp/self-test.lisp $(ESP)/BOOTX64.EFI $(ESP)/BOOTAA64.EFI tools/system.py
	rm -rf $(BUILD)/esp/clara
	mkdir -p $(BOOTDIR)
	cp lisp/*.lisp lisp/roots.pem lisp/names.txt $(FONTS) kernel/lisp/self-test.lisp $(ESP)/BOOTX64.EFI $(ESP)/BOOTAA64.EFI $(BOOTDIR)/
	@for kernel in $(ESP)/BOOTX64.EFI $(ESP)/BOOTAA64.EFI; do \
		LC_ALL=C grep -q -F "$(SYSTEM)" $$kernel || { \
			echo "make: $$kernel was linked as another system than $(SYSTEM), which is what this build is: remove it, and make again" >&2; \
			exit 1; }; done
	python3 -I tools/system.py manifest $(BOOTDIR) $(SYSTEM)
	touch $@
all: $(BOOT_FILES)

# Another system, for the tests of upgrades, which need a system to upgrade
# to: the same sources under another name, the version and what the % is,
# as build/system-%/esp. Its kernels are this build's with the other name
# in them, which costs two links. One whose name begins with "broken" has
# a boot.lisp that is no Lisp: a system that does not come to its prompt.
$(BUILD)/system-%/stamp: $(BUILD)/system-%/esp/EFI/BOOT/BOOTX64.EFI $(BUILD)/system-%/esp/EFI/BOOT/BOOTAA64.EFI $(BOOT_FILES)
	rm -rf $(BUILD)/system-$*/esp/clara
	mkdir -p $(BUILD)/system-$*/esp/clara/$(VERSION)-$*
	cp lisp/*.lisp $(FONTS) kernel/lisp/self-test.lisp $(BUILD)/system-$*/esp/EFI/BOOT/BOOTX64.EFI \
		$(BUILD)/system-$*/esp/EFI/BOOT/BOOTAA64.EFI $(BUILD)/system-$*/esp/clara/$(VERSION)-$*/
	case $* in broken*) echo '(this is no Lisp' > $(BUILD)/system-$*/esp/clara/$(VERSION)-$*/boot.lisp;; esac
	python3 -I tools/system.py manifest $(BUILD)/system-$*/esp/clara/$(VERSION)-$* $(VERSION)-$*
	touch $@

run-%: all
	tools/run.sh $*

# The Lisp files, loaded under SBCL on top of a machine that lisp/host/
# makes up, and checked there: what the console sends, draws and reads,
# and what the REPL answers.
host-test:
	$(SBCL) --script lisp/host/tests.lisp

# The C that needs no machine, as a program on this computer, with two of
# the compiler's sanitizers in it: the address sanitizer, which stops the
# program at an access to memory that is nobody's, past the end of an
# array or of a variable, or freed, and the one for undefined behaviour.
# That C is the sums, the ciphers and the signatures, the functions for
# bytes, the console's printing, and the runtime of Lisp as far as a world
# comes that makes no code for a processor (tools/host/world.c), each file
# compiled as it stands, for a machine that tools/host/machine.c makes of
# this computer; the first lines of that file say what it is like. The
# program runs the self-tests of all of that, the evaluator's and the
# compiler's texts with a collection at the safe points as well, and ends
# with the kernel's last line, or with what a sanitizer has to say and a
# status that stops make. It takes some seconds, and needs the sanitizers'
# own libraries, which clang has on a Mac and which are a package of their
# own on Ubuntu (libclang-rt-dev).
#
# The kernel's functions for bytes go by other names in it, so that the
# kernel's are called and not this computer's, which have the same names
# (string.c). A number of 64 bits is a long to this computer's compiler,
# which the kernel never says, so what it says to kprintf is not held
# against it here (-Wno-format); the two compilers for the machines do
# that. And the address sanitizer is told to leave the variables of a
# function on the stack (use-after-return): the evaluator knows how deep
# it is by where they are.
HOST            := $(BUILD)/host
HOST_SRCS       := $(addprefix kernel/,string.c sha256.c sha512.c hmac.c aes.c ed25519.c bignum.c ecdsa.c console.c) \
                   $(filter-out kernel/lisp/lisp.c,$(wildcard kernel/lisp/*.c)) tools/host/world.c
HOST_SANITIZERS := -fsanitize=address,undefined -fno-sanitize-recover=undefined \
                   -fsanitize-address-use-after-return=never -fno-omit-frame-pointer
HOST_CFLAGS     := -std=c11 -O1 -g -Wall -Wextra -Werror -Ikernel $(HOST_SANITIZERS)
HOST_BYTES      := -Dmemset=clara_memset -Dmemcpy=clara_memcpy -Dmemmove=clara_memmove -Dmemcmp=clara_memcmp \
                   -Dstrlen=clara_strlen
$(HOST)/tools/host/machine.o: tools/host/machine.c $(HEADERS)
	@mkdir -p $(dir $@)
	$(CC) $(HOST_CFLAGS) -c $< -o $@
$(HOST)/tools/host/world.o: kernel/lisp/lisp.c
$(HOST)/%.o: %.c $(HEADERS)
	@mkdir -p $(dir $@)
	$(CC) $(HOST_CFLAGS) -Wno-format -ffreestanding -fno-builtin $(HOST_BYTES) -c $< -o $@
$(HOST)/clara: $(patsubst %.c,$(HOST)/%.o,$(HOST_SRCS)) $(HOST)/tools/host/machine.o
	$(CC) $(HOST_SANITIZERS) $^ -o $@ -lpthread
sanitize: $(HOST)/clara
	ASAN_OPTIONS=detect_leaks=0 UBSAN_OPTIONS=print_stacktrace=1 $(HOST)/clara lisp/boot.lisp lisp/compiler.lisp \
		kernel/lisp/self-test.lisp

# The ANSI test suite of Common Lisp, run against the Lisp that ClaraOS has
# (issue #381): some twenty-two thousand tests of the language, which Paul
# Dietz began in 1998 and which the implementations of Common Lisp hold
# themselves to. It says how many of them pass, which is the measure of how
# far the language here is from the standard's, and of what a piece of
# work brought it closer by.
#
# The suite is not in this repository. It is fetched from where it is kept
# into build/ansi/suite, at the commit that is named here and at no other,
# so that what is counted changes only when that line does. The Lisp is the
# same program on this computer that `make sanitize` runs, built once more
# without the sanitizers and as a kernel is built, with a world that
# answers forms where that one runs the self-tests (tools/host/ansi.c): the
# language, the compiler, the object system and FORMAT, and nothing that
# needs a machine. The tests that open, write and list files have a disk
# all the same: an image of the suite's directory sandbox/, made here with
# tools/mkdisk.py, which the program keeps in memory and reads through
# the system's own file system (tools/ansi/disk.lisp, lisp/fat.lisp).
# tools/ansi/run.py hands it the suite, a chapter to a
# process and several at once, and writes what it found into build/ansi:
# summary.md, a line for every test in results.txt, and a line in
# records.txt for every other form of the suite that did not go well. Its
# first lines say how it does that, and what SBCL has to do with it.
#
#   make ansi                        the whole suite, in a minute or two
#   make ansi ANSI_CHAPTERS="cons"   the chapters that are named
#   make ansi ANSI_AGAINST=file      held against the results.txt of another
#                                    run: which tests pass now, and which no
#                                    longer do, which fails it
#
# It is no part of `make test`: a test of the suite that fails says what
# the language has not got yet, and nothing is wrong with the build for it.
ANSI        := $(BUILD)/ansi
ANSI_FROM   := https://gitlab.common-lisp.net/ansi-test/ansi-test.git
ANSI_COMMIT := 941290a6151b1c0e5ede819739fe5f46d4b3d6b6
ANSI_SRCS   := $(filter-out tools/host/world.c,$(HOST_SRCS)) tools/host/ansi.c
ANSI_CFLAGS := -std=c11 -O2 -g -Wall -Wextra -Werror -Ikernel
ANSI_LISP   := lisp/boot.lisp lisp/compiler.lisp lisp/clos.lisp lisp/pprint.lisp lisp/format.lisp lisp/loop.lisp \
               tools/ansi/disk.lisp lisp/fat.lisp
export ANSI_CHAPTERS ANSI_AGAINST ANSI_JOBS
$(ANSI)/tools/host/machine.o: tools/host/machine.c $(HEADERS)
	@mkdir -p $(dir $@)
	$(CC) $(ANSI_CFLAGS) -c $< -o $@
$(ANSI)/tools/host/ansi.o: kernel/lisp/lisp.c
$(ANSI)/%.o: %.c $(HEADERS)
	@mkdir -p $(dir $@)
	$(CC) $(ANSI_CFLAGS) -Wno-format -ffreestanding -fno-builtin $(HOST_BYTES) -c $< -o $@
$(ANSI)/clara: $(patsubst %.c,$(ANSI)/%.o,$(ANSI_SRCS)) $(ANSI)/tools/host/machine.o
	$(CC) $^ -o $@ -lpthread
ansi: $(ANSI)/clara
	@if [ ! -d $(ANSI)/suite/.git ]; then git clone --quiet $(ANSI_FROM) $(ANSI)/suite; fi
	@if [ "$$(git -C $(ANSI)/suite rev-parse HEAD)" != $(ANSI_COMMIT) ]; then \
		git -C $(ANSI)/suite fetch --quiet origin && \
		git -C $(ANSI)/suite checkout --quiet --detach $(ANSI_COMMIT); fi
	@rm -rf $(ANSI)/volume && mkdir -p $(ANSI)/volume
	@git -C $(ANSI)/suite archive $(ANSI_COMMIT) sandbox | tar -x -C $(ANSI)/volume
	python3 -I tools/mkdisk.py $(ANSI)/volume $(ANSI)/ansi.img
	SBCL=$(SBCL) python3 -I tools/ansi/run.py $(ANSI)/suite $(ANSI)/clara $(ANSI) $(ANSI_LISP) $(ANSI)/ansi.img

# Then the boots. AArch64 boots twice, once for each version of its interrupt controller:
# version 3 as UTM runs it, accelerated where the host can, and version 2
# emulated, because QEMU's hvf has no version 2. Each of the three machines
# boots from a disk of its own kind, a volume of 32 bits behind a GUID
# partition table, one of 16 behind a table of partitions of old, and one
# of 12 that is the whole disk, and each boots twice: the session of the
# first boot writes files to the volume and ends by saving the world there
# (tools/session.txt), and the second boot, from a copy of that disk, has
# to find the image, start from it, and answer for what the first one
# defined (tools/resumed.txt). The disks of the two older kinds have
# 48 MiB (MKDISK=, --size), where tools/mkdisk.py makes such a volume of
# 30 MiB when nothing says: the world that the session saves grows with
# the language, and at 0.0.229 it left 2.8 MiB of those 30 free, less with
# the kernels that check themselves (issue #570). So the volume of 12 has
# clusters of 16 KiB. A first boot is given five minutes, where
# a boot has a minute and a half unless its line says otherwise (TIMEOUT=,
# tools/boottest.sh): it makes the world of the files, and its session is
# the longest that all three machines are typed. Where CI emulates x86_64
# on one of its slow runners that boot came to its end less than a second
# after the minute and a half was over, with every answer as the session
# has it (issue #213). With three minutes, the same boot was 173 s and
# 175 s on such runners, and 103 s to 158 s on the others (issue #626).
# With five minutes, it took 273 s at 0.0.482 on the slowest runner that
# was seen, and x86_64-objects took 272 s there. So the first boot of
# x86_64 and x86_64-objects have seven and a half minutes (TIMEOUT=450,
# Julio's pick of 2026-12-31). The first boots of AArch64 keep five.
# After every boot the host's own checker of FAT
# volumes looks at the disk. Five of the boots that follow start from a
# 300 MiB disk. tools/mkdisk.py makes it of a first session's disk, with
# every file of it (--grow): tools/run.sh gives a machine a larger disk
# the same way when its disk is too small for its world. Three of the
# five test that: the second boot on AArch64 and two of the boots with
# UTM's devices. So the tests read a grown disk of each of the three
# kinds, and both processors boot from, resume from and write to a
# volume with clusters of eight sectors. The other two need the room:
# the upgrade on x86_64 and the trial on AArch64 (below).
# Then each of the three machines once more
# from that disk, with the devices that UTM gives a machine in place of
# virtio's (UTM=1, tools/utm.txt): a USB controller with a tablet, a mouse
# and a keyboard at its ports, and Intel's sound card. What is typed on
# that keyboard has to reach the REPL's window, Ctrl-C has to stop a
# form there, the mouse has to drag the window, and a tone has to be
# played, which is held to what it is like, and not to every frame, since
# that card plays by the clock. The USB controller of such a machine is of
# the newest kind on AArch64 and of the older kinds on x86_64, as UTM has
# them. While the tone plays, the machine adds up 16 MiB in one step, and
# another thread has to have had its turns meanwhile. Then a machine of
# each processor with more of USB (tools/usb.txt): a hub, behind it the
# one keyboard, which has to reach the REPL's window, and a disk, and a
# second disk at the controller, which on x86_64 puts the hub and what
# hangs from it at a controller of the kind UHCI and the second disk at
# the one of the kind EHCI, and on AArch64 the second disk at a port for
# the fastest devices. A file is read from each disk and written to
# each, a third disk is plugged in behind the hub and pulled out again
# while the machine runs, and the host looks at the volumes afterwards.
# Then each kind of processor once more, from
# the disk that its first session left, for what is done to a machine and
# not in it (tools/power.txt): it is asked to shut down while Emma has
# a text that is not saved, and has to refuse; its volume is filled until
# the world has no room there beside the one that was saved before, when it
# is not that full already, and
# the world is made larger than even the two rooms together, which it has
# to refuse to save, with the older world still there; it is told to start again,
# and has to come up in the world that it saved on the way, where the older
# one was, since there was no room for both; and its power
# button is pressed, as a host does to stop a machine, after which it has
# to save the world once more and be gone by itself, with its volume in
# order. Then upgrades (lisp/system.lisp), for which the build makes two
# more systems of the same sources, each under a name of its own, and a
# disk of each. The x86_64 machine starts from the 300 MiB disk made of
# its first session's, with the other system's disk beside it
# (tools/upgrade.txt). An upgrade needs room for two systems, the saved
# world, and each new kernel beside the one it replaces. On the 34 MiB
# disk of the first session, the kernels that check themselves left
# 0.38 MiB more than a kernel wants at that step, and the saved world's
# length varies by more from run to run (issue #539). The session tells
# the machine to take that system. The machine starts again, and has to
# come up as the other
# system, by way of the old kernel, with the files that were written
# before, and with the launcher's list in the order that its lines were
# moved into before; and after one more start it has to be that system
# from the firmware on, with the application that was defined first in its
# window, which is no longer the first of the list. A machine of the other
# kind of processor, whose firmware is
# another program, starts from a new disk with a second one that says "at
# once", which is how `make run-*` hands a machine a newer build
# (tools/at-once.txt): it has to take the system without being told, start
# again by itself, and come to its first prompt as the other system. And
# one machine is given a system that does not
# come to its prompt (tools/trial.txt), on the larger disk, since a system
# with kernels that check themselves no longer has room beside the first
# on the disk of 31 MiB: it has to be the system from
# before again when it is started the next time, and say so; and then it
# saves a world that stands still before its prompt, which the start
# after that one has to pass over, and the one after that, the second
# time, has to replace. One more machine has no second disk and fetches:
# the other system is laid out as a release, signed with a key that is
# made for the run (tools/release.py), and handed out by a web server on
# this computer, which also knows names (tools/serve.py, SERVE=), by HTTP
# and, with certificates that are made for the run as well
# (tools/certs.py, CERTS=), by HTTPS. The machine asks for its address,
# looks a name up, fetches files both ways, is given the root of those
# certificates on a disk and told to trust it, has to refuse a server
# whose certificate is too old, is for another name or was signed by
# nobody it knows. The same web server has the packages of packages/,
# laid out and signed with that key, and a second time under a higher
# version (lisp/parker.lisp): the machine has to refuse them by plain
# HTTP, without a key and with another one, install the package that
# there is, launch its application, and put the newer version in its
# place. The web server also has a few pages (tools/pages), for the web
# browser (lisp/ares.lisp): the machine launches it at them by HTTPS,
# follows a link and goes back with the keys, and lays the first page out
# at its prompt, where the lines have to be the ones that the host tests
# make of the same page. tools/serve.py is also an IRC server, with TLS
# at one port and without TLS at a second port. The machine reads 8,000
# lines from it through TLS. It refuses the server under a name that the
# certificate does not have. Then it launches the IRC client
# (lisp/violet.lisp), which joins a channel, sends a line and leaves
# (issue #236). Then it has to refuse the release while it has no key or
# another one, take it, by HTTPS, and come up as the other system, with
# the package loaded into the world that was made again, and take the
# package out (tools/network.txt). Its disk has 48 MiB (MKDISK=): beside
# the system, the one that it takes and the world that it saved, a kernel
# has to find room next to the one it replaces, and that world is up to
# 3 MiB longer from one build to the next, by where a collection falls
# (issue #539). Then another machine installs every package of packages/
# from the same server, launches each application and takes the package
# out, from a session that the build makes (aarch64-packages,
# build/packages.txt, site/build.py --packages, issue #119). Then the user
# manual: what it shows of
# the prompt (site/manual.html) is typed at a machine, which saves its
# world, and at the same machine started again. The first of those two
# boots has three minutes (TIMEOUT=180). Its session grows with the
# manual, and CI took 73 to 82 s of the usual 90 for it: a runner one
# tenth slower stopped the job (issue #563). That machine has a second
# disk, with a volume that has nothing on it, given to it the way
# tools/run.sh gives a user's machine a disk of the user's own (WORK=): the
# manual keeps a file there, and the machine that is started again has to
# find it. Then volumes: a machine with such a second disk, in the world
# that the first session of its kind saved, is typed tools/volumes.txt. It
# has to say which volumes it has, find, write, load and delete files by
# names that say their volume, copy a file that is no text from the one to
# the other byte for byte, and open and save one there in Emma; and in two
# windows of Jaid (lisp/jaid.lisp), one on each volume, the mouse has to
# carry a file from the one and let it go on the other, where a copy of it
# has to be afterwards, and on a directory of its own volume, where it has
# to move to; Ctrl-X and Ctrl-V have to move a file to the other volume,
# in the place of the one of that name, once the window was told y; and
# the way up from a volume's first directory has to list the two. The
# host's checker looks at both volumes afterwards.
# Then the object system (lisp/clos.lisp): a machine in the world that the
# first x86_64 session saved is typed tools/objects.txt, the transcript
# that the host tests have answered by that file under SBCL and by SBCL's
# own object system, and has to give the same answers a third time. (It
# starts from that world and not from the files because the transcript
# grows with the object system, and a start from the files is twenty-five
# seconds where CI emulates the machine. It is given three hundred seconds,
# like the other long sessions: a form that is typed is a tenth of a
# second there, and there are six hundred of them.) Then the heap when it
# is full: a machine of 128 MiB (MEM=) in that same world is typed
# tools/memory.txt. It fills the heap for a handler, for the REPL and
# for the debugger, prints seven million digits, and takes an image of the
# heap. After each the heap has to be as short as it was before, and the
# image wants its page frames side by side, which they were not on x86_64
# once the heap had been long (issue #536). (The machine is that small
# because x86_64 is emulated on most hosts, and a heap of that size is
# full in a second or two there: the session is ten seconds where the Mac
# emulates the machine.) Then the directives of FORMAT
# (lisp/format.lisp), the same way: a machine in the world that the first
# AArch64 session saved is typed tools/format.txt, which the host tests
# have answered by that file under SBCL and by SBCL's own FORMAT, and
# after it tools/language.txt, hash tables, vectors that grow, DEFSTRUCT's
# options, LOOP with its keywords and what else SBCL is the second opinion
# on, which the host tests have answered by SBCL, and by SBCL with
# lisp/loop.lisp for its LOOP. (The two are one session, so that the
# second costs no boot, and it is given three hundred seconds as well.)
# Then AArch64 once more,
# with the collector at every safe point of the evaluator: whatever the
# evaluator fails to hold on to is gone at its next call. Its disk is the
# one that the first session of that machine left, which has two things on
# it for this boot. The saved world, with one byte of it changed: the
# kernel has to say so, and start from the files. And a file \clara\stress,
# which asks the kernel to load boot.lisp again and to repeat the
# evaluator's self-test with such a collection, and then the compiler's,
# for what compiled code holds, before the rest of the world is in the heap
# for every collection to go through. tools/stress.txt
# then has the collector do the same for a few forms at the prompt, one of
# them typed on the keyboard. Where AArch64 is emulated, on CI, all of that
# in one boot was 1,998 s of its 2,100 s on a slow runner, and it is longer
# with every piece of the language (issue #578). So it is two boots, and
# the first words of the file say which half a boot does (STRESS=,
# tools/mkdisk.py --stress, kernel/lisp/lisp.c). "the evaluator" is
# aarch64-stress: boot.lisp and the texts of the evaluator, and a short
# session (tools/stress-evaluator.txt). "compiled code" is
# aarch64-stress-code: the texts in compiled code and in code for the
# processor, and tools/stress.txt. Each half is a part of its own, with a
# job of its own on CI, and each is given fifty minutes, which with
# the first boot's five and the job's other steps is less than the
# sixty minutes of its job. With thirty-five minutes, the half for the
# evaluator ran out of its time at 0.0.482 on a slow runner, at the last
# form of its session (Julio's pick of 2026-12-31). The kernel that checks itself is given
# 1,400 s three times over (PATIENCE), seventy minutes, which with the first
# boot's fifteen is less than the ninety minutes of its job (issue #506).
# There the half for compiled code is the long one: 2,289 s on the runner
# of 2026-12-21, where the half for the evaluator took 786 s.
# A world that was saved is compiled
# through and through, and the second boot of each machine has to say so:
# none of its functions is left for the evaluator to walk, and the machine
# runs the three that the first session compiled for it, and no other: the
# rest is the processor's. A disk of the user's own, which WORK= names for
# `make run-*`, stays out of all of them: a machine here has the disks that
# its line gives it.
# A disk for a machine to have as a disk of USB: a volume with one file.
STICK := $(BUILD)/stick.img
$(STICK): tools/mkdisk.py
	mkdir -p $(BUILD)/stick
	printf 'A stick of USB.\n' > $(BUILD)/stick/hello.txt
	python3 -I tools/mkdisk.py --fat 16 --table mbr $(BUILD)/stick $@

# The boots are in five parts, and each part is a target by itself as well,
# for CI, which gives each a job of its own and runs them all at once, in a
# tree where no other part has run (.github/workflows/ci.yml and
# sanitizers.yml, issue #373): test-x86_64, test-aarch64, test-aarch64-gic2,
# test-aarch64-stress and test-aarch64-stress-code. The first three are the
# three machines, each with all of its boots: its first session, and the
# boots after it, most of which start from the disk that the session left.
# The fourth and the fifth are the two halves of the boot that collects at
# every safe point, which in one boot took longer than the twelve boots of
# AArch64 together where the machines are emulated: each half starts from
# the disk of the first AArch64 session, so its part boots that session
# once more, for the disk.
# `make test` is all five, one boot after the other: the first sessions of
# the three machines, so that a session which a change has broken says so
# within minutes, then the rest of each part in turn, with the first AArch64
# session booted once. A boot's line stands in one place, in one of the
# pieces below, which `make test` and the parts are both made of: a new boot
# goes into the piece of its machine, and is then a part of both.
PARTS := test-x86_64 test-aarch64 test-aarch64-gic2 test-aarch64-stress test-aarch64-stress-code
.PHONY: $(PARTS)
test $(PARTS): export WORK :=
test $(PARTS): export SOUND := capture
test $(PARTS): export UTM :=
GROWN := 300
SECOND = -drive if=none,id=second,format=raw,readonly=on,file=$(BUILD)/$(1).img -device virtio-blk-pci,drive=second
UPGRADED := EXPECT='^ClaraOS: starting the system that is to be tried;;^system: .*-other has come to its prompt;;^world: made anew by ClaraOS .*-other;;^home: /home/init.lisp is loaded, 3 forms of it, and 4 were passed over:;;^home:     the stack is full;;^home:   (defvar \*unread\* (no-such-package:name));;^home:     no package has the name before the colon, at line 5, column 19;;^home:     /home/init.lisp is loaded into a new world by itself;;^home: /home/defined.lisp is loaded, [0-9]* forms[^ ]*$$;;^home: /home/settings.lisp is loaded, 4 forms[^ ]*$$;;^world: the launcher.s list is in the order that its lines were moved into in the world before;;^world:   .*\*JOBS\*;;^world:   .*\*WINDOW\*;;^world:   .*NOT-WRITTEN-DOWN;;^world: it is saved as it is now;;^home: /home/defined.lisp has 1 form that this world did not have, which is loaded now'
POWER :=SESSION=tools/power.txt MARKER='^clara: turning the machine off' EXPECT='^lisp: the heap is an image'
AS_UTM = UTM=1 SESSION=tools/utm.txt EXPECT='^lisp: the heap is an image;;^usb: .* is a USB controller$(1), and at them 3 devices;;^input: .* is a tablet, QEMU USB Tablet;;^input: .* is a mouse, QEMU USB Mouse;;^input: .* is a keyboard, QEMU USB Keyboard;;^sound: .* is a sound card of Intel.s kind: 48000 frames a second'
NOTHING :=
NEWEST := : 8 ports
OLDER := $(NOTHING) of the kind EHCI: 6 ports
WITH_STICKS := SESSION=tools/usb.txt STICKS='$(STICK) $(STICK) $(STICK)'
BEHIND_A_HUB := -device usb-hub,bus=usb-bus.0,port=1 -device usb-kbd,bus=usb-bus.0,port=1.1 -device usb-storage,bus=usb-bus.0,port=1.2,drive=stick1 -device usb-storage,bus=usb-bus.0,port=2,drive=stick2
RESUME := SESSION=tools/resumed.txt EXPECT='^lisp: the heap is an image;;^type: 13 files of outlines came with the system;;^lisp: and with it [0-9]* KiB of code for the processor;;^lisp:   of the functions .* and 0 are walked;;^lisp:   the processor runs [1-9][0-9]* of the compiled ones itself, .* and the machine 3[^0-9]*$$'
define FIRST_X86_64
	TIMEOUT=450 tools/boottest.sh x86_64
endef
define FIRST_AARCH64
	TIMEOUT=300 MKDISK="--fat 16 --table mbr --size 48" tools/boottest.sh aarch64 -machine gic-version=3
endef
define FIRST_GIC2
	NAME=aarch64-gic2 NO_HVF=1 TIMEOUT=300 MKDISK="--fat 12 --table none --size 48" tools/boottest.sh aarch64 -machine gic-version=2
endef
define AFTER_X86_64
	NAME=x86_64-resumed DISK=$(BUILD)/boot-x86_64.img $(RESUME) tools/boottest.sh x86_64
	python3 -I tools/mkdisk.py --size $(GROWN) --grow $(BUILD)/boot-x86_64.img $(BUILD)/grown-x86_64.img
	NAME=x86_64-utm DISK=$(BUILD)/grown-x86_64.img $(call AS_UTM,$(OLDER)) tools/boottest.sh x86_64
	NAME=x86_64-usb DISK=$(BUILD)/boot-x86_64.img HUB='00:1d.0 port 1' INPUT='-usb $(BEHIND_A_HUB)' $(WITH_STICKS) \
		EXPECT='^lisp: the heap is an image;;^usb: 00:1d.7 is a USB controller of the kind EHCI: 6 ports, and at them 1 devices;;^usb: 00:1d.0 is a USB controller of the kind UHCI: 2 ports, and at them 3 devices;;^usb:   port 1.2 46f4:0001 QEMU USB HARDDRIVE;;^input: 00:1d.0 port 1.1 is a keyboard, QEMU USB Keyboard;;^disk: 00:1d.7 port 2 has 63488 sectors of 512 bytes, 31 MiB;;^disk: 00:1d.0 port 1.2 has 63488 sectors of 512 bytes, 31 MiB' \
		tools/boottest.sh x86_64
	NAME=x86_64-power DISK=$(BUILD)/boot-x86_64.img $(POWER) tools/boottest.sh x86_64
	python3 -I tools/mkdisk.py $(BUILD)/system-other/esp $(BUILD)/other.img
	NAME=x86_64-upgrade DISK=$(BUILD)/grown-x86_64.img SESSION=tools/upgrade.txt TIMEOUT=300 $(UPGRADED) \
		tools/boottest.sh x86_64 $(call SECOND,other)
	NAME=x86_64-objects DISK=$(BUILD)/boot-x86_64.img SESSION=tools/objects.txt TIMEOUT=450 \
		EXPECT='^lisp: the heap is an image' tools/boottest.sh x86_64
	NAME=x86_64-memory DISK=$(BUILD)/boot-x86_64.img MEM=128M SESSION=tools/memory.txt TIMEOUT=300 \
		EXPECT='^lisp: the heap is an image' tools/boottest.sh x86_64
endef
define AFTER_AARCH64
	python3 -I tools/mkdisk.py --size $(GROWN) --grow $(BUILD)/boot-aarch64.img $(BUILD)/grown-aarch64.img
	NAME=aarch64-resumed DISK=$(BUILD)/grown-aarch64.img $(RESUME) tools/boottest.sh aarch64 -machine gic-version=3
	NAME=aarch64-utm DISK=$(BUILD)/boot-aarch64.img $(call AS_UTM,$(NEWEST)) tools/boottest.sh aarch64 -machine gic-version=3
	NAME=aarch64-usb DISK=$(BUILD)/boot-aarch64.img HUB='00:02.0 port 5' INPUT='-device nec-usb-xhci,id=usb-bus $(BEHIND_A_HUB)' $(WITH_STICKS) \
		EXPECT='^lisp: the heap is an image;;^usb: 00:02.0 is a USB controller: 8 ports, and at them 4 devices;;^usb:   port 5.2 46f4:0001 QEMU USB HARDDRIVE;;^input: 00:02.0 port 5.1 is a keyboard, QEMU USB Keyboard;;^disk: 00:02.0 port 5.2 has 63488 sectors of 512 bytes, 31 MiB;;^disk: 00:02.0 port 2 has 63488 sectors of 512 bytes, 31 MiB' \
		tools/boottest.sh aarch64 -machine gic-version=3
	NAME=aarch64-power DISK=$(BUILD)/boot-aarch64.img $(POWER) tools/boottest.sh aarch64 -machine gic-version=3
	python3 -I tools/mkdisk.py $(BUILD)/system-broken/esp $(BUILD)/broken.img
	rm -rf $(BUILD)/at-once
	cp -R $(BUILD)/system-other/esp $(BUILD)/at-once
	touch $(BUILD)/at-once/clara/at-once
	python3 -I tools/mkdisk.py $(BUILD)/at-once $(BUILD)/at-once.img
	NAME=aarch64-at-once SESSION=tools/at-once.txt TIMEOUT=300 \
		EXPECT='^system: .*-other is taken from another disk;;^ClaraOS: starting the system that is to be tried;;^system: .*-other has come to its prompt;;^world: every function and every variable that the world before had is defined in this one;;^world: it is saved as it is now' \
		tools/boottest.sh aarch64 -machine gic-version=3 $(call SECOND,at-once)
	NAME=aarch64-trial DISK=$(BUILD)/grown-aarch64.img SESSION=tools/trial.txt TIMEOUT=300 PANICS=1 \
		EXPECT='^system: .*-broken was tried and did not come to its prompt;;^lisp: clara.image is passed over;;^world:   It is kept, and the next start tries it once more;;^world: the world that was saved did not come to its prompt a second time' \
		tools/boottest.sh aarch64 -machine gic-version=3 $(call SECOND,broken)
	rm -rf $(BUILD)/releases $(BUILD)/release-key $(BUILD)/certs $(BUILD)/trusted
	python3 -I tools/release.py key $(BUILD)/release-key > $(BUILD)/release-key.public
	python3 -I tools/release.py make $(BUILD)/system-other/esp/clara/$(VERSION)-other $(BUILD)/releases $(BUILD)/release-key
	python3 -I tools/release.py packages packages $(BUILD)/releases/packages $(BUILD)/release-key
	rm -rf $(BUILD)/packages-newer && cp -R packages $(BUILD)/packages-newer
	sed -i.bak 's/^package sun .*/package sun 9.0.0/' $(BUILD)/packages-newer/sun/package && rm $(BUILD)/packages-newer/sun/package.bak
	python3 -I tools/release.py packages $(BUILD)/packages-newer $(BUILD)/releases/newer $(BUILD)/release-key
	cp -R tools/pages $(BUILD)/releases/pages
	python3 -I tools/certs.py $(BUILD)/certs releases.test rsa.test:rsa large.test:large old.test:old six.test
	mkdir -p $(BUILD)/trusted && cp $(BUILD)/certs/root.pem $(BUILD)/trusted/ && python3 -I tools/mkdisk.py $(BUILD)/trusted $(BUILD)/trusted.img
	NAME=aarch64-network SERVE=$(BUILD)/releases CERTS=$(BUILD)/certs WORK=$(BUILD)/trusted.img KEY=$$(cat $(BUILD)/release-key.public) \
		SESSION=tools/network.txt TIMEOUT=300 MKDISK="--size 48" \
		EXPECT='^random: .* makes numbers that nobody can guess;;^ClaraOS: starting the system that is to be tried;;^system: .*-other has come to its prompt;;^packages: sun 9.0.0 is installed, and is loaded into this world;;^world: 1 variable has the value that it had come to;;^world: it is saved as it is now' \
		tools/boottest.sh aarch64 -machine gic-version=3
	python3 -I site/build.py --packages $(BUILD)/packages.txt
	NAME=aarch64-packages SERVE=$(BUILD)/releases CERTS=$(BUILD)/certs WORK=$(BUILD)/trusted.img KEY=$$(cat $(BUILD)/release-key.public) \
		SESSION=$(BUILD)/packages.txt TIMEOUT=300 MKDISK="--size 48" \
		EXPECT='^parker: .* is installed;;^parker: .* is no longer installed' \
		tools/boottest.sh aarch64 -machine gic-version=3
	python3 -I tools/mkdisk.py $(BUILD)/releases/packages $(BUILD)/packages-vol.img
	NAME=aarch64-volume-source NET= DISK=$(BUILD)/boot-aarch64.img WORK=$(BUILD)/packages-vol.img \
		SESSION=tools/volume-source.txt KEY=$$(cat $(BUILD)/release-key.public) \
		EXPECT='^lisp: the heap is an image' \
		tools/boottest.sh aarch64 -machine gic-version=3
	python3 -I site/build.py --sessions $(BUILD)
	rm -rf $(BUILD)/empty && mkdir -p $(BUILD)/empty && python3 -I tools/mkdisk.py $(BUILD)/empty $(BUILD)/work.img
	NAME=manual TIMEOUT=180 WORK=$(BUILD)/work.img SESSION=$(BUILD)/manual-first.txt tools/boottest.sh aarch64 -machine gic-version=3
	NAME=manual-again DISK=$(BUILD)/boot-manual.img WORK=$(BUILD)/work-manual.img SESSION=$(BUILD)/manual-again.txt \
		EXPECT='^lisp: the heap is an image;;^lisp:   of the functions .* and 0 are walked' \
		tools/boottest.sh aarch64 -machine gic-version=3
	python3 -I tools/mkdisk.py --label WORK $(BUILD)/empty $(BUILD)/work-labelled.img && \
	NAME=aarch64-volumes DISK=$(BUILD)/boot-aarch64.img WORK=$(BUILD)/work-labelled.img SESSION=tools/volumes.txt \
		EXPECT='^lisp: the heap is an image;;^files: names are looked up on the first of these volumes;;^files: a FAT32 volume of 33 MiB on the disk 00:06.0, from its sector 2048 on "WORK"' \
		tools/boottest.sh aarch64 -machine gic-version=3
	cat tools/format.txt tools/language.txt > $(BUILD)/format-language.txt
	NAME=aarch64-format DISK=$(BUILD)/boot-aarch64.img SESSION=$(BUILD)/format-language.txt TIMEOUT=300 \
		EXPECT='^lisp: the heap is an image' tools/boottest.sh aarch64 -machine gic-version=3
endef
define AFTER_GIC2
	NAME=aarch64-gic2-resumed NO_HVF=1 DISK=$(BUILD)/boot-aarch64-gic2.img $(RESUME) \
		tools/boottest.sh aarch64 -machine gic-version=2
	python3 -I tools/mkdisk.py --size $(GROWN) --grow $(BUILD)/boot-aarch64-gic2.img $(BUILD)/grown-aarch64-gic2.img
	NAME=aarch64-gic2-utm NO_HVF=1 DISK=$(BUILD)/grown-aarch64-gic2.img $(call AS_UTM,$(NEWEST)) \
		tools/boottest.sh aarch64 -machine gic-version=2
endef
STRESSED := TIMEOUT=$(if $(SANITIZE),1400,3000) DISK=$(BUILD)/boot-aarch64.img SPOIL=1
define STRESS
	NAME=aarch64-stress SESSION=tools/stress-evaluator.txt STRESS='the evaluator' $(STRESSED) \
		EXPECT='^lisp: clara.image is not resumed: it is not what was saved;;^lisp: a collection at every safe point: boot.lisp once more in [0-9]\{4,\}, [0-9]* texts once more in [0-9]\{5,\}' \
		REFUSE='^lisp: a collection at the safe points of' \
		tools/boottest.sh aarch64 -machine gic-version=3
endef
define STRESS_CODE
	NAME=aarch64-stress-code SESSION=tools/stress.txt STRESS='compiled code' $(STRESSED) \
		EXPECT='^lisp: clara.image is not resumed: it is not what was saved;;^lisp: a collection at the safe points of compiled code, [0-9]* to a text: [0-9]* texts once more in [0-9]\{4,\};;^lisp: a collection at the safe points of code for the processor, [0-9]* to a text: [0-9]* texts in [0-9]\{3,\}' \
		REFUSE='^lisp: a collection at every safe point' \
		tools/boottest.sh aarch64 -machine gic-version=3
endef
test-x86_64: all $(BUILD)/system-other/stamp $(STICK)
	$(FIRST_X86_64)
	$(AFTER_X86_64)
test-aarch64: all $(BUILD)/system-other/stamp $(BUILD)/system-broken/stamp $(STICK)
	$(FIRST_AARCH64)
	$(AFTER_AARCH64)
test-aarch64-gic2: all
	$(FIRST_GIC2)
	$(AFTER_GIC2)
test-aarch64-stress: all
	$(FIRST_AARCH64)
	$(STRESS)
test-aarch64-stress-code: all
	$(FIRST_AARCH64)
	$(STRESS_CODE)
test: all $(if $(SANITIZE),,host-test release-test) $(BUILD)/system-other/stamp $(BUILD)/system-broken/stamp $(STICK)
	$(FIRST_X86_64)
	$(FIRST_AARCH64)
	$(FIRST_GIC2)
	$(AFTER_X86_64)
	$(AFTER_AARCH64)
	$(AFTER_GIC2)
	$(STRESS)
	$(STRESS_CODE)

image: all
	tools/mkimage.sh

# This build as a release: the system's directory laid out the way a web
# server hands it out (tools/release.py), as the newest release of the
# directory that RELEASES= names, and signed with the key in the file that
# KEY= names. It is what the website's workflow publishes at
# https://claraos.org/releases/ (.github/workflows/site.yml), which is
# where a ClaraOS looks for a newer one (lisp/system.lisp). The key has
# to be the one whose public half the system has in it, or nothing is laid
# out: no ClaraOS would take a release that another key signed, so there
# must be none to publish. And what was laid out is held against that half
# once more, the way a machine will hold it. PUBLIC= names another public
# half, for a key that was made for a test, which `make test` does. With
# PACKAGES=, the packages of the directory packages/ are laid out there as
# well, with their index, signed with the same key and held against the
# same half: that is what the workflow publishes at
# https://claraos.org/packages/, where Parker looks for what can be
# installed (lisp/parker.lisp).
PUBLIC := $(shell sed -n 's/^(defvar \*release-key\* "\([0-9a-f]*\)").*/\1/p' lisp/system.lisp)
release: all
	@[ -n "$(KEY)" ] && [ -n "$(RELEASES)" ] || { \
		echo "usage: make release KEY=<the file that holds the secret half of the key> RELEASES=<a directory> [PACKAGES=<a directory>]" >&2; exit 1; }
	@[ $$(printf %s "$(PUBLIC)" | wc -c) -eq 64 ] || { \
		echo "make release: lisp/system.lisp has no public half of a key where the Makefile reads it, 64 digits, so there is nothing to hold the key against" >&2; exit 1; }
	python3 -I tools/release.py make $(BOOTDIR) $(RELEASES) $(KEY) "$(PUBLIC)"
	python3 -I tools/release.py verify "$(PUBLIC)" $(RELEASES)/$(SYSTEM)/manifest $(RELEASES)/$(SYSTEM)/manifest.sig
ifneq ($(PACKAGES),)
	python3 -I tools/release.py packages packages $(PACKAGES) $(KEY) "$(PUBLIC)"
	python3 -I tools/release.py verify "$(PUBLIC)" $(PACKAGES)/index $(PACKAGES)/index.sig
endif

# `make release` as the website's workflow runs it, with a key that is made
# for the purpose, since the workflow has its key from an environment that
# only main deploys to and so cannot be tried anywhere else. Told that the
# public half of that key is the one to go by, it has to lay the build out
# as a release that names this system, and the packages with an index that
# has every one of them. Left to read the half that the system has, it has
# to refuse the key for not being that one, and to lay nothing out, neither
# a release nor packages. `make test` begins with it. The make that it calls has
# another name here than the one that make knows its own by: a line with
# that name in it is run even when make was asked to run nothing and to
# say what it would (-n), and what these lines look at is not there then.
AGAIN = $(MAKE) --no-print-directory
release-test: all
	rm -rf $(BUILD)/try-key $(BUILD)/published $(BUILD)/published-packages $(BUILD)/refused $(BUILD)/refused-packages
	python3 -I tools/release.py key $(BUILD)/try-key > $(BUILD)/try-key.public
	$(AGAIN) release KEY=$(BUILD)/try-key PUBLIC=$$(cat $(BUILD)/try-key.public) RELEASES=$(BUILD)/published \
		PACKAGES=$(BUILD)/published-packages
	[ "$$(cat $(BUILD)/published/latest)" = "$(SYSTEM)" ]
	[ "$$(grep -c '^package ' $(BUILD)/published-packages/index)" -eq "$$(ls packages/*/package | wc -l)" ]
	if $(AGAIN) release KEY=$(BUILD)/try-key RELEASES=$(BUILD)/refused PACKAGES=$(BUILD)/refused-packages \
			> $(BUILD)/release-refused.log 2>&1 \
		|| ! grep -q "and not \"$(PUBLIC)\", which is the one to hold it against" $(BUILD)/release-refused.log \
		|| [ -e $(BUILD)/refused ] || [ -e $(BUILD)/refused-packages ]; then \
		cat $(BUILD)/release-refused.log; \
		echo "make release: a key that is not the one which the system has was not refused for being that, or something was laid out with it"; \
		exit 1; fi

# Regenerate kernel/font.c and lisp/font.lisp, the same glyphs for the two
# consoles, after changing the font or tools/bdf2c.py.
font:
	python3 -I tools/bdf2c.py fonts/spleen-8x16.bdf fonts/LICENSE.spleen kernel/font.c lisp/font.lisp

# The website, the way .github/workflows/site.yml builds it for GitHub Pages:
# the front page and the user manual, which is held against the kernel on
# the way, and stops the build when a name is defined that it has no word
# about.
site:
	python3 -I site/build.py $(BUILD)/site

# The picture on the website's front page: what the screen of AArch64
# showed at the end of `make test`, in the world that came back, with the
# version that the machine itself named written into the file. `make site`
# refuses a picture of another version than the kernel's, so this goes
# with every change of version, after `make test`.
screenshot:
	python3 -I site/build.py --screenshot $(BUILD)/screen-aarch64-resumed.png $(BUILD)/boot-aarch64-resumed.log

clean:
	rm -rf $(BUILD)
