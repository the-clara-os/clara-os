# Rules: Devices

This file has the rules for work on this part of ClaraOS: PCI, virtio devices, USB controllers, hubs and devices, keyboards and pointers, sound cards.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Devices" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- A driver is a file in lisp/ like the console: it finds its device among
  `(clara.pci:devices)`, maps registers with `clara.pci:map-registers`,
  asks for its interrupt with `clara.pci:message-interrupt` (a message of
  the device's table, or the one message of a device that has no table),
  shares
  memory from `clara.unsafe:allocate-memory` with the device, and has a
  thread that waits for the interrupt's event. A virtio device goes
  through lisp/virtio.lisp. lisp/host/tests.lisp has a PCI bus and a
  virtio device of its own making (`attach-bus`, `add-input`): a new
  driver gets its device there, and its registers are not readable until
  the driver has mapped them, as on the machine. The host machine refuses
  what the kernel refuses, an address that is not a multiple of the
  access and a value that does not fit.
- Sound (lisp/sound.lisp, the package CLARA.SOUND; DESIGN.md has what was
  decided). What a program asks for is a voice, which `begin` adds to the
  card's list with the card's lock held. Everything else is the card's
  thread's (`serve`, `turn`), the only one that speaks to the device once
  START has opened it: a request and its answer, a period handed over, a
  period taken back. Time is frames and never the clock: a voice is at a
  frame, and `mix-period` works out the next 480, so a machine plays the
  same numbers however late the thread comes to it. The boots lean on
  that, so nothing there may go by when something happens: no fading by
  the clock, no voice that begins "now". The loops that go round once a
  frame (`render`, `render-noise`, `sound-file`) call nothing but what has
  an instruction of its own, like the fonts'. And a card with nothing to
  play costs nothing: its thread waits without a time, since every boot
  pays for a thread that wakes by itself.
- A change to what a frame comes to, a shape, the way up and down, how
  loud, how a file's pace is brought to the card's, is a change to the
  rule of the tests in the same commit (`up-at`, `wave-at`, `voice-at`,
  `burst` in lisp/host/tests.lisp): the rule works every frame out by
  itself, in fractions, and is what DESIGN.md says, written down a second
  time. It also changes the lines that begin with `^H` in
  tools/session.txt and tools/resumed.txt, and the same lines in the host
  tests, where `said-of` says of numbers what tools/heard.py says of a
  file: the three are held to one answer. Take the new lines from a boot
  (`python3 -I tools/heard.py build/sound-aarch64.wav`), and look whether
  they are what the forms should give before writing them down: a stretch
  turns once for every time its wave goes round, so a tone turns its
  pitch times its length.
- The card of the tests (`add-sound`, `new-sound`) keeps what it is given
  to play (`played`; `sounded` waits for the machine to be quiet first).
  It fails the run when the driver asks out of the order that the
  specification gives, tells the stream what it never offered, or hands
  it more periods than it said it would. `:paced` has it play a period
  when a test says so (`sound-on`, `play-out`), which is how something is
  made to happen at a frame that the test knows: the driver has mixed
  four periods, no more and no fewer, when the card has four. `:refuse`,
  `:silent`, `:mute`, `:stuck`, `:verdict` and `:streams` are the ways for
  a card to be wrong, or another card. Several things whose numbers a
  test wants are played inside `together`: calls that are apart begin
  when the card's thread gets to each. `stop-sound` ends the card's
  thread before the next machine is made, as `stop-network` does, and a
  test that makes a machine by hand after a sound waits for the card to
  be stopped first (`vdev-stage`), or that thread asks a machine that is
  gone, and says so in the middle of the output. `clara.sound::*linger*`
  is 20 there, and `*patience*` is set and not bound where the card's
  thread is to see it.
- At a real kernel tools/boottest.sh gives every machine a card whose
  sound QEMU writes into build/sound-<name>.wav (`SOUND=capture`, which
  `make test` exports, so that a `SOUND=` of the environment stays out of
  it; `SOUND= tools/boottest.sh` is a machine with no card). The file has
  the frames that the machine sent and no others: nothing for the time in
  which nothing is played, and no gap where the machine was late. A
  session says what is to be heard in lines that begin with `^H`, one for
  every stretch of sound as tools/heard.py says it, and every stretch
  that was played has to be among them. So a session waits for the end of
  each sound before the next (`clara.sound:wait`), since two that overlap
  begin at a moment that no session knows; it waits before it ends, or the
  machine is gone before the last period is; and it does not stop a sound
  that is playing, whose length would be the moment's. What the manual
  shows of sound is typed too, and only its answers are held.
- Nobody hears any of this. No test plays through the computer's own
  sound, and a check by hand that does,
  `SOUND="-audiodev coreaudio,id=sound -device virtio-sound-pci,audiodev=sound,streams=1" tools/boottest.sh aarch64`,
  sets `clara.sound:*volume*` to 0 in the first form of its session: the
  computer is Julio's, and it may be the middle of his night. Such a boot
  says whether a second of sound takes a second there and whether the
  card runs dry while the machine is busy, and nothing about how it
  sounds, which is his to say.
- What QEMU's card does, found by trying it: it is there from QEMU 8.2
  on (CI's is 10.2); with `streams=1` it has the one stream that plays,
  and QEMU does not complain of a microphone that the host cannot give;
  a period comes back when QEMU has taken it, which is before it is
  heard; the count of bytes still to play that comes back with it is 0
  on 8.2; and the lengths in the head of the file that QEMU writes are
  only filled in when QEMU ends by itself, so tools/heard.py goes by the
  length of the file.
- USB (lisp/usb.lisp; DESIGN.md has what was decided). Everything that
  speaks to a controller runs in the controller's thread, or in START
  before that thread exists: `control`, `listen-at`, `carry`, a command, a
  look at a port. Whoever takes devices (`take-devices`, under a name)
  is called from there and may ask a device things; what it does with a
  report it does in a thread of its own, since a report is handed over in
  the controller's thread, which has other devices to hear. Whatever
  speaks to a device from another thread, at any time after the start,
  goes through `in-turn`: lisp/disk.lisp's START is such a thread, since
  the controllers' threads run by then, and a disk that it opened itself
  lost the controller's answers to the other thread, one run in two. A
  ring is written with the lap's bit last, by `ring-put`, and nothing else
  writes one. What a command is told goes through `fill-input` and
  `fill-endpoint`, which write every word of the contexts that the flags
  name: the page is one for all commands, and the controller reads no
  context that the flags do not name. A function there cannot be called
  LISTEN, nor a part of a
  card STREAM: both are Common Lisp's, and SBCL refuses the file.
- A place is a port of a controller (the hub is NIL) or of a hub, and
  `look`, `arrive`, `place-look`, `place-raise` and `place-off` take one:
  whatever is added for a port is added for both, and for the three
  kinds of controller. A hub's endpoint is asked again by `look-around`
  and nowhere else, after the ports that it named have been looked at:
  asked at once, a hub answers at once with the same news, and the
  thread never gets to the ports. What did not start has its port
  switched off (`place-off`), or it answers in the place of the next
  device. The waits that the specifications ask for are variables
  (`*power*`, `*rest*`, `*watch*`, and `*hold*`, `*rest*`, `*power*` in
  the files of the older kinds), which the tests set to a thousandth of
  a second: a new wait is one of them, and not a number.
- The two older kinds of controller (lisp/ehci.lisp, lisp/uhci.lisp) are
  the controller and nothing else, with the same functions under the
  same names: `open-controller`, `ports`, `frame`, `port-look`,
  `port-reset`, `port-off`, `open-pipe`, `close-pipe`, `submit`,
  `outcome`, `cancel`, `reset-toggle`. lisp/usb.lisp calls them through
  the macro `older`, and a function that one file gets the other gets.
  Their interrupts stay off: this system takes interrupts that are
  messages, and those controllers have a line. So `serve` looks at such
  a controller by itself (`poll`, `*watch*`), which every boot with one
  pays for, and `older-run` waits for packets by the controller's own
  count of frames first. Whatever waits there for the controller has to
  end when the controller does nothing at all, by a count of looks or by
  `settle`: a loop that waited for the frames alone never ended at a
  controller that counts none. Every address that they are given has 32
  bits (`low-memory`, and the check in `submit`).
- The controllers of the tests (`add-xhci`, `add-ehci`, `add-uhci`,
  `new-usb`, `new-usbs` in lisp/host/tests.lisp) are the other side of
  the rings, the queues and the packets. The one of the newest kind
  fails the run
  when the driver gives a command to a controller that it did not start,
  names memory that is not its own, tells it of a device or an endpoint
  that cannot be, names a device by a way that leads through no hub the
  controller was told of or without the hub that turns a slower device's
  packets round, switches a port off by writing its register back as it
  read it, or leaves the page of a device that is gone in the table. It
  speaks of a port when a change there is news, as a real one does: a
  change that the driver left standing is spoken of once, and the next
  device that is plugged in is never heard of. It
  looks at an endpoint's ring when the doorbell was rung and not before,
  as a real one does: one that looked whenever a test had a report read
  an entry that the driver was in the middle of writing, one run in
  three. The ones of the older kinds begin a frame when the driver reads
  the register that counts frames (the one of the kind EHCI also at a
  read of its status) and at no other time, for the same reason, and
  fail the run for memory that is not the driver's, a list that leads
  nowhere it should, a packet at the pace of another kind of device, an
  interrupt switched on, and a controller that the firmware still has.
  Every device (`usb-keyboard`, `usb-mouse`, `usb-tablet`, `usb-hub`,
  `usb-stick`, `make-udev`) answers requests with what it was made with,
  and fails the run when two of them answer at one address or when a
  packet has the mark of the one before it; `:refuses`, `:mute`, a
  controller's `:stuck`, `:silent`, `:mute`, `:wide`, `:scratch`,
  `:deaf`, `:firmware`, and a stick's `:read-only`, `:bad`, `:plain`,
  `:garbled`, `:lost`, `:quiet` are the ways for each to be wrong, or
  another kind. `usb-report` is something typed or moved, `usb-plug` a
  device put into a port of a controller or, with NIL, pulled out, and
  `hub-plug` the same at a port of a hub. A key that a test types is
  let go of in the next line, or it repeats into every later check.
  `xhc-history`, `ehc-history` and `uhc-history` are what the driver had
  a controller do, in order, and a test of what a start comes to holds
  it to the whole list. What the threads of a machine say is read with
  `said-until` in a `check-said`, which waits for a test and then for
  the text that the check expects (issue #336); a variable
  that a controller's thread is to see, `*patience*` for one, is set and
  not bound. A name of the tests may be taken already: `utf-16` was, and
  a second definition failed fifteen checks two thousand lines further
  down, and `bytes-of` was, which ended the run in the certificates. The
  new checks cost the host tests two seconds, of the two minutes that
  they had then (issue #122): time a new machine of the tests before
  adding it.
- Keyboards and pointers of USB (lisp/input.lisp). What a device's
  reports are made of is read from its description (`read-fields`), and
  a report is gone through by those fields (`usb-report`); nothing there
  knows the report that keyboards mostly have. `fields-of` in the tests
  says what a description comes to, and a new kind of item or a device
  that describes itself in another way gets a line there. A key is a
  number of the page of keys, which `*usage-keys*` turns into the key
  that the rest of the file knows: a key that is added to
  `key-character` is added to that table too. What QEMU's monitor cannot
  do is tried by hand after a change there: a tablet's place, by QEMU's
  other socket (`-qmp unix:...`, the command `input-send-event` with
  events of the type `abs`), and a keyboard that is plugged in while the
  machine runs (`^M device_add usb-kbd,bus=usb-bus.0,id=more`, `^M
  device_del more`; the fourth device at one controller is put behind a
  hub of QEMU's own making, which is looked behind). A disk that is
  plugged in and pulled out is in tools/usb.txt.
- Intel's sound card (lisp/hda.lisp; DESIGN.md has what was decided). A
  register of the controller is read and written as what it is, one, two
  or four bytes: QEMU's knows a register by where it begins, and gives
  nothing for the middle of one. The word of switches of a stream holds
  what happened in its top byte, where a bit is taken back by writing
  it: what is written there is the switches and those bits, on purpose.
  The codec is asked through `ask`, which takes the answer's flag back
  each time. Whatever changes when a period is written or which period
  is made silent (`advance`, `next-period`, `hand-over`, `+margin+`,
  `+ahead+`) is a change to what a machine sounds like when it is busy,
  and the test of the driver that comes too late says what: its gaps are
  counted in periods.
- The card of the tests for it (`add-intel`, `new-intel`) is a
  controller and codecs (`plain-codec`, `long-codec`, `modem-codec`, each
  a list of parts as they say what they are). It plays a period only
  when a test says so (`intel-on`; `intel-sounded` plays until the
  machine has nothing more, giving the driver time after each period;
  `intel-at-once` plays several before the driver can do anything), and
  what it has played is numbers, held to the same rule as virtio's
  card's (`burst`, `same-sound`), after two periods of nothing. It fails
  the run when a stream is started before every part on the way has
  been told what it needs to be told, when a register is taken for
  more or fewer bytes than it has, and when a codec is spoken to through
  a controller that the driver has not taken through its reset: it
  begins as a firmware leaves one. Where QEMU's card is kinder than a
  real one, this one is the real one: a stream that was not reset goes on
  where it stopped, and the card says that a period is done only when the
  flag of the last one was taken back.
- Keys (lisp/input.lisp). What a keyboard hands on is a code: a
  character's, or for a key that types none a code from `char-code-limit`
  on (`clara.input:+up+` and its like, `+f1+` and the eleven after it), and
  with Alt held `clara.input:+alt+` more. Whoever takes codes passes over
  the ones it does not know, and never hands one to `code-char` without
  looking: `clara.console:read-edited-line` does that for every prompt.
  The window manager keeps one for itself, Alt and Tab, in `key-typed`. A
  session sends such keys by QEMU's monitor, `^M sendkey up`, `^M sendkey
  alt-tab`, `^M sendkey ctrl-s`.
