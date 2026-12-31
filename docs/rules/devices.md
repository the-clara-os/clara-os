# Rules: Devices

This part of ClaraOS is PCI, virtio devices, USB controllers, hubs and devices, keyboards and pointers, and
sound cards.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Devices" of `DESIGN.md` has the decisions.

## Drivers, PCI and virtio

- **A driver is a file in lisp/, like the console.** It finds its device among `(clara.pci:devices)` and maps
  registers with `clara.pci:map-registers`. It asks for its interrupt with `clara.pci:message-interrupt`. That
  is a message of the table of the device, or the one message of a device without a table. The driver shares
  memory from `clara.unsafe:allocate-memory` with the device. It has a thread that waits for the event of the
  interrupt.
- **A virtio device goes through lisp/virtio.lisp.**
- **Give a new driver its device in lisp/host/tests.lisp.** It makes its own PCI bus and virtio device
  (`attach-bus`, `add-input`). As on the machine, the registers are not readable until the driver
  maps them. The host machine refuses what the kernel refuses: an address that is not a multiple of the
  access, and a value that does not fit.

## Sound, lisp/sound.lisp

- **Only the thread of the card speaks to the device.** Sound is the package CLARA.SOUND, and DESIGN.md has
  the decisions. A program asks for a voice. `begin` adds the voice to the list of the card, with the lock of
  the card held. All else belongs to the thread of the card (`serve`, `turn`). After START opens the device,
  only that thread speaks to it: a request and its answer, a period handed over, a period taken back.
- **Time is frames, never the clock.** A voice is at a frame, and `mix-period` calculates the next 480. So a
  machine plays the same numbers, however late the thread comes to it. The boots depend on this, so nothing
  in sound may depend on when something happens: no fade by the clock, no voice that begins "now".
- **The per-frame loops call only what has an instruction of its own.** These are `render`, `render-noise`
  and `sound-file`, as in the loops of the fonts.
- **A card with nothing to play costs nothing.** Its thread waits without a time limit, because each boot
  pays for a thread that wakes by itself.

## Changes to the sound of a frame

- **When you change what a frame comes to, change the rule of the tests in the same commit.** That is a
  shape, the way up and down, the volume, or how the pace of a file is brought to that of the card. The rule
  of the tests is `up-at`, `wave-at`, `voice-at` and `burst` in lisp/host/tests.lisp. It calculates each
  frame by itself, in fractions. It is what DESIGN.md says, written a second time.
- **Change the `^H` lines of tools/session.txt and tools/resumed.txt too.** Also change the same lines in the
  host tests. There, `said-of` says of numbers what tools/heard.py says of a file. The three must give one
  answer.
- **Take the new `^H` lines from a boot, then check them.** Run `python3 -I tools/heard.py
  build/sound-aarch64.wav`. Before you write the lines, make sure that they are what the forms should give.
  A stretch turns one time for each cycle of its wave. So a tone turns its pitch times its length.

## The sound card of the host tests

- **The card of the tests (`add-sound`, `new-sound`) keeps what it gets to play (`played`).** `sounded`
  waits for the machine to be quiet first. The card fails the run when the driver asks out of the order of
  the specification. It also fails when the driver tells the stream what it never offered, or hands it more
  periods than it said.
- **`:paced` puts a sound at a known frame.** The card plays a period when a test says so (`sound-on`,
  `play-out`). When the card has four periods, the driver has mixed four, no more and no fewer.
- **`:refuse`, `:silent`, `:mute`, `:stuck`, `:verdict` and `:streams` make the card wrong.** Or they make
  it another card.
- **Play inside `together` when a test wants the numbers.** Calls that are apart begin when the thread of
  the card gets to each.
- **`stop-sound` ends the thread of the card before the next machine is made.** `stop-network` does the
  same. A test that makes a machine by hand after a sound must first wait for the card to stop
  (`vdev-stage`). Otherwise that thread asks a machine that is gone, and says so in the middle of the output.
- **`clara.sound::*linger*` is 20 in the tests.** Set `*patience*` and do not bind it, where the thread of
  the card must see it.

## Sound at a real kernel

- **tools/boottest.sh records each card.** It gives each machine a card, and QEMU writes its sound into
  build/sound-<name>.wav (`SOUND=capture`). `make test` exports `SOUND=capture`, so a `SOUND=` of the
  environment stays out. `SOUND= tools/boottest.sh` is a machine with no card.
- **The .wav file has only the frames that the machine sent.** It has nothing for a time with no sound.
  It has no gap where the machine was late.
- **A session says what to hear in lines that begin with `^H`.** It has one line for each stretch of sound,
  as tools/heard.py says it. Each stretch that played must be among them.
- **Wait for the end of each sound before the next (`clara.sound:wait`).** Two sounds that overlap begin at
  a moment that no session knows. Also wait before the session ends, or the machine is gone before the last
  period. Do not stop a sound that plays, because its length would then be that of the moment.
- **The manual types its sound examples too.** Only their answers are checked.
- **A self-test that exercises a hook makes no sound once a boot hands the hook a real driver.** The
  embedded self-tests run twice: at boot, before `lisp/sound.lisp` hands over `%bell`, and again from the
  prompt through `(cl::%self-test)`, which tools/resumed.txt does on a resumed image where `%bell` is
  already the real beep. A self-test that calls `yes-or-no-p` must bind the hook off
  (`(let ((cl::%bell nil)) ...)`), or the resumed boot's sound test hears an extra tone (issue #392).

## Nobody hears the tests

- **No test plays through the speakers of the computer.** A check by hand that does is this:
  `SOUND="-audiodev coreaudio,id=sound -device virtio-sound-pci,audiodev=sound,streams=1" tools/boottest.sh aarch64`.
- **Set the volume to 0 in a check by hand.** Set `clara.sound:*volume*` to 0 in the first form of the
  session. The computer is Julio's, and it can be the middle of his night.
- **A check by hand tells whether a second of sound takes a second.** It also tells whether the card runs
  dry while the machine is busy. It tells nothing about how it sounds, which is Julio's to say.

## The virtio sound card of QEMU, as trials found it

- **The QEMU card is there from QEMU 8.2 (CI has 10.2).** With `streams=1`, it has the one stream that
  plays. QEMU does not complain about a microphone that the host cannot give.
- **A period comes back before it is heard.** It comes back when QEMU took it. The count of bytes still to
  play that comes with it is 0 on QEMU 8.2.
- **tools/heard.py uses the length of the file.** QEMU fills in the lengths in the head of the file only when
  QEMU ends by itself.

## USB, lisp/usb.lisp

- **Speak to a controller only from its thread, or from START before that thread exists.** DESIGN.md has
  the decisions. This holds for `control`, `listen-at`, `carry`, a command and a look at a port.
- **A taker of devices handles a report in a thread of its own.** The controller thread calls the taker
  (`take-devices`, under a name), and the taker can ask a device things. The controller thread hands over the
  report and has other devices to hear.
- **From another thread, speak to a device through `in-turn`.** This holds at any time after the start. The
  START of lisp/disk.lisp is such a thread, because the controller threads run by then. A disk that it
  opened by itself lost the answers of the controller to the other thread, one run in two.
- **Only `ring-put` writes a ring.** It writes the lap bit last.
- **What a command gets goes through `fill-input` and `fill-endpoint`.** They write each word of the
  contexts that the flags name. One page serves all commands. The controller reads no context that the flags
  do not name.
- **Do not name a function LISTEN, or a part of a card STREAM.** Both names are Common Lisp's, and SBCL
  refuses the file.

## Ports, hubs and waits

- **A place is a port of a controller or of a hub.** For a controller port, the hub is NIL. `look`,
  `arrive`, `place-look`, `place-raise` and `place-off` take a place. So add each new thing for a port for
  both kinds of place, and for the three kinds of controller.
- **Only `look-around` asks the endpoint of a hub again.** It does so after it looked at the ports that the
  hub named. A hub asked at once answers at once with the same news, and the thread never gets to the ports.
- **Switch off the port of what did not start.** Use `place-off`. Otherwise the device answers in the place
  of the next device.
- **A wait is a variable, not a number.** The waits that the specifications ask for are `*power*`, `*rest*`
  and `*watch*`. In the files of the older kinds they are `*hold*`, `*rest*` and `*power*`. The tests set
  them to a thousandth of a second. So make a new wait one of these variables.
- **A write that clears a change bit also clears a second change of the same kind.** A change bit holds one
  change. A second change before the read hides the state between the two. A second change after the read
  goes with the write that takes back the first. The comments in `place-look` and in each `port-look` say
  so for each controller (issue #717). Keep them true when you change one.
- **The lost change does no harm, because `look` reads the present bit and `arrive` runs after the write.**
  A test makes the second change with `(xhc-after-read xhc)`, which fires between the read and the write
  (issue #735). A connect change at a port with the keyboard, and a mouse put there right after the read, so
  the write takes back the mouse's change too. `look` departs the keyboard and `arrive` finds the mouse all
  the same, because it talks to the port as it is after the write.

## EHCI and UHCI, lisp/ehci.lisp and lisp/uhci.lisp

- **The two older kinds are only the controller.** They have the same functions under the same names:
  `open-controller`, `ports`, `frame`, `port-look`, `port-reset`, `port-off`, `open-pipe`, `close-pipe`,
  `submit`, `outcome`, `cancel`, `reset-toggle`. lisp/usb.lisp calls them through the macro `older`. A
  function that one file gets, the other file gets too.
- **Their interrupts stay off.** This system takes message interrupts, and these controllers have a line. So
  `serve` looks at such a controller by itself (`poll`, `*watch*`), and each boot with one pays for it. First,
  `older-run` waits for packets by the frame count of the controller.
- **Each wait for an older controller must end when the controller does nothing at all.** End it by a
  count of looks or by `settle`. A loop that waited only for the frames never ended at a controller that
  counts none.
- **Each address for them has 32 bits.** See `low-memory`, and the check in `submit`.

## The USB controllers of the host tests

- **The test controllers are the other side of the rings, the queues and the packets.** These are
  `add-xhci`, `add-ehci`, `add-uhci`, `new-usb` and `new-usbs` in lisp/host/tests.lisp.
- **When the xHCI test controller fails the run.** It fails when the driver gives a command to a controller
  that it did not start. It fails when the driver names memory that is not its own, or tells of a device or
  endpoint that cannot be. It fails at a route that leads through no hub that the controller knows. It fails
  at a slower device without the hub that turns its packets round. It fails when a port is switched off by a
  write of its register as it was read. It fails when the page of a gone device stays in the table.
- **The xHCI test controller tells of a port change only when it is news.** A real one does the same. It
  tells one time of a change that the driver left standing. Then it never tells of the next device that is
  plugged in.
- **A test acts between the read of a port and the write after it with `xhc-after-read`.** Set
  `(xhc-after-read xhc)` to `(port . function)`. `xhc-read` of that port register reads the status, calls the
  function one time, clears the slot and gives the status that it read (issue #715). No other test sets it.
- **It reads a ring only at the doorbell, as a real one does.** A version that read at each report of a test
  read an entry that the driver was writing, one run in three.
- **The older test controllers begin a frame only at a read of the frame count register.** The EHCI one also
  begins a frame at a read of its status. The reason is the same as for the doorbell. They fail the run for
  memory that is not the driver's, or a list that leads to a wrong place. They also fail at a packet at the
  pace of another kind of device, or an interrupt switched on. They fail at a controller that the firmware
  still has.

## The USB devices of the host tests

- **`usb-keyboard`, `usb-mouse`, `usb-tablet`, `usb-hub`, `usb-stick` and `make-udev` answer requests with
  what they were made with.** A device fails the run when two devices answer at one address. It also fails
  when a packet has the mark of the packet before it.
- **The keywords of a wrong device or controller.** `:refuses` and `:mute` on a device. `:stuck`, `:silent`,
  `:mute`, `:wide`, `:scratch`, `:deaf` and `:firmware` on a controller. `:read-only`, `:bad`, `:plain`,
  `:garbled`, `:lost` and `:quiet` on a stick. Each makes the thing wrong, or another kind.
- **`usb-report`, `usb-plug` and `hub-plug`.** `usb-report` is a key typed or a move. `usb-plug` puts a
  device into a port of a controller, or with NIL pulls it out. `hub-plug` does the same at a port of a hub.
- **Release each key that a test types on the next line.** Otherwise it repeats into each later check.
- **Hold a test of a start to the whole history.** `xhc-history`, `ehc-history` and `uhc-history` are what
  the driver had a controller do, in order.
- **Read what the threads say with `said-until` in a `check-said`.** It waits for a test, then for the
  expected text (issue #336).
- **Set a variable for a controller thread, do not bind it.** An example is `*patience*`.
- **A name can be in the tests already.** `utf-16` was, and a second definition failed fifteen checks two
  thousand lines further down. `bytes-of` was too, and it ended the run in the certificates.
- **Time a new test machine before you add it.** The new USB checks cost two seconds. The host tests
  took two minutes then (issue #122).

## Keyboards and pointers, lisp/input.lisp

- **The fields of the reports come from the description of the device (`read-fields`).** `usb-report` reads a
  report by those fields. Nothing there knows the report that most keyboards have.
- **Add a line to `fields-of` for a new kind of description.** `fields-of` in the tests says what a
  description comes to. A new kind of item, or a device that describes itself in another way, gets a line.
- **Add a key to `*usage-keys*` and to `key-character`.** A key is a number of the page of keys.
  `*usage-keys*` turns it into the key that the rest of the file knows. So a key added to `key-character`
  goes into that table too.
- **After a change to input, try by hand what the QEMU monitor cannot do.** Try the place of a tablet by the
  other socket of QEMU: `-qmp unix:...`, the command `input-send-event` with events of the type `abs`.
- **Also try a keyboard plugged in while the machine runs.** Use `^M device_add usb-kbd,bus=usb-bus.0,id=more`
  and `^M device_del more`. QEMU puts the fourth device of one controller behind a hub of its own, and the
  driver looks behind it.
- **tools/usb.txt has a disk that is plugged in and pulled out.**

## The Intel sound card, lisp/hda.lisp

- **Access a register by its own size.** DESIGN.md has the decisions. Read and write a controller register
  as one, two or four bytes, as it is. QEMU knows a register by its start, and gives nothing for its middle.
- **The switch word of a stream is written with its event bits.** Its top byte holds what happened. You
  clear a bit there when you write it. So a write there has the switches and those bits, on purpose.
- **Ask the codec through `ask`.** It clears the flag of the answer each time.
- **Timing changes change the sound of a busy machine.** These are `advance`, `next-period`, `hand-over`,
  `+margin+` and `+ahead+`. They set when a period is written, or which period is made silent. The test of
  the late driver says what changes. It counts its gaps in periods.

## The Intel sound card of the host tests

- **`add-intel` and `new-intel` make a controller and codecs.** The codecs are `plain-codec`, `long-codec` and
  `modem-codec`. Each codec is a list of parts, as the parts say what they are.
- **It plays a period only when a test says so.** That is `intel-on`. `intel-sounded` plays until the
  machine has no more, and gives the driver time after each period. `intel-at-once` plays several before the
  driver can do anything.
- **What it played is numbers, held to the rule of the virtio card.** That is `burst` and `same-sound`,
  after two periods of nothing.
- **When the Intel test card fails the run.** It fails when a stream starts before each part on the way got
  what it needs. It fails at a register access of more or fewer bytes than the register has. It fails when
  a codec is spoken to through a controller that the driver did not reset. It begins as a firmware leaves
  one.
- **It is the real card where QEMU is kinder.** A stream that was not reset goes on where it stopped. The
  card says that a period is done only after the flag of the last one was cleared.

## Keys, lisp/input.lisp

- **A keyboard hands on the code of a character.** A key that types no character gets a code from
  `char-code-limit` on (`clara.input:+up+` and its like, `+f1+` and the eleven after it). With Alt held, add
  `clara.input:+alt+`.
- **A key that types no character carries `+shift+` while Shift is held (issue #157).** `+shift+` is
  `#x800000`, above `+alt+` and `+control+`. A window that treats a movement key as itself takes the
  Shift off with `logandc2`, as it does for Ctrl on an arrow with `plain-arrow`. A key that types a
  character does not carry it. Shift there gives the upper character instead.
- **Pass over unknown codes, and look before `code-char`.** A taker of codes passes over the ones it does
  not know. It never gives one to `code-char` without a look. `clara.console:read-edited-line` does that for
  each prompt.
- **Ctrl with an arrow has a code of its own: the arrow plus `clara.input:+control+`.** Ctrl with another key
  that types no character is that key. A window that gives Ctrl with an arrow no meaning of its own calls
  `clara.input:plain-arrow` on the code of a key event. A new reader of the arrows says what it does with the
  Ctrl codes (issue #705).
- **Ctrl with the "-" or "=" key is that key's code with `+control+` added (issue #176, the window font
  keys).** `key-character` treats keys 12 and 13 as it treats an arrow with Ctrl. Ctrl-- is 45 with
  `+control+`, and Ctrl-+ (Ctrl with Shift and the "=" key) is 43 with it.
- **The window manager keeps Alt and Tab for itself, in `key-typed`.**
- **One telling is one row or one line (issue #161).** While a window's button is held and the pointer
  lies outside it, a window-manager thread tells the window again, with no bigger step. The terminal's
  `dragged` and Emma's `drag` each move one row or one line per telling. A shorter sleep makes the follow
  faster the further out, not a longer step.
- **A session sends such keys through the QEMU monitor.** Examples: `^M sendkey up`, `^M sendkey alt-tab`,
  `^M sendkey ctrl-s`.
