;;;; compiler.lisp: Lisp functions into code for the machine
;;;;
;;;; The evaluator walks the lists of a function every time the function is
;;;; called: it looks every variable up by its name, makes a frame in the
;;;; heap for every binding, and decides at every form anew what kind of
;;;; form it is. The compiler does all of that once. What it makes of a
;;;; LAMBDA form is code for the machine in kernel/lisp/vm.c: instructions
;;;; that push and pop on a stack, with every variable in a slot that is
;;;; known by its number. A compiled function means what the same function
;;;; means to the evaluator, down to what its errors say, and the two kinds
;;;; call each other freely.
;;;;
;;;; It works in two passes. The first turns a form into a tree in which
;;;; nothing is left to look up (CONVERT): macros are expanded, every name
;;;; is the variable, the block or the tag that it stands for, and what a
;;;; function inside a function uses of the variables around it is written
;;;; down. Only when all of a function has been through that is it known
;;;; which variables a closure shares, and which blocks are left from
;;;; somewhere that a jump cannot reach. The second pass writes the
;;;; instructions (GENERATE).
;;;;
;;;; A form that is not what it should be is no reason to stop: the
;;;; evaluator would say so when it came to the form, and so does the code,
;;;; with an instruction that fails in the same words.
;;;;
;;;; COMPILE and DISASSEMBLE are Common Lisp's and are in lisp/boot.lisp,
;;;; which finds this file's functions through CLARA:PROVIDE-COMPILER. Under
;;;; SBCL the same file is tested on a machine that lisp/host/ makes up.

(defpackage "CLARA.COMPILER"
  (:use "COMMON-LISP")
  (:export "EVALUATE"))
(in-package "CLARA.COMPILER")

;;; The machine's operations, in the order of their numbers, which is the
;;; order of the table in kernel/lisp/vm.c. With each: what it does to the
;;; depth of the stack, a number, or :A, :B or :SPREAD when that depends on
;;; an operand; and what its two operands are, for the listing.

(defvar *operations*
  '((:const 1 :constant) (:local 1 :number) (:set-local -1 :number) (:closed 1 :number) (:cell 0) (:cell-ref 0)
    (:cell-set -2) (:special 1 :constant) (:set-special -1 :constant) (:bind -1 :constant) (:unbind 0 :number)
    (:function 1 :constant) (:closure :b :code :number) (:call :a :number) (:return -1) (:return-one -1) (:one 0)
    (:drop :a :number) (:nip :a :number) (:dup 1) (:jump 0 :number) (:jump-if-nil -1 :number)
    (:jump-if-true -1 :number) (:jump-if-supplied 0 :number :number) (:supplied 1 :number)
    (:values-push 0 :number) (:values-call 0 :number) (:values-spread :spread :number) (:values-save 20)
    (:values-restore 0) (:block 6 :number :number) (:tagbody 6 :number :number) (:catch 5 :number)
    (:handler 6 :number :constant) (:protect 6 :number) (:unlink 0 :number) (:return-to -2 :constant)
    (:go-to -1 :number :constant) (:throw -2) (:cleanup 24) (:cleanup-end 0) (:dispatch -1 :number)
    (:fset 0 :constant) (:defmacro 0 :constant) (:defvar 1 :constant) (:defconstant 0 :constant)
    (:fail 0 :number :constant)
    ;; and the ones that stand for a function in C, each under the name of that function
    (:car 0) (:cdr 0) (:cons -1) (:not 0) (:null 0) (:consp 0) (:atom 0) (:eq -1) (:+ -1) (:- -1) (:* -1) (:1+ 0)
    (:1- 0) (:< -1) (:> -1) (:<= -1) (:>= -1) (:= -1) (:aref -1) (:svref -1)))

;; No name of this file is a name that lisp/clos.lisp exports from
;; COMMON-LISP later, NUMBER and KEYWORD among them: EXPORT refuses a name
;; that a package which uses COMMON-LISP has for a symbol of its own
;; (issue #534).
(let ((opcode 0))
  (dolist (row *operations*)
    (setf (get (car row) 'opcode) opcode
          (get (car row) 'effect) (cadr row))
    (setq opcode (1+ opcode))))

;;; The functions in C that the machine has an instruction for, the
;;; commonest ones, each with that instruction. A call of one of them with
;;; as many arguments as the instruction takes is the instruction, which
;;; does what the function does and calls nothing; it looks first whether
;;; the name still means that function, so that one of these that is defined
;;; again is still the one that is called (kernel/lisp/vm.c).
(dolist (name '(car cdr cons not null consp atom eq + - * 1+ 1- < > <= >= = aref svref))
  (setf (get name 'instruction) (intern (symbol-name name) (find-package "KEYWORD"))))

;;; What the first pass keeps.

;; A function that is being compiled.
(defstruct fn
  name            ; a symbol, or NIL for a LAMBDA
  lambda-list     ; as it was written
  parent          ; the function that it is written inside, or NIL
  (slots 0)       ; how many local variables it has so far
  (closed nil)    ; the variables of the functions around it that it uses, or that a function inside it does,
                  ; in the order in which a closure holds them
  (required 0)    ; what it takes: how many parameters have to get an argument,
  (optional 0)    ; how many more can,
  (rest nil)      ; whether the rest is wanted as a list,
  (keyed nil)     ; whether it takes keyword arguments,
  (keys nil)      ; which,
  (allow nil)     ; and whether any other too
  (steps nil)     ; what is to be done about each parameter before the body
  (body nil)      ; the body, converted
  (text nil)      ; the string that its body begins with, which says what the function is for, or NIL
  (named nil))    ; its variables that have a name, which the code writes down for the debugger (issue #456)

;; A variable that is not special: it has a slot in a call of its function.
;; When a function inside that one uses it, that function gets it as it is
;; made: its value, or, when the variable is ever set, a cell that holds
;; the value and that the two share.
(defstruct var name fn slot (captured nil) (assigned nil))

;; A block, and a tagbody. One that is left from where a jump cannot reach,
;; from a function inside its own or across an UNWIND-PROTECT, is DYNAMIC:
;; it is known by a tag, which is the value of a variable of its own. The
;; rest is for the second pass: where it ends, and what the stack, the
;; records in force and the bindings are there.
(defstruct blk name fn barrier (dynamic nil) (tag nil) (label nil) (depth 0) (records 0) (bound 0) (mode nil))
(defstruct tb fn barrier (dynamic nil) (tag nil) (count 0) (places nil) (depth 0) (records 0) (bound 0))

;; What is in sight where a form stands: the variables and the functions by
;; their names, a variable being (:SYMBOL-MACRO . form) when it is a name of
;; SYMBOL-MACROLET's and :SPECIAL when a declaration made the name special
;; there, and a function being a variable too or (:MACRO . function) for
;; one of MACROLET; the blocks; the tags, each as (tag tagbody number); the
;; function that the form is part of; the barrier, which is another
;; object wherever a jump out would leave something undone; and the
;; functions that a declaration made NOTINLINE there, each as it is known
;; (KNOWN-AS).
(defstruct env (variables nil) (functions nil) (blocks nil) (tags nil) (fn nil) (barrier nil) (notinline nil))

;; A form that is not what it should be. KIND is the type of the error that
;; the evaluator has for it: :ERROR, :PROGRAM or :CONTROL.
(define-condition problem (error)
  ((kind :initarg :kind :reader problem-kind)
   (text :initarg :text :reader problem-text)))

(defun problem (kind control &rest arguments)
  (error 'problem :kind kind :text (apply #'format nil control arguments)))

;; The symbols that the reader makes of ` , and ,@ are the system's own.
(defvar *quasiquote* (find-symbol "QUASIQUOTE" (find-package "COMMON-LISP")))
(defvar *unquote* (find-symbol "UNQUOTE" (find-package "COMMON-LISP")))
(defvar *splice* (find-symbol "UNQUOTE-SPLICING" (find-package "COMMON-LISP")))

;; The forms that are neither calls nor macro calls: (name least most
;; function), the number of parts as the evaluator's table has it.
(defvar *special-forms* nil)

;;; The first pass

(defun new-slot (fn)
  (let ((slot (fn-slots fn)))
    (setf (fn-slots fn) (1+ slot))
    slot))

;; A variable is used where ENV says. Every function from there out to the
;; variable's own has to be given it when it is made.
(defun use (variable env)
  (do ((fn (env-fn env) (fn-parent fn))) ((eq fn (var-fn variable)))
    (setf (var-captured variable) t)
    (unless (member variable (fn-closed fn))
      (setf (fn-closed fn) (append (fn-closed fn) (list variable))))))

;; A name gets a binding. What stands for it from here on: the name itself
;; when it is a special variable, and otherwise a new variable in a slot,
;; which is in sight in ENV from now on. ENV is the caller's to change.
;; SPECIALS are the names that the declarations of the body make special
;; (BODY-SPECIALS): a binding of one of them is a dynamic one, and the name
;; means the dynamic variable from here on.
(defun bind-name (name env &optional slot specials)
  (unless (and (symbolp name) (not (eq (clara:variable-kind name) :constant)))
    (problem :error "~S cannot be the name of a variable" name))
  (cond ((clara:variable-kind name) name)
        ((member name specials)
         (setf (env-variables env) (cons (cons name :special) (env-variables env)))
         name)
        (t (let ((variable (make-var :name name :fn (env-fn env) :slot (or slot (new-slot (env-fn env))))))
             (setf (env-variables env) (cons (cons name variable) (env-variables env)))
             (push variable (fn-named (env-fn env)))
             variable))))

(defun convert-variable (name env)
  (cond ((or (null name) (eq name t) (keywordp name)) (list :const name))
        ((clara:variable-kind name) (list :special name))
        (t (let ((found (assoc name (env-variables env))))
             (cond ((null found)
                    ;; nothing in sight binds the name: the form that DEFINE-SYMBOL-MACRO gave it, or the
                    ;; dynamic variable
                    (multiple-value-bind (form expanded) (expand name env)
                      (if expanded (convert form env) (list :special name))))
                   ((eq (cdr found) :special) (list :special name))
                   ;; the form that SYMBOL-MACROLET gave the name
                   ((consp (cdr found)) (convert (expand-symbol name (cddr found) env) env))
                   (t (use (cdr found) env) (list :ref (cdr found))))))))

(defun count-parts (list)
  (let ((count 0))
    (do ((rest list (cdr rest))) ((atom rest) count)
      (setq count (1+ count)))))

;; What a macro gets when it asks where its form stands (&ENVIRONMENT): the
;; functions and the variables in sight, as ENV has them. MACROEXPAND-1
;; and MACRO-FUNCTION find the macros of MACROLET and the names of
;; SYMBOL-MACROLET there, and what hides them (kernel/lisp/eval.c). The
;; substrate makes the object, which is the second place where this file
;; names something of the substrate's that begins with a %. Another Lisp
;; that reads this file expands its own macros, outside every MACROLET.
(defun environment (env)
  #+clara (cl::%environment (env-functions env) (env-variables env))
  #-clara (progn env nil))

;; What a macro makes of a form. A macro that fails does it when the form
;; is evaluated, as it would for the evaluator.
(defun expand (form env)
  (handler-case (macroexpand-1 form (environment env))
    (error (condition) (values (list '%raise condition) t))))

;; The same for a macro of MACROLET, which is the function that makes it.
;; It is called as every function that expands is, by the function that
;; *MACROEXPAND-HOOK* holds: FUNCALL to begin with.
(defun expand-with (expander form env)
  (handler-case (funcall *macroexpand-hook* expander form (environment env))
    (error (condition) (list '%raise condition))))

;; The form that a name of SYMBOL-MACROLET's stands for, which the hook
;; hears of too when there is one.
(defun expand-symbol (name form env)
  (if (or (eq *macroexpand-hook* 'funcall) (eq *macroexpand-hook* #'funcall))
      form
      (expand-with (lambda (name environment) (declare (ignore name environment)) form) name env)))

(defun convert-all (forms env)
  (mapcar (lambda (form) (convert form env)) forms))

(defun convert-progn (forms env)
  (cond ((atom forms) (list :const nil))
        ((atom (cdr forms)) (convert (car forms) env))
        (t (list :progn (convert-all forms env)))))

;; What the compiler macro of a function makes of a call, or the call
;; itself: when the function has none, when a declaration says NOTINLINE
;; where the call stands, or says it everywhere and none says INLINE where
;; the call stands, and when the macro gives the call back. NAME is what the function is known by, a symbol (KNOWN-AS), and
;; FORM begins with that or with FUNCALL. A call through the symbol that a
;; function (SETF name) lives in is given to the macro as the standard
;; writes it, (funcall #'(setf name) ...). A macro that fails does it when
;; the form is evaluated. Another Lisp that reads this file has compiler
;; macros of its own for the names of the language, and none is asked.
(defun compiler-expand (form name env)
  #-clara (progn name env form)
  #+clara
  (let ((function (and (symbolp name) (compiler-macro-function name))))
    (if (and function
             (let ((said (assoc name (env-notinline env))))
               (not (if said (cdr said) (get name 'cl::%notinline)))))
        (let* ((reader (and (not (eq (car form) 'funcall)) (get name 'cl::%setf-of)))
               (given (if reader (list* 'funcall (list 'function (list 'setf reader)) (cdr form)) form))
               (made (expand-with function given env)))
          (if (eq made given) form made))
        form)))

;; The same for (funcall #'name ...), when that names a function for
;; everybody.
(defun compiler-expand-funcall (form env)
  (let ((named (cadr form)))
    (if (and (consp named) (eq (car named) 'function) (consp (cdr named)) (null (cddr named))
             (or (symbolp (cadr named)) (setf-name-p (cadr named))))
        (let ((known (known-as (cadr named))))
          (if (assoc known (env-functions env) :test #'equal)
              form
              (compiler-expand form known env)))
        form)))

;; A call of the function that a name has for everybody: an instruction of
;; its own when the machine has one for that function and that many
;; arguments, and otherwise the name, the arguments and a call.
(defun convert-call (name arguments env)
  (let ((instruction (get name 'instruction)))
    (if (and instruction (= (count-parts arguments) (- 1 (get instruction 'effect))))
        (list :known instruction (convert-all arguments env))
        (list :call (list :const name) (convert-all arguments env)))))

(defun convert-cons (form env)
  (let ((operator (car form)))
    (cond ((symbolp operator)
           (let ((local (assoc operator (env-functions env))))
             (cond ((and local (consp (cdr local)))
                    (convert (expand-with (cddr local) form env) env))
                   (local
                    (use (cdr local) env)
                    (list :call (list :ref (cdr local)) (convert-all (cdr form) env)))
                   ((and (eq operator 'funcall) (consp (cdr form)))
                    (let ((made (compiler-expand-funcall form env)))
                      (if (eq made form)
                          ;; the function is called from here, and not by FUNCALL for us
                          (list :call (convert (cadr form) env) (convert-all (cddr form) env))
                          (convert made env))))
                   (t (let ((special (assoc operator *special-forms*)))
                        (cond (special
                               (let ((parts (count-parts (cdr form))))
                                 (when (or (< parts (cadr special))
                                           (and (caddr special) (> parts (caddr special))))
                                   (problem :program "~S has the wrong number of parts for ~S" form operator)))
                               (funcall (cadddr special) form env))
                              (t (let ((made (compiler-expand form operator env)))
                                   (if (eq made form)
                                       (multiple-value-bind (expansion expanded) (expand form env)
                                         (if expanded
                                             (convert expansion env)
                                             (convert-call operator (cdr form) env)))
                                       (convert made env))))))))))
          ((and (consp operator) (eq (car operator) 'lambda))
           (list :call (list :closure (convert-function nil (cadr operator) (cddr operator) env))
                 (convert-all (cdr form) env)))
          (t (problem :error "~S is not the name of a function, so ~S is not a form" operator form)))))

;; A form, converted: a list that begins with what kind of thing it is.
(defun convert (form env)
  (cond ((symbolp form) (convert-variable form env))
        ((atom form) (list :const form))
        (t (handler-case (convert-cons form env)
             (problem (condition) (list :fail (problem-kind condition) (problem-text condition)))
             (error (condition) (list :fail :error (princ-to-string condition)))))))

;; The forms of a body, after its declarations and a string that documents
;; it.
(defun body-forms (body)
  (loop
    (let ((form (car body)))
      (cond ((and (stringp form) (consp (cdr body)))
             (setq body (cdr body)))
            ((and (consp form) (eq (car form) 'declare))
             (setq body (cdr body)))
            (t (return body))))))

;; The string that documents a body, or NIL: the first of its forms that
;; is no declaration, when a form follows it. A string that is the last
;; form is the body's value.
(defun body-text (body)
  (loop
    (let ((form (car body)))
      (cond ((and (stringp form) (consp (cdr body))) (return form))
            ((and (consp form) (eq (car form) 'declare)) (setq body (cdr body)))
            (t (return nil))))))

;; One declaration changes what the forms of a body mean: (DECLARE (SPECIAL
;; name...)). These are the names that the declarations of BODY give it.
;; The form that the body belongs to binds such a name dynamically, and the
;; body's forms read and set the dynamic variable, whatever is bound around
;; them.
(defun body-specials (body)
  (let ((names nil))
    (loop
      (let ((form (car body)))
        (cond ((and (stringp form) (consp (cdr body))))
              ((and (consp form) (eq (car form) 'declare))
               (dolist (declaration (cdr form))
                 (when (and (consp declaration) (eq (car declaration) 'special))
                   (dolist (name (cdr declaration))
                     (unless (and (symbolp name) (not (eq (clara:variable-kind name) :constant)))
                       (problem :error "~S cannot be the name of a variable" name))
                     (push name names)))))
              (t (return names)))
        (setq body (cdr body))))))

;; Those names mean the dynamic variables in ENV from here on, which is the
;; caller's to change.
(defun declare-special (names env)
  (dolist (name names)
    (unless (clara:variable-kind name)
      (setf (env-variables env) (cons (cons name :special) (env-variables env))))))

;; (DECLARE (NOTINLINE name...)) says of a body that the compiler macro of
;; a name is not to be asked there, and (DECLARE (INLINE name...)) that it
;; is, whatever a declaration around the body or one for the whole world
;; says: ENV keeps (name . true) for the first and (name) for the second,
;; the innermost first. ENV is the caller's to change.
(defun declare-inlining (body env)
  (loop
    (let ((form (car body)))
      (cond ((and (stringp form) (consp (cdr body))))
            ((and (consp form) (eq (car form) 'declare))
             (dolist (declaration (cdr form))
               ;; a declaration that this system does not know gets a warning (lisp/boot.lisp, issue #623)
               #+clara
               (unless (and (consp declaration)
                            (or (consp (car declaration)) (cl::%known-declaration (car declaration))))
                 (cl::%unknown-declaration declaration))
               (when (and (consp declaration) (member (car declaration) '(notinline inline)))
                 (dolist (name (cdr declaration))
                   (when (or (symbolp name) (setf-name-p name))
                     (setf (env-notinline env)
                           (cons (cons (known-as name) (eq (car declaration) 'notinline))
                                 (env-notinline env))))))))
            (t (return)))
      (setq body (cdr body)))))

;; The forms of a body, converted where the names that its declarations
;; make special are the dynamic variables. ENV is the caller's to change.
(defun convert-body (body env)
  (declare-special (body-specials body) env)
  (declare-inlining body env)
  (convert-progn (body-forms body) env))

;;; Lambda lists

(defun keyword-of (name)
  (unless (symbolp name)
    (problem :error "~S cannot be the name of a variable" name))
  (intern (symbol-name name) (find-package "KEYWORD")))

;; The parameters of a function, sorted: (required optional rest keyed keys
;; allow aux), an optional one as (name default supplied-p), a keyword one
;; as (keyword name default supplied-p), an auxiliary one as (name value).
(defun parse-lambda-list (list)
  (let ((stage 0) (required nil) (optional nil) (rest nil) (keyed nil) (keys nil) (allow nil) (aux nil))
    (flet ((on (next)
             (when (< next stage)
               (problem :error "the lambda list ~S has its parts in an order that the compiler does not take" list))
             (setq stage next)))
      (do ((rest-of list (cdr rest-of)))
          ((atom rest-of)
           (when rest-of
             (problem :error "the lambda list ~S ends in ~S" list rest-of)))
        (let ((parameter (car rest-of)))
          (cond ((eq parameter '&optional) (on 1))
                ((or (eq parameter '&rest) (eq parameter '&body)) (on 2))
                ((eq parameter '&key) (on 3) (setq keyed t))
                ((eq parameter '&allow-other-keys) (setq allow t))
                ((eq parameter '&aux) (on 4))
                ((eq parameter '&environment)
                 (problem :error "&ENVIRONMENT belongs at the top of a macro's lambda list, and this is another place"))
                ((= stage 0) (push parameter required))
                ((= stage 1)
                 (push (if (consp parameter)
                           (list (car parameter) (cadr parameter) (caddr parameter))
                           (list parameter nil nil))
                       optional))
                ((= stage 2)
                 (when rest
                   (problem :error "the lambda list ~S has two names for the rest of the arguments" list))
                 (setq rest parameter))
                ((= stage 3)
                 (let* ((spec (if (consp parameter) (car parameter) parameter))
                        (name (if (consp spec) (cadr spec) spec)))
                   (push (list (if (consp spec) (car spec) (keyword-of spec)) name
                               (if (consp parameter) (cadr parameter))
                               (if (consp parameter) (caddr parameter)))
                         keys)))
                (t (push (if (consp parameter) (list (car parameter) (cadr parameter)) (list parameter nil))
                         aux))))))
    (list (reverse required) (reverse optional) rest keyed (reverse keys) allow (reverse aux))))

;; A function: its parameters, then its body, with a block of its name
;; around it when it has one, which for (SETF name) is the name that a
;; call of it is written with. The arguments arrive in its first slots, in
;; the order of the lambda list (kernel/lisp/vm.c), and STEPS says what is
;; left to do about each: bind it if it is special, put it in a cell if it
;; is shared and set, work its default out if it got no argument. A
;; function with &OPTIONAL or &KEY has one slot more right after its
;; parameters: the machine writes there which of them the caller passed,
;; for the backtrace (issue #457).
(defun convert-function (name lambda-list body env)
  (let* ((parsed (parse-lambda-list lambda-list))
         (required (car parsed)) (optional (cadr parsed)) (rest (caddr parsed))
         (keys (nth 4 parsed)) (aux (nth 6 parsed))
         (fn (make-fn :name name :lambda-list lambda-list :parent (env-fn env)
                      :required (length required) :optional (length optional) :rest (if rest t nil)
                      :keyed (cadddr parsed) :keys (mapcar #'car keys) :allow (nth 5 parsed)
                      :text (body-text body)))
         (inner (copy-env env)) (slot 0) (steps nil) (specials (body-specials body)))
    (setf (env-fn inner) fn
          (env-barrier inner) (list nil)
          (fn-slots fn) (+ (length required) (length optional) (if rest 1 0) (length keys)
                           (if (or optional (cadddr parsed)) 1 0)))
    (dolist (parameter required)
      (push (list :required (bind-name parameter inner slot specials) slot) steps)
      (setq slot (1+ slot)))
    (dolist (parameter optional)
      (let* ((default (convert (cadr parameter) inner))
             (variable (bind-name (car parameter) inner slot specials)))
        (push (list :optional variable slot default
                    (if (caddr parameter) (bind-name (caddr parameter) inner nil specials)))
              steps)
        (setq slot (1+ slot))))
    (when rest
      (push (list :rest (bind-name rest inner slot specials) slot) steps)
      (setq slot (1+ slot)))
    (dolist (parameter keys)
      (let* ((default (convert (caddr parameter) inner))
             (variable (bind-name (cadr parameter) inner slot specials)))
        (push (list :key variable slot default
                    (if (cadddr parameter) (bind-name (cadddr parameter) inner nil specials)))
              steps)
        (setq slot (1+ slot))))
    (dolist (parameter aux)
      (let ((value (convert (cadr parameter) inner)))
        (push (list :aux (bind-name (car parameter) inner nil specials) value) steps)))
    (declare-special specials inner)
    (declare-inlining body inner)
    (setf (fn-steps fn) (reverse steps)
          (fn-body fn) (if name
                           (convert-block (if (consp name) (cadr name) name) (body-forms body) inner)
                           (convert-progn (body-forms body) inner)))
    fn))

;;; The special forms

(defun c-quote (form env)
  (declare (ignore env))
  (list :const (cadr form)))

(defun c-function (form env)
  (let ((name (cadr form)))
    (cond ((and (consp name) (eq (car name) 'lambda))
           (list :closure (convert-function nil (cadr name) (cddr name) env)))
          ((not (or (symbolp name) (setf-name-p name)))
           (problem :error "~S is not the name of a function" name))
          (t (let* ((known (if (symbolp name) name (known-as name)))
                    (local (if (symbolp known)
                               (assoc known (env-functions env))
                               (assoc known (env-functions env) :test #'equal))))
               (cond ((null local) (list :function known))
                     ((consp (cdr local))
                      (problem :error "~S is a macro or a special operator, not a function" name))
                     (t (use (cdr local) env) (list :ref (cdr local)))))))))

(defun c-lambda (form env)
  (list :closure (convert-function nil (cadr form) (cddr form) env)))

(defun c-if (form env)
  (list :if (convert (cadr form) env) (convert (caddr form) env) (convert (cadddr form) env)))

(defun c-progn (form env)
  (convert-progn (cdr form) env))

;; LET and LET*. In LET the values are all worked out where none of its
;; variables is in sight yet; in LET* each variable is there for the next.
(defun convert-let (form env in-turn)
  (let ((inner (copy-env env)) (bindings nil) (specials (body-specials (cddr form))))
    (dolist (binding (cadr form))
      (let ((value (convert (if (consp binding) (cadr binding)) (if in-turn inner env))))
        (push (cons (if (consp binding) (car binding) binding) value) bindings)
        (when in-turn
          (setf (car (car bindings)) (bind-name (car (car bindings)) inner nil specials)))))
    (setq bindings (reverse bindings))
    (unless in-turn
      (dolist (binding bindings)
        (setf (car binding) (bind-name (car binding) inner nil specials))))
    (list :let in-turn bindings (convert-body (cddr form) inner))))

(defun c-let (form env)
  (convert-let form env nil))

(defun c-let* (form env)
  (convert-let form env t))

(defun c-setq (form env)
  (let ((nodes nil))
    (do ((rest (cdr form) (cddr rest))) ((atom rest))
      (let ((name (car rest)))
        (unless (consp (cdr rest))
          (problem :error "SETQ has no value for ~S" name))
        (unless (and (symbolp name) (not (eq (clara:variable-kind name) :constant)))
          (problem :error "~S cannot be set: it is not a variable" name))
        (let* ((kind (clara:variable-kind name))
               (found (if kind nil (assoc name (env-variables env))))
               ;; a name of DEFINE-SYMBOL-MACRO's that nothing in sight binds, and its form
               (global (if (or kind found) nil (multiple-value-list (expand name env)))))
          (when (and found (eq (cdr found) :special))
            (setq found nil))
          (cond ((and found (consp (cdr found)))
                 ;; a name of SYMBOL-MACROLET's: the form that it stands for is the place
                 (push (convert (list 'setf (expand-symbol name (cddr found) env) (cadr rest)) env) nodes))
                ((cadr global)
                 (push (convert (list 'setf (car global) (cadr rest)) env) nodes))
                (found
                 (let ((value (convert (cadr rest) env)))
                   (use (cdr found) env)
                   (setf (var-assigned (cdr found)) t)
                   (push (list :setq (cdr found) value) nodes)))
                (t (push (list :set-special name (convert (cadr rest) env)) nodes))))))
    (if nodes
        (list :progn (reverse nodes))
        (list :const nil))))

(defun convert-block (name forms env)
  (let ((blk (make-blk :name name :fn (env-fn env) :barrier (env-barrier env)))
        (inner (copy-env env)))
    (setf (env-blocks inner) (cons blk (env-blocks inner)))
    (list :block blk (convert-progn forms inner))))

(defun c-block (form env)
  (unless (symbolp (cadr form))
    (problem :error "~S cannot be the name of a block" (cadr form)))
  (convert-block (cadr form) (cddr form) env))

;; Can a jump from where ENV says not reach what FN and BARRIER had in
;; sight? Then control has to leave the long way, by the tag.
(defun far (env fn barrier)
  (not (and (eq (env-fn env) fn) (eq (env-barrier env) barrier))))

(defun c-return-from (form env)
  (let* ((name (cadr form))
         (blk (find-if (lambda (blk) (eq (blk-name blk) name)) (env-blocks env))))
    (unless blk
      (problem :control "RETURN-FROM ~S, and no block of that name is in sight" name))
    (let ((value (convert (caddr form) env)))
      (cond ((far env (blk-fn blk) (blk-barrier blk))
             (setf (blk-dynamic blk) t)
             (unless (blk-tag blk)
               (setf (blk-tag blk) (make-var :fn (blk-fn blk) :slot (new-slot (blk-fn blk)))))
             (use (blk-tag blk) env)
             (list :return-to blk value))
            (t (list :return-from blk value))))))

;; A body in which whatever is not a list is a tag, a place to GO to.
(defun c-tagbody (form env)
  (let ((tb (make-tb :fn (env-fn env) :barrier (env-barrier env)))
        (inner (copy-env env)) (count 0) (tags nil) (items nil))
    (dolist (item (cdr form))
      (unless (consp item)
        (push (list item tb count) tags)
        (setq count (1+ count))))
    (setf (tb-count tb) count
          (env-tags inner) (append (reverse tags) (env-tags inner)))
    (setq count 0)
    (dolist (item (cdr form))
      (cond ((consp item) (push (convert item inner) items))
            (t (push (list :tag count) items)
               (setq count (1+ count)))))
    (list :tagbody tb (reverse items))))

(defun c-go (form env)
  (let* ((tag (cadr form))
         (found (if (consp tag) nil (assoc tag (env-tags env)))))
    (unless found
      (problem :control "GO to ~S, and no TAGBODY in sight has that tag" tag))
    (let ((tb (cadr found)))
      (cond ((far env (tb-fn tb) (tb-barrier tb))
             (setf (tb-dynamic tb) t)
             (unless (tb-tag tb)
               (setf (tb-tag tb) (make-var :fn (tb-fn tb) :slot (new-slot (tb-fn tb)))))
             (use (tb-tag tb) env)
             (list :go-to tb (caddr found) tag))
            (t (list :go tb (caddr found)))))))

(defun c-catch (form env)
  (list :catch (convert (cadr form) env) (convert-progn (cddr form) env)))

(defun c-throw (form env)
  (list :throw (convert (cadr form) env) (convert (caddr form) env)))

;; A function's name is a symbol, or (SETF symbol) for the function that
;; SETF writes a place with, which is given the new value first.
(defun setf-name-p (name)
  (and (consp name) (eq (car name) 'setf) (consp (cdr name)) (null (cddr name))
       (symbolp (cadr name))))

;; What the machine and the functions in sight know a function by. The
;; function (SETF name) lives in a symbol of its own, which the name keeps
;; and which a SETF of such a place calls (lisp/boot.lisp, Places): that
;; symbol is asked for here, the one place where this file names something
;; of the substrate's that begins with a %. Under SBCL, whose FDEFINITION
;; the machine of the tests asks and whose SETF calls #'(SETF name), such
;; a function is known by its name.
(defun known-as (name)
  (if (consp name)
      #+clara (cl::%setf-name (cadr name))
      #-clara name
      name))

;; The name of a definition: a macro's is a symbol. NIL names a function
;; or a macro of FLET, LABELS and MACROLET, as every symbol does, and
;; (SETF NIL) a function there: DEFUN and DEFMACRO refuse the two, since
;; the name is Common Lisp's.
(defun function-name (definition &optional macro local)
  (let ((name (car definition)))
    (unless (or (and (symbolp name) (or name local))
                (and (not macro) (setf-name-p name) (or (cadr name) local)))
      (problem :error "~S cannot be the name of a function" name))
    ;; A place that SETF writes in a way of its own never calls such a function (issue #277).
    #+clara
    (when (and (consp name) (cl::%own-place-p (cadr name)))
      (problem :program "~S cannot be defined: SETF writes the place (~S ...) in a way of its own, and never calls such a function"
               name (cadr name)))
    name))

;; FLET and LABELS: a local function is a variable whose value is the
;; function. Those of LABELS can see one another, so each is made where
;; the variables of all are in sight, and they are variables that are set.
(defun c-flet (form env)
  (let ((inner (copy-env env)) (bindings nil))
    (dolist (definition (cadr form))
      (let* ((name (function-name definition nil t))
             (function (convert-function name (cadr definition) (cddr definition) env))
             (variable (make-var :name name :fn (env-fn env) :slot (new-slot (env-fn env)))))
        (setf (env-functions inner) (cons (cons (known-as name) variable) (env-functions inner)))
        (push (cons variable (list :closure function)) bindings)))
    (list :let nil (reverse bindings) (convert-body (cddr form) inner))))

(defun c-labels (form env)
  (let ((inner (copy-env env)) (variables nil) (bindings nil))
    (dolist (definition (cadr form))
      (let ((variable (make-var :name (function-name definition nil t) :fn (env-fn env)
                                :slot (new-slot (env-fn env)) :assigned t)))
        (setf (env-functions inner) (cons (cons (known-as (car definition)) variable) (env-functions inner)))
        (push variable variables)))
    (setq variables (reverse variables))
    (dolist (definition (cadr form))
      (push (cons (car variables)
                  (list :closure (convert-function (car definition) (cadr definition) (cddr definition) inner)))
            bindings)
      (setq variables (cdr variables)))
    (list :labels (reverse bindings) (convert-body (cddr form) inner))))

;; MACROLET: each macro is compiled where it stands, as the function of a
;; form that a macro is, and a call is expanded by calling it. It runs
;; while the forms around it are compiled: of what is in sight there it
;; sees the macros of the MACROLETs outside and the names of the
;; SYMBOL-MACROLETs, and nothing else, no variable and no function, which
;; have no values yet.
(defun c-macrolet (form env)
  (convert-body (cddr form) (macrolet-env form env)))

;; What ENV has in sight inside the MACROLET that FORM is.
(defun macrolet-env (form env)
  (let ((inner (copy-env env))
        (outside (make-env :functions (remove-if-not (lambda (entry) (consp (cdr entry))) (env-functions env))
                           :variables (remove-if-not (lambda (entry) (consp (cdr entry))) (env-variables env)))))
    (dolist (definition (cadr form))
      (let ((name (function-name definition t t)))
        (setf (env-functions inner)
              (cons (list* name :macro
                           (clara.unsafe:make-compiled-function
                            (generate (convert-expander name (cadr definition) (cddr definition) outside))))
                    (env-functions inner)))))
    inner))

;; SYMBOL-MACROLET: each name stands for its form in the body, where it is
;; evaluated and where it is set. Nothing is made for it: the name is in
;; sight as a variable that is a form, until something binds it again.
(defun c-symbol-macrolet (form env)
  (convert-body (cddr form) (symbol-macrolet-env form env)))

;; What ENV has in sight inside the SYMBOL-MACROLET that FORM is.
(defun symbol-macrolet-env (form env)
  (let ((inner (copy-env env)) (specials (body-specials (cddr form))))
    (dolist (binding (cadr form))
      (let ((name (if (consp binding) (car binding) nil)))
        (unless (and (symbolp name) (not (clara:variable-kind name)))
          (problem :program "~S cannot be the name of a symbol macro" name))
        (when (member name specials)
          (problem :program "~S cannot be the name of a symbol macro and a special variable of the same body" name))
        (setf (env-variables inner)
              (cons (list* name :symbol-macro (cadr binding)) (env-variables inner)))))
    inner))

;; Where the stack is as deep as the values of a form are many, no jump
;; can leave: the forms there are behind a barrier.
(defun behind (env)
  (let ((inner (copy-env env)))
    (setf (env-barrier inner) (list nil))
    inner))

(defun c-multiple-value-call (form env)
  (list :values-call (convert (cadr form) env) (convert-all (cddr form) (behind env)) (new-slot (env-fn env))))

(defun c-multiple-value-prog1 (form env)
  (list :values-prog1 (convert (cadr form) env) (convert-progn (cddr form) (behind env))))

(defun c-multiple-value-bind (form env)
  (let ((value (convert (caddr form) env)) (inner (copy-env env)) (variables nil)
        (specials (body-specials (cdddr form))))
    (dolist (name (cadr form))
      (push (bind-name name inner nil specials) variables))
    (list :values-bind (reverse variables) value (convert-body (cdddr form) inner))))

(defun c-unwind-protect (form env)
  (list :unwind-protect (convert (cadr form) (behind env)) (convert-progn (cddr form) (behind env))))

;; (handler-case form (type ([variable]) form...)... (:no-error lambda-list form...))
(defun c-handler-case (form env)
  (let ((clauses nil) (no-error nil))
    (dolist (clause (cddr form))
      (cond ((eq (car clause) :no-error)
             (setq no-error (list :closure (convert-function nil (cadr clause) (cddr clause) env))))
            (t
             ;; After its type a clause has a list of one variable or of none, and then forms (issue #465).
             (unless (and (consp (cdr clause))
                          (or (null (cadr clause))
                              (and (consp (cadr clause)) (null (cdr (cadr clause)))
                                   (car (cadr clause)) (symbolp (car (cadr clause))))))
               (problem :program "HANDLER-CASE has the clause ~S: after its type a clause has a list of one variable or of none, and then forms"
                        clause))
             (let* ((inner (copy-env env))
                    (variable (if (consp (cadr clause))
                                  (bind-name (car (cadr clause)) inner nil (body-specials (cddr clause))))))
               (push (list (car clause) variable (convert-body (cddr clause) inner)) clauses)))))
    (list :handler-case (convert (cadr form) env) (reverse clauses) no-error (new-slot (env-fn env)))))

(defun c-eval-when (form env)
  (if (or (member :execute (cadr form)) (member 'eval (cadr form)))
      (convert-progn (cddr form) env)
      (list :const nil)))

(defun c-locally (form env)
  (convert-body (cdr form) (copy-env env)))

(defun c-the (form env)
  (convert (caddr form) env))

(defun c-declare (form env)
  (declare (ignore form env))
  (problem :error "a DECLARE where a form has to be: it belongs at the start of a body"))

;; DEFUN gives the name as it was written: the machine leaves the symbol
;; whose function it has set, which for (SETF name) is another.
(defun c-defun (form env)
  (let* ((name (function-name (cdr form)))
         (set (list :fset (known-as name)
                    (list :closure (convert-function name (caddr form) (cdddr form) env)))))
    ;; The value is the name, which %RETRACED gives: a name that is traced keeps its trace (issue #577).
    #+clara
    (list :progn (list set (convert (list 'cl::%retraced (list 'quote name)) env)))
    #-clara
    (if (consp name)
        (list :progn (list set (list :const name)))
        set)))

;; A macro is a function of the form that calls it and of the environment
;; that the form stands in: the form whole, of which the function takes the
;; subforms apart as the lambda list says, and what it gives is the form to
;; evaluate instead. A parameter after &ENVIRONMENT gets the environment. A
;; lambda list that cannot be taken is said when the macro is called, as
;; the evaluator says it.
(defun convert-expander (name lambda-list body env)
  (let* ((form (gensym)) (environment (gensym))
         (bindings (handler-case (destructure-bindings lambda-list (list '%call 'cdr form) form
                                                       (format nil "#<MACRO ~S>" name) environment)
                     (problem (condition)
                       (list (list (gensym) (list '%fail (problem-kind condition) (problem-text condition))))))))
    ;; the text that the body of the macro begins with is the text of the function that expands it (issue #569)
    (convert-function name (list form environment)
                      (append (if (body-text body) (list (body-text body))) (list (list* 'let* bindings body)))
                      env)))

;; DEFMACRO: the function is made where the form stands, so that it sees
;; the variables there, and becomes the macro of the name.
(defun c-defmacro (form env)
  (let ((name (function-name (cdr form) t)))
    (list :defmacro name (list :closure (convert-expander name (caddr form) (cdddr form) env)))))

;; The text of a DEFVAR, a DEFPARAMETER or a DEFCONSTANT, the string after
;; the value (issue #569): the definition tells %DEFINED-TEXT of
;; lisp/boot.lisp, as the evaluator does, and its value stays the name.
;; Where this file is read by another Lisp there is no such function, and
;; nothing to add.
(defvar *defined-text* (find-symbol "%DEFINED-TEXT" (find-package "COMMON-LISP")))

(defun with-text (node form env)
  (let ((text (cadddr form)))
    (if (and *defined-text* (stringp text))
        (list :progn (list (convert (list *defined-text* (list 'quote (cadr form)) ''variable text) env) node))
        node)))

(defun convert-defvar (form env always)
  (unless (symbolp (cadr form))
    (problem :error "~S cannot be made a variable" (cadr form)))
  (with-text (list :defvar (cadr form) (if (consp (cddr form)) (convert (caddr form) env)) always) form env))

(defun c-defvar (form env)
  (convert-defvar form env nil))

(defun c-defparameter (form env)
  (convert-defvar form env t))

(defun c-defconstant (form env)
  (unless (symbolp (cadr form))
    (problem :error "~S cannot be made a constant" (cadr form)))
  (with-text (list :defconstant (cadr form) (convert (caddr form) env)) form env))

;; Backquote. The form that makes what the backquoted X stands for: a copy
;; of it in which every ,form is the value of the form and the items of the
;; value of every ,@form take its place. Inside another backquote a comma
;; belongs to that one, and stays. Every list is made anew, as the
;; evaluator makes it.
(defun quasi (x depth)
  (if (atom x)
      (list 'quote x)
      (let ((first x) (parts nil) (items nil) (tail nil))
        (cond ((or (eq (car x) *unquote*) (eq (car x) *splice*))
               (cond ((> depth 1) (setq depth (1- depth)))
                     ((eq (car x) *splice*)
                      (problem :error ",@ with no list around it to put the items in"))
                     (t (return-from quasi (cadr x)))))
              ((eq (car x) *quasiquote*) (setq depth (1+ depth))))
        (loop
          (when (atom x)
            (setq tail (list 'quote x))
            (return))
          (let ((item (car x)))
            (cond ((and (eq item *unquote*) (not (eq x first)) (= depth 1))
                   (setq tail (cadr x))       ; (a . ,b) is read as (a unquote b)
                   (return))
                  ((and (= depth 1) (consp item) (eq (car item) *splice*))
                   (when items
                     (push (list* '%call 'list (reverse items)) parts)
                     (setq items nil))
                   (push (cadr item) parts))
                  (t (push (quasi item depth) items))))
          (setq x (cdr x)))
        (cond (parts
               (when items
                 (push (list* '%call 'list (reverse items)) parts))
               (list* '%call 'append (reverse (cons tail parts))))
              ((equal tail '(quote nil))
               (list* '%call 'list (reverse items)))
              (t (list* '%call 'list* (reverse (cons tail items))))))))

(defun c-quasiquote (form env)
  (convert (quasi (cadr form) 1) env))

;; A list taken apart, the way the arguments of a macro are: the bindings
;; of a LET* that give every variable of PATTERN its part of the list that
;; the form SOURCE gives. WHOLE is the form for what a variable after
;; &WHOLE gets, and WHO is what takes the list apart, as an error names it:
;; DESTRUCTURING-BIND, or a macro. ENVIRONMENT is the form for what a
;; variable after &ENVIRONMENT gets, at the top of a macro's lambda list,
;; and NIL anywhere else, where such a variable is refused. That variable
;; is bound before the others, wherever it stands in the list, so that a
;; default before it can ask the environment.
;; () in the place of a parameter is the empty pattern (issue #516): it
;; binds nothing, and what stands in its place has to be the empty list.
(defun bind-pattern (parameter form bindings who)
  (cond ((consp parameter)
         (let ((inner (gensym)))
           (append (reverse (destructure-bindings parameter inner inner who)) (cons (list inner form) bindings))))
        ((null parameter)
         (cons (list (gensym)
                     (list 'if form (list '%fail :program (format nil "~A got too many arguments" who)) nil))
               bindings))
        (t (cons (list parameter form) bindings))))

(defun destructure-bindings (pattern source whole who &optional environment)
  (let ((rest (gensym)) (stage 0) (bindings nil) (keys nil) (keyed nil) (allow nil) (all nil) (asked nil))
    (push (list rest source) bindings)
    (do ((list pattern (cdr list)))
        ((atom list)
         (when list
           (setq bindings (bind-pattern list rest bindings who)
                 all t)))
      (let ((parameter (car list)))
        (cond ((eq parameter '&optional) (setq stage 1))
              ((or (eq parameter '&rest) (eq parameter '&body)) (setq stage 2))
              ((eq parameter '&key) (setq stage 3 keyed t))
              ((eq parameter '&allow-other-keys) (setq allow t))
              ((eq parameter '&aux) (setq stage 4))
              ((eq parameter '&whole)
               (setq list (cdr list))
               (setq bindings (bind-pattern (car list) whole bindings who)))
              ((eq parameter '&environment)
               (unless (and environment (not asked))
                 (problem :error (if environment
                                     "&ENVIRONMENT twice in a macro's lambda list"
                                     "&ENVIRONMENT belongs at the top of a macro's lambda list, and this is another place")))
               (setq list (cdr list)
                     asked (list (car list) environment)))
              ((= stage 0)
               (setq bindings
                     (bind-pattern parameter
                                   (list 'if (list '%call 'consp rest)
                                         (list '%call 'car rest)
                                         (list '%fail :program (format nil "~A got too few arguments" who)))
                                   bindings who))
               (push (list rest (list '%call 'cdr rest)) bindings))
              ((= stage 1)
               (let ((given (gensym)))
                 (push (list given (list '%call 'consp rest)) bindings)
                 (setq bindings
                       (bind-pattern (if (consp parameter) (car parameter) parameter)
                                     (list 'if given (list '%call 'car rest) (if (consp parameter) (cadr parameter)))
                                     bindings who))
                 (push (list rest (list 'if given (list '%call 'cdr rest) rest)) bindings)
                 (when (and (consp parameter) (caddr parameter))
                   (push (list (caddr parameter) given) bindings))))
              ((= stage 2)
               (setq bindings (bind-pattern parameter rest bindings who)
                     all t))
              ((= stage 3)
               (let* ((spec (if (consp parameter) (car parameter) parameter))
                      (key (if (consp spec) (car spec) (keyword-of spec)))
                      (found (gensym)))
                 (push key keys)
                 (push (list found (list '%call 'key-tail rest (list 'quote key))) bindings)
                 (setq bindings
                       (bind-pattern (if (consp spec) (cadr spec) spec)
                                     (list 'if found (list '%call 'car (list '%call 'cdr found))
                                           (if (consp parameter) (cadr parameter)))
                                     bindings who))
                 (when (and (consp parameter) (caddr parameter))
                   (push (list (caddr parameter) (list 'if found t nil)) bindings))))
              (t (push (if (consp parameter) (list (car parameter) (cadr parameter)) (list parameter nil))
                       bindings)))))
    (cond (keyed
           (push (list (gensym)
                       (list 'if (list '%call 'check-keys rest (list 'quote (reverse keys)) (list 'quote allow) who)
                             (list '%fail :program (format nil "~A got an odd number of keyword arguments" who))
                             nil))
                 bindings))
          ((not all)
           (push (list (gensym)
                       (list 'if (list '%call 'consp rest)
                             (list '%fail :program (format nil "~A got too many arguments" who))
                             nil))
                 bindings)))
    (if asked
        (cons asked (reverse bindings))
        (reverse bindings))))

(defun c-destructuring-bind (form env)
  (let ((whole (gensym)))
    (convert (list* 'let* (cons (list whole (caddr form))
                                (destructure-bindings (cadr form) whole whole "DESTRUCTURING-BIND"))
                    (cdddr form))
             env)))

;; What the code that takes a list apart calls while it runs: the rest of a
;; list of keywords and values from KEY on, or NIL; and a look at such a
;; list as a whole, which is true when it has a keyword without a value.
(defun key-tail (plist key)
  (do ((rest plist (if (consp (cdr rest)) (cddr rest) nil))) ((atom rest) nil)
    (when (eq (car rest) key)
      (return rest))))

(defun check-keys (plist keys allow who)
  (cond ((oddp (count-parts plist)) t)
        (t (do ((rest plist (cddr rest))) ((atom rest))
             (when (eq (car rest) :allow-other-keys) ; the first one that the list has counts
               (when (cadr rest)
                 (setq allow t))
               (return)))
           (unless allow
             (do ((rest plist (cddr rest))) ((atom rest))
               (unless (or (member (car rest) keys) (eq (car rest) :allow-other-keys))
                 (error "~A does not take the keyword argument ~S" who (car rest)))))
           nil)))

;; Three forms that only the compiler writes: a call of the function that a
;; name has for everybody, whatever FLET has made of the name where the
;; form stands; an error of a kind, in words; and a condition that is
;; there already, signalled.
(defun c-call (form env)
  (convert-call (cadr form) (cddr form) env))

(defun c-fail (form env)
  (declare (ignore env))
  (list :fail (cadr form) (caddr form)))

(defun c-raise (form env)
  (declare (ignore env))
  (list :call (list :const 'error) (list (list :const (cadr form)))))

(setq *special-forms*
      (list (list 'quote 1 1 'c-quote) (list 'function 1 1 'c-function) (list 'lambda 1 nil 'c-lambda)
            (list 'if 2 3 'c-if) (list 'progn 0 nil 'c-progn) (list 'let 1 nil 'c-let) (list 'let* 1 nil 'c-let*)
            (list 'setq 0 nil 'c-setq) (list 'block 1 nil 'c-block) (list 'return-from 1 2 'c-return-from)
            (list 'tagbody 0 nil 'c-tagbody) (list 'go 1 1 'c-go) (list 'catch 1 nil 'c-catch)
            (list 'throw 2 2 'c-throw) (list 'flet 1 nil 'c-flet) (list 'labels 1 nil 'c-labels)
            (list 'macrolet 1 nil 'c-macrolet) (list 'symbol-macrolet 1 nil 'c-symbol-macrolet)
            (list 'multiple-value-call 1 nil 'c-multiple-value-call)
            (list 'multiple-value-prog1 1 nil 'c-multiple-value-prog1)
            (list 'multiple-value-bind 2 nil 'c-multiple-value-bind)
            (list 'destructuring-bind 2 nil 'c-destructuring-bind) (list 'eval-when 1 nil 'c-eval-when)
            (list 'locally 0 nil 'c-locally) (list 'the 2 2 'c-the) (list 'declare 0 nil 'c-declare)
            (list 'defun 2 nil 'c-defun) (list 'defmacro 2 nil 'c-defmacro) (list 'defvar 1 3 'c-defvar)
            (list 'defparameter 2 3 'c-defparameter) (list 'defconstant 2 3 'c-defconstant)
            (list 'unwind-protect 1 nil 'c-unwind-protect) (list 'handler-case 1 nil 'c-handler-case)
            (list '%call 1 nil 'c-call) (list '%fail 2 2 'c-fail) (list '%raise 1 1 'c-raise)))
(when *quasiquote*
  (push (list *quasiquote* 1 1 'c-quasiquote) *special-forms*))
;; Eight of them have a second name, their own after a %, which is what
;; MACRO-FUNCTION makes of their forms (lisp/boot.lisp, kernel/lisp/eval.c):
;; the same special form to the evaluator, and the same here. The
;; substrate has made the symbols; where this file is read by another
;; Lisp there are none, and nothing to add.
(dolist (name '(defun defmacro defvar defparameter defconstant multiple-value-bind destructuring-bind handler-case))
  (let ((twin (find-symbol (concatenate 'string "%" (symbol-name name)) "COMMON-LISP")))
    (when twin
      (push (cons twin (cdr (assoc name *special-forms*))) *special-forms*))))

;;; The second pass
;;;
;;; The instructions of one function are written in order. *DEPTH* is how
;;; many words they have on the stack above the local variables where the
;;; next one goes, *RECORDS* how many records are in force there and
;;; *BOUND* how many special variables the function has bound: a jump out
;;; of the middle of things has to put all three right for where it goes.
;;;
;;; A form is written for one of four uses of its value. :EFFECT: none, and
;;; nothing is left on the stack. :ONE: its first value, on the stack.
;;; :MULTI: the same, and all of its values where the machine keeps them
;;; (lisp_values). :TAIL: they are the values of the function, which
;;; returns.

(defvar *fn* nil)
(defvar *code* nil)        ; the instructions so far, the last first: (number a b), or a label
(defvar *constants* nil)   ; what they name, the last first
(defvar *depth* 0)
(defvar *deepest* 0)
(defvar *records* 0)
(defvar *bound* 0)

(defun emit (name &optional (a 0) (b 0))
  (let ((effect (get name 'effect)))
    (push (list (get name 'opcode) a b) *code*)
    (setq *depth* (+ *depth* (cond ((eq effect :a) (- a))
                                   ((eq effect :b) (- 1 b))
                                   ((eq effect :spread) (1- a))
                                   (t effect))))
    (when (> *depth* *deepest*)
      (setq *deepest* *depth*))))

;; A place in the instructions that a jump can name before it is known
;; where it is.
(defun label ()
  (list :label nil))

(defun place (label)
  (push label *code*))

;; Which of the function's constants an object is: the one that is there
;; already, if it is the same object.
(defun constant (object)
  (let ((found (member object *constants*)))
    (cond (found (length (cdr found)))
          (t (push object *constants*)
             (1- (length *constants*))))))

(defun gen (node mode)
  (let ((depth *depth*))
    (funcall (get (car node) 'generator) node mode)
    (setq *depth* (if (or (eq mode :one) (eq mode :multi)) (1+ depth) depth))))

;; One value is on the stack, and that is the form done. ALL says that the
;; machine has all of its values too.
(defun done (mode all)
  (cond ((eq mode :effect) (emit :drop 1))
        ((eq mode :multi) (unless all (emit :one)))
        ((eq mode :tail) (emit (if all :return :return-one)))))

(defun cell-p (variable)
  (and (var-captured variable) (var-assigned variable)))

;; What the function has of a variable: its slot, or its place among the
;; values that the function closes over.
(defun gen-raw (variable)
  (if (eq (var-fn variable) *fn*)
      (emit :local (var-slot variable))
      (emit :closed (position variable (fn-closed *fn*)))))

(defun gen-ref (variable)
  (gen-raw variable)
  (when (cell-p variable)
    (emit :cell-ref)))

;; The value on top of the stack goes into a variable,
(defun gen-set (variable)
  (cond ((cell-p variable) (gen-raw variable) (emit :cell-set))
        (t (emit :set-local (var-slot variable)))))

;; or into a new binding of one.
(defun gen-bind (variable)
  (cond ((symbolp variable)
         (emit :bind (constant variable))
         (setq *bound* (1+ *bound*)))
        ((cell-p variable)
         (emit :cell)
         (emit :set-local (var-slot variable)))
        (t (emit :set-local (var-slot variable)))))

;; The bindings of special variables that were made since BOUND are undone,
;; unless the function is about to return, which undoes them all.
(defun unbind-to (bound mode)
  (when (and (> *bound* bound) (not (eq mode :tail)))
    (emit :unbind (- *bound* bound)))
  (setq *bound* bound))

;; Control is about to jump to where RECORDS records were in force, BOUND
;; special variables bound and the stack DEPTH deep. With VALUE, what is on
;; top goes along.
(defun leave (records bound depth value)
  (when (> *records* records)
    (emit :unlink (- *records* records)))
  (when (> *bound* bound)
    (emit :unbind (- *bound* bound)))
  (let ((extra (- *depth* depth (if value 1 0))))
    (when (> extra 0)
      (emit (if value :nip :drop) extra))))

(defun g-const (node mode)
  (unless (eq mode :effect)
    (emit :const (constant (cadr node)))
    (done mode nil)))

(defun g-ref (node mode)
  (unless (eq mode :effect)
    (gen-ref (cadr node))
    (done mode nil)))

(defun g-special (node mode)
  (emit :special (constant (cadr node)))
  (done mode nil))

(defun g-function (node mode)
  (emit :function (constant (cadr node)))
  (done mode nil))

(defun g-setq (node mode)
  (gen (caddr node) :one)
  (unless (eq mode :effect)
    (emit :dup))
  (gen-set (cadr node))
  (unless (eq mode :effect)
    (done mode nil)))

(defun g-set-special (node mode)
  (gen (caddr node) :one)
  (unless (eq mode :effect)
    (emit :dup))
  (emit :set-special (constant (cadr node)))
  (unless (eq mode :effect)
    (done mode nil)))

(defun g-if (node mode)
  (let ((otherwise (label)) (end (label)) (depth *depth*))
    (gen (cadr node) :one)
    (emit :jump-if-nil otherwise)
    (gen (caddr node) mode)
    (unless (eq mode :tail)
      (emit :jump end))
    (place otherwise)
    (setq *depth* depth)
    (gen (cadddr node) mode)
    (place end)))

(defun g-progn (node mode)
  (do ((nodes (cadr node) (cdr nodes))) ((null (cdr nodes)) (gen (car nodes) mode))
    (gen (car nodes) :effect)))

(defun g-call (node mode)
  (gen (cadr node) :one)
  (dolist (argument (caddr node))
    (gen argument :one))
  (emit :call (length (caddr node)))
  (done mode t))

;; A function in C that the machine has an instruction for: its arguments,
;; and the instruction.
(defun g-known (node mode)
  (dolist (argument (caddr node))
    (gen argument :one))
  (emit (cadr node))
  (done mode t))

;; A function inside this one is made: what it closes over is pushed, each
;; as this function has it, and goes into the new function.
(defun g-closure (node mode)
  (let* ((fn (cadr node)) (code (generate fn)))
    (dolist (variable (fn-closed fn))
      (gen-raw variable))
    (emit :closure (constant code) (length (fn-closed fn)))
    (done mode nil)))

;; A variable that is not special is bound as soon as its value is there:
;; no form of the same LET can see it. The special ones of a LET wait until
;; every value has been worked out.
(defun g-let (node mode)
  (let ((bound *bound*) (waiting nil))
    (dolist (binding (caddr node))
      (gen (cdr binding) :one)
      (if (and (symbolp (car binding)) (not (cadr node)))
          (push (car binding) waiting)
          (gen-bind (car binding))))
    (dolist (variable waiting)
      (gen-bind variable))
    (gen (cadddr node) mode)
    (unbind-to bound mode)))

(defun g-labels (node mode)
  (dolist (binding (cadr node))
    (when (cell-p (car binding))
      (emit :const (constant nil))
      (emit :cell)
      (emit :set-local (var-slot (car binding)))))
  (dolist (binding (cadr node))
    (gen (cdr binding) :one)
    (gen-set (car binding)))
  (gen (caddr node) mode))

;; A block always has its value on the stack where it ends, since that is
;; where the machine leaves the value of a RETURN-FROM that came the long
;; way. One that is the last thing a function does needs no end at all:
;; whoever leaves it returns from the function.
(defun g-block (node mode)
  (let* ((blk (cadr node)) (end (label)) (inside (if (eq mode :effect) :one mode)))
    (when (and (blk-dynamic blk) (eq inside :tail))
      (setq inside :multi))
    (setf (blk-label blk) end
          (blk-depth blk) *depth*
          (blk-records blk) *records*
          (blk-bound blk) *bound*
          (blk-mode blk) inside)
    (cond ((blk-dynamic blk)
           (emit :block end (var-slot (blk-tag blk)))
           (setq *records* (1+ *records*))
           (gen (caddr node) inside)
           (emit :unlink 1)
           (emit :nip 6)
           (setq *records* (1- *records*))
           (place end)
           (cond ((eq mode :tail) (emit :return))
                 ((eq mode :effect) (emit :drop 1))))
          (t (gen (caddr node) inside)
             (place end)
             (when (eq mode :effect)
               (emit :drop 1))))))

(defun g-return-from (node mode)
  (declare (ignore mode))
  (let ((blk (cadr node)))
    (gen (caddr node) (blk-mode blk))
    (unless (eq (blk-mode blk) :tail)
      (leave (blk-records blk) (blk-bound blk) (blk-depth blk) t)
      (emit :jump (blk-label blk)))))

(defun g-return-to (node mode)
  (declare (ignore mode))
  (let ((blk (cadr node)))
    (gen-ref (blk-tag blk))
    (gen (caddr node) :multi)
    (emit :return-to (constant (blk-name blk)))))

;; A tagbody that is left the long way keeps its record while control is
;; inside it: the machine comes back to the instruction after TAGBODY with
;; the number of the tag on the stack, and DISPATCH sends it on.
(defun g-tagbody (node mode)
  (let ((tb (cadr node)) (places nil))
    (dotimes (i (tb-count tb))
      (push (label) places))
    (setf (tb-places tb) places)
    (when (tb-dynamic tb)
      (let ((landing (label)) (body (label)))
        (emit :tagbody landing (var-slot (tb-tag tb)))
        (setq *records* (1+ *records*))
        (emit :jump body)
        (place landing)
        (setq *depth* (1+ *depth*))
        (when (> *depth* *deepest*)
          (setq *deepest* *depth*))
        (emit :dispatch (tb-count tb))
        (dolist (place places)
          (emit :jump place))
        (place body)))
    (setf (tb-depth tb) *depth*
          (tb-records tb) *records*
          (tb-bound tb) *bound*)
    (dolist (item (caddr node))
      (if (eq (car item) :tag)
          (place (nth (cadr item) places))
          (gen item :effect)))
    (when (tb-dynamic tb)
      (emit :unlink 1)
      (emit :drop 6)
      (setq *records* (1- *records*)))
    (unless (eq mode :effect)
      (emit :const (constant nil))
      (done mode nil))))

(defun g-go (node mode)
  (declare (ignore mode))
  (let ((tb (cadr node)))
    (leave (tb-records tb) (tb-bound tb) (tb-depth tb) nil)
    (emit :jump (nth (caddr node) (tb-places tb)))))

(defun g-go-to (node mode)
  (declare (ignore mode))
  (gen-ref (tb-tag (cadr node)))
  (emit :go-to (caddr node) (constant (cadddr node))))

(defun g-catch (node mode)
  (let ((landing (label)))
    (gen (cadr node) :one)
    (emit :catch landing)
    (setq *records* (1+ *records*))
    (gen (caddr node) (if (or (eq mode :effect) (eq mode :one)) :one :multi))
    (emit :unlink 1)
    (emit :nip 6)
    (setq *records* (1- *records*))
    (place landing)
    (cond ((eq mode :tail) (emit :return))
          ((eq mode :effect) (emit :drop 1)))))

(defun g-throw (node mode)
  (declare (ignore mode))
  (gen (cadr node) :one)
  (gen (caddr node) :multi)
  (emit :throw))

;; The cleanup is written once. Control comes to it from the end of the
;; form and, when the form is left any other way, from the machine, with
;; the same things on the stack (cleanup, kernel/lisp/vm.c).
(defun g-unwind-protect (node mode)
  (let ((cleanup (label)) (depth *depth*))
    (emit :protect cleanup)
    (setq *records* (1+ *records*))
    (gen (cadr node) :multi)
    (emit :cleanup)
    (place cleanup)
    (gen (caddr node) :effect)
    (emit :cleanup-end)
    (setq *records* (1- *records*))
    (setq *depth* (1+ depth))
    (done mode t)))

;; The arguments are as many as the forms have values, which a local
;; variable counts.
(defun g-values-call (node mode)
  (let ((counter (cadddr node)) (depth *depth*))
    (gen (cadr node) :one)
    (emit :const (constant 0))
    (emit :set-local counter)
    (dolist (argument (caddr node))
      (gen argument :multi)
      (emit :values-push counter))
    (emit :values-call counter)
    (setq *depth* (1+ depth))
    (done mode t)))

(defun g-values-prog1 (node mode)
  (cond ((or (eq mode :effect) (eq mode :one))
         (gen (cadr node) mode)
         (gen (caddr node) :effect))
        (t (let ((depth *depth*))
             (gen (cadr node) :multi)
             (emit :values-save)
             (gen (caddr node) :effect)
             (emit :values-restore)
             (setq *depth* (1+ depth))
             (done mode t)))))

(defun g-values-bind (node mode)
  (let ((variables (cadr node)) (bound *bound*))
    (cond ((null variables) (gen (caddr node) :effect))
          (t (gen (caddr node) :multi)
             (emit :values-spread (length variables))
             (dolist (variable (reverse variables))
               (gen-bind variable))))
    (gen (cadddr node) mode)
    (unbind-to bound mode)))

;; The record names the types of the clauses, each with its number. When
;; one of them takes a condition, the machine comes back with the condition
;; and that number on the stack. The function of a :NO-ERROR clause waits
;; under the record for the values of the form.
(defun g-handler-case (node mode)
  (let* ((clauses (caddr node)) (no-error (cadddr node)) (counter (nth 4 node))
         (end (label)) (landing (label)) (depth *depth*) (places nil) (types nil) (which 0)
         (inside (cond (no-error :multi) ((eq mode :effect) :one) ((eq mode :tail) :multi) (t mode))))
    (when no-error
      (gen no-error :one)
      (emit :const (constant 0))
      (emit :set-local counter))
    (cond (clauses
           (dolist (clause clauses)
             (push (cons (car clause) which) types)
             (push (label) places)
             (setq which (1+ which)))
           (emit :handler landing (constant (reverse types)))
           (setq *records* (1+ *records*))
           (gen (cadr node) inside)
           (emit :unlink 1)
           (emit :nip 6)
           (setq *records* (1- *records*)))
          (t (gen (cadr node) inside)))
    (when no-error
      (emit :values-push counter)
      (emit :values-call counter)
      (setq *depth* (1+ depth)))
    (done mode (or no-error (eq inside :multi)))
    (when clauses
      (unless (eq mode :tail)
        (emit :jump end))
      (place landing)
      (setq *depth* (+ depth (if no-error 3 2)))
      (when (> *depth* *deepest*)
        (setq *deepest* *depth*))
      (emit :dispatch (length clauses))
      (dolist (place places)
        (emit :jump place))
      (dolist (clause clauses)
        (let ((bound *bound*))
          (place (car places))
          (setq places (cdr places))
          (setq *depth* (+ depth (if no-error 2 1)))
          (when no-error
            (emit :nip 1))
          (if (cadr clause)
              (gen-bind (cadr clause))
              (emit :drop 1))
          (gen (caddr clause) mode)
          (unbind-to bound mode)
          (unless (eq mode :tail)
            (emit :jump end))))
      (place end))))

(defun g-fail (node mode)
  (declare (ignore mode))
  (emit :fail (position (cadr node) '(:error :program :control)) (constant (caddr node))))

(defun g-fset (node mode)
  (gen (caddr node) :one)
  (emit :fset (constant (cadr node)))
  (done mode nil))

(defun g-defmacro (node mode)
  (gen (caddr node) :one)
  (emit :defmacro (constant (cadr node)))
  (done mode nil))

(defun g-defvar (node mode)
  (let ((name (constant (cadr node))) (value (caddr node)) (skip (label)))
    (emit :defvar name)
    (cond ((null value) (emit :drop 1))
          ((cadddr node)
           (emit :drop 1)
           (gen value :one)
           (emit :set-special name))
          (t (emit :jump-if-nil skip)
             (gen value :one)
             (emit :set-special name)
             (place skip)))
    (emit :const name)
    (done mode nil)))

(defun g-defconstant (node mode)
  (gen (caddr node) :one)
  (emit :defconstant (constant (cadr node)))
  (done mode nil))

(dolist (row '((:const g-const) (:ref g-ref) (:special g-special) (:function g-function) (:setq g-setq)
               (:set-special g-set-special) (:if g-if) (:progn g-progn) (:call g-call) (:known g-known)
               (:closure g-closure)
               (:let g-let) (:labels g-labels) (:block g-block) (:return-from g-return-from)
               (:return-to g-return-to) (:tagbody g-tagbody) (:go g-go) (:go-to g-go-to) (:catch g-catch)
               (:throw g-throw) (:unwind-protect g-unwind-protect) (:values-call g-values-call)
               (:values-prog1 g-values-prog1) (:values-bind g-values-bind) (:handler-case g-handler-case)
               (:fail g-fail) (:fset g-fset) (:defmacro g-defmacro) (:defvar g-defvar)
               (:defconstant g-defconstant)))
  (setf (get (car row) 'generator) (cadr row)))

;; The parameter whose argument is in a slot: bound, if it is special, and
;; in a cell, if it is shared and set.
(defun gen-parameter (variable slot)
  (cond ((symbolp variable)
         (emit :local slot)
         (gen-bind variable))
        ((cell-p variable)
         (emit :local slot)
         (emit :cell)
         (emit :set-local slot))))

(defun gen-steps (fn)
  (dolist (step (fn-steps fn))
    (let ((kind (car step)) (variable (cadr step)))
      (cond ((or (eq kind :required) (eq kind :rest))
             (gen-parameter variable (caddr step)))
            ((eq kind :aux)
             (gen (caddr step) :one)
             (gen-bind variable))
            (t (let ((slot (caddr step)) (supplied (nth 4 step)) (given (label)))
                 (when supplied
                   (emit :supplied slot))
                 (emit :jump-if-supplied given slot)
                 (gen (cadddr step) :one)
                 (emit :set-local slot)
                 (place given)
                 (gen-parameter variable slot)
                 (when supplied
                   (gen-bind supplied))))))))

;; The names of the variables of FN by their places, for the debugger
;; (LISP_CODE_VARIABLES, kernel/lisp/lisp.h): an item for each slot and
;; then for each value that the function closes over, which is the
;; variable's name, (name) when the variable is kept in a cell, or NIL. A
;; place of no variable with a name, such as the tag of a block, has NIL,
;; and so does a function of FLET, which is a variable to the compiler
;; and no variable to a program. NIL when no place has a name.
;;
;; A variable of FN itself that a function inside FN keeps a copy of is
;; (name . T): a set of its slot does not reach that copy (issue #727). A
;; name in no package, which a macro makes with GENSYM, is NIL, and
;; (NIL) in a cell: no form can name the variable, and the names would be
;; all that keeps the symbol (issue #729). The vector ends at its last
;; item that is not NIL, and two functions with the same names in the same
;; places mostly share one vector (shared-names).
(defun variable-names (fn)
  (let ((names (make-array (+ (fn-slots fn) (length (fn-closed fn))) :initial-element nil)) (end 0))
    (flet ((name (variable at own)
             (let ((name (if (symbol-package (var-name variable)) (var-name variable) nil)))
               (when (or name (cell-p variable))
                 (setq end (max end (1+ at))))
               (cond ((cell-p variable) (list name))
                     ((and own name (var-captured variable)) (cons name t))
                     (t name)))))
      (dolist (variable (fn-named fn))
        (setf (aref names (var-slot variable)) (name variable (var-slot variable) t)))
      (let ((at (fn-slots fn)))
        (dolist (variable (fn-closed fn))
          (when (member variable (fn-named (var-fn variable)))
            (setf (aref names at) (name variable at nil)))
          (setq at (1+ at)))))
    (and (> end 0) (shared-names (if (= end (length names)) names (subseq names 0 end))))))

;; The vectors of names that the compiler made last, by a number of their
;; items (issue #729). Most functions with the same names in the same
;; places then share one vector, such as the 1,700 readers and writers of
;; slots of structures: (OBJECT) and (OBJECT VALUE). Only names of the
;; package COMMON-LISP come here. That package is never gone, so this
;; keeps no symbol that would go otherwise, and no function or value of
;; one. A table of all the names would also cost more than it gives back.
;;
;; Issue #739 asked whether other packages could share here too. A cache of
;; the packages that DELETE-PACKAGE cannot delete (COMMON-LISP, KEYWORD,
;; COMMON-LISP-USER, CLARA, CLARA.UNSAFE) would keep no symbol of a package
;; that is gone, and stays inside this file, but it gives back nothing: the
;; heap in use at a first prompt was 5,689 KiB both ways. The 9 KiB that the
;; share of every package would give back (51 KiB against 42 KiB) is in the
;; names of deletable packages, such as CLARA.WINDOWS. A cache of those
;; keeps their symbols, functions and values after DELETE-PACKAGE, as the
;; native self-test showed. Only a hook that empties this cache on
;; DELETE-PACKAGE (in lisp/boot.lisp, not here) could give it back safely.
;; So this stays as it is.
(defvar *names-made* (make-array 512 :initial-element nil))
(defvar *names-package* (find-package "COMMON-LISP"))

(defun shared-names (names)
  (let ((at (length names)))
    (dotimes (i (length names))
      (let* ((item (aref names i)) (name (if (consp item) (car item) item)))
        (unless (or (null name) (eq (symbol-package name) *names-package*))
          (return-from shared-names names))
        (setq at (logand (+ (* at 31) (sxhash name) (if (consp item) (if (cdr item) 2 1) 0)) #xffffff))))
    (let ((made (aref *names-made* (setq at (logand at 511)))))
      (if (equalp made names)
          made
          (setf (aref *names-made* at) names)))))

;; The instructions as the machine takes them, a word each, with every
;; label the number of the instruction that it stands before; and with them
;; the rest of what code is (enum lisp_code, kernel/lisp/lisp.h).
(defun assemble (fn)
  (let ((items (reverse *code*)) (at 0) (words nil))
    (dolist (item items)
      (if (eq (car item) :label)
          (setf (cadr item) at)
          (setq at (1+ at))))
    (dolist (item items)
      (unless (eq (car item) :label)
        (let ((a (cadr item)))
          (push (+ (car item) (ash (if (consp a) (cadr a) a) 8) (ash (caddr item) 32)) words))))
    (vector (apply #'vector (reverse words)) (apply #'vector (reverse *constants*))
            (fn-name fn) (fn-lambda-list fn) (fn-required fn) (fn-optional fn) (fn-rest fn)
            (if (fn-keyed fn) (apply #'vector (fn-keys fn)) nil) (fn-allow fn)
            (fn-slots fn) *deepest* (length (fn-closed fn)) nil (variable-names fn))))

;; What marks the text of a function among the constants of its code: the
;; last constant is (mark . text) then. No instruction names it, and
;; nothing that a program writes is this object.
(defvar *text-mark* (make-symbol "TEXT"))

(defun generate (fn)
  (let ((*fn* fn) (*code* nil) (*constants* nil) (*depth* 0) (*deepest* 0) (*records* 0) (*bound* 0))
    (gen-steps fn)
    (gen (fn-body fn) :tail)
    (when (fn-text fn)
      (push (cons *text-mark* (fn-text fn)) *constants*))
    (assemble fn)))

;;; What the compiler is to the rest of the system

;; What makes code for the processor of what the compiler has made, once
;; there is such a thing (lisp/native.lisp): a function of the code, which
;; decides for itself whether to, or NIL.
(defvar *translator* nil)

;; A compiled function of a LAMBDA form that stands by itself: no variable
;; and no function around it is in sight. NAME is the function's own, and
;; that of a block around its body.
(defun compile-lambda (form &optional name)
  (unless (and (consp form) (eq (car form) 'lambda) (consp (cdr form)))
    (error "the compiler takes a LAMBDA form, and ~S is not one" form))
  (let ((code (generate (convert-function name (cadr form) (cddr form) (make-env)))))
    (when *translator*
      (funcall *translator* code))
    (clara.unsafe:make-compiled-function code)))

;; The values of a form, like EVAL, with the form compiled first. The
;; forms at the top level are taken one at a time, as the forms of a file
;; are (issue #627): the forms of a PROGN, of an EVAL-WHEN that says
;; :EXECUTE, of a LOCALLY, a MACROLET and a SYMBOL-MACROLET, and what a
;; macro makes of the form. Each is evaluated before the next is compiled,
;; so that a DEFVAR or a DEFMACRO counts for the forms after it.
;;
;; This function calls the code of a form itself, and has the form as
;; its one parameter: that is what the debugger shows of a form from a
;; prompt. The forms inside a MACROLET, a SYMBOL-MACROLET or a LOCALLY
;; with declarations go through EVALUATE-INSIDE.
(defun evaluate (form)
  (multiple-value-bind (parts wrappers env taken) (top-level-parts form nil nil)
    (cond ((and taken wrappers)
           (evaluate-inside parts wrappers env))
          (taken
           (let ((values (list nil)))
             (dolist (part parts)
               (setq values (multiple-value-list (evaluate part))))
             (values-list values)))
          ((and (consp form) (symbolp (car form)) (not (assoc (car form) *special-forms*)))
           (multiple-value-bind (expansion expanded) (macroexpand-1 form)
             (if expanded
                 (evaluate expansion)
                 (funcall (compile-lambda (list 'lambda nil form))))))
          (t (funcall (compile-lambda (list 'lambda nil form)))))))

;; The same for forms that stand inside MACROLET, SYMBOL-MACROLET and
;; LOCALLY forms at the top level. WRAPPERS has those forms, each without
;; its body and the outermost first. ENV has what they put in sight, or
;; is NIL when all of them are LOCALLY forms. The compiler gets each form
;; inside those forms again.
(defun evaluate-inside (parts wrappers env)
  (let ((values (list nil)))
    (dolist (part parts)
      (setq values
            (multiple-value-list
             (multiple-value-bind (inner-parts inner-wrappers inner-env taken) (top-level-parts part wrappers env)
               (cond (taken
                      (evaluate-inside inner-parts inner-wrappers inner-env))
                     ((and (consp part) (symbolp (car part)) (not (assoc (car part) *special-forms*)))
                      (multiple-value-bind (expansion expanded) (macroexpand-1 part (if env (environment env)))
                        (if expanded
                            (evaluate-inside (list expansion) wrappers env)
                            (funcall (compile-lambda (list 'lambda nil (wrapped part wrappers)))))))
                     (t (funcall (compile-lambda (list 'lambda nil (wrapped part wrappers))))))))))
    (values-list values)))

;; The forms that a form at the top level holds, and the wrappers and the
;; ENV for them. The fourth value says that the form is one that holds
;; forms at the top level. A PROGN does, as before. A form of the four
;; others does when it is correct: one that is not goes to the compiler
;; whole, and fails in its usual words.
(defun top-level-parts (form wrappers env)
  (let ((head (if (consp form) (car form))))
    (cond ((eq head 'progn)
           (values (cdr form) wrappers env t))
          ((not (and (member head '(eval-when locally macrolet symbol-macrolet)) (ends-in-nil-p form)))
           (values nil wrappers env nil))
          ((eq head 'eval-when)
           (cond ((not (and (consp (cdr form)) (ends-in-nil-p (cadr form))))
                  (values nil wrappers env nil))
                 ((or (member :execute (cadr form)) (member 'eval (cadr form)))
                  (values (cddr form) wrappers env t))
                 (t (values nil wrappers env t))))
          ((eq head 'locally)
           (multiple-value-bind (declarations body) (declarations-first (cdr form))
             (values body
                     (if declarations (append wrappers (list (cons 'locally declarations))) wrappers)
                     env t)))
          ((consp (cdr form))
           (multiple-value-bind (declarations body) (declarations-first (cddr form))
             (let* ((wrapper (list* head (cadr form) declarations))
                    (inner (wrapper-env wrapper (or env (make-env)))))
               (if inner
                   (values body (append wrappers (list wrapper)) inner t)
                   (values nil wrappers env nil)))))
          (t (values nil wrappers env nil)))))

;; A form inside its wrappers.
(defun wrapped (form wrappers)
  (dolist (wrapper (reverse wrappers) form)
    (setq form (append wrapper (list form)))))

(defun ends-in-nil-p (list)
  (loop
    (cond ((null list) (return t))
          ((atom list) (return nil)))
    (setq list (cdr list))))

;; The declarations that a body begins with, and the forms after them.
(defun declarations-first (body)
  (let ((declarations nil))
    (loop
      (if (and (consp body) (consp (car body)) (eq (car (car body)) 'declare))
          (setq declarations (cons (car body) declarations)
                body (cdr body))
          (return (values (reverse declarations) body))))))

;; What a MACROLET or a SYMBOL-MACROLET without its body puts in sight, or
;; NIL when the form is not correct.
(defun wrapper-env (wrapper env)
  (handler-case (if (eq (car wrapper) 'macrolet)
                    (macrolet-env wrapper env)
                    (symbol-macrolet-env wrapper env))
    (error () nil)))

;;; The listing of a compiled function, for DISASSEMBLE

(defun padded (value width)
  (let ((text (princ-to-string value)))
    (concatenate 'string text (subseq "        " 0 (max 1 (- width (length text)))))))

(defun code-title (code)
  (or (aref code 2) (list 'lambda (aref code 3))))

(defun list-operand (kind operand constants)
  (cond ((null kind))
        ((eq kind :constant) (format t " ~S" (aref constants operand)))
        ((eq kind :code) (format t " ~S" (code-title (aref constants operand))))
        (t (format t " ~D" operand))))

;; The instructions of code, one to a line: its number, what it does, and
;; its operands, a constant as itself. The functions inside it follow, each
;; in the same way.
(defun list-code (code)
  (let ((instructions (aref code 0)) (constants (aref code 1)) (inner nil))
    (format t "~S: ~D local variable~A, ~D word~A of stack~A~%" (code-title code)
            (aref code 9) (if (= (aref code 9) 1) "" "s") (aref code 10) (if (= (aref code 10) 1) "" "s")
            (if (clara.unsafe:native-code-bytes code) ", translated for the processor" ""))
    (dotimes (at (length instructions))
      (let* ((word (aref instructions at))
             (row (nth (logand word 255) *operations*))
             (a (logand (ash word -8) #xffffff)))
        (format t "~A~A" (padded at 4) (symbol-name (car row)))
        (list-operand (caddr row) a constants)
        (list-operand (cadddr row) (ash word -32) constants)
        (terpri)
        (when (eq (caddr row) :code)
          (push (aref constants a) inner))))
    (dolist (code (reverse inner))
      (list-code code))))

(defun list-function (function)
  (let ((code (clara.unsafe:compiled-function-code function)))
    (fresh-line)
    (if code
        (list-code code)
        (format t "~S is written in C, and there is no listing of it here~%" function))
    nil))

;; The text that a compiled function's body began with, or NIL: for
;; DOCUMENTATION (lisp/clos.lisp). The evaluator's functions have their
;; bodies to read it in, and a compiled one has it here.
(defun function-text (function)
  (let ((code (clara.unsafe:compiled-function-code function)))
    (when code
      (let* ((constants (aref code 1)) (count (length constants))
             (last (if (plusp count) (aref constants (1- count)))))
        (if (and (consp last) (eq (car last) *text-mark*))
            (cdr last))))))

(clara:provide-compiler :compile 'compile-lambda :list 'list-function :evaluate 'evaluate :text 'function-text)
