#!/bin/sh
# Headless boot check: boot one arch under QEMU, from a disk made for the
# purpose; when the kernel starts to read, type a session at it, on the
# serial port and on the keyboard; wait for the kernel's last line; compare
# what it answered with what the session says it must; save what the
# screen shows as a PNG; and have the host look at the volume that the
# kernel booted from, and wrote to.
# usage: tools/boottest.sh <x86_64|aarch64> [extra qemu args...]
#        such as: -smp 4, -cpu max, -machine gic-version=2
# env:   TIMEOUT=90   MARKER="text to wait for" (the kernel's last line, which
#                 is "clara: nothing more to do" unless this says another. A
#                 session that ends by shutting the machine down has
#                 "clara: turning the machine off" for it: the machine then has
#                 to go by itself, and there is no screen left to save.)
#        PATIENCE=3 (the boot is given that many times its TIMEOUT, whatever
#                 that is: for a kernel that is slower than the one the times
#                 were set for, as one that checks itself is, which the
#                 Makefile builds with SANITIZE=)
#        SESSION=tools/session.txt (what is typed and what has to come back;
#                 empty: only Ctrl-D is typed. {{system}} in it is the name of
#                 the system that was built, and {{version}} its version. The
#                 address of an object, #<ACCOUNT {...}>, is not compared.)
#        PANICS=1 (how many times the kernel is to stop with a report on the
#                 way, a panic or an exception: 0 unless this says otherwise,
#                 and one more than that ends the boot at once)
#        NAME=aarch64-gic2 (what the files in build/ are called; default: the arch)
#        MKDISK="--fat 16 --table mbr" (the kind of disk that is made of the ESP
#                 directory for the machine to boot from: tools/mkdisk.py)
#        DISK=build/boot-aarch64.img (boot a copy of that disk instead, with
#                 whatever is on it: the world that another boot saved, or the
#                 image that `make image` makes for UTM)
#        SPOIL=1 (and change a byte of the world that was saved on it first)
#        STRESS="the evaluator" (and write those words into the file
#                 \clara\stress of that disk first: they say which half of
#                 the slow test of the collector the kernel does)
#        EXPECT="pattern" (a line that the boot report has to have; several
#                 patterns with ;; between them are a line each)
#        REFUSE="pattern" (a line that the boot report must not have; several
#                 patterns go the same way)
#        WORK=build/work.img (give the machine a copy of that disk as well, the
#                 way tools/run.sh gives a user's machine a disk of the user's
#                 own; afterwards the host looks at the volume on it too)
#        STICKS="build/stick.img build/stick.img" (disks for the machine to have
#                 as disks of USB: QEMU is given a copy of each,
#                 build/stick-<name>-1.img and so on, as the drives stick1,
#                 stick2 and so on, for the devices that INPUT= names or that
#                 the session plugs in to be made of, "-device
#                 usb-storage,drive=stick1"; afterwards the host looks at
#                 the volume on each of them too. {{hub}} in the session is
#                 what HUB= says: where a hub is on this machine, as the
#                 kernel says it, which is not the same on every machine)
#        SERVE=directory (the machine has somewhere to fetch from: the
#                 directory, by HTTP, and a name server that knows every name
#                 which ends in .test, both on this computer and on one port
#                 (tools/serve.py). {{port}} in the session is that port,
#                 which the machine reaches at 10.0.2.2, and {{key}} is what
#                 KEY= says, the public half of the key that a release there
#                 is signed with. And the machine can be spoken to: what
#                 connects to another port of this computer is handed on to
#                 the port 7007 of the machine, and the web server does that
#                 when it is asked for /knock/<text>, and answers with what
#                 the machine said. What goes over the wire of such a
#                 machine is kept in build/packets-<name>.pcap, the first
#                 128 bytes of each packet, for `tcpdump -nn -ttt -r`: when
#                 a fetch goes wrong, that says which side went quiet)
#        CERTS=directory (and the same directory by HTTPS, on another port,
#                 which is {{secure}} in the session: the certificates that
#                 the server shows are the ones in that directory, which
#                 tools/certs.py makes. The server is then an IRC server
#                 also: {{irc}} is its port with TLS, and {{irc-plain}}
#                 is its port without TLS)
#        SOUND=capture (what the machine plays is written into
#                 build/sound-<name>.wav and nothing is heard: the default.
#                 Where the session says what is to be heard, in lines that
#                 begin with ^H, that file has to hold it, by tools/heard.py.
#                 Anything else is for tools/run.sh, as it stands: SOUND= is a
#                 machine with no sound card)
#        UTM=1 (the machine has the keyboard, the pointers and the sound card
#                 that UTM gives one, and not virtio's: tools/run.sh. What
#                 Intel's card plays is written into the same file, and a
#                 session for it says what is to be heard in one line, "^H
#                 about ...", since that card plays by the clock)
#        plus what tools/run.sh reads
set -eu
arch=${1:?usage: tools/boottest.sh <arch> [qemu args]}
shift
name=${NAME:-$arch}
marker=${MARKER:-clara: nothing more to do}
timeout=$((${TIMEOUT:-90} * ${PATIENCE:-1}))
# Does the session end with the machine turning itself off?
case "$marker" in
*"turning the machine off"*) goes=1 ;;
*) goes= ;;
esac
session=${SESSION-tools/session.txt}
log=build/boot-$name.log
shot=build/screen-$name.png
sock=build/monitor-$name.sock
keys=build/serial-$name.in
orders=build/monitor-$name.in
answers=build/monitor-$name.log
typing=build/typing-$name
heard=build/session-$name.txt
asked=build/asked-$name.txt
scratch=build/scratch-$name.img
boot=build/boot-$name.img
wav=build/sound-$name.wav
packets=build/packets-$name.pcap
times=build/times-$name.txt
mkdir -p build
rm -f "$shot" "$sock" "$keys" "$orders" "$answers" "$heard" "$asked" "$typing".* "$scratch" "$wav" "$packets" "$times"

# What the machine plays goes into a file, at the pace that its card plays
# at, so that the file has the numbers that the machine sent and no others.
case "${SOUND-capture}" in
capture)
    if [ -n "${UTM:-}" ]; then
        SOUND="-audiodev wav,id=sound,path=$wav,out.frequency=48000 -device intel-hda -device hda-duplex,audiodev=sound"
    else
        SOUND="-audiodev wav,id=sound,path=$wav,out.frequency=48000 -device virtio-sound-pci,audiodev=sound,streams=1"
    fi ;;
esac
export SOUND
: > "$log"

# A machine that is to fetch something gets somewhere to fetch it from,
# which lasts as long as this script does. And what the two say to each
# other is kept, as QEMU's network saw it: a fetch that fails now and then
# says that the other side sent nothing, or ended the connection, and the
# packets say whether it did (issues #96 and #248). The network is the one
# that tools/run.sh makes, which it calls `net`; a machine that was given
# another with NET= keeps none.
port=0 secure=0 knock=0 irc=0 ircplain=0 dump=
if [ -n "${SERVE:-}" ]; then
    [ -n "${NET+given}" ] || dump="-object filter-dump,id=packets,netdev=net,file=$packets,maxlen=128"
    rm -f "build/serve-$name.port"
    python3 -I tools/serve.py "$SERVE" "build/serve-$name.port" ${CERTS:+"$CERTS"} > "build/serve-$name.log" 2>&1 &
    server=$!
    trap 'kill "$server" 2> /dev/null || true' EXIT
    n=0
    while [ ! -s "build/serve-$name.port" ] && [ "$n" -lt 100 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    read -r port secure knock irc ircplain < "build/serve-$name.port" 2> /dev/null || port=0
    if [ "$port" = 0 ]; then
        echo "boottest $name: FAILED, tools/serve.py did not start"
        cat "build/serve-$name.log"
        exit 1
    fi
    # the port of this computer that leads to the machine's port 7007, which the web server found free
    FORWARD=$knock:7007
    export FORWARD
fi

# A session can name the system that was built and its version, which are
# different for every build: they are written into a copy of it. And the
# ports that it fetches from, the key that what it fetches is signed
# with, how many certificates the system's list has ({{roots}}), and what
# time it is on this computer as the machine is started, in seconds since
# 1900 began, which is how the machine counts it too ({{now}}).
if [ -n "$session" ]; then
    system=$(ls "${ESP:-build/esp}/clara" 2> /dev/null | head -1)
    version=$(sed -n 's/^#define CLARA_VERSION "\(.*\)"/\1/p' kernel/kernel.h)
    sed -e "s/{{system}}/$system/g" -e "s/{{version}}/$version/g" -e "s/{{port}}/$port/g" -e "s/{{secure}}/$secure/g" \
        -e "s/{{irc}}/$irc/g" -e "s/{{irc-plain}}/$ircplain/g" \
        -e "s/{{hub}}/${HUB:-}/g" \
        -e "s/{{key}}/${KEY:-}/g" -e "s/{{roots}}/$(grep -c 'BEGIN CERTIFICATE' lisp/roots.pem)/g" \
        -e "s/{{now}}/$(($(date +%s) + 2208988800))/g" \
        "$session" > "build/typed-$name.txt"
    session=build/typed-$name.txt
fi

# The disk that the machine boots from, and that its kernel writes to: a
# new one, or a copy of the one that was asked for, so that a disk is only
# ever written to by the boot it was made for.
if [ -z "${DISK:-}" ]; then
    # shellcheck disable=SC2086
    python3 -I tools/mkdisk.py ${MKDISK:-} build/esp "$boot"
elif [ ! "$DISK" -ef "$boot" ]; then
    rm -f "$boot"
    cp -c "$DISK" "$boot" 2> /dev/null || cp "$DISK" "$boot"
fi
[ -z "${SPOIL:-}" ] || python3 -I tools/mkdisk.py --spoil "$boot"
[ -z "${STRESS:-}" ] || python3 -I tools/mkdisk.py --stress "$STRESS" "$boot"

# A disk of the user's own, when the machine is to have one: a copy of it
# as well, so that the disk that was named is never written to, and the
# copy is what the next boot of the same machine can be given.
# The disks that the machine is to have as disks of USB: a copy of each,
# which QEMU knows by a name, for a device to be made of.
sticks= drives= n=0
for stick in ${STICKS:-}; do
    n=$((n + 1))
    cp "$stick" "build/stick-$name-$n.img"
    sticks="$sticks build/stick-$name-$n.img"
    drives="$drives -drive if=none,id=stick$n,format=raw,file=build/stick-$name-$n.img"
done
work=
if [ -n "${WORK:-}" ]; then
    work=build/work-$name.img
    if [ ! "$WORK" -ef "$work" ]; then
        rm -f "$work"
        cp -c "$WORK" "$work" 2> /dev/null || cp "$WORK" "$work"
    fi
fi

# A second disk, a mebibyte of zeroes, for a session to write sectors to
# that are nobody's: the boot volume has files on it. It comes after every
# other device of the machine.
dd if=/dev/zero of="$scratch" bs=1024 count=1024 2> /dev/null

# A session is a transcript. The lines that begin with a prompt, "> ",
# are what gets typed, without the prompt, and so are the lines after
# such a line that begin with the two spaces of a form that goes on.
# Ctrl-D after the last one ends the kernel's reading. A line that begins
# with two spaces after a line of the kernel's is the kernel's as well:
# what DESCRIBE and the pretty printer set in. Only the first line of an
# answer cannot begin that way. The lines that begin with ^ are not part
# of what the kernel says:
#   ^C          Ctrl-C on the serial port, for the form in the line before
#               it, which never ends by itself.
#   ^A text     the text is typed on the serial port like the lines after a
#               prompt, and Enter after it: the answer to a form that reads
#               a line, a question for one (Y-OR-N-P). It stands before the
#               line that the kernel wrote the question on, which ends with
#               the echo of the answer. ^A alone is Enter and nothing else.
#   ^M command  a command for the QEMU monitor, sent while the kernel
#               evaluates the form in the line before it: "sendkey ctrl-c",
#               "mouse_move 30 20".
#   ^P seconds  the machine stands still for that many seconds while the
#               kernel evaluates the form in the line before it: QEMU's
#               monitor is told "stop", and "cont" after them. The seconds
#               count for the time that the boot has.
#   ^K          the line after it is typed on the keyboard, by sendkey, and
#               not on the serial port. Such a line is short: a key is four
#               events, with Shift eight, and the 64 that the keyboard's
#               queue holds are all that is sure to arrive on a slow machine.
#   ^T text     the text is typed on the keyboard as well, and Enter after
#               it, while the kernel evaluates the form in the line before
#               it: for a window, which echoes what is typed on the screen
#               and not on the serial port, so nothing waits for an echo.
#               As short as a line after ^K.
#   ^R          the machine starts again here, by the form in the line before
#               it: what follows is typed at the kernel that comes up then,
#               once it reads.
#   ^W pattern  wait until the kernel has printed a line that the pattern
#               fits, grep's kind of pattern, before what follows: a ^M that
#               is for a kernel which says nothing more by itself.
#   ^H words    what the machine is to have played by the end, a line for
#               every stretch of sound in the order they were played, as
#               tools/heard.py says it: "500 ms, 220 turns, 8192 left, 8192
#               right". Nothing is typed for it. One line that begins with
#               "about" is for a machine whose card plays by the clock, and
#               says what the one sound of the session is like.
# So the session is typed in parts, and a part waits for a line of the
# kernel's: a Ctrl-C or a command, and what follows them, until the kernel
# has echoed the line before, which it is evaluating by then; a line for
# the keyboard until the kernel has printed the line before the ^K, since
# what is typed on the keyboard is read ahead of what the serial port still
# holds; and what follows such a line until that line has been echoed. A
# line that is waited for must not come earlier in the session as well.
# What follows a ^R waits until the kernel has said as often that it reads
# as the machine has been started by then.
#   $typing.N          what part N types on the serial port
#   $typing.N.monitor  the commands it sends to the monitor first
#   $typing.N.pause    or how many seconds it has the machine stand still
#   $typing.N.after    the line that the kernel has to have printed
#   $typing.N.boots    or how many times it has to have said that it reads
#   $typing.N.grep     or a pattern that a line of what it printed has to fit
LC_ALL=C awk -v out="$typing" -v goes="$goes" '
    function keyname(c,    i) {
        if (c ~ /^[a-z0-9]$/) return c
        if (c ~ /^[A-Z]$/) return "shift-" tolower(c)
        if (c == " ") return "spc"
        if ((i = index(")!@#$%^&*(", c))) return "shift-" (i - 1)
        if ((i = index(plain, c))) return names[i]
        if ((i = index(shifted, c))) return "shift-" names[i]
        printf "tools/boottest.sh: no key types \"%s\"\n", c > "/dev/stderr"
        exit 2
    }
    function begin_part(after) { part++; print after > (out "." part ".after"); commands = 0 }
    BEGIN       { part = 0; printf "" > (out "." part)
                  plain = "-=[];\047`\\,./"; shifted = "_+{}:\"~|<>?"
                  split("minus equal bracket_left bracket_right semicolon apostrophe grave_accent backslash comma dot slash",
                        names, " ") }
    /^\^C$/     { begin_part(last); printf "\003" > (out "." part); next }
    /^\^A( |$)/ { if (commands) begin_part(last)
                  print substr($0, 4) > (out "." part); next }
    /^\^M /     { if (!commands) begin_part(last)
                  print substr($0, 4) > (out "." part ".monitor"); commands = 1; next }
    /^\^P [0-9]+$/ { begin_part(last); print substr($0, 4) > (out "." part ".pause"); commands = 1; next }
    /^\^T /     { if (!commands) begin_part(last)
                  for (i = 4; i <= length($0); i++)
                      print "sendkey " keyname(substr($0, i, 1)) > (out "." part ".monitor")
                  print "sendkey ret" > (out "." part ".monitor"); commands = 1; next }
    /^\^K$/     { begin_part(before); keyboard = 1; next }
    /^\^R$/     { part++; boots++; print boots + 1 > (out "." part ".boots"); commands = 0; next }
    /^\^W /     { part++; print substr($0, 4) > (out "." part ".grep"); commands = 0; next }
    /^\^H /     { next }
    /^  / && !form { before = $0; next }
    /^[> ] /    { if (keyboard) {
                      for (i = 3; i <= length($0); i++)
                          print "sendkey " keyname(substr($0, i, 1)) > (out "." part ".monitor")
                      print "sendkey ret" > (out "." part ".monitor")
                      keyboard = 0; begin_part($0)
                  } else {
                      if (commands) begin_part(last)
                      print substr($0, 3) > (out "." part)
                  }
                  last = $0; before = $0; form = 1; next }
                { before = $0; form = 0 }
    END         { if (goes) exit 0 # the machine turns itself off, and nothing ends the reading
                  if (commands) {
                      print "tools/boottest.sh: a session cannot end with a ^M, a ^P or a ^T line: Ctrl-D would not wait for it" > "/dev/stderr"
                      exit 2
                  }
                  printf "\004" > (out "." part) }' "${session:-/dev/null}"

# The serial port is QEMU's standard input and output. What the kernel
# prints goes to the log. What it reads comes from a FIFO, which this
# script keeps open at both ends so that QEMU never sees it end, and
# writes to once the kernel is listening: typed any earlier, the firmware
# would take it for keys pressed at its own console.
mkfifo "$keys"
exec 3<> "$keys"
# shellcheck disable=SC2086 # the drives are several words, and so is what keeps the packets
DISK="$boot" WORK="$work" SERIAL=stdio tools/run.sh "$arch" -display none -monitor "unix:$sock,server=on,wait=off" $drives $dump "$@" \
    -drive "if=none,id=scratch,format=raw,file=$scratch" -device virtio-blk-pci,drive=scratch \
    < "$keys" > "$log" 2> "build/qemu-$name.log" 3>&- &
pid=$!

# The QEMU monitor is a socket, and one connection to it stays open for the
# whole boot, fed from a second FIFO: keys for the keyboard, moves of the
# mouse, and at the end the order for a screenshot. What the monitor answers
# is kept, for the one time that something is asked of it: where the
# processor of a machine is that did not get to its end.
mkfifo "$orders"
exec 4<> "$orders"
n=0
while [ ! -S "$sock" ] && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
done
nc -U "$sock" < "$orders" > "$answers" 2>&1 3>&- 4>&- &

part=0 # the next one to type

type_part() {
    if [ -f "$typing.$part.pause" ]; then
        echo stop >&4
        sleep "$(cat "$typing.$part.pause")"
        echo cont >&4
        i=$((i + 4 * $(cat "$typing.$part.pause")))
    fi
    [ ! -f "$typing.$part.monitor" ] || cat "$typing.$part.monitor" >&4
    [ ! -f "$typing.$part" ] || cat "$typing.$part" >&3
    # A time at each entry, to see where a long boot spends its seconds: the
    # seconds since the kernel began to read, and the start of what this part
    # types (a control character of a step, such as Ctrl-C, left out).
    mark=
    [ ! -f "$typing.$part" ] || mark=$(LC_ALL=C tr -d '\001\003\004\r\n' < "$typing.$part" | cut -c1-72)
    [ -n "$mark" ] || { [ ! -f "$typing.$part.after" ] || mark="(after: $(head -n1 "$typing.$part.after" | cut -c1-60))"; }
    printf '%6ss\tpart %s\t%s\n' "$((i / 4))" "$part" "$mark" >> "$times"
    part=$((part + 1))
}

# Has the kernel printed the line that the next part waits for? All of it,
# with its end: a line typed on the keyboard is echoed key by key, and it
# is not over before Enter is. So the log gets a byte at its end that no
# line has, which only a line that has not ended runs into. grep reads the
# whole log and counts into /dev/null (issue #314): with -q it would leave at
# the first line that fits, and where SIGPIPE is ignored, as a step of
# GitHub's runner has it, tr and printf would say that their writes failed.
echoed() {
    if [ -f "$typing.$part.boots" ]; then
        [ "$(grep -c '^clara: reading' "$log")" -ge "$(cat "$typing.$part.boots")" ]
    elif [ -f "$typing.$part.grep" ]; then
        grep -q -- "$(cat "$typing.$part.grep")" "$log"
    else
        [ -f "$typing.$part.after" ] &&
            { LC_ALL=C tr -d '\r' < "$log"; printf '\001'; } |
                LC_ALL=C grep -cxF -- "$(cat "$typing.$part.after")" > /dev/null
    fi
}

# The kernel echoes what is typed after its prompt, so what it printed
# between its invitation and its last line has to be the transcript, and
# after it the prompt at which Ctrl-D arrived, when that is how the session
# ended. A Ctrl-C that stops a form is not echoed, and the other lines that
# begin with ^ are for this script. Where the machine was started again,
# what the firmware and the kernel said until the kernel read once more is
# no part of the session.
#
# An address is left out of the comparison. An object that has no text to
# read back is written with the address at which it lies, between braces
# and last before the >, #<ACCOUNT {40000012A458}> (PRINT-UNREADABLE-OBJECT
# with :IDENTITY, lisp/clos.lisp), and that number is another on every
# machine and at every boot. So whatever digits stand there, in the session
# and in what the kernel said, are {...} to the comparison: a session
# writes #<ACCOUNT {...}>, or an address as a screen showed one, and is
# held to everything but the number. What the kernel said is in $heard as
# it said it. Each reader of the log reads it to the end, as in echoed.
addresses='s/{[0-9A-F][0-9A-F]*}>/{...}>/g'
check_session() {
    [ -n "$session" ] || return 0
    last=$(LC_ALL=C tr -d '\r' < "$log" | LC_ALL=C grep -n -- "$marker" | LC_ALL=C sed -n '1s/:.*//p')
    LC_ALL=C tr -d '\r' < "$log" | LC_ALL=C awk -v last="$last" '
        NR >= last+0      { next }
        /^clara: reading/ { reading = 1; next }
        !reading          { next }
                          { print }
        /^clara: starting the machine again/ { reading = 0 }' > "$heard"
    { grep -v '^^' "$session"; [ -n "$goes" ] || echo '> '; } | LC_ALL=C sed "$addresses" > "$asked"
    LC_ALL=C sed "$addresses" "$heard" | diff -u "$asked" -
}

# Give the last line time to reach the screen, then ask the QEMU monitor for
# a screenshot and to quit, and wait up to five seconds for it to do so.
screenshot_and_quit() {
    sleep 0.5
    printf 'screendump %s -f png\nquit\n' "$PWD/$shot" >&4
    n=0
    while kill -0 "$pid" 2>/dev/null && [ "$n" -lt 50 ]; do
        sleep 0.1
        n=$((n + 1))
    done
}

# QEMU is stopped: SIGTERM, and SIGKILL when it is still there five seconds
# later. QEMU handles SIGTERM in its main loop, and a main loop that waits
# for a processor's thread does not come back to it (issue #522): a wait
# without that limit would wait for ever.
stop_qemu() {
    kill "$pid" 2>/dev/null || true
    n=0
    while kill -0 "$pid" 2>/dev/null && [ "$n" -lt 50 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
        echo "boottest $name: QEMU did not stop within five seconds of SIGTERM, so it was sent SIGKILL"
        kill -KILL "$pid" 2>/dev/null || true
    fi
    wait "$pid" 2>/dev/null || true
}

# A machine that has said it is turning itself off has to be gone a moment
# later, without anybody having stopped it.
gone_by_itself() {
    n=0
    while kill -0 "$pid" 2>/dev/null && [ "$n" -lt 100 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    ! kill -0 "$pid" 2>/dev/null
}

# The volume that the kernel booted from, and wrote to, as the host's own
# program for mending FAT volumes sees it: fsck_msdos on macOS, fsck.fat
# of the dosfstools elsewhere. It is asked to change nothing, and has to
# find nothing that it would change. The same for the volume of the user's
# own disk, when the machine had one.
check_volume() {
    if [ -x /sbin/fsck_msdos ]; then
        fsck=/sbin/fsck_msdos
    else
        fsck=$(PATH="$PATH:/usr/sbin:/sbin" command -v fsck.fat || true)
    fi
    [ -n "$fsck" ] || { volume="its volume was not looked at: the host has no fsck for FAT"; return 0; }
    for checked in "$boot" ${work:+"$work"} $sticks; do
        python3 -I tools/mkdisk.py --volume "$checked" "build/volume-$name.img"
        "$fsck" -n "build/volume-$name.img" > "build/fsck-$name.log" 2>&1 || return 1
        # macOS's checker ends well when all that it would change is the count
        # of free clusters that a volume of the kind 32 keeps, where the one of
        # the dosfstools does not: it asks whether to fix what it found all the
        # same, and answers for itself that it is not to.
        ! grep -q 'Fix?' "build/fsck-$name.log" || return 1
        rm -f "build/volume-$name.img"
    done
    volume="its volume is in order"
    [ -z "$work$sticks" ] || volume="its volumes are in order"
}

# What the machine played, when the session says what that was to be: the
# file that QEMU wrote of it, as tools/heard.py describes it, against the
# lines of the session that begin with ^H.
check_sound() {
    [ -n "$session" ] && grep -q '^^H ' "$session" || return 0
    sed -n 's/^^H //p' "$session" > "build/hear-$name.txt"
    if grep -q '^about ' "build/hear-$name.txt"; then
        python3 -I tools/heard.py --about "$(sed -n 's/^about //p' "build/hear-$name.txt" | head -1)" "$wav" \
            > "build/heard-$name.txt" 2>&1 || true
    else
        python3 -I tools/heard.py "$wav" > "build/heard-$name.txt" 2>&1 || true
    fi
    diff -u "build/hear-$name.txt" "build/heard-$name.txt"
}

# Where the packets of a machine that fetches are, said when its boot fails.
wire() {
    [ ! -s "$packets" ] || echo "boottest $name: what went over its wire is in $packets (tcpdump -nn -ttt -r $packets)"
}

# The lines that the boot report has to have, when some were asked for.
expected() {
    [ -n "${EXPECT:-}" ] || return 0
    # From the environment, and not with -v, which would take the backslashes of a pattern for its own.
    EXPECT="$EXPECT" awk 'BEGIN { n = split(ENVIRON["EXPECT"], pattern, ";;"); for (i = 1; i <= n; i++) print pattern[i] }' |
        while IFS= read -r pattern; do
            if ! grep -q "$pattern" "$log"; then
                echo "boottest $name: FAILED, the boot report has no line '$pattern'"
                exit 1
            fi
        done
}

# The lines that the boot report must not have, when some were named.
refused() {
    [ -n "${REFUSE:-}" ] || return 0
    REFUSE="$REFUSE" awk 'BEGIN { n = split(ENVIRON["REFUSE"], pattern, ";;"); for (i = 1; i <= n; i++) print pattern[i] }' |
        while IFS= read -r pattern; do
            if grep -q "$pattern" "$log"; then
                echo "boottest $name: FAILED, the boot report has a line '$pattern'"
                exit 1
            fi
        done
}

i=0
while [ "$i" -lt $((timeout * 4)) ]; do
    if grep -q "$marker" "$log"; then
        if [ -n "$goes" ]; then
            if ! gone_by_itself; then
                stop_qemu
                echo "boottest $name: FAILED, the machine said that it was turning itself off, and was still there ten seconds later"
                exit 1
            fi
        else
            screenshot_and_quit
        fi
        stop_qemu
        if [ "$part" -gt 0 ] && ! check_session; then
            echo "boottest $name: FAILED, the kernel did not answer $session as written (above: -expected, +heard)"
            wire
            exit 1
        fi
        expected || exit 1
        refused || exit 1
        if ! check_sound; then
            echo "boottest $name: FAILED, the machine did not play what $session says (above: -to be heard, +heard, by tools/heard.py $wav)"
            exit 1
        fi
        if ! check_volume; then
            echo "boottest $name: FAILED, the volume on $checked that the kernel wrote to is not in order, by $fsck:"
            cat "build/fsck-$name.log"
            exit 1
        fi
        [ -s "$shot" ] && screen="screen saved to $shot" || screen="no screenshot"
        echo "boottest $name: ok after $((i / 4))s, $volume, $screen"
        exit 0
    fi
    if [ "$part" -eq 0 ]; then
        ! grep -q '^clara: reading' "$log" || type_part
    elif echoed; then
        type_part
    fi
    # A kernel that has stopped with a report is not going to say more,
    # unless the session is one that starts the machine again after it.
    if [ "$(grep -c '^panic: \|^exception: ' "$log")" -gt "${PANICS:-0}" ]; then
        break
    fi
    # A machine that is gone says nothing more. One that turns itself off
    # says its last line on the way out, and may have said it since this
    # turn looked at the log: that is looked at once more before the boot
    # is given up, and the next turn finds the line.
    if ! kill -0 "$pid" 2>/dev/null; then
        [ -n "$goes" ] && grep -q "$marker" "$log" && continue
        break
    fi
    sleep 0.25
    i=$((i + 1))
done
# The machine did not get there. What its screen shows goes with the logs,
# when the machine is still there to be asked, and where its processor is,
# asked for twice, a second apart: the serial port has no more to say of a
# machine that stands still. The screen tells a firmware that did not start
# the system from a system that reported a fault, and both from a machine
# that was told to start again and did not. The processor's place tells one
# that waits from one that goes round, and the kernel, which says in its
# report where its image lies, from the firmware.
if kill -0 "$pid" 2>/dev/null; then
    printf 'info registers\n' >&4
    sleep 1
    printf 'info registers\n' >&4
    screenshot_and_quit || true
fi
stop_qemu
[ -s "$shot" ] && echo "boottest $name: the screen as it was is in $shot"
at=$(LC_ALL=C grep -a -o 'RIP=[0-9a-f]*\| PC=[0-9a-f]*' "$answers" 2> /dev/null | tr -d ' ' | tr '\n' ' ')
[ -z "$at" ] || echo "boottest $name: its processor was at $at(every register is in $answers)"
wire
echo "boottest $name: FAILED, no '$marker' after $((i / 4))s of ${timeout}s"
echo "--- qemu ---"; cat "build/qemu-$name.log"
echo "--- serial ---"; tail -40 "$log"
exit 1
