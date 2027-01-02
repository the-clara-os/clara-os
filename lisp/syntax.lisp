;;;; syntax.lisp: which parentheses of a text count, which belong together,
;;;; and how far in a line begins
;;;;
;;;; Whoever shows Lisp as it is typed, a terminal at its prompt
;;;; (lisp/terminal.lisp) or the editor (lisp/emma.lisp), shows which
;;;; parentheses belong together: each pair in a colour of its own, by how
;;;; many pairs it lies within, and a mark on the one that opens what the
;;;; last one typed closes. This file says which those are, and in which
;;;; colours. It also says how far in a new line begins that goes on inside
;;;; a form, by what the form is (INDENTATION), and where the lines are
;;;; drawn that lead down from the parentheses which are still open
;;;; (GUIDES).
;;;;
;;;; A text is gone through a character at a time, the way the reader goes
;;;; through it (kernel/lisp/read.c), and nothing is made of it. A
;;;; parenthesis counts unless it is in a string, in a comment, between two
;;;; bars or after a backslash, and unless it is the character of #\( or
;;;; #\). What the going-through knows at one place of a text, it can go on
;;;; from at another time: a text is gone through a line at a time, or a
;;;; piece at a time, and only as far back as it has changed.
;;;;
;;;; This file loads under SBCL as well, where the tests hold what it says
;;;; against what SBCL's reader makes of the same texts.

(defpackage "CLARA.SYNTAX"
  (:use "COMMON-LISP")
  (:export "SCAN" "NEXT-LINE" "COLOR" "HINT" "*COLORS*" "*STRAY*" "*HINT*"
           "INDENTATION" "DEPTH" "GUIDES" "GUIDE" "*GUIDE*" "*INDENTS*" "WORD" "TINT" "*TINTS*"))
(in-package "CLARA.SYNTAX")

;;; Colours
;;;
;;; Each is its red, green and blue, from 0 to 255, as CLARA.DRAW:COLOR
;;; takes them: a pixel is the screen's to say, and is made when something
;;; is drawn.

;; The colours of the parentheses that belong together, the outermost
;; pair's first. A pair that lies deeper than there are colours takes them
;; from the first again, and with NIL no parenthesis is coloured.
(defvar *colors* '((255 121 198) (139 233 253) (241 250 140) (189 147 249) (255 184 108) (80 250 123)))

;; The colour of a closing parenthesis that nothing opens, or NIL for none.
(defvar *stray* '(255 85 85))

;; The colour of the block that the hint is: what lies under the opening
;; parenthesis while the one that closes it is the last that was typed. NIL
;; for no hint.
(defvar *hint* '(98 90 134))

;; The pixel of such a colour, or NIL when it is not one.
(defun pixel (parts)
  (and (consp parts) (consp (cdr parts)) (consp (cddr parts)) (null (cdddr parts))
       (let ((red (car parts)) (green (cadr parts)) (blue (caddr parts)))
         (and (integerp red) (integerp green) (integerp blue)
              (<= 0 red 255) (<= 0 green 255) (<= 0 blue 255)
              (clara.draw:color red green blue)))))

;; The pixel that a parenthesis is drawn in: LEVEL is how many pairs it
;; lies within, or NIL for a closing one that nothing opens. NIL when it is
;; drawn like any other character.
(defun color (level)
  (cond ((null level) (pixel *stray*))
        ((and (integerp level) (>= level 0) (consp *colors*))
         (let ((count 0))
           (do ((colors *colors* (cdr colors)))
               ((not (consp colors)))
             (setq count (1+ count)))
           (pixel (nth (mod level count) *colors*))))))

;; The pixel of the hint's block, or NIL when there is to be no hint.
(defun hint ()
  (pixel *hint*))

;; The colour of a guide: the line that leads down from an opening
;; parenthesis through the blanks that the lines of its form begin with.
;; It is near the colour that the text stands on, so that it does not take
;; the eye from the text. NIL for no guides.
(defvar *guide* '(70 64 100))

;; The pixel of a guide, or NIL when there are to be none.
(defun guide ()
  (pixel *guide*))

;; The colours of what a text of Lisp is made of (Julio's issue #106), each
;; (kind red green blue): a :STRING, with its double quotes; a :COMMENT,
;; after a semicolon or between #| and |#; a :KEYWORD, which is a name that
;; begins with a colon; and a :FORM, which is the name that a list begins
;; with when the form of that name has a body, as DEFUN, LET and WHEN have
;; (*INDENTS*). A kind that is not here is drawn like any other text, and
;; with NIL nothing is coloured but the parentheses.
(defvar *tints* '((:string 241 250 140) (:comment 123 136 176) (:keyword 189 147 249) (:form 139 233 253)))

;; The pixel that text of that KIND is drawn in, or NIL when it is drawn
;; like any other character.
(defun tint (kind)
  (and (consp *tints*)
       (let ((known (assoc kind *tints*)))
         (and known (pixel (cdr known))))))

;;; The readtable (issue #612)
;;;
;;; Since a program can give a character another meaning (SET-SYNTAX-FROM-CHAR,
;;; SET-MACRO-CHARACTER), the character that does the work of an opening
;;; parenthesis, a string's quote, a comment's semicolon and the rest need
;;; not be the standard one. At a prompt the reader goes by *READTABLE*, so
;;; the colours and the indentation go by it too: *LIVE* is T while a REPL
;;; line is gone through. Emma and a file go by the standard readtable, where
;;; *LIVE* is NIL, its default. WORK-OF says which standard character's work a
;;; character does, the character itself where the readtable says nothing of
;;; it, or NIL for a macro character of the program's own, whose reading stays
;;; unknown. On the kernel it asks CL::%DOES-THE-WORK-OF (lisp/boot.lisp,
;;; "Readtables"); under SBCL it asks the reader the same.

(defvar *live* nil)  ; whether to go by the readtable in *READTABLE*, not the standard one

#-clara
(defparameter *standard-macros* "()\";`',#")  ; the macro characters of the standard readtable

;; The standard character whose work CHARACTER does under *READTABLE*: one of
;; ( ) " ; | \ # (or another macro character), the character itself where the
;; readtable says nothing of it, or NIL for a macro character of the program's
;; own, whose reading stays unknown.
(defun work-of (character)
  #+clara (cl::%does-the-work-of character)
  #-clara (multiple-value-bind (function) (get-macro-character character)
            (if function
                (find-if (lambda (standard) (eq function (get-macro-character standard))) *standard-macros*)
                character)))

;;; Going through a text
;;;
;;; What is known at a place of a text is a state: what the place is in, a
;;; string, a comment, a name; what the character before it has begun and
;;; the next one decides; and the opening parentheses that nothing has
;;; closed yet, the innermost first. NIL is the state at the start of a
;;; text. A state is never changed: going on from one makes another, so a
;;; state can be kept for as long as the text before it stays as it is.

(defstruct state
  mode     ; NIL between two things, :TOKEN in a name or a number, :BARS between two bars, :STRING,
           ;   :COMMENT after a semicolon, or how many #| |# comments lie around the place
  pending  ; what the character before has begun: :ESCAPE after a backslash, :SHARP after a #, :CHAR after #\,
           ;   and in a #| |# comment :BAR after a | and :SHARP after a #
  opens)   ; where the opening parentheses are that are not closed yet, the innermost first: (tag . index)

;; The characters of TEXT, gone through from STATE on. FUNCTION, when there
;; is one, is called for every parenthesis that counts, with three
;; arguments: the index of the parenthesis in TEXT; its level, which is how
;; many pairs it lies within, from 0, or NIL for a closing one that nothing
;; opens; and for a closing one where the one is that opens it. That place
;; is (tag . index), with the TAG and the index of the call that went
;; through the opening one: a line of a text, or whatever else tells one
;; piece from another. The state after the last character comes back.
;;
;; TINTED, when there is one, is called for every piece of TEXT that is of
;; a kind (*TINTS*), with three arguments: the index where the piece begins,
;; the index after its end, and the kind. A string and a comment that go on
;; from STATE, or go on after TEXT, are pieces as far as TEXT has them. A
;; name is one piece, so a name that TEXT has only a part of is of no kind:
;; a text is gone through a line at a time, and no name is in two lines.
;; Two pieces of one kind that touch come as one.
;;
;; START, when it is given, is where in TEXT to begin, and STATE is what is
;; known at that place: the characters before START are passed over, and the
;; indexes that FUNCTION is given and that the opening parentheses keep are of
;; TEXT all the same. It is how a line that grows a character at a time is
;; gone on with from where it was before, in place of scanning the whole of it
;; again (lisp/terminal.lisp, issue #164). START is not meant with TINTED.
(defun scan (text state tag function &optional tinted (start 0))
  (let* ((live *live*)         ; whether a character means what *READTABLE* says, not the standard (issue #612)
         (mode (and state (state-mode state)))
         (pending (and state (state-pending state)))
         (opens (and state (state-opens state)))
         (level (length opens))
         (kind nil) (from 0)   ; for TINTED: the kind of the piece that is under way, and where it began;
         (name nil) (word nil) ;   where the name began that is under way, and what it may be: :KEYWORD or :HEAD;
         (opened nil)          ;   the character before was an opening parenthesis that a name can follow;
         (quoted nil))         ;   and the character before was a quote
    (do ((i start (1+ i))) ((>= i (length text)))
      ;; W is the standard character whose work C does under the readtable, C
      ;; itself for the standard readtable, and NIL for a program's own macro
      ;; character, whose reading stays unknown (issue #612).
      (let* ((c (char text i)) (before mode) (begun pending) (held opens)
             (w (if live (work-of c) c)))
        (cond ((eq pending :escape)     ; the character after a backslash is taken as it is,
               (setq pending nil)
               (unless (or (eq mode :string) (eq mode :bars))
                 (setq mode :token)))
              ((eq pending :char)       ; and so is the one after #\, which a name may follow
               (setq pending nil
                     mode :token))
              ((integerp mode)          ; in a #| |# comment, which can hold others
               (cond ((and (eq pending :bar) (eql w #\#))
                      (setq pending nil
                            mode (if (= mode 1) nil (1- mode))))
                     ((and (eq pending :sharp) (eql w #\|))
                      (setq pending nil
                            mode (1+ mode)))
                     ((eql w #\|) (setq pending :bar))
                     ((eql w #\#) (setq pending :sharp))
                     (t (setq pending nil))))
              ((eq mode :string)
               (cond ((eql w #\") (setq mode nil))
                     ((eql w #\\) (setq pending :escape))))
              ((eq mode :bars)
               (cond ((eql w #\|) (setq mode :token))
                     ((eql w #\\) (setq pending :escape))))
              ((eq mode :comment)
               (when (char= c #\Newline)
                 (setq mode nil)))
              ((and (eq pending :sharp) (not (eql w #\()))
               ;; What a # means is for the character after it to say, which
               ;; is no more than that then, with a number between the two
               ;; at most: #\ and #| are the two that matter here, and the
               ;; parenthesis of #( is one like any other.
               (cond ((eql w #\\) (setq pending :char))
                     ((eql w #\|)
                      (setq pending nil
                            mode 1))
                     ((<= 48 (char-code c) 57))
                     (t (setq pending nil))))
              (t
               (setq pending nil)
               (cond ((and live (null w))   ; a macro character of the program's own: its reading stays unknown
                      (setq mode nil))
                     ((eql w #\()
                      (when function
                        (funcall function i level nil))
                      (setq opens (cons (cons tag i) opens)
                            level (1+ level)
                            mode nil))
                     ((eql w #\))
                      (cond (opens
                             (setq level (1- level))
                             (when function
                               (funcall function i level (car opens)))
                             (setq opens (cdr opens)))
                            (function
                             (funcall function i nil nil)))
                      (setq mode nil))
                     ((eql w #\") (setq mode :string))
                     ((eql w #\;) (setq mode :comment))
                     ((eql w #\|) (setq mode :bars))
                     ((eql w #\\) (setq pending :escape))
                     ((eql w #\#)     ; which means something only where a thing begins
                      (unless mode
                        (setq pending :sharp)))
                     ((or (char= c #\Space) (char= c #\Newline) (char= c #\') (char= c #\`) (char= c #\,)
                          (char= c #\Tab) (char= c #\Return) (char= c #\Page))
                      (setq mode nil))
                     (t (setq mode :token)))))
        (when tinted
          ;; A name that ends before this character: the first thing of a list is a :FORM by its name.
          (when (and name (not (or (eq mode :token) (eq mode :bars))))
            (when (and (eq word :head) (body-after (bare-name text name i)))
              (funcall tinted name i :form))
            (setq name nil
                  word nil))
          ;; A name that begins with this character, and with nothing before it that changes what it is.
          (when (and (null before) (null begun) (eq mode :token))
            (setq name i
                  word (cond ((char= c #\:) :keyword)
                             (opened :head))))
          ;; The kind of this character, and the piece that it belongs to.
          (let ((now (cond ((or (eq before :string) (eq mode :string)) :string)
                           ((or (eq mode :comment) (integerp mode) (integerp before)
                                (and (eq before :comment) (not (char= c #\Newline))))
                            :comment)
                           ((and name (eq word :keyword)) :keyword))))
            (unless (eq now kind)
              (when kind
                (funcall tinted from i kind))
              (setq kind now
                    ;; the # of a #| that begins a comment was the character before
                    from (if (and (integerp mode) (null before) (> i 0)) (1- i) i))))
          (setq opened (and (consp opens) (eq (cdr opens) held) (not quoted) (not (eq begun :sharp)))
                quoted (and (char= c #\') (null begun) (or (null before) (eq before :token)))))))
    (when tinted
      ;; A name that goes on after TEXT, between two bars or after a backslash, is no form yet.
      (when (and name (eq word :head) (eq mode :token) (null pending) (body-after (bare-name text name (length text))))
        (funcall tinted name (length text) :form))
      (when kind
        (funcall tinted from (length text) kind)))
    (if (and state (eq mode (state-mode state)) (eq pending (state-pending state)) (eq opens (state-opens state)))
        state
        (and (or mode pending opens)
             (make-state :mode mode :pending pending :opens opens)))))

(defvar *newline* (string #\Newline))

;; The state at the start of the line after the one that STATE is at the
;; end of: for a text that is kept as its lines, which have no ends in them.
(defun next-line (state)
  (and state
       (scan *newline* state nil nil)))

;;; How far in a line begins
;;;
;;; A line that goes on inside a form begins where the convention has it,
;;; which goes by what the form is: by the name that it begins with. The
;;; form is the one whose opening parenthesis is the last that is still
;;; open where the line begins, and COLUMN below is where that parenthesis
;;; stands in its line.
;;;
;;; - A form with a body, `(let ((a 1)) ...)`: the things that come before
;;;   the body, as many as *INDENTS* says for the name, begin 4 columns in
;;;   from the parenthesis, and the forms of the body 2.
;;; - A call of anything else, `(list a b)`: under the first argument, when
;;;   that follows the name in its line, and otherwise 1 column in, under
;;;   the name.
;;; - A list that begins with no name, `((a 1) (b 2))`, `'(a b)`, `(1 2 3)`,
;;;   `(:key value)`: under its first thing.
;;;
;;; Nothing is read: the text is gone through as SCAN goes through it, for
;;; where the things of a form begin.

;; The names whose forms have a body, each with how many things come
;; between the name and the body: (name . count), the name in small
;; letters and without a package. A name that is not here and begins with
;; "def", "with-" or "do-" has one thing before its body. COND and LOOP
;; are no such forms: what follows either in its line is where the next
;; line begins, and with nothing there the next line begins 2 columns in.
(defvar *indents*
  '(("lambda" . 1) ("let" . 1) ("let*" . 1) ("flet" . 1) ("labels" . 1) ("macrolet" . 1) ("symbol-macrolet" . 1)
    ("when" . 1) ("unless" . 1) ("case" . 1) ("ecase" . 1) ("ccase" . 1) ("typecase" . 1) ("etypecase" . 1)
    ("ctypecase" . 1) ("do" . 2) ("do*" . 2) ("dolist" . 1) ("dotimes" . 1) ("block" . 1) ("catch" . 1)
    ("eval-when" . 1) ("progn" . 0) ("prog1" . 1) ("prog2" . 2) ("tagbody" . 0) ("locally" . 0) ("progv" . 2)
    ("multiple-value-bind" . 2) ("multiple-value-prog1" . 1) ("destructuring-bind" . 2) ("unwind-protect" . 1)
    ("handler-case" . 1) ("handler-bind" . 1) ("restart-case" . 1) ("restart-bind" . 1) ("return-from" . 1)
    ("defun" . 2) ("defmacro" . 2) ("defmethod" . 2) ("defgeneric" . 2) ("deftype" . 2) ("defsetf" . 2)
    ("defclass" . 2) ("define-condition" . 2) ("with-slots" . 2) ("with-accessors" . 2) ("ignore-errors" . 0)
    ("print-unreadable-object" . 1) ("prog" . 1) ("prog*" . 1)))

(defun blank-p (c)
  (or (char= c #\Space) (char= c #\Newline) (char= c #\Tab) (char= c #\Return) (char= c #\Page)))

;; Where the line ends that the character at AT is in: the index of its
;; new line, or END.
(defun line-end (text at end)
  (loop
    (when (or (>= at end) (char= (char text at) #\Newline))
      (return at))
    (setq at (1+ at))))

;; Where a #| |# comment ends whose first two characters are before AT:
;; the index after it, or END. Such a comment can hold others.
(defun comment-end (text at end)
  (let ((depth 1))
    (loop
      (when (>= (1+ at) end)
        (return end))
      (let ((c (char text at)) (next (char text (1+ at))))
        (cond ((and (char= c #\|) (char= next #\#))
               (setq depth (1- depth)
                     at (+ at 2))
               (when (zerop depth)
                 (return at)))
              ((and (char= c #\#) (char= next #\|))
               (setq depth (1+ depth)
                     at (+ at 2)))
              (t (setq at (1+ at))))))))

;; Where what MARK encloses ends, a string or a |name| whose first mark is
;; before AT: the index after the mark that closes it, or END. The
;; character after a backslash is taken as it is.
(defun enclosed-end (text at end mark)
  (loop
    (when (>= at end)
      (return end))
    (let ((c (char text at)))
      (cond ((char= c #\\) (setq at (+ at 2)))
            ((char= c mark) (return (1+ at)))
            (t (setq at (1+ at)))))))

;; Is CHARACTER a part of a word? A word is what Lisp reads as one name
;; or one number: the characters between blanks, parentheses, quotes, a
;; comma and the semicolon of a comment.
(defun in-word-p (character)
  (not (or (char= character #\Space) (char= character #\Tab) (char= character #\() (char= character #\))
           (char= character #\") (char= character #\') (char= character #\`) (char= character #\,)
           (char= character #\;))))

;; The word of TEXT that the character at INDEX is in, for a double click
;; (Julio's issue #158): two values, the index where the word starts and
;; the index after its end. A character that is no part of a word is a
;; word by itself.
(defun word (text index)
  (let ((from index) (to (1+ index)))
    (when (in-word-p (char text index))
      (loop
        (unless (and (> from 0) (in-word-p (char text (1- from))))
          (return))
        (setq from (1- from)))
      (loop
        (unless (and (< to (length text)) (in-word-p (char text to)))
          (return))
        (setq to (1+ to))))
    (values from to)))

;; Where the thing ends that begins at AT, which is no blank and not the
;; start of a comment: the index after it, END at the most. A thing is a
;; name or a number, a string, or a list with all that is in it, and what
;; stands before one of those to quote it is part of it.
(defun thing-end (text at end)
  (let ((depth 0) (named nil) (live *live*))
    (flet ((work (index) (if live (work-of (char text index)) (char text index))))  ; issue #612
      (loop
        (when (>= at end)
          (return end))
        (let ((c (char text at)) (w (if live (work-of (char text at)) (char text at))))
          (cond ((eql w #\\)
                 (setq at (+ at 2)
                       named t))
                ((eql w #\")
                 (when (and named (zerop depth))
                   (return at))
                 (setq at (enclosed-end text (1+ at) end #\"))
                 (when (zerop depth)
                   (return at)))
                ((eql w #\|)
                 (setq at (enclosed-end text (1+ at) end #\|)
                       named t))
                ((eql w #\;)
                 (when (zerop depth)
                   (return at))
                 (setq at (line-end text at end)))
                ((eql w #\()
                 (when (and named (zerop depth))
                   (return at))
                 (setq depth (1+ depth)
                       at (1+ at)))
                ((eql w #\))
                 (when (zerop depth)
                   (return at))
                 (setq depth (1- depth)
                       at (1+ at))
                 (when (zerop depth)
                   (return at)))
                ((blank-p c)
                 (when (zerop depth)
                   (return at))
                 (setq at (1+ at)))
                ((plusp depth)
                 ;; Inside a list only what hides a parenthesis matters.
                 (cond ((and (eql w #\#) (< (1+ at) end) (eql (work (1+ at)) #\|))
                        (setq at (comment-end text (+ at 2) end)))
                       ((and (eql w #\#) (< (1+ at) end) (eql (work (1+ at)) #\\))
                        (setq at (+ at 3)))
                       (t (setq at (1+ at)))))
                ((and (not named) (or (char= c #\') (char= c #\`) (char= c #\,) (char= c #\@)))
                 (setq at (1+ at)))
                ((and (not named) (eql w #\#) (< (1+ at) end)
                      (or (eql (work (1+ at)) #\') (eql (work (1+ at)) #\()))
                 (setq at (1+ at)))
                ((and (eql w #\#) (< (1+ at) end) (eql (work (1+ at)) #\\))
                 (setq at (+ at 3)
                       named t))
                (t
                 (setq at (1+ at)
                       named t))))))))

;; Where the things begin that TEXT has from START to END, which is inside
;; a list, behind its opening parenthesis: their indices, in order, and no
;; more of them than LIMIT. Blanks and comments are between them. A form
;; can be hundreds of lines, and how its next line begins is a matter of
;; its first few things.
(defun things (text start end limit)
  (let ((found nil) (at start) (count 0) (live *live*))
    (flet ((work (index) (if live (work-of (char text index)) (char text index))))  ; issue #612
      (loop
        (loop
          (cond ((>= at end) (return))
                ((blank-p (char text at)) (setq at (1+ at)))
                ((eql (work at) #\;) (setq at (line-end text at end)))
                ((and (eql (work at) #\#) (< (1+ at) end) (eql (work (1+ at)) #\|))
                 (setq at (comment-end text (+ at 2) end)))
                (t (return))))
        (when (or (>= at end) (eql (work at) #\)) (= count limit))
          (return (reverse found)))
        (setq found (cons at found)
              count (1+ count)
              at (max (1+ at) (thing-end text at end)))))))

;; How many characters of its line stand before the one at INDEX.
(defun column-of (text index)
  (let ((at index))
    (loop
      (when (or (zerop at) (char= (char text (1- at)) #\Newline))
        (return (- index at)))
      (setq at (1- at)))))

;; Are the two characters in one line?
(defun same-line-p (text from to)
  (= (line-end text from to) to))

;; Is what begins at START and ends before END a number, as far as that
;; matters here: digits, with a sign before them and a point or a stroke
;; among them at the most. 1+ is none.
(defun number-p (text start end)
  (let ((digits 0))
    (do ((at start (1+ at)))
        ((= at end) (plusp digits))
      (let ((c (char text at)))
        (cond ((<= 48 (char-code c) 57) (setq digits (1+ digits)))
              ((and (= at start) (or (char= c #\+) (char= c #\-))))
              ((and (plusp digits) (< (1+ at) end) (or (char= c #\.) (char= c #\/))))
              ((and (plusp digits) (= (1+ at) end) (char= c #\.)))
              (t (return nil)))))))

;; The name that the list begins with whose opening parenthesis is at
;; OPEN, in small letters and without its package; or NIL when it begins
;; with no name: with a blank, a list, a string, a number, a keyword or
;; something that is quoted, or when the list is quoted itself or is the
;; vector of #( ). THINGS are where its things begin.
(defun operator (text open things end)
  (let ((first (car things)))
    (and first (= first (1+ open))
         (not (and (plusp open) (char= (char text (1- open)) #\')
                   (not (and (> open 1) (char= (char text (- open 2)) #\#)))))
         (not (and (plusp open) (char= (char text (1- open)) #\#)))
         (let ((c (char text first)) (after (thing-end text first end)))
           (and (not (member c '(#\( #\" #\' #\` #\, #\# #\: #\; #\))))
                (not (number-p text first after))
                (let ((start first))
                  (do ((at first (1+ at)))
                      ((= at after))
                    (when (char= (char text at) #\:)
                      (setq start (1+ at))))
                  (and (< start after)
                       (string-downcase (subseq text start after)))))))))

;; The name that the characters of TEXT from START to before END spell, in
;; small letters and without its package.
(defun bare-name (text start end)
  (let ((from start))
    (do ((at start (1+ at)))
        ((= at end))
      (when (char= (char text at) #\:)
        (setq from (1+ at))))
    (string-downcase (subseq text from end))))

;; How many things come before the body of a form that begins with NAME,
;; or NIL when it is a form without a body.
(defun body-after (name)
  (let ((known (assoc name *indents* :test #'string=)))
    (cond (known (and (integerp (cdr known)) (>= (cdr known) 0) (cdr known)))
          ((and (> (length name) 3) (string= "def" (subseq name 0 3))) 1)
          ((and (> (length name) 5) (string= "with-" (subseq name 0 5))) 1)
          ((and (> (length name) 3) (string= "do-" (subseq name 0 3))) 1))))

;; How far in the next line begins inside the list whose opening
;; parenthesis is at OPEN, in a TEXT that ends where that line is to begin.
;; LOCAL says that the list defines a function of FLET, LABELS or MACROLET:
;; its name, its parameters, and then a body.
(defun indentation-in (text open local)
  (let* ((end (length text))
         (column (column-of text open))
         (name (operator text open (things text (1+ open) end 1) end))
         (count (cond (local 1)
                      (name (body-after name))))
         ;; The name, what comes before the body, and one thing more.
         (things (things text (1+ open) end (+ 2 (or count 0))))
         (rest (cdr things)))
    (cond ((and (null name) (not local))
           ;; A list of things: under the first, when that is in the line of the parenthesis.
           (if (and things (same-line-p text open (car things)))
               (column-of text (car things))
               (1+ column)))
          (count
           (+ column (if (< (length rest) count) 4 2)))
          ((and rest (same-line-p text open (car rest)))
           (column-of text (car rest)))
          ((or (string= name "cond") (string= name "loop"))
           (+ column 2))
          (t (1+ column)))))

;; How many opening parentheses are not closed where STATE is.
(defun depth (state)
  (if state (length (state-opens state)) 0))

;; How many blanks the line begins with that comes after the place of
;; STATE, which is inside a form there: where the convention has it begin.
;; NIL when no form is open at that place, and when the line begins inside
;; a string, a |name| or a #| |# comment, where a blank is part of what is
;; written. TEXT-FROM is a function of the tag of an opening parenthesis
;; (SCAN): it gives the text from the start of what that tag stands for,
;; the line of the parenthesis or the piece that it was gone through in, up
;; to the place of STATE, with a new line between two lines. The second
;; value is the place of the opening parenthesis that the blanks were
;; counted from, (tag . index), which is in the line that they are counted
;; in: whoever shows that line somewhere else than the text has it, behind
;; a prompt, has the new line begin as much further in.
(defun indentation (state text-from)
  (let ((state (next-line state)))
    (when (and state (state-opens state) (null (state-mode state)) (null (state-pending state)))
      (let* ((opens (state-opens state))
             (open (car opens))
             (above (caddr opens))
             ;; A function of FLET, LABELS or MACROLET: the list that the form's first thing has it in.
             (local (and above
                         (let* ((text (funcall text-from (car above)))
                                (things (things text (1+ (cdr above)) (length text) 3))
                                (name (operator text (cdr above) things (length text))))
                           ;; The list between the two is still open, so it is the last thing that the
                           ;; form has: the functions, when it is the first after the name.
                           (and name (member name '("flet" "labels" "macrolet") :test #'string=)
                                (cdr things) (null (cddr things)))))))
        (values (indentation-in (funcall text-from (car open)) (cdr open) local) open)))))

;; Where the guides are in a line that begins at the place of STATE: the
;; columns of the opening parentheses that are still open there, the
;; outermost first, each as PLACE-COLUMN says it, a function of the place
;; of one, (tag . index), which may say NIL for one that has no column. A
;; guide is drawn in a line as far as the line begins with blanks.
(defun guides (state place-column)
  (let ((columns nil))
    (dolist (open (and state (state-opens state)) columns)
      (let ((column (funcall place-column open)))
        (when column
          (setq columns (cons column (remove column columns))))))))
