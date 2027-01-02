;;;; emma.lisp: Emma, a text editor
;;;;
;;;; An application (lisp/windows.lisp): a window of cells with the lines of
;;;; a text in it, a cursor where what is typed goes in, and a row below the
;;;; text that says which file it is and where the cursor is. The text is
;;;; that of a file, read whole and written whole (OPEN, in lisp/boot.lisp),
;;;; or of no file yet. The arrows, Home, End, Page Up and Page Down move
;;;; the cursor, and so does a click; Ctrl with the arrows left and right
;;;; moves it a word at a time; Enter, Backspace and Delete do what
;;;; they say; and with Ctrl held, S saves, O opens another file, F asks for
;;;; some text and finds it, G finds the next one and B the one before, R
;;;; puts other text in its places, K cuts to the end of the
;;;; line and Y puts back what was cut, E evaluates the text as LOAD would,
;;;; and Q closes the window, as its close box does. The
;;;; pointer, moved with its left button held, highlights text, which Ctrl-X
;;;; cuts, Ctrl-C copies, and what is typed takes the place of; Ctrl-V puts
;;;; in what was cut or copied last, in this window or in any other
;;;; (CLARA.WINDOWS:CLIPBOARD).
;;;;
;;;; The text is kept as its lines, around the one that the cursor is in:
;;;; the lines above it, the nearest first, the line itself, and the lines
;;;; below. A character that is typed makes a new string of one line, and a
;;;; new line or a line that goes is a cons at the cursor, however long the
;;;; text is.
;;;;
;;;; What the window shows is drawn a row at a time, and only the rows that
;;;; no longer show what they should: the editor remembers what it drew in
;;;; each. When the text moves up or down, the rows that stay are copied.
;;;;
;;;; A text is Lisp more often than not, so the window shows which of its
;;;; parentheses belong together (lisp/syntax.lisp): each pair in a colour
;;;; of its own, and while the cursor stands behind a closing one, a block
;;;; under the one that opens it, and the other way round. Enter inside a
;;;; form begins the new line where a line of that form begins by
;;;; convention, Tab lays out a line that is there, and a faint line leads
;;;; down from each parenthesis that is still open, through the blanks that
;;;; the lines of its form begin with: the guides.
;;;;
;;;; This file is not part of the world that the kernel loads. The launcher
;;;; loads it when Emma is first picked, and CLARA.WINDOWS:UNLOAD-APPLICATION
;;;; takes it out again. It loads under SBCL as well, where lisp/host/
;;;; stands in for the machine.

(defpackage "CLARA.EMMA"
  (:use "COMMON-LISP")
  (:export "EDIT" "SET-FONT"))
(in-package "CLARA.EMMA")

(defstruct editor
  window
  surface      ; what its window is drawn on
  font         ; what the text is written in: one of CLARA.TYPE:FONT's, or NIL for the console's letters
  wide         ; the size of a cell of that, in pixels
  high
  columns      ; the size of the text's part of the window, in cells:
  rows         ;   the window has one row more, below it, for the status
  ink          ; the pixel of a glyph,
  paper        ; and the pixel around it; the status row has the two the other way round
  name         ; of the file that the text is of, or NIL while it has none
  above        ; the lines above the cursor's, the nearest first
  (line "")    ; the line that the cursor is in
  below        ; the lines below it, in order
  (row 0)      ; the number of the cursor's line, from 0: as many as there are above
  (column 0)   ; where in its line the cursor is: before the character of that number
  (top 0)      ; the number of the line in the window's first row,
  (left 0)     ;   and of the column in the first cell of a row
  shown        ; what each row of the window shows, as it was drawn, or NIL for a row to draw again: its text,
               ;   and after that its cells that are not ink on paper, each (column ink) or (column ink paper)
  paints       ; such cells of each row of the text, for the drawing that is under way
  known        ; the lines above the cursor's that STATES is about: ABOVE, as it was when the window was drawn last,
  states       ;   and what is known of the text at the end of each of them (CLARA.SYNTAX:SCAN), the nearest first
  cursor       ; the row of the window that the cursor is drawn in, or NIL
  changed      ; the text is not what the file holds
  message      ; words for the status row, until the next key
  pair         ; words for the status row about the other parenthesis of the pair at the cursor, when the window
               ;   does not show it (PAINT), or NIL
  asking       ; a question in the status row: (words function typed given-up empty), as ASK has it, or NIL
  (answer "")  ; what was typed to it so far
  offered      ; the answer is the one that the question began with: the first character that is typed takes its place
  cut          ; what Ctrl-K took last: it is what was cut last, CLARA.WINDOWS:CLIPBOARD, until something else is
  cutting      ; the key before this one was Ctrl-K: what the next takes is added
  pressed      ; where the left button of the pointer went down last: (row . column), between two characters of the text
  mark         ; where what is highlighted began, (row . column): it is the text from there to the cursor. NIL when nothing is
  found        ; what a look found and highlighted, (words row column), whose other places have a colour, or NIL
  replacing    ; while Ctrl-R goes from place to place: (old new place stop around count), as REPLACE-KEY has it, or NIL
  sure         ; the key that was refused because the text is not saved: typed once more, it is obeyed
  done)        ; the window is to close

;;; Strings of the width of a row

(defvar *blank* "        ")

;; So many spaces.
(defun blank (count)
  (loop
    (when (>= (length *blank*) count)
      (return))
    (setq *blank* (concatenate 'string *blank* *blank*)))
  (subseq *blank* 0 count))

;; STRING, cut or made longer with spaces: WIDTH characters exactly.
(defun fit (string width)
  (if (>= (length string) width)
      (subseq string 0 width)
      (concatenate 'string string (blank (- width (length string))))))

;;; Places and cells (issue #249)
;;;
;;; A line is written in cells, a grid, one cell for each character the font
;;; draws; but an emoji is a picture across two cells, and a character that
;;; shows nothing by itself takes none. So a place in a line (before the
;;; character of that number) and the cell that it stands in are not the same
;;; once the line holds an emoji. A row is drawn with CLARA.DRAW:IN-CELLS,
;;; which puts CLARA.DRAW:+TAKEN+ in an emoji's second cell, and a step from a
;;; place to a cell, or back, goes by the width of the characters before it.
;;; The usual line, of no emoji and nothing silent, stands in cells as it is,
;;; and the work below is skipped: a place is a cell then.

;; Does LINE stand in cells as it is, so a place is a cell?
(defun plain-line-p (line)
  (eq (clara.draw:in-cells line) line))

;; A vector for REST, a line from the first place that a row shows: element K
;; is the cell, from the first one shown, that the place K of REST stands in.
;; An emoji is two cells, a character that shows nothing none, every other
;; one cell, as CLARA.DRAW:IN-CELLS lays them out.
(defun cells-map (rest)
  (let* ((shown (clara.draw:in-cells rest)) (end (length shown))
         (n (length rest)) (v (make-array (1+ n))) (cell 0))
    (setf (aref v 0) 0)
    (dotimes (i n v)
      (when (and (< cell end) (char= (char shown cell) (char rest i)))
        (setq cell (1+ cell))
        (when (and (< cell end) (char= (char shown cell) clara.draw:+taken+))
          (setq cell (1+ cell))))
      (setf (aref v (1+ i)) cell))))

;; The cell, from the first one the row shows (LEFT), that the place PLACE of
;; LINE stands in: the width of the characters from LEFT to there. A place
;; left of LEFT is behind cell 0; a place past the line's end is a cell on
;; past its last, as a place is.
(defun place-to-cell (line left place)
  (let ((n (length line)))
    (cond ((<= place left) (- place left))
          ((plain-line-p line) (- place left))
          ((<= place n) (aref (cells-map (subseq line left)) (- place left)))
          (t (let ((v (cells-map (subseq line left))))
               (+ (aref v (- n left)) (- place n)))))))

;; The place of LINE that the cell CELL stands on, from the first one shown
;; (LEFT): the character whose cells hold it, or the line's end past them.
;; Used by a click, which lands on the character a pixel is on.
(defun cell-to-place (line left cell)
  (if (or (<= cell 0) (plain-line-p line))
      (+ left (max 0 cell))
      (let* ((v (cells-map (subseq line left))) (n (1- (length v))))
        (do ((k n (1- k)))
            ((< k 0) left)
          (when (<= (aref v k) cell)
            (return (+ left k)))))))

;; The place of LINE nearest the pixel X, from the first cell shown (LEFT),
;; with WIDE the width of a cell: the gap between two characters that the
;; pixel is nearest to. Used by the pointer, which highlights from gap to gap.
(defun place-near-x (line left wide x)
  (if (plain-line-p line)
      (max 0 (+ left (floor (+ x (floor wide 2)) wide)))
      (let* ((v (cells-map (subseq line left))) (n (length v)) (best 0) (least nil))
        (dotimes (k n (+ left best))
          (let ((apart (abs (- (* (aref v k) wide) x))))
            (when (or (null least) (< apart least))
              (setq best k least apart)))))))

;; The cells of LINE from the place LEFT, as a row of COLUMNS cells to
;; draw. An emoji is two cells; one whose first cell is the window's last
;; column has its second cell (CLARA.DRAW:+TAKEN+) cut off at the right
;; edge, which draws a box, so the last cell is a blank instead and the
;; emoji waits for the window to scroll and show both of its cells (issue
;; #765).
(defun row-text (line left columns)
  (let* ((shown (clara.draw:in-cells (if (< left (length line)) (subseq line left) "")))
         (text (fit shown columns)))
    (if (and (> (length shown) columns) (char= (char shown columns) clara.draw:+taken+))
        (concatenate 'string (subseq text 0 (1- columns)) " ")
        text)))

;;; The text

;; STRING, which has no new line in it, goes in at the cursor.
(defun insert (editor string)
  (let ((line (editor-line editor)) (column (editor-column editor)))
    (setf (editor-line editor) (concatenate 'string (subseq line 0 column) string (subseq line column))
          (editor-column editor) (+ column (length string))
          (editor-changed editor) t)))

;; A new line begins at the cursor.
(defun break-line (editor)
  (let ((line (editor-line editor)) (column (editor-column editor)))
    (setf (editor-above editor) (cons (subseq line 0 column) (editor-above editor))
          (editor-line editor) (subseq line column)
          (editor-row editor) (1+ (editor-row editor))
          (editor-column editor) 0
          (editor-changed editor) t)))

;; A text that may have new lines in it.
(defun insert-text (editor text)
  (let ((start 0))
    (dotimes (i (length text))
      (when (char= (char text i) #\Newline)
        (insert editor (subseq text start i))
        (break-line editor)
        (setq start (1+ i))))
    (insert editor (subseq text start))))

;; How many spaces LINE begins with, up to LIMIT.
(defun indentation (line limit)
  (let ((count 0))
    (loop
      (unless (and (< count limit) (char= (char line count) #\Space))
        (return count))
      (setq count (1+ count)))))

;; The text from the start of the line of that NUMBER to the cursor, with
;; a new line between two lines: or to that COLUMN of the cursor's line.
(defun text-to-cursor (editor number &optional (column (editor-column editor)))
  (let ((lines nil) (above (editor-above editor)))
    (dotimes (i (- (editor-row editor) number))
      (setq lines (cons (car above) lines)
            above (cdr above)))
    (with-output-to-string (text)
      (dolist (line lines)
        (write-string line text)
        (write-char #\Newline text))
      (write-string (subseq (editor-line editor) 0 column) text))))

;; Enter: a new line. Inside a form it begins where a line of that form
;; begins by convention (CLARA.SYNTAX:INDENTATION), and what the cursor
;; stood before follows there, without the blanks that it began with.
;; After a line that closes the last form which was open, it begins at the
;; margin. Anywhere else, in a text that is no Lisp, in a string and in a
;; comment of #| |#, it begins as far in as the line that it comes from.
(defun enter (editor)
  (let* ((line (editor-line editor)) (column (editor-column editor))
         (before (car (states editor)))
         (state (clara.syntax:scan (subseq line 0 column) before (editor-row editor) nil))
         (inside (clara.syntax:indentation state (lambda (number) (text-to-cursor editor number)))))
    (break-line editor)
    (cond (inside
           (let ((rest (editor-line editor)))
             (setf (editor-line editor) (subseq rest (indentation rest (length rest)))))
           (insert editor (blank inside)))
          ((and (plusp (clara.syntax:depth before)) (zerop (clara.syntax:depth state))))
          (t
           (insert editor (blank (indentation line column)))))))

;; The cursor's line begins where a line of its form begins by convention
;; (CLARA.SYNTAX:INDENTATION), as Enter would have begun it (issue #530).
;; Two values, the blanks that the line began with and the blanks that it
;; begins with now, or NIL when no form is open where the line begins: in
;; a text that is no Lisp, and in a string or a comment of #| |#. The
;; cursor stays where it was in the line's text. A cursor in the blanks
;; goes to the end of the new blanks when PLACE is NIL, and when PLACE is
;; T it stays in its column, as far as the new blanks go.
(defun lay-out (editor place)
  (let* ((line (editor-line editor)) (column (editor-column editor))
         (inside (clara.syntax:indentation (car (states editor)) (lambda (number) (text-to-cursor editor number 0)))))
    (when inside
      (let ((blanks (indentation line (length line))))
        (unless (= blanks inside)
          (setf (editor-line editor) (concatenate 'string (blank inside) (subseq line blanks))
                (editor-changed editor) t))
        (setf (editor-column editor) (cond ((>= column blanks) (+ column (- inside blanks)))
                                           (place (min column inside))
                                           (t inside)))
        (values blanks inside)))))

;; Tab: the cursor's line is laid out, when a form is open where it begins.
;; Anywhere else Tab types spaces up to the next column that is a multiple
;; of eight. With text highlighted, Tab lays out each line that has some of
;; it, and types nothing: the highlight stays on the same text.
(defun tab (editor)
  (multiple-value-bind (from to) (marked editor)
    (cond (from
           (let* ((mark (cons (car (editor-mark editor)) (cdr (editor-mark editor))))
                  (cursor (cons (editor-row editor) (editor-column editor)))
                  (last (if (and (zerop (cdr to)) (> (car to) (car from))) (1- (car to)) (car to))))
             (do ((number (car from) (1+ number)))
                 ((> number last))
               (go-to editor number 0)
               (multiple-value-bind (blanks inside) (lay-out editor t)
                 (when blanks
                   ;; The two ends of the highlight move with the text of their lines.
                   (dolist (end (list mark cursor))
                     (when (= (car end) number)
                       (setf (cdr end) (if (>= (cdr end) blanks)
                                           (+ (cdr end) (- inside blanks))
                                           (min (cdr end) inside))))))))
             (go-to editor (car cursor) (cdr cursor))
             (setf (editor-mark editor) mark)))
          (t
           (setf (editor-mark editor) nil)
           (unless (lay-out editor nil)
             (insert editor (blank (- 8 (mod (editor-column editor) 8)))))))))

;; The cursor goes a line up, or down, and says whether there was one.
(defun up (editor)
  (when (editor-above editor)
    (setf (editor-below editor) (cons (editor-line editor) (editor-below editor))
          (editor-line editor) (car (editor-above editor))
          (editor-above editor) (cdr (editor-above editor))
          (editor-row editor) (1- (editor-row editor))
          (editor-column editor) (min (editor-column editor) (length (editor-line editor))))
    t))

(defun down (editor)
  (when (editor-below editor)
    (setf (editor-above editor) (cons (editor-line editor) (editor-above editor))
          (editor-line editor) (car (editor-below editor))
          (editor-below editor) (cdr (editor-below editor))
          (editor-row editor) (1+ (editor-row editor))
          (editor-column editor) (min (editor-column editor) (length (editor-line editor))))
    t))

;; A character back, to the end of the line above from the start of one;
;; and a character on.
(defun back (editor)
  (cond ((plusp (editor-column editor))
         (setf (editor-column editor) (1- (editor-column editor))))
        ((up editor)
         (setf (editor-column editor) (length (editor-line editor))))))

(defun forth (editor)
  (cond ((< (editor-column editor) (length (editor-line editor)))
         (setf (editor-column editor) (1+ (editor-column editor))))
        ((down editor)
         (setf (editor-column editor) 0))))

;; Ctrl-Left and Ctrl-Right (issue #705): the cursor goes to the start of
;; the word before it, or behind the end of the word after it, through the
;; ends of lines. A word is characters that are not a space, a tab or a
;; parenthesis, as in a REPL window.
(defun word-character-p (character)
  (not (member character '(#\Space #\Tab #\Newline #\( #\)))))

;; The character before the cursor, a new line at the start of a line that
;; has one above it, or NIL at the start of the text; and the character at
;; the cursor in the same way.
(defun character-before (editor)
  (cond ((plusp (editor-column editor)) (char (editor-line editor) (1- (editor-column editor))))
        ((editor-above editor) #\Newline)))

(defun character-at (editor)
  (cond ((< (editor-column editor) (length (editor-line editor))) (char (editor-line editor) (editor-column editor)))
        ((editor-below editor) #\Newline)))

(defun word-back (editor)
  (loop
    (let ((c (character-before editor)))
      (unless (and c (not (word-character-p c)))
        (return))
      (back editor)))
  (loop
    (let ((c (character-before editor)))
      (unless (and c (word-character-p c))
        (return))
      (back editor))))

(defun word-on (editor)
  (loop
    (let ((c (character-at editor)))
      (unless (and c (not (word-character-p c)))
        (return))
      (forth editor)))
  (loop
    (let ((c (character-at editor)))
      (unless (and c (word-character-p c))
        (return))
      (forth editor))))

;; The cursor goes to the line of that number, or as near as there is one,
;; and to that column of it, or to its end.
(defun go-to (editor row column)
  (loop
    (unless (and (> (editor-row editor) row) (up editor))
      (return)))
  (loop
    (unless (and (< (editor-row editor) row) (down editor))
      (return)))
  (setf (editor-column editor) (max 0 (min column (length (editor-line editor))))))

;; Backspace: the character before the cursor goes, or at the start of a
;; line the end of the line above, and the two are one.
(defun rub-out (editor)
  (let ((line (editor-line editor)) (column (editor-column editor)))
    (cond ((plusp column)
           (setf (editor-line editor) (concatenate 'string (subseq line 0 (1- column)) (subseq line column))
                 (editor-column editor) (1- column)
                 (editor-changed editor) t))
          ((editor-above editor)
           (let ((before (car (editor-above editor))))
             (setf (editor-above editor) (cdr (editor-above editor))
                   (editor-line editor) (concatenate 'string before line)
                   (editor-row editor) (1- (editor-row editor))
                   (editor-column editor) (length before)
                   (editor-changed editor) t))))))

;; Delete: the character at the cursor goes, or the end of the line.
(defun take-out (editor)
  (let ((line (editor-line editor)) (column (editor-column editor)))
    (cond ((< column (length line))
           (setf (editor-line editor) (concatenate 'string (subseq line 0 column) (subseq line (1+ column)))
                 (editor-changed editor) t))
          ((editor-below editor)
           (setf (editor-line editor) (concatenate 'string line (car (editor-below editor)))
                 (editor-below editor) (cdr (editor-below editor))
                 (editor-changed editor) t)))))

;; Ctrl-K: the rest of the line goes, or at its end the end itself, and is
;; what was cut last, for Ctrl-Y and Ctrl-V, here and in every other window;
;; MORE says that it comes after what the key took before, and it is added
;; to that unless something else was cut or copied since. At the end of the
;; text there is nothing to take, and what was cut last stays.
(defun cut-line (editor more)
  (let* ((line (editor-line editor)) (column (editor-column editor))
         (taken (cond ((< column (length line)) (subseq line column))
                      ((editor-below editor) (string #\Newline)))))
    (when taken
      (if (< column (length line))
          (setf (editor-line editor) (subseq line 0 column)
                (editor-changed editor) t)
          (take-out editor))
      (let ((cut (if (and more (eq (editor-cut editor) (clara.windows:clipboard)))
                     (concatenate 'string (editor-cut editor) taken)
                     taken)))
        (setf (editor-cut editor) cut
              (clara.windows:clipboard) cut
              (editor-cutting editor) t)))))

;; Every line of the text, in order, in a list of its own.
(defun all-lines (editor)
  (append (reverse (editor-above editor)) (cons (editor-line editor) (editor-below editor))))

;;; What is highlighted
;;;
;;; The text from the mark to the cursor, whichever of the two comes first.
;;; The mark is set where the left button of the pointer went down, once
;;; the pointer is moved with the button held, and the cursor goes where the
;;; pointer goes (POINT, DRAG). What is highlighted can be cut, copied, and
;;; typed over; a key that moves the cursor takes the highlight away.

;; Is the place A before the place B in the text? Each is (row . column).
(defun before-p (a b)
  (or (< (car a) (car b))
      (and (= (car a) (car b)) (< (cdr a) (cdr b)))))

;; The two ends of what is highlighted, in the order of the text: two
;; values, each (row . column), or NIL when nothing is.
(defun marked (editor)
  (let ((mark (editor-mark editor)) (cursor (cons (editor-row editor) (editor-column editor))))
    (cond ((null mark) nil)
          ((before-p mark cursor) (values mark cursor))
          ((before-p cursor mark) (values cursor mark)))))

;; The text from the place FROM to the place TO, with a new line where a
;; line ends.
(defun text-between (editor from to)
  (let ((lines (nthcdr (car from) (all-lines editor))))
    (if (= (car from) (car to))
        (subseq (car lines) (cdr from) (cdr to))
        (with-output-to-string (out)
          (write-line (subseq (car lines) (cdr from)) out)
          (setq lines (cdr lines))
          (dotimes (i (- (car to) (car from) 1))
            (write-line (car lines) out)
            (setq lines (cdr lines)))
          (write-string (subseq (car lines) 0 (cdr to)) out)))))

;; What is highlighted goes, and the cursor is where it was. The text that
;; went, or NIL when nothing was highlighted.
(defun take-marked (editor)
  (multiple-value-bind (from to) (marked editor)
    (setf (editor-mark editor) nil)
    (when from
      (let ((text (text-between editor from to)))
        (go-to editor (car to) (cdr to))
        ;; What is behind it in its last line stays, behind what is before it in its first.
        (let ((behind (subseq (editor-line editor) (cdr to))))
          (dotimes (i (- (car to) (car from)))
            (setf (editor-line editor) (car (editor-above editor))
                  (editor-above editor) (cdr (editor-above editor))
                  (editor-row editor) (1- (editor-row editor))))
          (setf (editor-line editor) (concatenate 'string (subseq (editor-line editor) 0 (cdr from)) behind)
                (editor-column editor) (cdr from)
                (editor-changed editor) t))
        text))))

;; Ctrl-C: what is highlighted is the text that was copied last, for Ctrl-V
;; to put in, here and in every other window. NIL when nothing is
;; highlighted, which the status row then says.
(defun copy (editor)
  (multiple-value-bind (from to) (marked editor)
    (if from
        (setf (clara.windows:clipboard) (text-between editor from to))
        (progn
          (setf (editor-message editor) "nothing is highlighted: the pointer does that, moved with its button held")
          nil))))

;; Ctrl-V, and Ctrl-Y: what was cut or copied last goes in at the cursor, in
;; the place of what is highlighted. TEXT is what the pointer let go on the
;; window, when it is that (DROPPED).
(defun paste (editor &optional (text (clara.windows:clipboard)))
  (when (plusp (length text))
    (take-marked editor)
    (insert-text editor text)))

;;; Finding
;;;
;;; Ctrl-F asks in the status row for some text and looks for it after
;;; each character of the answer: from the cursor to the end of the text,
;;; and then from the start of the text down to the cursor. What is found
;;; is highlighted, with the cursor behind it, so what is typed next takes
;;; its place, and the next look begins behind it: Ctrl-G looks for the
;;; same text once more. Ctrl-B looks for the one before, up from the start
;;; of what is highlighted, and leaves the cursor before what it finds. A
;;; line that the window does not show comes to the middle of it, with the
;;; lines around it, and the other places that the window shows have a
;;; ground of their own. A letter is found in either case while what is
;;; looked for has no capital in it, and only as it is typed once it has
;;; one. What is looked for lies in one line, since one line is what the
;;; status row lets a hand type, and it is one text for all the windows of
;;; Emma (CLARA.WINDOWS:*SOUGHT*). Ctrl-R puts another text in its places.

;; The ground of the other places of what a look found, its red, green and
;; blue (issue #227): amber, where what is highlighted stands on blue.
(defvar *places* '(104 72 16))

;; Does a look for WORDS tell a capital from a small letter? It does as
;; soon as WORDS has a capital in it (issue #225).
(defun exact-p (words)
  (and (find-if #'upper-case-p words) t))

;; Where the string WORDS begins in the string LINE, at the column START or
;; after it, or NIL when it does not from there on, or START is past the
;; end of LINE. EXACT says that a letter is the same letter only in the
;; same case.
(defun found-in (line words start exact)
  (and (<= start (length line))
       (if exact
           (search words line :start2 start)
           (search words line :start2 start :test #'char-equal))))

;; Where the last WORDS in LINE begins that begins before the column END,
;; or NIL. It may end behind END.
(defun found-before (line words end exact)
  (let ((limit (min (length line) (+ end (length words) -1))))
    (if exact
        (search words line :end2 limit :from-end t)
        (search words line :end2 limit :from-end t :test #'char-equal))))

;; The line of that number comes to the middle of the window, unless the
;; window shows it as it is: what was found is looked at with what stands
;; above it and below it, where a key that moves the cursor a line moves
;; the window no further than it has to. The rows move as they were drawn,
;; so the cursor that is drawn goes first, or its bar would move with them.
(defun to-the-middle (editor row)
  (let ((top (editor-top editor)) (rows (editor-rows editor)))
    (unless (and (>= row top) (< row (+ top rows)))
      (lift-cursor editor)
      (scroll editor (- (max 0 (- row (floor rows 2))) top)))))

;; Where WORDS comes first in LINES, the lines of a text, from the column
;; COLUMN of the line of the number ROW to the end of the text: (row .
;; column), or NIL.
(defun first-place (lines words row column exact)
  (let ((found nil))
    (do ((below (nthcdr row lines) (cdr below)) (number row (1+ number)) (start column 0))
        ((or found (null below)) found)
      (let ((at (found-in (car below) words start exact)))
        (when at
          (setq found (cons number at)))))))

;; Where WORDS comes next in LINES from the column COLUMN of the line of
;; the number ROW on: from there to the end of the text, and then from the
;; start of the text. The second value says that it was found in that
;; second part, or not at all.
(defun next-place (lines words row column exact)
  (let ((found (first-place lines words row column exact)))
    (if found
        (values found nil)
        (values (first-place lines words 0 0 exact) t))))

;; Where WORDS comes before the column COLUMN of the line of the number
;; ROW: the last place that begins before it, there or further up, and
;; then the last of the text. The second value says that it was found from the end of the
;; text, or not at all.
(defun previous-place (lines words row column exact)
  (let ((upward (reverse lines)) (found nil))
    (flet ((up-from (row column)
             (do ((above (nthcdr (- (length lines) row 1) upward) (cdr above)) (number row (1- number))
                  (end column nil))
                 ((or found (null above)) found)
               (let ((at (found-before (car above) words (or end (length (car above))) exact)))
                 (when at
                   (setq found (cons number at)))))))
      (if (up-from row column)
          (values found nil)
          (values (up-from (1- (length lines)) nil) t)))))

;; The places of WORDS in LINE: each column that WORDS begins at, also
;; where two of them lie over each other (issue #227). From the column
;; START on, and before the column END.
(defun places-after (line words start exact)
  (let ((places nil))
    (loop
      (let ((at (found-in line words start exact)))
        (unless at
          (return places))
        (setq places (cons at places)
              start (1+ at))))))

(defun places-before (line words end exact)
  (let ((places nil))
    (loop
      (let ((at (found-before line words end exact)))
        (unless at
          (return places))
        (setq places (cons at places)
              end at)))))

;; The other places of WORDS in LINE, the line of that NUMBER, when a look
;; found it at the column COLUMN of the line of the number ROW: all of
;; them but that one. Ctrl-G and Ctrl-B come to each of them in turn.
(defun places-in (line number words row column exact)
  (cond ((> number row) (places-after line words 0 exact))
        ((< number row) (places-before line words (length line) exact))
        (t (append (places-before line words column exact)
                   (places-after line words (1+ column) exact)))))

;; Which of how many places of WORDS the one at the column COLUMN of the
;; line of the number ROW is, by PLACES-IN: two numbers.
(defun place-count (lines words row column exact)
  (let ((before 0) (count 1) (number 0))
    (dolist (line lines)
      (cond ((< number row)
             (setq before (+ before (length (places-before line words (length line) exact)))))
            ((= number row)
             (setq before (+ before (length (places-before line words column exact)))
                   count (+ count (length (places-after line words (1+ column) exact)))))
            (t
             (setq count (+ count (length (places-after line words 0 exact))))))
      (setq number (1+ number)))
    (values (1+ before) (+ before count))))

;; What is at the column COLUMN of the line of the number ROW, SIZE
;; characters, is highlighted, with the cursor behind it, or before it
;; when it was found by Ctrl-B, which is BEFORE.
(defun show-found (editor row column size before)
  (go-to editor row (if before column (+ column size)))
  (setf (editor-mark editor) (cons row (if before (+ column size) column)))
  (to-the-middle editor row))

;; Where a look begins: for Ctrl-B at the start of what is highlighted,
;; and else one character behind that start, so that the next place may
;; lie over the one that is highlighted; at the cursor when nothing is.
(defun look-start (editor backward)
  (let ((from (marked editor)))
    (cond ((null from) (cons (editor-row editor) (editor-column editor)))
          (backward from)
          (t (cons (car from) (1+ (cdr from)))))))

;; The text is looked through for WORDS, from one character behind the
;; start of what is highlighted on, or from the cursor when nothing is,
;; and what is found is
;; highlighted, with the cursor behind it. BACKWARD looks for the place
;; before, up from the start of what is highlighted, and leaves the cursor
;; before what it finds. What comes back is words for the status row:
;; which of how many it is; that it is the only one; that it was found from
;; the other end of the text, there being none on the way; or that it is
;; not there, when everything stays as it was. The second and the third
;; value are the two numbers, or NIL, and the fourth says that the words
;; are those two numbers and nothing else.
(defun look-for (editor words &optional backward)
  (let ((lines (all-lines editor)) (exact (exact-p words)) (start (look-start editor backward)))
    (multiple-value-bind (found around)
        (if backward
            (previous-place lines words (car start) (cdr start) exact)
            (next-place lines words (car start) (cdr start) exact))
      (if found
          (multiple-value-bind (which count) (place-count lines words (car found) (cdr found) exact)
            (show-found editor (car found) (cdr found) (length words) backward)
            (setf (editor-found editor) (list words (car found) (cdr found)))
            (cond ((= count 1) (values "the only one in the text" which count nil))
                  ((and around backward)
                   (values (format nil "~D of ~D, none further up: the last in the text" which count) which count nil))
                  (around
                   (values (format nil "~D of ~D, none further down: the first in the text" which count) which count nil))
                  (t (values (format nil "~D of ~D" which count) which count t))))
          (values (concatenate 'string "not in the text: " words) nil nil nil)))))

;; What the question of Ctrl-F begins with (issue #228): what is
;; highlighted, when that lies in one line, or else what was looked for
;; last, in this window or in any other.
(defun first-answer (editor)
  (multiple-value-bind (from to) (marked editor)
    (cond ((and from (= (car from) (car to))) (text-between editor from to))
          ((stringp clara.windows:*sought*) clara.windows:*sought*)
          (t ""))))

;; Ctrl-F, and Ctrl-B with BACKWARD: the status row asks what to find, and
;; the text is looked through after each character of the answer, from
;; where the cursor was at the key (issue #224). The right-hand end of the
;; row says which of how many is highlighted, or that the text has none.
;; Enter leaves what was found as it is, and says how to find the next;
;; Escape puts the cursor, what was highlighted and the window back. THEN,
;; when there is one, is called with what was looked for once it was found
;; at Enter, and what it gives is said in the row.
(defun ask-to-find (editor &optional backward then)
  (let ((row (editor-row editor)) (column (editor-column editor)) (mark (editor-mark editor))
        (top (editor-top editor)) (left (editor-left editor)))
    (flet ((back ()
             (go-to editor row column)
             (setf (editor-mark editor) mark
                   (editor-found editor) nil)
             (unless (= top (editor-top editor))
               (lift-cursor editor)
               (scroll editor (- top (editor-top editor))))
             (setf (editor-left editor) left)))
      (ask editor "Find: "
           (lambda (words)
             (back)
             (setf clara.windows:*sought* words)
             (multiple-value-bind (said which count plain) (look-for editor words backward)
               (declare (ignore which count))
               (cond ((and then (editor-found editor)) (funcall then words))
                     (plain (concatenate 'string said ": Ctrl-G finds the next one, Ctrl-B the one before"))
                     (t said))))
           :typed (lambda (words)
                    (back)
                    (setf (editor-message editor)
                          (and (plusp (length words))
                               (multiple-value-bind (said which count) (look-for editor words backward)
                                 (declare (ignore said))
                                 (if which (format nil "~D of ~D" which count) "not in the text")))))
           :given-up #'back
           :answer (first-answer editor)))))

;; Ctrl-R (issue #226): the row asks what to find, as Ctrl-F does, and then
;; what to put in its place, which may be nothing. From then on each place
;; is highlighted in turn, and REPLACE-KEY has the keys. The looking goes
;; from where it began to the end of the text, and from the start of the
;; text back to there: so a place is come to once, and what was put in is
;; not found again when it has the old text in it.
(defun ask-to-replace (editor)
  (let ((start (look-start editor nil)))
    (ask-to-find editor nil
                 (lambda (old)
                   (ask editor "Replace with: "
                        (lambda (new)
                          (let* ((found (editor-found editor)) (place (cons (cadr found) (caddr found))))
                            (setf (editor-replacing editor) (list old new place start (before-p place start) 0))
                            (replace-words editor)))
                        :empty t)
                   nil))))

;; Can Ctrl-R still come to the place (ROW . COLUMN)? It can to the one
;; where it stands and to those after it up to the end of the text, and
;; then to those before where the looking stops: not to what it replaced
;; or passed.
(defun to-come-p (editor row column)
  (destructuring-bind (old new place stop around count) (editor-replacing editor)
    (declare (ignore old new count))
    (let ((here (cons row column)))
      (if around
          (and (not (before-p here place)) (before-p here stop))
          (or (not (before-p here place)) (before-p here stop))))))

;; What the row says while Ctrl-R goes from place to place: which of how
;; many of the places that it can still come to the highlighted one is, in
;; the order of the text, and the keys.
(defun replace-words (editor)
  (destructuring-bind (old new place &rest rest) (editor-replacing editor)
    (declare (ignore new rest))
    (let ((which 1) (count 0) (number 0) (exact (exact-p old)))
      (dolist (line (all-lines editor))
        (dolist (start (places-after line old 0 exact))
          (when (to-come-p editor number start)
            (setq count (1+ count))
            (when (before-p (cons number start) place)
              (setq which (1+ which)))))
        (setq number (1+ number)))
      (format nil "~D of ~D: Enter replaces, Ctrl-G passes, Ctrl-A does the rest, Escape stops" which count))))

;; How many places Ctrl-R replaced, in words.
(defun replaced (count)
  (cond ((= count 0) "nothing replaced")
        ((= count 1) "1 place replaced")
        (t (format nil "~D places replaced" count))))

;; The next place of what Ctrl-R replaces, from the cursor on, and from the
;; start of the text once, up to where the looking began: it is
;; highlighted, and the row names the keys. When there is none, Ctrl-R is
;; over, and the row says how many places it replaced.
(defun replace-next (editor)
  (destructuring-bind (old new place stop around count) (editor-replacing editor)
    (declare (ignore place))
    (let* ((lines (all-lines editor)) (exact (exact-p old))
           (found (first-place lines old (editor-row editor) (editor-column editor) exact)))
      (unless (or found around)
        (setq around t
              found (first-place lines old 0 0 exact)))
      (when (and found around (not (before-p found stop)))
        (setq found nil))
      (cond (found
             (show-found editor (car found) (cdr found) (length old) nil)
             (setf (editor-replacing editor) (list old new found stop around count)
                   (editor-found editor) (list old (car found) (cdr found))
                   (editor-message editor) (replace-words editor)))
            (t
             (setf (editor-replacing editor) nil
                   (editor-found editor) nil
                   (editor-message editor) (replaced count)))))))

;; The new text takes the place of the old one where Ctrl-R stands, and the
;; cursor is behind it. In the line where the looking stops, the stop
;; moves with what stands behind the place.
(defun replace-here (editor)
  (destructuring-bind (old new place stop around count) (editor-replacing editor)
    (go-to editor (car place) (+ (cdr place) (length old)))
    (setf (editor-mark editor) place)
    (take-marked editor)
    (insert editor new)
    (when (and around (= (car place) (car stop)))
      (setq stop (cons (car stop) (+ (cdr stop) (- (length new) (length old))))))
    (setf (editor-replacing editor) (list old new place stop around (1+ count)))))

;; A key while Ctrl-R goes from place to place: Enter puts the new text in
;; and goes on to the next place, Ctrl-G passes over this one to the next,
;; which may begin inside it,
;; Ctrl-A puts the new text in here and in all the rest, and Escape stops,
;; with this place highlighted. Any other key is nothing to it. There is no
;; undo.
(defun replace-key (editor code)
  (cond ((or (= code 10) (= code 13))
         (replace-here editor)
         (replace-next editor))
        ((= code 7)
         (let ((place (third (editor-replacing editor))) (old (first (editor-replacing editor))))
           (declare (ignore old))
           (setf (editor-mark editor) nil)
           (go-to editor (car place) (1+ (cdr place))))
         (replace-next editor))
        ((= code 1)
         (loop
           (replace-here editor)
           (replace-next editor)
           (unless (editor-replacing editor)
             (return))))
        ((= code 27)
         (setf (editor-message editor) (replaced (sixth (editor-replacing editor)))
               (editor-replacing editor) nil
               (editor-found editor) nil))
        (t
         (setf (editor-message editor) (replace-words editor)))))

;;; Files

;; What the window of a text is called: Emma, and after that the name of
;; the text's file, once it has one.
(defun title (name)
  (if name
      (concatenate 'string "Emma - " name)
      "Emma"))

;; The lines of the file of a name.
(defun file-lines (name)
  (with-open-file (in name)
    (let ((lines nil))
      (loop
        (let ((line (read-line in nil)))
          (unless line
            (return (nreverse lines)))
          (setq lines (cons line lines)))))))

;; The text becomes that of the file of a name, or nothing at all when
;; there is no such file yet: saving makes it. After the last line of a
;; file comes one with nothing in it, which is where the text ends
;; (WRITE-OUT). What comes back is words for the status row.
(defun read-in (editor name)
  (let* ((there (probe-file name))
         (lines (and there (file-lines name))))
    (setf (editor-name editor) name
          (editor-above editor) nil
          (editor-line editor) (if lines (car lines) "")
          (editor-below editor) (and lines (append (cdr lines) (list "")))
          (editor-row editor) 0
          (editor-column editor) 0
          (editor-mark editor) nil
          (editor-found editor) nil
          (editor-changed editor) nil)
    (clara.windows:rename-window (editor-window editor) (title name))
    (if there
        (format nil "~D lines" (length lines))
        "a new file: Ctrl-S makes it")))

;; The text goes into the file of a name, a new line after every line of
;; it. A last line with nothing in it is where the text ends, and no line
;; of the file: so a text with nothing in it is a file with nothing in it,
;; and a file comes back as it was written.
(defun write-out (editor name)
  (let ((count 0))
    (with-open-file (out name :direction :output :if-exists :supersede)
      (do ((lines (all-lines editor) (cdr lines)))
          ((null lines))
        (unless (and (null (cdr lines)) (zerop (length (car lines))))
          (write-line (car lines) out)
          (setq count (1+ count)))))
    (setf (editor-name editor) name
          (editor-changed editor) nil)
    (clara.windows:rename-window (editor-window editor) (title name))
    (format nil "saved, ~D lines" count)))

;; The lines of a text, where a new line keeps two apart: as READ-LINE
;; gives them, so a text with nothing in it is no line, and one that ends
;; in a new line has no empty line after it.
(defun lines-of (text)
  (with-input-from-string (in text)
    (let ((lines nil))
      (loop
        (let ((line (read-line in nil)))
          (unless line
            (return (nreverse lines)))
          (setq lines (cons line lines)))))))

;; The text becomes TEXT, a string that may have new lines in it, with no
;; file: the cursor at its start, nothing highlighted or found, and it
;; counts as not changed, since there is no file to save it to. ED shows a
;; lambda expression so (issue #618).
(defun set-text (editor text)
  (let ((lines (lines-of text)))
    (setf (editor-name editor) nil
          (editor-above editor) nil
          (editor-line editor) (if lines (car lines) "")
          (editor-below editor) (cdr lines)
          (editor-row editor) 0
          (editor-column editor) 0
          (editor-mark editor) nil
          (editor-found editor) nil
          (editor-changed editor) nil)))

;; The cursor goes to the character PLACE of the text, counting a new line
;; as one character, for ED to open a file at the form that defined a name
;; (issue #618). A place past the text's end leaves the cursor at the end.
(defun go-to-place (editor place)
  (let ((row 0) (at (max 0 place)) (lines (all-lines editor)))
    (loop while (and lines (> at (length (car lines))))
          do (setq at (- at (length (car lines)) 1)
                   row (1+ row)
                   lines (cdr lines)))
    (go-to editor row at)))

;;; Evaluating
;;;
;;; The forms of the text, one after the other, as LOAD evaluates those of
;;; a file: what they define is defined in the world, for every window.
;;; They are evaluated in a thread of their own, so that the editor still
;;; hears Ctrl-C, which stops them.

;; The number of the line that the character INDEX of the text is in.
(defun line-at (lines index)
  (let ((row 0))
    (dolist (line lines row)
      (setq index (- index (length line) 1))
      (when (minusp index)
        (return row))
      (setq row (1+ row)))))

;; Words for the status row, and the number of the line where it went
;; wrong, when it did.
(defun evaluate-lines (lines)
  (let ((text (with-output-to-string (out)
                (dolist (line lines)
                  (write-line line out))))
        (*package* (find-package "COMMON-LISP-USER"))
        (nothing (list nil)) (start 0) (count 0))
    (handler-case
        (loop
          ;; Past what is blank and past the comments that begin with a
          ;; semicolon, so that START is where the next form begins.
          (loop
            (cond ((= start (length text))
                   (return))
                  ((or (char= (char text start) #\Space) (char= (char text start) #\Newline))
                   (setq start (1+ start)))
                  ((char= (char text start) #\;)
                   (loop
                     (when (or (= start (length text)) (char= (char text start) #\Newline))
                       (return))
                     (setq start (1+ start))))
                  (t
                   (return))))
          (multiple-value-bind (form end) (read-from-string text nil nothing :start start)
            (when (eq form nothing)
              (return (values (format nil "~D forms evaluated" count) nil)))
            (eval form)
            (setq start end
                  count (1+ count))))
      (serious-condition (condition)
        (let ((row (line-at lines start)))
          (values (format nil "line ~D: ~A" (1+ row) condition) row))))))

;; While the forms run, the window takes three things, as Jaid does while
;; it loads a file (issue #529, 0.0.344). Ctrl-C stops the forms. A new
;; size is taken at once. The x in the title stops the forms, and then it
;; does what it does at any other time: a text that is not saved says so
;; first. Any other key, and a click on the text, is nothing to it.
(defun evaluate (editor)
  (let ((lines (all-lines editor)) (words nil) (row nil) (thread nil) (closing nil))
    ;; Should the editor itself be stopped meanwhile, the forms go with it:
    ;; so their thread is made where leaving stops it, and not a step
    ;; before, or an editor that is stopped while it draws would leave the
    ;; forms running with nobody to stop them.
    (unwind-protect
         (progn
           (setq thread (clara::%own-thread (lambda ()
                                             (multiple-value-setq (words row) (evaluate-lines lines)))
                                           :name "evaluating"))
           (setf (editor-message editor) "evaluating: Ctrl-C stops it")
           (render editor)
           (loop
             (unless (clara:thread-alive-p thread)
               (return))
             (let ((event (clara.windows:next-event (editor-window editor) 20)))
               (cond ((equal event '(:key 3))
                      (clara:interrupt-thread thread))
                     ((eq (car event) :close)
                      (setq closing t)
                      (clara:interrupt-thread thread))
                     ((eq (car event) :resize)
                      (happened editor event)
                      (render editor))))))
      (when thread
        (clara:destroy-thread thread)))
    (when row
      (setf (editor-mark editor) nil)
      (go-to editor row 0))
    (setf (editor-message editor) (or words "the forms were stopped"))
    (when closing
      (happened editor '(:close)))))

;;; The window

;; The cursor that is drawn goes with its row, which is to be drawn again.
;; Whatever draws the rows begins with that, and so does whatever moves
;; them: a row is copied with the bar that is drawn in it.
(defun lift-cursor (editor)
  (when (editor-cursor editor)
    (setf (svref (editor-shown editor) (editor-cursor editor)) nil
          (editor-cursor editor) nil)))

;; The text moves up in the window by so many rows, or down by as many as
;; the number is below nought: the rows that stay are copied to where they
;; go, and the others are to be drawn. The cursor is not drawn then
;; (LIFT-CURSOR).
(defun scroll (editor delta)
  (let* ((rows (editor-rows editor)) (shown (editor-shown editor)) (surface (editor-surface editor))
         (width (* (editor-columns editor) (editor-wide editor)))
         (kept (- rows (abs delta))))
    (setf (editor-top editor) (+ (editor-top editor) delta))
    (cond ((<= kept 0)
           (dotimes (r rows)
             (setf (svref shown r) nil)))
          ((plusp delta)
           (clara.draw:copy-rectangle surface 0 (* delta (editor-high editor)) width (* kept (editor-high editor))
                                      surface 0 0)
           (dotimes (r rows)
             (setf (svref shown r) (and (< r kept) (svref shown (+ r delta))))))
          (t
           (clara.draw:copy-rectangle surface 0 0 width (* kept (editor-high editor))
                                      surface 0 (* (- delta) (editor-high editor)))
           (dotimes (i rows)
             (let ((r (- rows i 1)))
               (setf (svref shown r) (and (>= (+ r delta) 0) (svref shown (+ r delta))))))))))

;; The lines that the window shows, from its first row on.
(defun lines-in-sight (editor)
  (let ((lines (cons (editor-line editor) (editor-below editor)))
        (above (editor-above editor)))
    (dotimes (i (- (editor-row editor) (editor-top editor)))
      (setq lines (cons (car above) lines)
            above (cdr above)))
    lines))

;; What the status row says: a question and its answer so far; or words
;; about what was done last; or where the other parenthesis of the pair at
;; the cursor is, when the window does not show it, cut to leave room for
;; the place; or which file this is, and whether the text has changed
;; since; and at its right-hand end where the cursor is, when there is
;; room. While a question is asked, that end has the words about what was
;; done last, when there are any: what the answer so far found.
(defun status (editor)
  (let* ((asking (editor-asking editor)) (pair (and (not asking) (not (editor-message editor)) (editor-pair editor)))
         (words (cond (asking (concatenate 'string (car asking) (editor-answer editor)))
                      ((editor-message editor))
                      (pair)
                      (t (concatenate 'string (or (editor-name editor) "a text with no file yet")
                                      (if (editor-changed editor) ", not saved" "")))))
         (place (cond ((not asking) (format nil "line ~D, column ~D " (1+ (editor-row editor)) (1+ (editor-column editor))))
                      ((editor-message editor) (concatenate 'string (editor-message editor) " "))
                      (t "")))
         (room (- (editor-columns editor) 1 (length words) (length place))))
    ;; A line that opens or closes the pair is cut, as far as its number stays.
    (when (and pair (< room 2) (> (+ (length words) room -2) (1+ (or (position #\: words) (length words)))))
      (setq words (subseq words 0 (+ (length words) room -2))
            room 2))
    (if (or (zerop (length place)) (< room 2))
        (fit (concatenate 'string " " words) (editor-columns editor))
        (concatenate 'string " " words (blank room) place))))

;; A bar under a cell: the cursor.
(defun bar (editor column row pixel)
  (clara.draw:fill-rectangle (editor-surface editor) (* column (editor-wide editor))
                             (- (* (1+ row) (editor-high editor)) 2) (editor-wide editor) 2 pixel))

;;; Parentheses
;;;
;;; The ones that belong together are drawn in a colour of their own, by
;;; how many pairs they lie within, and while the cursor stands behind a
;;; closing one, the one that opens it has a block under it, the hint, when
;;; it is in the window. While the cursor stands on an opening one, or
;;; behind one, the hint is under the one that closes it (issue #152). The
;;; status row says where the other one is when the window does not show
;;; it (issue #151). Which parentheses count, and which belong
;;; together, is a matter of all the text before them, so what is known at
;;; the end of each line above the cursor's is kept from one drawing to the
;;; next: a line changes only while the cursor is in it. KNOWN is ABOVE as
;;; it was at the drawing before, and the lines that the two lists share,
;;; which they share as conses, are the ones that nothing has to be worked
;;; out for again.

;; What is known of the text at the end of each line above the cursor's,
;; the nearest first.
(defun states (editor)
  (let* ((above (editor-above editor)) (known (editor-known editor)) (states (editor-states editor))
         (more (- (length above) (length known))) (rest above) (new nil))
    ;; The two lists at one length,
    (loop
      (unless (minusp more)
        (return))
      (setq known (cdr known)
            states (cdr states)
            more (1+ more)))
    (dotimes (i more)
      (setq new (cons (car rest) new)
            rest (cdr rest)))
    ;; and then down both until they are one list.
    (loop
      (when (eq rest known)
        (return))
      (setq new (cons (car rest) new)
            rest (cdr rest)
            known (cdr known)
            states (cdr states)))
    ;; The lines that are new, from the one that comes first in the text.
    (let ((number (length rest)) (state (car states)))
      (dolist (line new)
        (setq state (clara.syntax:next-line (clara.syntax:scan line state number nil))
              states (cons state states)
              number (1+ number))))
    (setf (editor-known editor) above
          (editor-states editor) states)))

;; CELLS, the cells of a row of the window that are not ink on paper, with
;; the ones on the highlight's ground that are highlighted of LINE, the line
;; of that NUMBER, when the text from the place FROM to the place TO is: its
;; characters between the two, and the cell behind its last one when the
;; end of the line is between them too, which is how a line with nothing in
;; it shows.
(defun lit-cells (editor cells line number from to)
  (if (and from line (<= (car from) number (car to)))
      (let* ((left (editor-left editor))
             (start (if (= number (car from)) (cdr from) 0))
             (end (if (= number (car to)) (cdr to) (1+ (length line))))
             (first (max 0 (place-to-cell line left start)))
             (after (min (editor-columns editor) (place-to-cell line left end)))
             (ground (clara.windows:highlight)) (ink (editor-ink editor))
             (others (remove-if (lambda (cell) (and (>= (car cell) first) (< (car cell) after))) cells)))
        (do ((column (1- after) (1- column)))
            ((< column first) others)
          (let ((cell (assoc column cells)))
            (setq others (cons (list column (if cell (cadr cell) ink) ground) others)))))
      cells))

;; CELLS, with the ones on the ground of *PLACES* that are of the other
;; places of what a look found (issue #227) in LINE, the line of that
;; NUMBER: what Ctrl-G and Ctrl-B would come to. While Ctrl-R goes from
;; place to place, only the places that it can still come to (TO-COME-P).
(defun place-cells (editor cells line number)
  (let ((found (editor-found editor)))
    (if (and found line)
        (let* ((words (car found)) (size (length words)) (left (editor-left editor))
               (columns (editor-columns editor)) (ink (editor-ink editor))
               (ground (clara.draw:color (first *places*) (second *places*) (third *places*))))
          (dolist (start (if (editor-replacing editor)
                             (remove-if-not (lambda (start) (to-come-p editor number start))
                                            (places-in line number words (cadr found) (caddr found) (exact-p words)))
                             (places-in line number words (cadr found) (caddr found) (exact-p words)))
                         cells)
            (do ((column (max 0 (place-to-cell line left start)) (1+ column)))
                ((>= column (min columns (place-to-cell line left (+ start size)))))
              (let ((cell (assoc column cells)))
                (setq cells (cons (list column (if cell (cadr cell) ink) ground)
                                  (remove-if (lambda (other) (= (car other) column)) cells)))))))
        cells)))

;; The cells of a row that have a guide in them, for the LINE that the row
;; shows, where STATE is what is known of the text at the start of that
;; line: each (column :guide pixel). A guide leads down from an opening
;; parenthesis that is still open there, in its column, as far as the line
;; begins with blanks, and through a line that has nothing else.
(defun guide-cells (editor line state pixel)
  (let* ((left (editor-left editor)) (columns (editor-columns editor))
         (blanks (indentation line (length line)))
         (found nil))
    (dolist (column (clara.syntax:guides state #'cdr) (reverse found))
      (when (and (or (< column blanks) (= blanks (length line))) (>= column left))
        (let ((cell (place-to-cell line left column)))
          (when (< cell columns)
            (setq found (cons (list cell :guide pixel) found))))))))

;; How many lines below the window Emma goes through for the parenthesis
;; that closes the one at the cursor (issue #152). Emma goes through them
;; at every drawing while the cursor stands there.
(defconstant +pair-lines+ 2000)

;; The line of that NUMBER.
(defun line-numbered (editor number)
  (let ((row (editor-row editor)))
    (cond ((< number row) (nth (- row number 1) (editor-above editor)))
          ((= number row) (editor-line editor))
          (t (nth (- number row 1) (editor-below editor))))))

;; Where the parenthesis is that closes the opening one at OPEN, (tag .
;; index), in the LINES that follow the window, the first of them of that
;; NUMBER and STATE what is known at its start: its place, (number .
;; index). :OPEN when nothing in the text closes it, and :FAR when the
;; next +PAIR-LINES+ lines do not.
(defun closing-below (lines number state open)
  (let* ((found nil) (count 0)
        (seen (lambda (index level from)
                (declare (ignore level))
                (when (and from (equal from open))
                  (setq found index)))))
    (loop
      (cond ((null lines) (return :open))
            ((>= count +pair-lines+) (return :far)))
      (setq state (clara.syntax:next-line (clara.syntax:scan (car lines) state number seen)))
      (when found
        (return (cons number found)))
      (setq lines (cdr lines)
            number (1+ number)
            count (1+ count)))))

;; Words for the status row about the other parenthesis of the pair, at
;; PLACE, (number . index), when the window does not show it; or about why
;; there is none to show. OPENS says that it is the opening one.
(defun pair-words (editor place opens)
  (cond ((eq place :open) "nothing closes it")
        ((eq place :far) (format nil "the next ~D lines do not close it" +pair-lines+))
        ((and (< -1 (- (car place) (editor-top editor)) (editor-rows editor))
              (< -1 (- (cdr place) (editor-left editor)) (editor-columns editor)))
         nil)
        (t (format nil "line ~D ~A it: ~A" (1+ (car place)) (if opens "opens" "closes")
                   (string-left-trim '(#\Space #\Tab) (line-numbered editor (car place)))))))

;; The cells of each row of the text that are not ink on paper go into
;; PAINTS: the parentheses of the lines in sight that count, the strings,
;; the comments, the keywords and the names of forms with a body, each in
;; the colour of its kind (CLARA.SYNTAX:TINT, Julio's issue #106), what is
;; highlighted, the hint, and the guides: a row's guides come after its
;; other cells, and are drawn over whatever ground their cells have. PAIR
;; gets the words about a hint that the window does not show.
(defun paint (editor)
  (let* ((rows (editor-rows editor)) (columns (editor-columns editor)) (paints (editor-paints editor))
         (top (editor-top editor)) (left (editor-left editor)) (row (editor-row editor))
         (column (editor-column editor)) (behind (1- (editor-column editor)))
         (state (nth (- row top) (states editor)))
         (guide (clara.syntax:guide))
         (lines (lines-in-sight editor)) (number top) (cells nil) (hint nil) (opens nil)
         (plainp t) (vmap nil)  ; whether the row's line is a cell for a place, and the places' cells when not (issue #249)
         (at nil) (after nil) (closes-at nil) (closes-after nil) ; the opening ones at the cursor and before it
         ;; Every cell of the character at the place INDEX, in PIXEL: one cell
         ;; for most, two for an emoji, which stand side by side (issue #249).
         (colour (lambda (index pixel)
                   (when (>= index left)
                     (let ((cell (if plainp (- index left) (aref vmap (- index left))))
                           (span (if plainp 1 (- (aref vmap (- (1+ index) left)) (aref vmap (- index left))))))
                       (dotimes (k span)
                         (when (< (+ cell k) columns)
                           (setq cells (cons (list (+ cell k) pixel) cells))))))))
         (seen (lambda (index level open)
                 (cond ((and open (= number row) (= index behind))
                        ;; The parenthesis that the cursor stands behind, and the one that opens it.
                        (setq hint open
                              opens t))
                       ((and level (null open) (= number row) (= index column))
                        (setq at (cons number index)))
                       ((and level (null open) (= number row) (= index behind))
                        (setq after (cons number index)))
                       ((and open (equal open at))
                        (setq closes-at (cons number index)))
                       ((and open (equal open after))
                        (setq closes-after (cons number index))))
                 (let ((pixel (clara.syntax:color level)))
                   (when pixel
                     (funcall colour index pixel)))))
         (tinted (lambda (start end kind)
                   ;; A piece of the line that is of a kind: its cells in the window, in the colour of the kind.
                   (let ((pixel (clara.syntax:tint kind)))
                     (when pixel
                       (do ((index (max start left) (1+ index)))
                           ((>= index (min end (+ left columns))))
                         (funcall colour index pixel)))))))
    (multiple-value-bind (from to) (marked editor)
      (dotimes (r rows)
        (setq cells nil)
        (let ((line (and lines (car lines))))
          (setq plainp (or (null line) (plain-line-p line))
                vmap (and line (not plainp) (cells-map (subseq line left)))))
        ;; The guides of the row go by what is open where its line begins, and the rest by the line.
        (let ((guides (and lines guide state (guide-cells editor (car lines) state guide))))
          (when lines
            (setq state (clara.syntax:next-line (clara.syntax:scan (car lines) state number seen tinted))))
          (let ((others (lit-cells editor (place-cells editor cells (car lines) number) (car lines) number from to)))
            (setf (svref paints r) (if guides (append others guides) others))))
        (setq lines (cdr lines)
              number (1+ number))))
    ;; Without a closing one behind the cursor, the hint is for the opening one at it, or before it.
    (cond (hint)
          (at (setq hint (or closes-at (closing-below lines number state at))))
          (after (setq hint (or closes-after (closing-below lines number state after)))))
    (setf (editor-pair editor) (and hint (pair-words editor hint opens)))
    (let ((shade (clara.syntax:hint)))
      (when (and (consp hint) shade)
        (let ((r (- (car hint) top))
              (column (place-to-cell (line-numbered editor (car hint)) left (cdr hint))))
          (when (and (< -1 r rows) (< -1 column columns))
            (let ((cell (assoc column (svref paints r))))
              (setf (svref paints r)
                    (cons (list column (if cell (cadr cell) (editor-ink editor)) shade)
                          (remove-if (lambda (other) (= (car other) column)) (svref paints r)))))))))))

;; The window shows the text again, around the cursor, and the status: each
;; row that is not what was drawn there is drawn, and then shown.
(defun render (editor)
  (let ((rows (editor-rows editor)) (columns (editor-columns editor)) (surface (editor-surface editor))
        (shown (editor-shown editor)) (ink (editor-ink editor)) (paper (editor-paper editor))
        (font (editor-font editor)))
    (lift-cursor editor)
    ;; The window follows the cursor.
    (let ((row (editor-row editor)) (top (editor-top editor)))
      (cond ((< row top) (scroll editor (- row top)))
            ((>= row (+ top rows)) (scroll editor (- row top rows -1)))))
    (let ((column (editor-column editor)) (left (editor-left editor)))
      (cond ((< column left) (setf (editor-left editor) column))
            ((>= column (+ left columns)) (setf (editor-left editor) (- column columns -1)))))
    ;; With an emoji before the cursor a place is more cells than places, so
    ;; keep the cursor's cell in sight by cells, not by places (issue #249).
    ;; The cursor's own character can be an emoji, two cells: keep both in
    ;; sight, so the window does not cut it to a blank where the cursor
    ;; stands and the shown columns stay full as a long line scrolls (issue
    ;; #765). At the line's end the cursor's own cell is what must stay.
    (let* ((line (editor-line editor)) (column (editor-column editor))
           (char-p (< column (length line)))
           (past (if char-p (1+ column) column))
           (limit (if char-p (1+ columns) columns)))
      (loop while (and (< (editor-left editor) column)
                       (>= (place-to-cell line (editor-left editor) past) limit))
            do (setf (editor-left editor) (1+ (editor-left editor)))))
    (paint editor)
    (let ((lines (lines-in-sight editor)) (left (editor-left editor)) (wide (editor-wide editor)))
      (dotimes (r rows)
        (let* ((line (if lines (car lines) ""))
               (text (row-text line left columns))
               (cells (svref (editor-paints editor) r))
               (was (svref shown r)))
          (unless (and was (string= (car was) text) (equal (cdr was) cells))
            (clara.draw:draw-cells surface 0 (* r (editor-high editor)) text ink paper font)
            (dolist (cell cells)
              (if (eq (cadr cell) :guide)
                  (clara.draw:fill-rectangle surface (* (car cell) wide) (* r (editor-high editor))
                                             1 (editor-high editor) (caddr cell))
                  ;; An emoji's picture crosses its two cells, so a coloured one
                  ;; of them is drawn with the other beside it (issue #249).
                  (let* ((at (car cell))
                         (start (if (char= (char text at) clara.draw:+taken+) (max 0 (1- at)) at))
                         (span (if (and (< (1+ start) columns) (char= (char text (1+ start)) clara.draw:+taken+)) 2 1)))
                    (if (and (= span 1) (clara.type:leans-p font))
                        ;; A letter of a leaning font reaches into the cell beside
                        ;; it, so a coloured cell is drawn with the cells beside
                        ;; it, clipped to the cell, in its ink (issue #178).
                        (let ((from (max 0 (1- at))) (to (min columns (+ at 2) (length text))))
                          (clara.draw:fill-rectangle surface (* at wide) (* r (editor-high editor))
                                                     wide (editor-high editor) (or (caddr cell) paper))
                          (clara.draw:with-clip (surface (* at wide) (* r (editor-high editor)) wide (editor-high editor))
                            (when (< from to)
                              (clara.draw:draw-cells surface (* from wide) (* r (editor-high editor))
                                                     (subseq text from to) (cadr cell) nil font))))
                        (clara.draw:draw-cells surface (* start wide) (* r (editor-high editor))
                                               (subseq text start (+ start span)) (cadr cell) (or (caddr cell) paper) font)))))
            (setf (svref shown r) (cons text cells)))
          (setq lines (cdr lines)))))
    (setf (editor-cursor editor) (- (editor-row editor) (editor-top editor)))
    (bar editor (place-to-cell (editor-line editor) (editor-left editor) (editor-column editor))
         (editor-cursor editor) ink)
    ;; The status row, with the colours the other way round, and the cursor
    ;; in it while a question waits for its answer. The answer that the
    ;; question began with is on the highlight's ground, until a key takes
    ;; its place (issue #228).
    (let* ((text (status editor)) (offered (and (editor-asking editor) (editor-offered editor) t)))
      (unless (and (svref shown rows) (string= (car (svref shown rows)) text) (eq (cadr (svref shown rows)) offered))
        (clara.draw:draw-cells surface 0 (* rows (editor-high editor)) text paper ink font)
        (setf (svref shown rows) (list text offered))
        (when offered
          (let ((from (1+ (length (car (editor-asking editor)))))
                (to (min columns (+ 1 (length (car (editor-asking editor))) (length (editor-answer editor))))))
            (when (< from to)
              (clara.draw:draw-cells surface (* from (editor-wide editor)) (* rows (editor-high editor))
                                     (subseq text from to) ink (clara.windows:highlight) font))))
        (when (editor-asking editor)
          (let ((at (+ 1 (length (car (editor-asking editor))) (length (editor-answer editor)))))
            (when (< at columns)
              (bar editor at rows paper))))))
    (clara.windows:show (editor-window editor))))

;;; Keys

;; A question in the status row. What is typed from now on is its answer,
;; until Enter, which hands the answer to FUNCTION, or Escape. The answer
;; begins as ANSWER, and the first character that is typed takes its
;; place. TYPED, when there is one, is called with the answer after each
;; change of it, and at once when it begins with something; GIVEN-UP is
;; called when the question is given up; and EMPTY hands an answer with
;; nothing in it to FUNCTION too.
(defun ask (editor words function &key typed given-up (answer "") empty)
  (setf (editor-asking editor) (list words function typed given-up empty)
        (editor-answer editor) answer
        (editor-offered editor) (plusp (length answer)))
  (when (and typed (plusp (length answer)))
    (funcall typed answer)))

;; The question is given up, as Escape gives it up.
(defun give-up (editor)
  (let ((given-up (fourth (editor-asking editor))))
    (setf (editor-asking editor) nil
          (editor-offered editor) nil
          (editor-message editor) nil)
    (when given-up
      (funcall given-up))))

;; What FUNCTION gives is said in the status row, and so is what goes wrong
;; in it: a file that is a directory, a volume that is full.
(defun attempt (editor function)
  (setf (editor-message editor)
        (handler-case (funcall function)
          (error (condition)
            (format nil "~A" condition)))))

;; A key while the row asks. A character, Backspace and Ctrl-V change the
;; answer, and the answer that the question began with goes at the first
;; of them; then the question's TYPED hears of it. PASTED is the text that
;; Ctrl-V takes the first line of.
(defun answer-key (editor code &optional (pasted (clara.windows:clipboard)))
  (let* ((asking (editor-asking editor)) (answer (editor-answer editor))
         (kept (if (editor-offered editor) "" answer))
         (new nil))
    (cond ((or (= code 10) (= code 13))
           (setf (editor-asking editor) nil
                 (editor-offered editor) nil
                 (editor-message editor) nil)
           (when (or (plusp (length answer)) (fifth asking))
             (attempt editor (lambda () (funcall (second asking) answer)))))
          ((or (= code 27) (= code 3))
           (give-up editor))
          ((or (= code 8) (= code 127))
           (setq new (if (plusp (length kept)) (subseq kept 0 (1- (length kept))) kept)))
          ((= code 22)                  ; Ctrl-V: the first line of what was copied last
           (let* ((text pasted) (end (or (position #\Newline text) (length text))))
             (setq new (concatenate 'string kept (subseq text 0 end)))))
          ((and (>= code 32) (< code char-code-limit))
           (setq new (concatenate 'string kept (string (code-char code))))))
    (when new
      (setf (editor-answer editor) new
            (editor-offered editor) nil)
      (when (and (third asking) (not (string= new answer)))
        (funcall (third asking) new)))))

;; Is the text saved, or is this the second time running that the key
;; asks? Otherwise it is refused, once.
(defun safe-p (editor code sure)
  (or (not (editor-changed editor))
      (eql code sure)
      (progn
        (setf (editor-sure editor) code
              (editor-message editor) "the text is not saved: Ctrl-S saves it, and asking once more goes on without")
        nil)))

;; Is this the code of a key that moves the cursor and does nothing else?
(defun moving-p (code)
  (or (= code clara.input:+up+) (= code clara.input:+down+) (= code clara.input:+left+) (= code clara.input:+right+)
      (= code clara.input:+home+) (= code clara.input:+end+)
      (= code clara.input:+page-up+) (= code clara.input:+page-down+)
      (/= code (clara.input:plain-arrow code))))

;; The character with this code was typed in the window, or the key with it.
;; What is typed takes the place of what is highlighted; Backspace and
;; Delete take that out and nothing else; and a key that moves the cursor
;; leaves nothing highlighted. A key that comes while the pointer's button
;; is held is the end of what the pointer was highlighting: the place where
;; the button went down may be no place of the text any more.
(defun key (editor code)
  (let* ((cutting (editor-cutting editor)) (sure (editor-sure editor))
         ;; Shift with a key that moves the cursor highlights from where the cursor
         ;; was (issue #157); every other key takes the Shift off. Shift with Ctrl-C
         ;; copies, and Shift with Ctrl-V pastes, as in a window of text (issue #159).
         (shift (logtest code clara.input:+shift+))
         (code (logandc2 code clara.input:+shift+)))
    ;; While the row asks, what it says beside the question stays until the answer changes.
    (unless (editor-asking editor)
      (setf (editor-message editor) nil))
    (setf (editor-cutting editor) nil
          (editor-sure editor) nil
          (editor-pressed editor) nil)
    (unless (or (editor-asking editor) (editor-replacing editor))
      (setf (editor-found editor) nil)
      (when (or (moving-p code) (= code 11))
        (if (and shift (moving-p code))
            (unless (editor-mark editor)
              (setf (editor-mark editor) (cons (editor-row editor) (editor-column editor))))
            (setf (editor-mark editor) nil))))
    (cond ((editor-asking editor) (answer-key editor code))
          ((editor-replacing editor) (replace-key editor code))
          ((= code 1) (mark-all editor)) ; Ctrl-A
          ((= code 3) (copy editor))    ; Ctrl-C
          ((= code 24)                  ; Ctrl-X
           (when (copy editor)
             (take-marked editor)))
          ((or (= code 22) (= code 25)) (paste editor)) ; Ctrl-V, and Ctrl-Y
          ((or (= code 10) (= code 13))
           (take-marked editor)
           (enter editor))
          ((= code 8) (or (take-marked editor) (rub-out editor)))
          ((= code 127) (or (take-marked editor) (take-out editor)))
          ((= code 9) (tab editor))
          ((= code (+ clara.input:+control+ clara.input:+left+)) (word-back editor))
          ((= code (+ clara.input:+control+ clara.input:+right+)) (word-on editor))
          ((= (clara.input:plain-arrow code) clara.input:+up+) (up editor)) ; with Ctrl or without
          ((= (clara.input:plain-arrow code) clara.input:+down+) (down editor))
          ((= code clara.input:+left+) (back editor))
          ((= code clara.input:+right+) (forth editor))
          ((= code clara.input:+home+) (setf (editor-column editor) 0))
          ((= code clara.input:+end+) (setf (editor-column editor) (length (editor-line editor))))
          ((= code clara.input:+page-up+)
           (dotimes (i (1- (editor-rows editor)))
             (up editor)))
          ((= code clara.input:+page-down+)
           (dotimes (i (1- (editor-rows editor)))
             (down editor)))
          ((= code 19)                  ; Ctrl-S
           (if (editor-name editor)
               (attempt editor (lambda () (write-out editor (editor-name editor))))
               (ask editor "Save as: " (lambda (name) (write-out editor name)))))
          ((= code 15)                  ; Ctrl-O
           (when (safe-p editor code sure)
             (ask editor "Open: " (lambda (name) (read-in editor name)))))
          ((= code 17)                  ; Ctrl-Q
           (when (safe-p editor code sure)
             (setf (editor-done editor) t)))
          ((= code 6) (ask-to-find editor)) ; Ctrl-F
          ((or (= code 7) (= code 2))   ; Ctrl-G and Ctrl-B: what was looked for last, once more, or what to find
           (if (stringp clara.windows:*sought*)
               (setf (editor-message editor) (look-for editor clara.windows:*sought* (= code 2)))
               (ask-to-find editor (= code 2))))
          ((= code 18) (ask-to-replace editor)) ; Ctrl-R
          ((= code 11) (cut-line editor cutting)) ; Ctrl-K
          ((= code 5) (evaluate editor)) ; Ctrl-E
          ;; Ctrl with + (or Ctrl with =) gives the window the next larger
          ;; letters, and Ctrl with - the next smaller (issue #176).
          ((or (= code (+ clara.input:+control+ 43)) (= code (+ clara.input:+control+ 61)))
           (step-font editor t))
          ((= code (+ clara.input:+control+ 45))
           (step-font editor nil))
          ((and (>= code 32) (< code char-code-limit))
           (take-marked editor)
           (insert editor (string (code-char code)))))))

;; The cursor goes between the two characters that a place of the window
;; is nearest to, in the line that the place is in: the line of a place
;; above the window or below it is one that the window does not show, and
;; the window follows the cursor there.
(defun go-near (editor x y)
  (go-to editor (+ (editor-top editor) (floor y (editor-high editor))) 0)
  (setf (editor-column editor)
        (min (length (editor-line editor))
             (place-near-x (editor-line editor) (editor-left editor) (editor-wide editor) x))))

;; A button of the pointer went down or up in the window: the left one,
;; down on the text, puts the cursor there, on the character that it is on,
;; and nothing is highlighted any more. What is highlighted next begins
;; between the two characters that the place is nearest to.
(defun point (editor x y buttons)
  (let ((row (floor y (editor-high editor))))
    (when (= 1 (logand buttons 1))
      (setf (editor-pressed editor) nil))
    (when (and (= 1 (logand buttons 1)) (not (editor-asking editor)) (not (editor-replacing editor))
               (< row (editor-rows editor)))
      (setf (editor-message editor) nil
            (editor-cutting editor) nil
            (editor-sure editor) nil
            (editor-found editor) nil
            (editor-mark editor) nil)
      (go-near editor x y)
      (setf (editor-pressed editor) (cons (editor-row editor) (editor-column editor)))
      (setf (editor-column editor)
            (min (length (editor-line editor))
                 (cell-to-place (editor-line editor) (editor-left editor) (floor x (editor-wide editor))))))))

;; Ctrl-A: all of the text is highlighted, and the cursor is at its end
;; (Julio's issue #158).
(defun mark-all (editor)
  (go-to editor (+ (editor-row editor) (length (editor-below editor))) 0)
  (setf (editor-column editor) (length (editor-line editor))
        (editor-mark editor) (cons 0 0)))

;; The left button went down on the text for the second or the third time
;; in a row (Julio's issue #158). The second press highlights the word that
;; the place is on (CLARA.SYNTAX:WORD), and the third the line that it is
;; in, without its end. The cursor is at the end of what is highlighted. A
;; place behind the end of a line highlights nothing at the second press,
;; and a place under the last line nothing at all.
(defun click (editor x y count)
  (let ((row (floor y (editor-high editor))))
    (when (and (not (editor-asking editor)) (not (editor-replacing editor)) (< -1 row (editor-rows editor)))
      (setf (editor-message editor) nil
            (editor-cutting editor) nil
            (editor-sure editor) nil
            (editor-pressed editor) nil
            (editor-found editor) nil
            (editor-mark editor) nil)
      (let ((number (+ (editor-top editor) row)))
        (go-to editor number 0)
        (let* ((line (editor-line editor))
               (column (min (length line)
                            (cell-to-place line (editor-left editor) (max 0 (floor x (editor-wide editor)))))))
          (setf (editor-column editor) column)
          (when (= (editor-row editor) number)
            (cond ((= count 3)
                   (setf (editor-mark editor) (cons number 0)
                         (editor-column editor) (length line)))
                  ((< column (length line))
                   (multiple-value-bind (from to) (clara.syntax:word line column)
                     (setf (editor-mark editor) (cons number from)
                           (editor-column editor) to))))))))))

;; The wheel of a mouse turned over the window (Julio's issue #134): the
;; text moves three rows down in the window for each step away from the
;; hand, and three rows up for each step towards it, no further than its
;; first line in the first row, or its last line in the last row when it
;; has more lines than the window has rows. The cursor stays in its place
;; in the text while that line is in the window. When the line leaves the
;; window, the cursor goes to the nearest line that the window shows, and
;; nothing is highlighted any more.
(defconstant +wheel-rows+ 3)

(defun wheel (editor steps)
  (let* ((rows (editor-rows editor))
         (lines (+ (editor-row editor) 1 (length (editor-below editor))))
         (top (max 0 (min (max 0 (- lines rows)) (- (editor-top editor) (* +wheel-rows+ steps))))))
    ;; While Ctrl-R goes from place to place, the wheel does nothing: the place is where the cursor stays.
    (unless (or (= top (editor-top editor)) (editor-replacing editor))
      (lift-cursor editor)
      (scroll editor (- top (editor-top editor)))
      (unless (<= top (editor-row editor) (+ top rows -1))
        (setf (editor-mark editor) nil
              (editor-pressed editor) nil)
        (loop
          (unless (and (< (editor-row editor) top) (down editor))
            (return)))
        (loop
          (unless (and (> (editor-row editor) (+ top rows -1)) (up editor))
            (return)))))))

;; The pointer was moved with that button held: the text from where the
;; button went down to where the pointer is now is highlighted, and the
;; cursor is at that end of it.
(defun drag (editor x y buttons)
  (when (and (= 1 (logand buttons 1)) (editor-pressed editor))
    (setf (editor-message editor) nil
          (editor-cutting editor) nil
          (editor-sure editor) nil
          (editor-found editor) nil
          (editor-mark editor) (editor-pressed editor))
    ;; A pointer held past the top or the foot of the text takes the cursor one
    ;; line further at each telling, and the window follows it, so a drag, or the
    ;; window manager's thread, highlights on past the edge (issue #161).
    (let ((high (editor-high editor)))
      (go-near editor x (cond ((< y 0) (- high))
                              ((>= y (* (editor-rows editor) high)) (* (editor-rows editor) high))
                              (t y))))))

;; The window is wished WIDTH by HEIGHT pixels, and is that large from now
;; on, or as large as one row of the text and the status row where that is
;; smaller: the text's part has the columns and the rows that there is room
;; for, the status row is under them, across the whole window and down to
;; its lower edge, and everything is to be drawn again. The text is where
;; it was, as far as the cursor is still in the window then, no further up
;; than leaves the window full when there are lines enough, and no further
;; to the left than the cursor needs to be in sight.
(defun resize (editor width height)
  (let* ((wide (editor-wide editor)) (high (editor-high editor))
         (width (max width wide 24)) (height (max height (* 2 high)))
         (surface (clara.windows:new-surface (editor-window editor) width height))
         (columns (floor width wide))
         (rows (1- (floor height high))))
    (setf (editor-surface editor) surface
          (editor-columns editor) columns
          (editor-left editor) (min (editor-left editor) (max 0 (- (editor-column editor) columns -1)))
          (editor-rows editor) rows
          (editor-shown editor) (make-array (1+ rows) :initial-element nil)
          (editor-paints editor) (make-array rows :initial-element nil)
          (editor-cursor editor) nil
          (editor-top editor) (max 0 (min (editor-top editor)
                                          (- (+ (editor-row editor) 1 (length (editor-below editor))) rows))))
    (clara.draw:fill-rectangle surface 0 0 width (* rows high) (editor-paper editor))
    (clara.draw:fill-rectangle surface 0 (* rows high) width (- height (* rows high)) (editor-ink editor))))

;; The editor takes the font FONT, keeping the columns and the rows that it
;; has (issue #176): its cells are as large as the font asks, the window is
;; wished the size that the font needs, and the text is drawn again in the
;; font. When that size has no room on the screen the editor keeps the font
;; that it had, and says so in the status row. CLARA.WINDOWS:*TEXT-FONT*
;; stays the font that the next window opens in. A program calls this; the
;; keys Ctrl with + and Ctrl with - do it in the window. It returns the font
;; when it took, or NIL when it did not.
(defun set-font (editor font)
  (let* ((wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (columns (editor-columns editor)) (rows (editor-rows editor))
         (width (max 24 (* columns wide))) (height (* (1+ rows) high))
         (screen (clara.draw:screen)))
    (cond ((and screen (or (> width (clara.draw:surface-width screen))
                           (> height (clara.draw:surface-height screen))))
           (setf (editor-message editor)
                 (format nil "the font stays: ~D by ~D cells in it would not fit the screen" columns rows))
           nil)
          (t
           (let ((surface (clara.windows:new-surface (editor-window editor) width height)))
             (setf (editor-font editor) font
                   (editor-wide editor) wide
                   (editor-high editor) high
                   (editor-surface editor) surface
                   (editor-shown editor) (make-array (1+ rows) :initial-element nil)
                   (editor-paints editor) (make-array rows :initial-element nil)
                   (editor-cursor editor) nil)
             (clara.draw:fill-rectangle surface 0 0 width (* rows high) (editor-paper editor))
             (clara.draw:fill-rectangle surface 0 (* rows high) width (- height (* rows high)) (editor-ink editor))
             font)))))

;; The editor takes the next larger or the next smaller of the sizes that
;; Settings offers for a window's letters (issue #176), keeping its family,
;; its bold and italic, and its lines: LARGER tells which. A window of the
;; console's letters has no such sizes and keeps them. The one step is
;; CLARA.TERMINAL:NEXT-SIZE, which the terminal, Jaid and Parker share, so
;; the four windows go by the same sizes.
(defun step-font (editor larger)
  (let ((font (editor-font editor)))
    (when font
      (let ((next (clara.terminal::next-size (clara.type:font-size font) larger)))
        (when next
          (set-font editor (clara.type:font (clara.type:font-name font) next
                                            :bold (clara.type:font-bold-p font)
                                            :italic (clara.type:font-italic-p font)
                                            :underline (clara.type:font-underline-p font)
                                            :strike (clara.type:font-strike-p font))))))))

;; A text that the pointer carried and let go on the window (issue #191),
;; the name of a file from Jaid's window for one: it goes in at the cursor
;; as a paste does. While the status row asks something, its first line
;; goes into the answer, as Ctrl-V puts in the first line there, and while
;; Ctrl-R replaces, it does what Ctrl-V does there, which is to say again
;; what the keys do. The file of that name is not opened.
(defun dropped (editor text)
  (cond ((editor-asking editor) (answer-key editor 22 text))
        ((editor-replacing editor) (replace-key editor 22))
        (t (paste editor text))))

(defun happened (editor event)
  (case (car event)
    (:key (key editor (cadr event)))
    (:pointer (destructuring-bind (x y buttons) (cdr event)
                (point editor x y buttons)))
    (:drag (destructuring-bind (x y buttons) (cdr event)
             (drag editor x y buttons)))
    (:click (destructuring-bind (x y count) (cdr event)
              (click editor x y count)))
    (:wheel (wheel editor (cadr event)))
    (:resize (resize editor (cadr event) (caddr event)))
    (:drop (dropped editor (cadddr event)))
    ;; The x in the title. A question that the row asks is given up first, as Escape gives it
    ;; up (issue #230, 0.0.343): a key is the answer's while the row asks, and the x was lost
    ;; there. Then the x does what Ctrl-Q does. So is Ctrl-R, as Escape stops it.
    (:close (give-up editor)
            (setf (editor-replacing editor) nil)
            (key editor 17))))

;;; The application

;; An editor in a window of its own, with the text of the file of a name in
;; it, or with no text yet. COLUMNS and ROWS are the size of the text's
;; part, 80 by 24 cells or what the screen has room for; X and Y are where
;; the window goes; and FONT is what the text is written in, one of
;; CLARA.TYPE:FONT's or NIL for the console's letters, which is the one that
;; CLARA.WINDOWS:*TEXT-FONT* says when the editor is told nothing. The
;; window takes other sizes, and the text's part has the cells then that
;; there is room for (RESIZE). The window is the thread's that calls. Whoever shuts the machine down asks
;; the window first, and a text that is not saved is what it has to say
;; then.
(defun open-editor (name &key columns rows x y place text (font (clara.windows:text-font)))
  (let* ((screen (clara.draw:screen))
         (wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (columns (or columns (max 20 (min 80 (floor (- (clara.draw:surface-width screen) 48) wide)))))
         (rows (or rows (max 3 (min 24 (floor (- (clara.draw:surface-height screen) 136) high)))))
         (holds (list nil))
         (window (clara.windows:open-window (title name) (* columns wide)
                                            (* (1+ rows) high) :x x :y y :events t :drag t :click t :wheel t
                                            :resize t :drop t
                                            :unfinished (lambda ()
                                                          (and (car holds) (editor-changed (car holds))
                                                               "text that is not saved"))))
         (editor (make-editor :window window :surface (clara.windows:window-surface window)
                              :font font :wide wide :high high :columns columns :rows rows
                              :ink (clara.draw:color 232 227 244) :paper (clara.draw:color 30 27 46)
                              :shown (make-array (1+ rows) :initial-element nil)
                              :paints (make-array rows :initial-element nil)
                              :message "With Ctrl: S saves, O opens, F and B find, R replaces, E evaluates, Q closes")))
    (setf (car holds) editor)
    (cond (name
           (attempt editor (lambda () (read-in editor name)))
           ;; A file that could not be read is not what the window has.
           (unless (editor-name editor)
             (clara.windows:rename-window window (title nil)))
           ;; ED opens a file at the form that defined a name (issue #618).
           (when (and place (editor-name editor))
             (go-to-place editor place)))
          ;; A text with no file: ED shows a lambda expression so (issue #618).
          (text
           (set-text editor text)))
    editor))

;; What happens to the window is done to the text, and the window shows
;; what came of it, until the window is to close.
(defun run (editor)
  (loop
    (render editor)
    (when (editor-done editor)
      (return))
    (happened editor (clara.windows:next-event (editor-window editor)))
    ;; And whatever else has happened by now, before anything is drawn.
    (loop
      (let ((event (clara.windows:next-event (editor-window editor) 0)))
        (unless event
          (return))
        (happened editor event)))))

;; The application: the file of a name is edited, or a text that has no
;; file yet, until the window closes. Whoever calls is the editor for as
;; long: the launcher starts a thread for that.
(defun edit (&optional name &rest options)
  (let ((editor (apply #'open-editor name options)))
    (unwind-protect (run editor)
      (clara.windows:close-window (editor-window editor)))
    name))

(clara.windows:define-application "Emma" #'edit)
