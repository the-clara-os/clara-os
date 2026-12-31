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
(defvar *emoji-p* nil)    ; a function of a character: is it an emoji, drawn in two cells? NIL until PROVIDE-EMOJI
(defvar *draw-emoji* nil) ; a function of X and Y (pixels on the screen), the character, the ink and the paper

;;; The rows that are kept (issue #147)
;;;
;;; The screen draws straight to the framebuffer and the hardware scrolls
;;; the pixels, so a row that moves out at the top is gone (the manual, "The
;;; prompt"). Now the code of each cell is kept beside the pixels, in a grid
;;; of page frames that the collector never sees, and a row that leaves the
;;; top goes into a ring of such rows. Page Up and Page Down then show the
;;; rows before and after the ones on the screen, the way a window does
;;; (lisp/terminal.lisp). What the substrate drew before Lisp ran is not
;;; kept: those cells are +UNKNOWN+ until Lisp writes them, and show as
;;; blanks once they leave the screen.
;;;
;;; The grid is written in SHOW with one store for each character, a page
;;; frame and not the Lisp heap, so no Lisp call is added on the path that
;;; the serial port and the printer take. The GC stress boot types a
;;; thousand characters here with the collector at every safe point
;;; (tools/stress.txt), and a Lisp call on that path is a collection at each
;;; character. SCROLL keeps the row that leaves with CLARA.UNSAFE:COPY-MEMORY,
;;; once for each row and not each character. REPAINT draws from the grid and
;;; the ring, and runs only at Page Up and Page Down, so it may call freely.

(defvar *grid* nil)       ; a page frame for the code of each cell on the screen, *ROWS* by *COLUMNS*; NIL for no screen
(defvar *grid-pages* 0)   ; how many page frames *GRID* has
(defvar *kept* nil)       ; a page frame for the rows that left the top, *KEPT-ROWS* by *COLUMNS*, a ring
(defvar *kept-pages* 0)
(defvar *kept-first* 0)   ; the slot of the oldest row in the ring
(defvar *kept-count* 0)   ; how many rows the ring holds, up to *KEPT-ROWS*
(defvar *view* 0)         ; how many rows back from the screen the framebuffer shows: 0 is the live screen
(defvar *kept-rows* 256)  ; the rows the console keeps after they leave the screen; the ring's size
(defconstant +unknown+ #xffffffff) ; a cell that Lisp did not draw: the substrate's, shown as a blank once it leaves
(defconstant +cell-more+ #xfffffffe) ; the second cell of an emoji: its first cell drew both

;; No other thread's string gets in between the characters of one, and the
;; cursor and the kept rows (issue #147) are one thread's at a time.
(defvar *lock* (clara:make-lock "console"))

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
          *screen* address)
    (ready-grid)))

;; The grid of kept cells and the ring of kept rows, for a screen that has
;; just been taken over or given back (issue #147). The grid is as large as
;; the screen, a page frame and not the Lisp heap, and is made again only
;; when a larger screen needs more; all its cells are +UNKNOWN+, the
;; substrate's, until Lisp draws them. The ring stays as it was: the rows
;; that left before the window manager had the screen come back at Page Up
;; after it is stopped. START empties the ring, for a machine that is new.
(defun ready-grid ()
  (let ((grid-pages (ceiling (* 4 *rows* *columns*) 4096))
        (kept-pages (ceiling (* 4 *kept-rows* *columns*) 4096)))
    (unless (and *grid* (>= *grid-pages* grid-pages))
      (setq *grid* (clara.unsafe:allocate-memory grid-pages)
            *grid-pages* grid-pages))
    (unless (and *kept* (>= *kept-pages* kept-pages))
      (setq *kept* (clara.unsafe:allocate-memory kept-pages)
            *kept-pages* kept-pages))
    (clara.unsafe:fill-memory-32 *grid* (* *rows* *columns*) +unknown+)
    (setq *view* 0)))

;; lisp/draw.lisp and lisp/type.lisp are loaded after this file, and they
;; draw an emoji as a picture in two cells. Each boot they hand the console
;; EMOJI-P, which says whether a character is such an emoji, and DRAW, which
;; draws one at the pixel X and Y on the screen, in INK on PAPER (issue
;; #253). Until then, and where two cells do not fit, an emoji is the box
;; that stands for a character that the font has no glyph for.
(defun provide-emoji (emoji-p draw)
  (setq *emoji-p* emoji-p
        *draw-emoji* draw))

;; Is the character with this code an emoji that is drawn in two cells now?
;; Only a code from #x2000 on can be one, so a line of ASCII asks no more.
(defun emoji-code-p (code)
  (and *draw-emoji* (>= code #x2000) (< code char-code-limit)
       (funcall *emoji-p* (code-char code))))

;; Is CHARACTER an emoji that takes two cells here? An emoji is two cells
;; only where more than one fits (SHOW); on a screen of one column it is a
;; box in that cell. The line editor asks this to treat an emoji as its two
;; cells (issue #253).
(defun wide-emoji-p (character)
  (and (emoji-code-p (char-code character)) (> *columns* 1)))

;; Does LINE from FROM on hold a wide emoji? A cut that takes back such a
;; line takes the screen path, so the emoji goes by both of its cells (issue
;; #253). The arrows and the first prompt's cheap path for a character at the
;; end of a line do not ask this (READ-EDITED-LINE).
(defun tail-wide-emoji-p (line from)
  (do ((i from (1+ i)))
      ((>= i (length line)) nil)
    (when (wide-emoji-p (char line i)) (return t))))

;; The glyph of a character, at the cursor. An emoji is its picture, in two
;; cells, where the console has been told how to draw one. A character that
;; the font has no glyph for gets the box that comes after the last glyph.
(defun draw (code)
  (if (emoji-code-p code)
      (funcall *draw-emoji*
               (+ (floor *left* 4) (* *column* clara.font:+width+))
               (+ (floor (- *top* *screen*) *pitch*) (* *row* clara.font:+height+))
               (code-char code) *ink* *paper*)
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
       *paper*)))

;; Every row moves up by one, and the last one is blank. The row that leaves
;; the top is kept first, with the code of each of its cells, in the next
;; slot of the ring; the oldest is dropped when the ring is full (issue
;; #147). That is one COPY-MEMORY for a row, not a Lisp call for a character,
;; so the GC stress boot does not feel it. The pixels move only while the
;; live screen shows: while Page Up holds older rows the grid moves on under
;; them, and *VIEW* follows so that Page Down lands where it did.
(defun scroll ()
  (when *grid*
    (let ((slot (mod (+ *kept-first* *kept-count*) *kept-rows*)))
      (clara.unsafe:copy-memory (+ *kept* (* 4 slot *columns*)) *grid* (* 4 *columns*))
      (if (< *kept-count* *kept-rows*)
          (setq *kept-count* (1+ *kept-count*))
          (setq *kept-first* (mod (1+ *kept-first*) *kept-rows*))))
    (clara.unsafe:copy-memory *grid* (+ *grid* (* 4 *columns*)) (* 4 (1- *rows*) *columns*))
    (clara.unsafe:fill-memory-32 (+ *grid* (* 4 (1- *rows*) *columns*)) *columns* 32)
    (when (plusp *view*)
      (setq *view* (min (1+ *view*) *kept-count*))))
  (when (zerop *view*)
    (let* ((high (* clara.font:+height+ *pitch*))
           (rest (* (1- *rows*) high)))
      (clara.unsafe:copy-memory *top* (+ *top* high) rest)
      (clara.unsafe:fill-memory-32 (+ *top* rest) (floor high 4) *paper*))))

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
         ;; An emoji takes two cells, its own and the one after it. The last
         ;; cell of a row has no room for both, so the emoji begins the next
         ;; row and that cell is left blank (issue #253).
         (let ((wide (and (emoji-code-p code) (> *columns* 1))))
           (when (or (= *column* *columns*)
                     (and wide (= *column* (1- *columns*))))
             (new-row)
             (setq *joined* (1+ *joined*)))
           ;; The pixels only while the live screen shows; the grid always, so
           ;; Page Up has the row once it leaves the top. One store and no Lisp
           ;; call keeps the GC stress boot as it was (issue #147).
           (when (zerop *view*)
             (draw code))
           (when *grid*
             (setf (clara.unsafe:memory-32 (+ *grid* (* 4 (+ (* *row* *columns*) *column*)))) code)
             (when wide
               (setf (clara.unsafe:memory-32 (+ *grid* (* 4 (+ (* *row* *columns*) *column* 1)))) +cell-more+)))
           (setq *begun* nil)
           (setq *column* (+ *column* (if wide 2 1)))))))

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
  (when (and *screen* *reading* (zerop *view*))
    (when (= *column* *columns*)
      (new-row)
      (setq *joined* (1+ *joined*)
            *begun* t))
    (setq *cursor* (+ *top* (* (- (* (1+ *row*) clara.font:+height+) 2) *pitch*)
                      *left* (* *column* clara.font:+width+ 4)))
    (paint-cursor *cursor* *ink*)))

;;; Looking back (issue #147)
;;;
;;; Page Up shows the rows before the ones on the screen, a screen's worth
;;; less one so that a row of what was there stays, and Page Down the rows
;;; after them, back to the live screen. The two are the keyboard's own keys,
;;; which lisp/input.lisp knows and PROVIDE-KEYS hands over; KEY-TYPED acts
;;; on them and does not hand them to whoever reads a line, as the terminal
;;; does. The screen is redrawn in the thread of the keyboard, under the lock
;;; that whoever writes holds, since the thread that reads may be computing
;;; with rows going by. While the screen shows older rows nothing is drawn
;;; live; a key that types brings the live screen back first (KEY-TYPED).

;; The code in the cell at COLUMN of display row R, when the screen shows the
;; rows from *VIEW* back: from the ring for a row that has left the top, from
;; the grid for one still on the screen.
(defun view-cell (r column)
  (let ((g (+ (- *kept-count* *view*) r)))
    (if (< g *kept-count*)
        (let ((slot (mod (+ *kept-first* g) *kept-rows*)))
          (clara.unsafe:memory-32 (+ *kept* (* 4 (+ (* slot *columns*) column)))))
        (clara.unsafe:memory-32 (+ *grid* (* 4 (+ (* (- g *kept-count*) *columns*) column)))))))

;; The framebuffer is drawn from the grid and the ring for the current
;; *VIEW*. A cell that Lisp never wrote (+UNKNOWN+) is a blank, and the
;; second cell of an emoji (+CELL-MORE+) is passed over, its first having
;; drawn both. The live cursor is where *ROW* and *COLUMN* say, which this
;; keeps, and shows again only on the live screen.
(defun repaint ()
  (when (and *screen* *grid*)
    (let ((row *row*) (column *column*))
      (hide-cursor)
      (dotimes (r *rows*)
        (do ((c 0))
            ((>= c *columns*))
          (let ((code (view-cell r c)))
            (cond ((= code +cell-more+) (setq c (1+ c)))
                  (t (let ((real (if (>= code char-code-limit) 32 code)))
                       (setq *row* r *column* c)
                       (draw real)
                       (setq c (+ c (if (and (emoji-code-p real) (> *columns* 1)) 2 1)))))))))
      (setq *row* row *column* column)
      (when (zerop *view*)
        (show-cursor)))))

;; Page Up and Page Down move the screen BY rows through what is kept: up is
;; negative. There is nowhere to go above the oldest kept row or below the
;; live screen.
(defun scroll-view (by)
  (clara:with-lock-held (*lock*)
    (let ((want (max 0 (min *kept-count* (- *view* by)))))
      (unless (= want *view*)
        (setq *view* want)
        (repaint)))))

;; The live screen comes back, for a key that types while the screen shows
;; older rows: the framebuffer is drawn from the grid again, and the cursor
;; with it.
(defun to-live ()
  (when (plusp *view*)
    (clara:with-lock-held (*lock*)
      (when (plusp *view*)
        (setq *view* 0)
        (repaint)))))

;;; Writing
;;;
;;; A string goes to both, a character at a time, and no other thread's
;;; string gets in between. What goes to the serial port is noted for the
;;; window that shows what the console said (CLARA.UNSAFE:NOTE-CONSOLE,
;;; Julio's issue #245; the Console application is in lisp/terminal.lisp).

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
(defvar *pasted-pending* 0) ; codes of a paste still in *KEYS*: while any are left, a line gets no blanks (issue #531)
(defvar *after-return* nil) ; the last line ended with a carriage return: a line feed right after it is its other half
(defvar *stream* nil)       ; where what is typed is echoed
(defvar *rubout* (concatenate 'string (string #\Backspace) " " (string #\Backspace)))
(defvar *echoed* "")        ; the line as it was drawn last: the next echo and the serial port go on from it
(defvar *echo-same* nil)    ; how many of the line's first characters did not change (READ-EDITED-LINE sets it)
(defvar *clipboard* nil)    ; a function that gives what was copied last, or NIL until PROVIDE-CLIPBOARD

(defvar *clipboard-set* nil); a function that makes text what was copied last, or NIL

;; lisp/windows.lisp is loaded after this file and keeps what was cut or
;; copied last (CLARA.WINDOWS:CLIPBOARD). It hands the console a function
;; that gives that text, so that Ctrl-V types it at the first prompt too
;; (issue #163), and one that sets it, for Ctrl-K and Ctrl-W. Until then, in
;; a world that never had the window manager, the console knows of no
;; clipboard and Ctrl-V does nothing, as before.
(defun provide-clipboard (get &optional set)
  (setq *clipboard* get
        *clipboard-set* set))

;;; What the line editor needs from files that load later
;;;
;;; lisp/console.lisp is loaded before lisp/input.lisp, lisp/syntax.lisp,
;;; lisp/windows.lisp and lisp/terminal.lisp (kernel/lisp/lisp.c), so it
;;; cannot name their symbols as it is read. Each of them hands the console
;;; what it needs once it is loaded, as lisp/draw.lisp hands it the emoji
;;; drawer (PROVIDE-EMOJI, issue #253). Until a file has, the console does
;;; what it did before: the cursor stays at the end of the line, a
;;; parenthesis is drawn in the one ink, and the arrows up and down mean
;;; nothing. So a world that was saved by a system without these hooks goes
;;; on as it did.

;; The codes of the keys that type no character, which lisp/input.lisp
;; knows, and the bits that Ctrl and Alt add to a code: PROVIDE-KEYS (issues
;; #318, #167, #147).
(defvar *key-left* nil) (defvar *key-right* nil)
(defvar *key-up* nil) (defvar *key-down* nil)
(defvar *key-home* nil) (defvar *key-end* nil)
(defvar *key-page-up* nil) (defvar *key-page-down* nil)
(defvar *key-control* 0) (defvar *key-alt* 0)

(defun provide-keys (&key left right up down home end page-up page-down control alt)
  (setq *key-left* left *key-right* right *key-up* up *key-down* down
        *key-home* home *key-end* end *key-page-up* page-up *key-page-down* page-down
        *key-control* (or control 0) *key-alt* (or alt 0)))

;; A line that goes on inside a form begins where the convention has it, as
;; a line does in a REPL window (issue #531). The indentation goes by what
;; the form is, which lisp/syntax.lisp works out, and the form so far is the
;; REPL's (CLARA.REPL:*BEGUN*). Both load after this file, so
;; lisp/terminal.lisp hands the console two functions: one says whether a
;; form is open that the line goes on inside, and one says how far in the
;; line begins, in columns of its text, or NIL. The console gives those
;; blanks only to a line that the keyboard types (*FORM-FROM-KEYBOARD*): a
;; line that the serial port sends brings its own, from the terminal that
;; pastes or types it, and two sets would pile up. Until a system with the
;; hook saves the world, a line begins behind its prompt, as before.
(defvar *form-open-p* nil)         ; a function: is a form open that the next line goes on inside?
(defvar *indent* nil)              ; a function: how far in that line begins, in columns, or NIL
(defvar *form-from-keyboard* nil)  ; the form being read was begun on the keyboard, so it gets the blanks

(defun provide-indent (form-open-p indent)
  (setq *form-open-p* form-open-p *indent* indent))


;; Ctrl-V (or Ctrl-Y) while a line is read: what was copied last is typed,
;; as it is in a REPL window (issue #163). Its characters go among the keys,
;; to be read like any that are typed: a tab counts as one, the ends of its
;; lines end lines here, and no other control character is kept. Nothing is
;; done where there is no clipboard, or where it holds no text. The pasted
;; text brings its own blanks, from the window that copied it, so the console
;; counts its codes (*PASTED-PENDING*) and gives its lines none of their own,
;; as it gives a serial line none (issue #531): the two would pile up.
(defun paste ()
  (let ((text (and *clipboard* (funcall *clipboard*))))
    (when (stringp text)
      (let ((codes nil))
        (dotimes (i (length text))
          (let ((code (char-code (char text i))))
            (when (or (= code 10) (= code 9) (and (>= code 32) (/= code 127)))
              (setq codes (cons code codes)))))
        (when codes
          (clara:with-lock-held (*keys-lock*)
            (let* ((add (nreverse codes))
                   (room (- +keys-limit+ (length *keys*))))
              (when (plusp room)
                (let ((taken (if (> (length add) room) (subseq add 0 room) add)))
                  (setq *keys* (append *keys* taken)
                        *pasted-pending* (+ *pasted-pending* (length taken)))))))
          (when *typed*
            (clara:signal-event *typed*)))))))

;; From the driver of a keyboard: the character with this code was typed.
;; Ctrl-C does there what it does on the serial port. While a line is
;; being read it is a character like the others, which gives the line up;
;; at any other time it is no character at all, and stops what the thread
;; that reads from the console is computing.
(defun key-typed (code)
  (cond ((and (= code 3) (not *reading*))
         (clara.unsafe:keyboard-break))
        ;; Page Up and Page Down look back and are not read (issue #147).
        ((and *screen* *key-page-up* (eql code *key-page-up*))
         (scroll-view (- (max 1 (1- *rows*)))))
        ((and *screen* *key-page-down* (eql code *key-page-down*))
         (scroll-view (max 1 (1- *rows*))))
        ((and (or (= code 22) (= code 25)) *reading* *clipboard*)
         (paste))
        (t
         ;; A key that types brings the live screen back first (issue #147).
         (to-live)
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
      ;; The pasted codes are the oldest in the queue, so they drain first: a
      ;; line read while any are left gets no blanks of its own (issue #531).
      (when (plusp *pasted-pending*)
        (setq *pasted-pending* (1- *pasted-pending*)))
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
        ;; A keyboard character marks the form as one that the keyboard
        ;; types, so a line of it that goes on gets the blanks (issue #531).
        (setq *form-from-keyboard* t)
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
(defun read-edited-line (next stream &optional echo recall begin (echo-every t))
  (let ((line "") (point 0) (told nil))
    ;; The line is OTHER from now on, with AT of its characters before the
    ;; cursor. SAME of its first characters are the ones that the line began
    ;; with, which is what a stream needs to be told and no more.
    (labels ((becomes (other at same &optional force)
               (cond ((and echo (or echo-every force (/= at (length other))))
                      ;; ECHO draws the line and the cursor. A window asks for it at every key, to
                      ;; colour as it types (ECHO-EVERY). The first prompt asks for it only when the
                      ;; cursor is not at the end: a character typed at the end stays on the path below,
                      ;; which costs what it did before a line had a cursor. That matters for the GC
                      ;; stress boot, which types a thousand characters here with a collection at every
                      ;; call (issues #318, #531). ECHO is told how many first characters did not change.
                      (setq line other
                            point at)
                      (let ((*echo-same* same))
                        (funcall echo line point)))
                     (t
                      (let ((wrote nil))
                        (dotimes (i (- (length line) same))
                          (write-string *rubout* stream) (setq wrote t))
                        (cond ((= (1+ same) (length other))
                               (write-string (string (char other same)) stream) (setq wrote t))
                              ((< same (length other))
                               (write-string (subseq other same) stream) (setq wrote t)))
                        (setq line other
                              point (length other))
                        ;; The first prompt keeps ECHO's record of the drawn line in step, for when the
                        ;; cursor next moves off the end and ECHO draws from there.
                        (when echo
                          (setq *echoed* other)
                          ;; A key that moved the cursor to the end of the line changed no text and wrote
                          ;; nothing, so WRITE-TEXT did not draw the cursor bar at the end (the arrow
                          ;; right, End, Ctrl-E, a word move that ends there). Draw it, on the screen
                          ;; alone, so the serial port keeps its bytes (issue #318). A character typed at
                          ;; the end wrote itself and its bar, so WROTE is true and nothing new runs for
                          ;; it: the GC stress boot is as it was.
                          (unless wrote
                            (clara:with-lock-held (*lock*)
                              (hide-cursor)
                              (show-cursor))))))))
             ;; RECALL is asked about the key with this code.
             (asks (code)
               (when recall
                 (multiple-value-bind (other at) (funcall recall code line point)
                   (when other
                     (let* ((typed (if (eq other line) line (typeable other)))
                            ;; How many first characters did not change, for the serial port and for ECHO
                            ;; (*ECHO-SAME*): so a line that RECALL leaves as it was, at a cursor move, is
                            ;; not rubbed out and typed again. A window's ECHO reckons this for itself and
                            ;; ignores it; what a character typed at the end of a line costs does not pass
                            ;; through here.
                            (same (alike line typed)))
                       (becomes typed
                                (if (and (integerp at) (<= 0 at (length typed))) at (length typed))
                                same
                                ;; A cut that leaves the cursor at the end of the line (Ctrl-K, and Ctrl-W
                                ;; at the end) would take the plain path, which rubs out one cell for each
                                ;; character. A wide emoji in what it takes back needs the screen path, so
                                ;; both of its cells go; the serial port gets the same rubouts either way
                                ;; (issue #253).
                                (and echo (tail-wide-emoji-p line same)))))))))
      (when (and echo (stringp begin) (plusp (length begin)))
        (becomes begin (length begin) 0))
      (loop
        (let ((code (funcall next)))
          (cond ((or (= code 13) (= code 10))
                 (write-string (string #\Newline) stream)
                 ;; A line that was too long said nothing while it filled, so as
                 ;; not to break what is drawn: it says so now, once (issue #164).
                 (when told
                   (format stream "the line holds ~D characters at most, and dropped the rest~%" +line-limit+))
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
                            (1- point) (1- point)
                            ;; A wide emoji taken back from the end of a line needs its two cells gone
                            ;; and the cursor at its start. The screen path (ECHO) does that; the plain
                            ;; path below would rub out one cell and leave the other (issue #253). The
                            ;; serial port gets the same one rubout either way, so its bytes do not
                            ;; change. A mid-line Backspace is on the screen path already.
                            (and echo (= point (length line)) (wide-emoji-p (char line (1- point)))))))
                ((= code 127)
                 (becomes (taken-out line point) point point
                          ;; Delete of a wide emoji that is the last character takes the screen path too,
                          ;; for the same reason (issue #253). Otherwise it is on it already.
                          (and echo (wide-emoji-p (char line point)))))
                ((>= code char-code-limit)
                 (asks code))
                (t
                 ;; What TYPED-CHARACTER says, said here: this is done for every key.
                 (let ((character (cond ((= code 9) #\Space)
                                        ((>= code 32) (code-char code)))))
                   (if character
                       (if (< (length line) +line-limit+)
                           (becomes (if (= point (length line))
                                        (concatenate 'string line (string character))
                                        (put-in line point character))
                                    (1+ point) point)
                           ;; The line is full: what more is typed is dropped, and said once (above).
                           (setq told t))
                       ;; A control character is a key of a window's, which echoes for itself.
                       (when echo
                         (asks code)))))))))))

;;; The line editor on the screen
;;;
;;; At the first prompt, and once the window manager has gone, the console
;;; echoes a line for itself on the screen, the way a terminal does in its
;;; window (issue #318): it draws the line and a bar under the cell where
;;; the cursor is, so the cursor moves at the arrows and a character goes in
;;; where it stands. The serial port stays as it was: a terminal there has
;;; no width that this console knows, so the line is rubbed out and typed
;;; again from where it changed, a character and a rubout at a time, as
;;; before (READ-EDITED-LINE without an ECHO). ECHO drives both: the screen
;;; by its cells, and the serial port by the same bytes it always sent.


;; Where the cursor goes from before the character POINT at the arrow left
;; and the arrow right: a character each way. The console draws every
;; character in a cell of its own, so each arrow moves the cursor by one.
(defun leftwards (line point)
  (declare (ignore line))
  (and (plusp point) (1- point)))

(defun rightwards (line point)
  (and (< point (length line)) (1+ point)))

;; A word is what stands between white space and parentheses (issue #320).
(defun word-character-p (character)
  (not (member character '(#\Space #\Tab #\Newline #\( #\)))))

(defun word-start (line point)
  (let ((at point))
    (loop (when (or (zerop at) (word-character-p (char line (1- at)))) (return))
          (setq at (1- at)))
    (loop (when (or (zerop at) (not (word-character-p (char line (1- at))))) (return))
          (setq at (1- at)))
    (and (< at point) at)))

(defun word-end (line point)
  (let ((at point) (end (length line)))
    (loop (when (or (= at end) (word-character-p (char line at))) (return))
          (setq at (1+ at)))
    (loop (when (or (= at end) (not (word-character-p (char line at)))) (return))
          (setq at (1+ at)))
    (and (> at point) at)))

;; LINE without its characters from FROM to before TO, which become what
;; was copied last for every window, as Ctrl-K and Ctrl-W do in a REPL
;; window; the cursor stands where they stood. Two values.
(defun cut-out (line from to)
  (when *clipboard-set*
    (funcall *clipboard-set* (subseq line from to)))
  (values (concatenate 'string (subseq line 0 from) (subseq line to)) from))

;; RECALL for the keyboard of the first prompt: the key with this code
;; moves the cursor, in the line as it is with POINT of its characters
;; before the cursor. The arrows left and right, Home and End, Ctrl-A and
;; Ctrl-E move it. Ctrl or Alt with an arrow to the side moves it a word
;; (issues #318, #705). Ctrl-K cuts the rest of the line and Ctrl-W the word
;; before the cursor (issue #320). The arrows up and down, a REPL's
;; history, are not here yet (issue #167).
(defun line-recall (code line point)
  (cond ((eql code *key-left*)
         (let ((to (leftwards line point))) (when to (values line to))))
        ((eql code *key-right*)
         (let ((to (rightwards line point))) (when to (values line to))))
        ((or (eql code *key-home*) (= code 1))
         (values line 0))
        ((or (eql code *key-end*) (= code 5))
         (values line (length line)))
        ((and *key-left* (or (= code (+ *key-alt* *key-left*)) (= code (+ *key-control* *key-left*))))
         (let ((to (word-start line point))) (when to (values line to))))
        ((and *key-right* (or (= code (+ *key-alt* *key-right*)) (= code (+ *key-control* *key-right*))))
         (let ((to (word-end line point))) (when to (values line to))))
        ((= code 11)
         (when (< point (length line)) (cut-out line point (length line))))
        ((= code 23)
         (let ((to (word-start line point))) (when to (cut-out line to point))))))

;; The serial port, from the line as it was drawn to LINE, SAME of whose
;; characters are the same at the start: the characters past SAME are rubbed
;; out and the new ones typed, a character and a rubout at a time, which is
;; exactly what the serial port got before a line had a cursor. It goes
;; nowhere near the screen, and is noted for the Console (issue #245).
(defun serial-edit (old same line)
  (dotimes (i (- (length old) same))
    (dotimes (j (length *rubout*))
      (serial-send-character (char-code (char *rubout* j))))
    (clara.unsafe:note-console *rubout*))
  (when (< same (length line))
    (let ((tail (subseq line same)))
      (dotimes (j (length tail))
        (serial-send-character (char-code (char tail j))))
      (clara.unsafe:note-console tail))))

;; The characters of LINE from FROM on are drawn where the next one goes.
(defun draw-tail (line from)
  (do ((i from (1+ i)))
      ((>= i (length line)))
    (show (char-code (char line i)))))

;; Step N cells back from the cursor at ROW and COLUMN, across a row that a
;; line went on in: where the cursor is to be. Two values.
(defun cell-back (row column n)
  (dotimes (i n)
    (cond ((plusp column) (setq column (1- column)))
          ((plusp row) (setq row (1- row) column (1- *columns*)))))
  (values row column))

;; How many cells LINE from FROM to before TO takes on the screen: an emoji
;; two, any other character one (issue #253). So the edits take an emoji back
;; by its two cells, and the cursor counts them.
(defun line-cells (line from to)
  (let ((cells 0))
    (do ((i from (1+ i)))
        ((>= i to) cells)
      (setq cells (+ cells (if (wide-emoji-p (char line i)) 2 1))))))

;; The cursor bar at the character POINT of LINE. At the line's end that is
;; where the next character goes (SHOW-CURSOR, which begins a row for it
;; when the last one is full). Inside the line it is so many cells back from
;; there, by what the characters between take: an emoji two, any other one.
(defun place-cursor (line point)
  (if (= point (length line))
      (show-cursor)
      (multiple-value-bind (row column)
          (cell-back *row* *column* (line-cells line point (length line)))
        (setq *cursor* (+ *top* (* (- (* (1+ row) clara.font:+height+) 2) *pitch*)
                          *left* (* column clara.font:+width+ 4)))
        (paint-cursor *cursor* *ink*))))

;; The screen is brought from the line as it was to LINE, with POINT of its
;; characters before the cursor: what was drawn past the SAME characters
;; that the two begin with alike is taken back, from the line's end, and
;; LINE has its own drawn there, then the cursor bar goes where POINT is.
;; A character typed at the end is one cell drawn and the bar moved on, as
;; it was before a line had a cursor; one that goes into the middle, or out
;; of it, redraws the rest. What is taken back is counted in cells, so an
;; emoji goes by both of its cells (issue #253, LINE-CELLS).
(defun screen-edit (old same line point)
  (hide-cursor)
  (setq *begun* nil)
  (dotimes (i (line-cells old same (length old)))
    (show 8) (show 32) (show 8))
  (draw-tail line same)
  (place-cursor line point))

;; ECHO for READ-EDITED-LINE: the line is LINE now, with POINT of its
;; characters before the cursor. The serial port is driven as it always
;; was, and the screen shows the line with the cursor where POINT is.
;; ECHO is called only when the cursor is not at the end of the line (READ-EDITED-LINE with ECHO-EVERY
;; NIL): a cursor move, an edit in the middle, or a line brought back. A character typed at the end
;; stays on the plain path, so this does not reach the GC stress boot (issue #318). READ-EDITED-LINE
;; says how many first characters did not change (*ECHO-SAME*), so the line is not gone through.
(defun console-echo (line point)
  (clara:with-lock-held (*lock*)
    (let* ((old *echoed*)
           (same (max 0 (min (or *echo-same* (alike old line)) (length line) (length old)))))
      (serial-edit old same line)
      (when *screen*
        (screen-edit old same line point))
      (setq *echoed* line))))

;; The blanks that a line about to be read begins with, or NIL: as many as
;; have it begin where the convention has a line of its form begin, and no
;; more than leave the row some room (issue #531). The console draws every
;; line behind a prompt of two columns, so the blanks are the indentation in
;; columns of the form's text. A line gets them only when it goes on inside a
;; form and the keyboard began that form; a fresh form, and a line that the
;; serial port sends, get none, and the latter brings its own. The hooks are
;; NIL in a world that an older system saved, and a line begins behind its
;; prompt, as before.
(defun first-prompt-blanks ()
  (let ((continuing (and *form-open-p* (funcall *form-open-p*))))
    (unless continuing
      (setq *form-from-keyboard* nil))
    ;; A paste still feeding its text brings its own blanks, so this gives
    ;; none, as for a serial line (issue #531). The count is held to what is
    ;; still in the keys: a reader that empties them another way (a Ctrl-V
    ;; test does) leaves no paste pending.
    (and continuing *form-from-keyboard* (zerop (min *pasted-pending* (length *keys*))) *indent* *screen*
         (let ((indent (funcall *indent*)))
           (and (integerp indent) (plusp indent)
                (make-string (min indent (max 0 (- *columns* 3))) :initial-element #\Space))))))

;; The next line that was typed, without its end, or NIL when no more is
;; coming. While a line is being read, Ctrl-C is a byte like the others,
;; which gives the line up; at any other time it stops what the thread is
;; computing (CLARA.UNSAFE:SERIAL-BREAK says which, and *READING* says it
;; to KEY-TYPED). The cursor shows for as long.
;;
;; Where there is a screen, the line echoes for itself: the cursor moves at
;; the arrows (issue #318), and a line that goes on inside a form begins with
;; the blanks of its indentation when the keyboard began it (issue #531).
;; Where there is no screen, the serial port is driven as it always was, and
;; nothing begins a line but the serial port (READ-EDITED-LINE with no ECHO).
(defun read-text-line ()
  (let ((computing (clara.unsafe:serial-break nil))
        (begin (first-prompt-blanks)))
    (setq *reading* t
          *echoed* "")
    (clara:with-lock-held (*lock*)
      (show-cursor))
    (unwind-protect
         (if *screen*
             ;; ECHO-EVERY is NIL: a character typed at the end of the line stays on the plain path,
             ;; and the cursor moves only when it is not at the end (issues #318, #531).
             (read-edited-line #'next-typed *stream* #'console-echo #'line-recall begin nil)
             (read-edited-line #'next-typed *stream*))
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
        *after-return* nil
        ;; The kept rows and their page frames were another machine's: a new
        ;; machine has none, and USE-SCREEN gets its own (issue #147).
        *grid* nil
        *grid-pages* 0
        *kept* nil
        *kept-pages* 0
        *kept-first* 0
        *kept-count* 0
        *view* 0
        *form-from-keyboard* nil
        *pasted-pending* 0)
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
