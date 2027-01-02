;;;; format.lisp: the directives of FORMAT
;;;;
;;;; A control string is text with directives in it: a tilde, the
;;;; parameters and the two modifiers that a directive may have, a colon
;;;; and an at-sign, and the character that names it. The substrate does
;;;; five of them, ~A, ~S, ~D, ~% and ~~ with nothing between the tilde and
;;;; the character (kernel/lisp/builtin.c), which is what most control
;;;; strings are made of. A control string with anything else in it comes
;;;; here whole (FORMAT in lisp/boot.lisp, CLARA:PROVIDE-FORMAT): the five
;;;; again, with their parameters and modifiers, columns, numbers in any
;;;; radix, in words and in Roman numerals, numbers with a fraction, ~F ~E
;;;; ~G and ~$, and the directives that say what the others are given, ~*
;;;; ~? ~[ ~{ ~^ ~( and ~<. Where a ~? or a ~{~} takes a control string as
;;;; an argument, a function may stand in its place, as FORMATTER makes one
;;;; (lisp/boot.lisp, which also takes one as FORMAT's own control string).
;;;;
;;;; The pretty printer's directives are here as well: ~W, ~_, ~I, ~:T, ~/
;;;; and a ~< that ends in ~:>. Each calls the function of the pretty
;;;; printer's that it stands for, PPRINT-NEWLINE for ~_ and so on
;;;; (lisp/pprint.lisp), and what it does is said there.
;;;;
;;;; A control string is taken apart first, into strings and directives,
;;;; with what stands between a ~[, ~{, ~( or ~< and its end inside that
;;;; directive, and then gone through. The text is made in a string stream
;;;; and handed back whole, so that what one call of FORMAT writes reaches
;;;; its stream in one piece, as it always did. A call that writes to a
;;;; stream of the pretty printer's is the one that does not: it writes to
;;;; that stream piece by piece, since a ~_ says where a line may end and
;;;; the stream has to hear that between two characters.
;;;;
;;;; This file loads under SBCL as well, where the tests hold what it makes
;;;; of a control string against what SBCL's own FORMAT makes of it.

(defpackage "CLARA.FORMAT"
  (:use "COMMON-LISP"))
(in-package "CLARA.FORMAT")

;;; One call of FORMAT

(defstruct job
  control      ; the control string that is being gone through, for what an error says
  out          ; where the text goes, a string stream
  (column 0)   ; how many characters the job wrote to the line that is being written
  to           ; a function that gives the column of the stream that the text goes to in the end, or NIL: it
               ; is there while the job is in the line that it began in
  fresh        ; nothing has been written since the last new line
  all          ; the arguments that ~* counts in
  rest         ; the ones that are still to come
  outside      ; within ~:{ the lists that are still to come, which ~:^ asks about
  within       ; within ~:{, the one place where a ~:^ may stand
  pretty       ; the stream is the pretty printer's: what is written goes there at once, and no columns are counted
  popper)      ; within ~< to ~:>, what is called before an argument is taken (PPRINT-POP)

;; TEXT is written, and the job knows where its line stands afterwards.
(defun emit (job text)
  (let ((length (length text)))
    (when (plusp length)
      (write-string text (job-out job))
      (let ((i length))
        (loop
          (when (or (zerop i) (char= (char text (1- i)) #\Newline))
            (return))
          (decf i))
        (setf (job-column job) (if (zerop i) (+ (job-column job) length) (- length i)))
        (unless (zerop i)
          (setf (job-to job) nil))
        (setf (job-fresh job) (= i length))))))

;; How many characters the line has that the job writes to. The line that
;; the call began in has the characters that the stream had there before
;; (%STREAM-COLUMN of lisp/boot.lisp, issue #682). The stream is asked only
;; here: a ~T, a field that looks for the end of the line and a piece that
;; the pretty printer writes ask, and no other directive pays for the
;; answer.
(defun column (job)
  (let ((to (job-to job)))
    (if to
        (+ (job-column job) (or (funcall to) 0))
        (job-column job))))

;; The character C, TIMES times.
(defun emit-many (job times c)
  (when (plusp times)
    (unless (characterp c)
      (error "FORMAT wants a character to pad with in ~S, and ~S is not one" (job-control job) c))
    (emit job (make-string times :initial-element c))))

;; The next argument. In a block of the pretty printer's it is the next
;; element of the block's list, and PPRINT-POP is asked first: it ends the
;; block when *PRINT-LENGTH* elements are written, and when what is left of
;; the list is no list.
(defun next (job)
  (let ((rest (job-rest job)))
    (when (null rest)
      (error "FORMAT has no argument left for a directive of ~S" (job-control job)))
    (when (job-popper job)
      (funcall (job-popper job)))
    (setf (job-rest job) (cdr rest))
    (car rest)))

;; Somebody else writes for the job: FUNCTION is called with a stream. That
;; is the job's own when it is the pretty printer's. Otherwise it is a
;; stream of its own that begins as far into a line as the job is, so that
;; a pretty printer which begins there knows how much of the line is left;
;; what was written to it is the job's text then.
(defun handed (job function)
  (if (job-pretty job)
      (funcall function (job-out job))
      (let ((out (make-string-output-stream))
            (lead (column job)))
        (write-string (make-string lead :initial-element #\Space) out)
        (funcall function out)
        (emit job (subseq (get-output-stream-string out) lead)))))

;;; The pieces of a control string

(defstruct directive
  letter       ; the character that names it, a capital for a letter
  parameters   ; what stands before it: an integer or a character as it is written, :NEXT for a V,
               ; :LEFT for a #, and NIL for one that was left out
  colon        ; the two modifiers
  at
  name         ; of ~/: what stands between the two strokes
  clauses      ; of ~[ ~{ ~( and ~<: what stands between it and its end, the pieces of each part
  dividers     ; the ~; between those parts
  end)         ; and the directive that ends it

(defun digit-p (c)
  (< 47 (char-code c) 58))

;; The directive whose tilde is at START, and where the control string goes
;; on after it. Parameters have commas between them, and one that is left
;; out is NIL: ~,5D has two. A ~/ goes on as far as the next stroke, and
;; what stands between the two is its name.
(defun read-directive (job start)
  (let* ((control (job-control job)) (end (length control)) (i (1+ start))
         (parameters nil) (comma nil) (colon nil) (at nil))
    (flet ((peek ()
             (when (>= i end)
               (error "FORMAT finds the end of ~S in the middle of a directive" control))
             (char control i)))
      (loop
        (let ((c (peek)) (parameter nil))
          (cond ((or (digit-p c) (char= c #\+) (char= c #\-))
                 (let ((value 0) (digits 0))
                   (unless (digit-p c)
                     (incf i))
                   (loop
                     (unless (and (< i end) (digit-p (char control i)))
                       (return))
                     (setq value (+ (* value 10) (- (char-code (char control i)) 48)))
                     (incf digits)
                     (incf i))
                   (when (plusp digits)           ; a sign alone is a parameter that was left out
                     (setq parameter (if (char= c #\-) (- value) value)))))
                ((or (char= c #\v) (char= c #\V))
                 (incf i)
                 (setq parameter :next))
                ((char= c #\#)
                 (incf i)
                 (setq parameter :left))
                ((char= c #\')
                 (incf i)
                 (setq parameter (peek))
                 (incf i)))
          (cond ((char= (peek) #\,)
                 (push parameter parameters)
                 (setq comma t)
                 (incf i))
                (t
                 (when (or parameter comma)
                   (push parameter parameters))
                 (return)))))
      (loop
        (let ((c (peek)))
          (cond ((char= c #\:)
                 (when colon
                   (error "FORMAT finds two colons at one directive of ~S" control))
                 (setq colon t))
                ((char= c #\@)
                 (when at
                   (error "FORMAT finds two at-signs at one directive of ~S" control))
                 (setq at t))
                (t (return)))
          (incf i)))
      (let ((letter (char-upcase (peek))) (name nil))
        (when (char= letter #\/)
          (let ((stroke (position #\/ control :start (1+ i))))
            (unless stroke
              (error "FORMAT finds a ~~/ in ~S and no second stroke to end the name of its function" control))
            (setq name (subseq control (1+ i) stroke))
            (setq i stroke)))
        (values (make-directive :letter letter :parameters (nreverse parameters) :colon colon :at at :name name)
                (1+ i))))))

;; The pieces from START on, strings and directives, as far as the end of
;; the control string or the first directive that ENDS names, a string of
;; letters, when it is one: the pieces, where the control string goes on,
;; and the directive that ended them. A tilde before the end of a line
;; takes the line's end and the blanks after it out of the text, the blanks
;; only with an at-sign, and the end only with a colon; what it leaves is a
;; piece, if an empty one, so that a ~{ with nothing else in it has a body.
(defun read-pieces (job start ends)
  (let* ((control (job-control job)) (end (length control)) (pieces nil) (i start) (ended nil))
    (loop
      (let ((tilde (or (position #\~ control :start i) end)))
        (when (< i tilde)
          (push (subseq control i tilde) pieces))
        (setq i tilde)
        (when (= tilde end)
          (return))
        (multiple-value-bind (directive next) (read-directive job tilde)
          (let ((letter (directive-letter directive)))
            (setq i next)
            (cond ((and ends (find letter ends))
                   (setq ended directive)
                   (return))
                  ((char= letter #\Newline)
                   (when (or (directive-parameters directive) (and (directive-colon directive) (directive-at directive)))
                     (error "FORMAT finds a tilde before the end of a line in ~S with more than a colon or an at-sign"
                            control))
                   (push (if (directive-at directive) (string #\Newline) "") pieces)
                   (unless (directive-colon directive)
                     (loop
                       (unless (and (< i end) (member (char-code (char control i)) '(32 9 10)))
                         (return))
                       (incf i))))
                  ((find letter "([{<")
                   (setq i (read-clauses job directive next))
                   (push directive pieces))
                  ((find letter ")]}>")
                   (error "FORMAT finds a ~~~A in ~S with nothing before it for it to end" letter control))
                  ((char= letter #\;)
                   (error "FORMAT finds a ~~; in ~S that is not between a ~~[ or a ~~< and its end" control))
                  (t (push directive pieces)))))))
    (values (nreverse pieces) i ended)))

;; The first of the pieces of CLAUSES, or of the pieces inside those, that
;; is the pretty printer's: a ~W, a ~_, a ~I, a ~:T, or a ~< that ends in
;; ~:>.
(defun pretty-piece (clauses)
  (let ((found nil))
    (dolist (pieces clauses)
      (dolist (piece pieces)
        (unless (or found (stringp piece))
          (let ((letter (directive-letter piece)))
            (setq found (cond ((or (find letter "W_I")
                                   (and (char= letter #\T) (directive-colon piece))
                                   (and (char= letter #\<) (directive-colon (directive-end piece))))
                               piece)
                              (t (pretty-piece (directive-clauses piece)))))))))
    found))

;; How a piece of the pretty printer's is written, for an error to name it.
(defun named (piece)
  (let ((letter (directive-letter piece)))
    (cond ((char= letter #\T) "~:T")
          ((char= letter #\<) "~< to ~:>")
          (t (concatenate 'string "~" (string letter))))))

;; PIECES with a ~:_ after every run of blanks in their text, which is
;; what a ~:@> at the end of a block asks for: the text of the block and
;; of what a ~[, a ~{ or a block in it holds, however deep. A prefix, a
;; suffix, the parts of a field and what a ~( changes stay as they are.
(defun filled (pieces)
  (let ((new nil))
    (dolist (piece pieces)
      (cond ((stringp piece)
             (let ((start 0) (end (length piece)))
               (loop
                 (let ((blank (position #\Space piece :start start)))
                   (when (null blank)
                     (when (< start end)
                       (push (subseq piece start) new))
                     (return))
                   (let ((after (do ((i blank (1+ i)))
                                    ((or (= i end) (char/= (char piece i) #\Space)) i))))
                     (push (subseq piece start after) new)
                     (push (make-directive :letter #\_ :colon t) new)
                     (setq start after))))))
            ((find (directive-letter piece) "[{")
             (let ((copy (copy-directive piece)))
               (setf (directive-clauses copy) (mapcar #'filled (directive-clauses piece)))
               (push copy new)))
            ((and (char= (directive-letter piece) #\<) (directive-colon (directive-end piece)))
             (let ((copy (copy-directive piece)) (clauses (directive-clauses piece)))
               (setf (directive-clauses copy)
                     (if (cdr clauses)
                         (list* (car clauses) (filled (cadr clauses)) (cddr clauses))
                         (list (filled (car clauses)))))
               (push copy new)))
            (t (push piece new))))
    (nreverse new)))

;; Whether PIECES, or the pieces inside them, have a ~< to ~> whose first
;; ~; has a colon: a field that keeps a part back for the line's end.
(defun spare-piece (pieces)
  (dolist (piece pieces)
    (unless (stringp piece)
      (when (or (and (char= (directive-letter piece) #\<)
                     (not (directive-colon (directive-end piece)))
                     (directive-dividers piece)
                     (directive-colon (car (directive-dividers piece))))
                (dolist (clause (directive-clauses piece))
                  (when (spare-piece clause)
                    (return t))))
        (return t)))))

;; The pieces of the whole control string of JOB. Common Lisp refuses one
;; that has both a ~< to ~> with a ~:; in it and something of the pretty
;; printer's, wherever the two stand.
(defun whole (job)
  (let ((pieces (read-pieces job 0 nil)))
    (when (spare-piece pieces)
      (let ((piece (pretty-piece (list pieces))))
        (when piece
          (error "FORMAT finds a ~A and a ~~< with a ~~:; in ~S, and the two cannot be in one control string"
                 (named piece) (job-control job)))))
    pieces))

;; The letters that OBEY knows, each the capital that READ-DIRECTIVE makes
;; of the one in the control string. PIECES-OF holds a control string to
;; this set, so that FORMATTER (lisp/boot.lisp, issue #467) finds a
;; directive that is not one when it makes its function, not at a call. The
;; set is OBEY's to keep: a new directive there is a new letter here.
(defparameter known-letters "ASD%~&{^[T(*PCXBORFEG$?<W_I/|")

;; Every directive in PIECES, and in the clauses of one that has them, names
;; a letter that OBEY knows, or FORMAT refuses the control string in the
;; same words OBEY would. The ends of the clauses, a ~>, ~], ~} or ~;, are
;; not gone through: READ-CLAUSES put each where it belongs, not here.
(defun check-letters (job pieces)
  (dolist (piece pieces)
    (unless (stringp piece)
      (let ((letter (directive-letter piece)))
        (unless (find letter known-letters)
          (error "FORMAT does not know the directive ~S in ~S" letter (job-control job)))
        (dolist (clause (directive-clauses piece))
          (check-letters job clause))))))

;; The pieces of CONTROL, read once and held to the letters OBEY knows.
;; FORMATTER (lisp/boot.lisp, issue #467) calls this when it makes its
;; function, so that a control string is taken apart one time and a mistake
;; in it is an error then. The function runs the pieces with
;; FORMATTED-PIECES and reads the string no more.
(defun pieces-of (control)
  (let* ((job (make-job :control control))
         (pieces (whole job)))
    (check-letters job pieces)
    pieces))

;; What stands between the directive OPENER, which the control string has
;; just had, and its end is read into it: the parts that ~; divides, the
;; dividers, and the end. Where the control string goes on. What is the
;; pretty printer's cannot stand in a field, a ~W among it, and Common
;; Lisp says so.
(defun read-clauses (job opener start)
  (let* ((letter (directive-letter opener))
         (closer (char ")]}>" (position letter "([{<")))
         (ends (if (or (char= letter #\[) (char= letter #\<))
                   (concatenate 'string (string closer) ";")
                   (string closer)))
         (clauses nil) (dividers nil) (i start))
    (loop
      (multiple-value-bind (pieces next end) (read-pieces job i ends)
        (unless end
          (error "FORMAT finds no ~~~A in ~S to end its ~~~A" closer (job-control job) letter))
        (push pieces clauses)
        (setq i next)
        (cond ((char= (directive-letter end) #\;)
               (push end dividers))
              (t
               (setf (directive-clauses opener) (nreverse clauses))
               (setf (directive-dividers opener) (nreverse dividers))
               (setf (directive-end opener) end)
               (return)))))
    (when (and (char= letter #\<) (not (directive-colon (directive-end opener))))
      (let ((piece (pretty-piece (directive-clauses opener))))
        (when piece
          (error "FORMAT finds a ~A between a ~~< and its ~~> in ~S, where there can be none"
                 (named piece) (job-control job)))))
    i))

;;; What a directive is given

;; What the parameters of DIRECTIVE come to, one for each of DEFAULTS: a V
;; takes an argument, a # is how many arguments are left, and a default is
;; what a parameter is when it was left out or a V found NIL for it. Where
;; the default is a number the parameter has to be one; a character to pad
;; with is looked at when there is something to pad.
(defun settle (job directive defaults)
  (let ((given (directive-parameters directive)) (settled nil))
    (when (> (length given) (length defaults))
      (error "FORMAT finds ~D parameters at a ~~~A in ~S, which takes ~D at the most"
             (length given) (directive-letter directive) (job-control job) (length defaults)))
    (dolist (default defaults)
      (let* ((parameter (car given))
             (value (cond ((eq parameter :next) (or (next job) default))
                          ((eq parameter :left) (length (job-rest job)))
                          ((null parameter) default)
                          (t parameter))))
        (when (and (integerp default) (not (integerp value)))
          (error "FORMAT wants a number for a parameter of the ~~~A in ~S, and ~S is not one"
                 (directive-letter directive) (job-control job) value))
        (setq given (cdr given))
        (push value settled)))
    (nreverse settled)))

(defun refuse (job directive what)
  (error "FORMAT finds ~A at a ~~~A in ~S, which has no use for it"
         what (directive-letter directive) (job-control job)))

(defun no-colon (job directive)
  (when (directive-colon directive)
    (refuse job directive "a colon")))

(defun no-at (job directive)
  (when (directive-at directive)
    (refuse job directive "an at-sign")))

(defun not-both (job directive)
  (when (and (directive-colon directive) (directive-at directive))
    (refuse job directive "both a colon and an at-sign")))

;; A divided by B and rounded up, for a B above nought.
(defun up (a b)
  (let ((whole (floor a b)))
    (if (= (* whole b) a) whole (1+ whole))))

;;; Fields

;; TEXT in a field of MINCOL characters at the least: MINPAD copies of PAD
;; beside it, and then COLINC more at a time until the field is as wide as
;; that. The padding is on the left of the text when LEFT says so. A
;; MINCOL below nought asks for no width at all, as nought does: a program
;; that works a width out and comes to less than nothing gets its text.
(defun field (job text mincol colinc minpad pad left)
  (when (< colinc 1)
    (error "FORMAT cannot make a field of ~D characters that grows by ~D, as ~S asks" mincol colinc (job-control job)))
  (let* ((padding (max minpad 0)) (width (+ (length text) padding)))
    (loop
      (when (>= width mincol)
        (return))
      (setq padding (+ padding colinc))
      (setq width (+ width colinc)))
    (unless left
      (emit job text))
    (emit-many job padding pad)
    (when left
      (emit job text))))

;; ~A and ~S: an argument as PRINC or PRIN1 writes it, in a field when
;; there are parameters; with a colon NIL is (). While *PRINT-PRETTY* is
;; true and there is no field, PRINC or PRIN1 itself writes it, to the
;; stream: a list is a block of the pretty printer's then.
(defun object (job directive escape)
  (let* ((settled (settle job directive '(0 1 0 #\Space)))
         (object (next job))
         (empty (and (null object) (directive-colon directive))))
    (if (and *print-pretty* (not empty) (not (directive-parameters directive)))
        (handed job (lambda (out)
                      (if escape (prin1 object out) (princ object out))))
        (let ((text (cond (empty "()")
                          (escape (prin1-to-string object))
                          (t (princ-to-string object)))))
          (if (directive-parameters directive)
              (field job text (first settled) (second settled) (third settled) (fourth settled) (directive-at directive))
              (emit job text))))))

;;; Numbers

;; What is written with *PRINT-BASE* bound to a radix, and with nothing
;; that names the radix: the way ~D ~B ~O ~X and ~R write what they are
;; given, whatever the two variables are around the FORMAT (CLHS 22.3.2).
(defun in-radix (object radix)
  (let ((*print-base* radix) (*print-radix* nil))
    (princ-to-string object)))

;; The digits of NUMBER in a radix, without its sign.
(defun digits (number radix)
  (let ((text (in-radix number radix)))
    (if (minusp number) (subseq text 1) text)))

;; DIGITS with COMMA between every INTERVAL of them, counted from the right.
(defun grouped (digits comma interval)
  (let* ((length (length digits))
         (commas (truncate (1- length) interval))
         (text (make-string (+ length commas)))
         (from length) (to (+ length commas)) (run 0))
    (loop
      (when (zerop from)
        (return))
      (when (= run interval)
        (decf to)
        (setf (char text to) comma)
        (setq run 0))
      (decf from)
      (decf to)
      (setf (char text to) (char digits from))
      (incf run))
    text))

;; ~D ~B ~O ~X, and ~R with a radix: an integer in a field, with a sign for
;; an at-sign and with commas for a colon. Anything else is written as ~A
;; writes it, and the integers in it in that radix: (255) is (FF) to a ~X.
(defun whole-number (job directive radix settled)
  (unless (and (integerp radix) (< 1 radix 37))
    (error "FORMAT writes numbers in a radix from 2 to 36, and ~S asks for ~S" (job-control job) radix))
  (let ((number (next job)))
    (if (integerp number)
        (let ((text (digits number radix)))
          (when (directive-colon directive)
            (when (< (fourth settled) 1)
              (error "FORMAT cannot put a comma after every ~D digits, as ~S asks" (fourth settled) (job-control job)))
            (setq text (grouped text (third settled) (fourth settled))))
          (cond ((minusp number) (setq text (concatenate 'string "-" text)))
                ((directive-at directive) (setq text (concatenate 'string "+" text))))
          (field job text (first settled) 1 0 (second settled) t))
        (emit job (in-radix number radix)))))

;;; Numbers in words

(defvar *ones* '(nil "one" "two" "three" "four" "five" "six" "seven" "eight" "nine"))
(defvar *teens* '("ten" "eleven" "twelve" "thirteen" "fourteen" "fifteen" "sixteen" "seventeen" "eighteen" "nineteen"))
(defvar *tens* '(nil nil "twenty" "thirty" "forty" "fifty" "sixty" "seventy" "eighty" "ninety"))
(defvar *ordinal-ones* '(nil "first" "second" "third" "fourth" "fifth" "sixth" "seventh" "eighth" "ninth"))
(defvar *ordinal-tens* '(nil "tenth" "twentieth" "thirtieth" "fortieth" "fiftieth" "sixtieth" "seventieth" "eightieth"
                         "ninetieth"))
(defvar *periods* '("" " thousand" " million" " billion" " trillion" " quadrillion" " quintillion" " sextillion"
                    " septillion" " octillion" " nonillion" " decillion" " undecillion" " duodecillion"
                    " tredecillion" " quattuordecillion" " quindecillion" " sexdecillion" " septendecillion"
                    " octodecillion" " novemdecillion" " vigintillion"))

;; A number from 1 to 999.
(defun write-hundreds (number out)
  (multiple-value-bind (hundreds below) (truncate number 100)
    (when (plusp hundreds)
      (write-string (nth hundreds *ones*) out)
      (write-string " hundred" out)
      (when (plusp below)
        (write-string " " out)))
    (when (plusp below)
      (multiple-value-bind (tens ones) (truncate below 10)
        (cond ((< 1 tens)
               (write-string (nth tens *tens*) out)
               (when (plusp ones)
                 (write-string "-" out)
                 (write-string (nth ones *ones*) out)))
              ((= tens 1) (write-string (nth ones *teens*) out))
              (t (write-string (nth ones *ones*) out)))))))

;; A number above nought, three digits at a time: PERIOD is how many such
;; threes stand to the right of NUMBER.
(defun write-cardinal (number period out)
  (multiple-value-bind (beyond here) (truncate number 1000)
    (when (> period 21)
      (error "FORMAT has no words for a number of more than 66 digits"))
    (unless (zerop beyond)
      (write-cardinal beyond (1+ period) out))
    (unless (zerop here)
      (unless (zerop beyond)
        (write-string " " out))
      (write-hundreds here out)
      (write-string (nth period *periods*) out))))

;; ~R: one, two, three.
(defun cardinal (number)
  (with-output-to-string (out)
    (cond ((zerop number) (write-string "zero" out))
          (t
           (when (minusp number)
             (write-string "negative " out))
           (write-cardinal (abs number) 0 out)))))

;; ~:R: first, second, third.
(defun ordinal (number)
  (with-output-to-string (out)
    (when (minusp number)
      (write-string "negative " out))
    (let ((number (abs number)))
      (multiple-value-bind (top bottom) (truncate number 100)
        (unless (zerop top)
          (write-cardinal (- number bottom) 0 out))
        (when (and (plusp top) (plusp bottom))
          (write-string " " out))
        (multiple-value-bind (tens ones) (truncate bottom 10)
          (cond ((= bottom 12) (write-string "twelfth" out))
                ((= tens 1)
                 (write-string (nth ones *teens*) out)
                 (write-string "th" out))
                ((and (zerop tens) (plusp ones)) (write-string (nth ones *ordinal-ones*) out))
                ((and (zerop ones) (plusp tens)) (write-string (nth tens *ordinal-tens*) out))
                ((plusp bottom)
                 (write-string (nth tens *tens*) out)
                 (write-string "-" out)
                 (write-string (nth ones *ordinal-ones*) out))
                ((plusp number) (write-string "th" out))
                (t (write-string "zeroth" out))))))))

(defvar *roman* '((1000 . "M") (900 . "CM") (500 . "D") (400 . "CD") (100 . "C") (90 . "XC") (50 . "L") (40 . "XL")
                  (10 . "X") (9 . "IX") (5 . "V") (4 . "IV") (1 . "I")))

;; ~@R: IV, and ~:@R, the old way, with no numeral that takes away: IIII.
(defun roman (number old)
  (unless (< 0 number (if old 5000 4000))
    (error "FORMAT writes the numbers from 1 to ~D in Roman numerals~A, and ~D is not one of them"
           (if old 4999 3999) (if old " of the old kind" "") number))
  (with-output-to-string (out)
    (let ((left number))
      (dolist (numeral *roman*)
        (unless (and old (= (length (cdr numeral)) 2))
          (loop
            (when (< left (car numeral))
              (return))
            (write-string (cdr numeral) out)
            (setq left (- left (car numeral)))))))))

;;; Characters and the case of letters

;; What ~:C writes: the character, or its name when it is one that shows
;; nothing, the name that the printer writes after #\.
(defun spelled (c)
  (let ((text (prin1-to-string c)))
    (cond ((char= c #\Space) "Space")
          ((> (length text) 3) (subseq text 2))
          (t (string c)))))

;; What a word is made of: a letter or a digit, of any script (issue #205).
(defun constituent-p (c)
  (alphanumericp c))

;; TEXT with a capital at the beginning of every word and small letters
;; after it, or, unless EVERY, with a capital at the beginning of its first
;; word and small letters from there on.
(defun capitalized (text every)
  (let* ((length (length text)) (new (make-string length)) (inside nil) (done nil))
    (dotimes (i length)
      (let ((c (char text i)))
        (setf (char new i)
              (cond ((not (constituent-p c))
                     (setq inside nil)
                     c)
                    ((or inside done) (char-downcase c))
                    (t
                     (setq inside t)
                     (unless every
                       (setq done t))
                     (char-upcase c))))))
    new))

;; ~( to ~): what stands between them is written first, and then its
;; letters are made small, or capitals, as the modifiers say. What had been
;; written when something left in the middle, a ~^, is written too.
(defun convert (job directive)
  (settle job directive '())
  (let ((out (job-out job)) (pretty (job-pretty job)) (inner (make-string-output-stream)))
    (setf (job-out job) inner)
    (setf (job-pretty job) nil)
    (unwind-protect (run job (car (directive-clauses directive)))
      (setf (job-out job) out)
      (setf (job-pretty job) pretty)
      (let ((text (get-output-stream-string inner)))
        (write-string (cond ((and (directive-colon directive) (directive-at directive)) (string-upcase text))
                            ((directive-colon directive) (capitalized text t))
                            ((directive-at directive) (capitalized text nil))
                            (t (string-downcase text)))
                      out)))))

;;; Which arguments, and which part

;; ~*: N arguments are passed over; with a colon the N before are to come
;; again; with an at-sign the next one is the one of the number N, the
;; first being 0.
(defun move (job directive)
  (not-both job directive)
  (let* ((all (job-all job))
         (n (car (settle job directive (if (directive-at directive) '(0) '(1)))))
         (to (if (directive-at directive) n (- (- (length all) (length (job-rest job))) n))))
    (cond ((not (or (directive-colon directive) (directive-at directive)))
           (dotimes (i n)
             (next job)))
          ((<= 0 to (length all))
           (setf (job-rest job) (nthcdr to all)))
          (t (error "FORMAT cannot go to the argument ~D of ~D, as ~S asks" to (length all) (job-control job))))))

;; Another control string in the middle of this one. A ~^ in it ends it,
;; and no more. Its arguments are no elements of a block's list.
(defun inner (job control)
  (let ((outer (job-control job)) (popper (job-popper job)))
    (setf (job-control job) control)
    (setf (job-popper job) nil)
    (catch 'out
      (run job (whole job)))
    (setf (job-popper job) popper)
    (setf (job-control job) outer)))

;; A function where a control string would be, as FORMATTER makes one: it
;; is called with a stream and ARGUMENTS, writes there, and gives back the
;; arguments that it left. The stream is one of its own, so that the job
;; knows of what was written; it begins as far into a line as the job is,
;; and a ~& or a FRESH-LINE of the function's knows whether it has a line
;; to end. A job that writes to the pretty printer's stream hands that
;; stream over.
(defun call (job function arguments)
  (if (job-pretty job)
      (apply function (job-out job) arguments)
      (let ((out (make-string-output-stream))
            (lead (if (job-fresh job) 0 (max 1 (column job)))))
        (write-string (make-string lead :initial-element #\Space) out)
        (let ((left (apply function out arguments)))
          (emit job (subseq (get-output-stream-string out) lead))
          left))))

;; The same with the arguments that are still to come, and the job goes on
;; with the ones that the function left. What it gives back has to be a
;; list, and no longer than what it was given; and since it may have been
;; handed its arguments in a list of its own (APPLY and &REST), what counts
;; of that list is how long it is: so many of the job's own are left, and a
;; ~:* or a ~:P after it finds its place among them.
(defun call-on (job function)
  (let* ((rest (job-rest job))
         (left (call job function rest))
         (taken (if (listp left) (- (length rest) (length left)) -1)))
    (when (minusp taken)
      (error "FORMAT wants the arguments that are left from a function that ~S calls, and ~S is no list of them"
             (job-control job) left))
    (setf (job-rest job) (nthcdr taken rest))))

;; ~?: an argument is a control string, and the next the list of its
;; arguments; with an at-sign it goes on with the arguments that are here,
;; and a function in the control string's place with those that it left.
(defun indirect (job directive)
  (no-colon job directive)
  (settle job directive '())
  (let ((control (next job)))
    (unless (or (stringp control) (functionp control))
      (error "FORMAT wants a control string or a function for the ~~? in ~S, and ~S is not one" (job-control job) control))
    (if (directive-at directive)
        (if (functionp control)
            (call-on job control)
            (inner job control))
        (let ((arguments (next job)) (all (job-all job)) (rest (job-rest job)))
          (unless (listp arguments)
            (error "FORMAT wants a list of arguments for the ~~? in ~S, and ~S is not one" (job-control job) arguments))
          (if (functionp control)
              (call job control arguments)
              (progn
                (setf (job-all job) arguments)
                (setf (job-rest job) arguments)
                (inner job control)
                (setf (job-all job) all)
                (setf (job-rest job) rest)))))))

;; ~[ to ~]: one of the parts between them is gone through, the one that an
;; argument counts to, the first being 0, or the last when a ~:; stands
;; before it and the number names none. With a colon there are two parts,
;; one for NIL and one for anything else; with an at-sign there is one,
;; for an argument that is not NIL, which is then still to come.
(defun choose (job directive)
  (not-both job directive)
  (let ((clauses (directive-clauses directive)) (control (job-control job)))
    (cond ((directive-at directive)
           (settle job directive '())
           (when (cdr clauses)
             (error "FORMAT finds a ~~@[ of more than one part in ~S" control))
           (let ((rest (job-rest job)))
             (when (next job)
               (setf (job-rest job) rest)
               (run job (car clauses)))))
          ((directive-colon directive)
           (settle job directive '())
           (unless (= (length clauses) 2)
             (error "FORMAT finds a ~~:[ in ~S that has not two parts" control))
           (run job (if (next job) (second clauses) (first clauses))))
          (t
           (let* ((index (or (car (settle job directive '(nil))) (next job)))
                  (divider (car (last (directive-dividers directive))))
                  (fallback (and divider (directive-colon divider)))
                  (plain (if fallback (1- (length clauses)) (length clauses))))
             (unless (integerp index)
               (error "FORMAT wants a number to pick a part of the ~~[ in ~S by, and ~S is not one" control index))
             (cond ((< -1 index plain) (run job (nth index clauses)))
                   (fallback (run job (car (last clauses))))))))))

;; ~{ to ~}: what stands between them is gone through again and again, as
;; long as there are arguments for it. They are the items of a list that is
;; an argument; with an at-sign the arguments that are left here; and with
;; a colon each time through has a list of its own, an item of that list
;; or, with both, one of the arguments here. A parameter says how many
;; times at the most, ~:} at the end that once is the least, and with
;; nothing in between the control string is an argument too, or a function
;; in its place, which is called each time through with the arguments that
;; are left and gives back the ones that it leaves.
(defun iterate (job directive)
  (let* ((limit (car (settle job directive '(nil))))
         (body (car (directive-clauses directive)))
         (once (directive-colon (directive-end directive)))
         (control (job-control job))
         (string (if (null body) (next job)))   ; looked at when it is first gone through
         (all (job-all job)) (rest (job-rest job))
         (within (job-within job)) (outside (job-outside job)) (popper (job-popper job)))
    (when (and limit (not (integerp limit)))
      (error "FORMAT wants a number for how many times the ~~{ in ~S goes round, and ~S is not one" control limit))
    (flet ((over-p (left)                ; before a time through: nothing is left, or the times are used up
             (or (and (not once) (null left))
                 (and limit (minusp (setq limit (1- limit))))))
           (turn ()
             (cond ((car (directive-clauses directive)) (run job body))
                   ((not (functionp string))
                    (unless (stringp string)
                      (error "FORMAT wants a control string or a function for the ~~{~~} in ~S, and ~S is not one"
                             control string))
                    (setf (job-control job) string)
                    (unless body
                      (setq body (whole job)))
                    (catch 'out
                      (run job body))
                    (setf (job-control job) control))
                   ((directive-colon directive)   ; a list of its own each time: what the function leaves of it is not asked for
                    (call job string (job-rest job)))
                   (t (call-on job string))))
           (items (list)
             (unless (listp list)
               (error 'simple-type-error :datum list :expected-type 'list
                      :format-control "FORMAT wants a list to go through for the ~~{ in ~S, and ~S is not one"
                      :format-arguments (list control list)))
             list))
      (cond ((not (directive-colon directive))
             (unless (directive-at directive)
               (let ((list (items (next job))))
                 (setf (job-popper job) nil) ; a list of its own is not the list of the block around it
                 (setq rest (job-rest job))
                 (setf (job-all job) list)
                 (setf (job-rest job) list)))
             (setf (job-within job) nil)
             (catch 'out
               (loop
                 (when (over-p (job-rest job))
                   (return))
                 (turn)
                 (when (and once (null (job-rest job)))
                   (return))))
             (unless (directive-at directive)
               (setf (job-all job) all)
               (setf (job-rest job) rest)))
            (t
             (let ((lists (if (directive-at directive) rest (items (next job)))))
               (unless (directive-at directive)
                 (setq rest (job-rest job)))
               (setf (job-popper job) nil) ; each time through has a list of its own, which is not the block's
               (setf (job-within job) t)
               (catch 'all-out
                 (loop
                   (when (over-p lists)
                     (return))
                   (when (null lists)
                     (error "FORMAT has no argument left for a directive of ~S" control))
                   (when (and popper (directive-at directive))
                     (funcall popper))     ; the list is an argument here, and so an element of the block's
                   (let ((list (items (car lists))))
                     (setq lists (cdr lists))
                     (setf (job-all job) list)
                     (setf (job-rest job) list)
                     (setf (job-outside job) lists)
                     (catch 'out
                       (turn))
                     (setf (job-control job) control))
                   (when (and once (null lists))
                     (return))))
               (setf (job-all job) all)
               (setf (job-rest job) (if (directive-at directive) lists rest)))))
      (setf (job-control job) control)
      (setf (job-popper job) popper)
      (setf (job-within job) within)
      (setf (job-outside job) outside))))

;; ~^: what the directive around it was doing ends here when no argument
;; is left: a time through a ~{ and all the times after it, a ~< with the
;; part that it is in, a control string that a ~? named, or else the whole
;; control string. With parameters it asks them and not the arguments: one
;; that is 0, two that are the same, three in their order. ~:^ ends a ~:{
;; when no list is left for it.
(defun leave (job directive)
  (no-at job directive)
  (when (and (directive-colon directive) (not (job-within job)))
    (error "FORMAT finds a ~~:^ in ~S that is not between a ~~:{ and its end" (job-control job)))
  (let* ((settled (settle job directive '(nil nil nil)))
         (one (first settled)) (two (second settled)) (three (third settled)))
    (when (cond (three (<= one two three))
                (two (eql one two))
                (one (eql one 0))
                ((directive-colon directive) (null (job-outside job)))
                (t (null (job-rest job))))
      (throw (if (directive-colon directive) 'all-out 'out) nil))))

;; ~P: an s unless the argument is 1, or with an at-sign a y for 1 and ies
;; otherwise; with a colon it is the argument before that is asked.
(defun plural (job directive)
  (settle job directive '())
  (let ((number (if (directive-colon directive)
                    (let ((all (job-all job)) (rest (job-rest job)))
                      (when (eq all rest)
                        (error "FORMAT has no argument before the ~~:P in ~S" (job-control job)))
                      (loop
                        (when (eq (cdr all) rest)
                          (return (car all)))
                        (setq all (cdr all))))
                    (next job))))
    (emit job (cond ((directive-at directive) (if (eql number 1) "y" "ies"))
                    ((eql number 1) "")
                    (t "s")))))

;;; Columns

;; ~T: blanks as far as a column, the first of a line being 0, and when the
;; line is there already, as far as the next column that is a number of
;; COLINCs after it. With an at-sign so many blanks, and then as far as a
;; column that COLINC divides. A line that this call did not begin has the
;; characters that its stream had there (COLUMN). With a colon the columns count from
;; where a section of the pretty printer's began, and that one and a ~T
;; which writes to the pretty printer's stream are PPRINT-TAB: the stream
;; knows its column, and no other stream has sections.
(defun tabulate (job directive)
  (let* ((settled (settle job directive '(1 1)))
         (to (first settled)) (colinc (second settled)) (column (if (job-pretty job) 0 (column job))))
    (cond ((directive-colon directive)
           (pprint-tab (if (directive-at directive) :section-relative :section) to colinc (job-out job)))
          ((job-pretty job)
           (pprint-tab (if (directive-at directive) :line-relative :line) to colinc (job-out job)))
          (t
           (emit-many job
                      (cond ((directive-at directive)
                             (if (plusp colinc) (- (* colinc (up (+ column to) colinc)) column) to))
                            ((< column to) (- to column))
                            ((zerop colinc) 0)
                            (t (- colinc (rem (- column to) colinc))))
                      #\Space)))))

;; What PIECES write, as a string by itself, a line of its own.
(defun captured (job pieces)
  (let ((inner (make-string-output-stream)))
    (setf (job-out job) inner)
    (setf (job-pretty job) nil)
    (setf (job-column job) 0)
    (setf (job-to job) nil)
    (setf (job-fresh job) t)
    (run job pieces)
    (get-output-stream-string inner)))

;; ~< to ~>: the parts between them are written into a field of MINCOL
;; characters, the first against its left edge and the last against its
;; right, with the padding shared out between them; one part alone goes to
;; the right. A colon pads before the first part as well, and an at-sign
;; after the last. A ~^ in a part leaves the field with the parts before
;; it. When the first part ends in ~:; it is no part of the field: it is
;; written before it when the field would not fit on the line, which is
;; as long as that directive's second parameter says, or 72, with as many
;; characters to spare as its first.
(defun justify (job directive)
  (let* ((settled (settle job directive '(0 1 0 #\Space)))
         (mincol (first settled)) (colinc (second settled)) (minpad (third settled)) (pad (fourth settled))
         (clauses (directive-clauses directive))
         (divider (car (directive-dividers directive)))
         (out (job-out job)) (column (job-column job)) (fresh (job-fresh job)) (pretty (job-pretty job))
         (to (job-to job)) (before nil) (spare 0) (line 72) (texts nil))
    (unwind-protect
         (catch 'out
           (when (and divider (directive-colon divider))
             (let ((numbers (settle job divider '(0 72))))
               (setq before (captured job (car clauses)))
               (setq clauses (cdr clauses))
               (setq spare (first numbers))
               (setq line (second numbers))))
           (dolist (clause clauses)
             (push (captured job clause) texts)))
      (setf (job-out job) out)
      (setf (job-pretty job) pretty)
      (setf (job-column job) column)
      (setf (job-to job) to)
      (setf (job-fresh job) fresh))
    (setq texts (nreverse texts))
    (setq column (column job))
    (let* ((gaps (+ (1- (length texts)) (if (directive-colon directive) 1 0) (if (directive-at directive) 1 0)))
           (chars (* gaps minpad)) (width mincol) (padding 0))
      (dolist (text texts)
        (setq chars (+ chars (length text))))
      (when (> chars mincol)
        (when (< colinc 1)
          (error "FORMAT cannot make a field that grows by ~D, as ~S asks" colinc (job-control job)))
        (setq width (+ mincol (* colinc (up (- chars mincol) colinc)))))
      (setq padding (+ (- width chars) (* gaps minpad)))
      (when (and before (> (+ column width spare) line))
        (emit job before))
      (flet ((pad-out ()
               (let ((share (if (zerop gaps) padding (truncate padding gaps))))
                 (setq padding (- padding share))
                 (setq gaps (1- gaps))
                 (emit-many job share pad))))
        (when (or (directive-colon directive) (and (not (directive-at directive)) (null (cdr texts))))
          (pad-out))
        (when texts
          (emit job (car texts))
          (dolist (text (cdr texts))
            (pad-out)
            (emit job text)))
        (when (directive-at directive)
          (pad-out))))))

;;; The pretty printer's

;; The pieces of a block are gone through: the job writes to the pretty
;; printer's stream meanwhile, its arguments are the elements of the
;; block's list unless AT says that they stay the ones it has, and POPPER
;; is asked before each is taken. A ~^ leaves the block.
(defun inside (job stream list at body popper)
  (let ((out (job-out job)) (pretty (job-pretty job)) (before (job-popper job))
        (all (job-all job)) (rest (job-rest job)) (column (job-column job)) (fresh (job-fresh job))
        (within (job-within job)) (outside (job-outside job)) (control (job-control job)))
    (setf (job-out job) stream)
    (setf (job-pretty job) t)
    (setf (job-popper job) popper)
    (setf (job-within job) nil)
    (unless at
      (setf (job-all job) list)
      (setf (job-rest job) list))
    (unwind-protect
         (catch 'out
           (run job body))
      (setf (job-out job) out)
      (setf (job-pretty job) pretty)
      (setf (job-popper job) before)
      (setf (job-within job) within)
      (setf (job-outside job) outside)
      (setf (job-control job) control)
      (setf (job-column job) column)
      (setf (job-fresh job) fresh)
      (unless at
        (setf (job-all job) all)
        (setf (job-rest job) rest)))))

;; ~< to ~:>: a block of the pretty printer's (PPRINT-LOGICAL-BLOCK). What
;; stands between the two is gone through with the elements of a list for
;; its arguments: the list is an argument, or with an at-sign the
;; arguments that are left. A part before a ~; is the block's prefix and a
;; part after a second ~; its suffix, text and no more; a colon makes them
;; the two parentheses where there is none. ~@; in place of the first ~;
;; begins every line of the block with the prefix. ~:@> at the end puts a
;; ~:_ after every run of blanks. An argument that is no list is written
;; as ~W writes it.
(defun logical-block (job directive)
  (when (directive-parameters directive)
    (error "FORMAT finds a parameter at a ~~< in ~S that ends in ~~:>, which takes none" (job-control job)))
  (let* ((clauses (directive-clauses directive))
         (divider (car (directive-dividers directive)))
         (at (directive-at directive))
         (prefix (if (directive-colon directive) "(" ""))
         (suffix (if (directive-colon directive) ")" ""))
         (body (car clauses)))
    (flet ((literal (pieces part)
             (dolist (piece pieces)
               (unless (stringp piece)
                 (error "FORMAT finds a directive in the ~A of a ~~< to ~~:> in ~S, which is text and no more"
                        part (job-control job))))
             (apply #'concatenate 'string pieces)))
      (when (cdddr clauses)
        (error "FORMAT finds more than three parts between a ~~< and its ~~:> in ~S" (job-control job)))
      (when (cdr clauses)
        (setq prefix (literal (first clauses) "prefix"))
        (setq body (second clauses)))
      (when (cddr clauses)
        (setq suffix (literal (third clauses) "suffix"))))
    (when (directive-at (directive-end directive))
      (setq body (filled body)))
    (let ((list (if at (job-rest job) (next job))))
      (handed job
              (if (and divider (directive-at divider))
                  (lambda (stream)
                    (pprint-logical-block (stream list :per-line-prefix prefix :suffix suffix)
                      (inside job stream list at body (lambda () (pprint-pop)))))
                  (lambda (stream)
                    (pprint-logical-block (stream list :prefix prefix :suffix suffix)
                      (inside job stream list at body (lambda () (pprint-pop)))))))
      (when at
        (setf (job-rest job) nil)))))

;; ~/name/: the function of that name is called with the stream, an
;; argument, whether the directive has a colon and an at-sign, and its
;; parameters. The name is read in capitals, and in COMMON-LISP-USER
;; unless a package stands before a colon or two.
(defun slash (job directive)
  (let* ((name (string-upcase (directive-name directive)))
         (first (position #\: name))
         (second (and first (position #\: name :start (1+ first))))
         (package (find-package (if first (subseq name 0 first) "COMMON-LISP-USER"))))
    (unless package
      (error "FORMAT finds no package ~A for the ~~/ in ~S" (subseq name 0 first) (job-control job)))
    (let* ((symbol (intern (cond ((and second (= second (1+ first))) (subseq name (1+ second)))
                                 (first (subseq name (1+ first)))
                                 (t name))
                           package))
           (parameters (settle job directive (make-list (length (directive-parameters directive)))))
           (object (next job)))
      (handed job (lambda (stream)
                    (apply (symbol-function symbol) stream object (directive-colon directive) (directive-at directive)
                           parameters))))))

;;; Going through the pieces

;; ~%, ~|, ~~ and the like: a character so many times.
(defun repeated (job directive c)
  (no-colon job directive)
  (no-at job directive)
  (emit-many job (car (settle job directive '(1))) c))

;;; Numbers with a fraction
;;;
;;; ~F ~E ~G and ~$ write a float's digits as far as a place, rounded
;;; there, which CLARA:FLOAT-TO-DIGITS gives (kernel/lisp/builtin.c). What
;;; is made of the digits, where the point goes, which zeros are written
;;; and what a field too narrow does, is SBCL's way of reading the
;;; standard, step for step (its FLONUM-TO-STRING and the four functions
;;; of its FORMAT), so that the tests can hold every answer against
;;; SBCL's. There is one exception: when the digits of a float round up
;;; to the subsequent power of ten, ~E writes that power, as the standard
;;; counts its digits, and SBCL keeps the first power (issue #635). An
;;; integer is written as the single float it makes.

;; Whether a float has its sign set, which -0.0 has and MINUSP does not say.
(defun signed-p (number)
  (char= (char (princ-to-string number) 0) #\-))

(defun zeros (out times)
  (dotimes (i times)
    (write-char #\0 out)))

;; The digits of a float as far as a place, or after so many of them. No
;; float has a digit further than four hundred places from the point, on
;; either side of it, and CLARA:FLOAT-TO-DIGITS takes no place beyond: a
;; field that is wider than that is filled all the same, by whoever asked.
(defun digits-to (x position relative)
  (clara:float-to-digits x (if relative (min position 400) (max -400 (min position 400))) relative))

;; The digits of X, a float that is not below zero, with the point in
;; them, where a zero before or after the point is left out: the text,
;; whether it begins with the point, whether it ends with it, and where
;; the point is. FDIGITS is how many digits follow the point, and without
;; it they are the fewest that say the float, or as many as a field of
;; WIDTH has room for. SCALE moves the point to the right, FMIN is the
;; fewest digits after it, and EXPONENT-ZERO is the power of ten that ~E
;; writes beside the digits. The fifth value is true when the digits
;; round up to the subsequent power of ten: the text then goes with that
;; power, and ~E writes it (issue #635).
(defun fraction-text (x width fdigits scale fmin exponent-zero)
  (multiple-value-bind (e string)
      (cond (fdigits
             (digits-to x (+ (min (- (+ fdigits (or scale 0))) (- (or fmin 0))) (or exponent-zero 0)) nil))
            ;; ~E of a float below 0.1, in a field with no count of digits (issue #638): as many
            ;; digits as the field has room for, counted from the first digit of the float, and the
            ;; fewest that ~E writes, counted from there too. SBCL counts both from the point, where
            ;; such a float has no digit, and writes zeros.
            ((and width (> width 1) exponent-zero (minusp exponent-zero))
             (let ((room (max 1 (+ (1- width) (if (and scale (minusp scale)) scale 0)))))
               (multiple-value-bind (e1 s1) (digits-to x (- exponent-zero room) nil)
                 (multiple-value-bind (e2 s2)
                     (digits-to x (- exponent-zero (+ (or fmin 0) (or scale 0))) nil)
                   (if (>= (length s1) (length s2)) (values e1 s1) (values e2 s2))))))
            ((and width (> width 1))
             (multiple-value-bind (e1 s1)
                 (digits-to x (max 1 (+ (1- width) (if (and scale (minusp scale)) scale 0))) t)
               (multiple-value-bind (e2 s2) (digits-to x (- (+ (or fmin 0) (or scale 0))) nil)
                 (if (>= (length s1) (length s2)) (values e1 s1) (values e2 s2)))))
            (t (clara:float-to-digits x)))
    (let ((out (make-string-output-stream)) (length (length string))
          ;; The digits rounded up when they are a one at the subsequent power: a float below
          ;; a power of ten can round up to that power and no further. ~,0,,0E asks for no
          ;; digit at all, and its text stays as SBCL writes it.
          (raised (and exponent-zero (not (zerop x)) (= e (1+ exponent-zero))
                       (plusp (length string)) (char= (char string 0) #\1)
                       (not (and fdigits (< (max (+ fdigits (or scale 0)) (or fmin 0)) 1))))))
      (when raised
        (setq exponent-zero e))
      (when exponent-zero
        (setq e (if (zerop x) 0 (- e exponent-zero))))
      (unless (zerop x)
        (setq e (+ e (or scale 0))))
      (cond ((or (plusp e) (and (zerop e) exponent-zero))
             (let ((whole (min length e)))
               (write-string (subseq string 0 whole) out)
               (zeros out (- e length))
               (write-char #\. out)
               (write-string (subseq string whole) out)
               (when fdigits
                 (zeros out (- fdigits (- length whole))))))
            (t
             (write-char #\. out)
             (zeros out (- e))
             (write-string (if fdigits (subseq string 0 (min length (max (or fmin 0) (+ fdigits e)))) string) out)
             (when fdigits
               (zeros out (+ fdigits e (- length))))))
      (let ((text (get-output-stream-string out)))
        (values text (char= (char text 0) #\.) (char= (char text (1- (length text))) #\.) (position #\. text)
                raised)))))

;; The power of ten that a float's first digit stands before: 1 for 1.5.
(defun power-of (x)
  (if (zerop x) 1 (values (clara:float-to-digits x))))

;; ~w,d,k,overflowchar,padcharF: a float with D digits after the point in
;; a field of W characters. True when the field was too narrow and was
;; filled with the overflow character, which ~G asks about.
(defun fixed (job number w d k ovf pad at)
  (let ((spaceleft w) (negative (signed-p number)))
    (when (and w (or at negative))
      (decf spaceleft))
    (multiple-value-bind (text lpoint tpoint) (fraction-text (abs number) spaceleft d k nil nil)
      (when (and d (zerop d))                 ; no digits after the point were asked for: no zero there
        (setq tpoint nil))
      (when w
        (setq spaceleft (- spaceleft (length text)))
        (when lpoint                          ; the zero before the point, when there is room or need
          (if (or (> spaceleft 0) tpoint)
              (decf spaceleft)
              (setq lpoint nil)))
        (when tpoint                          ; and the one after it
          (if (> spaceleft 0)
              (decf spaceleft)
              (setq tpoint nil))))
      (cond ((and w (< spaceleft 0) ovf)
             (emit-many job w ovf)
             t)
            (t
             (when w
               (emit-many job spaceleft pad))
             (cond (negative (emit job "-"))
                   (at (emit job "+")))
             (when lpoint
               (emit job "0"))
             (emit job text)
             (when tpoint
               (emit job "0"))
             nil)))))

;; ~w,d,e,k,overflowchar,padchar,exptcharE: a float as digits and a power
;; of ten, K digits before the point, the power in E digits at the least.
;; The letter before the power is the one that PRIN1 writes there: an e
;; for a float of the kind that *READ-DEFAULT-FLOAT-FORMAT* names, and an
;; f or a d for a single float or a double one of the other kind.
(defun marker-of (number)
  (let ((wide (typep number 'double-float)))
    (cond ((eq wide (and (member *read-default-float-format* '(double-float long-float)) t)) #\e)
          (wide #\d)
          (t #\f))))

;; The power that ~E writes for a float whose first digit stands before
;; POWER: the number, its digits, how many characters they take, and the
;; room that a field of W characters then has for the digits of the float.
(defun exponent-of (power k e w signed)
  (let* ((expt (- power k)) (estr (princ-to-string (abs expt)))
         (elen (if e (max (length estr) e) (length estr))))
    (values expt estr elen (and w (- w 2 elen (if signed 1 0))))))

;; When the digits round up to the subsequent power of ten, ~E writes that
;; power: 9.996 with two digits after the point is "1.00e+1" (issue #635).
;; SBCL writes "10.00e+0" there, so the host tests ask this file alone
;; about such a float.
(defun exponential (job number w d e k ovf pad marker at)
  (let* ((negative (signed-p number)) (x (abs number)) (power (power-of x))
         (fdig (if d (if (plusp k) (1+ (- d k)) d) nil)) (fmin (if (minusp k) 1 fdig)))
    (multiple-value-bind (expt estr elen spaceleft) (exponent-of power k e w (or at negative))
      (multiple-value-bind (text lpoint tpoint point raised) (fraction-text x spaceleft fdig k fmin power)
        (declare (ignore point))
        (when raised
          (multiple-value-setq (expt estr elen spaceleft) (exponent-of (1+ power) k e w (or at negative))))
        (cond ((and w ovf e (> elen e))       ; the power does not fit its digits
               (emit-many job w ovf))
              (t
               (when (eql fdig 0)
                 (setq tpoint nil))
               (when w
                 (setq spaceleft (- spaceleft (length text)))
                 (when lpoint
                   (if (or (> spaceleft 0) tpoint)
                       (decf spaceleft)
                       (setq lpoint nil)))
                 (when tpoint
                   (if (<= spaceleft 0)
                       (setq tpoint nil)
                       (decf spaceleft))))
               (cond ((and w (< spaceleft 0) ovf)
                      (emit-many job w ovf))
                     (t
                      (when w
                        (emit-many job spaceleft pad))
                      (cond (negative (emit job "-"))
                            (at (emit job "+")))
                      (when lpoint
                        (emit job "0"))
                      (emit job text)
                      (when tpoint
                        (emit job "0"))
                      (emit job (string (or marker (marker-of number))))
                      (emit job (if (minusp expt) "-" "+"))
                      (when e
                        (emit-many job (- e (length estr)) #\0))
                      (emit job estr)))))))))

;; ~w,d,e,k,overflowchar,padchar,exptcharG: as ~F writes it when the
;; digits asked for reach the float's last, with blanks where the power
;; would be, and as ~E writes it otherwise.
(defun general (job number w d e k ovf pad marker at)
  (let* ((x (abs number)) (n (power-of x)))
    (unless d
      (let* ((length (length (fraction-text x nil nil nil nil nil))) (q (if (= length 1) 1 (1- length))))
        (setq d (max q (min n 7)))))
    (let* ((ee (if e (+ e 2) 4)) (ww (if w (- w ee) nil)) (dd (- d n)))
      (if (<= 0 dd d)
          (emit-many job ee (if (fixed job number ww dd nil ovf pad at) ovf #\Space))
          (exponential job number w d e (or k 1) ovf pad marker at)))))

;; ~d,n,w,padchar$: a float as money, D digits after the point and N
;; before it at the least, in a field of W characters. A colon puts the
;; sign before the padding, and an at-sign writes it for a float above
;; zero as well.
(defun dollars (job number d n w pad colon at)
  (let ((sign (cond ((signed-p number) "-") (at "+") (t ""))))
    (multiple-value-bind (text lpoint tpoint point) (fraction-text (abs number) nil d nil nil nil)
      (declare (ignore lpoint tpoint))
      (when colon
        (emit job sign))
      (emit-many job (- w (length sign) (max n point) 1 d) pad)
      (unless colon
        (emit job sign))
      (emit-many job (- n point) #\0)
      (emit job text))))

;; The four of them: what is not a number is written as ~A writes it, in
;; the field, and a number that is not a float is made one.
(defun with-fraction (job directive)
  (let* ((letter (directive-letter directive)) (at (directive-at directive))
         (settled (settle job directive (case letter
                                          (#\F '(nil nil nil nil #\Space))
                                          (#\E '(nil nil nil 1 nil #\Space nil))
                                          (#\G '(nil nil nil nil nil #\Space nil))
                                          (t '(2 1 0 #\Space)))))
         (number (next job)))
    (unless (char= letter #\$)
      (no-colon job directive))
    (do ((rest settled (cdr rest))
         (kinds (case letter
                  (#\F '(n n n c c))
                  (#\$ '(n n n c))
                  (t '(n n n n c c c)))
                (cdr kinds)))
        ((null rest))
      (let ((parameter (car rest)))
        (cond ((null parameter))
              ((eq (car kinds) 'n)
               (unless (integerp parameter)
                 (error "FORMAT wants a number for a parameter of the ~~~A in ~S, and ~S is not one"
                        letter (job-control job) parameter)))
              ((not (characterp parameter))
               (error "FORMAT wants a character for a parameter of the ~~~A in ~S, and ~S is not one"
                      letter (job-control job) parameter)))))
    (cond ((not (realp number)) ; a complex number is written as ~D writes what is no integer
           (if (char= letter #\$)
               (field job (princ-to-string number) (third settled) 1 0 #\Space t)
               (field job (princ-to-string number) (or (first settled) 0) 1 0
                      (if (char= letter #\F) (nth 4 settled) (nth 5 settled)) nil)))
          (t
           (unless (floatp number)
             (setq number (float number)))
           (case letter
             (#\F (fixed job number (first settled) (second settled) (third settled) (fourth settled) (nth 4 settled)
                         at))
             (#\E (exponential job number (first settled) (second settled) (third settled) (fourth settled)
                               (nth 4 settled) (nth 5 settled) (nth 6 settled) at))
             (#\G (general job number (first settled) (second settled) (third settled) (fourth settled)
                           (nth 4 settled) (nth 5 settled) (nth 6 settled) at))
             (t (dollars job number (first settled) (second settled) (third settled) (fourth settled)
                         (directive-colon directive) at)))))))

(defun obey (job directive)
  (let ((letter (directive-letter directive)))
    (case letter
      (#\A (object job directive nil))
      (#\S (object job directive t))
      (#\D (whole-number job directive 10 (settle job directive '(0 #\Space #\, 3))))
      (#\% (repeated job directive #\Newline))
      (#\~ (repeated job directive #\~))
      (#\& (no-colon job directive)
           (no-at job directive)
           (let ((times (car (settle job directive '(1)))))
             (when (plusp times)
               (unless (job-fresh job)
                 (emit job (string #\Newline)))
               (emit-many job (1- times) #\Newline))))
      (#\{ (iterate job directive))
      (#\^ (leave job directive))
      (#\[ (choose job directive))
      (#\T (tabulate job directive))
      (#\( (convert job directive))
      (#\* (move job directive))
      (#\P (plural job directive))
      (#\C (settle job directive '())
           (let ((c (next job)))
             (unless (characterp c)
               (error "FORMAT wants a character for the ~~C in ~S, and ~S is not one" (job-control job) c))
             (emit job (cond ((directive-colon directive) (spelled c))
                             ((directive-at directive) (prin1-to-string c))
                             (t (string c))))))
      (#\X (whole-number job directive 16 (settle job directive '(0 #\Space #\, 3))))
      (#\B (whole-number job directive 2 (settle job directive '(0 #\Space #\, 3))))
      (#\O (whole-number job directive 8 (settle job directive '(0 #\Space #\, 3))))
      (#\R (let* ((settled (settle job directive '(nil 0 #\Space #\, 3))) (radix (car settled)))
             (if radix
                 (whole-number job directive radix (cdr settled))
                 (let ((number (next job)))
                   (unless (integerp number)
                     (error "FORMAT wants an integer to write in words for the ~~R in ~S, and ~S is not one"
                            (job-control job) number))
                   (emit job (cond ((and (directive-colon directive) (directive-at directive)) (roman number t))
                                   ((directive-at directive) (roman number nil))
                                   ((directive-colon directive) (ordinal number))
                                   (t (cardinal number))))))))
      ((#\F #\E #\G #\$) (let ((*print-base* 10) (*print-radix* nil)) ; a power of ten is written in tens
                           (with-fraction job directive)))
      (#\? (indirect job directive))
      (#\< (if (directive-colon (directive-end directive))
               (logical-block job directive)
               (justify job directive)))
      (#\W (settle job directive '())  ; as the variables of the printer say, *PRINT-ESCAPE* among them
           (let* ((object (next job))
                  (*print-pretty* (or (directive-colon directive) *print-pretty*))
                  (*print-level* (if (directive-at directive) nil *print-level*))
                  (*print-length* (if (directive-at directive) nil *print-length*)))
             (if *print-pretty*
                 (handed job (lambda (out) (write object :stream out)))
                 (emit job (write-to-string object)))))
      (#\_ (settle job directive '())
           (pprint-newline (cond ((and (directive-colon directive) (directive-at directive)) :mandatory)
                                 ((directive-colon directive) :fill)
                                 ((directive-at directive) :miser)
                                 (t :linear))
                           (job-out job)))
      (#\I (no-at job directive)
           (pprint-indent (if (directive-colon directive) :current :block) (car (settle job directive '(0)))
                          (job-out job)))
      (#\/ (slash job directive))
      (#\| (repeated job directive (code-char 12)))
      (t (error "FORMAT does not know the directive ~S in ~S" letter (job-control job))))))

(defun run (job pieces)
  (dolist (piece pieces)
    (if (stringp piece)
        (emit job piece)
        (obey job piece))))

;; What FORMAT makes of the PIECES that a control string was taken apart
;; into and its arguments (issue #467). FRESH says that the text begins a
;; line, which a ~& at its beginning asks about. The second value is the
;; arguments that the control string did not come to, which a function of
;; FORMATTER's gives back. STREAM is a stream of the pretty printer's that
;; the call writes to: everything goes there then, and the text is empty.
;; TO is a function that gives the column of the stream that the text goes
;; to when the call has made it, or NIL. CONTROL is kept for what an error
;; says, and for nothing else: PIECES are gone through, not it.
(defun formatted-pieces (pieces control arguments fresh &optional stream to)
  (let ((job (make-job :control control :out (or stream (make-string-output-stream)) :pretty (and stream t)
                       :fresh fresh :all arguments :rest arguments :to (if stream nil to))))
    (catch 'out
      (run job pieces))
    (values (if stream "" (get-output-stream-string (job-out job))) (job-rest job))))

;; FORMAT takes a control string apart at each call, since the string is
;; known only then, and runs the pieces it read. A function of FORMATTER's
;; keeps its pieces and runs them with FORMATTED-PIECES (issue #467).
(defun formatted (control arguments fresh &optional stream to)
  (formatted-pieces (whole (make-job :control control)) control arguments fresh stream to))

(clara:provide-format #'formatted #'pieces-of #'formatted-pieces)
