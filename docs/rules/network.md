# Rules: The network

This file has the rules for work on this part of ClaraOS: the card, IP, IPv6, TCP, a machine that listens, name look-up, TLS, certificates, HTTP and HTTPS fetches.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The network" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- The network (lisp/net.lisp). A frame is put together in a page frame
  of the card's by `send-frame`, which calls FILL with the address where
  what the frame carries begins and wants its length back; each protocol
  wraps the FILL of the one above it (`send-packet`, `send-datagram`,
  `segment-out`). FILL runs with the card's lock held, so it writes bytes
  and nothing else: whatever has to ask the network something first, who
  has an address, does that before. Numbers on the wire have their
  highest byte first (`two`, `four`, `put-two`), and a checksum is
  `clara.unsafe:internet-sum`, folded. What arrives is handled in the
  card's thread (`take`), which never waits for an answer, since it is
  the one that would have to take it: it answers what is answered at
  once and goes on. Whoever waits for something does it with `ask-until`,
  which looks, asks again every second and gives up after `*patience*`.
  START forgets the card of an earlier start. Under SBCL the card is
  `add-net` and the network at the other end of its wire `new-network`: a
  thread that answers for ARP, DHCP and DNS and serves files, holds every
  frame that the machine sends against checksums that it works out in
  its own way, and has accidents when it is told to (`:drop`, `:spoil`,
  `:swap`, `:lose-opening`, `:mute`). Whatever the machine learns to send
  gets its check there, and a new way for the other side to go wrong an
  option. That network must not answer every repeated acknowledgement
  with everything again: it did, and one lost piece became thirty
  thousand in a second, which looked like a fault of the machine's.
- What a connection sends (lisp/net.lisp, "What a connection sends").
  The bytes lie in page frames of the connection's (`out`) until the
  other side has said that it has them, and the card's thread sends them:
  `heard-of` when the other side says how far it has them, `tend` when
  time has passed, both by way of `pump` and `again`. Those run with the
  connection's lock held, because the bytes move in that memory, so
  nothing in them may wait for the network: they bind `*waits*` to NIL,
  under which `station-of` signals an error for an address that nobody
  has claimed yet, having sent the question. Whoever puts bytes into a
  connection asks for the other side's card before it takes the lock
  (`say-bytes`). The card's thread has the global `*patience*` and
  `*again*` and not the caller's bindings, so a connection carries the
  ones of whoever last used it (`lend`): a new function that waits on a
  connection lends first. What goes wrong in `tend` has nobody to be
  told and is kept in `card-trouble`, which the tests want to be NIL
  where they look. The lists of a card that several threads change
  (connections, listeners, echoes, what is known) are changed with
  `card-book` held, and nothing is called while it is.
- In the host tests the made-up network has a port 9, where everything
  that the machine sends is kept (`network-sunk`, `sent-whole`), and
  options for what the machine has to bear as a sender: `:lose-pieces`,
  `:room`, `:longest`, `:narrow`. It fails the run when the machine
  sends more than there was room for. `:unreachable`, `:names-closed`,
  `:cut`, `:ttl`, `:lease-time` and `:renewals` are the other side of
  ICMP, of the name servers and of an address that is kept. A test that
  binds `clara.net:*again*` to something small has to do so around
  `begin`, which is where a connection takes its first wait from.
- A machine that listens (lisp/net.lisp, "A connection as a stream" and
  "A machine that listens"). The ports are `*doors*`, a variable of the
  world's: START finds them there after a saved world came back, and the
  host tests' `stop-network` empties the list, so that the next machine
  is another world (`new-network :doors` hands one a list). The card's
  thread answers a beginning (`answer-beginning`, the state `:answered`)
  and starts the connection's thread when the other side has answered
  that (`admit`): the user's function never runs in the card's thread. A
  stream reads with `next-line`, which takes from the front of the
  connection's memory (`taken`, `pack`) with the connection's lock, and
  tells the other side when that made room; it writes with `write-text`,
  which is `say-bytes` told not to wait. A packet for the machine itself
  goes by `send-inside` to the card's thread and never by the wire
  (`own-p`), so nobody asks which card has an address of the machine's
  own: `say-bytes` does not.
- In the host tests a machine of the made-up network opens connections to
  the machine: `call-machine port :say ... :end t`, a `call`, which the
  network's thread moves along (`call-step`), and which can lose the
  machine's answers and pieces, go quiet, or begin and not go on. Its
  sender keeps to the room that the machine says it has, so what a test
  wants said to a machine that has stopped reading is handed to the call
  afterwards (`call-say`). `clara.net:*patience*` for a connection that
  the machine took is the card's thread's and the function's thread's,
  which is the global value: a test sets it with SETQ and puts it back.
- At a real kernel, `SERVE=` also has QEMU hand on a port of this
  computer to the machine's port 7007 (`FORWARD=`, tools/run.sh), and
  the test's web server speaks to the machine through it when it is
  asked for `/knock/<text>`, answering with what the machine said. A
  session asks `(clara.net:serving)` after such a knock, when the
  machine's function is known to be done, and never right after a
  connection of the machine's own to itself, where the function may
  still be on its way out. `with-connection` gives the values of its
  body, and READ-LINE has two.
- IPv6 (lisp/net.lisp). An address is a number (IPv4) or a list of eight
  numbers (IPv6): compare two with EQUAL and never with `=`, look one up
  with `:test #'equal`, and ask `(consp address)` only where a packet is
  put together or taken apart. `source-for` says which address the
  machine speaks from to another, `own-p` whether an address is the
  machine's, `station-of` which card a packet goes to, each for both
  kinds. Whatever is added above the packets takes its addresses as they
  come and is tried over both. What a router said is kept with the time
  until which it holds (`hold`), and `keep-six`, from `tend`, lets go of
  it. `up` waits `*router-wait*` for a router, a second; the host tests
  set that to 0, since most of their networks have no router, and a test
  that wants to hear one calls `up-with-routers`.
- In the host tests a network speaks IPv6 when it is made with `:six t`
  (`:prefix`, `:router-time`, `:prefix-time`, `:prefix-flags`, `:names6`,
  `:six-closed`). Its web server, name servers and callers know only
  IPv4: `network-heard-six` turns what the machine sends by IPv6 into the
  same thing over IPv4 and binds `*six*`, under which
  `packet-to-machine` sends the answer back by IPv6, and a connection
  remembers that it came that way (`served-six`, `call-six`;
  `call-machine port :six t`). So a new thing that the network serves is
  written once, for IPv4, and a test only has to ask for it by an
  address of IPv6. What only IPv6 has is in `network-heard-control-six`.
- What a line of a session shows must not depend on the computer that
  the boot runs on, or on that computer's network. Who knows names by
  IPv6 did: QEMU's router names somebody only when the host has a name
  server of IPv6 itself. So the machine does not say it, and a new line
  that says something of the network is held against the container
  below before it is pushed, as every change to the network is.
- A thread that wakes by itself, the card's for one, is paid for by
  every boot: in the stress boot each call of a function in Lisp is a
  collection, in every thread, and a dozen calls four times a second in
  a thread that had nothing to do were a tenth of that boot on the Mac,
  and perhaps what made it twice as long once on a slow runner of CI
  (ROADMAP.md, "What the three cost CI", has what was measured and what
  was not). What such a thread does when there is nothing to do is
  read a word or two and go back to sleep, and it sleeps as long as it
  can: `take` wakes once a second on a machine without an address, and
  whoever gives it more to look after signals its event.
- A port that a connection spoke from rests for two minutes
  (`card-spoken`, `next-port`, `forget`): the other side remembers a
  connection that is over, by its addresses and ports, and says nothing
  to a new beginning from the same port. Picked at random with nothing
  but the connections of the moment looked at, a port came up twice in
  fifty connections to one place one time in ten, and `aarch64-network`
  failed some runs in a hundred with "does not answer at its port" where
  nothing was wrong with the other side. When a boot fails with those
  words at a server of the test's own, that is where to look first; a
  machine made to speak from one port twice shows it at once
  (`(setf (symbol-function 'clara.net::next-port) (lambda (card) 50123))`
  and two fetches).
- `card-answering`, the card's note of where the packet came from that
  it is looking at, is the card's thread's, and `answering-card` is the
  one place that reads it, once. Whatever the card's thread writes that
  another thread reads is read once into a variable: between two calls a
  thread can lose its turn, under SBCL at any instruction, and the note
  is gone.
- The made-up network keeps what the machine sends early, behind a gap,
  as a machine does (`served-early`, `call-early`): one that threw it
  away made every lost piece cost the machine a second, and hid that the
  machine's quick resending had never run.
- At a real kernel QEMU's network has a router, so every machine there
  says two lines when it comes onto the network, and the sessions and
  the manual show both. The test's web server listens at ::1 as well,
  which is where QEMU hands what the machine sends to fec0::2, and its
  name server gives a name that begins with `six.` an address of IPv6
  and no other. A computer without IPv6 to itself cannot run those boots.
- A connection that is kept closed (lisp/tls.lisp; DESIGN.md has what was
  decided). The arithmetic is C, a file to each kind (kernel/sha256.c,
  hmac.c, aes.c, the X25519 of ed25519.c, bignum.c, ecdsa.c), each with a
  self-test in kmain that holds it against the examples of its standard,
  and each a function of CLARA.UNSAFE on bytes of memory (unsafe.c). The
  stand-ins in lisp/host/clara.lisp are the same arithmetic in SBCL's big
  numbers, written from the standards and not from the C; the host tests
  hold them against the same examples. After a change to the C, build
  those files for the host with a `panic` of your own and a `main` that
  reads numbers, and hold what they give against Python's big numbers on
  a few thousand cases made at random: that was done once, in /tmp, and
  found nothing, which is what it is for. A table of numbers there is not
  typed: it is worked out, by a script, and pasted.
- lisp/net.lisp knows of TLS that there are seven functions for it
  (`clara.net:*secure*`: the seventh, `:pack`, is for a stream of lines,
  since 0.0.350), which lisp/tls.lisp hands over as it is loaded,
  after lisp/system.lisp, whose volume it reads the system's list from.
  Whoever reads the memory of a connection holds the connection's lock:
  the thread that takes what arrives moves that memory to where there is
  more room. And nothing is sent with that lock held, since sending may
  have to ask the network something that only that thread can take the
  answer to. So an error in lisp/tls.lisp is `refuse`, with the number
  that the other side is to be told, and the telling is done by whoever
  opened the connection, once the error has come that far and the lock is
  let go. Everything of a connection that is a secret is in one page
  frame, at the places that the constants name, and that page is wiped
  before it goes back. One record is taken at a time, and no more than
  the greeting needs: the keys change after some messages, and a record
  that was opened with the keys of before is a record that does not open.
  What a greeting waits for is the next record itself (`next-record`),
  which `wait-for` looks for again whenever something arrives, as it
  looks for a line or for the end of a head, and never more bytes than a
  count said there were: between a look that found nothing and the
  count, the thread that takes what arrives has its turn, and what it
  put there in between is then taken for old. That was one fetch in a
  hundred thousand that waited ten seconds for an answer which had
  arrived (issue #96). A new function that waits on a connection hands
  `wait-for` a test that looks at the thing it wants.
- The tests of TLS (lisp/host/tests.lisp). The made-up network's web
  server keeps connections closed at the ports that `:secure` names, 443
  when nothing is said, with its own half of TLS 1.3, written there from
  the RFC on the arithmetic of host/clara.lisp. `certificate` makes a
  certificate with whatever a test wants in it or wrong with it,
  `kept-closed` gives what a fetch gives and what the machine told the
  other side, and `shown` the same for a server that shows the
  certificates it is given. What the other side can get wrong is an
  `:accident`, a keyword that `tls-greet` or `tls-answer` knows: a new
  way of being wrong gets a keyword there, and a row in one of the two
  tables with the words that the machine says and the number that it
  tells the other side. The machine trusts what `:trusted` says and
  reads no list from a disk (`trust-only`); one test reads lisp/roots.pem
  itself and has every certificate in it that signed itself in a way
  which is known here check its own signature. The device that makes
  numbers is `add-numbers`, which makes them by a rule so that a test
  that fails fails again. A turn of the threads that chance brings once
  in a hundred thousand fetches is brought about there: the test of
  issue #96 defines `clara.tls::take-record` again around a fetch, so
  that the first look of the greeting says that no record is there, and
  says it only when the network has heard that the machine has all of
  its greeting (`served-heard`). With a wait for more bytes than there
  are at that moment, the fetch ends with `has sent nothing for 3
  seconds`.
- After a change to lisp/net.lisp or lisp/tls.lisp, run the host tests
  eight at once, three times over (`sbcl --script lisp/host/tests.lisp`,
  eight of them started together, and the last line of each). Under SBCL
  the threads of the machine and of the made-up network really run at
  once, and a fault that needs one of them to lose its turn at one
  particular call shows when the computer is busy and not otherwise: one
  such failed one run in two that way, and no run alone.
- lisp/roots.pem is the list that curl publishes of Mozilla's, as it is,
  so that its sum is the published one: `curl -o lisp/roots.pem
  https://curl.se/ca/cacert.pem`, and never the file that Homebrew keeps
  under /opt/homebrew/etc, to which macOS adds the certificates of the
  computer's own keychain. The handoff does not read it into memory
  (kernel/boot.c, `of_the_system`); the system reads it from its volume
  when something is first fetched by HTTPS.
