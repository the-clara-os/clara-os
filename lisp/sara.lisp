;;;; sara.lisp: Sara, a small language model that learns names
;;;;
;;;; An application (lisp/windows.lisp): a window in which a language model
;;;; of the kind that is called a GPT, as small as one can be and still be
;;;; one, learns names. It reads them a character at a time and learns to
;;;; guess the character that comes next, and from what it has learned it
;;;; makes up names that nobody gave it. The window says how many names it
;;;; has learned from, how wrong its guesses were for the last of them, and
;;;; what it makes up as it goes. Space has it wait, and go on; Enter has
;;;; it make up names now; Ctrl-Q closes the window, as its close box does.
;;;;
;;;; All of it is in this file: numbers that remember what they were made
;;;; of, so that each can be told which way to go for the guess to be less
;;;; wrong; the model, a few thousand such numbers and the sums that lead
;;;; from a character to a guess; the learning; and the window. The model
;;;; can be had without the window, at a prompt: READ-NAMES, MAKE-MODEL,
;;;; LEARN and MAKE-UP.
;;;;
;;;; It is Andrej Karpathy's microGPT, which Mark Watson wrote in Common
;;;; Lisp for his book "Loving Common Lisp, or the Savvy Programmer's
;;;; Secret Weapon" (the chapter "Building a MicroGPT in Common Lisp"): the
;;;; same model, the same way of learning, and the names that both learn
;;;; from (lisp/names.txt). The code is written anew for this system, and
;;;; what it does otherwise is said where it does.
;;;;
;;;; This file is not part of the world that the kernel loads. The launcher
;;;; loads it when Sara is first picked, and
;;;; CLARA.WINDOWS:UNLOAD-APPLICATION takes it out again. It loads under SBCL
;;;; as well, where lisp/host/ stands in for the machine.

(defpackage "CLARA.SARA"
  (:use "COMMON-LISP")
  (:export "SARA" "READ-NAMES" "MAKE-MODEL" "LEARN" "MAKE-UP"))
(in-package "CLARA.SARA")

;;; Numbers that remember
;;;
;;; A VALUE is a number together with the one or two values that it was
;;; made of, and how much it changes when each of those does. The sums of
;;; a guess are done on such values, so that what comes out at the end, how
;;; wrong the guess was, remembers all that led to it; and GRADE goes back
;;; from there and tells every value how much the end changes with it, its
;;; slope. That is all that a model needs to learn.
;;;
;;; The values that a sum makes are kept in *MADE*, the last one first,
;;; which is the order for going back: a value is made after the ones that
;;; it is made of. (The chapter looks for that order afterwards, with a
;;; table of the values that it has seen.) All of them are single floats,
;;; and nothing here raises a number to a power: there are quotients and
;;; square roots where the chapter has powers.

(defstruct (value (:constructor value (data slope from other by-from by-other))
                  (:print-function print-value))
  data            ; the number itself, a single float
  slope           ; how much the end changes with it, once GRADE has gone back
  from other      ; the one or two values that it was made of
  by-from         ; how much it changes with FROM,
  by-other)       ;   and with OTHER

;; A value is written as its number: what it was made of is a long way
;; back.
(defun print-value (value stream depth)
  (declare (ignore depth))
  (format stream "#<a value of ~S>" (value-data value)))

(defvar *made* nil)

;; A value that was made of others.
(defun made (data from other by-from by-other)
  (let ((value (value data 0.0 from other by-from by-other)))
    (setq *made* (cons value *made*))
    value))

;; One that was made of nothing: a number of the model's.
(defun learned (data)
  (value data 0.0 nil nil nil nil))

(defun v+ (a b)
  (made (+ (value-data a) (value-data b)) a b 1.0 1.0))

(defun v* (a b)
  (made (* (value-data a) (value-data b)) a b (value-data b) (value-data a)))

(defun v/ (a b)
  (let ((data (/ (value-data a) (value-data b))))
    (made data a b (/ 1.0 (value-data b)) (- (/ data (value-data b))))))

;; A value divided by a number that is no value.
(defun shared (a number)
  (made (/ (value-data a) number) a nil (/ 1.0 number) nil))

;; What is below nothing is nothing.
(defun vrelu (a)
  (if (> (value-data a) 0.0)
      (made (value-data a) a nil 1.0 nil)
      (made 0.0 a nil 0.0 nil)))

;; The values of a list, added up from its first.
(defun total (values)
  (let ((sum (car values)))
    (dolist (value (cdr values) sum)
      (setq sum (v+ sum value)))))

;; From the value that says how wrong a guess was, back through all that
;; was made on the way to it: every value hears how much the end changes
;; with it, which is what it changes its maker by, added up over all that
;; it went into.
(defun grade (loss)
  (setf (value-slope loss) 1.0)
  (dolist (value *made*)
    (let ((slope (value-slope value)) (from (value-from value)) (other (value-other value)))
      (unless (= slope 0.0)
        (when from
          (setf (value-slope from) (+ (value-slope from) (* (value-by-from value) slope))))
        (when other
          (setf (value-slope other) (+ (value-slope other) (* (value-by-other value) slope))))))))

;;; Chance
;;;
;;; What the model begins with, the order of the names and the names that
;;; it makes up are drawn. *CHANCE* is what draws: a function that takes a
;;; limit, as RANDOM does.

(defvar *chance* (lambda (limit) (random limit)))

(defun chance (limit)
  (funcall *chance* limit))

;; A number near nothing, as likely above as below, and seldom further off
;; than twice SPREAD: Box and Muller's way from two numbers below one.
(defun near-nothing (spread)
  (let ((one (max (chance 1.0) 1e-15)) (two (chance 1.0)))
    (* spread (sqrt (* -2.0 (log one))) (cos (* 6.2831855 two)))))

;; The elements of a vector in an order that chance gives them.
(defun shuffled (vector)
  (do ((i (1- (length vector)) (1- i)))
      ((< i 1) vector)
    (let ((j (chance (1+ i))))
      (rotatef (aref vector i) (aref vector j)))))

;;; The model
;;;
;;; What a model has learned is in its matrices: a row of numbers for each
;;; character (EMBEDDING) and for each place in a name (PLACING), six
;;; matrices for each layer, and one that leads to the guess (OUT). A
;;; matrix is a vector of rows, and a row a vector of values. The character
;;; with the number of a model's LETTERS' length is no letter: it stands
;;; before a name and after it.

(defstruct (model (:constructor %make-model) (:print-function print-model))
  names           ; what it learns from, in the order in which it reads them: a vector of strings
  given           ; how many names it was given, of which those are the ones that it will come to
  letters         ; the characters of all that it was given, in their order: a string
  layers          ; how many times a guess goes through attention and the sums after it
  width           ; how many numbers stand for a character on the way
  heads           ; into how many parts those are taken for looking back at the characters before
  places          ; how many characters of a name it looks at
  embedding placing out
  blocks          ; for each layer its matrices: the query, the key, the value, what joins the heads, and two more
  numbers         ; all that is learned, one vector of values
  mean square     ; for each of them, what its slope was of late and how large: what Adam's rule keeps
  (decay-mean 1.0) (decay-square 1.0)
  steps           ; how many names it is to learn from in all
  (step 0)        ; and from how many it has
  loss)           ; how wrong its guesses were for the last of them

;; A model is written as what it is, not as all its numbers and names.
(defun print-model (model stream depth)
  (declare (ignore depth))
  (format stream "#<a model of ~D numbers that has learned from ~D of ~D names>"
          (length (model-numbers model)) (model-step model) (model-steps model)))

(defvar *numbers* nil)

;; ROWS rows of COLUMNS numbers near nothing, which are the model's from
;; now on.
(defun matrix (rows columns)
  (let ((matrix (make-array rows)))
    (dotimes (r rows matrix)
      (let ((row (make-array columns)))
        (dotimes (c columns)
          (let ((value (learned (near-nothing 0.08))))
            (setq *numbers* (cons value *numbers*))
            (setf (svref row c) value)))
        (setf (svref matrix r) row)))))

;; The lines of a file without what is blank at their ends, and without
;; the lines that have nothing else: a list of strings. Told no file, it
;; reads the names that come with the system: the file names.txt among the
;; system's own, on the volume that the machine was started from, as the
;; list of whom the system trusts is read (lisp/tls.lisp).
(defun read-names (&optional file)
  (if file
      (with-open-file (in file)
        (let ((names nil))
          (loop
            (let ((line (read-line in nil nil)))
              (unless line
                (return (nreverse names)))
              (let ((name (string-trim '(#\Space #\Tab #\Return) line)))
                (when (> (length name) 0)
                  (setq names (cons name names))))))))
      (let ((volume (clara.system:boot-volume)))
        (unless volume
          (error "the machine was not started from a disk that is known here, so the names that come with the system cannot be read"))
        (let ((clara.fat:*volume* volume))
          (read-names (clara.system:system-file "names.txt"))))))

;; A model that has learned nothing yet, for NAMES, a list of strings: it
;; is to learn from STEPS of them, in an order that chance gives them. A
;; guess goes through LAYERS layers, each with HEADS heads, in WIDTH
;; numbers, and looks at PLACES characters of a name.
;;
;; The model keeps the names that it will come to, and no others: one that
;; is to learn from a thousand names of thirty thousand never reads the
;; rest, and every collection of the machine would go through them for as
;; long as the model is there.
(defun make-model (names &key (steps 1000) (layers 1) (width 16) (heads 4) (places 16))
  (unless (and names (listp names) (every #'stringp names))
    (error "a model learns from a list of names, strings, and ~S is not one" names))
  (dolist (number (list steps layers width heads places))
    (unless (and (integerp number) (> number 0))
      (error "a model is so many steps, layers, numbers, heads and places, each a number above nothing, and ~S is none"
             number)))
  (unless (= 0 (mod width heads))
    (error "the ~D numbers of a character are taken into ~D heads of the same size, and they do not go" width heads))
  (let ((seen (make-hash-table)) (letters nil))
    (dolist (name names)
      (dotimes (i (length name))
        (let ((letter (char name i)))
          (unless (gethash letter seen)
            (setf (gethash letter seen) t)
            (setq letters (cons letter letters))))))
    (let* ((letters (coerce (sort letters #'char<) 'string))
           (size (1+ (length letters)))
           (*numbers* nil)
           (embedding (matrix size width))
           (placing (matrix places width))
           (out (matrix size width))
           (blocks nil))
      (dotimes (layer layers)
        (setq blocks (cons (list (matrix width width) (matrix width width) (matrix width width) (matrix width width)
                                 (matrix (* 4 width) width) (matrix width (* 4 width)))
                           blocks)))
      (let* ((numbers (coerce (nreverse *numbers*) 'vector))
             (order (shuffled (coerce names 'vector)))
             (given (length order)))
        (%make-model :names (if (< steps given) (subseq order 0 steps) order) :given given :letters letters
                    :layers layers :width width :heads heads :places places
                    :embedding embedding :placing placing :out out :blocks (nreverse blocks)
                    :numbers numbers
                    :mean (make-array (length numbers) :initial-element 0.0)
                    :square (make-array (length numbers) :initial-element 0.0)
                    :steps steps)))))

;;; A guess

;; What a row of a matrix makes of the values of a list: each times the
;; row's number of its place, added up.
(defun weighed (row values)
  (let ((sum nil) (i 0))
    (dolist (value values sum)
      (let ((product (v* (svref row i) value)))
        (setq sum (if sum (v+ sum product) product)
              i (1+ i))))))

;; And what a matrix makes of them: a list, a value for each row.
(defun through (matrix values)
  (let ((out nil))
    (dotimes (r (length matrix) (nreverse out))
      (setq out (cons (weighed (svref matrix r) values) out)))))

;; The values of a list, all made larger or smaller by the same, so that
;; their squares are one on average.
(defun leveled (values)
  (let ((squares nil) (count 0))
    (dolist (value values)
      (let ((square (v* value value)))
        (setq squares (if squares (v+ squares square) square)
              count (1+ count))))
    (let* ((mean (+ (/ (value-data squares) count) 1e-5))
           (by (/ 1.0 (sqrt mean)))
           (scale (made by squares nil (/ (* -0.5 by) (* mean count)) nil)))
      (mapcar (lambda (value) (v* value scale)) values))))

;; The largest number among the values of a list.
(defun largest (values)
  (let ((most (value-data (car values))))
    (dolist (value (cdr values) most)
      (setq most (max most (value-data value))))))

;; What each value of a list counts for, when a value counts for e to its
;; power and the largest of them, MOST, for one, so that none is too large
;; a number: a list of values.
(defun counts (values most)
  (mapcar (lambda (value)
            (let ((count (exp (- (value-data value) most))))
              (made count value nil count nil)))
          values))

;; Each value's part of the whole by that: a list of values between nothing
;; and one that add up to one.
(defun parts (values)
  (let* ((counts (counts values (largest values)))
         (sum (total counts)))
    (mapcar (lambda (count) (v/ count sum)) counts)))

;; What a model keeps of the characters that it has looked at in a name:
;; for each layer, the keys and the values of each place so far.
(defun fresh-memory (model)
  (let ((memory nil))
    (dotimes (layer (model-layers model) memory)
      (setq memory (cons (cons (make-array 0 :fill-pointer 0 :adjustable t)
                               (make-array 0 :fill-pointer 0 :adjustable t))
                         memory)))))

;; One layer's attention: what the place has to do with each place so far,
;; a head at a time, and what it takes from each by that.
(defun attended (model values matrices kept)
  (let* ((width (model-width model)) (heads (model-heads model)) (size (floor width heads))
         (root (sqrt (float size 1.0)))
         (query (coerce (through (car matrices) values) 'vector))
         (keys (car kept)) (held (cdr kept))
         (joined nil))
    (vector-push-extend (coerce (through (cadr matrices) values) 'vector) keys)
    (vector-push-extend (coerce (through (caddr matrices) values) 'vector) held)
    (dotimes (head heads)
      (let ((from (* head size)) (likes nil) (seen (length keys)))
        (dotimes (at seen)
          (let ((key (aref keys at)) (sum nil))
            (dotimes (j size)
              (let ((product (v* (svref query (+ from j)) (svref key (+ from j)))))
                (setq sum (if sum (v+ sum product) product))))
            (setq likes (cons (shared sum root) likes))))
        (let ((shares (parts (nreverse likes))))
          (dotimes (j size)
            (let ((sum nil) (at 0))
              (dolist (share shares)
                (let ((product (v* share (svref (aref held at) (+ from j)))))
                  (setq sum (if sum (v+ sum product) product)
                        at (1+ at))))
              (setq joined (cons sum joined)))))))
    (through (cadddr matrices) (nreverse joined))))

;; What the model makes of the character with the number TOKEN at PLACE of
;; a name, having looked at the ones before it (MEMORY): for each character
;; a value, the larger the likelier that one comes next.
(defun guess (model token place memory)
  (let ((values (leveled (mapcar #'v+
                                 (coerce (svref (model-embedding model) token) 'list)
                                 (coerce (svref (model-placing model) place) 'list)))))
    (do ((blocks (model-blocks model) (cdr blocks))
         (memory memory (cdr memory)))
        ((null blocks))
      (let ((matrices (car blocks)))
        (setq values (mapcar #'v+ (attended model (leveled values) matrices (car memory)) values))
        (setq values (mapcar #'v+
                             (through (nth 5 matrices)
                                      (mapcar #'vrelu (through (nth 4 matrices) (leveled values))))
                             values))))
    (through (model-out model) values)))

;;; Learning

;; The numbers of a name's characters, with the one that is no letter
;; before them and after them.
(defun tokens (model name)
  (let ((letters (model-letters model)) (tokens nil))
    (dotimes (i (length name))
      (setq tokens (cons (position (char name i) letters) tokens)))
    (cons (length letters) (nreverse (cons (length letters) tokens)))))

;; What is called between two characters of a name that a model learns
;; from or makes up, or NIL. When it answers true the model leaves the name
;; at that: the window asks through this what has happened to it, and
;; whether it is to close.
(defvar *between* nil)

;; How wrong a guess was about the character that came, the one with the
;; number TOKEN: the logarithm of that character's part of the whole, taken
;; from nothing. A guess that was sure of another character gives this one
;; a part too small for a float, which is nothing, and nothing has no
;; logarithm; so this is worked out as the logarithm of all that the values
;; count for together, less what this value is above the largest, which is
;; the same number and is one whatever the guess was. (The chapter takes
;; the logarithm of the part.)
(defun surprise (values token)
  (let* ((most (largest values))
         (sum (total (counts values most)))
         (whole (made (log (value-data sum)) sum nil (/ 1.0 (value-data sum)) nil))
         (came (nth token values)))
    (made (- (+ (value-data whole) most) (value-data came)) whole came 1.0 -1.0)))

;; How wrong the model is about a name: it guesses each character from the
;; ones before it, and what comes back is a value, nothing for guesses that
;; were sure and right, and the larger the less it gave the characters that
;; came; or NIL when *BETWEEN* said to leave it.
(defun wrong (model name)
  (let* ((tokens (tokens model name))
         (count (min (model-places model) (1- (length tokens))))
         (memory (fresh-memory model))
         (losses nil))
    (do ((place 0 (1+ place))
         (rest tokens (cdr rest)))
        ((= place count) (shared (total (nreverse losses)) (float count 1.0)))
      (when (and *between* (> place 0) (funcall *between*))
        (return nil))
      (setq losses (cons (surprise (guess model (car rest) place memory) (cadr rest)) losses)))))

;; Every number of the model goes a little the way that makes the loss
;; less, by Adam's rule: by what its slope was of late over how large it
;; was, and less far the more names the model has learned from.
(defun adjust (model)
  (let* ((step (model-step model))
         (rate (* 0.01 (- 1.0 (/ (float step 1.0) (float (model-steps model) 1.0)))))
         (decay-mean (* 0.85 (model-decay-mean model)))
         (decay-square (* 0.99 (model-decay-square model)))
         (numbers (model-numbers model)) (mean (model-mean model)) (square (model-square model)))
    (dotimes (i (length numbers))
      (let* ((value (svref numbers i))
             (slope (value-slope value))
             (m (+ (* 0.85 (svref mean i)) (* 0.15 slope)))
             (s (+ (* 0.99 (svref square i)) (* 0.01 (* slope slope)))))
        (setf (svref mean i) m
              (svref square i) s
              (value-data value) (- (value-data value)
                                    (/ (* rate (/ m (- 1.0 decay-mean)))
                                       (+ (sqrt (/ s (- 1.0 decay-square))) 1e-8)))
              (value-slope value) 0.0)))
    (setf (model-decay-mean model) decay-mean
          (model-decay-square model) decay-square
          (model-step model) (1+ step))))

;; The model learns from one name: it hears how wrong it was about it, and
;; its numbers go the way that makes that less. The loss comes back, a
;; number, or NIL when *BETWEEN* said to leave the name.
(defun learn-from (model name)
  (let* ((*made* nil)
         (loss (wrong model name)))
    (when loss
      (grade loss)
      (adjust model)
      (setf (model-loss model) (value-data loss)))))

;; The model learns from the next COUNT of its names, or from as many as it
;; still has steps for. What comes back is the loss of the last one, or NIL
;; when it had learned from all that it was to learn from.
(defun learn (model &optional (count 1))
  (unless (model-p model)
    (error "~S is not a model" model))
  (unless (and (integerp count) (>= count 0))
    (error "a model learns from so many names, and ~S is no such number" count))
  (let ((loss nil) (names (model-names model)))
    (dotimes (i count loss)
      (when (>= (model-step model) (model-steps model))
        (return loss))
      (setq loss (learn-from model (aref names (mod (model-step model) (length names)))))
      (unless loss
        (return nil)))))

;;; Making up

;; A name that the model makes up: it begins with what stands before a
;; name, guesses, lets chance pick the next character by how likely the
;; guess has each, and goes on from that one until what is picked is the
;; end of a name. A TEMPERATURE below one makes the likely ones likelier.
;; NIL comes back when *BETWEEN* said to leave it.
(defun make-up (model &key (temperature 0.5))
  (unless (model-p model)
    (error "~S is not a model" model))
  (unless (and (numberp temperature) (> temperature 0))
    (error "the temperature is a number above nothing, and ~S is not" temperature))
  (let* ((letters (model-letters model)) (end (length letters)) (token end)
         (memory (fresh-memory model)) (name nil) (*made* nil))
    (dotimes (place (model-places model))
      (when (and *between* (> place 0) (funcall *between*))
        (return-from make-up nil))
      (let* ((likes (mapcar (lambda (value) (/ (value-data value) temperature)) (guess model token place memory)))
             (most (reduce #'max likes))
             (counts (mapcar (lambda (like) (exp (- like most))) likes))
             (drawn (chance (reduce #'+ counts)))
             (up-to 0.0) (picked 0))
        (setq *made* nil)
        (dolist (count counts)
          (setq up-to (+ up-to count))
          (when (or (< drawn up-to) (= picked end))
            (return))
          (setq picked (1+ picked)))
        (when (= picked end)
          (return))
        (setq name (cons (char letters picked) name)
              token picked)))
    (coerce (nreverse name) 'string)))

;;; The window
;;;
;;; A lesson is a model and the window that it learns in. The window has a
;;; row for each thing that it says, its name and then what it is, under
;;; headings in the colour of the frame of the window that has the focus,
;;; and below them a row for each time that the model made names up. The
;;; last row is the status: what the model does, and what the keys do.

(defstruct lesson
  window
  surface         ; what its window is drawn on
  font            ; what it is written in: one of CLARA.TYPE:FONT's, or NIL for the console's letters
  wide            ; the size of a cell of that, in pixels
  high
  columns         ; the size of the window, in cells:
  rows            ;   it has one row more, below these, for the status
  ink             ; the pixel of a glyph,
  paper           ; and the pixel around it; the status has the two the other way round
  accent          ; the pixel of a heading's glyphs
  model           ; who learns
  of-late         ; how wrong it was about the names before, the last of them counting most: a number, or NIL
  every           ; after so many names it makes some up
  made-up         ; what it has made up, the last first: (after how many names . the names, in a string)
  paused          ; Space said to wait
  asked           ; Enter asked for names
  shown           ; what each row of the window shows, as it was drawn: (text . heading), or NIL for a row to draw again
  done)           ; the window is to close

;; Where what a row says begins, in cells, after what it is called.
(defconstant +value+ 22)

;; How many rows the window has above what the model makes up.
(defconstant +above+ 12)

;; How many milliseconds a window whose model has nothing to do waits for
;; something to happen to it.
(defvar *look* 1000)

;; STRING, cut or made longer with spaces: WIDTH characters exactly.
(defun fit (string width)
  (if (>= (length string) width)
      (subseq string 0 width)
      (concatenate 'string string (make-string (- width (length string)) :initial-element #\Space))))

;; A row: what it is called, and what that is.
(defun row (name value)
  (cons (concatenate 'string (fit (concatenate 'string "   " name) +value+) value) nil))

(defun heading (words)
  (cons (concatenate 'string " " words) t))

;; What the window says, from its first row down: for each row its text,
;; and whether it is a heading. The times that the model made names up are
;; the last rows, the oldest first.
(defun page (lesson)
  (let* ((model (lesson-model lesson)) (step (model-step model)) (names (model-names model)))
    (append (list (heading "The names")
                  (row "How many" (format nil "~D" (model-given model)))
                  (row "Their characters" (model-letters model))
                  (heading "The model")
                  (row "Its numbers" (format nil "~D" (length (model-numbers model))))
                  (row "Its shape" (format nil "layers ~D, heads ~D, width ~D, places ~D"
                                           (model-layers model) (model-heads model)
                                           (model-width model) (model-places model)))
                  (heading "Learning")
                  (row "Names so far" (format nil "~D of ~D" step (model-steps model)))
                  (row "The last one" (if (> step 0) (aref names (mod (1- step) (length names))) ""))
                  (row "Its loss" (if (model-loss model) (format nil "~,4F" (model-loss model)) ""))
                  (row "Loss of late" (if (lesson-of-late lesson) (format nil "~,4F" (lesson-of-late lesson)) ""))
                  (heading "What it makes up"))
            (mapcar (lambda (made) (row (format nil "after ~D" (car made)) (cdr made)))
                    (reverse (lesson-made-up lesson))))))

;; What the status row says.
(defun status (lesson)
  (let ((model (lesson-model lesson)))
    (cond ((>= (model-step model) (model-steps model))
           "It has learned from them all. Enter: names, Ctrl-Q: close")
          ((lesson-paused lesson) "It waits. Space: go on, Enter: names, Ctrl-Q: close")
          (t "It learns. Space: wait, Enter: names, Ctrl-Q: close"))))

;; The window shows what there is to say now: each row that is not what
;; was drawn there is drawn, and then shown.
(defun render (lesson)
  (let ((rows (lesson-rows lesson)) (columns (lesson-columns lesson)) (surface (lesson-surface lesson))
        (shown (lesson-shown lesson)) (ink (lesson-ink lesson)) (paper (lesson-paper lesson))
        (font (lesson-font lesson)) (high (lesson-high lesson))
        (page (page lesson)))
    (dotimes (r rows)
      (let ((row (cons (fit (if page (car (car page)) "") columns) (and page (cdr (car page))))))
        (unless (equal (svref shown r) row)
          (clara.draw:draw-cells surface 0 (* r high) (car row) (if (cdr row) (lesson-accent lesson) ink) paper font)
          (setf (svref shown r) row))
        (setq page (cdr page))))
    (let ((text (fit (concatenate 'string " " (status lesson)) columns)))
      (unless (equal (svref shown rows) text)
        (clara.draw:draw-cells surface 0 (* rows high) text paper ink font)
        (setf (svref shown rows) text)))
    (clara.windows:show (lesson-window lesson))))

;;; What happens to the window
;;;
;;; A key says what the lesson is to do, and the lesson does it when it
;;; comes round to it: between two names, or at once when the model has
;;; nothing to do.

;; The character with this code was typed in the window.
(defun key (lesson code)
  (cond ((= code 32)                    ; Space
         (setf (lesson-paused lesson) (not (lesson-paused lesson))))
        ((or (= code 10) (= code 13))   ; Enter
         (setf (lesson-asked lesson) t))
        ((= code 17)                    ; Ctrl-Q
         (setf (lesson-done lesson) t))))

(defun happened (lesson event)
  (case (car event)
    (:key (key lesson (cadr event)))
    (:close (setf (lesson-done lesson) t))))

;; All that has happened to the window by now is done to the lesson, and
;; with WAIT above nothing whatever happens first within so many
;; milliseconds as well. True when the window is to close.
(defun attend (lesson wait)
  (let ((event (clara.windows:next-event (lesson-window lesson) wait)))
    (loop
      (unless event
        (return (lesson-done lesson)))
      (happened lesson event)
      (setq event (clara.windows:next-event (lesson-window lesson) 0)))))

;; The model makes up names, five of them, and the window has a row more
;; for those that the row has room for. Between two characters the window
;; is asked what has happened to it, and one that is to close leaves the
;; names at that.
(defun make-some-up (lesson)
  (let ((model (lesson-model lesson)) (room (- (lesson-columns lesson) +value+ 1)) (text "")
        (*between* (lambda () (attend lesson 0))))
    (dotimes (i 5)
      (let ((name (make-up model)))
        (unless name
          (return))
        (when (> (length name) 0)
          (let ((longer (if (= 0 (length text)) name (concatenate 'string text ", " name))))
            (when (<= (length longer) room)
              (setq text longer))))))
    (let ((made-up (cons (cons (model-step model) text) (lesson-made-up lesson)))
          (kept (- (lesson-rows lesson) +above+)))
      (setf (lesson-made-up lesson)
            (if (> (length made-up) kept) (subseq made-up 0 kept) made-up)))))

;; The model learns from its next name, and makes some up after every so
;; many, and after the last. The window is asked between two characters,
;; as above. How wrong the model was of late is what it was before with
;; this name's loss for a twentieth of it: one name is easy and the next
;; is not, and this is the number that says whether the model learns.
(defun learn-one (lesson)
  (let* ((model (lesson-model lesson))
         (*between* (lambda () (attend lesson 0)))
         (loss (learn model 1)))
    (when loss
      (setf (lesson-of-late lesson)
            (if (lesson-of-late lesson)
                (+ (* 0.95 (lesson-of-late lesson)) (* 0.05 loss))
                loss))
      (when (or (= 0 (mod (model-step model) (lesson-every lesson)))
                (= (model-step model) (model-steps model)))
        (make-some-up lesson)))))

;;; The application

;; The letters that the window is written in when it is told none: the ones
;; that the windows of text are written in (CLARA.WINDOWS:*TEXT-FONT*),
;; unless a window of COLUMNS cells would then be wider than the screen has
;; room for, where they are the console's.
(defun letters-for (columns)
  (let ((font (clara.windows:text-font)) (screen (clara.draw:screen)))
    (if (and font screen
             (> (* columns (clara.draw:cell-width font)) (- (clara.draw:surface-width screen) 48)))
        nil
        font)))

;; A model in a window of its own, which has learned nothing yet. NAMES is
;; what it learns from: a list of strings, or the name of a file that has
;; a name to the line, and the system's names when the window is told
;; none. STEPS, LAYERS, WIDTH, HEADS and PLACES are MAKE-MODEL's, and after
;; EVERY so many names the model makes some up.
;; COLUMNS is how wide the window is, in cells, and ROWS how many rows it
;; has above the status; X and Y are where the window goes; and FONT is
;; what it is written in, one of CLARA.TYPE:FONT's or NIL for the console's
;; letters, and what LETTERS-FOR says when the window is told nothing. The
;; window is the thread's that calls.
(defun open-lesson (&key names (steps 1000) (layers 1) (width 16) (heads 4) (places 16) (every 100)
                         (columns 62) (rows 22) x y (font :fitting))
  (unless (and (integerp columns) (>= columns 40))
    (error "the window of a lesson is 40 cells wide or more, and ~S is not" columns))
  (unless (and (integerp rows) (> rows +above+))
    (error "the window of a lesson has ~D rows or more, for what the model makes up, and ~S is not" (1+ +above+) rows))
  (unless (and (integerp every) (> every 0))
    (error "a model makes names up after every so many, a number above nothing, and ~S is none" every))
  (let* ((model (make-model (cond ((null names) (read-names))
                                  ((stringp names) (read-names names))
                                  (t names))
                            :steps steps :layers layers :width width :heads heads :places places))
         (font (if (eq font :fitting) (letters-for columns) font))
         (wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (window (clara.windows:open-window "Sara" (* columns wide) (* (1+ rows) high) :x x :y y :events t)))
    (make-lesson :window window :surface (clara.windows:window-surface window)
                 :font font :wide wide :high high :columns columns :rows rows
                 :ink (clara.draw:color 232 227 244) :paper (clara.draw:color 30 27 46)
                 :accent (clara.draw:color 255 184 108)
                 :model model :every every
                 :shown (make-array (1+ rows) :initial-element nil))))

;; The model learns, a name after the other, and the window shows how it
;; is doing after each, until the window is to close. What has happened to
;; the window is looked at between two names, and between two characters
;; of one. A model that waits, or has learned from all its names, waits
;; for a key.
(defun run (lesson)
  (let ((model (lesson-model lesson)))
    (loop
      (render lesson)
      (when (attend lesson 0)
        (return))
      (cond ((lesson-asked lesson)
             (setf (lesson-asked lesson) nil)
             (make-some-up lesson))
            ((and (not (lesson-paused lesson)) (< (model-step model) (model-steps model)))
             (learn-one lesson))
            (t (attend lesson *look*))))))

;; The application: a model learns in its window until the window closes.
;; Whoever calls is the window's program for as long: the launcher starts a
;; thread for that. What chance gives the lesson comes from a state of the
;; lesson's own, begun as (MAKE-RANDOM-STATE T) begins one, as the
;; chapter's is. The world's own state is as it was saved: a machine that
;; came back to the same world twice would give the same lesson twice
;; otherwise, the same numbers to begin with and the same names made up.
(defun sara (&rest options)
  (let* ((*random-state* (make-random-state t))
         (lesson (apply #'open-lesson options)))
    (unwind-protect (run lesson)
      (clara.windows:close-window (lesson-window lesson)))
    nil))

(clara.windows:define-application "Sara" #'sara)
