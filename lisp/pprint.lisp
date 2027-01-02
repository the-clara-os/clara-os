;;;; pprint.lisp: the pretty printer
;;;;
;;;; A text that is too long for its line is broken where it says that it
;;;; may be, and the lines that follow begin under the part that they
;;;; belong to. Whoever writes says where: PPRINT-LOGICAL-BLOCK marks a
;;;; part of the text that belongs together, PPRINT-NEWLINE a place where a
;;;; line may end, PPRINT-INDENT how far the following lines stand in, and
;;;; PPRINT-TAB a column to go on at. PPRINT-FILL, PPRINT-LINEAR and
;;;; PPRINT-TABULAR write a list in three such ways, and a table says
;;;; which function writes an object of which type (SET-PPRINT-DISPATCH,
;;;; *PRINT-PPRINT-DISPATCH*). All of it happens while *PRINT-PRETTY* is
;;;; true, and a line is as long as *PRINT-RIGHT-MARGIN* says, or 80
;;;; characters.
;;;;
;;;; The outermost PPRINT-LOGICAL-BLOCK puts a stream of its own in front
;;;; of the stream that it writes to. That stream keeps the characters
;;;; that it is given in a buffer, and beside them a queue of what was
;;;; said between them: a block begins, a block ends, a line may end here,
;;;; the lines stand in so far from here on, go on at this column. A part
;;;; of the queue is settled as soon as the buffer shows whether what
;;;; follows it fits on the line. Then its line goes on to the stream
;;;; behind, and the buffer begins again with what the next line begins
;;;; with. So a text of any length is written with a buffer about as long
;;;; as a line.
;;;;
;;;; This is the algorithm of XP (Richard C. Waters, "XP: A Common Lisp
;;;; Pretty Printing System", 1989), which Common Lisp took its pretty
;;;; printer from, in the shape that CMU Common Lisp and SBCL gave it
;;;; (SBCL's src/code/pprint.lisp). The functions below follow SBCL's step
;;;; for step, so that a text breaks here where it breaks there, and the
;;;; tests can hold one against the other (tools/language.txt,
;;;; tools/format.txt).
;;;;
;;;; What is not here: the layouts that a Lisp gives its own code, a DEFUN
;;;; or a LET. A list is written as PPRINT-FILL writes it, whatever its
;;;; first element is.
;;;;
;;;; The names that Common Lisp has for all this are symbols of
;;;; COMMON-LISP, which this file exports from there, as lisp/clos.lisp
;;;; does for its part of the language. The five variables are in
;;;; lisp/boot.lisp, where WRITE binds them. What is the file's own is in
;;;; CLARA.PPRINT. SBCL cannot load the file, since it has every one of
;;;; these names: under SBCL its own pretty printer stands in.

(in-package "COMMON-LISP")

(export '(pprint pprint-logical-block pprint-pop pprint-exit-if-list-exhausted
          pprint-newline pprint-indent pprint-tab pprint-fill pprint-linear pprint-tabular
          pprint-dispatch set-pprint-dispatch copy-pprint-dispatch))

(defpackage "CLARA.PPRINT"
  (:use "COMMON-LISP"))
(in-package "CLARA.PPRINT")

;;; The stream

;; A block that has begun for good: one that did not fit on its line.
(defstruct area
  (start-column 0)         ; the column that the block began at, which :BLOCK counts from
  (section-column 0)       ; the column that its section began at, which a tab of a section counts from
  (per-line-end 0)         ; how much of a new line is the prefixes that every line has
  (prefix-length 0)        ; how much of a new line is given: those prefixes, and blanks up to the indentation
  (suffix-length 0)        ; how long the suffixes of the open blocks are together
  (section-start-line 0))  ; the line that its section began on

;; What was said between two characters. KIND is :NEWLINE, :INDENT, :START,
;; :END or :TAB, and PLACE is how many characters had been written by
;; then. DEPTH is how many blocks were open, and UNTIL is the newline that
;; ends the section which a newline or the start of a block begins. A, B, C
;; and D are what the kind has to say:
;;
;;   :NEWLINE   A is :LINEAR, :FILL, :MISER, :MANDATORY, or :LITERAL for a
;;              new line that was written as a character
;;   :INDENT    A is :BLOCK or :CURRENT, and B is how many columns
;;   :START     A is the end of the block once there is one, B the prefix
;;              when every line has it, and C the suffix
;;   :END       C is the suffix
;;   :TAB       A says that it counts from the section, B that it counts
;;              from where the line is; C and D are the column and the step
(defstruct op
  kind (place 0) (depth 0) until a b c d)

(defstruct (pretty (:constructor make-pretty (target line-length start-column lines)))
  target         ; the stream behind, which the lines go to
  line-length    ; how many characters a line may have
  start-column   ; the column of that stream which the buffer's first character goes to
  lines          ; *PRINT-LINES* when the stream was made
  (buffer (make-string 128)) ; what was written and has not gone on,
  (fill 0)                   ; which is so many characters
  (offset 0)     ; how many characters went before the buffer's first: a place less this is an index into the buffer
  (line 0)       ; how many lines have gone on
  (blocks (list (make-area))) ; the blocks that have begun for good, the innermost first, and one for outside them all
  (prefix (make-string 128))  ; what a new line begins with
  (suffix (make-string 128))  ; the suffixes of the open blocks, the outermost at its end
  queue          ; what was said and is not settled, the oldest first,
  last           ; and the last cons of that list
  pending        ; the blocks that have begun in the queue and not ended there, the innermost first
  closed)        ; the outermost block has ended: what is written now goes straight on

;; The characters of FROM between START and END, in TO from AT on. The two
;; may be one string, and the two parts of it may overlap.
(defun move (to at from start end)
  (if (and (eq to from) (> at start))
      (do ((i (1- end) (1- i))
           (j (+ at (- end start) -1) (1- j)))
          ((< i start))
        (setf (char to j) (char from i)))
      (do ((i start (1+ i))
           (j at (1+ j)))
          ((>= i end))
        (setf (char to j) (char from i))))
  to)

(defun blanks (string start end)
  (do ((i start (1+ i)))
      ((>= i end))
    (setf (char string i) #\Space)))

;; How long a string becomes that was LENGTH characters long and is MORE
;; characters short.
(defun grown (length more)
  (max (* length 2) (+ length (floor (* more 5) 4))))

(defun place-index (place state)
  (- place (pretty-offset state)))

;; How wide a tab is, for a line that has come as far as COLUMN and a
;; section that began at SECTION-START.
(defun tab-size (tab section-start column)
  (let* ((origin (if (op-a tab) section-start 0))
         (colnum (op-c tab))
         (colinc (op-d tab))
         (position (- column origin)))
    (cond ((op-b tab)
           (unless (<= colinc 1)
             (let ((over (rem (+ position colnum) colinc)))
               (unless (zerop over)
                 (setq colnum (+ colnum (- colinc over))))))
           colnum)
          ((< position colnum) (- colnum position))
          ((zerop colinc) 0)
          (t (- colinc (rem (- position colnum) colinc))))))

;; The column of the character at INDEX of the buffer, once the tabs
;; before it are as wide as they will be.
(defun index-column (index state)
  (let ((column (pretty-start-column state))
        (section-start (area-section-column (car (pretty-blocks state))))
        (end (+ index (pretty-offset state))))
    (dolist (op (pretty-queue state))
      (when (>= (op-place op) end)
        (return))
      (let ((kind (op-kind op)))
        (cond ((eq kind :tab)
               (setq column (+ column (tab-size op section-start (+ column (place-index (op-place op) state))))))
              ((or (eq kind :newline) (eq kind :start))
               (setq section-start (+ column (place-index (op-place op) state)))))))
    (+ column index)))

(defun place-column (place state)
  (index-column (place-index place state) state))

;; The column that the stream is at, which %STREAM-COLUMN asks
;; (lisp/boot.lisp).
(defun column (state)
  (index-column (pretty-fill state) state))

;; The tabs of the queue as far as THROUGH, or all of them, become blanks
;; in the buffer.
(defun expand-tabs (state through)
  (let ((insertions nil)
        (additional 0)
        (column (pretty-start-column state))
        (section-start (area-section-column (car (pretty-blocks state)))))
    (dolist (op (pretty-queue state))
      (let ((kind (op-kind op)))
        (cond ((eq kind :tab)
               (let* ((index (place-index (op-place op) state))
                      (size (tab-size op section-start (+ column index))))
                 (unless (zerop size)
                   (setq insertions (cons (cons index size) insertions))
                   (setq additional (+ additional size))
                   (setq column (+ column size)))))
              ((or (eq kind :newline) (eq kind :start))
               (setq section-start (+ column (place-index (op-place op) state))))))
      (when (eq op through)
        (return)))
    (when insertions
      (let* ((fill (pretty-fill state))
             (new-fill (+ fill additional))
             (buffer (pretty-buffer state))
             (new-buffer buffer)
             (length (length buffer))
             (end fill))
        (when (> new-fill length)
          (setq new-buffer (make-string (grown length (- new-fill length))))
          (setf (pretty-buffer state) new-buffer))
        (setf (pretty-fill state) new-fill)
        (setf (pretty-offset state) (- (pretty-offset state) additional))
        (dolist (insertion insertions)
          (let* ((source (car insertion))
                 (amount (cdr insertion))
                 (destination (+ source additional)))
            (move new-buffer destination buffer source end)
            (blanks new-buffer (- destination amount) destination)
            (setq additional (- additional amount))
            (setq end source)))
        (unless (eq new-buffer buffer)
          (move new-buffer 0 buffer 0 end))))))

;; The lines that follow begin at COLUMN, or after the prefixes that every
;; line has when those reach further.
(defun set-indentation (state column)
  (let* ((prefix (pretty-prefix state))
         (prefix-length (length prefix))
         (area (car (pretty-blocks state)))
         (current (area-prefix-length area))
         (column (max (area-per-line-end area) column)))
    (when (> column prefix-length)
      (setq prefix (move (make-string (grown prefix-length (- column prefix-length))) 0 prefix 0 current))
      (setf (pretty-prefix state) prefix))
    (when (> column current)
      (blanks prefix current column))
    (setf (area-prefix-length area) column)))

;; A block begins for good at COLUMN: it does not fit on the line.
(defun really-start-block (state column prefix suffix)
  (let* ((previous (car (pretty-blocks state)))
         (suffix-length (area-suffix-length previous))
         (area (make-area :start-column column
                          :section-column column
                          :per-line-end (area-per-line-end previous)
                          :prefix-length (area-prefix-length previous)
                          :suffix-length suffix-length
                          :section-start-line (pretty-line state))))
    (setf (pretty-blocks state) (cons area (pretty-blocks state)))
    (set-indentation state column)
    (when prefix
      (setf (area-per-line-end area) column)
      (move (pretty-prefix state) (- column (length prefix)) prefix 0 (length prefix)))
    (when suffix
      (let* ((total (pretty-suffix state))
             (total-length (length total))
             (additional (length suffix))
             (new-length (+ suffix-length additional)))
        (when (> new-length total-length)
          (let ((longer (make-string (max (* total-length 2) (+ suffix-length (floor (* additional 5) 4))))))
            (move longer (- (length longer) suffix-length) total (- total-length suffix-length) total-length)
            (setq total longer)
            (setq total-length (length longer))
            (setf (pretty-suffix state) total)))
        (move total (- total-length new-length) suffix 0 additional)
        (setf (area-suffix-length area) new-length)))))

(defun really-end-block (state)
  (let ((old-indent (area-prefix-length (car (pretty-blocks state)))))
    (setf (pretty-blocks state) (cdr (pretty-blocks state)))
    (let ((new-indent (area-prefix-length (car (pretty-blocks state)))))
      (when (> new-indent old-indent)
        (blanks (pretty-prefix state) old-indent new-indent)))))

;; A block that has so little room left writes one element to a line.
(defun misering-p (state)
  (and (integerp *print-miser-width*)
       (<= (- (pretty-line-length state) (area-start-column (car (pretty-blocks state))))
           *print-miser-width*)))

;; Whether what is written as far as UNTIL fits on the line: T, NIL, or
;; :DONT-KNOW while there is no UNTIL and the line is not full yet. FORCE
;; makes that a no.
(defun fits-p (state until force)
  (let ((available (pretty-line-length state)))
    (when (and (not *print-readably*)
               (pretty-lines state)
               (= (pretty-lines state) (pretty-line state)))
      (setq available (- available 3 (area-suffix-length (car (pretty-blocks state)))))) ; room for " .."
    (cond (until (<= (place-column (op-place until) state) available))
          (force nil)
          ((> (column state) available) nil)
          (t :dont-know))))

;; The line ends at the newline UNTIL: it goes on to the stream behind,
;; and the buffer begins again with what the next line begins with. The
;; blanks at the end of a line are left out, except before a new line that
;; was written as a character. Once *PRINT-LINES* lines are written, two
;; dots and the suffixes of the open blocks end the text.
(defun output-line (state until)
  (let* ((target (pretty-target state))
         (buffer (pretty-buffer state))
         (literal (eq (op-a until) :literal))
         (consumed (place-index (op-place until) state))
         (printed (if literal
                      consumed
                      (do ((i consumed (1- i)))
                          ((or (zerop i) (char/= (char buffer (1- i)) #\Space)) i))))
         (line (1+ (pretty-line state))))
    (write-string buffer target :start 0 :end printed)
    (when (and (not *print-readably*)
               (pretty-lines state)
               (>= line (pretty-lines state)))
      (write-string " .." target)
      (let ((suffix-length (area-suffix-length (car (pretty-blocks state))))
            (suffix (pretty-suffix state)))
        (unless (zerop suffix-length)
          (write-string suffix target :start (- (length suffix) suffix-length) :end (length suffix))))
      (throw state t))
    (setf (pretty-line state) line)
    (write-string (string #\Newline) target)
    (setf (pretty-start-column state) 0)
    (let* ((fill (pretty-fill state))
           (area (car (pretty-blocks state)))
           (prefix-length (if literal (area-per-line-end area) (area-prefix-length area)))
           (shift (- consumed prefix-length))
           (new-fill (- fill shift))
           (new-buffer buffer)
           (length (length buffer)))
      (when (> new-fill length)
        (setq new-buffer (make-string (grown length (- new-fill length))))
        (setf (pretty-buffer state) new-buffer))
      (move new-buffer prefix-length buffer consumed fill)
      (move new-buffer 0 (pretty-prefix state) 0 prefix-length)
      (setf (pretty-fill state) new-fill)
      (setf (pretty-offset state) (+ (pretty-offset state) shift))
      (unless literal
        (setf (area-section-column area) prefix-length)
        (setf (area-section-start-line area) line)))))

;; As much of the queue is settled as the buffer can tell: a newline ends
;; its line or does not, a block begins for good or is taken out of the
;; queue whole because it fits, an indentation and a tab take effect.
;; FORCE says that a new line follows whatever comes, so what does not
;; know yet whether it fits does not. True when a line went on.
(defun maybe-output (state force)
  (let ((tail (pretty-queue state))
        (output-anything nil))
    (loop
      (unless tail
        (setf (pretty-last state) nil)
        (return))
      (let* ((next (car tail))
             (kind (op-kind next)))
        (setq tail (cdr tail))
        (cond ((eq kind :newline)
               (when (let ((how (op-a next)))
                       (cond ((eq how :miser) (misering-p state))
                             ((eq how :fill)
                              (or (misering-p state)
                                  (> (pretty-line state) (area-section-start-line (car (pretty-blocks state))))
                                  (let ((fits (fits-p state (op-until next) force)))
                                    (cond ((eq fits t) nil)
                                          ((null fits) t)
                                          (t (return))))))
                             (t t)))
                 (setq output-anything t)
                 (output-line state next)))
              ((eq kind :indent)
               (unless (misering-p state)
                 (set-indentation state (+ (if (eq (op-a next) :block)
                                               (area-start-column (car (pretty-blocks state)))
                                               (place-column (op-place next) state))
                                           (op-b next)))))
              ((eq kind :start)
               (let ((fits (fits-p state (op-until next) force)))
                 (cond ((eq fits t)       ; the block fits: its text stays, and nothing of it is in the queue any more
                        (expand-tabs state (op-a next))
                        (setq tail (cdr (member (op-a next) tail))))
                       ((null fits)
                        (really-start-block state (place-column (op-place next) state) (op-b next) (op-c next)))
                       (t (return)))))
              ((eq kind :end) (really-end-block state))
              (t (expand-tabs state next))))
      (setf (pretty-queue state) tail))
    output-anything))

;; The buffer is full and no line could go on: the part of it that
;; nothing in the queue can change any more goes on by itself.
(defun output-partial-line (state)
  (let* ((fill (pretty-fill state))
         (queue (pretty-queue state))
         (count (if queue (place-index (op-place (car queue)) state) fill))
         (buffer (pretty-buffer state)))
    (when (zerop count)
      (error "the pretty printer has a full line and nothing of it that can go on"))
    (write-string buffer (pretty-target state) :start 0 :end count)
    (setf (pretty-start-column state) (+ (pretty-start-column state) count))
    (move buffer 0 buffer count fill)
    (setf (pretty-fill state) (- fill count))
    (setf (pretty-offset state) (+ (pretty-offset state) count))))

;; How many characters the buffer has room for, which is one at the least.
;; A buffer that is full and holds more than a line sends on what it can; a
;; shorter one grows by WANT characters and a quarter.
(defun room-for (state want)
  (let* ((buffer (pretty-buffer state))
         (length (length buffer))
         (fill (pretty-fill state))
         (available (- length fill)))
    (cond ((plusp available) available)
          ((> fill (pretty-line-length state))
           (unless (maybe-output state nil)
             (output-partial-line state))
           (room-for state want))
          (t
           (let ((longer (make-string (grown length (- want available)))))
             (setf (pretty-buffer state) (move longer 0 buffer 0 fill))
             (- (length longer) fill))))))

(defun enqueue (state op)
  (let ((cell (list op)))
    (setf (op-place op) (+ (pretty-fill state) (pretty-offset state)))
    (if (pretty-last state)
        (setf (cdr (pretty-last state)) cell)
        (setf (pretty-queue state) cell))
    (setf (pretty-last state) cell)
    op))

;; A line may end here, or ends here. The newline also ends the section of
;; every newline and of every start of a block in the queue that is not
;; deeper inside than it is.
(defun enqueue-newline (state kind)
  (let* ((depth (length (pretty-pending state)))
         (newline (enqueue state (make-op :kind :newline :a kind :depth depth))))
    (dolist (op (pretty-queue state))
      (when (and (not (eq op newline))
                 (or (eq (op-kind op) :newline) (eq (op-kind op) :start))
                 (null (op-until op))
                 (<= depth (op-depth op)))
        (setf (op-until op) newline)))
    (maybe-output state (or (eq kind :literal) (eq kind :mandatory)))))

;; The characters of STRING between START and END, none of them a new
;; line, go into the buffer.
(defun put (state string start end)
  (unless (= start end)
    (let ((chars (- end start)))
      (loop
        (let* ((count (min (room-for state chars) chars))
               (fill (pretty-fill state)))
          (move (pretty-buffer state) fill string start (+ start count))
          (setf (pretty-fill state) (+ fill count))
          (setq chars (- chars count))
          (when (zerop count)
            (return))
          (setq start (+ start count)))))))

;; What is written to the stream: the characters go into the buffer, and a
;; new line among them is a newline of the queue that ends its line
;; whatever fits.
(defun take (state string)
  (if (pretty-closed state)
      (write-string string (pretty-target state))
      (let ((start 0)
            (end (length string)))
        (loop
          (let ((newline (position #\Newline string :start start)))
            (put state string start (or newline end))
            (unless newline
              (return))
            (enqueue-newline state :literal)
            (setq start (1+ newline)))))))

(defun start-block (state prefix per-line-p suffix)
  (when prefix
    (take state prefix))
  (let ((start (enqueue state (make-op :kind :start :b (and per-line-p prefix) :c suffix
                                       :depth (length (pretty-pending state))))))
    (setf (pretty-pending state) (cons start (pretty-pending state)))))

(defun end-block (state)
  (let* ((start (car (pretty-pending state)))
         (end (enqueue state (make-op :kind :end :c (op-c start)))))
    (setf (pretty-pending state) (cdr (pretty-pending state)))
    (take state (op-c start))
    (setf (op-a start) end)))

;; The outermost block has ended: all that is left goes on.
(defun finish (state)
  (maybe-output state nil)
  (expand-tabs state nil)
  (write-string (pretty-buffer state) (pretty-target state) :start 0 :end (pretty-fill state)))

;;; Blocks

;; How long a line may be, and how many lines there may be.
(defun line-length ()
  (if (and (integerp *print-right-margin*) (plusp *print-right-margin*))
      *print-right-margin*
      80))

(defun lines ()
  (and (integerp *print-lines*) (>= *print-lines* 0) *print-lines*))

;; The pretty printer's own stream that STREAM names, when it names one:
;; what the stream keeps (PRETTY, above).
(defun state-of (stream)
  (cdr (assoc stream cl::%pretty)))

;; The same for a stream that a function was handed, NIL and T among it,
;; and only while *PRINT-PRETTY* is true: a newline, an indentation and a
;; tab are for nobody otherwise.
(defun listening (stream)
  (let ((stream (cl::%output stream)))
    (and *print-pretty* (state-of stream))))

;; *PRINT-CIRCLE*: the labels, #n= and #n#, come from one table for a
;; piece of writing, which the printer keeps (kernel/lisp/print.c, "A
;; piece of writing") and which everything that writes the piece shares:
;; the printer, a method of PRINT-OBJECT, and the pretty printer here
;; (issue #620). The variable CL::%CIRCLE holds the table while the piece
;; is written. The outermost writer binds it and writes the piece twice,
;; as SBCL does: once to nowhere, to note what the piece holds, and once
;; to write. So the forms of a PPRINT-LOGICAL-BLOCK run twice while
;; *PRINT-CIRCLE* is true.

;; WRITE, a function of a stream, writes a piece. It is called once when
;; a piece is under way already, or when the variable is NIL.
(defun as-a-piece (stream write)
  (if (and *print-circle* (null cl::%circle))
      (let ((cl::%circle (cl::%circle-record)))
        (funcall write (make-broadcast-stream))
        (cl::%circle-writing cl::%circle)
        (funcall write stream))
      (funcall write stream)))

;; What the table says of an object that is written part by part here.
;; True when the object is done with: its #n# is written, or the round
;; that notes has come to it before. The #n= of an object that is there
;; twice is written first.
(defun met (object stream)
  (let ((label (cl::%circle-met object)))
    (cond ((null label) nil)
          ((eq label t) t)
          ((plusp label) (write-string (format nil "#~D=" label) stream) nil)
          (t (write-string (format nil "#~D#" (- label)) stream) t))))

;; The object that PRETTY-WRITE has asked the table about, and that it
;; hands to a block: the block does not ask again.
(defvar *met* nil)

;; One block on a stream that is the pretty printer's already. What is no
;; list is written as WRITE writes it, without prefix and suffix, and a
;; list that lies deeper than *PRINT-LEVEL* allows is a #. A list that is
;; there twice is its #n# in place of the block, and its #n= comes before
;; the # and before the prefix, as the printer has them. Inside the
;; block *PRINT-LEVEL* is one less, which is how the printer counts depth
;; where Lisp runs in the middle of its work (kernel/lisp/print.c).
(defun in-block (stream state object prefix per-line-p suffix body)
  (cond ((not (listp object))
         (put-object object stream))
        ((and (consp object) (not (eq object *met*)) (met object stream)))
        ((and (not *print-readably*) (eql *print-level* 0))
         (write-string "#" stream))
        (t
         (let ((*print-level* (if (and (integerp *print-level*) (plusp *print-level*))
                                  (1- *print-level*)
                                  *print-level*)))
           (start-block state prefix per-line-p suffix)
           (funcall body stream object)
           (end-block state)))))

;; What PPRINT-LOGICAL-BLOCK comes to. BODY is called with the stream to
;; write to and the list. The outermost block makes that stream and sends
;; on what is left in it at the end; a block inside another writes to the
;; stream that is there. The stream begins at the column that the stream
;; behind it is at, when that one knows (%STREAM-COLUMN, lisp/boot.lisp).
(defun call-in-block (stream object prefix per-line-p suffix body)
  (let* ((stream (cl::%output stream))
         (state (state-of stream)))
    (if state
        (in-block stream state object prefix per-line-p suffix body)
        (as-a-piece
         stream
         (lambda (stream)
           (let* ((state (make-pretty stream (line-length) (or (cl::%stream-column stream) 0) (lines)))
                  (pretty (clara:make-stream :write-string (lambda (string) (take state string)))))
             (unwind-protect
                  (let ((cl::%pretty (cons (cons pretty state) cl::%pretty)))
                    (catch state          ; which OUTPUT-LINE throws to when *PRINT-LINES* lines are written
                      (in-block pretty state object prefix per-line-p suffix body)
                      (finish state)))
               (setf (pretty-closed state) t))))))
    nil))

;; A prefix or a suffix, which has to be a string.
(defun a-string (value keyword)
  (if (stringp value)
      value
      (cl::%type-error value 'string "PPRINT-LOGICAL-BLOCK wants a string after ~S, and ~S is not one" keyword value)))

;; Whether PPRINT-POP has an element to give. What is left of a list that
;; does not end in NIL is written after a dot, and three dots stand for
;; what *PRINT-LENGTH* leaves out; the block ends there either way. With
;; *PRINT-CIRCLE*, what is left of a list is written after a dot too when
;; it is an object that is there twice, with its label: (1 . #1=(2 . #1#)).
(defun more-p (list count stream)
  (cond ((not (listp list))
         (write-string ". " stream)
         (put-object list (cl::%output stream))
         nil)
        ((and (not *print-readably*) (eql count *print-length*))
         (write-string "..." stream)
         nil)
        ((and list (plusp count) (cl::%circle-rest list))
         (write-string ". " stream)
         (put-object list (cl::%output stream))
         nil)
        (t t)))

;; (pprint-logical-block (stream list :prefix "(" :suffix ")") form...): the
;; forms write to STREAM, which is the pretty printer's stream while they
;; run. NIL for the stream is *STANDARD-OUTPUT* and T is *TERMINAL-IO*, and
;; the variable itself is bound then. :PER-LINE-PREFIX in place of :PREFIX
;; begins every line of the block with the string. Inside, (pprint-pop)
;; gives the next element of the list and (pprint-exit-if-list-exhausted)
;; leaves the block when there is none.
(defmacro pprint-logical-block ((stream-symbol object &key (prefix nil prefix-p) (per-line-prefix nil per-line-p)
                                                       (suffix "" suffix-p))
                                &body body)
  (unless (symbolp stream-symbol)
    (error "PPRINT-LOGICAL-BLOCK wants a variable that holds its stream, and ~S is not one" stream-symbol))
  (when (and prefix-p per-line-p)
    (error "PPRINT-LOGICAL-BLOCK takes a :PREFIX or a :PER-LINE-PREFIX, and not the two of them"))
  (let ((variable (cond ((null stream-symbol) '*standard-output*)
                        ((eq stream-symbol t) '*terminal-io*)
                        (t stream-symbol)))
        (stream (gensym)) (list (gensym)) (count (gensym)) (done (gensym)))
    (multiple-value-bind (declarations forms) (cl::%split-body body)
      `(call-in-block ,variable ,object
                      ,(cond (prefix-p `(a-string ,prefix :prefix))
                             (per-line-p `(a-string ,per-line-prefix :per-line-prefix)))
                      ,per-line-p
                      ,(if suffix-p `(a-string ,suffix :suffix) "")
                      (lambda (,stream ,list)
                        (let ((,variable ,stream) (,count 0))
                          ,@declarations
                          (block ,done
                            (macrolet ((pprint-pop ()
                                         '(progn
                                            (or (more-p ,list ,count ,variable)
                                                (return-from ,done nil))
                                            (setq ,count (1+ ,count))
                                            (prog1 (car ,list) (setq ,list (cdr ,list)))))
                                       (pprint-exit-if-list-exhausted ()
                                         '(if (null ,list) (return-from ,done nil))))
                              ,@forms))))))))

(defmacro pprint-pop ()
  (error "PPRINT-POP stands inside a PPRINT-LOGICAL-BLOCK, and this one does not"))

(defmacro pprint-exit-if-list-exhausted ()
  (error "PPRINT-EXIT-IF-LIST-EXHAUSTED stands inside a PPRINT-LOGICAL-BLOCK, and this one does not"))

;;; What a block is told

;; A line may end here. :LINEAR ends it when the block does not fit on
;; one line, :FILL when what follows as far as the next newline does not
;; fit, :MISER when the block has *PRINT-MISER-WIDTH* columns or fewer, and
;; :MANDATORY always.
(defun pprint-newline (kind &optional stream)
  (unless (member kind '(:linear :fill :miser :mandatory))
    (cl::%type-error kind '(member :linear :fill :miser :mandatory)
                     "PPRINT-NEWLINE wants :LINEAR, :FILL, :MISER or :MANDATORY, and ~S is none of them" kind))
  (let ((state (listening stream)))
    (when state
      (enqueue-newline state kind)))
  nil)

;; The lines that follow in this block begin N columns after the block's
;; first character, or after where the line is now for :CURRENT. Of a
;; number that is no integer the part before the point counts, as in SBCL.
(defun pprint-indent (relative-to n &optional stream)
  (unless (member relative-to '(:block :current))
    (cl::%type-error relative-to '(member :block :current)
                     "PPRINT-INDENT wants :BLOCK or :CURRENT, and ~S is neither" relative-to))
  (unless (realp n)
    (cl::%type-error n 'real "PPRINT-INDENT wants a number of columns, and ~S is not one" n))
  (let ((state (listening stream)))
    (when state
      (enqueue state (make-op :kind :indent :a relative-to :b (truncate n)))))
  nil)

;; Blanks as far as column COLNUM, or as far as the next column that is a
;; number of COLINCs after it. :SECTION counts from where the section
;; began in place of the line, and the two that end in -RELATIVE write
;; COLNUM blanks and then go on to a column that COLINC divides.
(defun pprint-tab (kind colnum colinc &optional stream)
  (unless (member kind '(:line :section :line-relative :section-relative))
    (cl::%type-error kind '(member :line :section :line-relative :section-relative)
                     "PPRINT-TAB wants :LINE, :SECTION, :LINE-RELATIVE or :SECTION-RELATIVE, and ~S is none of them" kind))
  (unless (and (integerp colnum) (>= colnum 0))
    (cl::%type-error colnum '(integer 0) "PPRINT-TAB wants a column from 0 on, and ~S is not one" colnum))
  (unless (and (integerp colinc) (>= colinc 0))
    (cl::%type-error colinc '(integer 0) "PPRINT-TAB wants a step from 0 on, and ~S is not one" colinc))
  (let ((state (listening stream)))
    (when state
      (enqueue state (make-op :kind :tab
                              :a (or (eq kind :section) (eq kind :section-relative))
                              :b (or (eq kind :line-relative) (eq kind :section-relative))
                              :c colnum :d colinc))))
  nil)

;;; Lists

;; A list with a :FILL newline after each element: as many to a line as
;; fit. COLON says that parentheses stand around it. The fourth argument
;; is there for the ~/ of FORMAT and says nothing.
(defun pprint-fill (stream list &optional (colon t) at)
  (declare (ignore at))
  (pprint-logical-block (stream list :prefix (if colon "(" "") :suffix (if colon ")" ""))
    (pprint-exit-if-list-exhausted)
    (loop
      (put-object (pprint-pop) stream)
      (pprint-exit-if-list-exhausted)
      (write-string " " stream)
      (pprint-newline :fill stream)))
  nil)

;; The same with :LINEAR newlines: all on one line, or one to a line.
(defun pprint-linear (stream list &optional (colon t) at)
  (declare (ignore at))
  (pprint-logical-block (stream list :prefix (if colon "(" "") :suffix (if colon ")" ""))
    (pprint-exit-if-list-exhausted)
    (loop
      (put-object (pprint-pop) stream)
      (pprint-exit-if-list-exhausted)
      (write-string " " stream)
      (pprint-newline :linear stream)))
  nil)

;; As PPRINT-FILL, and each element begins at a column that TABSIZE
;; divides, counted from the first: a table.
(defun pprint-tabular (stream list &optional (colon t) at (tabsize 16))
  (declare (ignore at))
  (pprint-logical-block (stream list :prefix (if colon "(" "") :suffix (if colon ")" ""))
    (pprint-exit-if-list-exhausted)
    (loop
      (put-object (pprint-pop) stream)
      (pprint-exit-if-list-exhausted)
      (write-string " " stream)
      (pprint-tab :section-relative 0 (or tabsize 16) stream)
      (pprint-newline :fill stream)))
  nil)

;;; Which function writes what

;; A table of the pretty printer's: its entries, each a type, a priority
;; and a function of a stream and an object, the highest priority first.
;; The table that WITH-STANDARD-IO-SYNTAX binds cannot be changed.
(defstruct (table (:constructor make-table (entries standard)))
  entries standard)

(defmethod print-object ((table table) stream)
  (print-unreadable-object (table stream :identity t)
    (write-string "PPRINT-DISPATCH-TABLE" stream)))

(defvar *standard* (make-table nil t))

(defun a-table (table who)
  (if (table-p table)
      table
      (cl::%type-error table 'table "~A wants a table of the pretty printer's, and ~S is not one" who table)))

;; The entry of the table that writes OBJECT: the first whose type the
;; object is of. NIL for the table is the table that the pretty printer
;; begins with.
(defun entry-for (object table)
  (dolist (entry (table-entries (if table (a-table table '*print-pprint-dispatch*) *standard*)))
    (when (typep object (car entry))
      (return entry))))

;; What writes an object that no entry is for.
(defun plainly (stream object)
  (plain object (cl::%output stream)))

(defun pprint-dispatch (object &optional (table *print-pprint-dispatch*))
  (let ((entry (entry-for object table)))
    (if entry
        (values (caddr entry) t)
        (values #'plainly nil))))

;; A copy of a table that can be changed, and of the standard's table for
;; NIL.
(defun copy-pprint-dispatch (&optional (table *print-pprint-dispatch*))
  (make-table (copy-list (table-entries (if table (a-table table 'copy-pprint-dispatch) *standard*))) nil))

;; FUNCTION writes the objects of TYPE from now on, as the table has it,
;; and with NIL for the function nothing of the table's does. Of two
;; entries that an object is of the type of, the one with the higher
;; priority writes it, and the older of two with the same.
(defun set-pprint-dispatch (type function &optional (priority 0) (table *print-pprint-dispatch*))
  (unless (realp priority)
    (cl::%type-error priority 'real "SET-PPRINT-DISPATCH wants a number for a priority, and ~S is not one" priority))
  (let ((table (a-table table 'set-pprint-dispatch)))
    (when (table-standard table)
      (error "SET-PPRINT-DISPATCH cannot change the table that WITH-STANDARD-IO-SYNTAX binds: COPY-PPRINT-DISPATCH gives one that it can"))
    (typep nil type)                    ; a type that TYPEP does not know is refused here, and not at every object
    (let ((before nil)
          (after (remove type (table-entries table) :key #'car :test #'equal)))
      (when function
        (loop
          (unless (and after (>= (cadr (car after)) priority))
            (return))
          (setq before (cons (car after) before))
          (setq after (cdr after)))
        (setq after (cons (list type priority function) after)))
      (setf (table-entries table) (append (reverse before) after))))
  nil)

;;; Objects

;; An object as the printer writes it without the pretty printer.
(defun plain (object stream)
  (write-string (if (or *print-escape* *print-readably*)
                    (cl::%prin1-to-string object)
                    (cl::%princ-to-string object))
                stream))

;; A vector that is no string and no bit vector, as PPRINT-FILL writes a
;; list, between #( and ).
(defun write-vector (vector stream)
  (pprint-logical-block (stream nil :prefix "#(" :suffix ")")
    (dotimes (i (length vector))
      (unless (zerop i)
        (write-string " " stream)
        (pprint-newline :fill stream))
      (pprint-pop)
      (put-object (aref vector i) stream))))

;; An array of more than one dimension, as the printer writes it between
;; #nA and the elements in lists, one list inside another for each
;; dimension (kernel/lisp/print.c). SBCL breaks the rows of a dimension
;; together, and fills the innermost dimension as PPRINT-FILL does a list,
;; so a long row wraps and the rows line up under one another (issue #560).
(defun write-array-rows (array stream dimensions offset)
  (if (cdr dimensions)
      (let ((stride (apply #'* (cdr dimensions))))
        (pprint-logical-block (stream nil :prefix "(" :suffix ")")
          (dotimes (i (car dimensions))
            (unless (zerop i)
              (write-string " " stream)
              (pprint-newline :linear stream))
            (pprint-pop)
            (write-array-rows array stream (cdr dimensions) (+ offset (* i stride))))))
      (pprint-logical-block (stream nil :prefix "(" :suffix ")")
        (dotimes (i (car dimensions))
          (unless (zerop i)
            (write-string " " stream)
            (pprint-newline :fill stream))
          (pprint-pop)
          (put-object (row-major-aref array (+ offset i)) stream)))))

(defun write-array (array stream)
  (write-string "#" stream)
  (let ((*print-base* 10) (*print-radix* nil))
    (prin1 (array-rank array) stream))
  (write-char #\A stream)
  (write-array-rows array stream (array-dimensions array) 0))

;; A structure that no method of PRINT-OBJECT writes, as #S(NAME :SLOT
;; value ...): the name, then each slot's keyword and value with a place
;; between them where a line may end (issue #560). The name and the slots
;; come from what DEFSTRUCT kept of the type (lisp/boot.lisp), as the
;; printer in C reads them (print_structure, kernel/lisp/print.c). SBCL
;; breaks the slots together, one to a line.
(defun write-structure (object stream)
  (let ((name (cl::%type-of object)))
    (pprint-logical-block (stream nil :prefix "#S(" :suffix ")")
      (prin1 name stream)
      (let ((index 0))
        (dolist (slot (cdr (get name 'cl::%structure)))
          (write-string " " stream)
          (pprint-newline :linear stream)
          (prin1 (intern (symbol-name slot) (find-package "KEYWORD")) stream)
          (write-string " " stream)
          (put-object (cl::%structure-ref object name index) stream)
          (incf index))))))

;; A structure that the printer writes as #S, so that the pretty printer
;; writes it as a block too: one with named slots that no method writes.
;; The structures that the printer in C gives a text of their own are not
;; among them: a hash table, a restart, a stream, a readtable and a
;; pathname (print_structure, kernel/lisp/print.c).
(defun pprint-structure-p (object)
  (let ((name (cl::%type-of object)))
    (and (symbolp name)
         (get name 'cl::%structure)
         (not (member name '(hash-table restart cl::%stream readtable pathname))))))

;; The reader's shorthand for the list (operator form), when it has one,
;; as the printer has it (kernel/lisp/print.c): ' for QUOTE, #' for
;; FUNCTION, and what the reader made of a backquote and its commas.
(defun shorthand (list)
  (and (consp (cdr list))
       (null (cddr list))
       (let ((operator (car list)))
         (cond ((eq operator 'quote) "'")
               ((eq operator 'function) "#'")
               ((eq operator 'cl::quasiquote) "`")
               ((eq operator 'cl::unquote) ",")
               ((eq operator 'cl::unquote-splicing) ",@")))))

;; Whether a form is (UNQUOTE (APPLY #'VECTOR (QUASIQUOTE list))), which is
;; what the reader makes of a vector inside a backquote
;; (kernel/lisp/read.c), and the list as a second value: the form is
;; written as it was read, `#(a ,b), as the printer writes it
;; (kernel/lisp/print.c).
(defun vector-in-backquote (form)
  (and (eq (car form) 'cl::unquote)
       (consp (cdr form))
       (null (cddr form))
       (let ((call (cadr form)))
         (and (consp call)
              (eq (car call) 'apply)
              (consp (cdr call))
              (equal (cadr call) '(function vector))
              (consp (cddr call))
              (null (cdddr call))
              (let ((filled (caddr call)))
                (and (consp filled)
                     (eq (car filled) 'cl::quasiquote)
                     (consp (cdr filled))
                     (null (cddr filled))
                     (listp (cadr filled))
                     (values t (cadr filled))))))))

;; Whether a form is (UNQUOTE (%STRUCTURE-FROM-PLIST (QUOTE name) (QUASIQUOTE
;; plist))), what the reader makes of a #S with a comma in it inside a
;; backquote (kernel/lisp/read.c). The name and the plist come back as two
;; more values, so the form is written back as the #S it was read from
;; (kernel/lisp/print.c).
(defun structure-in-backquote (form)
  (and (eq (car form) 'cl::unquote) (consp (cdr form)) (null (cddr form))
       (let ((call (cadr form)))
         (and (consp call) (eq (car call) 'cl::%structure-from-plist)
              (consp (cdr call)) (consp (cddr call)) (null (cdddr call))
              (let ((quoted (cadr call)) (filled (caddr call)))
                (and (consp quoted) (eq (car quoted) 'quote) (consp (cdr quoted)) (null (cddr quoted))
                     (symbolp (cadr quoted))
                     (consp filled) (eq (car filled) 'cl::quasiquote) (consp (cdr filled)) (null (cddr filled))
                     (listp (cadr filled))
                     (values t (cadr quoted) (cadr filled))))))))

;; Whether a form is (UNQUOTE (MAKE-ARRAY (QUOTE dims) :INITIAL-CONTENTS
;; (QUASIQUOTE contents))), what the reader makes of a #nA with a comma in it
;; inside a backquote (kernel/lisp/read.c). The rank and the contents come
;; back as two more values.
(defun array-in-backquote (form)
  (and (eq (car form) 'cl::unquote) (consp (cdr form)) (null (cddr form))
       (let ((call (cadr form)))
         (and (consp call) (eq (car call) 'make-array)
              (consp (cdr call)) (consp (cddr call)) (consp (cdddr call)) (null (cddddr call))
              (let ((quoted (cadr call)) (key (caddr call)) (filled (cadddr call)))
                (and (consp quoted) (eq (car quoted) 'quote) (consp (cdr quoted)) (null (cddr quoted))
                     (listp (cadr quoted))
                     (eq key :initial-contents)
                     (consp filled) (eq (car filled) 'cl::quasiquote) (consp (cdr filled)) (null (cddr filled))
                     (values t (length (cadr quoted)) (cadr filled))))))))

;; Does a method of PRINT-OBJECT write OBJECT? The printer asks the same
;; of a structure and of a condition (written_by_lisp, kernel/lisp/print.c):
;; the name of its type has CL::%PRINTED on its property list, or the name
;; of a type above it has. An instance of a class is a structure of the
;; type STANDARD-OBJECT, which has it.
(defun printed-p (name)
  (let ((depth 0))
    (loop
      (unless (and name (symbolp name) (< depth 64))
        (return nil))
      (when (get name 'cl::%printed)
        (return t))
      (setq name (get name 'cl::%includes)
            depth (1+ depth)))))

(defun condition-printed-p (type depth)
  (or (printed-p type)
      (and (symbolp type) (< depth 16)
           (let ((known (get type 'cl::%condition)))
             (and (consp known) (listp (car known))
                  (some (lambda (parent) (condition-printed-p parent (1+ depth))) (car known)))))))

(defun by-method-p (object)
  (let ((name (cl::%type-of object)))
    (and name (symbolp name) (fboundp 'print-object)
         (cond ((get name 'cl::%condition) (condition-printed-p name 0))
               ((get name 'cl::%structure) (printed-p name))))))

;; An object as *PRINT-PRETTY* has it written: by the function that the
;; table names for it; a list as PPRINT-FILL writes one, or behind its
;; shorthand, 'X for (QUOTE X); a vector the same way; an object that a
;; method of PRINT-OBJECT writes by that method, on this stream, so that a
;; PPRINT-LOGICAL-BLOCK of the method is a block inside the one that the
;; object stands in, and breaks its lines under the object (issue #559);
;; and anything else as the printer writes it. An object that is written
;; part by part here gets its label of *PRINT-CIRCLE* here (MET), and the
;; printer gives the others theirs. STREAM is one that can be written to.
(defun write-parts (object stream)
  (let ((entry (entry-for object *print-pprint-dispatch*)))
    (cond (entry
           (unless (met object stream)
             (let ((*met* object))
               (funcall (caddr entry) stream object))))
          ((consp object)
           (unless (met object stream)
             (let ((mark (shorthand object)) (*met* object))
               (multiple-value-bind (vector items) (vector-in-backquote object)
                 (multiple-value-bind (struct name plist) (structure-in-backquote object)
                   (multiple-value-bind (array rank contents) (array-in-backquote object)
                     (cond (struct
                            (write-string "#S" stream)
                            (pprint-fill stream (cons name plist)))
                           (array
                            (write-string "#" stream)
                            (prin1 rank stream)
                            (write-string "A" stream)
                            (pprint-fill stream contents))
                           (vector
                            (write-string "#" stream)
                            (if items
                                (pprint-fill stream items)
                                (write-string "()" stream)))
                           (mark
                            (write-string mark stream)
                            (write-parts (cadr object) stream))
                           (t (pprint-fill stream object)))))))))
          ((and (vectorp object) (not (stringp object)) (not (bit-vector-p object))
                *print-array* (not *print-readably*))
           (unless (met object stream)
             (write-vector object stream)))
          ((and (arrayp object) (> (array-rank object) 1)
                *print-array* (not *print-readably*))
           (unless (met object stream)
             (write-array object stream)))
          ((by-method-p object)
           (unless (met object stream)
             (let ((*met* object))
               (print-object object stream))))
          ((pprint-structure-p object)
           (unless (met object stream)
             (write-structure object stream)))
          (t (plain object stream)))))

(defun pretty-write (object stream)
  (as-a-piece stream (lambda (stream) (write-parts object stream))))

;; An object as WRITE writes it.
(defun put-object (object stream)
  (if *print-pretty*
      (pretty-write object stream)
      (plain object stream)))

;; The object on a line of its own, prettily.
(defun pprint (object &optional stream)
  (let ((stream (cl::%output stream))
        (*print-pretty* t)
        (*print-escape* t))
    (write-string (string #\Newline) stream)
    (pretty-write object stream))
  (values))

(setq *print-pprint-dispatch* (make-table nil nil))

(clara:provide-pretty-printer :write #'pretty-write :column #'column :table *standard*)
