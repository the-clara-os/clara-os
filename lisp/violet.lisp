;;;; violet.lisp: Violet, an IRC client
;;;;
;;;; Violet is an application (lisp/windows.lisp). It connects to one IRC
;;;; server and shows the channels and the private conversations in one
;;;; window. A line that begins with a slash is a command. All other lines
;;;; go to the conversation that the window shows.
;;;;
;;;; TLS protects the connection (CLARA.NET:CONNECT with :SECURE), at the
;;;; port 6697. Violet connects without TLS only to the servers that
;;;; *PLAIN* names, at the port 6667. A password goes only through TLS:
;;;; the password of a server (PASS) and the one of an account (SASL
;;;; PLAIN). You type it in the last row, which shows a star for each
;;;; character, and Violet overwrites the characters when the sign-in ends.
;;;;
;;;; The file has four parts: the lines of IRC, the conversations, the
;;;; connection, and the window. A second thread opens the connection and
;;;; reads the lines of the server. The thread of the window does all the
;;;; rest: it answers the server, and it is the only thread that writes.
;;;;
;;;; This file is not part of the world that the kernel loads. The launcher
;;;; loads it when you pick Violet, and CLARA.WINDOWS:UNLOAD-APPLICATION
;;;; removes it. It also loads under SBCL, where lisp/host/ is the machine.

(defpackage "CLARA.VIOLET"
  (:use "COMMON-LISP")
  (:export "VIOLET" "*NICKNAME*" "*PLAIN*" "*ACCOUNT*" "*ANSWERS*"))
(in-package "CLARA.VIOLET")

;; The nickname that Violet asks a server for.
(defvar *nickname* "clara")

;; The servers that Violet connects to without TLS: a list of names, or T
;; for all servers. Without TLS, each machine on the way can read and
;; change the conversation.
(defvar *plain* nil)

;; The account that Violet signs in to with SASL at each connection, or
;; NIL for none. /connect asks for its password.
(defvar *account* nil)

;; The CTCP requests that Violet answers: "PING", "VERSION" and "TIME" are
;; the ones that it knows. An answer tells the other person something
;; about this machine.
(defvar *answers* (list "PING" "VERSION"))

;; The time in milliseconds that a server can be silent before Violet
;; gives the connection up, and the time of silence after which Violet
;; asks the server for a sign of life.
(defvar *silence* 240000)
(defvar *ask* 90000)

;; The time in milliseconds between two looks for lines of the server.
(defvar *look* 100)

;; The number of lines that a conversation keeps.
(defconstant +kept+ 500)

;;; The lines of IRC
;;;
;;; A line of IRC has a source, a command and parameters:
;;; ":nick!user@host PRIVMSG #channel :the text". The source and the tags
;;; that can come before it are optional. The last parameter can begin
;;; with a colon, and then it is the rest of the line.

;; The parts of LINE: a list of the source or NIL, the command in capital
;; letters, and the list of the parameters. NIL for a line with no command.
(defun parse-line (line)
  (let ((at 0) (end (length line)) (source nil) (words nil))
    (flet ((skip ()
             (loop
               (unless (and (< at end) (char= (char line at) #\Space))
                 (return))
               (setq at (1+ at))))
           (word ()
             (let ((to (or (position #\Space line :start at) end)))
               (prog1 (subseq line at to)
                 (setq at to)))))
      (skip)
      (when (and (< at end) (char= (char line at) #\@)) ; the tags of IRCv3: Violet does not use them
        (word)
        (skip))
      (when (and (< at end) (char= (char line at) #\:))
        (setq source (subseq (word) 1))
        (skip))
      (loop
        (when (>= at end)
          (return))
        (cond ((and words (char= (char line at) #\:))
               (setq words (cons (subseq line (1+ at)) words)
                     at end))
              (t
               (setq words (cons (word) words))))
        (skip))
      (let ((words (reverse words)))
        (and words (list source (string-upcase (car words)) (cdr words)))))))

;; The nickname in a source: "nick!user@host" gives "nick".
(defun nick-of (source)
  (if source
      (subseq source 0 (or (position #\! source) (length source)))
      ""))

;; TEXT with no control characters. IRC clients put such characters into a
;; text for colours and for bold letters. The digits that follow the
;; character for a colour go also. A tab becomes a space.
(defun plain-text (text)
  (let ((out (make-string-output-stream)) (at 0) (end (length text)))
    (flet ((digits ()
             (let ((count 0))
               (loop
                 (unless (and (< count 2) (< at end) (digit-char-p (char text at)))
                   (return count))
                 (setq at (1+ at)
                       count (1+ count))))))
      (loop
        (when (>= at end)
          (return))
        (let* ((character (char text at)) (code (char-code character)))
          (setq at (1+ at))
          (cond ((= code 3)
                 (when (and (> (digits) 0) (< (1+ at) end) (char= (char text at) #\,) (digit-char-p (char text (1+ at))))
                   (setq at (1+ at))
                   (digits)))
                ((= code 9) (write-char #\Space out))
                ((or (< code 32) (= code 127)))
                (t (write-char character out))))))
    (get-output-stream-string out)))

;; The text of a CTCP message, or NIL. CTCP puts the character with the
;; code 1 before a text and after it: "/me" sends such a message.
(defun ctcp-of (text)
  (when (and (> (length text) 1) (= (char-code (char text 0)) 1))
    (subseq text 1 (or (position (code-char 1) text :start 1) (length text)))))

;; The text of an action ("/me"), or NIL.
(defun action-of (text)
  (let ((ctcp (ctcp-of text)))
    (when (and ctcp (>= (length ctcp) 6) (string-equal (subseq ctcp 0 6) "ACTION"))
      (string-left-trim " " (subseq ctcp 6)))))

;; True when NAME is the name of a channel.
(defun channel-p (name)
  (and (> (length name) 0) (find (char name 0) "#&+!") t))

;; A name of the list that the server sends for a channel, with no sign
;; of the person's rank before it.
(defun bare-name (name)
  (string-left-trim "~&@%+" name))

;; The number of bytes of CHARACTER in UTF-8.
(defun bytes-of (character)
  (let ((code (char-code character)))
    (cond ((< code #x80) 1)
          ((< code #x800) 2)
          ((< code #x10000) 3)
          (t 4))))

;; TEXT in pieces of LIMIT bytes at most. A line of IRC has no more than
;; 512 bytes, so a long text goes out as more than one message. A piece
;; ends at a space where it can.
(defun pieces (text limit)
  (let ((pieces nil) (from 0) (end (length text)))
    (loop
      (when (>= from end)
        (return))
      (let ((at from) (bytes 0) (space nil))
        (loop
          (when (>= at end)
            (return))
          (let ((more (bytes-of (char text at))))
            (when (> (+ bytes more) limit)
              (return))
            (when (char= (char text at) #\Space)
              (setq space at))
            (setq bytes (+ bytes more)
                  at (1+ at))))
        (when (and (< at end) space (> space from))
          (setq at space))
        (setq pieces (cons (subseq text from at) pieces)
              from (if (and (< at end) (char= (char text at) #\Space)) (1+ at) at))))
    (reverse pieces)))

;;; The conversations
;;;
;;; A conversation is a channel, a private conversation with one person,
;;; or the messages of the server. The first conversation is the one of
;;; the server, and it has no name.

(defstruct talk
  name            ; the name of the channel, the nickname of the other person, or NIL for the server
  lines           ; the lines, the newest first: (text . kind)
  (count 0)       ; the number of those lines
  members         ; the nicknames of the people in a channel
  listing         ; the names that the server sent of its list of them so far
  topic           ; the topic of a channel, or NIL
  (back 0)        ; the number of rows between the last row of the window and the newest row
  unread)         ; T when a line arrived while the window showed another conversation; :CALLED when the
                  ; line named you or was for you only

;; A connection to a server. The thread that reads it puts what it finds
;; into the inbox of the client.
(defstruct link
  host port secure
  stream          ; the stream of the connection, when it is open
  dropped         ; the client has no more use for the connection
  thread)

(defstruct client
  window
  surface         ; the surface of the window
  font            ; the font: one of CLARA.TYPE:FONT's, or NIL for the letters of the console
  wide high       ; the size of a cell of that font, in pixels
  columns rows    ; the size of the window, in cells
  ink paper       ; the colours of a line and of its background
  accent dim      ; the colour of the rows that frame the window, and the colour of a note
  shown           ; the rows as they were drawn, for each row (text ink paper), or NIL for a row to draw again
  (title "Violet") ; the title of the window
  talks           ; the conversations, the one of the server first
  current         ; the conversation that the window shows
  (entry "")      ; the line that you type
  (cursor 0)      ; the place in that line where a typed character goes
  history         ; the lines that you typed before, the newest first
  recall          ; the place in that list of the line that the entry shows, or NIL
  link            ; the connection, or NIL
  state           ; NIL with no connection, :CONNECTING, :OPEN when the server did not say yet that it knows
                  ; you, :REGISTERED after that
  (nick "")       ; the nickname that the server knows you by
  (wanted "")     ; the nickname that you asked for
  (lock (clara:make-lock "violet"))
  inbox           ; what the reading threads found, the newest first: (link kind text)
  (heard 0)       ; the moment when the server said something last
  asked           ; Violet asked the server for a sign of life, and has no answer yet
  questions       ; the passwords that the last row asks for still: (kind words) for each, the next first
  pending         ; the connection that waits for those answers: (host port account pass secret)
  (hidden (make-string 300 :initial-element #\Space)) ; the characters of the password that you type
  (count 0)       ; the number of those characters
  pass            ; the password of the server, until the connection sends it
  account         ; the account of the sign-in with SASL
  secret          ; the password of that account, until the sign-in ends
  signing         ; T while the sign-in with SASL goes on
  answered        ; the moment of the last answer to a CTCP request, or NIL
  done)           ; the window is to close

(defun server-talk (client)
  (car (client-talks client)))

(defun find-talk (client name)
  (find-if (lambda (talk) (and (talk-name talk) (string-equal (talk-name talk) name)))
           (client-talks client)))

;; The conversation of NAME: the one that there is, or a new one.
(defun open-talk (client name)
  (or (find-talk client name)
      (let ((talk (make-talk :name name)))
        (setf (client-talks client) (append (client-talks client) (list talk)))
        talk)))

;; The window shows TALK from now on.
(defun show-talk (client talk)
  (setf (client-current client) talk
        (talk-unread talk) nil))

;; The time of day as "12:04 ", or an empty text on a machine that does
;; not know the time.
(defun stamp ()
  (or (ignore-errors
        (multiple-value-bind (second minute hour) (get-decoded-time)
          (declare (ignore second))
          (format nil "~2,'0D:~2,'0D " hour minute)))
      ""))

;; TALK has one line more. KIND says how the window shows the line: :SAID
;; for what a person says, :NOTE for what Violet or the server says, and
;; :CALLED for a line that names you. With CALLS, the line is for you only.
(defun add-line (client talk text &optional (kind :note) calls)
  (setf (talk-lines talk) (cons (cons (concatenate 'string (stamp) (plain-text text)) kind) (talk-lines talk))
        (talk-count talk) (1+ (talk-count talk)))
  (when (> (talk-count talk) (+ +kept+ 100))
    (setf (talk-lines talk) (subseq (talk-lines talk) 0 +kept+)
          (talk-count talk) +kept+))
  (unless (eq talk (client-current client))
    (setf (talk-unread talk)
          (if (or calls (eq kind :called) (eq (talk-unread talk) :called)) :called t)))
  text)

;;; The connection

(defun now ()
  (floor (* 1000 (get-internal-real-time)) internal-time-units-per-second))

;; The reading thread found something on LINK.
(defun put (client link kind &optional text)
  (clara:with-lock-held ((client-lock client))
    (setf (client-inbox client) (cons (list link kind text) (client-inbox client)))))

;; All that the reading threads found, the oldest first.
(defun take-all (client)
  (clara:with-lock-held ((client-lock client))
    (prog1 (reverse (client-inbox client))
      (setf (client-inbox client) nil))))

;; The reading thread: it opens the connection of LINK and reads the lines
;; of the server until the connection ends. The connection has the usual
;; time to open (CLARA.NET:*PATIENCE*). After that, the server can be
;; silent for as long as *SILENCE* says. IRC has no rule for the
;; encoding of a line: a line that is not UTF-8 comes as Latin-1, where
;; each byte is one character (CLARA.NET:*LATIN-1*).
(defun read-link (client link)
  (handler-case
      (let ((stream (clara.net:connect (link-host link) (link-port link) :secure (link-secure link))))
        (setf (link-stream link) stream)
        (cond ((link-dropped link)
               (ignore-errors (close stream)))
              (t
               (put client link :open)
               (let ((clara.net:*patience* *silence*) (clara.net:*latin-1* t))
                 (loop
                   (let ((line (read-line stream nil nil)))
                     (cond ((null line)
                            (put client link :end)
                            (return))
                           (t (put client link :line line)))))))))
    (serious-condition (condition)
      (put client link :lost (format nil "~A" condition)))))

;; STRING, when there is one, has spaces in the place of its characters:
;; a password is not in it any more.
(defun wipe (string)
  (when (stringp string)
    (fill string #\Space))
  nil)

;; Violet has no more use for the passwords of the connection.
(defun forget-secrets (client)
  (wipe (client-pass client))
  (wipe (client-secret client))
  (setf (client-pass client) nil
        (client-secret client) nil
        (client-signing client) nil))

;; The connection is of no more use: its stream closes. A thread of its
;; own does that, because the close of a TLS connection waits for the
;; server, and a server that went away makes that wait long.
(defun drop-link (client)
  (let ((link (client-link client)))
    (when link
      (forget-secrets client)
      (setf (link-dropped link) t
            (client-link client) nil
            (client-state client) nil
            (client-asked client) nil)
      (let ((stream (link-stream link)))
        (when stream
          (clara::%own-thread (lambda () (ignore-errors (close stream))) :name "Violet closes"))))))

;; The connection ended, and WORDS say why.
(defun lost (client words)
  (drop-link client)
  (dolist (talk (client-talks client))
    (setf (talk-members talk) nil
          (talk-listing talk) nil))
  (add-line client (server-talk client) (concatenate 'string "the connection ended: " words))
  (unless (eq (client-current client) (server-talk client))
    (add-line client (client-current client) (concatenate 'string "the connection ended: " words))))

;; A line goes to the server. True when the connection took it. With
;; SECRET, the line has a password in it: the line and the copies that
;; are made of it here are wiped after that, and TLS and the network
;; write zeros over their own copies (CLARA.NET:*SECRET*).
(defun send (client line &optional secret)
  (let* ((link (client-link client)) (stream (and link (link-stream link))) (clean nil) (out nil))
    (unwind-protect
         (when stream
           (setq clean (remove-if (lambda (character)
                                    (and (< (char-code character) 32) (/= (char-code character) 1)))
                                  line)
                 out (concatenate 'string clean (string (code-char 13)) (string (code-char 10))))
           (handler-case
               (progn
                 (let ((clara.net:*secret* secret))
                   (write-string out stream))
                 t)
             (serious-condition (condition)
               (lost client (format nil "~A" condition))
               nil)))
      (when secret
        (wipe line)
        (wipe clean)
        (wipe out)))))

(defun plain-p (host)
  (or (eq *plain* t)
      (and (listp *plain*) (member host *plain* :test #'string-equal) t)))

;; Violet connects to the server HOST: with TLS at the port 6697, or
;; without TLS at the port 6667 when *PLAIN* names the server. PORT is a
;; different port. PASS is the password of the server, and SECRET the
;; password of ACCOUNT, for the sign-in with SASL: each is a string or
;; NIL, and Violet wipes it when it has no more use for it.
(defun connect (client host port &optional pass account secret)
  (when (client-link client)
    (send client "QUIT :Violet, the IRC client of ClaraOS")
    (drop-link client))
  (let* ((plain (plain-p host)) (port (or port (if plain 6667 6697)))
         (link (make-link :host host :port port :secure (not plain))))
    (when plain
      ;; a password goes only through TLS: the command refused it already
      (setq pass (wipe pass)
            secret (wipe secret)))
    (setf (client-link client) link
          (client-state client) :connecting
          (client-nick client) (client-wanted client)
          (client-pass client) pass
          (client-account client) account
          (client-secret client) secret
          (client-signing client) nil)
    (add-line client (server-talk client)
              (format nil "Violet connects to ~A at the port ~D, ~A" host port
                      (if plain "without TLS: each machine on the way can read the conversation" "with TLS")))
    (setf (link-thread link) (clara::%own-thread (lambda () (read-link client link)) :name "Violet reads"))
    link))

;;; What the server says

;; The people of a channel, for the line that lists them.
(defun people (names)
  (let ((count (length names)))
    (format nil "~D ~A here: ~{~A~^ ~}~A" count (if (= count 1) "person is" "people are")
            (if (> count 60) (subseq names 0 60) names)
            (if (> count 60) (format nil " and ~D more" (- count 60)) ""))))

(defun remove-member (talk nick)
  (setf (talk-members talk) (remove nick (talk-members talk) :test #'string-equal)))

(defun add-member (talk nick)
  (unless (member nick (talk-members talk) :test #'string-equal)
    (setf (talk-members talk) (sort (cons nick (copy-list (talk-members talk))) #'string-lessp))))

;; The names of one line of the server's list of a channel.
(defun parse-names (text)
  (let ((names nil) (at 0) (end (length text)))
    (loop
      (when (>= at end)
        (return))
      (let ((to (or (position #\Space text :start at) end)))
        (when (> to at)
          (let ((name (bare-name (subseq text at to))))
            (when (> (length name) 0)
              (setq names (cons name names)))))
        (setq at (1+ to))))
    (reverse names)))

;;; The sign-in
;;;
;;; With a password of the server, the first line to the server is PASS.
;;; With an account, Violet asks for SASL before NICK and USER (CAP REQ),
;;; and the server waits for CAP END before it says that it knows you.
;;; SASL PLAIN sends the account twice and the password, each after a
;;; byte 0, in Base64.

;; The bytes of TEXT in UTF-8, in a vector.
(defun octets (text)
  (let ((count 0))
    (dotimes (i (length text))
      (setq count (+ count (bytes-of (char text i)))))
    (let ((bytes (make-array count)) (at 0))
      (flet ((out (byte)
               (setf (aref bytes at) byte)
               (setq at (1+ at))))
        (dotimes (i (length text))
          (let ((code (char-code (char text i))))
            (cond ((< code #x80) (out code))
                  ((< code #x800)
                   (out (logior #xc0 (ash code -6))))
                  ((< code #x10000)
                   (out (logior #xe0 (ash code -12)))
                   (out (logior #x80 (logand (ash code -6) #x3f))))
                  (t
                   (out (logior #xf0 (ash code -18)))
                   (out (logior #x80 (logand (ash code -12) #x3f)))
                   (out (logior #x80 (logand (ash code -6) #x3f)))))
            (when (>= code #x80)
              (out (logior #x80 (logand code #x3f)))))))
      bytes)))

;; BYTES, a vector, in Base64.
(defun base64 (bytes)
  (let* ((letters "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
         (count (length bytes))
         (out (make-string (* 4 (floor (+ count 2) 3)) :initial-element #\=))
         (at 0) (from 0))
    (loop
      (when (>= from count)
        (return))
      (let* ((left (- count from))
             (number (logior (ash (aref bytes from) 16)
                             (if (> left 1) (ash (aref bytes (+ from 1)) 8) 0)
                             (if (> left 2) (aref bytes (+ from 2)) 0))))
        (setf (char out at) (char letters (logand (ash number -18) 63))
              (char out (+ at 1)) (char letters (logand (ash number -12) 63)))
        (when (> left 1)
          (setf (char out (+ at 2)) (char letters (logand (ash number -6) 63))))
        (when (> left 2)
          (setf (char out (+ at 3)) (char letters (logand number 63))))
        (setq at (+ at 4)
              from (+ from 3))))
    out))

;; The sign-in with SASL ends: Violet tells the server so, and forgets the
;; password. With WORDS, the sign-in failed, and the conversation of the
;; server says why.
(defun end-sign-in (client &optional words)
  (when words
    (add-line client (server-talk client) (concatenate 'string words ": Violet goes on without the sign-in")))
  (wipe (client-secret client))
  (setf (client-secret client) nil
        (client-signing client) nil)
  (send client "CAP END"))

;; The server asks for the account and its password: they go in lines of
;; 400 characters at most, and a line of exactly 400 has "+" after it.
(defun send-secret (client)
  (let* ((account (client-account client)) (zero (string (code-char 0)))
         (whole (concatenate 'string account zero account zero (client-secret client)))
         (bytes (octets whole)) (text (base64 bytes)) (from 0) (end (length text)))
    (wipe whole)
    (fill bytes 0)
    (wipe (client-secret client))
    (setf (client-secret client) nil)
    (loop
      (let* ((to (min end (+ from 400))) (piece (subseq text from to)))
        (send client (concatenate 'string "AUTHENTICATE " piece) t)
        (wipe piece)
        (setq from to)
        (when (>= from end)
          (when (= (length piece) 400)
            (send client "AUTHENTICATE +"))
          (return))))
    (wipe text)))

;; The answer to a CTCP REQUEST of NICK, when *ANSWERS* names the request
;; and Violet knows it: a NOTICE. True when the request is one to answer,
;; also when Violet does not answer it, because it answered one less than
;; a second ago.
(defun answer-ctcp (client nick request)
  (multiple-value-bind (name argument) (first-word request)
    (let ((name (string-upcase name)) (now (now)))
      (when (and (listp *answers*) (member name *answers* :test #'string-equal)
                 (member name '("PING" "VERSION" "TIME") :test #'string=))
        (when (or (null (client-answered client)) (>= (- now (client-answered client)) 1000))
          (let ((answer (cond ((string= name "VERSION")
                               (concatenate 'string "Violet on ClaraOS " (lisp-implementation-version)))
                              ((string= name "PING") argument)
                              (t (ignore-errors
                                   (multiple-value-bind (second minute hour day month year) (get-decoded-time)
                                     (format nil "~D-~2,'0D-~2,'0D ~2,'0D:~2,'0D:~2,'0D" year month day hour minute second)))))))
            (when answer
              (setf (client-answered client) now)
              (send client (format nil "NOTICE ~A :~C~A~A~C" nick (code-char 1) name
                                   (if (> (length answer) 0) (concatenate 'string " " answer) "") (code-char 1))))))
        t))))

;; A message of a person arrived for TARGET: a channel, or you.
(defun heard-message (client nick target text notice)
  (let ((own (client-nick client)) (action (action-of text)) (private (not (channel-p target))))
    (cond ((and (ctcp-of text) (not action))
           ;; A request of another program to this one, which opens no conversation: Violet answers the ones
           ;; of *ANSWERS*. A notice is an answer, and gets none.
           (unless (and (not notice) (answer-ctcp client nick (ctcp-of text)))
             (add-line client (server-talk client) (format nil "~A sent a CTCP message: ~A" nick (ctcp-of text)))))
          (t
           (let ((talk (cond ((not private) (open-talk client target))
                             ;; A notice opens no conversation: the services of a server answer with notices.
                             (notice (or (find-talk client nick) (server-talk client)))
                             (t (open-talk client nick))))
                 (called (and (not private) (> (length own) 0) (search own text :test #'char-equal))))
             (add-line client talk
                       (cond (action (format nil "* ~A ~A" nick action))
                             (notice (format nil "-~A- ~A" nick text))
                             (t (format nil "<~A> ~A" nick text)))
                       (if called :called :said)
                       (and private (not (eq talk (server-talk client))))))))))

;; A line of the server arrived.
(defun heard (client line)
  (setf (client-heard client) (now)
        (client-asked client) nil)
  (let ((message (parse-line line)))
    (when message
      (let* ((source (first message)) (command (second message)) (parameters (third message))
             (nick (nick-of source)) (server (server-talk client))
             (own (string-equal nick (client-nick client))))
        (flet ((arg (n) (or (nth n parameters) "")))
          (cond ((string= command "PING")
                 (send client (format nil "PONG :~A" (arg 0))))
                ((string= command "PONG"))
                ((or (string= command "PRIVMSG") (string= command "NOTICE"))
                 (if (or (null source) (not (find #\! source)))
                     ;; the server itself speaks
                     (add-line client server (arg 1))
                     (heard-message client nick (arg 0) (arg 1) (string= command "NOTICE"))))
                ((string= command "JOIN")
                 (let ((talk (open-talk client (arg 0))))
                   (cond (own
                          (setf (talk-members talk) nil)
                          (show-talk client talk)
                          (add-line client talk (format nil "you joined ~A" (arg 0))))
                         (t
                          (add-member talk nick)
                          (add-line client talk (format nil "~A joined" nick))))))
                ((string= command "PART")
                 (let ((talk (find-talk client (arg 0))))
                   (when talk
                     (cond (own
                            (setf (talk-members talk) nil)
                            (add-line client talk (format nil "you left ~A" (arg 0))))
                           (t
                            (remove-member talk nick)
                            (add-line client talk (format nil "~A left~A" nick
                                                          (if (nth 1 parameters) (format nil " (~A)" (arg 1)) ""))))))))
                ((string= command "KICK")
                 (let ((talk (find-talk client (arg 0))))
                   (when talk
                     (remove-member talk (arg 1))
                     (when (string-equal (arg 1) (client-nick client))
                       (setf (talk-members talk) nil))
                     (add-line client talk (format nil "~A removed ~A from ~A~A" nick (arg 1) (arg 0)
                                                   (if (nth 2 parameters) (format nil " (~A)" (arg 2)) ""))
                               :note (string-equal (arg 1) (client-nick client))))))
                ((string= command "QUIT")
                 (dolist (talk (client-talks client))
                   (when (and (talk-name talk)
                              (or (member nick (talk-members talk) :test #'string-equal)
                                  (string-equal nick (talk-name talk))))
                     (remove-member talk nick)
                     (add-line client talk (format nil "~A went away~A" nick
                                                   (if (nth 0 parameters) (format nil " (~A)" (arg 0)) ""))))))
                ((string= command "NICK")
                 (let ((new (arg 0)))
                   (when own
                     (setf (client-nick client) new)
                     (add-line client server (format nil "your nickname is ~A now" new)))
                   (dolist (talk (client-talks client))
                     (cond ((null (talk-name talk)))
                           ((member nick (talk-members talk) :test #'string-equal)
                            (remove-member talk nick)
                            (add-member talk new)
                            (add-line client talk (if own
                                                      (format nil "your nickname is ~A now" new)
                                                      (format nil "~A has the nickname ~A now" nick new))))
                           ((and (string-equal nick (talk-name talk)) (not (find-talk client new)))
                            (setf (talk-name talk) new)
                            (add-line client talk (format nil "~A has the nickname ~A now" nick new)))))))
                ((string= command "TOPIC")
                 (let ((talk (find-talk client (arg 0))))
                   (when talk
                     (setf (talk-topic talk) (plain-text (arg 1)))
                     (add-line client talk (format nil "~A set the topic: ~A" nick (arg 1))))))
                ((string= command "MODE")
                 (add-line client (or (find-talk client (arg 0)) server)
                           (format nil "~A set the mode~{ ~A~}" (if (> (length nick) 0) nick "the server") (cdr parameters))))
                ((string= command "ERROR")
                 (add-line client server (format nil "the server says: ~A" (arg 0))))
                ;; the sign-in with SASL
                ((and (string= command "CAP") (client-signing client) (string-equal (arg 1) "ACK")
                      (search "sasl" (arg 2) :test #'char-equal))
                 (send client "AUTHENTICATE PLAIN"))
                ((and (string= command "CAP") (client-signing client) (string-equal (arg 1) "NAK"))
                 (end-sign-in client "the server does not sign in with SASL"))
                ((and (string= command "AUTHENTICATE") (client-signing client))
                 (when (and (string= (arg 0) "+") (client-secret client))
                   (send-secret client)))
                ((and (string= command "903") (client-signing client))
                 (add-line client server (format nil "~{~A~^ ~}" (cdr parameters)))
                 (end-sign-in client))
                ((and (member command '("904" "905" "906" "907" "908") :test #'string=) (client-signing client))
                 (end-sign-in client (format nil "the sign-in with SASL failed (~{~A~^ ~})" (cdr parameters))))
                ((string= command "001")
                 (when (client-signing client)
                   ;; a server that does not know CAP does not wait for the sign-in
                   (add-line client server "the server did not answer the sign-in with SASL: Violet goes on without it")
                   (wipe (client-secret client))
                   (setf (client-secret client) nil
                         (client-signing client) nil))
                 (setf (client-state client) :registered)
                 (when (> (length (arg 0)) 0)
                   (setf (client-nick client) (arg 0)))
                 (add-line client server (arg 1)))
                ((string= command "332")
                 (let ((talk (find-talk client (arg 1))))
                   (when talk
                     (setf (talk-topic talk) (plain-text (arg 2)))
                     (add-line client talk (format nil "the topic is: ~A" (arg 2))))))
                ((string= command "333"))
                ((string= command "353")
                 (let ((talk (find-talk client (arg 2))))
                   (when talk
                     (dolist (name (parse-names (arg 3)))
                       (setf (talk-listing talk) (cons name (talk-listing talk)))))))
                ((string= command "366")
                 (let ((talk (find-talk client (arg 1))))
                   (when talk
                     (setf (talk-members talk) (sort (talk-listing talk) #'string-lessp)
                           (talk-listing talk) nil)
                     (add-line client talk (people (talk-members talk))))))
                ((and (string= command "433") (not (eq (client-state client) :registered)))
                 ;; the nickname is in use: Violet asks for the same with a line after it, three times at most
                 (let ((next (concatenate 'string (client-nick client) "_")))
                   (cond ((> (length next) (+ (length (client-wanted client)) 3))
                          (add-line client server
                                    (format nil "the nickname ~A is in use: /nick NAME asks for a different nickname"
                                            (client-wanted client))))
                         (t
                          (add-line client server (format nil "the nickname ~A is in use: Violet asks for ~A"
                                                          (client-nick client) next))
                          (setf (client-nick client) next)
                          (send client (concatenate 'string "NICK " next))))))
                ((and (= (length command) 3) (every #'digit-char-p command))
                 ;; All other numbers: the words of the server. The numbers from 400 are errors, and the
                 ;; window shows them where you are.
                 (let ((words (format nil "~{~A~^ ~}" (cdr parameters))))
                   (add-line client server words)
                   (when (and (char>= (char command 0) #\4) (not (eq (client-current client) server)))
                     (add-line client (client-current client) words))))
                (t
                 (add-line client server (format nil "~A~{ ~A~}" command parameters)))))))))

;; What the reading threads found goes to the conversations. The lines of
;; a connection that the client dropped go nowhere.
(defun attend (client)
  (dolist (item (take-all client))
    (when (eq (first item) (client-link client))
      (case (second item)
        (:open
         (setf (client-state client) :open
               (client-heard client) (now))
         (add-line client (server-talk client) "the connection is open")
         (let ((pass (client-pass client)))
           (when pass
             (setf (client-pass client) nil)
             (send client (concatenate 'string
                                       (if (or (find #\Space pass) (and (> (length pass) 0) (char= (char pass 0) #\:)))
                                           "PASS :"
                                           "PASS ")
                                       pass)
                   t)
             (wipe pass)))
         (when (client-secret client)
           (setf (client-signing client) t)
           (send client "CAP REQ :sasl"))
         (send client (concatenate 'string "NICK " (client-nick client)))
         (send client (format nil "USER ~A 0 * :~A" (client-nick client) (client-nick client))))
        (:line (heard client (third item)))
        (:end (lost client "the server closed it"))
        (:lost (lost client (third item)))))))

;; A server that was silent for a long time gets a question: its answer
;; shows that the connection is alive. The reading thread gives the
;; connection up when no answer comes (*SILENCE*).
(defun keep-alive (client)
  (when (and (member (client-state client) '(:open :registered))
             (not (client-asked client))
             (> (- (now) (client-heard client)) *ask*))
    (setf (client-asked client) t)
    (send client "PING :violet")))

;;; What you type

(defvar *help*
  '("A line that begins with a slash is a command. All other lines go to the conversation that the window shows."
    "/connect SERVER [PORT]  connects to a server, with TLS"
    "/connect -p SERVER      asks for the password of the server first"
    "/account [NAME]         signs in to that account with SASL at each /connect, or to none"
    "/nick NAME              asks for a different nickname"
    "/join CHANNEL [KEY]     joins a channel"
    "/part [CHANNEL] [TEXT]  leaves a channel"
    "/msg NAME TEXT          sends a text to a person or to a channel"
    "/query NAME [TEXT]      opens a private conversation with a person"
    "/me TEXT                says what you do"
    "/topic [TEXT]           shows the topic of the channel, or sets it"
    "/names                  lists the people of the channel"
    "/close                  closes the conversation that the window shows"
    "/quit [TEXT]            leaves the server"
    "/raw LINE               sends a line of IRC as it is"
    "Ctrl-N and Ctrl-P go to the next conversation and to the one before. Page Up and Page Down move through the lines."
    "Left, Right, Home and End move the cursor in the line that you type, and Delete removes the character at it."
    "Tab completes a nickname. The Up and Down arrows bring back the lines that you typed. Ctrl-Q closes Violet."))

;; The first word of TEXT, and the rest with no spaces before it.
(defun first-word (text)
  (let* ((text (string-left-trim " " text)) (space (position #\Space text)))
    (values (subseq text 0 space)
            (if space (string-left-trim " " (subseq text space)) ""))))

;; True when the server knows you. If not, the conversation says why the
;; command did nothing.
(defun connected (client)
  (or (eq (client-state client) :registered)
      (progn
        (add-line client (client-current client)
                  (if (client-state client)
                      "the server did not say yet that it knows you: try again in a moment"
                      "Violet is not connected: /connect SERVER connects to a server"))
        nil)))

;; TEXT goes to TARGET, a channel or a person, and into its conversation.
;; With ACTION, the text says what you do ("/me").
(defun say-to (client target text &optional action)
  (when (connected client)
    (let ((talk (open-talk client target)))
      (dolist (piece (pieces text (max 100 (- 380 (length target)))))
        (when (send client (if action
                               (format nil "PRIVMSG ~A :~CACTION ~A~C" target (code-char 1) piece (code-char 1))
                               (format nil "PRIVMSG ~A :~A" target piece)))
          (add-line client talk (if action
                                    (format nil "* ~A ~A" (client-nick client) piece)
                                    (format nil "<~A> ~A" (client-nick client) piece))
                    :said)))
      talk)))

;; The conversation that the window shows, when it is a channel or a
;; private conversation. If it is the conversation of the server, the
;; conversation says what to do, and the answer is NIL.
(defun current-name (client)
  (or (talk-name (client-current client))
      (progn
        (add-line client (client-current client)
                  "this is the conversation with the server: /join CHANNEL joins a channel, and /msg NAME TEXT writes to a person")
        nil)))

(defun command (client name rest)
  (let ((talk (client-current client)))
    (multiple-value-bind (word more) (first-word rest)
      (cond ((string= name "connect")
             (multiple-value-bind (word more) (if (string= word "-p") (first-word more) (values word more))
               (let* ((pass (string= (first-word rest) "-p"))
                      (colon (position #\: word))
                      (host (subseq word 0 colon))
                      (text (cond (colon (subseq word (1+ colon)))
                                  ((> (length more) 0) (first-word more))))
                      (port (and text (ignore-errors (parse-integer text)))))
                 (cond ((= (length host) 0)
                        (add-line client talk "/connect SERVER [PORT] connects to a server: /connect irc.libera.chat"))
                       ((and text (not (and port (< 0 port 65536))))
                        (add-line client talk (format nil "~A is not a port: a port is a number from 1 to 65535" text)))
                       ((and (plain-p host) pass)
                        (add-line client talk (format nil "Violet sends a password only through TLS, and *plain* names ~A: /connect without -p connects"
                                                      host)))
                       ((and (plain-p host) (stringp *account*))
                        (add-line client talk (format nil "Violet sends a password only through TLS, and *plain* names ~A: /account clears the account"
                                                      host)))
                       (t
                        (show-talk client (server-talk client))
                        (prepare client host port pass))))))
            ((string= name "account")
             (cond ((= (length word) 0)
                    (setq *account* nil)
                    (add-line client talk "there is no account now: /connect does not sign in with SASL"))
                   (t
                    (setq *account* word)
                    (add-line client talk (format nil "the account is ~A now: /connect asks for its password, and signs in with SASL"
                                                  word)))))
            ((string= name "nick")
             (cond ((= (length word) 0)
                    (add-line client talk (format nil "your nickname is ~A: /nick NAME asks for a different nickname"
                                                  (if (client-state client) (client-nick client) (client-wanted client)))))
                   ((client-state client)
                    (unless (eq (client-state client) :registered)
                      (setf (client-nick client) word))
                    (setf (client-wanted client) word)
                    (send client (concatenate 'string "NICK " word)))
                   (t
                    (setf (client-wanted client) word)
                    (add-line client talk (format nil "your nickname is ~A for the next connection" word)))))
            ((string= name "join")
             (cond ((= (length word) 0)
                    (add-line client talk "/join CHANNEL [KEY] joins a channel: /join #lisp"))
                   ((connected client)
                    (send client (format nil "JOIN ~A~A~A" (if (channel-p word) "" "#") word
                                         (if (> (length more) 0) (concatenate 'string " " more) ""))))))
            ((string= name "part")
             (let* ((named (channel-p word))
                    (channel (if named word (talk-name talk)))
                    (text (if named more rest)))
               (cond ((not (and channel (channel-p channel)))
                      (add-line client talk "/part [CHANNEL] [TEXT] leaves a channel, and this conversation is not a channel"))
                     ((connected client)
                      (send client (format nil "PART ~A~A" channel
                                           (if (> (length text) 0) (concatenate 'string " :" text) "")))))))
            ((string= name "msg")
             (if (or (= (length word) 0) (= (length more) 0))
                 (add-line client talk "/msg NAME TEXT sends a text to a person or to a channel")
                 (say-to client word more)))
            ((string= name "query")
             (cond ((or (= (length word) 0) (channel-p word))
                    (add-line client talk "/query NAME [TEXT] opens a private conversation with a person"))
                   (t
                    (show-talk client (open-talk client word))
                    (when (> (length more) 0)
                      (say-to client word more)))))
            ((string= name "me")
             (let ((target (current-name client)))
               (when (and target (> (length rest) 0))
                 (say-to client target rest t))))
            ((string= name "topic")
             (let ((target (current-name client)))
               (cond ((null target))
                     ((not (channel-p target))
                      (add-line client talk "a private conversation has no topic"))
                     ((connected client)
                      (send client (format nil "TOPIC ~A~A" target
                                           (if (> (length rest) 0) (concatenate 'string " :" rest) "")))))))
            ((string= name "names")
             (let ((target (current-name client)))
               (cond ((null target))
                     ((not (channel-p target))
                      (add-line client talk "a private conversation has two people: you and the other person"))
                     ((connected client)
                      (send client (concatenate 'string "NAMES " target))))))
            ((string= name "close")
             (cond ((null (talk-name talk))
                    (add-line client talk "the conversation with the server stays: /quit leaves the server"))
                   (t
                    (when (and (channel-p (talk-name talk)) (talk-members talk) (eq (client-state client) :registered))
                      (send client (concatenate 'string "PART " (talk-name talk))))
                    (let ((before (or (car (last (ldiff (client-talks client) (member talk (client-talks client)))))
                                      (server-talk client))))
                      (setf (client-talks client) (remove talk (client-talks client)))
                      (show-talk client before)))))
            ((string= name "quit")
             (cond ((null (client-link client))
                    (add-line client talk "Violet is not connected"))
                   (t
                    (let ((host (link-host (client-link client))))
                      (send client (concatenate 'string "QUIT :" (if (> (length rest) 0) rest "Violet, the IRC client of ClaraOS")))
                      (drop-link client)
                      (dolist (other (client-talks client))
                        (setf (talk-members other) nil))
                      (add-line client (server-talk client) (format nil "you left ~A" host))))))
            ((string= name "raw")
             (when (and (> (length rest) 0) (client-link client))
               (send client rest)))
            ((string= name "help")
             (dolist (line *help*)
               (add-line client talk line)))
            (t
             (add-line client talk (format nil "there is no command /~A: /help lists the commands" name)))))))

;; Violet connects to HOST at PORT after the last row asked for the
;; passwords: the one of the server when PASS is true, and the one of
;; *ACCOUNT* when there is an account.
(defun prepare (client host port pass)
  (let ((account (and (stringp *account*) (> (length *account*) 0) *account*)) (questions nil))
    (when account
      (setq questions (list (list :secret (format nil "the password of the account ~A: " account)))))
    (when pass
      (setq questions (cons (list :pass (format nil "the password of the server ~A: " host)) questions)))
    (if questions
        (setf (client-questions client) questions
              (client-pending client) (list host port account nil nil))
        (connect client host port))))

;; You pressed Enter after a password. With no more questions, Violet
;; connects.
(defun password-typed (client)
  (let* ((count (client-count client)) (answer (and (> count 0) (subseq (client-hidden client) 0 count)))
         (question (pop (client-questions client))) (pending (client-pending client)))
    (wipe (client-hidden client))
    (setf (client-count client) 0)
    (cond ((eq (car question) :pass)
           (if answer
               (setf (nth 3 pending) answer)
               (add-line client (server-talk client) "with no password, Violet sends none to the server")))
          (answer
           (setf (nth 4 pending) answer))
          (t
           (setf (nth 2 pending) nil)
           (add-line client (server-talk client) "with no password, Violet connects without the sign-in with SASL")))
    (unless (client-questions client)
      (setf (client-pending client) nil)
      (connect client (nth 0 pending) (nth 1 pending) (nth 3 pending) (and (nth 4 pending) (nth 2 pending)) (nth 4 pending)))))

;; You typed TEXT and pressed Enter.
(defun submit (client text)
  (cond ((= (length (string-trim " " text)) 0))
        ((and (char= (char text 0) #\/) (not (and (> (length text) 1) (char= (char text 1) #\/))))
         (multiple-value-bind (name rest) (first-word (subseq text 1))
           (command client (string-downcase name) rest)))
        (t
         ;; two slashes begin a text that begins with one slash
         (let ((target (current-name client)))
           (when target
             (say-to client target (if (char= (char text 0) #\/) (subseq text 1) text)))))))

;;; The window
;;;
;;; The window is a grid of cells. The first row names the conversation
;;; and its topic. The row before the last lists all conversations: the
;;; one that the window shows is in brackets, a star marks a conversation
;;; with new lines, and an exclamation mark one with a line for you. The
;;; last row is the line that you type, with a block at the cursor. While
;;; Violet asks for a password, the last row has the question and a star
;;; for each character that you typed.

;; STRING, cut or made longer with spaces: WIDTH characters exactly.
(defun fit (string width)
  (if (>= (length string) width)
      (subseq string 0 width)
      (concatenate 'string string (make-string (- width (length string)) :initial-element #\Space))))

;; TEXT in rows of WIDTH cells at most. A row ends at a space where it
;; can. The rows after the first begin below the text of the first, after
;; the time.
(defun wrap (text width)
  (let* ((rows nil) (indent (if (> width 24) 6 0)) (margin (make-string indent :initial-element #\Space)) (first t))
    (loop
      (let ((room (if first width (- width indent))))
        (when (<= (length text) room)
          (when (or first (> (length text) 0))
            (setq rows (cons (if first text (concatenate 'string margin text)) rows)))
          (return))
        (let* ((space (position #\Space text :end (1+ room) :from-end t))
               (cut (if (and space (> space 0)) space room))
               (piece (subseq text 0 cut)))
          (setq rows (cons (if first piece (concatenate 'string margin piece)) rows)
                text (string-left-trim " " (subseq text cut))
                first nil))))
    (reverse rows)))

;; The number of rows that show lines of a conversation.
(defun area (client)
  (max 1 (- (client-rows client) 3)))

;; The rows of TALK that the window shows, the first row first: each is
;; (text . kind). A window that is further back than the first line of the
;; conversation comes down to it.
(defun visible (client talk)
  (let* ((room (area client)) (wanted (+ room (talk-back talk))) (rows nil) (count 0))
    (dolist (line (talk-lines talk))
      (when (>= count wanted)
        (return))
      (dolist (row (reverse (wrap (car line) (client-columns client))))
        (setq rows (cons (cons row (cdr line)) rows)
              count (1+ count))))
    (when (< count wanted)
      (setf (talk-back talk) (max 0 (- count room))))
    (let* ((end (- count (talk-back talk))) (start (max 0 (- end room))))
      (subseq rows start end))))

;; The first row: the conversation and its topic.
(defun head (client)
  (let* ((talk (client-current client)) (link (client-link client)))
    (concatenate 'string " "
                 (cond ((talk-name talk))
                       (link (link-host link))
                       (t "Violet"))
                 (cond ((talk-topic talk) (concatenate 'string ": " (talk-topic talk)))
                       ((talk-name talk) "")
                       ((eq (client-state client) :registered) (concatenate 'string ": you are " (client-nick client)))
                       ((client-state client) ": connecting")
                       (t ": not connected")))))

;; The row that lists the conversations.
(defun status (client)
  (let ((out (make-string-output-stream)) (number 0))
    (dolist (talk (client-talks client))
      (setq number (1+ number))
      (let ((name (format nil "~D ~A~A" number (or (talk-name talk) "server")
                          (case (talk-unread talk) (:called "!") ((nil) "") (t "*")))))
        (if (eq talk (client-current client))
            (format out "[~A]" name)
            (format out " ~A " name))))
    (when (> (talk-back (client-current client)) 0)
      (format out "  (~D rows back)" (talk-back (client-current client))))
    (get-output-stream-string out)))

;; The title of the window: "Violet", and after it the conversation that
;; the window shows, or the server.
(defun title (client)
  (let* ((talk (client-current client)) (link (client-link client))
         (name (or (talk-name talk) (and link (link-host link)))))
    (if name (concatenate 'string "Violet - " name) "Violet")))

;; The text of the last row, and the column of the cursor in it. A line
;; that is longer than the row shows the part around the cursor.
(defun entry-row (client)
  (let ((columns (client-columns client)))
    (if (client-questions client)
        (let* ((text (concatenate 'string (second (car (client-questions client)))
                                  (make-string (client-count client) :initial-element #\*)))
               (start (max 0 (- (length text) (- columns 1)))))
          (values (subseq text start) (- (length text) start)))
        (let* ((entry (client-entry client)) (cursor (min (client-cursor client) (length entry)))
               (start (max 0 (- cursor (- columns 3)))))
          (values (concatenate 'string "> " (subseq entry start (min (length entry) (+ start columns -2))))
                  (+ 2 (- cursor start)))))))

;; The window shows what there is to show now. Only the rows that changed
;; are drawn.
(defun render (client)
  (let* ((rows (client-rows client)) (columns (client-columns client)) (surface (client-surface client))
         (shown (client-shown client)) (font (client-font client)) (high (client-high client))
         (ink (client-ink client)) (paper (client-paper client)) (talk (client-current client))
         (drawn nil))
    (let ((title (title client)))
      (unless (string= title (client-title client))
        (setf (client-title client) title)
        (clara.windows:rename-window (client-window client) title)))
    (flet ((draw (r text ink paper &optional at)
             (let ((row (list text ink paper at)))
               (unless (equal (svref shown r) row)
                 (clara.draw:draw-cells surface 0 (* r high) (fit text columns) ink paper font)
                 (setf (svref shown r) row
                       drawn t)
                 t))))
      (draw 0 (head client) paper (client-accent client))
      (let ((lines (visible client talk)))
        (dotimes (i (area client))
          (let ((line (car lines)))
            (draw (1+ i) (if line (car line) "")
                  (case (cdr line)
                    (:note (client-dim client))
                    (:called (client-accent client))
                    (t ink))
                  paper)
            (setq lines (cdr lines)))))
      (when (>= rows 3)
        (draw (- rows 2) (status client) paper ink))
      ;; The line that you type, with a block at the cursor: the character there, the other way round.
      (multiple-value-bind (text at) (entry-row client)
        (when (draw (- rows 1) text ink paper at)
          (clara.draw:draw-cells surface (* at (client-wide client)) (* (- rows 1) high)
                                 (if (< at (length text)) (string (char text at)) " ")
                                 paper (client-accent client) font))))
    (when drawn
      (clara.windows:show (client-window client)))
    drawn))

;; Tab: the word before the cursor becomes the nickname that begins with
;; it. With more than one such nickname, the word becomes the letters that
;; they all begin with.
(defun complete (client)
  (let* ((whole (client-entry client)) (talk (client-current client)) (cursor (min (client-cursor client) (length whole)))
         (entry (subseq whole 0 cursor)) (after (subseq whole cursor))
         (space (position #\Space entry :from-end t)) (start (if space (1+ space) 0))
         (word (subseq entry start))
         (names (or (talk-members talk) (and (talk-name talk) (list (talk-name talk)))))
         (found (and (> (length word) 0)
                     (remove-if-not (lambda (name)
                                      (and (>= (length name) (length word))
                                           (string-equal word (subseq name 0 (length word)))))
                                    names))))
    (flet ((becomes (text)
             (setf (client-entry client) (concatenate 'string text after)
                   (client-cursor client) (length text))))
      (cond ((null found))
            ((null (cdr found))
             (becomes (concatenate 'string (subseq entry 0 start) (car found) (if (= start 0) ": " " "))))
            (t
             (let ((common (car found)))
               (dolist (name (cdr found))
                 (let ((same (mismatch common name :test #'char-equal)))
                   (when same
                     (setq common (subseq common 0 same)))))
               (when (> (length common) (length word))
                 (becomes (concatenate 'string (subseq entry 0 start) common)))))))))

;; The window shows the conversation that is STEP places after the one
;; that it shows, and the first after the last.
(defun switch (client step)
  (let* ((talks (client-talks client)) (count (length talks))
         (at (or (position (client-current client) talks) 0)))
    (show-talk client (nth (mod (+ at step) count) talks))))

;; You pressed Escape while the last row asked for a password: Violet
;; gives up the /connect, and overwrites each password that you typed for
;; it.
(defun give-up-connect (client)
  (let ((pending (client-pending client)))
    (wipe (client-hidden client))
    (setf (client-count client) 0
          (client-questions client) nil
          (client-pending client) nil)
    (wipe (nth 3 pending))
    (wipe (nth 4 pending))
    (add-line client (server-talk client)
              (format nil "you gave up the /connect: Violet does not connect to ~A" (nth 0 pending)))))

;; A key while the last row asks for a password. Each character goes into
;; HIDDEN, which has room for 300, and Enter hands the password on. Escape
;; gives up the /connect.
(defun hidden-key (client code)
  (let ((hidden (client-hidden client)) (count (client-count client)))
    (flet ((add (character)
             (when (< (client-count client) (length hidden))
               (setf (char hidden (client-count client)) character
                     (client-count client) (1+ (client-count client))))))
      (cond ((or (= code 10) (= code 13)) (password-typed client))
            ((= code 27) (give-up-connect client))
            ((or (= code 8) (= code 127))
             (when (> count 0)
               (setf (char hidden (1- count)) #\Space
                     (client-count client) (1- count))))
            ((= code 21)                ; Ctrl-U
             (wipe hidden)
             (setf (client-count client) 0))
            ((= code 22)                ; Ctrl-V: the first line of the text that you copied last
             (let ((text (clara.windows:clipboard)))
               (dotimes (i (or (position #\Newline text) (length text)))
                 (when (>= (char-code (char text i)) 32)
                   (add (char text i))))))
            ((= code 17)                ; Ctrl-Q
             (setf (client-done client) t))
            ((and (>= code 32) (< code char-code-limit))
             (add (code-char code)))))))

;; The line that you type is TEXT from now on, with the cursor at AT, or
;; at its end.
(defun set-entry (client text &optional (at (length text)))
  (setf (client-entry client) text
        (client-cursor client) at))

;; You typed the character with this code in the window, or pressed the
;; key with it.
(defun key (client code)
  (let* ((entry (client-entry client)) (talk (client-current client)) (page (max 1 (1- (area client))))
         (cursor (min (client-cursor client) (length entry))))
    (cond ((client-questions client) (hidden-key client code))
          ((or (= code 10) (= code 13))
           (set-entry client "")
           (setf (client-recall client) nil)
           (when (> (length (string-trim " " entry)) 0)
             (setf (client-history client) (cons entry (client-history client)))
             (when (> (length (client-history client)) 50)
               (setf (client-history client) (subseq (client-history client) 0 50)))
             (setf (talk-back talk) 0)
             (submit client entry)))
          ((= code 8)                   ; Backspace: the character before the cursor
           (when (> cursor 0)
             (set-entry client (concatenate 'string (subseq entry 0 (1- cursor)) (subseq entry cursor)) (1- cursor))))
          ((= code 127)                 ; Delete: the character at the cursor
           (when (< cursor (length entry))
             (set-entry client (concatenate 'string (subseq entry 0 cursor) (subseq entry (1+ cursor))) cursor)))
          ((= code 21)                  ; Ctrl-U
           (set-entry client ""))
          ((= code 22)                  ; Ctrl-V: the first line of the text that you copied last
           (let* ((text (clara.windows:clipboard)) (end (or (position #\Newline text) (length text)))
                  (piece (plain-text (subseq text 0 end))))
             (set-entry client (concatenate 'string (subseq entry 0 cursor) piece (subseq entry cursor))
                        (+ cursor (length piece)))))
          ((= code 9) (complete client))
          ((= code 14) (switch client 1))  ; Ctrl-N
          ((= code 16) (switch client -1)) ; Ctrl-P
          ((= code 17)                  ; Ctrl-Q
           (setf (client-done client) t))
          ((= code clara.input:+left+) (setf (client-cursor client) (max 0 (1- cursor))))
          ((= code clara.input:+right+) (setf (client-cursor client) (min (length entry) (1+ cursor))))
          ((= code clara.input:+home+) (setf (client-cursor client) 0))
          ((= code clara.input:+end+) (setf (client-cursor client) (length entry)))
          ((= code clara.input:+page-up+) (setf (talk-back talk) (+ (talk-back talk) page)))
          ((= code clara.input:+page-down+) (setf (talk-back talk) (max 0 (- (talk-back talk) page))))
          ((= code clara.input:+up+)
           (let ((next (if (client-recall client) (1+ (client-recall client)) 0)))
             (when (< next (length (client-history client)))
               (setf (client-recall client) next)
               (set-entry client (nth next (client-history client))))))
          ((= code clara.input:+down+)
           (let ((next (and (client-recall client) (1- (client-recall client)))))
             (cond ((and next (>= next 0))
                    (setf (client-recall client) next)
                    (set-entry client (nth next (client-history client))))
                   (t
                    (setf (client-recall client) nil)
                    (set-entry client "")))))
          ((and (>= code 32) (< code char-code-limit))
           (set-entry client (concatenate 'string (subseq entry 0 cursor) (string (code-char code)) (subseq entry cursor))
                      (1+ cursor))))))

;; The window has the size WIDTH by HEIGHT pixels from now on, or the
;; smallest size that Violet can use. All rows are drawn again.
(defun resize (client width height)
  (let* ((wide (client-wide client)) (high (client-high client))
         (width (max width (* 40 wide))) (height (max height (* 6 high)))
         (surface (clara.windows:new-surface (client-window client) width height)))
    (clara.draw:fill-rectangle surface 0 0 width height (client-paper client))
    (setf (client-surface client) surface
          (client-columns client) (floor width wide)
          (client-rows client) (floor height high)
          (client-shown client) (make-array (floor height high) :initial-element nil))))

(defun happened (client event)
  (case (car event)
    (:key (key client (clara.input:plain-arrow (cadr event)))) ; Ctrl with an arrow is the arrow here
    ;; The wheel of a mouse moves through the lines, three rows for each step.
    (:wheel (let ((talk (client-current client)))
              (setf (talk-back talk) (max 0 (+ (talk-back talk) (* 3 (cadr event)))))))
    (:resize (resize client (cadr event) (caddr event)))
    (:close (setf (client-done client) t))))

;;; The application

;; The font of the window when you name none: the font of the windows of
;; text (CLARA.WINDOWS:TEXT-FONT). If a window of COLUMNS cells is wider
;; than the screen with that font, the font is the one of the console.
(defun letters-for (columns)
  (let ((font (clara.windows:text-font)) (screen (clara.draw:screen)))
    (if (and font screen
             (> (* columns (clara.draw:cell-width font)) (- (clara.draw:surface-width screen) 48)))
        nil
        font)))

;; A client in a window of its own, with no connection. COLUMNS and ROWS
;; are the size of the window in cells, X and Y are its position, and FONT
;; is its font: one of CLARA.TYPE:FONT's, or NIL for the letters of the
;; console. The window belongs to the thread that calls.
(defun open-client (&key (columns 84) (rows 26) x y (font :fitting))
  (unless (and (integerp columns) (>= columns 40))
    (error "the window of Violet is 40 cells wide or more, and ~S is not" columns))
  (unless (and (integerp rows) (>= rows 6))
    (error "the window of Violet has 6 rows or more, and ~S is not" rows))
  (let* ((font (if (eq font :fitting) (letters-for columns) font))
         (wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (window (clara.windows:open-window "Violet" (* columns wide) (* rows high) :x x :y y
                                            :events t :wheel t :resize t))
         (talk (make-talk))
         (client (make-client :window window :surface (clara.windows:window-surface window)
                              :font font :wide wide :high high :columns columns :rows rows
                              :ink (clara.draw:color 232 227 244) :paper (clara.draw:color 30 27 46)
                              :accent (clara.draw:color 189 147 249) :dim (clara.draw:color 165 159 186)
                              :shown (make-array rows :initial-element nil)
                              :talks (list talk) :current talk
                              :wanted *nickname* :nick *nickname*)))
    (add-line client talk "Violet is an IRC client.")
    (add-line client talk "/connect SERVER connects to a server, with TLS: /connect irc.libera.chat")
    (add-line client talk "/join CHANNEL joins a channel, and /help lists all commands.")
    client))

;; Violet does its work until the window is to close: it gives the lines
;; of the server to the conversations, draws, and waits a short time for
;; a key.
(defun run (client)
  (loop
    (attend client)
    (keep-alive client)
    (render client)
    (when (client-done client)
      (return))
    (let ((event (clara.windows:next-event (client-window client) *look*)))
      (loop
        (unless event
          (return))
        (happened client event)
        (setq event (clara.windows:next-event (client-window client) 0))))))

;; The application: Violet in a window, until the window closes. With
;; SERVER, a name with or without a colon and a port after it, Violet
;; connects to that server immediately. OPTIONS are the keywords of
;; OPEN-CLIENT. The caller is the program of the window for that time: the
;; launcher starts a thread for it. Violet tells the server that it goes
;; when the window closes.
(defun violet (&optional server &rest options)
  (let ((client (apply #'open-client options)))
    (unwind-protect
         (progn
           (when server
             (command client "connect" server))
           (run client))
      (when (client-link client)
        (send client "QUIT :Violet, the IRC client of ClaraOS")
        (drop-link client))
      (forget-secrets client)
      (wipe (client-hidden client))
      (when (client-pending client)
        (wipe (nth 3 (client-pending client)))
        (wipe (nth 4 (client-pending client))))
      (clara.windows:close-window (client-window client)))
    nil))

(clara.windows:define-application "Violet" #'violet)
