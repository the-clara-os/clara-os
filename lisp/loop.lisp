;;;; loop.lisp: LOOP with its keywords
;;;;
;;;; A LOOP whose forms are all lists is the plain one, a body that is
;;;; repeated until a RETURN, and lisp/boot.lisp does it. One with a word
;;;; among its forms comes here whole (LOOP in lisp/boot.lisp,
;;;; CLARA:PROVIDE-LOOP), and EXPAND makes the form that it stands for, of
;;;; BLOCK, LET, TAGBODY and SETQ. A word is known by its name, in whatever
;;;; package it was read.
;;;;
;;;; What a LOOP is made of here:
;;;;
;;;;   named NAME                       the name of its block, first of all
;;;;   with VAR = FORM and VAR = FORM   variables
;;;;   for VAR from A to B by C         numbers: FROM UPFROM DOWNFROM, TO UPTO
;;;;                                    DOWNTO BELOW ABOVE, BY, in any order
;;;;   for VAR in LIST by FUNCTION      the elements of a list
;;;;   for VAR on LIST by FUNCTION      what is left of a list
;;;;   for VAR across VECTOR            the elements of a vector or a string
;;;;   for VAR = FORM then FORM         a value for every round
;;;;   for VAR being the hash-keys of TABLE using (hash-value VAR)
;;;;                                    and HASH-VALUES with HASH-KEY
;;;;   for VAR being the symbols of PACKAGE
;;;;                                    and PRESENT-SYMBOLS, EXTERNAL-SYMBOLS
;;;;   repeat N                         so many rounds
;;;;   do FORM...                       forms
;;;;   collect FORM into VAR            and APPEND NCONC SUM COUNT MAXIMIZE
;;;;                                    MINIMIZE, each with INTO or without
;;;;   when TEST clause and clause else clause end
;;;;                                    and IF and UNLESS; IT is the test's value
;;;;   while TEST, until TEST           the end of the loop
;;;;   always TEST, never TEST, thereis TEST
;;;;   return FORM
;;;;   initially FORM..., finally FORM...
;;;;
;;;; AS is FOR, and the words that end in -ING are the ones without it. A
;;;; variable can be a list of variables, which takes a list apart, and
;;;; NIL in it takes nothing. A type after a variable, OF-TYPE and what
;;;; follows it or FIXNUM and its like, is read and not held.
;;;;
;;;; What is not here: the clauses that the standard has taken out again.
;;;;
;;;; The form that comes of it:
;;;;
;;;;   (block NAME
;;;;     (let (what is gathered)
;;;;       (let (the variables of the first FOR or WITH)
;;;;         (let (those of the next) ...
;;;;           (tagbody
;;;;              INITIALLY
;;;;              the first round's values and tests, a FOR after the other
;;;;              (go body)
;;;;            next
;;;;              the values and tests of every later round
;;;;            body
;;;;              the clauses
;;;;              (go next)
;;;;            end
;;;;              FINALLY
;;;;              (return-from NAME what was gathered))))))
;;;;
;;;; This file loads under SBCL as well, where the tests hold what such a
;;;; form gives against what SBCL's own LOOP gives.

(defpackage "CLARA.LOOP"
  (:use "COMMON-LISP"))
(in-package "CLARA.LOOP")

;;; One LOOP, while it is read

(defvar *rest* nil)      ; what is left of its forms
(defvar *name* nil)      ; the name of its block
(defvar *groups* nil)    ; the variables: lists of (variable value), each a LET of its own, the innermost first
(defvar *gathered* nil)  ; (name variable tail kind) for whatever gathers, name being NIL without an INTO
(defvar *initially* nil)
(defvar *first* nil)     ; the values and the tests of the first round
(defvar *step* nil)      ; and of every later one
(defvar *body* nil)
(defvar *finally* nil)
(defvar *result* nil)    ; a list of the form whose value the loop gives when it comes to its end, or NIL
(defvar *it* nil)        ; the variable that holds the value of the test of a WHEN, inside its first clause
(defvar *it-used* nil)
(defvar *sets* nil)      ; of the FOR that is being read: its first round, and
(defvar *steps* nil)     ; the later ones; (:set variable form) for a value that is given with the others' at once

;; Is a form the word of one of those names?
(defun word (form names)
  (and form (symbolp form) (member (symbol-name form) names :test #'string=) t))

(defun next-is (&rest names)
  (and *rest* (word (car *rest*) names)))

(defun take (&rest names)
  (when (and *rest* (word (car *rest*) names))
    (setq *rest* (cdr *rest*))
    t))

(defun next ()
  (if (null *rest*)
      (error "LOOP: a form is missing at the end"))
  (let ((form (car *rest*)))
    (setq *rest* (cdr *rest*))
    form))

;; The forms after DO, INITIALLY or FINALLY: as far as the next word.
(defun forms ()
  (let ((forms nil))
    (loop
      (unless (and *rest* (consp (car *rest*)))
        (return (reverse forms)))
      (setq forms (cons (next) forms)))))

;;; Variables

(defun add-variable (variable value)
  (setq *groups* (cons (append (car *groups*) (list (list variable value))) (cdr *groups*))))

(defun hidden (value)
  (let ((variable (gensym)))
    (add-variable variable value)
    variable))

;; A variable that is a list of variables: the names in it.
(defun names-in (pattern)
  (cond ((null pattern) nil)
        ((symbolp pattern) (list pattern))
        ((consp pattern) (append (names-in (car pattern)) (names-in (cdr pattern))))
        (t (error "LOOP: ~S is no variable" pattern))))

;; What each of those names gets of a form's value: variable, form, ...
(defun parts-of (pattern form)
  (cond ((null pattern) nil)
        ((symbolp pattern) (list pattern form))
        (t (append (parts-of (car pattern) `(car ,form))
                   (parts-of (cdr pattern) `(cdr ,form))))))

(defun declare-variable (pattern value)
  (if (and pattern (symbolp pattern))
      (add-variable pattern value)
      (dolist (name (names-in pattern))
        (add-variable name nil))))

;; The form that gives a variable a value, or the variables of a list
;; theirs.
(defun set-to (pattern form)
  (cond ((null pattern) form)
        ((symbolp pattern) `(setq ,pattern ,form))
        (t (let ((whole (gensym)))
             `(let ((,whole ,form))
                (setq ,@(parts-of pattern whole)))))))

;; A type after a variable, which is read and not held.
(defun pass-type ()
  (cond ((take "OF-TYPE") (next))
        ((next-is "FIXNUM" "FLOAT" "INTEGER" "NUMBER" "REAL" "SINGLE-FLOAT" "DOUBLE-FLOAT")
         (next))))

;;; FOR

(defun first-round (form)
  (setq *sets* (append *sets* (list form))))

(defun later-round (form)
  (setq *steps* (append *steps* (list form))))

(defun leave-when (test)
  `(if ,test (go end)))

;; for VAR from A to B by C
(defun for-numbers (variable)
  (let ((from nil) (limit nil) (by 1) (down nil) (inclusive t) (limited nil))
    (unless (and variable (symbolp variable))
      (error "LOOP: ~S cannot count" variable))
    (flet ((kept (form) (if (numberp form) form (hidden form))))
      (loop
        (cond ((take "FROM" "UPFROM") (setq from t) (add-variable variable (next)))
              ((take "DOWNFROM") (setq from t down t) (add-variable variable (next)))
              ((take "TO" "UPTO") (setq limited t limit (kept (next))))
              ((take "DOWNTO") (setq limited t down t limit (kept (next))))
              ((take "BELOW") (setq limited t inclusive nil limit (kept (next))))
              ((take "ABOVE") (setq limited t inclusive nil down t limit (kept (next))))
              ((take "BY") (setq by (kept (next))))
              (t (return)))))
    (unless from
      (if down
          (error "LOOP: ~S counts down, and from nowhere" variable))
      (add-variable variable 0))
    (let ((test (if limited
                    (leave-when (list (if down (if inclusive '< '<=) (if inclusive '> '>=)) variable limit)))))
      (if test (first-round test))
      (later-round (list :set variable (list (if down '- '+) variable by)))
      (if test (later-round test)))))

;; for VAR in LIST by FUNCTION, and ON
(defun for-list (variable on)
  (let* ((own (and on variable (symbolp variable)))
         (list (if own
                   (progn (add-variable variable (next)) variable)
                   (hidden (next))))
         (by (if (take "BY") (hidden (next))))
         (test (leave-when `(atom ,list)))
         (value (unless own (set-to variable (if on list `(car ,list))))))
    (unless own
      (declare-variable variable nil))
    (first-round test)
    (if value (first-round value))
    (later-round `(setq ,list ,(if by `(funcall ,by ,list) `(cdr ,list))))
    (later-round test)
    (if value (later-round value))))

;; for VAR across VECTOR
(defun for-across (variable)
  (let* ((vector (hidden (next))) (index (hidden 0)) (length (hidden 0))
         (test (leave-when `(>= ,index ,length)))
         (value (set-to variable `(aref ,vector ,index))))
    (declare-variable variable nil)
    (first-round `(setq ,length (length ,vector)))
    (first-round test)
    (first-round value)
    (later-round `(setq ,index (1+ ,index)))
    (later-round test)
    (later-round value)))

;; for VAR = FORM then FORM
(defun for-equals (variable)
  (let* ((form (next)) (then (if (take "THEN") (next) form)))
    (declare-variable variable nil)
    (cond ((and variable (symbolp variable))
           (first-round (list :set variable form))
           (later-round (list :set variable then)))
          (t
           (first-round (set-to variable form))
           (later-round (set-to variable then))))))

;; The pairs of a hash table, (key . value), in a list.
(defun pairs (table)
  (let ((pairs nil))
    (maphash (lambda (key value) (setq pairs (cons (cons key value) pairs))) table)
    pairs))

;; The symbols of a package, in a list: the ones that can be had there by
;; their names (:ALL), the package's own (:PRESENT), or the ones that it
;; offers (:EXTERNAL).
(defun symbols (package kind)
  (let ((symbols nil))
    (cond ((eq kind :external)
           (do-external-symbols (symbol package) (setq symbols (cons symbol symbols))))
          ((eq kind :present)
           (with-package-iterator (following package :internal :external)
             (do () (nil)
               (multiple-value-bind (more symbol) (following)
                 (if more
                     (setq symbols (cons symbol symbols))
                     (return))))))
          (t (do-symbols (symbol package) (setq symbols (cons symbol symbols)))))
    symbols))

;; for VAR being the symbols of PACKAGE, and PRESENT-SYMBOLS and
;; EXTERNAL-SYMBOLS: of the current package when none is named
(defun for-symbols (variable kind)
  (let* ((symbols (hidden `(symbols ,(if (take "OF" "IN") (next) '*package*) ,kind)))
         (test (leave-when `(null ,symbols)))
         (value (set-to variable `(car ,symbols))))
    (declare-variable variable nil)
    (first-round test)
    (if value (first-round value))
    (later-round `(setq ,symbols (cdr ,symbols)))
    (later-round test)
    (if value (later-round value))))

;; for VAR being the hash-keys of TABLE using (hash-value VAR), or the
;; symbols of a package
(defun for-being (variable)
  (take "THE" "EACH")
  (cond ((take "SYMBOL" "SYMBOLS") (for-symbols variable :all))
        ((take "PRESENT-SYMBOL" "PRESENT-SYMBOLS") (for-symbols variable :present))
        ((take "EXTERNAL-SYMBOL" "EXTERNAL-SYMBOLS") (for-symbols variable :external))
        (t (for-table variable))))

(defun for-table (variable)
  (let ((keys (take "HASH-KEY" "HASH-KEYS")))
    (unless (or keys (take "HASH-VALUE" "HASH-VALUES"))
      (error "LOOP goes through the HASH-KEYS or the HASH-VALUES of a table, or through the SYMBOLS, the PRESENT-SYMBOLS or the EXTERNAL-SYMBOLS of a package, and not through ~S"
             (car *rest*)))
    (unless (take "OF" "IN")
      (error "LOOP: OF is missing before the table"))
    (let* ((pairs (hidden `(pairs ,(next))))
           (other (if (take "USING") (cadr (next))))
           (test (leave-when `(null ,pairs)))
           (values (list (set-to variable (if keys `(car (car ,pairs)) `(cdr (car ,pairs))))
                         (set-to other (if keys `(cdr (car ,pairs)) `(car (car ,pairs)))))))
      (declare-variable variable nil)
      (if other (declare-variable other nil))
      (first-round test)
      (later-round `(setq ,pairs (cdr ,pairs)))
      (later-round test)
      (dolist (value values)
        (first-round value)
        (later-round value)))))

(defun for-clause ()
  (let ((variable (next)))
    (pass-type)
    (cond ((next-is "FROM" "UPFROM" "DOWNFROM" "TO" "UPTO" "DOWNTO" "BELOW" "ABOVE" "BY") (for-numbers variable))
          ((take "IN") (for-list variable nil))
          ((take "ON") (for-list variable t))
          ((take "ACROSS") (for-across variable))
          ((take "=") (for-equals variable))
          ((take "BEING") (for-being variable))
          (t (error "LOOP does not know what comes after the variable ~S: ~S" variable (car *rest*))))))

;; The forms of a round: the values that are given at once first, all of
;; them made before any variable has its new one, and the rest in order.
(defun settled (items)
  (let ((sets nil) (forms nil))
    (dolist (item items)
      (if (and (consp item) (eq (car item) :set))
          (setq sets (append sets (cdr item)))
          (setq forms (cons item forms))))
    (if sets
        (cons (cons (if (cddr sets) 'psetq 'setq) sets) (reverse forms))
        (reverse forms))))

;; A FOR, and the ones that an AND joins to it, which get their values
;; together.
(defun for-group ()
  (setq *groups* (cons nil *groups*))
  (let ((*sets* nil) (*steps* nil))
    (for-clause)
    (loop
      (unless (take "AND") (return))
      (take "FOR" "AS")
      (for-clause))
    (setq *first* (append *first* (settled *sets*))
          *step* (append *step* (settled *steps*)))))

(defun repeat-clause ()
  (setq *groups* (cons nil *groups*))
  (let* ((count (hidden (next))) (test (leave-when `(<= ,count 0))))
    (setq *first* (append *first* (list test))
          *step* (append *step* (list `(setq ,count (1- ,count)) test)))))

;; with VAR = FORM and VAR = FORM
(defun with-clause ()
  (setq *groups* (cons nil *groups*))
  (loop
    (let ((variable (next)) (value nil))
      (pass-type)
      (if (take "=") (setq value (next)))
      (if (and variable (symbolp variable))
          (add-variable variable value)
          (let ((whole (hidden value)))
            (setq *groups* (cons nil *groups*))
            (do ((parts (parts-of variable whole) (cddr parts))) ((null parts))
              (add-variable (car parts) (cadr parts))))))
    (unless (take "AND") (return))))

;;; The clauses of the body

(defun it-or (form)
  (cond ((and *it* (word form '("IT"))) (setq *it-used* t) *it*)
        (t form)))

;; What gathers, and where: a variable for what is gathered, which is the
;; loop's value unless an INTO names it, and for a list the last cons of it.
(defun gathering (name kind)
  (let ((known (assoc name *gathered*)))
    (cond ((null known)
           (setq known (list name (or name (gensym)) (gensym) kind)
                 *gathered* (cons known *gathered*))
           (unless name
             (if *result*
                 (error "LOOP: two clauses give the loop its value"))
             (setq *result* (list (cadr known)))))
          ((not (eq (cadddr known) kind))
           (error "LOOP: ~A cannot be gathered in two ways" (or name "the value"))))
    known))

(defun gather (what)
  (let* ((form (it-or (next)))
         (into (if (take "INTO") (next)))
         (kind (cond ((member what '(collect append nconc)) 'list)
                     ((member what '(sum count)) 'number)
                     (t what)))
         (known (gathering into kind))
         (variable (cadr known)) (tail (caddr known)) (new (gensym)))
    (pass-type)
    (case what
      (collect `(let ((,new (list ,form)))
                  (if ,tail (rplacd ,tail ,new) (setq ,variable ,new))
                  (setq ,tail ,new)))
      ((append nconc) `(let ((,new ,(if (eq what 'append) `(copy-list ,form) form)))
                         (when ,new
                           (if ,tail (rplacd ,tail ,new) (setq ,variable ,new))
                           (setq ,tail (last ,new)))))
      (sum `(setq ,variable (+ ,variable ,form)))
      (count `(if ,form (setq ,variable (1+ ,variable))))
      (t `(let ((,new ,form))
            (if (or (null ,tail) (,(if (eq what 'maximize) '> '<) ,new ,variable))
                (setq ,variable ,new ,tail t)))))))

(defun conditional (negate)
  (let* ((test (next)) (it (gensym)) (used nil)
         (then (let ((*it* it) (*it-used* nil))
                 (prog1 (clauses) (setq used *it-used*))))
         (else (if (take "ELSE") (clauses))))
    (take "END")
    (if negate (setq test `(not ,test)))
    (if used
        `(let ((,it ,test)) (if ,it (progn ,@then) (progn ,@else)))
        `(if ,test (progn ,@then) (progn ,@else)))))

(defun always (value)
  (unless *result*
    (setq *result* (list value))))

;; One clause, as the forms that it comes to.
(defun clause ()
  (let ((form (next)))
    (cond ((word form '("DO" "DOING")) (forms))
          ((word form '("COLLECT" "COLLECTING")) (list (gather 'collect)))
          ((word form '("APPEND" "APPENDING")) (list (gather 'append)))
          ((word form '("NCONC" "NCONCING")) (list (gather 'nconc)))
          ((word form '("SUM" "SUMMING")) (list (gather 'sum)))
          ((word form '("COUNT" "COUNTING")) (list (gather 'count)))
          ((word form '("MAXIMIZE" "MAXIMIZING")) (list (gather 'maximize)))
          ((word form '("MINIMIZE" "MINIMIZING")) (list (gather 'minimize)))
          ((word form '("WHEN" "IF")) (list (conditional nil)))
          ((word form '("UNLESS")) (list (conditional t)))
          ((word form '("WHILE")) (list `(if (not ,(next)) (go end))))
          ((word form '("UNTIL")) (list (leave-when (next))))
          ((word form '("ALWAYS")) (always t) (list `(if (not ,(next)) (return-from ,*name* nil))))
          ((word form '("NEVER")) (always t) (list `(if ,(next) (return-from ,*name* nil))))
          ((word form '("THEREIS"))
           (let ((value (gensym)))
             (list `(let ((,value ,(next))) (if ,value (return-from ,*name* ,value))))))
          ((word form '("RETURN")) (list `(return-from ,*name* ,(it-or (next)))))
          (t (error "LOOP does not know ~S" form)))))

;; A clause, and the ones that an AND joins to it.
(defun clauses ()
  (let ((forms (clause)))
    (loop
      (unless (take "AND") (return forms))
      (setq forms (append forms (clause))))))

;;; The whole

(defun expand (forms)
  (let ((*rest* forms) (*name* nil) (*groups* nil) (*gathered* nil) (*initially* nil) (*first* nil)
        (*step* nil) (*body* nil) (*finally* nil) (*result* nil) (*it* nil) (*it-used* nil))
    (if (take "NAMED")
        (setq *name* (next)))
    (loop
      (cond ((null *rest*) (return))
            ((consp (car *rest*)) (setq *body* (append *body* (list (next)))))
            ((take "FOR" "AS") (for-group))
            ((take "WITH") (with-clause))
            ((take "REPEAT") (repeat-clause))
            ((take "INITIALLY") (setq *initially* (append *initially* (forms))))
            ((take "FINALLY")
             (if (take "RETURN")
                 (setq *finally* (append *finally* (list `(return-from ,*name* ,(next)))))
                 (setq *finally* (append *finally* (forms)))))
            (t (setq *body* (append *body* (clauses))))))
    (let ((form `(tagbody
                    ,@*initially*
                    ,@*first*
                    (go body)
                  next
                    ,@*step*
                  body
                    ,@*body*
                    (go next)
                  end
                    ,@*finally*
                    (return-from ,*name* ,(car *result*)))))
      (dolist (group *groups*)
        (if group (setq form `(let ,group ,form))))
      `(block ,*name*
         ,(if *gathered*
              `(let ,(mapcan (lambda (known)
                               (list (list (cadr known) (if (eq (cadddr known) 'list) nil 0))
                                     (list (caddr known) nil)))
                             (reverse *gathered*))
                 ,form)
              form)))))

(clara:provide-loop #'expand)
