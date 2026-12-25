#!/usr/bin/env python3
"""The other machine of a boot test that fetches something: a web server
for a directory, and somebody who knows names, both on this computer and
on one port, which is whatever port is free; and, when it is given
certificates, the same web server once more on another port, where it
keeps its connections closed (TLS). With certificates it is also a small
IRC server, with TLS on one port and without TLS on another port.

usage: serve.py <directory> <file to write the ports' numbers to> [<directory of certificates>]

A machine under QEMU reaches this computer at 10.0.2.2, and by IPv6 at
fec0::2, so what is served here is http://10.0.2.2:<port>/ to it, and
http://[fec0::2]:<port>/, and https://<name>:<other port>/ for every name
that the certificates are for (tools/boottest.sh, SERVE= and CERTS=): the
two servers listen at 127.0.0.1 and at ::1, which is where QEMU hands
what the machine sends to those addresses. The file gets the two ports' numbers on one line, the second
being 0 without certificates, and a third: a port of this computer that
was free, which QEMU is to hand on to a port of the machine's
(tools/run.sh, FORWARD=), so that the machine can be spoken to. The
fourth number and the fifth number are the ports of the IRC server, with
TLS and without TLS: they are 0 without certificates.

The IRC server is for the IRC client (lisp/violet.lisp). It knows the
person who connects, julio, who greets that person in each channel, and
echo, who says each message again. It answers these lines:

    PASS <password>         before NICK: "let me in" is right, and the welcome
                            then has a notice that says so; a different one ends
                            the connection (464)
    CAP REQ :sasl           CAP ACK, and the welcome waits for CAP END
    AUTHENTICATE PLAIN      "AUTHENTICATE +", and then the Base64 of julio, julio
                            and "s3cret pässword" signs in (900, 903); other
                            words do not (904)
    NICK <name>, USER ...   the welcome (001) and a PING
    PING <text>             PONG
    JOIN <channel>          the join, the topic (332), the names (353, 366), and a message from julio
    PRIVMSG <target> :<t>   the same text from echo, to the same target
    ASK <request>           a CTCP request from julio to the client
    NOTICE julio :<answer>  julio says the CTCP answer again, without its marks
    LATIN                   a notice in Latin-1, which is not UTF-8, and a notice after it
    FLOOD <n>               n notices, "line <i> of <n>"
    QUIT                    ERROR, and the end of the connection, which TLS says

The web server hands out the files of the directory, and a few things
that are no files, for what a fetch has to cope with:

    /moved/<path>    is somewhere else: at /<path>
    /secure/<path>   is somewhere else: at https://releases.test:<other port>/<path>
    /open/<path>     is somewhere else: at http://releases.test:<port>/<path>, where nothing is kept closed
    /round           is somewhere else: at /round
    /unsized/<path>  the file, without saying how long it is, and the connection ended after it
    /cut/<path>      the same, and the connection only dropped: on a closed one, without the word that it is over
    /short/<path>    the file, said to be longer than what is sent
    /knock/<text>    what the machine itself says when it is told <text>, as a line, at the port that
                     is handed on to it, and has heard that nothing more is coming

The certificates are the ones that tools/certs.py makes: for each name a
file <name>.pem with what the server shows and <name>.key with its key.
Which of them a connection gets is said by the name that the other side
asks for as it greets (RFC 6066, 3); one that asks for no name, or for a
name that there is no certificate for, gets the one for releases.test,
or the first that there is.

The name server answers on the first port, by UDP: every name that ends
in ".test" is this computer, 10.0.2.2, and any other name is said not to
exist. A name that begins with "six." has an address of IPv6 and no
other, fec0::2, which is this computer too; the other names have none of
IPv6. A name that begins with "long." gets an answer that says of
itself that it was cut short, as one does that is too long for a packet
of UDP's, and its whole answer only by TCP, at the same port: a question
that comes that way begins with its length, in two bytes, where a
request of HTTP's begins with a word, and the web server tells the two
apart by that. That is all of DNS that it knows.
"""
import base64
import http.server
import os
import socket
import socketserver
import ssl
import struct
import sys
import threading
import urllib.parse

PORTS = [0, 0, 0, 0, 0]  # the port where nothing is kept closed, the one where everything is, the one that leads to
                         # the machine, and the two ports of the IRC server: with TLS, and without TLS


class Handler(http.server.SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format, *args):
        sys.stderr.write("%s\n" % (format % args))
        sys.stderr.flush()

    def moved(self, to):
        self.send_response(301)
        self.send_header("Location", to)
        self.send_header("Content-Length", "0")
        self.send_header("Connection", "close")
        self.end_headers()

    def handle(self):
        if not isinstance(self.connection, ssl.SSLSocket):
            try:
                first = self.connection.recv(2, socket.MSG_PEEK)
            except OSError:
                first = b""
            if len(first) == 2 and not first.isalpha():
                self.name_by_tcp()
                return
        super().handle()

    def name_by_tcp(self):
        """A question about a name, with its length before it, and the answer likewise (RFC 7766)."""
        try:
            length = struct.unpack(">H", self.rfile.read(2))[0]
            said = answer(self.rfile.read(length), True)
            if said:
                self.wfile.write(struct.pack(">H", len(said)) + said)
                self.wfile.flush()
        except (OSError, struct.error):
            pass

    def do_GET(self):
        self.close_connection = True
        if self.path.startswith("/moved/"):
            self.moved(self.path[len("/moved"):])
        elif self.path.startswith("/secure/"):
            self.moved("https://releases.test:%d%s" % (PORTS[1], self.path[len("/secure"):]))
        elif self.path.startswith("/open/"):
            self.moved("http://releases.test:%d%s" % (PORTS[0], self.path[len("/open"):]))
        elif self.path == "/round":
            self.moved("/round")
        elif self.path.startswith("/knock/"):
            said = urllib.parse.unquote(self.path[len("/knock/"):]).encode() + b"\n"
            heard = b""
            try:
                with socket.create_connection(("127.0.0.1", PORTS[2]), timeout=60) as knock:
                    knock.sendall(said)
                    knock.shutdown(socket.SHUT_WR)
                    while True:
                        more = knock.recv(65536)
                        if not more:
                            break
                        heard += more
            except OSError as error:
                self.send_error(502, "the machine was not to be spoken to: %s" % error)
                return
            sys.stderr.write("told the machine %r, and heard %d bytes\n" % (said, len(heard)))
            sys.stderr.flush()
            self.send_response(200)
            self.send_header("Content-Length", str(len(heard)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(heard)
        elif self.path.startswith("/unsized/") or self.path.startswith("/short/") or self.path.startswith("/cut/"):
            kind, rest = self.path[1:].split("/", 1)
            try:
                data = open(os.path.join(self.directory, rest), "rb").read()
            except OSError:
                self.send_error(404)
                return
            self.send_response(200)
            if kind == "short":
                self.send_header("Content-Length", str(len(data) + 100))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(data)
            if kind == "unsized" and isinstance(self.connection, ssl.SSLSocket):
                # A file that is over when the connection is has to be ended with the word that says so,
                # or the other side cannot tell its end from a connection that somebody cut.
                self.wfile.flush()
                try:
                    self.connection.unwrap()
                except OSError:
                    pass
        else:
            super().do_GET()


class Web(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        # a greeting that the other side gave up, which a test does on purpose, is no news
        sys.stderr.write("a connection ended with an error: %s\n" % (sys.exc_info()[1],))
        sys.stderr.flush()


class Web6(Web):
    address_family = socket.AF_INET6


class Chat(socketserver.ThreadingMixIn, socketserver.TCPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        sys.stderr.write("an IRC connection ended with an error: %s\n" % (sys.exc_info()[1],))
        sys.stderr.flush()


class Talk(socketserver.StreamRequestHandler):
    """One connection to the IRC server."""

    def say(self, *lines):
        self.wfile.write(b"".join(line.encode("utf-8") + b"\r\n" for line in lines))
        self.wfile.flush()

    def welcome(self, nick, passed):
        self.say(":irc.test 001 %s :Welcome to the IRC server of the rig, %s" % (nick, nick), "PING :rig")
        if passed:
            self.say(":irc.test NOTICE %s :the password of the server was right" % nick)

    def handle(self):
        nick = "*"
        passed = False          # the password of the server was right
        waiting = False         # the welcome waits for CAP END
        user = False            # USER came
        try:
            for raw in self.rfile:
                line = raw.decode("utf-8", "replace").rstrip("\r\n")
                sys.stderr.write("irc: %s\n" % line)
                sys.stderr.flush()
                command, _, rest = line.partition(" ")
                command = command.upper()
                if command == "PASS":
                    if nick != "*" or user:
                        self.say(":irc.test 462 %s :PASS comes before NICK and USER" % nick)
                    elif (rest[1:] if rest.startswith(":") else rest) == "let me in":
                        passed = True
                    else:
                        self.say(":irc.test 464 * :Password incorrect", "ERROR :Closing link")
                        break
                elif command == "CAP":
                    sub, _, caps = rest.partition(" ")
                    sub = sub.upper()
                    if sub == "REQ":
                        caps = caps.lstrip(":")
                        if caps == "sasl":
                            waiting = True
                            self.say(":irc.test CAP * ACK :sasl")
                        else:
                            self.say(":irc.test CAP * NAK :" + caps)
                    elif sub == "END":
                        waiting = False
                        if user:
                            self.welcome(nick, passed)
                elif command == "AUTHENTICATE":
                    if rest == "PLAIN":
                        self.say("AUTHENTICATE +")
                    else:
                        try:
                            words = base64.b64decode(rest, validate=True).split(b"\0")
                        except ValueError:
                            words = []
                        if words == [b"julio", b"julio", "s3cret pässword".encode("utf-8")]:
                            self.say(":irc.test 900 %s %s!u@rig julio :You are now logged in as julio" % (nick, nick),
                                     ":irc.test 903 %s :SASL authentication successful" % nick)
                        else:
                            self.say(":irc.test 904 %s :SASL authentication failed" % nick)
                elif command == "NICK":
                    nick = rest.lstrip(":")
                elif command == "USER":
                    user = True
                    if not waiting:
                        self.welcome(nick, passed)
                elif command == "PING":
                    self.say(":irc.test PONG irc.test " + rest)
                elif command == "JOIN":
                    self.say(":%s!u@machine JOIN %s" % (nick, rest),
                             ":irc.test 332 %s %s :The channel of the rig" % (nick, rest),
                             ":irc.test 353 %s = %s :@julio %s" % (nick, rest, nick),
                             ":irc.test 366 %s %s :End of /NAMES list." % (nick, rest),
                             ":julio!j@rig PRIVMSG %s :hello %s" % (rest, nick))
                elif command == "PRIVMSG":
                    target, _, text = rest.partition(" :")
                    self.say(":echo!e@rig PRIVMSG %s :you said: %s" % (target, text))
                elif command == "ASK":
                    self.say(":julio!j@rig PRIVMSG %s :\x01%s\x01" % (nick, rest))
                elif command == "NOTICE":
                    target, _, text = rest.partition(" :")
                    if target == "julio" and text.startswith("\x01"):
                        self.say(":julio!j@rig NOTICE %s :you answered: %s" % (nick, text.strip("\x01")))
                elif command == "LATIN":
                    self.wfile.write((":irc.test NOTICE %s :caf" % nick).encode("utf-8") + b"\xe9 au lait\r\n")
                    self.say(":irc.test NOTICE %s :after the line in Latin-1" % nick)
                elif command == "FLOOD":
                    count = int(rest)
                    self.say(*[":irc.test NOTICE %s :line %d of %d" % (nick, i, count) for i in range(count)])
                elif command == "QUIT":
                    self.say("ERROR :Closing link")
                    break
        except (OSError, ValueError):
            pass
        # TLS says that the connection is over: a client can then tell the end from a cut
        if isinstance(self.connection, ssl.SSLSocket):
            try:
                self.connection.settimeout(5)
                self.connection.unwrap()
            except (OSError, ValueError):
                pass


def closed(certificates):
    """What keeps the connections of the second server closed: one context for each name that has a
    certificate, and the first of them picks the one that a connection asks for by name."""
    contexts = {}
    for entry in sorted(os.listdir(certificates)):
        name, kind = os.path.splitext(entry)
        if kind == ".pem" and os.path.exists(os.path.join(certificates, name + ".key")):
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(os.path.join(certificates, entry), os.path.join(certificates, name + ".key"))
            contexts[name] = context
    if not contexts:
        sys.exit("serve.py: %s has no certificate with its key: tools/certs.py makes them" % certificates)
    first = contexts.get("releases.test") or contexts[sorted(contexts)[0]]

    def pick(connection, name, context):
        sys.stderr.write("greeted as %s\n" % name)
        sys.stderr.flush()
        if name in contexts:
            connection.context = contexts[name]

    first.sni_callback = pick
    return first


def answer(question, whole):
    """What the name server says to a question for an address: a name that ends in .test is 10.0.2.2, and
    no other name exists. One that begins with six. is fec0::2 instead, and has no address of IPv4. One
    that begins with long. is too long to be said by UDP: WHOLE is whether the question came by TCP.
    None for what is no question."""
    if len(question) < 17:
        return None
    number, flags, count = struct.unpack(">HHH", question[:6])
    at, labels = 12, []
    while at < len(question) and question[at]:
        labels.append(question[at + 1:at + 1 + question[at]].decode("ascii", "replace"))
        at += 1 + question[at]
    asked_for = question[12:at + 5]
    name = ".".join(labels).lower()
    kind = struct.unpack(">H", question[at + 1:at + 3])[0] if len(question) >= at + 3 else 0
    sys.stderr.write("asked which address %s has, of the kind %d%s\n" % (name, kind, ", by TCP" if whole else ""))
    sys.stderr.flush()
    if not name.endswith(".test"):
        return struct.pack(">HHHHHH", number, 0x8183, 1, 0, 0, 0) + asked_for
    if name.startswith("long.") and not whole:
        return struct.pack(">HHHHHH", number, 0x8380, 1, 0, 0, 0) + asked_for
    if kind == 28 and name.startswith("six."):
        said = struct.pack(">HHHHHH", number, 0x8180, 1, 1, 0, 0) + asked_for
        return said + b"\xc0\x0c" + struct.pack(">HHIH", 28, 1, 60, 16) + socket.inet_pton(socket.AF_INET6, "fec0::2")
    if kind == 1 and not name.startswith("six."):
        said = struct.pack(">HHHHHH", number, 0x8180, 1, 1, 0, 0) + asked_for
        return said + b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 4) + bytes([10, 0, 2, 2])
    # the name is there, and has no address of that kind
    return struct.pack(">HHHHHH", number, 0x8180, 1, 0, 0, 0) + asked_for


def names(port):
    """Answer the questions for addresses that come by UDP."""
    asked = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    asked.bind(("127.0.0.1", port))
    while True:
        try:
            question, who = asked.recvfrom(512)
            said = answer(question, False)
            if said:
                asked.sendto(said, who)
        except OSError:
            pass


def main(argv):
    if len(argv) not in (3, 4):
        sys.exit(__doc__)
    directory = os.path.abspath(argv[1])
    handler = lambda *args, **more: Handler(*args, directory=directory, **more)
    web = Web(("127.0.0.1", 0), handler)
    PORTS[0] = web.server_address[1]
    threading.Thread(target=names, args=(PORTS[0],), daemon=True).start()
    also = [(Web6, "::1", PORTS[0], None)]
    if len(argv) == 4:
        keeps = closed(argv[3])
        secure = Web(("127.0.0.1", 0), handler)
        PORTS[1] = secure.server_address[1]
        secure.socket = keeps.wrap_socket(secure.socket, server_side=True)
        threading.Thread(target=secure.serve_forever, daemon=True).start()
        also.append((Web6, "::1", PORTS[1], keeps))
        # the IRC server, with TLS and without TLS
        for index, context in ((3, keeps), (4, None)):
            chat = Chat(("127.0.0.1", 0), Talk)
            PORTS[index] = chat.server_address[1]
            if context:
                chat.socket = context.wrap_socket(chat.socket, server_side=True)
            threading.Thread(target=chat.serve_forever, daemon=True).start()
    # the same two servers once more, for what comes by IPv6: at the same ports, where a computer has them free
    for kind, address, port, keeps in also:
        try:
            more = kind((address, port), handler)
        except OSError as error:
            sys.stderr.write("nothing is served at [%s]:%d: %s\n" % (address, port, error))
            sys.stderr.flush()
            continue
        if keeps:
            more.socket = keeps.wrap_socket(more.socket, server_side=True)
        threading.Thread(target=more.serve_forever, daemon=True).start()
    # a port that is free at the moment, for QEMU to listen at: it is let go of here, and taken there
    free = socket.socket()
    free.bind(("127.0.0.1", 0))
    PORTS[2] = free.getsockname()[1]
    free.close()
    with open(argv[2] + ".new", "w") as out:
        out.write("%d %d %d %d %d\n" % tuple(PORTS))
    os.replace(argv[2] + ".new", argv[2])
    web.serve_forever()


if __name__ == "__main__":
    main(sys.argv)
