;;;; clos.lisp: classes, generic functions and methods
;;;;
;;;; The part of Common Lisp that is called its object system. A class says
;;;; what its instances hold, their slots, and which classes it is a kind
;;;; of; a generic function is a function whose behaviour is put together
;;;; from methods, each written for arguments of some classes; and a call
;;;; runs the methods that fit the arguments it was given, the most
;;;; specific first. How they are put together is the method combination
;;;; of the generic function: the standard one, one of the nine others
;;;; that the language begins with, or one that
;;;; DEFINE-METHOD-COMBINATION defined.
;;;;
;;;; Everything here is Lisp. An instance is a structure of three slots:
;;;; its class, the names of its slots in the order of their values, and
;;;; the values, in a vector of their own, so that an instance can be given
;;;; other slots when its class is defined again, and when it is given
;;;; another class (CHANGE-CLASS). A class and a method are structures
;;;; too. A generic function is a function, the one that is
;;;; called under its name: it hands the arguments on (DISPATCH), and it
;;;; carries a structure with what a generic function keeps, its methods
;;;; among it, which is what makes it a generic function to CLASS-OF and
;;;; to the printer. What the methods that fit a list of classes come to,
;;;; one function, is worked out the first time such arguments arrive and
;;;; kept there until a method or a class changes.
;;;;
;;;; The names that Common Lisp has for all this are symbols of
;;;; COMMON-LISP, which this file exports from there, as lisp/boot.lisp
;;;; does for its part of the language; what is its own is in CLARA.CLOS.
;;;; So this is the second file that SBCL cannot load as it stands: it has
;;;; every one of these names already, and they are not to be given another
;;;; meaning. The host tests read the file a form at a time into a package
;;;; in which those names are symbols of its own, and hold what it does
;;;; against what SBCL's object system does with the same forms
;;;; (tools/objects.txt).

(in-package "COMMON-LISP")

;;; A name that is exported here is one that COMMON-LISP did not have: the
;;; host tests make each of them a symbol of their own before they read on,
;;; so a name that the language has already, and that this file calls,
;;; must not be in the list.
(export '(defclass defgeneric defmethod
          make-instance initialize-instance reinitialize-instance shared-initialize
          change-class update-instance-for-different-class
          update-instance-for-redefined-class make-instances-obsolete
          slot-value slot-boundp slot-makunbound slot-exists-p with-slots with-accessors
          slot-unbound slot-missing unbound-slot unbound-slot-instance
          call-next-method next-method-p no-applicable-method no-next-method
          define-method-combination call-method make-method method-qualifiers
          invalid-method-error method-combination-error method-combination standard
          class-of find-class class-name typep type-of typecase etypecase
          print-object print-unreadable-object
          standard-object standard-class built-in-class structure-class structure-object class
          generic-function standard-generic-function method standard-method
          number real rational integer fixnum character symbol keyword boolean
          sequence array package stream satisfies))

(defpackage "CLARA.CLOS"
  (:use "COMMON-LISP"))
(in-package "CLARA.CLOS")

;;; What the substrate knows, and SBCL in its place: the host tests define
;;; these ten themselves, from what SBCL knows, before they read on
;;; (lisp/host/objects.lisp).
;;;
;;; KIND-OF is what an object is to the substrate, as the name of a class:
;;; INTEGER, CONS, the name of a structure's type, the type of a condition,
;;; and T for what has no class of its own. CARRY gives a function a
;;; structure to carry and gives back the function that carries it, which
;;; is the only one to use from then on; CARRIED is that structure, and
;;; NIL for a function that carries none and for what is no function. To
;;; KIND-OF such a function is what the structure is, and the printer asks
;;; PRINT-OBJECT for it as it does for the structure. STRUCTURE-SLOTS is
;;; true of the name of a structure's type, and CONDITION-PARENTS gives the
;;; types above a type of condition, or :NONE for a name that is no such
;;; type. FUNCTION-NAMED and INSTALL-FUNCTION are the function of a name,
;;; which is a symbol or (SETF symbol). PRINTED-BY-METHOD tells the printer
;;; to ask PRINT-OBJECT for the structures of a type, and PLAIN-TEXT is a
;;; structure as the printer writes it when it asks nobody, and a function
;;; that carries one as the function that it is. ADDRESS-OF is where an
;;; object lies in the heap, a number that it keeps for as long as it is
;;; there, and NIL for an integer or a character, which lie nowhere.
#+clara
(progn
  (defun kind-of (object)
    (cl::%type-of object))

  (defun carry (function structure)
    (cl::%set-function-structure function structure))

  (defun carried (object)
    (cl::%function-structure object))

  (defun address-of (object)
    (cl::%address object))

  (defun structure-slots (name)
    (get name 'cl::%structure))

  (defun condition-parents (name)
    (let ((known (get name 'cl::%condition)))
      (if known (car known) :none)))

  (defun function-symbol (name)
    (if (consp name) (cl::%setf-name (cadr name)) name))

  (defun function-named (name)
    (let ((symbol (function-symbol name)))
      (if (fboundp symbol) (symbol-function symbol))))

  (defun install-function (name function)
    (setf (symbol-function (function-symbol name)) function))

  (defun printed-by-method (name)
    (setf (get name 'cl::%printed) t))

  (defun plain-text (object)
    (let ((slots (structure-slots (kind-of object))))
      (cond ((not (and slots (get (car slots) 'cl::%printed)))
             (prin1-to-string object))
            ((functionp object)
             (format nil "#<FUNCTION ~S>" (nth-value 2 (function-lambda-expression object))))
            (t
             (let ((index -1))
               (format nil "#S(~S~A)" (car slots)
                       (apply #'concatenate 'string
                              (mapcar (lambda (slot)
                                        (setq index (1+ index))
                                        (format nil " :~A ~S" slot (cl::%structure-ref object (car slots) index)))
                                      (cdr slots))))))))))

;;; What a slot holds that has no value.
(defvar *unbound* (make-symbol "UNBOUND"))

;;; This goes up when a class is defined again, and when the instances of
;;; one are told that they are obsolete. A class and a generic function
;;; remember at which count they last worked out what they keep, and work
;;; it out again when they find that the count has moved on.
(defvar *epoch* 0)

;;; The four kinds of object. The slots of an instance are in a vector of
;;; their own, in the order of LAYOUT, which is the vector of names that
;;; its class had when the values were last put in order. The structure of
;;; a generic function is what the function carries, and stays in this
;;; file: what a program is given, and gives, is the function (GENERIC-OF).
(defstruct standard-object class layout slots)

(defstruct class
  name
  kind                       ; STANDARD-CLASS, BUILT-IN-CLASS or STRUCTURE-CLASS: the name of the class of this class
  direct-superclasses        ; the classes that it was defined as a kind of, in that order
  direct-slots               ; the slots that its own definition names
  direct-default-initargs    ; (keyword function) for each of its :DEFAULT-INITARGS
  precedence-list            ; the class, and every class above it, the most specific first
  slots                      ; every slot of an instance, its own and the ones from above
  layout                     ; the names of the slots that each instance has for itself, in a vector
  shared                     ; (name . cell) for each slot that the instances have between them
  default-initargs
  initargs                   ; every keyword that fills a slot
  epoch
  (obsolete 0)               ; the count at which its instances were last told that they are obsolete
  accessors)                 ; (generic-function . method) for each method that its definition made

(defstruct slot
  name
  initargs
  initfunction               ; a function of no arguments for the value that it begins with, or NIL
  allocation                 ; :INSTANCE or :CLASS
  cell)                      ; of a slot that the instances share: a cons whose CAR is the value

(defstruct standard-generic-function
  name
  lambda-list
  (required 0)               ; how many arguments it has to be given,
  (optional 0)               ; and how many more it can be
  methods
  cache                      ; (classes . function): what the methods come to for arguments of those classes
  (depth 0)                  ; how many of the arguments some method cares about the class of
  particular                 ; true when some method is for one particular object
  (epoch 0)
  function                   ; the function that is called under its name, which carries this: the generic function
  (combination 'standard)    ; the name of the method combination, the way in which its methods are put together,
  options                    ; and what DEFGENERIC wrote after that name
  order                      ; the places of the arguments in the order in which their classes count: NIL for left to right
  combined)                  ; (methods . function): what a list of methods comes to under another combination than STANDARD

(defstruct standard-method
  generic-function
  qualifiers
  specializers               ; for each required parameter a class, or (EQL object)
  lambda-list
  function
  next                       ; true when the function wants to be told which methods come after it
  keys)                      ; the keywords that it takes, T for any, NIL for none

;; A method combination, which is a way of putting together the methods
;; that fit a call. STANDARD has neither an operator nor a function.
(defstruct method-combination
  name
  operator                   ; of one that the short form of DEFINE-METHOD-COMBINATION made: what the methods' values go to,
  identity                   ; and whether one method by itself goes without it
  groups                     ; of one that the long form made: for each of its groups which methods are in it, patterns
                             ; for what stands before a method's parameters or the name of a function that is asked,
  function)                  ; and a function of the generic function, the methods that fit and what DEFGENERIC wrote
                             ; after the name, which gives the form that those methods come to

;;; Classes

(defun find-slot (name slots)
  (dolist (slot slots)
    (if (eq (slot-name slot) name) (return slot))))

;; A class, and the classes above it, each once.
(defun classes-above (class above)
  (let ((found (list class)))
    (labels ((walk (supers)
               (dolist (super supers)
                 (unless (member super found)
                   (setq found (append found (list super)))
                   (walk (class-direct-superclasses super))))))
      (walk above))
    found))

;; The precedence list of a class that is defined as a kind of ABOVE: the
;; class and all above it, in an order in which every class comes before
;; the ones that it was defined as a kind of, and those in the order in
;; which they were written. Where that leaves a choice, the class is taken
;; that has a class below it latest in the list so far (the rule of the
;; standard, 4.3.5).
(defun precedence (class above)
  (let ((left (classes-above class above)) (order nil) (result nil))
    (dolist (one left)
      (let ((before one))
        (dolist (super (if (eq one class) above (class-direct-superclasses one)))
          (setq order (cons (cons before super) order)
                before super))))
    (loop
      (when (null left)
        (return (reverse result)))
      (let ((free (remove-if (lambda (one)
                               (some (lambda (pair) (and (eq (cdr pair) one) (member (car pair) left)))
                                     order))
                             left)))
        (when (null free)
          (error "the classes above ~S cannot be put in an order: ~S each have to come before another of them"
                 (class-name class) (mapcar #'class-name left)))
        (let ((next (car free)))
          (when (cdr free)
            (dolist (placed result)
              (let ((below (find-if (lambda (one)
                                      (member one (if (eq placed class) above (class-direct-superclasses placed))))
                                    free)))
                (when below
                  (setq next below)
                  (return)))))
          (setq result (cons next result)
                left (remove next left)))))))

(defun same-names-p (names layout)
  (and layout
       (= (length names) (length layout))
       (let ((index 0))
         (dolist (name names t)
           (unless (eq name (svref layout index)) (return nil))
           (setq index (1+ index))))))

;; What an instance of a class holds, put together from the slots of the
;; class and of every class above it: a slot of one name is one slot,
;; which takes its kind and its first value from the most specific class
;; that says them, and can be filled by the keywords of them all. The
;; instances go by the vector of names itself, and one that has another
;; vector is brought up (CURRENT): so the class gets a new one when the
;; names are others or in another order, and when the instances of the
;; class, or of a class above it, were told that they are obsolete since
;; this one was made.
(defun lay-out (class)
  (let ((slots nil) (defaults nil) (names nil) (shared nil) (initargs nil) (obsolete 0))
    (dolist (above (class-precedence-list class))
      (setq obsolete (max obsolete (class-obsolete above)))
      (dolist (direct (class-direct-slots above))
        (let ((known (find-slot (slot-name direct) slots)))
          (cond ((null known)
                 (setq slots (append slots (list (copy-slot direct)))))
                (t
                 (dolist (initarg (slot-initargs direct))
                   (unless (member initarg (slot-initargs known))
                     (setf (slot-initargs known) (append (slot-initargs known) (list initarg)))))
                 (unless (slot-initfunction known)
                   (setf (slot-initfunction known) (slot-initfunction direct)))))))
      (dolist (default (class-direct-default-initargs above))
        (unless (assoc (car default) defaults)
          (setq defaults (append defaults (list default))))))
    (dolist (slot slots)
      (if (eq (slot-allocation slot) :class)
          (setq shared (cons (cons (slot-name slot) (slot-cell slot)) shared))
          (setq names (append names (list (slot-name slot)))))
      (dolist (initarg (slot-initargs slot))
        (unless (member initarg initargs)
          (setq initargs (cons initarg initargs)))))
    (setf (class-slots class) slots
          (class-default-initargs class) defaults
          (class-shared class) shared
          (class-initargs class) initargs)
    (unless (and (same-names-p names (class-layout class))
                 (<= obsolete (class-epoch class)))
      (let ((layout (make-array (length names) :initial-element nil)) (index 0))
        (dolist (name names)
          (setf (svref layout index) name)
          (setq index (1+ index)))
        (setf (class-layout class) layout)))))

(defun finalize (class)
  (setf (class-precedence-list class) (precedence class (class-direct-superclasses class)))
  (when (eq (class-kind class) 'standard-class)
    (lay-out class))
  (setf (class-epoch class) *epoch*)
  class)

;; The class, with what it keeps worked out as the classes are now.
(defun fresh (class)
  (if (eq (class-epoch class) *epoch*)
      class
      (finalize class)))

(defun define-class (name kind superclasses)
  (let ((class (make-class :name name :kind kind :direct-superclasses superclasses)))
    (finalize class)
    (setf (get name 'class) class)
    class))

;; A structure's type and a type of condition are classes too, which are
;; made when they are first asked for.
(defun implied-class (name)
  (let ((parents (condition-parents name)))
    (cond ((structure-slots name)
           (define-class name 'structure-class (list (find-class 'structure-object))))
          ((listp parents)
           (define-class name 'built-in-class (if parents (mapcar #'find-class parents) (list (find-class 't)))))
          (t nil))))

(defun find-class (name &optional (errorp t))
  (or (and (symbolp name)
           (or (get name 'class) (implied-class name)))
      (if errorp
          (error "there is no class named ~S" name))))

;; The class of what is no instance of a class that DEFCLASS defined,
;; from what the substrate says it is. An integer is a FIXNUM: the
;; substrate says INTEGER of every one, and there are no larger integers
;; yet, which would be of another class below INTEGER.
(defun class-of-kind (kind object)
  (cond ((eq kind 'class) (find-class (class-kind object)))
        ((eq kind 'integer) (get 'fixnum 'class))
        (t (or (get kind 'class) (implied-class kind) (find-class 't)))))

(defun class-of (object)
  (let ((kind (kind-of object)))
    (if (eq kind 'standard-object)
        (standard-object-class object)
        (class-of-kind kind object))))

(defun subclass-p (class other)
  (if (member other (class-precedence-list (fresh class))) t nil))

;;; The classes that the language begins with.
(define-class 't 'built-in-class nil)
(define-class 'standard-object 'standard-class (list (find-class 't)))
(dolist (row '((structure-object t)
               (number t) (real number) (rational real) (integer rational) (fixnum integer)
               (character t) (symbol t)
               (sequence t) (list sequence) (cons list) (null symbol list)
               (array t) (vector array sequence) (string vector)
               (function t) (package t) (stream t)
               (class standard-object) (standard-class class) (built-in-class class) (structure-class class)
               (generic-function function) (standard-generic-function generic-function)
               (method t) (standard-method method) (method-combination t)))
  (define-class (car row) 'built-in-class (mapcar #'find-class (cdr row))))

#+clara
(progn
  ;; A stream is a structure of lisp/boot.lisp's.
  (setf (get 'cl::%stream 'class) (find-class 'stream))
  (dolist (name '(standard-object class standard-generic-function standard-method))
    (printed-by-method name)))

;;; Types
;;;
;;; A class is a type, and so is the name of one. TYPEP knows those, a few
;;; names that are types and no classes, and the types that are put
;;; together of others.

(defun typep (object type)
  (cond ((class-p type) (subclass-p (class-of object) type))
        ((symbolp type)
         (case type
           ((t) t)
           ((nil) nil)
           (atom (atom object))
           (keyword (keywordp object))
           (boolean (if (or (eq object t) (null object)) t nil))
           (t (subclass-p (class-of object) (find-class type)))))
        ((consp type)
         (case (car type)
           (or (if (some (lambda (one) (typep object one)) (cdr type)) t nil))
           (and (every (lambda (one) (typep object one)) (cdr type)))
           (not (not (typep object (cadr type))))
           (member (if (member object (cdr type)) t nil))
           (eql (eql object (cadr type)))
           (satisfies (if (funcall (cadr type) object) t nil))
           (t (error "TYPEP does not know the type ~S yet" type))))
        (t (error "~S is not the name of a type" type))))

(defun type-of (object)
  (class-name (class-of object)))

(defun type-clauses (value clauses)
  (mapcar (lambda (clause)
            (cons (if (or (eq (car clause) t) (eq (car clause) 'otherwise))
                      t
                      `(typep ,value ',(car clause)))
                  (or (cdr clause) '(nil))))
          clauses))

(defmacro typecase (key &rest clauses)
  (let ((value (gensym)))
    `(let ((,value ,key))
       (cond ,@(type-clauses value clauses)))))

(defmacro etypecase (key &rest clauses)
  (let ((value (gensym)))
    `(let ((,value ,key))
       (cond ,@(type-clauses value clauses)
             (t (error "~S fell through an ETYPECASE form" ,value))))))

;;; Instances and their slots

(defun allocate (class)
  (let ((layout (class-layout class)))
    (make-standard-object :class class :layout layout
                          :slots (make-array (length layout) :initial-element *unbound*))))

(defun index-of (layout name)
  (let ((count (length layout)) (index 0))
    (loop
      (cond ((= index count) (return nil))
            ((eq (svref layout index) name) (return index)))
      (setq index (1+ index)))))

;; An instance whose class was defined again since its slots were put in
;; order, or was told that its instances are obsolete, gets the slots that
;; the class has now: the ones that it had keep their values, the ones
;; that are gone are dropped, and the new ones begin as the class says a
;; slot begins. That last part is UPDATE-INSTANCE-FOR-REDEFINED-CLASS,
;; which a program can write methods for: it is given the instance as it
;; is now, the names of the new slots, the names of the ones that went,
;; and what those held, a name and a value in turn. The instance is
;; brought up when that call comes back. When it is left in another way,
;; by an error for one, the instance is put back as it was, and the next
;; look at it brings it up again: nothing that it held is lost to a
;; method that fails.
(defun bring-up (instance class)
  (let* ((old (standard-object-layout instance))
         (values (standard-object-slots instance))
         (new (class-layout class))
         (slots (make-array (length new) :initial-element *unbound*))
         (added nil) (discarded nil) (held nil) (done nil))
    (dotimes (index (length new))
      (let* ((name (svref new index)) (was (index-of old name)))
        (if was
            (setf (svref slots index) (svref values was))
            (setq added (cons name added)))))
    (dotimes (index (length old))
      (let ((name (svref old index)))
        (unless (index-of new name)
          (setq discarded (cons name discarded))
          (unless (eq (svref values index) *unbound*)
            (setq held (cons (svref values index) (cons name held)))))))
    (setf (standard-object-slots instance) slots
          (standard-object-layout instance) new)
    (unwind-protect
        (progn
          (update-instance-for-redefined-class instance (reverse added) (reverse discarded) (reverse held))
          (setq done t))
      (unless done
        (setf (standard-object-slots instance) values
              (standard-object-layout instance) old)))
    instance))

;; The class of an instance, once the instance has the slots of that class.
(defun current (instance)
  (let ((class (fresh (standard-object-class instance))))
    (unless (eq (standard-object-layout instance) (class-layout class))
      (bring-up instance class))
    class))

;; The class of an argument that a generic function is called with. An
;; instance is brought up to its class as it is now before any method sees
;; it: a class can be defined again twice between two looks at a slot, and
;; a slot that the first of those took away is gone, whatever the second
;; one says.
(defun class-in-call (object)
  (let ((kind (kind-of object)))
    (if (eq kind 'standard-object)
        (current object)
        (class-of-kind kind object))))

(defun slot-value (object name)
  (if (standard-object-p object)
      (let* ((class (current object))
             (index (index-of (standard-object-layout object) name))
             (cell (if index nil (assoc name (class-shared class))))
             (value (cond (index (svref (standard-object-slots object) index))
                          (cell (car (cdr cell))))))
        (cond ((and (null index) (null cell))
               (values (slot-missing class object name 'slot-value)))
              ((eq value *unbound*)
               (values (slot-unbound class object name)))
              (t value)))
      (values (slot-missing (class-of object) object name 'slot-value))))

(defun set-slot-value (object name value)
  (if (standard-object-p object)
      (let* ((class (current object))
             (index (index-of (standard-object-layout object) name))
             (cell (if index nil (assoc name (class-shared class)))))
        (cond (index (setf (svref (standard-object-slots object) index) value))
              (cell (setf (car (cdr cell)) value))
              (t (slot-missing class object name 'setf value))))
      (slot-missing (class-of object) object name 'setf value))
  value)

(defsetf slot-value set-slot-value)

(defun slot-boundp (object name)
  (if (standard-object-p object)
      (let* ((class (current object))
             (index (index-of (standard-object-layout object) name))
             (cell (if index nil (assoc name (class-shared class)))))
        (cond (index (not (eq (svref (standard-object-slots object) index) *unbound*)))
              (cell (not (eq (car (cdr cell)) *unbound*)))
              (t (if (slot-missing class object name 'slot-boundp) t nil))))
      (if (slot-missing (class-of object) object name 'slot-boundp) t nil)))

(defun slot-makunbound (object name)
  (if (standard-object-p object)
      (let* ((class (current object))
             (index (index-of (standard-object-layout object) name))
             (cell (if index nil (assoc name (class-shared class)))))
        (cond (index (setf (svref (standard-object-slots object) index) *unbound*))
              (cell (setf (car (cdr cell)) *unbound*))
              (t (slot-missing class object name 'slot-makunbound))))
      (slot-missing (class-of object) object name 'slot-makunbound))
  object)

(defun slot-exists-p (object name)
  (and (standard-object-p object)
       (let ((class (current object)))
         (if (or (index-of (standard-object-layout object) name) (assoc name (class-shared class))) t nil))))

(defmacro with-slots (slots instance &body body)
  (let ((object (gensym)))
    `(let ((,object ,instance))
       (symbol-macrolet ,(mapcar (lambda (slot)
                                   (if (consp slot)
                                       `(,(car slot) (slot-value ,object ',(cadr slot)))
                                       `(,slot (slot-value ,object ',slot))))
                                 slots)
         ,@body))))

(defmacro with-accessors (accessors instance &body body)
  (let ((object (gensym)))
    `(let ((,object ,instance))
       (symbol-macrolet ,(mapcar (lambda (accessor)
                                   `(,(car accessor) (,(cadr accessor) ,object)))
                                 accessors)
         ,@body))))

;; The rest of a list of keywords and values from the first keyword on
;; that is one of KEYS.
(defun first-supplied (keys initargs)
  (do ((rest initargs (cddr rest))) ((null rest) nil)
    (if (member (car rest) keys) (return rest))))

;; What SHARED-INITIALIZE does when no method says otherwise: a slot gets
;; the value of the first keyword among the arguments that fills it; one
;; that is left without a value, and that NAMES has, T standing for every
;; slot, gets the value that its class says it begins with. A slot that the
;; instances share got that value when the class was defined, and gets it
;; at no other time.
(defun fill-slots (instance names initargs)
  (dolist (slot (class-slots (current instance)))
    (let* ((name (slot-name slot))
           (given (first-supplied (slot-initargs slot) initargs)))
      (cond (given
             (set-slot-value instance name (cadr given)))
            ((and (slot-initfunction slot)
                  (eq (slot-allocation slot) :instance)
                  (or (eq names t) (member name names))
                  (not (slot-boundp instance name)))
             (set-slot-value instance name (funcall (slot-initfunction slot)))))))
  instance)

;;; Generic functions

;; How many parameters a lambda list has that must get an argument, and
;; how many more that can.
(defun parameter-counts (lambda-list)
  (let ((required 0) (optional 0) (stage 0))
    (dolist (parameter lambda-list)
      (cond ((eq parameter '&optional) (setq stage 1))
            ((member parameter '(&rest &body &key &aux &allow-other-keys)) (setq stage 2))
            ((= stage 0) (setq required (1+ required)))
            ((= stage 1) (setq optional (1+ optional)))))
    (list required optional)))

;; The keywords that a lambda list takes: T for any.
(defun parameter-keys (lambda-list)
  (let ((keys nil) (stage 0))
    (dolist (parameter lambda-list)
      (cond ((eq parameter '&key) (setq stage 1))
            ((eq parameter '&allow-other-keys) (setq keys t))
            ((eq parameter '&aux) (setq stage 2))
            ((and (= stage 1) (listp keys))
             (let ((spec (if (consp parameter) (car parameter) parameter)))
               (setq keys (cons (if (consp spec)
                                    (car spec)
                                    (intern (symbol-name spec) (find-package "KEYWORD")))
                                keys))))))
    keys))

;; A name that the system has a function for cannot become a generic
;; function: CAR stays what it is.
(defun system-name-p (name)
  (let* ((symbol (if (consp name) (cadr name) name))
         (package (symbol-package symbol))
         (title (if package (package-name package) "")))
    (or (string= title "COMMON-LISP")
        (string= title "KEYWORD")
        (and (>= (length title) 5) (string= (subseq title 0 5) "CLARA")))))

;; What a generic function keeps, from the function that it is, and NIL
;; for an object that is no generic function. (The structure itself is
;; taken too: it is of the same class, and it must not be what stops the
;; printer, which could come to one in the slot of a method.)
(defun generic-of (object)
  (if (standard-generic-function-p object)
      object
      (let ((kept (carried object)))
        (if (standard-generic-function-p kept) kept))))

;; The same for a generic function that a program hands over, which has
;; to be one.
(defun kept-by (generic)
  (or (generic-of generic)
      (error "~S is not a generic function" generic)))

;; The generic function of a name, as what it keeps: the function of the
;; name has to be one. A name that DEFUN has since given another function
;; has none.
(defun generic-named (name)
  (generic-of (function-named name)))

(defun ensure-generic (name lambda-list maker explicit)
  (let ((generic (generic-named name)) (counts (parameter-counts lambda-list)))
    (cond ((null generic)
           (when (and (function-named name) (system-name-p name))
             (error "~S is a function of the system's, and cannot be made a generic function" name))
           (setq generic (make-standard-generic-function :name name :lambda-list lambda-list
                                                         :required (car counts) :optional (cadr counts)))
           (setf (standard-generic-function-function generic) (carry (funcall maker generic) generic))
           (install-function name (standard-generic-function-function generic)))
          (explicit
           (when (and (standard-generic-function-methods generic)
                      (not (and (= (car counts) (standard-generic-function-required generic))
                                (= (cadr counts) (standard-generic-function-optional generic)))))
             (error "~S has methods with the parameters ~S, and cannot be given ~S"
                    name (standard-generic-function-lambda-list generic) lambda-list))
           (setf (standard-generic-function-lambda-list generic) lambda-list
                 (standard-generic-function-required generic) (car counts)
                 (standard-generic-function-optional generic) (cadr counts))))
    generic))

;; What a generic function keeps is worked out again when its methods
;; change: how many of its arguments any method looks at the class of, and
;; whether one looks at the object itself.
(defun tune (generic)
  (let ((depth 0) (particular nil) (top (find-class 't)))
    (dolist (method (standard-generic-function-methods generic))
      (let ((place 0))
        (dolist (specializer (standard-method-specializers method))
          (setq place (1+ place))
          (cond ((consp specializer)
                 (setq particular t)
                 (if (> place depth) (setq depth place)))
                ((not (eq specializer top))
                 (if (> place depth) (setq depth place)))))))
    (setf (standard-generic-function-depth generic) depth
          (standard-generic-function-particular generic) particular
          (standard-generic-function-cache generic) nil
          (standard-generic-function-combined generic) nil)
    generic))

(defun specializer-of (specializer)
  (cond ((class-p specializer) specializer)
        ((symbolp specializer) (find-class specializer))
        ((and (consp specializer) (eq (car specializer) 'eql)) specializer)
        (t (error "~S does not say which arguments a method is for: a class does, and (EQL object)" specializer))))

(defun same-specializers-p (some others)
  (do ((some some (cdr some)) (others others (cdr others)))
      ((or (null some) (null others)) (and (null some) (null others)))
    (unless (if (consp (car some))
                (and (consp (car others)) (eql (cadr (car some)) (cadr (car others))))
                (eq (car some) (car others)))
      (return nil))))

(defun define-method (name qualifiers lambda-list specializers function next maker)
  (let* ((generic (ensure-generic name lambda-list maker nil))
         (counts (parameter-counts lambda-list)))
    (unless (and (= (car counts) (standard-generic-function-required generic))
                 (= (cadr counts) (standard-generic-function-optional generic)))
      (error "a method of ~S with the parameters ~S: the generic function has ~S"
             name lambda-list (standard-generic-function-lambda-list generic)))
    (let ((combination (find-combination (standard-generic-function-combination generic))))
      (unless (place-p combination qualifiers)
        (error "a method of ~S with ~A before its parameters: ~A" name (written qualifiers) (places combination))))
    (let* ((specializers (mapcar #'specializer-of specializers))
           (method (make-standard-method :generic-function generic :qualifiers qualifiers
                                         :specializers specializers :lambda-list lambda-list
                                         :function function :next next
                                         :keys (parameter-keys lambda-list))))
      (setf (standard-generic-function-methods generic)
            (cons method
                  (remove-if (lambda (other)
                               (and (equal (standard-method-qualifiers other) qualifiers)
                                    (same-specializers-p (standard-method-specializers other) specializers)))
                             (standard-generic-function-methods generic))))
      (tune generic)
      (when (and (eq name 'print-object) (class-p (car specializers))
                 (eq (class-kind (car specializers)) 'structure-class))
        (printed-by-method (class-name (car specializers))))
      method)))

;; The methods of a generic function that fit some arguments, the most
;; specific first. A method fits when each argument that has to be there
;; is of the class that the method names for it, or is the very object.
;; Of two that fit, the one comes first whose class for the first argument
;; in which they differ comes first in the precedence list of that
;; argument's class; and a method for the object itself before any. The
;; first argument is the leftmost, unless DEFGENERIC named the parameters
;; in another order (:ARGUMENT-PRECEDENCE-ORDER): SOME and OTHERS are what
;; the two methods are for, and LISTS the precedence lists, in that order.
(defun more-specific-p (some others lists)
  (do ((some some (cdr some))
       (others others (cdr others))
       (lists lists (cdr lists)))
      ((null some) nil)
    (let ((mine (car some)) (theirs (car others)))
      (cond ((consp mine)
             (unless (consp theirs) (return t)))
            ((consp theirs)
             (return nil))
            ((not (eq mine theirs))
             (return (if (member theirs (cdr (member mine (car lists)))) t nil)))))))

;; A list with one thing for each argument that has to be there, in the
;; order in which a generic function looks at those arguments.
(defun arranged (list order)
  (if order
      (mapcar (lambda (place) (nth place list)) order)
      list))

(defun applicable (generic arguments)
  (let ((lists nil) (rest arguments) (order (standard-generic-function-order generic)))
    (dotimes (index (standard-generic-function-required generic))
      (when (null rest)
        (error "~S was called with ~S arguments, and takes ~S at the least"
               (standard-generic-function-name generic) (length arguments)
               (standard-generic-function-required generic)))
      (setq lists (cons (class-precedence-list (fresh (class-in-call (car rest)))) lists)
            rest (cdr rest)))
    (setq lists (reverse lists))
    ;; SORT may use up the list that it is given, and under SBCL it does: so it gets one of its own
    (let ((fitting (copy-list
                    (remove-if-not (lambda (method)
                                     (do ((specializers (standard-method-specializers method) (cdr specializers))
                                          (lists lists (cdr lists))
                                          (rest arguments (cdr rest)))
                                         ((null specializers) t)
                                       (unless (if (consp (car specializers))
                                                   (eql (car rest) (cadr (car specializers)))
                                                   (member (car specializers) (car lists)))
                                         (return nil))))
                                   (standard-generic-function-methods generic))))
          (lists (arranged lists order)))
      (sort fitting
            (lambda (one other)
              (more-specific-p (arranged (standard-method-specializers one) order)
                               (arranged (standard-method-specializers other) order)
                               lists))))))

;; A method is called with the arguments, and one that asks for the next
;; method with two things before them: the arguments in a list, and the
;; chain that it is the first of, the methods that come after it being
;; the rest. A function in a chain stands for all that is left to do when
;; the methods before it have called on.
(defun call-chain (chain arguments)
  (let ((first (car chain)))
    (cond ((functionp first) (funcall first arguments))
          ((standard-method-next first) (apply (standard-method-function first) arguments chain arguments))
          (t (apply (standard-method-function first) arguments)))))

(defun call-next (chain arguments)
  (if (cdr chain)
      (call-chain (cdr chain) arguments)
      (apply #'no-next-method (standard-generic-function-function (standard-method-generic-function (car chain)))
             (car chain) arguments)))

;;; Method combinations
;;;
;;; How the methods that fit a call are put together. The standard way is
;;; the method combination STANDARD, below (STANDARD-EFFECTIVE). Every
;;; other one makes a form of the methods, in which (CALL-METHOD method)
;;; stands for a call of one of them. A combination that the short form of
;;; DEFINE-METHOD-COMBINATION defined hands the values of the methods to an
;;; operator, (+ (call-method one) (call-method other)), as the nine do that
;;; the language begins with; one of the long form has a body of its own
;;; that makes the form. The form is evaluated into a function of the
;;; arguments, once for each list of methods that a call comes to.

(defun find-combination (name)
  (or (and (symbolp name) (get name 'method-combination))
      (error "there is no method combination named ~S" name)))

;; What stands before the parameters of a method, as an error says it.
(defun written (qualifiers)
  (if qualifiers (prin1-to-string qualifiers) "nothing"))

;; A group of the long form says which methods are in it by patterns for
;; what stands before a method's parameters: a list that says it word for
;; word, with * for any one word, and with * in place of its end for
;; whatever follows; () is a method with nothing there, and * any method.
(defun fits-p (pattern qualifiers)
  (cond ((eq pattern '*) t)
        ((atom pattern) (and (null pattern) (null qualifiers)))
        (t (and (consp qualifiers)
                (or (eq (car pattern) '*) (equal (car pattern) (car qualifiers)))
                (fits-p (cdr pattern) (cdr qualifiers))))))

;; The place of the first group that a method so written is in, or NIL. A
;; group is a list of patterns, or the name of a function that is asked.
(defun group-of (qualifiers groups)
  (let ((place 0))
    (dolist (group groups nil)
      (when (if (listp group)
                (some (lambda (pattern) (fits-p pattern qualifiers)) group)
                (funcall group qualifiers))
        (return place))
      (setq place (1+ place)))))

;; Has a method with that before its parameters a place among the methods
;; of a generic function with this combination? A function that the long
;; form names may not be there yet when a method is defined: it is asked
;; again when the methods are put together.
(defun place-p (combination qualifiers)
  (cond ((method-combination-function combination)
         (handler-case (group-of qualifiers (method-combination-groups combination))
           (error () t)))
        ((method-combination-operator combination)
         (or (equal qualifiers '(:around))
             (equal qualifiers (list (method-combination-name combination)))))
        (t (or (null qualifiers)
               (and (null (cdr qualifiers)) (member (car qualifiers) '(:before :after :around)))))))

;; What can stand there, as an error says it.
(defun places (combination)
  (cond ((method-combination-function combination)
         (format nil "the method combination ~S has no group for such a method" (method-combination-name combination)))
        ((method-combination-operator combination)
         (format nil "it can be ~S or :AROUND" (method-combination-name combination)))
        (t "it can be :BEFORE, :AFTER or :AROUND")))

;; A method that fits a call and has no place among the others: the
;; combination was defined again since the method was, or a function that
;; it asks was not there then. A DEFGENERIC of the generic function lets
;; go of such a method.
(defun misplaced (generic method)
  (error "~S has the method ~S, with ~A before its parameters: ~A"
         (standard-generic-function-name generic) method
         (written (standard-method-qualifiers method))
         (places (find-combination (standard-generic-function-combination generic)))))

(defun no-value (generic arguments fitting)
  (error "~S has no method for the arguments ~S that gives a value: the ones that fit are ~S"
         (standard-generic-function-name generic) arguments fitting))

;; The variable that holds the arguments of the call, in a list, in the
;; form that a combination makes.
(defvar *given* (make-symbol "ARGUMENTS"))

;; (CALL-METHOD method next-methods) in such a form, as the form that it
;; stands for: a call of the chain that begins with the method, the rest
;; being what CALL-NEXT-METHOD goes on to. In both places (MAKE-METHOD
;; form) stands for a method that does what the form says.
(defun link-form (link)
  (if (and (consp link) (eq (car link) 'make-method))
      `(lambda (,*given*) ,(cadr link))
      `',link))

(defun call-form (method next)
  `(call-chain (list ,@(mapcar #'link-form (cons method next))) ,*given*))

;; The function that such a form comes to.
(defun form-function (form)
  (eval `(lambda (,*given*)
           (macrolet ((call-method (method &optional next) (call-form method next)))
             ,form))))

;; The form for a combination of the short form. The methods with the name
;; of the combination before their parameters are called, the most specific
;; first unless DEFGENERIC wrote :MOST-SPECIFIC-LAST, and their values go to
;; the operator; :AROUND methods come before all of it, as in the standard
;; way, and without a method that gives a value they are not called.
(defun short-form (generic combination methods)
  (let ((own (list (method-combination-name combination))) (around nil) (primary nil))
    (dolist (method methods)
      (let ((qualifiers (standard-method-qualifiers method)))
        (cond ((equal qualifiers '(:around)) (setq around (cons method around)))
              ((equal qualifiers own) (setq primary (cons method primary)))
              (t (misplaced generic method)))))
    (setq around (reverse around))
    (unless (eq (car (standard-generic-function-options generic)) :most-specific-last)
      (setq primary (reverse primary)))
    (let ((form (cond ((null primary)
                       `(no-value ',generic ,*given* :around))
                      ((and (null (cdr primary)) (method-combination-identity combination))
                       `(call-method ,(car primary)))
                      (t
                       `(,(method-combination-operator combination)
                         ,@(mapcar (lambda (method) `(call-method ,method)) primary))))))
      (if (and around primary)
          `(call-method ,(car around) (,@(cdr around) (make-method ,form)))
          form))))

;; The methods that fit, sorted into the groups of a combination of the
;; long form, a list of methods for each group. SPECS has for each group
;; its name, which methods are in it (as GROUP-OF takes it), the order of
;; its methods and whether it has to have one. A method goes into the
;; first group that takes it.
(defun sorted-into (generic name methods specs)
  (let ((sorted (make-array (length specs) :initial-element nil))
        (groups (mapcar #'cadr specs)) (place 0) (lists nil))
    (dolist (method methods)
      (let ((its (group-of (standard-method-qualifiers method) groups)))
        (unless its
          (misplaced generic method))
        (setf (svref sorted its) (cons method (svref sorted its)))))
    (dolist (spec specs)
      (let ((found (svref sorted place)) (order (caddr spec)))
        (cond ((eq order :most-specific-first)
               (setq found (reverse found)))
              ((not (eq order :most-specific-last))
               (error "the method combination ~S: the methods of a group come :MOST-SPECIFIC-FIRST or :MOST-SPECIFIC-LAST, and not ~S"
                      name order)))
        (when (and (cadddr spec) (null found))
          (error "~S has no method for these arguments in the group ~S, where the method combination ~S has to have one"
                 (standard-generic-function-name generic) (car spec) name))
        (setq lists (cons found lists)
              place (1+ place))))
    (reverse lists)))

;; (:ARGUMENTS . lambda-list) of the long form names variables for the
;; arguments of the call. In the body each of them is a symbol to write
;; into the form, and around the form those symbols are bound to the
;; arguments (WITH-ARGUMENTS). The lambda list, taken apart: for each
;; variable (variable symbol kind . more), where MORE says which argument,
;; by its place among its kind, by its keyword, or by a form for its value.
(defun parse-arguments (lambda-list)
  (let ((entries nil) (stage :required) (required 0) (optional 0))
    (flet ((entry (variable kind &rest more)
             (setq entries (cons (list* variable (make-symbol (symbol-name variable)) kind more) entries))))
      (do ((rest lambda-list (cdr rest))) ((null rest))
        (let* ((parameter (car rest))
               (parts (if (consp parameter) parameter (list parameter))))
          (cond ((eq parameter '&whole)
                 (setq rest (cdr rest))
                 (entry (car rest) :whole))
                ((member parameter '(&rest &body))
                 (setq rest (cdr rest))
                 (entry (car rest) :rest))
                ((eq parameter '&optional) (setq stage :optional))
                ((eq parameter '&key) (setq stage :key))
                ((eq parameter '&aux) (setq stage :aux))
                ((eq parameter '&allow-other-keys))
                ((eq stage :required)
                 (entry parameter :required required)
                 (setq required (1+ required)))
                ((eq stage :optional)
                 (entry (car parts) :optional optional (cadr parts))
                 (when (caddr parts)
                   (entry (caddr parts) :optional-p optional))
                 (setq optional (1+ optional)))
                ((eq stage :key)
                 (let* ((variable (if (consp (car parts)) (cadr (car parts)) (car parts)))
                        (keyword (if (consp (car parts))
                                     (car (car parts))
                                     (intern (symbol-name variable) (find-package "KEYWORD")))))
                   (entry variable :key keyword (cadr parts))
                   (when (caddr parts)
                     (entry (caddr parts) :key-p keyword))))
                (t (entry (car parts) :aux (cadr parts)))))))
    (reverse entries)))

;; The form for one of those variables, in a generic function whose calls
;; have REQUIRED arguments that must be there and OPTIONAL more that can
;; be. The lambda list need not have as many of either: a variable beyond
;; the ones that the generic function has gets NIL, or what it says itself.
(defun argument-form (kind more required optional)
  (let ((place (car more)) (after (+ required optional)))
    (case kind
      (:whole *given*)
      (:required (if (< place required) `(nth ,place ,*given*)))
      (:optional (if (< place optional)
                     `(if (nthcdr ,(+ required place) ,*given*) (nth ,(+ required place) ,*given*) ,(cadr more))
                     (cadr more)))
      (:optional-p (if (< place optional) `(if (nthcdr ,(+ required place) ,*given*) t nil)))
      (:rest `(nthcdr ,after ,*given*))
      (:key `(getf (nthcdr ,after ,*given*) ,place ,(cadr more)))
      (:key-p `(if (first-supplied '(,place) (nthcdr ,after ,*given*)) t nil))
      (t place))))

(defun with-arguments (form entries generic)
  (if entries
      (let ((required (standard-generic-function-required generic))
            (optional (standard-generic-function-optional generic)))
        `(let* ,(mapcar (lambda (entry)
                          (list (cadr entry) (argument-form (caddr entry) (cdddr entry) required optional)))
                        entries)
           ,form))
      form))

;; A combination is defined, or defined again: the generic functions that
;; have it then put their methods together anew.
(defun install-combination (name operator identity groups function)
  (when (get name 'method-combination)
    (setq *epoch* (1+ *epoch*)))
  (setf (get name 'method-combination)
        (make-method-combination :name name :operator operator :identity identity
                                 :groups groups :function function))
  name)

;; The ten that the language begins with: STANDARD, and nine of the short
;; form, each named after its operator. LIST alone goes through its
;; operator for one method too, whose value comes back in a list.
(install-combination 'standard nil nil nil nil)
(dolist (name '(+ and append max min nconc or progn))
  (install-combination name name t nil nil))
(install-combination 'list 'list nil nil nil)

;; What a list of methods comes to under the combination of its generic
;; function, as one function of the arguments in a list. It is kept under
;; the list: making it is evaluating a form.
(defun combined (generic methods)
  (let ((kept (assoc methods (standard-generic-function-combined generic) :test #'equal)))
    (if kept
        (cdr kept)
        (let* ((combination (find-combination (standard-generic-function-combination generic)))
               (function (form-function
                          (if (method-combination-function combination)
                              (funcall (method-combination-function combination)
                                       generic methods (standard-generic-function-options generic))
                              (short-form generic combination methods)))))
          (setf (standard-generic-function-combined generic)
                (cons (cons methods function) (standard-generic-function-combined generic)))
          function))))

;; The same in the standard way, which needs no form: the :AROUND methods
;; first, the most specific outermost; and when the last of them calls on,
;; or when there is none, the :BEFORE methods, the most specific first,
;; then the most specific method without a word before its parameters,
;; which gives the values and can call on the next such method, and then
;; the :AFTER methods, the most specific last. A generic function with
;; STANDARD has no method with another word there: none is taken when it
;; is defined, and DEFGENERIC lets go of the ones that it finds.
(defun standard-effective (generic methods)
  (let ((around nil) (before nil) (primary nil) (after nil))
    (dolist (method methods)
      (let ((qualifier (car (standard-method-qualifiers method))))
        (cond ((eq qualifier :around) (setq around (cons method around)))
              ((eq qualifier :before) (setq before (cons (list method) before)))
              ((eq qualifier :after) (setq after (cons (list method) after)))
              (t (setq primary (cons method primary))))))
    (setq around (reverse around) before (reverse before) primary (reverse primary))
    (if (null primary)
        (lambda (arguments)
          (no-value generic arguments (if around :around (if before :before :after))))
        (let ((inner (cond ((or before after)
                            (lambda (arguments)
                              (dolist (chain before) (call-chain chain arguments))
                              (multiple-value-prog1 (call-chain primary arguments)
                                (dolist (chain after) (call-chain chain arguments)))))
                           ((or (cdr primary) (standard-method-next (car primary)))
                            (lambda (arguments) (call-chain primary arguments)))
                           (t
                            (let ((function (standard-method-function (car primary))))
                              (lambda (arguments) (apply function arguments)))))))
          (if around
              (let ((chain (append around (list inner))))
                (lambda (arguments) (call-chain chain arguments)))
              inner)))))

;; What the methods that fit some arguments come to, as one function of the
;; arguments in a list.
(defun effective (generic arguments)
  (let ((methods (applicable generic arguments)))
    (cond ((null methods)
           (lambda (arguments)
             (apply #'no-applicable-method (standard-generic-function-function generic) arguments)))
          ((eq (standard-generic-function-combination generic) 'standard)
           (standard-effective generic methods))
          (t (combined generic methods)))))

(defun classes-of (generic arguments depth)
  (let ((classes nil) (rest arguments))
    (dotimes (index depth)
      (when (null rest)
        (error "~S was called with ~S arguments, and takes ~S at the least"
               (standard-generic-function-name generic) (length arguments)
               (standard-generic-function-required generic)))
      (setq classes (cons (class-in-call (car rest)) classes)
            rest (cdr rest)))
    classes))

(defun same-classes-p (some others)
  (loop
    (cond ((null some) (return t))
          ((not (eq (car some) (car others))) (return nil)))
    (setq some (cdr some) others (cdr others))))

;; A call of a generic function. What the methods come to for the classes
;; of these arguments is kept, so the second call for such arguments looks
;; it up; nothing is kept for a generic function with a method for one
;; particular object.
(defun dispatch (generic arguments)
  (unless (eq (standard-generic-function-epoch generic) *epoch*)
    (setf (standard-generic-function-cache generic) nil
          (standard-generic-function-combined generic) nil
          (standard-generic-function-epoch generic) *epoch*))
  (if (standard-generic-function-particular generic)
      (funcall (effective generic arguments) arguments)
      (let ((depth (standard-generic-function-depth generic)))
        (if (and (= depth 1) arguments)
            (let ((class (class-in-call (car arguments))) (rest (standard-generic-function-cache generic)))
              (loop
                (cond ((null rest)
                       (let ((function (effective generic arguments)))
                         (setf (standard-generic-function-cache generic)
                               (cons (cons class function) (standard-generic-function-cache generic)))
                         (return (funcall function arguments))))
                      ((eq (car (car rest)) class)
                       (return (funcall (cdr (car rest)) arguments))))
                (setq rest (cdr rest))))
            (let ((classes (classes-of generic arguments depth)) (rest (standard-generic-function-cache generic)))
              (loop
                (cond ((null rest)
                       (let ((function (effective generic arguments)))
                         (setf (standard-generic-function-cache generic)
                               (cons (cons classes function) (standard-generic-function-cache generic)))
                         (return (funcall function arguments))))
                      ((same-classes-p (car (car rest)) classes)
                       (return (funcall (cdr (car rest)) arguments))))
                (setq rest (cdr rest))))))))

;;; The forms that define

;; The function that a generic function is, as a form: it is given what
;; the generic function keeps and makes a function of the name that hands
;; the arguments on, a new one at every call, which ENSURE-GENERIC then
;; has carry what it was given.
(defun maker-form (name)
  (let ((own (if (consp name) (make-symbol (format nil "(SETF ~A)" (cadr name))) name))
        (generic (gensym)) (arguments (gensym)))
    `(lambda (,generic)
       (flet ((,own (&rest ,arguments) (dispatch ,generic ,arguments)))
         (function ,own)))))

(defun mentions-p (tree name)
  (cond ((eq tree name) t)
        ((consp tree) (or (mentions-p (car tree) name) (mentions-p (cdr tree) name)))
        (t nil)))

;; A lambda list whose keywords do not have to be the only ones: a method
;; is given the arguments that the other methods take too.
(defun open-keys (lambda-list)
  (if (and (member '&key lambda-list) (not (member '&allow-other-keys lambda-list)))
      (let ((aux (member '&aux lambda-list)) (before nil))
        (do ((rest lambda-list (cdr rest))) ((eq rest aux))
          (setq before (cons (car rest) before)))
        (append (reverse before) '(&allow-other-keys) aux))
      lambda-list))

;; The parameters of a method as they are written, taken apart: the lambda
;; list of its function, and for each parameter that must get an argument
;; a form for what the method is for there.
(defun parse-parameters (parameters)
  (let ((names nil) (specializers nil) (rest parameters))
    (loop
      (when (or (atom rest) (member (car rest) '(&optional &rest &body &key &aux &allow-other-keys)))
        (return))
      (let ((parameter (car rest)))
        (cond ((consp parameter)
               (setq names (cons (car parameter) names)
                     specializers (cons (let ((specializer (cadr parameter)))
                                          (if (and (consp specializer) (eq (car specializer) 'eql))
                                              `(list 'eql ,(cadr specializer))
                                              `',specializer))
                                        specializers)))
              (t (setq names (cons parameter names)
                       specializers (cons ''t specializers)))))
      (setq rest (cdr rest)))
    (values (append (reverse names) rest) (reverse specializers))))

;; The function of a method, as a form, and whether it wants to be told
;; what comes after it: it does when its body names CALL-NEXT-METHOD or
;; NEXT-METHOD-P.
(defun method-lambda (name lambda-list body)
  (let ((declarations nil) (rest body))
    (loop
      (cond ((and (stringp (car rest)) (cdr rest))
             (setq rest (cdr rest)))
            ((and (consp (car rest)) (eq (car (car rest)) 'declare))
             (setq declarations (append declarations (list (car rest)))
                   rest (cdr rest)))
            (t (return))))
    (let ((inner `(block ,(if (consp name) (cadr name) name) ,@rest))
          (parameters (open-keys lambda-list)))
      (if (or (mentions-p rest 'call-next-method) (mentions-p rest 'next-method-p))
          (let ((arguments (gensym)) (chain (gensym)) (again (gensym)))
            (values `(lambda (,arguments ,chain ,@parameters)
                       ,@declarations
                       (flet ((call-next-method (&rest ,again) (call-next ,chain (or ,again ,arguments)))
                              (next-method-p () (if (cdr ,chain) t nil)))
                         ,inner))
                    t))
          (values `(lambda ,parameters ,@declarations ,inner) nil)))))

(defmacro defmethod (name &rest rest)
  (let ((qualifiers nil))
    (loop
      (when (or (null rest) (listp (car rest)))
        (return))
      (setq qualifiers (cons (car rest) qualifiers)
            rest (cdr rest)))
    (when (null rest)
      (error "DEFMETHOD of ~S without its parameters" name))
    (multiple-value-bind (lambda-list specializers) (parse-parameters (car rest))
      (multiple-value-bind (function next) (method-lambda name lambda-list (cdr rest))
        `(define-method ',name ',(reverse qualifiers) ',lambda-list (list ,@specializers)
                        ,function ,next ,(maker-form name))))))

;; The places of the arguments that have to be there, in the order in
;; which DEFGENERIC names their parameters after :ARGUMENT-PRECEDENCE-ORDER:
;; the order in which a generic function looks at the classes of its
;; arguments when two methods fit. NIL is from left to right.
(defun precedence-places (name lambda-list order)
  (when order
    (let ((required nil))
      (dolist (parameter lambda-list)
        (when (member parameter '(&optional &rest &body &key &aux &allow-other-keys))
          (return))
        (setq required (append required (list parameter))))
      (unless (and (= (length order) (length required))
                   (every (lambda (parameter) (member parameter order)) required))
        (error "DEFGENERIC of ~S with (:ARGUMENT-PRECEDENCE-ORDER~{ ~S~}): it names each of ~S once, the parameters that must get an argument"
               name order required))
      (mapcar (lambda (parameter) (position parameter required)) order))))

;; What DEFGENERIC writes after :METHOD-COMBINATION: the name of one that
;; is there, and after it what that one takes. STANDARD takes nothing, one
;; of the short form an order for its methods, and one of the long form
;; whatever its own lambda list says, which is seen when it is first used.
(defun check-combination (name said)
  (let* ((combination (find-combination (car said)))
         (takes (cond ((method-combination-function combination) nil)
                      ((null (cdr said)) nil)
                      ((null (method-combination-operator combination)) "nothing")
                      ((and (null (cddr said)) (member (cadr said) '(:most-specific-first :most-specific-last)))
                       nil)
                      (t ":MOST-SPECIFIC-FIRST or :MOST-SPECIFIC-LAST"))))
    (when takes
      (error "DEFGENERIC of ~S: the method combination ~S takes ~A after its name, and not~{ ~S~}"
             name (car said) takes (cdr said)))))

;; What DEFGENERIC comes to. It says how the methods are put together and
;; in which order the arguments count, also by saying nothing: a generic
;; function that is defined again without either goes back to STANDARD
;; and to left to right. The methods that it has stay, but for the ones
;; that have no place under the combination that it has now, which go:
;; no call could get past one, nothing else takes a method away, and a
;; world that is made again of what was typed refuses them as well.
(defun define-generic (name lambda-list maker combination order)
  (let ((places (precedence-places name lambda-list order)))
    (check-combination name combination)
    (let ((generic (ensure-generic name lambda-list maker t))
          (known (find-combination (car combination))))
      (setf (standard-generic-function-combination generic) (car combination)
            (standard-generic-function-options generic) (cdr combination)
            (standard-generic-function-order generic) places
            (standard-generic-function-methods generic)
            (remove-if-not (lambda (method) (place-p known (standard-method-qualifiers method)))
                           (standard-generic-function-methods generic)))
      (tune generic))))

(defmacro defgeneric (name lambda-list &rest options)
  (let ((methods nil) (combination nil) (order nil))
    (dolist (option options)
      (cond ((and (consp option) (eq (car option) :method))
             (setq methods (append methods (list `(defmethod ,name ,@(cdr option))))))
            ((and (consp option) (member (car option) '(:documentation declare))))
            ((and (consp option) (member (car option) '(:method-combination :argument-precedence-order)))
             (cond ((null (cdr option))
                    (error "DEFGENERIC of ~S: ~S names nothing" name option))
                   ((if (eq (car option) :method-combination) combination order)
                    (error "DEFGENERIC of ~S with ~S twice" name (car option))))
             (if (eq (car option) :method-combination)
                 (setq combination (cdr option))
                 (setq order (cdr option))))
            (t (error "DEFGENERIC with ~S, which is not here yet" option))))
    `(progn
       (define-generic ',name ',lambda-list ,(maker-form name) ',(or combination '(standard)) ',order)
       ,@methods
       (function-named ',name))))

;; DEFINE-METHOD-COMBINATION in its short form, (name option value...): the
;; methods' values go to an operator, a function, a macro or a special
;; form, which is the name itself unless :OPERATOR names another.
(defun short-combination (name options)
  (let ((operator name) (identity nil))
    (do ((rest options (cddr rest))) ((null rest))
      (cond ((null (cdr rest))
             (error "DEFINE-METHOD-COMBINATION of ~S: ~S has no value" name (car rest)))
            ((eq (car rest) :operator) (setq operator (cadr rest)))
            ((eq (car rest) :identity-with-one-argument) (setq identity (cadr rest)))
            ((not (eq (car rest) :documentation))
             (error "DEFINE-METHOD-COMBINATION of ~S with ~S: its short form takes :OPERATOR, :IDENTITY-WITH-ONE-ARGUMENT and :DOCUMENTATION"
                    name (car rest)))))
    (unless (and operator (symbolp operator))
      (error "DEFINE-METHOD-COMBINATION of ~S: ~S cannot be its operator, which is the name of a function, a macro or a special form"
             name operator))
    `(define-combination ',name ',operator ',identity nil nil)))

;; A group of the long form as it is written, (name pattern... option
;; value...) or (name function option value...), taken apart: the name,
;; which methods are in it, the patterns or the name of the function, and
;; forms for the order of its methods and for whether it has to have one.
(defun group-parts (combination specifier)
  (let ((which nil) (rest (if (consp specifier) (cdr specifier))) (order :most-specific-first) (required nil) (good t))
    (loop
      (when (or (atom rest) (member (car rest) '(:description :order :required)))
        (return))
      (setq which (append which (list (car rest)))
            rest (cdr rest)))
    (when (and which (null (cdr which)) (car which) (symbolp (car which)) (not (eq (car which) '*)))
      (setq which (car which)))
    (do ((rest rest (cddr rest))) ((null rest))
      (cond ((eq (car rest) :order) (setq order (cadr rest)))
            ((eq (car rest) :required) (setq required (cadr rest)))
            ((not (eq (car rest) :description)) (setq good nil))))
    (unless (and good (consp specifier) (car specifier) (symbolp (car specifier)) which
                 (or (symbolp which)
                     (every (lambda (pattern) (or (listp pattern) (eq pattern '*))) which)))
      (error "DEFINE-METHOD-COMBINATION of ~S: ~S is no group of methods, which is written (name pattern... option value...)"
             combination specifier))
    (list (car specifier) which order required)))

;; DEFINE-METHOD-COMBINATION in its long form, (name lambda-list (group...)
;; form...): the forms make the form that the methods come to, with the
;; name of each group standing for the methods that are in it, and the
;; variables of the lambda list for what DEFGENERIC wrote after the name.
;; Before the forms, (:ARGUMENTS . lambda-list) names the arguments of the
;; call for the form to use, and (:GENERIC-FUNCTION variable) the generic
;; function.
(defun long-combination (name lambda-list specifiers body)
  (let ((specs (mapcar (lambda (specifier) (group-parts name specifier)) specifiers))
        (entries nil) (variable nil) (declarations nil) (place -1)
        (generic (gensym)) (methods (gensym)) (options (gensym)) (sorted (gensym)))
    (loop
      (let ((first (car body)))
        (cond ((and (consp first) (eq (car first) :arguments))
               (setq entries (parse-arguments (cdr first))
                     body (cdr body)))
              ((and (consp first) (eq (car first) :generic-function))
               (setq variable (cadr first)
                     body (cdr body)))
              ((and (consp first) (eq (car first) 'declare))
               (setq declarations (append declarations (list first))
                     body (cdr body)))
              ((and (stringp first) (cdr body))
               (setq body (cdr body)))
              (t (return)))))
    `(define-combination ',name nil nil ',(mapcar #'cadr specs)
       (lambda (,generic ,methods ,options)
         (apply (lambda ,lambda-list
                  (let* ((,sorted (sorted-into ,generic ',name ,methods
                                               (list ,@(mapcar (lambda (spec)
                                                                 `(list ',(car spec) ',(cadr spec) ,(caddr spec) ,(cadddr spec)))
                                                               specs))))
                         ,@(mapcar (lambda (spec)
                                     (setq place (1+ place))
                                     `(,(car spec) (nth ,place ,sorted)))
                                   specs)
                         ,@(if variable `((,variable (standard-generic-function-function ,generic))))
                         ,@(mapcar (lambda (entry) `(,(car entry) ',(cadr entry))) entries))
                    ,@declarations
                    (with-arguments (progn ,@body) ',entries ,generic)))
                ,options)))))

(defmacro define-method-combination (name &rest rest)
  (unless (and name (symbolp name))
    (error "~S cannot be the name of a method combination" name))
  (if (and rest (listp (car rest)))
      (long-combination name (car rest) (cadr rest) (cddr rest))
      (short-combination name rest)))

;; What DEFINE-METHOD-COMBINATION comes to. The combinations that the
;; language begins with keep their meaning, as its functions do.
(defun define-combination (name operator identity groups function)
  (when (and (system-name-p name) (not (keywordp name)))
    (error "~S is a name of the system's, and cannot be defined as a method combination" name))
  (install-combination name operator identity groups function))

;; CALL-METHOD and MAKE-METHOD mean something in the form that a method
;; combination makes, where FORM-FUNCTION says what, and nowhere else.
(defmacro call-method (&rest rest)
  (declare (ignore rest))
  (error "CALL-METHOD has its meaning in the form that a method combination makes of its methods, and nowhere else"))

(defmacro make-method (&rest rest)
  (declare (ignore rest))
  (error "MAKE-METHOD has its meaning where CALL-METHOD names a method, and nowhere else"))

;; For the body of a long form: what stands before the parameters of a
;; method, and the two ways for it to say that the methods cannot be put
;; together, because of one of them or as they are.
(defun method-qualifiers (method)
  (unless (standard-method-p method)
    (error "~S is not a method" method))
  (standard-method-qualifiers method))

(defun invalid-method-error (method control &rest arguments)
  (declare (ignore method))
  (apply #'error control arguments))

(defun method-combination-error (control &rest arguments)
  (apply #'error control arguments))

;; A slot as DEFCLASS writes it, a name or (name option value...): the
;; form that makes what is kept of it, and the forms for the functions
;; that read it and write it.
(defun slot-form (slot)
  (let ((name (if (consp slot) (car slot) slot)) (initargs nil) (initform nil) (allocation :instance))
    (do ((options (if (consp slot) (cdr slot)) (cddr options))) ((null options))
      (case (car options)
        (:initarg (setq initargs (append initargs (list (cadr options)))))
        (:initform (setq initform `(lambda () ,(cadr options))))
        (:allocation
         (unless (member (cadr options) '(:instance :class))
           (error "DEFCLASS: a slot is kept by each :INSTANCE or by the :CLASS, and not by ~S" (cadr options)))
         (setq allocation (cadr options)))
        ((:reader :writer :accessor :type :documentation))
        (t (error "DEFCLASS with the slot option ~S, which is not here yet" (car options)))))
    `(list ',name ',initargs ,initform ,allocation)))

(defun accessor-forms (slot)
  (let ((forms nil) (object (gensym)) (value (gensym)))
    (do ((options (if (consp slot) (cdr slot)) (cddr options))) ((null options) (reverse forms))
      (let ((name (cadr options)))
        (when (member (car options) '(:reader :accessor))
          (setq forms (cons `(list ',name :reader
                                   (lambda (,object) (slot-value ,object ',(car slot)))
                                   ,(maker-form name))
                            forms)))
        (when (member (car options) '(:writer :accessor))
          (let ((name (if (eq (car options) :writer) name (list 'setf name))))
            (setq forms (cons `(list ',name :writer
                                     (lambda (,value ,object) (set-slot-value ,object ',(car slot) ,value))
                                     ,(maker-form name))
                              forms))))))))

(defmacro defclass (name superclasses slots &rest options)
  (let ((defaults nil))
    (dolist (option options)
      (cond ((and (consp option) (eq (car option) :default-initargs))
             (do ((rest (cdr option) (cddr rest))) ((null rest))
               (setq defaults (append defaults (list `(list ,(car rest) (lambda () ,(cadr rest))))))))
            ((and (consp option) (eq (car option) :documentation)))
            (t (error "DEFCLASS with ~S, which is not here yet" option))))
    `(ensure-class ',name ',superclasses
                   (list ,@(mapcar #'slot-form slots))
                   (list ,@defaults)
                   (list ,@(mapcan #'accessor-forms slots)))))

;; The methods that the definition of a class made for its slots go when
;; the class is defined again: the new definition makes its own.
(defun forget-accessors (class)
  (dolist (pair (class-accessors class))
    (let ((generic (car pair)))
      (setf (standard-generic-function-methods generic)
            (remove (cdr pair) (standard-generic-function-methods generic)))
      (tune generic)))
  (setf (class-accessors class) nil))

(defun ensure-class (name superclasses slots defaults accessors)
  (let ((class (find-class name nil))
        (above (mapcar #'find-class (or superclasses '(standard-object)))))
    (unless (and name (symbolp name))
      (error "~S cannot be the name of a class" name))
    (dolist (super above)
      (unless (eq (class-kind super) 'standard-class)
        (error "~S cannot be defined as a kind of ~S: only a class that DEFCLASS defined can have a class below it"
               name (class-name super))))
    (when (and class (not (eq (class-kind class) 'standard-class)))
      (error "~S is a class already, and not one that DEFCLASS defined: it cannot be defined again" name))
    (let ((new (or class (make-class :name name :kind 'standard-class))))
      ;; before anything is changed: the order of the classes above, which may not be there to be had
      (precedence new above)
      (when class
        (forget-accessors class)
        (setq *epoch* (1+ *epoch*)))
      (setf (class-direct-superclasses new) above
            (class-direct-slots new)
            (mapcar (lambda (slot)
                      (let* ((was (find-slot (car slot) (class-direct-slots new)))
                             (cell (if (eq (cadddr slot) :class)
                                       (or (and was (slot-cell was)) (list *unbound*)))))
                        (when (and cell (caddr slot) (eq (car cell) *unbound*))
                          (setf (car cell) (funcall (caddr slot))))
                        (make-slot :name (car slot) :initargs (cadr slot) :initfunction (caddr slot)
                                   :allocation (cadddr slot) :cell cell)))
                    slots)
            (class-direct-default-initargs new) defaults)
      (finalize new)
      (setf (get name 'class) new)
      (dolist (accessor accessors)
        (let ((method (if (eq (cadr accessor) :reader)
                          (define-method (car accessor) nil '(object) (list new)
                                         (caddr accessor) nil (cadddr accessor))
                          (define-method (car accessor) nil '(value object) (list (find-class 't) new)
                                         (caddr accessor) nil (cadddr accessor)))))
          (setf (class-accessors new)
                (cons (cons (standard-method-generic-function method) method) (class-accessors new)))))
      new)))

;;; What the language itself defines with them

(define-condition unbound-slot (cell-error simple-condition)
  ((instance :initarg :instance :reader unbound-slot-instance)))

(defgeneric slot-unbound (class instance name))

(defmethod slot-unbound (class instance name)
  (declare (ignore class))
  (error 'unbound-slot :name name :instance instance
                       :format-control "the slot ~S of ~S has no value"
                       :format-arguments (list name instance)))

(defgeneric slot-missing (class instance name operation &optional value))

(defmethod slot-missing (class instance name operation &optional value)
  (declare (ignore class operation value))
  (error "~S has no slot named ~S" instance name))

(defgeneric no-applicable-method (generic &rest arguments))

(defmethod no-applicable-method (generic &rest arguments)
  (error "~S has no method for the arguments ~S" (standard-generic-function-name (kept-by generic)) arguments))

(defgeneric no-next-method (generic method &rest arguments))

(defmethod no-next-method (generic method &rest arguments)
  (declare (ignore method))
  (error "~S has no next method for the arguments ~S" (standard-generic-function-name (kept-by generic)) arguments))

(defgeneric shared-initialize (instance names &rest initargs))

(defmethod shared-initialize (instance names &rest initargs)
  (fill-slots instance names initargs))

(defgeneric initialize-instance (instance &rest initargs))

(defmethod initialize-instance (instance &rest initargs)
  (apply #'shared-initialize instance t initargs))

;; The keywords that the methods take which some calls come to, each of
;; them the name of a generic function and its arguments: T for any.
(defun method-keys (calls)
  (let ((keys nil))
    (dolist (call calls keys)
      (dolist (method (applicable (generic-named (car call)) (cdr call)))
        (cond ((eq (standard-method-keys method) t) (return-from method-keys t))
              (t (setq keys (append (standard-method-keys method) keys))))))))

;; What is done with keywords, as an error says it: an instance of CLASS
;; is made, or one of another class is given that class (FROM is the class
;; that it had), or one is brought up to its class (FROM is T).
(defun done-with-keywords (class from verb)
  (cond ((null from) (format nil "an instance of ~S ~A made" (class-name class) verb))
        ((eq from t) (format nil "an instance of ~S ~A brought up to its class" (class-name class) verb))
        (t (format nil "an instance of ~S ~A given the class ~S" (class-name from) verb (class-name class)))))

;; An argument that fills no slot and that no method takes is a mistake,
;; a keyword that was typed wrongly more often than not. The methods are
;; the ones that CALLS come to.
(defun check-initargs (class initargs calls &optional from)
  (let ((more :unasked))
    (do ((rest initargs (cddr rest))) ((null rest))
      (when (null (cdr rest))
        (error "~A with keywords and values in turn, and ~S has no value"
               (done-with-keywords class from "is") (car rest)))
      (unless (or (member (car rest) (class-initargs class)) (eq (car rest) :allow-other-keys))
        (when (eq more :unasked)
          (setq more (if (getf initargs :allow-other-keys) t (method-keys calls))))
        (unless (or (eq more t) (member (car rest) more))
          (error "~A with ~S: no slot is filled by it, and no method takes it"
                 (done-with-keywords class from "cannot be") (car rest)))))))

(defun with-defaults (class initargs)
  (let ((more nil))
    (dolist (default (class-default-initargs class))
      (unless (first-supplied (list (car default)) initargs)
        (setq more (append more (list (car default) (funcall (cadr default)))))))
    (append initargs more)))

(defun make-instance (class &rest initargs)
  (let ((class (fresh (if (symbolp class) (find-class class) class))))
    (unless (eq (class-kind class) 'standard-class)
      (error "MAKE-INSTANCE makes an instance of a class that DEFCLASS defined, and ~S is not one"
             (class-name class)))
    (let ((initargs (with-defaults class initargs))
          (instance (allocate class)))
      (check-initargs class initargs
                      (list (list 'initialize-instance instance) (list 'shared-initialize instance t)))
      (apply #'initialize-instance instance initargs)
      instance)))

(defgeneric reinitialize-instance (instance &rest initargs))

(defmethod reinitialize-instance (instance &rest initargs)
  (check-initargs (current instance) initargs
                  (list (list 'reinitialize-instance instance) (list 'shared-initialize instance nil)))
  (apply #'shared-initialize instance nil initargs))

;;; An instance that is given another class, and one whose class changed
;;;
;;; CHANGE-CLASS gives an instance another class while it stays the object
;;; that it is. A class that is defined again does as much to its
;;; instances, one at a time as each is next looked at (BRING-UP, above),
;;; and MAKE-INSTANCES-OBSOLETE has the instances of a class brought up
;;; that way without the class being defined again. Either way a generic
;;; function is called with the instance once it has its new slots, for a
;;; program's methods to have their say in what becomes of it.

;; The instance was of another class, and PREVIOUS is what it was then: an
;; instance of that class with the slots and the values that it had, a
;; copy that is there for this call. The slots that are new to it are the
;; ones of its class now for which the other class has no slot of that
;; name, and they begin as the class says, unless a keyword fills them.
(defgeneric update-instance-for-different-class (previous current &rest initargs))

(defmethod update-instance-for-different-class ((previous standard-object) (instance standard-object) &rest initargs)
  (let* ((class (current instance)) (from (current previous))
         (layout (class-layout class)) (added nil))
    (dotimes (index (length layout))
      (unless (find-slot (svref layout index) (class-slots from))
        (setq added (cons (svref layout index) added))))
    (setq added (reverse added))
    (check-initargs class initargs
                    (list (list 'update-instance-for-different-class previous instance)
                          (list 'shared-initialize instance added))
                    from)
    (apply #'shared-initialize instance added initargs)))

;; CHANGE-CLASS for an instance of a class that DEFCLASS defined and such
;; a class. The instance gets the slots that the class gives its
;; instances for themselves: one that it had under that name keeps its
;; value, or stays without one, also when its instances had that slot
;; between them; and the others are new. Its own slots that the class has
;; not are dropped. Then UPDATE-INSTANCE-FOR-DIFFERENT-CLASS is called
;; with the instance as it was and as it is, and the instance has its
;; class when that call comes back: when it is left in another way, by an
;; error for one, a keyword that nothing takes among them, the instance
;; is put back as it was.
(defun change (instance class initargs)
  (unless (standard-object-p instance)
    (error "CHANGE-CLASS gives another class to an instance of a class that DEFCLASS defined, and ~S is not one"
           instance))
  (let* ((from (current instance))
         (class (fresh class))
         (was (standard-object-layout instance))
         (values (standard-object-slots instance))
         (layout (class-layout class))
         (slots (make-array (length layout) :initial-element *unbound*))
         (previous (make-standard-object :class from :layout was :slots values))
         (done nil))
    (dotimes (index (length layout))
      (let* ((name (svref layout index))
             (place (index-of was name))
             (cell (if place nil (assoc name (class-shared from)))))
        (cond (place (setf (svref slots index) (svref values place)))
              (cell (setf (svref slots index) (car (cdr cell)))))))
    (setf (standard-object-class instance) class
          (standard-object-layout instance) layout
          (standard-object-slots instance) slots)
    (unwind-protect
        (progn
          (apply #'update-instance-for-different-class previous instance initargs)
          (setq done t))
      (unless done
        (setf (standard-object-class instance) from
              (standard-object-layout instance) was
              (standard-object-slots instance) values)))
    instance))

(defgeneric change-class (instance class &rest initargs))

(defmethod change-class ((instance standard-object) (class standard-class) &rest initargs)
  (change instance class initargs))

(defmethod change-class (instance (class symbol) &rest initargs)
  (apply #'change-class instance (find-class class) initargs))

;; An instance was brought up to its class, which was defined again or
;; told that its instances are obsolete (BRING-UP). ADDED are the names of
;; the slots that are new to it, which begin as the class says, DISCARDED
;; the names of the ones that it had and has no more, and PROPERTY-LIST
;; what those held, a name and a value in turn, for the ones that held
;; something.
(defgeneric update-instance-for-redefined-class (instance added discarded property-list &rest initargs))

(defmethod update-instance-for-redefined-class ((instance standard-object) added discarded property-list &rest initargs)
  (check-initargs (current instance) initargs
                  (list (list 'update-instance-for-redefined-class instance added discarded property-list)
                        (list 'shared-initialize instance added))
                  t)
  (apply #'shared-initialize instance added initargs))

;; The instances of a class, and of every class below it, are brought up
;; to it the next time each is looked at, as if the class had been
;; defined again with the slots that it has: the count moves on, and
;; LAY-OUT gives those classes a new vector of names.
(defgeneric make-instances-obsolete (class))

(defmethod make-instances-obsolete ((class standard-class))
  (setq *epoch* (1+ *epoch*))
  (setf (class-obsolete class) *epoch*)
  class)

(defmethod make-instances-obsolete ((class symbol))
  (make-instances-obsolete (find-class class))
  class)

;;; Printing
;;;
;;; An instance is written by PRINT-OBJECT, which is given the object and
;;; a stream. The printer, which is in C, asks for the text of every
;;; instance that it comes to, wherever in a list (kernel/lisp/builtin.c).
;;; With no method of its class's own an instance is written as the name of
;;; its class and its address, #<ACCOUNT {40000012A458}>: two instances of
;;; a class never show the same text, and one shows the same text every
;;; time.

;; What tells an object from every other that is there: its address, in
;; hexadecimal between braces, {40000012A458}, the way SBCL writes one. It
;; is the last thing before the > and has a space before it when something
;; was written there. An integer or a character has no address and gets
;; nothing. The digits are made here: FORMAT's ~X is in a file that is
;; loaded after this one.
(defun write-identity (object stream space)
  (let ((address (address-of object)) (digits nil))
    (when address
      (do ((left address (floor left 16))) ((< left 16) (push left digits))
        (push (mod left 16) digits))
      (write-string (if space " {" "{") stream)
      (dolist (digit digits)
        (write-char (char "0123456789ABCDEF" digit) stream))
      (write-string "}" stream))))

(defmacro print-unreadable-object ((object stream &key type identity) &body body)
  (let ((thing (gensym)) (to (gensym)) (typed (gensym)) (told-apart (gensym)))
    `(let ((,thing ,object) (,to ,stream) (,typed ,type) (,told-apart ,identity))
       (write-string "#<" ,to)
       (when ,typed
         (prin1 (type-of ,thing) ,to)
         ,@(if body `((write-string " " ,to))))
       ,@body
       (when ,told-apart
         (write-identity ,thing ,to ,(if body t typed)))
       (write-string ">" ,to)
       nil)))

(defun specializer-name (specializer)
  (if (consp specializer) specializer (class-name specializer)))

(defgeneric print-object (object stream))

(defmethod print-object (object stream)
  (write-string (plain-text object) stream)
  object)

(defmethod print-object ((object standard-object) stream)
  (print-unreadable-object (object stream :type t :identity t))
  object)

(defmethod print-object ((class class) stream)
  (print-unreadable-object (class stream)
    (format stream "~S ~S" (class-kind class) (class-name class)))
  class)

(defmethod print-object ((generic standard-generic-function) stream)
  (let ((kept (kept-by generic)))
    (print-unreadable-object (generic stream)
      (format stream "STANDARD-GENERIC-FUNCTION ~S (~D)" (standard-generic-function-name kept)
              (length (standard-generic-function-methods kept)))))
  generic)

(defmethod print-object ((method standard-method) stream)
  (print-unreadable-object (method stream)
    (format stream "STANDARD-METHOD ~S" (standard-generic-function-name (standard-method-generic-function method)))
    (dolist (qualifier (standard-method-qualifiers method))
      (format stream " ~S" qualifier))
    (format stream " ~S" (mapcar #'specializer-name (standard-method-specializers method))))
  method)

#+clara
(defun cl::%object-text (object)
  (with-output-to-string (stream)
    (print-object object stream)))
