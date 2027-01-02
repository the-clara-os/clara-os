;;;; boot.lisp: the part of Common Lisp that is written in Lisp
;;;;
;;;; The substrate evaluates this file when the machine starts, before it
;;;; reads anything else. It has the special forms and some hundred
;;;; functions in C (kernel/lisp/eval.c, builtin.c); the macros and the
;;;; functions here make the rest of the language out of them, and every
;;;; other file takes them for granted.
;;;;
;;;; This is the one Lisp file that SBCL never loads: SBCL has all of it
;;;; already. A name that begins with % is the substrate's own, internal to
;;;; COMMON-LISP, and nothing outside this file should need one.

(setq *package* (find-package "COMMON-LISP"))

;;; What this file adds to the language. A name read here is internal to
;;; COMMON-LISP until it is exported, and only an external one is the
;;; symbol that the other packages mean by it.
(export '(when unless and or cond case ecase ccase otherwise return prog1 psetq
          variable structure compiler-macro type
          dolist dotimes do do* loop loop-finish do-symbols
          multiple-value-list multiple-value-setq nth-value
          setf defsetf incf decf push pop pushnew psetf rotatef shiftf
          defstruct in-package defpackage make-package delete-package gentemp apropos apropos-list
          rename-package find-all-symbols do-external-symbols do-all-symbols with-package-iterator
          ** *** ++ +++ // ///
          identity cadr cddr caar cdar
          caaar caadr cadar caddr cdaar cdadr cddar cdddr
          caaaar caaadr caadar caaddr cadaar cadadr caddar cadddr
          cdaaar cdaadr cdadar cdaddr cddaar cddadr cdddar cddddr
          first rest second third fourth fifth sixth seventh eighth ninth tenth
          endp nthcdr nth last butlast nbutlast ldiff tailp revappend nreconc
          reverse nreverse copy-list make-list nconc
          mapcar mapc mapcan maplist mapl mapcon
          member member-if member-if-not adjoin
          assoc assoc-if assoc-if-not rassoc rassoc-if rassoc-if-not acons pairlis copy-alist
          copy-tree tree-equal subst subst-if subst-if-not nsubst nsubst-if nsubst-if-not sublis nsublis
          union nunion intersection nintersection set-difference nset-difference
          set-exclusive-or nset-exclusive-or subsetp
          get-properties remf complement constantly
          remove-if remove-if-not remove map map-into
          delete delete-if delete-if-not remove-duplicates delete-duplicates
          substitute substitute-if substitute-if-not
          nsubstitute nsubstitute-if nsubstitute-if-not
          find find-if find-if-not position position-if position-if-not
          count count-if count-if-not search mismatch
          elt copy-seq fill replace make-sequence
          every some notany notevery reduce sort stable-sort merge getf get
          zerop plusp minusp evenp oddp max min expt pi
          realp rationalp complexp signum gcd lcm integer-length numerator denominator conjugate cis
          logbitp logtest logcount logandc1 logandc2 logeqv lognand lognor logorc1 logorc2
          byte byte-size byte-position ldb ldb-test dpb mask-field deposit-field
          boole boole-clr boole-set boole-1 boole-2 boole-c1 boole-c2 boole-and boole-ior boole-xor
          boole-eqv boole-nand boole-nor boole-andc1 boole-andc2 boole-orc1 boole-orc2
          most-positive-fixnum most-negative-fixnum
          most-positive-short-float most-negative-short-float least-positive-short-float least-negative-short-float
          least-positive-normalized-short-float least-negative-normalized-short-float
          short-float-epsilon short-float-negative-epsilon
          most-positive-single-float most-negative-single-float least-positive-single-float least-negative-single-float
          least-positive-normalized-single-float least-negative-normalized-single-float
          single-float-epsilon single-float-negative-epsilon
          most-positive-double-float most-negative-double-float least-positive-double-float least-negative-double-float
          least-positive-normalized-double-float least-negative-normalized-double-float
          double-float-epsilon double-float-negative-epsilon
          most-positive-long-float most-negative-long-float least-positive-long-float least-negative-long-float
          least-positive-normalized-long-float least-negative-normalized-long-float
          long-float-epsilon long-float-negative-epsilon
          random make-random-state random-state-p random-state *random-state*
          decode-universal-time get-decoded-time encode-universal-time
          char= char< char-code-limit string-trim string-left-trim string-right-trim parse-integer
          concatenate make-string make-array macroexpand macro-function progv
          fill-pointer vector-push vector-push-extend vector-pop adjust-array
          array-has-fill-pointer-p adjustable-array-p
          array-dimension array-in-bounds-p array-row-major-index row-major-aref array-displacement
          upgraded-array-element-type array-rank-limit array-dimension-limit array-total-size-limit
          bit sbit bit-and bit-ior bit-xor bit-eqv bit-nand bit-nor bit-andc1 bit-andc2 bit-orc1 bit-orc2 bit-not
          bit-vector simple-bit-vector base-string simple-base-string base-char standard-char extended-char
          compiled-function
          make-hash-table hash-table hash-table-p maphash with-hash-table-iterator
          define-condition make-condition ignore-errors
          handler-bind restart-case restart-bind with-simple-restart with-condition-restarts
          restart restart-name find-restart compute-restarts invoke-restart invoke-restart-interactively
          abort continue muffle-warning store-value use-value
          cerror assert break invoke-debugger *debugger-hook* *break-on-signals*
          define-setf-expander get-setf-expansion define-modify-macro
          define-compiler-macro compiler-macro-function inline notinline define-symbol-macro
          declaration dynamic-extent ftype ignorable ignore optimize safety space speed debug compilation-speed
          condition warning serious-condition storage-condition
          simple-condition simple-error simple-warning
          type-error simple-type-error program-error control-error cell-error
          unbound-variable undefined-function arithmetic-error division-by-zero
          arithmetic-error-operation arithmetic-error-operands
          floating-point-overflow floating-point-invalid-operation
          simple-condition-format-control simple-condition-format-arguments
          type-error-datum type-error-expected-type cell-error-name
          stream-error stream-error-stream end-of-file parse-error reader-error
          package-error package-error-package
          subseq warn room
          *standard-output* *standard-input* *terminal-io* *query-io* *debug-io* *error-output* *trace-output*
          streamp open-stream-p input-stream-p output-stream-p interactive-stream-p stream-element-type
          string-stream file-stream synonym-stream two-way-stream broadcast-stream
          concatenated-stream echo-stream
          make-concatenated-stream concatenated-stream-streams
          make-echo-stream echo-stream-input-stream echo-stream-output-stream
          read-sequence write-sequence
          make-synonym-stream synonym-stream-symbol
          make-two-way-stream two-way-stream-input-stream two-way-stream-output-stream
          make-broadcast-stream broadcast-stream-streams dribble
          write-string write-char write-line terpri fresh-line
          prin1 princ print write write-to-string format formatter finish-output force-output clear-output
          *print-escape* *print-readably* *print-base* *print-radix* *print-case* *print-gensym* *print-array*
          *print-circle*
          *print-level* *print-length* print-not-readable print-not-readable-object
          *print-pretty* *print-right-margin* *print-miser-width* *print-lines* *print-pprint-dispatch*
          make-string-output-stream get-output-stream-string with-output-to-string
          make-string-input-stream with-input-from-string with-open-stream
          read-char unread-char peek-char read-char-no-hang listen clear-input read-line
          read read-preserving-whitespace read-from-string *read-eval* *read-suppress* *read-base*
          *read-default-float-format*
          read-delimited-list *readtable* readtable readtablep copy-readtable readtable-case
          set-macro-character get-macro-character make-dispatch-macro-character
          set-dispatch-macro-character get-dispatch-macro-character set-syntax-from-char
          with-standard-io-syntax
          y-or-n-p yes-or-no-p
          open close with-open-file probe-file directory delete-file rename-file
          load *load-pathname* *load-truename* *default-pathname-defaults*
          merge-pathnames namestring truename
          pathname pathnamep make-pathname parse-namestring
          pathname-host pathname-device pathname-directory pathname-name pathname-type pathname-version
          file-namestring directory-namestring host-namestring enough-namestring
          wild-pathname-p pathname-match-p user-homedir-pathname file-error file-error-pathname
          logical-pathname translate-logical-pathname translate-pathname
          logical-pathname-translations load-logical-pathname-translations
          ensure-directories-exist file-write-date file-author
          file-position file-length file-string-length read-byte write-byte stream-external-format
          declaim proclaim
          compile disassemble fmakunbound fdefinition time
          prog2 prog prog* remprop copy-symbol
          string-upcase string-downcase string-capitalize nstring-upcase nstring-downcase nstring-capitalize
          call-arguments-limit lambda-parameters-limit multiple-values-limit lambda-list-keywords
          floating-point-underflow floating-point-inexact
          hash-table-size hash-table-rehash-size hash-table-rehash-threshold
          trace untrace step list-length special-operator-p load-time-value
          style-warning *load-verbose* *load-print*
          compile-file compile-file-pathname *compile-file-pathname* *compile-file-truename*
          *compile-verbose* *compile-print*
          *modules* provide require with-compilation-unit))

;;; Control

(defmacro when (test &body body)
  `(if ,test (progn ,@body)))

(defmacro unless (test &body body)
  `(if ,test nil (progn ,@body)))

(defmacro and (&rest forms)
  (if (null forms)
      t
      (if (null (cdr forms))
          (car forms)
          `(if ,(car forms) (and ,@(cdr forms))))))

(defmacro or (&rest forms)
  (if (null forms)
      nil
      (if (null (cdr forms))
          (car forms)
          (let ((value (gensym)))
            `(let ((,value ,(car forms)))
               (if ,value ,value (or ,@(cdr forms))))))))

(defmacro cond (&rest clauses)
  (if (null clauses)
      nil
      (let ((clause (car clauses)))
        (if (null (cdr clause))
            `(or ,(car clause) (cond ,@(cdr clauses)))
            `(if ,(car clause)
                 (progn ,@(cdr clause))
                 (cond ,@(cdr clauses)))))))

(defmacro return (&optional value)
  `(return-from nil ,value))

(defmacro prog1 (first &body body)
  (let ((value (gensym)))
    `(let ((,value ,first)) ,@body ,value)))

;; PROG2 gives the value of its second form, after the forms behind it.
(defmacro prog2 (first second &body body)
  `(progn ,first (prog1 ,second ,@body)))

;; How much a call takes. A call with CALL-ARGUMENTS-LIMIT arguments or
;; fewer, and a function of LAMBDA-PARAMETERS-LIMIT parameters or fewer,
;; fit the stack of every thread, with room to spare: nothing refuses a
;; call with more, which works until the stack is full. VALUES takes one
;; value fewer than MULTIPLE-VALUES-LIMIT (kernel/lisp/lisp.h,
;; LISP_VALUES_MAX). LAMBDA-LIST-KEYWORDS are the words that a lambda list
;; of DEFUN or DEFMACRO takes.
(defconstant call-arguments-limit 4096)
(defconstant lambda-parameters-limit 4096)
(defconstant multiple-values-limit 21)
;; This file is loaded twice, and a constant keeps the list that it has: a
;; second list of the same words would be another value.
(defconstant lambda-list-keywords
  (if (boundp 'lambda-list-keywords)
      (symbol-value 'lambda-list-keywords)
      '(&allow-other-keys &aux &body &environment &key &optional &rest &whole)))

;; DO sets its variables with PSETQ, so PSETQ goes round with a TAGBODY of
;; its own. %PSETQ is the form for variables. PSETQ is defined again
;; after PSETF, for a name that stands for a place.
(defun %psetq (pairs)
  (let ((bindings nil) (settings nil) (rest pairs))
    (tagbody
     next
       (when rest
         (let ((value (gensym)))
           (setq bindings (cons (list value (cadr rest)) bindings)
                 settings (cons (car rest) (cons value settings))
                 rest (cddr rest)))
         (go next)))
    `(let ,(reverse bindings) (setq ,@settings) nil)))

(defmacro psetq (&rest pairs)
  (%psetq pairs))

;; The keys of a clause of CASE are compared with EQL. For a symbol and for
;; an integer that fits a word that is EQ, which compiled code does without
;; a call, and those are the keys that nearly every CASE has: a clause with
;; such keys is written as so many EQs, and any other as it reads. A longer
;; integer is an object, and two that are the same number are EQL only.
(defun %plain-keys (keys)
  (if (null keys)
      t
      (if (if (symbolp (car keys)) t (%fixnump (car keys)))
          (%plain-keys (cdr keys))
          nil)))

(defun %case-test (value keys)
  (if (null (cdr keys))
      `(eq ,value ',(car keys))
      `(if (eq ,value ',(car keys)) t ,(%case-test value (cdr keys)))))

(defmacro case (key &rest clauses)
  (let ((value (gensym)))
    `(let ((,value ,key))
       (cond ,@(mapcar (lambda (clause)
                         (let ((keys (car clause)))
                           (cons (cond ((or (eq keys t) (eq keys 'otherwise)) t)
                                       ((null keys) nil)
                                       ((listp keys) (if (%plain-keys keys)
                                                         (%case-test value keys)
                                                         `(member ,value ',keys)))
                                       ((%plain-keys (list keys)) `(eq ,value ',keys))
                                       (t `(eql ,value ',keys)))
                                 (or (cdr clause) '(nil)))))
                       clauses)))))

;; ECASE and CCASE have no clause for whatever is left: T and OTHERWISE in
;; the place of a clause's keys are keys there, like any other symbol.
(defun %keyed-clauses (clauses)
  (mapcar (lambda (clause)
            (if (or (eq (car clause) t) (eq (car clause) 'otherwise))
                (cons (list (car clause)) (cdr clause))
                clause))
          clauses))

(defun %all-keys (clauses)
  (apply #'append (mapcar (lambda (clause) (if (listp (car clause)) (car clause) (list (car clause)))) clauses)))

;; (ecase key clause...) is CASE, and a key that no clause is for is a
;; TYPE-ERROR: the type that was expected is (MEMBER key...), with every
;; key of the form (%NO-CLAUSE, below).
(defmacro ecase (key &rest clauses)
  (let ((value (gensym)) (keyed (%keyed-clauses clauses)))
    `(let ((,value ,key))
       (case ,value
         ,@keyed
         (t (error (%no-clause ,value "an ECASE" 'member ',(%all-keys keyed))))))))

;; (ccase place clause...) is ECASE for a place. Its error comes with the
;; restart STORE-VALUE: what that is invoked with is stored in the place,
;; and the clauses are gone through again with what the place holds then.
;; The forms inside the place are evaluated once, before all that, so the
;; value goes where the key came from (%PLACE, below).
(defmacro ccase (place &rest clauses &environment environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (let ((value (gensym)) (block (gensym)) (again (gensym)) (keyed (%keyed-clauses clauses)))
      `(let* ,bindings
         (block ,block
           (tagbody
             ,again
             (return-from ,block
               (let ((,value ,read))
                 (case ,value
                   ,@keyed
                   (t (setf ,read (%no-clause-for ',place ,value "a CCASE" 'member ',(%all-keys keyed)))
                      (go ,again)))))))))))

;;; Loops

;; The declarations that a body begins with, and the forms behind them. A
;; macro that binds a variable around a body puts the declarations where
;; the binding is, so that one which makes the variable special is about
;; that binding, and one about another name reaches as far as the standard
;; says: the forms of the body and the form for the result, and not the
;; forms that the variable gets its values from.
(defun %split-body (body)
  (if (and (consp body) (consp (car body)) (eq (car (car body)) 'declare))
      (multiple-value-bind (declarations forms) (%split-body (cdr body))
        (values (cons (car body) declarations) forms))
      (values nil body)))

;; The forms of a loop's body are those of a TAGBODY: a symbol or an
;; integer among them is a tag that GO goes to. Nearly no body has one,
;; and a body without one is left as its forms, which costs the evaluator
;; nothing.
(defun %tagged (forms)
  (if (consp forms)
      (if (or (symbolp (car forms)) (integerp (car forms)))
          t
          (%tagged (cdr forms)))
      nil))

(defun %loop-forms (forms)
  (if (%tagged forms)
      (list (cons 'tagbody forms))
      forms))

(defmacro dolist ((variable list &optional result) &body body)
  (let ((rest (gensym)) (next (gensym)))
    (multiple-value-bind (declarations forms) (%split-body body)
      `(block nil
         (let ((,rest ,list))
           (tagbody
            ,next
              (if ,rest
                  (progn
                    (let ((,variable (car ,rest))) ,@declarations ,@(%loop-forms forms))
                    (setq ,rest (cdr ,rest))
                    (go ,next)))))
         ,@(if result `((let ((,variable nil)) ,@declarations ,result)))))))

;; DO-SYMBOLS: the body with the variable bound in turn to every symbol
;; that can be had by its name in a package, its own and the external ones
;; of the packages that it uses; in the current package when none is named.
(defmacro do-symbols ((variable &optional (package '*package*) result) &body body)
  `(dolist (,variable (%package-symbols ,package) ,result)
     ,@body))

;; DO-EXTERNAL-SYMBOLS goes through the symbols that a package offers, and
;; DO-ALL-SYMBOLS through every package's own symbols, the ones it keeps
;; and the ones it offers. A symbol that two packages have comes twice.
(defmacro do-external-symbols ((variable &optional (package '*package*) result) &body body)
  `(dolist (,variable (%package-part ,package :external) ,result)
     ,@body))

(defmacro do-all-symbols ((variable &optional result) &body body)
  `(dolist (,variable (%all-symbols) ,result)
     ,@body))

;; DOTIMES counts up to an integer. A float is a number that < takes as
;; well, and the loop would go round until its count was past it: so the
;; count goes through %TIMES when the loop begins, which gives an integer
;; back and refuses anything else. %TIMES is in C (kernel/lisp/builtin.c),
;; and a count that is written out as an integer does not go through it:
;; every loop of the world pays for what stands here.
(defmacro dotimes ((variable count &optional result) &body body)
  (let ((limit (gensym)) (next (gensym)))
    (multiple-value-bind (declarations forms) (%split-body body)
      `(block nil
         (let ((,limit ,(if (integerp count) count `(%times ,count))) (,variable 0))
           ,@declarations
           (tagbody
            ,next
              (if (< ,variable ,limit)
                  (progn
                    ,@(%loop-forms forms)
                    (setq ,variable (1+ ,variable))
                    (go ,next))))
           ,result)))))

;; DO and DO* differ in how the variables get their values: all at once, or
;; one after the other.
(defun %do (bindings end body let setq)
  (let ((next (gensym)) (steps nil))
    (dolist (binding bindings)
      (if (and (consp binding) (cddr binding))
          (setq steps (append steps (list (car binding) (caddr binding))))))
    (multiple-value-bind (declarations forms) (%split-body body)
      `(block nil
         (,let ,(mapcar (lambda (binding)
                          (if (consp binding)
                              (list (car binding) (cadr binding))
                              binding))
                        bindings)
           ,@declarations
           (tagbody
            ,next
              (if ,(car end) (return (progn ,@(cdr end))))
              (tagbody ,@forms)
              (,setq ,@steps)
              (go ,next)))))))

(defmacro do (bindings end &body body)
  (%do bindings end body 'let 'psetq))

(defmacro do* (bindings end &body body)
  (%do bindings end body 'let* 'setq))

;; PROG and PROG* bind variables as LET and LET* do, around the forms of a
;; TAGBODY, in a block named NIL: a RETURN leaves with a value, a GO goes
;; to a tag among the forms, and without a RETURN the value is NIL. The
;; declarations that the body begins with stand where the variables are
;; bound.
(defun %prog (let bindings body)
  (multiple-value-bind (declarations forms) (%split-body body)
    `(block nil (,let ,bindings ,@declarations (tagbody ,@forms)))))

(defmacro prog (bindings &body body)
  (%prog 'let bindings body))

(defmacro prog* (bindings &body body)
  (%prog 'let* bindings body))

;; The LOOP with no keywords: its forms, again and again, until a RETURN.
;; One with a word among its forms, FOR or WHILE or COLLECT, is another
;; language, and lisp/loop.lisp's to make a form of, which hands the
;; function for it over when it is loaded (CLARA:PROVIDE-LOOP). Before
;; that there is the plain one alone.
(defvar %looper nil)

(defmacro loop (&body body)
  (let ((next (gensym)))
    (dolist (form body `(block nil (tagbody ,next ,@body (go ,next))))
      (if (atom form)
          (return (if %looper
                      (funcall %looper body)
                      (error "LOOP with keywords, which lisp/loop.lisp does, and it is not loaded yet: ~S" form)))))))

;; LOOP-FINISH, inside a LOOP with keywords: the loop ends here, as it does
;; when a FOR runs out, with what FINALLY says and the value it gathered.
(defmacro loop-finish ()
  (list 'go (intern "END" (%package "CLARA.LOOP"))))

;;; Several values

(defmacro multiple-value-list (form)
  `(multiple-value-call #'list ,form))

(defmacro nth-value (n form)
  `(nth ,n (multiple-value-list ,form)))

;;; Lists

(defun identity (x) x)

;; The CAR or the CDR of what a CAR or a CDR gave, up to four deep: the
;; letters between the C and the R say which, read from the right. All
;; twenty-eight are here, and SETF writes the place of each (Places, below).
(defun cadr (list) (car (cdr list)))
(defun cddr (list) (cdr (cdr list)))
(defun caar (list) (car (car list)))
(defun cdar (list) (cdr (car list)))
(defun caaar (list) (car (caar list)))
(defun caadr (list) (car (cadr list)))
(defun cadar (list) (car (cdar list)))
(defun caddr (list) (car (cddr list)))
(defun cdaar (list) (cdr (caar list)))
(defun cdadr (list) (cdr (cadr list)))
(defun cddar (list) (cdr (cdar list)))
(defun cdddr (list) (cdr (cddr list)))
(defun caaaar (list) (car (caaar list)))
(defun caaadr (list) (car (caadr list)))
(defun caadar (list) (car (cadar list)))
(defun caaddr (list) (car (caddr list)))
(defun cadaar (list) (car (cdaar list)))
(defun cadadr (list) (car (cdadr list)))
(defun caddar (list) (car (cddar list)))
(defun cadddr (list) (car (cdddr list)))
(defun cdaaar (list) (cdr (caaar list)))
(defun cdaadr (list) (cdr (caadr list)))
(defun cdadar (list) (cdr (cadar list)))
(defun cdaddr (list) (cdr (caddr list)))
(defun cddaar (list) (cdr (cdaar list)))
(defun cddadr (list) (cdr (cdadr list)))
(defun cdddar (list) (cdr (cddar list)))
(defun cddddr (list) (cdr (cdddr list)))

(defun first (list) (car list))
(defun rest (list) (cdr list))
(defun second (list) (cadr list))
(defun third (list) (caddr list))
(defun fourth (list) (cadddr list))
(defun fifth (list) (car (cddddr list)))
(defun sixth (list) (cadr (cddddr list)))
(defun seventh (list) (caddr (cddddr list)))
(defun eighth (list) (cadddr (cddddr list)))
(defun ninth (list) (car (cddddr (cddddr list))))
(defun tenth (list) (cadr (cddddr (cddddr list))))

;; ENDP is true of NIL and false of a cons. Anything else is no list, and a
;; TYPE-ERROR (issue #492).
(defun endp (list)
  (cond ((null list) t)
        ((consp list) nil)
        (t (%type-error list 'list "ENDP wants a list, and ~S is not one" list))))

;;; The variables of the printer, and the base of the reader
;;;
;;; How an object is written is what nine variables say, as Common Lisp
;;; has them. The printer is in C and asks them once for each piece of
;;; writing (kernel/lisp/print.c, which says what each one does). They are
;;; here, this early in the file, because the functions below bind them.
;;; A variable that holds what is no value of its own, a base of 40, counts
;;; as the value it has here: the printer refuses nothing, since every
;;; error is told by it.
;;;
;;; Five more are the pretty printer's (lisp/pprint.lisp), which breaks a
;;; text into lines while *PRINT-PRETTY* is true. They are here for the
;;; same reason, and nothing asks them until that file is loaded.
;;;
;;; *PRINT-CIRCLE* is the last of the standard's: what an object holds
;;; twice is written once, behind #n=, and is #n# after that, so a list
;;; that leads back into itself has an end and reads back as it was. The
;;; printer in C gives out the labels; the pretty printer hands it an
;;; object that needs one (lisp/pprint.lisp).
(defvar *print-escape* t)     ; for the reader, with quotes, bars and packages; NIL writes for a person
(defvar *print-readably* nil) ; only what reads back as the same object: anything else is PRINT-NOT-READABLE
(defvar *print-base* 10)      ; the base that an integer is written in, from 2 to 36
(defvar *print-radix* nil)    ; an integer says which base it is in: 10. #b101 #o17 #xFF #3r102
(defvar *print-case* :upcase) ; the letters of a name: :UPCASE, :DOWNCASE or :CAPITALIZE
(defvar *print-gensym* t)     ; #: before a symbol that is in no package
(defvar *print-array* t)      ; the elements of a vector or an array that is no string; NIL writes #< and a type
(defvar *print-level* nil)    ; how deep lists, vectors, arrays and structures are written: # stands for a deeper one
(defvar *print-length* nil)   ; how many elements of each are written: ... stands for the rest
(defvar *print-pretty* nil)   ; a text that is too long for its line is broken where it may be, and indented
(defvar *print-circle* nil)   ; what an object holds twice is written once: #1=(a . #1#) for a list that is its own rest
(defvar %circle nil)          ; while a piece of writing is written with it: the table of labels that all who write it share
(defvar *print-right-margin* nil) ; how many characters a line may have then: NIL is 80
(defvar *print-miser-width* nil)  ; a block with this many columns or fewer writes one element to a line
(defvar *print-lines* nil)    ; how many lines are written at the most then: two dots stand for the rest
(defvar *print-pprint-dispatch* nil) ; the table of which function writes an object of which type, once there is one

;; The base that the reader takes an integer to be written in, from 2 to
;; 36: with 16 here, FF is 255 and 1E2 is 482. A number with a point is in
;; base ten whatever this says, 10. as much as 1.5, and so is what follows
;; #b, #o, #x and #nr in its own base. The reader asks at the start of
;; every form (kernel/lisp/read.c).
(defvar *read-base* 10)
;; The kind of float that a number with no letter is, or with an E, and
;; that is written without a letter (issue #408, since 0.0.249):
;; SINGLE-FLOAT or SHORT-FLOAT for a single float, DOUBLE-FLOAT or
;; LONG-FLOAT for a double one. The reader and the printer ask the
;; variable (lisp_float_usual, kernel/lisp/read.c).
(defvar *read-default-float-format* 'single-float)

;; What a condition says is for a person, and is read wherever the
;; condition ends up: at a prompt, in a log, in another thread. It is made
;; when the condition is made, so it is written as the standard's values
;; of the nine have it, whatever a program has bound them to there: a
;; number in tens, and an object that has no text which reads back as
;; itself. It is written on one line as well, with *PRINT-PRETTY* NIL. ERROR, SIGNAL and WARN do the same for a control string of
;; theirs (kernel/lisp/builtin.c), and so does what the substrate says in
;; words of its own.
(defmacro %plainly (&body body)
  `(let ((*print-escape* t) (*print-readably* nil) (*print-base* 10) (*print-radix* nil) (*print-case* :upcase)
         (*print-gensym* t) (*print-array* t) (*print-level* nil) (*print-length* nil) (*print-pretty* nil)
         (*print-circle* nil))
     ,@body))

;; A TYPE-ERROR that says in words what was wrong: what was given, the type
;; that was wanted, and a control string with its arguments. The condition
;; is the one that (error 'simple-type-error :datum ... :expected-type ...
;; :format-control ... :format-arguments ...) makes, and it is made here
;; without MAKE-CONDITION, which looks through the slots of the type for
;; every argument: where the evaluator walks this file, that way is some
;; 470 collections for one refusal.
(defun %type-error (datum expected control &rest arguments)
  (error (%make-condition 'simple-type-error (%plainly (apply #'format nil control arguments))
                          (list 'format-control control 'format-arguments arguments
                                'datum datum 'expected-type expected))))

;; How far along a list NTHCDR and NTH go is a count, an integer that is
;; not negative: a float would be counted up to, and a number below zero
;; would be no step at all. %NTHCDR is the walk of both, and of the place
;; that SETF writes, each under its own name. The walk ends where the list
;; does: a count of any length past that is NIL, and is not counted down.
;; It is written with a TAGBODY and no macro: the evaluator works a macro
;; out again at every call.
(defun %nthcdr (name n list)
  (if (if (integerp n) (>= n 0))
      (tagbody
       next
         (if (if (= n 0) t (null list))
             nil
             (progn
               (setq list (cdr list) n (1- n))
               (go next))))
      (%type-error n '(integer 0) "~A takes a count, an integer that is not negative, and ~S is not one" name n))
  list)

(defun nthcdr (n list)
  (%nthcdr 'nthcdr n list))

(defun nth (n list)
  (car (%nthcdr 'nth n list)))

;; LIST-LENGTH is the length of a list that ends, and NIL for one that
;; leads back into itself. Two walks go along the list, one two conses at
;; a time and one a single cons: the first comes to the end of a list
;; that has one, and meets the second in a list that goes round. A list
;; that ends in anything but NIL is refused, and so is what is no list.
(defun list-length (list)
  (do ((n 0 (+ n 2)) (fast list (cddr fast)) (slow list (cdr slow))) (nil)
    (cond ((null fast) (return n))
          ((atom fast) (return (%no-list-length fast)))
          ((null (cdr fast)) (return (1+ n)))
          ((atom (cdr fast)) (return (%no-list-length (cdr fast))))
          ((and (eq fast slow) (> n 0)) (return nil)))))

(defun %no-list-length (end)
  (%type-error end 'list "LIST-LENGTH takes a list that ends in NIL or leads back into itself, and ~S is none" end))

;; How many conses a list has before it ends, in NIL or in anything else.
(defun %conses (list)
  (do ((count 0 (1+ count))) ((atom list) count)
    (setq list (cdr list))))

;; LAST gives the last cons of a list, or the last COUNT of them: the tail
;; that begins that far from the end. BUTLAST gives a copy without them,
;; and NBUTLAST cuts them off the list itself. A list may end in something
;; other than NIL, which LAST keeps and the other two drop.
(defun last (list &optional (count 1))
  (if (eql count 1)
      (do () ((atom (cdr list)) list)
        (setq list (cdr list)))
      (do ((skip (- (%conses (%list 'last list)) (%size 'last count)) (1- skip))) ((<= skip 0) list)
        (setq list (cdr list)))))

(defun %list (name list)
  (if (listp list)
      list
      (%type-error list 'list "~A takes a list, and ~S is none" name list)))

(defun butlast (list &optional (count 1))
  (let* ((head (list nil)) (tail head))
    (do ((keep (- (%conses (%list 'butlast list)) (%size 'butlast count)) (1- keep))) ((<= keep 0) (cdr head))
      (setq tail (cdr (rplacd tail (list (car list))))
            list (cdr list)))))

(defun nbutlast (list &optional (count 1))
  (let ((keep (- (%conses (%list 'nbutlast list)) (%size 'nbutlast count))))
    (when (> keep 0)
      (rplacd (%nthcdr 'nbutlast (1- keep) list) nil)
      list)))

;; TAILP is true of a list and one of its tails: the list itself, what is
;; left after any number of its conses, or what it ends in. LDIFF copies
;; the list up to that tail, and all of it when the object is no tail.
(defun tailp (object list)
  (do () ((atom list) (eql object list))
    (if (eql object list) (return t))
    (setq list (cdr list))))

(defun ldiff (list object)
  (let* ((head (list nil)) (tail head))
    (do ((rest (%list 'ldiff list) (cdr rest)))
        ((atom rest) (if (eql rest object) nil (rplacd tail rest)) (cdr head))
      (if (eql rest object) (return (cdr head)))
      (setq tail (cdr (rplacd tail (list (car rest))))))))

;; REVAPPEND puts the elements of a list before a tail in reverse order,
;; and NRECONC does it with the list's own conses.
(defun revappend (list tail)
  (dolist (item list tail)
    (setq tail (cons item tail))))

(defun nreconc (list tail)
  (do () ((null list) tail)
    (let ((next (cdr list)))
      (rplacd list tail)
      (setq tail list list next))))

(defun copy-list (list)
  (unless (listp list)
    (%type-error list 'list "COPY-LIST copies a list, and ~S is not one" list))
  (let* ((head (list nil)) (tail head))
    (do () ((atom list) (rplacd tail list) (cdr head))
      (setq tail (cdr (rplacd tail (list (car list))))
            list (cdr list)))))

;; A list of so many elements, each of them NIL or what :INITIAL-ELEMENT
;; says. How many is a count, as for NTHCDR above (%SIZE, under Sequences).
(defun make-list (size &key initial-element)
  (do ((list nil (cons initial-element list)) (left (%size 'make-list size) (1- left)))
      ((= left 0) list)))

;; NCONC joins its lists by changing them: the last cons of each is made to
;; lead to the next argument, so an empty one after a list that ends in
;; something else takes that end off. Its last argument can be anything,
;; and is not walked: it may be a list that leads back into itself, as it
;; does once a list has been joined to itself.
(defun nconc (&rest lists)
  (let ((result nil) (end nil))
    (do ((rest lists (cdr rest))) ((null rest) result)
      (let ((list (car rest)))
        (when (and list (atom list) (cdr rest))
          (%type-error list 'list "NCONC joins lists, and ~S is none" list))
        (if end
            (rplacd end list)
            (setq result list))
        (when (and (consp list) (cdr rest))
          (setq end (last list)))))))

(defun %any-null (lists)
  (dolist (list lists nil)
    (if (null list) (return t))))

(defun mapcar (function list &rest more)
  (let* ((head (list nil)) (tail head))
    (if more
        (do ((lists (cons list more) (mapcar #'cdr lists)))
            ((%any-null lists))
          (setq tail (cdr (rplacd tail (list (apply function (mapcar #'car lists)))))))
        (dolist (item list)
          (setq tail (cdr (rplacd tail (list (funcall function item)))))))
    (cdr head)))

(defun mapc (function list &rest more)
  (apply #'mapcar function list more)
  list)

(defun mapcan (function &rest lists)
  (apply #'append (apply #'mapcar function lists)))

;; MAPLIST, MAPL and MAPCON are MAPCAR, MAPC and MAPCAN for a function that
;; wants the rest of each list where those hand it an element.
(defun maplist (function list &rest more)
  (let* ((head (list nil)) (tail head))
    (do ((lists (cons list more) (mapcar #'cdr lists)))
        ((%any-null lists) (cdr head))
      (setq tail (cdr (rplacd tail (list (apply function lists))))))))

(defun mapl (function list &rest more)
  (apply #'maplist function list more)
  list)

(defun mapcon (function &rest lists)
  (apply #'nconc (apply #'maplist function lists)))

;; MEMBER looks for an item in a list and gives the tail that begins with
;; it. :TEST or :TEST-NOT says how the item is compared, EQL when neither
;; does, and :KEY what is looked at of an element (%TEST and %PASSES, under
;; Sequences). MEMBER-IF and MEMBER-IF-NOT take a predicate for the item.
(defun member (item list &key test test-not key)
  (let ((test (%test member test test-not)) (negate (if test-not t)))
    (do ((rest list (cdr rest))) ((null rest) nil)
      (if (%passes item test key (car rest) negate)
          (return rest)))))

(defun %member-if (predicate list key negate)
  (do ((rest list (cdr rest))) ((null rest) nil)
    (if (%passes predicate nil key (car rest) negate)
        (return rest))))

(defun member-if (predicate list &key key)
  (%member-if predicate list key nil))

(defun member-if-not (predicate list &key key)
  (%member-if predicate list key t))

;; ADJOIN: the list with the item before it, unless the list has it already.
;; What KEY makes of the item is looked for among what it makes of the
;; elements.
(defun adjoin (item list &key test test-not key)
  (if (member (if key (funcall key item) item) list :test test :test-not test-not :key key)
      list
      (cons item list)))

;; An association list is a list of conses, a key and what goes with it.
;; ASSOC finds the first cons whose key is the item, and RASSOC the first
;; whose other half is. A NIL in the list is passed over.
(defun assoc (item alist &key test test-not key)
  (let ((test (%test assoc test test-not)) (negate (if test-not t)))
    (dolist (pair alist)
      (if (and pair (%passes item test key (car pair) negate))
          (return pair)))))

;; The other seven of the kind: ITEM is a predicate when there is no TEST,
;; and what is looked at is the CDR of a pair when BACK is true.
(defun %assoc (item alist test negate key back)
  (dolist (pair alist)
    (if (and pair (%passes item test key (if back (cdr pair) (car pair)) negate))
        (return pair))))

(defun assoc-if (predicate alist &key key)
  (%assoc predicate alist nil nil key nil))

(defun assoc-if-not (predicate alist &key key)
  (%assoc predicate alist nil t key nil))

(defun rassoc (item alist &key test test-not key)
  (%assoc item alist (%test rassoc test test-not) (if test-not t) key t))

(defun rassoc-if (predicate alist &key key)
  (%assoc predicate alist nil nil key t))

(defun rassoc-if-not (predicate alist &key key)
  (%assoc predicate alist nil t key t))

(defun acons (key datum alist)
  (cons (cons key datum) alist))

;; PAIRLIS makes an association list of a list of keys and a list of what
;; goes with each, before ALIST. The pairs come out in reverse, as SBCL's do.
(defun pairlis (keys data &optional alist)
  (do () ((or (atom keys) (atom data))
          (%list 'pairlis keys)
          (%list 'pairlis data)
          (if (or keys data)
              (error "PAIRLIS takes as many keys as data, and ~S is left over" (or keys data))
              alist))
    (setq alist (cons (cons (car keys) (car data)) alist)
          keys (cdr keys)
          data (cdr data))))

;; COPY-ALIST copies the list and every pair in it, so that changing a
;; pair of the copy leaves the original alone.
(defun copy-alist (alist)
  (let* ((head (list nil)) (tail head))
    (dolist (pair alist (cdr head))
      (setq tail (cdr (rplacd tail (list (if (consp pair) (cons (car pair) (cdr pair)) pair))))))))

;;; Trees
;;;
;;; A tree is a cons whose halves are trees, or anything else: a leaf.
;;; These functions go down both halves. They walk along the CDRs in a
;;; loop and call themselves only for a CAR, so a long list costs no stack.

(defun copy-tree (tree)
  (if (atom tree)
      tree
      (let* ((head (list nil)) (tail head))
        (do () ((atom tree) (rplacd tail tree) (cdr head))
          (setq tail (cdr (rplacd tail (list (copy-tree (car tree)))))
                tree (cdr tree))))))

;; TREE-EQUAL: two trees have the same shape, and their leaves pass the
;; test in pairs.
(defun %tree-equal (tree-1 tree-2 test negate)
  (do () ((or (atom tree-1) (atom tree-2))
          (if (or (consp tree-1) (consp tree-2))
              nil
              (%passes tree-1 test nil tree-2 negate)))
    (if (%tree-equal (car tree-1) (car tree-2) test negate)
        (setq tree-1 (cdr tree-1) tree-2 (cdr tree-2))
        (return nil))))

(defun tree-equal (tree-1 tree-2 &key test test-not)
  (%tree-equal tree-1 tree-2 (%test tree-equal test test-not) (if test-not t)))

;; SUBST and its five relations put NEW where a subtree or a leaf passes:
;; where it is ITEM by TEST, or, with no TEST, where the predicate ITEM is
;; true of it. A subtree that passes is not looked into. With CHANGE the
;; tree's own conses are written, which is what the three whose names
;; begin with N do; otherwise the tree is copied.
(defun %subst (new item test negate key tree change)
  (cond ((%passes item test key tree negate) new)
        ((atom tree) tree)
        (change
         (do ((rest tree)) (nil)
           (rplaca rest (%subst new item test negate key (car rest) t))
           (let ((next (cdr rest)))
             (cond ((%passes item test key next negate)
                    (rplacd rest new)
                    (return tree))
                   ((atom next) (return tree)))
             (setq rest next))))
        (t
         (let* ((head (list nil)) (tail head))
           (do () (nil)
             (setq tail (cdr (rplacd tail (list (%subst new item test negate key (car tree) nil))))
                   tree (cdr tree))
             (cond ((%passes item test key tree negate)
                    (rplacd tail new)
                    (return (cdr head)))
                   ((atom tree)
                    (rplacd tail tree)
                    (return (cdr head)))))))))

(defun subst (new old tree &key test test-not key)
  (%subst new old (%test subst test test-not) (if test-not t) key tree nil))

(defun subst-if (new predicate tree &key key)
  (%subst new predicate nil nil key tree nil))

(defun subst-if-not (new predicate tree &key key)
  (%subst new predicate nil t key tree nil))

(defun nsubst (new old tree &key test test-not key)
  (%subst new old (%test nsubst test test-not) (if test-not t) key tree t))

(defun nsubst-if (new predicate tree &key key)
  (%subst new predicate nil nil key tree t))

(defun nsubst-if-not (new predicate tree &key key)
  (%subst new predicate nil t key tree t))

;; SUBLIS makes several replacements at once: where a subtree or a leaf is
;; a key of the association list, it puts what goes with that key. The
;; test gets what KEY makes of the subtree first and the list's key second.
(defun %sublis-pair (alist tree test negate key)
  (let ((looked-at (if key (funcall key tree) tree)))
    (dolist (pair alist)
      (if (and pair (%passes looked-at test nil (car pair) negate))
          (return pair)))))

(defun %sublis (alist tree test negate key change)
  (let ((pair (%sublis-pair alist tree test negate key)))
    (cond (pair (cdr pair))
          ((atom tree) tree)
          (change
           (do ((rest tree)) (nil)
             (rplaca rest (%sublis alist (car rest) test negate key t))
             (let ((next (cdr rest)))
               (setq pair (%sublis-pair alist next test negate key))
               (cond (pair
                      (rplacd rest (cdr pair))
                      (return tree))
                     ((atom next) (return tree)))
               (setq rest next))))
          (t
           (let* ((head (list nil)) (tail head))
             (do () (nil)
               (setq tail (cdr (rplacd tail (list (%sublis alist (car tree) test negate key nil))))
                     tree (cdr tree)
                     pair (%sublis-pair alist tree test negate key))
               (cond (pair
                      (rplacd tail (cdr pair))
                      (return (cdr head)))
                     ((atom tree)
                      (rplacd tail tree)
                      (return (cdr head))))))))))

(defun sublis (alist tree &key test test-not key)
  (%sublis alist tree (%test sublis test test-not) (if test-not t) key nil))

(defun nsublis (alist tree &key test test-not key)
  (%sublis alist tree (%test nsublis test test-not) (if test-not t) key t))

;;; Lists as sets
;;;
;;; A list stands for a set here: what counts is which elements it has, and
;;; the order of the answer is nobody's promise. The test gets an element of
;;; the first list first and one of the second list second, each as KEY
;;; made it. The four whose names begin with N may use the conses of their
;;; lists again, and do not: they are the other four.

;; Whether LIST has an element that passes the test with KEYED, which KEY
;; made of an element of the other list. FIRST says that LIST is the first
;; of the two lists.
(defun %among (keyed list test negate key first)
  (do ((rest list (cdr rest))) ((null rest) nil)
    (let ((other (if key (funcall key (car rest)) (car rest))))
      (if (if (if first (funcall test other keyed) (funcall test keyed other))
              (if negate nil t)
              negate)
          (return t)))))

;; The elements of LIST that are among OTHER, or with MISSING the ones that
;; are not, put before RESULT.
(defun %those (list other test negate key first missing result)
  (dolist (element list result)
    (if (if (%among (if key (funcall key element) element) other test negate key first)
            (if missing nil t)
            missing)
        (setq result (cons element result)))))

(defun union (list-1 list-2 &key test test-not key)
  (%those list-2 list-1 (%test union test test-not) (if test-not t) key t t list-1))

(defun intersection (list-1 list-2 &key test test-not key)
  (%those list-1 list-2 (%test intersection test test-not) (if test-not t) key nil nil nil))

(defun set-difference (list-1 list-2 &key test test-not key)
  (%those list-1 list-2 (%test set-difference test test-not) (if test-not t) key nil t nil))

(defun set-exclusive-or (list-1 list-2 &key test test-not key)
  (let ((test (%test set-exclusive-or test test-not)) (negate (if test-not t)))
    (%those list-2 list-1 test negate key t t
            (%those list-1 list-2 test negate key nil t nil))))

(defun subsetp (list-1 list-2 &key test test-not key)
  (let ((test (%test subsetp test test-not)) (negate (if test-not t)))
    (dolist (element list-1 t)
      (unless (%among (if key (funcall key element) element) list-2 test negate key nil)
        (return nil)))))

(defun nunion (list-1 list-2 &rest keys)
  (apply #'union list-1 list-2 keys))

(defun nintersection (list-1 list-2 &rest keys)
  (apply #'intersection list-1 list-2 keys))

(defun nset-difference (list-1 list-2 &rest keys)
  (apply #'set-difference list-1 list-2 keys))

(defun nset-exclusive-or (list-1 list-2 &rest keys)
  (apply #'set-exclusive-or list-1 list-2 keys))

;;; Property lists
;;;
;;; A property list is a list of indicators, each followed by its value.

(defun getf (plist indicator &optional default)
  (do ((rest plist (cddr rest))) ((null rest) default)
    (if (eq (car rest) indicator) (return (cadr rest)))))

(defun get (symbol indicator &optional default)
  (getf (symbol-plist symbol) indicator default))

(defun %put (symbol indicator value)
  (do ((rest (symbol-plist symbol) (cddr rest)))
      ((null rest)
       (%set-symbol-plist symbol (list* indicator value (symbol-plist symbol))))
    (if (eq (car rest) indicator)
        (return (rplaca (cdr rest) value))))
  value)

;; What SETF of GET calls. The place can have a third form, the default
;; of GET: SETF evaluates it in its turn and the value goes nowhere.
(defun %set-get (symbol indicator value &optional (new nil new-p))
  (%put symbol indicator (if new-p new value)))

;; REMPROP takes an indicator and its value out of a symbol's property
;; list, and says whether it was there.
(defun remprop (symbol indicator)
  (let ((plist (symbol-plist symbol)))
    (cond ((null plist) nil)
          ((eq (car plist) indicator) (%set-symbol-plist symbol (cddr plist)) t)
          (t (%remf plist indicator)))))

;; COPY-SYMBOL makes a new symbol of the same name, in no package. With a
;; second argument that is true, the copy has the value of the first, its
;; function or its macro, and a copy of its property list. A special
;; operator stays with its own name: the copy gets none.
(defun copy-symbol (symbol &optional copy-properties)
  (let ((copy (make-symbol (symbol-name symbol))))
    (when copy-properties
      (if (boundp symbol)
          (set copy (symbol-value symbol)))
      (cond ((not (fboundp symbol)))
            ((macro-function symbol) (%set-macro-function copy (macro-function symbol)))
            ((functionp (symbol-function symbol)) (%set-symbol-function copy (symbol-function symbol))))
      (%set-symbol-plist copy (copy-list (symbol-plist symbol))))
    copy))

;; %PUTF gives the property list with the value under the indicator. When
;; the list has the indicator, %PUTF writes the value into the list and
;; gives the list itself. When it has not, %PUTF gives a new list that
;; begins with the indicator and the value. SETF of GETF calls it.
(defun %putf (plist indicator value)
  (do ((rest plist (cddr rest))) ((null rest) (list* indicator value plist))
    (when (eq (car rest) indicator)
      (rplaca (cdr rest) value)
      (return plist))))

;; GET-PROPERTIES looks for the first of several indicators, and gives the
;; indicator, its value, and the tail of the list that begins with it.
(defun get-properties (plist indicators)
  (do ((rest plist (cddr rest))) ((null rest) (values nil nil nil))
    (if (member (car rest) indicators :test #'eq)
        (return (values (car rest) (cadr rest) rest)))))

;; REMF takes an indicator and its value out of the property list in a
;; place, and says whether it was there. %REMF cuts one out that is not
;; the first; the first is cut by writing the place.
(defun %remf (plist indicator)
  (do ((rest (cdr plist) (cddr rest))) ((null (cdr rest)) nil)
    (when (eq (cadr rest) indicator)
      (rplacd rest (cdddr rest))
      (return t))))

(defmacro remf (place indicator &environment environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (let ((name (gensym)) (plist (gensym)))
      `(let* (,@bindings (,name ,indicator) (,plist ,read))
         (cond ((null ,plist) nil)
               ((eq (car ,plist) ,name)
                (setf ,read (cddr ,plist))
                t)
               (t (%remf ,plist ,name)))))))

;;; Functions that make a function

;; COMPLEMENT: a function that says the opposite of another.
(defun complement (function)
  (lambda (&rest arguments)
    (not (apply function arguments))))

;; CONSTANTLY: a function that gives one value, whatever it is called with.
(defun constantly (value)
  (lambda (&rest arguments)
    (declare (ignore arguments))
    value))

;;; Sequences
;;;
;;; What follows takes a list, a string or a vector. A list is walked, and
;;; a string or a vector is read by its places, with AREF: each function
;;; has the two ways written out. The ones that make a sequence make one of
;;; the kind that they were given.

;; What is no sequence is refused in the name of the function that was
;; given it, with a TYPE-ERROR, which is what the standard asks for.
(defun %none (name sequence)
  (%type-error sequence 'sequence "~A takes a list, a string or a vector, and ~S is none" name sequence))

;; The two ways through a sequence, and the refusal of what is none.
(defmacro %by-kind (name sequence walked read)
  `(cond ((listp ,sequence) ,walked)
         ((vectorp ,sequence) ,read)
         (t (%none ',name ,sequence))))

;; The sequence itself, for a function that hands it on to another and is
;; to refuse what is none in its own name first.
(defun %sequence (name sequence)
  (if (or (listp sequence) (vectorp sequence))
      sequence
      (%none name sequence)))

;; A new string or vector of LENGTH places, of the kind that LIKE is.
(defun %like (like length)
  (cond ((stringp like) (%make-string length (code-char 0)))
        ((bit-vector-p like) (make-array length :element-type 'bit))
        (t (%make-vector length nil))))

;; The same by the name of the kind, as %KIND gives it for a type.
(defun %of-kind (kind length)
  (cond ((eq kind 'string) (%make-string length (code-char 0)))
        ((eq kind 'bit-vector) (make-array length :element-type 'bit))
        (t (%make-vector length nil))))

(defun reverse (sequence)
  (%by-kind reverse sequence
    (let ((reversed nil))
      (dolist (item sequence reversed)
        (setq reversed (cons item reversed))))
    (let* ((length (length sequence)) (reversed (%like sequence length)))
      (dotimes (index length reversed)
        (%set-aref reversed index (aref sequence (- length index 1)))))))

;; NREVERSE may use the conses of its list again, and does not have to. A
;; string or a vector it turns round where it is: a program that does not
;; look at what NREVERSE gives counts on that.
(defun nreverse (sequence)
  (%by-kind nreverse sequence
    (reverse sequence)
    (do ((low 0 (1+ low)) (high (1- (length sequence)) (1- high))) ((>= low high) sequence)
      (let ((element (aref sequence low)))
        (%set-aref sequence low (aref sequence high))
        (%set-aref sequence high element)))))

;; FIND, POSITION and COUNT, each with its -IF and its -IF-NOT, look into a
;; list, a string or a vector: at the elements from START up to END, for the
;; first that passes, or for the last when FROM-END is true, or for how
;; many pass. %SEEK is the nine of them: it gives the number when COUNT is
;; true, and otherwise the element when ELEMENT is true and the element's
;; place when it is not. An element passes when TEST is true of ITEM and the
;; element, and when there is no TEST, when ITEM, a predicate then, is true
;; of it; with NEGATE it passes when that is false, which is what an
;; -IF-NOT and a :TEST-NOT ask for. KEY says what of the element is looked
;; at. The test is written into the loops and is no function, and it calls
;; nothing but what it was given: a call for every element is what a long
;; list costs, and where the evaluator walks this file every call is a
;; safe point, of EQ and of NOT as well.
(defmacro %passes (item test key element negate)
  (let ((looked-at (if key `(if ,key (funcall ,key ,element) ,element) element)))
    `(if (if ,test
             (funcall ,test ,item ,looked-at)
             (funcall ,item ,looked-at))
         (if ,negate nil t)
         ,negate)))

;; The function that :TEST and :TEST-NOT name between them, which is EQL
;; when neither is given.
(defmacro %test (name test test-not)
  `(if (and ,test ,test-not)
       (error "~A takes :TEST or :TEST-NOT, and not both" ',name)
       (or ,test-not ,test #'eql)))

;; The TYPE-ERROR for a part that a sequence has not got. Its datum is
;; the bound that is wrong: the start, which is an integer from 0 to the
;; length, or else the end, an integer from the start to the length. The
;; type is those integers, as ELT's is the places of a sequence. LENGTH
;; is NIL for a list that nobody measured, and the type has no upper end
;; then. SHOWN is the end that the words name. The substrate makes the
;; same condition for a string (no_part, kernel/lisp/builtin.c).
;; %WRONG-BOUND is the datum and the type, for the functions that have
;; words of their own.
(defun %wrong-bound (start end length)
  (if (and (integerp start) (>= start 0) (or (null length) (<= start length)))
      (list end (if length (list 'integer start length) (list 'integer start)))
      (list start (if length (list 'integer 0 length) (list 'integer 0)))))

(defun %no-part (sequence start end length shown)
  (let ((wrong (%wrong-bound start end length)))
    (%type-error (car wrong) (cadr wrong) "~S has no part from ~S to ~S" sequence start shown)))

;; Where the part ends that START and END name, which have to name one.
(defun %part-end (sequence start end)
  (let ((length (length sequence)))
    (if (and (integerp start) (or (null end) (integerp end))
             (<= 0 start (or end length) length))
        (or end length)
        (%no-part sequence start end length (or end length)))))

(defun %seek (name element count item test negate sequence start end from-end key)
  (cond ((listp sequence)
         ;; A list is walked once, and its length is nobody's business. That
         ;; it has not got the whole part shows when the walk comes to its
         ;; end before the part's, and never when what is looked for came
         ;; first: a program may name an end that is past the list. A walk
         ;; that stops at an end which is not NIL has no list in its hands,
         ;; and that end is the datum of a TYPE-ERROR (issue #335).
         (unless (or (and (eq start 0) (null end))
                     (and (integerp start) (>= start 0)
                          (or (null end) (and (integerp end) (>= end start)))))
           (%no-part sequence start end nil (or end (length sequence))))
         (let ((index 0) (found nil) (found-at nil) (passed 0) (backwards (and count from-end)))
           (do ((rest sequence (cdr rest)))
               ((or (atom rest) (and end (>= index end)))
                (cond ((and rest (atom rest) (not (and end (>= index end))))
                       (%type-error rest 'list "~A wants a list that ends with NIL, and ~S ends with ~S"
                                    name sequence rest))
                      ((< index (or end start)) ; the list ended first, and INDEX is its length
                       (%no-part sequence start end index (or end index)))))
             (cond ((< index start))
                   ;; COUNT from the end: the elements of the part are kept, the last one first.
                   (backwards (setq found (cons (car rest) found)))
                   ((%passes item test key (car rest) negate)
                    (if count
                        (setq passed (1+ passed))
                        (progn
                          (setq found (car rest) found-at index)
                          (unless from-end (return))))))
             (setq index (1+ index)))
           (when backwards
             (do ((rest found (cdr rest))) ((null rest))
               (if (%passes item test key (car rest) negate)
                   (setq passed (1+ passed)))))
           (cond (count passed)
                 (element found)
                 (t found-at))))
        ((vectorp sequence)
         (let ((end (%part-end sequence start end)))
           (cond ((and count from-end)
                  (let ((passed 0))
                    (do ((index (1- end) (1- index))) ((< index start) passed)
                      (if (%passes item test key (aref sequence index) negate)
                          (setq passed (1+ passed))))))
                 (count
                  (let ((passed 0))
                    (do ((index start (1+ index))) ((>= index end) passed)
                      (if (%passes item test key (aref sequence index) negate)
                          (setq passed (1+ passed))))))
                 (from-end
                  (do ((index (1- end) (1- index))) ((< index start) nil)
                    (when (%passes item test key (aref sequence index) negate)
                      (return (if element (aref sequence index) index)))))
                 (t
                  (do ((index start (1+ index))) ((>= index end) nil)
                    (when (%passes item test key (aref sequence index) negate)
                      (return (if element (aref sequence index) index))))))))
        (t (%none name sequence))))

(defun find (item sequence &key test test-not (start 0) end key from-end)
  (%seek 'find t nil item (%test find test test-not) (if test-not t) sequence start end from-end key))

(defun find-if (predicate sequence &key (start 0) end key from-end)
  (%seek 'find-if t nil predicate nil nil sequence start end from-end key))

(defun find-if-not (predicate sequence &key (start 0) end key from-end)
  (%seek 'find-if-not t nil predicate nil t sequence start end from-end key))

(defun position (item sequence &key test test-not (start 0) end key from-end)
  (%seek 'position nil nil item (%test position test test-not) (if test-not t)
         sequence start end from-end key))

(defun position-if (predicate sequence &key (start 0) end key from-end)
  (%seek 'position-if nil nil predicate nil nil sequence start end from-end key))

(defun position-if-not (predicate sequence &key (start 0) end key from-end)
  (%seek 'position-if-not nil nil predicate nil t sequence start end from-end key))

;; COUNT takes :FROM-END as the others do. The number is the same either
;; way; the test and the key are asked about the last element first, which
;; a function that counts its calls can tell.
(defun count (item sequence &key test test-not (start 0) end key from-end)
  (%seek 'count nil t item (%test count test test-not) (if test-not t) sequence start end from-end key))

(defun count-if (predicate sequence &key (start 0) end key from-end)
  (%seek 'count-if nil t predicate nil nil sequence start end from-end key))

(defun count-if-not (predicate sequence &key (start 0) end key from-end)
  (%seek 'count-if-not nil t predicate nil t sequence start end from-end key))

;; SEARCH looks in a sequence for a part of it that is like another
;; sequence, element for element, and gives the place where the first such
;; part begins, or the last with FROM-END. It reads both by their places,
;; so a list is made a vector first.
(defun %vector-of (name sequence)
  (cond ((listp sequence)
         (let ((vector (%make-vector (length sequence) nil)) (index 0))
           (dolist (element sequence vector)
             (%set-aref vector index element)
             (setq index (1+ index)))))
        ((vectorp sequence) sequence)
        (t (%none name sequence))))

;; Whether two elements match: TEST is true of what KEY makes of each, the
;; first before the second, or false of them with NEGATE, as for a :TEST-NOT.
(defmacro %matches (test key negate one other)
  `(if (if ,key
           (funcall ,test (funcall ,key ,one) (funcall ,key ,other))
           (funcall ,test ,one ,other))
       (if ,negate nil t)
       ,negate))

(defun search (part sequence &key test test-not key from-end (start1 0) end1 (start2 0) end2)
  (let* ((test (%test search test test-not)) (negate (if test-not t))
         (sought (%vector-of 'search part)) (text (%vector-of 'search sequence))
         (end1 (%part-end part start1 end1)) (end2 (%part-end sequence start2 end2))
         (last (- end2 (- end1 start1))))
    (do ((at (if from-end last start2) (if from-end (1- at) (1+ at))))
        ((or (< at start2) (> at last)) nil)
      (when (do ((here start1 (1+ here)) (there at (1+ there))) ((>= here end1) t)
              (unless (%matches test key negate (aref sought here) (aref text there))
                (return nil)))
        (return at)))))

;; MISMATCH holds two sequences against each other, element for element,
;; and gives the place in the first where they stop matching, which is
;; where the shorter one ends when all that it has matches, or NIL when
;; nothing differs. With FROM-END it goes from the ends back, and gives the
;; place behind the last element of the first that does not match.
(defun mismatch (sequence1 sequence2 &key test test-not key from-end (start1 0) end1 (start2 0) end2)
  (let* ((test (%test mismatch test test-not)) (negate (if test-not t))
         (one (%vector-of 'mismatch (%sequence 'mismatch sequence1)))
         (other (%vector-of 'mismatch (%sequence 'mismatch sequence2)))
         (end1 (%part-end sequence1 start1 end1)) (end2 (%part-end sequence2 start2 end2)))
    (if from-end
        (do ((here end1 (1- here)) (there end2 (1- there)))
            ((or (<= here start1) (<= there start2))
             (if (and (= here start1) (= there start2)) nil here))
          (unless (%matches test key negate (aref one (1- here)) (aref other (1- there)))
            (return here)))
        (do ((here start1 (1+ here)) (there start2 (1+ there)))
            ((or (>= here end1) (>= there end2))
             (if (and (= here end1) (= there end2)) nil here))
          (unless (%matches test key negate (aref one here) (aref other there))
            (return here))))))

;; ELT is the element at a place of a sequence, counted from 0, and SETF
;; writes it. A place that the sequence has not got is a TYPE-ERROR, for a
;; list too, where NTH would give NIL. %ELEMENT is where both look: the cons
;; of a list that holds the element, or the place itself in a string or a
;; vector, which ends where its fill pointer says. The length of a list is
;; asked for only when the walk came to its end, so that a list that leads
;; back into itself is never counted.
(defun %element (sequence index)
  (let* ((count (if (integerp index) (>= index 0)))
         (place (%by-kind elt sequence
                  (if count (nthcdr index sequence))
                  (if count (if (< index (length sequence)) index)))))
    (if (if (listp sequence) (consp place) place)
        place
        (%type-error index (if count `(integer 0 (,(length sequence))) '(integer 0))
                     "~S has no element ~S" sequence index))))

(defun elt (sequence index)
  (let ((place (%element sequence index)))
    (if (consp place) (car place) (aref sequence place))))

(defun %set-elt (sequence index value)
  (let ((place (%element sequence index)))
    (if (consp place) (%set-car place value) (%set-aref sequence place value))))

;; COPY-SEQ is a new sequence with the same elements.
(defun copy-seq (sequence)
  (subseq (%sequence 'copy-seq sequence) 0))

;; FILL puts one thing into every place of a part of a sequence, and
;; REPLACE the elements of a part of another sequence, as many as both
;; parts have. Both change the sequence where it is and give it back. What
;; REPLACE copies out of the sequence that it writes to is as it was before.
(defun fill (sequence item &key (start 0) end)
  (let ((end (%part-end (%sequence 'fill sequence) start end)))
    (%by-kind fill sequence
      (do ((rest (nthcdr start sequence) (cdr rest)) (index start (1+ index))) ((>= index end))
        (rplaca rest item))
      (do ((index start (1+ index))) ((>= index end))
        (%set-aref sequence index item)))
    sequence))

(defun replace (sequence1 sequence2 &key (start1 0) end1 (start2 0) end2)
  (let ((end1 (%part-end (%sequence 'replace sequence1) start1 end1))
        (end2 (%part-end (%sequence 'replace sequence2) start2 end2))
        (from (%vector-of 'replace sequence2)))
    (if (eq from sequence1)
        (setq from (subseq from 0)))
    (%by-kind replace sequence1
      (do ((rest (nthcdr start1 sequence1) (cdr rest)) (index start1 (1+ index)) (there start2 (1+ there)))
          ((or (>= index end1) (>= there end2)))
        (rplaca rest (aref from there)))
      (do ((index start1 (1+ index)) (there start2 (1+ there)))
          ((or (>= index end1) (>= there end2)))
        (%set-aref sequence1 index (aref from there))))
    sequence1))

;; How many :COUNT lets go: NIL for all that there are, or an integer, and
;; one below zero is none.
(defun %count (name count)
  (cond ((null count) nil)
        ((integerp count) (if (< count 0) 0 count))
        (t (%type-error count '(or null integer)
                        "~A takes an integer for :COUNT, or NIL for all there are, and ~S is neither" name count))))

;; A sequence of the kind of LIKE with the elements of ITEMS, a vector,
;; that are not marked in GONE, a vector as long: LEFT of them.
(defun %kept (like items gone left)
  (if (listp like)
      (let ((kept nil))
        (do ((index (1- (length gone)) (1- index))) ((< index 0) kept)
          (unless (aref gone index)
            (setq kept (cons (aref items index) kept)))))
      (let ((kept (%like like left)) (place 0))
        (dotimes (index (length gone) kept)
          (unless (aref gone index)
            (%set-aref kept place (aref items index))
            (setq place (1+ place)))))))

;; What REMOVE and DELETE, each with its -IF and its -IF-NOT, leave of a
;; sequence: a new one of its kind without the elements that pass. DELETE
;; may use up the sequence that it is given, and does not: it is REMOVE
;; under another name.
;;
;; Most calls look at the whole of the sequence and say nothing of how
;; many are to go. A list is walked once then and a string or a vector
;; read once, as they were when REMOVE took no more than that, and FROM-END
;; changes nothing but the order that the test is called in.
(defun %without (name item test negate sequence start end count from-end key)
  (cond ((not (and (eql start 0) (null end) (null count)))
         (%without-some name item test negate sequence start end count from-end key))
        ((listp sequence)
         (let* ((head (list nil)) (tail head))
           (dolist (element sequence (cdr head))
             (unless (%passes item test key element negate)
               (setq tail (cdr (rplacd tail (list element))))))))
        ((vectorp sequence)
         (let ((kept nil) (left 0))
           (dotimes (index (length sequence))
             (let ((element (aref sequence index)))
               (unless (%passes item test key element negate)
                 (setq kept (cons element kept) left (1+ left)))))
           (let ((made (%like sequence left)))
             (dolist (element kept made)
               (setq left (1- left))
               (%set-aref made left element)))))
        (t (%none name sequence))))

;; The same for a part of the sequence, from START to END, and for COUNT
;; of them at most: the first ones that pass, or the last ones with
;; FROM-END. The elements are looked at by their places, so a list is made
;; a vector first.
(defun %without-some (name item test negate sequence start end count from-end key)
  (let* ((items (%vector-of name (%sequence name sequence)))
         (end (%part-end sequence start end))
         (count (%count name count))
         (length (length items))
         (gone (%make-vector length nil))
         (left length))
    (do ((index (if from-end (1- end) start) (if from-end (1- index) (1+ index))))
        ((or (eql count 0) (if from-end (< index start) (>= index end))))
      (when (%passes item test key (aref items index) negate)
        (%set-aref gone index t)
        (setq left (1- left))
        (if count (setq count (1- count)))))
    (%kept sequence items gone left)))

(defun remove (item sequence &key test test-not (start 0) end count key from-end)
  (%without 'remove item (%test remove test test-not) (if test-not t) sequence start end count from-end key))

(defun remove-if (predicate sequence &key (start 0) end count key from-end)
  (%without 'remove-if predicate nil nil sequence start end count from-end key))

(defun remove-if-not (predicate sequence &key (start 0) end count key from-end)
  (%without 'remove-if-not predicate nil t sequence start end count from-end key))

(defun delete (item sequence &key test test-not (start 0) end count key from-end)
  (%without 'delete item (%test delete test test-not) (if test-not t) sequence start end count from-end key))

(defun delete-if (predicate sequence &key (start 0) end count key from-end)
  (%without 'delete-if predicate nil nil sequence start end count from-end key))

(defun delete-if-not (predicate sequence &key (start 0) end count key from-end)
  (%without 'delete-if-not predicate nil t sequence start end count from-end key))

;; SUBSTITUTE and NSUBSTITUTE, each with its -IF and its -IF-NOT, put
;; something new in the place of the elements of the part from START to END
;; that pass, COUNT of them at most. The N ones change the sequence that
;; they are given, where it is, and give it back; the others change a copy
;; of it. A list is made a vector for the look, and written back.
(defun %substitute (name new item test negate sequence start end count from-end key)
  (let* ((items (%vector-of name sequence))
         (end (%part-end sequence start end))
         (count (%count name count)))
    (do ((index (if from-end (1- end) start) (if from-end (1- index) (1+ index))))
        ((or (eql count 0) (if from-end (< index start) (>= index end))))
      (when (%passes item test key (aref items index) negate)
        (%set-aref items index new)
        (if count (setq count (1- count)))))
    (if (listp sequence)
        (do ((rest sequence (cdr rest)) (index 0 (1+ index))) ((null rest))
          (rplaca rest (aref items index))))
    sequence))

(defun nsubstitute (new old sequence &key test test-not (start 0) end count key from-end)
  (%substitute 'nsubstitute new old (%test nsubstitute test test-not) (if test-not t)
               (%sequence 'nsubstitute sequence) start end count from-end key))

(defun nsubstitute-if (new predicate sequence &key (start 0) end count key from-end)
  (%substitute 'nsubstitute-if new predicate nil nil (%sequence 'nsubstitute-if sequence) start end count from-end key))

(defun nsubstitute-if-not (new predicate sequence &key (start 0) end count key from-end)
  (%substitute 'nsubstitute-if-not new predicate nil t (%sequence 'nsubstitute-if-not sequence)
               start end count from-end key))

(defun substitute (new old sequence &key test test-not (start 0) end count key from-end)
  (%substitute 'substitute new old (%test substitute test test-not) (if test-not t)
               (subseq (%sequence 'substitute sequence) 0) start end count from-end key))

(defun substitute-if (new predicate sequence &key (start 0) end count key from-end)
  (%substitute 'substitute-if new predicate nil nil (subseq (%sequence 'substitute-if sequence) 0)
               start end count from-end key))

(defun substitute-if-not (new predicate sequence &key (start 0) end count key from-end)
  (%substitute 'substitute-if-not new predicate nil t (subseq (%sequence 'substitute-if-not sequence) 0)
               start end count from-end key))

;; REMOVE-DUPLICATES leaves one of the elements of the part from START to
;; END that match, as the test sees it: the last of them, an element going
;; when one after it matches, or with FROM-END the first, an element going
;; when one that stays before it matches. The test is given the element
;; that may go first. DELETE-DUPLICATES is the same under another name, as
;; DELETE is REMOVE.
(defun %once (name sequence test negate start end key from-end)
  (let* ((items (%vector-of name (%sequence name sequence)))
         (end (%part-end sequence start end))
         (length (length items))
         (gone (%make-vector length nil))
         (left length))
    (do ((index start (1+ index))) ((>= index end))
      (when (if from-end
                (do ((other start (1+ other))) ((>= other index) nil)
                  (unless (aref gone other)
                    (if (%matches test key negate (aref items index) (aref items other))
                        (return t))))
                (do ((other (1+ index) (1+ other))) ((>= other end) nil)
                  (if (%matches test key negate (aref items index) (aref items other))
                      (return t))))
        (%set-aref gone index t)
        (setq left (1- left))))
    (%kept sequence items gone left)))

(defun remove-duplicates (sequence &key test test-not (start 0) end key from-end)
  (%once 'remove-duplicates sequence (%test remove-duplicates test test-not) (if test-not t) start end key from-end))

(defun delete-duplicates (sequence &key test test-not (start 0) end key from-end)
  (%once 'delete-duplicates sequence (%test delete-duplicates test test-not) (if test-not t) start end key from-end))

;; EVERY, SOME, NOTANY and NOTEVERY ask a predicate about the elements of
;; a sequence, or of several, of any kinds together: the first of each,
;; then the second, as far as the shortest goes. EVERY stops at the first
;; answer that is NIL, and SOME at the first that is not, which is what it
;; gives. NOTANY is true when SOME finds nothing, and NOTEVERY when EVERY
;; is not. %ASKED is the walk of the four: it stops at the first true
;; answer and gives it when TRUE says so, and at the first NIL otherwise;
;; at the end of the shortest sequence it gives NIL for the one and T for
;; the other. One sequence has its two ways written out, and more go
;; through the walk of MAP below.
(defun %asked (name predicate sequence more true)
  (if more
      (progn
        (%map name predicate (cons sequence more) nil
              (lambda (index value)
                (declare (ignore index))
                (if true
                    (if value (return-from %asked value))
                    (unless value (return-from %asked nil)))))
        (not true))
      (cond ((listp sequence)
             (dolist (item sequence (not true))
               (let ((value (funcall predicate item)))
                 (if true
                     (if value (return value))
                     (unless value (return nil))))))
            ((vectorp sequence)
             (dotimes (index (length sequence) (not true))
               (let ((value (funcall predicate (aref sequence index))))
                 (if true
                     (if value (return value))
                     (unless value (return nil))))))
            (t (%none name sequence)))))

(defun every (predicate sequence &rest more)
  (%asked 'every predicate sequence more nil))

(defun some (predicate sequence &rest more)
  (%asked 'some predicate sequence more t))

(defun notany (predicate sequence &rest more)
  (not (%asked 'notany predicate sequence more t)))

(defun notevery (predicate sequence &rest more)
  (not (%asked 'notevery predicate sequence more nil)))

;; REDUCE of nothing, with no :INITIAL-VALUE, is what the function gives
;; when it is called with no arguments: 0 for +, and an error for a function
;; that takes no fewer than one.
(defun reduce (function sequence &key key from-end (start 0) end (initial-value nil initial-value-p))
  (if (or key from-end end (not (eq start 0)))
      (%reduce-part function sequence key from-end start end initial-value initial-value-p)
      (%by-kind reduce sequence
        (if (or initial-value-p sequence)
            (let ((value (if initial-value-p initial-value (car sequence))))
              (dolist (item (if initial-value-p sequence (cdr sequence)) value)
                (setq value (funcall function value item))))
            (funcall function))
        (let ((length (length sequence)))
          (if (or initial-value-p (> length 0))
              (let ((value (if initial-value-p initial-value (aref sequence 0))))
                (do ((index (if initial-value-p 0 1) (1+ index))) ((>= index length) value)
                  (setq value (funcall function value (aref sequence index)))))
              (funcall function))))))

;; REDUCE of a part of a sequence, from START up to END; of what KEY makes
;; of each element; or from the last element to the first with FROM-END,
;; when the function is given the element first and what it has so far
;; second. The part is read by its places, so a list is made a vector.
(defun %reduce-part (function sequence key from-end start end value valued)
  (let* ((end (%by-kind reduce sequence
                (%part-end sequence start end)
                (%part-end sequence start end)))
         (items (%vector-of 'reduce sequence))
         (index (if from-end (1- end) start))
         (step (if from-end -1 1)))
    (if (and (not valued) (= start end))
        (funcall function)
        (progn
          (unless valued
            (setq value (if key (funcall key (aref items index)) (aref items index))
                  index (+ index step)))
          (do () ((if from-end (< index start) (>= index end)) value)
            (let ((item (aref items index)))
              (if key (setq item (funcall key item)))
              (setq value (if from-end (funcall function item value) (funcall function value item))
                    index (+ index step))))))))

;; MAP calls a function with an element of each sequence, the first of
;; each, then the second, as far as the shortest goes, and makes a sequence
;; of what the function gave: of the kind that its first argument names,
;; as for MAKE-SEQUENCE below, or nothing when that is NIL. MAP-INTO puts what the
;; function gave into a sequence that is there, as far as that one goes.
;; %MAP is the walk of both: it hands each value to STORE, when there is
;; one, and stops after LIMIT calls when there is a limit.
(defun %map (name function sequences limit store)
  (let ((rests (copy-list sequences)) (index 0))
    (dolist (sequence sequences)
      (cond ((listp sequence))
            ((vectorp sequence)
             (if (or (null limit) (< (length sequence) limit))
                 (setq limit (length sequence))))
            (t (%none name sequence))))
    (loop
      (if (and limit (>= index limit)) (return index))
      (let ((arguments nil))
        (do ((rest rests (cdr rest))) ((null rest))
          (let ((sequence (car rest)))
            (cond ((consp sequence)
                   (setq arguments (cons (car sequence) arguments))
                   (rplaca rest (cdr sequence)))
                  ((null sequence) (return-from %map index))
                  (t (setq arguments (cons (aref sequence index) arguments))))))
        (let ((value (apply function (reverse arguments))))
          (if store (funcall store index value))))
      (setq index (1+ index)))))

(defun map (type function sequence &rest more)
  ;; a type that names no kind of sequence is refused before the function is called
  (if type (%kind 'map type nil))
  (let* ((head (list nil)) (tail head)
         (count (%map 'map function (cons sequence more) nil
                      (if type
                          (lambda (index value)
                            (declare (ignore index))
                            (setq tail (cdr (rplacd tail (list value)))))))))
    (if type
        (let ((kind (%kind 'map type count)))
          (if (eq kind 'list)
              (cdr head)
              (%into (cdr head) (%of-kind kind count)))))))

(defun map-into (result function &rest sequences)
  (%by-kind map-into result
    (let ((rest result))
      (%map 'map-into function sequences (length result)
            (lambda (index value)
              (declare (ignore index))
              (rplaca rest value)
              (setq rest (cdr rest)))))
    ;; A fill pointer does not stop MAP-INTO: it fills the vector as far as
    ;; there is room, and then the fill pointer says how far it came.
    (if (array-has-fill-pointer-p result)
        (setf (fill-pointer result)
              (%map 'map-into function sequences (array-total-size result)
                    (lambda (index value) (%set-aref result index value))))
        (%map 'map-into function sequences (length result)
              (lambda (index value) (%set-aref result index value)))))
  result)

;; SORT may use up the list it is given, and does not: it makes a new one,
;; by merging, and what the predicate does not tell apart stays in the
;; order it was in. A string or a vector is sorted where it is: its
;; elements are sorted as a list and put back, since a program that does
;; not look at what SORT gives counts on finding them there.
(defun %merge (a b predicate key)
  (let* ((head (list nil)) (tail head))
    (loop
      (cond ((null a) (rplacd tail b) (return (cdr head)))
            ((null b) (rplacd tail a) (return (cdr head)))
            ((funcall predicate (funcall key (car b)) (funcall key (car a)))
             (setq tail (cdr (rplacd tail (list (car b))))
                   b (cdr b)))
            (t
             (setq tail (cdr (rplacd tail (list (car a))))
                   a (cdr a)))))))

(defun %sort (list predicate key)
  (if (null (cdr list))
      list
      (let ((half (floor (length list) 2)))
        (%merge (%sort (subseq list 0 half) predicate key)
                (%sort (nthcdr half list) predicate key)
                predicate key))))

;; The elements of a sequence as a list, which is the sequence itself when
;; it is one; and the elements of a list put into a string or a vector,
;; from its first place on.
(defun %list-of (name sequence)
  (cond ((listp sequence) sequence)
        ((vectorp sequence)
         (do ((index (1- (length sequence)) (1- index)) (list nil (cons (aref sequence index) list)))
             ((< index 0) list)))
        (t (%none name sequence))))

(defun %into (list into)
  (do ((rest list (cdr rest)) (index 0 (1+ index))) ((null rest) into)
    (%set-aref into index (car rest))))

(defun %sorted (name sequence predicate key)
  (let ((sorted (%sort (%list-of name sequence) predicate (or key #'identity))))
    (if (listp sequence)
        sorted
        (%into sorted sequence))))

(defun sort (sequence predicate &key key)
  (%sorted 'sort sequence predicate key))

;; STABLE-SORT is to keep the order of what the predicate does not tell
;; apart, which SORT here does as well.
(defun stable-sort (sequence predicate &key key)
  (%sorted 'stable-sort sequence predicate key))

;; MERGE makes one sequence of two that are each in the order of the
;; predicate, in that order as well; where the predicate does not tell two
;; elements apart, the one of the first sequence comes first. It may use up
;; the two, and does not. What it makes is of the kind that its first
;; argument names, as for MAKE-SEQUENCE below.
(defun merge (type sequence1 sequence2 predicate &key key)
  (let* ((merged (%merge (%list-of 'merge sequence1) (%list-of 'merge sequence2) predicate (or key #'identity)))
         (kind (%kind 'merge type (length merged))))
    (if (eq kind 'list)
        merged
        (%into merged (%of-kind kind (length merged))))))

;; A sequence of a kind that a type names, of so many elements, each of
;; them what :INITIAL-ELEMENT says: when nothing is said, NIL in a list, 0
;; in a vector, and in a string the character of code 0, as MAKE-LIST,
;; MAKE-ARRAY and MAKE-STRING have it.
;;
;; How many is a count, an integer that is not negative.
(defun %size (name size)
  (if (if (integerp size) (>= size 0))
      size
      (%type-error size '(integer 0) "~A takes a count, an integer that is not negative, and ~S is not one" name size)))

;; The kind of sequence that TYPE names, LIST, VECTOR or STRING, for a
;; function that is to make one of SIZE elements. The names are LIST, NULL
;; and CONS; VECTOR and SIMPLE-VECTOR; STRING and SIMPLE-STRING; and a list
;; that begins with one of the vectors' or the strings' names, where
;; (VECTOR CHARACTER) is a string too. A type that names none of those is
;; refused, and so is a size that the type does not allow: the 3 of
;; (VECTOR T 3), the none of NULL, the one or more of CONS. A size of NIL
;; is one that is not known yet, and only the type is looked at.
;;
;; A type that is none of the names is SUBTYPEP's to say, once
;; lisp/clos.lisp is loaded (issue #501, since 0.0.252): a class, a type
;; of DEFTYPE's, (ARRAY T (*)), an OR of types. %KIND-ASKED is that file's,
;; and gives the kind, or NIL for a type that names no kind of sequence.
(defun %kind (name type size)
  (let* ((word (if (consp type) (car type) type))
         (rest (if (consp type) (cdr type)))
         (kind (cond ((member word '(list null cons)) 'list)
                     ((member word '(string simple-string base-string simple-base-string)) 'string)
                     ((member word '(bit-vector simple-bit-vector)) 'bit-vector)
                     ((eq word 'simple-vector) 'vector)
                     ((eq word 'vector)
                      ;; what the vector is to hold decides its kind, as MAKE-ARRAY decides it
                      (let ((holds (if (and rest (not (eq (car rest) '*)))
                                       (upgraded-array-element-type (car rest))
                                       t)))
                        (cond ((eq holds 'character) 'string)
                              ((eq holds 'bit) 'bit-vector)
                              (t 'vector))))))
         (wanted (cond ((eq word 'null) 0)
                       ((eq word 'vector) (cadr rest))
                       ((eq kind 'list) nil)
                       (t (car rest)))))
    (cond (kind
           (unless (or (null size)
                       (if (eq word 'cons) (> size 0) (or (null wanted) (eq wanted '*) (eql wanted size))))
             (%type-error size (if (eq word 'cons) '(integer 1) (list 'eql wanted))
                          "~A cannot make a ~S of ~S elements" name type size))
           kind)
          ((if (fboundp '%kind-asked) (%kind-asked name type size)))
          (t (%type-error type '(member list vector string)
                          "~A makes a list, a vector or a string, and the type ~S names none of them" name type)))))

(defun make-sequence (type size &key (initial-element nil given))
  (let ((kind (%kind 'make-sequence type (%size 'make-sequence size))))
    (cond ((eq kind 'list) (make-list size :initial-element initial-element))
          ((eq kind 'string) (%make-string size (if given initial-element (code-char 0))))
          ((eq kind 'bit-vector) (make-array size :element-type 'bit :initial-element (if given initial-element 0)))
          (t (%make-vector size (if given initial-element 0))))))

;; CONCATENATE makes one sequence of the elements of several, in their
;; order: a new one, of the kind that its first argument names, as for
;; MAKE-SEQUENCE above. The sequences can be of any kinds together. Strings
;; that are to be one string go to the substrate, which copies each of them
;; whole (%STRING-APPEND, kernel/lisp/builtin.c): that is how most programs
;; call it.
(defun concatenate (type &rest sequences)
  (if (and (eq type 'string)
           (dolist (sequence sequences t)
             (unless (stringp sequence) (return nil))))
      (apply #'%string-append sequences)
      (let ((size 0))
        (dolist (sequence sequences)
          (setq size (+ size (length (%sequence 'concatenate sequence)))))
        (let ((kind (%kind 'concatenate type size)))
          (if (eq kind 'list)
              (let* ((head (list nil)) (tail head))
                (dolist (sequence sequences (cdr head))
                  (if (listp sequence)
                      (dolist (item sequence)
                        (setq tail (cdr (rplacd tail (list item)))))
                      (dotimes (index (length sequence))
                        (setq tail (cdr (rplacd tail (list (aref sequence index)))))))))
              (let ((made (%of-kind kind size)) (place 0))
                (dolist (sequence sequences made)
                  (if (listp sequence)
                      (dolist (item sequence)
                        (%set-aref made place item)
                        (setq place (1+ place)))
                      (dotimes (index (length sequence))
                        (%set-aref made place (aref sequence index))
                        (setq place (1+ place)))))))))))

;;; Numbers
;;;
;;; The sums are in C (kernel/lisp/builtin.c), for an integer, a ratio and
;;; a float, and ABS with them, which has a zero to put right. What is even
;;; is an integer: LOGAND refuses a float, where REM would take one.

(defun zerop (n) (= n 0))
(defun plusp (n) (> n 0))
(defun minusp (n) (< n 0))
(defun evenp (n) (= (logand n 1) 0))
(defun oddp (n) (not (evenp n)))

;; The largest and the smallest are of real numbers: the comparison refuses
;; anything else, and so does the one number that comes alone.
(defun max (n &rest more)
  (unless (realp n)
    (%type-error n 'real "MAX takes real numbers, and ~S is not one" n))
  (dolist (other more n)
    (if (> other n) (setq n other))))

(defun min (n &rest more)
  (unless (realp n)
    (%type-error n 'real "MIN takes real numbers, and ~S is not one" n))
  (dolist (other more n)
    (if (< other n) (setq n other))))

;; The functions whose answer is no fraction are in C as well: SQRT, EXP,
;; LOG, SIN, COS and TAN, and ISQRT beside them, whose answer is an integer
;; (kernel/lisp/float.c, builtin.c). PI is the double float nearest to it.
(defconstant pi 3.141592653589793d0)

;; How far a fixnum goes either way: 62 bits and a sign. An integer past
;; one of the two is a bignum, an object in the heap that is as long as
;; the integer needs (kernel/lisp/integer.c).
(defconstant most-positive-fixnum 4611686018427387903)
(defconstant most-negative-fixnum -4611686018427387904)

;; The ends of the two kinds of float, and the least float that changes 1
;; when it is added to it or taken from it. Each is written as the printer
;; writes it, which reads back as the same float: the least ones are
;; denormalized, and the least normalized ones stand beside them. A short
;; float is a single float here and a long float is a double one, so each
;; of the sixteen values has two names.
(defconstant most-positive-single-float 3.4028235e38)
(defconstant most-negative-single-float -3.4028235e38)
(defconstant least-positive-single-float 1.0e-45)
(defconstant least-negative-single-float -1.0e-45)
(defconstant least-positive-normalized-single-float 1.1754944e-38)
(defconstant least-negative-normalized-single-float -1.1754944e-38)
(defconstant single-float-epsilon 5.960465e-8)
(defconstant single-float-negative-epsilon 2.9802326e-8)
(defconstant most-positive-double-float 1.7976931348623157d308)
(defconstant most-negative-double-float -1.7976931348623157d308)
(defconstant least-positive-double-float 5.0d-324)
(defconstant least-negative-double-float -5.0d-324)
(defconstant least-positive-normalized-double-float 2.2250738585072014d-308)
(defconstant least-negative-normalized-double-float -2.2250738585072014d-308)
(defconstant double-float-epsilon 1.1102230246251568d-16)
(defconstant double-float-negative-epsilon 5.551115123125784d-17)
(defconstant most-positive-short-float most-positive-single-float)
(defconstant most-negative-short-float most-negative-single-float)
(defconstant least-positive-short-float least-positive-single-float)
(defconstant least-negative-short-float least-negative-single-float)
(defconstant least-positive-normalized-short-float least-positive-normalized-single-float)
(defconstant least-negative-normalized-short-float least-negative-normalized-single-float)
(defconstant short-float-epsilon single-float-epsilon)
(defconstant short-float-negative-epsilon single-float-negative-epsilon)
(defconstant most-positive-long-float most-positive-double-float)
(defconstant most-negative-long-float most-negative-double-float)
(defconstant least-positive-long-float least-positive-double-float)
(defconstant least-negative-long-float least-negative-double-float)
(defconstant least-positive-normalized-long-float least-positive-normalized-double-float)
(defconstant least-negative-normalized-long-float least-negative-normalized-double-float)
(defconstant long-float-epsilon double-float-epsilon)
(defconstant long-float-negative-epsilon double-float-negative-epsilon)

;; A power of a rational to an integer is made of squares: the base is
;; squared once for every bit of the power, and the squares that stand
;; where the power has a 1 are multiplied. To a power below zero it is 1
;; divided by the power above zero, a ratio or an integer, and a division
;; by zero for the base 0. A power that no fixnum holds leaves 0, 1 and -1
;; what they are, and of any other base the result has more bits than any
;; memory: it is refused before the first square, where the squares would
;; go on for hours until the heap is full. A power of a float, or to a
;; float or a ratio, is e to the power times the logarithm, which the
;; substrate works out as SBCL has the C library do it: multiplying a
;; float by itself so many times comes to another last digit. A number
;; below zero to a power that is no whole number is a complex number,
;; which the substrate makes as well (%POWER, kernel/lisp/builtin.c).
;;
;; A complex number with rational parts to an integer is made of squares
;; too, and is exact: #C(0 1) to the power 2 is -1. Every other power
;; where one of the two is complex is %COMPLEX-POWER's, below.
(defun expt (base power)
  (cond ((and (or (complexp base) (complexp power))
              (not (and (integerp power) (rationalp (realpart base)))))
         (%complex-power base power))
        ((or (floatp base) (not (integerp power)))
         (%power base power))
        ((< power 0)
         (if (eql base 0)
             (error (%make-condition 'division-by-zero "division by zero"
                                     (list 'operation 'expt 'operands (list base power))))
             (/ (expt base (- power)))))
        ((%fixnump power)
         (let ((result 1))
           (do () ((= power 0) result)
             (if (oddp power) (setq result (* result base)))
             (setq power (ash power -1))
             (if (> power 0) (setq base (* base base))))))
        ((eql base 0) 0)
        ((eql base 1) 1)
        ((eql base -1) (if (evenp power) 1 -1))
        ((complexp base)
         (error "EXPT does not raise the complex number ~S to a power as large as ~S" base power))
        (t (error (%make-condition 'storage-condition
                                   (if (integerp base)
                                       "the heap is full: there is no room for an integer that large"
                                       "the heap is full: there is no room for a ratio that large")
                                   nil)))))

;; A power where the base or the power is a complex number, by the steps
;; of SBCL 2.6.10 (EXPT in its src/code/irrat.lisp), so that the floats
;; come out as its floats:
;;
;;   a complex base to a rational power is the power of how far the base
;;   is from zero, turned by the power times the base's angle, and a base
;;   of floats to the power 0 is 1 as a complex number of its kind;
;;
;;   any other is e to the power times the logarithm of the base, where
;;   the power is not zero and the base is not: a power of zero gives 1,
;;   in the kind that the two make together, and a base of zero gives
;;   zero when the power's real part is above zero;
;;
;;   and where the power holds double floats, the base is made double
;;   floats before its logarithm is taken.
(defun %complex-power (base power)
  (unless (numberp base)
    (%type-error base 'number "EXPT takes a number, and ~S is not one" base))
  (unless (numberp power)
    (%type-error power 'number "EXPT takes a number, and ~S is not one" power))
  (cond ((rationalp power)
         (if (and (= power 0) (floatp (realpart base)))
             (1+ (* base 0))
             (* (expt (abs base) power) (cis (* power (phase base))))))
        (t
         (when (and (%double-float-p (realpart power)) (not (%double-float-p (realpart base))))
           (setq base (if (complexp base)
                          (complex (float (realpart base) 1d0) (float (imagpart base) 1d0))
                          (float base 1d0))))
         (cond ((= power 0) (1+ (* base power)))
               ((and (= base 0) (> (realpart power) 0)) (* base power))
               (t (exp (* power (log base))))))))

;; Whether a number is a double float.
(defun %double-float-p (number)
  (and (floatp number) (eql number (float number 1d0))))

;; A number here is an integer, a ratio, a float or a complex number, which
;; is two of those (kernel/lisp/builtin.c, Julio's issue #437). REALP,
;; COMPLEXP, RATIONALP, NUMERATOR, DENOMINATOR, COMPLEX, REALPART, IMAGPART
;; and PHASE are the substrate's.

;; The integer that a function was given, which it refuses in its own
;; name when it is none.
(defun %integer (name integer)
  (if (integerp integer)
      integer
      (%type-error integer 'integer "~A takes an integer, and ~S is not one" name integer)))

;; The conjugate of a complex number has the other sign before its
;; imaginary part. A real number is its own.
(defun conjugate (number)
  (cond ((complexp number) (complex (realpart number) (- (imagpart number))))
        ((numberp number) number)
        (t (%type-error number 'number "CONJUGATE takes a number, and ~S is not one" number))))

;; The complex number that is 1 away from zero at an angle: its real part
;; is the cosine of the angle and its imaginary part the sine.
(defun cis (angle)
  (if (realp angle)
      (complex (cos angle) (sin angle))
      (%type-error angle 'real "CIS takes a real number, and ~S is not one" angle)))

;; SIGNUM says which side of zero a number is on: -1, 0 or 1 for an
;; integer or a ratio, and for a float the same as a float of its kind,
;; where a zero is given back as it came, with its sign. Of a complex
;; number it is the number that lies the same way from zero and 1 away
;; from it, and a zero is given back as it came.
(defun signum (number)
  (cond ((rationalp number)
         (cond ((> number 0) 1) ((< number 0) -1) (t 0)))
        ((floatp number)
         (cond ((> number 0) (float 1 number)) ((< number 0) (float -1 number)) (t number)))
        ((complexp number)
         (if (= number 0) number (/ number (abs number))))
        (t (%type-error number 'number "SIGNUM takes a number, and ~S is not one" number))))

;; GCD is the greatest integer that divides every one of its arguments,
;; and 0 for none; LCM the least that every one of them divides, and 1 for
;; none. Neither answer is below zero. Euclid's way is in C, for two
;; integers (%GCD, kernel/lisp/integer.c).
(defun gcd (&rest integers)
  (let ((divisor 0))
    (dolist (integer integers divisor)
      (setq divisor (%gcd divisor (%integer 'gcd integer))))))

(defun lcm (&rest integers)
  (let ((multiple 1))
    (dolist (integer integers multiple)
      (setq multiple (if (or (= (%integer 'lcm integer) 0) (= multiple 0))
                         0
                         (* (truncate multiple (gcd multiple integer)) (abs integer)))))))

;; The bits of an integer. An integer below zero is the ones' complement
;; of one that is not, with a 1 in every place above its last 0: LOGNOT
;; turns it into the other, and the two have the same length.
;; INTEGER-LENGTH is how many bits an integer takes without its sign,
;; which the substrate counts (kernel/lisp/integer.c), and
;; LOGCOUNT how many of them are 1, or 0 in an integer below zero. LOGBITP
;; says whether the bit in a place is 1, where place 0 is the lowest, and
;; a place above them all holds the sign. LOGTEST says whether two
;; integers have a 1 in the same place.
(defun logcount (integer)
  (let ((bits (%integer 'logcount integer)) (count 0))
    (if (< bits 0) (setq bits (lognot bits)))
    (do () ((= bits 0) count)
      (setq bits (logand bits (1- bits)) count (1+ count)))))

(defun logbitp (index integer)
  (%integer 'logbitp integer)
  (unless (if (integerp index) (>= index 0))
    (%type-error index 'unsigned-byte "LOGBITP takes the place of a bit, an integer that is not negative, and ~S is not one" index))
  (if (>= index (integer-length integer))
      (< integer 0)
      (/= (logand integer (ash 1 index)) 0)))

(defun logtest (integer1 integer2)
  (/= (logand (%integer 'logtest integer1) (%integer 'logtest integer2)) 0))

;; The ways to combine two integers bit by bit that LOGAND, LOGIOR, LOGXOR
;; and LOGNOT do not name themselves: each is one of those of the two
;; integers, of which C1 or C2 turns the first or the second round before,
;; and NAND, NOR and EQV turn the answer round after. LOGEQV takes any
;; number of integers, as LOGXOR does, and is -1 for none.
(defun logandc1 (integer1 integer2)
  (logand (lognot (%integer 'logandc1 integer1)) (%integer 'logandc1 integer2)))

(defun logandc2 (integer1 integer2)
  (logand (%integer 'logandc2 integer1) (lognot (%integer 'logandc2 integer2))))

(defun logorc1 (integer1 integer2)
  (logior (lognot (%integer 'logorc1 integer1)) (%integer 'logorc1 integer2)))

(defun logorc2 (integer1 integer2)
  (logior (%integer 'logorc2 integer1) (lognot (%integer 'logorc2 integer2))))

;; A field of the bits of an integer: SIZE of them, of which the lowest is
;; in the place POSITION. BYTE names one, as the cons of the two, which is
;; what SBCL makes of it; the standard does not say. LDB reads the field
;; as a number of its own, and DPB gives the integer with the low bits of
;; another number in the field. MASK-FIELD and DEPOSIT-FIELD do the same
;; and leave the field in its place: the one gives the integer with
;; nothing but the field, and the other takes the field of the new number
;; where it lies there. A field reaches as far up as it says: above the
;; bits of an integer below zero are ones, as far as anybody looks.
(defun byte (size position)
  (unless (and (integerp size) (>= size 0))
    (%type-error size 'unsigned-byte "BYTE takes how many bits a field has, an integer that is not negative, and ~S is not one" size))
  (unless (and (integerp position) (>= position 0))
    (%type-error position 'unsigned-byte
                 "BYTE takes the place of a field's lowest bit, an integer that is not negative, and ~S is not one" position))
  (cons size position))

(defun %field (name field)
  (if (and (consp field) (integerp (car field)) (>= (car field) 0) (integerp (cdr field)) (>= (cdr field) 0))
      field
      (%type-error field 'cons "~A takes a field of bits, which BYTE makes, and ~S is none" name field)))

(defun byte-size (bytespec)
  (car (%field 'byte-size bytespec)))

(defun byte-position (bytespec)
  (cdr (%field 'byte-position bytespec)))

;; An integer with ones in the field and nowhere else.
(defun %field-mask (field)
  (ash (1- (ash 1 (car field))) (cdr field)))

(defun ldb (bytespec integer)
  (let ((field (%field 'ldb bytespec)))
    (logand (ash (%integer 'ldb integer) (- (cdr field))) (1- (ash 1 (car field))))))

(defun ldb-test (bytespec integer)
  (/= (logand (%integer 'ldb-test integer) (%field-mask (%field 'ldb-test bytespec))) 0))

(defun mask-field (bytespec integer)
  (logand (%integer 'mask-field integer) (%field-mask (%field 'mask-field bytespec))))

(defun dpb (newbyte bytespec integer)
  (let* ((field (%field 'dpb bytespec)) (mask (%field-mask field)))
    (logior (logand (%integer 'dpb integer) (lognot mask))
            (logand (ash (%integer 'dpb newbyte) (cdr field)) mask))))

(defun deposit-field (newbyte bytespec integer)
  (let ((mask (%field-mask (%field 'deposit-field bytespec))))
    (logior (logand (%integer 'deposit-field integer) (lognot mask))
            (logand (%integer 'deposit-field newbyte) mask))))

(defun lognand (integer1 integer2)
  (lognot (logand (%integer 'lognand integer1) (%integer 'lognand integer2))))

(defun lognor (integer1 integer2)
  (lognot (logior (%integer 'lognor integer1) (%integer 'lognor integer2))))

(defun logeqv (&rest integers)
  (let ((bits -1))
    (dolist (integer integers bits)
      (setq bits (lognot (logxor bits (%integer 'logeqv integer)))))))

;; BOOLE does any of the sixteen by its number, which a program names by
;; one of these constants: there are sixteen ways to make a bit of two.
(defconstant boole-clr 0)
(defconstant boole-set 1)
(defconstant boole-1 2)
(defconstant boole-2 3)
(defconstant boole-c1 4)
(defconstant boole-c2 5)
(defconstant boole-and 6)
(defconstant boole-ior 7)
(defconstant boole-xor 8)
(defconstant boole-eqv 9)
(defconstant boole-nand 10)
(defconstant boole-nor 11)
(defconstant boole-andc1 12)
(defconstant boole-andc2 13)
(defconstant boole-orc1 14)
(defconstant boole-orc2 15)

(defun boole (operation integer1 integer2)
  (let ((a (%integer 'boole integer1)) (b (%integer 'boole integer2)))
    (case operation
      (0 0)
      (1 -1)
      (2 a)
      (3 b)
      (4 (lognot a))
      (5 (lognot b))
      (6 (logand a b))
      (7 (logior a b))
      (8 (logxor a b))
      (9 (lognot (logxor a b)))
      (10 (lognot (logand a b)))
      (11 (lognot (logior a b)))
      (12 (logand (lognot a) b))
      (13 (logand a (lognot b)))
      (14 (logior (lognot a) b))
      (15 (logior a (lognot b)))
      (t (%type-error operation '(integer 0 15)
                      "BOOLE takes one of its sixteen operations, BOOLE-AND and the others, and ~S is none" operation)))))

;;; The time of day
;;;
;;; A time is a count of seconds since 1900 began in Greenwich, which is
;;; what GET-UNIVERSAL-TIME gives (kernel/lisp/builtin.c). A day is counted
;;; as kernel/timer.c counts it, from the first of March of a year that can
;;; be divided by 400, where the leap days fall at the ends of the years, of
;;; the fours of years and of the centuries: 693901 such days had gone by
;;; when 1900 began, on a Monday.

;; What a time is at a place, in nine values: the second, the minute, the
;; hour, the day of the month, the month, the year, the day of the week,
;; which is 0 for a Monday and 6 for a Sunday, whether daylight saving time
;; is in force, which nothing here knows, so NIL, and the time zone.
;; TIME-ZONE is how many hours the place is behind Greenwich, 5 for New York
;; in winter, -1 for Berlin and -11/2 for India: a part of an hour is a
;; ratio, so many seconds of it (issue #209). When none is given it is
;; what CLARA:*TIME-ZONE* says.
(defun decode-universal-time (time &optional (time-zone clara::*time-zone*))
  (unless (and (integerp time) (>= time 0))
    (error "a time is a count of seconds since 1900 began, an integer that is not negative, and ~S is not one" time))
  (unless (and (rationalp time-zone) (<= -24 time-zone 24) (integerp (* 3600 time-zone)))
    (error "a time zone is so many hours behind Greenwich, from -24 to 24, and ~S is not one" time-zone))
  (let* ((there (- time (* 3600 time-zone)))
         (days (floor there 86400))
         (seconds (- there (* 86400 days)))
         (count (+ days 693901))
         (era (floor count 146097))
         (of-era (- count (* 146097 era)))
         (year-of-era (floor (- (+ of-era (floor of-era 36524)) (floor of-era 1460) (floor of-era 146096)) 365))
         (of-year (- of-era (- (+ (* 365 year-of-era) (floor year-of-era 4)) (floor year-of-era 100))))
         (part (floor (+ (* 5 of-year) 2) 153))
         (month (if (< part 10) (+ part 3) (- part 9))))
    (values (mod seconds 60) (mod (floor seconds 60) 60) (floor seconds 3600)
            (+ (- of-year (floor (+ (* 153 part) 2) 5)) 1)
            month
            (+ year-of-era (* 400 era) (if (<= month 2) 1 0))
            (mod days 7)
            nil
            time-zone)))

;; What time it is, in those nine values: an error on a machine that does
;; not know.
(defun get-decoded-time ()
  (decode-universal-time (get-universal-time)))

;; The time that a second, a minute, an hour, a day of a month, a month
;; and a year are at a place: what DECODE-UNIVERSAL-TIME takes apart again.
;; A year below 100 is the year that ends so and lies within fifty years of
;; this one, which the machine has to know. TIME-ZONE is how many hours the
;; place is behind Greenwich, and what CLARA:*TIME-ZONE* says when none is
;; given; it can be a part of an hour as well, so many seconds of it.
(defun encode-universal-time (second minute hour date month year &optional (time-zone clara::*time-zone*))
  (unless (and (integerp second) (<= 0 second 59) (integerp minute) (<= 0 minute 59) (integerp hour) (<= 0 hour 23))
    (error "a time of day is a second and a minute from 0 to 59 and an hour from 0 to 23, and not ~S, ~S and ~S"
           second minute hour))
  (unless (and (integerp date) (<= 1 date 31) (integerp month) (<= 1 month 12))
    (error "a day is from 1 to 31 and a month from 1 to 12, and not ~S and ~S" date month))
  (unless (and (integerp year) (>= year 0))
    (error "a year is an integer that is not negative, and not ~S" year))
  (unless (and (rationalp time-zone) (<= -24 time-zone 24) (integerp (* 3600 time-zone)))
    (error "a time zone is so many hours behind Greenwich, from -24 to 24, and ~S is not one" time-zone))
  (let* ((year (if (< year 100)
                   (let ((now (nth-value 5 (get-decoded-time))))
                     (+ year (* 100 (ceiling (- now 50 year) 100))))
                   year))
         (years (if (<= month 2) (- year 1) year))
         (era (floor years 400))
         (year-of-era (- years (* 400 era)))
         (of-year (+ (floor (+ (* 153 (if (> month 2) (- month 3) (+ month 9))) 2) 5) (- date 1)))
         (days (- (+ (* 146097 era) (* 365 year-of-era) (floor year-of-era 4) (- (floor year-of-era 100)) of-year)
                  693901))
         (time (+ second (* 60 minute) (* 3600 hour) (* 86400 days) (* 3600 time-zone))))
    (if (< time 0)
        (error "a time is a count of seconds since 1900 began in Greenwich, and that day is before it"))
    time))

;;; Characters, strings and vectors

;; One more than the highest code that a character has: Unicode ends at
;; #x10FFFF. What a keyboard hands on for a key that types no character is
;; a code from here on (lisp/input.lisp).
(defconstant char-code-limit #x110000)

;; CHAR= and its eleven relations, CHARACTER, CHAR-INT, CHAR-NAME and
;; NAME-CHAR are in C (kernel/lisp/builtin.c).

;; A string without the characters of BAG at its ends: STRING-TRIM takes
;; them off both, STRING-LEFT-TRIM off the start and STRING-RIGHT-TRIM off
;; the end, and none of them looks further than the first character that
;; is not in BAG. BAG is a list, a string or a vector of characters, and
;; STRING may be a symbol or a character, which stand for a string as they
;; do for STRING. With nothing to take off, what comes back is the string
;; itself and no copy of it, as in SBCL.
(defun %trim (name bag string left right)
  (unless (or (listp bag) (vectorp bag))
    (%type-error bag 'sequence "~A takes the characters to take off as a list, a string or a vector, and ~S is none"
                 name bag))
  (let* ((string (string string)) (start 0) (end (length string)))
    (if left
        (do () ((or (= start end) (not (find (char string start) bag :test #'char=))))
          (setq start (1+ start))))
    (if right
        (do () ((or (= start end) (not (find (char string (1- end)) bag :test #'char=))))
          (setq end (1- end))))
    (if (and (= start 0) (= end (length string)))
        string
        (%substring string start end))))

(defun string-trim (bag string) (%trim 'string-trim bag string t t))
(defun string-left-trim (bag string) (%trim 'string-left-trim bag string t nil))
(defun string-right-trim (bag string) (%trim 'string-right-trim bag string nil t))

;; The case of a string's letters. STRING-UPCASE, STRING-DOWNCASE and
;; STRING-CAPITALIZE give a new string, of what a string, a symbol or a
;; character stands for. The three whose names begin with an N change the
;; string that they are given, which has to be one, and give it back.
;; :START and :END name the part whose letters change, and the rest stays
;; as it is. To capitalize is to begin every word with a capital and to go
;; on in small letters. A word is a run of letters and digits, and the
;; part's first character begins one. The letters are those of ASCII, as
;; everywhere here. HOW is :UP, :DOWN or :CAPITALIZE. A call that names no
;; part goes to the function in C (kernel/lisp/builtin.c, `recased`).
(defun %recase (string start end how)
  (let ((end (%part-end string start end)) (inside nil))
    (do ((index start (1+ index))) ((>= index end) string)
      (let ((c (char string index)))
        (%set-char string index
                   (cond ((eq how :up) (char-upcase c))
                         ((eq how :down) (char-downcase c))
                         (inside (char-downcase c))
                         (t (char-upcase c))))
        (setq inside (alphanumericp c))))))

;; What a string, a symbol or a character stands for, as a string, for
;; the function NAME: anything else is refused in that function's name.
(defun %stringy (name x)
  (if (or (stringp x) (symbolp x) (characterp x))
      (string x)
      (%type-error x '(or string symbol character)
                   "~A wants a string, a symbol or a character, and ~S is not one" name x)))

(defun string-upcase (string &key (start 0) end)
  (let ((string (%stringy 'string-upcase string)))
    (if (and (eql start 0) (null end))
        (%string-upcase string)
        (%recase (copy-seq string) start end :up))))

(defun string-downcase (string &key (start 0) end)
  (let ((string (%stringy 'string-downcase string)))
    (if (and (eql start 0) (null end))
        (%string-downcase string)
        (%recase (copy-seq string) start end :down))))

(defun string-capitalize (string &key (start 0) end)
  (%recase (copy-seq (%stringy 'string-capitalize string)) start end :capitalize))

(defun %nstring (name string start end how)
  (if (stringp string)
      (%recase string start end how)
      (%type-error string 'string "~A changes a string where it is, and ~S is not one" name string)))

(defun nstring-upcase (string &key (start 0) end)
  (%nstring 'nstring-upcase string start end :up))

(defun nstring-downcase (string &key (start 0) end)
  (%nstring 'nstring-downcase string start end :down))

(defun nstring-capitalize (string &key (start 0) end)
  (%nstring 'nstring-capitalize string start end :capitalize))

;; Where the blanks end that begin at INDEX of a string, or END when they
;; go on that far. A blank is a space, a tab, or one of the three
;; characters that end a line or a page.
(defun %past-blanks (string index end)
  (do () ((or (= index end)
              (let ((code (char-code (char string index))))
                (not (or (= code 32) (<= 9 code 10) (<= 12 code 13)))))
          index)
    (setq index (1+ index))))

;; The integer that is written out in a string, or in its part from START
;; up to END: blanks, a sign when there is one, and digits of the RADIX,
;; which is ten when nothing is said. The second value is where the look
;; stopped. The string has to hold that and blanks after it, and nothing
;; else, or it is a PARSE-ERROR; with JUNK-ALLOWED it may go on with
;; anything, the look stops behind the last digit, and a string that does
;; not begin with an integer gives NIL. The digits may be as many as the
;; string holds: an integer that no fixnum holds comes out a bignum.
(defun parse-integer (string &key (start 0) end (radix 10) junk-allowed)
  (unless (stringp string)
    (%type-error string 'string "PARSE-INTEGER takes a string, and ~S is not one" string))
  (unless (and (integerp radix) (<= 2 radix 36))
    (%type-error radix '(integer 2 36) "PARSE-INTEGER takes a radix, an integer from 2 to 36, and ~S is not one" radix))
  (let* ((end (%part-end string start end))
         (index (%past-blanks string start end))
         (minus (and (< index end) (char= (char string index) #\-)))
         (integer nil))
    (when (and (< index end) (or minus (char= (char string index) #\+)))
      (setq index (1+ index)))
    (loop
      (let ((weight (and (< index end) (digit-char-p (char string index) radix))))
        (unless weight (return))
        (setq integer (+ (* (or integer 0) radix) (if minus (- weight) weight))
              index (1+ index))))
    (unless junk-allowed
      (setq index (%past-blanks string index end))
      (unless (and integer (= index end))
        (error (%make-condition 'parse-error
                                (%plainly (format nil (if integer
                                                          "PARSE-INTEGER found more than an integer in ~S"
                                                          "PARSE-INTEGER found no integer in ~S")
                                                  string))
                                nil))))
    (values integer index)))

;; A new string of LENGTH characters, each of them INITIAL-ELEMENT. When
;; nothing is said it is the character of code 0, which is what SBCL fills
;; a string with: a program gets the same string here and there. There is
;; one kind of character, so :ELEMENT-TYPE can only name a type of
;; characters, and changes nothing.
;; The element type NIL makes a vector of that type, which is a string that
;; holds nothing (issue #613).
(defun make-string (length &key (initial-element (code-char 0) elementp) (element-type 'character))
  (let ((kind (upgraded-array-element-type element-type)))
    (cond ((eq kind 'character) (%make-string length initial-element))
          ((null kind)
           (if elementp
               (make-array length :element-type nil :initial-element initial-element)
               (make-array length :element-type nil)))
          (t (error "MAKE-STRING makes a string of characters, and ~S is no type of them" element-type)))))

;;; Arrays
;;;
;;; A simple vector and a simple string are objects of their own. Every
;;; other array is a header beside its elements, which
;;; kernel/lisp/builtin.c describes: an array with a fill pointer, one
;;; that can grow, one of bits, one with more or fewer dimensions than
;;; one, and one that shares the elements of another array. The header is
;;; a structure of the type %ARRAY, and the function %ARRAY makes one.
;;; AREF, LENGTH and the printer are in C and read both kinds.

;; The type of a header, as DEFSTRUCT writes a type down. The reader makes
;; its arrays with this list too, and has made it already when it read an
;; array before this file (array_type, kernel/lisp/builtin.c).
(defvar %array '(%array fill-pointer elements dimensions kind adjustable offset total))

(defun %array (fill-pointer elements dimensions kind adjustable offset total)
  (%make-structure %array fill-pointer elements dimensions kind adjustable offset total))

;; An array has fewer dimensions than ARRAY-RANK-LIMIT, and a dimension
;; and the whole are below the other two.
(defconstant array-rank-limit 8)
(defconstant array-dimension-limit 4294967296)
(defconstant array-total-size-limit 4294967296)

;; The types of numbers that a program names most often for the elements
;; of an array: FIXNUM, SINGLE-FLOAT, (UNSIGNED-BYTE 8). An array for one
;; of them holds anything. They are known by name because SUBTYPEP takes
;; some twenty microseconds, and MAKE-ARRAY would ask it three times.
(defun %number-type-p (type)
  (if (consp type)
      (and (member (car type) '(unsigned-byte signed-byte))
           (consp (cdr type)) (integerp (cadr type)) (> (cadr type) 1) (null (cddr type)))
      (member type '(fixnum bignum integer ratio float single-float double-float number real rational complex))))

;; What the elements of an array can be, for the type that :ELEMENT-TYPE
;; names. There are four kinds: T for anything, CHARACTER for a string,
;; BIT, and NIL for the type that nothing is of. Common Lisp calls this
;; upgrading the type. The commonest names are known here. This file
;; exports the names of the types of characters and of bits, so that they
;; are the symbols that every package means. Any other type is SUBTYPEP's
;; to say, once lisp/clos.lisp is loaded, and is T before.
(defun upgraded-array-element-type (type &optional environment)
  (declare (ignore environment))
  (cond ((eq type t) t)
        ((null type) nil)
        ((eq type 'bit) 'bit)
        ((member type '(character base-char standard-char)) 'character)
        ((%number-type-p type) t)
        ((not (fboundp 'subtypep)) t)
        ((subtypep type nil) nil)
        ((subtypep type 'bit) 'bit)
        ((subtypep type 'character) 'character)
        (t t)))

(defun %not-array (name object)
  (%type-error object 'array "~A takes an array, and ~S is none" name object))

;; How many elements an array of those dimensions has.
(defun %product (dimensions)
  (let ((total 1))
    (dolist (dimension dimensions total)
      (setq total (* total dimension)))))

;; The same for dimensions that were just handed over: each is a count,
;; and there are fewer of them than ARRAY-RANK-LIMIT.
(defun %total (name dimensions)
  (let ((rank 0))
    (dolist (dimension dimensions)
      (%size name dimension)
      (setq rank (1+ rank)))
    (if (>= rank array-rank-limit)
        (error "~A takes fewer than ~D dimensions, and ~S has ~D" name array-rank-limit dimensions rank))
    (%product dimensions)))

;; An element that an array of a kind is to be filled with, or the one
;; that it is filled with when nothing is said: 0, and in a string the
;; character of code 0.
(defun %filling (name kind given element)
  (cond ((not given) (if (eq kind 'character) (code-char 0) 0))
        ((eq kind t) element)
        ((eq kind 'character)
         (if (characterp element)
             element
             (%type-error element 'character "~A makes an array of characters, and ~S is none" name element)))
        ((eq kind 'bit)
         (if (or (eql element 0) (eql element 1))
             element
             (%type-error element 'bit "~A makes an array of bits, and ~S is neither 0 nor 1" name element)))
        (t (%type-error element nil "~A makes an array that can hold nothing, and was given ~S for it" name element))))

;; :INITIAL-CONTENTS: the elements as sequences inside sequences, one
;; level for each dimension. PLACE is where the part begins in the whole
;; array, and what comes back is where the next part begins.
(defun %contents (name array dimensions contents place)
  (cond ((null dimensions)
         (%array-set array place contents)
         (1+ place))
        ((and (or (listp contents) (vectorp contents)) (= (length contents) (car dimensions)))
         (if (listp contents)
             (dolist (part contents place)
               (setq place (%contents name array (cdr dimensions) part place)))
             (dotimes (index (length contents) place)
               (setq place (%contents name array (cdr dimensions) (aref contents index) place)))))
        (t (error "~A needs a sequence of ~D elements in its :INITIAL-CONTENTS where it has ~S"
                  name (car dimensions) contents))))

;; The array that another is to be displaced to: one that holds the same
;; kind of element and has enough elements from the offset on.
(defun %displaced (name to offset kind total)
  (unless (arrayp to)
    (%not-array name to))
  (unless (eq (array-element-type to) kind)
    (error "~A cannot displace an array of the element type ~S to ~S, whose elements are ~S"
           name kind to (array-element-type to)))
  (unless (and (integerp offset) (<= 0 offset) (<= (+ offset total) (array-total-size to)))
    (error "~S has no ~D elements from ~S on for another array to share" to total offset))
  to)

;; MAKE-ARRAY. The dimensions are a count for a vector, or a list of
;; counts. :ELEMENT-TYPE says what the array can hold, :INITIAL-ELEMENT or
;; :INITIAL-CONTENTS what it begins with. A vector with :FILL-POINTER
;; counts only so many of its elements as its length, and VECTOR-PUSH
;; moves that on. One made with :ADJUSTABLE, or with a fill pointer, can
;; grow where it is (ADJUST-ARRAY, VECTOR-PUSH-EXTEND). :DISPLACED-TO
;; makes an array that has no elements of its own and shares another's,
;; from :DISPLACED-INDEX-OFFSET on.
(defun make-array (dimensions &key (element-type t) (initial-element nil elementp)
                                   (initial-contents nil contentsp) adjustable fill-pointer
                                   displaced-to (displaced-index-offset 0))
  ;; The commonest call by far is for a simple vector, and has a line of its own.
  (if (and (integerp dimensions) (eq element-type t)
           (not contentsp) (not adjustable) (not fill-pointer) (not displaced-to))
      (%make-vector dimensions (if elementp initial-element 0))
      (%make-array (if (listp dimensions) dimensions (list dimensions))
                   (upgraded-array-element-type element-type)
                   elementp initial-element contentsp initial-contents
                   adjustable fill-pointer displaced-to displaced-index-offset)))

(defun %make-array (dimensions kind elementp element contentsp contents adjustable fill-pointer to offset)
  (let ((total (%total 'make-array dimensions))
        (vector (and dimensions (null (cdr dimensions)))))
    (if (and elementp contentsp)
        (error "MAKE-ARRAY takes :INITIAL-ELEMENT or :INITIAL-CONTENTS, and not both"))
    (if (and to (or elementp contentsp))
        (error "MAKE-ARRAY takes nothing to fill a displaced array with: its elements are the other array's"))
    (if (and fill-pointer (not vector))
        (error "only a vector has a fill pointer, and MAKE-ARRAY was asked for one with the dimensions ~S"
               dimensions))
    (unless (or (member fill-pointer '(nil t))
                (and (integerp fill-pointer) (<= 0 fill-pointer total)))
      (error "~S is no fill pointer for a vector of ~S places" fill-pointer total))
    (let* ((elements (cond (to (%displaced 'make-array to offset kind total))
                           ((eq kind 'character)
                            (%make-string total (%filling 'make-array kind elementp element)))
                           ;; A vector of the element type NIL is a string that holds nothing (issue #613):
                           ;; its places lie in a string, which no program reads or writes.
                           ((and vector (null kind))
                            (%filling 'make-array kind elementp element)
                            (%make-string total (code-char 0)))
                           (t (%make-vector total (%filling 'make-array kind elementp element)))))
           (array (if (and vector (member kind '(t character)) (not fill-pointer) (not adjustable) (not to))
                      elements
                      (%array (cond ((eq fill-pointer t) total)
                                    (fill-pointer))
                              elements dimensions kind
                              (if (or adjustable fill-pointer) t)
                              (if to offset)
                              total))))
      (if contentsp
          (%contents 'make-array array dimensions contents 0))
      array)))

;; What an array is, beyond its elements. C answers ARRAYP, ARRAY-RANK,
;; ARRAY-DIMENSIONS, ARRAY-TOTAL-SIZE and ARRAY-ELEMENT-TYPE. A fill
;; pointer does not shorten a dimension: only LENGTH and the functions on
;; sequences stop there.
(defun adjustable-array-p (array)
  (cond ((%structure-p array '%array) (if (%structure-ref array '%array 4) t))
        ((arrayp array) nil)
        (t (%not-array 'adjustable-array-p array))))

(defun array-has-fill-pointer-p (array)
  (cond ((%structure-p array '%array) (if (%structure-ref array '%array 0) t))
        ((arrayp array) nil)
        (t (%not-array 'array-has-fill-pointer-p array))))

;; The array that an array is displaced to and where it begins there, or
;; NIL and 0 for an array with elements of its own.
(defun array-displacement (array)
  (cond ((and (%structure-p array '%array) (%structure-ref array '%array 5))
         (values (%structure-ref array '%array 1) (%structure-ref array '%array 5)))
        ((arrayp array) (values nil 0))
        (t (%not-array 'array-displacement array))))

(defun array-dimension (array axis)
  (let ((dimensions (array-dimensions array)))
    (if (and (integerp axis) (<= 0 axis) (< axis (length dimensions)))
        (nth axis dimensions)
        (%type-error axis (list 'integer 0 (list (length dimensions)))
                     "~S has ~D dimensions, and ~S is the number of none" array (length dimensions) axis))))

;; The subscripts of an array against its dimensions: %SUBSCRIPTS gives
;; the place they name in the whole array, counted row by row, or NIL
;; when one of them lies outside.
(defun %subscripts (name array subscripts)
  (let ((dimensions (array-dimensions array)) (place 0))
    (unless (= (length subscripts) (length dimensions))
      (error "~A was given ~D subscripts for ~S, which has ~D dimensions"
             name (length subscripts) array (length dimensions)))
    (do ((rest subscripts (cdr rest)) (sizes dimensions (cdr sizes))) ((null rest) place)
      (unless (integerp (car rest))
        (%type-error (car rest) 'integer "~A takes integers for subscripts, and ~S is none" name (car rest)))
      (if (and (<= 0 (car rest)) (< (car rest) (car sizes)))
          (setq place (+ (* place (car sizes)) (car rest)))
          (return nil)))))

(defun array-in-bounds-p (array &rest subscripts)
  (if (%subscripts 'array-in-bounds-p array subscripts) t))

(defun array-row-major-index (array &rest subscripts)
  (or (%subscripts 'array-row-major-index array subscripts)
      (error "~S has no element at the subscripts ~S" array subscripts)))

(defun fill-pointer (vector)
  (if (and (%structure-p vector '%array) (%structure-ref vector '%array 0))
      (%structure-ref vector '%array 0)
      (%type-error vector '(and vector (satisfies array-has-fill-pointer-p))
                   "~S is not a vector with a fill pointer" vector)))

(defun %set-fill-pointer (vector fill-pointer)
  (fill-pointer vector)
  (let ((room (array-total-size vector)))
    (unless (and (integerp fill-pointer) (<= 0 fill-pointer room))
      (error "~S is no fill pointer for a vector of ~S places" fill-pointer room))
    (%structure-set vector '%array 0 fill-pointer)))

;; The elements that an array has at subscripts which other dimensions
;; have too, put at those subscripts of new elements. FROM and TO are
;; where a part begins in the old elements and in the new, and OLD and
;; DIMENSIONS the dimensions that are left to go through of each.
(defun %carry (array old new dimensions from to)
  (if (null old)
      (%array-set new to (%array-ref array from))
      (let ((old-step (%product (cdr old))) (new-step (%product (cdr dimensions))))
        (dotimes (index (min (car old) (car dimensions)))
          (%carry array (cdr old) new (cdr dimensions) (+ from (* index old-step)) (+ to (* index new-step)))))))

;; ADJUST-ARRAY gives an array other dimensions, as many as it had. It
;; keeps the elements whose subscripts the new dimensions still have, and
;; fills the rest with :INITIAL-ELEMENT; or it takes all of them from
;; :INITIAL-CONTENTS, or shares another array's with :DISPLACED-TO. An
;; array that can grow is changed where it is and stays the object that
;; it was. Any other is left alone, and what comes back is a new array.
(defun adjust-array (array dimensions &key (element-type nil typep) (initial-element nil elementp)
                                           (initial-contents nil contentsp) (fill-pointer nil fill-pointer-p)
                                           displaced-to (displaced-index-offset 0))
  (let* ((dimensions (if (listp dimensions) dimensions (list dimensions)))
         (old (array-dimensions array))
         (kind (array-element-type array))
         (header (%structure-p array '%array))
         (filled (if header (%structure-ref array '%array 0)))
         (total (%total 'adjust-array dimensions)))
    (unless (= (length dimensions) (length old))
      (error "ADJUST-ARRAY keeps the number of dimensions: ~S has ~D of them, and ~S is ~D"
             array (length old) dimensions (length dimensions)))
    (if (and typep (not (eq (upgraded-array-element-type element-type) kind)))
        (error "ADJUST-ARRAY keeps what an array can hold: the elements of ~S are ~S, and not ~S"
               array kind element-type))
    (if (and elementp contentsp)
        (error "ADJUST-ARRAY takes :INITIAL-ELEMENT or :INITIAL-CONTENTS, and not both"))
    (if (and displaced-to (or elementp contentsp))
        (error "ADJUST-ARRAY takes nothing to fill a displaced array with: its elements are the other array's"))
    (cond ((and fill-pointer-p fill-pointer (null filled))
           (error "~S has no fill pointer to set" array))
          ((eq fill-pointer t) (setq filled total))
          (fill-pointer (setq filled fill-pointer)))
    (if (and filled (not (and (integerp filled) (<= 0 filled total))))
        (error "~S is no fill pointer for a vector of ~S places" filled total))
    (let ((elements (cond (displaced-to (%displaced 'adjust-array displaced-to displaced-index-offset kind total))
                          ((eq kind 'character)
                           (%make-string total (%filling 'adjust-array kind elementp initial-element)))
                          (t (%make-vector total (%filling 'adjust-array kind elementp initial-element))))))
      (cond (displaced-to)
            (contentsp
             ;; Through a header of its own, which holds a vector of bits to bits.
             (%contents 'adjust-array (%array nil elements dimensions kind nil nil total) dimensions initial-contents 0))
            (t (%carry array old elements dimensions 0 0)))
      (cond ((and header (%structure-ref array '%array 4))
             (%structure-set array '%array 0 filled)
             (%structure-set array '%array 1 elements)
             (%structure-set array '%array 2 dimensions)
             (%structure-set array '%array 5 (if displaced-to displaced-index-offset))
             (%structure-set array '%array 6 total)
             array)
            ((and dimensions (null (cdr dimensions)) (member kind '(t character)) (null filled) (not displaced-to))
             elements)
            (t (%array filled elements dimensions kind nil (if displaced-to displaced-index-offset) total))))))

;; VECTOR-PUSH gives the place that the element went to, or NIL when the
;; vector was full and nothing was put there; VECTOR-PUSH-EXTEND makes room.
(defun vector-push (element vector)
  (let ((filled (fill-pointer vector)))
    (when (< filled (array-total-size vector))
      (%array-set vector filled element)
      (%structure-set vector '%array 0 (1+ filled))
      filled)))

(defun vector-push-extend (element vector &optional extension)
  (let ((filled (fill-pointer vector)))
    (when (= filled (array-total-size vector))
      (unless (%structure-ref vector '%array 4)
        (error "~S is full, and it cannot grow" vector))
      (adjust-array vector (+ filled (or extension (max 1 filled)))))
    (vector-push element vector)))

(defun vector-pop (vector)
  (let ((filled (fill-pointer vector)))
    (if (= filled 0)
        (error "there is nothing left in ~S to pop" vector))
    (%structure-set vector '%array 0 (1- filled))
    (%array-ref vector (1- filled))))

;;; Arrays of bits
;;;
;;; BIT and SBIT read a bit, and SETF writes one. The ten functions from
;;; BIT-AND to BIT-ORC2 combine two arrays of one shape bit by bit, and
;;; BIT-NOT turns every bit of one. Each makes a new array for its answer,
;;; or writes into the first array when the last argument is T, or into
;;; the array that the last argument is.

(defun bit (bit-array &rest subscripts)
  (apply #'aref bit-array subscripts))

(defun sbit (bit-array &rest subscripts)
  (apply #'aref bit-array subscripts))

(defun %bit-array (name array)
  (if (and (arrayp array) (eq (array-element-type array) 'bit))
      array
      (%type-error array '(array bit) "~A takes arrays of bits, and ~S is none" name array)))

;; TABLE says what two bits give: its bit 0 for 0 and 0, bit 1 for 0 and
;; 1, bit 2 for 1 and 0, and bit 3 for 1 and 1.
(defun %bits (name table array-1 array-2 result)
  (let* ((dimensions (array-dimensions (%bit-array name array-1)))
         (into (cond ((null result) (make-array dimensions :element-type 'bit))
                     ((eq result t) array-1)
                     (t (%bit-array name result)))))
    (unless (and (equal dimensions (array-dimensions (%bit-array name array-2)))
                 (equal dimensions (array-dimensions into)))
      (error "~A takes arrays of one shape, and was given ~S, ~S and ~S" name array-1 array-2 into))
    (dotimes (place (array-total-size into) into)
      (%array-set into place
                  (logand 1 (ash table (- (+ (* 2 (%array-ref array-1 place)) (%array-ref array-2 place)))))))))

(defun bit-and (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-and 8 bit-array-1 bit-array-2 result))

(defun bit-ior (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-ior 14 bit-array-1 bit-array-2 result))

(defun bit-xor (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-xor 6 bit-array-1 bit-array-2 result))

(defun bit-eqv (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-eqv 9 bit-array-1 bit-array-2 result))

(defun bit-nand (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-nand 7 bit-array-1 bit-array-2 result))

(defun bit-nor (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-nor 1 bit-array-1 bit-array-2 result))

(defun bit-andc1 (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-andc1 2 bit-array-1 bit-array-2 result))

(defun bit-andc2 (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-andc2 4 bit-array-1 bit-array-2 result))

(defun bit-orc1 (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-orc1 11 bit-array-1 bit-array-2 result))

(defun bit-orc2 (bit-array-1 bit-array-2 &optional result)
  (%bits 'bit-orc2 13 bit-array-1 bit-array-2 result))

;; A bit turned is what NOR makes of the bit and itself.
(defun bit-not (bit-array &optional result)
  (%bits 'bit-not 1 bit-array bit-array result))

;; A part of a string, of a list or of a vector: from start up to end, or
;; to the end. A list is walked, and a part that reaches past its end is
;; what the list has of it; where the part begins and ends is an integer
;; all the same.
(defun subseq (sequence start &optional end)
  (cond ((stringp sequence)
         (%substring sequence start (or end (length sequence))))
        ((listp sequence)
         (unless (and (integerp start) (>= start 0) (or (null end) (and (integerp end) (>= end start))))
           (%no-part sequence start end nil (or end (length sequence))))
         ;; A part that the list has not got is an error, as it is for a vector (issue #330): the walk
         ;; sees the end of the list, and nothing measures the list first.
         (let ((kept nil) (rest sequence) (index 0))
           (do () ((or (= index start) (null rest)))
             (setq rest (cdr rest)
                   index (1+ index)))
           (when (< index start)
             (%no-part sequence start end index (or end index)))
           (do () ((or (null rest) (and end (>= index end))))
             (setq kept (cons (car rest) kept)
                   rest (cdr rest)
                   index (1+ index)))
           (when (and end (< index end))
             (%no-part sequence start end index end))
           (reverse kept)))
        ((vectorp sequence)
         (let* ((end (%part-end sequence start end)) (part (%like sequence (- end start))))
           (do ((index start (1+ index))) ((>= index end) part)
             (%set-aref part (- index start) (aref sequence index)))))
        (t (%none 'subseq sequence))))

;; A part of a sequence is a place: (setf (subseq sequence start end) new)
;; puts the elements of NEW into that part, as many as the shorter of the
;; two has, and gives NEW. REPLACE does the work. The end may be left out,
;; so the writer takes what follows the start as it comes: the new
;; sequence alone, or the end and then the new sequence.
(defun %set-subseq (sequence start end &optional (new nil ended))
  (cond (ended (replace sequence new :start1 start :end1 end) new)
        (t (replace sequence end :start1 start) end)))

;;; Places
;;;
;;; SETF knows a place by the function that reads it: DEFSETF names the
;;; function that writes it, which takes the same arguments and then the
;;; new value, and returns that value.
;;;
;;; A program can say more of a place of its own than that: how it is
;;; read and written, in five values, which the standard calls its setf
;;; expansion. They are the variables for the forms inside the place, those
;;; forms, the variables for the new values, the form that writes the
;;; place with all those variables, and the form that reads it. The
;;; function that makes the five of a place and an environment is the
;;; name's expander, kept under %EXPANDER: DEFINE-SETF-EXPANDER makes one
;;; of a body, and the long form of DEFSETF one of a body that gives the
;;; writing form alone. SETF and the macros that read a place and write it
;;; ask for a program's expander first (%SETF, %PLACE), and keep their own
;;; ways for the places of the language, of which GET-SETF-EXPANSION makes
;;; the five values when a program asks.

;; A macro's lambda list without its &ENVIRONMENT and the variable behind
;; it, and that variable, NIL for none.
(defun %environment-of (lambda-list)
  (let ((kept nil) (variable nil) (rest lambda-list))
    (loop
      (cond ((atom rest) (return (values (append (reverse kept) rest) variable)))
            ((eq (car rest) '&environment)
             (unless (and (consp (cdr rest)) (symbolp (cadr rest)) (cadr rest) (null variable))
               (error "~S has an &ENVIRONMENT without the one variable that belongs behind it" lambda-list))
             (setq variable (cadr rest)
                   rest (cddr rest)))
            (t (setq kept (cons (car rest) kept)
                     rest (cdr rest)))))))

;; The body of an expander: the text that says what it is for, the
;; declarations, and the forms. A string that nothing follows is a form.
(defun %expander-body (body)
  (let ((text nil) (declarations nil))
    (loop
      (cond ((and (stringp (car body)) (cdr body) (null text))
             (setq text (car body)))
            ((and (consp (car body)) (eq (car (car body)) 'declare))
             (setq declarations (append declarations (list (car body)))))
            (t (return (values text declarations body))))
      (setq body (cdr body)))))

;; What a form that defines how a place is written does with the name:
;; the name has the expander or the writer, never both, and DOCUMENTATION
;; has the text once there is one (lisp/clos.lisp).
(defun %defines-place (name expander writer text)
  `((%put ',name '%expander ,expander)
    (%put ',name '%writer ',writer)
    ,@(if text `((if (fboundp 'documentation) (funcall (function (setf documentation)) ,text ',name 'setf))))
    ',name))

;; (defsetf reader writer) names the function or the macro that writes
;; the place. (defsetf reader lambda-list (new...) form...) says it with a
;; body, the long form: the body gets a variable for each form inside the
;; place, as the lambda list takes them, and one for each new value, and
;; gives the form that writes the place with them. It stands in a block
;; of the reader's name.
(defmacro defsetf (reader writer &rest more)
  (if (and (listp writer) more (listp (car more)))
      (multiple-value-bind (lambda-list environment) (%environment-of writer)
        (multiple-value-bind (text declarations forms) (%expander-body (cdr more))
          (let ((place (gensym)) (given (or environment (gensym))))
            `(progn
               ,@(%defines-place
                  reader
                  `(lambda (,place ,given)
                     (declare (ignorable ,given))
                     (%long-setf ,place
                                 ,(length (car more))
                                 (lambda (,@(car more) ,@lambda-list)
                                   ,@declarations
                                   (block ,reader ,@forms))))
                  nil text)))))
      `(progn ,@(%defines-place reader nil writer (car more)))))

;; The five values of a place whose writing form a long DEFSETF makes:
;; the forms inside the place are evaluated once, in order, and the
;; function of the body is called with the variables that stand for the
;; new values and for those forms. A keyword stands for itself, so that
;; the lambda list can take it as one.
(defun %long-setf (place stores maker)
  (let ((temps nil) (forms nil) (arguments nil) (news nil))
    (dolist (form (cdr place))
      (if (keywordp form)
          (setq arguments (cons form arguments))
          (let ((temp (gensym)))
            (setq temps (cons temp temps)
                  forms (cons form forms)
                  arguments (cons temp arguments)))))
    (dotimes (i stores)
      (setq news (cons (gensym) news)))
    (setq arguments (reverse arguments))
    (values (reverse temps) (reverse forms) news
            (apply maker (append news arguments))
            (cons (car place) arguments))))

;; The function of a form and an environment that a body makes when its
;; lambda list is a macro's: the lambda list takes the parts of the form,
;; unevaluated, which PARTS gives of it, with the whole form behind &WHOLE
;; and the environment behind &ENVIRONMENT, and the forms of the body
;; stand in a block of that name. The second value is the text that says
;; what the body is for. DEFINE-SETF-EXPANDER and DEFINE-COMPILER-MACRO
;; make their functions this way.
(defun %expander-function (block lambda-list body parts)
  (multiple-value-bind (lambda-list environment) (%environment-of lambda-list)
    (multiple-value-bind (text declarations forms) (%expander-body body)
      (let* ((whole (and (consp lambda-list) (eq (car lambda-list) '&whole) (consp (cdr lambda-list))))
             (form (if whole (cadr lambda-list) (gensym)))
             (given (or environment (gensym))))
        (values `(lambda (,form ,given)
                   (declare (ignorable ,form ,given))
                   (destructuring-bind ,(if whole (cddr lambda-list) lambda-list) (,parts ,form)
                     ,@declarations
                     (block ,block ,@forms)))
                text)))))

;; (define-setf-expander reader lambda-list form...): the forms give the
;; five values of a place (reader ...), whose parts the lambda list takes
;; as a macro's takes the parts of its call.
(defmacro define-setf-expander (reader lambda-list &body body)
  (multiple-value-bind (expander text) (%expander-function reader lambda-list body 'cdr)
    `(progn ,@(%defines-place reader expander nil text))))

;; What %PLACE makes of a place that has an expander: a form that reads
;; the place when it is evaluated, and that SETF writes with the form
;; which the expander gave, the variables for the new values bound around
;; it. So every macro that takes a place apart with %PLACE and writes it
;; with SETF knows a program's places.
(defmacro %expanded-place (reader stores writer)
  (declare (ignore stores writer))
  reader)

(defun %store-in (stores value writer)
  (if (and stores (null (cdr stores)))
      `(let ((,(car stores) ,value)) ,writer)
      `(multiple-value-bind ,stores ,value ,writer)))

;; A place that begins with a name which has no such writer, and is no
;; macro's, is written by the function (SETF name): it is given the new
;; value before the other arguments, and is what DEFUN, FLET and LABELS
;; make of such a name, and what a generic function of that name is
;; (lisp/clos.lisp). The function lives in a symbol of its own, which the
;; name keeps under %SETF from the first time that (SETF name) is written
;; where a function is named (%SETF-NAME, kernel/lisp/eval.c). When the
;; name has that symbol as the SETF is expanded, the form calls it, as it
;; would call any function: so it calls the one that an FLET around the
;; form made, and says that the function (SETF name) is not defined when
;; there is none. When the name has no such symbol yet, the form looks
;; for one as it runs, so a function can be written before the class
;; whose accessor it sets, and says that the function (SETF name) is not
;; defined when there is still none: the words that the call of the
;; symbol says, so that a place that no function writes says one thing
;; (issue #276). That is an UNDEFINED-FUNCTION whose name is (SETF name),
;; as the call of the symbol gives: the language has such a form call the
;; function (SETF name) (CLHS 5.1.2.9).
(defun %setf-function (name place)
  (declare (ignore place))
  (let ((symbol (get name '%setf)))
    (if (and symbol (fboundp symbol))
        (symbol-function symbol)
        (error (%make-condition 'undefined-function
                                (%plainly (format nil "the function ~S is not defined" (list 'setf name)))
                                (list 'name (list 'setf name)))))))

;; Whether the name of a function, a symbol or (SETF symbol), is the
;; system's: a name of COMMON-LISP's, a keyword, or a name of a package of
;; the system's. FMAKUNBOUND and TRACE ask, and so does %OWN-PLACE-P, which
;; the evaluator calls from the first (SETF name) of this file on.
(defun %system-name-p (name)
  (let* ((package (symbol-package (if (consp name) (car (cdr name)) name)))
         (title (if package (package-name package) "")))
    (or (string= title "COMMON-LISP") (string= title "KEYWORD")
        (and (>= (length title) 5) (string= (subseq title 0 5) "CLARA")))))

;; Is NAME a name of the system's whose place SETF writes in a way of its
;; own: with the writer that DEFSETF named, an expander, or the place
;; inside it? A function (SETF name) for such a name would never be
;; called, so a definition of one is refused (issue #277): DEFUN, FLET and
;; LABELS ask, in the evaluator (`place_of_its_own`, kernel/lisp/eval.c)
;; and in the compiler (FUNCTION-NAME, lisp/compiler.lisp), and so do
;; DEFGENERIC and DEFMETHOD (lisp/clos.lisp). A place of a program's own
;; that has a writer of DEFSETF's is left as it was: the writer comes
;; first.
(defun %own-place-p (name)
  (and (symbolp name) name (symbol-package name) (%system-name-p name)
       (or (get name '%writer) (get name '%expander) (get name '%inside) (get name '%deposits) (eq name 'getf))
       t))

;; What SETF knows of a name, the writer that DEFSETF gave it or the place
;; inside it, is about the function that the name has everywhere. Where a
;; function of FLET or LABELS or a macro of MACROLET has the name, SETF
;; knows nothing of it: the macro's call is expanded, and the function's
;; place is written by (SETF name).
(defun %known (name environment how)
  (and (not (%local-in name environment)) (get name how)))

(defun %setf (place value environment)
  (cond ((symbolp place) `(setq ,place ,value))
        ((atom place) (error "SETF cannot store into ~S" place))
        ((not (symbolp (car place))) (error "SETF does not know the place ~S" place))
        ((eq (car place) '%expanded-place) (%store-in (caddr place) value (cadddr place)))
        ((%known (car place) environment '%expander)
         (multiple-value-bind (temps forms stores writer) (funcall (get (car place) '%expander) place environment)
           `(let* ,(mapcar #'list temps forms)
              ,(%store-in stores value writer))))
        ((%known (car place) environment '%writer)
         `(,(get (car place) '%writer) ,@(cdr place) ,value))
        ((%known (car place) environment '%inside)
         (let ((inside (get (car place) '%inside)))
           `(,(car inside) (,(cdr inside) ,@(cdr place)) ,value)))
        ((%field-place-p place environment)
         (multiple-value-bind (bindings read) (%place (caddr place) environment)
           (let ((field (gensym)) (new (gensym)))
             `(let* ((,field ,(cadr place)) ,@bindings (,new ,value))
                (setf ,read (,(get (car place) '%deposits) ,new ,field ,read))
                ,new))))
        ((%getf-place-p place environment)
         (multiple-value-bind (bindings read) (%place (cadr place) environment)
           (let ((indicator (gensym)) (new (gensym)))
             `(let* (,@bindings (,indicator ,(caddr place))
                     (,new ,(if (cdddr place) `(progn ,(cadddr place) ,value) value)))
                (setf ,read (%putf ,read ,indicator ,new))
                ,new))))
        (t (multiple-value-bind (expansion expanded) (macroexpand-1 place environment)
             (if expanded
                 (%setf expansion value environment)
                 (multiple-value-bind (bindings read) (%place-parts place)
                   (let ((symbol (get (car place) '%setf)))
                     `(let* ,bindings
                        ,(if symbol
                             `(,symbol ,value ,@(cdr read))
                             `(funcall (%setf-function ',(car place) ',place) ,value ,@(cdr read)))))))))))

;; A field of the integer in a place is a place: (LDB field place) and
;; (MASK-FIELD field place). SETF writes the place inside, with the integer
;; that DPB or DEPOSIT-FIELD makes of what it held and the new value, and
;; gives the new value as it was given. The name keeps the function that
;; makes the integer under %DEPOSITS. The field is made first, then the
;; forms inside the place are evaluated, and the new value last.
(defun %field-place-p (place environment)
  (and (%known (car place) environment '%deposits)
       (consp (cdr place)) (consp (cddr place)) (null (cdddr place))))

;; A property of the list in a place is a place too: (GETF place
;; indicator), with a default after the indicator or without one. SETF
;; reads the list from the place inside and writes that place with the
;; list that %PUTF gives: the same list when it has the indicator, a
;; longer one when it has not. So the place inside has to be one that SETF
;; writes. SETF evaluates the forms inside that place first, then the
;; indicator, then the default, which it does not use, and the new value
;; last. It gives the new value.
(defun %getf-place-p (place environment)
  (and (eq (car place) 'getf) (not (%local-in 'getf environment))
       (consp (cdr place)) (consp (cddr place)) (null (cddddr place))))

;; A place that is a call of a macro is the place that the call expands
;; to, where the SETF stands: a macro of a MACROLET around it is one too.
(defmacro setf (&rest pairs &environment environment)
  (cond ((null pairs) nil)
        ((null (cddr pairs)) (%setf (car pairs) (cadr pairs) environment))
        (t `(progn (setf ,(car pairs) ,(cadr pairs))
                   (setf ,@(cddr pairs))))))

;; The forms inside a place are evaluated once, in order, even when the
;; place is read and then written: these are the bindings that do it, and
;; the place written with their variables.
(defun %place-parts (place)
  (let ((names (mapcar (lambda (form) (declare (ignore form)) (gensym))
                       (cdr place))))
    (values (mapcar #'list names (cdr place))
            (cons (car place) names))))

;; A place that is a call of a macro, or a name of SYMBOL-MACROLET's, is
;; the place that it expands to where it stands: it is expanded before it
;; is taken apart, so that the macro sees the forms that were written and
;; not the variables that stand for them. A place that SETF knows by its
;; name is left as it is, as SETF leaves it.
(defun %place (place environment)
  (cond ((and (consp place) (eq (car place) '%expanded-place))
         (values nil place))
        ;; A place of a program's own, with an expander.
        ((and (consp place) (symbolp (car place)) (%known (car place) environment '%expander))
         (multiple-value-bind (temps forms stores writer reader)
             (funcall (get (car place) '%expander) place environment)
           (values (mapcar #'list temps forms) (list '%expanded-place reader stores writer))))
        ((and (consp place) (symbolp (car place))
              (or (%known (car place) environment '%writer) (%known (car place) environment '%inside)))
         (%place-parts place))
        ;; A field of the integer in a place: the place inside stays one,
        ;; and is taken apart itself.
        ((and (consp place) (symbolp (car place)) (%field-place-p place environment))
         (multiple-value-bind (bindings read) (%place (caddr place) environment)
           (let ((field (gensym)))
             (values (cons (list field (cadr place)) bindings)
                     (list (car place) field read)))))
        ;; A property of the list in a place: the place inside stays one,
        ;; and is taken apart itself, before the indicator and the default.
        ((and (consp place) (symbolp (car place)) (%getf-place-p place environment))
         (multiple-value-bind (bindings read) (%place (cadr place) environment)
           (let ((names (%gensyms (cddr place))))
             (values (append bindings (mapcar #'list names (cddr place)))
                     (list* (car place) read names)))))
        (t (multiple-value-bind (expansion expanded) (macroexpand-1 place environment)
             (cond (expanded (%place expansion environment))
                   ((atom place) (values nil place))
                   (t (%place-parts place)))))))

;; INCF and DECF evaluate the forms inside the place, then the amount, and
;; read the place only then (CLHS 5.1.3): (INCF X (SETF X 1)) is 2.
(defmacro incf (place &optional (delta 1) &environment environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (if (numberp delta)
        `(let* ,bindings (setf ,read (+ ,read ,delta)))
        (let ((by (gensym)))
          `(let* (,@bindings (,by ,delta)) (setf ,read (+ ,read ,by)))))))

(defmacro decf (place &optional (delta 1) &environment environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (if (numberp delta)
        `(let* ,bindings (setf ,read (- ,read ,delta)))
        (let ((by (gensym)))
          `(let* (,@bindings (,by ,delta)) (setf ,read (- ,read ,by)))))))

(defmacro push (item place &environment environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (let ((value (gensym)))
      `(let* ((,value ,item) ,@bindings)
         (setf ,read (cons ,value ,read))))))

;; PUSHNEW is PUSH for an item that the list has not got yet, as ADJOIN
;; sees it, which takes the keywords.
(defmacro pushnew (item place &rest keys &environment environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (let ((value (gensym)))
      `(let* ((,value ,item) ,@bindings)
         (setf ,read (adjoin ,value ,read ,@keys))))))

(defmacro pop (place &environment environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (let ((list (gensym)))
      `(let* (,@bindings (,list ,read))
         (setf ,read (cdr ,list))
         (car ,list)))))

;; Several places at once. The forms inside every place are evaluated
;; first, once and in order, then every place is read, and only then is
;; any of them written: these are the bindings for the first, and the
;; places written with their variables.
(defun %places (places environment)
  (let ((bindings nil) (reads nil))
    (dolist (place places)
      (multiple-value-bind (more read) (%place place environment)
        (setq bindings (append bindings more)
              reads (append reads (list read)))))
    (values bindings reads)))

(defun %gensyms (list)
  (mapcar (lambda (item) (declare (ignore item)) (gensym)) list))

;; (get-setf-expansion place environment): the five values of a place.
;; Those of a program's expander are what it gave. A place of the
;; language's is taken apart as SETF takes it, and the form that writes
;; it is a SETF of what is left, or the call of the function (SETF name)
;; when that is all there is to write it with.
(defun get-setf-expansion (place &optional environment)
  (multiple-value-bind (bindings read) (%place place environment)
    (let ((temps (mapcar #'car bindings)) (forms (mapcar #'cadr bindings)))
      (if (and (consp read) (eq (car read) '%expanded-place))
          (values temps forms (caddr read) (cadddr read) (cadr read))
          (let ((store (gensym)))
            (values temps forms (list store)
                    (cond ((symbolp read) `(setq ,read ,store))
                          ((and (consp read) (symbolp (car read))
                                (not (%known (car read) environment '%writer))
                                (not (%known (car read) environment '%inside))
                                (not (%field-place-p read environment))
                                (not (%getf-place-p read environment)))
                           `(funcall (function (setf ,(car read))) ,store ,@(cdr read)))
                          (t `(setf ,read ,store)))
                    read))))))

;; Three places that the standard names have an expander of the language's
;; own (issue #616, since 0.0.250).
;;
;; (values place...) is as many places as it has, written together (CLHS
;; 5.1.2.3): the forms inside every place are evaluated first, in order,
;; then the form with the new values, and each place takes one of them, or
;; NIL when the form has fewer. A place inside that takes more values than
;; one, which another (VALUES ...) does, takes one here and NIL for its
;; others. The SETF gives the values that the places took.
(define-setf-expander values (&rest places &environment environment)
  (let ((temps nil) (forms nil) (stores nil) (writers nil) (readers nil))
    (dolist (place places)
      (multiple-value-bind (more-temps more-forms more-stores writer reader) (get-setf-expansion place environment)
        (setq temps (append temps more-temps (cdr more-stores))
              forms (append forms more-forms (mapcar (lambda (store) (declare (ignore store)) nil) (cdr more-stores)))
              stores (append stores (list (if more-stores (car more-stores) (gensym))))
              writers (append writers (list writer))
              readers (append readers (list reader)))))
    (values temps forms stores (cons 'values writers) (cons 'values readers))))

;; (the type place) is the place inside it (CLHS 5.1.2.4), and the new
;; value stands in a THE of the type.
(define-setf-expander the (type place &environment environment)
  (multiple-value-bind (temps forms stores writer reader) (get-setf-expansion place environment)
    (values temps forms stores
            `(multiple-value-bind ,stores (the ,type (values ,@stores)) ,writer)
            `(the ,type ,reader))))

;; (apply #'name argument... list) is the place (name argument... and the
;; elements of the list) (CLHS 5.1.2.5), for a function that is named with
;; #'. The standard asks for AREF, BIT and SBIT. Here it is any name whose
;; place a function writes: the one that DEFSETF named, which takes the
;; new value last, or the function (SETF name), which takes it first.
(define-setf-expander apply (&whole place function &rest arguments &environment environment)
  (if (not (and (consp function) (eq (car function) 'function) (consp (cdr function)) (null (cddr function))
                (symbolp (cadr function)) arguments))
      (error "SETF takes a place (APPLY #'name ...), and ~S has no name there, or nothing behind it" place))
  (let* ((name (cadr function)) (temps (%gensyms arguments)) (new (gensym))
         (writer (%known name environment '%writer)))
    (if (or (%known name environment '%expander) (%known name environment '%inside)
            (%known name environment '%deposits) (and (eq name 'getf) (not (%local-in 'getf environment)))
            (and writer (or (not (fboundp writer)) (macro-function writer) (special-operator-p writer))))
        (error "SETF does not know the place ~S: no function writes the place of ~S" place name))
    (values temps arguments (list new)
            (if writer
                `(apply (function ,writer) (append (list* ,@temps) (list ,new)))
                `(apply (function (setf ,name)) ,new ,@temps))
            `(apply (function ,name) ,@temps))))

;; (define-modify-macro name lambda-list function): a macro that reads a
;; place, calls the function with what it holds and with the arguments
;; that the lambda list takes, and writes what comes of it back, as INCF
;; does with +. The lambda list has &OPTIONAL and &REST and no more.
(defmacro define-modify-macro (name lambda-list function &optional documentation)
  (let ((place (gensym)) (environment (gensym)) (arguments nil) (rest nil) (after-rest nil))
    (dolist (item lambda-list)
      (cond ((eq item '&optional))
            ((eq item '&rest) (setq after-rest t))
            ((member item lambda-list-keywords)
             (error "the lambda list of DEFINE-MODIFY-MACRO takes &OPTIONAL and &REST, and ~S is neither" item))
            (after-rest (setq rest item))
            (t (setq arguments (cons (if (consp item) (car item) item) arguments)))))
    `(defmacro ,name (,place ,@lambda-list &environment ,environment)
       ,@(if documentation (list documentation))
       (multiple-value-bind (bindings read) (%place ,place ,environment)
         (list 'let* bindings
               (list 'setf read (list* ',function read ,@(reverse arguments) ,rest)))))))

;; The variables for what a place holds, or for what it is given: one, and
;; for a place with an expander as many as that has stores, which is
;; another count for (VALUES place...). %BOUND binds them to the values of
;; a form around forms, innermost for the last place, and %GIVEN is the
;; form that hands them to a SETF of the place.
(defun %value-names (read)
  (if (and (consp read) (eq (car read) '%expanded-place))
      (%gensyms (caddr read))
      (list (gensym))))

(defun %bound (names forms body)
  (do ((names (reverse names) (cdr names)) (forms (reverse forms) (cdr forms)))
      ((null names) body)
    (setq body (list (if (and (car names) (null (cdar names)))
                         `(let ((,(caar names) ,(car forms))) ,@body)
                         `(multiple-value-bind ,(car names) ,(car forms) ,@body))))))

(defun %given (names)
  (if (and names (null (cdr names))) (car names) (cons 'values names)))

;; PSETF is SETF with every value made before any place is written. The
;; forms inside a place and then the new value of the place are
;; evaluated, one pair after the other from the left, as SETF evaluates
;; them (issue #633). STEPS has a pair's bindings, the names for its
;; value and the form of the value, the last pair first, which is the
;; innermost.
(defmacro psetf (&rest pairs &environment environment)
  (let ((steps nil) (writes nil))
    (do ((rest pairs (cddr rest))) ((null rest))
      (if (null (cdr rest))
          (error "PSETF takes a place and a value for it, and ~S has no value" (car rest)))
      (multiple-value-bind (bindings reads) (%places (list (car rest)) environment)
        (let ((names (%value-names (car reads))))
          (setq steps (cons (list bindings names (cadr rest)) steps)
                writes (cons `(setf ,(car reads) ,(%given names)) writes)))))
    (let ((body (append (reverse writes) (list nil))))
      (dolist (step steps)
        (setq body (list `(let* ,(car step)
                            ,@(%bound (list (cadr step)) (list (caddr step)) body)))))
      (if (cdr body) `(progn ,@body) (car body)))))

;; PSETQ of a name that SYMBOL-MACROLET or DEFINE-SYMBOL-MACRO made is
;; PSETF of the place that the name stands for, as the standard has it:
;; the forms inside the place are evaluated before the new values. DO
;; sets its variables with PSETQ, so nothing here goes round with DO.
(defun %place-name-p (pairs environment)
  (cond ((null pairs) nil)
        ((and (car pairs) (symbolp (car pairs)) (nth-value 1 (macroexpand-1 (car pairs) environment))) t)
        (t (%place-name-p (cddr pairs) environment))))

(defmacro psetq (&rest pairs &environment environment)
  (if (%place-name-p pairs environment)
      `(psetf ,@pairs)
      (%psetq pairs)))

;; MULTIPLE-VALUE-SETQ gives each variable one of the values of a form,
;; and answers the first of them. A name that SYMBOL-MACROLET made stands
;; for a place, and is written as SETF writes one: the forms inside every
;; such place are evaluated before the form with the values. Without a
;; variable the form is evaluated all the same, for its first value.
(defmacro multiple-value-setq (variables form &environment environment)
  (if (null variables)
      `(values ,form)
      (multiple-value-bind (bindings reads) (%places variables environment)
        (let ((values (%gensyms variables)))
          `(let* ,bindings
             (multiple-value-bind ,values ,form
               ,@(mapcar (lambda (read value) `(setf ,read ,value)) reads values)
               ,(car values)))))))

;; ROTATEF gives every place the value of the one after it, and the last
;; the value of the first.
(defmacro rotatef (&rest places &environment environment)
  (multiple-value-bind (bindings reads) (%places places environment)
    (let ((values (mapcar #'%value-names reads)))
      `(let* ,bindings
         ,@(%bound values reads
                   `(,@(mapcar (lambda (read names) `(setf ,read ,(%given names)))
                               reads (append (cdr values) (list (car values))))
                     nil))))))

;; SHIFTF does the same but for the last place, which gets a new value,
;; the last of the forms, and gives what the first place held.
(defmacro shiftf (place &rest more &environment environment)
  (let ((places (cons place (reverse (cdr (reverse more))))))
    (if (null more)
        (error "SHIFTF takes a place and a new value, and ~S has none" place))
    (multiple-value-bind (bindings reads) (%places places environment)
      (let* ((values (mapcar #'%value-names reads)) (news (%value-names (car (last reads)))))
        `(let* ,bindings
           ,@(%bound (append values (list news)) (append reads (list (car (last more))))
                     `(,@(mapcar (lambda (read names) `(setf ,read ,(%given names)))
                                 reads (append (cdr values) (list news)))
                       ,(%given (car values)))))))))

(defun %set-car (cons value) (rplaca cons value) value)
(defun %set-cdr (cons value) (rplacd cons value) value)
(defun %set-cadr (list value) (%set-car (cdr list) value))
(defun %set-caddr (list value) (%set-car (cddr list) value))
(defun %set-nth (n list value) (%set-car (%nthcdr 'nth n list) value))
(defun %set-fifth (list value) (%set-nth 4 list value))
(defun %set-sixth (list value) (%set-nth 5 list value))
(defun %set-seventh (list value) (%set-nth 6 list value))
(defun %set-eighth (list value) (%set-nth 7 list value))
(defun %set-ninth (list value) (%set-nth 8 list value))
(defun %set-tenth (list value) (%set-nth 9 list value))

(defsetf car %set-car)
(defsetf first %set-car)
(defsetf cdr %set-cdr)
(defsetf rest %set-cdr)
(defsetf cadr %set-cadr)
(defsetf second %set-cadr)
(defsetf caddr %set-caddr)
(defsetf third %set-caddr)
(defsetf nth %set-nth)
(defsetf fifth %set-fifth)
(defsetf sixth %set-sixth)
(defsetf seventh %set-seventh)
(defsetf eighth %set-eighth)
(defsetf ninth %set-ninth)
(defsetf tenth %set-tenth)
(defsetf elt %set-elt)
(defsetf subseq %set-subseq)
(defsetf aref %set-aref)
(defsetf svref %set-aref)
(defsetf char %set-char)
(defsetf schar %set-char)
(defsetf symbol-value set)
(defsetf symbol-function %set-symbol-function)
(defsetf symbol-plist %set-symbol-plist)
(defsetf get %set-get)
(defsetf fill-pointer %set-fill-pointer)
(defsetf row-major-aref %array-set)
(defsetf bit %set-aref)
(defsetf sbit %set-aref)
(defsetf gethash %puthash)

(%put 'ldb '%deposits 'dpb)
(%put 'mask-field '%deposits 'deposit-field)

;; The other places of the C..R family, and FOURTH: SETF writes the CAR or
;; the CDR that the first letter of the name says, of what the rest of the
;; name reads. A name keeps the two under %INSIDE, what writes and what
;; reads, and %SETF above makes the form of them.
(dolist (place '((caar %set-car . car) (cdar %set-cdr . car) (cddr %set-cdr . cdr)
                 (caaar %set-car . caar) (caadr %set-car . cadr) (cadar %set-car . cdar)
                 (cdaar %set-cdr . caar) (cdadr %set-cdr . cadr) (cddar %set-cdr . cdar)
                 (cdddr %set-cdr . cddr)
                 (caaaar %set-car . caaar) (caaadr %set-car . caadr) (caadar %set-car . cadar)
                 (caaddr %set-car . caddr) (cadaar %set-car . cdaar) (cadadr %set-car . cdadr)
                 (caddar %set-car . cddar) (cadddr %set-car . cdddr)
                 (cdaaar %set-cdr . caaar) (cdaadr %set-cdr . caadr) (cdadar %set-cdr . cadar)
                 (cdaddr %set-cdr . caddr) (cddaar %set-cdr . cdaar) (cddadr %set-cdr . cdadr)
                 (cdddar %set-cdr . cddar) (cddddr %set-cdr . cdddr)
                 (fourth %set-car . cdddr)))
  (%put (car place) '%inside (cdr place)))

;; MACROEXPAND makes of a form what MACROEXPAND-1 makes of it, again and
;; again until the form is no call of a macro and no name of
;; SYMBOL-MACROLET's. An environment says where the form stands: what a
;; macro gets after &ENVIRONMENT, in which the macros of the MACROLETs and
;; the names of the SYMBOL-MACROLETs around the macro's own form are in
;; sight, and the functions and variables that hide them. NIL, or none, is
;; where nothing is around the form. The second value says whether the
;; form was expanded at all.
(defun macroexpand (form &optional environment)
  (let ((any nil))
    (loop
      (multiple-value-bind (expansion expanded) (macroexpand-1 form environment)
        (unless expanded (return (values form any)))
        (setq form expansion
              any t)))))

;; MACRO-FUNCTION gives the function that expands the macro a symbol
;; names, or NIL when the symbol names none: where the environment says,
;; which is a macro of MACROLET's there, or nothing when a function of FLET
;; or LABELS has the name. The function takes a form and an environment,
;; as the standard has it, and makes of the form what MACROEXPAND-1 makes
;; of it. A macro that DEFMACRO made in a form that the evaluator walked
;; gives a new function each time it is asked, which goes on expanding as
;; that macro did when the name comes to mean another.
;;
;; Nine names that the standard calls macros are special operators here:
;; DEFUN, DEFMACRO, DEFVAR, DEFPARAMETER, DEFCONSTANT, LAMBDA,
;; MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and HANDLER-CASE. The standard
;; lets one be that when it has the definition of a macro as well, and the
;; substrate has one for each (lisp_expand, kernel/lisp/eval.c): a form of
;; LAMBDA becomes (FUNCTION form), and a form of one of the others the
;; same form under the operator's second name, %DEFUN for DEFUN.
(defun macro-function (symbol &optional environment)
  (let ((macro (%macro-in symbol environment)))
    (cond ((null macro) nil)
          ((not (%expands macro)) macro) ; the function of a macro that MACROLET made in compiled code
          ((%expander macro))
          (t (lambda (form environment)
               (%expand macro form environment))))))

;; (SETF (MACRO-FUNCTION symbol) function) makes the symbol a macro that
;; the function expands, and MACRO-FUNCTION gives that very function back
;; (%MACRO, %EXPANDER). The new value is the last argument: an environment
;; can stand before it.
(defun %set-macro-function (symbol function &rest more)
  (if more (setq function (car (last more))))
  (unless (functionp function)
    (%type-error function 'function "a macro is expanded by a function, and ~S is not one" function))
  (%set-symbol-function symbol (%macro symbol function))
  function)

(defsetf macro-function %set-macro-function)

;;; Hash tables
;;;
;;; A table of keys, each with a value, that finds a key without going
;;; through the others (kernel/lisp/builtin.c has how). Its keys are told
;;; apart by EQ, EQL, EQUAL or EQUALP, as :TEST says, by its name or as the
;;; function. GETHASH, REMHASH, CLRHASH, HASH-TABLE-COUNT and SXHASH are in
;;; C, and (SETF GETHASH) is among the places above. What goes through a
;;; table goes through a list of its pairs that is made at that moment, so
;;; a table may be changed while it is gone through.

(%put 'hash-table '%structure '(hash-table test count places))

;; A table has room for two keys to each of its places, and gets twice as
;; many places when it has more (kernel/lisp/builtin.c). :SIZE says how
;; many keys it is to have room for from the start: it begins with eight
;; places, or with the power of two that holds so many keys. :REHASH-SIZE
;; and :REHASH-THRESHOLD are held against what the standard lets them be
;; and change nothing: a table always doubles, and always when it is full.
(defun make-hash-table (&key (test 'eql) size rehash-size rehash-threshold)
  (let ((name (dolist (name '(eq eql equal equalp))
                (if (or (eq test name) (eq test (symbol-function name)))
                    (return name)))))
    (unless name
      (error "the keys of a hash table are told apart by EQ, EQL, EQUAL or EQUALP, and not by ~S" test))
    (unless (or (null size) (and (integerp size) (>= size 0)))
      (%type-error size '(integer 0) "MAKE-HASH-TABLE takes a count of keys for :SIZE, and ~S is not one" size))
    (unless (or (null rehash-size) (and (integerp rehash-size) (>= rehash-size 1))
                (and (floatp rehash-size) (> rehash-size 1)))
      (%type-error rehash-size '(or (integer 1) (float (1.0)))
                   "MAKE-HASH-TABLE takes an integer above zero or a float above one for :REHASH-SIZE, and ~S is neither"
                   rehash-size))
    (unless (or (null rehash-threshold) (and (realp rehash-threshold) (<= 0 rehash-threshold 1)))
      (%type-error rehash-threshold '(real 0 1)
                   "MAKE-HASH-TABLE takes a number from 0 to 1 for :REHASH-THRESHOLD, and ~S is not one"
                   rehash-threshold))
    (%make-structure (get 'hash-table '%structure) name 0
                     (%make-vector (do ((places 8 (* 2 places))) ((>= (* 2 places) (or size 0)) places)) nil))))

;; HASH-TABLE-SIZE is how many keys a table has room for before it grows.
;; HASH-TABLE-REHASH-SIZE is 2.0, since a table that grows doubles, and
;; HASH-TABLE-REHASH-THRESHOLD is 1.0, since it grows when it is full:
;; both say what a table does, whatever MAKE-HASH-TABLE was told.
(defun %hash-table (name object)
  (if (%structure-p object 'hash-table)
      object
      (%type-error object 'hash-table "~A takes a hash table, and ~S is not one" name object)))

(defun hash-table-size (table)
  (* 2 (length (%structure-ref (%hash-table 'hash-table-size table) 'hash-table 2))))

(defun hash-table-rehash-size (table)
  (%hash-table 'hash-table-rehash-size table)
  2.0)

(defun hash-table-rehash-threshold (table)
  (%hash-table 'hash-table-rehash-threshold table)
  1.0)

(defun hash-table-p (object)
  (%structure-p object 'hash-table))

(defun maphash (function table)
  (dolist (pair (%hash-pairs table) nil)
    (funcall function (car pair) (cdr pair))))

;; Inside the body, (NAME) gives three values for the next key of the
;; table, T, the key and its value, and NIL when there is none left.
(defmacro with-hash-table-iterator ((name table) &body body)
  (let ((pairs (gensym)) (pair (gensym)))
    `(let ((,pairs (%hash-pairs ,table)))
       (macrolet ((,name ()
                    '(if ,pairs
                         (let ((,pair (car ,pairs)))
                           (setq ,pairs (cdr ,pairs))
                           (values t (car ,pair) (cdr ,pair))))))
         ,@body))))

;;; Declarations
;;;
;;; A declaration says something about a program that changes nothing of
;;; what it means, how quick it should be or what a variable holds, and one
;;; thing that does: SPECIAL, that a binding of a variable is dynamic and
;;; that its name means the dynamic variable. (DECLARE (SPECIAL name...))
;;; says it for the forms of one body and for the bindings of the form
;;; that the body belongs to (kernel/lisp/eval.c, lisp/compiler.lisp).
;;; PROCLAIM takes a declaration for the whole world and DECLAIM is the
;;; macro for it, which does not evaluate what it is given. Both make a
;;; variable special everywhere, as DEFVAR does, and pass over the rest.
;;;
;;; The rest is what the standard names, which does nothing here, the
;;; name of a type, which stands for (TYPE name ...), and a name that
;;; (PROCLAIM '(DECLARATION name)) made a declaration. Any other
;;; declaration gets a STYLE-WARNING, in a DECLARE and in a PROCLAIM
;;; (issue #623, since 0.0.255), one time for each name: a body is read
;;; every time that it runs, and the warning is not for every time. It is
;;; a STYLE-WARNING so that a file with such a declaration compiles all
;;; the same (COMPILE-FILE's third value). The evaluator and the compiler
;;; ask %UNKNOWN-DECLARATION, which is defined where WARN is, below, and
;;; a name that says nothing more carries a mark that the evaluator sees
;;; (%MARK-DECLARATION, kernel/lisp/eval.c).
;;;
;;; A name is not the name of a declaration and the name of a type: the
;;; four forms that define a type refuse a name that DECLARATION was
;;; given (%NO-DECLARATION), and DECLARATION refuses the name of a type.
(defun %no-declaration (name what)
  (if (and (symbolp name) (get name '%declaration))
      (error "~A cannot define ~S: it is the name of a declaration, and a name is not that and the name of a type"
             what name))
  name)

(defun %names-type (name)
  (if (fboundp '%type-name-p)
      (%type-name-p name)
      (or (get name '%structure) (get name '%condition))))

(defun proclaim (declaration)
  (unless (and (consp declaration) (or (symbolp (car declaration)) (consp (car declaration))))
    (error "PROCLAIM takes a declaration, a list that begins with its name, and ~S is none" declaration))
  ;; a declaration is a list to its end, whatever it declares
  (do ((rest declaration (cdr rest))) ((atom rest))
    (when (and (cdr rest) (atom (cdr rest)))
      (%type-error (cdr rest) 'list "PROCLAIM takes a declaration, a list, and ~S ends in ~S" declaration (cdr rest))))
  (when (eq (car declaration) 'declaration)
    (dolist (name (cdr declaration))
      (unless (symbolp name)
        (error "the name of a declaration is a symbol, and ~S is none" name))
      (if (and name (not (get name '%declaration)) (%names-type name))
          (error "PROCLAIM cannot make ~S the name of a declaration: it is the name of a type" name))
      (%put name '%declaration t)
      (%mark-declaration name)))
  (if (and (symbolp (car declaration)) (not (%known-declaration (car declaration))) (fboundp '%unknown-declaration))
      (%unknown-declaration declaration))
  (when (eq (car declaration) 'special)
    (dolist (name (cdr declaration))
      (unless (symbolp name)
        (error "a variable is a symbol, and ~S is none" name))
      (eval `(defvar ,name))))
  ;; NOTINLINE keeps the compiler from a name's compiler macro everywhere,
  ;; and INLINE lets it use the macro again (Compiler macros, below).
  (when (or (eq (car declaration) 'notinline) (eq (car declaration) 'inline))
    (dolist (name (cdr declaration))
      (let ((symbol (%function-symbol name)))
        (unless symbol
          (error "~S is not the name of a function" name))
        (%put symbol '%notinline (eq (car declaration) 'notinline)))))
  nil)

(defmacro declaim (&rest declarations)
  `(progn ,@(mapcar (lambda (declaration) `(proclaim ',declaration)) declarations)))

;;; *MACROEXPAND-HOOK*
;;;
;;; Every expansion goes through the function that *MACROEXPAND-HOOK*
;;; holds: a macro's, a compiler macro's, and the one of a name that
;;; stands for a form. The hook gets the function that expands, the form
;;; and the environment, and what it gives is the expansion. The variable
;;; holds FUNCALL to begin with, and the substrate and the compiler call
;;; nothing else while it does (kernel/lisp/eval.c, lisp/compiler.lisp).
;;; For any other hook the substrate calls %HOOKED-EXPANSION with what it
;;; would have expanded by: a macro, a special form that expands, the
;;; function of a macro of MACROLET's that the compiler made, or for a
;;; name that stands for a form a list of that form. The function that
;;; the hook gets of it expands without the hook, as the function that
;;; MACRO-FUNCTION gives does.
;;;
;;; The function is made while the variable holds FUNCALL again. Before
;;; this file is compiled the evaluator walks this function too, and its
;;; COND is a macro call: with the hook still in force, expanding it would
;;; come back here for the same COND, without end.
(defun %hooked-expansion (what form environment)
  (let ((hook *macroexpand-hook*))
    (funcall hook
             (let ((*macroexpand-hook* 'funcall))
               (cond ((consp what)
                      (let ((expansion (car what)))
                        (lambda (form environment)
                          (declare (ignore form environment))
                          expansion)))
                     ((not (%expands what)) what)
                     ((%expander what))
                     (t (lambda (form environment)
                          (%expand what form environment)))))
             form environment)))

;;; Symbol macros for everybody
;;;
;;; (define-symbol-macro name form) makes the name stand for the form
;;; wherever nothing binds it: SYMBOL-MACROLET for the whole world. The
;;; name keeps a cons under %SYMBOL-MACRO, of the form as it is written
;;; and a list of one copy of it, and a mark that says so; the evaluator,
;;; MACROEXPAND-1 and SETQ go by the mark (kernel/lisp/eval.c), and the
;;; compiler asks MACROEXPAND-1 (lisp/compiler.lisp). The copy is the
;;; evaluator's, which puts the expansion of a macro call where the call
;;; was: what is quoted in the form is not copied, since nothing expands
;;; there. A special variable or a constant cannot be a symbol macro, and
;;; DEFVAR, DEFPARAMETER and DEFCONSTANT refuse a name that is one.

(defun %copy-form (form)
  (if (or (atom form) (eq (car form) 'quote))
      form
      (cons (%copy-form (car form)) (%copy-form (cdr form)))))

(defun %define-symbol-macro (name form)
  (unless (symbolp name)
    (error (%make-condition 'program-error
                            (format nil "a symbol macro is a symbol, and ~S is none" name) nil)))
  (when (clara::variable-kind name)
    (error (%make-condition 'program-error
                            (format nil "~S is a ~A, and cannot be a symbol macro"
                                    name (if (eq (clara::variable-kind name) :constant) "constant" "special variable"))
                            nil)))
  (%put name '%symbol-macro (cons form (list (%copy-form form))))
  (%mark-symbol-macro name)
  name)

(defmacro define-symbol-macro (name form)
  `(%define-symbol-macro ',name ',form))

;;; Compiler macros
;;;
;;; A compiler macro is another way to write the call of a function, for
;;; the compiler alone: (define-compiler-macro name lambda-list form...)
;;; makes a function of a form and an environment that gives the form to
;;; compile in the call's place, or the call itself when it has nothing
;;; better. The compiler asks it where it meets a call of the name's
;;; function for everybody, (name ...) or (funcall #'name ...), unless a
;;; declaration says NOTINLINE there, or PROCLAIM said it for the whole
;;; world and no declaration there says INLINE (lisp/compiler.lisp); the
;;; evaluator never does. So the form that it gives has to mean what the
;;; call means.
;;; The function is kept with the symbol whose function the name stands
;;; for, which is the name itself, or for (SETF name) the symbol that the
;;; function of that name lives in.

(defun %compiler-macro-symbol (name)
  (or (%function-symbol name) (error "~S is not the name of a function" name)))

(defun compiler-macro-function (name &optional environment)
  (declare (ignore environment))
  (get (%compiler-macro-symbol name) '%compiler-macro))

(defun (setf compiler-macro-function) (function name &optional environment)
  (declare (ignore environment))
  (unless (or (null function) (functionp function))
    (error "the compiler macro of ~S is to be ~S: a function can be, or NIL for none" name function))
  (%put (%compiler-macro-symbol name) '%compiler-macro function)
  function)

;; The arguments of a call as a compiler macro is given it: those of
;; (name argument...), and those of (funcall #'name argument...).
(defun %call-arguments (form)
  (if (and (eq (car form) 'funcall) (consp (cdr form)))
      (cddr form)
      (cdr form)))

(defmacro define-compiler-macro (name lambda-list &body body)
  (multiple-value-bind (expander text)
      (%expander-function (if (consp name) (cadr name) name) lambda-list body '%call-arguments)
    `(progn
       (funcall (function (setf compiler-macro-function)) ,expander ',name)
       ,@(if text `((if (fboundp 'documentation)
                        (funcall (function (setf documentation)) ,text ',name 'compiler-macro))))
       ',name)))

;; PROGV binds variables that are known only as the program runs: the
;; symbols of one list, dynamically, to the values of another, for as long
;; as the forms take. A symbol that the values do not reach is bound and
;; has no value (%PROGV, kernel/lisp/builtin.c).
(defmacro progv (symbols values &body body)
  `(%progv ,symbols ,values (lambda () ,@body)))

;;; Packages

;; The simple string that a name stands for. STRING gives a string as it
;; is, and that can be one with a fill pointer or one that shares the
;; characters of another. The functions that keep a name, of a package or
;; of a module, keep a simple string that no program changes afterwards.
(defun %name-string (name)
  (let ((string (string name)))
    (if (simple-string-p string)
        string
        (%substring string 0 (length string)))))

;; The package that a name stands for. That there is none is a
;; PACKAGE-ERROR, which keeps the name that was asked for.
(defun %package (name)
  (or (find-package name)
      (error (%make-condition 'package-error (format nil "there is no package named ~A" (%name-string name))
                              (list 'package name)))))

(defmacro in-package (name)
  `(setq *package* (%package ',name)))

;; The CONTINUE of this part is for a PACKAGE-ERROR, and for a program
;; that asks with no condition at all: another error of the same call has
;; nothing to go on with. TYPEP is not there yet when this file is loaded
;; (lisp/clos.lisp), so the type is asked as the substrate asks it.
(defun %package-error-p (condition)
  (or (null condition) (%of-type (%condition-type condition) 'package-error)))

;; A name that another package has is a PACKAGE-ERROR that a program can
;; go on from (CONTINUE): with the package that has the name, when it is
;; the name itself, and without a nickname that another package has.
(defun make-package (name &key nicknames use)
  (let ((name (%name-string name)) (nicknames (mapcar #'%name-string nicknames)) (use (mapcar #'%package use)))
    (restart-case (%make-package name nicknames use)
      (continue ()
        :test %package-error-p
        :report "Go on with the package that has the name, or without a nickname that another package has."
        (or (find-package name)
            (%make-package name (remove-if #'find-package nicknames) use))))))

;; DELETE-PACKAGE: the package is one no longer, and has no name from then
;; on. T, or NIL for a package that was deleted before. Two of its errors
;; are PACKAGE-ERRORs that a program can go on from (CONTINUE), as the
;; language says: a package that others use is then taken out of them and
;; deleted, and a name that no package has deletes nothing, which is NIL.
(defun delete-package (package)
  (let ((found (if (packagep package) package (find-package package))))
    (restart-case (%delete-package (or found package))
      (continue ()
        :test %package-error-p
        :report (lambda (stream)
                  (if found
                      (format stream "Take the package ~A out of the packages that use it, and delete it."
                              (package-name found))
                      (write-string "Go on, with nothing deleted." stream)))
        (when found
          (dolist (user (package-used-by-list found))
            (unuse-package found user))
          (%delete-package found))))))

;; RENAME-PACKAGE gives a package another name and other nicknames, and
;; takes the old ones away. The new name is a string, a symbol or a
;; character, or a package, whose name it is.
(defun rename-package (package name &optional nicknames)
  (%rename-package package (if (packagep name) (package-name name) (%name-string name)) (mapcar #'%name-string nicknames)))

;; FIND-ALL-SYMBOLS: every symbol of that name that some package has for
;; its own, each once.
(defun find-all-symbols (name)
  (let ((name (%name-string name)) (found nil))
    (dolist (package (list-all-packages) found)
      (multiple-value-bind (symbol how) (find-symbol name package)
        (if (and how (not (eq how :inherited)) (not (member symbol found)))
            (setq found (cons symbol found)))))))

;; Every package's own symbols in one list, which DO-ALL-SYMBOLS goes
;; through.
(defun %all-symbols ()
  (let ((all nil))
    (dolist (package (list-all-packages) all)
      (setq all (nconc (%package-part package :internal) (%package-part package :external) all)))))

;; WITH-PACKAGE-ITERATOR: inside the body, (NAME) gives four values for
;; the next symbol of the packages, T, the symbol, how its package has it
;; (:INTERNAL, :EXTERNAL or :INHERITED) and the package, and NIL when there
;; is none left. The kinds after the packages say which symbols count.
;; %PACKAGE-ENTRIES makes the list that (NAME) takes them from: a symbol,
;; its kind and its package to an entry.
(defun %package-entries (packages kinds)
  (let ((entries nil))
    (dolist (package (if (listp packages) packages (list packages)) (nreverse entries))
      (let ((package (%package package)))
        (dolist (kind kinds)
          (dolist (symbol (%package-part package kind))
            (setq entries (cons (list* symbol kind package) entries))))))))

(defmacro with-package-iterator ((name packages &rest kinds) &body body)
  (unless kinds
    (error (%make-condition 'program-error
                            "WITH-PACKAGE-ITERATOR wants :INTERNAL, :EXTERNAL or :INHERITED after the packages" nil)))
  (dolist (kind kinds)
    (unless (member kind '(:internal :external :inherited))
      (error (%make-condition 'program-error
                              (format nil "WITH-PACKAGE-ITERATOR takes :INTERNAL, :EXTERNAL and :INHERITED, not ~S" kind)
                              nil))))
  (let ((entries (gensym)) (entry (gensym)))
    `(let ((,entries (%package-entries ,packages ',kinds)))
       (macrolet ((,name ()
                    '(if ,entries
                         (let ((,entry (car ,entries)))
                           (setq ,entries (cdr ,entries))
                           (values t (car ,entry) (car (cdr ,entry)) (cdr (cdr ,entry)))))))
         ,@body))))

;; DEFPACKAGE makes the package, or goes on with the one of that name, and
;; then does what its options say in the order of the standard: the
;; symbols that shadow first, then the packages to use, then the symbols
;; to take in and to make, and the ones to offer last. A symbol that an
;; option takes from another package has to be there: one that is not is a
;; PACKAGE-ERROR that a program can go on from (CONTINUE), and the symbol
;; is made in that package then, as SBCL has it.
(defun %symbol-in (name from)
  (multiple-value-bind (symbol how) (find-symbol (%name-string name) (%package from))
    (if how
        symbol
        (restart-case (error (%make-condition 'package-error
                                              (format nil "DEFPACKAGE: the package ~A has no symbol named ~A"
                                                      (package-name (%package from)) (%name-string name))
                                              (list 'package (%package from))))
          (continue ()
            :report "Make the symbol in that package and go on."
            (intern (%name-string name) (%package from)))))))

;; The symbols that the clauses of an option name: a clause is a package
;; and the names of symbols there.
(defun %symbols-in (clauses)
  (let ((symbols nil))
    (dolist (clause clauses (reverse symbols))
      (dolist (name (cdr clause))
        (setq symbols (cons (%symbol-in name (car clause)) symbols))))))

;; A definition that cannot be is a PROGRAM-ERROR, and nothing is made of
;; it: an option that is written once and comes twice, and a name that two
;; options would bring into the package in two ways.
(defun %wrong-package (control &rest arguments)
  (error (%make-condition 'program-error (apply #'format nil control arguments) nil)))

;; NAMES and OTHERS are the names after two options, WHICH and OTHER, that
;; cannot both name one symbol.
(defun %apart (package which names other others)
  (dolist (name names)
    (when (member (%name-string name) others :test #'string=)
      (%wrong-package "DEFPACKAGE of ~A names ~A after ~S and after ~S, and a symbol comes into a package one way"
                      package (%name-string name) which other))))

(defun %defpackage (name options)
  (let ((nicknames nil) (use nil) (exports nil) (shadow nil) (shadowing nil) (imports nil) (interns nil)
        (text nil) (said nil))
    (dolist (option options)
      (unless (consp option)
        (%wrong-package "DEFPACKAGE with ~S, which is no option of a package" option))
      (when (member (car option) '(:size :documentation))
        (when (member (car option) said)
          (%wrong-package "DEFPACKAGE of ~A with ~S twice" (%name-string name) (car option)))
        (setq said (cons (car option) said)))
      (case (car option)
        (:nicknames (setq nicknames (append nicknames (cdr option))))
        (:use (setq use (append use (cdr option))))
        (:export (setq exports (append exports (cdr option))))
        (:shadow (setq shadow (append shadow (cdr option))))
        (:shadowing-import-from (setq shadowing (cons (cdr option) shadowing)))
        (:import-from (setq imports (cons (cdr option) imports)))
        (:intern (setq interns (append interns (cdr option))))
        (:size nil)
        (:documentation (setq text (car (cdr option))))
        (t (%wrong-package "DEFPACKAGE with ~S, which is not here yet" (car option)))))
    ;; the four ways into the package are for different names, and what is
    ;; made here is not what is offered
    (let ((shadowed (mapcar #'%name-string shadow))
          (shadowing (mapcar #'%name-string (apply #'append (mapcar #'cdr shadowing))))
          (imported (mapcar #'%name-string (apply #'append (mapcar #'cdr imports))))
          (made (mapcar #'%name-string interns))
          (name (%name-string name)))
      (%apart name :shadow shadowed :shadowing-import-from shadowing)
      (%apart name :shadow shadowed :import-from imported)
      (%apart name :shadow shadowed :intern made)
      (%apart name :shadowing-import-from shadowing :import-from imported)
      (%apart name :shadowing-import-from shadowing :intern made)
      (%apart name :import-from imported :intern made)
      (%apart name :export (mapcar #'%name-string exports) :intern made))
    ;; What the options name in other packages is found before the package
    ;; is made: a form that names what is not there makes nothing.
    (let* ((shadowing (%symbols-in (reverse shadowing)))
           (imports (%symbols-in (reverse imports)))
           (use (mapcar #'%package use))
           (package (or (find-package name)
                        (make-package name :nicknames nicknames))))
      (shadow (mapcar #'%name-string shadow) package)
      (shadowing-import shadowing package)
      (use-package use package)
      (import imports package)
      (dolist (symbol interns)
        (intern (%name-string symbol) package))
      (dolist (symbol exports)
        (export (intern (%name-string symbol) package) package))
      ;; what :DOCUMENTATION wrote is the text of the package (DOCUMENTATION, lisp/clos.lisp)
      (when (and text (fboundp 'documentation))
        (setf (documentation package t) text))
      package)))

(defmacro defpackage (name &rest options)
  `(%defpackage ',name ',options))

;; APROPOS-LIST finds the symbols whose names contain a string, whatever
;; the case of its letters: in one package, with the symbols it takes from
;; the packages it uses, or in every package. The list is in the order of
;; the names. APROPOS writes them, one to a line, and says which of them
;; has a value and which a function, the way SBCL's does.
(defun %apropos-key (symbol)
  (let ((home (symbol-package symbol)))
    (%string-append (symbol-name symbol) " " (if home (package-name home) ""))))

(defun apropos-list (string &optional package)
  (let ((part (string-upcase (string string))) (found nil))
    (dolist (in (if package (list (%package package)) (list-all-packages)))
      (dolist (symbol (%package-symbols in))
        (if (and (or package (eq (symbol-package symbol) in))
                 (search part (string-upcase (symbol-name symbol))))
            (setq found (cons symbol found)))))
    (sort found #'string< :key #'%apropos-key)))

(defun apropos (string &optional package)
  (dolist (symbol (apropos-list string package) (values))
    (fresh-line)
    (prin1 symbol)
    (if (boundp symbol) (write-string " (bound)"))
    (if (fboundp symbol) (write-string " (fbound)"))
    (terpri)))

;; GENTEMP makes a symbol that is in a package, the one that is typed in
;; unless it is given another: what the name begins with, T where nothing
;; says, and then a number that makes a name which the package has not got
;; yet. The numbers are its own, and *GENSYM-COUNTER* stays where it is.
;; The standard calls GENTEMP deprecated, and programs of its age call it.
;; Its loop is written out: LOOP names its tag with GENSYM, which would
;; move the counter wherever this function is not compiled yet.
(defvar %gentemp-counter 0)

(defun gentemp (&optional (prefix "T") (package *package*))
  (unless (stringp prefix)
    (%type-error prefix 'string "GENTEMP takes a string for what a name begins with, and ~S is none" prefix))
  (block nil
    (tagbody
     next
       (setq %gentemp-counter (1+ %gentemp-counter))
       (let ((name (%string-append prefix (%format "~D" %gentemp-counter)))) ; in tens, whatever *PRINT-BASE* is
         (unless (nth-value 1 (find-symbol name package))
           (return (values (intern name package)))))
       (go next))))

;;; Structures
;;;
;;; (defstruct name slot...) takes each slot as a name or as (name default)
;;; and defines MAKE-name with a keyword for each slot, name-P, COPY-name,
;;; and name-slot to read a slot, which SETF can write.
;;;
;;; The name can be a list, the name and then options:
;;;
;;; - (:CONC-NAME prefix) sets what the readers' names begin with. With NIL
;;;   or no prefix a reader has its slot's own name.
;;; - (:CONSTRUCTOR name) names a function that makes one, as often as you
;;;   like. A list of arguments after the name makes a function that takes
;;;   those and no keywords.
;;; - (:COPIER name) and (:PREDICATE name) name those two functions. NIL
;;;   for a name leaves the function out.
;;; - (:INCLUDE name) begins the structure with the slots of another type,
;;;   and a structure of the new type is one of the other as well. A slot
;;;   can get another default after that name.
;;; - (:PRINT-FUNCTION function) and (:PRINT-OBJECT function) name what
;;;   writes one, with the structure, a stream and, for the first, how deep
;;;   it lies. Each becomes a method of PRINT-OBJECT, so it wants the object
;;;   system (lisp/clos.lisp).
;;; - (:TYPE LIST), (:TYPE VECTOR) and (:TYPE (VECTOR element-type)) make
;;;   the structure a plain list or vector (issue #421). :NAMED puts the
;;;   structure's name in front of its slots, and only then is there a
;;;   predicate. (:INITIAL-OFFSET count) leaves that many elements free in
;;;   front. The name is no type: TYPEP knows nothing of it.
;;;
;;; After a slot's default, :READ-ONLY T leaves out what writes the slot,
;;; and :TYPE names the type that the slot holds: the constructor and what
;;; writes the slot refuse a value of another type, with a TYPE-ERROR, once
;;; TYPEP is there (lisp/clos.lisp), so a structure defined before it holds
;;; no type (issue #420). A slot with no :TYPE costs a structure nothing.
;;;
;;; A type keeps what it is made of on the property list of its name:
;;; (name slot...) under %STRUCTURE, which every structure of the type has
;;; too, each slot as (name default read-only type) under %SLOTS, and the type
;;; that it includes under %INCLUDES. A structure with a :TYPE keeps its
;;; layout under %TYPED instead: (representation element-type length names
;;; slots), each name as (index . name) and each slot as (name default
;;; read-only index).

(defun %symbol (&rest strings)
  (values (intern (apply #'%string-append strings))))

;; A slot as (name default read-only), from what DEFSTRUCT was given.
(defun %structure-slot (slot)
  (if (consp slot)
      (list (car slot) (cadr slot) (getf (cddr slot) :read-only))
      (list slot nil nil)))

;; A slot of a structure that is no list and no vector, as
;; (name default read-only type): %STRUCTURE-SLOT's three and the slot's
;; :TYPE, or T when it names none (issue #420). The four go into one list
;; at once: this runs for each slot as boot.lisp loads, and APPEND of a
;; fresh three-list cost the GC stress boot collections it need not (issue
;; #420, the texts' cost).
(defun %structure-slot* (slot)
  (if (consp slot)
      (list (car slot) (cadr slot) (getf (cddr slot) :read-only) (getf (cddr slot) :type t))
      (list slot nil nil t)))

;; VALUE when it is of TYPE, and a TYPE-ERROR when it is not (issue #420):
;; what a constructor of a structure and what writes a slot of one do for a
;; slot that holds a type. TYPE is from lisp/clos.lisp, so this runs only
;; after that file is loaded, where a structure with a typed slot is made.
(defun %slot-of-type (value type)
  (if (typep value type)
      value
      (error 'type-error :datum value :expected-type type)))

;; The form that a constructor or a writer puts where a slot's value goes:
;; the value as it is when the slot holds any type, and a value held to the
;; slot's :TYPE when it holds one (issue #420). A structure defined before
;; TYPEP is there (lisp/clos.lisp) holds no type, and the fourth of a slot
;; of a structure with a :TYPE is an index, no type: neither is checked.
(defun %slot-typed-value (value slot)
  (let ((type (cadddr slot)))
    (if (and type (not (eq type t)) (not (integerp type)) (fboundp 'typep))
        `(%slot-of-type ,value ',type)
        value)))

;; The variables that a list of arguments binds.
(defun %bound-names (lambda-list)
  (let ((names nil))
    (dolist (item lambda-list (reverse names))
      (cond ((member item '(&optional &rest &key &aux &allow-other-keys)))
            ((symbolp item) (setq names (cons item names)))
            (t (setq names (cons (if (consp (car item)) (cadr (car item)) (car item)) names))
               (if (caddr item) (setq names (cons (caddr item) names))))))))

;; A constructor with a list of arguments of its own: an argument that may
;; be left out, and has no default there, has its slot's.
(defun %constructor-arguments (lambda-list slots)
  (let ((defaulted nil))
    (mapcar (lambda (item)
              (cond ((member item '(&optional &key)) (setq defaulted t) item)
                    ((member item '(&rest &aux &allow-other-keys)) (setq defaulted nil) item)
                    ((and defaulted (symbolp item) (assoc item slots))
                     (list item (cadr (assoc item slots))))
                    (t item)))
            lambda-list)))

;; The &aux variables of a constructor's argument list that have no value
;; form: a bare symbol after &AUX, not (name form). A slot whose name is one
;; is left not set by the constructor, and its default and its :TYPE are not
;; used (issue #420).
(defun %aux-unset (lambda-list)
  (remove-if-not #'symbolp (cdr (member '&aux lambda-list))))

;; The function that a constructor is. MAKE takes a form for each slot, in
;; the slots' order, and gives the form that makes the structure. The
;; constructor with keywords never binds a slot's name that is a keyword,
;; a constant or a special variable: it binds a symbol of its own for that
;; slot, so a slot can have such a name and the default of another slot
;; reads the variable itself.
(defun %constructor-form (constructor slots make)
  (if (cdr constructor)
      (let ((bound (%bound-names (cadr constructor)))
            (unset (%aux-unset (cadr constructor))))
        `(defun ,(car constructor) ,(%constructor-arguments (cadr constructor) slots)
           ,(funcall make (mapcar (lambda (slot)
                                    ;; An &aux variable with no value leaves the slot not set,
                                    ;; so no type is checked there (issue #420); any other value
                                    ;; the constructor gives a typed slot is held to its :TYPE.
                                    (if (member (car slot) unset)
                                        (car slot)
                                        (%slot-typed-value (if (member (car slot) bound) (car slot) (cadr slot)) slot)))
                                  slots))))
      (let ((keys nil) (values nil))
        (dolist (slot slots)
          (let ((name (car slot)))
            (if (clara::variable-kind name)
                (let ((variable (make-symbol (symbol-name name)))) ; whose keyword is the slot's
                  (setq keys (cons (list variable (cadr slot)) keys)
                        values (cons variable values)))
                (setq keys (cons (list name (cadr slot)) keys)
                      values (cons name values)))))
        `(defun ,(car constructor) (&key ,@(reverse keys))
           ,(funcall make (mapcar #'%slot-typed-value (reverse values) slots))))))

;; The constructors of a structure: the ones with keywords first.
(defun %constructor-forms (constructors slots make)
  (mapcar (lambda (constructor) (%constructor-form constructor slots make))
          (append (remove-if #'cdr constructors) (remove-if-not #'cdr constructors))))

;; The functions that read and write the slots. A structure reads a slot
;; by its place among the slots; a list or a vector, which has a
;; REPRESENTATION, by the index that the slot carries. A reader has the
;; slot's own name when the structure has no prefix for it.
(defun %accessor-forms (conc-name slots name representation)
  (let ((index -1))
    (mapcan (lambda (slot)
              (setq index (if representation (cadddr slot) (1+ index)))
              (let* ((reader (if conc-name (%symbol conc-name (symbol-name (car slot))) (car slot)))
                     (writer (%symbol "%SET-" (symbol-name reader))))
                `((defun ,reader (object)
                    ,(cond ((null representation) `(%structure-ref object ',name ,index))
                           ((eq representation 'list) `(nth ,index object))
                           (t `(aref object ,index))))
                  ,@(unless (caddr slot)
                      `((defun ,writer (object value)
                          ,(cond ((null representation)
                                  `(%structure-set object ',name ,index ,(%slot-typed-value 'value slot)))
                                 ((eq representation 'list) `(setf (nth ,index object) value))
                                 (t `(setf (aref object ,index) value))))
                        (defsetf ,reader ,writer))))))
            slots)))

;; Whether OBJECT is a list with NAME at INDEX, which is how a named
;; structure of the type LIST is told from other lists.
(defun %typed-list-p (object index name)
  (do ((head object (cdr head))
       (i 0 (1+ i)))
      ((or (atom head) (= i index))
       (and (consp head) (eq (car head) name)))))

;; Whether OBJECT is a vector as long as the structure with NAME at INDEX.
(defun %typed-vector-p (object index name length)
  (and (vectorp object)
       (>= (length object) length)
       (eq (aref object index) name)))

;; DEFSTRUCT with a :TYPE: the structure is a list or a vector. The slots
;; of an included structure come first, as it laid them out, then the
;; elements that :INITIAL-OFFSET leaves free, then the name when the
;; structure is :NAMED, then its own slots.
(defun %typed-defstruct (name representation element-type named offset include overrides
                         conc-name constructors copier predicate slots)
  (let* ((parent (and include (get include '%typed)))
         (start (+ (if parent (caddr parent) 0) (or offset 0)))
         (index (if named start (1- start)))
         (names (append (if parent (cadddr parent)) (if named (list (cons start name)))))
         (slots (append (mapcar (lambda (slot)
                                  (let ((again (assoc (car slot) overrides)))
                                    (if again
                                        (list (car slot) (cadr again) (caddr again) (cadddr slot))
                                        slot)))
                                (if parent (nth 4 parent)))
                        (mapcar (lambda (slot)
                                  (setq index (1+ index))
                                  (append (%structure-slot slot) (list index)))
                                slots)))
         (length (1+ index))
         (indices (mapcar #'cadddr slots)))
    (if (and include (not parent))
        (error "DEFSTRUCT cannot include ~S in ~S: ~S is no structure with a :TYPE" include name include))
    (if (and parent (not (and (eq (car parent) representation) (equal (cadr parent) element-type))))
        (error "DEFSTRUCT cannot include ~S in ~S: the two do not have the same :TYPE" include name))
    (if (and named (not (eq element-type t)) (not (typep name element-type)))
        (error "DEFSTRUCT cannot make ~S :NAMED: a vector of ~S holds no symbol" name element-type))
    `(progn
       (%put ',name '%typed '(,representation ,element-type ,length ,names ,slots))
       ,@(%constructor-forms
          constructors slots
          (lambda (values)
            (let ((elements (make-list length :initial-element (if (eq representation 'list) nil 0)))
                  (made (make-symbol "MADE")))
              (dolist (entry names)
                (setf (nth (car entry) elements) `(quote ,(cdr entry))))
              (mapc (lambda (index value) (setf (nth index elements) value)) indices values)
              (cond ((eq representation 'list) `(list ,@elements))
                    ((eq element-type t) `(vector ,@elements))
                    (t `(let ((,made (make-array ,length :element-type ',element-type)))
                          ,@(mapcar (lambda (entry) `(setf (aref ,made ,(car entry)) ',(cdr entry))) names)
                          ,@(mapcar (lambda (index value) `(setf (aref ,made ,index) ,value)) indices values)
                          ,made))))))
       ,@(if predicate
             `((defun ,predicate (object)
                 ,(if (eq representation 'list)
                      `(%typed-list-p object ,start ',name)
                      `(%typed-vector-p object ,start ',name ,length)))))
       ,@(if copier
             `((defun ,copier (object)
                 (copy-seq object))))
       ,@(%accessor-forms conc-name slots name representation)
       ',name)))

(defun %defstruct (name options slots)
  (let* ((text (symbol-name name))
         (conc-name (%string-append text "-"))
         (constructors nil) (constructor-named nil)
         (copier (%symbol "COPY-" text))
         (predicate (%symbol text "-P")) (predicate-named nil)
         (include nil) (overrides nil) (printer nil) (inherited nil)
         (representation nil) (element-type t) (named nil) (offset nil))
    (dolist (option options)
      (let* ((key (if (consp option) (car option) option))
             (given (and (consp option) (cdr option)))
             (argument (car given)))
        (case key
          (:conc-name (setq conc-name (if argument (string argument))))
          (:constructor (setq constructor-named t)
                        (cond ((null given) (setq constructors (cons (list (%symbol "MAKE-" text)) constructors)))
                              (argument (setq constructors (cons given constructors)))))
          (:copier (if given (setq copier argument)))
          (:predicate (if given (setq predicate argument predicate-named argument)))
          (:include (setq include argument overrides (mapcar #'%structure-slot (cdr given))))
          (:print-function (if given (setq printer `(lambda (object stream) (funcall (function ,argument) object stream 0)))))
          (:print-object (if given (setq printer `(function ,argument))))
          (:type
           (cond ((eq argument 'list) (setq representation 'list))
                 ((eq argument 'vector) (setq representation 'vector))
                 ((and (consp argument) (eq (car argument) 'vector))
                  (setq representation 'vector
                        element-type (if (or (null (cdr argument)) (eq (cadr argument) '*)) t (cadr argument))))
                 (t (error "DEFSTRUCT makes a structure a LIST or a VECTOR, and (:TYPE ~S) names neither" argument))))
          (:named (setq named t))
          (:initial-offset
           (unless (and (integerp argument) (>= argument 0))
             (error "DEFSTRUCT takes a count of elements after :INITIAL-OFFSET, and ~S is none" argument))
           (setq offset argument))
          (t (error "DEFSTRUCT does not know the option ~S" option)))))
    (unless constructor-named
      (setq constructors (list (list (%symbol "MAKE-" text)))))
    (cond
      (representation
       (if printer
           (error "DEFSTRUCT takes no :PRINT-FUNCTION and no :PRINT-OBJECT with a :TYPE: ~S prints as the ~A that it is"
                  name (if (eq representation 'list) "list" "vector")))
       (if (and predicate-named (not named))
           (error "DEFSTRUCT cannot define the predicate ~S: ~S has a :TYPE and is not :NAMED" predicate-named name))
       (%typed-defstruct name representation element-type named offset include overrides
                         conc-name constructors copier (and named predicate) slots))
      (t
       (if offset
           (error "DEFSTRUCT takes :INITIAL-OFFSET only with a :TYPE, and ~S has none" name))
       (when include
         (unless (get include '%structure)
           ;; a CELL-ERROR, which keeps the name: the loader of /home asks later whether it is there
           (error (%make-condition 'cell-error
                                   (%plainly (format nil "DEFSTRUCT cannot include ~S, which is not the name of a structure"
                                                     include))
                                   (list 'name include))))
         (setq inherited (mapcar (lambda (slot) (or (assoc (car slot) overrides) slot))
                                 (get include '%slots))))
       (let* ((slots (append inherited (mapcar #'%structure-slot* slots)))
              (type (cons name (mapcar #'car slots))))
         `(progn
            (%put ',name '%structure ',type) ; for whoever asks what the name is the type of (lisp/clos.lisp)
            (%put ',name '%slots ',slots)
            (%put ',name '%includes ',include)
            (%put ',name '%constructor ',(caar (remove-if #'cdr constructors))) ; for #S (kernel/lisp/read.c)
            ,@(%constructor-forms constructors slots
                                  (lambda (values) `(%make-structure ',type ,@values)))
            ,@(if predicate
                  `((defun ,predicate (object)
                      (%structure-p object ',name))))
            ,@(if copier
                  `((defun ,copier (object)
                      (copy-structure object))))
            ,@(%accessor-forms conc-name slots name nil)
            ,@(if printer
                  `((defmethod print-object ((object ,name) stream)
                      (funcall ,printer object stream))))
            ',name))))))

;; A text before the slots says what the structure is, and DOCUMENTATION
;; keeps it (lisp/clos.lisp).
(defmacro defstruct (name &rest slots)
  (let ((form (%defstruct (if (consp name) (car name) name)
                          (if (consp name) (cdr name))
                          (if (stringp (car slots)) (cdr slots) slots))))
    ;; a name that is a declaration's is not a type's as well (issue #623)
    (setq form `(progn (%no-declaration ',(if (consp name) (car name) name) 'defstruct) ,form))
    (if (stringp (car slots))
        `(prog1 ,form
           (setf (documentation ',(if (consp name) (car name) name) 'structure) ,(car slots)))
        form)))

;;; Conditions
;;;
;;; A type of condition is a name. DEFINE-CONDITION leaves what there is to
;;; know about it on the property list of the name, under %CONDITION: the
;;; parents of the type, and then its own slots, each as (name initarg
;;; default), where the default is a function of no arguments, or NIL, and
;;; the initarg is a list when the slot has more than one :INITARG. The
;;; substrate looks at the parents to see whether a clause of a
;;; HANDLER-CASE takes a condition (kernel/lisp/eval.c). A condition is its
;;; type, what it says to a person, and the names of its slots with their
;;; values in turn.
;;;
;;; What a condition says is made when the condition is: for the types
;;; below SIMPLE-CONDITION, what FORMAT makes of the control string and its
;;; arguments; and for a type whose DEFINE-CONDITION has a :REPORT, or one
;;; below such a type, what the report says, which is a string, or a
;;; function of the condition and a stream that writes it, by itself or by
;;; its name. The report of a type is under %REPORT on the property list of
;;; its name. A condition of a type that has nothing to say shows its type
;;; and its slots. So does a condition whose report signals an error: the
;;; report of a condition that MAKE-CONDITION made with no arguments reads
;;; slots that have no value.

(defun %slots (type)
  (let ((known (get type '%condition)))
    (unless known
      ;; a CELL-ERROR, which keeps the name, for the same reason as the one of DEFSTRUCT
      (error (%make-condition 'cell-error (%plainly (format nil "~S is not the name of a type of condition" type))
                              (list 'name type))))
    (append (cdr known) (mapcan #'%slots (car known)))))

;; The rest of a property list from the indicator on, when it is there.
(defun %supplied (plist indicator)
  (do ((rest plist (cddr rest))) ((null rest) nil)
    (if (eq (car rest) indicator) (return rest))))

;; What a type of condition says for itself: its own report, or that of
;; the first type above it that has one, as DEFINE-CONDITION names them.
;; SIMPLE-CONDITION's is %SAID, which stands for what FORMAT makes of the
;; control string.
(defun %report (type)
  (or (get type '%report)
      (some #'%report (car (get type '%condition)))))

;; What a condition of a type with these slots says. A function is given
;; a condition that says nothing yet, and what it writes is what the one
;; that is made says. This is the old way, for a type without a report
;; function of a program's: SIMPLE-CONDITION's %SAID, which FORMAT does,
;; and a report that is a string. A report function runs when the
;; condition is written, not here (%CONDITION-TEXT, issue #302).
(defun %said (type values)
  (let ((report (%report type)))
    (cond ((null report) nil)
          ((stringp report) report)
          ((eq report '%said)
           (let ((control (getf values 'format-control)))
             (if (or (stringp control) (functionp control)) ; a function stands for a control string (issue #469)
                 (%plainly (apply #'format nil control (getf values 'format-arguments))))))
          (t (let ((condition (%make-condition type nil values)))
               (handler-case (%plainly
                               (with-output-to-string (stream)
                                 (funcall report condition stream)))
                 (error () nil)))))))

;; What a condition says when it is written, which the printer asks for
;; (kernel/lisp/print.c, %CONDITION-TEXT, issue #302): the report of its
;; type, run now and given the condition itself, not a stand-in made when
;; the condition was. A report that is a string or SIMPLE-CONDITION's
;; %SAID (FORMAT of the control string) says the same whenever it runs. A
;; report function that signals signals from here, so the write signals,
;; where MAKE-CONDITION no longer does (SBCL is the measure, issue #302).
(defun %condition-text (condition)
  (let* ((type (%type-of condition)) (report (%report type)) (values (%condition-slots condition)))
    (cond ((null report) nil)
          ((stringp report) report)
          ((eq report '%said)
           (let ((control (getf values 'format-control)))
             (if (or (stringp control) (functionp control))
                 (%plainly (apply #'format nil control (getf values 'format-arguments))))))
          (t (%plainly
               (with-output-to-string (stream)
                 (funcall report condition stream)))))))

;; What (:DEFAULT-INITARGS key form ...) says for a type of condition and
;; for the types above it, the type's own first: a list of (key function),
;; where the function gives the value of the form.
(defun %default-initargs (type)
  (append (get type '%default-initargs)
          (mapcan #'%default-initargs (car (get type '%condition)))))

;; The keys that fill a slot: DEFINE-CONDITION keeps a symbol for one
;; :INITARG and a list for several.
(defun %initargs (slot)
  (let ((named (cadr slot)))
    (if (listp named) named (list named))))

;; The rest of an argument list from the first key that is one of those:
;; when several keys of one slot are given, the first from the left fills it.
(defun %first-key (arguments keys)
  (do ((rest arguments (cddr rest))) ((null rest) nil)
    (if (member (car rest) keys) (return rest))))

;; The names of types of condition in a type that is written as a list,
;; in the order in which they are written.
(defun %condition-names-in (type)
  (cond ((consp type)
         (do ((rest (cdr type) (cdr rest)) (names nil))
             ((atom rest) names)
           (setq names (append names (%condition-names-in (car rest))))))
        ((and type (symbolp type) (get type '%condition)) (list type))))

;; A type of condition that is below each of the types that are named,
;; with no slot of its own. It is made the first time that it is asked
;; for, with a name that is in no package, and the first of the names
;; keeps it.
(defun %joined-condition (names)
  (let ((known (assoc names (get (car names) '%joined) :test #'equal)))
    (if known
        (cdr known)
        (let ((name (make-symbol (format nil "~{~A~^-AND-~}" names))))
          (eval `(define-condition ,name ,names ()))
          (%put (car names) '%joined (cons (cons names name) (get (car names) '%joined)))
          name))))

;; A type that is written as a list, an OR or an AND of types of
;; condition, stands for one type of condition that is a subtype of it
;; (CLHS 9.1.1 and MAKE-CONDITION, issue #650). It is the first name in
;; the list that is such a subtype: the first type of an OR, and the type
;; of an AND that is below the others. An AND of names with none below
;; the others, (AND SIMPLE-ERROR TYPE-ERROR), stands for a type that is
;; below each of them, which is made for it: a condition of it is of the
;; type that was asked for. Any other list is refused, a TYPE-ERROR as
;; for an object that is no type of condition.
(defun %condition-below (type)
  (let ((names (%condition-names-in type)))
    (or (find-if (lambda (name) (subtypep name type)) names)
        (if (and (eq (car type) 'and) names (equal names (cdr type)))
            (%joined-condition names))
        (error (%make-condition 'type-error
                                (%plainly (format nil "MAKE-CONDITION wants a type of condition, and ~S does not stand for one type of condition"
                                                  type))
                                (list 'datum type 'expected-type '(or symbol class)))))))

;; What MAKE-CONDITION makes a condition of: the name of a type, or a
;; class of conditions, which stands for its name (the object system keeps
;; the name first in a class, lisp/clos.lisp).
(defun %condition-name (type)
  (cond ((symbolp type) type)
        ((%structure-p type 'class) (%structure-ref type 'class 0))
        ((consp type) (%condition-below type))
        (t (error (%make-condition 'type-error
                                   (%plainly (format nil "MAKE-CONDITION wants the name of a type of condition or a class of conditions, and ~S is not one"
                                                     type))
                                   (list 'datum type 'expected-type '(or symbol class)))))))

;; A key that MAKE-CONDITION was not given has the value of its form in
;; :DEFAULT-INITARGS, which is evaluated each time, and that of the type
;; nearest to the condition's own when several say one: the forms of the
;; others are not evaluated then.
(defun make-condition (type &rest arguments)
  (setq type (%condition-name type))
  (let ((slots (%slots type)) (values nil))
    (dolist (default (%default-initargs type))
      (unless (%supplied arguments (car default))
        (setq arguments (append arguments (list (car default) (funcall (cadr default)))))))
    (do ((rest arguments (cddr rest))) ((null rest))
      (unless (some (lambda (slot) (member (car rest) (%initargs slot))) slots)
        (error "a condition of the type ~S has no slot that ~S is the argument for"
               type (car rest))))
    (dolist (slot slots)
      (unless (%supplied values (car slot))
        (let ((given (%first-key arguments (%initargs slot))))
          (cond (given
                 (setq values (append values (list (car slot) (cadr given)))))
                ((caddr slot)
                 (setq values (append values (list (car slot) (funcall (caddr slot))))))))))
    ;; A report function runs when the condition is written, not here
    ;; (issue #302): the condition is made saying nothing, and the printer
    ;; asks Lisp for its text when it writes it (%CONDITION-TEXT,
    ;; kernel/lisp/print.c). A report that is a string, or
    ;; SIMPLE-CONDITION's %SAID that FORMAT does, has no side effect and
    ;; says the same whenever it runs, so it is made now.
    (let ((report (%report type)))
      (%make-condition type
                       (if (or (functionp report) (and report (symbolp report) (not (eq report '%said))))
                           nil
                           (%said type values))
                       values))))

(defun %slot (condition name)
  (let ((found (%supplied (%condition-slots condition) name)))
    (if found
        (cadr found)
        (error "the slot ~A of ~S has no value" name condition))))

;; A slot as DEFINE-CONDITION writes it, a name or (name option value...):
;; the form that makes what is kept of it, and the functions that read it.
(defun %slot-form (slot)
  (let ((name (if (consp slot) (car slot) slot)) (initargs nil) (default nil))
    (do ((options (if (consp slot) (cdr slot)) (cddr options))) ((null options))
      (case (car options)
        (:initarg (setq initargs (append initargs (list (cadr options)))))
        (:initform (setq default `(lambda () ,(cadr options))))
        ((:reader :writer :accessor :type :documentation))
        (t (error "DEFINE-CONDITION with the slot option ~S, which is not here yet"
                  (car options)))))
    `(list ',name ',(if (cdr initargs) initargs (car initargs)) ,default)))

;; The readers of a slot before the object system is loaded: each is an
;; ordinary function, as the readers of the language's own conditions
;; are. Nothing writes a slot then.
(defun %slot-readers (slot)
  (let ((readers nil))
    (do ((options (if (consp slot) (cdr slot)) (cddr options))) ((null options) readers)
      (if (eq (car options) :writer)
          (error "DEFINE-CONDITION with the slot option :WRITER, which is not here yet"))
      (if (member (car options) '(:reader :accessor))
          (setq readers (cons `(defun ,(cadr options) (condition)
                                 (%slot condition ',(car slot)))
                              readers))))))

;; Once the object system is loaded (lisp/clos.lisp), each :READER,
;; :WRITER and :ACCESSOR of a slot is a method of a generic function, as
;; DEFCLASS makes one for a slot of a class (issue #628). The object
;; system gives two forms, %CONDITION-ACCESSORS: the first refuses a name
;; that has an ordinary function, before anything changes, and the second
;; makes the methods.
(defmacro define-condition (name parents slots &rest options)
  (let ((report nil) (defaults nil)
        (methods (if (fboundp '%condition-accessors) (%condition-accessors name slots))))
    (dolist (option options)
      (cond ((eq (car option) :report)
             (setq report (if (or (stringp (cadr option)) (symbolp (cadr option)))
                              `',(cadr option)
                              `(function ,(cadr option)))))
            ((eq (car option) :default-initargs)
             (do ((rest (cdr option) (cddr rest))) ((null rest))
               (unless (consp (cdr rest))
                 (error "DEFINE-CONDITION wants a form after each key of :DEFAULT-INITARGS, and ~S has none"
                        (car rest)))
               (setq defaults
                     (append defaults (list `(list ',(car rest) (lambda () ,(cadr rest))))))))
            ((not (eq (car option) :documentation))
             (error "DEFINE-CONDITION with ~S, which is not here yet" (car option)))))
    `(progn
       (%no-declaration ',name 'define-condition)
       ,@(if methods (list (car methods)))
       (%put ',name '%condition
             (list ',(or parents '(condition)) ,@(mapcar #'%slot-form slots)))
       (%put ',name '%report ,report)
       (%put ',name '%default-initargs (list ,@defaults))
       ,@(if methods (cdr methods) (mapcan #'%slot-readers slots))
       ',name)))

;; The types that Common Lisp begins with, as far as the substrate signals
;; them. CONDITION is the one without a parent.
(%put 'condition '%condition (list nil))
(define-condition warning (condition) ())
(define-condition serious-condition (condition) ())
(define-condition error (serious-condition) ())
(define-condition storage-condition (serious-condition) ())
(define-condition simple-condition (condition)
  ((format-control :initarg :format-control :reader simple-condition-format-control)
   (format-arguments :initarg :format-arguments :initform nil
                     :reader simple-condition-format-arguments))
  (:report %said))
(define-condition simple-error (simple-condition error) ())
(define-condition simple-warning (simple-condition warning) ())
;; A STYLE-WARNING is a warning about how a program is written, which a
;; handler can tell from a warning that matters and muffle by itself.
;; Nothing of the system signals one: a program does, and COMPILE-FILE
;; counts it apart.
(define-condition style-warning (warning) ())
(define-condition type-error (error)
  ((datum :initarg :datum :reader type-error-datum)
   (expected-type :initarg :expected-type :reader type-error-expected-type)))
(define-condition simple-type-error (simple-condition type-error) ())
(define-condition program-error (error) ())
(define-condition control-error (error) ())
(define-condition cell-error (error)
  ((name :initarg :name :reader cell-error-name)))
(define-condition unbound-variable (cell-error) ())
(define-condition undefined-function (cell-error) ())
;; An ARITHMETIC-ERROR keeps the function that failed and the numbers that
;; it had. The substrate fills both for a division by zero in /, FLOOR,
;; TRUNCATE, CEILING, ROUND, their four kin with an F, MOD and REM
;; (lisp_division_by_zero, kernel/lisp/eval.c), and EXPT for zero to a
;; negative power; for every other arithmetic error both are NIL. The two
;; readers are written by hand, since the substrate makes its overflows
;; with no slots at all, and a reader that DEFINE-CONDITION writes fails on
;; a slot that is not there.
(define-condition arithmetic-error (error)
  ((operation :initarg :operation :initform nil)
   (operands :initarg :operands :initform nil)))

(defun %arithmetic-slot (condition name)
  (unless (let ((type (%type-of condition)))
            (and (symbolp type) (%of-type type 'arithmetic-error)))
    (error 'type-error :datum condition :expected-type 'arithmetic-error))
  (cadr (%supplied (%condition-slots condition) name)))

(defun arithmetic-error-operation (condition)
  (%arithmetic-slot condition 'operation))

(defun arithmetic-error-operands (condition)
  (%arithmetic-slot condition 'operands))
(define-condition division-by-zero (arithmetic-error) ())
(define-condition floating-point-overflow (arithmetic-error) ())
(define-condition floating-point-invalid-operation (arithmetic-error) ())
;; The standard's other two conditions for floats are types here and
;; nothing signals them: a result that is too small for its kind is the
;; nearest float, zero in the end, and one that had to be rounded is the
;; rounded one. A handler can name either.
(define-condition floating-point-underflow (arithmetic-error) ())
(define-condition floating-point-inexact (arithmetic-error) ())

;; What goes wrong with a package: there is none of that name, it is used
;; by another when it is to be deleted, or it would come to have two
;; symbols of one name (kernel/lisp/builtin.c). The condition keeps the
;; package, or the name that found none.
(define-condition package-error (error)
  ((package :initarg :package :reader package-error-package)))

;; What goes wrong with a stream keeps the stream. A condition that the
;; reader makes keeps the stream that READ had its text from, and for a
;; string that was read by itself the string and how far the reader came in
;; it (kernel/lisp/builtin.c): the first to ask for the stream gets one
;; that reads the rest of that string, and it stays the condition's.
(define-condition stream-error (error)
  ((stream :initarg :stream)))

(defun stream-error-stream (condition)
  (let ((found (%supplied (%condition-slots condition) 'stream)))
    (unless found
      (error "the slot ~A of ~S has no value" 'stream condition))
    (if (consp (cadr found))
        (rplaca (cdr found) (make-string-input-stream (car (cadr found)) (cdr (cadr found)))))
    (cadr found)))
;; END-OF-FILE says what ended: the stream that has nothing more to read.
;; The report runs when the condition is written (issue #302), so it names
;; the stream that a reader filled, which STREAM-ERROR-STREAM gives (issue
;; #393).
(define-condition end-of-file (stream-error) ()
  (:report (lambda (condition stream)
             (format stream "~S has nothing more to read" (stream-error-stream condition)))))
(define-condition parse-error (error) ())

;; *PRINT-READABLY* asked for a text that reads back as the same object,
;; and the printer came to an object that has none: a function, a package,
;; a stream, an instance of a class. The condition keeps the object. The
;; printer in C makes it with these words too (kernel/lisp/builtin.c).
(define-condition print-not-readable (error)
  ((object :initarg :object :reader print-not-readable-object))
  (:report (lambda (condition stream)
             (format stream "~S has no text that reads back as the same object, which *PRINT-READABLY* asks for"
                     (print-not-readable-object condition)))))
(define-condition reader-error (parse-error stream-error) ())

(defmacro ignore-errors (&body body)
  `(handler-case (progn ,@body)
     (error (condition) (values nil condition))))

;;; Numbers by chance
;;;
;;; RANDOM gives a number below a limit, an integer below an integer and a
;;; float below a float, and every one of them as likely as any other. The
;;; numbers are made by a rule from a state, which is an object
;;; (kernel/lisp/builtin.c has the rule): *RANDOM-STATE* is the one that
;;; RANDOM goes by when it is given no other, (make-random-state t) begins
;;; one that nobody has seen, and (make-random-state) is a copy of the
;;; current one, which will draw the same numbers. A state is in the world
;;; like anything else: a world that was saved comes back with its states
;;; where they were. So these are numbers for a game or a model, and a
;;; program can have its run once more; a key is made of the numbers that
;;; nobody can guess (lisp/random.lisp).
;;;
;;; A new state begins from 256 bits that the machine's entropy device
;;; hands over, when lisp/random.lisp has found one and said so
;;; (CLARA:PROVIDE-ENTROPY), and otherwise from the time of day, the ticks
;;; of the timer, and how many states were begun before it.

(%put 'random-state '%structure '(random-state a b c d e f g h))

(defvar %entropy nil) ; the function that lisp/random.lisp handed over: eight numbers of 32 bits that nobody can guess, or NIL
(defvar %states 0)    ; how many states were begun from the clock

(defun random-state-p (object)
  (%structure-p object 'random-state))

(defun %random-state (words)
  (apply #'%make-structure '(random-state a b c d e f g h) words))

;; The eight words of STATE as a list, to compare one state with another
;; (issue #416).
(defun %random-state-words (state)
  (let ((words nil))
    (dotimes (i 8 (nreverse words))
      (push (%structure-ref state 'random-state i) words))))

;; The printer writes a state as #S(RANDOM-STATE :A ... :H ...), and the
;; reader makes a state of that text again (CLHS 22.1.3.10, issue #656):
;; #S calls the function that it finds under %CONSTRUCTOR, which takes
;; each slot by its keyword, as the one that DEFSTRUCT leaves there
;; (kernel/lisp/read.c). A slot is half of a word of 64 bits.
(defun %read-random-state (&key (a 0) (b 0) (c 0) (d 0) (e 0) (f 0) (g 0) (h 0))
  (let ((words (list a b c d e f g h)))
    (dolist (word words)
      (unless (and (integerp word) (<= 0 word 4294967295))
        (%type-error word '(integer 0 4294967295)
                     "~S is no slot of a random state, which is an integer from 0 to 4294967295" word)))
    (%random-state words)))

(%put 'random-state '%constructor '%read-random-state)

;; A state begun from a number, and from the clock as well when CLOCK says so.
(defun %begun-random-state (number clock)
  (%random-seed (%random-state '(0 0 0 0 0 0 0 0)) 'random-state number clock))

(defun make-random-state (&optional state)
  (cond ((null state) (copy-structure *random-state*))
        ((random-state-p state) (copy-structure state))
        ((eq state t)
         (setq %states (1+ %states))
         (let ((words (and %entropy (ignore-errors (funcall %entropy)))))
           (if words
               (%random-state words)
               (%begun-random-state %states t))))
        (t (%type-error state '(or random-state (member nil t))
                        "~S is not a random state, T or NIL, which is what a new random state is made of" state))))

(defvar *random-state* (make-random-state t))

;; The first *RANDOM-STATE* begins from the clock, because lisp/boot.lisp
;; loads before the machine's entropy device is found (lisp/random.lisp).
;; These two keep that first state and a copy of its words, so that
;; CLARA.RANDOM:START can begin the state anew from the device, but only
;; while it is still the first state: the same object, so that nobody set
;; the variable, with the words it began with, so that nobody drew from it.
;; A saved world that drew or set goes on as it was. RANDOM writes nothing
;; of this at a call (issue #416): the one comparison is here, once a
;; machine starts.
(defvar %initial-random-state *random-state*)
(defvar %initial-random-words (%random-state-words *random-state*))

(defun %seed-random-from-device ()
  (when (and %entropy
             (eq *random-state* %initial-random-state)
             (equal (%random-state-words *random-state*) %initial-random-words))
    (let ((words (ignore-errors (funcall %entropy))))
      (when words
        (setq *random-state* (%random-state words))))))

(defun random (limit &optional (state *random-state*))
  (%random limit state 'random-state))

;;; Streams
;;;
;;; A stream is where characters go to, or come from. One that is written
;;; to has a function that is given a string: the printer makes strings
;;; (kernel/lisp/builtin.c), and whatever writes hands one to a stream. One
;;; that is read from has a text, the characters that came in and are not
;;; read yet, and READ-CHAR, READ-LINE and READ take what they give from
;;; there. The text of a string stream is its string. A stream that somebody
;;; types at has a function as well, which gives the next line that was
;;; typed, or NIL when no more will come: a line is what a person types, and
;;; takes back until it is right, so a console hands over lines
;;; (lisp/console.lisp), and each is the stream's text, with the new line
;;; that ended it, until it is read.
;;;
;;; A stream can stand for others. A synonym stream is whatever stream a
;;; variable holds at the moment, a two-way stream reads from one stream and
;;; writes to another, and a broadcast stream writes to several. Whatever
;;; reads or writes begins by finding the stream that the characters come
;;; from or go to in the end (%INPUT, %OUTPUT).
;;;
;;; *TERMINAL-IO* is the terminal that a thread is at: the console, or the
;;; window of a REPL that is in one (lisp/terminal.lisp). *QUERY-IO*,
;;; *DEBUG-IO*, *ERROR-OUTPUT* and *TRACE-OUTPUT* are synonym streams of it.
;;; So a question is asked and answered at the terminal, the debugger speaks
;;; there, and a warning and what TIME says are written there, wherever
;;; *STANDARD-OUTPUT* and *STANDARD-INPUT* have been made to lead meanwhile;
;;; and each of the four can be made to lead somewhere else by itself.
;;; *STANDARD-OUTPUT* begins as the substrate's own console and
;;; *STANDARD-INPUT* as a stream with nothing in it, and *TERMINAL-IO* as
;;; the two of them. The console that is written in Lisp puts its stream in
;;; all three when it starts.
;;;
;;; The printer writes a stream as its kind and its address
;;; (kernel/lisp/print.c), by the ninth and the tenth of these slots, and
;;; it knows a stream by how many slots there are: the two change together.

(defstruct %stream
  write       ; a function of a string, or NIL for a stream that cannot be written to
  read        ; a function of no arguments that gives the next line that came in, or NIL
  (fresh t)   ; nothing has been written since the last new line
  parts       ; of a string stream that is written to: what was written, the last first
  close       ; a function of no arguments for CLOSE to call, when closing is more than letting go
  text        ; of a stream that is read from: what came in and is not all read yet, a string
  (at 0)      ; how many of its characters are read,
  (end 0)     ; and where it ends
  kind        ; STRING-STREAM, FILE-STREAM, SYNONYM-STREAM, TWO-WAY-STREAM, BROADCAST-STREAM, CONCATENATED-STREAM
              ; or ECHO-STREAM, and NIL for any other
  of          ; what a stream is made of that stands for others: a symbol, (input . output), or a list of streams
  (open t)    ; CLOSE has not been called for it
  (written 0)); how many characters were written since the last new line

(defvar *standard-output* (make-%stream :write #'%console-write))
(defvar *standard-input* (make-%stream :text ""))
(defvar *terminal-io* (make-%stream :kind 'two-way-stream :of (cons *standard-input* *standard-output*)))
(defvar *query-io* (make-%stream :kind 'synonym-stream :of '*terminal-io*))
(defvar *debug-io* (make-%stream :kind 'synonym-stream :of '*terminal-io*))
(defvar *error-output* (make-%stream :kind 'synonym-stream :of '*terminal-io*))
(defvar *trace-output* (make-%stream :kind 'synonym-stream :of '*terminal-io*))

(defun streamp (object)
  (%stream-p object))

;; The stream that STREAM stands for in the end, to be written to when
;; OUTPUT is true and to be read from otherwise: the stream of a synonym
;; stream's variable, and the one side of a two-way stream, as often as it
;; takes. A stream that stands for itself has no end, and is an error.
(defun %leads-to (stream output)
  (let ((steps 0))
    (loop
      (unless (%stream-p stream)
        (%type-error stream 'stream "~S is not a stream" stream))
      (let ((kind (%stream-kind stream)))
        (cond ((not (%stream-open stream))
               (error (if output
                          "a stream that is closed takes nothing more"
                          "a stream that is closed gives nothing more")))
              ((eq kind 'synonym-stream)
               (setq stream (symbol-value (%stream-of stream))))
              ((eq kind 'two-way-stream)
               (setq stream (if output (cdr (%stream-of stream)) (car (%stream-of stream)))))
              (t (return stream))))
      (setq steps (1+ steps))
      (when (> steps 64)
        (error "a synonym stream that leads back to itself is no stream to write to or to read from")))))

;; Where what is written to STREAM goes: NIL is *STANDARD-OUTPUT* and T is
;; *TERMINAL-IO*.
(defun %output (stream)
  (if stream
      (if (eq stream t) (setq stream *terminal-io*))
      (setq stream *standard-output*))
  (if (and (%stream-p stream) (%stream-write stream))
      stream
      (let ((end (and (%stream-p stream) (%leads-to stream t))))
        (unless (and end (%stream-write end))
          (if (and end (%bytes-p end t))
              (error "~S is a stream of bytes: WRITE-BYTE and WRITE-SEQUENCE write to it, and nothing writes characters there"
                     stream))
          (%type-error stream '(and stream (satisfies output-stream-p))
                       "~S is not a stream that can be written to" stream))
        end)))

;; Where what is read from STREAM comes from: NIL is *STANDARD-INPUT* and T
;; is *TERMINAL-IO*.
(defun %input (stream)
  (if stream
      (if (eq stream t) (setq stream *terminal-io*))
      (setq stream *standard-input*))
  (if (and (%stream-p stream) (or (%stream-read stream) (%stream-text stream)))
      stream
      (let ((end (and (%stream-p stream) (%leads-to stream nil))))
        (unless (and end (or (%stream-read end) (%stream-text end)))
          (if (and end (%bytes-p end nil))
              (error "~S is a stream of bytes: READ-BYTE and READ-SEQUENCE read from it, and nothing reads characters there"
                     stream))
          (%type-error stream '(and stream (satisfies input-stream-p))
                       "~S is not a stream that can be read from" stream))
        end)))

;; What the pretty printer handed over, once lisp/pprint.lisp is loaded
;; (CLARA:PROVIDE-PRETTY-PRINTER): the function that writes an object to a
;; stream while *PRINT-PRETTY* is true, the function that says which
;; column one of its own streams is at, and the table that
;; WITH-STANDARD-IO-SYNTAX binds *PRINT-PPRINT-DISPATCH* to. %PRETTY is the
;; pretty printer's streams that are open, the innermost first, each with
;; what it keeps: the file binds it around the outermost
;; PPRINT-LOGICAL-BLOCK, and FORMAT asks it whether it writes to one.
(defvar %pretty-printer nil)
(defvar %pretty-column nil)
(defvar %standard-dispatch nil)
(defvar %pretty nil)

;; The column that a stream which is written to is at: how many characters
;; its line has so far. A string stream knows, and so does a stream of the
;; pretty printer's. A stream that stands in front of others asks the one
;; behind it: a broadcast stream its streams in their order, until one
;; knows, a synonym stream the stream of its variable, a two-way and an
;; echo stream the one that they write to (issue #561). The pretty printer
;; comes here with the stream that %OUTPUT gave, so a synonym stream and a
;; two-way stream are asked only when they are behind a broadcast stream
;; or an echo stream. Any other stream counts the characters that
;; WRITE-STRING gives it after the last new line, and that count is its
;; column (issue #682, 0.0.337): the console, a window, a file and a stream
;; of CLARA:MAKE-STREAM. A string stream that keeps its parts answers with
;; the same count, which costs one read. The pretty printer begins its
;; first line by this, and ~T of FORMAT counts from it.
(defun %stream-column (stream)
  (let ((pretty (assoc stream %pretty)) (kind (%stream-kind stream)))
    (cond (pretty (funcall %pretty-column (cdr pretty)))
          ((and (eq kind 'broadcast-stream) (consp (%stream-of stream)))
           (dolist (behind (%stream-of stream))
             (let ((column (and (%stream-p behind) (%stream-column behind))))
               (when column
                 (return column)))))
          ((and (eq kind 'synonym-stream) (symbolp (%stream-of stream)) (boundp (%stream-of stream))
                (%stream-p (symbol-value (%stream-of stream))))
           (%stream-column (symbol-value (%stream-of stream))))
          ((and (or (eq kind 'two-way-stream) (eq kind 'echo-stream)) (consp (%stream-of stream))
                (%stream-p (cdr (%stream-of stream))))
           (%stream-column (cdr (%stream-of stream))))
          ((eq (%stream-kind stream) 'string-stream)
           (let ((string (%stream-of stream)))
             (cond ((stringp string)
                    (let ((newline (position #\Newline string :from-end t)))
                      (if newline (- (length string) newline 1) (length string))))
                   ;; A stream that a move collapsed keeps (string . place):
                   ;; its column is the characters of that string after the
                   ;; last new line before the place (issue #546).
                   ((consp string)
                    (let ((newline (position #\Newline (car string) :from-end t :end (cdr string))))
                      (if newline (- (cdr string) newline 1) (cdr string))))
                   (t (%stream-written stream)))))
          (t (%stream-written stream)))))

;; START and END bound what is written of the string. (A string that is
;; written whole, which most are, is told from one that is not without a
;; call.)
(defun write-string (string &optional stream &key start end)
  (let* ((stream (%output stream))
         (text (if start (subseq string start end) (if end (subseq string 0 end) string)))
         (length (length text)))
    (when (plusp length)
      (funcall (%stream-write stream) text)
      ;; The stream's column (%STREAM-COLUMN). One character is the common
      ;; text, and a text that ends a line: they look for no new line.
      (cond ((char= (char text (1- length)) #\Newline)
             (setf (%stream-fresh stream) t)
             (setf (%stream-written stream) 0))
            (t
             (setf (%stream-fresh stream) nil)
             (setf (%stream-written stream)
                   (if (= length 1)
                       (1+ (%stream-written stream))
                       (let ((newline (position #\Newline text :from-end t)))
                         (if newline (- length newline 1) (+ (%stream-written stream) length))))))))
    string))

(defun write-char (character &optional stream)
  (write-string (string character) stream)
  character)

(defun terpri (&optional stream)
  (write-string (string #\Newline) stream)
  nil)

(defun fresh-line (&optional stream)
  (let ((stream (%output stream)))
    (unless (%stream-fresh stream)
      (write-string (string #\Newline) stream)
      t)))

(defun write-line (string &optional stream &key start end)
  (write-string string stream :start start :end end)
  (write-string (string #\Newline) stream)
  string)

;; What PRIN1-TO-STRING and PRINC-TO-STRING answer while *PRINT-PRETTY* is
;; true, which they ask here (kernel/lisp/builtin.c): the text that the
;; pretty printer writes, with ESCAPE for the first of the two. Without a
;; pretty printer it is the printer's text.
(defun %pretty-text (object escape)
  (if %pretty-printer
      (let ((stream (make-string-output-stream)))
        (if escape
            (let ((*print-escape* t))
              (funcall %pretty-printer object stream))
            (let ((*print-escape* nil) (*print-readably* nil))
              (funcall %pretty-printer object stream)))
        (get-output-stream-string stream))
      (if escape (%prin1-to-string object) (%princ-to-string object))))

;; The three write to the stream itself while *PRINT-PRETTY* is true: the
;; pretty printer breaks a line by what the stream holds already, and a
;; list inside a PPRINT-LOGICAL-BLOCK becomes a block inside that one.
(defun prin1 (object &optional stream)
  (if (and *print-pretty* %pretty-printer)
      (let ((*print-escape* t))
        (funcall %pretty-printer object (%output stream)))
      (write-string (prin1-to-string object) stream))
  object)

(defun princ (object &optional stream)
  (if (and *print-pretty* %pretty-printer)
      (let ((*print-escape* nil) (*print-readably* nil))
        (funcall %pretty-printer object (%output stream)))
      (write-string (princ-to-string object) stream))
  object)

(defun print (object &optional stream)
  (write-string (string #\Newline) stream)
  (if (and *print-pretty* %pretty-printer)
      (let ((*print-escape* t))
        (funcall %pretty-printer object (%output stream)))
      (write-string (prin1-to-string object) stream))
  (write-string " " stream)
  object)

;; WRITE and WRITE-TO-STRING say how an object is written with keyword
;; arguments, one for each variable of the printer: the variable is bound
;; to its argument while the object is written, and stays as it is
;; without one. PRIN1 and PRINT bind *PRINT-ESCAPE* to T in that way, and
;; PRINC binds it and *PRINT-READABLY* to NIL (in C, since they are in
;; every FORMAT). An argument that is no value of its variable is refused
;; here with a TYPE-ERROR for the four that the printer in C asks, where
;; the variable itself would be taken for the standard's value.
;;
;; :PRETTY, :LINES, :MISER-WIDTH, :RIGHT-MARGIN and :PPRINT-DISPATCH are the
;; pretty printer's (lisp/pprint.lisp), and :CIRCLE is *PRINT-CIRCLE*.
;;
;; %WRITTEN writes to STREAM, or gives the text when there is none.

(defun %written (object stream array base letters circle escape gensym length level lines miser-width
                 pprint-dispatch pretty radix readably right-margin who)
  (or (eql base *print-base*)
      (and (integerp base) (<= 2 base 36))
      (%type-error base '(integer 2 36)
                   "~A writes integers in a base from 2 to 36, and ~S is not one" who base))
  (or (eq letters *print-case*)
      (member letters '(:upcase :downcase :capitalize))
      (%type-error letters '(member :upcase :downcase :capitalize)
                   "~A writes the letters of a name by :UPCASE, :DOWNCASE or :CAPITALIZE, and ~S is none of them"
                   who letters))
  (or (eql length *print-length*)
      (null length)
      (and (integerp length) (>= length 0))
      (%type-error length '(or null (integer 0))
                   "~A writes as many elements as an integer from 0 on says, or all of them for NIL, and ~S is neither"
                   who length))
  (or (eql level *print-level*)
      (null level)
      (and (integerp level) (>= level 0))
      (%type-error level '(or null (integer 0))
                   "~A writes as deep as an integer from 0 on says, or all the way for NIL, and ~S is neither"
                   who level))
  (let ((*print-array* array) (*print-base* base) (*print-case* letters) (*print-circle* circle)
        (*print-escape* escape)
        (*print-gensym* gensym) (*print-length* length) (*print-level* level) (*print-radix* radix)
        (*print-readably* readably) (*print-lines* lines) (*print-miser-width* miser-width)
        (*print-pprint-dispatch* pprint-dispatch) (*print-pretty* pretty) (*print-right-margin* right-margin))
    (cond ((and pretty %pretty-printer)
           (if stream
               (funcall %pretty-printer object stream)
               (let ((text (make-string-output-stream)))
                 (funcall %pretty-printer object text)
                 (get-output-stream-string text))))
          ;; *PRINT-READABLY* counts as *PRINT-ESCAPE*, and PRINC-TO-STRING would bind it to NIL.
          (stream (write-string (if (or escape readably) (prin1-to-string object) (princ-to-string object)) stream))
          ((or escape readably) (prin1-to-string object))
          (t (princ-to-string object)))))

(defun write-to-string (object &key (array *print-array*) (base *print-base*) (case *print-case*) (circle *print-circle*)
                                    (escape *print-escape*) (gensym *print-gensym*) (length *print-length*)
                                    (level *print-level*) (lines *print-lines*) (miser-width *print-miser-width*)
                                    (pprint-dispatch *print-pprint-dispatch*) (pretty *print-pretty*)
                                    (radix *print-radix*) (readably *print-readably*)
                                    (right-margin *print-right-margin*))
  (%written object nil array base case circle escape gensym length level lines miser-width pprint-dispatch pretty
            radix readably right-margin 'write-to-string))

(defun write (object &key stream (array *print-array*) (base *print-base*) (case *print-case*) (circle *print-circle*)
                          (escape *print-escape*) (gensym *print-gensym*) (length *print-length*)
                          (level *print-level*) (lines *print-lines*) (miser-width *print-miser-width*)
                          (pprint-dispatch *print-pprint-dispatch*) (pretty *print-pretty*)
                          (radix *print-radix*) (readably *print-readably*)
                          (right-margin *print-right-margin*))
  (%written object (%output stream) array base case circle escape gensym length level lines miser-width
            pprint-dispatch pretty radix readably right-margin 'write)
  object)

(defvar %formatter nil) ; the function that lisp/format.lisp handed over, once it is loaded
(defvar %format-parser nil) ; the function of lisp/format.lisp that takes a control string apart for FORMATTER (issue #467)
(defvar %format-runner nil) ; the function of lisp/format.lisp that runs the pieces FORMATTER keeps (issue #467)
(defvar %bell nil)      ; the function that lisp/sound.lisp handed over, to call for attention before YES-OR-NO-P (issue #392)
(defvar %before-save nil) ; thunks a later file handed over, run before the heap is imaged (issue #767): the fonts let their glyphs go

;; T is *STANDARD-OUTPUT* here, which it is nowhere else, and NIL is no
;; stream at all: the string itself.
;; The substrate makes the text of a control string that has no more in it
;; than its five directives, ~A ~S ~D ~% and ~~, and for any other it gives
;; the character that it stopped at. Such a control string is
;; lisp/format.lisp's to do, which is also told whether the text begins a
;; line, for a ~& at its beginning. A function in the control string's
;; place is called with the stream and the arguments, and writes there
;; what it has to write. (Nothing is called to tell NIL from T: a FORMAT
;; that makes a string is the most common one, and a call is a collection
;; in the boot that collects at every safe point.)
;; While *PRINT-PRETTY* is true every control string is lisp/format.lisp's,
;; since an ~A may have a list to break into lines. So is every control
;; string while *PRINT-CIRCLE* is true and no piece of writing is under
;; way: that file writes each argument as a piece of its own, with labels
;; of its own (kernel/lisp/print.c, "A piece of writing"). And when the
;; destination is a stream of the pretty printer's, that file writes to
;; the stream itself, where a ~_ says that a line may end: the text that
;; it gives back is empty then.
(defun format (destination control &rest arguments)
  (if destination
      (if (eq destination t)
          (setq destination *standard-output*)))
  (if (functionp control)
      (if destination
          (progn (apply control (%output destination) arguments) nil)
          (let ((stream (make-string-output-stream)))
            (apply control stream arguments)
            (get-output-stream-string stream)))
      (let ((text (if (and (or *print-pretty* (and *print-circle* (null %circle))) %formatter)
                      #\W
                      (apply #'%format control arguments))))
        (unless (stringp text)
          (unless %formatter
            (error "FORMAT does not know the directive ~S in ~S" text control))
          (setq text (funcall %formatter control arguments
                              (if destination (%stream-fresh (%output destination)) t)
                              (if (and %pretty destination) (car (assoc (%output destination) %pretty)))
                              (if destination
                                  (let ((to (%output destination)))
                                    (lambda () (%stream-column to)))))))
        (if destination
            (progn (write-string text destination) nil)
            text))))

;; FORMATTER makes such a function of a control string: one that writes to
;; its stream what FORMAT would write, and gives back the arguments that
;; the control string did not come to, which is what a ~@? and a ~{~} go
;; on from when they are handed a function (lisp/format.lisp). The control
;; string is taken apart once, here, as the macro is expanded, by that file
;; whatever it has in it, since only there is it known how far it came
;; (issue #467): the pieces are kept in the function, which runs them and
;; takes nothing apart at a call, and a mistake in the string is an error
;; now, as SBCL has it. Until the file is loaded there is nothing to take
;; the string apart with, so the function reads it at each call, as before.
(defmacro formatter (control)
  (unless (stringp control)
    (error "FORMATTER wants a control string, and ~S is not one" control))
  (if %format-parser
      (let ((pieces (funcall %format-parser control)))
        `(lambda (stream &rest rest)
           (%format-pieces-left stream ',pieces ,control rest)))
      `(lambda (stream &rest rest)
         (%format-left stream ,control rest))))

;; The function FORMATTER makes while lisp/format.lisp can take a control
;; string apart: it runs the PIECES it was given, and writes the text to
;; the stream, as %FORMAT-LEFT does with a string it reads at the call.
(defun %format-pieces-left (stream pieces control arguments)
  (unless %format-runner
    (error "FORMATTER has nothing to run ~S with until lisp/format.lisp is loaded" control))
  (let ((stream (%output stream)))
    (multiple-value-bind (text left)
        (funcall %format-runner pieces control arguments (%stream-fresh stream) (if %pretty (car (assoc stream %pretty)))
                 (lambda () (%stream-column stream)))
      (write-string text stream)
      left)))

;; The function FORMATTER makes before lisp/format.lisp is loaded: it reads
;; the control string at each call, as FORMAT's own function does.
(defun %format-left (stream control arguments)
  (unless %formatter
    (error "FORMATTER has nothing to take ~S apart with until lisp/format.lisp is loaded" control))
  (let ((stream (%output stream)))
    (multiple-value-bind (text left)
        (funcall %formatter control arguments (%stream-fresh stream) (if %pretty (car (assoc stream %pretty)))
                 (lambda () (%stream-column stream)))
      (write-string text stream)
      left)))

;; What is written reaches its stream at once, so there is nothing to
;; finish, and nothing that could still be taken back. A file is the one
;; exception: its stream keeps what is written until CLOSE, so FINISH-OUTPUT
;; and FORCE-OUTPUT put on the disk what the stream holds, and the stream
;; stays open (%WRITE-NOW, below).
(defun finish-output (&optional stream)
  (or (%bytes-p stream t) (%output stream))
  (%write-now stream)
  nil)

(defun force-output (&optional stream)
  (or (%bytes-p stream t) (%output stream))
  (%write-now stream)
  nil)

(defun clear-output (&optional stream)
  (or (%bytes-p stream t) (%output stream))
  nil)

;; What WRITE-STRING gives a stream of MAKE-STRING-OUTPUT-STREAM. Before
;; FILE-POSITION moves it, the stream keeps the strings in its PARTS, the
;; last first, and GET-OUTPUT-STREAM-STRING joins them. Once a move has
;; collapsed those into one string behind a place (issue #546), its OF is
;; the cons (string . place): the new characters go over that string from
;; the place on, and past its end they lengthen it, as a file's stream
;; writes over and then grows.
(defun %string-stream-write (stream string)
  (let ((moved (%stream-of stream)))
    (if (consp moved)
        (let ((flat (car moved)) (place (cdr moved)))
          (dotimes (i (length string))
            (if (< place (fill-pointer flat))
                (setf (char flat place) (char string i))
                (vector-push-extend (char string i) flat))
            (setq place (1+ place)))
          (rplacd moved place))
        (setf (%stream-parts stream) (cons string (%stream-parts stream))))))

;; A stream that keeps what is written to it, for GET-OUTPUT-STREAM-STRING.
;; There is one kind of character, so :ELEMENT-TYPE changes nothing when
;; it names a type of characters. The element type NIL makes a stream for
;; a string that holds nothing (issues #613 and #665): the stream keeps
;; such a string as the one that it writes to, GET-OUTPUT-STREAM-STRING
;; gives one, and a character that is written to the stream is a
;; TYPE-ERROR.
(defun make-string-output-stream (&key (element-type 'character))
  (let ((stream (make-%stream :kind 'string-stream)))
    (if (null (upgraded-array-element-type element-type))
        (setf (%stream-of stream) (make-string 0 :element-type nil)
              (%stream-write stream)
              (lambda (string)
                (when (> (length string) 0)
                  (%type-error (char string 0) nil
                               "a string stream of the element type NIL takes no character, and ~S was written to it"
                               (char string 0)))))
        (setf (%stream-write stream)
              (lambda (string)
                (%string-stream-write stream string))))
    stream))

;; Whether a string stream writes to a string that holds nothing.
(defun %holds-nothing-p (stream)
  (let ((string (%stream-of stream)))
    (and (eq (%stream-kind stream) 'string-stream) (stringp string) (null (array-element-type string)))))

(defun get-output-stream-string (stream)
  (let ((moved (%stream-of stream)))
    (if (consp moved)
        ;; A stream that a move collapsed keeps its one string behind a
        ;; place: give that string and begin the stream empty again.
        (prog1 (subseq (car moved) 0 (fill-pointer (car moved)))
          (setf (%stream-of stream) nil (%stream-parts stream) nil (%stream-written stream) 0))
        (let ((parts (reverse (%stream-parts stream))))
          (setf (%stream-parts stream) nil)
          (setf (%stream-written stream) 0)
          (if (%holds-nothing-p stream)
              (make-string 0 :element-type nil)
              (%join parts))))))

;; A stream whose characters go to the end of STRING, which has a fill
;; pointer. The stream keeps the string, for FILE-POSITION.
(defun %string-output-to (string)
  (unless (and (stringp string) (array-has-fill-pointer-p string))
    (%type-error string '(and string (satisfies array-has-fill-pointer-p))
                 "WITH-OUTPUT-TO-STRING writes to a string that has a fill pointer, and ~S is not one" string))
  (make-%stream :kind 'string-stream :of string
                :write (lambda (text)
                         (dotimes (i (length text))
                           (vector-push-extend (char text i) string)))))

;; What the forms write to the stream, as a string. With a string behind
;; the variable, one that has a fill pointer, what is written goes to the
;; end of that string instead, and the values are those of the forms.
(defmacro with-output-to-string ((variable &optional string &key (element-type nil typed)) &body body)
  (multiple-value-bind (declarations forms) (%split-body body)
    (let ((stream (gensym)))
      (if string
          `(let ((,stream (%string-output-to ,string)))
             ,@(if typed (list element-type))
             (let ((,variable ,stream))
               ,@declarations
               (unwind-protect (progn ,@forms)
                 (close ,stream))))
          `(let ((,stream (make-string-output-stream ,@(if typed `(:element-type ,element-type)))))
             (let ((,variable ,stream))
               ,@declarations
               ,@forms)
             (get-output-stream-string ,stream))))))

;; A blank to the reader: what it passes over between two forms
;; (kernel/lisp/read.c).
(defun %blank-p (character)
  (let ((code (char-code character)))
    (or (= code 32) (= code 10) (= code 9) (= code 13) (= code 12))))

;; A stream that reads the characters of STRING from START to END. The
;; string is not copied when it is a simple one: the stream reads what the
;; string holds when it is read. The stream keeps START, where
;; FILE-POSITION counts from.
(defun make-string-input-stream (string &optional (start 0) end)
  (unless (stringp string)
    (%type-error string 'string "a string stream reads from a string, and ~S is not one" string))
  (let ((end (or end (length string))))
    (unless (and (integerp start) (integerp end) (<= 0 start end (length string)))
      (let ((wrong (%wrong-bound start end (length string))))
        (%type-error (car wrong) (cadr wrong) "the characters from ~S to ~S are no part of ~S" start end string)))
    (make-%stream :text (if (simple-string-p string) string (subseq string 0))
                  :at start :end end :kind 'string-stream :of start)))

;; The next line that came in on STREAM is its text from here on, behind
;; what was not read yet, and with the new line that ended it. NIL when no
;; more will come.
(defun %more (stream)
  (let ((kind (%stream-kind stream)))
    (cond ((eq kind 'concatenated-stream) (%pull stream nil))
          ((eq kind 'echo-stream) (%echo stream))
          (t
           (let* ((read (%stream-read stream))
                  (line (and read (funcall read))))
             (when line
               (let ((text (%stream-text stream)) (at (%stream-at stream)) (end (%stream-end stream)))
                 (setq text (if (and text (< at end))
                                (%string-append (subseq text at end) line (string #\Newline))
                                (%string-append line (string #\Newline))))
                 (setf (%stream-text stream) text
                       (%stream-at stream) 0
                       (%stream-end stream) (length text)))
               t))))))

;; A concatenated stream reads its streams one after the other, and an echo
;; stream reads one stream and writes what it read to another. Each has a
;; text of its own like any stream that is read from, and takes a character
;; from its streams when somebody asks for one that the text has not got:
;; so a character stays with the stream it came from until it is read.
;; Whoever reads by the line, as READ-LINE and READ do, has the line
;; fetched first, up to its new line or to where the streams end.
;;
;; A stream that a concatenated stream has read to its end leaves the list
;; of its streams, which then begins with the one that is being read.
;;
;; An echo stream writes a character when it is read, and not when it is
;; fetched: PEEK-CHAR looks at one without reading it, and READ has a line
;; fetched and may take the beginning of it. So its text goes on behind its
;; end. What is before the end is written, and is there because UNREAD-CHAR
;; put it back; what is behind the end waits to be read, and is written
;; then.
(defun %pulls (stream)
  (let ((kind (%stream-kind stream)))
    (and (or (eq kind 'concatenated-stream) (eq kind 'echo-stream))
         (%stream-open stream))))

;; One more character of the streams of STREAM is in its text, or with LINE
;; all that are left of a line. NIL when the streams have no more to give.
(defun %pull (stream line)
  (when (%pulls stream)
    (let ((echo (eq (%stream-kind stream) 'echo-stream)) (taken nil) (count 0))
      (loop
        (let* ((parts (%stream-of stream))
               (character (cond (echo (read-char (car parts) nil))
                                (parts (or (read-char (car parts) nil)
                                           (progn (setf (%stream-of stream) (cdr parts)) :next))))))
          (cond ((null character) (return))
                ((eq character :next))
                (t (setq taken (cons character taken) count (1+ count))
                   (when (or (not line) (char= character #\Newline))
                     (return))))))
      (when taken
        (let ((at (%stream-at stream)) (added (%make-string count (code-char 0))))
          (dolist (character taken)
            (setq count (1- count))
            (%set-aref added count character))
          (let ((text (%string-append (subseq (%stream-text stream) at) added)))
            (setf (%stream-text stream) text
                  (%stream-end stream) (if echo (- (%stream-end stream) at) (length text))
                  (%stream-at stream) 0)))
        t))))

;; The next character of an echo stream is read, and so it is written.
(defun %echo (stream)
  (when (or (< (%stream-end stream) (length (%stream-text stream))) (%pull stream nil))
    (let ((end (%stream-end stream)))
      (setf (%stream-end stream) (1+ end))
      (write-char (char (%stream-text stream) end) stream)
      t)))

;; An echo stream has a character that waits to be read.
(defun %waits (stream)
  (and (eq (%stream-kind stream) 'echo-stream)
       (or (< (%stream-end stream) (length (%stream-text stream))) (%pull stream nil))))

;; The line that STREAM is in is all in its text, as far as a stream goes
;; that fetches its characters one at a time.
(defun %whole-line (stream)
  (when (%pulls stream)
    (let* ((text (%stream-text stream)) (length (length text)))
      (unless (and (< (%stream-at stream) length) (char= (char text (1- length)) #\Newline))
        (%pull stream t)))))

;; Where the text ends that READ-LINE and READ take from.
(defun %text-end (stream)
  (if (eq (%stream-kind stream) 'echo-stream)
      (length (%stream-text stream))
      (%stream-end stream)))

;; More of the text for a reader that takes it by the line.
(defun %more-lines (stream)
  (if (%pulls stream)
      (%pull stream t)
      (%more stream)))

;; The text of STREAM is read up to AT. Only an echo stream has text behind
;; its end: what was read of that is written now.
(defun %read-to (stream at)
  (setf (%stream-at stream) at)
  (let ((end (%stream-end stream)))
    (when (> at end)
      (setf (%stream-end stream) at)
      (write-string (%stream-text stream) stream :start end :end at))))

;; What a concatenated stream or an echo stream can give without waiting:
;; T when a character is there, :LATER when somebody has yet to type one,
;; and NIL when its streams are at their end.
(defun %in-reach (stream)
  (cond ((< (%stream-at stream) (length (%stream-text stream))) t)
        ((eq (%stream-kind stream) 'echo-stream) (%in-reach-of (car (%stream-of stream))))
        (t (dolist (part (%stream-of stream))
             (let ((there (%in-reach-of part)))
               (if there (return there)))))))

(defun %in-reach-of (stream)
  (cond ((listen stream) t)
        ((interactive-stream-p stream) :later)))

;; Nothing is left to read: the condition END-OF-FILE, which keeps the
;; stream, or the value that was asked for in its place.
(defun %at-end (stream eof-error-p eof-value)
  (if eof-error-p
      ;; It says nothing of its own: its report names the stream when it is
      ;; written (issues #302 and #393).
      (error (%make-condition 'end-of-file nil (list 'stream stream)))
      eof-value))

(defun read-char (&optional stream (eof-error-p t) eof-value recursive-p)
  (declare (ignore recursive-p))
  (let ((stream (%input stream)))
    (loop
      (let ((at (%stream-at stream)))
        (when (< at (%stream-end stream))
          (setf (%stream-at stream) (1+ at))
          (return (char (%stream-text stream) at))))
      (unless (%more stream)
        (return (%at-end stream eof-error-p eof-value))))))

;; The character that READ-CHAR gave last is the next one again.
(defun unread-char (character &optional stream)
  (let* ((stream (%input stream)) (at (%stream-at stream)))
    (unless (and (plusp at) (eql (char (%stream-text stream) (1- at)) character))
      (error "UNREAD-CHAR puts back the character that was read last, and ~S is not that" character))
    (setf (%stream-at stream) (1- at))
    nil))

;; The next character, which stays the next one. With T the blanks before
;; it are read first, and with a character everything before the next one
;; like it.
(defun peek-char (&optional peek-type stream (eof-error-p t) eof-value recursive-p)
  (declare (ignore recursive-p))
  (let ((stream (%input stream)))
    (loop
      (if (or (< (%stream-at stream) (%stream-end stream)) (%waits stream))
          (let* ((at (%stream-at stream)) (character (char (%stream-text stream) at)))
            (when (cond ((null peek-type) t)
                        ((eq peek-type t) (not (%whitespace-p character)))
                        (t (char= character peek-type)))
              (return character))
            (%read-to stream (1+ at)))
          (unless (%more stream)
            (return (%at-end stream eof-error-p eof-value)))))))

;; A character that is there to be read without waiting for one. A line
;; that is typed is waited for, so NIL where the next character would be
;; the first of one.
(defun read-char-no-hang (&optional stream (eof-error-p t) eof-value recursive-p)
  (declare (ignore recursive-p))
  (let ((stream (%input stream)))
    (cond ((< (%stream-at stream) (%stream-end stream)) (read-char stream))
          ((%stream-read stream) nil)
          ((%pulls stream)
           (if (eq (%in-reach stream) :later)
               nil
               (read-char stream eof-error-p eof-value)))
          (t (%at-end stream eof-error-p eof-value)))))

(defun listen (&optional stream)
  (let ((stream (%input stream)))
    (or (< (%stream-at stream) (%stream-end stream))
        (and (%pulls stream) (eq (%in-reach stream) t)))))

;; What was typed and is not read yet is forgotten. The characters of a
;; string stay.
(defun clear-input (&optional stream)
  (let ((stream (%input stream)))
    (when (%stream-read stream)
      (setf (%stream-at stream) (%stream-end stream)))
    nil))

;; A line, without the new line that ends it, and whether it ended without
;; one because the stream did. With nothing of a line read yet, a stream
;; that gives lines is asked for the next one as it stands.
(defun read-line (&optional stream (eof-error-p t) eof-value recursive-p)
  (declare (ignore recursive-p))
  (let ((stream (%input stream)))
    (%whole-line stream)
    (let ((at (%stream-at stream)) (end (%text-end stream)))
      (if (< at end)
          (let ((text (%stream-text stream)) (stop at))
            (loop
              (when (or (= stop end) (char= (char text stop) #\Newline))
                (return))
              (setq stop (1+ stop)))
            (%read-to stream (min (1+ stop) end))
            (values (subseq text at stop) (= stop end)))
          (let* ((read (%stream-read stream)) (line (if read (funcall read))))
            (if line
                (values line nil)
                (values (%at-end stream eof-error-p eof-value) t)))))))

;; The elements of SEQUENCE from START to END are the next characters of
;; the stream, as far as it has any: the place behind the last one that was
;; put there. The stream is waited for until the part is full or the stream
;; is at its end. A stream of bytes gives its integers (%READ-BYTES), and
;; so does a stream that reads from one.
(defun read-sequence (sequence stream &key (start 0) end)
  (let ((end (%part-end (%sequence 'read-sequence sequence) start end)))
    (if (%bytes-p stream nil)
        (%read-bytes sequence stream start end)
        (let ((stream (%input (%the-stream stream))) (index start))
          (loop
            (when (= index end)
              (return index))
            (let* ((at (%stream-at stream)) (count (min (- end index) (- (%stream-end stream) at))))
              (cond ((plusp count)
                     (replace sequence (%stream-text stream) :start1 index :end1 (+ index count) :start2 at)
                     (setf (%stream-at stream) (+ at count))
                     (setq index (+ index count)))
                    ((not (%more stream))
                     (return index)))))))))

;; The elements of SEQUENCE from START to END, which are characters, are
;; written to the stream. A stream of bytes takes integers
;; (%WRITE-BYTES-OF), and so does a stream that writes to one.
(defun write-sequence (sequence stream &key (start 0) end)
  (let ((end (%part-end (%sequence 'write-sequence sequence) start end)))
    (%the-stream stream)
    (cond ((%bytes-p stream t)
           (%write-bytes-of sequence stream start end))
          ((stringp sequence)
           (if (and (eql start 0) (= end (length sequence)))
               (write-string sequence stream)
               (write-string sequence stream :start start :end end)))
          (t
           (let ((text (%make-string (- end start) (code-char 0))) (index 0))
             (%by-kind write-sequence sequence
               (dolist (element (nthcdr start sequence))
                 (when (= index (- end start))
                   (return))
                 (%set-aref text index (%written-character element sequence))
                 (setq index (1+ index)))
               (dotimes (place (- end start))
                 (%set-aref text place (%written-character (aref sequence (+ start place)) sequence))))
             (write-string text stream))))
    sequence))

(defun %written-character (element sequence)
  (if (characterp element)
      element
      (%type-error element 'character "WRITE-SEQUENCE writes characters, and ~S of ~S is not one" element sequence)))

;; A stream that reads the characters of a string for as long as the forms
;; run, and is closed when they are left. :START and :END bound what it
;; reads, and the place behind :INDEX is told how far the reading came when
;; the forms end by themselves. What stands behind the string is evaluated
;; in the order in which it is written, and none of it where a declaration
;; of the body reaches.
(defmacro with-input-from-string ((variable string &rest options) &body body)
  (let ((stream (gensym)) (text (gensym)) (start nil) (end nil) (index nil) (indexed nil) (bindings nil))
    (do ((rest options (cddr rest)))
        ((null rest))
      (let ((value (gensym)))
        (case (car rest)
          (:start (setq bindings (cons (list value (cadr rest)) bindings))
                  (unless start (setq start value)))
          (:end (setq bindings (cons (list value (cadr rest)) bindings))
                (unless end (setq end value)))
          (:index (unless indexed (setq index (cadr rest) indexed t)))
          (t (error "WITH-INPUT-FROM-STRING takes :START, :END and :INDEX, and not ~S" (car rest))))))
    (multiple-value-bind (declarations forms) (%split-body body)
      `(let* ((,text ,string)
              ,@(reverse bindings)
              (,stream (make-string-input-stream ,text ,(or start 0) ,end)))
         (let ((,variable ,stream))
           ,@declarations
           (unwind-protect
                ,(if indexed
                     `(multiple-value-prog1 (progn ,@forms)
                        (setf ,index (%stream-at ,stream)))
                     `(progn ,@forms))
             (close ,stream)))))))

;; The stream is closed whichever way control leaves the forms.
(defmacro with-open-stream ((variable stream) &body body)
  (let ((opened (gensym)) (whole (gensym)))
    (multiple-value-bind (declarations forms) (%split-body body)
      `(let ((,opened ,stream) (,whole nil))
         (let ((,variable ,opened))
           ,@declarations
           (unwind-protect (multiple-value-prog1 (progn ,@forms) (setq ,whole t))
             (close ,opened :abort (not ,whole))))))))

;;; Streams that stand for others

(defun %the-stream (object)
  (unless (%stream-p object)
    (%type-error object 'stream "~S is not a stream" object))
  object)

;; What a stream of a KIND is made of.
(defun %made-of (stream kind)
  (unless (and (%stream-p stream) (eq (%stream-kind stream) kind))
    (%type-error stream kind "~S is not a stream of the type ~S" stream kind))
  (%stream-of stream))

(defun make-synonym-stream (symbol)
  (unless (symbolp symbol)
    (%type-error symbol 'symbol "a synonym stream is the stream of a variable, and ~S is not the name of one" symbol))
  (make-%stream :kind 'synonym-stream :of symbol))

(defun synonym-stream-symbol (stream)
  (%made-of stream 'synonym-stream))

(defun make-two-way-stream (input output)
  (unless (and (%stream-p input) (input-stream-p input))
    (%type-error input '(and stream (satisfies input-stream-p)) "~S is not a stream that can be read from" input))
  (unless (and (%stream-p output) (output-stream-p output))
    (%type-error output '(and stream (satisfies output-stream-p)) "~S is not a stream that can be written to" output))
  (make-%stream :kind 'two-way-stream :of (cons input output)))

(defun two-way-stream-input-stream (stream)
  (car (%made-of stream 'two-way-stream)))

(defun two-way-stream-output-stream (stream)
  (cdr (%made-of stream 'two-way-stream)))

;; What is written to a broadcast stream is written to each of its streams,
;; and to nobody when it has none.
(defun make-broadcast-stream (&rest streams)
  (dolist (stream streams)
    (unless (and (%stream-p stream) (output-stream-p stream))
      (%type-error stream '(and stream (satisfies output-stream-p)) "~S is not a stream that can be written to" stream)))
  (make-%stream :kind 'broadcast-stream :of streams
                :write (lambda (string)
                         (dolist (stream streams)
                           (write-string string stream)))))

(defun broadcast-stream-streams (stream)
  (%made-of stream 'broadcast-stream))

;; What is read from a concatenated stream is what its streams have to
;; give, the first to its end and then the next (%PULL above).
(defun make-concatenated-stream (&rest streams)
  (dolist (stream streams)
    (unless (and (%stream-p stream) (input-stream-p stream))
      (%type-error stream '(and stream (satisfies input-stream-p)) "~S is not a stream that can be read from" stream)))
  (make-%stream :kind 'concatenated-stream :of (copy-list streams) :text ""))

;; The streams that are not read to their end yet, the one that is being
;; read first.
(defun concatenated-stream-streams (stream)
  (copy-list (%made-of stream 'concatenated-stream)))

;; What is read from an echo stream comes from INPUT and is written to
;; OUTPUT as it is read, and what is written to it goes to OUTPUT.
(defun make-echo-stream (input output)
  (unless (and (%stream-p input) (input-stream-p input))
    (%type-error input '(and stream (satisfies input-stream-p)) "~S is not a stream that can be read from" input))
  (unless (and (%stream-p output) (output-stream-p output))
    (%type-error output '(and stream (satisfies output-stream-p)) "~S is not a stream that can be written to" output))
  (make-%stream :kind 'echo-stream :of (cons input output) :text ""
                :write (lambda (string)
                         (write-string string output))))

(defun echo-stream-input-stream (stream)
  (car (%made-of stream 'echo-stream)))

(defun echo-stream-output-stream (stream)
  (cdr (%made-of stream 'echo-stream)))

;;; DRIBBLE: the record of a prompt
;;;
;;; (dribble "file") begins a record: what the prompt reads and what is
;;; written there go into the file as well, behind what the file has.
;;; (dribble) ends the record. A prompt reads lines from *STANDARD-INPUT*
;;; and writes to *STANDARD-OUTPUT* (lisp/repl.lisp), so the record is
;;; two streams in the place of those two. One writes what it is given to
;;; the stream that was there and to the file. The other reads a line from
;;; the stream that was there and writes it to the file. A line that was
;;; typed ended with a new line, so the first stream begins a line after
;;; it, as the terminal does, and FRESH-LINE adds none.
;;;
;;; The two take the place of the others where the caller has them: for
;;; the prompt of a window, which binds both, in that window alone. A third
;;; stream takes the place of *DEBUG-IO*, which the debugger reads and
;;; writes, so the debugger's prompt and its lines go into the record too
;;; (issue #758). What reaches the terminal another way is not in the
;;; record.
;;;
;;; %DRIBBLES has, for every record that is open, the stream that stands in
;;; for *STANDARD-OUTPUT*, the one that stands in for *STANDARD-INPUT*, the
;;; file, the three streams that were there before (*STANDARD-OUTPUT*,
;;; *STANDARD-INPUT* and *ERROR-OUTPUT*), the stream that stands in for
;;; *ERROR-OUTPUT* (issue #619), so a warning goes into the file, the
;;; stream that was there before for *DEBUG-IO*, and the one that stands in
;;; for it (issue #758), so the debugger's lines go into the file as well.
(defvar %dribbles nil)

(defun dribble (&optional pathname &key (if-exists :append))
  (let ((record (assoc *standard-output* %dribbles)))
    (when record
      (setq *standard-output* (nth 3 record)
            *standard-input* (nth 4 record)
            *error-output* (nth 5 record)
            *debug-io* (nth 7 record)
            %dribbles (remove record %dribbles))
      (close (nth 2 record)))
    (when pathname
      (let* ((file (open pathname :direction :output :if-exists if-exists :if-does-not-exist :create))
             (output *standard-output*)
             (input *standard-input*)
             (errors *error-output*)
             (debug *debug-io*)
             (both (make-%stream :write (lambda (string)
                                          (write-string string output)
                                          (write-string string file))))
             (warnings (make-%stream :write (lambda (string)
                                              (write-string string errors)
                                              (write-string string file))))
             (typed (make-%stream :text ""
                                  :read (lambda ()
                                          (let ((line (read-line input nil)))
                                            (when line
                                              (write-line line file)
                                              (setf (%stream-fresh both) t)
                                              (setf (%stream-written both) 0))
                                            line))))
             ;; *DEBUG-IO* is read from and written to in one stream, so TALK
             ;; both writes what it is given, to the stream that was there
             ;; and to the file, and reads a line from that stream and writes
             ;; it to the file. Its line after a read is fresh, as TYPED
             ;; makes BOTH's, since the read line ended with a new line.
             (talk (make-%stream :text ""
                                 :write (lambda (string)
                                          (write-string string debug)
                                          (write-string string file)))))
        (setf (%stream-read talk)
              (lambda ()
                (let ((line (read-line debug nil)))
                  (when line
                    (write-line line file)
                    (setf (%stream-fresh talk) t)
                    (setf (%stream-written talk) 0))
                  line)))
        (setq %dribbles (cons (list both typed file output input errors warnings debug talk) %dribbles)
              *standard-output* both
              *standard-input* typed
              *error-output* warnings
              *debug-io* talk)))
    (values)))

;;; What a stream says of itself

(defun open-stream-p (stream)
  (%stream-open (%the-stream stream)))

(defun input-stream-p (stream)
  (let ((kind (%stream-kind (%the-stream stream))))
    (cond ((eq kind 'synonym-stream) (input-stream-p (symbol-value (%stream-of stream))))
          ((eq kind 'two-way-stream) t)
          ((eq kind 'file-stream) (not (eq (aref (%stream-of stream) 3) t)))
          ((or (%stream-read stream) (%stream-text stream)) t))))

(defun output-stream-p (stream)
  (let ((kind (%stream-kind (%the-stream stream))))
    (cond ((eq kind 'synonym-stream) (output-stream-p (symbol-value (%stream-of stream))))
          ((eq kind 'two-way-stream) t)
          ((eq kind 'file-stream) (if (aref (%stream-of stream) 3) t))
          ((%stream-write stream) t))))

;; Is somebody typing at the other end? A stream that gives the lines that
;; are typed is taken for one that somebody is at.
(defun interactive-stream-p (stream)
  (when (input-stream-p stream)
    (let* ((end (%leads-to stream nil)) (kind (%stream-kind end)) (of (%stream-of end)))
      (cond ((eq kind 'echo-stream) (interactive-stream-p (car of)))
            ((eq kind 'concatenated-stream) (and of (interactive-stream-p (car of))))
            ((%stream-read end) t)))))

;; A stream gives and takes characters, and a stream of bytes the integers
;; that OPEN was asked for, in the size that a file keeps them in. A stream
;; that stands for others says what the one that it reads from now gives,
;; or the one that it writes to takes (%BYTE-END).
;; A broadcast stream with no streams takes every object and writes it
;; nowhere: the standard gives it the element type T. It can be behind
;; synonym streams.
(defun %takes-all-p (stream)
  (do ((steps 0 (1+ steps)))
      ((not (and (%stream-p stream) (eq (%stream-kind stream) 'synonym-stream) (< steps 64)))
       (and (%stream-p stream) (eq (%stream-kind stream) 'broadcast-stream) (null (%stream-of stream))))
    (setq stream (symbol-value (%stream-of stream)))))

(defun stream-element-type (stream)
  (%the-stream stream)
  (let ((file (or (%byte-end stream nil) (%byte-end stream t))))
    (cond (file (%element-type (%stream-of file)))
          ((%takes-all-p stream) t)
          ((%holds-nothing-p stream) nil)
          (t 'character))))

;;; Readtables
;;;
;;; A readtable says how the reader takes the characters of a text. It
;;; says two things. One is what becomes of the letters of a name that
;;; nothing escaped (READTABLE-CASE): the reader asks as it makes a symbol
;;; of a token, and the printer as it writes one (lisp_letters in
;;; kernel/lisp/read.c, print_name in kernel/lisp/print.c). The other is
;;; what single characters mean, where that is not what the standard says
;;; (SET-MACRO-CHARACTER, SET-SYNTAX-FROM-CHAR and the functions of a
;;; dispatching macro character). SYNTAX is NIL in a readtable that says
;;; nothing of the kind. Otherwise it is a vector of 129: an entry for
;;; each character of ASCII, and then a list of (character . entry) for
;;; the others. An entry is
;;;
;;;   NIL                    the character means what the standard says
;;;   a character            it means what that character means in the standard
;;;   (x . non-terminating)  a macro character: x is one of ( ) ' " ; ` , #, whose work the reader does
;;;                          itself, or the function that does it
;;;   a vector of four       a dispatching macro character: whether it is non-terminating, a list of
;;;                          (sub-character . function), whether the other sub-characters mean what they
;;;                          mean after a #, and the function that GET-MACRO-CHARACTER gives for it, once
;;;                          it was asked for
;;;
;;; The reader is the one in C, and asks the table at every character
;;; (meaning_under in read.c). It reads a text and not a stream, so for a
;;; function of Lisp's it calls %READER-MACRO below, which makes the stream
;;; that the function reads on from. The structure has two slots. read.c
;;; and print.c know it by its name and those slots, so the three change
;;; together.
;;;
;;; *READTABLE* begins with a readtable that a program may change. The
;;; standard readtable is another: WITH-STANDARD-IO-SYNTAX binds it,
;;; (COPY-READTABLE NIL) copies it, and nothing changes it.

(defstruct (readtable (:conc-name %readtable-) (:constructor %make-readtable (letters syntax)) (:copier nil)
                      (:predicate readtablep))
  letters syntax)

(defvar %standard-readtable (%make-readtable :upcase nil))
(defvar *readtable* (%make-readtable :upcase nil))

(defun %the-readtable (object)
  (unless (readtablep object)
    (%type-error object 'readtable "~S is not a readtable" object))
  object)

(defun readtable-case (readtable)
  (%readtable-letters (%the-readtable readtable)))

(defun %set-readtable-case (readtable how)
  (%the-readtable readtable)
  (unless (member how '(:upcase :downcase :preserve :invert))
    (%type-error how '(member :upcase :downcase :preserve :invert)
                 "a readtable takes the letters of a name as :UPCASE, :DOWNCASE, :PRESERVE or :INVERT says, and not as ~S"
                 how))
  (if (eq readtable %standard-readtable)
      (error "the standard readtable is not to be changed: COPY-READTABLE makes one that can be"))
  (setf (%readtable-letters readtable) how)
  how)

(defsetf readtable-case %set-readtable-case)

;; A readtable like FROM, which is the one in *READTABLE* unless another is
;; given, and the standard one for NIL: a new one, or TO made like FROM.
(defun copy-readtable (&optional (from *readtable*) to)
  (let* ((from (if from (%the-readtable from) %standard-readtable))
         (how (%readtable-letters from))
         (syntax (%copy-syntax (%readtable-syntax from))))
    (cond (to (setf (readtable-case to) how)
              (setf (%readtable-syntax to) syntax)
              to)
          (t (%make-readtable how syntax)))))

;; An entry of a readtable's table, and the table, made again: what one
;; readtable is told later, the other is not.
(defun %copy-entry (entry)
  (cond ((consp entry) (cons (car entry) (cdr entry)))
        ((vectorp entry) (vector (svref entry 0) (copy-alist (svref entry 1)) (svref entry 2) nil))
        (t entry)))

(defun %copy-syntax (syntax)
  (when syntax
    (let ((copy (make-array 129 :initial-element nil)))
      (dotimes (code 128)
        (setf (svref copy code) (%copy-entry (svref syntax code))))
      (setf (svref copy 128)
            (mapcar (lambda (pair) (cons (car pair) (%copy-entry (cdr pair)))) (svref syntax 128)))
      copy)))

;; A readtable designator: NIL is the standard readtable.
(defun %readtable-of (readtable)
  (if readtable (%the-readtable readtable) %standard-readtable))

(defun %the-syntax-character (object)
  (unless (characterp object)
    (%type-error object 'character "a readtable says what a character means, and ~S is not one" object))
  object)

;; What READTABLE says of CHARACTER: an entry, as above.
(defun %syntax-entry (readtable character)
  (let ((syntax (%readtable-syntax readtable)) (code (char-code character)))
    (cond ((null syntax) nil)
          ((< code 128) (svref syntax code))
          (t (cdr (assoc character (svref syntax 128)))))))

(defun %set-syntax-entry (readtable character entry)
  (if (eq readtable %standard-readtable)
      (error "the standard readtable is not to be changed: COPY-READTABLE makes one that can be"))
  (let ((syntax (or (%readtable-syntax readtable)
                    (setf (%readtable-syntax readtable) (make-array 129 :initial-element nil))))
        (code (char-code character)))
    (if (< code 128)
        (setf (svref syntax code) entry)
        (let ((pair (assoc character (svref syntax 128))))
          (if pair
              (setf (cdr pair) entry)
              (setf (svref syntax 128) (cons (cons character entry) (svref syntax 128))))))
    entry))

;; A blank under the readtable in *READTABLE*: what PEEK-CHAR passes over
;; when it is asked to, and what READ takes along behind a form.
(defun %whitespace-p (character)
  (let ((entry (and (readtablep *readtable*) (%syntax-entry *readtable* character))))
    (cond ((null entry) (%blank-p character))
          ((characterp entry) (%blank-p entry))
          (t nil))))

;; The macro characters of the standard readtable, each with the name of
;; the function that GET-MACRO-CHARACTER gives for it. The reader does the
;; work of the eight itself and calls none of these. They are for a
;; program that hands the work to another character, as in
;; (SET-MACRO-CHARACTER #\! (GET-MACRO-CHARACTER #\')), which the table
;; then says as (#\' . NIL); and for one that calls such a function from a
;; function of its own, which then reads on from the stream as if the
;; character had just been read (%READ-AS). They are functions with names,
;; and the list has the names: lisp/boot.lisp is loaded twice when a
;; machine starts from its files, and a function that the first load made
;; and a list kept would be one that the evaluator still walks.
(defvar %standard-macros
  '((#\( . %read-as-open) (#\) . %read-as-close) (#\' . %read-as-quote) (#\" . %read-as-double-quote)
    (#\; . %read-as-semicolon) (#\` . %read-as-backquote) (#\, . %read-as-comma) (#\# . %read-as-sharp)))

(defun %read-as-open (stream char) (declare (ignore char)) (%read-as stream #\())
(defun %read-as-close (stream char) (declare (ignore char)) (%read-as stream #\)))
(defun %read-as-quote (stream char) (declare (ignore char)) (%read-as stream #\'))
(defun %read-as-double-quote (stream char) (declare (ignore char)) (%read-as stream #\"))
(defun %read-as-semicolon (stream char) (declare (ignore char)) (%read-as stream #\;))
(defun %read-as-backquote (stream char) (declare (ignore char)) (%read-as stream #\`))
(defun %read-as-comma (stream char) (declare (ignore char)) (%read-as stream #\,))
(defun %read-as-sharp (stream char) (declare (ignore char)) (%read-as stream #\#))

;; The standard macro character whose function FUNCTION is, by its name or
;; as the function itself, or NIL.
(defun %standard-macro-of (function)
  (dolist (pair %standard-macros)
    (if (or (eq function (cdr pair)) (eq function (symbol-function (cdr pair))))
        (return (car pair)))))

;; What the standard macro character STANDARD begins, read from STREAM,
;; which stands behind the character. A comment gives no value.
(defun %read-as (stream standard)
  (cond ((char= standard #\;)
         (read-line stream nil)
         (values))
        ((and (char= standard #\#) (eql (peek-char nil stream nil) #\|))
         (read-char stream)
         (%pass-comment stream)
         (values))
        (t (%read stream t nil t (string standard)))))

;; The function that GET-DISPATCH-MACRO-CHARACTER gives for a sub-character
;; that means something after a # in the standard, or NIL. It reads on
;; from the stream as if the #, the number and the sub-character had just
;; been read. It is made at every call: nothing keeps it, for the reason
;; above.
(defun %standard-dispatch (sub)
  (when (find sub "\\'(*:.BOXRCASP=#+-|")
    (lambda (stream char number)
      (declare (ignore char))
      (%read-sharp stream sub number))))

(defun %read-sharp (stream sub number)
  (cond ((char= sub #\|)
         (%pass-comment stream)
         (values))
        (t (%read stream t nil t (if number
                                     (%string-append "#" (princ-to-string number) (string sub))
                                     (%string-append "#" (string sub)))))))

;; The function of a macro character and whether the character is
;; non-terminating, which is to say that it may stand inside a name: NIL
;; and NIL for a character that is none.
(defun get-macro-character (char &optional (readtable *readtable*))
  (let ((entry (%syntax-entry (%readtable-of readtable) (%the-syntax-character char))))
    (cond ((consp entry)
           (values (if (characterp (car entry)) (cdr (assoc (car entry) %standard-macros)) (car entry))
                   (cdr entry)))
          ((vectorp entry)
           (values (or (svref entry 3)
                       (setf (svref entry 3)
                             (lambda (stream char) (declare (ignore char)) (%read-dispatch stream entry))))
                   (svref entry 0)))
          (t (let ((pair (assoc (or entry char) %standard-macros)))
               (if pair
                   (values (cdr pair) (char= (car pair) #\#))
                   (values nil nil)))))))

;; CHAR is a macro character from here on: the reader calls NEW-FUNCTION
;; with the stream and the character when it comes to one, and what the
;; function gives is what was read; no value, and the reader goes on as
;; after a comment. With NON-TERMINATING-P the character may stand inside
;; a name, as # does.
(defun set-macro-character (char new-function &optional non-terminating-p (readtable *readtable*))
  (%the-syntax-character char)
  (unless (or (functionp new-function) (and new-function (symbolp new-function)))
    (%type-error new-function '(or function symbol)
                 "the reader calls a function for a macro character, and ~S is not one" new-function))
  (%set-syntax-entry (%readtable-of readtable) char
                     (cons (or (%standard-macro-of new-function) new-function) (and non-terminating-p t)))
  t)

;; CHAR is a dispatching macro character from here on, with no function
;; for any sub-character yet.
(defun make-dispatch-macro-character (char &optional non-terminating-p (readtable *readtable*))
  (%set-syntax-entry (%readtable-of readtable) (%the-syntax-character char)
                     (vector (and non-terminating-p t) nil nil nil))
  t)

;; What READTABLE has for the dispatching macro character DISP-CHAR: a
;; vector of four, which is made here for a character that means what #
;; means in the standard and has been told nothing more.
(defun %dispatch-entry (readtable disp-char)
  (let ((entry (%syntax-entry readtable (%the-syntax-character disp-char))))
    (cond ((vectorp entry) entry)
          ((eql (cond ((null entry) disp-char) ((characterp entry) entry) (t (car entry))) #\#)
           (vector (if (consp entry) (cdr entry) t) nil t nil))
          (t (error "~S is not a dispatching macro character" disp-char)))))

;; A sub-character as the reader looks for it: a small letter of ASCII
;; counts as its capital (kernel/lisp/read.c).
(defun %sub-character (sub-char)
  (%the-syntax-character sub-char)
  (if (char<= #\a sub-char #\z) (char-upcase sub-char) sub-char))

;; The function that the reader calls for SUB-CHAR after DISP-CHAR, with
;; the stream, the sub-character and the number that stood between the
;; two, or NIL. NIL for NEW-FUNCTION takes the function away again.
(defun set-dispatch-macro-character (disp-char sub-char new-function &optional (readtable *readtable*))
  (let* ((readtable (%readtable-of readtable))
         (entry (%dispatch-entry readtable disp-char))
         (sub (%sub-character sub-char)))
    (if (digit-char-p sub)
        (error "~S is a digit, which is part of the number after ~S and no sub-character" sub-char disp-char))
    (unless (or (null new-function) (functionp new-function) (symbolp new-function))
      (%type-error new-function '(or function symbol)
                   "the reader calls a function for a sub-character, and ~S is not one" new-function))
    (%set-syntax-entry readtable disp-char entry)
    (let ((pair (assoc sub (svref entry 1))))
      (if pair
          (setf (cdr pair) new-function)
          (setf (svref entry 1) (cons (cons sub new-function) (svref entry 1)))))
    t))

(defun get-dispatch-macro-character (disp-char sub-char &optional (readtable *readtable*))
  (let* ((entry (%dispatch-entry (%readtable-of readtable) disp-char))
         (sub (%sub-character sub-char))
         (pair (assoc sub (svref entry 1))))
    (cond ((and pair (cdr pair)))
          ((svref entry 2) (%standard-dispatch sub)))))

;; What a dispatching macro character does, as a function: GET-MACRO-CHARACTER
;; gives one for it that calls this with the character's entry, so the
;; function goes on knowing the sub-characters when a program gives it to
;; another character. The number and the sub-character are read from the
;; stream. A sub-character that has no function of its own means what it
;; means after a #, where the entry says so.
(defun %read-dispatch (stream entry)
  (let ((number nil) (sub (read-char stream t nil t)))
    (loop
      (let ((digit (digit-char-p sub)))
        (unless digit
          (return))
        (setq number (+ (* 10 (or number 0)) digit)
              sub (read-char stream t nil t))))
    (let ((function (cdr (assoc (%sub-character sub) (svref entry 1)))))
      (cond (function (funcall function stream sub number))
            ((svref entry 2) (%read-sharp stream sub number))
            (t (error (%make-condition 'reader-error
                                       (format nil "a dispatching macro character has no function for ~S" sub)
                                       (list 'stream stream))))))))

;; TO-CHAR means in TO-READTABLE what FROM-CHAR means in FROM-READTABLE,
;; the standard one unless another is given: a blank, an escape, a
;; character of a name, or a macro character with its function, and with
;; all the functions of its sub-characters when it is a dispatching one.
;; What a character is inside a name stays with it: a colon still parts a
;; package from a name, and a blank that is made a character of a name is
;; one that no name can have (CLHS 2.1.4.2).
(defun set-syntax-from-char (to-char from-char &optional (to-readtable *readtable*) from-readtable)
  (%the-syntax-character to-char)
  (let ((entry (%syntax-entry (%readtable-of from-readtable) (%the-syntax-character from-char))))
    (%set-syntax-entry (%the-readtable to-readtable) to-char
                       (cond (entry (%copy-entry entry))
                             ((char= to-char from-char) nil)
                             (t from-char))))
  t)

;; What the reader makes of `#3(a ,b), a vector with a number before it
;; inside a backquote (backquoted_vector,
;; kernel/lisp/read.c): the vector of that length that begins with the
;; items of the list and has the last of them in the places that are left,
;; as #3(a b) is read.
(defun %vector-of-length (length list)
  (let ((given (length list)))
    (cond ((> given length)
           (error "a vector of ~S items was written with ~S in it" length given))
          ((and (= given 0) (> length 0))
           (error "a vector that is to have ~S items, and nothing to fill it with" length))
          (t (let ((vector (make-array length :initial-element (car (last list)))))
               (replace vector list)
               vector)))))

;; Whether the reader evaluates the form after a #. (kernel/lisp/read.c).
;; Whoever reads a text that is nobody's program, what came over a network
;; or out of a file of somebody else's, binds it to NIL: the reader then
;; refuses such a form, with a READER-ERROR.
(defvar *read-eval* t)

;; Whether the reader only passes over what it reads. While this is true,
;; READ-FROM-STRING goes through a form without making anything of it: it
;; gives NIL and where the form ends. Nothing in the form is looked up or
;; evaluated, so a name in a package that is not there, or a number that
;; cannot be one, stops nobody. That is how the end of a form is found
;; that cannot be read (lisp/system.lisp, what is kept as text). The other
;; readers do not ask: a text that is being typed is read as ever
;; (CLARA:READ-TYPED), so whoever sets the variable at a prompt can still
;; type the form that sets it back, and so are a text that somebody wants
;; the forms of (CLARA:READ-AS-WRITTEN) and a file that LOAD reads.
(defvar *read-suppress* nil)

;; The variables that say how the reader reads and the printer writes, as
;; the standard has them when a Lisp starts, all twenty-one of them.
;; *PACKAGE* is COMMON-LISP-USER while the forms of the body run,
;; *READTABLE* is the standard readtable, *READ-EVAL* is T,
;; *READ-SUPPRESS* is NIL, *READ-BASE* and *PRINT-BASE* are 10, and
;; *READ-DEFAULT-FLOAT-FORMAT* is SINGLE-FLOAT (issue #408). The
;; printer's other nine are as they are when the system starts, but for
;; one: *PRINT-READABLY* is T, so the body writes what reads back or fails
;; with PRINT-NOT-READABLE. That is what the macro is for: a text that is
;; written inside it is read back the same inside it, whatever the program
;; around it has bound.
;; Nothing is written prettily: *PRINT-PRETTY*, *PRINT-LINES*,
;; *PRINT-MISER-WIDTH* and *PRINT-RIGHT-MARGIN* are NIL, and
;; *PRINT-PPRINT-DISPATCH* is the table that the pretty printer begins
;; with, which SET-PPRINT-DISPATCH refuses to change.
(defmacro with-standard-io-syntax (&body body)
  `(let ((*package* (find-package "COMMON-LISP-USER"))
         (*print-array* t)
         (*print-base* 10)
         (*print-case* :upcase)
         (*print-circle* nil)
         (*print-escape* t)
         (*print-gensym* t)
         (*print-length* nil)
         (*print-level* nil)
         (*print-lines* nil)
         (*print-miser-width* nil)
         (*print-pprint-dispatch* %standard-dispatch)
         (*print-pretty* nil)
         (*print-radix* nil)
         (*print-readably* t)
         (*print-right-margin* nil)
         (*read-base* 10)
         (*read-default-float-format* 'single-float)
         (*read-eval* t)
         (*read-suppress* nil)
         (*readtable* %standard-readtable))
     ,@body))

;; The first form of a string, and where in the string the reading of it
;; ends: behind the form, and behind the blank after the form when there
;; is one, which READ takes along unless PRESERVE-WHITESPACE says to
;; leave it. START and END bound what is read of the string. When nothing
;; is left to read: EOF-VALUE, or the condition END-OF-FILE. A string that
;; stops in the middle of a form is END-OF-FILE whatever EOF-ERROR-P says,
;; as under any Common Lisp. HOW is for the two in CLARA that read a text
;; otherwise, and the third value for the first of them.
(defun %read-string (string eof-error-p eof-value start end preserve how)
  (multiple-value-bind (form position passed) (%read-from-string string start end (not preserve) how)
    (cond (position (values form position passed))
          ;; The stream that ended is one that reads the string from START:
          ;; STREAM-ERROR-STREAM makes it when it is asked (issue #393).
          (eof-error-p (error (%make-condition 'end-of-file nil (list 'stream (cons string (or start 0))))))
          (t (values eof-value (or end (length string)) nil)))))

(defun read-from-string (string &optional (eof-error-p t) eof-value &key (start 0) end preserve-whitespace)
  (multiple-value-bind (form position) (%read-string string eof-error-p eof-value start end preserve-whitespace nil)
    (values form position)))

;; A question, asked on *QUERY-IO* until it is answered: T for YES and NIL
;; for NO, in either case. It is asked at the start of a line: what FORMAT
;; makes of CONTROL and ARGUMENTS, when there is a CONTROL, then a space,
;; and then what an answer looks like. The answer is the line that is typed:
;; all of it, with spaces around it or without, when the WHOLE word is
;; wanted, and otherwise its first character. Any other line is told what
;; to type, and the question is asked again. What was typed before the
;; question and not read is no answer to it, and is forgotten.
(defun %ask (yes no whole control arguments)
  (let ((question (if control (apply #'format nil control arguments))))
    (loop
      (fresh-line *query-io*)
      (when question
        (write-string question *query-io*)
        (write-string " " *query-io*))
      (format *query-io* "(~A or ~A) " yes no)
      (clear-input *query-io*)
      (let* ((line (read-line *query-io*))
             (answer (if whole (string-trim " " line) (subseq line 0 (min 1 (length line))))))
        (cond ((string-equal answer yes) (return t))
              ((string-equal answer no) (return nil))))
      (fresh-line *query-io*)
      (format *query-io* "Please type \"~A\" for yes or \"~A\" for no.~%" yes no))))

;; (y-or-n-p "Save ~A?" name) asks, and a line that begins with a y or with
;; an n answers. YES-OR-NO-P is for a question that one key should not
;; answer, and wants the word. It asks for attention first: a machine with
;; a sound card beeps one time (%BELL, which lisp/sound.lisp hands over
;; with CLARA:PROVIDE-BELL, and a machine without a card does not), where
;; another system rings the terminal's bell (issue #392).
(defun y-or-n-p (&optional control &rest arguments)
  (%ask "y" "n" nil control arguments))

(defun yes-or-no-p (&optional control &rest arguments)
  (when %bell (funcall %bell))
  (%ask "yes" "no" t control arguments))

;;; Pathnames
;;;
;;; A pathname is the name of a file as an object: the volume, the
;;; directories that lead to the file, the file's own name and its type.
;;; You write one as a string, and PATHNAME or #P takes the string apart:
;;;
;;;   "2:/home/notes.txt"    device "2", directory (:ABSOLUTE "home"),
;;;                          name "notes", type "txt"
;;;
;;; The volume stands before a colon and is the pathname's device. The
;;; directory is a list that begins with :ABSOLUTE when the name begins
;;; with a slash and with :RELATIVE when it does not. The type follows the
;;; last dot of the file's name, and a name that begins with its only dot
;;; has no type. A * is :WILD, a directory ** is :WILD-INFERIORS and a
;;; directory .. is :UP. The host is NIL. A name with a type has the
;;; version :NEWEST, as SBCL has it, and no file system here keeps versions.
;;;
;;; A logical pathname names a file by a host that a program made up, and
;;; not by where the file is: "SYS:SITE;NOTES.TXT" is the file NOTES.TXT in
;;; the directory SITE of the host SYS. Its host is the name of the host, a
;;; string, its device is :UNSPECIFIC, and its words are in capitals. A
;;; host has translations, which say where its files are, and every
;;; function that takes the name of a file translates a logical pathname
;;; before it asks the file system (Logical pathnames, below). A name is
;;; taken for a logical one when what stands before its colon is the name
;;; of a host that is defined: a volume is a number, which no host is.
;;;
;;; Every function that takes the name of a file takes a string, a pathname
;;; or a stream that OPEN made (%FILE-NAME). Every function that answers
;;; with the name of a file answers with a pathname.
;;;
;;; The seventh slot keeps the namestring. The printer writes it after #P,
;;; and EQUAL compares the five slots before the version, which SXHASH
;;; hashes, and the version too when the two are logical pathnames
;;; (kernel/lisp/print.c, builtin.c). The eighth slot says
;;; whether the namestring reads back as this pathname. It does for every
;;; pathname that was read from a string. A pathname that a program put
;;; together can have a type and no name, or a name with a dot in it, and
;;; its namestring then spells another pathname: *PRINT-READABLY* refuses
;;; to write that one. The structure and those two files change together.

(defstruct (pathname (:conc-name %pathname-)
                     (:constructor %new-pathname (host device directory name type version text plain))
                     (:copier nil) (:predicate pathnamep))
  host device directory name type version text plain)

;; A file function could not do what you asked of it. The condition keeps
;; the pathname of the file.
(define-condition file-error (error)
  ((pathname :initarg :pathname :reader file-error-pathname)))

(defun %file-error (name control &rest arguments)
  (error (%make-condition 'file-error (%plainly (apply #'format nil control arguments))
                          (list 'pathname (pathname name)))))

;; What the file system refuses while the forms run is a FILE-ERROR for the
;; file of a name, in the file system's own words: a volume that is not
;; there, a directory where a file is wanted, a name that is taken.
(defmacro %as-file-error (name &body body)
  `(handler-case (progn ,@body)
     (error (condition) (%file-error ,name "~A" condition))))

;; How a name or a type is written: a string as it is, :WILD as a star, and
;; nothing for NIL and :UNSPECIFIC.
(defun %part-text (part)
  (cond ((stringp part) part)
        ((eq part :wild) "*")
        (t "")))

;; How a directory list is written: a slash after every directory, and one
;; before the first when the list is :ABSOLUTE.
(defun %directory-text (directory)
  (let ((parts nil))
    (dolist (part (cdr directory))
      (setq parts (cons "/" (cons (cond ((stringp part) part)
                                        ((eq part :wild) "*")
                                        ((eq part :wild-inferiors) "**")
                                        (t ".."))
                                  parts))))
    (%join (cons (if (eq (car directory) :absolute) "/" "") (reverse parts)))))

(defun %pathname-string (device directory name type)
  (%string-append (if (stringp device) device "")
                  (if (stringp device) ":" "")
                  (if directory (%directory-text directory) "")
                  (%part-text name)
                  (if (or (stringp type) (eq type :wild)) "." "")
                  (%part-text type)))

;; The logical hosts: for each a list of its name, a string in capitals,
;; and then its translations, each a list of two pathnames: a logical one
;; with stars, and the pathname that a logical pathname which fits it is
;; translated to.
(defvar %logical-hosts nil)

(defun %logical-host (name)
  (assoc name %logical-hosts :test #'string-equal))

;; How a logical pathname is written: the host and a colon, a semicolon
;; first for a directory that is :RELATIVE, a semicolon after every
;; directory, the name, the type after a dot, and after another dot the
;; version when there is a type and a version to say.
(defun %logical-string (host directory name type version)
  (let ((parts nil) (typed (or (stringp type) (eq type :wild))))
    (dolist (part (cdr directory))
      (setq parts (cons ";" (cons (cond ((stringp part) part)
                                        ((eq part :wild) "*")
                                        ((eq part :wild-inferiors) "**")
                                        (t ""))
                                  parts))))
    (%string-append host ":"
                    (if (eq (car directory) :relative) ";" "")
                    (%join (reverse parts))
                    (%part-text name)
                    (if typed "." "")
                    (%part-text type)
                    (cond ((not typed) "")
                          ((eq version :newest) ".NEWEST")
                          ((eq version :wild) ".*")
                          ((integerp version) (%string-append "." (princ-to-string version)))
                          (t "")))))

;; A pathname of the six parts that a name was taken apart into: its
;; namestring reads back as the same pathname. One with a host is a
;; logical pathname.
(defun %pathname-of (host device directory name type version)
  (%new-pathname host device directory name type version
                 (if (stringp host)
                     (%logical-string host directory name type version)
                     (%pathname-string device directory name type))
                 t))

;; A name that a logical pathname cannot have is a PARSE-ERROR.
(defun %logical-refused (text control &rest arguments)
  (error (%make-condition 'parse-error
                          (%plainly (%string-append (apply #'format nil control arguments)
                                                    (format nil ", in the logical pathname ~S" text)))
                          nil)))

;; A word of a logical pathname, the characters of TEXT from START to END,
;; in capitals: letters, digits and hyphens, and stars for a word that
;; stands for more than one. A star alone is :WILD.
(defun %logical-word (text start end)
  (let ((word (string-upcase (subseq text start end))))
    (dotimes (i (length word))
      (let ((c (char word i)))
        (unless (or (alphanumericp c) (char= c #\-) (char= c #\*))
          (%logical-refused text "a word of a logical pathname is letters, digits and hyphens, and ~S is none of them" c))))
    (if (string= word "*") :wild word)))

;; The logical pathname that the characters of TEXT from START to END
;; spell, behind the colon of the host HOST: directories with a semicolon
;; after each, and a semicolon before the first of a :RELATIVE directory;
;; then a name, a type and a version with a dot before each. The version
;; is a number, NEWEST or a star.
(defun %parse-logical (text start end host)
  (let* ((relative (and (< start end) (char= (char text start) #\;)))
         (at (if relative (1+ start) start))
         (parts nil))
    (loop
      (let ((semicolon (position #\; text :start at :end end)))
        (unless semicolon
          (return))
        (let ((word (%logical-word text at semicolon)))
          (setq parts (cons (if (equal word "**") :wild-inferiors word) parts)))
        (setq at (1+ semicolon))))
    (let* ((dot (position #\. text :start at :end end))
           (second (if dot (position #\. text :start (1+ dot) :end end)))
           (name (if (< at (or dot end)) (%logical-word text at (or dot end))))
           (type (if (and dot (< (1+ dot) (or second end))) (%logical-word text (1+ dot) (or second end))))
           (version (if second
                        (let ((word (string-upcase (subseq text (1+ second) end))))
                          (cond ((string= word "NEWEST") :newest)
                                ((string= word "*") :wild)
                                ((and (> (length word) 0) (every #'digit-char-p word)) (parse-integer word))
                                (t (%logical-refused text "the version of a logical pathname is a number, NEWEST or *, and not ~S"
                                                     word)))))))
      (%pathname-of host :unspecific (cons (if relative :relative :absolute) (reverse parts)) name type version))))

;; Where the host of a logical pathname ends in the characters of TEXT
;; from START to END: the place of the colon, when what stands before it
;; is the name of a logical host. NIL for any other name.
(defun %logical-prefix (text start end)
  (if %logical-hosts
      (let ((colon (position #\: text :start start :end end)))
        (if (and colon (> colon start) (not (position #\/ text :start start :end colon))
                 (%logical-host (subseq text start colon)))
            colon))))

;; The directory list of the characters of TEXT from FROM to SLASH, the
;; last slash of the name. Two slashes in a row count as one.
(defun %parse-directory (text from slash)
  (let ((parts nil) (begin from))
    (do ((i from (1+ i)))
        ((> i slash))
      (when (char= (char text i) #\/)
        (when (> i begin)
          (let ((part (subseq text begin i)))
            (setq parts (cons (cond ((string= part "*") :wild)
                                    ((string= part "**") :wild-inferiors)
                                    ((string= part "..") :up)
                                    (t part))
                              parts))))
        (setq begin (1+ i))))
    (cons (if (char= (char text from) #\/) :absolute :relative) (reverse parts))))

;; The pathname that the characters of TEXT from START to END spell. A
;; name that begins with a logical host is a logical pathname.
(defun %parse-pathname (text start end)
  (let ((logical (%logical-prefix text start end)))
    (if logical
        (%parse-logical text (1+ logical) end (car (%logical-host (subseq text start logical))))
        (%parse-physical text start end))))

(defun %parse-physical (text start end)
  (let ((colon nil) (slash nil) (dot nil))
    (do ((i start (1+ i)))
        ((>= i end))
      (let ((c (char text i)))
        (cond ((char= c #\/) (setq slash i dot nil))
              ((and (char= c #\:) (null colon) (null slash)) (setq colon i))
              ((char= c #\.) (setq dot i)))))
    (let* ((from (if colon (1+ colon) start))
           (file (if slash (1+ slash) from))
           (dot (if (and dot (> dot file)) dot))
           (name (if (< file (or dot end)) (subseq text file (or dot end))))
           (type (if dot (subseq text (1+ dot) end))))
      (%pathname-of nil
                    (if colon (subseq text start colon))
                    (if slash (%parse-directory text from slash))
                    (if (and name (string= name "*")) :wild name)
                    (if (and type (string= type "*")) :wild type)
                    (if (or name type) :newest)))))

;; The stream that OPEN made which STREAM is, or leads to through synonym
;; streams. NIL when it is or leads to anything else.
(defun %file-stream (stream)
  (let ((steps 0))
    (loop
      (cond ((not (%stream-p stream)) (return nil))
            ((eq (%stream-kind stream) 'file-stream) (return stream))
            ((and (eq (%stream-kind stream) 'synonym-stream) (< steps 64))
             (setq stream (symbol-value (%stream-of stream)) steps (1+ steps)))
            (t (return nil))))))

;; A pathname of six parts that a program put together. It says whether
;; its namestring reads back as the same pathname.
(defun %made-pathname (host device directory name type version)
  (let* ((pathname (%pathname-of host device directory name type version))
         (text (%pathname-text pathname)))
    (unless (ignore-errors (equal pathname (%parse-pathname text 0 (length text))))
      (setf (%pathname-plain pathname) nil))
    pathname))

;; PATHNAME makes a pathname of what names a file: a pathname is itself, a
;; string is taken apart, and a stream that OPEN made has the pathname it
;; was opened with, also after it is closed.
(defun pathname (name)
  (cond ((pathnamep name) name)
        ((stringp name) (%parse-pathname name 0 (length name)))
        (t (let ((stream (%file-stream name)))
             (if stream
                 (aref (%stream-of stream) 0)
                 (%type-error name '(or string pathname file-stream)
                              "~S names no file: a string, a pathname or a stream that OPEN made names one" name))))))

;; *DEFAULT-PATHNAME-DEFAULTS* fills in what a name leaves out, for
;; MERGE-PATHNAMES and for every function that takes the name of a file. It
;; begins as a pathname with nothing in it, and then a name goes to the
;; file system as you wrote it.
(defvar %no-defaults (%pathname-of nil nil nil nil nil nil))
(defvar *default-pathname-defaults* %no-defaults)

;; A part as :CASE :COMMON has it: all capitals become small letters, all
;; small letters become capitals, and a part with both stays as it is.
(defun %common (part)
  (cond ((stringp part)
         (let ((upper nil) (lower nil))
           (dotimes (i (length part))
             (let ((c (char part i)))
               (cond ((upper-case-p c) (setq upper t))
                     ((lower-case-p c) (setq lower t)))))
           (cond ((and upper (not lower)) (string-downcase part))
                 ((and lower (not upper)) (string-upcase part))
                 (t part))))
        ((consp part) (mapcar #'%common part))
        (t part)))

(defun %cased (part case who)
  (cond ((eq case :local) part)
        ((eq case :common) (%common part))
        (t (%type-error case '(member :local :common) "~A takes :CASE :LOCAL or :COMMON, and not ~S" who case))))

;; A part of a pathname in the case that was asked for. The words of a
;; logical pathname are in capitals, which is the common case already.
(defun %part-cased (pathname part case who)
  (let ((cased (%cased part case who)))
    (if (stringp (%pathname-host pathname)) part cased)))

(defun pathname-host (pathname &key (case :local))
  (let ((pathname (pathname pathname)))
    (%part-cased pathname (%pathname-host pathname) case 'pathname-host)))

(defun pathname-device (pathname &key (case :local))
  (let ((pathname (pathname pathname)))
    (%part-cased pathname (%pathname-device pathname) case 'pathname-device)))

(defun pathname-directory (pathname &key (case :local))
  (let ((pathname (pathname pathname)))
    (%part-cased pathname (%pathname-directory pathname) case 'pathname-directory)))

(defun pathname-name (pathname &key (case :local))
  (let ((pathname (pathname pathname)))
    (%part-cased pathname (%pathname-name pathname) case 'pathname-name)))

(defun pathname-type (pathname &key (case :local))
  (let ((pathname (pathname pathname)))
    (%part-cased pathname (%pathname-type pathname) case 'pathname-type)))

(defun pathname-version (pathname)
  (%pathname-version (pathname pathname)))

;; What MAKE-PATHNAME takes for a device, a name or a type.
(defun %the-part (part what)
  (if (or (null part) (stringp part) (eq part :wild) (eq part :unspecific))
      part
      (%type-error part '(or string (member nil :wild :unspecific))
                   "the ~A of a pathname is a string, :WILD, :UNSPECIFIC or NIL, and not ~S" what part)))

;; What MAKE-PATHNAME takes for a directory, as a list of its own: a
;; string is one directory below the first, and :WILD is every directory.
;; The standard refuses :UP and :BACK right after :ABSOLUTE or
;; :WILD-INFERIORS with a FILE-ERROR: nothing lies above the first
;; directory.
(defun %the-directory (directory)
  (cond ((or (null directory) (eq directory :unspecific)) nil)
        ((stringp directory) (list :absolute directory))
        ((eq directory :wild) (list :absolute :wild-inferiors))
        ((and (consp directory) (or (eq (car directory) :absolute) (eq (car directory) :relative)))
         (let ((before (car directory)))
           (dolist (part (cdr directory))
             (cond ((or (stringp part) (eq part :wild) (eq part :wild-inferiors)) nil)
                   ((or (eq part :up) (eq part :back))
                    (if (or (eq before :absolute) (eq before :wild-inferiors))
                        (%file-error (%made-pathname nil nil (copy-list directory) nil nil nil)
                                     "the directory ~S goes up from ~S, and nothing lies above that" directory before)))
                   (t (%type-error part '(or string (member :wild :wild-inferiors :up :back))
                                   "a directory is a string, :WILD, :WILD-INFERIORS, :UP or :BACK, and not ~S" part)))
             (setq before part)))
         (copy-list directory))
        (t (%type-error directory '(or string list (member :wild :unspecific))
                        "the directory of a pathname is a list that begins with :ABSOLUTE or :RELATIVE, a string or :WILD, and not ~S"
                        directory))))

;; MAKE-PATHNAME puts a pathname together from its parts. A part that you
;; leave out comes from :DEFAULTS, and is NIL without them. With :CASE
;; :COMMON the strings are in the standard's common case, where capitals
;; stand for the small letters that ClaraOS writes its names in.
(defun make-pathname (&key (host nil host-p) (device nil device-p) (directory nil directory-p) (name nil name-p)
                           (type nil type-p) (version nil version-p) defaults (case :local))
  (let* ((defaults (if defaults (pathname defaults)))
         (host (cond ((not host-p) (if defaults (%pathname-host defaults)))
                     ((or (null host) (eq host :unspecific)) host)
                     ((and (stringp host) (%logical-host host)) (car (%logical-host host)))
                     (t (%type-error host '(member nil :unspecific)
                                     "the host of a pathname is NIL or the name of a logical host that is defined, and ~S is neither"
                                     host))))
         ;; The words of a logical pathname are in capitals whichever case they were given in.
         (case (if (stringp host) (progn (%cased nil case 'make-pathname) :local) case)))
    (unless (or (null version) (eq version :wild) (eq version :newest) (eq version :unspecific)
                (and (integerp version) (>= version 0)))
      (%type-error version '(or (integer 0) (member nil :wild :newest :unspecific))
                   "the version of a pathname is an integer from 0 on, :WILD, :NEWEST, :UNSPECIFIC or NIL, and not ~S"
                   version))
    (%made-logical host
                   (if device-p
                       (%cased (%the-part device "device") case 'make-pathname)
                       (if defaults (%pathname-device defaults)))
                   (if directory-p
                       (%cased (%the-directory directory) case 'make-pathname)
                       (if defaults (%pathname-directory defaults)))
                   (if name-p
                       (%cased (%the-part name "name") case 'make-pathname)
                       (if defaults (%pathname-name defaults)))
                   (if type-p
                       (%cased (%the-part type "type") case 'make-pathname)
                       (if defaults (%pathname-type defaults)))
                   (if version-p version (if defaults (%pathname-version defaults))))))

;; A part of a logical pathname is in capitals.
(defun %capitals (part)
  (cond ((stringp part) (string-upcase part))
        ((consp part) (mapcar #'%capitals part))
        (t part)))

;; A pathname of six parts that a program put together, which is a logical
;; pathname when it has a host: its device is :UNSPECIFIC then, and its
;; words are in capitals.
(defun %made-logical (host device directory name type version)
  (if (stringp host)
      (%made-pathname host :unspecific (%capitals directory) (%capitals name) (%capitals type) version)
      (%made-pathname host device directory name type version)))

;; The directories of DEFAULTS and then REST, a relative directory's. A
;; :BACK takes the directory before it away.
(defun %merged-directory (defaults rest)
  (let ((parts (reverse (cdr defaults))))
    (dolist (part rest)
      (if (and (eq part :back) parts (not (eq (car parts) :back)) (not (eq (car parts) :up)))
          (setq parts (cdr parts))
          (setq parts (cons part parts))))
    (cons (car defaults) (reverse parts))))

;; The pathname of what names a file, beside the pathname DEFAULTS: a
;; string that says no host is a logical pathname of the host of DEFAULTS
;; when that is a logical pathname, and the string has no slash.
(defun %pathname-beside (name defaults)
  (if (and (stringp name) (stringp (%pathname-host defaults))
           (not (find #\/ name)) (not (find #\: name)))
      (%parse-logical name 0 (length name) (%pathname-host defaults))
      (pathname name)))

;; MERGE-PATHNAMES fills in what a pathname leaves out from another one:
;; the device, the directory, the name and the type. A relative directory
;; goes below the other pathname's directory. A pathname with a name of its
;; own and no version gets DEFAULT-VERSION. The host is the pathname's own:
;; a logical pathname stays one, and a string beside a logical pathname is
;; one of the same host.
(defun merge-pathnames (pathname &optional (defaults *default-pathname-defaults*) (default-version :newest))
  (let* ((defaults (pathname defaults))
         (pathname (%pathname-beside pathname defaults))
         ;; What the name of a file takes from a logical pathname is in small letters there.
         (flip (and (stringp (%pathname-host defaults)) (not (stringp (%pathname-host pathname)))))
         (directory (%pathname-directory pathname))
         (default-directory (%piece (%pathname-directory defaults) flip)))
    (%made-logical (%pathname-host pathname)
                  (or (%pathname-device pathname) (if flip nil (%pathname-device defaults)))
                  (cond ((null directory) default-directory)
                        ((and (eq (car directory) :relative) default-directory)
                         (%merged-directory default-directory (cdr directory)))
                        (t directory))
                  (or (%pathname-name pathname) (%piece (%pathname-name defaults) flip))
                  (or (%pathname-type pathname) (%piece (%pathname-type defaults) flip))
                  (or (%pathname-version pathname)
                      (if (%pathname-name pathname) nil (%pathname-version defaults))
                      default-version))))

;; The name that goes to the file system: a string as you wrote it, the
;; namestring of a pathname, and the name that a stream was opened with.
;; Once *DEFAULT-PATHNAME-DEFAULTS* has something to give, a string and a
;; pathname are merged with it first; a stream was opened with a name that
;; was merged then. A logical pathname is translated.
(defun %file-name (name)
  (%without-up
   (if (and (stringp name) (eq *default-pathname-defaults* %no-defaults)
            (not (%logical-prefix name 0 (length name))))
       name
       (%physical-text (%file-pathname name)))))

;; A name without its ".." and "." parts. A ".." goes together with the
;; directory before it, so "/a/b/../c.txt" is "/a/c.txt". A "." is the
;; directory that it stands in, so "/a/./c.txt" is "/a/c.txt" (issue
;; #680: Quicklisp unpacks its client into "quicklisp/./"). No directory
;; of a disk lists an entry ".." or ".", and a file system is asked for
;; the name that is left. A ".." with no directory before it would lead
;; above the top of its volume, which is a FILE-ERROR. A pathname keeps
;; its :UP and its ".", and so does what MERGE-PATHNAMES makes: only the
;; name that goes to the file system loses them.
(defun %without-up (text)
  (if (not (or (search ".." text) (search "./" text)
               (and (> (length text) 0) (char= (char text (1- (length text))) #\.))))
      text
      (let* ((length (length text))
             (slash (position #\/ text))
             (colon (position #\: text :end (or slash length)))
             (start (if colon (1+ colon) 0))
             (kept nil)
             (up nil))
        (dolist (part (%name-parts text start))
          (cond ((string= part ".") (setq up t))
                ((not (string= part "..")) (setq kept (cons part kept)))
                ((null kept)
                 (%file-error text "~A leads above the top of its volume: it has a .. with no directory before it"
                              text))
                (t (setq kept (cdr kept) up t))))
        (if (not up)
            text
            (let ((name (%string-append (subseq text 0 start)
                                        (if (and (< start length) (char= (char text start) #\/)) "/" ""))))
              (do ((rest (reverse kept) (cdr rest))) ((null rest))
                (setq name (%string-append name (car rest) (if (cdr rest) "/" ""))))
              (if (and kept (char= (char text (1- length)) #\/))
                  (%string-append name "/")
                  name))))))

;; The pathname that a file function was given, with what it leaves out
;; filled in: a logical pathname is still one.
(defun %file-pathname (name)
  (cond ((not (or (stringp name) (pathnamep name))) (pathname name))
        ((eq *default-pathname-defaults* %no-defaults) (pathname name))
        (t (merge-pathnames name))))

;; The name of a pathname's file as the file system takes it: a logical
;; pathname is translated first.
(defun %physical-text (pathname)
  (%pathname-text (if (stringp (%pathname-host pathname)) (translate-logical-pathname pathname) pathname)))

(defun namestring (pathname)
  (%pathname-text (pathname pathname)))

;; The name and the type alone, the directory alone, and the host alone,
;; which has nothing to write here.
(defun file-namestring (pathname)
  (let ((pathname (pathname pathname)))
    (if (stringp (%pathname-host pathname))
        (let ((whole (%logical-string "" nil (%pathname-name pathname) (%pathname-type pathname)
                                      (%pathname-version pathname))))
          (subseq whole 1))
        (%pathname-string nil nil (%pathname-name pathname) (%pathname-type pathname)))))

(defun directory-namestring (pathname)
  (let* ((pathname (pathname pathname)) (directory (%pathname-directory pathname)))
    (cond ((null directory) "")
          ((stringp (%pathname-host pathname)) (subseq (%logical-string "" directory nil nil nil) 1))
          (t (%directory-text directory)))))

(defun host-namestring (pathname)
  (let ((host (%pathname-host (pathname pathname))))
    (if (stringp host) host "")))

;; ENOUGH-NAMESTRING gives the shortest name that MERGE-PATHNAMES makes
;; the whole pathname of again, with DEFAULTS: the directories below those
;; of DEFAULTS when the pathname lies there, and its whole name otherwise.
(defun enough-namestring (pathname &optional (defaults *default-pathname-defaults*))
  (let* ((pathname (pathname pathname))
         (defaults (pathname defaults))
         (directory (%pathname-directory pathname))
         (rest (cdr directory))
         (below t))
    (if (and (equal (%pathname-device pathname) (%pathname-device defaults))
             (eq (car directory) :absolute)
             (eq (car (%pathname-directory defaults)) :absolute))
        (dolist (part (cdr (%pathname-directory defaults)))
          (if (and rest (equal (car rest) part))
              (setq rest (cdr rest))
              (setq below nil)))
        (setq below nil))
    (if (and below (not (stringp (%pathname-host pathname))))
        (%pathname-string nil (if rest (cons :relative rest)) (%pathname-name pathname) (%pathname-type pathname))
        (%pathname-text pathname))))

;; PARSE-NAMESTRING makes a pathname of the characters of a string from
;; :START to :END, and says where it stopped. Every character can stand in
;; a name here, so it stops at the end. A pathname or a stream is its own
;; pathname. The host is NIL, or the name of a logical host: the string is
;; then a logical pathname of that host, and so is a string without a host
;; and without a slash beside defaults that are a logical pathname.
(defun parse-namestring (thing &optional host (defaults *default-pathname-defaults*) &key (start 0) end junk-allowed)
  (declare (ignore junk-allowed))
  (let ((host (cond ((or (null host) (eq host :unspecific)) nil)
                    ((and (stringp host) (%logical-host host)) (car (%logical-host host)))
                    (t (error "PARSE-NAMESTRING knows no host ~S: a host is NIL or the name of a logical host that is defined"
                              host))))
        (defaults (pathname (or defaults *default-pathname-defaults*))))
    (if (stringp thing)
        (let ((end (or end (length thing))))
          (unless (and (integerp start) (integerp end) (<= 0 start end (length thing)))
            (let ((wrong (%wrong-bound start end (length thing))))
              (%type-error (car wrong) (cadr wrong) "the characters from ~S to ~S are no part of ~S" start end thing)))
          (let* ((colon (%logical-prefix thing start end))
                 (beside (or host
                             (and (null colon) (stringp (%pathname-host defaults))
                                  (not (position #\/ thing :start start :end end))
                                  (not (position #\: thing :start start :end end))
                                  (%pathname-host defaults)))))
            (when (and host colon (not (string-equal host (subseq thing start colon))))
              (error "PARSE-NAMESTRING was given the host ~A, and ~S names another" host (subseq thing start end)))
            (values (cond ((and beside colon) (%parse-logical thing (1+ colon) end beside))
                          (beside (%parse-logical thing start end beside))
                          (t (%parse-pathname thing start end)))
                    end)))
        (let ((pathname (pathname thing)))
          (when (and host (not (equal host (%pathname-host pathname))))
            (error "PARSE-NAMESTRING was given the host ~A, and ~S is no pathname of it" host pathname))
          (values pathname start)))))

;; Does a part of a pathname stand for more than one name? :WILD and
;; :WILD-INFERIORS do, and so does a string with a star in it.
(defun %wild-part-p (part)
  (cond ((stringp part) (if (find #\* part) t))
        ((consp part)
         (dolist (each (cdr part))
           (if (%wild-part-p each) (return t))))
        ((or (eq part :wild) (eq part :wild-inferiors)) t)))

(defun wild-pathname-p (pathname &optional field-key)
  (let ((pathname (pathname pathname)))
    (cond ((null field-key)
           (or (%wild-part-p (%pathname-host pathname)) (%wild-part-p (%pathname-device pathname))
               (%wild-part-p (%pathname-directory pathname)) (%wild-part-p (%pathname-name pathname))
               (%wild-part-p (%pathname-type pathname)) (%wild-part-p (%pathname-version pathname))))
          ((eq field-key :host) (%wild-part-p (%pathname-host pathname)))
          ((eq field-key :device) (%wild-part-p (%pathname-device pathname)))
          ((eq field-key :directory) (%wild-part-p (%pathname-directory pathname)))
          ((eq field-key :name) (%wild-part-p (%pathname-name pathname)))
          ((eq field-key :type) (%wild-part-p (%pathname-type pathname)))
          ((eq field-key :version) (%wild-part-p (%pathname-version pathname)))
          (t (%type-error field-key '(member nil :host :device :directory :name :type :version)
                          "WILD-PATHNAME-P asks about :HOST, :DEVICE, :DIRECTORY, :NAME, :TYPE or :VERSION, and not ~S"
                          field-key)))))

;; Does a name fit a pattern, from the places P and N on? A * in a pattern
;; stands for any characters, or for none, and a letter for itself in
;; either case.
(defun %fits (pattern name p n)
  (cond ((= p (length pattern)) (= n (length name)))
        ((char= (char pattern p) #\*)
         (or (%fits pattern name (1+ p) n)
             (and (< n (length name)) (%fits pattern name p (1+ n)))))
        (t (and (< n (length name))
                (string-equal (char pattern p) (char name n))
                (%fits pattern name (1+ p) (1+ n))))))

;; Does a part of a pathname fit the same part of a pattern? A part that
;; the pattern leaves out fits anything.
(defun %part-fits (part pattern)
  (cond ((or (null pattern) (eq pattern :wild) (eq pattern :unspecific)) t)
        ((and (stringp pattern) (stringp part)) (%fits pattern part 0 0))
        (t (eq part pattern))))

(defun %directories-fit (parts patterns)
  (cond ((null patterns) (null parts))
        ((eq (car patterns) :wild-inferiors)
         (or (%directories-fit parts (cdr patterns))
             (and parts (%directories-fit (cdr parts) patterns))))
        (t (and parts
                (%part-fits (car parts) (car patterns))
                (%directories-fit (cdr parts) (cdr patterns))))))

;; PATHNAME-MATCH-P says whether a pathname is one of those that a wild
;; pathname stands for.
(defun pathname-match-p (pathname wildcard)
  (let* ((pathname (pathname pathname))
         (wildcard (pathname wildcard))
         (directory (%pathname-directory pathname))
         (pattern (%pathname-directory wildcard)))
    (and (or (null (%pathname-host wildcard)) (equal (%pathname-host pathname) (%pathname-host wildcard)))
         (%part-fits (%pathname-device pathname) (%pathname-device wildcard))
         (or (null pattern)
             (and (eq (car directory) (car pattern)) (%directories-fit (cdr directory) (cdr pattern))))
         (%part-fits (%pathname-name pathname) (%pathname-name wildcard))
         (%part-fits (%pathname-type pathname) (%pathname-type wildcard))
         t)))

;;; Logical pathnames
;;;
;;; A logical host is a name and a list of translations. Each translation
;;; is two pathnames: a logical one of that host with stars in it, and the
;;; pathname that a logical pathname which fits the first is made into,
;;; where each star of the second stands for what the same star of the
;;; first stands for. TRANSLATE-LOGICAL-PATHNAME takes the first
;;; translation that fits, and goes on while the answer is a logical
;;; pathname. Words that come out of a logical pathname into a file's name
;;; are in small letters there, which is how ClaraOS writes its names.
;;;
;;; The host SYS is there from the start, and leads to /clara, where the
;;; system's own files are. LOAD-LOGICAL-PATHNAME-TRANSLATIONS reads the
;;; translations of a host from SYS:SITE;host.TRANSLATIONS, which is the
;;; file /clara/site/host.translations.

;; What each star of PATTERN stands for in NAME, from the places P and N
;; on, in order, each as short as fits; :NO when the name does not fit the
;; pattern. Letters fit in either case.
(defun %star-pieces (pattern name p n)
  (cond ((= p (length pattern)) (if (= n (length name)) nil :no))
        ((char= (char pattern p) #\*)
         (do ((end n (1+ end)))
             ((> end (length name)) :no)
           (let ((rest (%star-pieces pattern name (1+ p) end)))
             (unless (eq rest :no)
               (return (cons (subseq name n end) rest))))))
        ((and (< n (length name)) (char-equal (char pattern p) (char name n)))
         (%star-pieces pattern name (1+ p) (1+ n)))
        (t :no)))

;; What the stars of the part FROM of a pattern stand for in the same part
;; of a pathname: the whole part for a pattern that is all star, or that
;; leaves the part out.
(defun %part-pieces (source from)
  (cond ((not (stringp source)) nil)
        ((stringp from)
         (let ((pieces (%star-pieces from source 0 0)))
           (if (eq pieces :no) nil pieces)))
        (t (list source))))

;; What the wild parts of the directories FROM stand for in the
;; directories SOURCE, in order: a string for a star, and a list of
;; directories for **. :NO when the directories do not fit.
(defun %directory-pieces (source from)
  (cond ((null from) (if (null source) nil :no))
        ((eq (car from) :wild-inferiors)
         (do ((count 0 (1+ count)))
             ((> count (length source)) :no)
           (let ((rest (%directory-pieces (nthcdr count source) (cdr from))))
             (unless (eq rest :no)
               (return (cons (butlast source (- (length source) count)) rest))))))
        ((null source) :no)
        ((eq (car from) :wild)
         (let ((rest (%directory-pieces (cdr source) (cdr from))))
           (if (eq rest :no) :no (cons (car source) rest))))
        ((and (stringp (car from)) (stringp (car source)))
         (let ((pieces (%star-pieces (car from) (car source) 0 0))
               (rest (%directory-pieces (cdr source) (cdr from))))
           (if (or (eq pieces :no) (eq rest :no)) :no (append pieces rest))))
        ((eq (car from) (car source)) (%directory-pieces (cdr source) (cdr from)))
        (t :no)))

;; A piece that goes from one pathname into another: with FLIP, between a
;; logical pathname and a file's name, capitals become small letters and
;; small letters capitals (%COMMON).
(defun %piece (piece flip)
  (if (and flip (or (stringp piece) (consp piece))) (%common piece) piece))

;; TO with each of its stars replaced by the next of PIECES that is a
;; string, and the pieces that are left.
(defun %fill-stars (to pieces flip)
  (let ((parts nil) (begin 0))
    (dotimes (i (length to))
      (when (char= (char to i) #\*)
        (setq parts (cons (if (stringp (car pieces)) (%piece (car pieces) flip) "")
                          (cons (subseq to begin i) parts))
              pieces (cdr pieces)
              begin (1+ i))))
    (values (%join (reverse (cons (subseq to begin) parts))) pieces)))

;; The name or the type of the pathname that TRANSLATE-PATHNAME makes:
;; what TO says, with what its stars stand for taken from the source.
(defun %translated-part (source from to flip)
  (cond ((or (null to) (eq to :wild)) (%piece source flip))
        ((and (stringp to) (find #\* to)) (values (%fill-stars to (%part-pieces source from) flip)))
        (t to)))

;; Its directory, the same way: a star of TO is the next piece, and ** the
;; next piece that is a list of directories.
(defun %translated-directory (source from to flip)
  (if (null to)
      (mapcar (lambda (part) (%piece part flip)) source)
      (let ((pieces (%directory-pieces (cdr source) (cdr from))) (parts nil))
        (if (eq pieces :no)
            (setq pieces nil))
        (dolist (part (cdr to))
          (cond ((or (eq part :wild) (eq part :wild-inferiors))
                 (let ((piece (car pieces)))
                   (setq pieces (cdr pieces))
                   (if (listp piece)
                       (dolist (each piece)
                         (setq parts (cons (%piece each flip) parts)))
                       (setq parts (cons (%piece piece flip) parts)))))
                ((and (stringp part) (find #\* part))
                 (multiple-value-bind (filled rest) (%fill-stars part pieces flip)
                   (setq parts (cons filled parts)
                         pieces rest)))
                (t (setq parts (cons part parts)))))
        (cons (car to) (reverse parts)))))

;; TRANSLATE-PATHNAME makes a pathname like TO-WILDCARD, where each star
;; stands for what the same star of FROM-WILDCARD stands for in SOURCE,
;; which has to fit it. A part that TO-WILDCARD leaves out is the source's.
(defun translate-pathname (source from-wildcard to-wildcard &key)
  (let* ((source (pathname source))
         (from (pathname from-wildcard))
         (to (pathname to-wildcard))
         (logical (stringp (%pathname-host to)))
         (flip (not (eq logical (stringp (%pathname-host source)))))
         (device (%pathname-device to))
         (version (%pathname-version to)))
    (unless (pathname-match-p source from)
      (error "TRANSLATE-PATHNAME: ~S is none of the pathnames that ~S stands for" source from))
    (%made-logical (%pathname-host to)
                   (cond ((not (or (null device) (eq device :wild))) device)
                         ((stringp (%pathname-host source)) nil)
                         (t (%pathname-device source)))
                   (%translated-directory (%pathname-directory source) (%pathname-directory from)
                                          (%pathname-directory to) flip)
                   (%translated-part (%pathname-name source) (%pathname-name from) (%pathname-name to) flip)
                   (%translated-part (%pathname-type source) (%pathname-type from) (%pathname-type to) flip)
                   (if (or (null version) (eq version :wild)) (%pathname-version source) version))))

;; The name of a logical host, a string: in capitals when the host is
;; defined, and as it was given otherwise.
(defun %host-name (host who)
  (unless (stringp host)
    (%type-error host 'string "~A takes the name of a logical host, a string, and not ~S" who host))
  (let ((entry (%logical-host host)))
    (if entry (car entry) host)))

;; LOGICAL-PATHNAME-TRANSLATIONS gives the translations of a host, each a
;; list of two pathnames, and with SETF it defines the host or gives it
;; other translations. Each is a list of a pattern and what it is
;; translated to, as strings or as pathnames; a pattern that names no host
;; is of this one.
(defun logical-pathname-translations (host)
  (let ((entry (%logical-host (%host-name host 'logical-pathname-translations))))
    (unless entry
      (error "there is no logical host ~A: (SETF LOGICAL-PATHNAME-TRANSLATIONS) defines one" host))
    (copy-list (cdr entry))))

(defun (setf logical-pathname-translations) (translations host)
  (let ((name (string-upcase (%host-name host '(setf logical-pathname-translations)))))
    (when (or (= (length name) 0)
              (every #'digit-char-p name)
              (notevery (lambda (c) (or (alphanumericp c) (char= c #\-))) name))
      (error "~S cannot be the name of a logical host: one is letters, digits and hyphens, and not a number, which a volume is"
             host))
    (unless (listp translations)
      (%type-error translations 'list "the translations of a logical host are a list, and not ~S" translations))
    (let ((entry (or (%logical-host name)
                     (car (setq %logical-hosts (cons (list name) %logical-hosts)))))
          (made nil))
      (dolist (translation translations)
        (unless (and (consp translation) (consp (cdr translation)))
          (error "a translation is a list of a pattern and what it is translated to, and not ~S" translation))
        (let* ((from (car translation))
               (from (cond ((pathnamep from) from)
                           ((and (stringp from) (%logical-prefix from 0 (length from))) (pathname from))
                           ((stringp from) (%parse-logical from 0 (length from) name))
                           (t (%type-error from '(or string pathname)
                                           "the pattern of a translation is a string or a pathname, and not ~S" from)))))
          (unless (equal (%pathname-host from) name)
            (error "the pattern ~S is no logical pathname of the host ~A" (car translation) name))
          (setq made (cons (list from (pathname (cadr translation))) made))))
      (rplacd entry (reverse made))
      translations)))

;; TRANSLATE-LOGICAL-PATHNAME gives the pathname that a logical pathname
;; is translated to: what the first translation of its host that it fits
;; makes of it, and what the next host makes of that when it is a logical
;; pathname again. Any other pathname is given back as it is.
(defun translate-logical-pathname (pathname &key)
  (let ((pathname (pathname pathname)) (steps 0))
    (loop
      (let ((host (%pathname-host pathname)))
        (unless (stringp host)
          (return pathname))
        (let ((found (dolist (translation (cdr (%logical-host host)))
                       (if (pathname-match-p pathname (car translation))
                           (return translation)))))
          (unless found
            (%file-error pathname "no translation of the logical host ~A fits ~A" host (%pathname-text pathname)))
          (setq steps (1+ steps))
          (when (> steps 64)
            (%file-error pathname "the translations of ~A lead from one logical host to the next without an end"
                         (%pathname-text pathname)))
          (setq pathname (translate-pathname pathname (car found) (cadr found))))))))

;; LOGICAL-PATHNAME gives the logical pathname that a logical pathname, a
;; string with a logical host or a stream which was opened by one stands
;; for. Anything else is a TYPE-ERROR.
(defun logical-pathname (pathspec)
  (let ((pathname (cond ((pathnamep pathspec) pathspec)
                        ((stringp pathspec)
                         (if (%logical-prefix pathspec 0 (length pathspec)) (pathname pathspec)))
                        ((and (%stream-p pathspec) (%file-stream pathspec)) (pathname pathspec)))))
    (if (and pathname (stringp (%pathname-host pathname)))
        pathname
        (%type-error pathspec 'logical-pathname
                     "~S names no logical pathname: a string that begins with a logical host and a colon does, and a stream that was opened by one"
                     pathspec))))

(setq %logical-hosts
      (list (list "SYS" (list (%parse-logical "**;*.*.*" 0 8 "SYS") (%parse-physical "/clara/**/*.*" 0 13)))))

;; Your own files are in /home.
(defun user-homedir-pathname (&optional host)
  (declare (ignore host))
  (%parse-pathname "/home/" 0 6))

;;; Files
;;;
;;; You name a file with a string, a pathname or a stream that OPEN made
;;; (Pathnames, above). The file system gets the name as a string: the
;;; directories that lead to the file and then its own name, with a slash
;;; before each, as in "/clara/boot.lisp". What knows about disks is
;;; Lisp that is loaded after this file (lisp/fat.lisp), and it says that
;;; it is there with CLARA:PROVIDE-FILES, which it gives its functions: one
;;; for the text of the file of a name; one for the names of what the
;;; directory of a name holds, in order, a directory's with a slash at its
;;; end, or NIL when there is no such directory; one that makes a file of
;;; a name out of bytes in memory; one that deletes the file of a name;
;;; one that makes a file like the third, on the volume that the machine
;;; was started from whatever volume the others look on, which is where a
;;; world is saved; one that makes a file of what another holds; one that
;;; says which volumes there are; one that gives a file another name; one
;;; that reads the bytes of a file into memory, for a stream of bytes; one
;;; that makes the directory of a name unless it is there; and one that
;;; says when the file of a name was written.
;;; A machine can have several volumes, and a
;;; name can say which of them it is on, by what the file system puts
;;; before a name for that, as in "2:/mine.lisp": that part is the device
;;; of the name's pathname, and it goes to the file system as it stands,
;;; with the directory.
;;; Until then, and on a machine without a disk that has a driver, there
;;; are no files here, and LOAD finds the ones that the kernel read from
;;; the boot volume as it started.

(defvar %files nil) ; the twelve functions, in a list, once a file system has said that it is there

(defun %file-text (name)
  (if %files
      (funcall (car %files) (%file-name name))
      (error "there is no file ~A: no disk has a file system that is known here" (%file-name name))))

(defun %file-names (directory)
  (if %files (funcall (cadr %files) directory)))

;; A file of a name, made of BYTES bytes of memory at ADDRESS, which is
;; page frames, as a disk wants them.
(defun %store-file (name address bytes)
  (let ((store (caddr %files)))
    (unless store
      (error "the file ~A cannot be written: ~A" (%file-name name)
             (if %files
                 "the file system that is here reads files, and writes none"
                 "no disk has a file system that is known here")))
    (funcall store name address bytes)))

;; A file of a name, made of a text: its characters as UTF-8, written out
;; in page frames that are given back.
(defun %write-file (name text)
  (let* ((bytes (clara.unsafe:string-bytes text))
         (pages (max 1 (floor (+ bytes 4095) 4096)))
         (memory (clara.unsafe:allocate-memory pages)))
    (unwind-protect
         (progn
           (clara.unsafe:string-memory text memory)
           (%store-file name memory bytes))
      (clara.unsafe:free-memory memory pages))))

;; The bytes of the file of a name, each as the character of its code, in
;; a string: what a stream of bytes reads from.
(defun %file-bytes (name)
  (let ((read (nth 8 %files)))
    (unless read
      (error "the bytes of the file ~A cannot be read: ~A" name
             (if %files
                 "the file system that is here gives a file as text"
                 "no disk has a file system that is known here")))
    (multiple-value-bind (memory bytes pages) (funcall read name)
      (unwind-protect
           (let ((buffer (%make-string bytes (code-char 0))))
             (dotimes (i bytes)
               (%set-aref buffer i (code-char (clara.unsafe:memory-8 (+ memory i)))))
             buffer)
        (clara.unsafe:free-memory memory pages)))))

;; A file of a name, made of the first BYTES characters of BUFFER, each the
;; character of a byte's code.
(defun %write-bytes (name buffer bytes)
  (let* ((pages (max 1 (floor (+ bytes 4095) 4096)))
         (memory (clara.unsafe:allocate-memory pages)))
    (unwind-protect
         (progn
           (dotimes (i bytes)
             (setf (clara.unsafe:memory-8 (+ memory i)) (char-code (char buffer i))))
           (%store-file name memory bytes))
      (clara.unsafe:free-memory memory pages))))

;; What a stream that is written to knows of its file on the disk. The
;; file system wrote a file whole each time, and FORCE-OUTPUT after each
;; record of some thousand wrote some thousand files, each longer than the
;; last: the first QUICKLOAD after an installation of Quicklisp took 52
;; seconds for that (issue #681). So the state of the stream keeps three
;; things more. Its item 8 is how much of what the stream holds the file
;; has, as the stream wrote it last: a number of bytes for a stream of
;; bytes, and for a stream of characters a pair of the number of
;; characters and the number of bytes. It is NIL before the first write.
;; Its item 9 is what the file system counted at that write. Its item 10
;; is the part of that which was written over since (issue #687), or NIL:
;; for a stream of bytes a list of parts, each a pair of the first byte
;; and the byte after the last, the last part first (issue #709), and for
;; a stream of characters a list of the first character, the same place
;; in bytes, and the character after the last, which is NIL when the
;; bytes after the part are no longer where they were, as when a
;; character of two bytes went over one of one. A stream that has items 8
;; and 9 sends what is new only, from the first byte of item 10 on (each
;; part of it, for a stream of bytes), or from the end that the file has,
;; and the file system writes the sectors of those bytes. A file system
;; that cannot do that, or that finds another file than the stream left,
;; says NIL, and the stream writes the file whole.

;; The bytes of BUFFER up to BYTES go to the file of a name, of which it
;; has KEPT: those from KEPT on, and each part that OVER says, when parts
;; of what the file has were written over. The memory holds the sectors of
;; each part after those of the part before it. The value is what the file
;; system counts then, or NIL when it added nothing.
(defun %add-bytes (name buffer bytes kept stamp over)
  (let ((add (nth 11 %files)))
    (when (and add stamp)
      (let* ((parts (append (reverse over) (if (or (null over) (> bytes kept)) (list (cons kept bytes)))))
             (sectors (mapcar (lambda (part) (- (floor (+ (cdr part) 511) 512) (floor (car part) 512))) parts))
             (pages (max 1 (floor (+ (* 512 (apply #'+ sectors)) 4095) 4096)))
             (memory (clara.unsafe:allocate-memory pages)))
        (unwind-protect
             (let ((base memory))
               (dolist (part parts)
                 (do ((i (car part) (1+ i))
                      (at (+ base (mod (car part) 512)) (1+ at)))
                     ((= i (cdr part)))
                   (setf (clara.unsafe:memory-8 at) (char-code (char buffer i))))
                 (setq base (+ base (* 512 (car sectors)))
                       sectors (cdr sectors)))
               (if over
                   (funcall add name memory bytes kept stamp parts)
                   (funcall add name memory bytes kept stamp)))
          (clara.unsafe:free-memory memory pages))))))

;; PARTS with the bytes from FROM up to TO in them as well: a part that
;; they overlap or touch takes them in. PARTS is in the order of item 10.
(defun %over-part (parts from to)
  (let ((above nil))
    (loop
      (cond ((and parts (> (caar parts) to))
             (setq above (cons (car parts) above)
                   parts (cdr parts)))
            ((and parts (>= (cdar parts) from))
             (setq from (min from (caar parts))
                   to (max to (cdar parts))
                   parts (cdr parts)))
            (t (return (revappend above (cons (cons from to) parts))))))))

;; The file of a stream of bytes gets what the stream holds.
(defun %send-bytes (name state)
  (let* ((buffer (aref state 4)) (bytes (aref state 5)) (kept (aref state 8))
         (stamp (and kept (%add-bytes name buffer bytes kept (aref state 9) (aref state 10)))))
    (unless stamp
      (setq stamp (nth-value 1 (%write-bytes name buffer bytes))))
    (%set-aref state 8 (and stamp bytes))
    (%set-aref state 9 stamp)
    (%set-aref state 10 nil)
    nil))

;; The same for the text of a stream of characters. KEPT is the pair that
;; the comment above says, and OVER the list, and the characters from the
;; first number of either on are new: up to the character that OVER says
;; is the last, when it says one and the text has no more characters
;; than the file, and otherwise to the end of the text. NIL, and nothing
;; is sent, when the file would be shorter than it is. The second value
;; is how many bytes the file has then.
(defun %add-text (name text kept stamp over)
  (let ((add (nth 11 %files)))
    (when (and add stamp (<= (car kept) (length text)))
      (let* ((first (if over (car over) (car kept)))
             (from (if over (cadr over) (cdr kept)))
             (end (if (and over (caddr over) (= (length text) (car kept))) (caddr over) (length text)))
             (new (subseq text first end))
             (inside (mod from 512))
             (bytes (clara.unsafe:string-bytes new))
             (size (if (= end (length text)) (+ from bytes) (cdr kept)))
             (pages (max 1 (floor (+ inside bytes 4095) 4096))))
        (when (>= size (cdr kept))
          (let ((memory (clara.unsafe:allocate-memory pages)))
            (unwind-protect
                 (progn
                   (clara.unsafe:string-memory new (+ memory inside))
                   (values (if over
                               (funcall add name memory size (cdr kept) stamp from (+ from bytes))
                               (funcall add name memory size (cdr kept) stamp))
                           size))
              (clara.unsafe:free-memory memory pages))))))))

;; The file of a stream of characters gets the text that the stream holds.
(defun %send-text (name state text)
  (let ((kept (aref state 8)) (stamp nil) (bytes nil))
    (when kept
      (multiple-value-bind (count size) (%add-text name text kept (aref state 9) (aref state 10))
        (setq stamp count
              bytes size)))
    (unless stamp
      (setq stamp (nth-value 1 (%write-file name text))
            bytes (and stamp (clara.unsafe:string-bytes text))))
    (%set-aref state 8 (and stamp (cons (length text) bytes)))
    (%set-aref state 9 stamp)
    (%set-aref state 10 nil)
    nil))

;; STRING is to go over the characters of TEXT from AT on, in a stream of
;; characters: what the file has of those is written over, and item 10
;; says so (the comment above). TEXT is what the stream holds before the
;; write. A part behind what the file has is new anyway.
(defun %written-over (state text at string)
  (let ((kept (aref state 8)))
    (when (and kept (< at (car kept)))
      (let* ((end (+ at (length string)))
             (over (aref state 10))
             (from (%bytes-between text 0 at))
             ;; The bytes after the part stay where they were when the part has as many bytes as before.
             (still (and (<= end (car kept))
                         (= (%bytes-between string 0 (length string)) (%bytes-between text at end)))))
        (%set-aref state 10
                   (list (if (and over (< (car over) at)) (car over) at)
                         (if (and over (< (car over) at)) (cadr over) from)
                         (and still (or (null over) (caddr over)) (max end (if over (caddr over) 0)))))))))

;; A name without the slashes at its end, which a directory's may have.
(defun %plain-name (name)
  (let ((end (length name)))
    (loop
      (unless (and (> end 0) (char= (char name (1- end)) #\/))
        (return))
      (setq end (1- end)))
    (subseq name 0 end)))

;; The two parts of a name: its directory, as far as the last slash, and
;; what comes after that. A name without a slash is in the first directory
;; of all.
(defun %split-name (name)
  (let ((slash nil))
    (dotimes (i (length name))
      (if (char= (char name i) #\/) (setq slash i)))
    (if slash
        (values (subseq name 0 (1+ slash)) (subseq name (1+ slash)))
        (values "" name))))

;; The first directory of a volume, as the file system names it, when a
;; name is that and nothing more: "2:/", or "2:", or the label of the
;; volume, "WORK:" (issue #187), which gives "2:/" all the same. No
;; directory lists it, so the file system is asked for the volumes that
;; there are.
(defun %volume-named (name)
  (let ((volumes (nth 6 %files)))
    (if volumes
        (dolist (volume (funcall volumes))
          (if (or (string-equal (%plain-name name) (%plain-name (car volume)))
                  (and (getf (cdr volume) :label)
                       (string-equal (%plain-name name) (%string-append (getf (cdr volume) :label) ":"))))
              (return (car volume)))))))

;; The name of a file or of a directory as the file system has it, a
;; string, when there is one of that name, and NIL when there is none.
(defun %probe (name)
  (multiple-value-bind (directory rest) (%split-name (%plain-name name))
    (if (= (length rest) 0)
        (if %files name)
        (or (dolist (entry (%file-names directory))
              (if (string-equal rest (%plain-name entry))
                  (return (concatenate 'string directory entry))))
            (if (= (length directory) 0)
                (%volume-named rest))))))

;; A name with a star in it stands for many files, and the functions that
;; want one file refuse it with a FILE-ERROR. DIRECTORY takes it.
(defun %one-file (name text)
  (if (find #\* text)
      (%file-error (if (stringp name) text name)
                   "~A stands for more than one file: DIRECTORY gives the files that fit it" text))
  text)

;;; The one name of a file
;;;
;;; A file can be asked for by many names: with the slash that begins at
;;; the top of its volume or without it, since there is no directory that a
;;; name starts from; with its volume said or not; and in letters of either
;;; case. It has one name that PROBE-FILE, TRUENAME and DIRECTORY answer
;;; with, whichever of those it was asked for by: every directory from the
;;; top of the volume on, each spelt as the disk spells it, and the volume
;;; first only when the file is not on the volume that a name without one
;;; is looked up on. That name leads to the file again, and two names of
;;; one file have EQUAL truenames.

;; The parts of a name that its slashes keep apart, from the place START
;; on.
(defun %name-parts (name start)
  (let ((parts nil) (begin start) (end (length name)))
    (do ((i start (1+ i)))
        ((> i end))
      (when (or (= i end) (char= (char name i) #\/))
        (if (> i begin)
            (setq parts (cons (subseq name begin i) parts)))
        (setq begin (1+ i))))
    (reverse parts)))

;; The first directory of the volume that a name is looked up on which
;; does not say its volume, as the file system names it, "1:/". NIL when
;; the file system says nothing of volumes.
(defun %current-volume ()
  (let ((volumes (nth 6 %files)))
    (if volumes
        (dolist (volume (funcall volumes))
          (if (getf (cdr volume) :current)
              (return (car volume)))))))

;; How the one name of the file of NAME begins: with what says its volume,
;; "2:", and with nothing for the volume that names are looked up on; the
;; place in NAME where its directories begin; and whether the volume is
;; there. A volume that the file system does not list stays as it was
;; written, and the file system says what it makes of it.
(defun %true-volume (name)
  (let* ((slash (position #\/ name))
         (colon (position #\: name :end (or slash (length name))))
         (known (if colon (%volume-named (subseq name 0 (1+ colon))))))
    (values (cond ((null colon) "")
                  ((null known) (subseq name 0 (1+ colon)))
                  ((equal known (%current-volume)) "")
                  (t (%plain-name known)))
            (if colon (1+ colon) 0)
            (if (or (null colon) known) t))))

;; The one of a directory's names that a part of a name is, in letters of
;; either case, as the disk spells it: a directory's has a slash at its
;; end.
(defun %entry-named (part names)
  (dolist (entry names)
    (if (string-equal part (%plain-name entry))
        (return entry))))

(defun %directory-entry-p (entry)
  (let ((length (length entry)))
    (and (> length 0) (char= (char entry (1- length)) #\/))))

;; The one name of the file or of the directory of a name, a string, a
;; directory's with a slash at its end, and NIL when there is none of that
;; name. Each directory is listed from the top down, and each part of the
;; name is spelt as its directory lists it. A directory that no list has
;; under the part can still be there, by the short name that a FAT volume
;; keeps beside a long one: that part stays as it was written.
(defun %true-name (name)
  (if %files
      (multiple-value-bind (volume start known) (%true-volume name)
        (let ((true (%string-append volume "/"))
              (parts (%name-parts name start)))
          (if (null parts)
              (if known true)
              (loop
                (let ((entry (%entry-named (car parts) (%file-names true))))
                  (setq true (%string-append true
                                             (cond ((null entry) (car parts))
                                                   ((cdr parts) (%plain-name entry))
                                                   (t entry))
                                             (if (cdr parts) "/" "")))
                  (if (cdr parts)
                      (setq parts (cdr parts))
                      (return (if entry true))))))))))

;; PROBE-FILE gives the pathname of a file or of a directory by its one
;; name, a directory's with a slash at its end, and NIL when no file has
;; the name that it was asked for by.
(defun probe-file (name)
  (let ((true (%true-name (%one-file name (%file-name name)))))
    (if true (pathname true))))

;; TRUENAME gives the same pathname, and a file that is not there is a
;; FILE-ERROR.
(defun truename (name)
  (or (probe-file name)
      (%file-error name "there is no file ~A" (%file-name name))))

;; Does the own name of a file fit what a pattern has after its last
;; slash? A star alone fits every name, with a type or without one, and so
;; does "*.*": BARE is what such a pattern has before its ".*", which a
;; name without a type fits.
(defun %own-fits (pattern bare own)
  (or (%fits pattern own 0 0)
      (and bare
           (not (position #\. own :start (min 1 (length own))))
           (%fits bare own 0 0))))

;; What DIRECTORY finds in the directory TRUE and below it, each by its
;; one name, before what was FOUND so far, the last first. PARTS are the
;; directories of the pattern that are still to go: one without a star is
;; the directory of that name; one with a star is every directory whose
;; name fits it; and ** is this directory and every directory below it, at
;; any depth. LAST is what the pattern has after its last slash, for the
;; names in the directories that the parts lead to, or NIL for a pattern
;; that ends in a slash, which stands for those directories themselves.
(defun %walk (true parts last bare found)
  (cond ((null parts)
         (if (null last)
             (cons true found)
             (dolist (entry (%file-names true) found)
               (if (%own-fits last bare (%plain-name entry))
                   (setq found (cons (%string-append true entry) found))))))
        ((string= (car parts) "**")
         (setq found (%walk true (cdr parts) last bare found))
         (dolist (entry (%file-names true) found)
           (if (%directory-entry-p entry)
               (setq found (%walk (%string-append true entry) parts last bare found)))))
        ((find #\* (car parts))
         (dolist (entry (%file-names true) found)
           (if (and (%directory-entry-p entry) (%fits (car parts) (%plain-name entry) 0 0))
               (setq found (%walk (%string-append true entry) (cdr parts) last bare found)))))
        (t
         (let ((entry (%entry-named (car parts) (%file-names true))))
           (cond ((null entry)
                  ;; A directory that goes by its short name: what it holds says whether it is there, so one
                  ;; that holds nothing is passed over, as a directory that is not there is.
                  (let ((short (%string-append true (car parts) "/")))
                    (if (and (or (cdr parts) last) (%file-names short))
                        (%walk short (cdr parts) last bare found)
                        found)))
                 ((%directory-entry-p entry)
                  (%walk (%string-append true entry) (cdr parts) last bare found))
                 (t found))))))

;; DIRECTORY gives the pathnames that fit a pattern, each by its one name,
;; as TRUENAME gives it, in the order the file system lists them. A star
;; stands for any characters of a name, in the last part of the pattern
;; and in its directories, where a part of ** stands for every directory
;; below, at any depth. A star alone fits every name, with a type or
;; without one, and so does "*.*". A pattern without a star gives the one
;; file of that name, or nothing.
(defun directory (pattern &key)
  (let ((pattern (%file-name pattern)))
    (if %files
        (multiple-value-bind (volume start known) (%true-volume pattern)
          (let* ((parts (%name-parts pattern start))
                 (last (if (and parts (not (char= (char pattern (1- (length pattern))) #\/)))
                           (car (last parts))))
                 (directories (if last (butlast parts) parts))
                 (bare (if last
                           (let ((length (length last)))
                             (if (and (> length 2) (string= last ".*" :start1 (- length 2)))
                                 (subseq last 0 (- length 2))))))
                 (found (if (or parts known)
                            (reverse (%walk (%string-append volume "/") directories last bare nil)))))
            ;; Two parts of ** come to one directory by more than one way.
            (mapcar #'pathname
                    (if (cdr (member "**" directories :test #'string=))
                        (remove-duplicates found :test #'string= :from-end t)
                        found)))))))

;; What a stream that OPEN made knows of its file is a vector of eleven, in
;; the stream's slot OF:
;;
;;   0  the pathname that it was opened with
;;   1  how many bytes one of its integers takes, or NIL for a stream of
;;      characters
;;   2  true when those integers can be negative
;;   3  NIL for a stream that is read, T for one that is written to, and
;;      :IO for one that is both
;;   7  for a stream that is written to, the function that writes the file
;;      with what the stream holds now (FINISH-OUTPUT), and otherwise NIL
;;   8  to 10, for a stream that is written to, what it knows of what its
;;      file has (above %ADD-BYTES)
;;
;; and then, for a stream of bytes:
;;
;;   4  the bytes, each as the character of its code, in a string
;;   5  how many of them count
;;   6  the place of the next byte to read or to write
;;
;; for a stream of characters that is read, or read and written to:
;;
;;   4  how many bytes the file has
;;   5  a place in the text that was asked for before, in characters,
;;   6  and the same place in bytes
;;
;; and for a stream of characters that is only written to:
;;
;;   6  NIL while it writes at its end, and otherwise the place in its text
;;      where the next character goes, once FILE-POSITION moved it there
;;
;; A place is counted in bytes, as the file has them, and in integers for a
;; stream of bytes. The text of a file is UTF-8, so a character beyond
;; ASCII takes two bytes or more.

;; How many bytes of a file an integer of a type takes, and whether the
;; type has integers below zero: one byte, two, four or eight, and for a
;; longer integer as many as it needs. NIL for a type of characters.
(defun %element-width (type)
  (multiple-value-bind (bits signed) (%element-bits type type)
    (if bits
        (values (cond ((<= bits 8) 1) ((<= bits 16) 2) ((<= bits 32) 4) ((<= bits 64) 8) (t (ceiling bits 8)))
                signed))))

;; How many bits an integer of a type takes, the sign among them, and
;; whether the type has integers below zero. NIL for a type of characters.
;; An OR of such types takes what its widest part takes, and a bit more
;; when another part brings the sign. WHOLE is the type that OPEN was
;; given, for the words of a refusal.
(defun %element-bits (type whole)
  (let ((bits nil) (signed nil))
    (cond ((or (eq type :default) (eq type 'character) (eq type 'base-char) (eq type 'standard-char)))
          ((or (eq type 'unsigned-byte) (eq type 'bit)) (setq bits 8))
          ((eq type 'signed-byte) (setq bits 8 signed t))
          ((eq type 'fixnum) (setq bits 64 signed t))
          ((and (consp type) (consp (cdr type)) (integerp (cadr type)) (plusp (cadr type)) (null (cddr type))
                (or (eq (car type) 'unsigned-byte) (eq (car type) 'signed-byte) (eq (car type) 'mod)))
           (setq bits (if (eq (car type) 'mod) (integer-length (1- (cadr type))) (cadr type))
                 signed (eq (car type) 'signed-byte)))
          ((and (consp type) (eq (car type) 'integer) (consp (cdr type)) (integerp (cadr type))
                (consp (cddr type)) (integerp (caddr type)) (null (cdddr type)))
           (setq signed (minusp (cadr type))
                 bits (+ (max (integer-length (cadr type)) (integer-length (caddr type))) (if signed 1 0))))
          ((and (consp type) (eq (car type) 'or) (consp (cdr type)))
           (let ((widest 0))
             (dolist (part (cdr type))
               (multiple-value-bind (part-bits part-signed) (%element-bits part whole)
                 (unless part-bits
                   (%element-refused whole))
                 (if part-signed (setq signed t))
                 ;; Without a sign of its own a part needs one bit more beside a part that has one.
                 (setq widest (max widest (if part-signed part-bits (1+ part-bits))))))
             (setq bits (if signed widest (1- widest)))))
          (t (%element-refused whole)))
    (values bits signed)))

(defun %element-refused (type)
  (error "OPEN makes a stream of characters or of integers that have a size, such as (UNSIGNED-BYTE 8), and ~S is neither"
         type))

;; The type of the integers of a stream of bytes, from what it knows of its
;; file.
(defun %element-type (state)
  (list (if (aref state 2) 'signed-byte 'unsigned-byte) (* 8 (aref state 1))))

;; How many bytes the characters of TEXT from START to END take as UTF-8.
(defun %bytes-between (text start end)
  (let ((bytes 0))
    (do ((i start (1+ i)))
        ((>= i end) bytes)
      (let ((code (char-code (char text i))))
        (setq bytes (+ bytes (cond ((< code #x80) 1) ((< code #x800) 2) ((< code #x10000) 3) (t 4))))))))

;; The number of the character of TEXT that begins BYTES bytes into it as
;; UTF-8, or the length of TEXT for the place behind its last one. NIL
;; when no character begins there.
(defun %character-at (text bytes)
  (let ((i 0) (seen 0) (length (length text)))
    (loop
      (cond ((= seen bytes) (return i))
            ((or (> seen bytes) (= i length)) (return nil)))
      (setq seen (+ seen (%bytes-between text i (1+ i)))
            i (1+ i)))))

;; A stream that keeps what is written to it, after TEXT if there is some,
;; and makes the file of a name out of all of it when it is closed. The
;; file is written whole the first time, and after that the stream sends
;; what is new (%SEND-TEXT). Once FILE-POSITION has moved its place away
;; from the end, a string is written over what is there (%WRITE-OVER), and
;; the stream sends what changed from there on.
(defun %output-file (name state text)
  (let ((stream (make-%stream :kind 'file-stream :of state)))
    (%set-aref state 6 nil)
    ;; A file that is added to goes on in the line that its text ends with.
    (when (and text (plusp (length text)))
      (let ((newline (position #\Newline text :from-end t)))
        (setf (%stream-written stream) (if newline (- (length text) newline 1) (length text))
              (%stream-fresh stream) (eql newline (1- (length text))))))
    (setf (%stream-parts stream) (if text (list text))
          (%stream-write stream) (lambda (string)
                                   (if (aref state 6)
                                       (%write-over stream state string)
                                       (setf (%stream-parts stream) (cons string (%stream-parts stream)))))
          (%stream-close stream) (lambda ()
                                   (%as-file-error name (%send-text name state (get-output-stream-string stream)))))
    (%set-aref state 7 (lambda () (%as-file-error name (%send-text name state (%written-text stream)))))
    stream))

;; Everything that was written to such a stream, as one string, which is
;; all that the stream keeps from then on.
(defun %written-text (stream)
  (let ((parts (%stream-parts stream)))
    (if (and parts (null (cdr parts)))
        (car parts)
        (let ((text (%join (reverse parts))))
          (setf (%stream-parts stream) (list text))
          text))))

;; STRING goes over the characters at the stream's place, and past the end
;; of its text when it is longer than what is left of it.
(defun %write-over (stream state string)
  (let* ((text (%written-text stream))
         (at (aref state 6))
         (end (+ at (length string)))
         (length (length text)))
    (%written-over state text at string)
    (setf (%stream-parts stream)
          (list (%string-append (subseq text 0 at) string (if (< end length) (subseq text end) ""))))
    (%set-aref state 6 (if (< end length) end nil))))

;; A stream that reads the text of the file of a name.
(defun %input-file (name state)
  (let* ((text (%file-text name))
         (stream (make-string-input-stream text)))
    (%set-aref state 4 (clara.unsafe:string-bytes text))
    (setf (%stream-kind stream) 'file-stream
          (%stream-of stream) state)
    stream))

;; A stream that reads and writes the text of the file of a name at one
;; place. It keeps the text whole: what is read comes from the place, what
;; is written goes over the characters at the place and past the end of
;; the text, and FILE-POSITION moves the place. The file is made of the
;; text when the stream is closed, and FINISH-OUTPUT and FORCE-OUTPUT
;; write it with what the stream holds then: the whole text the first
;; time, and after that what is new, as a stream that is only written to
;; sends it (%SEND-TEXT, issue #687). With AT-END the place begins behind
;; the text.
(defun %io-file (name state text at-end)
  (let ((stream (make-%stream :kind 'file-stream :of state :text text :end (length text)
                              :at (if at-end (length text) 0))))
    (%set-aref state 4 (clara.unsafe:string-bytes text))
    (setf (%stream-write stream)
          (lambda (string)
            (let* ((at (%stream-at stream))
                   (end (+ at (length string)))
                   (length (length text)))
              (%set-aref state 4 (- (+ (aref state 4) (%bytes-between string 0 (length string)))
                                    (%bytes-between text at (min end length))))
              (%written-over state text at string)
              (setq text (%string-append (subseq text 0 at) string (if (< end length) (subseq text end) "")))
              ;; The place that was asked for before may lie behind what changed.
              (%set-aref state 5 0)
              (%set-aref state 6 0)
              (setf (%stream-text stream) text
                    (%stream-at stream) end
                    (%stream-end stream) (length text))))
          ;; CLOSE takes the text from the stream first: the one here is what was read and written.
          (%stream-close stream) (lambda ()
                                   (%as-file-error name (%send-text name state text))))
    (%set-aref state 7 (lambda () (%as-file-error name (%send-text name state text))))
    stream))

;; A stream of bytes for the file of a name. With LOAD it begins with the
;; bytes that the file holds, and with AT-END its place is behind them. One
;; that is written to makes the file when it is closed.
(defun %byte-file (name state load at-end)
  (let ((stream (make-%stream :kind 'file-stream :of state))
        (buffer (if load (%file-bytes name) "")))
    (%set-aref state 4 buffer)
    (%set-aref state 5 (length buffer))
    (%set-aref state 6 (if at-end (length buffer) 0))
    (when (aref state 3)
      (setf (%stream-close stream) (lambda ()
                                     (%as-file-error name (%send-bytes name state))))
      (%set-aref state 7 (%stream-close stream)))
    stream))

;; FINISH-OUTPUT and FORCE-OUTPUT on a stream that OPEN made, or one that
;; leads to it: the file is written with what the stream holds now, as
;; CLOSE would write it, and the stream stays open. So a second stream
;; reads what the first wrote, and a CLOSE with :ABORT afterwards leaves
;; the file as it was written here. A stream that has only added to its
;; file since the last time sends what is new (%SEND-BYTES, %SEND-TEXT).
(defun %write-now (stream)
  (let ((file (%file-stream (if (%stream-p stream) stream (%output stream)))))
    (if (and file (%stream-open file) (aref (%stream-of file) 7))
        (funcall (aref (%stream-of file) 7)))))

;; :IF-EXISTS :RENAME: the file that is there stays, under its name with
;; ".bak" behind it, in place of a file that was kept so before.
(defun %keep-old (name)
  (let ((rename (nth 7 %files)) (kept (%string-append name ".bak")))
    (unless rename
      (error "the file system that is here renames no file, so ~A cannot be kept" name))
    (if (%probe kept)
        (funcall (cadddr %files) kept))
    (funcall rename name kept)))

;; The stream that OPEN gives for a file: for :PROBE one that is closed
;; already, and otherwise one of bytes or of characters, to read, to write
;; to or both. With LOAD a stream that is written to begins with what the
;; file holds, and with AT-END its place is behind that.
(defun %opened (name state direction load at-end)
  (cond ((eq direction :probe)
         (make-%stream :kind 'file-stream :of state :open nil))
        ((aref state 1)
         (%byte-file name state load at-end))
        ((eq direction :input)
         (%input-file name state))
        ((eq direction :io)
         (%io-file name state (if load (%file-text name) "") at-end))
        (t
         (let ((stream (%output-file name state (if load (%file-text name)))))
           (if (and load (not at-end))
               (%set-aref state 6 0))
           stream))))

;; OPEN gives a stream for a file: with :DIRECTION :INPUT one to read it
;; from, with :OUTPUT one to write it to, with :IO one that does both at
;; one place, and with :PROBE one that is closed already, which says no
;; more than that the file is there. Whatever OPEN cannot do is a
;; FILE-ERROR, which keeps the file's pathname.
;;
;; A file that is there already is an error for a stream that is written
;; to, unless :IF-EXISTS says what to do about it: :SUPERSEDE, :NEW-VERSION
;; and :RENAME-AND-DELETE, a new file in its place, since no file system
;; here keeps versions; :RENAME, the same, and the old file stays as
;; name.bak; :APPEND, what is written goes after what the file holds;
;; :OVERWRITE, what is written goes over what the file holds, from its
;; beginning; NIL, no stream.
;;
;; A file that is not there is made for a stream that is written to, and
;; is a FILE-ERROR for one that is read, and beside :APPEND and :OVERWRITE,
;; which want a file; for :PROBE there is no stream. :IF-DOES-NOT-EXIST
;; says otherwise: :CREATE, :ERROR, or NIL for no stream.
;;
;; :ELEMENT-TYPE says what the stream gives and takes: characters, or with
;; a type of integers such as (UNSIGNED-BYTE 8) the bytes of the file, for
;; READ-BYTE and WRITE-BYTE. The text of a file is UTF-8, which is all
;; that :EXTERNAL-FORMAT can ask for.
(defun open (name &key (direction :input) (element-type 'character) (if-exists :error)
                       (if-does-not-exist nil if-does-not-exist-p)
                       (external-format :default))
  (unless (or (eq external-format :default) (eq external-format :utf-8))
    (error "OPEN reads and writes text as UTF-8: :EXTERNAL-FORMAT can say :DEFAULT or :UTF-8, and not ~S"
           external-format))
  (unless (member direction '(:input :output :io :probe))
    (error "OPEN: a file is opened for :INPUT, :OUTPUT, :IO or :PROBE, and not for ~S" direction))
  (unless (member if-exists '(:error :new-version :rename :rename-and-delete :overwrite :append :supersede nil))
    (error "OPEN: :IF-EXISTS can say :ERROR, :NEW-VERSION, :RENAME, :RENAME-AND-DELETE, :OVERWRITE, :APPEND, :SUPERSEDE or NIL, and not ~S"
           if-exists))
  (let ((writes (or (eq direction :output) (eq direction :io)))
        (if-does-not-exist (cond (if-does-not-exist-p if-does-not-exist)
                                 ((eq direction :input) :error)
                                 ((eq direction :probe) nil)
                                 ((or (eq if-exists :overwrite) (eq if-exists :append)) :error)
                                 (t :create))))
    (unless (or (eq if-does-not-exist :error) (eq if-does-not-exist :create) (null if-does-not-exist))
      (error "OPEN: :IF-DOES-NOT-EXIST can say :ERROR, :CREATE or NIL, and not ~S" if-does-not-exist))
    (multiple-value-bind (width signed) (%element-width element-type)
      (let* ((asked (%file-pathname name))
             (name (%one-file name (%file-name name)))
             (there (%probe name))
             ;; A stream that was opened by a logical pathname says so (PATHNAME, LOGICAL-PATHNAME).
             (state (vector (if (stringp (%pathname-host asked)) asked (pathname name)) width signed
                            (cond ((eq direction :output) t) ((eq direction :io) :io))
                            nil 0 0 nil nil nil nil)))
        (cond ((and (not there) (null if-does-not-exist)) nil)
              ;; A file that is not there for a stream that reads it is the file system's to refuse: it says why.
              ((and (not there) (eq if-does-not-exist :error) (not (eq direction :input)))
               (%file-error name "there is no file ~A" name))
              ((not there)
               ;; A stream that is written to makes its file when it is closed, and the others want one now.
               (%as-file-error name
                 (if (and (eq if-does-not-exist :create) (not writes))
                     (%write-file name ""))
                 (%opened name state direction (not writes) nil)))
              ((and writes (eq if-exists :error))
               (%file-error name "OPEN: there is a file ~A already, and :IF-EXISTS does not say :SUPERSEDE or :APPEND"
                            name))
              ((and writes (null if-exists)) nil)
              (t
               (%as-file-error name
                 (if (and writes (eq if-exists :rename))
                     (%keep-old name))
                 (%opened name state direction
                          (or (not writes) (eq if-exists :append) (eq if-exists :overwrite))
                          (and writes (eq if-exists :append))))))))))

;; What a stream that was closed is written with: it takes nothing more.
(defun %closed (string)
  (declare (ignore string))
  (error "a stream that is closed takes nothing more"))

;; A stream that is closed gives nothing more, and takes nothing. A file
;; that was written to is made now, unless ABORT says that it is not to be.
;; A stream that stands for others is closed by itself: they stay open.
(defun close (stream &key abort)
  (let ((close (%stream-close (%the-stream stream))))
    (when (or (%stream-read stream) (%stream-text stream))
      (setf (%stream-text stream) ""))
    (when (%stream-write stream)
      (setf (%stream-write stream) #'%closed))
    (setf (%stream-read stream) nil
          (%stream-at stream) 0
          (%stream-end stream) 0
          (%stream-close stream) nil
          (%stream-open stream) nil)
    (if (and close (not abort))
        (funcall close)))
  t)

;; The stream is closed whichever way control leaves the body; when that
;; is not by its end, a file that was being written is not made.
(defmacro with-open-file ((variable name &rest options) &body body)
  (let ((whole (gensym)))
    (multiple-value-bind (declarations forms) (%split-body body)
      `(let ((,variable (open ,name ,@options)) (,whole nil))
         ,@declarations
         (unwind-protect (multiple-value-prog1 (progn ,@forms) (setq ,whole t))
           (if ,variable (close ,variable :abort (not ,whole))))))))

;; The stream of bytes that STREAM is, or leads to through synonym streams
;; and two-way streams, for WHO to read from or, with OUTPUT, to write to.
;; A stream that stands for several others is given back as it is: a
;; concatenated stream or an echo stream to read from, a broadcast stream
;; or an echo stream to write to. READ-BYTE and WRITE-BYTE hand the byte
;; on to its streams, which say what they are (issue #590, since 0.0.254).
(defun %byte-stream (stream output who)
  (let ((steps 0))
    (loop
      (unless (%stream-p stream)
        (%type-error stream 'stream "~S is not a stream" stream))
      (let ((kind (%stream-kind stream)))
        (cond ((and (eq kind 'synonym-stream) (< steps 64))
               (setq stream (symbol-value (%stream-of stream))))
              ((and (eq kind 'two-way-stream) (< steps 64))
               (setq stream (if output (cdr (%stream-of stream)) (car (%stream-of stream)))))
              (t (return))))
      (setq steps (1+ steps)))
    (let* ((kind (%stream-kind stream))
           (state (if (eq kind 'file-stream) (%stream-of stream))))
      (cond ((or (eq kind 'echo-stream) (eq kind (if output 'broadcast-stream 'concatenated-stream)))
             (unless (%stream-open stream)
               (error (if output
                          "a stream that is closed takes nothing more"
                          "a stream that is closed gives nothing more"))))
            ((not (and state (aref state 1)))
             (error "~A ~A a stream of bytes, which OPEN makes with an :ELEMENT-TYPE such as (UNSIGNED-BYTE 8), and ~S is not one"
                    who (if output "writes to" "reads from") stream))
            ((not (%stream-open stream))
             (error (if output
                        "a stream that is closed takes nothing more"
                        "a stream that is closed gives nothing more")))
            ((if output (not (aref state 3)) (eq (aref state 3) t))
             (error "~A ~A a stream of bytes that was opened for ~A or for :IO, and ~S was not"
                    who (if output "writes to" "reads from") (if output ":OUTPUT" ":INPUT") stream))))
    stream))

;; The stream of bytes that STREAM reads from now, or with OUTPUT writes
;; to: the stream that OPEN made with a type of integers which STREAM is
;; or stands for. A synonym stream stands for the stream of its variable,
;; a two-way stream and an echo stream for the one of their two streams,
;; a concatenated stream for the first of its streams that is not read to
;; its end, and a broadcast stream for the last of its streams. NIL when
;; that is no stream of bytes.
(defun %byte-end (stream output)
  (let ((steps 0))
    (loop
      (unless (and (%stream-p stream) (< steps 64))
        (return nil))
      (let ((kind (%stream-kind stream)) (of (%stream-of stream)))
        (cond ((eq kind 'file-stream) (return (if (aref of 1) stream)))
              ((eq kind 'synonym-stream) (setq stream (symbol-value of)))
              ((or (eq kind 'two-way-stream) (eq kind 'echo-stream)) (setq stream (if output (cdr of) (car of))))
              ((and (eq kind 'concatenated-stream) (not output)) (setq stream (car of)))
              ((and (eq kind 'broadcast-stream) output) (setq stream (car (last of))))
              (t (return nil))))
      (setq steps (1+ steps)))))

;; Does STREAM give bytes when it is read, or with OUTPUT take them?
(defun %bytes-p (stream output)
  (if (%byte-end stream output) t))

;; READ-BYTE gives the next integer of a stream of bytes. An integer of
;; more than one byte has its lowest byte first in the file. A
;; concatenated stream gives the next integer of the first of its streams
;; that has one, and an echo stream writes the integer that it read to
;; its other stream.
(defun read-byte (stream &optional (eof-error-p t) eof-value)
  (let* ((stream (%byte-stream stream nil 'read-byte))
         (kind (%stream-kind stream)))
    (cond ((eq kind 'concatenated-stream)
           (loop
             (let ((parts (%stream-of stream)))
               (unless parts
                 (return (%at-end stream eof-error-p eof-value)))
               (let ((byte (read-byte (car parts) nil)))
                 (if byte
                     (return byte)
                     (setf (%stream-of stream) (cdr parts)))))))
          ((eq kind 'echo-stream)
           (let ((byte (read-byte (car (%stream-of stream)) nil)))
             (cond (byte (write-byte byte (cdr (%stream-of stream))))
                   (t (%at-end stream eof-error-p eof-value)))))
          (t (%read-file-byte stream eof-error-p eof-value)))))

(defun %read-file-byte (stream eof-error-p eof-value)
  (let* ((state (%stream-of stream))
         (width (aref state 1))
         (at (aref state 6)))
    (if (> (+ at width) (aref state 5))
        (%at-end stream eof-error-p eof-value)
        (let ((buffer (aref state 4)) (value 0))
          (dotimes (i width)
            (setq value (+ value (ash (char-code (char buffer (+ at i))) (* 8 i)))))
          (%set-aref state 6 (+ at width))
          (if (and (aref state 2) (>= value (ash 1 (1- (* 8 width)))))
              (- value (ash 1 (* 8 width)))
              value)))))

;; WRITE-BYTE writes an integer at the place of a stream of bytes, over
;; what is there or past the end. A broadcast stream writes it to each of
;; its streams, and to nobody when it has none, and an echo stream to the
;; stream that it writes to.
(defun write-byte (byte stream)
  (let* ((stream (%byte-stream stream t 'write-byte))
         (kind (%stream-kind stream)))
    (cond ((eq kind 'broadcast-stream)
           (dolist (part (%stream-of stream) byte)
             (write-byte byte part)))
          ((eq kind 'echo-stream)
           (write-byte byte (cdr (%stream-of stream))))
          (t (%write-file-byte byte stream)))))

(defun %write-file-byte (byte stream)
  (let* ((state (%stream-of stream))
         (width (aref state 1))
         (bits (* 8 width))
         (at (aref state 6))
         (end (+ at width)))
    (unless (and (integerp byte)
                 (if (aref state 2)
                     (and (>= byte (- (ash 1 (1- bits)))) (< byte (ash 1 (1- bits))))
                     (and (>= byte 0) (< byte (ash 1 bits)))))
      (%type-error byte (%element-type state) "WRITE-BYTE writes integers of the type ~S to ~S, and ~S is not one"
                   (%element-type state) stream byte))
    ;; A byte that goes over one which the file has: the parts that were written over take it in (%SEND-BYTES).
    (let ((kept (aref state 8)))
      (if (and kept (< at kept))
          (%set-aref state 10 (%over-part (aref state 10) at (min end kept)))))
    (when (> end (length (aref state 4)))
      (let ((larger (%make-string (max 64 (* 2 end)) (code-char 0))))
        (replace larger (aref state 4) :end2 (aref state 5))
        (%set-aref state 4 larger)))
    (let ((buffer (aref state 4)) (value (if (minusp byte) (+ byte (ash 1 bits)) byte)))
      (dotimes (i width)
        (%set-aref buffer (+ at i) (code-char (logand (ash value (* -8 i)) 255)))))
    (%set-aref state 6 end)
    (if (> end (aref state 5))
        (%set-aref state 5 end))
    byte))

;; READ-SEQUENCE and WRITE-SEQUENCE on a stream of bytes: the elements are
;; integers.
(defun %read-bytes (sequence stream start end)
  (let ((index start))
    (if (listp sequence)
        (do ((rest (nthcdr start sequence) (cdr rest)))
            ((= index end))
          (let ((byte (read-byte stream nil)))
            (unless byte
              (return))
            (rplaca rest byte)
            (setq index (1+ index))))
        (loop
          (when (= index end)
            (return))
          (let ((byte (read-byte stream nil)))
            (unless byte
              (return))
            (%set-aref sequence index byte)
            (setq index (1+ index)))))
    index))

(defun %write-bytes-of (sequence stream start end)
  (if (listp sequence)
      (let ((index start))
        (dolist (element (nthcdr start sequence))
          (when (= index end)
            (return))
          (write-byte element stream)
          (setq index (1+ index))))
      (do ((index start (1+ index)))
          ((= index end))
        (write-byte (aref sequence index) stream)))
  sequence)

;; The place of a stream of bytes, in its integers. FILE-POSITION moves it
;; when SET is true: anywhere in the file, and no further than its end.
(defun %byte-place (stream state set position)
  (let* ((width (aref state 1))
         (length (values (floor (aref state 5) width))))
    (if set
        (let ((to (cond ((eq position :start) 0) ((eq position :end) length) (t position))))
          (when (> to length)
            (error "the place ~D is past the end of ~S, which has ~D integers" to stream length))
          (%set-aref state 6 (* to width))
          t)
        (values (floor (aref state 6) width)))))

;; The place of a stream that reads the text of a file, in bytes. The text
;; of most files is ASCII, a byte to the character. In any other the bytes
;; are counted from the place that was asked for last.
(defun %read-place (stream state set position)
  (let* ((text (%stream-text stream))
         (bytes (aref state 4))
         (plain (= bytes (length text))))
    (if set
        (let* ((to (cond ((eq position :start) 0) ((eq position :end) bytes) (t position)))
               (at (cond ((> to bytes) nil)
                         (plain to)
                         (t (%character-at text to)))))
          (when (> to bytes)
            (error "the place ~D is past the end of ~S, which has ~D bytes" to stream bytes))
          (unless at
            (error "the byte ~D of ~S is inside a character: no character begins there" to stream))
          (setf (%stream-at stream) at)
          t)
        (let ((at (%stream-at stream)))
          (if plain
              at
              (let* ((known (aref state 5))
                     (now (if (>= at known)
                              (+ (aref state 6) (%bytes-between text known at))
                              (- (aref state 6) (%bytes-between text at known)))))
                (%set-aref state 5 at)
                (%set-aref state 6 now)
                now))))))

;; The place of a stream that writes the text of a file, in bytes: its end,
;; until FILE-POSITION moves it.
(defun %write-place (stream state set position)
  (let* ((text (%written-text stream))
         (at (aref state 6)))
    (if set
        (let* ((bytes (clara.unsafe:string-bytes text))
               (to (cond ((eq position :start) 0) ((eq position :end) bytes) (t position)))
               (place (if (<= to bytes) (%character-at text to))))
          (when (> to bytes)
            (error "the place ~D is past the end of ~S, which has ~D bytes" to stream bytes))
          (unless place
            (error "the byte ~D of ~S is inside a character: no character begins there" to stream))
          (%set-aref state 6 (if (< place (length text)) place nil))
          t)
        (if at
            (%bytes-between text 0 at)
            (clara.unsafe:string-bytes text)))))

;; FILE-POSITION says where a stream is in its file: how many bytes lie
;; before the next character, or how many integers before the next one of
;; a stream of bytes. With a second argument it moves the stream there:
;; :START, :END or a place. A string stream counts the characters of its
;; string, and a stream with no place to tell answers NIL.
(defun file-position (stream &optional (position nil set))
  (let ((stream (%the-stream stream)) (steps 0))
    (loop
      (unless (and (eq (%stream-kind stream) 'synonym-stream) (< steps 64))
        (return))
      (setq stream (%the-stream (symbol-value (%stream-of stream)))
            steps (1+ steps)))
    (when set
      (unless (or (eq position :start) (eq position :end) (and (integerp position) (>= position 0)))
        (%type-error position '(or (integer 0) (member :start :end))
                     "FILE-POSITION moves a stream to :START, to :END or to an integer from 0 on, and not to ~S" position)))
    (unless (%stream-open stream)
      (error "a stream that is closed has no place to ask for"))
    (let ((kind (%stream-kind stream)) (of (%stream-of stream)))
      (cond ((eq kind 'broadcast-stream)
             (let ((last (car (last of))))
               (cond ((null last) (if set t 0))
                     (set (file-position last position))
                     (t (file-position last)))))
            ((eq kind 'file-stream)
             (cond ((aref of 1) (%byte-place stream of set position))
                   ((eq (aref of 3) t) (%write-place stream of set position))
                   (t (%read-place stream of set position))))
            ((not (eq kind 'string-stream)) nil)
            ((%stream-text stream)
             (let* ((start (or of 0)) (length (- (%stream-end stream) start)))
               (if set
                   (let ((to (cond ((eq position :start) 0) ((eq position :end) length) (t position))))
                     (when (> to length)
                       (error "the place ~D is past the end of ~S, which has ~D characters" to stream length))
                     (setf (%stream-at stream) (+ start to))
                     t)
                   (- (%stream-at stream) start))))
            ;; A stream that a move already collapsed: one string and a
            ;; place, as a file's stream has (issue #546).
            ((consp of)
             (let ((length (fill-pointer (car of))))
               (if set
                   (let ((to (cond ((eq position :start) 0) ((eq position :end) length) (t position))))
                     (when (> to length)
                       (error "the place ~D is past the end of ~S, which has ~D characters" to stream length))
                     (rplacd of to)
                     t)
                   (cdr of))))
            ;; A string with a fill pointer (WITH-OUTPUT-TO-STRING writes to
            ;; the end of it) or the element type NIL: it does not move, and
            ;; any place but its end answers NIL (issue #546).
            ((stringp of)
             (let ((length (length of)))
               (if set
                   (eql length (cond ((eq position :start) 0) ((eq position :end) length) (t position)))
                   length)))
            ;; A stream of MAKE-STRING-OUTPUT-STREAM that was not moved yet:
            ;; its parts, which a move collapses into one string behind a
            ;; place (issue #546).
            (t
             (let ((length (let ((count 0))
                             (dolist (part (%stream-parts stream) count)
                               (setq count (+ count (length part)))))))
               (if set
                   (let ((to (cond ((eq position :start) 0) ((eq position :end) length) (t position))))
                     (when (> to length)
                       (error "the place ~D is past the end of ~S, which has ~D characters" to stream length))
                     (let ((flat (make-array length :element-type 'character :adjustable t :fill-pointer length)))
                       (replace flat (%join (reverse (%stream-parts stream))))
                       (setf (%stream-of stream) (cons flat to) (%stream-parts stream) nil))
                     t)
                   length)))))))

;; FILE-LENGTH says how long the file of a stream is: in bytes, or in
;; integers for a stream of bytes. A stream that is written to counts what
;; was written so far.
(defun file-length (stream)
  (let ((steps 0))
    (loop
      (unless (and (%stream-p stream) (eq (%stream-kind stream) 'synonym-stream) (< steps 64))
        (return))
      (setq stream (symbol-value (%stream-of stream))
            steps (1+ steps)))
    (cond ((and (%stream-p stream) (eq (%stream-kind stream) 'broadcast-stream))
           (let ((last (car (last (%stream-of stream)))))
             (if last (file-length last) 0)))
          ((and (%stream-p stream) (eq (%stream-kind stream) 'file-stream))
           (unless (%stream-open stream)
             (error "a stream that is closed has no length to ask for"))
           (let ((state (%stream-of stream)))
             (cond ((aref state 1) (values (floor (aref state 5) (aref state 1))))
                   ((eq (aref state 3) t) (clara.unsafe:string-bytes (%written-text stream)))
                   (t (aref state 4)))))
          (t (%type-error stream 'file-stream "FILE-LENGTH asks a stream that OPEN made, and ~S is not one" stream)))))

;; FILE-STRING-LENGTH says how many bytes a string or a character takes in
;; a file, which is how far FILE-POSITION moves when it is written: its
;; length as UTF-8. A broadcast stream with no streams answers 1, as the
;; standard has it.
(defun file-string-length (stream object)
  (%the-stream stream)
  (cond ((and (eq (%stream-kind stream) 'broadcast-stream) (null (%stream-of stream)))
         (if (or (stringp object) (characterp object))
             1
             (%type-error object '(or string character)
                          "FILE-STRING-LENGTH measures a string or a character, and not ~S" object)))
        ((characterp object) (%bytes-between (string object) 0 1))
        ((stringp object) (%bytes-between object 0 (length object)))
        (t (%type-error object '(or string character)
                        "FILE-STRING-LENGTH measures a string or a character, and not ~S" object))))

;; STREAM-EXTERNAL-FORMAT says how the characters of a stream are written
;; as bytes: :UTF-8 in a file, and :DEFAULT for a stream that writes none.
(defun stream-external-format (stream)
  (%the-stream stream)
  (let ((file (%file-stream stream)))
    (if (and file (not (aref (%stream-of file) 1))) :utf-8 :default)))

(defun delete-file (name)
  (let ((delete (cadddr %files)) (name (%file-name name)))
    (unless delete
      (%file-error name "the file ~A cannot be deleted: ~A" name
                   (if %files
                       "the file system that is here reads files, and deletes none"
                       "no disk has a file system that is known here")))
    (%as-file-error name (funcall delete name))
    t))

;; ENSURE-DIRECTORIES-EXIST makes the directories of a name that are not
;; there, from the first one down: every directory that leads to the file,
;; and for a name that ends in a slash the directory of that name as well.
;; The two values are the name as it was given, and whether a directory
;; was made. With :VERBOSE it says which.
(defun ensure-directories-exist (name &key verbose)
  (let* ((need (nth 9 %files))
         (text (%one-file name (%file-name name)))
         (slash (position #\/ text))
         (colon (position #\: text :end (or slash (length text))))
         (parts (%name-parts text (if colon (1+ colon) 0)))
         (directory (%string-append (if colon (subseq text 0 (1+ colon)) "") "/"))
         (made nil))
    (unless need
      (%file-error text "the directories of ~A cannot be made: ~A" text
                   (if %files
                       "the file system that is here makes no directories"
                       "no disk has a file system that is known here")))
    (do ((rest (if (and parts (not (char= (char text (1- (length text))) #\/))) (butlast parts) parts) (cdr rest)))
        ((null rest))
      (setq directory (%string-append directory (car rest) "/"))
      (when (%as-file-error directory (funcall need directory))
        (setq made t)
        (if verbose
            (format t "~&made the directory ~A~%" directory))))
    (values name made)))

;; FILE-WRITE-DATE says when a file was written last, as a universal time,
;; or NIL for a file system that keeps no such thing, and for a file whose
;; entry says no day.
(defun file-write-date (name)
  (let ((date (nth 10 %files)) (name (%one-file name (%file-name name))))
    (unless (%probe name)
      (%file-error name "there is no file ~A" name))
    (if date
        (%as-file-error name (funcall date name)))))

;; FILE-AUTHOR says who wrote a file. No file system here keeps that, so
;; the answer is NIL for every file that is there.
(defun file-author (name)
  (let ((name (%one-file name (%file-name name))))
    (unless (%probe name)
      (%file-error name "there is no file ~A" name))
    nil))

;; RENAME-FILE gives the file of a name another name. The new name takes
;; what it leaves out from the old one, as MERGE-PATHNAMES does: the
;; directory, and the type as well, so say :UNSPECIFIC for a type to drop
;; it. The three values are the new pathname, which is a logical pathname
;; when the new name is one, the pathname the file was found under before,
;; and the one it is found under now.
(defun rename-file (name new-name)
  (let* ((rename (nth 7 %files))
         (asked (%file-pathname name))
         (old (%file-name name))
         (merged (merge-pathnames new-name (if (stringp (%pathname-host asked)) asked (pathname old))))
         (new (%physical-text merged)))
    (unless rename
      (%file-error old "the file ~A cannot be renamed: ~A" old
                   (if %files
                       "the file system that is here reads files, and renames none"
                       "no disk has a file system that is known here")))
    (let ((was (probe-file old)))
      (%as-file-error old (funcall rename old new))
      (values (if (stringp (%pathname-host merged)) merged (pathname new)) was (probe-file new)))))

;; LOAD: the file of that name when a file system has it, and otherwise the
;; one of that name among the files that the kernel read as it started.
;; From here on this is LOAD, in place of the function in C that is
;; loading this file.
;; While a file is loaded *LOAD-PATHNAME* is the pathname of the name that
;; LOAD was given, a logical pathname when that was one, and
;; *LOAD-TRUENAME* the one name that the file has (TRUENAME): a program
;; finds what lies beside it that way. Both are NIL while nothing is
;; loaded, and while LOAD reads a stream that is no file's.
(defvar *load-pathname* nil)
(defvar *load-truename* nil)

;; What LOAD says while it works, when nobody tells it with :VERBOSE and
;; :PRINT: nothing, as both start.
(defvar *load-verbose* nil)
(defvar *load-print* nil)

;; The first line of a compiled file (COMPILE-FILE, below). LOAD knows a
;; compiled file by its words, whatever the file is called and whatever
;; the number is: a file that an older COMPILE-FILE wrote loads too. The
;; number says which form of the file it is. Form 2 calls %LOAD-TABLE and
;; %LOAD-ARRAY, which a LOAD of form 1 does not have.
(defvar %compiled-mark ";;; ClaraOS compiled file 2")

;; The objects that a compiled file makes by a form because they have no
;; text of their own, by their numbers, while LOAD reads that file.
(defvar %loaded-objects nil)

(defun %load-object (number object)
  (setf (gethash number %loaded-objects) object)
  object)

(defun %loaded (number)
  (multiple-value-bind (object found) (if %loaded-objects (gethash number %loaded-objects))
    (unless found
      (error "a compiled file names its object ~D before the form that makes it" number))
    object))

;; A compiled file is read in the standard syntax, with every symbol's
;; package written out, whatever *PACKAGE* and *READTABLE* are while it is
;; loaded: COMPILE-FILE wrote it so.
(defun %read-compiled (stream end)
  (with-standard-io-syntax
    (let ((*package* (find-package "KEYWORD")))
      (read stream nil end))))

(defun %compiled-text-p (text)
  (let ((length (+ (position #\Space %compiled-mark :from-end t) 1)))
    (and (>= (length text) length) (string= text %compiled-mark :end1 length :end2 length))))

;; What a compiled file calls to fill a hash table and an array that
;; COMPILE-FILE found in a source (System construction, below): PAIRS has
;; a key and its value in turn, and ELEMENTS the elements in the order of
;; ROW-MAJOR-AREF.
(defun %load-table (table pairs)
  (loop
    (if (null pairs)
        (return table))
    (setf (gethash (car pairs) table) (car (cdr pairs)))
    (setq pairs (cdr (cdr pairs)))))

(defun %load-array (array elements)
  (let ((index 0))
    (dolist (element elements array)
      (setf (row-major-aref array index) element)
      (setq index (+ index 1)))))

;; The forms of a stream, read and evaluated one after the other until its
;; end. *PACKAGE* and *READTABLE* are bound meanwhile, so that what a form
;; sets them to ends with the stream. With PRINT the values of each form
;; are written, behind a semicolon.
;;
;; The collector has its turn after each form, as it has in the REPL
;; (issue #671, since 0.0.336). Without that turn, an object that a form
;; keeps lies behind the garbage of the forms before it, and the heap
;; stays that long. %LOAD-TEXT does the same for a file of a disk
;; (lisp_load_text, kernel/lisp/eval.c).
(defun %load-forms (stream print compiled)
  (let ((*package* *package*)
        (*readtable* *readtable*)
        (%loaded-objects (if compiled (make-hash-table) %loaded-objects))
        (end (list nil)))
    (loop
      (let ((form (if compiled (%read-compiled stream end) (read stream nil end))))
        (if (eq form end)
            (return t))
        (let ((values (multiple-value-list (eval form))))
          (when print
            (fresh-line)
            (write-string "; ")
            (do ((rest values (cdr rest))) ((null rest))
              (prin1 (car rest))
              (if (cdr rest) (write-string ", ")))
            (terpri)))
        (%collect-between)))))

(defun %load-says (what)
  (fresh-line)
  (write-string "; loading ")
  (prin1 what)
  (terpri))

;; (load name) reads the forms of a file and evaluates them, and answers
;; T. NAME is a string, a pathname or a stream: a stream that OPEN made
;; stands for its file, and any other stream is read to its end. A
;; compiled file is loaded as its source would be, and LOAD tells the two
;; apart by the file's first line.
;;
;; :VERBOSE writes a line that says what is loaded, and :PRINT writes the
;; values of every form; both lines begin with a semicolon and go to
;; *STANDARD-OUTPUT*. With :IF-DOES-NOT-EXIST NIL a file that is not there
;; answers NIL. Without it such a file is a FILE-ERROR, in the words that
;; the kernel has for it: no disk has it and the kernel did not read it.
;; The kernel knows its files by their own names, and by those names
;; behind /clara/ too. A file's text is UTF-8, which is all that
;; :EXTERNAL-FORMAT can ask for.
(defun load (name &key (verbose *load-verbose*) (print *load-print*) (if-does-not-exist t)
                       (external-format :default))
  (unless (or (eq external-format :default) (eq external-format :utf-8))
    (error "LOAD reads text as UTF-8: :EXTERNAL-FORMAT can say :DEFAULT or :UTF-8, and not ~S" external-format))
  (if (and (%stream-p name) (not (%file-stream name)))
      (let ((*load-pathname* nil) (*load-truename* nil))
        (if verbose (%load-says name))
        (%load-forms name print nil))
      (let* ((asked (%file-pathname name))
             (name (%file-name name))
             (found (%probe name))
             (*load-pathname* (if (stringp (%pathname-host asked)) asked (pathname name)))
             (*load-truename* (if found (pathname (or (%true-name name) found)) *load-pathname*)))
        (cond (found
               (if verbose (%load-says *load-truename*))
               (let ((text (funcall (car %files) name)))
                 (cond ((%compiled-text-p text)
                        (with-input-from-string (in text) (%load-forms in print t)))
                       (print
                        (with-input-from-string (in text) (%load-forms in print nil)))
                       (t (%load-text text name))))
               t)
              ((clara.unsafe:system-file (if (and (>= (length name) 7) (string-equal "/clara/" name :end2 7))
                                             (subseq name 7)
                                             name))
               (if verbose (%load-says *load-pathname*))
               (%load name))
              (if-does-not-exist
               (%file-error name "LOAD finds no file ~S: no disk has it, and \\clara had none of that name at boot"
                            name))))))

;; LOAD-LOGICAL-PATHNAME-TRANSLATIONS defines a logical host that is not
;; defined yet, from the file SYS:SITE;host.TRANSLATIONS, which holds the
;; list of its translations. True when it did, and NIL for a host that is
;; defined already.
(defun load-logical-pathname-translations (host)
  (let ((name (%host-name host 'load-logical-pathname-translations)))
    (unless (%logical-host name)
      (with-open-file (in (%string-append "SYS:SITE;" (string-upcase name) ".TRANSLATIONS"))
        (setf (logical-pathname-translations name) (read in)))
      t)))

;;; The compiler
;;;
;;; A function that the evaluator walks the forms of can be made one that
;;; the machine in kernel/lisp/vm.c runs instructions for, which means the
;;; same and is several times as quick. What makes it so is Lisp that is
;;; loaded after this file (lisp/compiler.lisp), and it says that it is
;;; there with CLARA:PROVIDE-COMPILER, which it gives its functions: one
;;; that makes a compiled function of a LAMBDA form and a name, and one
;;; that lists the instructions of a function.

(defvar %compiler nil) ; the four functions, in a list, once a compiler has said that it is there

;; A definition as a compiled function: a LAMBDA form is compiled, and so
;; is a function that is not compiled yet, from the form that it was made
;; of. NAME is for the function to have, and for a block around its body,
;; unless the function has a name of its own, which its body may leave by.
(defun %compiled (definition name)
  (cond ((null %compiler)
         (error "there is no compiler here: lisp/compiler.lisp is not loaded"))
        ((and (consp definition) (eq (car definition) 'lambda))
         (funcall (car %compiler) definition name))
        ((not (functionp definition))
         (%type-error definition '(or function (cons (eql lambda)))
                      "COMPILE takes a function or a LAMBDA form, and ~S is neither" definition))
        ((compiled-function-p definition) definition)
        (t (multiple-value-bind (form closure own) (function-lambda-expression definition)
             (if closure
                 (error "~S was made where variables or local functions were in sight, and holds on to them: the compiler takes a function that stands by itself" definition)
                 (funcall (car %compiler) form (or own name)))))))

;; The text that the body of a compiled function began with, or NIL: the
;; compiler keeps it with the function's code, which has no body left to
;; read (DOCUMENTATION, lisp/clos.lisp).
(defun %compiled-text (function)
  (let ((text (cadddr %compiler)))
    (if text
        (funcall text function))))

;; The symbol whose function a name stands for: the name when it is a
;; symbol, and for (SETF name) the symbol in which that function lives
;; (Places, above). NIL for anything else.
(defun %function-symbol (name)
  (cond ((symbolp name) name)
        ((and (consp name) (eq (car name) 'setf) (consp (cdr name)) (null (cddr name))
              (car (cdr name)) (symbolp (car (cdr name))))
         (%setf-name (car (cdr name))))))

;; The function of such a symbol. When it has none, calling it is what
;; says so in the words that a call has, with (SETF name) for the name.
(defun %function-of (symbol)
  (if (fboundp symbol) (symbol-function symbol) (funcall symbol)))

;; (fdefinition 'name) is the function of a name, a symbol or (SETF
;; symbol): for a symbol what SYMBOL-FUNCTION gives, a macro and a special
;; operator among it. (setf (fdefinition 'name) function) gives the name
;; that function. It is the way to a function for whoever has its name in
;; a variable and does not know which kind of name that is
;; (lisp/native.lisp).
(defun fdefinition (name)
  (if (symbolp name)
      (symbol-function name)
      (let ((symbol (%function-symbol name)))
        (if symbol
            (%function-of symbol)
            (%type-error name '(or symbol (cons (eql setf) (cons symbol null)))
                         "FDEFINITION takes the name of a function, a symbol or (SETF symbol), and ~S is not one"
                         name)))))

(defun %set-fdefinition (name function)
  (let ((symbol (if (symbolp name) name (%function-symbol name))))
    (if (or symbol (null name))
        (%set-symbol-function symbol function)
        (%type-error name '(or symbol (cons (eql setf) (cons symbol null)))
                     "(SETF FDEFINITION) takes the name of a function, a symbol or (SETF symbol), and ~S is not one"
                     name))))

(defsetf fdefinition %set-fdefinition)

;; (fmakunbound 'name) takes the function of a name away, or its macro:
;; the name is a symbol or (SETF symbol), and has neither from then on. It
;; is what makes room for a generic function under a name that a DEFUN
;; had (lisp/clos.lisp). What the system itself is made of stays: a name
;; of COMMON-LISP's, a keyword, and a name of a package of the system's.
(defun fmakunbound (name)
  (let ((symbol (%function-symbol name)))
    (cond ((null name))
          ((null symbol)
           (%type-error name '(or symbol (cons (eql setf) (cons symbol null)))
                        "FMAKUNBOUND takes the name of a function, a symbol or (SETF symbol), and ~S is not one" name))
          ((fboundp symbol)
           (when (%system-name-p name)
             (error "~S is a function of the system's, and cannot be taken away" name))
           (%fmakunbound symbol)))
    name))

;; (compile 'name) makes the function of that name a compiled one, and
;; (compile 'name definition) gives the name the definition, compiled;
;; either gives the name, which is a symbol or (SETF symbol).
;; (compile nil definition) gives the function. Two more values say
;; whether anything warned while the compiler worked, and whether anything
;; warned that was no STYLE-WARNING, as COMPILE-FILE's do (%WARNINGS-OF,
;; below).
(defun compile (name &optional definition)
  (let ((symbol (%function-symbol name)))
    (if (and name (null symbol))
        (%type-error name '(or symbol (cons (eql setf) (cons symbol null)))
                     "COMPILE takes the name of a function, a symbol or (SETF symbol), and ~S is not one" name))
    (%warnings-of (lambda ()
                    (cond ((null name) (%compiled definition nil))
                          (t (%set-symbol-function symbol (%compiled (or definition (%function-of symbol)) name))
                             name))))))

;; The instructions of a function, written out: of a compiled function, or
;; of what a function, the function of a name or a LAMBDA form is when it
;; is compiled, which leaves the function itself as it was.
(defun disassemble (function)
  (let* ((symbol (and function (not (functionp function)) (%function-symbol function)))
         (function (if symbol (%function-of symbol) function)))
    (funcall (cadr %compiler)
             (%compiled function (if (functionp function) (nth-value 2 (function-lambda-expression function)))))
    nil))

;; The values of a form, and how long it took to evaluate, to a hundredth
;; of a second, which is how often the clock ticks.
(defmacro time (form)
  (let ((start (gensym)))
    `(let ((,start (get-internal-real-time)))
       (multiple-value-prog1 ,form
         (fresh-line *trace-output*)
         (format *trace-output* "~D milliseconds~%"
                 (* (floor 1000 internal-time-units-per-second) (- (get-internal-real-time) ,start)))))))

;;; TRACE and UNTRACE
;;;
;;; (trace name...) shows the calls of the functions of those names as
;;; they happen: a line on *TRACE-OUTPUT* when one is called, with its
;;; arguments, and a line when it comes back, with its values. Each line
;;; begins with how deep the call lies among the traced calls that are
;;; under way. (untrace name...) stops that, and (untrace) stops it for
;;; every name. (trace) gives the names that are traced.
;;;
;;; A traced name has another function: one that writes the two lines
;;; around a call of the function that the name had, which UNTRACE gives
;;; back to it. A call goes through the name each time, so the calls that
;;; were compiled before the TRACE are shown too. When the function
;;; carries a structure, as a generic function does (lisp/clos.lisp), the
;;; function that watches it carries the same one: DEFMETHOD and its kin
;;; still find the generic function under the name, and its new methods
;;; are traced with it. A DEFUN of a traced name gives the name a new
;;; function, and the trace goes on: the form that the compiler makes of
;;; a DEFUN calls %RETRACED, which puts a watcher around the new function
;;; (issue #577). A function that the name gets in another way, with (SETF
;;; FDEFINITION) for one, ends the trace.
;;;
;;; %TRACED is the list of (name function watcher) for the names that are
;;; traced, in the order of their TRACEs. A function of the system's is
;;; not traced: the lines are written with such functions.
(defvar %traced nil)
(defvar %trace-depth 0)   ; how many traced calls are under way where a call is made
(defvar %trace-writing nil) ; true while a line is written: a traced function that is called for that runs unseen

(defun %trace-line (depth name things back)
  (let ((out *trace-output*))
    (fresh-line out)
    (dotimes (i (1+ depth))
      (write-string "  " out))
    (prin1 depth out)
    (write-string ": " out)
    (cond (back
           (prin1 name out)
           (write-string " returned" out)
           (dolist (value things)
             (write-char #\Space out)
             (prin1 value out)))
          (t (prin1 (cons name things) out)))
    (terpri out)))

(defun %watcher (name function)
  (let ((watcher (lambda (&rest arguments)
                   (if %trace-writing
                       (apply function arguments)
                       (let ((depth %trace-depth))
                         (let ((%trace-writing t))
                           (%trace-line depth name arguments nil))
                         (let ((values (let ((%trace-depth (1+ depth)))
                                         (multiple-value-list (apply function arguments)))))
                           (let ((%trace-writing t))
                             (%trace-line depth name values t))
                           (values-list values)))))))
    (if (%function-structure function)
        (%set-function-structure watcher (%function-structure function))
        watcher)))

;; The names that are traced now. A name that has got another function
;; since its TRACE, or none, is no longer among them.
(defun %traced-names ()
  (setq %traced (remove-if-not (lambda (entry)
                                 (and (fboundp (car entry)) (eq (fdefinition (car entry)) (caddr entry))))
                               %traced))
  (mapcar #'car %traced))

;; A trace cannot show two kinds of function (issue #576). The machine has
;; an instruction for some, the commonest ones (lisp/compiler.lisp names
;; them, under the property `instruction`): the compiler writes their calls
;; in line, so a watcher in the name would see only the calls that were not
;; compiled. And the watcher of a trace calls a few functions itself: a
;; trace of one of those would call itself without end. MAPCAR and the
;; functions of the system that are neither can be traced.
(defvar %trace-watcher-functions '(apply values-list fresh-line write-string write-char terpri prin1))

(defun %trace-instruction-p (name)
  (and (symbolp name)
       (let ((package (find-package "CLARA.COMPILER")))
         (and package
              (let ((indicator (find-symbol "INSTRUCTION" package)))
                (and indicator (get name indicator) t))))))

(defun %trace (name)
  (let ((symbol (and name (%function-symbol name))))
    (cond ((null symbol)
           (error "TRACE takes the name of a function, a symbol or (SETF symbol), and ~S is not one" name))
          ((member name (%traced-names) :test #'equal))
          ;; FDEFINITION says so when the name has no function.
          ((not (functionp (fdefinition name)))
           (error "TRACE shows the calls of a function, and ~S is a macro or a special operator" name))
          ((%trace-instruction-p name)
           (error "~S is an instruction of the machine, and a trace would miss each call that the compiler wrote in line" name))
          ((member name %trace-watcher-functions)
           (error "~S is a function that a trace itself calls, and a trace of it would have no end" name))
          (t (let* ((function (fdefinition name)) (watcher (%watcher name function)))
               (%set-fdefinition name watcher)
               (setq %traced (append %traced (list (list name function watcher)))))))
    name))

;; A DEFUN gave NAME a function (C-DEFUN, lisp/compiler.lisp). When the
;; name is traced, the new function gets a watcher, and the entry of the
;; name has the two from now on. The name comes back, which is the value
;; of the DEFUN.
(defun %retraced (name)
  (when %traced
    (let ((entry (assoc name %traced :test #'equal)))
      (when (and entry (fboundp name) (not (eq (fdefinition name) (caddr entry))))
        (let* ((function (fdefinition name)) (watcher (%watcher name function)))
          (%set-fdefinition name watcher)
          (rplaca (cdr entry) function)
          (rplaca (cddr entry) watcher)))))
  name)

(defun %untrace (name)
  (let ((entry (assoc name %traced :test #'equal)))
    (when entry
      (if (and (fboundp name) (eq (fdefinition name) (caddr entry)))
          (%set-fdefinition name (cadr entry)))
      (setq %traced (remove entry %traced :test #'eq)))
    name))

(defmacro trace (&rest names)
  (if names
      `(mapcar #'%trace ',names)
      '(%traced-names)))

(defmacro untrace (&rest names)
  (if names
      `(progn (mapc #'%untrace ',names) t)
      '(progn (mapc #'%untrace (%traced-names)) t)))

;; STEP evaluates its form and gives the values of the form. The standard
;; leaves to each system what a person sees on the way: here the form
;; runs to its end with no stop, as SBCL's does for code that was not
;; compiled for its stepper. The debugger is where a form can be looked
;; into (lisp/system.lisp).
(defmacro step (form)
  `(let () ,form))

;; SPECIAL-OPERATOR-P is true of the standard's twenty-five special
;; operators and of no other name. Twenty-three of them are special
;; operators here; PROGV and LOAD-TIME-VALUE are macros, which the standard
;; allows, and are true by their names. A name that is a special operator
;; here and a macro to the standard, DEFUN for one, answers to
;; MACRO-FUNCTION and is not true. Neither is DECLARE, which the evaluator
;; has a row for and the standard no operator.
(defun special-operator-p (symbol)
  (cond ((not (symbolp symbol))
         (%type-error symbol 'symbol "SPECIAL-OPERATOR-P takes a symbol, and ~S is not one" symbol))
        ((eq symbol 'progv) t)
        ((eq symbol 'load-time-value) t)
        ((eq symbol 'declare) nil)
        ((not (fboundp symbol)) nil)
        ((macro-function symbol) nil)
        ((functionp (symbol-function symbol)) nil)
        (t t)))

;; (load-time-value form) is the value that the form had when the code
;; around it was made: the form is evaluated once, where no variable of
;; the code is in sight, and its value stands in the code from then on.
(defmacro load-time-value (form &optional read-only-p)
  (declare (ignore read-only-p))
  (list 'quote (eval form)))

;;; Handlers and restarts
;;;
;;; HANDLER-CASE leaves the form in which a condition was signalled and
;;; then runs a clause. HANDLER-BIND binds functions to types of condition
;;; for as long as its forms run, and such a function is called where the
;;; condition was signalled, with the condition, before anything is left.
;;; It declines by returning, and the next handler is asked. Or it leaves:
;;; with a RETURN-FROM or a THROW of its own, or for a place that the
;;; program which signalled has offered for the purpose, a restart.
;;;
;;; A restart is a name and a function, in force while the forms of a
;;; RESTART-CASE or a RESTART-BIND run. A handler finds one by its name
;;; (FIND-RESTART, COMPUTE-RESTARTS) and calls it (INVOKE-RESTART); ABORT,
;;; CONTINUE, MUFFLE-WARNING, USE-VALUE and STORE-VALUE do both for the
;;; restarts of those names. So what can be done about a failure is said
;;; where it happens, and which of it is done is decided where somebody
;;; knows: WARN offers MUFFLE-WARNING, CERROR and ASSERT offer CONTINUE,
;;; CHECK-TYPE offers STORE-VALUE (lisp/clos.lisp), and a REPL offers
;;; ABORT around every form (lisp/repl.lisp).
;;;
;;; The substrate looks at two variables of this part (kernel/lisp/eval.c,
;;; which says what an item of the first is): %*HANDLERS*, what HANDLER-BIND
;;; bound, and %*RESTARTS*, the restarts in force, the innermost first.

(defvar %*handlers* nil)
(defvar %*restarts* nil)
(defvar %*associated* nil) ; what WITH-CONDITION-RESTARTS said: each (condition . restarts), the innermost first
(defvar *debugger-hook* nil)

;; What HANDLER-BIND binds for one type: the type and the function. The
;; substrate knows a type of condition by its name. For any other type a
;; function stands in that declines unless the condition is of the type.
(defun %handler (type function)
  (if (and (symbolp type) (or (eq type t) (get type '%condition)))
      (cons type function)
      (cons t (lambda (condition) (if (typep condition type) (funcall function condition))))))

(defmacro handler-bind (bindings &body body)
  (dolist (binding bindings)
    (unless (and (consp binding) (consp (cdr binding)) (null (cddr binding)))
      (error "HANDLER-BIND has ~S where a type and a function belong" binding)))
  (if bindings
      `(let ((%*handlers* (cons (list (%handler-depth)
                                      ,@(mapcar (lambda (binding) `(%handler ',(car binding) ,(cadr binding)))
                                                bindings))
                                %*handlers*)))
         ,@body)
      `(progn ,@body)))

;; Is a condition of the one type a condition of the other too? As the
;; substrate asks, by the parents that DEFINE-CONDITION names.
(defun %of-type (type of)
  (or (eq type of)
      (eq of t)
      (some (lambda (parent) (%of-type parent of)) (car (get type '%condition)))))

;;; READ: the next form of a stream
;;;
;;; The reader reads a text that is all there (kernel/lisp/read.c), and is
;;; handed its characters anew at every call. So READ hands it a part of
;;; the stream's text, as a string of its own: some hundred characters, and
;;; on to the end of the line that they stop in, since a part that ends
;;; with a line ends no name and no number early. Where the reader refuses
;;; a text, the line and the column that it names are counted from where
;;; this form began to be read. When the form goes on behind the part, the next
;;; part is twice as long. The reader says so in two ways: the text stops
;;; short, or the form was read up to the part's last character, which is
;;; the new line that the part ends with and belongs to a form only behind
;;; a backslash. When the text itself stops short, a stream that gives
;;; lines is asked for the next line, and one that has no more to give is
;;; at its end in the middle of a form, which is END-OF-FILE whatever
;;; EOF-ERROR-P says. Nothing of a form is evaluated before the form is all
;;; there (#., kernel/lisp/read.c).
;;;
;;; A form that cannot be read is passed over, so that whoever reads on
;;; reads what comes behind it.

;; Where the part of a text ends that begins at AT and has SIZE characters
;; or more: behind the end of the line that those stop in, or at END.
(defun %text-part-end (text at end size)
  (let ((to (+ at size)))
    (loop
      (when (>= to end)
        (return end))
      (when (char= (char text to) #\Newline)
        (return (1+ to)))
      (setq to (1+ to)))))

;; The form that begins the text of a stream could not be read. The text
;; goes on behind the form, where a reader that makes nothing of a form
;; finds its end (*READ-SUPPRESS*), and behind its first character when
;; that reader cannot say either.
(defun %pass-over (stream)
  (let ((at (%stream-at stream)) (end (%text-end stream)))
    (when (< at end)
      (let ((behind (handler-case (let ((*read-suppress* t))
                                    (nth-value 1 (%read-from-string (subseq (%stream-text stream) at end) 0 nil nil nil)))
                      (error () nil))))
        (%read-to stream (if behind (+ at behind) (1+ at)))))))

;; A stream that ends in the middle of a form: END-OF-FILE, which says
;; what the text ends in, in the reader's words.
(defun %stops-short (stream)
  (let ((text (%stream-text stream)) (at (%stream-at stream)) (end (%text-end stream)))
    (%read-to stream end)
    (error (%make-condition 'end-of-file
                            (handler-case (progn (%read-from-string (subseq text at end) 0 nil nil t)
                                                 "the stream ends in the middle of a form")
                              (error (condition) (princ-to-string condition)))
                            (list 'stream stream)))))

;; The reader in C has come to a macro character whose function Lisp has
;; (read_by_lisp in kernel/lisp/read.c). STRING holds the text that it
;; reads, from FROM, where the character stands, to END, and the reader
;; has read up to AT. The function reads on from a stream that stands
;; there: FUNCTION with the stream and CHAR, or with the stream, SUB and
;; NUMBER when CHAR is a dispatching one. The answer is where the stream
;; stands afterwards, and behind that the value when the function gave one:
;; (place) or (place value). :SHORT when the function came to the end of
;; the stream and that was an error: the text may go on, and whoever has
;; more of it comes back with all of it. So a function may be called more
;; than once for one place in a text, which the standard lets a reader do
;; (CLHS 2.1.4.4). The stream is one of this function's making, and not the
;; one that READ was called with: that one has the same characters to
;; give, and is moved on when the form is read.
;; LABELS and BACKQUOTES come from the reader around the character (issue
;; #611). They stand in CLARA::%READING-FOR-MACRO, a list (stream labels
;; backquotes) for this read, which %READ finds by the stream and carries
;; from one read of the stream to the next, naming in it the labels that it
;; reads. The answer gives those labels back (read_by_lisp).
(defun %reader-macro (function char string from at end suppress sub number labels backquotes)
  (let* ((stream (make-string-input-stream string from end))
         (context (list stream labels backquotes)))
    (setf (%stream-at stream) at)
    (progv '(clara::%reading-for-macro) (list context)
      (block nil
        (handler-bind ((end-of-file (lambda (condition)
                                      (if (eq (stream-error-stream condition) stream)
                                          (return :short)))))
          (let* ((*read-suppress* suppress)
                 (values (multiple-value-list (if sub
                                                  (funcall function stream sub number)
                                                  (funcall function stream char)))))
            (list* (%stream-at stream) (second context) (if values (list (car values))))))))))

;; PRESERVE leaves the blank behind the form to be read, which READ takes
;; along. PREFIX is for the function of a standard macro character that a
;; program calls itself (%READ-AS): the characters that were read from the
;; stream already, which the form begins with.
(defun %read (stream eof-error-p eof-value preserve &optional prefix)
  ;; When this stream is the one a macro character's function reads on
  ;; (%READER-MACRO), CONTEXT carries the labels and the backquotes of the
  ;; form around the character to each read, and keeps the labels that the
  ;; read names (issue #611). Any other read finds no context for its stream.
  (let* ((stream (%input stream)) (size 512)
         (context (and (boundp 'clara::%reading-for-macro)
                       (let ((c (symbol-value 'clara::%reading-for-macro)))
                         (and (consp c) (eq (car c) stream) c)))))
    (loop
      (%whole-line stream)
      (let ((text (%stream-text stream)) (at (%stream-at stream)) (end (%text-end stream)))
        (if (= at end)
            (unless (%more-lines stream)
              (return (%at-end stream eof-error-p eof-value)))
            (let* ((to (%text-part-end text at end size))
                   (chunk (if prefix (%string-append prefix (subseq text at to)) (subseq text at to))))
              (multiple-value-bind (form position labels)
                  (handler-bind ((error (lambda (condition)
                                          (declare (ignore condition))
                                          (unless prefix
                                            (%pass-over stream)))))
                    (if context
                        (%read-from-string chunk 0 nil nil nil :short stream (second context) (third context))
                        (%read-from-string chunk 0 nil nil nil :short stream)))
                (if (and prefix (integerp position))
                    (setq position (- position (length prefix))))
                (cond ((eq position :short)
                       (cond ((< to end) (setq size (* 2 (- to at))))
                             ((%more-lines stream))
                             (t (%stops-short stream))))
                      ((null position)
                       ;; Blanks and comments were all that the part held.
                       (%read-to stream to))
                      ((and (= (+ at position) to) (< to end))
                       (setq size (* 2 (- to at))))
                      (t
                       (when context (rplaca (cdr context) labels))
                       (let ((behind (+ at position)))
                         (%read-to stream
                                   (if (and (not preserve) (< behind end) (%whitespace-p (char text behind)))
                                       (1+ behind)
                                       behind)))
                       (return form))))))))))

(defun read (&optional stream (eof-error-p t) eof-value recursive-p)
  (declare (ignore recursive-p))
  (%read stream eof-error-p eof-value nil))

(defun read-preserving-whitespace (&optional stream (eof-error-p t) eof-value recursive-p)
  (declare (ignore recursive-p))
  (%read stream eof-error-p eof-value t))

;; Past a comment between #| and |#, whose first two characters are read
;; already. Such comments can hold one another.
(defun %pass-comment (stream)
  (let ((open 1) (last nil))
    (loop
      (let ((c (read-char stream)))
        (cond ((and (eql last #\|) (char= c #\#))
               (setq open (1- open) c nil)
               (if (= open 0) (return)))
              ((and (eql last #\#) (char= c #\|))
               (setq open (1+ open) c nil)))
        (setq last c)))))

;; The standard macro character whose work CHARACTER does under the
;; readtable in *READTABLE*, the character itself where the readtable says
;; nothing of it, or NIL.
(defun %does-the-work-of (character)
  (let ((entry (and (readtablep *readtable*) (%syntax-entry *readtable* character))))
    (cond ((null entry) character)
          ((characterp entry) entry)
          ((consp entry) (and (characterp (car entry)) (car entry)))
          ((svref entry 2) #\#))))

;; The forms up to CHAR, as a list: (READ-DELIMITED-LIST #\]) reads
;; "1 2 3 ]" as (1 2 3). CHAR ends the list where a form could begin:
;; after a blank, or after a character that ends a name, as a closing
;; parenthesis does. A comment counts as a blank there, of a line or
;; between #| and |#, and so does what a macro character of the program's
;; reads when its function gives no value: that function is called here,
;; since READ would go on to the next form and find CHAR in its way. The
;; stream ending first is an END-OF-FILE.
(defun read-delimited-list (char &optional stream recursive-p)
  (declare (ignore recursive-p))
  (unless (characterp char)
    (%type-error char 'character "READ-DELIMITED-LIST reads up to a character, and ~S is not one" char))
  (let ((forms nil))
    (loop
      (let* ((next (peek-char t stream))
             (work (%does-the-work-of next))
             (entry (and (readtablep *readtable*) (%syntax-entry *readtable* next))))
        (cond ((char= next char)
               (read-char stream)
               (return (reverse forms)))
              ((eql work #\;) (read-line stream))
              ((and (eql work #\#) (progn (read-char stream) (eql (peek-char nil stream nil nil) #\|)))
               (read-char stream)
               (%pass-comment stream))
              ((and (consp entry) (not (characterp (car entry))))
               (let ((values (multiple-value-list (funcall (car entry) stream (read-char stream)))))
                 (if values
                     (setq forms (cons (car values) forms)))))
              (t (if (eql work #\#) (unread-char next stream))
                 (setq forms (cons (read-preserving-whitespace stream t nil t) forms))))))))

;; A restart: its name; what it says for itself, a string, a function of a
;; stream, or NIL for its name; its function; the function that asks for
;; the arguments of that one, for INVOKE-RESTART-INTERACTIVELY; and the
;; function of a condition that says whether the restart is for that one.
;; The printer knows the first two by their places (kernel/lisp/print.c).
(defstruct (restart (:conc-name %restart-) (:constructor %make-restart (name report function interactive test))
                    (:predicate %restart-p) (:copier nil))
  (name nil :read-only t) (report nil :read-only t) (function nil :read-only t)
  (interactive nil :read-only t) (test nil :read-only t))

(defun restart-name (restart)
  (%restart-name restart))

;; What a restart says for itself, which is how it is written for a person:
;; the printer asks for it when that is no string (kernel/lisp/builtin.c).
(defun %restart-text (restart)
  (let ((report (%restart-report restart)))
    (cond ((stringp report) report)
          (report (with-output-to-string (stream) (funcall report stream)))
          ((%restart-name restart) (princ-to-string (%restart-name restart)))
          (t (prin1-to-string restart)))))

;; The restarts of a list are for one condition while the forms run:
;; whoever asks for the restarts of another condition is not shown them.
(defmacro with-condition-restarts (condition restarts &body body)
  `(let ((%*associated* (cons (cons ,condition ,restarts) %*associated*)))
     ,@body))

;; Is a restart for a condition? With no condition every restart is. With
;; one, a restart that was said to be for other conditions and not for
;; this one is not. And the restart's own test has the last word, with
;; the condition, or with NIL when there is none.
(defun %restart-for-p (restart condition)
  (and (or (null condition)
           (let ((own nil) (another nil))
             (dolist (pair %*associated*)
               (when (member restart (cdr pair))
                 (if (eq (car pair) condition) (setq own t) (setq another t))))
             (or own (not another))))
       (or (null (%restart-test restart))
           (funcall (%restart-test restart) condition))))

;; The innermost restart that IDENTIFIER stands for, a restart or the name
;; of one, among those that are for the condition.
(defun find-restart (identifier &optional condition)
  (dolist (restart %*restarts*)
    (when (and (if (%restart-p identifier)
                   (eq restart identifier)
                   (and identifier (eq (%restart-name restart) identifier)))
               (%restart-for-p restart condition))
      (return restart))))

(defun compute-restarts (&optional condition)
  (remove-if-not (lambda (restart) (%restart-for-p restart condition)) %*restarts*))

(defun %control-error (control &rest arguments)
  (error (%make-condition 'control-error (%plainly (apply #'format nil control arguments)) nil)))

;; The restart to invoke: one that is given as itself has only to be in
;; force still, and a name stands for what FIND-RESTART finds.
(defun %restart-in-force (identifier)
  (or (if (%restart-p identifier)
          (car (member identifier %*restarts*))
          (find-restart identifier))
      (%control-error "~S is not a restart that is in force, nor the name of one" identifier)))

(defun invoke-restart (restart &rest arguments)
  (apply (%restart-function (%restart-in-force restart)) arguments))

(defun invoke-restart-interactively (restart)
  (let* ((restart (%restart-in-force restart)) (ask (%restart-interactive restart)))
    (apply (%restart-function restart) (if ask (funcall ask)))))

(defmacro restart-bind (bindings &body body)
  `(let ((%*restarts*
           (list* ,@(mapcar (lambda (binding)
                              (let ((options (cddr binding)))
                                (do ((rest options (cddr rest))) ((null rest))
                                  (unless (member (car rest) '(:report-function :interactive-function :test-function))
                                    (error "RESTART-BIND with ~S, which is not something to say of a restart"
                                           (car rest))))
                                `(%make-restart ',(car binding) ,(getf options :report-function) ,(cadr binding)
                                                ,(getf options :interactive-function)
                                                ,(getf options :test-function))))
                            bindings)
                    %*restarts*)))
     ,@body))

;; The form of a RESTART-CASE when it signals: (signal ...), (error ...),
;; (cerror ...) or (warn ...), written out or what a macro call comes to.
;; The condition is made first, so that the restarts can be said to be for
;; that one and no other.
(defun %restartable (form restarts environment)
  (let* ((signals (macroexpand form environment))
         (name (if (consp signals) (car signals)))
         (cerror (eq name 'cerror))
         (operands (if (member name '(signal error cerror warn)) (if cerror (cddr signals) (cdr signals)))))
    (if operands
        (let ((names (mapcar (lambda (operand) (declare (ignore operand)) (gensym)) operands))
              (control (gensym)) (condition (gensym)))
          `(let* (,@(if cerror `((,control ,(cadr signals))))
                  ,@(mapcar #'list names operands)
                  (,condition ,(if cerror
                                   `(%cerror-condition ,(car names) (list ,@(cdr names)))
                                   `(%condition ',(case name
                                                    (signal 'simple-condition)
                                                    (warn 'simple-warning)
                                                    (t 'simple-error))
                                                ,@names))))
             (with-condition-restarts ,condition ,restarts
               ,(if cerror
                    `(cerror ,control ,condition ,@(cdr names))
                    `(,name ,condition)))))
        form)))

;; (restart-case form (name lambda-list [:report r] [:interactive f]
;; [:test f] form...)...): the values of the form, unless one of the
;; restarts is invoked meanwhile. Then control leaves the form for that
;; clause, and the values are those of its forms, with the arguments that
;; the restart was invoked with.
(defmacro restart-case (form &rest clauses &environment environment)
  (let ((block (gensym)) (arguments (gensym)) (restarts (gensym)) (made nil) (taken nil))
    (dolist (clause clauses)
      (let ((rest (cddr clause)) (tag (gensym)) (report nil) (interactive nil) (test nil))
        (loop
          (case (car rest)
            (:report (setq report (if (stringp (cadr rest)) (cadr rest) `(function ,(cadr rest)))))
            (:interactive (setq interactive `(function ,(cadr rest))))
            (:test (setq test `(function ,(cadr rest))))
            (t (return)))
          (setq rest (cddr rest)))
        (push `(%make-restart ',(car clause) ,report (lambda (&rest given) (setq ,arguments given) (go ,tag))
                              ,interactive ,test)
              made)
        (push `(return-from ,block (apply (lambda ,(cadr clause) ,@rest) ,arguments)) taken)
        (push tag taken)))
    (if clauses
        `(block ,block
           (let ((,arguments nil))
             (tagbody
               (let* ((,restarts (list ,@(reverse made)))
                      (%*restarts* (append ,restarts %*restarts*)))
                 (return-from ,block ,(%restartable form restarts environment)))
               ,@taken)))
        form)))

(defmacro with-simple-restart ((name control &rest arguments) &body body)
  `(restart-case ,(if (cdr body) `(progn ,@body) (car body))
     (,name () :report (lambda (stream) (format stream ,control ,@arguments)) (values nil t))))

;; The restarts that Common Lisp names, each by a function: the innermost
;; one of the name is invoked. ABORT and MUFFLE-WARNING are for restarts
;; that have to be there; the other three do nothing when there is none.
(defun abort (&optional condition)
  (invoke-restart (or (find-restart 'abort condition)
                      (%control-error "ABORT finds no restart of its name in force")))
  (%control-error "the restart ABORT came back, which ABORT never does"))

(defun muffle-warning (&optional condition)
  (invoke-restart (or (find-restart 'muffle-warning condition)
                      (%control-error "MUFFLE-WARNING finds no restart of its name in force"))))

(defun continue (&optional condition)
  (let ((restart (find-restart 'continue condition)))
    (if restart (invoke-restart restart))))

(defun store-value (value &optional condition)
  (let ((restart (find-restart 'store-value condition)))
    (if restart (invoke-restart restart value))))

(defun use-value (value &optional condition)
  (let ((restart (find-restart 'use-value condition)))
    (if restart (invoke-restart restart value))))

;; What ECASE, CCASE, ETYPECASE and CTYPECASE say of a value that none of
;; their clauses is for: a TYPE-ERROR. The type that was expected is the
;; one that the clauses take between them, (MEMBER key...) or (OR
;; type...).
(defun %no-clause (value form kind items)
  (let ((what (if (eq kind 'member) "keys" "types")))
    (%make-condition 'type-error
                     (%plainly (if items
                                   (format nil "~S fell through ~A form, whose ~A are ~S" value form what items)
                                   (format nil "~S fell through ~A form, which has no ~A" value form what)))
                     (list 'datum value 'expected-type (cons kind items)))))

;; What the restart STORE-VALUE of a place asks for when it is invoked
;; without a value, which the debugger does: a form on the terminal, whose
;; value it is to be.
(defun %value-from-terminal ()
  (fresh-line *query-io*)
  (write-string "Type a form to be evaluated: " *query-io*)
  (list (eval (read-from-string (read-line *query-io*)))))

;; The error of a CCASE or a CTYPECASE, with the restart STORE-VALUE: what
;; the restart is invoked with comes back, for the form to store in its
;; place before it goes through its clauses again.
(defun %no-clause-for (place value form kind items)
  (restart-case (error (%no-clause value form kind items))
    (store-value (new)
      :report (lambda (stream) (format stream "Store another value in ~S." place))
      :interactive %value-from-terminal
      new)))

;; The debugger is Lisp that is loaded after this file (lisp/repl.lisp),
;; and it says that it is there with CLARA:PROVIDE-DEBUGGER, which it gives
;; its function: that is called with the condition, lets somebody look at
;; what happened and choose a restart, and returns only when it is not for
;; this thread or nobody answers it. What stands in for a debugger then,
;; and where there is none, is the restart ABORT that a REPL offers
;; around every form: the condition is said on the terminal, as a REPL
;; says an error, and the form is given up. Anywhere else the condition
;; goes to the top level of its thread as one that nothing handled.
(defvar %debugger nil)

(defun %give-up (what condition)
  (let ((debugger %debugger))
    (when debugger
      (funcall debugger condition)))
  (let ((restart (find-restart 'abort condition)))
    (when restart
      (fresh-line *debug-io*)
      (format *debug-io* "~A: ~A" what condition)
      (invoke-restart restart)))
  (%unhandled condition))

;; Where an error ends up that no handler took (kernel/lisp/eval.c), and
;; what a program calls for a condition that it cannot go on from. The
;; function in *DEBUGGER-HOOK* is asked first, with the condition and
;; itself, and with the variable NIL meanwhile; it leaves, or it returns
;; and the condition is the debugger's, which gives it up when it returns
;; too.
(defun invoke-debugger (condition)
  (let ((hook *debugger-hook*))
    (when hook
      (let ((*debugger-hook* nil))
        (funcall hook condition hook))))
  (%give-up "error" condition))

;; (break "now at ~A" place) stops a program where it stands, and no
;; handler is asked, nor the function in *DEBUGGER-HOOK*: for whoever is
;; looking for a mistake. CONTINUE is offered, which the debugger lets
;; somebody choose, and the program goes on behind the BREAK then.
(defun break (&optional (control "BREAK was called") &rest arguments)
  (restart-case (%give-up "break" (apply #'%condition 'simple-condition control arguments))
    (continue () :report "Return from BREAK." nil)))

;; *BREAK-ON-SIGNALS* is a type, and NIL is the type of nothing. A
;; condition of that type stops the program as BREAK does, before any
;; handler is asked, whoever signals it: SIGNAL, ERROR, WARN, or the
;; substrate, which calls this with every condition while the variable is
;; not NIL (lisp_signal, kernel/lisp/eval.c). CONTINUE goes on to the
;; handlers. The variable is NIL meanwhile, so what the debugger signals
;; for itself stops nothing.
(defvar *break-on-signals* nil)

(defun %break-on-signal (condition)
  (let ((type *break-on-signals*) (*break-on-signals* nil))
    (when (if (and (symbolp type) (or (eq type t) (get type '%condition)))
              (%of-type (%condition-type condition) type)
              (typep condition type))
      (break "*BREAK-ON-SIGNALS* is ~S, and a condition of that type was signalled: ~A" type condition))))

;; An error that a program can go on from: CONTINUE is offered with it,
;; and says for itself what FORMAT makes of the first string and the
;; arguments, which a condition that is given as it is leaves to it. NIL
;; when the restart was invoked.
(defun %cerror-condition (datum arguments)
  (if (get (%type-of datum) '%condition) datum (apply #'%condition 'simple-error datum arguments)))

(defun cerror (continue-control datum &rest arguments)
  (restart-case (error (%cerror-condition datum arguments))
    (continue () :report (lambda (stream) (apply #'format stream continue-control arguments)) nil)))

;; With no handler for it, a warning is written down, on *ERROR-OUTPUT*,
;; and the program goes on. A handler that wants it neither written nor in
;; the way invokes MUFFLE-WARNING.
(defun warn (datum &rest arguments)
  ;; a condition comes alone: one with arguments after it is a TYPE-ERROR, as the standard has it for WARN
  (if (and arguments (get (%type-of datum) '%condition))
      (error (%make-condition 'type-error
                              (%plainly (format nil "WARN got the condition ~S and the arguments ~S after it: a condition comes alone"
                                                datum arguments))
                              (list 'datum arguments 'expected-type 'null))))
  (let ((condition (apply #'%condition 'simple-warning datum arguments)))
    (unless (%of-type (%condition-type condition) 'warning)
      (error (%make-condition 'type-error
                              (%plainly (format nil "WARN wants a warning, and ~S is a condition of another type"
                                                condition))
                              (list 'datum condition 'expected-type 'warning))))
    (restart-case (signal condition)
      (muffle-warning () :report "Skip the warning." (return-from warn nil)))
    (let ((stream (%output *error-output*)))
      (fresh-line stream)
      (write-string "warning: " stream)
      (princ condition stream)
      (terpri stream))
    nil))

;;; Name conflicts
;;;
;;; IMPORT, USE-PACKAGE, UNINTERN and EXPORT refuse to give a package two
;;; symbols of one name: the substrate signals a CLARA:NAME-CONFLICT, which is a
;;; PACKAGE-ERROR (kernel/lisp/builtin.c). The standard asks that such an
;;; error can be corrected where it is signalled (issue #532). The
;;; restart CLARA:RESOLVE-CONFLICT takes the symbol to keep, and the
;;; debugger asks for it on the terminal. The symbol becomes the
;;; package's own and hides every other symbol of its name there, as
;;; SHADOWING-IMPORT has it, and the function goes on. For IMPORT, to keep
;;; the symbol that the package has is to leave the other one out. The
;;; four are the functions in C up to here, for the packages that this
;;; file makes before RESTART-CASE is defined.
;; The restart is for a name conflict, and for whoever asks about no
;; condition at all.
(defun %conflict-p (condition)
  (or (null condition) (%of-type (%condition-type condition) 'clara::name-conflict)))

(defun import (symbols &optional (package *package*))
  (dolist (symbol (if (listp symbols) symbols (list symbols)) t)
    (restart-case (%import (list symbol) package)
      (clara::resolve-conflict (kept)
        :report "Keep one of the two symbols: give the symbol to keep."
        :interactive %value-from-terminal
        :test %conflict-p
        (if (eq kept symbol)
            (shadowing-import (list symbol) package))))))

;; After the symbol to keep is the package's own, the package is used
;; again: the next name that two symbols have is the next conflict.
(defun use-package (packages &optional (package *package*))
  (dolist (used (if (listp packages) packages (list packages)) t)
    (loop
      (restart-case (return (%use-package used package))
        (clara::resolve-conflict (kept)
          :report "Keep one of the two symbols: give the symbol to keep."
          :interactive %value-from-terminal
          :test %conflict-p
          (shadowing-import (list kept) package))))))

;; The symbol to keep takes the place of the one that leaves. To keep the
;; one that was to leave is to leave the package as it is.
(defun unintern (symbol &optional (package *package*))
  (restart-case (%unintern symbol package)
    (clara::resolve-conflict (kept)
      :report "Keep one of the two symbols: give the symbol to keep."
      :interactive %value-from-terminal
      :test %conflict-p
      (unless (eq kept symbol)
        (shadowing-import (list kept) package)
        t))))

;; EXPORT finds its conflict in a package that uses the package, and the
;; condition has that package (issue #534). The symbol to keep becomes
;; that package's own and hides the other one there. Then the symbols
;; are exported again: one that is external by now is passed over, and
;; the next name that two symbols have is the next conflict.
(defun export (symbols &optional (package *package*))
  (let ((where nil))
    (loop
      (restart-case
          (return (handler-bind ((clara::name-conflict
                                   (lambda (condition) (setq where (package-error-package condition)))))
                    (%export symbols package)))
        (clara::resolve-conflict (kept)
          :report "Keep one of the two symbols: give the symbol to keep."
          :interactive %value-from-terminal
          :test %conflict-p
          (shadowing-import (list kept) where))))))

;; A declaration whose name carries no mark (Declarations, above): the
;; evaluator, the compiler and PROCLAIM hand it here. The name of a type
;; gets the mark and nothing is said. Anything else gets a STYLE-WARNING,
;; and its name the mark, so that it is said one time. Before
;; lisp/clos.lisp is loaded nobody knows which names are types, and
;; nothing is said.
(defun %unknown-declaration (declaration)
  (let ((name (if (consp declaration) (car declaration) declaration)))
    (cond ((consp name))
          ((and (symbolp name) (%known-declaration name)))
          ((not (fboundp '%type-name-p)))
          ((and (symbolp name) (%type-name-p name))
           (%mark-declaration name))
          (t
           (if (symbolp name)
               (%mark-declaration name))
           (warn (%make-condition
                  'style-warning
                  (%plainly (format nil "the declaration ~S is none that this system knows, and says nothing here"
                                    declaration))
                  nil))))))

;; (assert test [(place...) [datum argument...]]): NIL when the test is
;; true. When it is not, an error, the one that the datum and the arguments
;; make when they are there, with the restart CONTINUE: whoever invokes it
;; is asked on the terminal for a new value of each place, and the test is
;; made again.
(defun %assert-failed (test places datum &rest arguments)
  (let ((condition (if datum
                       (apply #'%condition 'simple-error datum arguments)
                       (%condition 'simple-error "the assertion ~S failed" test))))
    (restart-case (error condition)
      (continue ()
        :report (lambda (stream)
                  (write-string "Try the assertion again" stream)
                  (when places
                    (write-string ", with new values for" stream)
                    (dolist (place places)
                      (format stream " ~S" place)))
                  (write-string "." stream))
        nil))))

(defun %assert-ask (place value)
  (cond ((y-or-n-p "The value of ~S is ~S.~%Do you want to give it another?" place value)
         (fresh-line *query-io*)
         (write-string "Type a form to be evaluated: " *query-io*)
         (eval (read-from-string (read-line *query-io*))))
        (t value)))

(defmacro assert (test &optional places datum &rest arguments)
  (let ((again (gensym)))
    `(tagbody
       ,again
       (unless ,test
         (%assert-failed ',test ',places ,datum ,@arguments)
         ,@(mapcar (lambda (place) `(setf ,place (%assert-ask ',place ,place))) places)
         (go ,again)))))

(defun room (&optional detail)
  (declare (ignore detail))
  (multiple-value-bind (size free collections) (%room)
    (fresh-line)
    (format t "the heap is ~D KiB long, with ~D KiB of it free, after ~D collections~%"
            size free collections)))

;;; System construction
;;;
;;; COMPILE-FILE makes a compiled file of a source file, and LOAD takes
;;; either. The kernel compiles every form that it evaluates, a loaded
;;; one too (The compiler, above), so a compiled file has no code in it.
;;; It is a text, and it holds what the source means once it is read:
;;;
;;; - Every form as the reader took it while COMPILE-FILE ran, by the
;;;   *PACKAGE* and the *READTABLE* of that moment, with whatever #. made.
;;;   Each symbol is written with its package, so the file means the same
;;;   wherever it is loaded.
;;; - EVAL-WHEN settled, as the standard has it for a file compiler: what
;;;   it asks for at compile time has happened, and what it asks for at
;;;   load time is in the file.
;;; - An object that has no text of its own, an instance of a class or a
;;;   structure, as the form that MAKE-LOAD-FORM gives for it. LOAD makes
;;;   the object by that form, once, before the first form that names it.
;;;   A symbol without a package is made the same way, so it stays one
;;;   symbol throughout the file. A hash table is made that way too, and
;;;   an array that holds objects and is no plain vector: the file has a
;;;   form that makes each one and a form that fills it.
;;; - A cons or a plain vector that a form holds twice, once, with the
;;;   reader's #n= before it and #n# where it comes again. So a list that
;;;   leads back into itself has a text.
;;;
;;; A macro of the system's is expanded when the file is loaded, as in a
;;; source: its form goes into the file as it is written, and means the
;;; same in every version of the system. A macro of a program is expanded
;;; while COMPILE-FILE runs, as the standard asks. At the top level
;;; COMPILE-FILE expands the call itself, and takes what it becomes as a
;;; form at the top level. For a call inside a form, COMPILE-FILE compiles
;;; the form once, hears from *MACROEXPAND-HOOK* what each call becomes,
;;; and writes the form with those calls replaced (%DUMP-EXPANDED). So a
;;; compiled file does not name a macro that is there at compile time
;;; alone. A MACROLET, a SYMBOL-MACROLET or a LOCALLY at the top level
;;; leaves its forms at the top level, and each form goes on inside a
;;; MACROLET, SYMBOL-MACROLET or LOCALLY of its own.

;; While COMPILE-FILE runs, the pathname that it was given, merged with
;; the defaults, and the one name of that file. NIL otherwise.
(defvar *compile-file-pathname* nil)
(defvar *compile-file-truename* nil)

;; What COMPILE-FILE says while it works, when nobody tells it with
;; :VERBOSE and :PRINT: nothing, as both start.
(defvar *compile-verbose* nil)
(defvar *compile-print* nil)

;; The type of a compiled file's name.
(defvar %compiled-type "fasl")

;; (compile-file-pathname "a.lisp") is the pathname of the file that
;; COMPILE-FILE would write for that source: the source's own, with the
;; type of a compiled file. :OUTPUT-FILE names another, and what it leaves
;; out comes from that pathname.
(defun compile-file-pathname (input-file &key (output-file nil named) &allow-other-keys)
  (let ((default (make-pathname :type %compiled-type :defaults (%file-pathname input-file))))
    (if (and named output-file)
        (merge-pathnames (if (%stream-p output-file) (pathname output-file) output-file) default)
        default)))

;; What a compiled file can hold as the printer writes it: numbers,
;; characters, strings, pathnames, symbols that have a package, and the
;; arrays that hold only numbers, characters or bits.
(defun %dump-plain-p (object)
  (or (numberp object) (characterp object) (stringp object) (pathnamep object)
      (and (symbolp object) (symbol-package object) t)
      (and (arrayp object) (not (eq (array-element-type object) t)))))

;; The objects that have no text, each with its number in the file and
;; how far the file has come with it:
;;   :MAKING    the form that makes it is not written yet
;;   :SETTING   it is made, and what its second form names is being made
;;   :WAITING   it is made, and its second form waits for another object
;;   :DONE      both forms are written
(defvar %dump-table nil)

;; The second forms that wait, the first that waited first: each is a list
;; of the object's entry, the form and the entries that it waits for.
(defvar %dump-waiting nil)

;; Calls FUNCTION with every object in a form that has no text. SEEN has
;; the conses and the plain vectors that the walk went through: a list
;; that leads back into itself ends there.
(defun %dump-walk (object function &optional (seen (make-hash-table :test 'eq)))
  (cond ((consp object)
         (loop
           (if (gethash object seen)
               (return))
           (setf (gethash object seen) t)
           (%dump-walk (car object) function seen)
           (setq object (cdr object))
           (unless (consp object)
             (if object
                 (%dump-walk object function seen))
             (return))))
        ((%dump-plain-p object))
        ((simple-vector-p object)
         (unless (gethash object seen)
           (setf (gethash object seen) t)
           (dotimes (i (length object))
             (%dump-walk (aref object i) function seen))))
        (t (funcall function object))))

;; The conses and the plain vectors that the form which is written holds
;; twice, or NIL when it holds none: each with T until it is written, and
;; with the number of its label from then on. And the last number given.
(defvar %dump-labels nil)
(defvar %dump-label 0)

;; Finds those: whatever the walk comes to a second time.
(defun %dump-mark (object seen)
  (loop
    (cond ((not (or (consp object) (simple-vector-p object)))
           (return))
          ((gethash object seen)
           (unless %dump-labels
             (setq %dump-labels (make-hash-table :test 'eq)))
           (setf (gethash object %dump-labels) t)
           (return))
          ((consp object)
           (setf (gethash object seen) t)
           (%dump-mark (car object) seen)
           (setq object (cdr object)))
          (t (setf (gethash object seen) t)
             (dotimes (i (length object))
               (%dump-mark (aref object i) seen))
             (return)))))

;; A form's text in a compiled file, and the end of its line.
(defun %dump-out (form out)
  (let ((%dump-labels nil)
        (%dump-label 0))
    (%dump-mark form (make-hash-table :test 'eq))
    (with-standard-io-syntax
      (let ((*package* (find-package "KEYWORD")))
        (%dump-text form out))))
  (terpri out))

;; Writes the label of a cons or a vector that the form holds twice: #n=
;; the first time, and then the object follows, or #n# when the object
;; is written already, which is true then.
(defun %dump-labelled (object out)
  (let ((label (if %dump-labels (gethash object %dump-labels))))
    (cond ((null label) nil)
          ((eq label t)
           (setq %dump-label (+ %dump-label 1))
           (setf (gethash object %dump-labels) %dump-label)
           (write-char #\# out)
           (prin1 %dump-label out)
           (write-char #\= out)
           nil)
          (t (write-char #\# out)
             (prin1 label out)
             (write-char #\# out)
             t))))

(defun %dump-text (object out)
  (cond ((consp object)
         (unless (%dump-labelled object out)
           (write-char #\( out)
           (loop
             (%dump-text (car object) out)
             (setq object (cdr object))
             (cond ((null object) (return))
                   ((or (atom object) (and %dump-labels (gethash object %dump-labels)))
                    (write-string " . " out)
                    (%dump-text object out)
                    (return))
                   (t (write-char #\Space out))))
           (write-char #\) out)))
        ((%dump-plain-p object) (prin1 object out))
        ((simple-vector-p object)
         (unless (%dump-labelled object out)
           (write-string "#(" out)
           (dotimes (i (length object))
             (if (> i 0) (write-char #\Space out))
             (%dump-text (aref object i) out))
           (write-char #\) out)))
        (t (write-string "#.(COMMON-LISP::%LOADED " out)
           (prin1 (car (gethash object %dump-table)) out)
           (write-char #\) out))))

;; Makes sure that the file makes every object without a text that a form
;; names, before the form itself is written.
(defun %dump-prepare (form out)
  (%dump-walk form (lambda (object)
                     (unless (gethash object %dump-table)
                       (%dump-object object out)))))

;; The two forms for a hash table: one that makes a table with the same
;; test, and one that puts every key in with its value.
(defun %dump-table-forms (table)
  (let ((pairs nil))
    (maphash (lambda (key value)
               (setq pairs (cons key (cons value pairs))))
             table)
    (values `(make-hash-table :test ',(hash-table-test table))
            (if pairs
                `(%load-table ',table ',pairs)))))

;; The two forms for an array that holds objects: one that makes an array
;; of the same dimensions, and one that puts every element in.
(defun %dump-array-forms (array)
  (let ((elements nil))
    (dotimes (i (array-total-size array))
      (setq elements (cons (row-major-aref array i) elements)))
    (values `(make-array ',(array-dimensions array))
            (if elements
                `(%load-array ',array ',(reverse elements))))))

;; An object without a text gets the next number, and the file gets the
;; form that makes it: MAKE-SYMBOL for a symbol without a package, the
;; package of that name for a package, the forms above for a hash table
;; and an array, and for anything else the first form that MAKE-LOAD-FORM
;; gives. The second form, which fills the object in, follows as soon as
;; everything that it names is there.
(defun %dump-object (object out)
  (let ((entry (cons (hash-table-count %dump-table) :making)))
    (setf (gethash object %dump-table) entry)
    (multiple-value-bind (creation initialization)
        (cond ((symbolp object) `(make-symbol ,(symbol-name object)))
              ((packagep object) `(%package ,(package-name object)))
              ((hash-table-p object) (%dump-table-forms object))
              ((arrayp object) (%dump-array-forms object))
              (t (make-load-form object)))
      (%dump-prepare creation out)
      (%dump-out (list '%load-object (car entry) creation) out)
      (rplacd entry :setting)
      (if initialization
          (%dump-prepare initialization out))
      (let ((waits nil))
        (if initialization
            (%dump-walk initialization
                        (lambda (other)
                          (let ((its (gethash other %dump-table)))
                            (if (and (not (eq its entry)) (member (cdr its) '(:making :waiting))
                                     (not (member its waits)))
                                (setq waits (cons its waits)))))))
        (cond (waits
               (rplacd entry :waiting)
               (setq %dump-waiting (append %dump-waiting (list (list entry initialization waits)))))
              (t (if initialization
                     (%dump-out initialization out))
                 (rplacd entry :done)
                 (%dump-waited out nil)))))))

;; Writes the second forms that waited for objects which are all there by
;; now, the first that waited first, and again until none is left that can
;; go. With ALL the rest goes too: forms that wait for each other.
(defun %dump-waited (out all)
  (loop
    (let ((ready (dolist (waiting %dump-waiting (if all (car %dump-waiting)))
                   (if (every (lambda (entry) (eq (cdr entry) :done)) (caddr waiting))
                       (return waiting)))))
      (unless ready
        (return))
      (setq %dump-waiting (remove ready %dump-waiting))
      (%dump-out (cadr ready) out)
      (rplacd (car ready) :done))))

;; A form of the source goes into the compiled file: first whatever it
;; names that has no text, then the form.
(defun %dump-form (form out)
  (%dump-prepare form out)
  (%dump-waited out t)
  (%dump-out form out))

;; The macros that tell the rest of a file something: COMPILE-FILE
;; evaluates a form of theirs as it meets it, as the standard asks, and
;; the form goes into the compiled file as well.
(defvar %compile-time-macros
  '(in-package defpackage defmacro declaim deftype defsetf define-setf-expander define-modify-macro
    define-symbol-macro define-compiler-macro))

;; What a form at the top level becomes once the macros of a program at
;; its head are expanded, by the macros that ENVIRONMENT has in sight,
;; and whether any was. A macro of the system's is never looked into: its
;; form goes into the file as it is written, and means the same in every
;; version.
(defun %top-level-expansion (form environment)
  (let ((expanded nil))
    (loop
      (let ((head (if (consp form) (car form))))
        (if (or (not (and head (symbolp head)))
                (member head %compile-time-macros) (special-operator-p head) (%system-name-p head)
                (not (macro-function head environment)))
            (return (values form expanded)))
        (setq form (macroexpand-1 form environment)
              expanded t)))))

;; The declarations that a body begins with, and the forms after them.
(defun %declarations-first (body)
  (let ((declarations nil))
    (loop
      (if (and (consp body) (consp (car body)) (eq (car (car body)) 'declare))
          (setq declarations (cons (car body) declarations)
                body (cdr body))
          (return (values (reverse declarations) body))))))

;; A form inside the MACROLET, SYMBOL-MACROLET and LOCALLY forms that
;; stand around it at the top level of a file. WRAPPERS has each of them
;; without its body, the outermost first.
(defun %wrapped (form wrappers)
  (dolist (wrapper (reverse wrappers) form)
    (setq form (append wrapper (list form)))))

;; The environment of the place where the call stands, as a constant:
;; COMPILE-FILE asks for the macros that the forms around a form at the
;; top level put in sight.
(defmacro %environment-here (&environment environment)
  (list 'quote environment))

;; Whether a form names a macro of a program anywhere: only such a form
;; is compiled to learn what its macro calls become.
(defun %names-macro-p (form seen)
  (loop
    (cond ((consp form)
           (if (gethash form seen)
               (return nil))
           (setf (gethash form seen) t)
           (if (%names-macro-p (car form) seen)
               (return t))
           (setq form (cdr form)))
          ((and form (symbolp form))
           (return (and (macro-function form) (not (%system-name-p form)) t)))
          (t (return nil)))))

;; A copy of FORM in which every call that CALLS knows stands replaced by
;; what the call became, and that looked through the same way. DONE has
;; the copy of every cons, so a cons that the form holds twice is one
;; cons in the copy too, and a list that leads back into itself ends. A
;; call that its own expansion holds, as a constant, stays there as it is.
;; So does everything in a QUOTE: a macro can put one form into its
;; expansion twice, to be evaluated and as a constant, and the constant
;; stays as the source has it.
(defun %dump-replaced (form calls done)
  (cond ((atom form) form)
        ((eq (car form) 'quote) form)
        ((gethash form done))
        (t (multiple-value-bind (expansion found) (gethash form calls)
             (cond (found
                    (setf (gethash form done) form)
                    (setf (gethash form done) (%dump-replaced expansion calls done)))
                   (t (let* ((copy (cons nil nil))
                             (last copy))
                        (setf (gethash form done) copy)
                        (loop
                          (rplaca last (%dump-replaced (car form) calls done))
                          (setq form (cdr form))
                          (cond ((atom form)
                                 (rplacd last form)
                                 (return))
                                ((or (gethash form done) (nth-value 1 (gethash form calls)))
                                 (rplacd last (%dump-replaced form calls done))
                                 (return))
                                (t (let ((next (cons nil nil)))
                                     (setf (gethash form done) next)
                                     (rplacd last next)
                                     (setq last next)))))
                        copy)))))))

;; FORM as it goes into a compiled file: with every call of a macro of a
;; program replaced by what the call becomes. The compiler compiles the
;; form once, for nothing but the expansions, which *MACROEXPAND-HOOK*
;; hears of: every macro call that is evaluated, wherever it stands, with
;; the environment of that place. A macro of the system's and a compiler
;; macro stay as they are written. The form of a LOAD-TIME-VALUE is
;; compiled there and not evaluated. A call whose macro signals an error
;; stays as it is written, and so does a call that the compiler never
;; came to because it stopped at an error. When an expansion holds a
;; function, which has no text, the whole form goes into the file as it
;; is written, and its macros are expanded when the file is loaded.
(defun %dump-expanded (form)
  (if (and %compiler (%names-macro-p form (make-hash-table :test 'eq)))
      (let ((calls (make-hash-table :test 'eq))
            (hook *macroexpand-hook*))
        (handler-case
            (let ((*macroexpand-hook*
                    (lambda (expander call environment)
                      (if (and (consp call) (eq (car call) 'load-time-value))
                          (car (cdr call))
                          (let ((expansion (funcall hook expander call environment)))
                            (if (and (consp call) (symbolp (car call)) (not (%system-name-p (car call)))
                                     (macro-function (car call) environment)
                                     (not (eq expander (compiler-macro-function (car call)))))
                                (setf (gethash call calls) expansion))
                            expansion)))))
              (funcall (car %compiler) (list 'lambda nil form) nil))
          (error () nil))
        (if (= (hash-table-count calls) 0)
            form
            (let ((made (%dump-replaced form calls (make-hash-table :test 'eq)))
                  (plain t))
              (%dump-walk made (lambda (object)
                                 (if (functionp object)
                                     (setq plain nil))))
              (if plain made form))))
      form))

;; A form at the top level of a file that is compiled. TOO says that the
;; forms are evaluated at compile time as well as written to the file: an
;; EVAL-WHEN around them asked for that. WRAPPERS has the MACROLET,
;; SYMBOL-MACROLET and LOCALLY forms that stand around the form, each
;; without its body, and ENVIRONMENT what they put in sight: the forms of
;; such a body are forms at the top level too, and each is evaluated and
;; written inside those forms again.
(defun %compile-top-level (form too out &optional wrappers environment)
  (let ((head (if (consp form) (car form))))
    (cond ((eq head 'progn)
           (dolist (each (cdr form))
             (%compile-top-level each too out wrappers environment)))
          ((eq head 'locally)
           (multiple-value-bind (declarations body) (%declarations-first (cdr form))
             (let ((inner (if declarations
                              (append wrappers (list (cons 'locally declarations)))
                              wrappers)))
               (dolist (each body)
                 (%compile-top-level each too out inner environment)))))
          ((or (eq head 'macrolet) (eq head 'symbol-macrolet))
           (multiple-value-bind (declarations body) (%declarations-first (cddr form))
             (let* ((inner (append wrappers (list (list* head (cadr form) declarations))))
                    (inside (eval (%wrapped '(%environment-here) inner))))
               (dolist (each body)
                 (%compile-top-level each too out inner inside)))))
          ((eq head 'eval-when)
           (let* ((situations (cadr form))
                  (compile (or (member :compile-toplevel situations) (member 'compile situations)))
                  (load (or (member :load-toplevel situations) (member 'load situations)))
                  (execute (or (member :execute situations) (member 'eval situations))))
             (cond (load
                    (dolist (each (cddr form))
                      (%compile-top-level each (if (or compile (and execute too)) t) out wrappers environment)))
                   ((or compile (and execute too))
                    (eval (%wrapped (cons 'progn (cddr form)) wrappers))))))
          ((and head (symbolp head) (member head %compile-time-macros))
           (let ((whole (%wrapped form wrappers)))
             (eval whole)
             (%dump-form (%dump-expanded whole) out)))
          (t (multiple-value-bind (expansion expanded) (%top-level-expansion form environment)
               (cond (expanded (%compile-top-level expansion too out wrappers environment))
                     (t (let ((whole (%wrapped form wrappers)))
                          (if too (eval whole))
                          (%dump-form (%dump-expanded whole) out)))))))))

;; What a function of no arguments gives, whether anything warned while
;; it ran, and whether anything warned that was no STYLE-WARNING: the three
;; values of COMPILE.
(defun %warnings-of (work)
  (let* ((warned nil)
         (failed nil)
         (value (handler-bind ((warning (lambda (condition)
                                          (setq warned t)
                                          (unless (%of-type (%condition-type condition) 'style-warning)
                                            (setq failed t)))))
                  (funcall work))))
    (values value warned failed)))

;; (compile-file "a.lisp") writes the compiled file of a source file and
;; answers three values: the one name of the file that it wrote, whether
;; anything warned, and whether anything warned that was no STYLE-WARNING.
;; :OUTPUT-FILE names the file to write; without it the file lies beside
;; the source, with the type that COMPILE-FILE-PATHNAME says. :VERBOSE
;; writes a line that says what is compiled, and :PRINT a line for each
;; form at the top level; both begin with a semicolon and go to
;; *STANDARD-OUTPUT*. A source that is not there is a FILE-ERROR.
(defun compile-file (input-file &key (output-file nil named) (verbose *compile-verbose*) (print *compile-print*)
                                     (external-format :default))
  (unless (or (eq external-format :default) (eq external-format :utf-8))
    (error "COMPILE-FILE reads text as UTF-8: :EXTERNAL-FORMAT can say :DEFAULT or :UTF-8, and not ~S"
           external-format))
  (let ((source (%file-pathname input-file))
        (output (if named
                    (compile-file-pathname input-file :output-file output-file)
                    (compile-file-pathname input-file)))
        (text (make-string-output-stream))
        (warned nil)
        (failed nil))
    (with-open-file (in source)
      (let ((*compile-file-pathname* source)
            (*compile-file-truename* (truename source))
            (*package* *package*)
            (*readtable* *readtable*)
            (%dump-table (make-hash-table :test 'eq))
            (%dump-waiting nil)
            (end (list nil)))
        (when verbose
          (fresh-line)
          (write-string "; compiling ")
          (prin1 *compile-file-truename*)
          (terpri))
        (handler-bind ((warning (lambda (condition)
                                  (setq warned t)
                                  (unless (%of-type (%condition-type condition) 'style-warning)
                                    (setq failed t)))))
          (loop
            (let ((form (read in nil end)))
              (if (eq form end)
                  (return))
              (when print
                (fresh-line)
                (write-string "; ")
                (let ((*print-length* 2) (*print-level* 2))
                  (prin1 form))
                (terpri))
              (%compile-top-level form nil text))))))
    (with-open-file (out output :direction :output :if-exists :supersede)
      (write-string %compiled-mark out)
      (terpri out)
      (write-string (get-output-stream-string text) out))
    (values (truename output) warned failed)))

;; (with-compilation-unit (:override t) form...) evaluates its forms as
;; PROGN does. The standard lets a compiler hold its warnings back until
;; the forms are done; COMPILE-FILE here holds nothing back, so there is
;; nothing more to do. :OVERRIDE and its value are the one option.
(defmacro with-compilation-unit (options &body body)
  (let ((values nil))
    (do ((rest options (cddr rest))) ((null rest))
      (unless (and (eq (car rest) :override) (consp (cdr rest)))
        (error "WITH-COMPILATION-UNIT takes the option :OVERRIDE and a value for it, and ~S is neither"
               (car rest)))
      (setq values (cons (cadr rest) values)))
    `(progn ,@(reverse values) (progn ,@body))))

;;; The text of a definition
;;;
;;; A DEFVAR, a DEFPARAMETER and a DEFCONSTANT can have a text after the
;;; value, and a DEFMACRO at the head of its body (issue #569). The
;;; evaluator and compiled code hand the text here when they have defined
;;; the name, with the kind of thing that the name is defined as, VARIABLE
;;; or FUNCTION. DOCUMENTATION keeps it (lisp/clos.lisp). Before that file
;;; is loaded there is nowhere to keep a text, and it is forgotten.
(defun %defined-text (name kind text)
  (if (fboundp '(setf documentation))
      (funcall (fdefinition '(setf documentation)) text name kind))
  name)

;;; Modules
;;;
;;; A module is a name that a program provides once it is loaded:
;;; (provide "name") puts it on the list *MODULES*, and (require "name")
;;; is content when it is there. A name is a string, or a symbol or a
;;; character for the string of its name, and letters of either case make
;;; different names.

(defvar *modules* nil)

(defun provide (module-name)
  (let ((name (%name-string module-name)))
    (unless (member name *modules* :test #'string=)
      (setq *modules* (cons name *modules*)))
    t))

;; (require "name" "file.lisp") loads the file, or each file of a list,
;; unless the module is provided already. Without a file REQUIRE asks the
;; functions of CLARA:*MODULE-PROVIDER-FUNCTIONS*, each with the name as
;; a string, in their order, until one answers true: that function loaded
;; the module. ASDF puts a function there that loads the system of the
;; name. When none answers true, REQUIRE has nowhere to look for the
;; module, and says so.
(defun require (module-name &optional pathname-list)
  (let ((name (%name-string module-name)))
    (unless (member name *modules* :test #'string=)
      (cond (pathname-list
             (dolist (file (if (listp pathname-list) pathname-list (list pathname-list)))
               (load file)))
            ((some (lambda (provider) (funcall provider name)) clara::*module-provider-functions*))
            (t (error "REQUIRE finds no module ~A: nothing has provided it, and REQUIRE got no file to load it from"
                      name))))
    nil))

;;; The variables of a prompt
;;;
;;; A REPL sets these ten for every form you type (lisp/repl.lisp).
;;; * is the value of the last form, ** of the one before it and *** of the
;;; one before that. / // and /// are the lists of all their values. + ++
;;; and +++ are the three forms themselves, and - is the form that is being
;;; evaluated now. Each REPL has its own, so two windows do not share.
(defvar * nil)
(defvar ** nil)
(defvar *** nil)
(defvar + nil)
(defvar ++ nil)
(defvar +++ nil)
(defvar / nil)
(defvar // nil)
(defvar /// nil)
(defvar - nil)

;;; The package CLARA
;;;
;;; What the substrate offers that Common Lisp has no name for: threads,
;;; locks and events, under the names that Bordeaux Threads made usual, a
;;; way to make a stream of two functions, a way for a file system to say
;;; that it is there, a way to save the world, and the condition that
;;; Ctrl-C is. Their functions are in C (kernel/lisp/thread.c), and what is
;;; said more easily in Lisp is here. Under SBCL, lisp/host/ stands in for
;;; all of it.

(in-package "CLARA")

(export '(make-thread with-lock-held make-stream keyboard-interrupt provide-files save-image provide-compiler
          volumes copy-file copy-directory provide-format provide-bell provide-loop provide-entropy provide-debugger backtrace
          *time-zone* read-as-written read-typed provide-pretty-printer with-standard-reader *module-provider-functions*
          name-conflict resolve-conflict thread lock event))

;; The functions that REQUIRE asks for a module that nothing provided and
;; that has no file: each gets the name of the module as a string, and
;; answers true when it loaded the module. SBCL, Clozure CL and Mezzano
;; have a variable of this name, and ASDF knows it.
(defvar *module-provider-functions* nil)

;; Where this machine is, for the time of day: how many hours its place is
;; behind Greenwich, as DECODE-UNIVERSAL-TIME counts a time zone, 5 for New
;; York in winter and -1 for Berlin. Nothing tells a machine that: it is
;; Greenwich's time until somebody says otherwise, and it is the same
;; number in summer as in winter until somebody changes it.
(defvar *time-zone* 0)

;; What Ctrl-C on the console is, to the computation it stops and to
;; whoever was reading a line.
(define-condition keyboard-interrupt (serious-condition) ())

;; What the substrate calls with that condition, at a safe point where the
;; computation can go on from where it stopped (attend, kernel/lisp/eval.c,
;; issue #725): the condition is signalled as an error is, and a handler or
;; the debugger can invoke CONTINUE. T when one did. Where the computation
;; cannot go on, in a long sum, the condition comes without the restart.
(defun %interrupted (condition)
  (restart-case (error condition)
    (continue ()
      :report "Go on from where Ctrl-C stopped the computation."
      t)))

;; What the substrate calls when a step reaches a safe point that stops it
;; (lisp_step_here and attend, kernel/lisp/eval.c, issue #740): the debugger
;; shows where the step stopped and reads lines, inside a RESTART-CASE with
;; CONTINUE, so the thread steps on or goes on. OUT is true for a step out of
;; a call: the step stopped once the call returned, so the frame that is
;; looked at is the one it returned to. SHOWN is true when VALUES are the
;; values that the call returned, which the machine has where the frame
;; returned (lisp_step_out, issue #755); a frame of processor code returns
;; with no such look, so there OUT stops in the caller and shows none. T when
;; the thread is to go on.
(defun %stepped (out values shown)
  (restart-case
      (cl::%give-up "step"
                    (cl::%condition 'simple-condition
                                    (cond ((not out)
                                           "the step stopped at the next safe point")
                                          ((not shown)
                                           "the call returned, and the step stopped in the caller")
                                          ((null values)
                                           "the call returned no values, and the step stopped in the caller")
                                          (t
                                           (format nil "the call returned ~{~S~^ ~}, and the step stopped in the caller"
                                                   values)))))
    (continue ()
      :report "Go on from where the step stopped."
      t)))

;; A package would come to have two symbols of one name: what IMPORT,
;; USE-PACKAGE and UNINTERN signal then, with a restart that settles the
;; two (Name conflicts, above).
(define-condition name-conflict (package-error) ())

;; A stream that writes by calling WRITE-STRING with a string, and reads
;; by calling READ-LINE, which gives a line or NIL when no more will come.
;; CLOSE, when there is one, is called when the stream is closed.
(defun make-stream (&key write-string read-line close)
  (cl::make-%stream :write write-string :read read-line :close close))

;; A file system says that it is there: TEXT gives the text of the file of
;; a name, NAMES the names of what the directory of a name holds, WRITE
;; makes a file of a name out of bytes in memory, and DELETE deletes the
;; file of a name (the comment on files, further up, says more). From then
;; on those are what OPEN, LOAD, PROBE-FILE, DIRECTORY and DELETE-FILE ask;
;; a file system that only reads gives the first two. IMAGE is what
;; SAVE-IMAGE writes with, and is WRITE when nothing else is said; COPY
;; makes a file of a name out of what the file of another name holds, and
;; VOLUMES says which volumes there are, for COPY-FILE and VOLUMES below;
;; RENAME gives the file of a name another name, for RENAME-FILE; and READ
;; reads the file of a name into page frames and answers with their
;; address, the number of bytes and the number of page frames, which a
;; stream of bytes gives back when it has copied them; DIRECTORY makes
;; the directory of a name unless it is there, and answers whether it made
;; one, for ENSURE-DIRECTORIES-EXIST; and DATE says when the file of a name
;; was written, a universal time or NIL, for FILE-WRITE-DATE. ADD puts
;; bytes behind the ones that the file of a name has, for a stream that
;; has only added to its file since it wrote it last (%ADD-TO-FILE): WRITE
;; gives what ADD needs to know as its second value. REMOVE takes away a
;; directory that has nothing in it, for COPY-DIRECTORY when it stops.
;; Without them, there is no file system any more.
(defun provide-files (&key text names write delete image copy volumes rename read directory date add remove)
  (setq cl::%files (if (and text names)
                       (list text names write delete (or image write) copy volumes rename read directory date add
                             remove)))
  nil)

;; The volumes that the file system has found, in its order: for each a
;; list of the name of its first directory, which is what a name begins
;; with that is to be looked up there, "2:/" for the second, and after it
;; what the file system knows of the volume, a keyword and what it says for
;; each fact: :BYTES, how much room it has for files, used or not;
;; :STARTED-FROM, when the machine was started from it; :CURRENT, when it is
;; the one that a name is looked up on which does not say its volume;
;; :READ-ONLY, when nothing can be written to it. NIL when there is no file
;; system.
(defun volumes ()
  (let ((volumes (nth 6 cl::%files)))
    (if volumes (funcall volumes))))

;; A file of the name TO that holds what the file FROM holds, byte for
;; byte, on the same volume or on another, in place of a file that was
;; there under that name. FROM stays. The name TO is returned.
(defun copy-file (from to)
  (let ((copy (nth 5 cl::%files)))
    (cl::%file-name from)
    (cl::%file-name to)
    (unless copy
      (error "the file ~A cannot be copied: ~A" from
             (if cl::%files
                 "the file system that is here reads files, and writes none"
                 "no disk has a file system that is known here")))
    (funcall copy from to)
    to))

;; How COPY-DIRECTORY makes a directory and takes an empty one away. Each
;; is NIL, which means the file system's own call: (nth 9 cl::%files)
;; makes a directory and says whether this call made it, and (nth 12
;; cl::%files) takes an empty one away. A test at a kernel binds one to a
;; function of its own, one that fails or one that makes a directory as
;; another thread would, so that the cleanup of a copy that stops is tried
;; at a real kernel, as the host copy is (issue #738). The host copy in
;; lisp/host/clara.lisp has the two under the same names.
(defvar *need-directory* nil)
(defvar *remove-directory* nil)

;; A directory of the name TO that holds what the directory FROM holds,
;; with all that is in it, on the same volume or on another (issue #188).
;; The names of all that is in FROM are taken first, and then TO and the
;; directories in it are made and the files copied, a file at a time
;; (COPY-FILE). FROM stays. A name that is taken is an error, and so is a
;; TO in FROM itself or in a directory in it, as for RENAME-FILE: TO is
;; held against FROM by their truenames, from the nearest directory of TO
;; that is there. The name TO is returned, with a slash at its end.
;; A copy that stops on the way takes away what it made, the files that it
;; copied and the directories that the file system says that it made for
;; this copy, the last first, and then the
;; condition that stopped it goes on (issue #723). What was there before
;; stays. When that fails too, as on a disk that is gone, the error says
;; the first condition, and that a part of the copy stays.
(defun copy-directory (from to)
  (flet ((as-directory (name)
           (let ((text (namestring name)))
             (if (and (plusp (length text)) (char= (char text (1- (length text))) #\/))
                 text
                 (cl::%string-append text "/"))))
         (directory-p (name)
           (char= (char name (1- (length name))) #\/)))
    (let* ((from (as-directory from)) (to (as-directory to)) (found (probe-file (cl::%plain-name from))) (names nil)
           (made nil) (above-made nil) (need (or *need-directory* (nth 9 cl::%files))))
      (cond ((null found) (error "there is no directory ~A" from))
            ((pathname-name found) (error "~A is a file, and not a directory" (cl::%plain-name from)))
            ((probe-file (cl::%plain-name to)) (error "there is ~A already" (cl::%plain-name to))))
      (let ((above (cl::%plain-name to)) (there nil) (own (namestring found)))
        (loop
          (setq above (cl::%split-name (cl::%plain-name above))
                there (and (plusp (length above)) (probe-file above)))
          (if (or there (zerop (length above)))
              (return))
          (setq above-made (cons above above-made)))
        (setq there (if there (namestring there) ""))
        (if (and (<= (length own) (length there)) (string-equal own there :end2 (length own)))
            (error "~A is a directory, and cannot be copied into itself or into a directory in it"
                   (cl::%plain-name from))))
      (labels ((walk (part)
                 (dolist (pathname (directory (cl::%string-append from part "*")))
                   (let* ((name (namestring pathname))
                          (slash (position #\/ name :from-end t :end (max 0 (1- (length name)))))
                          (own (cl::%string-append part (subseq name (if slash (1+ slash) 0)))))
                     (setq names (cons own names))
                     (when (directory-p own)
                       (walk own))))))
        (walk ""))
      ;; MADE has the last that was made first. Each directory is made by
      ;; the file system's own call, one at a time, from the first that is
      ;; not there down to TO: that call says, under the lock of the volume,
      ;; whether it made the directory. One that another thread made
      ;; meanwhile is not this copy's, and stays.
      (unless need
        (error "the directory ~A cannot be made: the file system that is here makes no directories"
               (cl::%plain-name to)))
      (handler-case
          (flet ((make (directory)
                   (if (funcall need directory)
                       (setq made (cons (list :directory directory) made)))))
            (dolist (directory above-made)
              (make directory))
            (make to)
            (dolist (name (reverse names) to)
              (let ((there (cl::%string-append to name)))
                (if (directory-p name)
                    (make there)
                    (progn (copy-file (cl::%string-append from name) there)
                           (setq made (cons (list :file there) made)))))))
        (serious-condition (condition)
          (let ((remove (or *remove-directory* (nth 12 cl::%files))))
            (handler-case
                (dolist (item made)
                  (let ((name (cl::%plain-name (cadr item))))
                    (cond ((eq (car item) :file) (delete-file name))
                          (remove (funcall remove name))
                          (t (error "the file system that is here takes no directory away")))))
              (serious-condition (again)
                (error "~A. A part of the copy stays in ~A: ~A" condition (cl::%plain-name to) again))))
          (error condition))))))

;; A compiler says that it is there: COMPILE makes a compiled function of a
;; LAMBDA form and a name, which may be NIL, LIST writes the instructions
;; of a function out, EVALUATE gives the values of a form, having compiled
;; it, and TEXT gives the text that the body of a compiled function began
;; with. From then on the first two are what COMPILE and DISASSEMBLE
;; call, and the third is what EVAL is, and what LOAD does with every form
;; that it reads (kernel/lisp/eval.c): whatever is typed or loaded is
;; compiled before it runs.
(defun provide-compiler (&key compile list evaluate text)
  (setq cl::%compiler (if compile (list compile list evaluate text)))
  nil)

;; The machine's entropy device says that it is there (lisp/random.lisp):
;; FUNCTION gives eight numbers of 32 bits that nobody can guess, or NIL on
;; a machine that has no such device. From then on a state that
;; (make-random-state t) begins is made of them.
(defun provide-entropy (&optional function)
  (setq cl::%entropy function)
  nil)

;; The directives of FORMAT say that they are there (lisp/format.lisp):
;; FUNCTION makes the text of a control string and the list of its
;; arguments, and is told as a third argument whether that text begins a
;; line. From then on it is what FORMAT asks for every control string with
;; more in it than the five directives that the substrate does. Without a
;; function those five are all that there is again. PARSER takes a control
;; string apart into pieces and RUNNER runs the pieces, which is how
;; FORMATTER keeps a string it took apart one time (issue #467).
(defun provide-format (&optional function parser runner)
  (setq cl::%formatter function)
  (setq cl::%format-parser parser)
  (setq cl::%format-runner runner)
  nil)

;; The sound driver says how to beep for attention (lisp/sound.lisp):
;; FUNCTION is called before YES-OR-NO-P asks, for a machine with a sound
;; card. Without it YES-OR-NO-P asks with no sound (issue #392).
(defun provide-bell (&optional function)
  (setq cl::%bell function)
  nil)

;; The pretty printer says that it is there (lisp/pprint.lisp): WRITE
;; writes an object to a stream as *PRINT-PRETTY* asks, COLUMN says which
;; column one of the pretty printer's own streams is at, and TABLE is the
;; table that WITH-STANDARD-IO-SYNTAX binds *PRINT-PPRINT-DISPATCH* to.
;; From then on WRITE, PRIN1, PRINC, PRINT and FORMAT ask the first while
;; *PRINT-PRETTY* is true. Without it they write as they did.
(defun provide-pretty-printer (&key write column table)
  (setq cl::%pretty-printer write cl::%pretty-column column cl::%standard-dispatch table)
  nil)

;; LOOP with its keywords says that it is there the same way
;; (lisp/loop.lisp): the function that makes the form which such a LOOP
;; stands for, of the forms that it was written with.
(defun provide-loop (&optional function)
  (setq cl::%looper function)
  nil)

;; The debugger says that it is there (lisp/repl.lisp): FUNCTION is
;; called with the condition by INVOKE-DEBUGGER, after the function in
;; *DEBUGGER-HOOK*, and by BREAK. Without a function a condition that gets
;; that far is given up again, as the comment on INVOKE-DEBUGGER says.
(defun provide-debugger (&optional function)
  (setq cl::%debugger function)
  nil)

;; The world is saved: all that is in the heap goes into a file, and a
;; machine that finds the file on its boot volume when it starts takes it
;; for its heap, in place of loading the files of lisp/ again
;; (kernel/lisp/image.c). What is defined comes back, and what the special
;; variables hold outside every binding; threads do not, nor what a driver
;; knew of its device: the world begins again at the REPL, with the
;; drivers started afresh. NAME is where the kernel looks, and the file is
;; written on the volume that the machine was started from, wherever the
;; names of other files are looked up at the moment.
(defun save-image (&optional (name "/clara/clara.image"))
  (let ((store (nth 4 cl::%files)))
    (unless store
      (error "the world cannot be saved in ~A: ~A" name
             (if cl::%files
                 "the file system that is here reads files, and writes none"
                 "no disk has a file system that is known here")))
    ;; A later file can say what a save does first (issue #767): the fonts
    ;; let go of their glyphs, which the next start would drop in any case,
    ;; so the collection in HEAP-IMAGE keeps them out of the file.
    (dolist (thunk cl::%before-save)
      (funcall thunk))
    (multiple-value-bind (memory bytes pages) (clara.unsafe:heap-image)
      (unwind-protect (funcall store name memory bytes)
        (clara.unsafe:free-memory memory pages))))
  name)

;; Two that read as READ-FROM-STRING does, and take what it takes, for
;; whoever is not to have a form after #. evaluated as the reader goes.
;;
;; The first is for a text that somebody wants to look at and not to run,
;; a file's forms to find a definition in: nothing of it is evaluated. A
;; form after #. stands in what is read as it is written, and so does the
;; list after #S. A third value says whether one of them is in the form,
;; which then is not what READ-FROM-STRING would have given.
(defun read-as-written (string &optional (eof-error-p t) eof-value &key (start 0) end preserve-whitespace)
  (cl::%read-string string eof-error-p eof-value start end preserve-whitespace t))

;; The second is for a text that is being typed, and that comes back from
;; its beginning when more of it has been typed, because a line was not
;; the end of a form. GIVEN is a list of one item that whoever reads the
;; text made for it, (list nil), and brings again with the text: in it
;; the reader keeps what the forms after #. gave for as long as the text
;; stops short, and none of them is evaluated a second time. It is empty
;; again when the form has been read, or cannot be.
(defun read-typed (string given &optional (eof-error-p t) eof-value &key (start 0) end preserve-whitespace)
  (unless (consp given)
    (error 'type-error :datum given :expected-type 'cons))
  (multiple-value-bind (form position)
      (cl::%read-string string eof-error-p eof-value start end preserve-whitespace given)
    (values form position)))

;; The reader as the standard has it, for the forms of the body: whoever
;; reads a text that is the system's own to read, the file of an
;; application or of a package, reads it so, whatever somebody set at a
;; prompt (Julio's issue #510). *READ-BASE* is 10,
;; *READ-DEFAULT-FLOAT-FORMAT* is SINGLE-FLOAT, *READ-EVAL* is T,
;; *READ-SUPPRESS* is NIL, and *READTABLE* is a copy of the standard
;; readtable, which the text may change for itself. *PACKAGE* stays what
;; it is, and so do the variables of the printer: what a file writes as it
;; is loaded is written like everything else.
(defmacro with-standard-reader (&body body)
  `(let ((*read-base* 10)
         (*read-default-float-format* 'cl::single-float) ; a name of COMMON-LISP that lisp/clos.lisp exports later
         (*read-eval* t)
         (*read-suppress* nil)
         (*readtable* (copy-readtable nil)))
     ,@body))

;; The substrate calls this when a thread ends with a condition that
;; nothing handled: nobody may ever ask what became of the thread.
(defun %thread-failed (thread condition)
  (fresh-line *error-output*)
  (format *error-output* "error in ~S: ~A~%" thread condition))

;; What a new thread runs of the function that it was given: NIL for the
;; function itself, or a function that makes what the thread runs of it.
;; The debugger puts one here (lisp/repl.lisp, issue #454), which is
;; asked in the thread that makes the new one.
(defvar %thread-start nil)

(defun make-thread (function &key name)
  (%make-thread (if %thread-start (funcall %thread-start function) function) name))

;; A thread that the system makes for itself: a driver's, the network's,
;; the clock's, one of an application's own. %OWN is true while it is made,
;; and %THREAD-START then leaves its function as it is, so it never stops
;; in a debugger of its own, also when a form with the debugger on called
;; the function that makes it (issue #454).
(defvar %own nil)

(defun %own-thread (function &key name)
  (let ((%own t))
    (make-thread function :name name)))

;; The lock is given back whichever way control leaves the body, also when
;; the thread is stopped in the middle of it.
(defmacro with-lock-held ((lock) &body body)
  (let ((held (gensym)))
    `(let ((,held ,lock))
       (acquire-lock ,held)
       (unwind-protect (progn ,@body)
         (release-lock ,held)))))

;;; The package CLARA.UNSAFE
;;;
;;; Memory by its address and the I/O ports, for drivers and for nobody
;;; else (kernel/lisp/unsafe.c). What can be read there can be written with
;;; SETF.

(in-package "CLARA.UNSAFE")

(defsetf memory-8 %set-memory-8)
(defsetf memory-16 %set-memory-16)
(defsetf memory-32 %set-memory-32)
(defsetf memory-64 %set-memory-64)
(defsetf port-8 %set-port-8)
(defsetf port-16 %set-port-16)
(defsetf port-32 %set-port-32)
