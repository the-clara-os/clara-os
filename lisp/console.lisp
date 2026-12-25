;;;; console.lisp: the console
;;;;
;;;; What Lisp writes goes to the serial port and to the screen, and what
;;;; is typed on the serial port comes back a line at a time. Both ends are
;;;; drivers written in Lisp, on top of CLARA.UNSAFE: the serial port is a
;;;; UART whose registers are I/O ports on one machine and memory on the
;;;; other, and the screen is a framebuffer, memory with 32 bits to the
;;;; pixel. Typing arrives as an interrupt, which is an event that this
;;;; file waits for, and from the driver of a keyboard, when the machine
;;;; has one (lisp/input.lisp).
;;;;
;;;; The substrate has a console of its own (kernel/console.c, fbcon.c),
;;;; which prints the boot report before there is a Lisp to run this, and
;;;; the kernel's last words when something goes wrong. START takes the
;;;; screen over from it, at the place where it left off, and STOP hands it
;;;; back. The two draw the same characters in the same cells.
;;;;
;;;; The screen can go to somebody else for a time, who draws on all of it:
;;;; the window manager (lisp/windows.lisp), with LEND-SCREEN. The console
;;;; goes on with the serial port alone until it has the screen again, and
;;;; a console in a window is another file's (lisp/terminal.lisp), which
;;;; puts its lines together the way this one does, READ-EDITED-LINE.
;;;;
;;;; This file loads under SBCL as well, where lisp/host/ stands in for the
;;;; machine, and the tests there look at what it puts on a screen that is
;;;; a vector.

(defpackage "CLARA.CONSOLE"
  (:use "COMMON-LISP")
  (:export "START" "STOP" "WRITE-TEXT" "READ-TEXT-LINE" "USE-SERIAL" "USE-SCREEN" "MAKE-CONSOLE-STREAM"
           "KEY-TYPED" "READ-EDITED-LINE" "LEND-SCREEN" "RETURN-SCREEN"))
(in-package "CLARA.CONSOLE")

;;; The serial port
;;;
;;; Two UARTs. The 16550 of a PC has eight registers on I/O ports: data in
;;; the first, and in the sixth the line status, whose bit 5 says that the
;;; next byte can be handed over. The PL011 of an ARM machine has its
;;; registers in memory, four bytes apart: data in the first, and at #x18
;;; the flags, whose bit 5 says that there is no room for another byte.
;;; The substrate set both up at boot (kernel/arch/), and takes in what
;;; arrives there, from the timer's interrupt: only sending is done here.

(defvar *serial-kind* nil)  ; :NS16550 or :PL011; NIL when there is no serial port to write to
(defvar *serial-base* 0)    ; its first I/O port, or the address of its registers

(defun use-serial (kind base)
  (setq *serial-kind* kind
        *serial-base* base))

(defun serial-busy-p ()
  (case *serial-kind*
    (:ns16550 (zerop (logand (clara.unsafe:port-8 (+ *serial-base* 5)) #x20)))
    (:pl011 (/= 0 (logand (clara.unsafe:memory-32 (+ *serial-base* #x18)) #x20)))))

(defun serial-send (byte)
  (loop
    (unless (serial-busy-p)
      (return)))
  (case *serial-kind*
    (:ns16550 (setf (clara.unsafe:port-8 *serial-base*) byte))
    (:pl011 (setf (clara.unsafe:memory-32 *serial-base*) byte))))

;; A character goes out as UTF-8, and a new line as a carriage return and
;; a line feed, which is what a terminal expects.
(defun serial-send-character (code)
  (cond ((= code 10)
         (serial-send 13)
         (serial-send 10))
        ((< code #x80)
         (serial-send code))
        ((< code #x800)
         (serial-send (logior #xc0 (ash code -6)))
         (serial-send (logior #x80 (logand code #x3f))))
        ((< code #x10000)
         (serial-send (logior #xe0 (ash code -12)))
         (serial-send (logior #x80 (logand (ash code -6) #x3f)))
         (serial-send (logior #x80 (logand code #x3f))))
        (t
         (serial-send (logior #xf0 (ash code -18)))
         (serial-send (logior #x80 (logand (ash code -12) #x3f)))
         (serial-send (logior #x80 (logand (ash code -6) #x3f)))
         (serial-send (logior #x80 (logand code #x3f))))))

;;; The screen
;;;
;;; A grid of cells, each as large as a glyph of the font, in the middle of
;;; the screen. A character is drawn where the cursor is, and the cursor
;;; moves on; past the last row, every row moves up by one, which is done
;;; by copying the pixels. Nothing remembers what the screen shows.

(defvar *screen* nil)   ; the address of the screen's first pixel; NIL when there is no screen to draw on
(defvar *pitch* 0)      ; bytes from one row of pixels to the next
(defvar *top* 0)        ; the address of the first row of pixels of the grid
(defvar *left* 0)       ; bytes from the start of a row of pixels to the grid
(defvar *columns* 0)    ; the size of the grid, in cells
(defvar *rows* 0)
(defvar *column* 0)     ; where the next character goes; past the last column, it starts a new row first
(defvar *row* 0)
(defvar *ink* 0)        ; the pixel of a glyph,
(defvar *paper* 0)      ; and the pixel around it
(defvar *reading* nil)  ; a line is being read: the cursor shows, and Ctrl-C gives the line up
(defvar *lent* nil)     ; the screen is somebody else's for the time being: LEND-SCREEN
(defvar *cursor* nil)   ; the address of the cursor that is on the screen, or NIL when none is
(defvar *joined* 0)     ; how many rows above the cursor's row are of one line with it: each was full, and the line went on
(defvar *begun* nil)    ; the cursor's row was begun for the cursor to have a cell, and nothing is in it

;; An 8-bit colour channel, moved to the bits of a pixel that MASK selects.
(defun channel (mask value)
  (if (zerop mask)
      0
      (let ((shift 0) (bits 0))
        (loop
          (unless (zerop (logand mask (ash 1 shift)))
            (return))
          (setq shift (1+ shift)))
        (loop
          (when (zerop (logand mask (ash 1 (+ shift bits))))
            (return))
          (setq bits (1+ bits)))
        ;; Its highest bits, when the pixel has fewer than eight for it.
        (ash (ash value (- bits 8)) shift))))

;; The pixel of a colour, given as #xRRGGBB, on a screen whose pixels keep
;; red, green and blue in the bits that the three masks select.
(defun pixel (colour red green blue)
  (logior (channel red (logand (ash colour -16) #xff))
          (channel green (logand (ash colour -8) #xff))
          (channel blue (logand colour #xff))))

;; A screen of WIDTH by HEIGHT pixels of 32 bits at ADDRESS, PITCH bytes
;; from one row of them to the next, with the cursor at ROW and COLUMN.
;; The grid and the colours are those of the substrate's console
;; (kernel/fbcon.c), so that one can go on where the other left off.
(defun use-screen (address width height pitch red green blue row column)
  (let* ((columns (min (floor width clara.font:+width+) 256))
         (rows (min (floor height clara.font:+height+) 128)))
    (setq *pitch* pitch
          *columns* columns
          *rows* rows
          *top* (+ address (* pitch (floor (- height (* rows clara.font:+height+)) 2)))
          *left* (* 4 (floor (- width (* columns clara.font:+width+)) 2))
          *row* (min row (1- rows))
          *column* (min column columns)
          *joined* 0
          *begun* nil
          *paper* (pixel #x1e1b2e red green blue)
          *ink* (pixel #xe8e3f4 red green blue)
          *screen* address)))

;; The glyph of a character, at the cursor. A character that the font has
;; no glyph for gets the box that comes after the last glyph.
(defun draw (code)
  (clara.unsafe:expand-bits-32
   (+ *top* (* *row* clara.font:+height+ *pitch*) *left* (* *column* clara.font:+width+ 4))
   *pitch*
   clara.font:*glyphs*
   (* clara.font:+height+
      (- (if (<= clara.font:+first+ code clara.font:+last+) code (1+ clara.font:+last+))
         clara.font:+first+))
   clara.font:+height+
   clara.font:+width+
   *ink*
   *paper*))

;; Every row moves up by one, and the last one is blank.
(defun scroll ()
  (let* ((row (* clara.font:+height+ *pitch*))
         (kept (* (1- *rows*) row)))
    (clara.unsafe:copy-memory *top* (+ *top* row) kept)
    (clara.unsafe:fill-memory-32 (+ *top* kept) (floor row 4) *paper*)))

(defun new-row ()
  (setq *column* 0)
  (if (< (1+ *row*) *rows*)
      (setq *row* (1+ *row*))
      (scroll)))

;; A character at the cursor. A line that is longer than a row goes on in
;; the next row, and *JOINED* counts the rows that it has filled. Backspace
;; at the start of such a row goes back to the last cell of the row above
;; (issue #153, 0.0.340): that row is the same line. At the start of any
;; other row it stays where it is. A new line ends the row that the cursor
;; is in. When that row was begun only for the cursor (SHOW-CURSOR), the
;; line ended in the row above, and the new line is that row already.
(defun show (code)
  (cond ((= code 10)
         (if *begun*
             (setq *begun* nil)
             (new-row))
         (setq *joined* 0))
        ((= code 13) (setq *column* 0))
        ((= code 8)
         (cond ((plusp *column*)
                (setq *column* (1- *column*)))
               ((and (plusp *joined*) (plusp *row*))
                (setq *row* (1- *row*)
                      *column* (1- *columns*)
                      *joined* (1- *joined*)
                      *begun* nil))))
        ((= code 9)
         (loop
           (show 32)
           (when (or (zerop (mod *column* 8)) (>= *column* *columns*))
             (return))))
        (t
         (when (= *column* *columns*)
           (new-row)
           (setq *joined* (1+ *joined*)))
         (draw code)
         (setq *begun* nil)
         (setq *column* (1+ *column*)))))

;;; The cursor
;;;
;;; While a line is being read, a bar under the cell where the next
;;; character goes says where that is: the lowest two rows of the cell's
;;; pixels, in ink. It is taken away before anything is drawn and put back
;;; after, so it never moves up with a row. At the end of a row that is
;;; full, the next row is begun for it, and the bar is in the first cell of
;;; that row (issue #322, 0.0.341). Backspace goes back from there as it
;;; does from the start of any row that a line went on in.

(defun paint-cursor (address pixel)
  (clara.unsafe:fill-memory-32 address clara.font:+width+ pixel)
  (clara.unsafe:fill-memory-32 (+ address *pitch*) clara.font:+width+ pixel))

(defun hide-cursor ()
  (when *cursor*
    (paint-cursor *cursor* *paper*)
    (setq *cursor* nil)))

(defun show-cursor ()
  (when (and *screen* *reading*)
    (when (= *column* *columns*)
      (new-row)
      (setq *joined* (1+ *joined*)
            *begun* t))
    (setq *cursor* (+ *top* (* (- (* (1+ *row*) clara.font:+height+) 2) *pitch*)
                      *left* (* *column* clara.font:+width+ 4)))
    (paint-cursor *cursor* *ink*)))

;;; Writing
;;;
;;; A string goes to both, a character at a time, and no other thread's
;;; string gets in between. What goes to the serial port is noted for the
;;; window that shows what the console said (CLARA.UNSAFE:NOTE-CONSOLE,
;;; Julio's issue #245; the Console application is in lisp/terminal.lisp).

(defvar *lock* (clara:make-lock "console"))

(defun write-text (string)
  (clara:with-lock-held (*lock*)
    (hide-cursor)
    (dotimes (i (length string))
      (let ((code (char-code (char string i))))
        (serial-send-character code)
        (when *screen*
          (show code))))
    (clara.unsafe:note-console string)
    (show-cursor))
  string)

;;; Reading
;;;
;;; The substrate takes in the bytes that arrive on the serial port and
;;; signals an event when it has (kernel/console.c). A line is put together
;;; from them here, and echoed as it is typed. Backspace or Delete takes
;;; the last character back, a tab counts as a space, and the other control
;;; characters are dropped, as are the keys of a keyboard that type no
;;; character, the arrows among them. Ctrl-D at the start of a line means
;;; that no more is coming, and Ctrl-C anywhere gives the line up.
;;;
;;; A keyboard has a driver of its own, which hands in the characters that
;;; are typed on it, KEY-TYPED. They are read along with the bytes of the
;;; serial port, whichever is there first.

(defconstant +line-limit+ 4096) ; characters in a line; what is typed past that is dropped
(defconstant +keys-limit+ 1024) ; characters from a keyboard that wait to be read; what is typed past that is dropped

(defvar *typed* nil)        ; the event that says bytes have arrived, or keys
(defvar *keys* nil)         ; the codes of the characters typed on a keyboard and not read yet, the oldest first
(defvar *keys-lock* (clara:make-lock "keys"))
(defvar *after-return* nil) ; the last line ended with a carriage return: a line feed right after it is its other half
(defvar *stream* nil)       ; where what is typed is echoed
(defvar *rubout* (concatenate 'string (string #\Backspace) " " (string #\Backspace)))

;; From the driver of a keyboard: the character with this code was typed.
;; Ctrl-C does there what it does on the serial port. While a line is
;; being read it is a character like the others, which gives the line up;
;; at any other time it is no character at all, and stops what the thread
;; that reads from the console is computing.
(defun key-typed (code)
  (if (and (= code 3) (not *reading*))
      (clara.unsafe:keyboard-break)
      (progn
        (clara:with-lock-held (*keys-lock*)
          (when (< (length *keys*) +keys-limit+)
            (setq *keys* (append *keys* (list code)))))
        (when *typed*
          (clara:signal-event *typed*))))
  code)

(defun next-key ()
  (clara:with-lock-held (*keys-lock*)
    (let ((code (car *keys*)))
      (setq *keys* (cdr *keys*))
      code)))

(defun next-byte ()
  (loop
    (let ((byte (clara.unsafe:serial-byte)))
      (when byte
        (return byte)))
    (clara:wait-event *typed*)))

;; The next byte of the serial port when it is there within a quarter of
;; a second, or NIL: the bytes of one key come one right after the other.
;; The clock says when that time is over. One wait that returns does not
;; say it: the event can be set from a byte that was taken before, and
;; the first sequence of a line was then cut after its Escape, one time
;; in some hundred on a machine that is emulated. The time is long
;; because nothing waits for an Escape alone, and such a machine can be
;; slow between two bytes.
(defun byte-soon ()
  (let ((until (+ (get-internal-real-time) (floor internal-time-units-per-second 4))))
    (loop
      (let ((byte (clara.unsafe:serial-byte)))
        (when byte
          (return byte)))
      (unless (< (get-internal-real-time) until)
        (return nil))
      (clara:wait-event *typed* 20))))

;; An Escape came on the serial port. A terminal sends Escape, [ and one
;; byte from @ to ~ for a key that types no character, with parameters
;; between them: Escape [ A is the arrow up. It sends Escape, O and one
;; byte for some keys. Those bytes are one key, and this console has no
;; use for that key, as it has none for the arrows of a keyboard: all of
;; them are passed over (issue #166, 0.0.342). Before that, the arrow up
;; typed [A into the line. The answer is the code of a byte that came after
;; the Escape and is no part of such a key, or NIL.
(defun after-escape ()
  (let ((byte (byte-soon)))
    (cond ((null byte) nil)
          ((= byte 91)
           (loop
             (let ((next (byte-soon)))
               (when (or (null next) (<= #x40 next #x7e))
                 (return nil)))))
          ((= byte 79)
           (byte-soon)
           nil)
          ((< byte #x80) byte))))

;; The code of the next character that was typed: on a keyboard, or else
;; on the serial port. What is typed there is UTF-8; a byte that cannot
;; begin a character is passed over.
(defun next-code ()
  (loop
    (let ((key (and *keys* (next-key))))
      (when key
        (return key)))
    (let ((byte (clara.unsafe:serial-byte)))
      (cond ((null byte)
             (clara:wait-event *typed*))
            ((= byte 27)
             (let ((code (after-escape)))
               (when code
                 (return code))))
            ((< byte #x80)
             (return byte))
            ((>= byte #xc0)
             (let ((more (cond ((< byte #xe0) 1) ((< byte #xf0) 2) (t 3)))
                   (code (logand byte (cond ((< byte #xe0) #x1f) ((< byte #xf0) #x0f) (t #x07)))))
               (dotimes (i more)
                 (setq code (logior (ash code 6) (logand (next-byte) #x3f))))
               (return code)))))))

;; The next code, for a line: a line feed that comes right after a
;; carriage return is the other half of the end of the line before, and is
;; passed over.
(defun next-typed ()
  (loop
    (let ((code (next-code)))
      (if (and (= code 10) *after-return*)
          (setq *after-return* nil)
          (progn
            (setq *after-return* (= code 13))
            (return code))))))

;; The character that the key with this code types into a line, or NIL for
;; one that types none there: a tab counts as a space, and a control
;; character is no character of a line, nor is a key that has none.
(defun typed-character (code)
  (cond ((= code 9) #\Space)
        ((and (>= code 32) (< code char-code-limit)) (code-char code))))

;; STRING as it could have been typed: each of its characters as its key
;; types it, without the ones that no key types, and no more of them than
;; a line may hold. The string itself, when it is that already.
(defun typeable (string)
  (let ((typed (make-string (min (length string) +line-limit+) :initial-element #\Space)) (count 0) (same t))
    (dotimes (i (length string))
      (let ((character (typed-character (char-code (char string i)))))
        (cond ((and character (< count +line-limit+))
               (unless (char= character (char string i))
                 (setq same nil))
               (setf (char typed count) character)
               (setq count (1+ count)))
              (t
               (setq same nil)))))
    (if same
        string
        (subseq typed 0 count))))

;; LINE with CHARACTER put in before its character AT, and LINE without
;; that one: for a cursor that stands inside the line.
(defun put-in (line at character)
  (concatenate 'string (subseq line 0 at) (string character) (subseq line at)))

(defun taken-out (line at)
  (concatenate 'string (subseq line 0 at) (subseq line (1+ at))))

;; How many characters A and B begin with that are the same in both.
(defun alike (a b)
  (let ((count 0) (limit (min (length a) (length b))))
    (loop
      (when (or (= count limit) (not (char= (char a count) (char b count))))
        (return count))
      (setq count (1+ count)))))

;; A line, put together from the codes of the characters that were typed,
;; which NEXT gives one at a time, and echoed to STREAM as it grows: the
;; line without its end, or NIL when no more is coming. It is how a line
;; is typed on this console, and on a console in a window, which has other
;; codes and another stream.
;;
;; Such a window shows more of a line than its characters, and echoes for
;; itself: ECHO, when there is one, is called in place of writing to STREAM
;; whenever the line has changed or its cursor has moved, with the line as
;; it is now and with how many of its characters stand before the cursor.
;; Only such a line has a cursor that moves. What is typed goes in where
;; the cursor stands, Backspace takes out the character before it, and
;; Delete the one that it stands at. At the end of the line, where there
;; is no such character, Delete takes out the last one, as Backspace does
;; (issue #319). Without ECHO the cursor is always the end of the line:
;; Delete is Backspace there, being what the Backspace key of a terminal
;; on the serial port sends.
;;
;; A key that types no character means nothing to a line, unless RECALL
;; says otherwise; and where the line echoes for itself, neither does a
;; control character that is no key of the line's, such as Ctrl-K (issue
;; #320). On the serial port and at the first prompt such a character is
;; dropped, as before. When there is a RECALL, it is called with the code
;; of such a key, with the line as it is and with how many of its characters stand
;; before the cursor, and gives the line that is to stand in its place, and
;; as a second value how many characters of that one the cursor is to stand
;; behind; or NIL. With no second value, or one that is no place of the
;; line, the cursor stands at the line's end. That is how the cursor moves
;; in a window, at an arrow, and how a line that was typed before comes
;; back there (lisp/terminal.lisp). The line holds what could have been
;; typed and no more, whatever RECALL gives; and where nothing echoes for
;; itself, the line that is there is taken back a character at a time, as
;; far as the two differ, and the rest of the other one typed after it, as
;; a hand would do it.
;;
;; BEGIN, when there is one and the line echoes for itself, is what the
;; line holds before anything is typed, with the cursor behind it: the
;; blanks that a line begins with which goes on inside a form
;; (lisp/terminal.lisp). They are taken back like what was typed, and a
;; line that holds nothing else is the start of a line to Ctrl-D.
;;
;; A character that is typed at the end of a line, and one that is taken
;; back from there, cost what they cost before a line had a cursor: one
;; string made, and one written. Nothing goes through the line for them,
;; and no function is called that was not called then. One boot of `make
;; test` types a thousand characters on this console with the collector
;; at work at every call and at every turn of a loop (tools/stress.txt),
;; and a look through the line at every key made that boot take twice as
;; long.
(defun read-edited-line (next stream &optional echo recall begin)
  (let ((line "") (point 0))
    ;; The line is OTHER from now on, with AT of its characters before the
    ;; cursor. SAME of its first characters are the ones that the line began
    ;; with, which is what a stream needs to be told and no more.
    (labels ((becomes (other at same)
               (cond (echo
                      (setq line other
                            point at)
                      (funcall echo line point))
                     (t
                      (dotimes (i (- (length line) same))
                        (write-string *rubout* stream))
                      (cond ((= (1+ same) (length other))
                             (write-string (string (char other same)) stream))
                            ((< same (length other))
                             (write-string (subseq other same) stream)))
                      (setq line other
                            point (length other)))))
             ;; RECALL is asked about the key with this code.
             (asks (code)
               (when recall
                 (multiple-value-bind (other at) (funcall recall code line point)
                   (when other
                     (let ((typed (if (eq other line) line (typeable other))))
                       (becomes typed
                                (if (and (integerp at) (<= 0 at (length typed))) at (length typed))
                                (if echo 0 (alike line typed)))))))))
      (when (and echo (stringp begin) (plusp (length begin)))
        (becomes begin (length begin) 0))
      (loop
        (let ((code (funcall next)))
          (cond ((or (= code 13) (= code 10))
                 (write-string (string #\Newline) stream)
                 (return line))
                ((= code 4)
                 (when (or (zerop (length line)) (and echo (stringp begin) (string= line begin)))
                   (return nil)))
                ((= code 3)
                 (write-string "^C" stream)
                 (write-string (string #\Newline) stream)
                 (error 'clara:keyboard-interrupt))
                ((or (= code 8) (and (= code 127) (or (not echo) (= point (length line)))))
                 (when (plusp point)
                   (becomes (if (= point (length line))
                                (subseq line 0 (1- point))
                                (taken-out line (1- point)))
                            (1- point) (1- point))))
                ((= code 127)
                 (becomes (taken-out line point) point point))
                ((>= code char-code-limit)
                 (asks code))
                (t
                 ;; What TYPED-CHARACTER says, said here: this is done for every key.
                 (let ((character (cond ((= code 9) #\Space)
                                        ((>= code 32) (code-char code)))))
                   (if character
                       (when (< (length line) +line-limit+)
                         (becomes (if (= point (length line))
                                      (concatenate 'string line (string character))
                                      (put-in line point character))
                                  (1+ point) point))
                       ;; A control character is a key of a window's, which echoes for itself.
                       (when echo
                         (asks code)))))))))))

;; The next line that was typed, without its end, or NIL when no more is
;; coming. While a line is being read, Ctrl-C is a byte like the others,
;; which gives the line up; at any other time it stops what the thread is
;; computing (CLARA.UNSAFE:SERIAL-BREAK says which, and *READING* says it
;; to KEY-TYPED). The cursor shows for as long.
(defun read-text-line ()
  (let ((computing (clara.unsafe:serial-break nil)))
    (setq *reading* t)
    (clara:with-lock-held (*lock*)
      (show-cursor))
    (unwind-protect (read-edited-line #'next-typed *stream*)
      (setq *reading* nil)
      (clara:with-lock-held (*lock*)
        (hide-cursor))
      (clara.unsafe:serial-break computing))))

;;; The stream that is both

(defun make-console-stream ()
  (setq *stream* (clara:make-stream :write-string #'write-text :read-line #'read-text-line)))

;; Take the machine's console over from the substrate: from here on,
;; *STANDARD-OUTPUT* and *STANDARD-INPUT* are this file's, and so is
;; *TERMINAL-IO*, which *QUERY-IO*, *DEBUG-IO*, *ERROR-OUTPUT* and
;; *TRACE-OUTPUT* stand for: a question is asked and answered here, and a
;; warning is written here. What this file
;; knew of a screen, of a cursor on it and of keys that were typed is
;; forgotten first: in a world that was saved and has started again, that
;; was another machine's.
(defun start ()
  (setq *screen* nil
        *lent* nil
        *cursor* nil
        *joined* 0
        *begun* nil
        *reading* nil
        *keys* nil
        *after-return* nil)
  (multiple-value-bind (kind base) (clara.unsafe:serial-device)
    (use-serial kind base))
  (setq *typed* (clara.unsafe:interrupt-event :serial))
  (multiple-value-bind (address width height pitch red green blue) (clara.unsafe:framebuffer)
    (when address
      (multiple-value-bind (row column) (clara.unsafe:take-screen)
        (when row
          (use-screen address width height pitch red green blue row column)))))
  (make-console-stream)
  (setq *standard-output* *stream*
        *standard-input* *stream*
        *terminal-io* *stream*)
  *stream*)

;; The screen goes to whoever asks, to draw on all of it, and this console
;; goes on with the serial port alone. NIL when it had no screen to lend.
(defun lend-screen ()
  (clara:with-lock-held (*lock*)
    (when *screen*
      (hide-cursor)
      (setq *screen* nil
            *lent* t))))

;; And it has the screen again: all of it is cleared, whatever was drawn
;; there meanwhile, and the next character goes to the first cell.
(defun return-screen ()
  (clara:with-lock-held (*lock*)
    (when *lent*
      (setq *lent* nil)
      (multiple-value-bind (address width height pitch red green blue) (clara.unsafe:framebuffer)
        (when address
          (clara.unsafe:fill-rectangle-32 address pitch width height (pixel #x1e1b2e red green blue))
          (use-screen address width height pitch red green blue 0 0)
          (show-cursor)
          t)))))

;; Hand the screen back to the substrate, for its last line. While it is
;; lent to somebody else there is nothing to hand back: the substrate says
;; its last line on the serial port, and the screen stays as it is.
(defun stop ()
  (when *screen*
    (hide-cursor)
    (clara.unsafe:give-screen *row* *column*)
    (setq *screen* nil))
  nil)
