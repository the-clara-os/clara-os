;;;; terminal.lisp: a console in a window
;;;;
;;;; A terminal is a window with a grid of cells in it, each as large as a
;;;; glyph of the font, and a stream: what is written to the stream is
;;;; drawn in the cells, a new line past the last row moves every row up by
;;;; one, and what is typed while the window has the focus comes back from
;;;; the stream a line at a time, put together and echoed the way the
;;;; console does it (lisp/console.lisp). It draws like everything else, on
;;;; its window's surface (lisp/draw.lisp), and shows what it has drawn
;;;; when a string is written (lisp/windows.lisp). The font is the
;;;; console's, or a font of outlines at any size (lisp/type.lisp), which
;;;; the terminal is told as it opens and keeps: its cells are as large as
;;;; the font's.
;;;;
;;;; A row that has moved out at the top is not gone. The terminal keeps
;;;; what its rows say, and Page Up and Page Down, which are keys of the
;;;; window's own, show the rows before and after the ones that it shows.
;;;; The window can be given another size: there are more rows or fewer
;;;; then, and at another width the lines are laid out again, each in as
;;;; many rows as it takes.
;;;;
;;;; A line that is typed has a cursor, a bar under the cell where the next
;;;; character goes in: at the line's end, until the arrows left and right
;;;; move it, a character at a time, Alt and those arrows a word at a time,
;;;; Home and End (or Ctrl-A and Ctrl-E) to the line's two ends, or a click
;;;; on the line to the character under the pointer (issue #316, #320).
;;;; What is typed goes in where it stands, Backspace takes out the
;;;; character before it and Delete the one that it stands at, or at the
;;;; line's end the one before it (issue #319), and what stands behind it
;;;; moves on or back, through as many rows as the line has. Ctrl-K cuts the
;;;; line from the cursor to its end, Ctrl-W the word before the cursor, and
;;;; Ctrl-Y puts back what was cut or copied last. A line that is longer
;;;; than the window has rows has the window follow its cursor (issue #321).
;;;;
;;;; What is typed is Lisp more often than not, so a line shows which of
;;;; its parentheses belong together as it is typed (lisp/syntax.lisp):
;;;; each pair in a colour of its own, and while the cursor stands behind a
;;;; closing one, a block under the one that opens it, wherever in the
;;;; lines of the form that is. The rows keep those colours with what they
;;;; say. A line of the REPL's that goes on inside a form begins with
;;;; the blanks that the convention gives a line of that form, as if they
;;;; had been typed, and a faint line leads down through those blanks from
;;;; each parenthesis that is still open: the guides. A guide is a blank in
;;;; a colour of its own, so the rows keep the guides as they keep the
;;;; colours.
;;;;
;;;; The pointer highlights what the rows say, from where its left button
;;;; goes down to where it is moved with the button held, and Ctrl-C copies
;;;; that text for every window (CLARA.WINDOWS:CLIPBOARD). Ctrl-X copies it
;;;; too, and takes out the part of it that is in the line being typed,
;;;; which a character that is typed also replaces (issue #317). Ctrl-V and
;;;; Ctrl-Y type what was copied last, here or in another window, as if on
;;;; the keyboard.
;;;;
;;;; A line that a REPL read here is remembered, for every such window:
;;;; while the next one is typed, the arrow up brings back the line before,
;;;; to be read again or changed first, and the arrow down the one after it
;;;; (HISTORY); with something typed, only the lines that begin with it. The
;;;; lines are written down in /home/history.txt, and every start takes them
;;;; from there.
;;;;
;;;; The REPL is the first application, read-evaluate-print in a window: a
;;;; terminal, and a thread that reads forms from it, evaluates them and
;;;; prints what they give (lisp/repl.lisp). It is the one world that
;;;; every REPL evaluates in: what is defined in one window is defined
;;;; on the serial port, and in the next window.
;;;;
;;;; This file loads under SBCL as well, where lisp/host/ stands in for the
;;;; machine.

(defpackage "CLARA.TERMINAL"
  (:use "COMMON-LISP")
  (:export "OPEN-TERMINAL" "SET-FONT" "WITH-STYLE" "TERMINAL-P" "TERMINAL-STREAM" "TERMINAL-WINDOW" "CLEAR" "*ROWS-KEPT*" "HISTORY" "*LINES-KEPT*"
           "REPL" "CONSOLE"))
(in-package "CLARA.TERMINAL")

(defstruct terminal
  window      ; the window that it is in,
  surface     ; and what that is drawn on
  font        ; what its text is written in: one of CLARA.TYPE:FONT's, or NIL for the console's letters
  wide        ; the size of a cell of that, in pixels
  high
  columns     ; the size of the grid, in cells
  rows
  (column 0)  ; where the next character goes; past the last column, it starts a new row first
  (row 0)
  ink         ; the pixel of a glyph,
  paper       ; and the pixel around it
  (style 0)   ; the style that WITH-STYLE set for what is written next: a mask of +BOLD+, +ITALIC+, +UNDERLINE+
              ; and +STRIKE+, 0 for the plain letters (issue #182)
  line        ; what the row says that is being written: a string as long as a row, with spaces where nothing is,
              ; and CLARA.DRAW:+TAKEN+ in the second cell of an emoji, which has two
  tints       ; the cells of that row that are in another colour than the ink: a list of (column . pixel)
  notes       ; and the cells of it that have a note beside their colour: a list of (column . note), as TINTS
              ; (issue #182: a style other than plain; issue #252: the characters that join the cell before)
  kept        ; what the rows before it say, without the spaces at their ends: a ring of strings,
  tinted      ; and a ring like it of their cells in other colours,
  joined      ; and one that says of each whether its line went on in the row after it,
  noted       ; and one like TINTED of their cells that have a note (issue #182),
  (oldest 0)  ; in which the oldest row is at this place,
  (held 0)    ; and which holds so many rows
  (count 0)   ; so many rows were finished since the first: the number of the row that is being written
  (back 0)    ; so many rows before the last ones are what the window shows: Page Up and Page Down
  lock        ; one string is written at a time, and the window shows other rows between two of them
  keys        ; the codes of the characters that were typed and not read yet, the oldest first
  keys-lock
  typed       ; the event that says there are some
  reading     ; a line is being read: the cursor shows, and Ctrl-C gives the line up
  cursor      ; (column . row) of the cursor that is drawn, or NIL when none is
  thread      ; the thread that reads here, which Ctrl-C is for
  stream
  start       ; what is known of the text where the line begins that is being read (CLARA.SYNTAX:SCAN),
  (before 0)  ; and how many characters that text has before the line
  (echoed "") ; the line that is being read, as its rows show it,
  cells       ; where each character of the line was drawn, the last one first: (row . column), the row by its number
  point       ; and of those the cell of the character that the cursor stands before, or NIL at the line's end
  lines       ; the lines of the text that were read before it, the last one first: (line . cells)
  guides      ; where the guides are in the line that is being read: under the opening parentheses that the text
              ; before it leaves open, counted in characters of the line, or NIL when there are none
  (given "")  ; and the blanks that the line was given to begin with
  match       ; where the parenthesis was drawn that opens the one before the cursor, (row . column), or NIL
  hint        ; (column . row) of the hint that is drawn, or NIL when none is
  pressed     ; where the left button of the pointer went down last: (row . column), the row by its number,
  marked      ; and what is highlighted: (from . to), two such places in the order of the text, or NIL when nothing is
  mark        ; where the cursor stood when Shift first went down, counted in the line's characters, for a keyboard
              ; highlight (issue #760); NIL when no Shift selection is being made
  keyed       ; true while MARKED is that keyboard highlight, so a key that ends it clears it and the pointer's stays
  begun       ; the row that is being written was begun for the cursor of a line that filled the row before, and is empty
  followed    ; the window shows rows before the last ones because the cursor of the line is in one of them (issue #321)
  placed      ; a click put the cursor: (line . place), the line as it was echoed and how many characters stand before it
  cut         ; and what goes at each +CUT+ that waits among the keys, the first first: (text from to . swallow),
              ; PLACED and CUT being for the thread that reads
  follows     ; the lines that the next prompts begin with, the next one first: what the history has of a form (issue #171)
  (title "")  ; the title that the window was opened with, which the "N rows back" of Page Up is added to (issue #146)
  cap          ; when all rows are kept and the heap runs short, so many are kept: the oldest go then (issue #144)
  scanned      ; CLARA.SYNTAX:SCAN's state at the end of the line being read, to go on from at the next key (issue #164)
  (scanned-at -1))  ; and the length of the line that it is the state at the end of, or -1 when there is no such state

(defconstant +keys-limit+ 1024) ; characters that wait to be read; what is typed past that is dropped
(defconstant +pasted+ (+ char-code-limit 100)) ; what PASTE puts behind the end of a line that more of it follows: no key
                                               ; has this code, and the line that comes begins as it was copied
(defconstant +placed+ (+ char-code-limit 101)) ; what a click puts among the keys, for PLACED: no key has this code either,
(defconstant +cut+ (+ char-code-limit 102))    ; what Ctrl-X and a key that types over what is highlighted put, for CUT,
(defconstant +follows+ (+ char-code-limit 103)) ; and what a line is read with first that begins with a line of FOLLOWS
(defconstant +ring+ 64)         ; rows that a new terminal has room to keep; the room doubles when it is used up

;; The sizes that a window's letters step through with Ctrl and + and Ctrl
;; and - (issue #176): the ones that Settings offers for the letters of a
;; window, a whole number of pixels from 9 to 24 (lisp/system.lisp, "their
;; size", COUNTED 9 24 1). NEXT-SIZE steps through them.
(defconstant +least-size+ 9)
(defconstant +most-size+ 24)

;; The styles that a cell can be in beside its colour (issue #182), a mask:
;; WITH-STYLE sets them for what a program writes, and a row keeps them of
;; each cell that has one, as it keeps the colour. A bold or an italic
;; letter of Mono moves on as far as the upright, so the cells stay in step.
(defconstant +bold+ 1)
(defconstant +italic+ 2)
(defconstant +underline+ 4)
(defconstant +strike+ 8)

;; What a cell keeps beside its colour: its style (issue #182), the
;; characters that join the cell before it and show nothing of their own,
;; which a copy gives back (issue #252), and whether it is a cell of a tab,
;; which is laid out again as a tab at another width (issue #371). A row
;; keeps a note of each cell that has one, in NOTES and the ring NOTED, as
;; it keeps the colours. TAB is :START for the first cell of a tab's run of
;; spaces and T for the rest; a tab's cells carry no style and no join.
(defstruct (note (:constructor make-note (&key (style 0) join tab)))
  (style 0)
  join
  tab)

;; How many rows a terminal keeps of the ones that have left its window, the
;; newest of them, for Page Up to show again: a number, or NIL for all of
;; them until the heap runs short, and the oldest go then (issue #144). They
;; are kept in the heap, so a number holds what a program that writes without
;; end keeps there; with NIL the heap itself is the limit, and the oldest go
;; once it is nearly full, so the heap cannot fill (KEEP-ROW). Every terminal
;; goes by what this says when a row of its is finished.
(defvar *rows-kept* nil)

;; A terminal that keeps all its rows asks the heap for its room once for each
;; so many rows, never for each character (issue #144, KEEP-ROW).
(defconstant +room-check+ 256)

;;; The rows that are kept
;;;
;;; What a row says is known for as long as it is written, in a string of
;;; its own, and kept when the row is finished, by a new line or by a
;;; character past its last column: in a ring, which grows for as long as
;;; rows may be added, and in which the newest takes the place of the
;;; oldest after that. The rows of the window above the one that is being
;;; written are the newest of the ring.

;; How many rows the ring may hold: the ones that the window shows above
;; the row that is being written, and *ROWS-KEPT* more. NIL for any number,
;; which is also what a value that is no number of rows comes to.
(defun limit (terminal)
  (and (integerp *rows-kept*) (>= *rows-kept* 0)
       (+ *rows-kept* (1- (terminal-rows terminal)))))

;; What the row at PLACE says, of the ones that are kept: the oldest is at 0.
(defun kept-row (terminal place)
  (let ((kept (terminal-kept terminal)))
    (aref kept (mod (+ (terminal-oldest terminal) place) (length kept)))))

;; And which of its cells are in other colours.
(defun kept-tints (terminal place)
  (let ((tinted (terminal-tinted terminal)))
    (aref tinted (mod (+ (terminal-oldest terminal) place) (length tinted)))))

;; And whether the line that it is of went on in the row after it.
(defun kept-joined (terminal place)
  (let ((joined (terminal-joined terminal)))
    (aref joined (mod (+ (terminal-oldest terminal) place) (length joined)))))

;; And the notes of its cells (issue #182).
(defun kept-notes (terminal place)
  (let ((noted (terminal-noted terminal)))
    (aref noted (mod (+ (terminal-oldest terminal) place) (length noted)))))

;; How many characters STRING has without the spaces at its end.
(defun text-end (string)
  (let ((end (length string)))
    (loop
      (when (or (zerop end) (not (char= (char string (1- end)) #\Space)))
        (return end))
      (setq end (1- end)))))

;; Where, among the rows that are kept, the window's first row is when it
;; shows the last ones: as many rows as that can be gone back.
(defun top (terminal)
  (max 0 (- (1+ (terminal-held terminal)) (terminal-rows terminal))))

;; The row that is being written is finished. What it says is kept, as the
;; newest row, with its cells in other colours, and with whether its line
;; GOES-ON in the row that comes, which a row says that was written to its
;; last cell and was ended by a character more; the oldest go when there are
;; more than may be kept; and the string is blank again for the row that
;; comes.
(defun keep-row (terminal goes-on)
  (let* ((line (terminal-line terminal)) (end (text-end line)) (limit (limit terminal))
         (tints (terminal-tints terminal)) (notes (terminal-notes terminal)))
    (let ((says (if (zerop end) "" (subseq line 0 end))))
      (dotimes (i end)
        (setf (char line i) #\Space))
      (setf (terminal-tints terminal) nil
            (terminal-notes terminal) nil
            (terminal-count terminal) (1+ (terminal-count terminal)))
      ;; With no number to go by, the heap limits the rows (issue #144): the
      ;; room is asked about once for each +ROOM-CHECK+ rows, and while it is
      ;; short so many are kept as there are then, the oldest going as new ones
      ;; come. The cap drops away once the heap has room again. Only a kernel
      ;; knows its room, so the host keeps all the rows (CL::%HEAP-ROOM).
      #+clara
      (when (null limit)
        (when (zerop (mod (terminal-count terminal) +room-check+))
          (setf (terminal-cap terminal) (if (cl::%heap-room) nil (terminal-held terminal))))
        (setq limit (terminal-cap terminal)))
      (loop
        (when (or (null limit) (< (terminal-held terminal) limit) (zerop (terminal-held terminal)))
          (return))
        ;; Nothing holds on to what the oldest row said.
        (setf (aref (terminal-kept terminal) (terminal-oldest terminal)) ""
              (aref (terminal-tinted terminal) (terminal-oldest terminal)) nil
              (aref (terminal-joined terminal) (terminal-oldest terminal)) nil
              (aref (terminal-noted terminal) (terminal-oldest terminal)) nil
              (terminal-oldest terminal) (mod (1+ (terminal-oldest terminal)) (length (terminal-kept terminal)))
              (terminal-held terminal) (1- (terminal-held terminal))))
      (unless (and limit (zerop limit))
        (when (= (terminal-held terminal) (length (terminal-kept terminal)))
          ;; The rings are full: four twice as long, with the oldest row at their start.
          (let ((longer (make-array (* 2 (terminal-held terminal)) :initial-element ""))
                (more (make-array (* 2 (terminal-held terminal)) :initial-element nil))
                (others (make-array (* 2 (terminal-held terminal)) :initial-element nil))
                (notes (make-array (* 2 (terminal-held terminal)) :initial-element nil)))
            (dotimes (i (terminal-held terminal))
              (setf (aref longer i) (kept-row terminal i)
                    (aref more i) (kept-tints terminal i)
                    (aref others i) (kept-joined terminal i)
                    (aref notes i) (kept-notes terminal i)))
            (setf (terminal-kept terminal) longer
                  (terminal-tinted terminal) more
                  (terminal-joined terminal) others
                  (terminal-noted terminal) notes
                  (terminal-oldest terminal) 0)))
        (let ((place (mod (+ (terminal-oldest terminal) (terminal-held terminal)) (length (terminal-kept terminal)))))
          (setf (aref (terminal-kept terminal) place) says
                (aref (terminal-tinted terminal) place) tints
                (aref (terminal-joined terminal) place) goes-on
                (aref (terminal-noted terminal) place) notes
                (terminal-held terminal) (1+ (terminal-held terminal))))))))

;; What the row ROW of the window says, and which of its cells are in other
;; colours: the rows that it shows are the last ones, or the ones that are
;; so many rows before them.
(defun shown-row (terminal row)
  (let ((place (+ (- (top terminal) (terminal-back terminal)) row)) (held (terminal-held terminal)))
    (cond ((< place held) (values (kept-row terminal place) (kept-tints terminal place) (kept-notes terminal place)))
          ((= place held) (values (terminal-line terminal) (terminal-tints terminal) (terminal-notes terminal)))
          (t (values "" nil nil)))))

;;; What is highlighted
;;;
;;; Text that is highlighted stands on another ground than the paper
;;; (CLARA.WINDOWS:HIGHLIGHT): what the rows say from one place to another,
;;; in the order in which they are read. A place is a row and a column, the
;;; row by its number, counted from the first row that there was, so what is
;;; highlighted stays with its rows when they move up, and when the window
;;; shows others. Whatever draws a cell asks GROUND what it stands on.

;; The number of the row that the window shows in its row ROW.
(defun row-number (terminal row)
  (+ (- (terminal-count terminal) (terminal-held terminal)) (- (top terminal) (terminal-back terminal)) row))

;; What the row of that number says, without the spaces at its end, and
;; whether its line goes on in the row after it: two values, or NIL for a
;; row that is not kept any more, or not there yet.
(defun row-says (terminal number)
  (let ((place (- number (- (terminal-count terminal) (terminal-held terminal)))) (held (terminal-held terminal)))
    (cond ((< -1 place held)
           (values (kept-row terminal place) (kept-joined terminal place)))
          ((= place held)
           (let ((line (terminal-line terminal)))
             (values (subseq line 0 (text-end line)) nil))))))

;; And the notes of its cells (issue #252), or NIL for a row that is not kept
;; any more, or not there yet.
(defun row-notes (terminal number)
  (let ((place (- number (- (terminal-count terminal) (terminal-held terminal)))) (held (terminal-held terminal)))
    (cond ((< -1 place held) (kept-notes terminal place))
          ((= place held) (terminal-notes terminal)))))

;; STRING with spaces behind it: WIDTH characters at the least.
(defun padded (string width)
  (if (>= (length string) width)
      string
      (concatenate 'string string (make-string (- width (length string)) :initial-element #\Space))))

;; Is the place A before the place B, as the rows are read?
(defun before-p (a b)
  (or (< (car a) (car b))
      (and (= (car a) (car b)) (< (cdr a) (cdr b)))))

;; The cells of a row that says SAYS from the column FROM to before the
;; column TO, with both cells of an emoji that has one of them among those:
;; two values, the first column and the one after the last. An emoji is
;; highlighted and copied whole or not at all, and no cells are still none.
(defun whole (says from to)
  (when (< from to)
    (when (and (< 0 from (length says)) (char= (char says from) clara.draw:+taken+)
               (clara.draw:emoji-p (char says (1- from))))
      (setq from (1- from)))
    (when (and (< to (length says)) (char= (char says to) clara.draw:+taken+))
      (setq to (1+ to))))
  (values from to))

;; The cells of the row of that number that are highlighted when MARKED is:
;; (from . to), from the one column to before the other, or NIL when none
;; is. A row is highlighted as far as it says something. Where its line ends
;; within what is highlighted, the cell behind its last character is too,
;; which is how a row with nothing in it shows; and a row whose line goes on
;; in the next is, up to its last cell.
(defun lit (terminal number marked)
  (when (and marked (<= (car (car marked)) number (car (cdr marked))))
    (multiple-value-bind (says joined) (row-says terminal number)
      (when says
        (let* ((columns (terminal-columns terminal))
               (last (= number (car (cdr marked))))
               (end (cond (joined columns)
                          (last (length says))
                          (t (min columns (1+ (length says))))))
               (from (if (= number (car (car marked))) (cdr (car marked)) 0))
               (to (if last (min end (cdr (cdr marked))) end)))
          (multiple-value-bind (from to) (whole says from to)
            (and (< from to) (cons from to))))))))

;; The pixel that the cell at COLUMN of the window's row ROW stands on:
;; PAPER, or the highlight's when the cell is highlighted and PAPER is the
;; terminal's own.
(defun ground (terminal column row paper)
  (let ((marked (terminal-marked terminal)))
    (if (and marked (eql paper (terminal-paper terminal)))
        (let ((lit (lit terminal (row-number terminal row) marked)))
          (if (and lit (<= (car lit) column) (< column (cdr lit)))
              (clara.windows:highlight)
              paper))
        paper)))

;; A guide in the cell at COLUMN of the row ROW of the window: a line of
;; that PIXEL down the left-hand edge of the cell.
(defun draw-guide (terminal column row pixel)
  (clara.draw:fill-rectangle (terminal-surface terminal) (* column (terminal-wide terminal))
                             (* row (terminal-high terminal)) 1 (terminal-high terminal) pixel))

;; A vector as long as SAYS, each cell's join from NOTES, the characters it
;; keeps for a copy that show nothing of their own (issue #252), or NIL where
;; it keeps none; NIL itself when no cell keeps any, so plain text makes no
;; vector. It is what the drawing groups a flag or a joined sequence by
;; (issue #763).
(defun joins-of (says notes)
  (and notes
       (let ((joins (make-array (length says) :initial-element nil)) (any nil))
         (dolist (note notes)
           (when (and (< (car note) (length says)) (note-join (cdr note)))
             (setf (aref joins (car note)) (note-join (cdr note)))
             (setq any t)))
         (and any joins))))

;; JOINS for the cells from FROM to before TO, as a vector of that length,
;; or NIL when there are no joins.
(defun sub-joins (joins from to)
  (and joins
       (let ((out (make-array (- to from) :initial-element nil)) (any nil))
         (dotimes (k (- to from))
           (when (and (< (+ from k) (length joins)) (aref joins (+ from k)))
             (setf (aref out k) (aref joins (+ from k)))
             (setq any t)))
         (and any out))))

;; The cell at COLUMN of the row ROW of the window is drawn again, from what
;; the row says there, on PAPER, or on the highlight's ground. A cell of an
;; emoji is its half of the picture, and a cell of a flag or a joined
;; sequence its slice of the one picture across the run (CELL-RUN, issue
;; #763): the run is drawn and only what lies in this cell is kept. A blank
;; that has a colour is a guide.
(defun draw-cell (terminal column row paper)
  (multiple-value-bind (says tints notes) (shown-row terminal row)
    (let* ((tint (assoc column tints))
           (note (assoc column notes))
           (surface (terminal-surface terminal))
           (wide (terminal-wide terminal))
           (high (terminal-high terminal))
           (x (* column wide))
           (y (* row high))
           (ink (if tint (cdr tint) (terminal-ink terminal)))
           (ground (ground terminal column row paper))
           (font (styled-font (terminal-font terminal) (if note (note-style (cdr note)) 0)))
           (character (if (< column (length says)) (char says column) #\Space))
           (joins (joins-of says notes))
           (run (and (or (clara.draw:emoji-p character) (char= character clara.draw:+taken+))
                     (clara.draw:cell-run says column joins font)))
           (first (cond (run (car run))
                        ((and (plusp column) (char= character clara.draw:+taken+))
                         (1- column))
                        ((and (< (1+ column) (length says)) (char= (char says (1+ column)) clara.draw:+taken+))
                         column)))
           (cells (if run (cdr run) 2)))
      (cond (first
             (clara.draw:fill-rectangle surface x y wide high ground)
             (clara.draw:with-clip (surface x y wide high)
               (clara.draw:draw-cells surface (* first wide) y (subseq says first (+ first cells)) ink nil font
                                      (sub-joins joins first (+ first cells)))))
            ((clara.type:leans-p font)
             ;; A letter of a leaning font reaches into the cell beside it, so
             ;; this cell is drawn with the one before it and the one after it,
             ;; and the clip of the run keeps all three within this cell (issue
             ;; #178). They are drawn in this cell's ink, as the row drew the
             ;; cells around it in theirs.
             (let ((from (max 0 (1- column))) (to (min (length says) (+ column 2))))
               (clara.draw:fill-rectangle surface x y wide high ground)
               (clara.draw:with-clip (surface x y wide high)
                 (when (< from to)
                   (clara.draw:draw-cells surface (* from wide) y (subseq says from to) ink nil font
                                          (sub-joins joins from to)))))
             (when (and tint (char= character #\Space))
               (draw-guide terminal column row ink)))
            (t
             (clara.draw:draw-cells surface x y (string character) ink ground font)
             (when (and tint (char= character #\Space))
               (draw-guide terminal column row ink)))))))

;; The row ROW of the window is drawn again, from what it says and in the
;; colours that it says it in, with what is highlighted of it on that
;; ground.
(defun draw-row (terminal row)
  (let ((surface (terminal-surface terminal)) (y (* row (terminal-high terminal)))
        (ink (terminal-ink terminal)) (paper (terminal-paper terminal))
        (marked (terminal-marked terminal)) (font (terminal-font terminal)))
    (clara.draw:fill-rectangle surface 0 y (* (terminal-columns terminal) (terminal-wide terminal)) (terminal-high terminal) paper)
    (multiple-value-bind (says tints notes) (shown-row terminal row)
      (let ((joins (joins-of says notes)))
        (when (plusp (length says))
          (clara.draw:draw-cells surface 0 y says ink nil font joins))
        (let ((lit (and marked (lit terminal (row-number terminal row) marked))))
          (when lit
            ;; A leaning font's highlighted cells are drawn one at a time, each
            ;; with the cells beside it, so a letter that leans into a
            ;; highlighted cell shows on its ground (issue #178).
            (if (clara.type:leans-p font)
                (do ((column (car lit) (1+ column)))
                    ((>= column (cdr lit)))
                  (draw-cell terminal column row paper))
                (clara.draw:draw-cells surface (* (car lit) (terminal-wide terminal)) y
                                       (subseq (padded says (cdr lit)) (car lit) (cdr lit)) ink (clara.windows:highlight) font
                                       (sub-joins joins (car lit) (cdr lit))))))
        (dolist (tint tints)
          (draw-cell terminal (car tint) row paper))
        ;; A cell in a style other than plain is drawn whole in the row's font, so the
        ;; styled font is laid over it, unless it was drawn again as a colour already.
        (dolist (note notes)
          (unless (assoc (car note) tints)
            (draw-cell terminal (car note) row paper)))))))

;; What the window shows is drawn again, from what its rows say and in the
;; colours that they say it in: the last ones, or the ones that are so many
;; rows before them.
(defun repaint (terminal)
  (dotimes (row (terminal-rows terminal))
    (draw-row terminal row))
  (retitle terminal))

;; The window's title tells whether it looks back, and how far (issue #146).
;; While Page Up has shown rows from before the last ones, it says
;; "REPL - 46 rows back", and "REPL - first row" at the oldest row that is
;; kept, where Page Up does nothing. Back in the last rows, or following the
;; cursor of a line that is longer than the window (FOLLOW), it is the title
;; that the terminal was opened with. The words change only when they must,
;; so a line that is typed does not light the bar again.
(defun retitle (terminal)
  (let* ((base (terminal-title terminal))
         (window (terminal-window terminal))
         (back (terminal-back terminal))
         (wanted (cond ((or (zerop back) (terminal-followed terminal)) base)
                       ((>= back (top terminal)) (concatenate 'string base " - first row"))
                       (t (format nil "~A - ~D row~:P back" base back)))))
    (when (and window (not (string= wanted (clara.windows:window-title window))))
      (clara.windows:rename-window window wanted))))

;;; Writing
;;;
;;; What is written goes to the last row, whatever the window shows. While
;;; it shows the last rows, each character is drawn as it comes. While it
;;; shows rows from further back, nothing is drawn: the rows that it shows
;;; stay, one row further back with every row that is finished, until the
;;; oldest of them is no longer kept.

;; A new row, which the line of the row before GOES-ON in, or which begins
;; another. Past the last one, every row moves up by one, and the last is
;; blank.
(defun new-row (terminal &optional goes-on)
  (setf (terminal-column terminal) 0
        (terminal-begun terminal) nil)
  (keep-row terminal goes-on)
  (cond ((< (1+ (terminal-row terminal)) (terminal-rows terminal))
         (setf (terminal-row terminal) (1+ (terminal-row terminal))))
        ((zerop (terminal-back terminal))
         (let* ((surface (terminal-surface terminal))
                (width (* (terminal-columns terminal) (terminal-wide terminal)))
                (kept (* (1- (terminal-rows terminal)) (terminal-high terminal))))
           (clara.draw:copy-rectangle surface 0 (terminal-high terminal) width kept surface 0 0)
           (clara.draw:fill-rectangle surface 0 kept width (terminal-high terminal) (terminal-paper terminal))))
        ((< (terminal-back terminal) (top terminal))
         (setf (terminal-back terminal) (1+ (terminal-back terminal))))
        (t
         ;; The oldest row that the window showed is gone: it shows the oldest that there are.
         (setf (terminal-back terminal) (top terminal))
         (repaint terminal))))

;; A new line, where the row that is being written was begun only for the
;; cursor of a line that filled the row before it (ECHO, issue #684): that
;; row is the new line already, as on the console, and no row stays empty.
;; The line that filled the row ended there, and the row before says so
;; from now on, for what is copied of it.
(defun end-begun-row (terminal)
  (setf (terminal-begun terminal) nil)
  (let ((held (terminal-held terminal)) (joined (terminal-joined terminal)))
    (when (plusp held)
      (setf (aref joined (mod (+ (terminal-oldest terminal) held -1) (length joined))) nil))))

;; The cells of the row that is being written from COLUMN to before AFTER
;; were drawn on paper: the ones of them that are highlighted are drawn
;; again.
(defun relight (terminal column after)
  (let ((lit (lit terminal (terminal-count terminal) (terminal-marked terminal))))
    (when lit
      (do ((at (max column (car lit)) (1+ at)))
          ((>= at (min after (cdr lit))))
        (draw-cell terminal at (terminal-row terminal) (terminal-paper terminal))))))

;; The characters of STRING from START to END, which the row has room for,
;; where the next character goes: in the terminal's ink, or in INK, which
;; the row then remembers of those cells. A blank in INK is a guide, a line
;; down the edge of its cell. STRING stands in cells
;; (CLARA.DRAW:IN-CELLS), and an emoji of it is here with its second cell.
;; Where one cell of an emoji that the row had is written over and the other
;; is not, the other is blank from then on: half a picture is none.
(defun put (terminal string start end &optional ink (style 0) joins)
  (let* ((line (terminal-line terminal)) (column (terminal-column terminal)) (after (+ column (- end start)))
         (tints (terminal-tints terminal))
         (notes (terminal-notes terminal))
         (halves (and (< start end)
                      (list (and (plusp column) (char= (char line column) clara.draw:+taken+)
                                 (clara.draw:emoji-p (char line (1- column)))
                                 (1- column))
                            (and (< after (terminal-columns terminal)) (char= (char line after) clara.draw:+taken+)
                                 after)))))
    (dotimes (i (- end start))
      (setf (char line (+ column i)) (char string (+ start i))))
    (dolist (half halves)
      (when half
        (setf (char line half) #\Space)))
    (when tints
      (setq tints (remove-if (lambda (tint) (or (and (>= (car tint) column) (< (car tint) after)) (member (car tint) halves)))
                             tints)))
    ;; A cell that is written over loses its note: its style and what joined it
    ;; (issues #182 and #252). The style and the joins of the new cells go in
    ;; beside the colours, each a (column . note). Plain text, which has no
    ;; style and no joins, touches neither list, so the GC stress path is as it was.
    (when (and notes (or (< start end) halves))
      (setq notes (remove-if (lambda (note) (or (and (>= (car note) column) (< (car note) after)) (member (car note) halves)))
                             notes)))
    (when ink
      (dotimes (i (- end start))
        (setq tints (cons (cons (+ column i) ink) tints))))
    (when (or (/= style 0) joins)
      (dotimes (i (- end start))
        (let ((join (cdr (assoc i joins))))
          (when (or (/= style 0) join)
            (setq notes (cons (cons (+ column i) (make-note :style style :join join)) notes))))))
    (setf (terminal-tints terminal) tints
          (terminal-notes terminal) notes)
    (when (< start end)
      (setf (terminal-begun terminal) nil))
    (when (zerop (terminal-back terminal))
      (let ((joinvec (and joins
                          (let ((v (make-array (- end start) :initial-element nil)) (any nil))
                            (dolist (j joins)
                              (when (< (car j) (- end start))
                                (setf (aref v (car j)) (cdr j)) (setq any t)))
                            (and any v)))))
        (clara.draw:draw-cells (terminal-surface terminal)
                               (* column (terminal-wide terminal))
                               (* (terminal-row terminal) (terminal-high terminal))
                               (subseq string start end) (or ink (terminal-ink terminal)) (terminal-paper terminal)
                               (if (= style 0) (terminal-font terminal) (styled-font (terminal-font terminal) style))
                               joinvec))
      (when ink
        (dotimes (i (- end start))
          (when (char= (char string (+ start i)) #\Space)
            (draw-guide terminal (+ column i) (terminal-row terminal) ink))))
      (dolist (half halves)
        (when half
          (draw-cell terminal half (terminal-row terminal) (terminal-paper terminal))))
      ;; When the new cells joined with the ones before them into one picture,
      ;; a flag or a sequence joined by U+200D typed a character at a time, the
      ;; whole run is drawn again, so it shows as one (issue #763).
      (when (< start end)
        (let* ((line (terminal-line terminal))
               (run (and (clara.draw:emoji-p (char line column))
                         (clara.draw:cell-run line column (joins-of line (terminal-notes terminal))
                                              (terminal-font terminal)))))
          (when (and run (< (car run) column))
            (do ((k (car run) (1+ k)))
                ((>= k (+ (car run) (cdr run))))
              (draw-cell terminal k (terminal-row terminal) (terminal-paper terminal))))))
      (when (terminal-marked terminal)
        (relight terminal column after)))
    (setf (terminal-column terminal) after)))

;; The next character is an emoji, which has two cells: when the row has
;; one left, that one is nobody's, and the emoji begins the next row. A
;; terminal of one column has no room for an emoji anywhere, and shows what
;; it can.
(defun make-room (terminal)
  (when (and (= (terminal-column terminal) (1- (terminal-columns terminal))) (> (terminal-columns terminal) 1))
    (put terminal (string clara.draw:+taken+) 0 1)
    (new-row terminal t)))

;; A tab: spaces up to the next column that is a multiple of eight. Each
;; space is noted a cell of the tab (issue #371), the first of the run with
;; :START and the rest with T, so the tab is laid out again as a tab, as
;; wide as its new place needs, when the rows have another width.
(defun tab (terminal)
  (let ((start t))
    (loop
      (when (= (terminal-column terminal) (terminal-columns terminal))
        (new-row terminal t))
      (let ((column (terminal-column terminal)))
        (put terminal " " 0 1)
        (setf (terminal-notes terminal)
              (cons (cons column (make-note :tab (if start :start t))) (terminal-notes terminal)))
        (setq start nil))
      (when (or (zerop (mod (terminal-column terminal) 8))
                (= (terminal-column terminal) (terminal-columns terminal)))
        (return)))))

;; The four characters that move the place of the next one and draw nothing.
(defun moves-p (code)
  (or (= code 10) (= code 13) (= code 8) (= code 9)))

;; While a line is being read, a bar under the cell where the next
;; character goes says where that is, as on the console: the lowest two
;; rows of the cell's pixels. That is the cell behind the line's last
;; character, or the cell of the character that the cursor stands before,
;; once an arrow has moved it into the line, when the window shows the row
;; of that one. And while the character before the cursor is a closing
;; parenthesis, the one that opens it has a block under it, the hint, when
;; the window shows the row that it is in. Both are taken away before
;; anything is drawn and put back after, and a window that shows rows from
;; further back has neither, unless it went back to follow the cursor
;; (FOLLOW): then the rows that it shows have them.
(defun paint-cursor (terminal column row pixel)
  (clara.draw:fill-rectangle (terminal-surface terminal) (* column (terminal-wide terminal))
                             (- (* (1+ row) (terminal-high terminal)) 2) (terminal-wide terminal) 2 pixel))

(defun hide-cursor (terminal)
  (let ((cursor (terminal-cursor terminal)) (hint (terminal-hint terminal)))
    (when cursor
      ;; The whole cell, from what its row says: the bar may have lain over the foot of a letter.
      (draw-cell terminal (car cursor) (cdr cursor) (terminal-paper terminal))
      (setf (terminal-cursor terminal) nil))
    (when hint
      (draw-cell terminal (car hint) (cdr hint) (terminal-paper terminal))
      (setf (terminal-hint terminal) nil))))

(defun show-cursor (terminal)
  (when (and (terminal-reading terminal) (or (zerop (terminal-back terminal)) (terminal-followed terminal)))
    (let* ((point (terminal-point terminal))
           (first (row-number terminal 0))
           (column (if point (cdr point) (terminal-column terminal)))
           (row (- (if point (car point) (terminal-count terminal)) first)))
      (when (and (<= 0 row (- (terminal-count terminal) first)) (< row (terminal-rows terminal))
                 (< column (terminal-columns terminal)))
        (setf (terminal-cursor terminal) (cons column row))
        (paint-cursor terminal column row (terminal-ink terminal))))
    (let ((match (terminal-match terminal)) (shade (clara.syntax:hint)))
      (when (and match shade)
        ;; The row of the window that the row of that number is in, when it is in one,
        ;; and it still says there what was typed.
        (let* ((first (row-number terminal 0)) (row (- (car match) first)) (column (cdr match)))
          (when (and (<= 0 row (- (terminal-count terminal) first)) (< row (terminal-rows terminal))
                     (< column (terminal-columns terminal))
                     (let ((says (shown-row terminal row)))
                       (and (< column (length says)) (char= (char says column) #\())))
            (draw-cell terminal column row shade)
            (setf (terminal-hint terminal) (cons column row))))))))

;; The characters of TEXT that each cell of CELLS, which is
;; (CLARA.DRAW:IN-CELLS TEXT), keeps for a copy (issue #252): the ones that
;; show nothing of their own and join the cell before them, the joiner
;; U+200D and the "as a picture" U+FE0F among them. A vector as long as
;; CELLS, NIL where a cell keeps none, so a flag gives back its two letters
;; and a heart with U+FE0F gives back both. It walks TEXT as IN-CELLS does.
(defun join-map (text cells)
  (let ((map (make-array (length cells) :initial-element nil)) (at 0) (last -1))
    (dotimes (i (length text) map)
      (let ((c (char text i)))
        (cond ((char= c clara.draw:+taken+))
              ((clara.draw::silent-p c)
               (when (>= last 0)
                 (setf (aref map last) (concatenate 'string (or (aref map last) "") (string c)))))
              (t
               (setq last at at (1+ at))
               (when (clara.draw:emoji-p c)
                 (setq last at at (1+ at)))))))))

;; A string: its characters are drawn, as many to the call as a row has
;; room for, and then the window shows what has changed. No other thread's
;; string gets in between. An emoji has two cells, and the characters that
;; show nothing by themselves have none (CLARA.DRAW:IN-CELLS): a terminal is
;; cells, and what it shows of a text is what a cell can hold. A cell keeps
;; the ones that joined it, so that a copy gives the text as it was written
;; (issue #252, JOIN-MAP).
(defun write-text (terminal text)
  (clara:with-lock-held ((terminal-lock terminal))
    (hide-cursor terminal)
    (let* ((string (clara.draw:in-cells text)) (start 0) (length (length string))
           (joins (unless (eq string text) (join-map text string))))
      (loop
        (when (= start length)
          (return))
        (let ((code (char-code (char string start))))
          (cond ((= code 10)
                 (if (terminal-begun terminal)
                     (end-begun-row terminal)
                     (new-row terminal))
                 (setq start (1+ start)))
                ((= code 13)
                 (setf (terminal-column terminal) 0)
                 (setq start (1+ start)))
                ((= code 8)
                 (when (plusp (terminal-column terminal))
                   (setf (terminal-column terminal) (1- (terminal-column terminal))))
                 (setq start (1+ start)))
                ((= code 9)
                 (tab terminal)
                 (setq start (1+ start)))
                (t
                 (if (= (terminal-column terminal) (terminal-columns terminal))
                     (new-row terminal t)
                     (when (and (< (1+ start) length) (char= (char string (1+ start)) clara.draw:+taken+))
                       (make-room terminal)))
                 (let ((end (1+ start))
                       (limit (min length (+ start (- (terminal-columns terminal) (terminal-column terminal))))))
                   (loop
                     (when (or (= end limit) (moves-p (char-code (char string end))))
                       (return))
                     (setq end (1+ end)))
                   ;; An emoji whose second cell the row has no room for waits for the next row.
                   (when (and (< end length) (> end (1+ start)) (char= (char string end) clara.draw:+taken+))
                     (setq end (1- end)))
                   (let ((local nil))
                     (when joins
                       (do ((i (1- end) (1- i)))
                           ((< i start))
                         (when (aref joins i)
                           (setq local (cons (cons (- i start) (aref joins i)) local)))))
                     (put terminal string start end nil (terminal-style terminal) local))
                   (setq start end)))))))
    (show-cursor terminal)
    (clara.windows:show (terminal-window terminal)))
  text)

;; Every cell is blank, the next character goes to the first, and no row
;; is kept: there is nothing to go back to, no parenthesis to point at, and
;; nothing that is highlighted.
(defun clear (terminal)
  (clara:with-lock-held ((terminal-lock terminal))
    (clara.draw:fill-rectangle (terminal-surface terminal) 0 0
                               (* (terminal-columns terminal) (terminal-wide terminal))
                               (* (terminal-rows terminal) (terminal-high terminal)) (terminal-paper terminal))
    (dotimes (i (terminal-columns terminal))
      (setf (char (terminal-line terminal) i) #\Space))
    (setf (terminal-cursor terminal) nil
          (terminal-hint terminal) nil
          (terminal-column terminal) 0
          (terminal-row terminal) 0
          (terminal-tints terminal) nil
          (terminal-notes terminal) nil
          (terminal-kept terminal) (make-array +ring+ :initial-element "")
          (terminal-tinted terminal) (make-array +ring+ :initial-element nil)
          (terminal-joined terminal) (make-array +ring+ :initial-element nil)
          (terminal-noted terminal) (make-array +ring+ :initial-element nil)
          (terminal-oldest terminal) 0
          (terminal-held terminal) 0
          (terminal-count terminal) 0
          (terminal-cap terminal) nil
          (terminal-back terminal) 0
          (terminal-pressed terminal) nil
          (terminal-marked terminal) nil
          (terminal-mark terminal) nil
          (terminal-keyed terminal) nil
          (terminal-begun terminal) nil
          (terminal-followed terminal) nil
          ;; Where what was typed was drawn is nowhere now.
          (terminal-cells terminal) nil
          (terminal-point terminal) nil
          (terminal-scanned-at terminal) -1
          (terminal-lines terminal) nil
          (terminal-match terminal) nil)
    (show-cursor terminal)
    (retitle terminal)
    (clara.windows:show (terminal-window terminal)))
  nil)

;;; Looking back
;;;
;;; Page Up shows the rows before the ones that the window shows, a
;;; window's worth less one, so that a row of what was there stays, and
;;; Page Down the rows after them. The two are the window's own keys, and
;;; nobody reads them: the thread that reads here may be computing, with
;;; rows going by that somebody wants to look at. So the rows are drawn
;;; where the keys arrive, in the thread of the keyboard, with the lock
;;; that whoever writes has.

;; The window shows the rows that are BY rows further back, or further on
;; when BY is negative: as far back as rows are kept, and no further on
;; than the last ones, which are what NIL asks for. True when it shows
;; other rows than before.
(defun scroll (terminal by)
  (clara:with-lock-held ((terminal-lock terminal))
    (let ((back (if by
                    (max 0 (min (top terminal) (+ (terminal-back terminal) by)))
                    0)))
      (unless (= back (terminal-back terminal))
        (hide-cursor terminal)
        (setf (terminal-back terminal) back
              (terminal-followed terminal) nil)
        (repaint terminal)
        (show-cursor terminal)
        (clara.windows:show (terminal-window terminal))
        t))))

;;; Highlighting, copying and pasting
;;;
;;; The left button of the pointer goes down at a place of the window, and
;;; the text from there to where the pointer is moved with the button held
;;; is highlighted: a cell counts when the pointer has passed its middle.
;;; The window is told both in the thread of the mouse, and the rows are
;;; drawn there, for the reason that Page Up has: the thread that reads may
;;; be computing. Those two keys work while the button is held, so what is
;;; highlighted can be more than a window holds. A click takes the
;;; highlight away again, and a click on the line being read puts its
;;; cursor there (CLICKED-PLACE): the place is handed to the thread that
;;; reads, as a pasted text is.
;;;
;;; Ctrl-C copies what is highlighted, and so does Ctrl-X: the text is what
;;; was copied last, for every window (CLARA.WINDOWS:CLIPBOARD), and is
;;; highlighted no longer, so that the next Ctrl-C is the one that stops
;;; what is computing. Nothing that a window has written can be taken out
;;; of it, but Ctrl-X takes out the part of the line being read that is
;;; highlighted, and a character that is typed, Backspace and Delete do the
;;; same while it is (TYPE-OVER). The line that changes in another way
;;; takes the highlight away, when that reaches into the line. Ctrl-V and
;;; Ctrl-Y type what was copied last.

;; What is highlighted is MARKED from now on, two places in the order of
;; the text, or nothing at all: the rows of the window whose highlighted
;; cells are other ones then are drawn again, and shown. This is the
;; pointer's highlight, not the keyboard's (issue #760), so the keyboard
;; mark lets go of it.
(defun mark (terminal marked)
  (unless (equal marked (terminal-marked terminal))
    (let ((before nil))
      (dotimes (row (terminal-rows terminal))
        (setq before (cons (lit terminal (row-number terminal row) (terminal-marked terminal)) before)))
      (setq before (nreverse before))
      (hide-cursor terminal)
      (setf (terminal-marked terminal) marked
            (terminal-mark terminal) nil
            (terminal-keyed terminal) nil)
      (dotimes (row (terminal-rows terminal))
        (unless (equal (car before) (lit terminal (row-number terminal row) marked))
          (draw-row terminal row))
        (setq before (cdr before)))
      (show-cursor terminal)
      (clara.windows:show (terminal-window terminal)))))

;; The text of the cells of SAYS from FROM to before TO, with the characters
;; that joined each cell put back from its note in NOTES (issue #252): a
;; +TAKEN+ shows nothing, and a cell's join comes after its character. So a
;; flag gives its two letters and a heart with U+FE0F both characters, as
;; they were written. With no notes, this is CLARA.DRAW:FROM-CELLS.
(defun cells-text (says notes from to)
  (with-output-to-string (out)
    (do ((i from (1+ i)))
        ((>= i to))
      (let ((c (char says i)) (note (cdr (assoc i notes))))
        (unless (char= c clara.draw:+taken+)
          (write-char c out))
        (when (and note (note-join note))
          (write-string (note-join note) out))))))

;; What is highlighted, as text: what its rows say, with a new line after
;; each but the last, and none after a row whose line goes on in the next.
;; What joined a cell comes with it (issue #252).
(defun marked-text (terminal)
  (let* ((marked (terminal-marked terminal)) (first (car (car marked))) (last (car (cdr marked))))
    (with-output-to-string (out)
      (do ((number first (1+ number)))
          ((> number last))
        (multiple-value-bind (says joined) (row-says terminal number)
          (when says
            (let* ((notes (row-notes terminal number))
                   (says (if joined (padded says (terminal-columns terminal)) says))
                   (from (if (= number first) (min (cdr (car marked)) (length says)) 0))
                   (to (if (= number last) (min (cdr (cdr marked)) (length says)) (length says))))
              (multiple-value-bind (from to) (whole says from to)
                (when (< from to)
                  (write-string (cells-text says notes from to) out)))
              (unless (or joined (= number last))
                (write-char #\Newline out)))))))))

;; The characters of the line that is being read which are highlighted, as
;; the window shows them: (from . to), from the one to before the other, or
;; NIL when none are. The line is in one piece, and so is what is
;; highlighted, so what they have of each other is one piece too.
(defun line-part (terminal)
  (let* ((marked (terminal-marked terminal)) (line (terminal-echoed terminal)) (cells (terminal-cells terminal))
         (length (length line)) (from nil) (to nil) (row nil) (lit nil))
    (when (and marked (terminal-reading terminal) (= length (length cells)))
      (do ((at (1- length) (1- at))
           (rest cells (cdr rest)))
          ((null rest))
        (let ((cell (car rest)))
          (unless (eql (car cell) row)
            (setq row (car cell)
                  lit (lit terminal row marked)))
          (when (and lit (<= (car lit) (cdr cell)) (< (cdr cell) (cdr lit)))
            (unless to
              (setq to (1+ at)))
            (setq from at))))
      (and from (cons from to)))))

;; PART of the line that the window shows is to go, (from . to): the
;; thread that reads is told so among the keys, as it is told what Ctrl-V
;; types, since the line is that thread's. That line can have more than
;; the window showed, while keys wait for it (issue #714), so it is told
;; the text of the part as well (TAKE-CUT). SWALLOW says that the Backspace
;; or the Delete after it takes out nothing more, when the part went. With
;; an end of line among the keys, the part is of a line that is read before
;; the thread gets to it, and nothing is handed on.
(defun hand-cut (terminal part swallow)
  (let ((entry (list* (subseq (terminal-echoed terminal) (car part) (cdr part)) (car part) (cdr part) swallow)))
    (clara:with-lock-held ((terminal-keys-lock terminal))
      (when (and (< (1+ (length (terminal-keys terminal))) +keys-limit+)
                 (not (member 10 (terminal-keys terminal)))
                 (not (member 13 (terminal-keys terminal))))
        (setf (terminal-cut terminal) (append (terminal-cut terminal) (list entry))
              (terminal-keys terminal) (append (terminal-keys terminal) (list +cut+))))))
  (clara:signal-event (terminal-typed terminal)))

;; The thread that reads takes +CUT+ with the line TYPED: the part that goes,
;; (from . to), and whether the key after it is to be swallowed. The part
;; goes only when TYPED has the text that the window showed there, at the
;; same place: what keys that waited put before it, or in its place, moves
;; it, and then nothing goes. So nothing goes that was not highlighted.
(defun take-cut (terminal typed)
  (let ((entry (clara:with-lock-held ((terminal-keys-lock terminal))
                 (pop (terminal-cut terminal)))))
    (when entry
      (destructuring-bind (text from to . swallow) entry
        (when (and (<= to (length typed)) (string= text typed :start2 from :end2 to))
          (values (cons from to) swallow))))))

;; Ctrl-C and Ctrl-X: what is highlighted is the text that was copied last,
;; and is highlighted no longer. Ctrl-X, which CUT says, takes out of the
;; line that is being read what it has of that text (issue #317); what was
;; written before the line stays, since nothing can take it out of the
;; window. True when something was highlighted.
(defun copy (terminal &optional cut)
  (clara:with-lock-held ((terminal-lock terminal))
    (when (terminal-marked terminal)
      (let ((text (marked-text terminal)) (part (and cut (line-part terminal))))
        (when (plusp (length text))
          (setf (clara.windows:clipboard) text))
        (mark terminal nil)
        (when part
          (hand-cut terminal part nil)))
      t)))

;; A key is typed while something is highlighted: when it types a
;; character, or is Backspace or Delete, what the line that is being read
;; has of that goes first, and is highlighted no longer (issue #317). The
;; key then types in its place, and Backspace and Delete take out nothing
;; more when that went (TAKE-CUT). The key goes on, after the +CUT+.
(defun type-over (terminal code)
  (when (or (= code 8) (= code 9) (and (>= code 32) (< code char-code-limit)))
    (clara:with-lock-held ((terminal-lock terminal))
      (let ((part (line-part terminal)))
        (when part
          (mark terminal nil)
          (hand-cut terminal part (or (= code 8) (= code 127)))))))
  nil)

;; Ctrl-V: what was copied last is typed, all of it, however long it is:
;; its characters, the ends of its lines, and a tab as one. So each line of
;; it that is whole is read as it stands, and its last, which has no end,
;; waits for Enter. A line of it that comes after another begins as it was
;; copied: +PASTED+ before it takes away the blanks that the REPL gives
;; a line which goes on inside a form (FIRST-BLANKS), since the line has its
;; own. TEXT is what the pointer let go on the window, when it is that
;; (issue #191): it is typed in the same way.
(defun paste (terminal &optional (text (clara.windows:clipboard)))
  (let ((codes nil))
    (dotimes (i (length text))
      (let ((code (char-code (char text i))))
        (when (or (= code 10) (= code 9) (and (>= code 32) (/= code 127)))
          (when (and codes (= (car codes) 10))
            (setq codes (cons +pasted+ codes)))
          (setq codes (cons code codes)))))
    (when codes
      (clara:with-lock-held ((terminal-keys-lock terminal))
        (setf (terminal-keys terminal) (append (terminal-keys terminal) (nreverse codes))))
      (clara:signal-event (terminal-typed terminal)))))

;; Where in the rows a place of the window is: (row . column), the row by
;; its number, and the column that the place is nearest to the left edge
;; of. A place under the last row that there is, is the end of that row.
(defun cell-at (terminal x y)
  (let* ((row (max 0 (min (1- (terminal-rows terminal)) (floor y (terminal-high terminal)))))
         (column (max 0 (min (terminal-columns terminal)
                             (floor (+ x (floor (terminal-wide terminal) 2)) (terminal-wide terminal)))))
         (number (row-number terminal row)))
    (if (> number (terminal-count terminal))
        (cons (terminal-count terminal) (terminal-columns terminal))
        (cons number column))))

;; Where the cursor goes when the place X, Y of the window is clicked: the
;; number of the characters of the line that is being read that are to
;; stand before it, or NIL when the place is no place of that line. A
;; click on a character puts the cursor before that character, either
;; half of an emoji, and a click behind the line's end in a row of the
;; line puts it at the end (issue #316).
(defun clicked-place (terminal x y)
  (let* ((line (terminal-echoed terminal)) (cells (terminal-cells terminal))
         (row (floor y (terminal-high terminal)))
         (column (min (terminal-columns terminal) (floor x (terminal-wide terminal))))
         (number (row-number terminal row))
         (place (cons number column)))
    (when (and (terminal-reading terminal) cells (= (length line) (length cells))
               (< -1 row (terminal-rows terminal)) (<= number (terminal-count terminal))
               (not (before-p place (car (last cells)))))
      ;; So many characters were drawn at the place or before it.
      (let ((count (length line)))
        (dolist (cell cells)
          (unless (before-p place cell)
            (return))
          (setq count (1- count)))
        (let ((cell (nth (- (length line) count) cells)))
          (when (or (equal cell place)
                    (and (= (car cell) number) (= (1+ (cdr cell)) column)
                         (= 2 (length (clara.draw:in-cells (string (char line (1- count))))))))
            (setq count (1- count)))
          ;; The cursor stands at no character that takes no cell, as at the arrows.
          (loop
            (when (or (= count (length line)) (shows-p (char line count)))
              (return count))
            (setq count (1+ count))))))))

;; A button of the pointer went down or up in the window: with the left one
;; down, nothing is highlighted any more, and what is highlighted next
;; begins here. On the line that is being read, the cursor goes there too:
;; the thread that reads is told so among the keys, the line being its own.
(defun pointed (terminal x y buttons)
  (when (= 1 (logand buttons 1))
    (let ((place nil))
      (clara:with-lock-held ((terminal-lock terminal))
        (mark terminal nil)
        (setf (terminal-pressed terminal) (cell-at terminal x y))
        (setq place (clicked-place terminal x y))
        (when place
          (setf (terminal-placed terminal) (cons (terminal-echoed terminal) place))))
      (when place
        (clara:with-lock-held ((terminal-keys-lock terminal))
          (setf (terminal-keys terminal) (append (terminal-keys terminal) (list +placed+))))
        (clara:signal-event (terminal-typed terminal))))))

;; And the pointer was moved with that button held: the text from where it
;; went down to where the pointer is now is highlighted, whichever of the
;; two comes first. Within one row that is text only where the row says
;; something.
(defun dragged (terminal x y buttons)
  (when (= 1 (logand buttons 1))
    ;; A pointer held past the top or the foot of the window reveals one more row
    ;; toward it, so a drag, or the window manager's thread, highlights on past the
    ;; edge (issue #161). SCROLL takes the lock, so it runs before MARK's lock.
    (cond ((< y 0) (scroll terminal 1))
          ((>= y (* (terminal-rows terminal) (terminal-high terminal))) (scroll terminal -1)))
    (clara:with-lock-held ((terminal-lock terminal))
      (let ((pressed (terminal-pressed terminal)) (at (cell-at terminal x y)))
        (when pressed
          (let ((marked (cond ((before-p pressed at) (cons pressed at))
                              ((before-p at pressed) (cons at pressed)))))
            (when (and marked (= (car (car marked)) (car (cdr marked)))
                       (null (lit terminal (car (car marked)) marked)))
              (setq marked nil))
            (mark terminal marked)))))))

;; The left button went down in the window for the second or the third
;; time in a row (Julio's issue #158). The second press highlights the
;; word at that place (CLARA.SYNTAX:WORD): a cell that is no part of a word
;; is highlighted by itself, and a place where the row says nothing
;; highlights nothing. The
;; third press highlights the line that the place is in, all its rows.
;; What is highlighted next begins with another press.
(defun clicked (terminal x y count)
  (clara:with-lock-held ((terminal-lock terminal))
    (let* ((row (max 0 (min (1- (terminal-rows terminal)) (floor y (terminal-high terminal)))))
           (column (max 0 (min (1- (terminal-columns terminal)) (floor x (terminal-wide terminal)))))
           (number (row-number terminal row))
           (says (row-says terminal number)))
      (setf (terminal-pressed terminal) nil)
      (cond ((null says))
            ((= count 3)
             (let ((first number) (last number))
               (loop
                 (unless (nth-value 1 (row-says terminal (1- first)))
                   (return))
                 (setq first (1- first)))
               (loop
                 (unless (and (nth-value 1 (row-says terminal last)) (row-says terminal (1+ last)))
                   (return))
                 (setq last (1+ last)))
               (let ((end (length (row-says terminal last))))
                 (when (or (< first last) (plusp end))
                   (mark terminal (cons (cons first 0) (cons last end)))))))
            ((< column (length says))
             (multiple-value-bind (from to) (clara.syntax:word says column)
               (mark terminal (cons (cons number from) (cons number to)))))))))

;; The wheel of a mouse turned over the window (Julio's issue #134): the
;; window shows the rows that are three rows further back for each step
;; away from the hand, and three further on for each step towards it.
(defconstant +wheel-rows+ 3)

(defun wheeled (terminal steps)
  (scroll terminal (* +wheel-rows+ steps)))

;;; Reading
;;;
;;; The window manager hands in the characters that are typed while the
;;; window has the focus, KEY-TYPED, in the thread of the keyboard. They
;;; wait here for the thread that reads lines. Ctrl-C is the exception. A
;;; thread that is reading a line gets it as a character, which gives the
;;; line up. A thread that is not is computing, or about to, a line that
;;; ends being as good as read: what it does is stopped
;;; (CLARA:INTERRUPT-THREAD), and whatever was typed ahead is forgotten.
;;; Page Up and Page Down are not handed on at all (SCROLL), and neither
;;; are Ctrl-C and Ctrl-X while something is highlighted (COPY), nor Ctrl-V
;;; and Ctrl-Y (PASTE), which hand on what was copied in their place. Any
;;; other key brings the last rows back first, where what it types is
;;; echoed: unless the window went back to follow the cursor, which the
;;; echo of the key then takes care of.

;; Whether PLAIN, a key with its Shift stripped, is one that moves the cursor
;; of a line being read, so Shift with it extends a keyboard highlight (issue
;; #760): the arrows to the side, Home and End, Ctrl-A and Ctrl-E, and Ctrl or
;; Alt with an arrow for a word. The arrows up and down are a REPL's history,
;; not a selection.
(defun moves-cursor-p (plain)
  (or (= plain clara.input:+left+) (= plain clara.input:+right+)
      (= plain clara.input:+home+) (= plain clara.input:+end+)
      (= plain 1) (= plain 5)
      (= plain (+ clara.input:+control+ clara.input:+left+)) (= plain (+ clara.input:+control+ clara.input:+right+))
      (= plain (+ clara.input:+alt+ clara.input:+left+)) (= plain (+ clara.input:+alt+ clara.input:+right+))))

(defun key-typed (terminal code)
  (let* ((page (max 1 (1- (terminal-rows terminal))))
         (shift (logtest code clara.input:+shift+))
         (plain (logandc2 code clara.input:+shift+))
         ;; A Shift movement keeps its Shift on the way to the thread that reads, so the
         ;; line editor there knows to extend the highlight (issue #760); every other key
         ;; goes on with its Shift stripped, as before.
         (keep (if (and shift (moves-cursor-p plain)) code plain)))
    (cond ((= plain clara.input:+page-up+)
           (scroll terminal page))
          ((= plain clara.input:+page-down+)
           (scroll terminal (- page)))
          ;; Ctrl with + (or Ctrl with =) gives the window the next larger
          ;; letters, and Ctrl with - the next smaller (issue #176). Alt with
          ;; + and - is the window manager's, and never reaches here.
          ((or (= plain (+ clara.input:+control+ 43)) (= plain (+ clara.input:+control+ 61)))
           (step-font terminal t) t)
          ((= plain (+ clara.input:+control+ 45))
           (step-font terminal nil) t)
          ;; Shift with Ctrl-C copies and never stops a form, and Shift with Ctrl-V
          ;; pastes, as terminals on Linux have it, so that Ctrl-C alone always stops
          ;; (issue #159). Ctrl-C, Ctrl-X and Ctrl-V keep their rules below.
          ((and shift (= plain 3)) (copy terminal nil) t)
          ((and shift (= plain 22)) (paste terminal) t)
          ((and (or (= plain 3) (= plain 24)) (copy terminal (= plain 24))))
          ((and (terminal-marked terminal) (type-over terminal plain)))
          (t
           (when (and (plusp (terminal-back terminal)) (not (terminal-followed terminal)))
             (scroll terminal nil))
           (if (or (= plain 22) (= plain 25))
               (paste terminal)
               (let ((stops nil))
                 (clara:with-lock-held ((terminal-keys-lock terminal))
                   (cond ((and (= plain 3)
                               (or (not (terminal-reading terminal))
                                   (member 10 (terminal-keys terminal))
                                   (member 13 (terminal-keys terminal))))
                          (setf (terminal-keys terminal) nil
                                (terminal-cut terminal) nil)
                          (setq stops t))
                         ((< (length (terminal-keys terminal)) +keys-limit+)
                          (setf (terminal-keys terminal) (append (terminal-keys terminal) (list keep))))))
                 (if stops
                     (when (terminal-thread terminal)
                       (clara:interrupt-thread (terminal-thread terminal)))
                     (clara:signal-event (terminal-typed terminal))))))))
  code)

;; The next character that was typed. With the end of a line the reading
;; is over, there and then: a Ctrl-C that comes after it finds a thread
;; that computes. A REPL that reads the line is told that the line
;; has its Enter (CLARA.REPL:*ENDED*, issue #444): the Ctrl-C can come
;; before the line is handed over, and the REPL then knows that it is
;; for the form of a whole line.
(defun next-code (terminal)
  (loop
    (let ((code (clara:with-lock-held ((terminal-keys-lock terminal))
                  (let ((code (car (terminal-keys terminal))))
                    (setf (terminal-keys terminal) (cdr (terminal-keys terminal)))
                    (when (and code (or (= code 10) (= code 13)))
                      (setf (terminal-reading terminal) nil)
                      (when (stringp clara.repl:*begun*)
                        (setq clara.repl:*ended* t)))
                    code))))
      (when code
        (return code)))
    (clara:wait-event (terminal-typed terminal))))

;; The cursor is drawn or taken away, by whether a line is being read.
(defun cursor-shows (terminal)
  (clara:with-lock-held ((terminal-lock terminal))
    (hide-cursor terminal)
    (show-cursor terminal)
    (clara.windows:show (terminal-window terminal))))

;;; What is typed
;;;
;;; A line that is read is echoed here and not by writing to the stream,
;;; because its parentheses have colours (lisp/syntax.lisp). Which colour
;;; one has, and which one opens it, is a matter of the whole text that it
;;; is in, and a form is often more lines than one: the REPL says what
;;; the line goes on from (CLARA.REPL:*BEGUN*), and the terminal
;;; remembers where it drew every character of the lines that it read, for
;;; as long as the REPL still has them to make something of. The row
;;; of a character is remembered by its number, counted from the first row
;;; that there was, since the rows of a window move up.
;;;
;;; The line has a cursor, which the arrows left and right move through it,
;;; and Home and End to its two ends (READ-TEXT-LINE says so to
;;; CLARA.CONSOLE:READ-EDITED-LINE, which keeps the line). The cells that
;;; are remembered say where that is in the window, and they are how a line
;;; that changes in its middle is drawn again from there: taken back from
;;; its end as far as it has changed, and typed again.

;; How many characters of its line stand before the one at INDEX of TEXT.
(defun column-in (text index)
  (let ((at index))
    (loop
      (when (or (zerop at) (char= (char text (1- at)) #\Newline))
        (return (- index at)))
      (setq at (1- at)))))

;; Where the opening parenthesis OPEN of the text BEGUN stands in the
;; window, counted in characters of the line that is about to be read: that
;; line begins where the next character goes, behind whatever its prompt
;; is, and the line of the parenthesis stood behind a prompt of its own,
;; which may have been wider, and may have gone on into a second row. Below
;; nought for a parenthesis that stands before the place where the line
;; begins. A parenthesis that the terminal has not drawn counts as it
;; stands in its line.
(defun under (terminal begun open)
  (let ((cell (place terminal "" open)))
    (if cell
        (- (cdr cell) (terminal-column terminal))
        (column-in begun (cdr open)))))

;; The blanks that a line begins with which goes on from the text BEGUN,
;; inside a form of it: as many as have the line begin where the convention
;; has a line of that form begin (CLARA.SYNTAX:INDENTATION), as the form
;; stands in the window, and no more than leave the row some room. A string
;; with nothing in it when the line is the first of something, and when it
;; begins inside a string.
(defun first-blanks (terminal begun)
  (if (and (stringp begun) (plusp (length begun)))
      (multiple-value-bind (indent open)
          (clara.syntax:indentation (terminal-start terminal)
                                    (lambda (tag)
                                      (declare (ignore tag))
                                      begun))
        (if indent
            (make-string (max 0 (min (+ (- indent (column-in begun (cdr open))) (under terminal begun open))
                                     (- (terminal-columns terminal) (terminal-column terminal) 8)))
                         :initial-element #\Space)
            ""))
      ""))

;; A line is about to be read. The text that it goes on from is gone
;; through for what its parentheses leave open, and of the lines that were
;; read here before, the last ones are remembered, as many as that text is
;; made of. A line that goes on from nothing the REPL knows of, some
;; program's, leaves those lines be: the REPL may go on from them yet.
;; The parentheses that are left open are where the guides of the line
;; are, each under its parenthesis, and the innermost says how many blanks
;; the line is given to begin with.
(defun begin (terminal)
  ;; A REPL window goes by the readtable in *READTABLE*, as the reader at its
  ;; prompt does, for the colours and the indentation (issue #612).
  (let ((begun clara.repl:*begun*) (lines nil) (clara.syntax::*live* t))
    (clara:with-lock-held ((terminal-lock terminal))
      (when (stringp begun)
        (let ((more (length begun)))
          (dolist (entry (terminal-lines terminal))
            (unless (plusp more)
              (return))
            (setq lines (cons entry lines)
                  more (- more (length (car entry)) 1))))
        (setf (terminal-lines terminal) (nreverse lines)))
      (setf (terminal-before terminal) (if (stringp begun) (length begun) 0)
            (terminal-start terminal) (and (stringp begun) (clara.syntax:scan begun nil :before nil))
            (terminal-echoed terminal) ""
            (terminal-cells terminal) nil
            (terminal-point terminal) nil
            (terminal-mark terminal) nil
            (terminal-keyed terminal) nil
            (terminal-scanned-at terminal) -1
            (terminal-match terminal) nil)
      (setf (terminal-guides terminal) (and (stringp begun)
                                            (clara.syntax:guides (terminal-start terminal)
                                                                 (lambda (open)
                                                                   (let ((column (under terminal begun open)))
                                                                     (and (>= column 0) column)))))
            (terminal-given terminal) (first-blanks terminal begun)))))

;; Where the opening parenthesis was drawn that CLARA.SYNTAX:SCAN remembers
;; as OPEN: one of LINE, the line that is being read, or one of the text
;; before it. NIL when that is not remembered.
(defun place (terminal line open)
  (let ((index (cdr open)))
    (if (eq (car open) :line)
        (nth (- (length line) 1 index) (terminal-cells terminal))
        (let ((end (terminal-before terminal)))
          (dolist (entry (terminal-lines terminal))
            (let* ((length (length (car entry))) (start (- end length 1)))
              (when (>= index start)
                (return (and (< (- index start) length)
                             (nth (- length 1 (- index start)) (cdr entry)))))
              (setq end start)))))))

;; The reverse of NEW-ROW: the row that was finished last is the one that
;; is being written again, with what it said. In a window that was full,
;; every row that it shows moves down by one: the window is drawn again, or
;; with LATER that is left to whoever asks, who is told so by a true value
;; and may have more rows to go back before anything is looked at. Where
;; the next character goes is for whoever asks to say.
(defun old-row (terminal &optional later)
  (let* ((held (1- (terminal-held terminal)))
         (kept (terminal-kept terminal))
         (place (mod (+ (terminal-oldest terminal) held) (length kept)))
         (says (aref kept place))
         (line (terminal-line terminal)))
    (dotimes (i (terminal-columns terminal))
      (setf (char line i) (if (< i (length says)) (char says i) #\Space)))
    (setf (terminal-tints terminal) (aref (terminal-tinted terminal) place)
          (terminal-notes terminal) (aref (terminal-noted terminal) place)
          (aref kept place) ""
          (aref (terminal-tinted terminal) place) nil
          (aref (terminal-joined terminal) place) nil
          (aref (terminal-noted terminal) place) nil
          (terminal-held terminal) held
          (terminal-count terminal) (1- (terminal-count terminal))
          (terminal-begun terminal) nil)
    (cond ((< held (1- (terminal-rows terminal)))
           (clara.draw:fill-rectangle (terminal-surface terminal) 0 (* (terminal-row terminal) (terminal-high terminal))
                                      (* (terminal-columns terminal) (terminal-wide terminal)) (terminal-high terminal)
                                      (terminal-paper terminal))
           (setf (terminal-row terminal) (1- (terminal-row terminal)))
           nil)
          ((plusp (terminal-back terminal))
           (setf (terminal-back terminal) (1- (terminal-back terminal)))
           nil)
          (later)
          (t
           (repaint terminal)
           nil))))

;; The character that was drawn last of the line that is being read is
;; taken back: its cell is blank, and the next character goes there. From
;; the start of a row that is the last cell of the row above, which a line
;; that is longer than a row has gone on from; LATER and what comes back
;; are OLD-ROW's.
(defun take-back (terminal &optional later)
  (let ((cell (car (terminal-cells terminal))) (again nil))
    (setf (terminal-cells terminal) (cdr (terminal-cells terminal)))
    (when cell
      (when (and (= (car cell) (1- (terminal-count terminal))) (zerop (terminal-column terminal))
                 (plusp (terminal-held terminal)))
        (setq again (old-row terminal later)))
      (when (and (= (car cell) (terminal-count terminal)) (< (cdr cell) (terminal-columns terminal)))
        (setf (terminal-column terminal) (cdr cell))
        (put terminal " " 0 1)
        (setf (terminal-column terminal) (cdr cell))))
    again))

;; A character of the line that is being read is drawn where the next
;; character goes, in INK when that is a pixel, and its cell is remembered.
;; An emoji is drawn in two cells, and a character that shows nothing by
;; itself in none: each is remembered by the cell where it began, or would
;; have. A flag or a hand in a colour, whose characters are each a cell, is
;; put together as one picture when its last character comes (PUT, #763).
(defun gain (terminal character ink)
  (let ((cells (clara.draw:in-cells (string character))))
    (if (= (terminal-column terminal) (terminal-columns terminal))
        (new-row terminal t)
        (when (= (length cells) 2)
          (make-room terminal)))
    (setf (terminal-cells terminal)
          (cons (cons (terminal-count terminal) (terminal-column terminal)) (terminal-cells terminal)))
    (put terminal cells 0 (length cells) ink)))

;; ALIKE is the console's, which loads first (issue #756): so are
;; WORD-CHARACTER-P, WORD-START and WORD-END below. The terminal calls
;; CLARA.CONSOLE's, and the world keeps one copy of each.

;; The line that is being read is LINE now, and POINT of its characters
;; stand before the cursor. The rows are brought to that from what they
;; show of the line as it was: what was drawn behind the characters that
;; the two lines begin with alike is taken back, from the line's end, and
;; what LINE has there is drawn in its place, each parenthesis that counts
;; in the colour of its pair. So a character that is typed at the end of a
;; line is one cell drawn, as it always was, and one that goes into the
;; middle of a line, or out of it, moves everything behind it, into another
;; row where that is how it falls: it may be the quotation mark that makes
;; a string of the rest, and then the rest has other colours as well. Rows
;; that the window had lost to a line that was longer come back into it,
;; and are drawn once when the line has gone back as far as it goes. The
;; hint is for the character before the cursor.
;; Where in the window the cursor stands before the character INDEX of LINE:
;; the cell that was drawn for it (TERMINAL-CELLS), or where the next
;; character goes at the line's end. The same place TERMINAL-POINT keeps for
;; the cursor, for either end of a keyboard highlight (issue #760).
(defun place-of (terminal line index)
  (if (< index (length line))
      (nth (- (length line) 1 index) (terminal-cells terminal))
      (cons (terminal-count terminal) (terminal-column terminal))))

;; What the keyboard highlight is now, from the anchor TERMINAL-MARK to the
;; cursor at POINT, in the order of the text (issue #760), or NIL when there
;; is no Shift selection or it is empty.
(defun key-marked (terminal line point)
  (let ((mark (terminal-mark terminal)))
    (when (and mark (/= mark point) (<= mark (length line)) (<= point (length line)))
      (let ((a (place-of terminal line (min mark point)))
            (b (place-of terminal line (max mark point))))
        (and a b (cons a b))))))

;; The keyboard highlight is brought to what KEY-MARKED now says: the rows
;; whose highlighted cells are other ones are drawn again, as MARK does it for
;; the pointer, without the cursor, which ECHO draws for itself (issue #760).
(defun mark-keys (terminal line point)
  (let ((marked (key-marked terminal line point)))
    (when (or marked (terminal-keyed terminal))
      (unless (equal marked (terminal-marked terminal))
        (let ((before nil))
          (dotimes (row (terminal-rows terminal))
            (setq before (cons (lit terminal (row-number terminal row) (terminal-marked terminal)) before)))
          (setq before (nreverse before))
          (setf (terminal-marked terminal) marked
                (terminal-keyed terminal) (and marked t))
          (dotimes (row (terminal-rows terminal))
            (unless (equal (car before) (lit terminal (row-number terminal row) marked))
              (draw-row terminal row))
            (setq before (cdr before))))))) )

(defun echo (terminal line point)
  (let ((clara.syntax::*live* t))  ; a REPL line is coloured by *READTABLE* (issue #612)
  (clara:with-lock-held ((terminal-lock terminal))
    (let ((was (terminal-echoed terminal)) (marked (terminal-marked terminal)))
      ;; A line that changes takes away what is highlighted of it, or behind it, as in Emma
      ;; (issue #317): that is cells, and the text moves through them.
      (when (and marked (not (eq was line))
                 (not (string= was line))
                 (before-p (or (car (last (terminal-cells terminal))) (cons (terminal-count terminal) (terminal-column terminal)))
                           (cdr marked)))
        (mark terminal nil))
      ;; A keyboard highlight (issue #760) ends the moment the line's text changes: a
      ;; typed character, a paste or a cut has taken its place (TYPE-OVER). MARK-KEYS
      ;; below takes the highlight away once the anchor is gone.
      (when (and (terminal-mark terminal) (not (eq was line)) (not (string= was line)))
        (setf (terminal-mark terminal) nil)))
    (hide-cursor terminal)
    (let* ((shown (and (terminal-followed terminal) (row-number terminal 0)))
           (was (terminal-echoed terminal))
           ;; How many of the line's first characters did not change: what
           ;; READ-EDITED-LINE reckoned, so the whole line is not gone through
           ;; at each key of a long one that CTRL-V types (issue #164). It is
           ;; the same count that ALIKE gives, which the host tests still use.
           (same (or clara.console::*echo-same* (clara.console::alike was line)))
           (guides (terminal-guides terminal))
           (guide (and guides (clara.syntax:guide)))
           ;; So many blanks the line begins with: its guides are in those.
           (blanks (if guide
                       (let ((count 0))
                         (loop
                           (unless (and (< count (length line)) (char= (char line count) #\Space))
                             (return count))
                           (setq count (1+ count))))
                       0))
           (inks nil) (open nil) (again nil)
           ;; One character added at the end of the line is coloured by going
           ;; on from where the line was left, not by scanning the whole of it
           ;; again, so that a long line that CTRL-V types is not slow (issue
           ;; #164). SCANNED is the state at the end of the line as it was, and
           ;; SCANNED-AT its length. Anything else is scanned from the start.
           (on (and (= (terminal-scanned-at terminal) (length was))
                    (= same (length was))
                    (= (length line) (1+ same))
                    (= point (length line)))))
      (setf (terminal-scanned terminal)
            (clara.syntax:scan line
                               (if on (terminal-scanned terminal) (terminal-start terminal))
                               :line
                               (lambda (at depth opening)
                                 (when (>= at same)
                                   (setq inks (cons (cons at (clara.syntax:color depth)) inks)))
                                 ;; Is the character before the cursor a parenthesis that counts?
                                 (when (= at (1- point))
                                   (setq open opening)))
                               nil
                               (if on same 0))
            (terminal-scanned-at terminal) (length line))
      (setq inks (nreverse inks))
      (dotimes (i (- (length was) same))
        (when (take-back terminal t)
          (setq again t)))
      ;; A window that follows the cursor is drawn whole at the end (FOLLOW).
      (when (and again (not shown))
        (repaint terminal))
      (do ((at same (1+ at)))
          ((= at (length line)))
        (let ((ink (if (< at blanks)
                       (and (member at guides) guide)
                       (and inks (= (car (car inks)) at) (cdr (car inks))))))
          (when (and inks (= (car (car inks)) at))
            (setq inks (cdr inks)))
          (gain terminal (char line at) ink)))
      ;; A line that ends in the last cell of a row: the row that comes is begun, and the cursor
      ;; has a cell there (issue #322). TAKE-BACK goes back from it as from any row that a line
      ;; went on in.
      ;; It remembers that the row was begun for the cursor alone, and a new line written then is
      ;; that row (issue #684).
      (when (= (terminal-column terminal) (terminal-columns terminal))
        (new-row terminal t)
        (setf (terminal-begun terminal) t))
      (setf (terminal-echoed terminal) line
            (terminal-point terminal) (and (< point (length line))
                                           (nth (- (length line) 1 point) (terminal-cells terminal)))
            (terminal-match terminal) (and open (place terminal line open)))
      ;; The keyboard highlight, from the Shift anchor to the cursor, kept in
      ;; step with the line as it was drawn (issue #760).
      (mark-keys terminal line point)
      (follow terminal shown))
    (show-cursor terminal)
    (clara.windows:show (terminal-window terminal)))))

;; The window shows the row of the cursor, as Emma's does (issue #321): a
;; line can have more rows than the window, and the cursor can be taken
;; into one that has left it by its top. The window then shows the rows
;; from that one on, and as the cursor moves it shows as few rows other
;; than the last ones as it can: SHOWN is the number of the row that it
;; began with before the line changed, while it followed the cursor. Back
;; in the last rows, it shows those again. A window that shows other rows
;; because Page Up asked for them goes on showing them. What a window
;; draws while it shows rows from further back is drawn when it shows
;; them, so the window is drawn whole while it follows the cursor, and
;; once more when it stops.
(defun follow (terminal shown)
  (when (or (zerop (terminal-back terminal)) shown)
    (let* ((point (terminal-point terminal))
           (number (if point (car point) (terminal-count terminal)))
           ;; The number of the first row that the window shows when it shows the last ones.
           (start (+ (- (terminal-count terminal) (terminal-held terminal)) (top terminal)))
           (now (if shown (min shown start) start))
           (first (cond ((>= number start) start)
                        ((< number now) number)
                        ((>= number (+ now (terminal-rows terminal))) (- number (terminal-rows terminal) -1))
                        (t now)))
           (wanted (max 0 (min (top terminal) (- start first)))))
      (when (or (plusp wanted) shown)
        (setf (terminal-back terminal) wanted
              (terminal-followed terminal) (plusp wanted))
        (repaint terminal)))))

;;; What was typed before
;;;
;;; The lines that a REPL read in a window are remembered, the newest
;;; first, in one list for all the windows: they are prompts of the one
;;; world, so a line that was typed in one comes back in the next, and in a
;;; window that is opened when the first is long closed. While a REPL's
;;; line is read, the arrow up puts the line before it in its place, and
;;; the arrow down the line after it, down to the one that was being typed.
;;; With something typed at the prompt, the two arrows pass the lines that
;;; do not begin with that (issue #172). A line that the arrows have left
;;; is left as it stands, with what was typed into it, until the reading is
;;; over: only the line that is read in the end is remembered, as the
;;; newest. A line that some program reads is not remembered, and those two
;;; arrows mean nothing while it is typed.
;;;
;;; A line knows whether it went on with a form that the line before it
;;; began. Enter on a line that the arrows brought back has the next
;;; prompt begin with the line that went on from it, so the rest of a form
;;; of several lines comes back by itself (issue #171).
;;;
;;; The lines are written down as they are remembered, in /home/history.txt,
;;; and a world that starts takes them from there (lisp/system.lisp, issue
;;; #168): a world that a newer system made of the files has them, and so
;;; does one after a machine that stopped without a shutdown. The file has a
;;; line for each line, the oldest first. A line that went on with a form
;;; begins with a tab, which is no part of the line: a line that is typed
;;; has no tab, since the key types a space.

;; How many lines are remembered, the newest of them: a number, or NIL for
;; all of them, which is also what a value that is no number of lines comes
;; to. The lines are held to it whenever one is remembered, and when a
;; world takes them from the file.
(defvar *lines-kept* 1000)

;; The lines, the newest first: HISTORY. Each is a string, or (string) for
;; a line that went on with the form of the line before it.
(defvar *history* nil)
(defvar *history-lock* (clara:make-lock "history")) ; two windows may each have read a line

;; Who writes the lines down: a function of a text and whether that text
;; is all of the file, which is otherwise to go at the file's end. NIL
;; while nobody does; lisp/system.lisp sets it.
(defvar *keeper* nil)

(defun entry-line (entry)
  (if (consp entry) (car entry) entry))

;; The first of LINES, as many as may be remembered.
(defun newest (lines)
  (let ((kept *lines-kept*))
    (if (and (integerp kept) (>= kept 0) (> (length lines) kept))
        (subseq lines 0 kept)
        lines)))

;; What the file says of an entry: one line, which holds what could have
;; been typed, and the tab before it of a line that went on with a form.
(defun entry-text (entry)
  (let ((line (clara.console::typeable (entry-line entry))))
    (if (consp entry)
        (concatenate 'string (string #\Tab) line (string #\Newline))
        (concatenate 'string line (string #\Newline)))))

;; All of the file for ENTRIES, the newest first: the oldest line comes first.
(defun entries-text (entries)
  (with-output-to-string (out)
    (dolist (entry (reverse entries))
      (write-string (entry-text entry) out))))

;; The entries of a text of the file, the newest first. A line that says
;; nothing is no line, and a carriage return at the end of one, which some
;; editors write, is no part of it.
(defun text-entries (text)
  (let ((entries nil) (start 0) (end (length text)))
    (loop
      (when (>= start end)
        (return entries))
      (let* ((stop (or (position #\Newline text :start start) end))
             (last (if (and (> stop start) (char= (char text (1- stop)) #\Return)) (1- stop) stop))
             (continued (and (< start last) (char= (char text start) #\Tab)))
             (line (subseq text (if continued (1+ start) start) last)))
        (when (plusp (text-end line))
          (setq entries (cons (if continued (list line) line) entries)))
        (setq start (1+ stop))))))

;; The lines are written down, ALL of them, or ENTRY at the end of what
;; is there. Whoever writes says it when that cannot be done.
(defun keep-lines (entry)
  (let ((keeper *keeper*))
    (when keeper
      (if entry
          (funcall keeper (entry-text entry) nil)
          (funcall keeper (entries-text *history*) t)))))

;; A world has started, and TEXT is what the file says, or NIL when there is
;; no file: the lines are the file's, the newest of them, and a file that has
;; more than may be remembered is written again with those. Without a file the
;; lines are written down, when the world has any.
(defun lines-taken (text)
  (clara:with-lock-held (*history-lock*)
    (if text
        (let* ((entries (text-entries text)) (kept (newest entries)))
          (setq *history* kept)
          (unless (eq kept entries)
            (keep-lines nil)))
        (when *history*
          (keep-lines nil))))
  nil)

;; The lines that are remembered, the newest first, in a list that is the
;; caller's own. (SETF (HISTORY) lines) makes LINES those lines, and with
;; NIL there are none; the file is written again with them.
(defun history ()
  (mapcar #'entry-line *history*))

(defun set-history (lines)
  (let ((rest lines))
    (loop
      (when (null rest)
        (return))
      (unless (and (consp rest) (stringp (car rest)))
        (error "the lines that were typed before are a list of strings, and ~S is not one" lines))
      (setq rest (cdr rest))))
  (clara:with-lock-held (*history-lock*)
    (setq *history* (newest (copy-list lines)))
    (keep-lines nil))
  lines)

(defsetf history set-history)

;; LINE was read by a REPL, and is the newest of the lines from now
;; on: unless it says nothing, or is what the line before it was. CONTINUED
;; says that it went on with the form of the line before it. It is written
;; down at once.
(defun remember (line &optional continued)
  (when (plusp (text-end line))
    (clara:with-lock-held (*history-lock*)
      (unless (equal line (entry-line (car *history*)))
        (let ((entry (if continued (list line) line)))
          (setq *history* (newest (cons entry *history*)))
          (keep-lines entry))))))

;; Does CHARACTER take a cell of a row? The ones that only say how another
;; is shown take none.
(defun shows-p (character)
  (plusp (length (clara.draw:in-cells (string character)))))

;; Where the cursor goes from before the character POINT of LINE at the
;; arrow left, and at the arrow right: a character on, and past every
;; character there that takes no cell, so that each arrow moves it by
;; something that the row shows. NIL at the end of the line that the arrow
;; points to.
(defun leftwards (line point)
  (when (plusp point)
    (let ((at (1- point)))
      (loop
        (when (or (zerop at) (shows-p (char line at)))
          (return at))
        (setq at (1- at))))))

(defun rightwards (line point)
  (when (< point (length line))
    (let ((at (1+ point)))
      (loop
        (when (or (= at (length line)) (shows-p (char line at)))
          (return at))
        (setq at (1+ at))))))

;; WORD-CHARACTER-P, WORD-START (where a word begins that the cursor is in or
;; behind) and WORD-END (where it ends) are the console's: it loads first and
;; has the same three, and READ-TEXT-LINE below calls CLARA.CONSOLE's (issue
;; #756, #320). LEFTWARDS, RIGHTWARDS and CUT-OUT differ from the console's (a
;; cell that nothing shows, the window's clipboard), so the terminal keeps
;; those.

;; LINE without its characters from FROM to before TO, which are what was
;; cut last from then on, for every window (CLARA.WINDOWS:CLIPBOARD), as in
;; Emma; and the cursor stands where they stood. Two values.
(defun cut-out (line from to)
  (setf (clara.windows:clipboard) (subseq line from to))
  (values (concatenate 'string (subseq line 0 from) (subseq line to)) from))

;; Does LINE begin with PREFIX, the blanks at the start of either not
;; counted? Every line does with a prefix that is blanks alone.
(defun begins-with-p (prefix line)
  (let ((prefix (string-left-trim " " prefix)) (line (string-left-trim " " line)))
    (and (<= (length prefix) (length line)) (string= prefix line :end2 (length prefix)))))

;; The place in ENTRIES, the lines that the arrows go through, of the next
;; line that begins with PREFIX, from the place FROM on, one at a time by
;; STEP: NIL when there is none. A place before the first is the line that
;; is being typed.
(defun next-entry (entries from step prefix)
  (let ((at (+ from step)))
    (loop
      (when (or (< at 0) (>= at (length entries)))
        (return nil))
      (when (begins-with-p prefix (entry-line (nth at entries)))
        (return at))
      (setq at (+ at step)))))

;; The lines of ENTRIES after the one at the place AT that went on with
;; its form, one after the other, the next first: what the next prompts
;; begin with when that line is read (issue #171).
(defun form-rest (entries at)
  (let ((rest nil))
    (do ((place (1- at) (1- place)))
        ((< place 0))
      (let ((entry (nth place entries)))
        (unless (consp entry)
          (return))
        (setq rest (cons (car entry) rest))))
    (nreverse rest)))

;; The console loads before syntax and the REPL, so it cannot work out
;; the indentation itself (issue #531). It is handed two functions here: one
;; says whether a form is open that the next line goes on inside, and one how
;; far in that line begins, in columns of the form's text, from
;; CLARA.SYNTAX:INDENTATION over the form so far (CLARA.REPL:*BEGUN*).
;; The console draws every line behind a prompt of two columns, so the
;; indentation in columns is the count of blanks to give; a line that wrapped
;; is the rare case it does not adjust for.
(clara.console::provide-indent
 (lambda ()
   (let ((begun clara.repl:*begun*))
     (and (stringp begun) (plusp (length begun)))))
 (lambda ()
   (let ((begun clara.repl:*begun*))
     (and (stringp begun) (plusp (length begun))
          (values (clara.syntax:indentation (clara.syntax:scan begun nil :before nil)
                                            (lambda (tag) (declare (ignore tag)) begun)))))))

;; The console loads before syntax as well, so it is handed what a colour
;; needs (issue #150): CLARA.SYNTAX:SCAN, a function that gives the scan state
;; at the start of the line that is read (the form so far by the standard
;; reader, since the first prompt does not follow *READTABLE*, issue #612), and
;; the two functions that give the pixel of a level and of the hint block.
(clara.console::provide-syntax
 #'clara.syntax:scan
 (lambda ()
   (let ((begun clara.repl:*begun*))
     (and (stringp begun) (clara.syntax:scan begun nil :before nil))))
 #'clara.syntax:color
 #'clara.syntax:hint)

;; lisp/terminal.lisp keeps the one history, so it hands the console the lines
;; that a REPL read and a way to remember one (issue #167). GET gives them only
;; for a REPL line, the newest first; PUT remembers a line that the keyboard
;; typed at the first prompt, saying whether it went on with an open form, as
;; READ-TEXT-LINE does for a window's line.
(clara.console::provide-history
 (lambda ()
   (and (stringp clara.repl:*begun*) (history)))
 (lambda (line)
   (let ((begun clara.repl:*begun*))
     (when (stringp begun)
       (remember line (plusp (length begun)))))))

;; The next line that was typed, without its end, or NIL when no more is
;; coming, which is what Ctrl-D at the start of a line says. The cursor
;; shows for as long, and Ctrl-C is from now on for the thread that reads.
;; The arrows left and right, Home and End move the cursor in any line that
;; is read here, and so do Ctrl-A and Ctrl-E, to the two ends, and Alt or
;; Ctrl with the arrows left and right, a word at a time (issues #320 and
;; #705). Ctrl-K cuts the rest of the line, and Ctrl-W the word before the
;; cursor. A click puts the cursor where it is (PLACED), and Ctrl-X and
;; what types over what is highlighted take characters out (CUT). The
;; arrows up and down, with Ctrl or without, are for a REPL's line.
(defun read-text-line (terminal)
  (setf (terminal-thread terminal) (clara:current-thread)
        (terminal-reading terminal) t)
  (begin terminal)
  (cursor-shows terminal)
  (unwind-protect
       (let* ((begun clara.repl:*begun*)
              (listening (stringp begun))
              (going-on (and listening (plusp (length begun)))) ; the line goes on with a form
              (follows (and going-on (terminal-follows terminal))) ; the lines of that form that are to come
              (asked nil)   ; the lines that there were when an arrow first asked for them, the newest first
              (at -1)       ; the place there of the line that the window shows, or -1 for the one that is being typed
              (left nil)    ; what the arrows have left, as it was left: (place . line)
              (blanks (terminal-given terminal))
              (first (and follows +follows+))
              (drop nil)    ; the next Backspace or Delete takes out nothing, what was highlighted having gone
              (line (progn
                      (setf (terminal-follows terminal) nil)
                      (clara.console:read-edited-line
                       (lambda ()
                         (if first
                             (prog1 first (setq first nil))
                             ;; What the window manager puts among the keys, past the codes of
                             ;; characters, comes before the key that DROP is for, or not at all.
                             (loop
                               (let ((code (next-code terminal)))
                                 (cond ((not (and drop (< code char-code-limit)))
                                        (return code))
                                       (t
                                        (setq drop nil)
                                        (unless (or (= code 8) (= code 127))
                                          (return code))))))))
                       (terminal-stream terminal)
                       (lambda (line point) (echo terminal line point))
                       (lambda (code typed point)
                         (let ((shift (logtest code clara.input:+shift+))
                               (code (logandc2 code clara.input:+shift+)))
                         ;; Shift with a key that moves the cursor keeps a highlight from where the cursor
                         ;; stood when Shift first went down; any other key ends it (issue #760). Shift
                         ;; reaches here only on such a key (KEY-TYPED), and READ-EDITED-LINE has the rest
                         ;; of the code.
                         (clara:with-lock-held ((terminal-lock terminal))
                           (if shift
                               (unless (terminal-mark terminal)
                                 (setf (terminal-mark terminal) point))
                               (setf (terminal-mark terminal) nil)))
                         (flet ((goes-to (place)
                                  ;; The line that the window shows is left as it stands, and the one at PLACE comes.
                                  (setq left (acons at typed (remove at left :key #'car))
                                        at place)
                                  (or (cdr (assoc place left)) (entry-line (nth place asked)))))
                           (cond ((= code +pasted+)
                                  ;; The line was pasted: it has its own blanks, and loses the ones that it was given.
                                  (when (and (plusp (length blanks)) (string= typed blanks))
                                    (values "" 0)))
                                 ((= code +placed+)
                                  (let ((placed (terminal-placed terminal)))
                                    (setf (terminal-placed terminal) nil)
                                    (when (and placed (eq (car placed) typed) (<= (cdr placed) (length typed)))
                                      (values typed (cdr placed)))))
                                 ((= code +cut+)
                                  (multiple-value-bind (part swallow) (take-cut terminal typed)
                                    (when part
                                      (setq drop swallow)
                                      (values (concatenate 'string (subseq typed 0 (car part)) (subseq typed (cdr part)))
                                              (car part)))))
                                 ((= code +follows+)
                                  (values (car follows) (length (car follows))))
                                 ((= code clara.input:+left+)
                                  (let ((to (leftwards typed point)))
                                    (when to
                                      (values typed to))))
                                 ((= code clara.input:+right+)
                                  (let ((to (rightwards typed point)))
                                    (when to
                                      (values typed to))))
                                 ((or (= code clara.input:+home+) (= code 1))
                                  (values typed 0))
                                 ((or (= code clara.input:+end+) (= code 5))
                                  (values typed (length typed)))
                                 ;; Ctrl with an arrow to the side moves by a word, as Alt does (issue #705).
                                 ((or (= code (+ clara.input:+alt+ clara.input:+left+))
                                      (= code (+ clara.input:+control+ clara.input:+left+)))
                                  (let ((to (clara.console::word-start typed point)))
                                    (when to
                                      (values typed to))))
                                 ((or (= code (+ clara.input:+alt+ clara.input:+right+))
                                      (= code (+ clara.input:+control+ clara.input:+right+)))
                                  (let ((to (clara.console::word-end typed point)))
                                    (when to
                                      (values typed to))))
                                 ((= code 11)
                                  (when (< point (length typed))
                                    (cut-out typed point (length typed))))
                                 ((= code 23)
                                  (let ((to (clara.console::word-start typed point)))
                                    (when to
                                      (cut-out typed to point))))
                                 ((not listening)
                                  nil)
                                 ((or (= code clara.input:+up+) (= code (+ clara.input:+control+ clara.input:+up+)))
                                  (unless asked
                                    (setq asked *history*))
                                  (let ((place (next-entry asked at 1 (if (= at -1) typed (cdr (assoc -1 left))))))
                                    (when place
                                      (goes-to place))))
                                 ((and (or (= code clara.input:+down+) (= code (+ clara.input:+control+ clara.input:+down+)))
                                       (>= at 0))
                                  (goes-to (or (next-entry asked at -1 (cdr (assoc -1 left))) -1)))))))
                       blanks))))
         ;; A line of the REPL's is one that the next may go on from, and that the arrows bring back.
         (when (and line listening)
           (clara:with-lock-held ((terminal-lock terminal))
             (setf (terminal-lines terminal) (cons (cons line (terminal-cells terminal)) (terminal-lines terminal))))
           (remember line going-on)
           ;; A line that the arrows brought back has the next prompt begin with the line that went on
           ;; from it, and so on through its form.
           (setf (terminal-follows terminal) (if (>= at 0) (form-rest asked at) (cdr follows))))
         line)
    (setf (terminal-reading terminal) nil
          (terminal-point terminal) nil
          (terminal-match terminal) nil)
    (clara:with-lock-held ((terminal-lock terminal))
      ;; The window shows the last rows again, where the answer goes.
      (when (terminal-followed terminal)
        (setf (terminal-back terminal) 0
              (terminal-followed terminal) nil)
        (repaint terminal)))
    (cursor-shows terminal)))

;;; Another size
;;;
;;; The window of a terminal takes any size that it is wished to have
;;; (CLARA.WINDOWS:NEW-SURFACE). Its cells are as many as that has room
;;; for, counted from its upper left corner, and what is left over at the
;;; right and at the bottom is blank. With more rows or fewer, the window
;;; shows more or fewer of the rows that there are. At another width the
;;; rows are laid out again. A line that was longer than a row went on in
;;; the next, and the rows say so (JOINED): so they say what the lines
;;; were, and each line is as many rows as it takes at the new width. What
;;; the terminal remembers of places, where each character of the line that
;;; is being read was drawn, the parenthesis that the hint is for, what is
;;; highlighted, the row that the window begins with when it looks back,
;;; goes with the text to where that is then.

;; What the row at PLACE says, of the rows that there are, the one that is
;; being written being the last of them: what it says, its cells in other
;; colours, and whether its line goes on in the next row. The row that is
;; being written says as much as was written of it, spaces and all.
(defun any-row (terminal place)
  (if (< place (terminal-held terminal))
      (values (kept-row terminal place) (kept-tints terminal place) (kept-joined terminal place) (kept-notes terminal place))
      (let ((line (terminal-line terminal)))
        (values (subseq line 0 (max (text-end line) (min (terminal-column terminal) (length line))))
                (terminal-tints terminal)
                nil
                (terminal-notes terminal)))))

;; Was the last cell of a row that says SAYS, of COLUMNS cells, left to
;; nobody? An emoji came next, which begins the row after it (MAKE-ROOM).
(defun spare-p (says columns)
  (and (> columns 1) (= (length says) columns)
       (char= (char says (1- columns)) clara.draw:+taken+)
       (not (clara.draw:emoji-p (char says (- columns 2))))))

;; TEXT, the cells of a line, as rows of COLUMNS cells: a list of the rows
;; in order, each (says tints notes start), what it says, its cells in other
;; colours, of which INKS are the line's, each (place . pixel), its cells
;; that have a note, of which NOTES are the line's (issue #182), and where in
;; TEXT it begins. Every row but the last is written to its last cell, but
;; for a cell before an emoji that had no room for its two.
(defun wrapped (text inks notes columns)
  ;; A line with a tab in it (one #\Tab for each tab, which LAY-OUT puts back
  ;; from the tab notes, issue #371) is laid out a cell at a time, the tab as
  ;; the spaces its place needs. A line with none is laid out as it always
  ;; was, so every row that has no tab is what it was.
  (if (find #\Tab text)
      (wrapped/tabs text inks notes columns)
      (let ((at 0) (end (length text)) (rows nil))
        (loop
          (let* ((full (min end (+ at columns)))
                 (spare (and (< full end) (> columns 1) (char= (char text full) clara.draw:+taken+)
                             (clara.draw:emoji-p (char text (1- full)))))
                 (stop (if spare (1- full) full))
                 (says (subseq text at stop))
                 (tints nil)
                 (cells nil))
            (dolist (ink inks)
              (when (and (<= at (car ink)) (< (car ink) stop))
                (setq tints (cons (cons (- (car ink) at) (cdr ink)) tints))))
            (dolist (note notes)
              (when (and (<= at (car note)) (< (car note) stop))
                (setq cells (cons (cons (- (car note) at) (cdr note)) cells))))
            (setq rows (cons (list (if spare (concatenate 'string says (string clara.draw:+taken+)) says) tints cells at) rows))
            (when (= stop end)
              ;; A line with no tab has no cell that moves at a width change, so
              ;; each row's expansion map is NIL: a cell is the cell it was (#764).
              (let ((result (nreverse rows)))
                (return (values result (make-list (length result))))))
            (setq at stop))))))

;; TEXT holds one #\Tab for each tab. Lay it out COLUMNS cells to the row,
;; a tab as the spaces its place needs: to the next column that is a
;; multiple of eight, or to the row's end, as a tab is written (TAB). Each
;; row is (says tints cells start), as WRAPPED has it, and the cells of each
;; tab are noted again (issue #371) so another width lays them out afresh.
;; INKS and NOTES are the line's colours and notes, by offset in TEXT, and a
;; tab is never a colour's cell. A place that TEXT does not reach by its
;; cells is left where WRAPPED's STARTS put it, which is right while the line
;; it is in has no tab (a line that is typed has none).
(defun wrapped/tabs (text inks notes columns)
  (let ((end (length text)) (rows nil) (offsets nil) (rowstart 0))
    (loop
      (let ((says (make-string-output-stream))
            (col 0)
            (cells nil)
            (offs (make-array columns :initial-element nil))
            (o rowstart))
        (loop
          (when (or (= col columns) (>= o end))
            (return))
          (let ((ch (char text o)))
            (cond ((char= ch #\Tab)
                   (let ((first t))
                     (loop
                       (when (= col columns)
                         (return))
                       (write-char #\Space says)
                       (setf (aref offs col) o)
                       (setq cells (cons (cons col (make-note :tab (if first :start t))) cells)
                             first nil
                             col (1+ col))
                       (when (zerop (mod col 8))
                         (return))))
                   (incf o))
                  ((and (= col (1- columns)) (< (1+ o) end)
                        (char= (char text (1+ o)) clara.draw:+taken+) (clara.draw:emoji-p ch))
                   ;; an emoji with no room for its two cells: the last is nobody's
                   (write-char clara.draw:+taken+ says)
                   (setq col (1+ col)))
                  (t
                   (write-char ch says)
                   (setf (aref offs col) o)
                   (setq col (1+ col))
                   (incf o)))))
        (let ((text2 (get-output-stream-string says)) (tints nil))
          (dolist (ink inks)
            (let ((c (position (car ink) offs :end col)))
              (when c
                (setq tints (cons (cons c (cdr ink)) tints)))))
          (dolist (note notes)
            (let ((c (position (car note) offs :end col)))
              (when c
                (setq cells (cons (cons c (cdr note)) cells)))))
          (setq rows (cons (list text2 tints cells rowstart) rows)
                ;; OFFS maps each cell of the row to the place in TEXT it came
                ;; from (a tab's run to the tab's one place), so MOVED can find a
                ;; place anew once a tab is as wide as this width needs it (#764).
                offsets (cons offs offsets)))
        (setq rowstart o)
        (when (>= o end)
          (return (values (nreverse rows) (nreverse offsets))))))))

;; A row of a line that is being laid out again, with each tab put back as
;; one #\Tab (issue #371): TEXT is what the row says, TINTS its colours and
;; CELLS its notes, each by column. A tab's cells are noted (:START for the
;; first, T for the rest), so the run becomes one #\Tab, and the colours and
;; notes past it move back to match. A trailing tab, whose spaces a kept row
;; drops, is put back from its note even past the end of TEXT. A row with no
;; tab note is given back as it is. What comes back is the text, the colours
;; and the notes without the tab notes.
;; A fourth value comes back too: an array that maps each cell of the row as
;; it was to its cell in the text with tabs (a tab's run to the tab's one
;; cell), so the place that the next character goes, which is a cell of the
;; row that is being written, is found in the text with tabs. It is NIL when
;; the row has no tab, and the cell is then the cell as it was.
(defun collapse-row (text tints cells)
  (if (notany (lambda (cell) (note-tab (cdr cell))) cells)
      (values text tints cells nil)
      (let* ((wide (max (length text) (1+ (loop for cell in cells when (note-tab (cdr cell)) maximize (car cell)))))
             (tab (make-array wide :initial-element nil))
             (map (make-array (1+ wide)))
             (out (make-string-output-stream))
             (new 0) (o 0))
        (dolist (cell cells)
          (when (note-tab (cdr cell))
            (setf (aref tab (car cell)) (note-tab (cdr cell)))))
        (loop
          (when (= o wide)
            (return))
          (cond ((eq (aref tab o) :start)
                 (setf (aref map o) new)
                 (write-char #\Tab out)
                 (setq new (1+ new) o (1+ o))
                 (loop while (and (< o wide) (eq (aref tab o) t))
                       do (setf (aref map o) (1- new)) (setq o (1+ o))))
                (t
                 (setf (aref map o) new)
                 (write-char (if (< o (length text)) (char text o) #\Space) out)
                 (setq new (1+ new) o (1+ o)))))
        (setf (aref map wide) new)
        (values (get-output-stream-string out)
                (loop for tnt in tints when (< (car tnt) wide) collect (cons (aref map (car tnt)) (cdr tnt)))
                (loop for cell in cells
                      when (and (< (car cell) wide) (not (note-tab (cdr cell))))
                        collect (cons (aref map (car cell)) (cdr cell)))
                map))))

;; The numbers of the rows that the terminal remembers a place in, and
;; NUMBER with them: each once.
(defun remembered-rows (terminal number)
  (let ((rows (list number)))
    (dolist (cell (terminal-cells terminal))
      (unless (member (car cell) rows)
        (setq rows (cons (car cell) rows))))
    (dolist (entry (terminal-lines terminal))
      (dolist (cell (cdr entry))
        (unless (member (car cell) rows)
          (setq rows (cons (car cell) rows)))))
    (dolist (place (list (terminal-point terminal) (terminal-match terminal) (terminal-pressed terminal)
                         (car (terminal-marked terminal)) (cdr (terminal-marked terminal))))
      (when (and place (not (member (car place) rows)))
        (setq rows (cons (car place) rows))))
    rows))

;; Where a place of the rows is once they have been laid out again: PLACE
;; is (row . column), the row by its number, and SPOTS has, for each row
;; that a place was remembered in, (number first place length map . records):
;; the number that the first row of its line has now, where in the line the
;; row began and how much of the line it held, the row's tab map (NIL for a
;; row with no tab), and a record for each of the line's rows as it is now.
;; Each record is (start width . offs): where the row begins in the line,
;; how many cells wide it is, and the place in the line each of its cells
;; came from (NIL when the row has no tab, so a cell is the cell it was). A
;; place in a row that SPOTS does not have, one that is kept no longer, is
;; left as it is.
;;
;; A tab is as wide as its place needs, and that width changes with the
;; width of the window (issue #371). So a column of the old row is first put
;; through the tab map (COLLAPSE-ROW), which gives the place it was in the
;; line with each tab as one character; then OFFS of the row it lands in
;; gives the cell that place has at the new width (issue #764). Without
;; that, a highlight across a tab drifted by the tab's change in width at a
;; resize, either way the width changed.
(defun moved (place spots)
  (let ((spot (and place (assoc (car place) spots))))
    (if spot
        (let* ((map (car (cddddr spot)))
               (column (cdr place))
               (collapsed (if map (aref map (min column (1- (length map)))) column))
               (at (+ (caddr spot) (min collapsed (cadddr spot))))
               (row (cadr spot))
               (records (cdr (cddddr spot))))
          (loop
            (let ((record (car records)) (next (cadr records)))
              (when (or (null next) (< at (car next)))
                (return (cons row
                              (let ((start (car record)) (width (cadr record)) (offs (cddr record)))
                                (if offs
                                    (or (position at offs :end width) width)
                                    (- at start))))))
              (setq row (1+ row)
                    records (cdr records)))))
        place)))

;; The rows are laid out again, COLUMNS cells to the row: the lines that
;; they are of are put together, and each is as many rows as it takes
;; then. The oldest row that is kept keeps its number, and what the
;; terminal remembers of places is told where they are now. The row that is
;; being written is the last row of the last line; the next character goes
;; where it went in that line, or to the start of that row when the line
;; has been written back over (a carriage return) and that place is in a
;; row before it now. What comes back is the number that the row of the
;; number TOP has now, or the one that begins with what it began with.
(defun lay-out (terminal columns top)
  (let* ((was (terminal-columns terminal)) (held (terminal-held terminal))
         (first (- (terminal-count terminal) held))
         (wanted (remembered-rows terminal top))
         (rows nil) (made 0)            ; the rows as they are now, the newest first, each (says tints joined notes)
         (parts nil) (inks nil) (notes nil) (length 0) (inside nil) ; the line that is being put together: what its rows
         (seen nil)                     ;   said, and the rows of it that a place is remembered in: (number place length)
         (spots nil)
         (column 0))                    ; where the next character goes, in the last row
    (dotimes (place (1+ held))
      (multiple-value-bind (says tints joined cells) (any-row terminal place)
        (let ((number (+ first place)))
          (if (and (not inside) (not joined) (< place held) (<= (length says) columns) (not (member number wanted))
                   ;; but a row with a tab is laid out again, as wide as the tab's place needs (issue #371)
                   (notany (lambda (cell) (note-tab (cdr cell))) cells))
              ;; A line of one row that has room as it is.
              (setq rows (cons (list says tints nil cells) rows)
                    made (1+ made))
              (let ((text (cond ((not joined) says)
                                ((spare-p says was) (subseq says 0 (1- was)))
                                (t (padded says was))))
                    (map nil))
                ;; A tab in the row becomes one #\Tab again, and the colours and
                ;; notes past it move back, before the line is laid out (issue #371).
                (multiple-value-setq (text tints cells map) (collapse-row text tints cells))
                (when (member number wanted)
                  ;; The row's tab map goes with it, so MOVED can put a column of
                  ;; the old row through the tab before it finds it anew (issue #764).
                  (setq seen (cons (list number length (length text) map) seen)))
                (dolist (tint tints)
                  (when (< (car tint) (length text))
                    (setq inks (cons (cons (+ length (car tint)) (cdr tint)) inks))))
                (dolist (note cells)
                  (when (< (car note) (length text))
                    (setq notes (cons (cons (+ length (car note)) (cdr note)) notes))))
                (when (= place held)
                  ;; The next character goes where it did in the line; with a tab
                  ;; in the row, that cell is where the tab map puts it (issue #371).
                  (setq column (+ length (if map
                                             (aref map (min (terminal-column terminal) (1- (length map))))
                                             (terminal-column terminal)))))
                (setq parts (cons text parts)
                      length (+ length (length text))
                      inside joined)
                (unless joined
                  ;; The line is whole.
                  (multiple-value-bind (laid expands)
                      (wrapped (if (cdr parts)
                                   (with-output-to-string (out)
                                     (dolist (part (reverse parts))
                                       (write-string part out)))
                                   (car parts))
                               inks notes columns)
                    (let ((starts (mapcar #'cadddr laid))
                          ;; One record for each row of the line as it is now, so
                          ;; MOVED can place a highlight at either width (#764).
                          (records (mapcar (lambda (row off) (list* (cadddr row) (length (car row)) off))
                                           laid expands)))
                    (dolist (entry seen)
                      (setq spots (cons (list* (car entry) (+ first made) (cadr entry) (caddr entry) (cadddr entry) records)
                                        spots)))
                    (when (= place held)
                      (setq column (max 0 (min columns (- column (car (last starts)))))))
                    (loop
                      (when (null laid)
                        (return))
                      (let ((says (car (car laid))) (more (cdr laid)))
                        ;; A kept row keeps no spaces at its end; only the row
                        ;; that is being written (the last of the last line) does,
                        ;; so a tab's trailing spaces are kept there alone (#371).
                        (setq rows (cons (list (if (or more (< place held)) (subseq says 0 (text-end says)) says)
                                              (cadr (car laid))
                                              (and more t) (caddr (car laid)))
                                         rows)
                              made (1+ made)
                              laid more)))
                    (setq parts nil
                          inks nil
                          notes nil
                          length 0
                          seen nil)))))))))
    ;; The last of the rows is the one that is being written; the others are
    ;; kept, the newest of them, as many as may be.
    (let* ((last (car rows)) (limit (limit terminal))
           (kept (if limit (min (1- made) limit) (1- made)))
           (size (max +ring+ kept))
           (says (make-array size :initial-element ""))
           (tinted (make-array size :initial-element nil))
           (joined (make-array size :initial-element nil))
           (noted (make-array size :initial-element nil))
           (line (make-string columns :initial-element #\Space))
           (rest (cdr rows)))
      (dotimes (i kept)
        (let ((row (car rest)) (at (- kept i 1)))
          (setf (aref says at) (car row)
                (aref tinted at) (cadr row)
                (aref joined at) (caddr row)
                (aref noted at) (cadddr row))
          (setq rest (cdr rest))))
      (dotimes (i (min columns (length (car last))))
        (setf (char line i) (char (car last) i)))
      (setf (terminal-columns terminal) columns
            (terminal-line terminal) line
            (terminal-tints terminal) (cadr last)
            (terminal-notes terminal) (cadddr last)
            (terminal-column terminal) column
            (terminal-kept terminal) says
            (terminal-tinted terminal) tinted
            (terminal-joined terminal) joined
            (terminal-noted terminal) noted
            (terminal-oldest terminal) 0
            (terminal-held terminal) kept
            (terminal-count terminal) (+ first (1- made))
            (terminal-cells terminal) (mapcar (lambda (cell) (moved cell spots)) (terminal-cells terminal))
            (terminal-lines terminal) (mapcar (lambda (entry)
                                                (cons (car entry) (mapcar (lambda (cell) (moved cell spots)) (cdr entry))))
                                              (terminal-lines terminal))
            (terminal-point terminal) (moved (terminal-point terminal) spots)
            (terminal-match terminal) (moved (terminal-match terminal) spots)
            (terminal-pressed terminal) (moved (terminal-pressed terminal) spots)
            (terminal-marked terminal) (and (terminal-marked terminal)
                                            (cons (moved (car (terminal-marked terminal)) spots)
                                                  (moved (cdr (terminal-marked terminal)) spots))))
      (car (moved (cons top 0) spots)))))

;; The window is wished WIDTH by HEIGHT pixels, and is that large from now
;; on, or as large as one cell where that is smaller: the terminal has the
;; columns and the rows that there is room for, and its rows are laid out
;; again when the columns are other ones. A window that showed the last
;; rows shows the last rows, and one that looked back still begins with
;; what it began with, as far as there are rows enough after that. This is
;; called by whoever wished for the size, in that thread, and has the lock
;; that everything has that draws here.
(defun resize (terminal width height)
  (clara:with-lock-held ((terminal-lock terminal))
    (let* ((width (max width (terminal-wide terminal) 24))
           (height (max height (terminal-high terminal)))
           (columns (floor width (terminal-wide terminal)))
           (rows (floor height (terminal-high terminal)))
           ;; A window that followed the cursor shows the last rows, until the cursor is drawn again.
           (back (if (terminal-followed terminal) 0 (terminal-back terminal)))
           (top (row-number terminal 0))
           (surface (clara.windows:new-surface (terminal-window terminal) width height)))
      (setf (terminal-surface terminal) surface
            (terminal-cursor terminal) nil
            (terminal-hint terminal) nil
            (terminal-rows terminal) rows
            (terminal-followed terminal) nil)
      (unless (= columns (terminal-columns terminal))
        ;; The rows of a line are other ones: a row that was begun for the cursor is one no longer.
        (setf (terminal-begun terminal) nil)
        (setq top (lay-out terminal columns top)))
      (setf (terminal-row terminal) (min (terminal-held terminal) (1- rows))
            (terminal-back terminal) 0)
      (when (plusp back)
        (setf (terminal-back terminal)
              (max 0 (min (top terminal) (- (row-number terminal 0) top)))))
      (clara.draw:fill-rectangle surface 0 0 width height (terminal-paper terminal))
      (repaint terminal)
      (show-cursor terminal)
      (clara.windows:show (terminal-window terminal))))
  nil)

;; The terminal takes the font FONT, keeping the columns and the rows that
;; it has (issue #176): its cells are as large as the font asks, and the
;; window is wished the size that the font needs. When that size has no room
;; on the screen the terminal keeps the font that it had, and says so.
;; CLARA.WINDOWS:*TEXT-FONT* stays the font that the next window opens in.
;; A program calls this; the keys Ctrl with + and Ctrl with - do it in the
;; window. It has the terminal's lock, and the window manager's by way of
;; NEW-SURFACE, and returns the font when it took, or NIL when it did not.
(defun set-font (terminal font)
  (let* ((wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (width (max 24 (* (terminal-columns terminal) wide)))
         (height (* (terminal-rows terminal) high))
         (screen (clara.draw:screen)))
    (cond ((and screen (or (> width (clara.draw:surface-width screen))
                           (> height (clara.draw:surface-height screen))))
           (write-text terminal (format nil "~&the font stays: ~D by ~D cells in it would not fit the screen~%"
                                        (terminal-columns terminal) (terminal-rows terminal)))
           nil)
          (t
           (clara:with-lock-held ((terminal-lock terminal))
             (let ((surface (clara.windows:new-surface (terminal-window terminal) width height)))
               (setf (terminal-font terminal) font
                     (terminal-wide terminal) wide
                     (terminal-high terminal) high
                     (terminal-surface terminal) surface
                     (terminal-cursor terminal) nil
                     (terminal-hint terminal) nil)
               (clara.draw:fill-rectangle surface 0 0 width height (terminal-paper terminal))
               (repaint terminal)
               (show-cursor terminal)
               (clara.windows:show (terminal-window terminal))))
           font))))

;; The next of the sizes that a window's letters step through, the larger
;; one when LARGER and the smaller one otherwise, or NIL when SIZE is
;; already the largest or the smallest (issue #176). Emma, Jaid and Parker
;; call this for their own keys, as the terminal does for Ctrl with + and
;; Ctrl with -: the one step is here, so that the four windows go by the
;; same sizes.
(defun next-size (size larger)
  (let ((next (if larger (1+ size) (1- size))))
    (and (<= +least-size+ next +most-size+) next)))

;; The terminal takes the next larger or the next smaller of those sizes,
;; keeping its family, its bold and italic, and its lines (issue #176):
;; LARGER tells which. A window of the console's letters has no such sizes
;; and keeps them. The step is refused in words when the window would not
;; fit the screen, as SET-FONT does it, and then nothing changes. True when
;; the font changed.
(defun step-font (terminal larger)
  (let ((font (terminal-font terminal)))
    (when font
      (let ((next (next-size (clara.type:font-size font) larger)))
        (when next
          (and (set-font terminal (clara.type:font (clara.type:font-name font) next
                                                   :bold (clara.type:font-bold-p font)
                                                   :italic (clara.type:font-italic-p font)
                                                   :underline (clara.type:font-underline-p font)
                                                   :strike (clara.type:font-strike-p font)))
               t))))))

;;; One font, in styles (issue #182)
;;;
;;; A program that writes to a terminal's stream can have words of it bold,
;;; italic, underlined or struck through, around WITH-STYLE: the terminal
;;; is written in its one font, and a row keeps the style of each cell as it
;;; keeps the colour. The letters move on as far as the upright, which holds
;;; in Mono, so the cells stay in step. The console's letters have no such
;;; styles, so a terminal in them, the serial port and the first prompt get
;;; plain text.

;; FONT in the style STYLE, a mask of +BOLD+ and the rest, for the cells
;; that a row keeps a style of: a variant of FONT, which CLARA.TYPE caches,
;; with the style added to what the font already is. FONT itself for the
;; plain style, and for the console's letters (NIL), which have no variants.
(defun styled-font (font style)
  (if (or (null font) (= style 0))
      font
      (clara.type:font (clara.type:font-name font) (clara.type:font-size font)
                       :bold (or (logtest style +bold+) (clara.type:font-bold-p font))
                       :italic (or (logtest style +italic+) (clara.type:font-italic-p font))
                       :underline (or (logtest style +underline+) (clara.type:font-underline-p font))
                       :strike (or (logtest style +strike+) (clara.type:font-strike-p font)))))

;; What a program writes to TERMINAL's stream in the body is written in the
;; style that the keywords ask for: :BOLD, :ITALIC, :UNDERLINE and :STRIKE,
;; each true or not (issue #182). The style before is put back after,
;; whichever way the body leaves. A nested WITH-STYLE sets the style of its
;; body outright, not added to the one around it.
(defmacro with-style ((terminal &key bold italic underline strike) &body body)
  (let ((g (gensym)) (saved (gensym)))
    `(let* ((,g ,terminal) (,saved (terminal-style ,g)))
       (unwind-protect
            (progn
              (setf (terminal-style ,g) (logior (if ,bold +bold+ 0) (if ,italic +italic+ 0)
                                                (if ,underline +underline+ 0) (if ,strike +strike+ 0)))
              ,@body)
         (setf (terminal-style ,g) ,saved)))))

;;; A terminal

;; A window of COLUMNS by ROWS cells with that title, and the terminal in
;; it, whose stream is TERMINAL-STREAM. The window is the thread's that
;; opens it, like any other (CLARA.WINDOWS:OPEN-WINDOW, which X, Y and
;; CLOSE are for). What is typed in it is the stream's to give back, but for
;; Page Up and Page Down, and for the keys that copy; and the pointer
;; highlights what its rows say. The window takes other sizes, and the
;; terminal has the columns and the rows then that there is room for
;; (RESIZE). Its text is written in FONT, one of
;; CLARA.TYPE:FONT's, or in the console's letters with NIL: the one that
;; CLARA.WINDOWS:*TEXT-FONT* says, when the terminal is told nothing. With
;; DROP, a text that the pointer carries and lets go on the window is typed
;; there, as Ctrl-V types what was copied (issue #191).
(defun open-terminal (title &key (columns 80) (rows 24) x y close drop (font (clara.windows:text-font)))
  (unless (and (integerp columns) (integerp rows) (plusp columns) (plusp rows))
    (error "a terminal has a number of columns and of rows, and ~S by ~S are not that" columns rows))
  (let* ((wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (terminal (make-terminal :columns columns :rows rows :font font :wide wide :high high
                                  :title title
                                  :line (make-string columns :initial-element #\Space)
                                  :kept (make-array +ring+ :initial-element "")
                                  :tinted (make-array +ring+ :initial-element nil)
                                  :joined (make-array +ring+ :initial-element nil)
                                  :noted (make-array +ring+ :initial-element nil)
                                  :ink (clara.draw:color 232 227 244) :paper (clara.draw:color 30 27 46)
                                  :lock (clara:make-lock "terminal") :keys-lock (clara:make-lock "keys")
                                  :typed (clara:make-event "typed")))
         (window (clara.windows:open-window title (* columns wide) (* rows high)
                                            :x x :y y :close close
                                            :key (lambda (code) (key-typed terminal code))
                                            :pointer (lambda (x y buttons) (pointed terminal x y buttons))
                                            :drag (lambda (x y buttons) (dragged terminal x y buttons))
                                            :click (lambda (x y count) (clicked terminal x y count))
                                            :wheel (lambda (steps) (wheeled terminal steps))
                                            :drop (and drop (lambda (x y text)
                                                              (declare (ignore x y))
                                                              (paste terminal text)))
                                            :resize (lambda (width height) (resize terminal width height)))))
    (setf (terminal-window terminal) window
          (terminal-surface terminal) (clara.windows:window-surface window)
          (terminal-stream terminal) (clara:make-stream :write-string (lambda (string) (write-text terminal string))
                                                        :read-line (lambda () (read-text-line terminal))))
    terminal))

;;; The REPL
;;;
;;; An application, for the launcher: a terminal of 80 by 24 cells, or as
;;; many as the screen has room for in the font that its text is written
;;; in, and the REPL reading from it and writing to it, with a package
;;; of its own to be in. Ctrl-D at its prompt ends it, and so does the close
;;; box; either way the window goes with it. A form that fails here stops
;;; in the debugger (CLARA.REPL:*DEBUGGER*), where the console gives it
;;; up: somebody is at a window, and what the console is typed at may be a
;;; script.

(defun repl (&key (font (clara.windows:text-font)))
  (let* ((screen (clara.draw:screen))
         (thread (clara:current-thread))
         (terminal (open-terminal
                    "REPL"
                    :columns (max 20 (min 80 (floor (- (clara.draw:surface-width screen) 48) (clara.draw:cell-width font))))
                    :rows (max 4 (min 24 (floor (- (clara.draw:surface-height screen) 120) (clara.draw:cell-height font))))
                    :font font :drop t
                    :close (lambda () (clara:destroy-thread thread))))
         (*standard-output* (terminal-stream terminal))
         (*standard-input* (terminal-stream terminal))
         (*terminal-io* (terminal-stream terminal))
         (*package* (find-package "COMMON-LISP-USER"))
         (clara.repl:*debugger* t))
    (write-line "ClaraOS: a form is evaluated, Ctrl-C stops it, and Ctrl-D closes the window")
    ;; A condition that comes all the way out of the REPL is said, and
    ;; the REPL goes on.
    (loop
      (handler-case (return (clara.repl:answer-lines))
        (serious-condition (condition)
          (fresh-line)
          (format t "error: ~A~%" condition))))))

(clara.windows:define-application "REPL" #'repl)

;;; The debugger of a thread in a window of its own (issue #454)
;;;
;;; An error that nothing handled in a thread that may have a debugger
;;; (CLARA.REPL::RUN-DEBUGGED) opens a terminal for it, with the name
;;; of the thread in its title, and the debugger reads and writes there
;;; with the thread's restarts and the one that ends the thread, which is
;;; what TOP, Ctrl-D and the close box do. The window goes when the
;;; debugger is left. The ten variables of a prompt are the window's own.
;;; With no window manager, or no window to be had, nothing is done, and
;;; the error ends the thread.
(defun window-debugger (condition)
  (when (and (clara.windows:running-p) clara.repl::*thread-end*)
    (let* ((thread (clara:current-thread))
           (font (clara.windows:text-font))
           (screen (clara.draw:screen))
           (terminal (ignore-errors        ; as large as a REPL's window
                      (open-terminal (format nil "Debugger: ~A" (clara:thread-name thread))
                                     :columns (max 20 (min 80 (floor (- (clara.draw:surface-width screen) 48)
                                                                     (clara.draw:cell-width font))))
                                     :rows (max 4 (min 24 (floor (- (clara.draw:surface-height screen) 120)
                                                                 (clara.draw:cell-height font))))
                                     :font font :drop t
                                     :close (lambda () (clara:destroy-thread thread))))))
      (when terminal
        (unwind-protect
             (let* ((stream (terminal-stream terminal))
                    (*debug-io* stream) (*query-io* stream) (*terminal-io* stream)
                    (*standard-output* stream) (*standard-input* stream)
                    (* nil) (** nil) (*** nil) (+ nil) (++ nil) (+++ nil) (/ nil) (// nil) (/// nil) (- nil)
                    (clara.repl:*debugger* t)
                    (clara.repl::*top* clara.repl::*thread-end*)
                    (clara.repl::*level* 0))
               (invoke-debugger condition))
          (clara.windows:close-window (terminal-window terminal)))))))

(setq clara.repl::*window-debugger* #'window-debugger)

;;; The applications that come with the system, after the REPL in the
;;; launcher's list. Each is a file of its own among the system's, which
;;; nobody loads until the application is picked: lisp/emma.lisp, the
;;; editor, lisp/jaid.lisp, the file browser, lisp/ares.lisp, the web
;;; browser, lisp/settings.lisp, what a user sets of the system, and
;;; lisp/sara.lisp, a small language model that learns names, and
;;; lisp/violet.lisp, the IRC client. They are
;;; installed by their bare names, which are the system's to find
;;; wherever its files are.

(clara.windows:install-application "Emma" "emma.lisp")
(clara.windows:install-application "Jaid" "jaid.lisp")
(clara.windows:install-application "Ares" "ares.lisp")
(clara.windows:install-application "Settings" "settings.lisp")
(clara.windows:install-application "Sara" "sara.lisp")
(clara.windows:install-application "Violet" "violet.lisp")

;;; The Console
;;;
;;; An application that shows what the console says (Julio's issue #245):
;;; the text that goes to the serial port, from the first line of the boot
;;; report on, as far back as the system keeps it, and then each new line as
;;; it is written. The console is where a form of Emma's Ctrl-E prints, and
;;; where the system says what it does while the windows have the screen.
;;; The window takes no input: a key types nothing there. Page Up and Page
;;; Down and the wheel of a mouse show its older rows, and what is
;;; highlighted is copied, as in any terminal. The close box ends it.

(defvar *console-wait* 100)  ; how many milliseconds the Console waits before it asks again what the console said

;; What the console said from the place FROM on is written to the terminal:
;; the place after it comes back.
(defun console-follow (terminal from)
  (loop
    (let ((noted (clara.unsafe:console-noted from)))
      (when (= (car noted) from)
        (return from))
      (setq from (car noted))
      (when (plusp (length (cdr noted)))
        (write-text terminal (cdr noted))))))

;; A terminal for what the console says, in a window of its own, and the
;; event that its close box signals: two values. COLUMNS and ROWS are its
;; size, 80 by 24 cells or what the screen has room for.
(defun open-console (&key columns rows x y (font (clara.windows:text-font)))
  (let* ((screen (clara.draw:screen))
         (closed (clara:make-event "Console"))
         (terminal (open-terminal
                    "Console"
                    :columns (or columns
                                 (max 20 (min 80 (floor (- (clara.draw:surface-width screen) 48) (clara.draw:cell-width font)))))
                    :rows (or rows
                              (max 4 (min 24 (floor (- (clara.draw:surface-height screen) 120) (clara.draw:cell-height font)))))
                    :x x :y y :font font
                    :close (lambda () (clara:signal-event closed)))))
    (values terminal closed)))

;; One turn of the application: what the console said from the place FROM
;; on is written, and what was typed in the window since the turn before
;; is forgotten, because it is nobody's to read. The place after what was
;; written comes back.
(defun console-turn (terminal from)
  (prog1 (console-follow terminal from)
    (clara:with-lock-held ((terminal-keys-lock terminal))
      (setf (terminal-keys terminal) nil
            (terminal-cut terminal) nil))))

;; The application: the window shows what the console said so far, and
;; then what it says, until the close box ends it.
(defun console (&rest options)
  (multiple-value-bind (terminal closed) (apply #'open-console options)
    (let ((from 0))
      (loop
        (setq from (console-turn terminal from))
        (when (clara:wait-event closed *console-wait*)
          (return))))
    nil))

(clara.windows:define-application "Console" #'console)
