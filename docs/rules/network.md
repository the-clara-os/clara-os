# Rules: The network

This part of ClaraOS is the card, IP, IPv6, TCP, a machine that listens, name look-up, TLS, certificates,
and HTTP and HTTPS fetches.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The network" of `DESIGN.md` has the decisions.

## Frames and the card thread, lisp/net.lisp

- **`send-frame` builds a frame with FILL.** It builds the frame in a page frame of the card. It calls FILL
  with the address where the payload begins, and FILL gives back its length. Each protocol wraps the FILL of
  the protocol above it (`send-packet`, `send-datagram`, `segment-out`).
- **FILL only writes bytes.** FILL runs with the lock of the card held. So ask the network first, before
  FILL, for all that you need to know, such as who has an address.
- **Numbers on the wire are big-endian.** The highest byte comes first (`two`, `four`, `put-two`). A
  checksum is `clara.unsafe:internet-sum`, folded.
- **The card thread never waits for an answer.** The card thread (`take`) handles what arrives, so it is the
  thread that would have to take the answer. It answers what it can answer at once, and goes on.
- **Wait with `ask-until`.** It looks, asks again each second, and stops after `*patience*`.
- **START forgets the card of an earlier start.**
- **A frame of a secret gets its zeros in `take-back`, never before the card gives the page back.**
  `send-frame` notes the page in `card-hushed`. The device owns the page until `queue-take` of the send
  queue gives it back, and a frame that arrives is this machine's between `queue-take` and `queue-add`
  (issue #718).

## The made-up network of the host tests

- **Under SBCL, `add-net` is the card.** `new-network` is the network at the other end of its wire: a thread
  that answers for ARP, DHCP and DNS and serves files.
- **It checks each frame that the machine sends.** It holds the checksums against values that it calculates
  in its own way. It has accidents when a test asks: `:drop`, `:spoil`, `:swap`, `:lose-opening`, `:mute`.
- **Add a check there for each new thing the machine sends.** Add an option for each new way for the other
  side to go wrong.
- **It must not resend all at each repeated acknowledgement.** Otherwise one lost piece becomes thirty
  thousand in a second, and that looks like a fault of the machine.
- **Port 9 keeps all that the machine sends.** See `network-sunk` and `sent-whole`. The options for what the
  machine must bear as a sender are `:lose-pieces`, `:room`, `:longest` and `:narrow`. The network fails the
  run when the machine sends more than there was room for.
- **`:unreachable`, `:names-closed`, `:cut`, `:ttl`, `:lease-time` and `:renewals`.** They are the other side
  of ICMP, the name servers and a kept address.
- **Bind `clara.net:*again*` around `begin`.** A test that binds it to a small value must do so around
  `begin`, because there a connection takes its first wait.
- **It keeps early data behind a gap, as a real machine does.** See `served-early` and `call-early`. If it
  throws the data away, each lost piece costs the machine a second. It also hides whether the quick resend
  of the machine runs.
- **A host check of a frame wipe looks at once after `card-hushed` is empty.** A later frame can overwrite
  the page. Then a check that waits finds nothing, also without the wipe (issue #718).

## What a connection sends

- **The card thread sends the bytes of a connection.** This is the section "What a connection sends" of
  lisp/net.lisp. The bytes stay in page frames of the connection (`out`) until the other side says that it
  has them.
- **`heard-of` and `tend` send through `pump` and `again`.** `heard-of` runs when the other side says how far
  it has the bytes. `tend` runs when time has passed.
- **Nothing in `pump` and `again` may wait for the network.** They run with the lock of the connection held,
  because the bytes move in that memory. So they bind `*waits*` to NIL. Under it, `station-of` sends the
  question and then signals an error for an address that nobody claimed yet.
- **`say-bytes` asks for the card of the other side before it takes the lock of the connection.**
- **A new function that waits on a connection calls `lend` first.** The card thread has the global values
  of `*patience*` and `*again*`, and not the bindings of the caller. So a connection carries the values of
  its last user (`lend`).
- **Errors in `tend` go into `card-trouble`.** Nobody can get the error. The tests want `card-trouble` to be
  NIL where they look.
- **A program that writes a password binds `clara.net:*secret*` to T around the write.** Then TLS writes
  zeros over its record and the plain bytes, and the connection over its bytes when the other side has them
  (`secret` of the connection, issue #703). The program still overwrites its own strings. Violet's `send`
  binds it, and no other caller does.
- **`*said-plain*` lets a test learn where the plain bytes of a secret send lay.** `say` of lisp/tls.lisp
  and `write-text` call it with the address and byte count of the page they fill and free, when it is not
  NIL (issue #736). It holds only the address, never the bytes, and NIL costs one test. A boot binds it to
  look at the freed page and see that no plain bytes stay (tools/network.txt, the entries of #719).
- **A new path that sends bytes of the out memory of a connection binds `*secret-frame*`.** `pump` and
  `again` do so, or the frame of a secret is not noted in `card-hushed` (issue #718).
- **A path that hands a packet of the machine itself on binds `*secret-frame*` from the entry.** `take` does
  so, so that the receiving connection gets the mark `hush`.
- **A connection with `hush` packs its memory at each read.** A new place that frees or moves the memory of
  what arrives must call `forget-memory` or wipe what it leaves.
- **Hold `card-book` to change the shared lists of a card.** These are the connections, listeners, echoes and
  what is known. Several threads change them. Call nothing while you hold `card-book`.

## A machine that listens

- **`*doors*` holds the ports.** This is the sections "A connection as a stream" and "A machine that listens"
  of lisp/net.lisp. `*doors*` is a variable of the world. START finds the ports there after a saved world came
  back.
- **`stop-network` empties `*doors*` in the host tests.** So the next machine is another world.
  `new-network :doors` gives a machine a list.
- **The user function never runs in the card thread.** The card thread answers a beginning
  (`answer-beginning`, the state `:answered`). When the other side answers that, it starts the thread of the
  connection (`admit`).
- **A stream reads with `next-line` and writes with `write-text`.** `next-line` holds the lock of the
  connection. It takes from the front of the memory of the connection (`taken`, `pack`). It tells the other
  side when that made room. `write-text` is `say-bytes` told not to wait.
- **A packet to the machine itself never goes on the wire.** It goes by `send-inside` to the card thread
  (`own-p`). So nobody asks which card has an address of the machine itself. `say-bytes` does not ask.

## Calls into the machine in the host tests

- **`call-machine` opens a connection to the machine.** Write `call-machine port :say ... :end t`, a `call`.
  The network thread moves it along (`call-step`). It can lose the answers and pieces of the machine, go
  quiet, or begin and not go on.
- **Use `call-say` after the machine stops reading.** The sender of the call keeps to the room that the
  machine gives. So hand what a test wants to say to such a machine to the call later (`call-say`).
- **Set `clara.net:*patience*` with SETQ, and put it back.** For a connection that the machine took, the
  card thread and the thread of the function use the global value.

## Connections at a real kernel

- **`SERVE=` also forwards port 7007.** QEMU forwards a port of this computer to port 7007 of the machine
  (`FORWARD=`, tools/run.sh). The web server of the test speaks to the machine through it for
  `/knock/<text>`. It answers with what the machine said.
- **Ask `(clara.net:serving)` only after the function of the machine is surely done.** A session asks it
  after such a knock. Never ask it right after a connection of the machine to itself, because the function
  can still be on its way out.
- **`with-connection` gives the values of its body.** READ-LINE has two.
- **QEMU has a router, so each machine says two lines when it comes onto the network.** The sessions and the
  manual show both.
- **The test web server listens at ::1 too.** There, QEMU hands what the machine sends to fec0::2. The test
  name server gives a name that begins with `six.` an IPv6 address, and no other address.
- **These boots need IPv6 to the computer itself.** A computer without it cannot run them.

## IPv6

- **Compare addresses with EQUAL, never with `=`.** An address is a number (IPv4) or a list of eight numbers
  (IPv6). Look one up with `:test #'equal`. Ask `(consp address)` only where you build or take apart a
  packet.
- **`source-for`, `own-p` and `station-of` work for both kinds.** `source-for` gives the address that the
  machine uses to speak to another. `own-p` says whether an address is of the machine. `station-of` gives the
  card that a packet goes to.
- **Above the packets, take addresses as they come, and try each new thing over both kinds.**
- **Router information has a time limit.** It is kept with the time until which it holds (`hold`).
  `keep-six`, from `tend`, lets it go.
- **`up` waits one second, `*router-wait*`, for a router.** The host tests set it to 0, because most of
  their networks have no router. A test that wants to hear one calls `up-with-routers`.
- **`:six t` makes a test network speak IPv6.** Its options are `:prefix`, `:router-time`, `:prefix-time`,
  `:prefix-flags`, `:names6` and `:six-closed`.
- **The test web server, name servers and callers know only IPv4.** `network-heard-six` turns what the
  machine sends by IPv6 into the same thing over IPv4, and binds `*six*`. Under it, `packet-to-machine` sends
  the answer back by IPv6. A connection remembers that it came by IPv6 (`served-six`, `call-six`,
  `call-machine port :six t`).
- **Write a new served thing one time, for IPv4.** A test then only asks for it by an IPv6 address. What
  only IPv6 has is in `network-heard-control-six`.

## Session lines and the host

- **A session line must not depend on the host or its network.** Who knows names by IPv6 did depend on it.
  QEMU's router names somebody only when the host itself has an IPv6 name server. So the machine does not say
  it.
- **Try each network change in the CI container before you push.** This includes each new session line
  about the network. testing.md has the container rule: ubuntu:26.04 with `make test`.

## Threads that wake by themselves

- **Each boot pays for a thread that wakes by itself, such as the card thread.** In the GC stress boot, each
  call of a Lisp function is a collection, in each thread. An idle thread that made a dozen calls four times a
  second was a tenth of that boot on the Mac. Once, on a slow CI runner, it possibly made it twice as long.
  docs/roadmap/loose-ends.md, "What the three cost CI", has what was measured and what was not.
- **An idle thread reads a word or two and sleeps again.** It sleeps as long as it can. `take` wakes one time
  a second on a machine without an address. A caller that gives it more to look after signals its event.

## Ports and the card thread

- **A used port rests for two minutes.** See `card-spoken`, `next-port` and `forget`. The other side
  remembers a connection that is over by its addresses and ports. It says nothing to a new beginning from
  the same port. A random pick that looked only at the open connections repeated a port in fifty connections
  to one place, one time in ten.
- **"does not answer at its port" from a test server: look at ports first.** With a repeated port,
  `aarch64-network` failed some runs in a hundred with these words, and nothing was wrong with the other
  side. Make the machine speak from one port two times, and you see it at once:
  `(setf (symbol-function 'clara.net::next-port) (lambda (card) 50123))` and two fetches.
- **Only `answering-card` reads `card-answering`, one time.** `card-answering` is the note of the card about
  where the current packet came from. It belongs to the card thread.
- **Read a value from the card thread one time, into a variable.** A thread can lose its turn between two
  calls. Under SBCL, that is at any instruction. Then the note is gone.

## The arithmetic of TLS, lisp/tls.lisp

- **The arithmetic is C, one file to each kind.** DESIGN.md has the decisions. The files are
  kernel/sha256.c, hmac.c, aes.c, the X25519 of ed25519.c, bignum.c and ecdsa.c. Each has a self-test in
  kmain against the examples of its standard. Each is a function of CLARA.UNSAFE on bytes of memory
  (kernel/lisp/unsafe.c).
- **The stand-ins of lisp/host/clara.lisp are separate.** They are the same arithmetic in the big numbers of
  SBCL. They come from the standards and not from the C. The host tests hold them against the same examples.
- **After a change to the C, test it against Python.** Build those files for the host. Add your own `panic`
  and a `main` that reads numbers. Compare their output with the big numbers of Python on a few thousand
  random cases. This was done one time, in /tmp, and found nothing, which is its purpose.
- **Do not type a table of numbers.** Calculate it with a script, and paste it.

## TLS and the connection, lisp/tls.lisp

- **lisp/net.lisp knows seven functions of TLS.** They are in `clara.net:*secure*`. The seventh, `:pack`, is
  for a stream of lines (since 0.0.350). lisp/tls.lisp gives them as it loads, after lisp/system.lisp. It
  reads the system list from the volume of lisp/system.lisp.
- **Hold the lock of the connection to read its memory.** The thread that takes what arrives moves that
  memory to where there is more room.
- **Send nothing with the lock of the connection held.** To send can need an answer from the network that
  only that thread can take.
- **An error in lisp/tls.lisp is `refuse`.** It has the number to tell the other side. The opener of the
  connection tells it, after the error came that far and the lock is free.
- **All secrets of a connection are in one page frame.** They are at the places that the constants name.
  Wipe that page before it goes back.
- **Take one record at a time, and no more than the greeting needs.** The keys change after some messages. A
  record opened with the earlier keys does not open.
- **A greeting waits for the next record itself, `next-record`.** `wait-for` looks for it again each time
  something arrives. It does the same for a line or for the end of a head.
- **Never wait for more bytes than a count said there were.** Between a look that found nothing and the
  count, the thread that takes what arrives can run. Then what it put there in between is taken for old. One
  fetch in a hundred thousand waited ten seconds for an answer that had arrived (issue #96).
- **A new function that waits on a connection gives `wait-for` a test.** The test looks at the thing that
  the function wants.

## The tests of TLS, lisp/host/tests.lisp

- **The test web server speaks TLS 1.3 at the `:secure` ports.** The default is 443. Its half of TLS 1.3 was
  written there from the RFC, on the arithmetic of host/clara.lisp.
- **`certificate`, `kept-closed` and `shown`.** `certificate` makes a certificate with what a test wants in
  it, or wrong with it. `kept-closed` gives what a fetch gives and what the machine told the other side.
  `shown` does the same for a server that shows the certificates it gets.
- **A new way to be wrong gets an `:accident` keyword.** `tls-greet` or `tls-answer` knows the keyword. Add a
  row to one of the two tables, with the words of the machine and the number it tells the other side.
- **The machine trusts only `:trusted`.** It reads no list from a disk (`trust-only`). One test reads
  lisp/roots.pem itself. Each self-signed certificate in it, of a known kind, must check its own signature.
- **`add-numbers` makes numbers by a rule.** It is the random number device. So a test that fails fails again.
- **The test of issue #96 forces a rare turn of the threads.** Chance brings it one time in a hundred
  thousand fetches. The test defines `clara.tls::take-record` again around a fetch. Then the first look of
  the greeting says that no record is there. It says so only after `served-heard`, when the network has
  heard all of the greeting of the machine. With a wait for more bytes than there are, the fetch ends with
  `has sent nothing for 3 seconds`.

## Run the host tests eight at once

- **After a change to lisp/net.lisp or lisp/tls.lisp, run eight at once, three times.** Start eight of
  `sbcl --script lisp/host/tests.lisp` together, and read the last line of each.
- **Why eight at once.** Under SBCL, the threads of the machine and of the made-up network really run at the
  same time. A fault that needs one of them to lose its turn at one call shows only when the computer is
  busy. One such fault failed one run in two that way, and no run alone.

## lisp/roots.pem

- **lisp/roots.pem is the curl list of Mozilla, unchanged.** So its sum is the published one. Get it with
  `curl -o lisp/roots.pem https://curl.se/ca/cacert.pem`.
- **Never use the Homebrew file.** That file is under /opt/homebrew/etc, and macOS adds the certificates of
  the keychain of the computer to it.
- **The system reads lisp/roots.pem at the first HTTPS fetch.** It reads it from its volume. The handoff
  does not read it into memory (kernel/boot.c, `of_the_system`).
