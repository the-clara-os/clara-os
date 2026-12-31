;;;; settings.lisp: Settings, what a user sets of the system
;;;;
;;;; An application (lisp/windows.lisp): a window that lists what there is
;;;; to set of ClaraOS, a line each with what it is set to now, under the
;;;; part of the system that it belongs to. The lines are the world's
;;;; (CLARA.WINDOWS:DEFINE-SETTING), the system's own in lisp/system.lisp:
;;;; where the machine is, for the clock, and how loud it is; where newer
;;;; systems are published, and who is asked for names; which letters the
;;;; bar, the list and the titles are written in, and which the windows of
;;;; text, how large, bold or not, italic or not; whether the bar has a
;;;; clock; what opens at the start; how much a REPL keeps; the page that
;;;; Ares opens. Under them the window lists the applications and the
;;;; commands of the launcher's list, in their order.
;;;;
;;;; The arrows up and down, Page Up, Page Down, Home and End pick a line.
;;;; On a line of values the arrows to the left and to the right give it the
;;;; value before the one that it has, or the one after: the line shows a <
;;;; and a > where there is such a value, and a click on either does the
;;;; same. On a line of a text Enter asks for the text in the last row, as
;;;; Emma asks for the name of a file: Enter there sets it, and Escape
;;;; leaves it as it was. On a name of the launcher's list Ctrl with the
;;;; arrow up or down moves the name one place. The parts of the system are
;;;; headings, in the colour of the frame of the window that has the focus.
;;;; Under the lines the window says which variable the picked line sets,
;;;; and what that is for. Ctrl-Q closes the window, as its close box does.
;;;; The window takes other sizes, and shows the lines that it has room for
;;;; around the one that is picked.
;;;;
;;;; What a line sets is a variable of the system's, the one that a form at
;;;; a prompt would set, and what the line says is what the variable holds,
;;;; whoever set it: a window that is open looks again every second. What
;;;; was set is the world's, and the system writes it down as well, in
;;;; /home/settings.lisp, and says it in the account of a world that leaves
;;;; for a newer system (lisp/system.lisp).
;;;;
;;;; This file is not part of the world that the kernel loads. The launcher
;;;; loads it when Settings is first picked, and
;;;; CLARA.WINDOWS:UNLOAD-APPLICATION takes it out again. It loads under SBCL
;;;; as well, where lisp/host/ stands in for the machine.

(defpackage "CLARA.SETTINGS"
  (:use "COMMON-LISP")
  (:export "SETTINGS"))
(in-package "CLARA.SETTINGS")

;;; What the window lists

;; The heading of the part of the window that lists the launcher's list
;; (Julio's issue #215).
(defvar *order-heading* "The list under Applications")

;; The heading of the part that lists the sources of packages (issue #746).
(defvar *sources-heading* "Package sources")

;; What the window lists, from its first row down: each heading of the
;; lines of Settings, a string, in the order in which its first line was
;; defined, with its lines under it; and last the heading of the
;; launcher's list, with an application under it as (:application . name)
;; and a command as (:command . name), in their order.
(defun listed ()
  (let ((lines (clara.windows::setting-lines)) (headings nil) (found nil))
    (dolist (line lines)
      (unless (member (clara.windows::setting-heading line) headings :test #'string=)
        (setq headings (cons (clara.windows::setting-heading line) headings))))
    (dolist (heading (reverse headings))
      (setq found (cons heading found))
      (dolist (line lines)
        (when (string= (clara.windows::setting-heading line) heading)
          (setq found (cons line found)))))
    (setq found (cons *order-heading* found))
    (dolist (name (clara.windows:applications))
      (setq found (cons (cons :application name) found)))
    (dolist (name (clara.windows:commands))
      (setq found (cons (cons :command name) found)))
    ;; The sources of packages, under their own heading at the end (issue
    ;; #746): a line for each source of CLARA.PARKER:*SOURCES*, so the count
    ;; follows the list, and a line to add one.
    (setq found (cons *sources-heading* found))
    (dotimes (i (length clara.parker:*sources*))
      (setq found (cons (cons :source i) found)))
    (setq found (cons (list :add-source) found))
    (reverse found)))

(defun setting-p (line)
  (clara.windows::setting-p line))

;; A line that can be picked: a setting, or a name of the launcher's list.
;; A heading cannot.
(defun pickable-p (line)
  (or (setting-p line) (consp line)))

;;; The sources of packages (Julio's issue #746)
;;;
;;; CLARA.PARKER:*SOURCES* is a list of sources, each an address and a key.
;;; Settings lists a line for each one, under the heading "Package sources"
;;; at the end of the window, and a line to add a source. A source line is
;;; (:source . number), the number into the list, and the add line is
;;; (:add-source). A line is edited as a line of a text is (TEXT-P, ASK,
;;; ANSWER-KEY, TEXT-OF): Enter opens the last row with the address and the
;;; key as one text, with a space between them, and Enter there sets or
;;; adds the source. Delete takes the picked source out. A change writes
;;; /home/settings.lisp (CLARA.WINDOWS::KEEP), and *SOURCES* goes across an
;;; upgrade, because it is in CLARA.SYSTEM::*SETTINGS* (issue #117).

(defvar *sources-heading* "Package sources")

(defun source-line-p (line) (and (consp line) (eq (car line) :source)))
(defun add-source-line-p (line) (and (consp line) (eq (car line) :add-source)))

;; A name of the launcher's list, which Ctrl with an arrow moves.
(defun name-line-p (line) (and (consp line) (member (car line) '(:application :command))))

;; A source as the one text that its line shows and is edited as: its
;; address and its key, with a space between them.
(defun source-words (source)
  (if (and (consp source) (stringp (first source)))
      (concatenate 'string (first source) " " (if (stringp (second source)) (second source) ""))
      (format nil "~S" source)))

;; That text back as a source, (address key); or an error that says why
;; not. The checks are Parker's own (lisp/parker.lisp, ASK), so a source
;; that Settings takes is one that Parker fetches from: a web server whose
;; address begins with https://, or a directory of a volume, such as
;; 2:/packages/ (issue #113). An address that begins with http:// is refused.
(defun source-of (text)
  (let* ((text (clara.system::trimmed text))
         (space (position #\Space text))
         (address (if space (subseq text 0 space) text))
         (key (clara.system::trimmed (if space (subseq text space) ""))))
    (cond ((= (length address) 0)
           (error "a source is the address of a directory and the public half of a key, with a space between them"))
          ((and (not (clara.net::secure-address-p address)) (clara.system::starts-with "http://" address))
           (error "~A does not begin with https://: packages are fetched over a connection that is kept closed, and over no other" address))
          ((not (and (= (length key) 64) (every (lambda (digit) (digit-char-p digit 16)) key)))
           (error "a source is named with the public half of a key, 64 digits in base sixteen, and ~S is not that" key))
          (t (list address key)))))

;; The source of that number is replaced, or added when NUMBER is the
;; count. ATTEMPT calls CLARA.WINDOWS::KEEP after it, which writes
;; /home/settings.lisp.
(defun set-source (number source)
  (setq clara.parker:*sources*
        (append (subseq clara.parker:*sources* 0 number)
                (list source)
                (nthcdr (1+ number) clara.parker:*sources*))))

(defun remove-source (number)
  (setq clara.parker:*sources*
        (append (subseq clara.parker:*sources* 0 number)
                (nthcdr (1+ number) clara.parker:*sources*))))

;; A setting that takes a text, and not one of a few values; and a line of
;; a package source, which is edited the same way.
(defun text-p (line)
  (or (and (setting-p line) (clara.windows::setting-read line) t)
      (source-line-p line)
      (add-source-line-p line)))

;;; A step from one value to the next

;; The number of the choice that is nearest to a value which is none of
;; them: by how far apart they are when the value is a whole number or a
;; ratio and some of the choices are, the first of two that are as near;
;; and the first choice otherwise.
(defun nearest (value choices)
  (let ((best 0) (far nil) (number 0))
    (when (rationalp value)
      (dolist (choice choices)
        (when (rationalp choice)
          (let ((away (abs (- choice value))))
            (when (or (null far) (< away far))
              (setq best number
                    far away))))
        (setq number (1+ number))))
    best))

;; The number of the choice that a step from VALUE comes to: the one after
;; it, or with BACK the one before it, and NIL when there is none that way.
;; A value that is none of the choices, which somebody set elsewhere, goes
;; to the nearest of them, whichever way the step is.
(defun step-from (value choices back)
  (let ((at (position value choices :test #'equal)))
    (cond ((null choices) nil)
          ((null at) (nearest value choices))
          (back (and (> at 0) (1- at)))
          (t (and (< (1+ at) (length choices)) (1+ at))))))

;;; The window

(defstruct panel
  window
  surface         ; what its window is drawn on
  font            ; what the lines are written in: one of CLARA.TYPE:FONT's, or NIL for the console's letters
  wide            ; the size of a cell of that, in pixels
  high
  columns         ; the size of the list's part of the window, in cells:
  rows            ;   the window has one row more, below it, for the status
  ink             ; the pixel of a glyph,
  paper           ; and the pixel around it; the line that is picked has the two the other way round, and so has the status
  accent          ; the pixel of a heading's glyphs
  lines           ; what is listed: headings, settings and names (LISTED)
  listed          ; the lines are LISTED's, and are looked at again before each key and each drawing
  (picked 0)      ; the number of the line that is picked, which is a setting's or a name's
  (top 0)         ; the number of the line in the window's first row
  shown           ; what each row of the window shows, as it was drawn: (text . kind), where the kind is T for the line
                  ;   that is picked and :HEADING for a heading, or NIL for a row to draw again
  message         ; words for the status row, until the next key: what went wrong
  asking          ; the setting whose text is being typed in the status row, or NIL
  (answer "")     ; and what was typed of it
  done)           ; the window is to close

;; Where the parts of a setting's line begin, in cells: its name, the <,
;; and its value. The > stands three cells before the end of the row. A
;; line of a text has no < and no >, and its text begins where the < would
;; be.
(defconstant +name+ 3)
(defconstant +back+ 28)
(defconstant +value+ 30)

(defvar *blank* "        ")

;; How many milliseconds a window waits for something to happen to it
;; before it looks at the variables again.
(defvar *look* 1000)

;; STRING in cells, cut or made longer with spaces: WIDTH cells exactly. An
;; emoji is its two cells, and a cut falls between two characters, so a cut
;; that would split an emoji drops it whole and a space stands there (#250).
(defun fit (string width)
  (loop
    (when (>= (length *blank*) width)
      (return))
    (setq *blank* (concatenate 'string *blank* *blank*)))
  (let ((cells (clara.draw:in-cells string)))
    (cond ((< (length cells) width)
           (concatenate 'string cells (subseq *blank* 0 (- width (length cells)))))
          ((and (> width 0) (< width (length cells)) (char= (char cells width) clara.draw:+taken+))
           (concatenate 'string (subseq cells 0 (1- width)) (subseq *blank* 0 1)))
          (t
           (subseq cells 0 width)))))

;; And a text that is longer than WIDTH ends in three dots where it is cut.
;; The cut counts cells and falls between two characters, as FIT does (#250).
(defun fit-text (string width)
  (let ((cells (clara.draw:in-cells string)))
    (if (and (> (length cells) width) (> width 3))
        (let ((keep (if (and (< (- width 3) (length cells)) (char= (char cells (- width 3)) clara.draw:+taken+))
                        (- width 4)
                        (- width 3))))
          (concatenate 'string (subseq cells 0 keep) (subseq *blank* 0 (- width 3 keep)) "..."))
        (fit string width))))

;; The name of a variable as it is written at a prompt, in small letters:
;; clara.sound:*volume*. A variable of an application's is named by a
;; string, which says it already.
(defun written (variable)
  (if (stringp variable)
      (string-downcase variable)
      (string-downcase (concatenate 'string (package-name (symbol-package variable)) ":" (symbol-name variable)))))

;; What the row of a line shows. A heading is its word. A setting is its
;; name, under the heading and further in, and what it is set to: between
;; a < when there is a value before that one and a > when there is one
;; after, or as the text that it is. A name of the launcher's list is the
;; name, and what kind of line it is there.
(defun row-text (panel line)
  (cond ((stringp line)
         (concatenate 'string " " line))
        ((source-line-p line)
         (concatenate 'string (subseq *blank* 0 +name+)
                      (fit-text (source-words (nth (cdr line) clara.parker:*sources*))
                                (- (panel-columns panel) +name+))))
        ((add-source-line-p line)
         (concatenate 'string (subseq *blank* 0 +name+) "(add a source)"))
        ((consp line)
         (concatenate 'string (fit (concatenate 'string (subseq *blank* 0 +name+) (cdr line)) +back+)
                      "  " (if (eq (car line) :application) "an application" "a command")))
        ((text-p line)
         (concatenate 'string
                      (fit (concatenate 'string (subseq *blank* 0 +name+) (clara.windows::setting-name line)) +back+)
                      (fit-text (clara.windows::setting-words line (clara.windows::setting-now line))
                                (- (panel-columns panel) +back+ 2))))
        (t
         (let* ((value (clara.windows::setting-now line))
                (choices (clara.windows::setting-values line)))
           (concatenate 'string
                        (fit (concatenate 'string (subseq *blank* 0 +name+) (clara.windows::setting-name line)) +back+)
                        (if (step-from value choices t) "< " "  ")
                        (fit (clara.windows::setting-words line value) (- (panel-columns panel) +value+ 4))
                        (if (step-from value choices nil) " >" "  "))))))

;; What the status row says: the text that is being typed, after the
;; variable that it is for; what went wrong with the last key; or the
;; variable that the picked line sets, as a form would name it, and what it
;; is for; or what a key does to a name of the launcher's list.
(defun status (panel)
  (let ((line (nth (panel-picked panel) (panel-lines panel))))
    (cond ((panel-asking panel)
           (concatenate 'string (written (clara.windows::setting-variable (panel-asking panel))) ": "
                        (panel-answer panel)))
          ((panel-message panel))
          ((setting-p line)
           (concatenate 'string (written (clara.windows::setting-variable line)) ": "
                        (clara.windows::setting-note line)))
          ((source-line-p line)
           "clara.parker:*sources*: Enter edits this source, Delete takes it out")
          ((add-source-line-p line)
           "clara.parker:*sources*: Enter adds a source, an address and a key")
          ((consp line)
           (concatenate 'string (if (eq (car line) :application) "an application" "a command")
                        ": Ctrl with the arrow up or down moves it"))
          (t ""))))

;; The text of the status row as it fits in COLUMNS cells after its first
;; blank one, and the column of the cursor in it while a text is being
;; typed, or NIL. A text that is longer than the row has room for shows
;; its end.
(defun status-row (panel columns)
  (let ((text (concatenate 'string " " (status panel))))
    (if (panel-asking panel)
        (let ((over (- (1+ (length text)) columns)))
          (when (> over 0)
            (setq text (concatenate 'string " " (subseq text (1+ over)))))
          (cons (fit text columns) (min (length text) (1- columns))))
        (cons (fit text columns) nil))))

;; The lines are LISTED's again, when they are, and the one that was picked
;; is still picked where it stands now: a name of the launcher's list that
;; was moved, a line that something was defined before.
(defun refresh (panel)
  (when (panel-listed panel)
    (let* ((old (nth (panel-picked panel) (panel-lines panel)))
           (lines (listed))
           (at (position old lines :test #'equal)))
      (setf (panel-lines panel) lines)
      (if at
          (setf (panel-picked panel) at)
          (pick panel (panel-picked panel) nil)))))

;; STRING as one row of the list, its upper left corner at 0 and Y: in cells
;; for a font of one width (DRAW-CELLS), and as a line of text for a font of
;; many widths, so the words of a font like Sans do not come out spaced
;; (issue #179). COLOR is the ink and GROUND the paper of the whole row,
;; which is filled first. The name and value columns drift in a font of many
;; widths; a place for each is still to come (see the report).
(defun draw-row (panel y string color ground)
  (let ((font (panel-font panel)) (surface (panel-surface panel)))
    (if (clara.type:one-width-p font)
        (clara.draw:draw-cells surface 0 y string color ground font)
        (progn
          (clara.draw:fill-rectangle surface 0 y (* (panel-columns panel) (panel-wide panel)) (panel-high panel) ground)
          (clara.draw:draw-text surface 0 y (clara.draw:from-cells string) color nil font)))))

;; The window shows the lines again, around the one that is picked, and the
;; status: each row that is not what was drawn there is drawn, and then
;; shown. The heading that the picked line stands right under stays in
;; sight with it, in a window that has a row for it. Rows under the last
;; line are blank.
(defun render (panel)
  (refresh panel)
  (let* ((rows (panel-rows panel)) (columns (panel-columns panel)) (surface (panel-surface panel))
         (shown (panel-shown panel)) (ink (panel-ink panel)) (paper (panel-paper panel))
         (picked (panel-picked panel)) (font (panel-font panel))
         (first (if (and (> rows 1) (> picked 0) (stringp (nth (1- picked) (panel-lines panel))))
                    (1- picked)
                    picked)))
    (cond ((< first (panel-top panel)) (setf (panel-top panel) first))
          ((>= picked (+ (panel-top panel) rows)) (setf (panel-top panel) (- picked rows -1))))
    (let ((lines (nthcdr (panel-top panel) (panel-lines panel))))
      (dotimes (r rows)
        (let ((row (cons (fit (if lines (row-text panel (car lines)) "") columns)
                         (cond ((null lines) nil)
                               ((stringp (car lines)) :heading)
                               (t (= (+ (panel-top panel) r) picked))))))
          (unless (equal (svref shown r) row)
            (cond ((eq (cdr row) :heading)
                   (draw-row panel (* r (panel-high panel)) (car row) (panel-accent panel) paper))
                  ((cdr row)
                   (draw-row panel (* r (panel-high panel)) (car row) paper ink))
                  (t
                   (draw-row panel (* r (panel-high panel)) (car row) ink paper)))
            (setf (svref shown r) row))
          (setq lines (cdr lines)))))
    ;; The status, with the cursor after the text that is being typed: a cell
    ;; the other way round in a font of one width, and a block as wide as a
    ;; space at the text's own width in a font of many (issue #179).
    (let ((row (status-row panel columns)))
      (unless (equal (svref shown rows) row)
        (if (clara.type:one-width-p font)
            (progn
              (clara.draw:draw-cells surface 0 (* rows (panel-high panel)) (car row) paper ink font)
              (when (cdr row)
                (clara.draw:draw-cells surface (* (cdr row) (panel-wide panel)) (* rows (panel-high panel)) " " ink paper font)))
            (progn
              (clara.draw:fill-rectangle surface 0 (* rows (panel-high panel)) (* columns (panel-wide panel)) (panel-high panel) ink)
              (clara.draw:draw-text surface 0 (* rows (panel-high panel)) (clara.draw:from-cells (car row)) paper nil font)
              (when (cdr row)
                (clara.draw:fill-rectangle surface
                                           (clara.draw:text-width (clara.draw:from-cells (subseq (car row) 0 (cdr row))) font)
                                           (* rows (panel-high panel))
                                           (max 2 (clara.draw:text-width " " font)) (panel-high panel) paper))))
        (setf (svref shown rows) row)))
    (clara.windows:show (panel-window panel))))

;; The window has another size: the lines that there is room for, as wide
;; as it is and 40 cells at the least, and the status under them (Julio's
;; issue #370).
(defun resize (panel width height)
  (let* ((wide (panel-wide panel)) (high (panel-high panel))
         (width (max width (* 40 wide))) (height (max height (* 2 high)))
         (surface (clara.windows:new-surface (panel-window panel) width height))
         (rows (1- (floor height high))))
    (setf (panel-surface panel) surface
          (panel-columns panel) (floor width wide)
          (panel-rows panel) rows
          (panel-shown panel) (make-array (1+ rows) :initial-element nil)
          (panel-top panel) (max 0 (min (panel-top panel) (- (length (panel-lines panel)) rows))))
    (clara.draw:fill-rectangle surface 0 0 width height (panel-paper panel))))

;;; Keys

;; The line that is picked is the one of that number, or the nearest one
;; after it, or with BACK before it, that can be picked: a heading cannot.
;; Where there is none that way, the one that was picked stays.
(defun pick (panel number back)
  (let ((lines (panel-lines panel)) (number (max 0 (min number (1- (length (panel-lines panel)))))))
    (loop
      (when (or (< number 0) (>= number (length lines)))
        (return))
      (when (pickable-p (nth number lines))
        (setf (panel-picked panel) number)
        (return))
      (setq number (if back (1- number) (1+ number))))))

;; FUNCTION is called, and what goes wrong in it is said in the status row.
;; What went well is written down (CLARA.WINDOWS::KEEP).
(defun attempt (panel function)
  (setf (panel-message panel)
        (handler-case (progn (funcall function)
                             (clara.windows::keep)
                             nil)
          (error (condition)
            (format nil "~A" condition)))))

;; The setting that is picked gets the value after the one that it has, or
;; with BACK the one before it, when there is one. What goes wrong in that
;; is said in the status row, and the setting is as it was: letters that
;; the machine has no file of.
(defun change (panel back)
  (let ((setting (nth (panel-picked panel) (panel-lines panel))))
    (when (and (setting-p setting) (not (text-p setting)))
      (let* ((choices (clara.windows::setting-values setting))
             (to (step-from (clara.windows::setting-now setting) choices back)))
        (when to
          (attempt panel (lambda () (clara.windows::setting-set setting (nth to choices)))))))))

;; The name of the launcher's list that is picked goes one place up, or
;; down, among the names of its kind (Julio's issue #215), and stays
;; picked.
(defun shift (panel up)
  (let ((line (nth (panel-picked panel) (panel-lines panel))))
    (when (name-line-p line)
      (attempt panel (lambda ()
                       (if up
                           (clara.windows:move-up (cdr line) (car line))
                           (clara.windows:move-down (cdr line) (car line)))))
      (refresh panel))))

;; The text that a line of a text begins with when it is asked for. A
;; source line begins with its address and its key, and the add line with
;; nothing.
(defun text-of (line value)
  (cond ((source-line-p line) (source-words (nth (cdr line) clara.parker:*sources*)))
        ((add-source-line-p line) "")
        ((clara.windows::setting-text line) (funcall (clara.windows::setting-text line) value))
        ((null value) "")
        ((stringp value) value)
        (t (format nil "~S" value))))

;; Enter on a line of a text: the status row asks for it, beginning with
;; what the variable holds. The file of an application whose variable it
;; is gets loaded first. A source line and the add line of the package
;; sources are asked for the same way (issue #746), with no file to load.
(defun ask (panel line)
  (setf (panel-message panel)
        (handler-case
            (progn
              (cond ((or (source-line-p line) (add-source-line-p line))
                     (setf (panel-asking panel) line
                           (panel-answer panel) (text-of line nil)))
                    (t
                     (when (and (clara.windows::setting-application line) (null (clara.windows::setting-symbol line)))
                       (clara.windows:load-application (clara.windows::setting-application line)))
                     (setf (panel-asking panel) line
                           (panel-answer panel) (text-of line (clara.windows::setting-now line)))))
              nil)
          (error (condition)
            (format nil "~A" condition)))))

;; A key while the status row asks for a text. A character, Backspace and
;; Ctrl-V change it. Enter makes a value of it and sets the variable, or
;; says why it cannot; Escape leaves the variable as it was.
(defun answer-key (panel code)
  (let ((line (panel-asking panel)) (answer (panel-answer panel)))
    (cond ((or (= code 10) (= code 13))
           (setf (panel-asking panel) nil)
           (cond ((source-line-p line)
                  (attempt panel (lambda () (set-source (cdr line) (source-of answer)))))
                 ((add-source-line-p line)
                  (attempt panel (lambda () (set-source (length clara.parker:*sources*) (source-of answer)))))
                 (t
                  (attempt panel (lambda ()
                                   (clara.windows::setting-set line (funcall (clara.windows::setting-read line) answer)))))))
          ((or (= code 27) (= code 3))
           (setf (panel-asking panel) nil))
          ((or (= code 8) (= code 127))
           (when (plusp (length answer))
             (setf (panel-answer panel) (subseq answer 0 (1- (length answer))))))
          ((= code 22)                  ; Ctrl-V: the first line of what was copied last
           (let* ((text (clara.windows:clipboard)) (end (or (position #\Newline text) (length text))))
             (setf (panel-answer panel) (concatenate 'string answer (subseq text 0 end)))))
          ((and (>= code 32) (< code char-code-limit))
           (setf (panel-answer panel) (concatenate 'string answer (string (code-char code))))))))

;; The character with this code was typed in the window, or the key with
;; it. Ctrl with an arrow is the arrow, but on a name of the launcher's
;; list, where Ctrl with the arrow up or down moves the name.
(defun key (panel code)
  (refresh panel)
  (if (panel-asking panel)
      (answer-key panel code)
      (let* ((picked (panel-picked panel)) (last (1- (length (panel-lines panel))))
             (line (nth picked (panel-lines panel)))
             (code (logandc2 code clara.input:+shift+)) ; Settings gives Shift no meaning (issue #157)
             (plain (clara.input:plain-arrow code)))
        (setf (panel-message panel) nil)
        (cond ((and (name-line-p line) (= code (logior clara.input:+control+ clara.input:+up+))) (shift panel t))
              ((and (name-line-p line) (= code (logior clara.input:+control+ clara.input:+down+))) (shift panel nil))
              ((and (= code 127) (source-line-p line)) ; Delete takes a source out (issue #746)
               (attempt panel (lambda () (remove-source (cdr line))))
               (pick panel picked t))
              ((= plain clara.input:+up+) (pick panel (1- picked) t))
              ((= plain clara.input:+down+) (pick panel (1+ picked) nil))
              ((= plain clara.input:+page-up+) (pick panel (- picked (1- (panel-rows panel))) nil))
              ((= plain clara.input:+page-down+) (pick panel (+ picked (1- (panel-rows panel))) t))
              ((= plain clara.input:+home+) (pick panel 0 nil))
              ((= plain clara.input:+end+) (pick panel last t))
              ((= plain clara.input:+left+) (change panel t))
              ((= plain clara.input:+right+) (change panel nil))
              ((and (or (= code 10) (= code 13)) (text-p line)) (ask panel line))
              ((= code 17)              ; Ctrl-Q
               (setf (panel-done panel) t))))))

;;; The pointer

;; The left button went down in the window: on the line of a setting or a
;; name it picks that line, and on the < or the > of a setting, or right
;; beside one, it gives the setting the value before the one that it has,
;; or the one after. While a text is asked for, the pointer does nothing.
(defun point (panel x y buttons)
  (when (and (= 1 (logand buttons 1)) (not (panel-asking panel)))
    (let* ((row (floor y (panel-high panel)))
           (column (floor x (panel-wide panel)))
           (number (+ (panel-top panel) row))
           (line (and (>= y 0) (< row (panel-rows panel)) (nth number (panel-lines panel))))
           (forward (- (panel-columns panel) 3)))
      (when (pickable-p line)
        (setf (panel-message panel) nil
              (panel-picked panel) number)
        (cond ((<= (1- +back+) column (1+ +back+)) (change panel t))
              ((<= (1- forward) column (1+ forward)) (change panel nil)))))))

(defun happened (panel event)
  (refresh panel)
  (case (car event)
    (:key (key panel (cadr event)))
    (:pointer (point panel (cadr event) (caddr event) (cadddr event)))
    ;; The wheel of a mouse (Julio's issue #134): the line that is picked goes one up for each step away
    ;; from the hand, as with the arrow. A heading is passed over.
    (:wheel (unless (panel-asking panel)
              (let ((steps (cadr event)))
                (setf (panel-message panel) nil)
                (dotimes (step (min (abs steps) (length (panel-lines panel))))
                  (if (plusp steps)
                      (pick panel (1- (panel-picked panel)) t)
                      (pick panel (1+ (panel-picked panel)) nil))))))
    (:resize (resize panel (cadr event) (caddr event)))
    (:close (setf (panel-done panel) t))))

;;; The application

;; The letters that the window is written in when it is told none: the ones
;; that the windows of text are written in (CLARA.WINDOWS:*TEXT-FONT*),
;; unless a window of COLUMNS cells would then be wider than the screen has
;; room for, where they are the console's. This is the window in which
;; letters that came out too large are made smaller, so it has to be one
;; that can be read whatever was set in it.
(defun letters-for (columns)
  (let ((font (clara.windows:text-font)) (screen (clara.draw:screen)))
    (if (and font screen
             (> (* columns (clara.draw:cell-width font)) (- (clara.draw:surface-width screen) 48)))
        nil
        font)))

;; How many lines a window shows that is told nothing: all of them, or as
;; many as the screen has room for under Y, in rows HIGH pixels high, with
;; a row for the status.
(defun rows-for (lines y high)
  (let ((screen (clara.draw:screen)))
    (if screen
        (min lines (max 1 (1- (floor (- (clara.draw:surface-height screen) (max 41 (or y 64)) 4) high))))
        lines)))

;; The lines in a window of their own. COLUMNS is how wide the window is,
;; in cells, and ROWS how many lines it shows at once, all of them unless
;; it is told otherwise or the screen has no room for them; X and Y are
;; where the window goes; and FONT is what the lines are written in, one
;; of CLARA.TYPE:FONT's or NIL for the console's letters, and what
;; LETTERS-FOR says when the window is told nothing. LINES, when given,
;; is what the window lists, and is not looked at again. The window is the
;; thread's that calls.
(defun open-panel (&key (columns 62) rows x y (font :fitting) (lines nil given))
  (unless (and (integerp columns) (>= columns 40))
    (error "the window of the settings is 40 cells wide or more, for a line to say its value, and ~S is not" columns))
  (let* ((lines (if given lines (listed)))
         (font (if (eq font :fitting) (letters-for columns) font))
         (wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (rows (or rows (rows-for (length lines) y high)))
         (window (clara.windows:open-window "Settings" (* columns wide) (* (1+ rows) high) :x x :y y
                                            :events t :wheel t :resize t))
         (panel (make-panel :window window :surface (clara.windows:window-surface window)
                            :font font :wide wide :high high :columns columns :rows rows :lines lines
                            :listed (not given)
                            :ink (clara.draw:color 232 227 244) :paper (clara.draw:color 30 27 46)
                            :accent (clara.draw:color 255 184 108)
                            :shown (make-array (1+ rows) :initial-element nil))))
    (pick panel 0 nil)
    panel))

;; What happens to the window is done to the lines, and the window shows
;; what came of it, until the window is to close. When nothing has happened
;; for a second (*LOOK*) the lines are looked at again: what one of them
;; says may have been set somewhere else by then, at a prompt.
(defun run (panel)
  (loop
    (render panel)
    (when (panel-done panel)
      (return))
    (let ((event (clara.windows:next-event (panel-window panel) *look*)))
      (when event
        (happened panel event)))
    ;; And whatever else has happened by now, before anything is drawn.
    (loop
      (let ((event (clara.windows:next-event (panel-window panel) 0)))
        (unless event
          (return))
        (happened panel event)))))

;; The application: the settings are listed until the window closes.
;; Whoever calls is the window's program for as long: the launcher starts a
;; thread for that.
(defun settings (&rest options)
  (let ((panel (apply #'open-panel options)))
    (unwind-protect (run panel)
      (clara.windows:close-window (panel-window panel)))
    nil))

(clara.windows:define-application "Settings" #'settings)

;;; Settings that this batch adds, beside each other (issue #617 and the
;;; ones of p3 and p5). The machine's name and where it stands, which
;;; MACHINE-INSTANCE, SHORT-SITE-NAME and LONG-SITE-NAME give once the
;;; owner has typed them (lisp/system.lisp): any words name a site, and
;;; nothing leaves it NIL. They stand under a heading of their own, which
;;; comes after the headings of lisp/system.lisp, so the lines above keep
;;; their places.

(clara.windows:define-setting "Machine name" "This machine" 'clara::*machine-instance*
  :read #'clara.system::site-from :says (clara.system::text-words "none")
  :note "the name of this machine")
(clara.windows:define-setting "Site, in short" "This machine" 'clara::*short-site-name*
  :read #'clara.system::site-from :says (clara.system::text-words "none")
  :note "where this machine stands, in short")
(clara.windows:define-setting "Site, in full" "This machine" 'clara::*long-site-name*
  :read #'clara.system::site-from :says (clara.system::text-words "none")
  :note "where this machine stands, in full")
