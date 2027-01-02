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
          make-instance allocate-instance initialize-instance reinitialize-instance shared-initialize
          make-load-form make-load-form-saving-slots
          change-class update-instance-for-different-class
          update-instance-for-redefined-class make-instances-obsolete
          slot-value slot-boundp slot-makunbound slot-exists-p with-slots with-accessors
          slot-unbound slot-missing unbound-slot unbound-slot-instance
          call-next-method next-method-p no-applicable-method no-next-method compute-applicable-methods
          find-method remove-method add-method ensure-generic-function
          define-method-combination call-method make-method method-qualifiers function-keywords
          invalid-method-error method-combination-error method-combination standard
          class-of find-class class-name typep type-of typecase etypecase ctypecase
          subtypep deftype check-type coerce upgraded-complex-part-type
          unsigned-byte signed-byte simple-vector simple-array simple-string
          print-object print-unreadable-object documentation describe describe-object inspect ed
          standard-object standard-class built-in-class structure-class structure-object class
          generic-function standard-generic-function method standard-method
          number real integer fixnum bignum ratio symbol keyword boolean
          single-float double-float short-float long-float
          sequence array package stream satisfies))

(defpackage "CLARA.CLOS"
  (:use "COMMON-LISP"))
(in-package "CLARA.CLOS")

;;; The names of the metaobject protocol are in a package of their own, as
;;; SBCL has them in SB-MOP: what a program asks a class, a generic
;;; function, a method and a slot with ("Asking", below), and the generic
;;; functions that a class of classes has its say through ("Classes of
;;; classes"). The file names some of them before it defines them, so the
;;; package is made here.
(defpackage "CLARA.MOP"
  (:use)
  (:export "CLASS-DIRECT-SUPERCLASSES" "CLASS-PRECEDENCE-LIST" "CLASS-DIRECT-SLOTS" "CLASS-SLOTS"
           "CLASS-DIRECT-DEFAULT-INITARGS" "CLASS-DEFAULT-INITARGS"
           "SLOT-DEFINITION-NAME" "SLOT-DEFINITION-INITARGS" "SLOT-DEFINITION-INITFORM"
           "SLOT-DEFINITION-INITFUNCTION" "SLOT-DEFINITION-ALLOCATION" "SLOT-DEFINITION-TYPE"
           "SLOT-DEFINITION-READERS" "SLOT-DEFINITION-WRITERS"
           "GENERIC-FUNCTION-NAME" "GENERIC-FUNCTION-LAMBDA-LIST" "GENERIC-FUNCTION-METHODS"
           "GENERIC-FUNCTION-METHOD-COMBINATION" "GENERIC-FUNCTION-ARGUMENT-PRECEDENCE-ORDER"
           "METHOD-GENERIC-FUNCTION" "METHOD-SPECIALIZERS" "METHOD-LAMBDA-LIST"
           "ENSURE-CLASS" "ENSURE-CLASS-USING-CLASS" "VALIDATE-SUPERCLASS"
           "FINALIZE-INHERITANCE" "CLASS-FINALIZED-P" "CLASS-PROTOTYPE" "FORWARD-REFERENCED-CLASS"
           "COMPUTE-CLASS-PRECEDENCE-LIST" "COMPUTE-SLOTS" "COMPUTE-EFFECTIVE-SLOT-DEFINITION"
           "COMPUTE-DEFAULT-INITARGS"
           "SLOT-VALUE-USING-CLASS" "SLOT-BOUNDP-USING-CLASS" "SLOT-MAKUNBOUND-USING-CLASS"
           "ADD-DEPENDENT" "REMOVE-DEPENDENT" "MAP-DEPENDENTS" "UPDATE-DEPENDENT"
           "CLASS-DIRECT-SUBCLASSES" "SPECIALIZER-DIRECT-METHODS" "SPECIALIZER-DIRECT-GENERIC-FUNCTIONS"
           "SLOT-DEFINITION-LOCATION" "METHOD-FUNCTION" "GENERIC-FUNCTION-METHOD-CLASS"
           "GENERIC-FUNCTION-DECLARATIONS"
           ;; classes of slots (issue #565)
           "SLOT-DEFINITION" "DIRECT-SLOT-DEFINITION" "EFFECTIVE-SLOT-DEFINITION" "STANDARD-SLOT-DEFINITION"
           "STANDARD-DIRECT-SLOT-DEFINITION" "STANDARD-EFFECTIVE-SLOT-DEFINITION"
           "DIRECT-SLOT-DEFINITION-CLASS" "EFFECTIVE-SLOT-DEFINITION-CLASS" "STANDARD-INSTANCE-ACCESS"
           ;; classes of generic functions and of methods (issue #566)
           "ENSURE-GENERIC-FUNCTION-USING-CLASS" "EQL-SPECIALIZER" "INTERN-EQL-SPECIALIZER"
           "EQL-SPECIALIZER-OBJECT" "STANDARD-READER-METHOD" "STANDARD-WRITER-METHOD"
           "READER-METHOD-CLASS" "WRITER-METHOD-CLASS" "COMPUTE-APPLICABLE-METHODS-USING-CLASSES"
           "COMPUTE-EFFECTIVE-METHOD" "COMPUTE-DISCRIMINATING-FUNCTION" "MAKE-METHOD-LAMBDA"
           "FUNCALLABLE-STANDARD-CLASS" "FUNCALLABLE-STANDARD-OBJECT" "SET-FUNCALLABLE-INSTANCE-FUNCTION"))

;;; What the substrate knows, and SBCL in its place: the host tests define
;;; these seventeen themselves, from what SBCL knows, before they read on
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
;;; the name of a structure's type and the names of its slots, in a list,
;;; and NIL for another name; EMPTY-STRUCTURE is a structure of such a type
;;; with nothing in its slots, and STRUCTURE-SLOT and SET-STRUCTURE-SLOT
;;; read and write a slot of one by its place. CONDITION-PARENTS gives the
;;; types above a type of condition, or :NONE for a name that is no such
;;; type. FUNCTION-NAMED and INSTALL-FUNCTION are the function of a name,
;;; which is a symbol or (SETF symbol). PRINTED-BY-METHOD tells the printer
;;; to ask PRINT-OBJECT for the structures of a type, for the conditions
;;; of a type and of the types below it, and, by the names
;;; STRUCTURE-OBJECT, FUNCTION and T, for every structure, every function
;;; and all of them. PLAIN-TEXT is an object in the printer's own words,
;;; made without asking the printer for anything that it would hand back:
;;; a structure with its slots, and a condition and a function as the
;;; printer writes them when it asks nobody. ADDRESS-OF is where an
;;; object lies in the heap, a number that it keeps for as long as it is
;;; there, and NIL for an integer or a character, which lie nowhere.
;;; WRONG-PROGRAM signals a PROGRAM-ERROR that says the words it is given:
;;; a definition, or a call, that the language says cannot be.
#+clara
(progn
  (defun kind-of (object)
    (cl::%type-of object))

  ;; What the elements of an array can be: T, CHARACTER, BIT or NIL.
  (defun element-kind-of (array)
    (array-element-type array))

  (defun carry (function structure)
    (cl::%set-function-structure function structure))

  (defun carried (object)
    (cl::%function-structure object))

  (defun address-of (object)
    (cl::%address object))

  (defun structure-slots (name)
    (get name 'cl::%structure))

  (defun structure-parent (name)
    (get name 'cl::%includes))

  (defun empty-structure (name)
    (let ((type (structure-slots name)))
      (apply #'cl::%make-structure type (make-list (length (cdr type))))))

  (defun structure-slot (object name index)
    (cl::%structure-ref object name index))

  (defun set-structure-slot (object name index value)
    (cl::%structure-set object name index value))

  (defun condition-parents (name)
    (let ((known (get name 'cl::%condition)))
      (if known (car known) :none)))

  ;; The slots of a condition (lisp/boot.lisp): the names that
  ;; DEFINE-CONDITION gave its type and the types above it, and what the
  ;; condition holds for one of them, with whether it holds anything.
  (defun condition-slot-names (object)
    (mapcar #'car (cl::%slots (cl::%condition-type object))))

  ;; The slots of a type of condition by its name, its own and the ones of
  ;; the types above it, the most recent first, for CLASS-SLOTS (issue #300).
  (defun condition-type-slots (name)
    (mapcar #'car (cl::%slots name)))

  (defun condition-slot (object name)
    (let ((found (cl::%supplied (cl::%condition-slots object) name)))
      (values (cadr found) (if found t nil))))

  (defun set-condition-slot (object name value)
    (let ((found (cl::%supplied (cl::%condition-slots object) name)))
      (if found
          (rplaca (cdr found) value)
          (cl::%set-condition-slots object (list* name value (cl::%condition-slots object))))
      value))

  (defun unbind-condition-slot (object name)
    (let ((kept nil))
      (do ((rest (cl::%condition-slots object) (cddr rest))) ((null rest))
        (unless (eq (car rest) name)
          (setq kept (list* (cadr rest) (car rest) kept))))
      (cl::%set-condition-slots object (reverse kept))
      object))

  (defun function-symbol (name)
    (if (consp name) (cl::%setf-name (cadr name)) name))

  (defun function-named (name)
    (let ((symbol (function-symbol name)))
      (if (fboundp symbol) (symbol-function symbol))))

  (defun install-function (name function)
    (setf (symbol-function (function-symbol name)) function))

  (defun printed-by-method (name)
    (setf (get name 'cl::%printed) t))

  ;; The TYPE-ERROR of a key that no clause is for, the same with the
  ;; restart STORE-VALUE around it, and a place as bindings for the forms
  ;; inside it and a form that reads it: ECASE and CCASE have all three
  ;; (lisp/boot.lisp).
  (defun no-clause (value form kind items)
    (cl::%no-clause value form kind items))

  (defun no-clause-for (place value form kind items)
    (cl::%no-clause-for place value form kind items))

  (defun place-parts (place environment)
    (cl::%place place environment))

  ;; A name that (PROCLAIM '(DECLARATION name)) made a declaration is
  ;; not the name of a type as well: the error for a form that defines
  ;; one (lisp/boot.lisp, issue #623).
  (defun no-declaration (name what)
    (cl::%no-declaration name what))

  ;; A definition or a call that the language says cannot be: the
  ;; PROGRAM-ERROR that it asks for, with the words of this file in it.
  (defun wrong-program (control &rest arguments)
    (error (cl::%make-condition 'program-error (apply #'format nil control arguments) nil)))

  ;; Something with a name that is not there, a class, a type or a method
  ;; combination: a CELL-ERROR, which keeps the name, as an
  ;; UNDEFINED-FUNCTION keeps the name of a function, with the words of
  ;; this file in it. Whoever passed over a form for it can ask later
  ;; whether the thing is there by then (THERE-P; lisp/system.lisp, issue
  ;; #475). SBCL's condition for a class that is not there is a CELL-ERROR
  ;; too.
  (defun missing (name control &rest arguments)
    (error (cl::%make-condition 'cell-error (cl::%plainly (apply #'format nil control arguments))
                                (list 'cl::name name))))

  ;; What the printer itself writes of an object, for the method that a
  ;; program's method hands on to. The printer bound its variables for the
  ;; method that asked (kernel/lisp/builtin.c), *PRINT-ESCAPE* among them,
  ;; and WRITE-TO-STRING goes by all of them: so a condition is what it
  ;; says when it is written for a person, and a slot is written as the
  ;; structure around it is.
  (defun plain-text (object)
    (let* ((kind (kind-of object)) (slots (structure-slots kind)))
      (cond ((functionp object) (cl::%plain object))
            ;; A condition written for a person is what its report says, run
            ;; now (issue #302), which %CONDITION-TEXT gives: this method is
            ;; where a direct (PRINT-OBJECT condition stream) reaches the
            ;; report (the ANSI suite's CONDITION-17/18-REPORT), and where a
            ;; program's method hands on to it with CALL-NEXT-METHOD. Written
            ;; to be read again (escaped), or with no report, it is its type
            ;; and its slots, as %PLAIN writes it with nobody to ask.
            ((listp (condition-parents kind))
             (let ((text (unless *print-escape* (cl::%condition-text object))))
               (if text text (cl::%plain object))))
            ((null slots)
             (write-to-string object))
            (t
             (let ((index -1))
               (format nil "#S(~A~A)" (write-to-string (car slots))
                       (apply #'concatenate 'string
                              (mapcar (lambda (slot)
                                        (setq index (1+ index))
                                        (format nil " :~A ~A" slot
                                                (write-to-string (cl::%structure-ref object (car slots) index))))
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
  proper-name                ; its name: CLASS-NAME is a generic function, for a program, and the object system reads
                             ; the slot (issue #649)
  kind                       ; STANDARD-CLASS, BUILT-IN-CLASS or STRUCTURE-CLASS: what made it, and the name of the class
                             ; of this class, unless that is a class of a program's (METACLASS)
  direct-superclasses        ; the classes that it was defined as a kind of, in that order
  direct-slots               ; the slots that its own definition names
  direct-default-initargs    ; (keyword form function) for each of its :DEFAULT-INITARGS
  precedence-list            ; the class, and every class above it, the most specific first
  slots                      ; every slot of an instance, its own and the ones from above
  layout                     ; the names of the slots that each instance has for itself, in a vector
  shared                     ; (name . cell) for each slot that the instances have between them
  default-initargs
  initargs                   ; every keyword that fills a slot
  epoch
  (obsolete 0)               ; the count at which its instances were last told that they are obsolete
  accessors                  ; (generic-function . method) for each method that its definition made
  metaclass                  ; the class of this class when a program defined that one, as a kind of STANDARD-CLASS
  self                       ; of such a class: an instance of its class, which holds the slots that the class has as one
  meta                       ; true when its instances are classes: STANDARD-CLASS, and every class below it
  (settled 0)                ; the count at which its instances last got the slots that they have
  prototype                  ; an instance of it that nothing filled, once one was asked for
  documentation              ; the text that its definition wrote about it, or NIL
  former                     ; (layout . shared) for each vector of names that its instances had before this one, with
                             ; the slots that they had between them then: an instance that is brought up keeps the
                             ; value of such a slot when it has the slot for itself now (issue #273)
  dependents)                ; the objects that CLARA.MOP:ADD-DEPENDENT put on it, each told with UPDATE-DEPENDENT when
                             ; the class is defined again (issue #568)

(defstruct slot
  name
  initargs
  initfunction               ; a function of no arguments for the value that it begins with, or NIL
  allocation                 ; :INSTANCE or :CLASS
  cell                       ; of a slot that the instances share: a cons whose CAR is the value
  initform                   ; the form for the value that it begins with, as it was written
  (type t)                   ; what :TYPE said of it, which no value is held against
  readers                    ; of a slot as a class's own definition has it: the names of the functions that read it,
  writers                    ; and of the ones that write it
  documentation              ; the text that the definition wrote about it, or NIL
  location                   ; of a slot that an instance has: where its value is, the place among the instance's own
                             ; slots for an :INSTANCE slot and the shared cons for a :CLASS one, worked out by SETTLE (issue #300)
  extra                      ; (keyword value) in turn for each slot option of a program's own, which a class of a slot of
                             ; a program's kind keeps for its instances (issue #565)
  self)                      ; an instance of the class that a slot of a program's kind is of, which holds the slot as that
                             ; class keeps it, made when a program asks for the slot and kept here (issue #565, as CLASS-SELF)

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
  combined                   ; (methods . function): what a list of methods comes to under another combination than STANDARD
  documentation              ; the text that DEFGENERIC wrote about it, or NIL
  unsaid                     ; true while nobody has said its parameters: ENSURE-GENERIC-FUNCTION made it without a
                             ; lambda list, and its first method says them
  own                        ; the methods that its DEFGENERIC made with :METHOD, which go when the form is evaluated again
  dependents                 ; the objects that CLARA.MOP:ADD-DEPENDENT put on it, each told with UPDATE-DEPENDENT when
                             ; a method is added or removed (issue #568)
  program-class              ; of a generic function of a program's own class (a kind of STANDARD-GENERIC-FUNCTION with
                             ; the metaclass FUNCALLABLE-STANDARD-CLASS): that class; NIL for a standard one (issue #566)
  self                       ; an instance of PROGRAM-CLASS that holds its slots, beside the structure, as CLASS-SELF is
                             ; beside a class (issue #566)
  discriminator)             ; the function that a call of a generic function of a program's class comes to, which
                             ; COMPUTE-DISCRIMINATING-FUNCTION makes and SET-FUNCALLABLE-INSTANCE-FUNCTION sets (issue #566)

(defstruct standard-method
  generic-function           ; the one that it was last a method of: METHOD-HOME says whether it still is
  qualifiers
  specializers               ; for each required parameter a class, or (EQL object)
  lambda-list
  function
  next                       ; true when the function wants to be told which methods come after it
  keys                       ; the keywords that it takes, T for any, NIL for none
  documentation)             ; the text at the head of its body, or NIL

;; A method combination, which is a way of putting together the methods
;; that fit a call. STANDARD has neither an operator nor a function.
(defstruct method-combination
  name
  operator                   ; of one that the short form of DEFINE-METHOD-COMBINATION made: what the methods' values go to,
  identity                   ; and whether one method by itself goes without it
  groups                     ; of one that the long form made: for each of its groups which methods are in it, patterns
                             ; for what stands before a method's parameters or the name of a function that is asked,
  function                   ; and a function of the generic function, the methods that fit and what DEFGENERIC wrote
                             ; after the name, which gives the form that those methods come to
  documentation              ; the text that its definition wrote about it, or NIL
  descriptions)              ; (group . text) for each group of the long form that has a :DESCRIPTION

;;; Texts, where they are kept
;;;
;;; A definition can say in a text what it defines: the string at the head
;;; of a body, or what :DOCUMENTATION wrote. A class, a slot, a generic
;;; function, a method and a method combination keep theirs themselves
;;; (DOCUMENTATION, below). The others are kept here, under the object or
;;; under (kind . name): the text that a function was given after it was
;;; made, the text of a package, and what a name is said to be as a
;;; variable, as a place for SETF, as a compiler macro, and as a type or a
;;; structure that has no class. A function that has a text here is held
;;; by it, as a name is.
(defvar *texts* (make-hash-table :test 'equal))

(defun keep-text (key text)
  (if text
      (setf (gethash key *texts*) text)
      (remhash key *texts*))
  text)

;; The text at the head of a body: a string before the forms, which may
;; stand among the declarations. A string that is the last form is the
;; value of the body.
(defun body-text (body)
  (loop
    (cond ((and (consp (car body)) (eq (car (car body)) 'declare))
           (setq body (cdr body)))
          (t (return (if (and (stringp (car body)) (cdr body)) (car body)))))))

;; What :DOCUMENTATION wrote, which is a text or nothing.
(defun a-text (text where name)
  (unless (or (null text) (stringp text))
    (error "~A ~S with the :DOCUMENTATION ~S, which is no text" where name text))
  text)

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
                 (class-proper-name class) (mapcar #'class-proper-name left)))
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
;; that says them, and can be filled by the keywords of them all.

;; (name slot...) for each name that a slot of the class or of a class
;; above it has: the slots of that name as the classes' own definitions
;; have them, the most specific first.
(defun slots-by-name (class)
  (let ((groups nil))
    (dolist (above (class-precedence-list class))
      (dolist (direct (class-direct-slots above))
        (let ((group (assoc (slot-name direct) groups)))
          (if group
              (setf (cdr group) (append (cdr group) (list direct)))
              (setq groups (append groups (list (list (slot-name direct) direct))))))))
    groups))

;; The one slot that the slots of one name come to.
(defun merged-slot (directs)
  (let ((own (copy-slot (car directs))))
    (setf (slot-readers own) nil
          (slot-writers own) nil
          ;; the effective slot makes its own instance when a program asks (issue #565)
          (slot-self own) nil)
    (dolist (direct (cdr directs))
      (dolist (initarg (slot-initargs direct))
        (unless (member initarg (slot-initargs own))
          (setf (slot-initargs own) (append (slot-initargs own) (list initarg)))))
      ;; A slot option of a program's own takes the most specific class's value,
      ;; which is the first direct slot's: the others fill in what it leaves (issue #565).
      (do ((rest (slot-extra direct) (cddr rest))) ((null rest))
        (unless (member (car rest) (slot-extra own))
          (setf (slot-extra own) (append (slot-extra own) (list (car rest) (cadr rest))))))
      (unless (slot-initfunction own)
        (setf (slot-initfunction own) (slot-initfunction direct)
              (slot-initform own) (slot-initform direct)))
      (unless (slot-documentation own)
        (setf (slot-documentation own) (slot-documentation direct))))
    own))

;; The defaults of the keywords, the most specific class's first: (keyword
;; form function) for each.
(defun merged-defaults (class)
  (let ((defaults nil))
    (dolist (above (class-precedence-list class))
      (dolist (default (class-direct-default-initargs above))
        (unless (assoc (car default) defaults)
          (setq defaults (append defaults (list default))))))
    defaults))

;; The class takes the slots and the defaults that were worked out for it.
;; The instances go by the vector of names itself, and one that has another
;; vector is brought up (CURRENT): so the class gets a new one when the
;; names are others or in another order, and when the instances of the
;; class, or of a class above it, were told that they are obsolete since
;; this one was made.
(defun settle (class slots defaults)
  (let ((names nil) (shared nil) (initargs nil) (obsolete 0)
        (layout-before (class-layout class)) (shared-before (class-shared class)))
    (dolist (above (class-precedence-list class))
      (setq obsolete (max obsolete (class-obsolete above))))
    (dolist (slot slots)
      (if (eq (slot-allocation slot) :class)
          (progn
            (setf (slot-location slot) (slot-cell slot))
            (setq shared (cons (cons (slot-name slot) (slot-cell slot)) shared)))
          (progn
            (setf (slot-location slot) (length names))
            (setq names (append names (list (slot-name slot))))))
      (dolist (initarg (slot-initargs slot))
        (unless (member initarg initargs)
          (setq initargs (cons initarg initargs)))))
    (setf (class-slots class) slots
          (class-default-initargs class) defaults
          (class-shared class) shared
          (class-initargs class) initargs
          (class-meta class) (if (member (get 'standard-class '%class) (class-precedence-list class)) t nil))
    (unless (and (same-names-p names (class-layout class))
                 (<= obsolete (class-settled class)))
      (let ((layout (make-array (length names) :initial-element nil)) (index 0))
        (dolist (name names)
          (setf (svref layout index) name)
          (setq index (1+ index)))
        (setf (class-layout class) layout)
        ;; The instances that have the vector of before had these slots between them.
        (when (and layout-before shared-before)
          (setf (class-former class) (cons (cons layout-before shared-before) (class-former class))))))
    (setf (class-settled class) *epoch*)))

;; A class can be defined before a class that it is a kind of. The name
;; of that one has a stand-in among the classes above it, a class of
;; CLARA.MOP:FORWARD-REFERENCED-CLASS that no name has, until the class
;; is defined: the next look at the class below puts it in the stand-in's
;; place. A class with a stand-in above it, however far above, waits: it
;; is a class and has a name, and what it keeps is not worked out, so it
;; has no instances yet.
(defun stand-in-p (class)
  (eq (class-kind class) 'clara.mop:forward-referenced-class))

;; The class of a name that a definition says its class is a kind of, or
;; a stand-in for a name that has no class yet. The stand-in is kept under
;; the name, so FIND-CLASS gives it and DEFMETHOD takes it for a parameter
;; (issue #621): a name that no class waits for has none, and FIND-CLASS
;; still signals its error for that name. A class itself is taken as it is.
(defun class-above (name)
  (cond ((class-p name) name)
        ((find-class name nil))
        ((and name (symbolp name))
         (setf (get name '%class)
               (make-class :proper-name name :kind 'clara.mop:forward-referenced-class)))
        (t (find-class name))))

;; Whether NEW can be defined as a kind of SUPER.
(defun check-above (new super)
  (unless (or (eq (class-kind super) 'standard-class)
              ;; A funcallable class of a program's own is a kind of STANDARD-GENERIC-FUNCTION or
              ;; FUNCALLABLE-STANDARD-OBJECT, which DEFCLASS did not define (issue #566).
              (and (funcallable-metaclass-p (class-of new))
                   (member super (list (find-class 'standard-generic-function)
                                       (find-class 'clara.mop:funcallable-standard-object)
                                       (find-class 'generic-function) (find-class 'function)))))
    (error "~S cannot be defined as a kind of ~S: only a class that DEFCLASS defined can have a class below it"
           (class-proper-name new) (class-proper-name super)))
  (when (or (class-metaclass new) (class-metaclass super))
    (unless (clara.mop:validate-superclass new super)
      (error "~S, a class of ~S, cannot be defined as a kind of ~S, a class of ~S: a method of CLARA.MOP:VALIDATE-SUPERCLASS for the two says when it can"
             (class-proper-name new) (class-proper-name (class-of new)) (class-proper-name super) (class-proper-name (class-of super))))))

;; The instances of a class that is there stay what they are: they do not
;; become classes, and classes do not stop being classes. ORDER is the
;; class and the classes above it as they are to be.
(defun check-meta (class order)
  (let ((meta (if (member (get 'standard-class '%class) order) t nil)))
    (unless (eq meta (class-meta class))
      (error "~S is defined already, ~:[and not ~;~]as a kind of STANDARD-CLASS: its instances cannot ~:[become~;stop being~] classes"
             (class-proper-name class) (class-meta class) (class-meta class)))))

;; The classes ABOVE, which CLASS is or is to be a kind of, and every class
;; above those: a stand-in whose class is there now gives its place to the
;; class, which is held against the class below it as a definition would.
;; Says the name of a class that is still not defined, or NIL.
(defun missing-above (class above)
  (let ((seen nil))
    (labels ((walk (below list)
               (do ((rest list (cdr rest))) ((null rest))
                 (when (stand-in-p (car rest))
                   (let ((found (find-class (class-proper-name (car rest)) nil)))
                     (when (or (null found) (stand-in-p found))
                       (return-from missing-above (class-proper-name (car rest))))
                     (check-above below found)
                     (setf (car rest) found)))
                 (unless (member (car rest) seen)
                   (setq seen (cons (car rest) seen))
                   (walk (car rest) (class-direct-superclasses (car rest)))))))
      (walk class above)
      nil)))

(defun refuse-waiting (class)
  (let ((missing (missing-above class (class-direct-superclasses class))))
    (when missing
      (missing missing "the class ~S cannot be used yet: ~S, a class above it, is not defined"
               (class-proper-name class) missing))))

;; A shared slot of the class's own that has no value takes the first
;; value that a class above says for it. The most specific class says
;; where a slot is, and the first value comes from the most specific
;; class that says one (CLHS 7.5.3, issue #660). The first value that the
;; class itself says was taken where the slot was made (DEFINE-ANEW). This
;; is asked when the class is worked out for the first time and when it
;; is defined again, as that one is.
(defun begin-shared (class)
  (dolist (direct (class-direct-slots class))
    (let ((cell (slot-cell direct)))
      (when (and cell (eq (car cell) *unbound*))
        (let ((slot (find-slot (slot-name direct) (class-slots class))))
          (when (and slot (slot-initfunction slot))
            (setf (car cell) (funcall (slot-initfunction slot)))))))))

;; What a class keeps is worked out: the classes above it in their order,
;; and what its instances hold. A class of a class of a program's is
;; worked out by FINALIZE-INHERITANCE, which that class can have methods
;; for ("Classes of classes", below). The class says that it is worked out
;; before those methods run: one of them that asks the class meanwhile is
;; told what is there so far, and does not come here again.
(defun finalize (class)
  (refuse-waiting class)
  (cond ((class-metaclass class)
         (let ((was (class-epoch class)) (done nil))
           (setf (class-epoch class) *epoch*)
           (unwind-protect
               (progn
                 (clara.mop:finalize-inheritance class)
                 (setq done t))
             (unless done
               (setf (class-epoch class) was)))))
        (t
         (let ((order (precedence class (class-direct-superclasses class))))
           (when (class-layout class) ; it has been worked out before, and may have instances
             (check-meta class order))
           (setf (class-precedence-list class) order))
         (when (eq (class-kind class) 'standard-class)
           (let ((first (null (class-layout class))))
             (settle class
                     (mapcar (lambda (group) (merged-slot (cdr group))) (slots-by-name class))
                     (merged-defaults class))
             (when first
               (begin-shared class))))
         (setf (class-epoch class) *epoch*)))
  class)

;; The class, with what it keeps worked out as the classes are now.
(defun fresh (class)
  (if (eq (class-epoch class) *epoch*)
      class
      (finalize class)))

(defun define-class (name kind superclasses)
  (let ((class (make-class :proper-name name :kind kind :direct-superclasses superclasses)))
    (finalize class)
    (setf (get name '%class) class)
    class))

;; A structure's type and a type of condition are classes too, which are
;; made when they are first asked for.
(defun implied-class (name)
  (let ((parents (condition-parents name)))
    (cond ((structure-slots name)
           (define-class name 'structure-class (list (find-class (or (structure-parent name) 'structure-object)))))
          ((listp parents)
           (define-class name 'built-in-class (if parents (mapcar #'find-class parents) (list (find-class 't)))))
          (t nil))))

;; The third argument is an environment, what a macro gets after
;; &ENVIRONMENT: a class has its name in every one, so nothing looks at it.
;; A stand-in that a class waits for is given back too (issue #621), but a
;; structure's type or a type of condition that the name later gets takes
;; the stand-in's place, so a stand-in never hides one of those.
(defun find-class (name &optional (errorp t) environment)
  (declare (ignore environment))
  (or (and (symbolp name)
           (let ((known (get name '%class)))
             (if (and known (not (stand-in-p known)))
                 known
                 (or (implied-class name) known))))
      (if errorp
          (missing name "there is no class named ~S" name))))

;; (SETF (FIND-CLASS name) class) makes the name find a class, and with NIL
;; it makes the name find none. The class keeps the name that it has, its
;; instances stay instances of it and its methods stay: only what
;; FIND-CLASS answers for the name changes. A structure's class and a
;; condition's come back when they are asked for, because the type stays.
(defun (setf find-class) (class name &optional errorp environment)
  (declare (ignore errorp environment))
  (unless (symbolp name)
    (error 'simple-type-error :datum name :expected-type 'symbol
           :format-control "~S cannot be the name of a class" :format-arguments (list name)))
  (cond ((null class) (remprop name '%class))
        ((class-p class) (setf (get name '%class) class))
        (t (error 'simple-type-error :datum class :expected-type '(or class null)
                  :format-control "~S is not a class, and (SETF FIND-CLASS) takes a class or NIL"
                  :format-arguments (list class))))
  class)

;; The class of what is no instance of a class that DEFCLASS defined,
;; from what the substrate says it is. It says INTEGER of an integer that
;; fits a word, which is a FIXNUM, and BIGNUM of a longer one: the two
;; classes below INTEGER, and every integer is of one of them.
(defun class-of-kind (kind object)
  (cond ((eq kind 'class)
         (cond ((class-metaclass object))
               ;; STRUCTURE-OBJECT is a class of structures, though no DEFSTRUCT made it.
               ((eq object (get 'structure-object '%class)) (find-class 'structure-class))
               (t (find-class (class-kind object)))))
        ((eq kind 'integer) (get 'fixnum '%class))
        ;; A generic function of a program's own class is a function that carries the structure; its class is
        ;; the one the structure keeps, not STANDARD-GENERIC-FUNCTION (issue #566). A standard one, and anything
        ;; that is no such function, falls through and pays nothing.
        ((eq kind 'standard-generic-function)
         (let ((kept (carried object)))
           (if (and kept (standard-generic-function-p kept) (standard-generic-function-program-class kept))
               (fresh (standard-generic-function-program-class kept))
               (get 'standard-generic-function '%class))))
        ;; A stream says which of the classes below STREAM it is of, when it is of one (lisp/boot.lisp).
        #+clara ((eq kind 'cl::%stream) (get (or (cl::%stream-kind object) 'stream) '%class))
        ;; A pathname with a host is a logical pathname (lisp/boot.lisp).
        #+clara ((eq kind 'pathname) (get (if (stringp (cl::%pathname-host object)) 'logical-pathname 'pathname) '%class))
        (t (or (get kind '%class) (implied-class kind) (find-class 't)))))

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
               (number t) (real number) (rational real) (integer rational) (fixnum integer) (bignum integer)
               (ratio rational)
               (float real) (complex number) (single-float float) (double-float float)
               (character t) (symbol t)
               (sequence t) (list sequence) (cons list) (null symbol list)
               (array t) (vector array sequence) (string vector) (bit-vector vector)
               ;; a thread, a lock and an event are objects of the substrate, each a class of its own (issue #489)
               (clara:thread t) (clara:lock t) (clara:event t)
               (function t) (package t) (stream t) (pathname t) (logical-pathname pathname)
               (string-stream stream) (file-stream stream) (synonym-stream stream) (two-way-stream stream)
               (broadcast-stream stream) (concatenated-stream stream) (echo-stream stream)
               (class standard-object) (standard-class class) (built-in-class class) (structure-class class)
               (clara.mop:forward-referenced-class class)
               (generic-function function) (standard-generic-function generic-function)
               ;; the standard has METHOD below T alone; SBCL and the ANSI suite have STANDARD-OBJECT above it (issue #661)
               (method standard-object) (standard-method method) (method-combination t)))
  (define-class (car row) 'built-in-class (mapcar #'find-class (cdr row))))

;; STANDARD-CLASS is the class of every class that DEFCLASS defines, and a
;; class that DEFCLASS can define a class as a kind of: an instance of
;; such a class is a class.
(let ((class (find-class 'standard-class)))
  (setf (class-kind class) 'standard-class)
  (finalize class))

#+clara
(progn
  ;; A stream is a structure of lisp/boot.lisp's.
  (setf (get 'cl::%stream '%class) (find-class 'stream))
  (dolist (name '(standard-object class standard-generic-function standard-method method-combination))
    (printed-by-method name)))

;;; Types
;;;
;;; A type is a set of objects. A class is one, and so is the name of a
;;; class. There are names that are types and no classes: ATOM, KEYWORD,
;;; BOOLEAN and BIT, the ranges of numbers, (INTEGER 0 9), (MOD 10),
;;; (UNSIGNED-BYTE 8), the kinds of array, (VECTOR CHARACTER 3),
;;; SIMPLE-VECTOR, (ARRAY T (*)), (STRING 3), and (CONS INTEGER STRING).
;;; Types are put together of others with OR, AND and NOT, of objects
;;; with MEMBER and EQL, and of a function that says yes or no with
;;; SATISFIES. And a program gives a type a name of its own with DEFTYPE.
;;;
;;; TYPEP says whether an object is of a type, SUBTYPEP whether every
;;; object of one type is of another, CHECK-TYPE stops a program whose
;;; value is of the wrong one, and COERCE makes an object of a type out of
;;; one that is not. They all go by one form of a type, which CANONICAL
;;; makes of the type as it was written: T, NIL, or a list that begins
;;; with
;;;
;;;   CLASS      and the class;
;;;   OR, AND    and such forms, NOT and one;
;;;   MEMBER     and the objects;
;;;   SATISFIES  and the name of the function;
;;;   INTEGER    and the lowest and the highest that is of it, NIL for
;;;              none;
;;;   KEYWORD    for the keywords;
;;;   CONS       and a form for the CAR and one for the CDR;
;;;   ARRAY      and what it holds, CHARACTER, T, BIT, or NIL for any of
;;;              them, whether it is to be a simple one, and its shape:
;;;              NIL for any, * for a vector, a length, and (:MANY shape)
;;;              for what is no vector;
;;;   VAGUE      and a class and a range as it was written, for the numbers
;;;              of that class in the range that are no integers: the
;;;              ratios and the floats of it;
;;;   COMPLEX    and the kinds of complex numbers that are of it, as a
;;;              number of three bits: 1 for those with rational parts, 2
;;;              for single floats and 4 for double ones;
;;;   FUNCTION-OF and what follows FUNCTION in (FUNCTION (arguments) values),
;;;              as it was written. SUBTYPEP knows that such a type holds
;;;              functions only. TYPEP refuses it, as the standard says.
;;;
;;; Two forms that are EQUAL are one type, so what cannot be said in full
;;; stays in the form as it was written.

;; The integers that fit a word, which are the type FIXNUM. A longer one
;; is a BIGNUM.
(defvar *least* -4611686018427387904)
(defvar *most* 4611686018427387903)

;; An end of a range of numbers as it is written: * or nothing for none,
;; an integer, or (integer) for one that is itself outside. What comes
;; back is the last integer inside, or NIL. A range of numbers that are
;; not all integers can end at a number that is no integer: KIND says
;; which, RATIONAL for a ratio and REAL for a ratio or a float.
(defun bound (written low &optional kind)
  (flet ((of-kind (number)
           (if (eq kind 'rational) (rationalp number) (and kind (realp number)))))
    (cond ((or (null written) (eq written '*)) nil)
          ((integerp written) written)
          ((and (consp written) (integerp (car written)) (null (cdr written)))
           (if low (1+ (car written)) (1- (car written))))
          ((of-kind written) (whole-bound written low nil))
          ((and (consp written) (of-kind (car written)) (null (cdr written)))
           (whole-bound (car written) low t))
          ((eq kind 'rational)
           (error "~S is not where a range of rational numbers ends: an integer or a ratio is, (number), and *" written))
          (kind (error "~S is not where a range of numbers ends: a number is, (number), and *" written))
          (t (error "~S is not where a range of numbers ends: an integer is, (integer), and *" written)))))

;; The last integer inside a range that ends at a number which is no
;; integer, or at a float: the number itself when it is a whole number and
;; counts, and the next integer inward when it does not.
(defun whole-bound (number low outside)
  (let* ((whole (floor number)) (rest (- number whole)))
    (cond (low (if (and (= rest 0) (not outside)) whole (1+ whole)))
          ((and (= rest 0) outside) (1- whole))
          (t whole))))

;; Whether a number is in a range as it is written: nothing is rounded,
;; a float and a rational are compared as the numbers that they are.
(defun within-p (number low high)
  (and (cond ((or (null low) (eq low '*)) t)
             ((consp low) (> number (car low)))
             (t (>= number low)))
       (cond ((or (null high) (eq high '*)) t)
             ((consp high) (< number (car high)))
             (t (<= number high)))))

;; Where a range of numbers can end, as it is written.
(defun end-p (written)
  (or (null written) (eq written '*) (realp written)
      (and (consp written) (realp (car written)) (null (cdr written)))))

;; Whether a range of floats of one format can end there, as it is
;; written: at a float of that format, at a list of one, at * or at
;; nothing.
(defun float-end-p (written kind)
  (or (null written) (eq written '*)
      (and (floatp written) (eq (kind-of written) kind))
      (and (consp written) (null (cdr written))
           (floatp (car written)) (eq (kind-of (car written)) kind))))

;; A type of numbers that are not all integers, with a range or without:
;; the integers of the range, for a type that has any, and its ratios and
;; floats.
;; SHORT-FLOAT is SINGLE-FLOAT and LONG-FLOAT is DOUBLE-FLOAT, as SBCL
;; has them. A range of one format ends at floats of that format (issue
;; #524): (SINGLE-FLOAT 0 1) is an error, as it is in SBCL. FLOAT and REAL
;; take any real number.
(defun number-type (name arguments)
  (let* ((kind (case name (short-float 'single-float) (long-float 'double-float) (t name)))
         (class (find-class kind))
         (low (car arguments)) (high (cadr arguments)))
    (when (member kind '(single-float double-float))
      (dolist (end (list low high))
        (unless (float-end-p end kind)
          (error (if (eq kind 'single-float)
                     "~S cannot end a range of single floats: write a single float, a single float in a list, or *"
                     "~S cannot end a range of double floats: write a double float, a double float in a list, or *")
                 end))))
    (cond ((and (member low '(nil *)) (member high '(nil *)))
           (list 'class class))
          ((eq name 'rational)
           (list 'or (list 'integer (bound low t 'rational) (bound high nil 'rational)) (list 'vague class low high)))
          ((eq name 'real)
           (list 'or (list 'integer (bound low t 'real) (bound high nil 'real)) (list 'vague class low high)))
          ((and (end-p low) (end-p high))
           (list 'vague class low high))
          (t (error "~S is not where a range of numbers ends: a number is, (number), and *"
                    (if (end-p low) high low))))))

;; The integers that fit in so many bits, with a sign or without.
(defun byte-range (written signed)
  (let ((bits (if (and written (not (eq written '*))) written)))
    (cond ((null bits) (list 'integer (if signed nil 0) nil))
          ((not (and (integerp bits) (> bits 0)))
           (error "~S is not a number of bits" written))
          (signed (list 'integer (- (ash 1 (1- bits))) (1- (ash 1 (1- bits)))))
          (t (list 'integer 0 (1- (ash 1 bits)))))))

;; The types of numbers that a program names most often for the elements
;; of an array, by name, as lisp/boot.lisp knows them (%NUMBER-TYPE-P).
;; An array for one of them holds anything. TYPEP asks ELEMENT-KIND of
;; every type of array that it is given, and SUBTYPEP is slow.
(defun number-type-p (written)
  (if (consp written)
      (and (member (car written) '(unsigned-byte signed-byte))
           (consp (cdr written)) (integerp (cadr written)) (> (cadr written) 1) (null (cddr written)))
      (member written '(fixnum bignum integer ratio float single-float double-float number real rational complex))))

;; The kind of a complex number, as the bit that a type has for it: 1 for
;; rational parts, 2 for single floats and 4 for double ones. The two
;; parts of one are of a kind (kernel/lisp/builtin.c).
(defun complex-kind (number)
  (let ((part (realpart number)))
    (cond ((rationalp part) 1)
          ((eq (kind-of part) 'single-float) 2)
          (t 4))))

;; The kinds of a part type that says them by its name: a name of the
;; language's for real numbers, the integers of so many bits, or a range
;; of floats that has its upper end in it and thus is not empty. NIL for
;; any other type, which
;; COMPLEX-KINDS then asks SUBTYPEP about. It is here for the time:
;; (COMPLEX SINGLE-FLOAT) cost four questions to SUBTYPEP each time that a
;; program named it (issue #668). No DEFTYPE can give one of these names
;; another meaning (DEFINE-TYPE).
(defun plain-kinds (part)
  (cond ((symbolp part)
         (case part
           ((integer fixnum bignum bit unsigned-byte signed-byte rational ratio) 1)
           ((single-float short-float) 2)
           ((double-float long-float) 4)
           (float 6)
           (real 7)))
        ;; the integers of so many bits: at least one bit, so there is one of them
        ((and (consp part) (member (car part) '(unsigned-byte signed-byte))
              (consp (cdr part)) (null (cddr part)))
         (if (and (integerp (cadr part)) (> (cadr part) 0)) 1))
        ((and (consp part) (consp (cdr part)) (consp (cddr part)) (null (cdddr part)))
         (let* ((low (cadr part)) (high (caddr part))
                (kind (case (car part)
                        ((single-float short-float) 'single-float)
                        ((double-float long-float) 'double-float)
                        (float (if (floatp high) (kind-of high))))))
           ;; the upper end is a float of the kind, and the lower end is *, or a float of the kind that is
           ;; not above it, or one in a list that is below it. A range of FLOAT with a single float for
           ;; its upper end has that number as a single float and as a double one.
           (when (and kind (floatp high) (eq (kind-of high) kind)
                      (or (eq low '*)
                          (and (floatp low) (eq (kind-of low) kind) (<= low high))
                          (and (consp low) (null (cdr low)) (floatp (car low)) (eq (kind-of (car low)) kind)
                               (< (car low) high))))
             (case (car part)
               ((single-float short-float) 2)
               ((double-float long-float) 4)
               (t (if (eq kind 'single-float) 6))))))))

;; The kinds of complex numbers that are of the type (COMPLEX part), as
;; those bits together. Common Lisp has a complex number be of it when its
;; parts are of the type that the part's type is upgraded to, and SBCL
;; upgrades to the kinds of real numbers that the type takes anything of:
;; #C(1/2 2) is a (COMPLEX INTEGER). A type that is not known to hold real
;; numbers only is refused, as it is there.
(defun complex-kinds (part)
  (or (plain-kinds part)
      (progn
        (unless (subtypep part 'real)
          (error "~S is not a type of real numbers, which the parts of a complex number are" part))
        (flet ((kind-bit (kind value)
                 (if (subtypep (list 'and part kind) nil) 0 value)))
          (+ (kind-bit 'rational 1) (kind-bit 'single-float 2) (kind-bit 'double-float 4))))))

(defun upgraded-complex-part-type (type &optional environment)
  (declare (ignore environment))
  (case (complex-kinds type)
    (0 nil)
    (1 'rational)
    (2 'single-float)
    (3 '(or single-float rational))
    (4 'double-float)
    (5 '(or double-float rational))
    (6 'float)
    (t 'real)))

;; What is said of the elements of an array, as the kind of array that
;; holds them: CHARACTER for a type of characters, which is a string, BIT
;; for a type of bits, T for any other, and NIL for * or nothing, which
;; is any of them. The element type NIL is a kind of its own, NO-ELEMENT:
;; an array that holds nothing. GIVEN says that the type was written, so
;; a NIL there is the type NIL (issue #613).
(defun element-kind (written &optional given)
  (cond ((eq written '*) nil)
        ((null written) (if given 'no-element nil))
        ((or (eq written t) (number-type-p written)) t)
        ((subtypep written 'bit) 'bit)
        ((subtypep written 'character) 'character)
        (t t)))

;; The shape of an array as it is written: * or nothing for any, a number
;; of dimensions, or a list with a length or * for each. GIVEN says that
;; something was written: an empty list is then the shape of an array
;; with no dimension.
(defun shape (written &optional given)
  (cond ((eq written '*) nil)
        ((null written) (if given (list :many 0)))
        ((integerp written) (if (= written 1) '* (list :many written)))
        ((and (consp written) (null (cdr written))) (size (car written)))
        ((consp written) (list :many written))
        (t (error "~S is not the shape of an array: a number of dimensions is, a list of lengths, and *" written))))

;; The length of a vector as it is written: * or nothing for any.
(defun size (written)
  (cond ((or (null written) (eq written '*)) '*)
        ((and (integerp written) (>= written 0)) written)
        (t (error "~S is not the length of a vector" written))))

(defun canonical (type)
  (cond ((class-p type) (list 'class type))
        ((eq type t) t)
        ((null type) nil)
        ((symbolp type) (canonical-list type nil))
        ((and (consp type) (symbolp (car type))) (canonical-list (car type) (cdr type)))
        (t (error "~S is not a type" type))))

(defun canonical-list (name arguments)
  (case name
    (or (cons 'or (mapcar #'canonical arguments)))
    (and (cons 'and (mapcar #'canonical arguments)))
    (not (list 'not (canonical (car arguments))))
    (member (cons 'member arguments))
    (eql (list 'member (car arguments)))
    (satisfies (list 'satisfies (car arguments)))
    (atom '(not (cons t t)))
    (keyword '(keyword))
    (boolean '(member t nil))
    (bit '(integer 0 1))
    (integer (list 'integer (bound (car arguments) t) (bound (cadr arguments) nil)))
    ((rational real float single-float double-float short-float long-float) (number-type name arguments))
    (complex (let ((kinds (if (or (null arguments) (eq (car arguments) '*)) 7 (complex-kinds (car arguments)))))
               (if (= kinds 7)
                   (list 'class (find-class 'complex))
                   (list 'complex kinds))))
    (mod (if (and (integerp (car arguments)) (> (car arguments) 0))
             (list 'integer 0 (1- (car arguments)))
             (error "~S is not a type: MOD takes an integer above 0" (cons name arguments))))
    (unsigned-byte (byte-range (car arguments) nil))
    (signed-byte (byte-range (car arguments) t))
    (cons (list 'cons
                (if (or (null arguments) (eq (car arguments) '*)) t (canonical (car arguments)))
                (if (or (null (cdr arguments)) (eq (cadr arguments) '*)) t (canonical (cadr arguments)))))
    (vector (list 'array (element-kind (car arguments) (consp arguments)) nil (size (cadr arguments))))
    (simple-vector (list 'array t t (size (car arguments))))
    (array (list 'array (element-kind (car arguments) (consp arguments)) nil
                 (shape (cadr arguments) (consp (cdr arguments)))))
    (simple-array (list 'array (element-kind (car arguments) (consp arguments)) t
                        (shape (cadr arguments) (consp (cdr arguments)))))
    ;; A string is a vector of characters, or a vector of the element type NIL, which holds nothing: NIL is
    ;; a subtype of CHARACTER (issue #613). A base string is a vector of characters and nothing else.
    (string (list 'or (list 'array 'character nil (size (car arguments)))
                  (list 'array 'no-element nil (size (car arguments)))))
    (simple-string (list 'or (list 'array 'character t (size (car arguments)))
                         (list 'array 'no-element t (size (car arguments)))))
    (base-string (list 'array 'character nil (size (car arguments))))
    (simple-base-string (list 'array 'character t (size (car arguments))))
    (bit-vector (list 'array 'bit nil (size (car arguments))))
    (simple-bit-vector (list 'array 'bit t (size (car arguments))))
    ;; There is one kind of character, so every character is a BASE-CHAR and none is an EXTENDED-CHAR.
    (base-char (list 'class (find-class 'character)))
    (standard-char (list 'and (list 'class (find-class 'character)) '(satisfies standard-char-p)))
    (extended-char nil)
    ;; A function that the compiler has been over, or that is written in C.
    (compiled-function (list 'and (list 'class (find-class 'function)) '(satisfies compiled-function-p)))
    ;; (FUNCTION (arguments) values) says more than the class does, and stays as it was written
    (function (if arguments
                  (list 'function-of arguments)
                  (list 'class (find-class 'function))))
    ;; A standalone (VALUES ...) type, apart from the values of a FUNCTION
    ;; type. TYPEP refuses it, and SUBTYPEP compares two of them by their
    ;; values (issue #761). The form keeps the parts that VALUES-TYPES made.
    (values (list 'values (values-types (cons 'values arguments))))
    (t (let ((expander (get name 'deftype)))
         (cond (expander (canonical (apply expander arguments)))
               (arguments (missing name "TYPEP does not know the type ~S yet" (cons name arguments)))
               (t (list 'class (find-class name))))))))

;; Whether an object is of a type in that form.
(defun holds-p (object form)
  (cond ((eq form t) t)
        ((null form) nil)
        (t (case (car form)
             (class (subclass-p (class-of object) (cadr form)))
             (or (if (some (lambda (one) (holds-p object one)) (cdr form)) t nil))
             (and (every (lambda (one) (holds-p object one)) (cdr form)))
             (not (not (holds-p object (cadr form))))
             (member (if (member object (cdr form)) t nil))
             (satisfies (if (funcall (cadr form) object) t nil))
             (integer (and (integerp object)
                           (or (not (integerp (cadr form))) (>= object (cadr form)))
                           (or (not (integerp (caddr form))) (<= object (caddr form)))))
             (keyword (keywordp object))
             (vague (and (realp object) (not (integerp object))
                         (subclass-p (class-of object) (cadr form))
                         (within-p object (caddr form) (cadddr form))))
             (complex (and (complexp object) (/= (logand (cadr form) (complex-kind object)) 0)))
             (function-of
              (error "TYPEP cannot ask an object about ~S: a function does not say which arguments it takes"
                     (cons 'function (cadr form))))
             (values
              (error "TYPEP cannot ask an object about a VALUES type: it says what a form returns, not what an object is"))
             (cons (and (consp object) (holds-p (car object) (cadr form)) (holds-p (cdr object) (caddr form))))
             (array (let ((shape (cadddr form)))
                      (and (arrayp object)
                           (or (null (cadr form)) (eq (cadr form) (or (element-kind-of object) 'no-element)))
                           (or (null (caddr form)) (simple-p object))
                           (cond ((null shape) t)
                                 ((eq shape '*) (vectorp object))
                                 ((integerp shape) (and (vectorp object) (= (array-dimension object 0) shape)))
                                 (t (shaped-p (cadr shape) (array-dimensions object)))))))
             (t nil)))))

;; An array that has no fill pointer, cannot grow and shares no other
;; array's elements.
(defun simple-p (array)
  (not (or (adjustable-array-p array) (array-has-fill-pointer-p array) (array-displacement array))))

;; Whether dimensions are what the shape of a type says, which is written
;; as a number of dimensions or as a list with a length or * for each.
(defun shaped-p (written dimensions)
  (if (integerp written)
      (= written (length dimensions))
      (and (= (length written) (length dimensions))
           (do ((wanted written (cdr wanted)) (sizes dimensions (cdr sizes))) ((null wanted) t)
             (unless (or (eq (car wanted) '*) (eql (car wanted) (car sizes)))
               (return nil))))))

(defun typep (object type &optional environment)
  (declare (ignore environment))
  (cond ((class-p type) (subclass-p (class-of object) type))
        ((and type (symbolp type) (get type '%class)) (subclass-p (class-of object) (get type '%class)))
        (t (holds-p object (canonical type)))))

;; (deftype name (parameter...) form...): the name is a type from then on,
;; the one that the forms give, and with arguments, (name argument...),
;; when it has parameters. The parameters are a macro's: one can be a
;; list, which takes an argument apart (Julio's issue #307). One that can
;; be left out is * when it is, as in the types of the language's own,
;; inside such a list as well.
(defun define-type (name function)
  (no-declaration name 'deftype)
  (cond ((not (and name (symbolp name)))
         (error "~S cannot be the name of a type" name))
        ((system-name-p name)
         (error "~S is a name of the system's, and cannot be defined as a type" name))
        ((find-class name nil)
         (error "~S is a class, and cannot be defined as a type as well" name)))
  (setf (get name 'deftype) function)
  name)

;; The parameters of a DEFTYPE with * written out for each that can be
;; left out and says nothing else: a name after &OPTIONAL or &KEY, or a
;; list of a name alone. A parameter that is a list where a name could
;; stand takes an argument apart, and is gone through the same way.
(defun starred-parameters (lambda-list)
  (let ((parameters nil) (stage 0))
    (do ((rest lambda-list (cdr rest))) ((atom rest) (nconc (nreverse parameters) rest))
      (let ((parameter (car rest)))
        (cond ((member parameter '(&optional &key)) (setq stage 1))
              ((member parameter '(&rest &body &aux &allow-other-keys &whole &environment)) (setq stage 2)))
        (push (cond ((member parameter '(&optional &key &rest &body &aux &allow-other-keys &whole &environment))
                     parameter)
                    ((= stage 0) (if (consp parameter) (starred-parameters parameter) parameter))
                    ((= stage 2) parameter)
                    ((symbolp parameter) (list parameter ''*))
                    ((null (cdr parameter)) (list (starred-name (car parameter)) ''*))
                    (t (cons (starred-name (car parameter)) (cdr parameter))))
              parameters)))))

;; The name of a parameter that can be left out: a name, a list that takes
;; the argument apart, or after &KEY (keyword name), where the name can be
;; such a list.
(defun starred-name (name)
  (cond ((atom name) name)
        ((and (keywordp (car name)) (consp (cdr name)) (null (cddr name)))
         (list (car name) (if (consp (cadr name)) (starred-parameters (cadr name)) (cadr name))))
        (t (starred-parameters name))))

(defmacro deftype (name lambda-list &body body)
  (let ((arguments (gensym)) (outside nil)
        (documentation (if (and (stringp (car body)) (cdr body)) (list (car body)))))
    ;; &WHOLE, at the front, is the type as it was written, the name with its arguments, and
    ;; &ENVIRONMENT is NIL: DESTRUCTURING-BIND has neither of the two that way
    (when (and (consp lambda-list) (eq (car lambda-list) '&whole))
      (push (list (cadr lambda-list) `(cons ',name ,arguments)) outside)
      (setq lambda-list (cddr lambda-list)))
    (do ((rest lambda-list (cdr rest)) (kept nil))
        ((atom rest) (setq lambda-list (nconc (nreverse kept) rest)))
      (cond ((eq (car rest) '&environment)
             (push (list (cadr rest) nil) outside)
             (setq rest (cdr rest)))
            (t (push (car rest) kept))))
    (when documentation
      (setq body (cdr body)))
    ;; the body is in a block that has the name of the type, as the body of DEFUN is (CLHS, DEFTYPE, issue
    ;; #663); the declarations at its head stay outside that block
    (let ((declarations nil))
      (loop
        (cond ((and (consp (car body)) (eq (car (car body)) 'declare))
               (setq declarations (append declarations (list (car body)))
                     body (cdr body)))
              (t (return))))
      `(prog1 (define-type ',name
                (lambda (&rest ,arguments)
                  (let ,outside
                    (destructuring-bind ,(starred-parameters lambda-list) ,arguments
                      ,@declarations
                      (block ,name ,@body)))))
         ,@(if documentation `((keep-text '(type . ,name) ,(car documentation))))))))

;; (check-type place type): nothing when the value of the place is of the
;; type, and an error that says what it is and what it should be when it
;; is not, in the words of the string when there is one, "a digit". The
;; error comes with the restart STORE-VALUE: the value that it is invoked
;; with is stored in the place, and the place is looked at again. Whoever
;; invokes it without one, the debugger, is asked on the terminal for a form
;; whose value it is to be.
(defun wrong-type (value place type string)
  (restart-case
      (error 'simple-type-error :datum value :expected-type type
             :format-control (if string
                                 "the value of ~S is ~S, which is not ~A"
                                 "the value of ~S is ~S, which is not of the type ~S")
             :format-arguments (list place value (or string type)))
    (store-value (new)
      :report (lambda (stream) (format stream "Store another value in ~S." place))
      :interactive (lambda ()
                     (fresh-line *query-io*)
                     (write-string "Type a form to be evaluated: " *query-io*)
                     (list (eval (read-from-string (read-line *query-io*)))))
      new)))

(defmacro check-type (place type &optional string)
  (let ((value (gensym)))
    `(do ((,value ,place ,place))
         ((typep ,value ',type) nil)
       (setf ,place (wrong-type ,value ',place ',type ,string)))))

;;; SUBTYPEP
;;;
;;; SUBTYPEP works with sets. It makes each type into the set of its
;;; objects, and one type is inside another when nothing is in the first
;;; set and outside the second. A set has twelve parts, one for each kind
;;; of object that a type can tell apart one by one or range by range:
;;;
;;;   the integers, as ranges, (low . high) in order and apart: NIL is
;;;     the low end of one that has none, and the high end likewise, so
;;;     ((NIL)) is every integer;
;;;   the characters, the keywords and the other symbols, each as the ones
;;;     that are in it, (NIL . in), or the ones that are not, (T . out);
;;;   the conses, as products: (car . cdr), each a set, or T for all;
;;;   the arrays, eight kinds of them, by what they hold and simple or
;;;     not, each as (lengths . many): the lengths of its vectors, in or
;;;     out as above, and its arrays that are no vectors, as boxes of
;;;     lengths for each number of dimensions (below, "Boxes");
;;;   whatever else there is that is no number, by classes: a list of
;;;     (in . out), each standing for the objects that are of every class
;;;     of IN and of none of OUT;
;;;   the complex numbers, three kinds of them, as a number of three
;;;     bits: 1 for those with rational parts, 2 for single floats and 4
;;;     for double ones;
;;;   the ratios, as spans (below, "Spans");
;;;   the single floats and the double floats, each as (zeros . spans):
;;;     two bits for the two zeros, 1 for 0.0 and 2 for -0.0, and the
;;;     spans of the other floats (issue #304);
;;;   and the named objects, as a list (below).
;;;
;;; The numbers are the real ones and the complex ones and no others, so
;;; NUMBER is REAL and COMPLEX together, and is not inside REAL.
;;;
;;; Some types have no set. Nobody knows what a function of SATISFIES
;;; says, and a FUNCTION type with arguments holds some functions and
;;; not others. Two FUNCTION types alone compare by their arguments and
;;; their values (below, "FUNCTION types"). Among other types SUBTYPEP
;;; gives such a type a set that is too large, or
;;; one that is too small, as the question needs it (OVER). The first
;;; type is inside the second for certain when even the too large first
;;; is inside the too small second. It is outside for certain when
;;; something of the too small first is outside the too large second.
;;; Otherwise SUBTYPEP answers NIL and NIL: it does not know.
;;;
;;; A MEMBER or an EQL can name an object that is no number, character
;;; or symbol: a string, a list. Such an object is one of endlessly many
;;; alike, so no other part can say it. SUBTYPEP collects these objects
;;; from both types first (NAMED-OBJECTS, *NAMED*). The last part of a
;;; set lists the ones that are in it, which TYPEP says for each type.
;;; The other parts then stand for every other object.

(defun fc-not (set)
  (cons (not (car set)) (cdr set)))

(defun fc-or (some others)
  (cond ((and (car some) (car others))
         (cons t (remove-if-not (lambda (one) (member one (cdr others))) (cdr some))))
        ((car some)
         (cons t (remove-if (lambda (one) (member one (cdr others))) (cdr some))))
        ((car others) (fc-or others some))
        (t (cons nil (append (cdr some) (remove-if (lambda (one) (member one (cdr some))) (cdr others)))))))

(defun fc-and (some others)
  (fc-not (fc-or (fc-not some) (fc-not others))))

(defun fc-empty-p (set)
  (and (null (car set)) (null (cdr set))))

;; Ranges of integers, two lists of them as one: in order, and apart. A
;; range that has no low end comes before every other, and one that has
;; no high end takes in all that begin after it does.
(defun merged (some others)
  (let ((result nil))
    (dolist (range (sort (append (copy-list some) (copy-list others))
                         (lambda (one other)
                           (and (car other) (or (null (car one)) (< (car one) (car other)))))))
      (let ((last (car result)))
        (cond ((and last (or (null (cdr last)) (null (car range)) (<= (car range) (1+ (cdr last)))))
               (when (and (cdr last) (or (null (cdr range)) (> (cdr range) (cdr last))))
                 (setq result (cons (cons (car last) (cdr range)) (cdr result)))))
              (t (push range result)))))
    (reverse result)))

;; The integers that are in none of the ranges, which are in order and
;; apart. FROM is the first integer that no range has been seen to hold,
;; and :NONE where there is none: before the first range, and after one
;; that has no high end.
(defun gaps (ranges)
  (let ((result nil) (from nil) (first t))
    (dolist (range ranges)
      (when (car range)
        (push (cons from (1- (car range))) result))
      (setq from (if (cdr range) (1+ (cdr range)) :none)
            first nil))
    (cond (first (list (cons nil nil)))
          ((eq from :none) (reverse result))
          (t (reverse (cons (cons from nil) result))))))

;;; Spans
;;;
;;; The ratios, the single floats and the double floats of a set are
;;; spans of numbers, in order and apart. A span is (low . high). An end
;;; is NIL for none, or (number . side): the number is rational, and the
;;; side says where the end lies. 0 is the number itself, 1 is a low end
;;; right above the number, and -1 is a high end right below it. So two
;;; ends compare as the pairs that they are, and the end right after a
;;; high end is the same number with one more to its side.
;;;
;;; A span holds every number between its ends, as SBCL has it: SUBTYPEP
;;; does not count the floats between two floats. A span of one number
;;; holds that number, when a ratio or a float of that kind is the number
;;; exactly. TIDY takes out the spans that hold nothing, and the zero of
;;; the floats, which a set keeps as two bits.

(defun edge< (one other)
  (or (< (car one) (car other))
      (and (= (car one) (car other)) (< (cdr one) (cdr other)))))

;; Two lists of spans as one: in order, and apart. Two spans are one
;; when the second begins no later than right after the end of the first.
(defun spans-or (some others)
  (let ((result nil))
    (dolist (span (sort (append (copy-list some) (copy-list others))
                        (lambda (one other)
                          (and (car other) (or (null (car one)) (edge< (car one) (car other)))))))
      (let ((last (car result)))
        (cond ((and last (or (null (cdr last)) (null (car span))
                             (not (edge< (cons (cadr last) (1+ (cddr last))) (car span)))))
               (when (and (cdr last) (or (null (cdr span)) (edge< (cdr last) (cdr span))))
                 (setq result (cons (cons (car last) (cdr span)) (cdr result)))))
              (t (push span result)))))
    (reverse result)))

;; The numbers that are in none of the spans, which are in order and
;; apart. FROM is the end where the next gap begins, and :NONE after a
;; span that has no high end.
(defun spans-not (spans)
  (let ((result nil) (from nil) (first t))
    (dolist (span spans)
      (when (car span)
        (push (cons from (cons (caar span) (1- (cdar span)))) result))
      (setq from (if (cdr span) (cons (cadr span) (1+ (cddr span))) :none)
            first nil))
    (cond (first (list (cons nil nil)))
          ((eq from :none) (reverse result))
          (t (reverse (cons (cons from nil) result))))))

;; Whether a float of that kind is the rational number exactly. A number
;; past the largest float of the kind is no float.
(defun float-at-p (number kind)
  (let ((most (if (eq kind 'single-float) most-positive-single-float most-positive-double-float)))
    (and (<= (- (rational most)) number (rational most))
         (= (rational (float number most)) number))))

;; The spans of one kind of number, RATIO, SINGLE-FLOAT or DOUBLE-FLOAT,
;; without what holds nothing of that kind. No ratio is an integer, and
;; no float is a number that the kind cannot say. The zero of the floats
;; leaves the spans: a span that holds it becomes the two on either side.
(defun tidy (spans kind)
  (let ((result nil))
    (dolist (span spans (reverse result))
      (let* ((low (car span)) (high (cdr span))
             (below (or (null low) (< (car low) 0)))
             (above (or (null high) (> (car high) 0))))
        (cond ((and low high (= (car low) (car high)))
               (when (if (eq kind 'ratio)
                         (not (integerp (car low)))
                         (and (/= (car low) 0) (float-at-p (car low) kind)))
                 (push span result)))
              ((eq kind 'ratio) (push span result))
              ((and below above)
               (push (cons low (cons 0 -1)) result)
               (push (cons (cons 0 1) high) result))
              (below (push (cons low (if (= (car high) 0) (cons 0 -1) high)) result))
              (t (push (cons (if (= (car low) 0) (cons 0 1) low) high) result)))))))

(defun spans-and (some others kind)
  (tidy (spans-not (spans-or (spans-not some) (spans-not others))) kind))

;; The floats of one kind: (zeros . spans).
(defun floats-not (floats kind)
  (cons (- 3 (car floats)) (tidy (spans-not (cdr floats)) kind)))

(defun floats-or (some others)
  (cons (logior (car some) (car others)) (spans-or (cdr some) (cdr others))))

(defun floats-and (some others kind)
  (cons (logand (car some) (car others)) (spans-and (cdr some) (cdr others) kind)))

;; The span of a range as it is written, in a list, and no span when
;; nothing lies between its ends. An end is * or nothing for none, a
;; number, or (number) for an end that is itself outside.
(defun written-span (low high)
  (flet ((edge (written side)
           (cond ((or (null written) (eq written '*)) nil)
                 ((consp written) (cons (rational (car written)) side))
                 (t (cons (rational written) 0)))))
    (let ((from (edge low 1)) (to (edge high -1)))
      (if (and from to (edge< to from))
          nil
          (list (cons from to))))))

;; Whether zero is in a span.
(defun zero-in-p (span)
  (let ((low (car span)) (high (cdr span)))
    (and (or (null low) (< (car low) 0) (and (= (car low) 0) (= (cdr low) 0)))
         (or (null high) (> (car high) 0) (and (= (car high) 0) (= (cdr high) 0))))))

;; The floats of one kind in the spans of a written range.
(defun floats-in (spans kind)
  (cons (if (and spans (zero-in-p (car spans))) 3 0) (tidy spans kind)))

;; A part of a set is given another value.
(defun put (set place value)
  (rplaca (nthcdr place set) value))

(defun nothing ()
  (list nil (cons nil nil) (cons nil nil) (cons nil nil) nil
        (list (cons (cons nil nil) (cons nil nil)) (cons (cons nil nil) (cons nil nil))
              (cons (cons nil nil) (cons nil nil)) (cons (cons nil nil) (cons nil nil))
              (cons (cons nil nil) (cons nil nil)) (cons (cons nil nil) (cons nil nil))
              (cons (cons nil nil) (cons nil nil)) (cons (cons nil nil) (cons nil nil)))
        nil 0 nil (cons 0 nil) (cons 0 nil) nil))

;; A part of a product: a set, or T for everything.
(defun part-not (part)
  (if (eq part t) (nothing) (set-not part)))

(defun part-and (part other)
  (cond ((eq part t) other)
        ((eq other t) part)
        (t (set-and part other))))

(defun part-empty (part)
  (if (eq part t) :not-empty (set-empty part)))

(defun products-and (some others)
  (let ((result nil))
    (dolist (one some)
      (dolist (other others)
        (let ((car (part-and (car one) (car other))) (cdr (part-and (cdr one) (cdr other))))
          (unless (or (eq (part-empty car) :empty) (eq (part-empty cdr) :empty))
            (push (cons car cdr) result)))))
    (reverse result)))

;; The conses that are in none of the products: a cons is outside (A . B)
;; when its CAR is outside A, or its CAR is in A and its CDR outside B.
(defun products-not (products)
  (let ((result (list (cons t t))))
    (dolist (product products)
      (setq result (products-and result (list (cons (part-not (car product)) t)
                                              (cons (car product) (part-not (cdr product)))))))
    result))

;; The objects that are of every class of IN and of none of OUT, lists of
;; the same, put together. AND makes a list for every pair of lists, and
;; NOT one for every way to pick a class from each list. CLASSES-TIDY
;; keeps the result short each time, or a NOT of an AND of types that
;; are several classes fills the heap (issue #490).
(defun classes-and (some others)
  (let ((result nil))
    (dolist (one some)
      (dolist (other others)
        (push (cons (append (car one) (car other)) (append (cdr one) (cdr other))) result)))
    (classes-tidy (reverse result))))

(defun classes-not (lists)
  (let ((result (list (cons nil nil))))
    (dolist (one lists)
      (setq result (classes-tidy
                    (append (mapcan (lambda (class)
                                      (mapcar (lambda (kept) (cons (car kept) (cons class (cdr kept)))) result))
                                    (car one))
                            (mapcan (lambda (class)
                                      (mapcar (lambda (kept) (cons (cons class (car kept)) (cdr kept))) result))
                                    (cdr one))))))
    result))

(defun classes-or (some others)
  (classes-tidy (append some others)))

;; Whether a class is another, or below it.
(defun below-p (class other)
  (if (member other (class-precedence-list (fresh class))) t nil))

;; Whether two classes can have no object in common: neither is below
;; the other, and no class of a program can be below both.
(defun apart-p (class other)
  (not (or (below-p class other) (below-p other class)
           (and (open-kind class) (eq (open-kind class) (open-kind other))))))

;; One list of classes, said as shortly as it can be: no class twice,
;; among IN no class that another of IN is below, and among OUT no class
;; that is below another of OUT and none that no object of IN is of.
(defun term-tidy (term)
  (let ((in nil) (out nil))
    (dolist (class (car term))
      (unless (member class in)
        (push class in)))
    (dolist (class (cdr term))
      (unless (member class out)
        (push class out)))
    (cons (remove-if (lambda (class)
                       (some (lambda (other) (and (not (eq other class)) (below-p other class))) in))
                     in)
          (remove-if (lambda (class)
                       (or (some (lambda (other) (and (not (eq other class)) (below-p class other))) out)
                           (some (lambda (other) (apart-p class other)) in)))
                     out))))

;; Whether every object of one list of classes is of another: each class
;; that the other asks for, the one has or has a class below it, and each
;; class that the other rules out, the one rules out too.
(defun term-inside-p (term other)
  (and (every (lambda (class)
                (some (lambda (own) (below-p own class)) (car term)))
              (car other))
       (every (lambda (class)
                (or (some (lambda (own) (below-p class own)) (cdr term))
                    (some (lambda (own) (apart-p own class)) (car term))))
              (cdr other))))

;; Lists of classes without the ones that hold nothing, and without the
;; ones that hold no more than another list does.
(defun classes-tidy (lists)
  (let ((kept nil))
    (dolist (one lists)
      (unless (eq (classes-empty (car one) (cdr one)) :empty)
        (let ((term (term-tidy one)))
          (unless (some (lambda (other) (term-inside-p term other)) kept)
            (setq kept (cons term (remove-if (lambda (other) (term-inside-p other term)) kept)))))))
    (reverse kept)))

(defun integers-not (integers)
  (gaps integers))

(defun integers-or (some others)
  (merged some others))

;;; Boxes
;;;
;;; The arrays of a kind that are no vectors are (rest . shapes). SHAPES
;;; lists (number . boxes) for some numbers of dimensions, and REST says
;;; whether the arrays of every other number are in the set. A box is a
;;; list with a set of lengths for each dimension, in or out as above. It
;;; stands for the arrays whose every length is in the set of its
;;; dimension, and the boxes of a number are together the arrays of that
;;; number. So the shape (2 *) is one box, ((NIL 2) (T)), and an array
;;; with no dimension is the one box that has no set, NIL (issue #636).

(defun box-all (dimensions)
  (let ((box nil))
    (dotimes (i dimensions box)
      (push (cons t nil) box))))

;; The arrays that are in a box of each list. A box with a set that holds
;; no length holds no array, and is left out.
(defun boxes-and (some others)
  (let ((result nil))
    (dolist (one some)
      (dolist (other others)
        (let ((box (mapcar #'fc-and one other)))
          (unless (or (some #'fc-empty-p box) (member box result :test #'equal))
            (push box result)))))
    (reverse result)))

;; The arrays of so many dimensions that are in none of the boxes. An
;; array is outside a box when one of its lengths is outside the set of
;; its dimension and the lengths before it are inside theirs.
(defun boxes-not (boxes dimensions)
  (let ((result (list (box-all dimensions))))
    (dolist (box boxes result)
      (let ((outside nil) (before nil))
        (do ((sets box (cdr sets)) (after (1- dimensions) (1- after)))
            ((null sets))
          (push (append (reverse before) (list (fc-not (car sets))) (box-all after)) outside)
          (push (car sets) before))
        (setq result (boxes-and result (reverse outside)))))))

;; The boxes of a number of dimensions: the ones that are listed for it,
;; or what REST says of every number that is not listed.
(defun many-boxes (many dimensions)
  (let ((entry (assoc dimensions (cdr many))))
    (cond (entry (cdr entry))
          ((car many) (list (box-all dimensions))))))

;; The numbers of dimensions that either of two lists them.
(defun many-numbers (many other)
  (let ((numbers (mapcar #'car (cdr many))))
    (dolist (entry (cdr other) numbers)
      (unless (member (car entry) numbers)
        (push (car entry) numbers)))))

(defun many-not (many)
  (cons (not (car many))
        (mapcar (lambda (entry) (cons (car entry) (boxes-not (cdr entry) (car entry)))) (cdr many))))

(defun many-or (many other)
  (cons (if (or (car many) (car other)) t nil)
        (mapcar (lambda (number)
                  (let ((boxes (many-boxes many number)))
                    (cons number
                          (append boxes (remove-if (lambda (box) (member box boxes :test #'equal))
                                                   (many-boxes other number))))))
                (many-numbers many other))))

(defun many-and (many other)
  (cons (if (and (car many) (car other)) t nil)
        (mapcar (lambda (number) (cons number (boxes-and (many-boxes many number) (many-boxes other number))))
                (many-numbers many other))))

(defun many-empty-p (many)
  (and (null (car many)) (every (lambda (entry) (null (cdr entry))) (cdr many))))

;; The arrays that are no vectors, of a shape as it is written: a number
;; of dimensions, or a list with a length or * for each.
(defun shapes (written)
  (cons nil
        (list (if (integerp written)
                  (cons written (list (box-all written)))
                  (cons (length written)
                        (list (mapcar (lambda (size) (if (eq size '*) (cons t nil) (cons nil (list size))))
                                      written)))))))

;; The arrays of a set are eight kinds: strings, vectors of anything,
;; vectors of bits and vectors of nothing, each simple or not. A kind is
;; the lengths of its vectors, and its arrays that are no vectors.
(defun arrays-not (arrays)
  (mapcar (lambda (kind) (cons (fc-not (car kind)) (many-not (cdr kind)))) arrays))

(defun arrays-or (some others)
  (mapcar (lambda (kind other) (cons (fc-or (car kind) (car other)) (many-or (cdr kind) (cdr other)))) some others))

(defun arrays-and (some others)
  (mapcar (lambda (kind other) (cons (fc-and (car kind) (car other)) (many-and (cdr kind) (cdr other)))) some others))

;; The objects that the two types of a SUBTYPEP name one by one and that
;; no other part of a set can say (NAMED-OBJECTS). NIL when there are
;; none, and when TYPEP cannot ask about one of the types.
(defvar *named* nil)

(defun set-not (set)
  (list (integers-not (car set)) (fc-not (cadr set)) (fc-not (caddr set)) (fc-not (cadddr set))
        (products-not (nth 4 set)) (arrays-not (nth 5 set)) (classes-not (nth 6 set)) (- 7 (nth 7 set))
        (tidy (spans-not (nth 8 set)) 'ratio)
        (floats-not (nth 9 set) 'single-float) (floats-not (nth 10 set) 'double-float)
        (remove-if (lambda (object) (member object (nth 11 set))) *named*)))

(defun set-or (set other)
  (list (integers-or (car set) (car other))
        (fc-or (cadr set) (cadr other)) (fc-or (caddr set) (caddr other)) (fc-or (cadddr set) (cadddr other))
        (append (nth 4 set) (nth 4 other))
        (arrays-or (nth 5 set) (nth 5 other))
        (classes-or (nth 6 set) (nth 6 other))
        (logior (nth 7 set) (nth 7 other))
        (spans-or (nth 8 set) (nth 8 other))
        (floats-or (nth 9 set) (nth 9 other)) (floats-or (nth 10 set) (nth 10 other))
        (append (nth 11 set) (remove-if (lambda (object) (member object (nth 11 set))) (nth 11 other)))))

;; What is in both: the conses and the classes directly, and the other
;; parts as what is not outside either.
(defun set-and (set other)
  (list (integers-not (integers-or (integers-not (car set)) (integers-not (car other))))
        (fc-and (cadr set) (cadr other)) (fc-and (caddr set) (caddr other)) (fc-and (cadddr set) (cadddr other))
        (products-and (nth 4 set) (nth 4 other))
        (arrays-and (nth 5 set) (nth 5 other))
        (classes-and (nth 6 set) (nth 6 other))
        (logand (nth 7 set) (nth 7 other))
        (spans-and (nth 8 set) (nth 8 other) 'ratio)
        (floats-and (nth 9 set) (nth 9 other) 'single-float)
        (floats-and (nth 10 set) (nth 10 other) 'double-float)
        (remove-if-not (lambda (object) (member object (nth 11 other))) (nth 11 set))))

;; Whether a class can have a class of a program's below it beside
;; another: a class that DEFCLASS made can, and a type of condition.
(defun open-kind (class)
  (cond ((eq (class-kind class) 'standard-class) 'standard-class)
        ((listp (condition-parents (class-proper-name class))) 'condition)))

;; Whether there can be an object of every class of IN and of none of
;; OUT: :EMPTY, :NOT-EMPTY, or :UNKNOWN for two classes that only a class
;; below both of them would join, which may be defined one day.
(defun classes-empty (in out)
  (let ((unknown nil))
    (dolist (class in)
      (let ((above (class-precedence-list (fresh class))))
        (when (some (lambda (other) (member other above)) out)
          (return-from classes-empty :empty))
        (dolist (other in)
          (unless (or (member other above) (member class (class-precedence-list (fresh other))))
            (if (and (open-kind class) (eq (open-kind class) (open-kind other)))
                (setq unknown t)
                (return-from classes-empty :empty))))))
    (if unknown :unknown :not-empty)))

(defun set-empty (set)
  (let ((unknown nil))
    (when (or (car set) (/= (nth 7 set) 0) (nth 8 set) (nth 11 set)
              (/= (car (nth 9 set)) 0) (cdr (nth 9 set)) (/= (car (nth 10 set)) 0) (cdr (nth 10 set))
              (not (fc-empty-p (cadr set))) (not (fc-empty-p (caddr set))) (not (fc-empty-p (cadddr set)))
              (some (lambda (kind) (not (and (fc-empty-p (car kind)) (many-empty-p (cdr kind))))) (nth 5 set)))
      (return-from set-empty :not-empty))
    (dolist (product (nth 4 set))
      (let ((car (part-empty (car product))) (cdr (part-empty (cdr product))))
        (cond ((or (eq car :empty) (eq cdr :empty)))
              ((and (eq car :not-empty) (eq cdr :not-empty)) (return-from set-empty :not-empty))
              (t (setq unknown t)))))
    (dolist (classes (nth 6 set))
      (let ((empty (classes-empty (car classes) (cdr classes))))
        (cond ((eq empty :not-empty) (return-from set-empty :not-empty))
              ((eq empty :unknown) (setq unknown t)))))
    (if unknown :unknown :empty)))

;; The set of a class. The classes that the language begins with are
;; spread over the parts; any other is a class among the rest.
(defun class-set (class)
  (let ((set (nothing)) (name (class-proper-name class)) (all (cons t nil)))
    (flet ((integers () (put set 0 (list (cons nil nil))))
           (symbols (keys rest) (put set 2 keys) (put set 3 rest))
           (conses () (put set 4 (list (cons t t))))
           (arrays (elements many)
             (put set 5 (mapcar (lambda (kind)
                                  (if (member kind elements)
                                      (cons (cons t nil) (cons many nil))
                                      (cons (cons nil nil) (cons nil nil))))
                                '(character character t t bit bit no-element no-element))))
           (others () (put set 6 (list (cons (list class) nil))))
           ;; The floats are the single ones and the double ones and no others, the rational numbers are
           ;; the integers and the ratios, the numbers that are REAL are those and the floats, and the
           ;; numbers are those and the complex ones. Every ratio is one span with no ends, and the
           ;; floats of a kind are the two zeros and the spans on either side of them.
           (ratios () (put set 8 (list (cons nil nil))))
           (floats (place) (put set place (cons 3 (list (cons nil (cons 0 -1)) (cons (cons 0 1) nil))))))
      (if (eq (get name '%class) class)
          (case name
            ((t) (setq set (set-not set)))
            (number (integers) (ratios) (floats 9) (floats 10) (put set 7 7))
            (complex (put set 7 7))
            (rational (integers) (ratios))
            (real (integers) (ratios) (floats 9) (floats 10))
            (float (floats 9) (floats 10))
            (ratio (ratios))
            (single-float (floats 9))
            (double-float (floats 10))
            (integer (integers))
            (fixnum (put set 0 (list (cons *least* *most*))))
            (bignum (put set 0 (list (cons nil (1- *least*)) (cons (1+ *most*) nil))))
            (character (put set 1 all))
            (symbol (symbols all all))
            (null (symbols (cons nil nil) (cons nil (list nil))))
            (cons (conses))
            (list (symbols (cons nil nil) (cons nil (list nil))) (conses))
            (sequence (symbols (cons nil nil) (cons nil (list nil))) (conses)
                      (arrays '(character t bit no-element) nil) (others))
            (array (arrays '(character t bit no-element) t))
            (vector (arrays '(character t bit no-element) nil))
            (string (arrays '(character no-element) nil))
            (bit-vector (arrays '(bit) nil))
            (t (others)))
          (others)))
    set))

;; The set of a type in its form: too large rather than too small when
;; OVER is true, where it cannot be exact, and the other way otherwise.
(defun form-set (form over)
  (cond ((eq form t) (set-not (nothing)))
        ((null form) (nothing))
        ((eq (car form) 'or)
         (let ((set (nothing)))
           (dolist (one (cdr form) set)
             (setq set (set-or set (form-set one over))))))
        ((eq (car form) 'and)
         (let ((set (set-not (nothing))))
           (dolist (one (cdr form) set)
             (setq set (set-and set (form-set one over))))))
        ((eq (car form) 'not) (set-not (form-set (cadr form) (not over))))
        (t (let ((set (plain-set form over)))
             (when *named*
               (put set 11 (remove-if-not (lambda (object) (holds-p object form)) *named*)))
             set))))

;; The set of a type that is not put together with OR, AND or NOT.
(defun plain-set (form over)
  (case (car form)
    (class (class-set (cadr form)))
    (member (let ((set (nothing)))
              (dolist (object (cdr form) set)
                (cond ((integerp object)
                       (put set 0 (merged (car set) (list (cons object object)))))
                      ((rationalp object)
                       (put set 8 (spans-or (nth 8 set) (list (cons (cons object 0) (cons object 0))))))
                      ;; a float is a span of one number, and a zero is one of the two bits
                      ((floatp object)
                       (let* ((place (if (eq (kind-of object) 'single-float) 9 10))
                              (floats (nth place set)) (number (rational object)))
                         (put set place
                              (if (= number 0)
                                  (cons (logior (car floats) (if (minusp (float-sign object)) 2 1))
                                        (cdr floats))
                                  (cons (car floats)
                                        (spans-or (cdr floats)
                                                  (list (cons (cons number 0) (cons number 0)))))))))
                      ((characterp object) (put set 1 (fc-or (cadr set) (cons nil (list object)))))
                      ((keywordp object) (put set 2 (fc-or (caddr set) (cons nil (list object)))))
                      ((symbolp object) (put set 3 (fc-or (cadddr set) (cons nil (list object)))))
                      ;; a named object is in the last part, which FORM-SET fills
                      (*named*)
                      (over (setq set (set-or set (class-set (class-of object)))))))))
    (integer (let ((set (nothing)) (low (cadr form)) (high (caddr form)))
               (unless (and low high (> low high))
                 (put set 0 (list (cons low high))))
               set))
    (keyword (let ((set (nothing)))
               (put set 2 (cons t nil))
               set))
    (cons (let ((set (nothing)))
            (put set 4 (list (cons (if (eq (cadr form) t) t (form-set (cadr form) over))
                                   (if (eq (caddr form) t) t (form-set (caddr form) over)))))
            set))
    (array (let ((set (nothing)) (shape (cadddr form)) (place -1))
             (put set 5 (mapcar (lambda (kind)
                                  (setq place (1+ place))
                                  (if (and (or (null (cadr form)) (eq (cadr form) kind))
                                           (or (not (caddr form)) (evenp place)))
                                      (cond ((integerp shape) (cons (cons nil (list shape)) (cons nil nil)))
                                            ((eq shape '*) (cons (cons t nil) (cons nil nil)))
                                            ((consp shape) (cons (cons nil nil) (shapes (cadr shape))))
                                            (t (cons (cons t nil) (cons t nil))))
                                      (cons (cons nil nil) (cons nil nil))))
                                '(character character t t bit bit no-element no-element)))
             set))
    (complex (let ((set (nothing)))
               (put set 7 (cadr form))
               set))
    ;; the ratios and the floats of a range, each kind that the class has
    (vague (let ((set (nothing)) (name (class-proper-name (cadr form)))
                 (spans (written-span (caddr form) (cadddr form))))
             (when (member name '(rational real))
               (put set 8 (tidy spans 'ratio)))
             (when (member name '(real float single-float))
               (put set 9 (floats-in spans 'single-float)))
             (when (member name '(real float double-float))
               (put set 10 (floats-in spans 'double-float)))
             set))
    (function-of (if over (class-set (find-class 'function)) (nothing)))
    (t (if over (set-not (nothing)) (nothing)))))

;; The objects that a type names one by one, with MEMBER or EQL, and that
;; are no real numbers, characters or symbols.
(defun named-objects (form found)
  (cond ((atom form) found)
        ((member (car form) '(or and not cons))
         (dolist (one (cdr form) found)
           (setq found (named-objects one found))))
        ((eq (car form) 'member)
         (dolist (object (cdr form) found)
           (unless (or (realp object) (characterp object) (symbolp object) (member object found))
             (push object found))))
        (t found)))

;; Whether TYPEP can ask any object about a type. A function of
;; SATISFIES may refuse the object, and TYPEP refuses a FUNCTION type
;; with arguments.
(defun askable-p (form)
  (cond ((atom form) t)
        ((member (car form) '(satisfies function-of)) nil)
        ((member (car form) '(or and not)) (every #'askable-p (cdr form)))
        ((eq (car form) 'cons) (and (askable-p (cadr form)) (askable-p (caddr form))))
        (t t)))

;;; FUNCTION types
;;;
;;; Two FUNCTION types compare by what is written in them, as SBCL
;;; compares them (issue #636). The first is inside the second when its
;;; values are inside the values of the second, and each of its arguments
;;; is inside the argument of the second at the same place. FUNCTION
;;; alone, and a type that takes any arguments, has every other inside
;;; it, and is inside no type that names an argument. SUBTYPEP does not
;;; know the answer for two types that name arguments when one of them
;;; has &REST or &KEY.

;; The types of a list of arguments or of values, as it is written: the
;; ones that must be there, the ones after &OPTIONAL, the one after
;; &REST, or :NONE, and whether &KEY is there.
(defun argument-types (written)
  (let ((required nil) (optional nil) (rest :none) (keys nil) (state :required))
    (dolist (one written)
      (cond ((eq one '&optional) (setq state :optional))
            ((eq one '&rest) (setq state :rest))
            ((eq one '&key) (setq state :key keys t))
            ((eq one '&allow-other-keys))
            ((eq state :required) (push one required))
            ((eq state :optional) (push one optional))
            ((eq state :rest) (setq rest one))))
    (list (reverse required) (reverse optional) rest keys)))

;; The values of a FUNCTION type: :WILD for * and for T, which say
;; nothing, :EMPTY for NIL, and otherwise the types that must be there,
;; the ones after &OPTIONAL, and the type of every value after those. A
;; VALUES form with &OPTIONAL or &REST in it says its values exactly, so
;; the last type is NIL where no &REST is. Any other form says its first
;; values: any value can come after them, and a value that can be NIL
;; after the last one that cannot need not be there.
(defun values-types (written)
  (cond ((or (eq written '*) (eq written t)) :wild)
        ((null written) :empty)
        ((not (and (consp written) (eq (car written) 'values))) (list (list written) nil t))
        ((or (member '&optional (cdr written)) (member '&rest (cdr written)))
         (let ((types (argument-types (cdr written))))
           (if (and (null (car types)) (every (lambda (type) (eq type t)) (cadr types)) (eq (caddr types) t))
               :wild
               (list (car types) (cadr types) (if (eq (caddr types) :none) nil (caddr types))))))
        (t (let ((needed (position-if-not (lambda (type) (typep nil type)) (cdr written) :from-end t)))
             (cond (needed (list (subseq (cdr written) 0 (1+ needed)) (subseq (cdr written) (1+ needed)) t))
                   ((every (lambda (type) (eq type t)) (cdr written)) :wild)
                   (t (list nil (cdr written) t)))))))

;; A FUNCTION type in parts: whether it takes any arguments, the types
;; of its arguments as above, and its values.
(defun function-parts (form)
  (let* ((written (if (eq (car form) 'function-of) (cadr form) '(* *)))
         (arguments (car written))
         (results (values-types (if (consp (cdr written)) (cadr written) '*))))
    (if (eq arguments '*)
        (list t nil nil :none nil results)
        (let ((types (argument-types arguments)))
          (if (and (null (car types)) (every (lambda (type) (eq type t)) (cadr types)) (eq (caddr types) t)
                   (not (cadddr types)))
              (list t nil nil :none nil results)
              (cons nil (append types (list results))))))))

(defun function-form-p (form)
  (and (consp form)
       (or (eq (car form) 'function-of)
           (and (eq (car form) 'class) (eq (cadr form) (find-class 'function))))))

;; Whether each type of a list is inside the type of another list at the
;; same place, as far as the shorter list goes.
(defun each-inside (some others)
  (do ((some some (cdr some)) (others others (cdr others)))
      ((or (null some) (null others)) (values t t))
    (multiple-value-bind (inside sure) (subtypep (car some) (car others))
      (unless inside
        (return (values nil sure))))))

;; Whether the values of one type are inside the values of another: as
;; many must be there, each is inside the value at the same place, and
;; where one list ends its last type stands for the values after it.
(defun values-inside (one two)
  (cond ((or (eq two :wild) (eq one :empty)) (values t t))
        ((or (eq one :wild) (eq two :empty)) (values nil t))
        ((< (length (car one)) (length (car two))) (values nil t))
        (t (do ((some (append (car one) (cadr one)) (cdr some))
                (others (append (car two) (cadr two)) (cdr others)))
               ((and (null some) (null others)) (subtypep (caddr one) (caddr two)))
             (multiple-value-bind (inside sure)
                 (subtypep (if some (car some) (caddr one)) (if others (car others) (caddr two)))
               (unless sure
                 (return (values nil nil)))
               (unless inside
                 (return (values nil t))))))))

(defun arguments-inside (one two)
  (let ((required (cadr one)) (optional (caddr one)) (others (cadr two)) (more (caddr two)))
    (cond ((car two) (values t t))
          ;; any arguments, against a type that names some: outside it, but SBCL does not know that
          ;; of a type with values against a type with &KEY, and neither does this
          ((car one) (values nil (or (eq (nth 5 one) :wild) (not (nth 4 two)))))
          ((or (nth 4 one) (nth 4 two) (not (eq (cadddr one) :none)) (not (eq (cadddr two) :none)))
           (values nil nil))
          ((or (> (+ (length required) (length optional)) (+ (length others) (length more)))
               (< (length required) (length others)))
           (values nil t))
          ((and (= (length required) (length others)) (= (length optional) (length more)))
           (multiple-value-bind (inside sure) (each-inside required others)
             (if (and (not inside) sure)
                 (values nil t)
                 (multiple-value-bind (also also-sure) (each-inside optional more)
                   (if (and inside also)
                       (values t t)
                       (values nil (and also-sure (not also))))))))
          (t (each-inside (append required optional) (append others more))))))

(defun functions-inside (one two)
  (multiple-value-bind (inside sure) (values-inside (nth 5 one) (nth 5 two))
    (if (and (not inside) sure)
        (values nil t)
        (multiple-value-bind (also also-sure) (arguments-inside one two)
          (if (and inside also)
              (values t t)
              (values nil (and also-sure (not also))))))))

;; Whether two forms are one type. They are when they are EQUAL, but a
;; MEMBER names objects: two strings with the same letters are two.
(defun same-form-p (one other)
  (cond ((or (atom one) (atom other)) (eql one other))
        ((not (eq (car one) (car other))) nil)
        ((member (car one) '(member or and not cons))
         (do ((some (cdr one) (cdr some)) (others (cdr other) (cdr others)))
             ((or (null some) (null others)) (and (null some) (null others)))
           (unless (if (eq (car one) 'member)
                       (eql (car some) (car others))
                       (same-form-p (car some) (car others)))
             (return nil))))
        (t (equal one other))))

;; A type with a name of DEFTYPE at its head, as the type that the name
;; stands for.
(defun expanded (type)
  (loop
    (let* ((name (if (consp type) (car type) type))
           (expander (and name (symbolp name) (not (eq name t)) (get name 'deftype))))
      (if expander
          (setq type (apply expander (if (consp type) (cdr type))))
          (return type)))))

;; The part type of a type that is written (COMPLEX part), in a list, and
;; NIL for any other type.
(defun complex-part (type)
  (if (and (consp type) (eq (car type) 'complex) (consp (cdr type)) (null (cddr type))
           (not (eq (cadr type) '*)))
      (cdr type)))

;; SUBTYPEP for (COMPLEX part) and (COMPLEX other), by the rule that the
;; language has for the two (CLHS, SUBTYPEP, issue #668): true when the
;; first part type is a subtype of the second one, or when the two are
;; upgraded to the same kinds of numbers, and false for any other pair.
;; It is not the answer for the sets of objects: each (COMPLEX
;; SHORT-FLOAT) is a (COMPLEX (FLOAT 0.0 1.0)), which is each complex
;; number with float parts, and the rule says false for that pair. SBCL
;; answers true there.
;;
;; A first part type that has a kind of number by its name (PLAIN-KINDS),
;; where the second one has none of that kind, is no subtype of it, and
;; SUBTYPEP is not asked: of the 13,924 pairs of SUBTYPEP-COMPLEX.8 that
;; leaves 1,141 for it, and the test ran out of its twenty seconds on the
;; runner of CI before.
(defun complex-inside (part other)
  (let ((kinds (complex-kinds part)) (others (complex-kinds other)))
    (cond ((= kinds others) (values t t))
          ((and (plain-kinds part) (/= 0 (logandc2 kinds others))) (values nil t))
          (t (multiple-value-bind (inside sure) (subtypep part other)
               (values inside (or inside sure)))))))

;; SUBTYPEP keeps its answers for a pair of closed types (issue #679,
;; since 0.0.335). A closed type has only numbers and the names of
;; *CLOSED-NAMES* in it. No definition changes the answer for such a
;; pair: a class, a structure, a DEFTYPE name, MEMBER, EQL and SATISFIES
;; are not closed. The sets of two types cost about 50 microseconds, and
;; a kept answer costs about 2. The suite's random tests of REMOVE and
;; DELETE ask about 150,000 such pairs each.
;;
;; The key of a new answer is a copy of the two types: a program can
;; change the list that it gave. When the table has 2,000 answers,
;; SUBTYPEP empties it.
(defvar *closed-names*
  '(t nil * number real rational integer fixnum bignum ratio float single-float double-float short-float
    long-float complex bit unsigned-byte signed-byte mod character base-char extended-char symbol keyword
    null list cons atom sequence array simple-array vector simple-vector string simple-string base-string
    simple-base-string bit-vector simple-bit-vector boolean or and not))

(defvar *answers* (make-hash-table :test 'equal))

(defun closed-type-p (type)
  (cond ((consp type)
         (do ((rest type (cdr rest)))
             ((atom rest) (null rest))
           (unless (closed-type-p (car rest))
             (return nil))))
        ((symbolp type) (if (member type *closed-names* :test #'eq) t))
        (t (realp type))))

(defun sets-inside (one two)
  (let ((*named* (if (and (askable-p one) (askable-p two))
                     (named-objects one (named-objects two nil)))))
    (cond ((eq (set-empty (set-and (form-set one t) (set-not (form-set two nil)))) :empty)
           (values t t))
          ((eq (set-empty (set-and (form-set one nil) (set-not (form-set two t)))) :not-empty)
           (values nil t))
          (t (values nil nil)))))

;; The class that TYPE names if that class waits -- it is a stand-in, or a
;; stand-in is among the classes above it -- or NIL. A class that waits is
;; not worked out, so SUBTYPEP cannot finalize it (issue #621). A class
;; that is worked out (its precedence list is there) does not wait.
(defun waiting-class (type)
  (let ((class (cond ((class-p type) type)
                     ((and type (symbolp type)) (find-class type nil)))))
    (when (class-p class)
      (cond ((stand-in-p class) class)
            ((class-precedence-list class) nil)
            ((missing-above class (class-direct-superclasses class)) class)))))

;; The class that a type names, a class itself or by its name, or NIL.
(defun named-class (type)
  (cond ((class-p type) type)
        ((and type (symbolp type)) (find-class type nil))))

;; The classes that a class that waits is known to be a kind of: itself,
;; each class it is defined as a kind of (a stand-in among them is a leaf,
;; for what is above a stand-in is not known), and the same of each of
;; those that is defined.
(defun known-above (class)
  (let ((seen nil))
    (labels ((walk (one)
               (unless (member one seen)
                 (setq seen (cons one seen))
                 (unless (stand-in-p one)
                   (dolist (super (class-direct-superclasses one))
                     (walk super))))))
      (walk class))
    seen))

;; SUBTYPEP where a class on one side or the other waits. It is T T when
;; the known classes above the waiting one show the other side, and NIL NIL
;; when only a class that is not defined could show it (issue #621).
(defun subtypep-waiting (type other type-waits other-waits)
  (let ((inside (if type-waits
                    (let ((goal (named-class other)))
                      (and goal (member goal (known-above type-waits)) t))
                    (let ((this (named-class type)))
                      (and this (eq this other-waits) t)))))
    (values inside inside)))

(defun subtypep (type other &optional environment)
  (declare (ignore environment))
  (setq type (expanded type) other (expanded other))
  (when (and (complex-part type) (complex-part other))
    (return-from subtypep (complex-inside (cadr type) (cadr other))))
  ;; a class that waits for a class above it cannot be worked out, so it is
  ;; answered by the classes that are known, before the set machinery that
  ;; would finalize it (issue #621)
  (let ((type-waits (waiting-class type)) (other-waits (waiting-class other)))
    (when (or type-waits other-waits)
      (return-from subtypep (subtypep-waiting type other type-waits other-waits))))
  ;; A standalone (VALUES ...) type, on either side, is compared by its
  ;; values, the way the values of a FUNCTION type are (issue #761). A type
  ;; that is no VALUES form stands for its one value. SBCL takes only two
  ;; VALUES forms that are EQUAL and refuses the rest; these forms are in
  ;; tools/session.txt, which only a kernel answers.
  (when (or (and (consp type) (eq (car type) 'values))
            (and (consp other) (eq (car other) 'values)))
    (return-from subtypep (values-inside (values-types type) (values-types other))))
  (let* ((closed (and (closed-type-p type) (closed-type-p other)))
         (known (if closed (gethash (cons type other) *answers*))))
    (when known
      (return-from subtypep (values (car known) (cdr known))))
    (let ((one (canonical type)) (two (canonical other)))
      (cond ((or (same-form-p one two) (null one) (eq two t))
             (values t t))
            ((and (consp one) (eq (car one) 'member))
             (values (every (lambda (object) (holds-p object two)) (cdr one)) t))
            ((and (function-form-p one) (function-form-p two))
             (functions-inside (function-parts one) (function-parts two)))
            ((not closed) (sets-inside one two))
            (t (multiple-value-bind (inside sure) (sets-inside one two)
                 (when (>= (hash-table-count *answers*) 2000)
                   (clrhash *answers*))
                 (setf (gethash (cons (copy-tree type) (copy-tree other)) *answers*) (cons inside sure))
                 (values inside sure)))))))

;;; COERCE
;;;
;;; (coerce object type) is the object when it is of the type, and
;;; otherwise an object of the type that is made of it: a list, a string
;;; or a vector with the elements of another sequence, the character that
;;; a string or a symbol of one letter stands for, the function of a name
;;; or of a LAMBDA form, the float that is nearest to a number, the complex
;;; number that a number is with floats for parts or beside no imaginary
;;; part. The last is the number itself for a rational: Common Lisp has no
;;; complex number that is a rational, so (coerce 1 'complex) is 1.

;; COERCE cannot make the object into the type: a TYPE-ERROR, whose datum is
;; the object and whose type is the one that was asked for (issue #492).
(defun cannot-be-made (object type)
  (error 'simple-type-error :datum object :expected-type type
         :format-control "~S cannot be made into the type ~S" :format-arguments (list object type)))

(defun elements (sequence)
  (if (listp sequence)
      sequence
      (let ((result nil))
        (dotimes (index (length sequence) (reverse result))
          (push (aref sequence index) result)))))

;; A type whose objects are all vectors, and that names more kinds of
;; vector than one and not all of them: (OR (VECTOR CHARACTER) (VECTOR T))
;; does not say which kind to make, where VECTOR and (ARRAY * (*)) stand
;; for a vector of anything. The kinds are a string, a vector of bits and
;; a vector of anything. COERCE and the functions that make a sequence of
;; a type refuse such a type (issue #614, since 0.0.253).
(defun several-kinds-p (type)
  (and (subtypep type 'vector)
       (not (subtypep type 'string))
       (not (subtypep type 'bit-vector))
       (not (subtypep type '(vector t)))
       (or (subtypep (list 'and type 'string) nil)
           (subtypep (list 'and type 'bit-vector) nil)
           (subtypep (list 'and type '(vector t)) nil))
       t))

;; The kind of sequence that a type names, LIST, STRING, BIT-VECTOR or
;; VECTOR, for MAKE-SEQUENCE, MAP, MERGE and CONCATENATE (%KIND,
;; lisp/boot.lisp), which ask here about a type that is none of the names
;; that they know (issue #501, since 0.0.252). It is the kind that SUBTYPEP
;; says every object of the type is of, and NIL for a type that names no
;; kind of sequence, or that SUBTYPEP does not know. A size that no
;; sequence of the type has is refused, when SUBTYPEP is sure of that: an
;; empty list for a type without NIL, a list with elements for a type of
;; NIL alone, and a vector of the kind with so many elements that is not
;; of the type. NAME is the function that asks, for the words.
(defun sequence-kind (name type size)
  (let ((kind (handler-case
                  (cond ((subtypep type nil) nil)
                        ((subtypep type 'list) 'list)
                        ((subtypep type 'string) 'string)
                        ((subtypep type 'bit-vector) 'bit-vector)
                        ((not (subtypep type 'vector)) nil)
                        ((several-kinds-p type) 'several)
                        (t 'vector))
                (error () nil))))
    (when (eq kind 'several)
      (error 'simple-type-error :datum type :expected-type '(member list vector string)
             :format-control "~A makes one kind of vector, and the type ~S names more kinds than one"
             :format-arguments (list name type)))
    (when (and kind size
               (if (eq kind 'list)
                   (if (eql size 0) (not (typep nil type)) (subtypep type 'null))
                   (multiple-value-bind (fits sure)
                       (subtypep (list 'simple-array (case kind (string 'character) (bit-vector 'bit) (t t))
                                       (list size))
                                 type)
                     (and sure (not fits)
                          ;; a string that holds nothing is the only vector of the element type NIL
                          (not (and (eq kind 'string) (eql size 0) (subtypep '(simple-array nil (0)) type)))))))
      (error 'simple-type-error :datum size :expected-type (list 'not (list 'eql size))
             :format-control "~A cannot make a ~S of ~S elements" :format-arguments (list name type size)))
    kind))

;; Each clause asks what the object is before it asks what the type is:
;; SUBTYPEP is the dear question of the two, and a number is asked about
;; the float types and nothing else (issue #470).
(defun made-of (object type)
  (let ((sequence (or (listp object) (vectorp object))))
    (cond ((and sequence (subtypep type 'list))
           (elements object))
          ((and sequence (subtypep type 'string))
           (let* ((elements (elements object)) (string (make-string (length elements))) (index 0))
             ;; a vector of the element type NIL holds no element, whatever the element is (issue #630)
             (when (and elements (subtypep type '(array nil (*))))
               (error 'simple-type-error :datum object :expected-type type
                      :format-control "~S cannot be made into the type ~S: a vector of that type holds no element"
                      :format-arguments (list object type)))
             (dolist (element elements string)
               (unless (characterp element)
                 (error 'simple-type-error :datum object :expected-type type
                        :format-control "~S cannot be made into the type ~S: ~S is no character"
                        :format-arguments (list object type element)))
               (setf (char string index) element
                     index (1+ index)))))
          ((and sequence (subtypep type 'bit-vector))
           (let ((elements (elements object)))
             (make-array (length elements) :element-type 'bit :initial-contents elements)))
          ((and sequence (several-kinds-p type))
           (error 'simple-type-error :datum object :expected-type type
                  :format-control "~S cannot be made into the type ~S, which names more kinds of vector than one"
                  :format-arguments (list object type)))
          ((and sequence (subtypep type 'array))
           (let* ((elements (elements object)) (vector (make-array (length elements))) (index 0))
             (dolist (element elements vector)
               (setf (svref vector index) element
                     index (1+ index)))))
          ((and (stringp object) (= (length object) 1) (subtypep type 'character))
           (char object 0))
          ((and (symbolp object) (= (length (symbol-name object)) 1) (subtypep type 'character))
           (char (symbol-name object) 0))
          ((and object (symbolp object) (fboundp object) (subtypep type 'function))
           (symbol-function object))
          ((and (consp object) (eq (car object) 'lambda) (subtypep type 'function))
           (eval (list 'function object)))
          ((and (realp object) (subtypep type 'single-float))
           (float object 1.0))
          ((and (realp object) (subtypep type 'double-float))
           (float object 1.0d0))
          ((and (rationalp object) (subtypep type 'float))
           (float object))
          ((and (numberp object) (subtypep type '(complex single-float)))
           (complex (float (realpart object) 1.0) (float (if (complexp object) (imagpart object) 0) 1.0)))
          ((and (numberp object) (subtypep type '(complex double-float)))
           (complex (float (realpart object) 1.0d0) (float (if (complexp object) (imagpart object) 0) 1.0d0)))
          ((and (numberp object) (subtypep type '(complex float)))
           (complex (float (realpart object) 1.0) (float (if (complexp object) (imagpart object) 0) 1.0)))
          ((and (realp object) (subtypep type 'complex))
           (complex object))
          (t (cannot-be-made object type)))))

(defun coerce (object type)
  (if (typep object type)
      object
      (let ((made (made-of object type)))
        (unless (or (typep made type) (and (rationalp object) (eql made object)))
          (cannot-be-made object type))
        made)))

;; TYPE-OF answers as SBCL does (Julio's issue #325). An integer that is
;; not negative is of (INTEGER 0 4611686018427387903), and a 0 or a 1 of
;; BIT; one below zero is a FIXNUM. One that is too long for a word is of
;; (INTEGER 4611686018427387904) when it is above zero, and a BIGNUM
;; below. An array says what it holds and how
;; long each dimension is: a fill pointer does not shorten one. T is a
;; BOOLEAN and a keyword a KEYWORD. A character that every Common Lisp
;; has is a STANDARD-CHAR, any other of ASCII's a BASE-CHAR, and the rest
;; are CHARACTERs: SBCL calls those EXTENDED-CHAR, and here there is one
;; kind of character. A function that is compiled is a
;; COMPILED-FUNCTION. A complex number says what its parts are: (COMPLEX
;; RATIONAL), (COMPLEX SINGLE-FLOAT) or (COMPLEX DOUBLE-FLOAT). Anything
;; else is of the class that it is an instance of, by that class's name,
;; and the class itself when FIND-CLASS does not find it under its name.
(defun type-of (object)
  (let ((kind (kind-of object)))
    (cond ((eq kind 'integer)
           (cond ((or (eql object 0) (eql object 1)) 'bit)
                 ((> object 0) (list 'integer 0 *most*))
                 (t 'fixnum)))
          ((eq kind 'bignum)
           (if (> object 0) (list 'integer (1+ *most*)) 'bignum))
          ((eq kind 'symbol)
           (cond ((eq object t) 'boolean)
                 ((keywordp object) 'keyword)
                 (t 'symbol)))
          ((eq kind 'character)
           (cond ((standard-char-p object) 'standard-char)
                 ((< (char-code object) 128) 'base-char)
                 (t 'character)))
          ((eq kind 'function)
           (if (compiled-function-p object) 'compiled-function 'function))
          ((eq kind 'complex)
           (list 'complex (case (complex-kind object) (1 'rational) (2 'single-float) (t 'double-float))))
          ((member kind '(string vector bit-vector array))
           (let ((simple (simple-p object)) (dimensions (array-dimensions object))
                 (elements (element-kind-of object)))
             (cond ((eq kind 'array) (list (if simple 'simple-array 'array) elements dimensions))
                   ((eq elements 'character)
                    (if simple
                        (list 'simple-array 'character dimensions)
                        (list 'vector 'character (car dimensions))))
                   ((null elements)
                    (if simple
                        (list 'simple-array nil dimensions)
                        (list 'vector nil (car dimensions))))
                   ((eq elements 'bit) (list (if simple 'simple-bit-vector 'bit-vector) (car dimensions)))
                   ((and simple (eq elements t)) (list 'simple-vector (car dimensions)))
                   (t (list 'vector elements (car dimensions))))))
          (t (let* ((class (class-of object)) (name (class-proper-name class)))
               (if (and name (symbolp name) (eq (get name '%class) class))
                   name
                   class))))))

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

;; The types that the clauses of an ETYPECASE or a CTYPECASE are for.
(defun clause-types (clauses)
  (remove-if (lambda (type) (or (eq type t) (eq type 'otherwise))) (mapcar #'car clauses)))

;; (etypecase key clause...) is TYPECASE, and a key that no clause is for
;; is a TYPE-ERROR: the type that was expected is (OR type...), with the
;; type of every clause.
(defmacro etypecase (key &rest clauses)
  (let ((value (gensym)))
    `(let ((,value ,key))
       (cond ,@(type-clauses value clauses)
             (t (error (no-clause ,value "an ETYPECASE" 'or ',(clause-types clauses))))))))

;; (ctypecase place clause...) is ETYPECASE for a place, with the restart
;; STORE-VALUE as CCASE has it (lisp/boot.lisp): what the restart is
;; invoked with is stored in the place, and the clauses are gone through
;; again. The forms inside the place are evaluated once.
(defmacro ctypecase (place &rest clauses &environment environment)
  (multiple-value-bind (bindings read) (place-parts place environment)
    (let ((value (gensym)) (block (gensym)) (again (gensym)))
      `(let* ,bindings
         (block ,block
           (tagbody
             ,again
             (return-from ,block
               (let ((,value ,read))
                 (cond ,@(type-clauses value clauses)
                       (t (setf ,read (no-clause-for ',place ,value "a CTYPECASE" 'or
                                                     ',(clause-types clauses)))
                          (go ,again)))))))))))

;;; Instances and their slots

;; An instance of a class, with its slots and nothing in them. An instance
;; of STANDARD-CLASS is a class, and so is one of a class below it, which
;; has the slots of that class beside (SELF).
(defun allocate (class)
  (let ((layout (class-layout class)))
    (cond ((not (class-meta class))
           (make-standard-object :class class :layout layout
                                 :slots (make-array (length layout) :initial-element *unbound*)))
          ((eq class (get 'standard-class '%class))
           (make-class :kind 'standard-class))
          (t
           (make-class :kind 'standard-class :metaclass class
                       :self (make-standard-object
                              :class class :layout layout
                              :slots (make-array (length layout) :initial-element *unbound*)))))))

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
;; (The slots of a class of a class of a program's are held beside it, and
;; OBJECT is that class then: what the generic function is given.)
(defun bring-up (instance class &optional (object instance))
  (let* ((old (standard-object-layout instance))
         (values (standard-object-slots instance))
         (new (class-layout class))
         (slots (make-array (length new) :initial-element *unbound*))
         (shared (cdr (assoc old (class-former class))))
         (added nil) (discarded nil) (held nil) (done nil))
    (dotimes (index (length new))
      (let* ((name (svref new index)) (was (index-of old name)) (cell (if was nil (cdr (assoc name shared)))))
        (cond (was
               (setf (svref slots index) (svref values was)))
              ;; A slot that the instances had between them, and that each has for itself now, keeps what
              ;; it held, and is no new slot. One that had no value has none (CLHS 4.3.6.1, issue #273).
              (cell
               (setf (svref slots index) (car cell)))
              (t
               (setq added (cons name added))))))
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
          (update-instance-for-redefined-class object (reverse added) (reverse discarded) (reverse held))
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

;; The same of anything: a class that has slots of its own from its class
;; is brought up to that class as an instance is.
(defun class-now (object)
  (cond ((standard-object-p object) (current object))
        ((and (class-p object) (class-self object))
         (let ((class (fresh (class-metaclass object))) (self (class-self object)))
           (unless (eq (standard-object-layout self) (class-layout class))
             (bring-up self class object))
           class))
        (t (class-of object))))

;; The class of an argument that a generic function is called with. An
;; instance is brought up to its class as it is now before any method sees
;; it: a class can be defined again twice between two looks at a slot, and
;; a slot that the first of those took away is gone, whatever the second
;; one says.
(defun class-in-call (object)
  (let ((kind (kind-of object)))
    (cond ((eq kind 'standard-object) (current object))
          ((and (eq kind 'class) (class-self object)) (class-now object))
          (t (class-of-kind kind object)))))

;; The four things that are done with a slot, each for a class and what
;; holds the slots: an instance holds its own, and HOLDER is OBJECT. They
;; are macros, so that SLOT-VALUE and the three beside it do them in
;; place for an instance of a class of STANDARD-CLASS, without a call
;; between; the functions under them are for every other object. Each
;; argument is a variable.
(defmacro slot-read (class holder object name)
  `(let* ((index (index-of (standard-object-layout ,holder) ,name))
          (cell (if index nil (assoc ,name (class-shared ,class))))
          (value (cond (index (svref (standard-object-slots ,holder) index))
                       (cell (car (cdr cell))))))
     (cond ((and (null index) (null cell))
            (values (slot-missing ,class ,object ,name 'slot-value)))
           ((eq value *unbound*)
            (values (slot-unbound ,class ,object ,name)))
           (t value))))

(defmacro slot-write (class holder object name value)
  `(let* ((index (index-of (standard-object-layout ,holder) ,name))
          (cell (if index nil (assoc ,name (class-shared ,class)))))
     (cond (index (setf (svref (standard-object-slots ,holder) index) ,value))
           (cell (setf (car (cdr cell)) ,value))
           (t (slot-missing ,class ,object ,name 'setf ,value)))
     ,value))

(defmacro slot-bound (class holder object name)
  `(let* ((index (index-of (standard-object-layout ,holder) ,name))
          (cell (if index nil (assoc ,name (class-shared ,class)))))
     (cond (index (not (eq (svref (standard-object-slots ,holder) index) *unbound*)))
           (cell (not (eq (car (cdr cell)) *unbound*)))
           (t (if (slot-missing ,class ,object ,name 'slot-boundp) t nil)))))

(defmacro slot-unbind (class holder object name)
  `(let* ((index (index-of (standard-object-layout ,holder) ,name))
          (cell (if index nil (assoc ,name (class-shared ,class)))))
     (cond (index (setf (svref (standard-object-slots ,holder) index) *unbound*))
           (cell (setf (car (cdr cell)) *unbound*))
           (t (slot-missing ,class ,object ,name 'slot-makunbound)))
     ,object))

(defun read-slot (class holder object name)
  (slot-read class holder object name))

(defun write-slot (class holder object name value)
  (slot-write class holder object name value))

(defun bound-slot-p (class holder object name)
  (slot-bound class holder object name))

(defun unbind-slot (class holder object name)
  (slot-unbind class holder object name))

;; What holds the slots of an object, once it has the slots of its class:
;; an instance itself, and for a class of a class of a program's what that
;; class gave it. Anything else has no slots, and gives NIL.
(defun holder (object)
  (cond ((standard-object-p object) (current object) object)
        ((and (class-p object) (class-self object)) (class-now object) (class-self object))
        ;; a generic function of a program's own class keeps its slots in the instance beside it (issue #566)
        ((funcallable-self object))))

;; The instance that holds the slots of a generic function of a program's own class, brought up to its
;; class as it is now, or NIL for anything else (issue #566).
(defun funcallable-self (object)
  (let ((kept (and (functionp object) (carried object))))
    (when (and kept (standard-generic-function-p kept) (standard-generic-function-self kept))
      (let ((self (standard-generic-function-self kept))
            (class (fresh (standard-generic-function-program-class kept))))
        (unless (eq (standard-object-layout self) (class-layout class))
          (bring-up self class))
        self))))

;; A structure and a condition have slots too, which are no part of the
;; protocol (issue #592, since 0.0.256). A slot of a structure is the place
;; that DEFSTRUCT gave it, by its name, a read-only one too, and it always
;; has a value. A slot of a condition is one that DEFINE-CONDITION named
;; for its type or for a type above it, and it has a value when the
;; condition was given one. What kind of the two a class is of, or NIL.
(defun plain-kind (class)
  (cond ((eq (class-kind class) 'structure-class) 'structure)
        ((listp (condition-parents (class-proper-name class))) 'condition)))

(defun plain-slot (class operation object name value)
  (let ((kind (plain-kind class)))
    (cond ((eq kind 'structure)
           (let* ((type (class-proper-name class)) (index (position name (cdr (structure-slots type)))))
             (cond ((null index) (slot-missing class object name operation value))
                   ((eq operation 'slot-value) (structure-slot object type index))
                   ((eq operation 'setf) (set-structure-slot object type index value))
                   ((eq operation 'slot-boundp) t)
                   (t (error "the slot ~S of ~S cannot be without a value: a slot of a structure always has one"
                             name object)))))
          ((eq kind 'condition)
           (cond ((not (member name (condition-slot-names object)))
                  (slot-missing class object name operation value))
                 ((eq operation 'slot-value)
                  (multiple-value-bind (held bound) (condition-slot object name)
                    (if bound held (values (slot-unbound class object name)))))
                 ((eq operation 'setf) (set-condition-slot object name value))
                 ((eq operation 'slot-boundp) (nth-value 1 (condition-slot object name)))
                 (t (unbind-condition-slot object name))))
          (t (slot-missing class object name operation value)))))

;; One of the four for an object that is no instance of a class of
;; STANDARD-CLASS. Such a class is asked through the generic functions of
;; the protocol, which get the slot as the class keeps it; a class with
;; slots of its own has them beside it; a structure and a condition have
;; theirs (PLAIN-SLOT); and nothing else has a slot.
(defun other-slot (operation object name value)
  (let* ((holder (holder object))
         (class (if holder (standard-object-class holder) (class-of object))))
    (cond ((null holder)
           (plain-slot class operation object name value))
          ((class-metaclass class)
           (let ((slot (find-slot name (class-slots class))))
             (cond ((null slot) (slot-missing class object name operation value))
                   ((eq operation 'slot-value) (clara.mop:slot-value-using-class class object slot))
                   ((eq operation 'setf) (funcall (function (setf clara.mop:slot-value-using-class)) value class object slot))
                   ((eq operation 'slot-boundp) (clara.mop:slot-boundp-using-class class object slot))
                   (t (clara.mop:slot-makunbound-using-class class object slot)))))
          ((eq operation 'slot-value) (read-slot class holder object name))
          ((eq operation 'setf) (write-slot class holder object name value))
          ((eq operation 'slot-boundp) (bound-slot-p class holder object name))
          (t (unbind-slot class holder object name)))))

(defun slot-value (object name)
  (if (standard-object-p object)
      (let ((class (current object)))
        (if (class-metaclass class)
            (values (other-slot 'slot-value object name nil))
            (slot-read class object object name)))
      (values (other-slot 'slot-value object name nil))))

(defun set-slot-value (object name value)
  (if (standard-object-p object)
      (let ((class (current object)))
        (if (class-metaclass class)
            (other-slot 'setf object name value)
            (slot-write class object object name value)))
      (other-slot 'setf object name value))
  value)

(defsetf slot-value set-slot-value)

(defun slot-boundp (object name)
  (if (standard-object-p object)
      (let ((class (current object)))
        (if (class-metaclass class)
            (if (other-slot 'slot-boundp object name nil) t nil)
            (slot-bound class object object name)))
      (if (other-slot 'slot-boundp object name nil) t nil)))

(defun slot-makunbound (object name)
  (if (standard-object-p object)
      (let ((class (current object)))
        (if (class-metaclass class)
            (other-slot 'slot-makunbound object name nil)
            (slot-unbind class object object name)))
      (other-slot 'slot-makunbound object name nil))
  object)

(defun slot-exists-p (object name)
  (let ((holder (holder object)))
    (if holder
        (if (find-slot name (class-slots (standard-object-class holder))) t nil)
        (let* ((class (class-of object)) (kind (plain-kind class)))
          (cond ((eq kind 'structure) (if (member name (cdr (structure-slots (class-proper-name class)))) t nil))
                ((eq kind 'condition) (if (member name (condition-slot-names object)) t nil)))))))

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

;; The instance that MAKE-INSTANCE is at work on, for FILL-SLOTS.
(defvar *made* nil)

;; What SHARED-INITIALIZE does when no method says otherwise: a slot gets
;; the value of the first keyword among the arguments that fills it; one
;; that is left without a value, and that NAMES has, T standing for every
;; slot, gets the value that its class says it begins with. A slot that the
;; instances share got that value when the class was defined. When a
;; program calls SHARED-INITIALIZE or INITIALIZE-INSTANCE for an instance
;; whose shared slot has no value, the slot gets it again, as a slot of
;; the instance does (issue #660). MAKE-INSTANCE does not fill such a
;; slot: the language uses the form of a shared slot when the class is
;; defined, and not when an instance is made (CLHS 7.1.4). SBCL does the
;; same in the two cases.
(defun fill-slots (instance names initargs)
  (dolist (slot (class-slots (class-now instance)))
    (let* ((name (slot-name slot))
           (given (first-supplied (slot-initargs slot) initargs)))
      (cond (given
             (set-slot-value instance name (cadr given)))
            ((and (slot-initfunction slot)
                  (or (eq names t) (member name names))
                  (or (eq (slot-allocation slot) :instance) (not (eq instance *made*)))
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

;; The keywords that a lambda list takes: T for any, and :NONE for one
;; that does not say &KEY, which is another thing than one that says it
;; and names none.
(defun parameter-keys (lambda-list)
  (let ((keys :none) (stage 0))
    (dolist (parameter lambda-list)
      (cond ((eq parameter '&key)
             (setq stage 1)
             (if (eq keys :none) (setq keys nil)))
            ((eq parameter '&allow-other-keys) (setq keys t))
            ((eq parameter '&aux) (setq stage 2))
            ((and (= stage 1) (listp keys))
             (let ((spec (if (consp parameter) (car parameter) parameter)))
               (setq keys (cons (if (consp spec)
                                    (car spec)
                                    (intern (symbol-name spec) (find-package "KEYWORD")))
                                keys))))))
    keys))

;; The keywords that a lambda list names after &KEY.
(defun named-keys (lambda-list)
  (let ((keys nil) (stage 0))
    (dolist (parameter lambda-list (reverse keys))
      (cond ((eq parameter '&key) (setq stage 1))
            ((member parameter '(&allow-other-keys &aux)) (setq stage 2))
            ((= stage 1)
             (let ((spec (if (consp parameter) (car parameter) parameter)))
               (push (if (consp spec) (car spec) (intern (symbol-name spec) (find-package "KEYWORD"))) keys)))))))

;; Whether a lambda list takes more arguments than its parameters have
;; names for: it says &REST or &KEY.
(defun takes-more-p (lambda-list)
  (if (or (member '&rest lambda-list) (member '&body lambda-list) (member '&key lambda-list)) t nil))

;; Whether the parameters of a method go with those of its generic function
;; in what comes after the ones that can get an argument (CLHS 7.6.4):
;; when one of the two says &REST or &KEY, the other says one of them too,
;; and the method takes every keyword that the generic function names, by
;; naming it, with &ALLOW-OTHER-KEYS, or with a &REST and no &KEY.
(defun goes-with-p (lambda-list generic-list)
  (let ((keys (parameter-keys lambda-list)))
    (and (eq (takes-more-p lambda-list) (takes-more-p generic-list))
         (or (not (listp keys))
             (every (lambda (key) (member key keys)) (named-keys generic-list))))))

;; The parameters of a generic function that a method makes because there
;; is none, from the method's own: the ones that must get an argument, the
;; names of the ones that can, a &REST with its name, and &KEY by itself
;; where the method says it. The keywords are that method's, and not the
;; generic function's: a call that the method does not fit is not to take
;; them for its sake.
(defun implied-parameters (lambda-list)
  (let ((result nil) (stage 0))
    (dolist (parameter lambda-list)
      (cond ((eq parameter '&optional) (setq stage 1) (push parameter result))
            ((member parameter '(&rest &body)) (setq stage 2) (push parameter result))
            ((eq parameter '&key) (setq stage 3) (push parameter result))
            ((member parameter '(&allow-other-keys &aux)) (setq stage 3))
            ((= stage 1) (push (if (consp parameter) (car parameter) parameter) result))
            ((< stage 3) (push parameter result))))
    (reverse result)))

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

;; A name that has a function which is no generic function, or a macro,
;; cannot become one: the function would be gone without a word, and the
;; first sign of it a call that no method fits. A function of the system's
;; stays what it is; one of a program's own is taken away first, by
;; FMAKUNBOUND, when a generic function is what the name is to have.
(defun refuse-function (name)
  ;; A place that SETF writes in a way of its own never calls a function (SETF name) (issue #277).
  #+clara
  (when (and (consp name) (cl::%own-place-p (cadr name)))
    (wrong-program "~S cannot be defined: SETF writes the place (~S ...) in a way of its own, and never calls such a function"
                   name (cadr name)))
  (when (and (function-named name) (not (generic-named name)))
    (if (system-name-p name)
        (wrong-program "~S is a function of the system's, and cannot be made a generic function" name)
        (wrong-program "~S is an ordinary function or a macro: FMAKUNBOUND takes it away first" name))))

(defun ensure-generic (name lambda-list maker explicit &optional program-class)
  (let ((generic (generic-named name)) (counts (parameter-counts lambda-list)))
    (cond ((null generic)
           (refuse-function name)
           (setq generic (make-standard-generic-function
                          :name name :lambda-list (if explicit lambda-list (implied-parameters lambda-list))
                          :required (car counts) :optional (cadr counts)))
           ;; A generic function of a program's own class is a function that carries the structure and comes
           ;; to the function in its box; a standard one comes to DISPATCH, what MAKER makes (issue #566).
           (if program-class
               (make-funcallable-generic generic program-class)
               (setf (standard-generic-function-function generic) (carry (funcall maker generic) generic)))
           (install-function name (standard-generic-function-function generic)))
          (explicit
           (when (and (standard-generic-function-methods generic)
                      (not (and (= (car counts) (standard-generic-function-required generic))
                                (= (cadr counts) (standard-generic-function-optional generic)))))
             (error "~S has methods with the parameters ~S, and cannot be given ~S"
                    name (standard-generic-function-lambda-list generic) lambda-list))
           (setf (standard-generic-function-lambda-list generic) lambda-list
                 (standard-generic-function-required generic) (car counts)
                 (standard-generic-function-optional generic) (cadr counts)
                 (standard-generic-function-unsaid generic) nil)))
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
    ;; A generic function of a program's own class makes the function of a call again when its methods
    ;; change, through COMPUTE-DISCRIMINATING-FUNCTION; a standard one pays nothing here (issue #566).
    (when (standard-generic-function-program-class generic)
      (let ((function (standard-generic-function-function generic)))
        (clara.mop:set-funcallable-instance-function function (clara.mop:compute-discriminating-function function))))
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

;; What a method needs to be one of a generic function's: parameters that
;; go with the generic function's. The words before them are not looked at
;; here: a method that the method combination has no place for is taken,
;; as the language says, and a call that it fits is refused (MISPLACED). A
;; generic function whose parameters nobody has said takes those of its
;; first method.
(defun check-method (generic lambda-list)
  (let ((name (standard-generic-function-name generic))
        (counts (parameter-counts lambda-list))
        (unsaid (standard-generic-function-unsaid generic)))
    (unless (or unsaid
                (and (= (car counts) (standard-generic-function-required generic))
                     (= (cadr counts) (standard-generic-function-optional generic))
                     (goes-with-p lambda-list (standard-generic-function-lambda-list generic))))
      (error "a method of ~S with the parameters ~S: the generic function has ~S"
             name lambda-list (standard-generic-function-lambda-list generic)))
    (when unsaid
      (setf (standard-generic-function-lambda-list generic) (implied-parameters lambda-list)
            (standard-generic-function-required generic) (car counts)
            (standard-generic-function-optional generic) (cadr counts)
            (standard-generic-function-unsaid generic) nil))))

;; A method becomes one of a generic function's, in place of the one that
;; is there with the same words before its parameters and for the same
;; classes.
(defun install-method (generic method)
  (let ((qualifiers (standard-method-qualifiers method))
        (specializers (standard-method-specializers method)))
    (setf (standard-method-generic-function method) generic
          (standard-generic-function-methods generic)
          (cons method
                (remove-if (lambda (other)
                             (and (equal (standard-method-qualifiers other) qualifiers)
                                  (same-specializers-p (standard-method-specializers other) specializers)))
                           (standard-generic-function-methods generic))))
    (tune generic)
    (when (and (eq (standard-generic-function-name generic) 'print-object)
               (class-p (car specializers)) (asked-for-p (car specializers)))
      (printed-by-method (class-proper-name (car specializers))))
    method))

;; Whether a program gave the generic function of a name a method of its
;; own. The system has one method for ADD-METHOD and one for REMOVE-METHOD,
;; and neither name has a generic function until this file comes to them.
(defun program-method-p (name)
  (let ((generic (generic-named name)))
    (if (and generic (cdr (standard-generic-function-methods generic))) t)))

;; The method that METHOD comes in the place of goes to REMOVE-METHOD when
;; a program gave that function a method of its own.
(defun replace-method (generic method)
  (when (program-method-p 'remove-method)
    (let ((old (find-if (lambda (other)
                          (and (equal (standard-method-qualifiers other) (standard-method-qualifiers method))
                               (same-specializers-p (standard-method-specializers other)
                                                    (standard-method-specializers method))))
                        (standard-generic-function-methods generic))))
      (when old
        (remove-method (standard-generic-function-function generic) old)))))

;; What DEFMETHOD comes to, and a :METHOD of DEFGENERIC. The method goes to
;; ADD-METHOD when a program gave that function a method of its own, and
;; the method that it comes in the place of goes to REMOVE-METHOD when a
;; program gave that one a method (issue #676, 0.0.339). A method of a
;; program for one of the two thus runs for each DEFMETHOD, as it does in
;; the Metaobject Protocol: ADD-METHOD first, and REMOVE-METHOD inside it.
;; Without such a method the answer is the same and no generic function is
;; called, so a DEFMETHOD costs what it cost.
(defun define-method (name qualifiers lambda-list specializers function next maker &optional documentation)
  (let ((generic (ensure-generic name lambda-list maker nil)))
    (check-method generic lambda-list)
    (let ((method (make-standard-method :generic-function generic :qualifiers qualifiers
                                        :specializers (mapcar #'specializer-of specializers)
                                        :lambda-list lambda-list :function function :next next
                                        :keys (parameter-keys lambda-list) :documentation documentation)))
      (prog1
          (cond ((program-method-p 'add-method)
                 (add-method (standard-generic-function-function generic) method)
                 method)
                (t
                 (replace-method generic method)
                 (install-method generic method)))
        ;; Each dependent of the generic function is told that it got a method
        ;; (issue #568). One with no dependent pays one look.
        (dolist (dep (standard-generic-function-dependents generic))
          (clara.mop:update-dependent (standard-generic-function-function generic) dep 'add-method method))))))

;; The classes whose objects the printer asks PRINT-OBJECT for, once a
;; method is written for one: a structure's type, a type of condition,
;; which stands for the types below it too, and STRUCTURE-OBJECT, FUNCTION
;; and T, which stand for every structure, every function, and all that
;; the printer can ask about. Anything else it writes itself, an integer
;; or a list, whatever method is there. The three count once this file is
;; loaded: its own method for everything, at its end, is what the
;; printer's own words are made of, and is no reason to ask.
(defvar *loaded* nil)

(defun asked-for-p (class)
  (or (eq (class-kind class) 'structure-class)
      (listp (condition-parents (class-proper-name class)))
      (and *loaded* (member (class-proper-name class) '(structure-object function t)))))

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

;; A call with fewer arguments than the generic function's parameters
;; that must get one is a PROGRAM-ERROR, as it is for a function that is
;; no generic function (issue #591, since 0.0.251). DISPATCH asks before
;; it looks for methods, so the answer is the same whatever the generic
;; function has kept from the calls before.
(defun too-few (generic arguments)
  (wrong-program "~S was called with ~D argument~:P, and takes ~D at the least"
                 (standard-generic-function-name generic) (length arguments)
                 (standard-generic-function-required generic)))

;; A call with more arguments than the parameters of the generic function
;; take is a PROGRAM-ERROR too (issue #659). A method that fits such a
;; call refuses it by itself, because its parameters agree with those of
;; the generic function. So only a call that no method fits asks here,
;; before NO-APPLICABLE-METHOD, and the answer is the same as for a count
;; before the methods.
(defun too-many (generic arguments)
  (let ((most (+ (standard-generic-function-required generic) (standard-generic-function-optional generic))))
    (when (and (not (standard-generic-function-unsaid generic))
               (not (member '&rest (standard-generic-function-lambda-list generic)))
               (not (member '&key (standard-generic-function-lambda-list generic)))
               (nthcdr most arguments))
      (wrong-program "~S was called with ~D argument~:P, and takes ~D at the most"
                     (standard-generic-function-name generic) (length arguments) most))))

(defun applicable (generic arguments)
  (let ((lists nil) (rest arguments) (order (standard-generic-function-order generic)))
    (dotimes (index (standard-generic-function-required generic))
      (when (null rest)
        (too-few generic arguments))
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

;; The arguments that CALL-NEXT-METHOD was given in place of the method's
;; own. The methods that fit them have to be the ones that fit the call's,
;; in the same order (CLHS, CALL-NEXT-METHOD): the next method is one of
;; those, and may be none that the new arguments are for.
(defun other-arguments (chain arguments again)
  (let ((generic (standard-method-generic-function (car chain))))
    (unless (equal (applicable generic again) (applicable generic arguments))
      (error "CALL-NEXT-METHOD was given ~S in a method of ~S: other methods fit those arguments than fit ~S, which the call had"
             again (standard-generic-function-name generic) arguments))
    again))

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
  (or (and (symbolp name) (get name '%method-combination))
      (missing name "there is no method combination named ~S" name)))

;; Whether a name is there by now that MISSING said was not: a class, with
;; the types of structures and of conditions, a type that DEFTYPE
;; defined, or a method combination. The loader of /home asks it of a
;; form that it passed over (lisp/system.lisp).
;; A stand-in that a class waits for is not there: the name has no class,
;; type or method combination of its own yet (issue #621).
(defun there-p (name)
  (and (symbolp name)
       (or (let ((class (find-class name nil))) (and class (not (stand-in-p class))))
           (get name 'deftype) (get name '%method-combination))
       t))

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

;; A method that fits a call and has no place among the others: it was
;; defined with words before its parameters that the combination does not
;; know, or the combination was defined again since. The language has the
;; definition take such a method and the call refuse it. A DEFGENERIC of
;; the generic function lets go of such a method.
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
  (when (get name '%method-combination)
    (setq *epoch* (1+ *epoch*)))
  (setf (get name '%method-combination)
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
;; the :AFTER methods, the most specific last. A method with another word
;; there, or with more than one, has no place (MISPLACED).
(defun standard-effective (generic methods)
  (let ((around nil) (before nil) (primary nil) (after nil))
    (dolist (method methods)
      (let* ((qualifiers (standard-method-qualifiers method)) (qualifier (car qualifiers)))
        (cond ((null qualifiers) (setq primary (cons method primary)))
              ((cdr qualifiers) (misplaced generic method))
              ((eq qualifier :around) (setq around (cons method around)))
              ((eq qualifier :before) (setq before (cons (list method) before)))
              ((eq qualifier :after) (setq after (cons (list method) after)))
              (t (misplaced generic method)))))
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

;; The keywords that a call may have which comes to METHODS: the ones that
;; the generic function's own parameters name, and the ones that each of
;; those methods takes. T when one of them takes any (&ALLOW-OTHER-KEYS),
;; and when none of them says &KEY: nothing is a keyword to such a call. A
;; method with &REST and no &KEY has no say.
(defun accepted-keys (generic methods)
  (let ((keys (parameter-keys (standard-generic-function-lambda-list generic))) (asked t))
    (cond ((eq keys t) (return-from accepted-keys t))
          ((eq keys :none) (setq keys nil asked nil)))
    (dolist (method methods)
      (let ((own (standard-method-keys method)))
        (cond ((eq own t) (return-from accepted-keys t))
              ((listp own) (setq keys (append own keys) asked t)))))
    (if asked keys t)))

;; The arguments of a call after the ones that have parameters of their
;; own, held against KEYS: keywords and values in turn, each keyword one of
;; them, unless the call itself says :ALLOW-OTHER-KEYS with a true value,
;; where the first one that it says counts. This is asked before any
;; method runs: a call that is refused has done nothing.
(defun check-keys (generic keys rest)
  (let ((unknown nil) (said nil) (allowed nil))
    (do ((rest rest (cddr rest))) ((null rest))
      (when (null (cdr rest))
        (wrong-program "~S got an odd number of keyword arguments" (standard-generic-function-name generic)))
      (cond ((eq (car rest) :allow-other-keys)
             (unless said
               (setq said t allowed (cadr rest))))
            ((member (car rest) keys))
            ((null unknown) (setq unknown rest))))
    (when (and unknown (not allowed))
      (wrong-program "~S does not take the keyword argument ~S for these arguments"
                     (standard-generic-function-name generic) (car unknown)))))

;; What the methods that fit some arguments come to, as one function of the
;; arguments in a list. The keywords of the call are looked at first, where
;; the generic function or one of those methods says &KEY.
(defun effective (generic arguments)
  (let ((methods (applicable generic arguments)))
    (if (null methods)
        (lambda (arguments)
          (too-many generic arguments)
          (apply #'no-applicable-method (standard-generic-function-function generic) arguments))
        (let ((function (if (eq (standard-generic-function-combination generic) 'standard)
                            (standard-effective generic methods)
                            (combined generic methods)))
              (keys (accepted-keys generic methods)))
          (if (eq keys t)
              function
              (let ((before (+ (standard-generic-function-required generic)
                               (standard-generic-function-optional generic))))
                (lambda (arguments)
                  (check-keys generic keys (nthcdr before arguments))
                  (funcall function arguments))))))))

(defun classes-of (generic arguments depth)
  (let ((classes nil) (rest arguments))
    (dotimes (index depth)
      (when (null rest)
        (too-few generic arguments))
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
  (let ((required (standard-generic-function-required generic)))
    (when (and (plusp required) (null (nthcdr (1- required) arguments)))
      (too-few generic arguments)))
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
  ;; (The name of a SETF function is put together from the symbol's own letters, and not
  ;; by FORMAT, which would write them as *PRINT-CASE* has it where the function is defined.)
  (let ((own (if (consp name)
                 (make-symbol (if (symbolp (cadr name))
                                  (concatenate 'string "(SETF " (symbol-name (cadr name)) ")")
                                  (format nil "(SETF ~A)" (cadr name))))
                 name))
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
                       (flet ((call-next-method (&rest ,again)
                                (call-next ,chain (if ,again (other-arguments ,chain ,arguments ,again) ,arguments)))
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
                        ,function ,next ,(maker-form name) ,(body-text (cdr rest)))))))

;; The places of the arguments that have to be there, in the order in
;; which DEFGENERIC names their parameters after :ARGUMENT-PRECEDENCE-ORDER:
;; the order in which a generic function looks at the classes of its
;; arguments when two methods fit. NIL is from left to right.
(defun precedence-places (name lambda-list order &optional (who "DEFGENERIC"))
  (when order
    (let ((required nil))
      (dolist (parameter lambda-list)
        (when (member parameter '(&optional &rest &body &key &aux &allow-other-keys))
          (return))
        (setq required (append required (list parameter))))
      (unless (and (= (length order) (length required))
                   (every (lambda (parameter) (member parameter order)) required))
        (wrong-program "~A of ~S with (:ARGUMENT-PRECEDENCE-ORDER~{ ~S~}): it names each of ~S once, the parameters that must get an argument"
                       who name order required))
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
      (wrong-program "DEFGENERIC of ~S: the method combination ~S takes ~A after its name, and not~{ ~S~}"
                     name (car said) takes (cdr said)))))

;; The methods that a DEFGENERIC made with :METHOD are a part of that
;; form, and they go when the form is evaluated again: a :METHOD that is
;; not in the form now is not a method of the generic function (issue
;; #268). One that REMOVE-METHOD took away since, or that a DEFMETHOD came
;; in the place of, is not in the list of the methods and is left alone.
(defun forget-own-methods (name)
  (let ((generic (generic-named name)))
    (when generic
      (dolist (method (standard-generic-function-own generic))
        (when (member method (standard-generic-function-methods generic))
          (if (program-method-p 'remove-method)
              (remove-method (standard-generic-function-function generic) method)
              (removed-method generic method))))
      (setf (standard-generic-function-own generic) nil))))

;; What DEFGENERIC does with each method that it made with :METHOD.
(defun own-method (name method)
  (let ((generic (generic-named name)))
    (when generic
      (push method (standard-generic-function-own generic)))
    method))

;; What DEFGENERIC comes to. It says how the methods are put together and
;; in which order the arguments count, also by saying nothing: a generic
;; function that is defined again without either goes back to STANDARD
;; and to left to right. The methods that DEFMETHOD made stay, but for the
;; ones that have no place under the combination that it has now, which
;; go: no call that one of them fits could get past it. The methods that
;; the DEFGENERIC before made go first, and thus they do not stop new
;; parameters.
;;; Classes of generic functions of a program's own (issue #566)
;;;
;;; FUNCALLABLE-STANDARD-CLASS is the metaclass of a class whose instances are functions that carry their
;;; own slots. A program defines a kind of STANDARD-GENERIC-FUNCTION with this metaclass, names it from
;;; :GENERIC-FUNCTION-CLASS, and every call of such a generic function goes through the function that its
;;; COMPUTE-DISCRIMINATING-FUNCTION makes. FUNCALLABLE-STANDARD-OBJECT is the class that such an instance is
;;; of, a function and an object at once. A standard generic function is untouched and pays nothing.
(define-class 'clara.mop:funcallable-standard-object 'built-in-class (list (find-class 'standard-object) (find-class 'function)))
(define-class 'clara.mop:funcallable-standard-class 'built-in-class (list (find-class 'standard-class)))

;; FUNCALLABLE-STANDARD-CLASS is a metaclass: an instance of it is a class, the way an instance of
;; STANDARD-CLASS is (the class above). Its kind is set to STANDARD-CLASS and it is worked out again, so that
;; SETTLE marks it as a kind of STANDARD-CLASS (CLASS-META) and METACLASS-NAMED keeps it (issue #566).
(let ((class (find-class 'clara.mop:funcallable-standard-class)))
  (setf (class-kind class) 'standard-class)
  (finalize class))

(defun funcallable-metaclass-p (class)
  (and (class-p class) (subclass-p class (find-class 'clara.mop:funcallable-standard-class))))

(defun funcallable-program-class-p (class)
  ;; A program's own class of generic function: a kind of STANDARD-GENERIC-FUNCTION whose own class is a kind
  ;; of FUNCALLABLE-STANDARD-CLASS (issue #566).
  (and (class-p class)
       (funcallable-metaclass-p (class-of class))
       (subclass-p class (find-class 'standard-generic-function))))

(defun the-generic-function-class (class name)
  ;; CLASS is a name, a class, or NIL. NIL and STANDARD-GENERIC-FUNCTION give NIL, the standard path; a
  ;; program's own funcallable class gives the class; any other is refused (issue #566).
  (if (null class)
      nil
      (let ((object (if (class-p class) class (find-class class nil))))
        (cond ((or (eq class 'standard-generic-function) (eq object (find-class 'standard-generic-function))) nil)
              ((and object (funcallable-program-class-p object)) object)
              (t (wrong-program "~S cannot be the :GENERIC-FUNCTION-CLASS of ~S: a generic function is a STANDARD-GENERIC-FUNCTION, or a kind of it with the metaclass CLARA.MOP:FUNCALLABLE-STANDARD-CLASS"
                                class name))))))

(defun define-generic (name lambda-list maker combination order &optional documentation generic-function-class)
  (let ((places (precedence-places name lambda-list order))
        (program-class (the-generic-function-class generic-function-class name)))
    (check-combination name combination)
    (forget-own-methods name)
    (let ((generic (ensure-generic name lambda-list maker t program-class))
          (known (find-combination (car combination))))
      (setf (standard-generic-function-combination generic) (car combination)
            (standard-generic-function-options generic) (cdr combination)
            (standard-generic-function-order generic) places
            (standard-generic-function-documentation generic) documentation
            (standard-generic-function-methods generic)
            (remove-if-not (lambda (method) (place-p known (standard-method-qualifiers method)))
                           (standard-generic-function-methods generic)))
      (tune generic))))

(defmacro defgeneric (name lambda-list &rest options)
  (let ((methods nil) (combination nil) (order nil) (documentation nil) (classes nil) (said nil) (gfclass nil))
    (dolist (option options)
      (cond ((and (consp option) (eq (car option) :method))
             (setq methods (append methods (list `(own-method ',name (defmethod ,name ,@(cdr option)))))))
            ((and (consp option) (eq (car option) :documentation))
             (when documentation
               (wrong-program "DEFGENERIC of ~S with ~S twice" name (car option)))
             (setq documentation (a-text (cadr option) "DEFGENERIC of" name)))
            ((and (consp option) (eq (car option) 'declare)))
            ((and (consp option) (member (car option) '(:method-combination :argument-precedence-order)))
             (cond ((null (cdr option))
                    (wrong-program "DEFGENERIC of ~S: ~S names nothing" name option))
                   ((if (eq (car option) :method-combination) combination order)
                    (wrong-program "DEFGENERIC of ~S with ~S twice" name (car option))))
             (if (eq (car option) :method-combination)
                 (setq combination (cdr option))
                 (setq order (cdr option))))
            ;; The class of the generic function and the class of its methods (issue #566). A generic function
            ;; is a STANDARD-GENERIC-FUNCTION, or a kind of it with the metaclass FUNCALLABLE-STANDARD-CLASS,
            ;; whose call goes through its own COMPUTE-DISCRIMINATING-FUNCTION; DEFINE-GENERIC looks at the
            ;; name and refuses another. Every method is a STANDARD-METHOD, so another :METHOD-CLASS is refused.
            ((and (consp option) (member (car option) '(:generic-function-class :method-class)))
             (unless (and (consp (cdr option)) (symbolp (cadr option)) (null (cddr option)))
               (wrong-program "DEFGENERIC of ~S: the name of one class comes after ~S" name (car option)))
             (when (member (car option) said)
               (wrong-program "DEFGENERIC of ~S with ~S twice" name (car option)))
             (setq said (cons (car option) said))
             (if (eq (car option) :generic-function-class)
                 (setq gfclass (cadr option))
                 (push `(method-class-ok ',(cadr option) ',name) classes)))
            (t (wrong-program "DEFGENERIC with ~S, which is not here yet" option))))
    `(progn
       ,@(reverse classes)
       (define-generic ',name ',lambda-list ,(maker-form name) ',(or combination '(standard)) ',order ,documentation ',gfclass)
       ,@methods
       (function-named ',name))))

;; DEFINE-METHOD-COMBINATION in its short form, (name option value...): the
;; methods' values go to an operator, a function, a macro or a special
;; form, which is the name itself unless :OPERATOR names another.
(defun short-combination (name options)
  (let ((operator name) (identity nil) (documentation nil))
    (do ((rest options (cddr rest))) ((null rest))
      (cond ((null (cdr rest))
             (error "DEFINE-METHOD-COMBINATION of ~S: ~S has no value" name (car rest)))
            ((eq (car rest) :operator) (setq operator (cadr rest)))
            ((eq (car rest) :identity-with-one-argument) (setq identity (cadr rest)))
            ((eq (car rest) :documentation)
             (setq documentation (a-text (cadr rest) "DEFINE-METHOD-COMBINATION of" name)))
            (t
             (error "DEFINE-METHOD-COMBINATION of ~S with ~S: its short form takes :OPERATOR, :IDENTITY-WITH-ONE-ARGUMENT and :DOCUMENTATION"
                    name (car rest)))))
    (unless (and operator (symbolp operator))
      (error "DEFINE-METHOD-COMBINATION of ~S: ~S cannot be its operator, which is the name of a function, a macro or a special form"
             name operator))
    `(define-combination ',name ',operator ',identity nil nil ,documentation)))

;; A group of the long form as it is written, (name pattern... option
;; value...) or (name function option value...), taken apart: the name,
;; which methods are in it, the patterns or the name of the function, and
;; forms for the order of its methods and for whether it has to have one,
;; and the text that :DESCRIPTION wrote about it.
(defun group-parts (combination specifier)
  (let ((which nil) (rest (if (consp specifier) (cdr specifier))) (order :most-specific-first) (required nil) (good t)
        (description nil))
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
            ((eq (car rest) :description) (setq description (cadr rest)))
            (t (setq good nil))))
    (unless (and good (consp specifier) (car specifier) (symbolp (car specifier)) which
                 (or (symbolp which)
                     (every (lambda (pattern) (or (listp pattern) (eq pattern '*))) which)))
      (error "DEFINE-METHOD-COMBINATION of ~S: ~S is no group of methods, which is written (name pattern... option value...)"
             combination specifier))
    (list (car specifier) which order required description)))

;; A lambda list with NIL where a parameter begins with a form: what binds
;; like LAMBDA-LIST and evaluates nothing of a program's.
(defun bare-lambda-list (lambda-list)
  (let ((plain t) (bare nil))
    (dolist (parameter lambda-list (reverse bare))
      (cond ((member parameter '(&optional &key &aux)) (setq plain nil))
            ((member parameter lambda-list-keywords) nil))
      (setq bare (cons (if (and (not plain) (consp parameter) (consp (cdr parameter)))
                           (cons (car parameter) (cons nil (cddr parameter)))
                           parameter)
                       bare)))))

;; What DEFGENERIC wrote after the name of a method combination of the
;; long form does not fit the lambda list of the combination (issue #271).
(defun refuse-options (name generic lambda-list options)
  (wrong-program "DEFGENERIC of ~S: the method combination ~S takes ~S after its name, and not~{ ~S~}"
                 (standard-generic-function-name generic) name lambda-list options))

;; DEFINE-METHOD-COMBINATION in its long form, (name lambda-list (group...)
;; form...): the forms make the form that the methods come to, with the
;; name of each group standing for the methods that are in it, and the
;; variables of the lambda list for what DEFGENERIC wrote after the name.
;; Before the forms, (:ARGUMENTS . lambda-list) names the arguments of the
;; call for the form to use, and (:GENERIC-FUNCTION variable) the generic
;; function.
(defun long-combination (name lambda-list specifiers body)
  (let ((specs (mapcar (lambda (specifier) (group-parts name specifier)) specifiers))
        (entries nil) (variable nil) (declarations nil) (place -1) (documentation nil)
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
               (setq documentation (or documentation first)
                     body (cdr body)))
              (t (return)))))
    `(define-combination ',name nil nil ',(mapcar #'cadr specs)
       (lambda (,generic ,methods ,options)
         ;; The lambda list takes what DEFGENERIC wrote after the name. It is tried by itself first, with
         ;; nothing of the program in it, so that what it does not take is told from an error of the forms.
         (handler-case (apply (lambda ,(bare-lambda-list lambda-list) nil) ,options)
           (error () (refuse-options ',name ,generic ',lambda-list ,options)))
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
                ,options))
       ,documentation
       ',(mapcan (lambda (spec) (if (nth 4 spec) (list (cons (car spec) (nth 4 spec))))) specs))))

(defmacro define-method-combination (name &rest rest)
  (unless (and name (symbolp name))
    (error "~S cannot be the name of a method combination" name))
  (if (and rest (listp (car rest)))
      (long-combination name (car rest) (cadr rest) (cddr rest))
      (short-combination name rest)))

;; What DEFINE-METHOD-COMBINATION comes to. The combinations that the
;; language begins with keep their meaning, as its functions do.
(defun define-combination (name operator identity groups function &optional documentation descriptions)
  (when (and (system-name-p name) (not (keywordp name)))
    (error "~S is a name of the system's, and cannot be defined as a method combination" name))
  (install-combination name operator identity groups function)
  (let ((combination (get name '%method-combination)))
    (setf (method-combination-documentation combination) documentation
          (method-combination-descriptions combination) descriptions))
  name)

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
(defun qualifiers-of (method)
  (unless (standard-method-p method)
    (error "~S is not a method" method))
  (standard-method-qualifiers method))

;; FUNCTION-KEYWORDS: the keywords that the lambda list of a method names,
;; in its order, and whether it says &ALLOW-OTHER-KEYS.
(defun keywords-of (method)
  (unless (standard-method-p method)
    (error "~S is not a method" method))
  (let ((keys nil) (allow nil) (stage 0))
    (dolist (parameter (standard-method-lambda-list method))
      (cond ((eq parameter '&key) (setq stage 1))
            ((eq parameter '&allow-other-keys) (setq allow t))
            ((eq parameter '&aux) (setq stage 2))
            ((= stage 1)
             (let ((spec (if (consp parameter) (car parameter) parameter)))
               (setq keys (cons (if (consp spec) (car spec) (intern (symbol-name spec) "KEYWORD")) keys))))))
    (values (reverse keys) allow)))

(defun invalid-method-error (method control &rest arguments)
  (declare (ignore method))
  (apply #'error control arguments))

(defun method-combination-error (control &rest arguments)
  (apply #'error control arguments))

;; A slot as DEFCLASS writes it, a name or (name option value...): the
;; form that makes what is kept of it, and the forms for the functions
;; that read it and write it. An option that says one thing of the slot is
;; written once: of two, nothing would say which one counts.
;; ALLOW-MORE is true when the class is of a program's class, which can
;; take a slot option that the standard does not name (issue #565): such an
;; option and its value go into the tenth element, a plist, which SLOT-KEYS
;; puts among the keywords of the slot. For a class of STANDARD-CLASS such
;; an option is refused, as before.
(defun slot-form (slot &optional allow-more)
  (let ((name (if (consp slot) (car slot) slot)) (initargs nil) (initform nil) (function nil) (allocation :instance)
        (type t) (readers nil) (writers nil) (documentation nil) (said nil) (more nil))
    (do ((options (if (consp slot) (cdr slot)) (cddr options))) ((null options))
      (when (null (cdr options))
        (wrong-program "DEFCLASS: the slot ~S with ~S and nothing after it" name (car options)))
      (when (member (car options) '(:initform :allocation :type :documentation))
        (when (member (car options) said)
          (wrong-program "DEFCLASS: the slot ~S with ~S twice" name (car options)))
        (setq said (cons (car options) said)))
      (case (car options)
        (:initarg (setq initargs (append initargs (list (cadr options)))))
        (:initform (setq initform (cadr options)
                         function `(lambda () ,(cadr options))))
        (:allocation
         (unless (member (cadr options) '(:instance :class))
           (wrong-program "DEFCLASS: a slot is kept by each :INSTANCE or by the :CLASS, and not by ~S" (cadr options)))
         (setq allocation (cadr options)))
        (:type (setq type (cadr options)))
        (:reader (setq readers (append readers (list (cadr options)))))
        (:writer (setq writers (append writers (list (cadr options)))))
        (:accessor (setq readers (append readers (list (cadr options)))
                         writers (append writers (list (list 'setf (cadr options))))))
        (:documentation
         (setq documentation (a-text (cadr options) "DEFCLASS: the slot" name)))
        (t (if allow-more
               (setq more (append more (list `',(car options) `',(cadr options))))
               (wrong-program "DEFCLASS with the slot option ~S, which is not here yet" (car options))))))
    `(list ',name ',initargs ,function ,allocation ',initform ',type ',readers ',writers ,documentation
           (list ,@more))))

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

;; A slot as SLOT-FORM gives it, as keywords and values: the way the
;; protocol writes one, which a class of classes is given (:DIRECT-SLOTS).
(defun slot-keys (slot)
  (append (list :name (car slot) :initargs (cadr slot) :allocation (cadddr slot) :type (nth 5 slot)
                :readers (nth 6 slot) :writers (nth 7 slot))
          (if (caddr slot) (list :initform (nth 4 slot) :initfunction (caddr slot)))
          (if (nth 8 slot) (list :documentation (nth 8 slot)))
          ;; the slot options of a program's own, which the class of the class takes (issue #565)
          (nth 9 slot)))

;; (:METACLASS name) says which class the class is of, a kind of
;; STANDARD-CLASS that a program defined. Such a class is made through the
;; protocol, by CLARA.MOP:ENSURE-CLASS, and is given every other option as
;; a keyword and what the option wrote after it, a list: what it makes of
;; them is its own affair. STANDARD-CLASS itself takes none. A slot is
;; named once, an option of these three is written once, and so is a
;; keyword after :DEFAULT-INITARGS.
(defmacro defclass (name superclasses slots &rest options)
  (let ((defaults nil) (metaclass 'standard-class) (documentation nil) (more nil) (said nil) (names nil))
    (dolist (slot slots)
      (let ((slot (if (consp slot) (car slot) slot)))
        (when (member slot names)
          (wrong-program "DEFCLASS of ~S with the slot ~S twice" name slot))
        (setq names (cons slot names))))
    (dolist (option options)
      (when (and (consp option) (member (car option) '(:default-initargs :documentation :metaclass)))
        (when (member (car option) said)
          (wrong-program "DEFCLASS of ~S with ~S twice" name (car option)))
        (setq said (cons (car option) said)))
      (cond ((not (and (consp option) (symbolp (car option))))
             (wrong-program "DEFCLASS with ~S, which is no option of a class" option))
            ((eq (car option) :default-initargs)
             (do ((rest (cdr option) (cddr rest)) (keys nil (cons (car rest) keys))) ((null rest))
               (when (member (car rest) keys)
                 (wrong-program "DEFCLASS of ~S with ~S twice after :DEFAULT-INITARGS" name (car rest)))
               (setq defaults (append defaults (list `(list ,(car rest) ',(cadr rest) (lambda () ,(cadr rest))))))))
            ((eq (car option) :documentation)
             (setq documentation (list :documentation (a-text (cadr option) "DEFCLASS of" name))))
            ((eq (car option) :metaclass)
             (unless (and (consp (cdr option)) (symbolp (cadr option)) (cadr option) (null (cddr option)))
               (wrong-program "DEFCLASS with ~S: the name of one class comes after :METACLASS" option))
             (setq metaclass (cadr option)))
            (t (setq more (append more (list (car option) (cdr option)))))))
    (cond ((not (eq metaclass 'standard-class))
           `(clara.mop:ensure-class ',name :metaclass ',metaclass :direct-superclasses ',superclasses
                                    :direct-slots (mapcar #'slot-keys (list ,@(mapcar (lambda (s) (slot-form s t)) slots)))
                                    :direct-default-initargs (list ,@defaults)
                                    ,@(mapcar (lambda (one) `',one) (append documentation more))))
          (more
           (wrong-program "DEFCLASS with ~S, which STANDARD-CLASS does not take: a class of another class can, one with (:METACLASS name)"
                          (cons (car more) (cadr more))))
          (t
           `(ensure-class ',name ',superclasses
                          (list ,@(mapcar #'slot-form slots))
                          (list ,@defaults)
                          (list ,@(mapcan #'accessor-forms slots))
                          ,@(cdr documentation))))))

;; The methods that the definition of a class made for its slots go when
;; the class is defined again: the new definition makes its own.
(defun forget-accessors (class)
  (dolist (pair (class-accessors class))
    (let ((generic (car pair)))
      (setf (standard-generic-function-methods generic)
            (remove (cdr pair) (standard-generic-function-methods generic)))
      (tune generic)))
  (setf (class-accessors class) nil))

;; A class that is there and is no class of DEFCLASS's cannot be defined
;; again. A class of a program's that is defined again as one of another
;; metaclass is given it, and stays the object that it is (issue #567): the
;; metaclass of a class that DEFCLASS defines is always a metaclass, so the
;; change is always one that CHANGE-METACLASS allows.
(defun refuse-other-class (class name metaclass)
  (when (or (not (eq (class-kind class) 'standard-class))
            (member class (list (get 'standard-class '%class) (get 'standard-object '%class))))
    (error "~S is a class already, and not one that DEFCLASS defined: it cannot be defined again" name))
  (unless (eq (class-of class) metaclass)
    (change-metaclass class metaclass nil)))

;; A class gets what a definition says of it: the classes that it is a
;; kind of, its slots, each (name initargs function allocation initform
;; type readers writers text), the defaults of its keywords, and the methods
;; that read and write its slots, each (name :READER-or-:WRITER function
;; maker). AGAIN is true of a class that was defined before. All that can
;; be refused is looked at before anything changes. A class above that is
;; not defined yet has a stand-in in ABOVE, and what can only be said of
;; the class itself is looked at when it is there (MISSING-ABOVE).
(defun define-anew (new above slots defaults accessors again)
  (let ((waits (missing-above new above)))
    (dolist (super above)
      (unless (stand-in-p super)
        (check-above new super)))
    ;; the order of the classes above, which may not be there to be had,
    ;; and the names of the functions for its slots, which may be an ordinary function's
    (unless waits
      (let ((order (precedence new above)))
        (when again
          (check-meta new order))))
    (dolist (accessor accessors)
      (refuse-function (car accessor)))
    (when again
      (forget-accessors new)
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
                                 :allocation (cadddr slot) :cell cell :initform (nth 4 slot) :type (nth 5 slot)
                                 :readers (nth 6 slot) :writers (nth 7 slot) :documentation (nth 8 slot)
                                 ;; the slot options of a program's own (issue #565)
                                 :extra (nth 9 slot))))
                  slots)
          (class-direct-default-initargs new) defaults)
    ;; a class that waits for a class above it is worked out when that one is there (FRESH)
    (cond (waits (setf (class-epoch new) nil))
          (t (finalize new)
             (when (eq (class-kind new) 'standard-class)
               (begin-shared new))))
    ;; Each dependent is told that the class was defined again (issue #568). A
    ;; class with none pays one look. The first definition reaches here with
    ;; none, because a dependent is added to a class that is there already.
    (dolist (dep (class-dependents new))
      (clara.mop:update-dependent new dep))
    new))

;; The methods that read and write the slots of a class, once the class
;; is worked out.
(defun define-accessors (new accessors)
  (dolist (accessor accessors)
    (let ((method (if (eq (cadr accessor) :reader)
                      (define-method (car accessor) nil '(object) (list new)
                                     (caddr accessor) nil (cadddr accessor))
                      (define-method (car accessor) nil '(value object) (list (find-class 't) new)
                                     (caddr accessor) nil (cadddr accessor)))))
      (setf (class-accessors new)
            (cons (cons (standard-method-generic-function method) method) (class-accessors new))))))

;; The class that a name is the proper name of: the name finds the class,
;; and the class has that name. DEFCLASS defines that class again, and it
;; makes a new class when (SETF FIND-CLASS) or (SETF CLASS-NAME) took the
;; name from the class or gave the name to a different class.
(defun proper-class (name)
  (let ((class (find-class name nil)))
    (if (and class (eq (class-proper-name class) name))
        class)))

;; What DEFCLASS comes to for a class of STANDARD-CLASS.
(defun ensure-class (name superclasses slots defaults accessors &optional (documentation nil documented))
  (let* ((existing (proper-class name))
         ;; a stand-in that a class waited for is not a definition: the name
         ;; now gets its class, which takes the stand-in's place (issue #621)
         (class (if (and existing (stand-in-p existing)) nil existing))
         (above (mapcar #'class-above (or superclasses '(standard-object)))))
    (unless (and name (symbolp name))
      (error "~S cannot be the name of a class" name))
    (no-declaration name 'defclass)
    (when class
      (refuse-other-class class name (get 'standard-class '%class)))
    (let ((new (or class (make-class :proper-name name :kind 'standard-class))))
      (define-anew new above slots defaults accessors (if class t nil))
      (setf (get name '%class) new)
      (define-accessors new accessors)
      (when documented
        (setf (class-documentation new) documentation))
      new)))

;;; The readers and the writers of a condition
;;;
;;; DEFINE-CONDITION makes a method for each :READER, :WRITER and
;;; :ACCESSOR of a slot, as DEFCLASS does (issue #628). Thus a class and a
;;; type of condition can have a reader of one name, and a program can
;;; write methods of its own for that name. The conditions that are
;;; defined before this file is loaded keep their ordinary functions:
;;; the readers of the language's own conditions, TYPE-ERROR-DATUM for one.

;; A name that has an ordinary function cannot be the name of a reader
;; or a writer: DEFINE-CONDITION asks before it changes anything.
(defun refuse-accessors (names)
  (dolist (name names)
    (refuse-function name)))

;; The methods for the slots of a type of condition. ACCESSORS is what
;; ACCESSOR-FORMS makes for DEFCLASS. A type that is defined again loses
;; the methods of its definition before.
(defun define-condition-accessors (type accessors)
  (let ((class (if accessors (find-class type) (get type '%class))))
    (when class
      ;; A type that is defined again with other parents: the class that was made for it has them from
      ;; now on, and every class below it is worked out again when it is next asked for (issue #639).
      (let* ((parents (condition-parents type))
             (above (if (and (listp parents) parents) (mapcar #'find-class parents) (list (find-class 't)))))
        (unless (equal above (class-direct-superclasses class))
          (setq *epoch* (1+ *epoch*))
          (setf (class-direct-superclasses class) above)
          (finalize class)))
      (forget-accessors class)
      (define-accessors class accessors))
    type))

;;; What the language itself defines with them

;; The standard has UNBOUND-SLOT below CELL-ERROR and below no other type:
;; what it says comes from its own report, not from a control string.
(define-condition unbound-slot (cell-error)
  ((instance :initarg :instance :reader unbound-slot-instance))
  (:report (lambda (condition stream)
             (format stream "the slot ~S of ~S has no value"
                     (cell-error-name condition) (unbound-slot-instance condition)))))

(defgeneric slot-unbound (class instance name))

(defmethod slot-unbound (class instance name)
  (declare (ignore class))
  (error 'unbound-slot :name name :instance instance))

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

;; The methods of a generic function that fit some arguments, the most
;; specific first, for a program to ask. A call does not come by here.
(defgeneric compute-applicable-methods (generic arguments))

(defmethod compute-applicable-methods (generic arguments)
  (applicable (kept-by generic) arguments))

(defgeneric shared-initialize (instance names &rest initargs &key &allow-other-keys))

;; The arguments after the names are keywords and values in turn. A
;; keyword with no value after it, and something in the place of a
;; keyword that is no symbol, are a PROGRAM-ERROR, as they are for a
;; function with &KEY (CLHS 3.5.1.5 and 3.5.1.6, issue #658). Whether a
;; slot or a method takes a keyword is asked where an instance is made
;; or changed (CHECK-INITARGS), and not here.
(defun check-pairs (initargs)
  (do ((rest initargs (cddr rest))) ((null rest))
    (unless (symbolp (car rest))
      (wrong-program "SHARED-INITIALIZE takes keywords and values in turn, and ~S is no symbol" (car rest)))
    (when (null (cdr rest))
      (wrong-program "SHARED-INITIALIZE takes keywords and values in turn, and ~S has no value" (car rest)))))

(defmethod shared-initialize (instance names &rest initargs)
  (check-pairs initargs)
  (fill-slots instance names initargs))

(defgeneric initialize-instance (instance &rest initargs &key &allow-other-keys))

(defmethod initialize-instance (instance &rest initargs)
  (apply #'shared-initialize instance t initargs))

;; The keywords that the methods take which some calls come to, each of
;; them the name of a generic function and its arguments: T for any.
(defun method-keys (calls)
  (let ((keys nil))
    (dolist (call calls keys)
      (dolist (method (applicable (generic-named (car call)) (cdr call)))
        (let ((own (standard-method-keys method)))
          (cond ((eq own t) (return-from method-keys t))
                ((listp own) (setq keys (append own keys)))))))))

;; What is done with keywords, as an error says it: an instance of CLASS
;; is made, or one of another class is given that class (FROM is the class
;; that it had), or one is brought up to its class (FROM is T), or one is
;; given new values by REINITIALIZE-INSTANCE (FROM is :AGAIN, issue #311).
(defun done-with-keywords (class from verb)
  (cond ((null from) (format nil "an instance of ~S ~A made" (class-proper-name class) verb))
        ((eq from :again) (format nil "an instance of ~S ~A given new values" (class-proper-name class) verb))
        ((eq from t) (format nil "an instance of ~S ~A brought up to its class" (class-proper-name class) verb))
        (t (format nil "an instance of ~S ~A given the class ~S" (class-proper-name from) verb (class-proper-name class)))))

;; An argument that fills no slot and that no method takes is a mistake,
;; a keyword that was typed wrongly more often than not. The methods are
;; the ones that CALLS come to. The two errors are a PROGRAM-ERROR
;; (CLHS 7.1.2, issue #658).
(defun check-initargs (class initargs calls &optional from)
  (let ((more :unasked))
    (do ((rest initargs (cddr rest))) ((null rest))
      (when (null (cdr rest))
        (wrong-program "~A with keywords and values in turn, and ~S has no value"
               (done-with-keywords class from "is") (car rest)))
      (unless (or (member (car rest) (class-initargs class)) (eq (car rest) :allow-other-keys))
        (when (eq more :unasked)
          (setq more (if (getf initargs :allow-other-keys) t (method-keys calls))))
        (unless (or (eq more t) (member (car rest) more))
          (wrong-program "~A with ~S: no slot is filled by it, and no method takes it"
                 (done-with-keywords class from "cannot be") (car rest)))))))

(defun with-defaults (class initargs)
  (let ((more nil))
    (dolist (default (class-default-initargs class))
      (unless (first-supplied (list (car default)) initargs)
        (setq more (append more (list (car default) (funcall (caddr default)))))))
    (append initargs more)))

;; ALLOCATE-INSTANCE makes the instance, with its slots and nothing in
;; them. MAKE-INSTANCE asks it for an instance of a class of a class of a
;; program's, which can have a method for it; for any other class it
;; makes the instance itself, and no method is asked. Of a class that
;; DEFSTRUCT defined it makes a structure with NIL in every slot: no
;; default of a slot is worked out, and no constructor is called.
(defgeneric allocate-instance (class &rest initargs &key &allow-other-keys))

(defmethod allocate-instance ((class class) &rest initargs)
  (declare (ignore initargs))
  (cond ((eq (class-kind class) 'standard-class)
         (allocate (fresh class)))
        ((eq (class-kind class) 'structure-class)
         (empty-structure (class-proper-name class)))
        (t
         (error "ALLOCATE-INSTANCE makes an instance of a class that DEFCLASS or DEFSTRUCT defined, and ~S is not one"
                (class-proper-name class)))))

;; What MAKE-INSTANCE does with a class.
(defun make (class initargs)
  (let ((class (fresh class)))
    (unless (eq (class-kind class) 'standard-class)
      (error "MAKE-INSTANCE makes an instance of a class that DEFCLASS defined, and ~S is not one"
             (class-proper-name class)))
    (let* ((asked (class-metaclass class))
           (initargs (with-defaults class initargs))
           (instance (if asked
                         (apply #'allocate-instance class initargs)
                         (allocate class)))
           (calls (list (list 'initialize-instance instance) (list 'shared-initialize instance t))))
      (check-initargs class initargs (if asked (cons (list 'allocate-instance class) calls) calls))
      (let ((*made* instance))
        (apply #'initialize-instance instance initargs))
      instance)))

;; MAKE-INSTANCE is a generic function with two methods, one for every
;; class and one for a name. The function that it is looks before it
;; hands the arguments on: while those two are all its methods, what they
;; would do is known, and it does that itself. A program that writes a
;; method for it, for its class of classes, has every call go the way of
;; any generic function from then on.
(defgeneric make-instance (class &rest initargs &key &allow-other-keys))

(defmethod make-instance ((class class) &rest initargs)
  (make class initargs))

(defmethod make-instance ((class symbol) &rest initargs)
  (apply #'make-instance (find-class class) initargs))

(let ((generic (generic-named 'make-instance)))
  (flet ((make-instance (class &rest initargs)
           (cond ((cddr (standard-generic-function-methods generic))
                  (dispatch generic (cons class initargs)))
                 ((symbolp class) (make (find-class class) initargs))
                 ((class-p class) (make class initargs))
                 (t (dispatch generic (cons class initargs))))))
    (setf (standard-generic-function-function generic) (carry (function make-instance) generic))
    (install-function 'make-instance (standard-generic-function-function generic))))

(defgeneric reinitialize-instance (instance &rest initargs &key &allow-other-keys))

(defmethod reinitialize-instance (instance &rest initargs)
  (check-initargs (class-now instance) initargs
                  (list (list 'reinitialize-instance instance) (list 'shared-initialize instance nil))
                  :again)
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
(defgeneric update-instance-for-different-class (previous current &rest initargs &key &allow-other-keys))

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

;; CHANGE-CLASS of a class itself, to another metaclass (issue #567). The
;; class stays the object that it is: its instances, the classes below it
;; and the methods for it all hold that same object, so they go on with it.
;; What changes is the class of the class. The instance beside the class,
;; which holds the slots that the metaclass gives a class of its own, is
;; made anew for the other metaclass, and a slot that both metaclasses have
;; keeps its value. A class of STANDARD-CLASS has no such instance. The
;; other class has to be a metaclass, since an instance of it is a class,
;; as the class is one; this keeps the two refusals of #299 (the instances
;; of a class do not become classes, and do not stop being classes). It
;; does not call UPDATE-INSTANCE-FOR-DIFFERENT-CLASS: a class's instance
;; beside it is itself a class of a metaclass, and the default method would
;; call SHARED-INITIALIZE on it, which the class's own SHARED-INITIALIZE
;; :AFTER would take for a class and fail on (a decision for the report).
(defun change-metaclass (class to initargs)
  (declare (ignore initargs))
  (let ((to (fresh to)))
    (unless (eq (class-of class) to)
      (unless (class-meta to)
        (error "CHANGE-CLASS cannot make ~S a class of ~S: an instance of ~S is no class, and ~S is one"
               (class-proper-name class) (class-proper-name to) (class-proper-name to) (class-proper-name class)))
      (let* ((old-self (class-self class))
             (old-layout (if old-self (standard-object-layout old-self) #()))
             (old-values (if old-self (standard-object-slots old-self) #()))
             (plain (eq to (get 'standard-class '%class)))
             (layout (if plain #() (class-layout to)))
             (slots (make-array (length layout) :initial-element *unbound*))
             (effective (if plain nil (class-slots to))))
        ;; a slot that both metaclasses have keeps its value; a slot that is
        ;; new to the class begins as the other metaclass says one begins
        (dotimes (index (length layout))
          (let* ((name (svref layout index)) (place (index-of old-layout name)))
            (if place
                (setf (svref slots index) (svref old-values place))
                (let ((slot (find name effective :key #'slot-name)))
                  (when (and slot (slot-initfunction slot))
                    (setf (svref slots index) (funcall (slot-initfunction slot))))))))
        (setf (class-metaclass class) (if plain nil to)
              (class-self class) (if plain nil (make-standard-object :class to :layout layout :slots slots)))))
    class))

;; CHANGE-CLASS for an instance of a class that DEFCLASS defined and such
;; a class. The instance gets the slots that the class gives its
;; instances for themselves: one that it had under that name keeps its
;; value, or stays without one, also when its instances had that slot
;; between them; and the others are new. Its own slots that the class has
;; not are dropped. Then UPDATE-INSTANCE-FOR-DIFFERENT-CLASS is called
;; with the instance as it was and as it is, and the instance has its
;; class when that call comes back: when it is left in another way, by an
;; error for one, a keyword that nothing takes among them, the instance
;; is put back as it was. A class of a program's gets another metaclass a
;; way of its own (CHANGE-METACLASS, issue #567).
(defun change (instance class initargs)
  (when (class-p instance)
    (return-from change (change-metaclass instance class initargs)))
  (unless (standard-object-p instance)
    (error "CHANGE-CLASS gives another class to an instance of a class that DEFCLASS defined, and ~S is not one"
           instance))
  (when (class-meta (fresh class))
    (error "CHANGE-CLASS cannot make a class of ~S: an instance of ~S is a class, and is made as one"
           instance (class-proper-name class)))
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

(defgeneric change-class (instance class &rest initargs &key &allow-other-keys))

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
(defgeneric update-instance-for-redefined-class (instance added discarded property-list &rest initargs
                                                 &key &allow-other-keys))

(defmethod update-instance-for-redefined-class ((instance standard-object) added discarded property-list &rest initargs)
  (check-initargs (class-now instance) initargs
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

;;; Classes of classes
;;;
;;; A class is an instance of a class too: of STANDARD-CLASS when DEFCLASS
;;; says nothing else. A program can define a kind of STANDARD-CLASS, with
;;; slots of its own, and name it after :METACLASS in the definition of a
;;; class, which is then an instance of it:
;;;
;;;     (defclass counted (standard-class) ((made :initform 0)))
;;;     (defclass thing () () (:metaclass counted))
;;;
;;; What the object system does for such a class it does by calling the
;;; generic functions of the metaobject protocol, for which the program
;;; can write methods on its class of classes: which classes it can be a
;;; kind of (VALIDATE-SUPERCLASS), how it is worked out
;;; (FINALIZE-INHERITANCE, and the four that it calls), how an instance of
;;; it is made (MAKE-INSTANCE, ALLOCATE-INSTANCE), and how a slot of such
;;; an instance is read, written, asked about and emptied (the four whose
;;; names end in -USING-CLASS). The methods here, for STANDARD-CLASS, do
;;; what the rest of this file does.
;;;
;;; A class of STANDARD-CLASS itself is never taken by those generic
;;; functions: a program may not write methods for the system's own
;;; classes alone, so nothing is lost, and such a class is as fast as it
;;; was. A class is worked out again whenever some class was defined again
;;; since it was last looked at (*EPOCH*), so the methods for that run more
;;; often than once.
;;;
;;; A class is made by MAKE-INSTANCE as every instance is, from keywords:
;;; :NAME, :DIRECT-SUPERCLASSES (classes, or their names), :DIRECT-SLOTS
;;; and :DIRECT-DEFAULT-INITARGS. A slot is written as keywords and values
;;; in turn, :NAME and the name, and of :INITARGS, :INITFORM,
;;; :INITFUNCTION, :ALLOCATION, :TYPE, :READERS and :WRITERS what applies;
;;; a default as (keyword form function). SHARED-INITIALIZE has a method
;;; that comes after the others and defines the class from them, and
;;; REINITIALIZE-INSTANCE defines it again from the ones that it is given.
;;; CLARA.MOP:ENSURE-CLASS is what DEFCLASS comes to: it finds the class of
;;; a name, makes it or defines it again, and gives the name the class.

(defun class-named (designator)
  (if (class-p designator) designator (find-class designator)))

;; Whether CLASS can be defined as a kind of SUPERCLASS, which is asked
;; when either is a class of a class of a program's. Two classes of one
;; class can; for any other two a method has to say so.
(defgeneric clara.mop:validate-superclass (class superclass))

(defmethod clara.mop:validate-superclass ((class class) (superclass class))
  (or (eq superclass (find-class 't))
      (eq (class-of class) (class-of superclass))))

;; A funcallable class of a program's own may be a kind of STANDARD-GENERIC-FUNCTION or
;; FUNCALLABLE-STANDARD-OBJECT, and of another funcallable class (issue #566).
(defmethod clara.mop:validate-superclass ((class clara.mop:funcallable-standard-class) (superclass class))
  t)

;; A slot as the protocol writes it, as the list that DEFINE-ANEW takes. A
;; slot that a class keeps is taken as well, for what it says. EXTRA-OK is
;; the keywords that a slot of a program's kind takes besides the standard
;; ones, the initargs of the class of such a slot (issue #565): any other
;; keyword is refused, as before.
(defun slot-as-list (slot &optional extra-ok)
  (cond ((slot-p slot)
         (list (slot-name slot) (slot-initargs slot) (slot-initfunction slot) (slot-allocation slot)
               (slot-initform slot) (slot-type slot) (slot-readers slot) (slot-writers slot)
               (slot-documentation slot) (slot-extra slot)))
        (t
         (unless (and (listp slot) (evenp (length slot)) (getf slot :name) (symbolp (getf slot :name)))
           (error "~S is no slot of a class: keywords and values in turn are, :NAME and the name of the slot among them" slot))
         (let ((extra nil))
           (do ((rest slot (cddr rest))) ((null rest))
             (unless (member (car rest) '(:name :initargs :initform :initfunction :allocation :type :readers :writers
                                          :documentation))
               ;; A slot option of a program's own goes to the slot as a keyword, for a slot of a
               ;; program's kind whose class takes it; any other is refused (issue #565).
               (if (member (car rest) extra-ok)
                   (setq extra (append extra (list (car rest) (cadr rest))))
                   (error "a slot of a class with ~S, which is not here yet" (car rest)))))
           (let ((allocation (getf slot :allocation :instance)) (function (getf slot :initfunction)))
             (unless (member allocation '(:instance :class))
               (error "a slot is kept by each :INSTANCE or by the :CLASS, and not by ~S" allocation))
             (unless (or (null function) (functionp function))
               (error "the :INITFUNCTION of the slot ~S is ~S, which is no function" (getf slot :name) function))
             (list (getf slot :name) (getf slot :initargs) function allocation
                   (getf slot :initform) (getf slot :type t) (getf slot :readers) (getf slot :writers)
                   (a-text (getf slot :documentation) "the slot" (getf slot :name)) extra))))))

(defun a-default (default)
  (unless (and (consp default) (consp (cdr default)) (functionp (caddr default)))
    (error "~S is no default of a keyword: (keyword form function) is one" default))
  default)

;; The function that a generic function of some name is (MAKER-FORM), for
;; a name that is only known when the program runs.
(defun maker-for (name)
  (lambda (generic)
    (funcall (eval (maker-form name)) generic)))

;; The methods that read and write some slots, as DEFINE-ACCESSORS takes
;; them.
(defun accessors-for (slots)
  (let ((result nil))
    (dolist (slot slots (reverse result))
      (let ((name (car slot)))
        (dolist (reader (nth 6 slot))
          (setq result (cons (list reader :reader (lambda (object) (slot-value object name)) (maker-for reader))
                             result)))
        (dolist (writer (nth 7 slot))
          (setq result (cons (list writer :writer (lambda (value object) (set-slot-value object name value))
                                   (maker-for writer))
                             result)))))))

;; A class is defined from the keywords that it was made with, and
;; defined again from the ones that REINITIALIZE-INSTANCE was given: a
;; part that those do not name stays as it is.
(defmethod shared-initialize :after ((class standard-class) names &rest initargs
                                     &key (name nil named) (direct-superclasses nil above-p)
                                          (direct-slots nil slots-p) (direct-default-initargs nil defaults-p)
                                          (documentation nil documented))
  (declare (ignore names initargs))
  (let ((again (if (class-direct-superclasses class) t nil)))
    (when documented
      (setf (class-documentation class) (a-text documentation "the class" (if named name (class-proper-name class)))))
    (when named
      (unless (symbolp name)
        (error "~S cannot be the name of a class" name))
      (setf (class-proper-name class) name))
    (when (or (not again) above-p slots-p defaults-p)
      (let* ((above (or (if (or above-p (not again))
                            ;; a superclass with no definition yet gets a stand-in, so a
                            ;; class with :METACLASS can wait too (issue #621)
                            (mapcar #'class-above direct-superclasses)
                            (class-direct-superclasses class))
                        (list (find-class 'standard-object))))
             (slots (let ((extra-ok (slot-option-keys class)))
                      (mapcar (lambda (one) (slot-as-list one extra-ok))
                              (if (or slots-p (not again)) direct-slots (class-direct-slots class)))))
             (defaults (if (or defaults-p (not again))
                           (mapcar #'a-default direct-default-initargs)
                           (class-direct-default-initargs class)))
             (accessors (accessors-for slots)))
        (define-anew class above slots defaults accessors again)
        (define-accessors class accessors)))))

;; The class that a class is to be of: a kind of STANDARD-CLASS.
(defun metaclass-named (designator name)
  (let ((class (fresh (class-named designator))))
    (unless (class-meta class)
      (error "~S cannot be the class of the class ~S: it is no kind of STANDARD-CLASS" (class-proper-name class) name))
    class))

(defun without-metaclass (keys)
  (let ((result nil))
    (do ((rest keys (cddr rest))) ((null rest) (reverse result))
      (unless (eq (car rest) :metaclass)
        (setq result (cons (cadr rest) (cons (car rest) result)))))))

;; The class of a name, made or defined again from keywords, the ones
;; that a class takes and :METACLASS, the class that it is of or the name
;; of that one. ENSURE-CLASS-USING-CLASS is given the class that the name
;; has, or NIL, and does the work.
(defgeneric clara.mop:ensure-class-using-class (class name &rest keys &key &allow-other-keys))

(defmethod clara.mop:ensure-class-using-class ((class null) name &rest keys &key (metaclass 'standard-class) &allow-other-keys)
  (let ((new (apply #'make-instance (metaclass-named metaclass name) :name name (without-metaclass keys))))
    (unless (class-p new)
      (error "~S was to be made a class, and MAKE-INSTANCE gave ~S" name new))
    (setf (get name '%class) new)
    new))

(defmethod clara.mop:ensure-class-using-class ((class class) name &rest keys &key (metaclass 'standard-class) &allow-other-keys)
  (refuse-other-class class name (metaclass-named metaclass name))
  (apply #'reinitialize-instance class (without-metaclass keys))
  (setf (get name '%class) class)
  class)

(defun clara.mop:ensure-class (name &rest keys)
  (unless (and name (symbolp name))
    (error "~S cannot be the name of a class" name))
  ;; a stand-in that a class waited for is not the class of the name: the
  ;; name gets a new class, which takes the stand-in's place (issue #621)
  (let ((existing (proper-class name)))
    (apply #'clara.mop:ensure-class-using-class
           (if (and existing (stand-in-p existing)) nil existing) name keys)))

;; What a class keeps is worked out: FINALIZE comes here for a class of a
;; class of a program's, and a program can come here for any class. The
;; three parts are generic functions of their own, and what a method of
;; one gives has to be what the class can keep.
(defgeneric clara.mop:finalize-inheritance (class))

(defun given-by (name class value test)
  (unless (and (listp value) (every test value))
    (error "~A gave ~S for the class ~S, which it cannot keep" name value (class-proper-name class)))
  value)

(defmethod clara.mop:finalize-inheritance ((class standard-class))
  (cond ((class-metaclass class)
         (refuse-waiting class)
         (let ((above (given-by 'clara.mop:compute-class-precedence-list class
                                (clara.mop:compute-class-precedence-list class) #'class-p)))
           (unless (eq (car above) class)
             (error "~A gave ~S for the class ~S, which does not begin with the class"
                    'clara.mop:compute-class-precedence-list above (class-proper-name class)))
           (setf (class-precedence-list class) above))
         (settle class
                 (given-by 'clara.mop:compute-slots class (clara.mop:compute-slots class) #'slot-p)
                 (mapcar #'a-default
                         (given-by 'clara.mop:compute-default-initargs class
                                   (clara.mop:compute-default-initargs class) #'consp)))
         (setf (class-epoch class) *epoch*))
        (t (finalize class)))
  nil)

;; The class and the classes above it, the most specific first.
(defgeneric clara.mop:compute-class-precedence-list (class))

(defmethod clara.mop:compute-class-precedence-list ((class standard-class))
  (precedence class (class-direct-superclasses class)))

;; The slots of an instance, each put together by
;; COMPUTE-EFFECTIVE-SLOT-DEFINITION from the slots of one name that the
;; class and the classes above it define, the most specific first.
(defgeneric clara.mop:compute-slots (class))

(defmethod clara.mop:compute-slots ((class standard-class))
  (mapcar (lambda (group)
            (clara.mop:compute-effective-slot-definition class (car group) (copy-list (cdr group))))
          (slots-by-name class)))

(defgeneric clara.mop:compute-effective-slot-definition (class name direct-slots))

(defmethod clara.mop:compute-effective-slot-definition ((class standard-class) name direct-slots)
  (unless (and (consp direct-slots) (every #'slot-p direct-slots))
    (error "~A puts together the slots that classes define under the name ~S, and was given ~S"
           'clara.mop:compute-effective-slot-definition name direct-slots))
  (merged-slot direct-slots))

;; The defaults of the keywords: (keyword form function) for each.
(defgeneric clara.mop:compute-default-initargs (class))

(defmethod clara.mop:compute-default-initargs ((class standard-class))
  (merged-defaults class))

;; A slot of an instance is read, written, asked about and emptied. The
;; slot is what the class keeps of it, one of CLARA.MOP:CLASS-SLOTS.
(defun holder-of (object)
  (or (holder object)
      (error "~S has no slots" object)))

(defgeneric clara.mop:slot-value-using-class (class object slot))

(defmethod clara.mop:slot-value-using-class ((class standard-class) object slot)
  (read-slot class (holder-of object) object (slot-name (a-slot slot))))

(defgeneric (setf clara.mop:slot-value-using-class) (value class object slot))

(defmethod (setf clara.mop:slot-value-using-class) (value (class standard-class) object slot)
  (write-slot class (holder-of object) object (slot-name (a-slot slot)) value))

(defgeneric clara.mop:slot-boundp-using-class (class object slot))

(defmethod clara.mop:slot-boundp-using-class ((class standard-class) object slot)
  (bound-slot-p class (holder-of object) object (slot-name (a-slot slot))))

(defgeneric clara.mop:slot-makunbound-using-class (class object slot))

(defmethod clara.mop:slot-makunbound-using-class ((class standard-class) object slot)
  (unbind-slot class (holder-of object) object (slot-name (a-slot slot))))

;; Every class here is worked out when it is defined, and again when it
;; is next looked at after another was defined again: all but a class that
;; waits for a class above it, one that is not defined yet.
(defun clara.mop:class-finalized-p (class)
  (let ((class (any-class class)))
    (if (or (stand-in-p class) (missing-above class (class-direct-superclasses class))) nil t)))

;; An instance of the class that nothing filled, the same one each time.
(defun clara.mop:class-prototype (class)
  (let ((class (a-class class)))
    (or (class-prototype class)
        (setf (class-prototype class) (allocate-instance class)))))

;;; Classes of slots (issue #565)
;;;
;;; A slot is of a kind too, as a class is. A slot of the standard's kind
;;; is the structure SLOT of this file, and costs what it costs: the class
;;; table has SLOT of no class, and a program never makes one. A program
;;; that wants slots of its own kind defines a kind of
;;; STANDARD-DIRECT-SLOT-DEFINITION or STANDARD-EFFECTIVE-SLOT-DEFINITION,
;;; with slots of its own, and names it from a method of
;;; DIRECT-SLOT-DEFINITION-CLASS or EFFECTIVE-SLOT-DEFINITION-CLASS for its
;;; class of classes. A slot option that the standard does not name then
;;; goes to such a slot as a keyword (SLOT-AS-LIST), and the slot gets an
;;; instance of that class beside it (SLOT-SELF), which holds the slot as
;;; the program's class keeps it, made when a program first asks for the
;;; slot. The readers look at both: the structure for the standard's kind,
;;; the instance for a program's (SLOT-FIELD).
;;;
;;; The classes are as the book has them, but with the slots of
;;; STANDARD-SLOT-DEFINITION on both subclasses, and not split between the
;;; direct and the effective.
(defclass clara.mop:slot-definition () ())
(defclass clara.mop:standard-slot-definition (clara.mop:slot-definition)
  ((name :initarg :name :initform nil)
   (initargs :initarg :initargs :initform nil)
   (initform :initarg :initform :initform nil)
   (initfunction :initarg :initfunction :initform nil)
   (allocation :initarg :allocation :initform :instance)
   (type :initarg :type :initform t)
   (readers :initarg :readers :initform nil)
   (writers :initarg :writers :initform nil)
   (documentation :initarg :documentation :initform nil)
   (location :initform nil)))
(defclass clara.mop:direct-slot-definition (clara.mop:slot-definition) ())
(defclass clara.mop:effective-slot-definition (clara.mop:slot-definition) ())
(defclass clara.mop:standard-direct-slot-definition
    (clara.mop:standard-slot-definition clara.mop:direct-slot-definition) ())
(defclass clara.mop:standard-effective-slot-definition
    (clara.mop:standard-slot-definition clara.mop:effective-slot-definition) ())

;; The class that a direct slot of an instance of CLASS is of, and the one
;; that an effective slot is of: STANDARD-DIRECT-SLOT-DEFINITION and
;; STANDARD-EFFECTIVE-SLOT-DEFINITION, unless a method for the class of
;; classes says another.
(defgeneric clara.mop:direct-slot-definition-class (class &rest initargs))

(defmethod clara.mop:direct-slot-definition-class ((class standard-class) &rest initargs)
  (declare (ignore initargs))
  (find-class 'clara.mop:standard-direct-slot-definition))

(defgeneric clara.mop:effective-slot-definition-class (class &rest initargs))

(defmethod clara.mop:effective-slot-definition-class ((class standard-class) &rest initargs)
  (declare (ignore initargs))
  (find-class 'clara.mop:standard-effective-slot-definition))

;; The keywords that a slot of CLASS takes besides the standard ones, the
;; initargs of the class that DIRECT-SLOT-DEFINITION-CLASS gives. A class
;; whose slots are of the standard's kind takes none, and a slot of it that
;; names a keyword of a program's own is refused as before (issue #565).
(defun slot-option-keys (class)
  (let ((slotd (clara.mop:direct-slot-definition-class class)))
    (unless (eq slotd (find-class 'clara.mop:standard-direct-slot-definition))
      (class-initargs (fresh slotd)))))

;; The slot as a program's class keeps it, an instance of that class made
;; from the slot and kept in it. A slot of the standard's kind, and a slot
;; of a class whose class of classes names the standard's kind, has none
;; and is the structure it is (issue #565).
(defun make-slot-definition (slotd slot)
  (let ((instance (apply #'make-instance slotd
                         :name (slot-name slot) :initargs (copy-list (slot-initargs slot))
                         :allocation (slot-allocation slot) :type (slot-type slot)
                         :readers (copy-list (slot-readers slot)) :writers (copy-list (slot-writers slot))
                         (append
                          (if (slot-initfunction slot)
                              (list :initform (slot-initform slot) :initfunction (slot-initfunction slot)))
                          (if (slot-documentation slot) (list :documentation (slot-documentation slot)))
                          (slot-extra slot)))))
    ;; the place that SETTLE worked out, which an effective slot has and a direct one does not
    (setf (slot-value instance 'location) (slot-location slot))
    (setf (slot-self slot) instance)))

(defun slot-definition-of (class slot direct-p)
  (or (slot-self slot)
      (if (null (class-metaclass class))
          slot
          (let ((slotd (if direct-p
                           (clara.mop:direct-slot-definition-class class)
                           (clara.mop:effective-slot-definition-class class))))
            (if (eq slotd (find-class (if direct-p 'clara.mop:standard-direct-slot-definition
                                          'clara.mop:standard-effective-slot-definition)))
                slot
                (make-slot-definition slotd slot))))))

;; A slot of a class, whichever kind it is of, for a reader to look at:
;; the structure SLOT, or an instance of a program's class of slots.
(defun slot-definition-instance-p (object)
  (and (standard-object-p object)
       (subclass-p (standard-object-class object) (find-class 'clara.mop:slot-definition))))

;; A field of a slot, read from the structure for a slot of the standard's
;; kind, and from the instance's own slot for a slot of a program's kind
;; (issue #565).
(defun slot-field (slot reader instance-slot)
  (let ((s (a-slot slot)))
    (if (slot-p s) (funcall reader s) (slot-value s instance-slot))))

;; STANDARD-INSTANCE-ACCESS reads the value of a slot of an instance by its
;; place, the one that SLOT-DEFINITION-LOCATION gives for an :INSTANCE slot.
;; It is the fast, low way: it does not bring the instance up to its class,
;; and it gives back the marker of a slot with no value as it is.
(defun clara.mop:standard-instance-access (instance location)
  (svref (standard-object-slots instance) location))

(defun (setf clara.mop:standard-instance-access) (value instance location)
  (setf (svref (standard-object-slots instance) location) value))

;;; Texts
;;;
;;; (documentation object kind) is the text that a definition wrote about
;;; what it defined, or NIL, and SETF of it writes one. The object is the
;;; thing itself, and the kind is T then; or it is a name, and the kind
;;; says which of the things of that name is meant: FUNCTION, VARIABLE,
;;; TYPE, STRUCTURE, SETF, COMPILER-MACRO or METHOD-COMBINATION. Both are
;;; generic functions with one method each, which a program can write
;;; more of. A function that is no generic function has its text where
;;; it was written, at the head of its body, until it is given another.
;;; A compiled function has no body left to read: the compiler keeps the
;;; text with its code (lisp/compiler.lisp), and a kernel compiles
;;; whatever is typed or loaded.
(defun function-text (function)
  (let ((generic (generic-of function)))
    (if generic
        (standard-generic-function-documentation generic)
        (multiple-value-bind (text written) (gethash function *texts*)
          (if written
              text
              (let ((form (function-lambda-expression function)))
                (if (and (consp form) (eq (car form) 'lambda))
                    (body-text (cddr form))
                    #+clara (cl::%compiled-text function))))))))

(defun set-function-text (function text)
  (let ((generic (generic-of function)))
    (if generic
        (setf (standard-generic-function-documentation generic) text)
        (setf (gethash function *texts*) text))))

;; A name that a function can have: a symbol or (SETF symbol).
(defun function-name-p (object)
  (or (symbolp object)
      (and (consp object) (eq (car object) 'setf) (consp (cdr object))
           (symbolp (cadr object)) (null (cddr object)))))

;; The function that a name has, or the one that expands it as a macro:
;; NIL for a name without either, and for a special form.
(defun function-called (name)
  (cond ((and (symbolp name) (macro-function name)))
        ((fboundp name)
         (let ((function (ignore-errors (function-named name))))
           (if (functionp function) function)))))

;; Is the name a macro that DEFMACRO made in a form that the evaluator
;; walked? MACRO-FUNCTION gives a new function for such a macro each time
;; (lisp/boot.lisp), so the text is kept under the name. DEFMACRO says the
;; text of each definition, also that there is none (CL::%DEFINED-TEXT).
(defun walked-macro-p (name)
  #+clara (and (symbolp name)
               (let ((macro (cl::%macro-in name nil)))
                 (and macro (cl::%expands macro) (not (cl::%expander macro)))))
  #-clara (progn name nil))

;; The class whose text a name has as a type or as a structure. As a
;; structure only the class of one counts.
(defun class-as (name kind)
  (let ((class (find-class name nil)))
    (if (and class (or (eq kind 'type) (eq (class-kind class) 'structure-class)))
        class)))

;; Where the text of an object as a kind of thing is kept: the object
;; that holds it and the function that reads it there, or a key of *TEXTS*,
;; or nothing, when there is no such thing to say a text of.
(defun text-place (object kind)
  (cond ((slot-p object) (if (eq kind 't) (values object 'slot-documentation)))
        ((standard-method-p object) (if (eq kind 't) (values object 'standard-method-documentation)))
        ((method-combination-p object)
         (if (member kind '(t method-combination)) (values object 'method-combination-documentation)))
        ((class-p object) (if (member kind '(t type)) (values object 'class-documentation)))
        ((functionp object) (if (member kind '(t function)) (values object 'function-text)))
        ((packagep object) (if (eq kind 't) object))
        ((not (function-name-p object)) nil)
        ((eq kind 'function)
         (if (walked-macro-p object)
             (cons 'macro object)
             (let ((function (function-called object)))
               (if function (values function 'function-text) (cons kind object)))))
        ((eq kind 'compiler-macro) (cons kind object))
        ((not (symbolp object)) nil)
        ((eq kind 'method-combination)
         (let ((combination (get object '%method-combination)))
           (if combination (values combination 'method-combination-documentation))))
        ((member kind '(type structure))
         (let ((class (class-as object kind)))
           (if class (values class 'class-documentation) (cons kind object))))
        ((member kind '(variable setf)) (cons kind object))))

(defgeneric documentation (object kind))

(defmethod documentation (object kind)
  (multiple-value-bind (place reader) (text-place object kind)
    (cond (reader (funcall reader place))
          (place (values (gethash place *texts*))))))

(defgeneric (setf documentation) (text object kind))

(defmethod (setf documentation) (text object kind)
  (unless (or (null text) (stringp text))
    (error "the documentation of ~S is to be ~S: a text can be, or NIL for none" object text))
  (multiple-value-bind (place reader) (text-place object kind)
    (case reader
      (slot-documentation (setf (slot-documentation place) text))
      (standard-method-documentation (setf (standard-method-documentation place) text))
      (method-combination-documentation (setf (method-combination-documentation place) text))
      (class-documentation (setf (class-documentation place) text))
      (function-text (set-function-text place text))
      (t (when place
           (keep-text place text)))))
  text)

;;; Asking
;;;
;;; What a class, a generic function, a method and a slot are made of, for
;;; a program to ask: the readers of the metaobject protocol, under the
;;; names that it has for them and in a package of their own, CLARA.MOP,
;;; as SBCL has them in SB-MOP. They are functions over what this file
;;; keeps, and a list that one of them gives is the caller's own, to sort
;;; or to take apart. These are no generic functions: a class of classes
;;; has its say in what a class keeps ("Classes of classes", above), and
;;; not in how it is asked.
;;;
;;; A class is asked as it is now, whatever was defined again since it was
;;; last looked at. What a method is for is a class, or the list (EQL
;;; object) for a parameter that is for one particular object. A slot is
;;; what a class keeps of one: the ones of a class's own definition
;;; (CLASS-DIRECT-SLOTS) say which functions read and write them, and the
;;; ones that an instance has (CLASS-SLOTS), put together from the class
;;; and the classes above it, do not.

(defun a-class (object)
  (if (class-p object)
      (fresh object)
      (error "~S is not a class" object)))

;; What a definition itself said of a class is there to be asked while the
;; class waits for a class above it.
(defun any-class (object)
  (if (class-p object)
      object
      (error "~S is not a class" object)))

;; A slot of a class, whichever kind it is of: the structure SLOT of a
;; slot of the standard's kind, or an instance of a program's class of
;; slots (issue #565).
(defun a-slot (object)
  (cond ((slot-p object) object)
        ((slot-definition-instance-p object) object)
        (t (error "~S is not a slot of a class" object))))

(defun a-method (object)
  (if (standard-method-p object)
      object
      (error "~S is not a method" object)))

(defun clara.mop:class-direct-superclasses (class)
  (copy-list (class-direct-superclasses (any-class class))))

(defun clara.mop:class-precedence-list (class)
  (copy-list (class-precedence-list (a-class class))))

;; A structure's type and a type of condition keep no slot objects: they
;; are made when a program asks (issue #300). The slots of an instance are
;; the type's own and the ones of the types above it; the ones that the
;; type names itself are those that no type above it already has. Each made
;; slot carries its name, the allocation :INSTANCE, and (for an effective
;; one) its place among the instance's slots.
(defun plain-effective-names (class)
  (let ((name (class-proper-name class)))
    (if (eq (plain-kind class) 'structure)
        (cdr (structure-slots name))
        (condition-type-slots name))))

(defun plain-above-names (class)
  (let ((name (class-proper-name class)))
    (if (eq (plain-kind class) 'structure)
        (let ((parent (structure-parent name)))
          (if parent (cdr (structure-slots parent))))
        (let ((names nil))
          (dolist (parent (condition-parents name) names)
            (setq names (append names (condition-type-slots parent))))))))

(defun plain-slots (class)
  (let ((index -1))
    (mapcar (lambda (name) (make-slot :name name :allocation :instance :location (incf index)))
            (plain-effective-names class))))

(defun plain-direct-slots (class)
  (let ((above (plain-above-names class)))
    (mapcan (lambda (name)
              (if (member name above) nil (list (make-slot :name name :allocation :instance))))
            (plain-effective-names class))))

;; The slots of a class, each as the class's kind of slot keeps it: the
;; structure for the standard's kind, an instance for a program's (issue
;; #565). A class whose class of classes names no kind of its own gives
;; the structures, as before.
(defun clara.mop:class-direct-slots (class)
  (let ((class (any-class class)))
    (if (plain-kind class)
        (plain-direct-slots class)
        (mapcar (lambda (slot) (slot-definition-of class slot t)) (class-direct-slots class)))))

(defun clara.mop:class-slots (class)
  (let ((class (any-class class)))
    (if (plain-kind class)
        (plain-slots class)
        (let ((class (fresh class)))
          (mapcar (lambda (slot) (slot-definition-of class slot nil)) (class-slots class))))))

;; The default of a keyword is (keyword form function): the form as it was
;; written, and a function of no arguments that evaluates it.
(defun clara.mop:class-direct-default-initargs (class)
  (mapcar #'copy-list (class-direct-default-initargs (any-class class))))

(defun clara.mop:class-default-initargs (class)
  (mapcar #'copy-list (class-default-initargs (a-class class))))

(defun clara.mop:slot-definition-name (slot)
  (slot-field slot #'slot-name 'name))

(defun clara.mop:slot-definition-initargs (slot)
  (copy-list (slot-field slot #'slot-initargs 'initargs)))

(defun clara.mop:slot-definition-initform (slot)
  (slot-field slot #'slot-initform 'initform))

(defun clara.mop:slot-definition-initfunction (slot)
  (slot-field slot #'slot-initfunction 'initfunction))

(defun clara.mop:slot-definition-allocation (slot)
  (slot-field slot #'slot-allocation 'allocation))

(defun clara.mop:slot-definition-type (slot)
  (slot-field slot #'slot-type 'type))

(defun clara.mop:slot-definition-readers (slot)
  (copy-list (slot-field slot #'slot-readers 'readers)))

(defun clara.mop:slot-definition-writers (slot)
  (copy-list (slot-field slot #'slot-writers 'writers)))

;; Where the value of a slot that an instance has is kept: a place among
;; the instance's own slots for an :INSTANCE one, counted from zero, and
;; the shared cons for a :CLASS one. A slot of a class's own definition
;; (CLASS-DIRECT-SLOTS) has no place, so this is NIL for it (issue #300).
(defun clara.mop:slot-definition-location (slot)
  (slot-field slot #'slot-location 'location))

(defun clara.mop:generic-function-name (generic)
  (standard-generic-function-name (kept-by generic)))

(defun clara.mop:generic-function-lambda-list (generic)
  (copy-list (standard-generic-function-lambda-list (kept-by generic))))

;; The methods in the order in which they were defined, one that was
;; defined again counting as new.
(defun clara.mop:generic-function-methods (generic)
  (reverse (standard-generic-function-methods (kept-by generic))))

(defun clara.mop:generic-function-method-combination (generic)
  (find-combination (standard-generic-function-combination (kept-by generic))))

;; The parameters that must get an argument, in the order in which their
;; classes count when two methods fit.
(defun clara.mop:generic-function-argument-precedence-order (generic)
  (let ((kept (kept-by generic)) (required nil))
    (dolist (parameter (standard-generic-function-lambda-list kept))
      (when (member parameter '(&optional &rest &body &key &aux &allow-other-keys))
        (return))
      (setq required (append required (list parameter))))
    (arranged required (standard-generic-function-order kept))))

(defun clara.mop:method-generic-function (method)
  (let ((home (method-home (a-method method))))
    (if home
        (standard-generic-function-function home))))

(defun clara.mop:method-specializers (method)
  (copy-list (standard-method-specializers (a-method method))))

(defun clara.mop:method-lambda-list (method)
  (copy-list (standard-method-lambda-list (a-method method))))

;; The function that holds the body of the method, the one that the
;; combined effective function calls (issue #300).
(defun clara.mop:method-function (method)
  (standard-method-function (a-method method)))

;; The class that every method of a generic function is of, STANDARD-METHOD
;; here, and the declarations that DEFGENERIC wrote (issue #300). This file
;; keeps no declarations of a generic function, so they are none.
(defun clara.mop:generic-function-method-class (generic)
  (kept-by generic)
  (find-class 'standard-method))

(defun clara.mop:generic-function-declarations (generic)
  (kept-by generic)
  nil)

;;; Looking over the classes and the generic functions (issue #300)
;;;
;;; A class keeps no list of the classes below it, and no list of the
;;; methods that are for it (DESIGN.md, "A class does not know its
;;; subclasses"): such a list would say a class is there that a package
;;; unloaded took away, and keeping it right would cost every definition a
;;; look at classes that no one asks about. So the readers that want them
;;; look over the classes and the generic functions that are there now,
;;; every symbol that names one. A program that asks pays the look; one
;;; that does not pays nothing.

;; The classes that name CLASS among the classes they are a kind of.
(defun clara.mop:class-direct-subclasses (class)
  (let ((class (any-class class)) (result nil))
    (do-all-symbols (symbol)
      (let ((other (get symbol '%class)))
        (when (and other (class-p other)
                   (member class (class-direct-superclasses other) :test #'eq))
          (pushnew other result :test #'eq))))
    result))

;; Every generic function that is there, by the names that have one as
;; their function: both SYMBOL and (SETF SYMBOL) of every symbol.
(defun all-generic-functions ()
  (let ((result nil))
    (do-all-symbols (symbol)
      (dolist (name (list symbol (list 'setf symbol)))
        (let ((function (and (ignore-errors (fboundp name)) (ignore-errors (fdefinition name)))))
          (when function
            (let ((generic (generic-of function)))
              (when generic (pushnew generic result :test #'eq)))))))
    result))

;; Whether SPECIALIZER, a class or an EQL specializer object (issue #566),
;; is one of METHOD's. A method keeps (EQL object) for one particular
;; object, and the object that INTERN-EQL-SPECIALIZER gives stands for it.
(defun method-for-p (method specializer)
  (if (an-eql-specializer specializer)
      (let ((object (clara.mop:eql-specializer-object specializer)))
        (if (find-if (lambda (s) (and (consp s) (eq (car s) 'eql) (eql (cadr s) object)))
                     (standard-method-specializers method))
            t))
      (if (member specializer (standard-method-specializers method) :test #'eq) t)))

;; Whether a method of GENERIC is for SPECIALIZER.
(defun generic-for-p (generic specializer)
  (dolist (method (standard-generic-function-methods generic))
    (when (method-for-p method specializer)
      (return t))))

(defun a-specializer (specializer)
  (if (an-eql-specializer specializer) specializer (any-class specializer)))

;; The methods that are for SPECIALIZER, a class or an EQL specializer
;; object (issue #566), and the generic functions that have such a method.
(defun clara.mop:specializer-direct-methods (specializer)
  (let ((specializer (a-specializer specializer)) (result nil))
    (dolist (generic (all-generic-functions))
      (dolist (method (standard-generic-function-methods generic))
        (when (method-for-p method specializer)
          (pushnew method result :test #'eq))))
    result))

(defun clara.mop:specializer-direct-generic-functions (specializer)
  (let ((specializer (a-specializer specializer)) (result nil))
    (dolist (generic (all-generic-functions))
      (when (generic-for-p generic specializer)
        (pushnew (standard-generic-function-function generic) result :test #'eq)))
    result))

;;; Dependents (issue #568)
;;;
;;; A program keeps something of its own in step with a class or a generic
;;; function -- a cache, a window, a table of the instances' slots -- by
;;; making it a dependent. CLARA.MOP:ADD-DEPENDENT puts the dependent on the
;;; list that the class or the generic function keeps, and REMOVE-DEPENDENT
;;; takes it off. MAP-DEPENDENTS calls a function with each. The system calls
;;; the generic function CLARA.MOP:UPDATE-DEPENDENT with each dependent when
;;; the class is defined again (DEFINE-ANEW) or the generic function gets a
;;; method (DEFINE-METHOD), and a program writes a method for it. A class or
;;; a generic function with no dependent pays one look and no more.

;; The object that keeps the dependents: a class keeps its own, and a generic
;; function keeps them in the structure that its function carries.
(defun dependent-holder (metaobject)
  (cond ((class-p metaobject) metaobject)
        ((generic-of metaobject))
        (t (error "~S is no class and no generic function, and keeps no dependents" metaobject))))

(defun holder-dependents (holder)
  (if (class-p holder)
      (class-dependents holder)
      (standard-generic-function-dependents holder)))

(defun (setf holder-dependents) (value holder)
  (if (class-p holder)
      (setf (class-dependents holder) value)
      (setf (standard-generic-function-dependents holder) value)))

(defun clara.mop:add-dependent (metaobject dependent)
  (let ((holder (dependent-holder metaobject)))
    (pushnew dependent (holder-dependents holder) :test #'eq))
  dependent)

(defun clara.mop:remove-dependent (metaobject dependent)
  (let ((holder (dependent-holder metaobject)))
    (setf (holder-dependents holder) (remove dependent (holder-dependents holder) :test #'eq)))
  dependent)

(defun clara.mop:map-dependents (metaobject function)
  (dolist (dependent (holder-dependents (dependent-holder metaobject)))
    (funcall function dependent)))

;; A program writes a method for this. The system calls it with no initargs
;; when a class is defined again, and with ADD-METHOD and the method when a
;; generic function gets one. It has no method of its own, so a dependent
;; without a method for it is a mistake of the program's, as in SBCL.
(defgeneric clara.mop:update-dependent (metaobject dependent &rest initargs))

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
;; is the last thing before the > and has a space before it when SPACE
;; says so. An integer or a character has no address: it gets the space
;; and nothing after it (issue #657). The digits are made here: FORMAT's
;; ~X is in a file that is loaded after this one.
(defun write-identity (object stream space)
  (let ((address (address-of object)) (digits nil))
    (when space
      (write-string " " stream))
    (when address
      (do ((left address (floor left 16))) ((< left 16) (push left digits))
        (push (mod left 16) digits))
      (write-string "{" stream)
      (dolist (digit digits)
        (write-char (char "0123456789ABCDEF" digit) stream))
      (write-string "}" stream))))

;; What is written between #< and > has no text that reads back, so with
;; *PRINT-READABLY* nothing is written, and the object is refused with
;; PRINT-NOT-READABLE. The type has a space after it, also when the body
;; writes nothing. The identity has a space before it when there is a
;; body or no type, so the type and the identity alone have one space
;; between them (CLHS, PRINT-UNREADABLE-OBJECT, issue #657). SBCL writes
;; the same spaces: #<TYPE >, #< {address}>, #<TYPE {address}>, and
;; #<TYPE body {address}>.
(defmacro print-unreadable-object ((object stream &key type identity) &body body)
  (let ((thing (gensym)) (to (gensym)) (typed (gensym)) (told-apart (gensym)))
    `(let ((,thing ,object) (,to ,stream) (,typed ,type) (,told-apart ,identity))
       (when *print-readably*
         (error 'print-not-readable :object ,thing))
       (write-string "#<" ,to)
       (when ,typed
         (prin1 (type-of ,thing) ,to)
         (write-string " " ,to))
       ,@body
       (when ,told-apart
         (write-identity ,thing ,to ,(if body t `(not ,typed))))
       (write-string ">" ,to)
       nil)))

(defun specializer-name (specializer)
  (if (consp specializer) specializer (class-proper-name specializer)))

(defgeneric print-object (object stream))

(defmethod print-object (object stream)
  (write-string (plain-text object) stream)
  object)

(defmethod print-object ((object standard-object) stream)
  (print-unreadable-object (object stream :type t :identity t))
  object)

(defmethod print-object ((class class) stream)
  (print-unreadable-object (class stream)
    (format stream "~S ~S" (class-proper-name (class-of class)) (class-proper-name class)))
  class)

;; The words of these four are written as names are, by ~A of a symbol: so
;; they follow *PRINT-CASE* and the readtable like the printer's own words
;; in C, the FUNCTION of #<FUNCTION CAR> (kernel/lisp/print.c).
(defmethod print-object ((generic standard-generic-function) stream)
  (let ((kept (kept-by generic)))
    (print-unreadable-object (generic stream)
      (format stream "~A ~S (~D)" 'standard-generic-function (standard-generic-function-name kept)
              (length (standard-generic-function-methods kept)))))
  generic)

;; A method has no name that tells it from the other methods of its
;; generic function: its address does (issue #260), as :IDENTITY writes it.
(defmethod print-object ((method standard-method) stream)
  (print-unreadable-object (method stream :identity t)
    (format stream "~A ~S" 'standard-method
            (standard-generic-function-name (standard-method-generic-function method)))
    (dolist (qualifier (standard-method-qualifiers method))
      (format stream " ~S" qualifier))
    ;; The names of the classes go out one after another: the printer writes the list (FUNCTION T) as
    ;; #'T, and (QUOTE T) as 'T (issue #310).
    (let ((names (mapcar #'specializer-name (standard-method-specializers method))))
      (cond ((null names) (format stream " ~S" nil))
            (t (write-string " (" stream)
               (format stream "~S" (car names))
               (dolist (name (cdr names))
                 (format stream " ~S" name))
               (write-string ")" stream)))))
  method)

(defmethod print-object ((slot slot) stream)
  (print-unreadable-object (slot stream)
    (format stream "~A ~S" 'slot (slot-name slot)))
  slot)

(defmethod print-object ((combination method-combination) stream)
  (print-unreadable-object (combination stream)
    (format stream "~A ~S" 'method-combination (method-combination-name combination)))
  combination)

;;; Methods by hand
;;;
;;; What DEFMETHOD and DEFGENERIC do, for a program that has the generic
;;; function in its hands and not its name before it: FIND-METHOD gives a
;;; method of a generic function, REMOVE-METHOD takes one out, ADD-METHOD
;;; puts one in, and ENSURE-GENERIC-FUNCTION gives the generic function of
;;; a name, the one that is there or a new one. The generic function is
;;; the function that the name has, #'AREA, and that is what the three
;;; that give one give.

;; The generic function that a method is one of, as what it keeps, or
;; NIL. A method that was taken out, or that another took the place of,
;; remembers where it was, and is not there.
(defun method-home (method)
  (let ((generic (standard-method-generic-function method)))
    (if (member method (standard-generic-function-methods generic))
        generic)))

;; The method with those words before its parameters and for those
;; classes, each a class, the name of one, or (EQL object).
(defun found-method (generic qualifiers specializers errorp)
  (let* ((kept (kept-by generic))
         (name (standard-generic-function-name kept))
         (required (standard-generic-function-required kept)))
    (unless (listp qualifiers)
      (error "FIND-METHOD takes the words before a method's parameters as a list, and ~S is none" qualifiers))
    (let ((wanted (mapcar #'specializer-of specializers)))
      (unless (= (length wanted) required)
        (error "a method of ~S is for ~D argument~A, and FIND-METHOD was asked for one for ~S"
               name required (if (= required 1) "" "s") (mapcar #'specializer-name wanted)))
      (or (find-if (lambda (method)
                     (and (equal (standard-method-qualifiers method) qualifiers)
                          (same-specializers-p (standard-method-specializers method) wanted)))
                   (standard-generic-function-methods kept))
          (if errorp
              (error "~S has no method with ~A before its parameters for ~S"
                     name (written qualifiers) (mapcar #'specializer-name wanted)))))))

;; A method that is not one of the generic function's is left alone. One
;; that DEFCLASS made for a slot is in its class's list as well.
(defun removed-method (generic method)
  (let ((kept (kept-by generic)) (method (a-method method)))
    (when (member method (standard-generic-function-methods kept))
      (setf (standard-generic-function-methods kept) (remove method (standard-generic-function-methods kept)))
      (tune kept)
      (dolist (specializer (standard-method-specializers method))
        (when (and (class-p specializer) (class-accessors specializer))
          (setf (class-accessors specializer)
                (remove method (class-accessors specializer) :key #'cdr)))))
    (standard-generic-function-function kept)))

;; What DEFMETHOD does once it has made its method. A method of another
;; generic function is refused, and one of this generic function is there
;; already.
(defun added-method (generic method)
  (let* ((kept (kept-by generic)) (method (a-method method)) (home (method-home method)))
    (when (and home (not (eq home kept)))
      (error "~S is a method of ~S: REMOVE-METHOD takes it out of there first"
             method (standard-generic-function-name home)))
    (unless home
      (check-method kept (standard-method-lambda-list method))
      (replace-method kept method)
      (install-method kept method))
    (standard-generic-function-function kept)))

;; The standard has these seven as generic functions, and a program can
;; give one a method of its own (issues #662 and #649). Each has one
;; method here. The five for methods take any object, and the function
;; under them says what is wrong with an object that is not what it
;; takes. DEFMETHOD and DEFGENERIC call ADD-METHOD and REMOVE-METHOD when a
;; program gave them a method (DEFINE-METHOD, issue #676). The object
;; system calls none of the seven otherwise: a class that is defined again
;; goes to the functions under them, and the name of a class is read from
;; its slot.
(defgeneric method-qualifiers (method))

(defmethod method-qualifiers (method)
  (qualifiers-of method))

(defgeneric function-keywords (method))

(defmethod function-keywords (method)
  (keywords-of method))

(defgeneric find-method (generic qualifiers specializers &optional errorp))

(defmethod find-method (generic qualifiers specializers &optional (errorp t))
  (found-method generic qualifiers specializers errorp))

(defgeneric remove-method (generic method))

(defmethod remove-method (generic method)
  (removed-method generic method))

(defgeneric add-method (generic method))

(defmethod add-method (generic method)
  (added-method generic method))

(defgeneric class-name (class))

(defmethod class-name ((class class))
  (class-proper-name class))

(defgeneric (setf class-name) (name class))

(defmethod (setf class-name) (name (class class))
  (setf (class-proper-name class) name))

;; A class that ENSURE-GENERIC-FUNCTION is told to make a generic function
;; or its methods of: the one that every generic function and every method
;; is of here, by itself or by its name.
(defun only-class (given wanted key name)
  (unless (or (eq given wanted) (eq given (find-class wanted)))
    (error "ENSURE-GENERIC-FUNCTION of ~S with the ~S ~S: every one is a ~S here" name key given wanted)))

;; The generic function of a name: the one that is there, or a new one.
;; A keyword changes what it says about the one that is there, and what
;; no keyword names stays. The function that a new one is cannot be
;; written out where the name is known, as DEFGENERIC writes it
;; (MAKER-FORM): the form is evaluated here.
(defun ensure-generic-function (name &key (lambda-list nil said) (argument-precedence-order nil ordered)
                                          (documentation nil documented) (method-combination nil combined)
                                          (generic-function-class 'standard-generic-function)
                                          (method-class 'standard-method)
                                          ((:declare declarations)) environment)
  (declare (ignore declarations environment))
  (unless (function-name-p name)
    (error "ENSURE-GENERIC-FUNCTION of ~S, which cannot be the name of a function" name))
  ;; A generic function of a program's own funcallable class is allowed; any other class but the standard
  ;; one is refused by THE-GENERIC-FUNCTION-CLASS (issue #566).
  (only-class method-class 'standard-method :method-class name)
  (when documented
    (a-text documentation "ENSURE-GENERIC-FUNCTION of" name))
  (when (and combined (not (method-combination-p method-combination)))
    (error "ENSURE-GENERIC-FUNCTION of ~S with the :METHOD-COMBINATION ~S, which is no method combination: CLARA.MOP:GENERIC-FUNCTION-METHOD-COMBINATION gives one"
           name method-combination))
  (let ((generic (generic-named name))
        (program-class (the-generic-function-class generic-function-class name))
        (maker (lambda (generic) (funcall (eval (maker-form name)) generic))))
    (cond ((null generic)
           (setq generic (ensure-generic name lambda-list maker said program-class))
           (setf (standard-generic-function-unsaid generic) (not said)))
          (said
           (ensure-generic name lambda-list maker t)
           (unless ordered
             (setf (standard-generic-function-order generic) nil))))
    (when ordered
      (setf (standard-generic-function-order generic)
            (precedence-places name (standard-generic-function-lambda-list generic) argument-precedence-order
                               "ENSURE-GENERIC-FUNCTION")))
    (when combined
      (setf (standard-generic-function-combination generic) (method-combination-name method-combination)
            (standard-generic-function-options generic) nil
            (standard-generic-function-methods generic)
            (remove-if-not (lambda (method) (place-p method-combination (standard-method-qualifiers method)))
                           (standard-generic-function-methods generic))))
    (when documented
      (setf (standard-generic-function-documentation generic) documentation))
    (tune generic)
    (standard-generic-function-function generic)))

;;; Classes of generic functions and of methods (issue #566)
;;;
;;; A generic function is of a kind, and so is a method, as a class is
;;; since 0.0.183 (#299). Every generic function here is a
;;; STANDARD-GENERIC-FUNCTION and every method a STANDARD-METHOD, and a
;;; call of a standard one pays nothing for the protocol. The protocol is
;;; here for a program to call and to specialize: the function that the
;;; methods of a call come to (COMPUTE-DISCRIMINATING-FUNCTION, which makes
;;; the discriminating function, COMPUTE-EFFECTIVE-METHOD, and
;;; COMPUTE-APPLICABLE-METHODS-USING-CLASSES), the form of a method's
;;; function (MAKE-METHOD-LAMBDA), EQL specializers as objects
;;; (INTERN-EQL-SPECIALIZER), and the classes of reader and writer methods.
;;; A program's own class of generic function (a kind of
;;; STANDARD-GENERIC-FUNCTION with the metaclass FUNCALLABLE-STANDARD-CLASS,
;;; above) is a function that carries the structure and comes to the
;;; function in its box; SET-FUNCALLABLE-INSTANCE-FUNCTION sets the box, and
;;; COMPUTE-DISCRIMINATING-FUNCTION makes it.

;; ENSURE-GENERIC-FUNCTION-USING-CLASS is given the generic function of a
;; name, or NIL, and does the work that ENSURE-GENERIC-FUNCTION does.
(defgeneric clara.mop:ensure-generic-function-using-class (generic name &rest keys &key &allow-other-keys))

(defmethod clara.mop:ensure-generic-function-using-class (generic name &rest keys)
  (declare (ignore generic))
  (apply #'ensure-generic-function name keys))

;; The class of the methods of a generic function, which DEFGENERIC and
;; ENSURE-GENERIC-FUNCTION take. Every method is a STANDARD-METHOD here, so
;; this refuses any other class (a program's own method class is in the
;; report, under Left). The class of the generic function itself is
;; THE-GENERIC-FUNCTION-CLASS, which allows a funcallable one.
(defun method-class-ok (class name)
  (unless (or (eq class 'standard-method) (eq class (find-class 'standard-method)))
    (wrong-program "DEFGENERIC of ~S with the :METHOD-CLASS ~S: every method is a STANDARD-METHOD here"
                   name class))
  nil)

;; A generic function of a program's own class: the function that a call
;; comes to carries the structure and applies the function in the box
;; (DISCRIMINATOR), and the instance beside the structure (SELF) holds the
;; program's slots. SET-FUNCALLABLE-INSTANCE-FUNCTION sets the box. The
;; first box is what COMPUTE-DISCRIMINATING-FUNCTION gives; TUNE makes it
;; again when the methods change (issue #566).
(defun make-funcallable-generic (generic class)
  (let* ((class (fresh class))
         (self (allocate class)))
    (dolist (slot (class-slots class))
      (when (and (eq (slot-allocation slot) :instance) (slot-initfunction slot))
        (setf (svref (standard-object-slots self) (slot-location slot)) (funcall (slot-initfunction slot)))))
    (setf (standard-generic-function-program-class generic) class
          (standard-generic-function-self generic) self
          (standard-generic-function-function generic)
          (carry (lambda (&rest arguments) (apply (standard-generic-function-discriminator generic) arguments))
                 generic))
    (setf (standard-generic-function-discriminator generic)
          (clara.mop:compute-discriminating-function (standard-generic-function-function generic)))
    generic))

;; SET-FUNCALLABLE-INSTANCE-FUNCTION sets the function that a call of a
;; funcallable instance comes to (issue #566).
(defun clara.mop:set-funcallable-instance-function (generic function)
  (setf (standard-generic-function-discriminator (kept-by generic)) function)
  generic)

;; EQL specializers as objects. A method for one particular object keeps
;; (EQL object) as its specializer here, as before. INTERN-EQL-SPECIALIZER
;; gives an object that stands for that specializer, the same one for EQL
;; objects, which a program hands about and asks SPECIALIZER-DIRECT-METHODS.
(defclass clara.mop:eql-specializer () ((object :initarg :object)))

(defvar *eql-specializers* (make-hash-table :test 'eql))

(defun an-eql-specializer (object)
  (and (standard-object-p object)
       (subclass-p (standard-object-class object) (find-class 'clara.mop:eql-specializer))))

(defun clara.mop:intern-eql-specializer (object)
  (or (gethash object *eql-specializers*)
      (setf (gethash object *eql-specializers*)
            (make-instance 'clara.mop:eql-specializer :object object))))

(defun clara.mop:eql-specializer-object (specializer)
  (unless (an-eql-specializer specializer)
    (error "~S is not an EQL specializer" specializer))
  (slot-value specializer 'object))

;; The classes of reader and writer methods. The methods that DEFCLASS
;; makes for the readers and the writers of a slot are STANDARD-METHODs
;; here; these give the classes that the standard names for them, which a
;; method can name another of.
(define-class 'clara.mop:standard-reader-method 'built-in-class (list (find-class 'standard-method)))
(define-class 'clara.mop:standard-writer-method 'built-in-class (list (find-class 'standard-method)))

(defgeneric clara.mop:reader-method-class (class direct-slot &rest initargs))

(defmethod clara.mop:reader-method-class ((class standard-class) direct-slot &rest initargs)
  (declare (ignore direct-slot initargs))
  (find-class 'clara.mop:standard-reader-method))

(defgeneric clara.mop:writer-method-class (class direct-slot &rest initargs))

(defmethod clara.mop:writer-method-class ((class standard-class) direct-slot &rest initargs)
  (declare (ignore direct-slot initargs))
  (find-class 'clara.mop:standard-writer-method))

;; The methods of a generic function that fit arguments of the given
;; classes, the most specific first, and whether the answer is sure. It is
;; not sure when a method of the generic function is for one particular
;; object (EQL), because an instance of the class could be that object.
(defgeneric clara.mop:compute-applicable-methods-using-classes (generic classes))

(defmethod clara.mop:compute-applicable-methods-using-classes (generic classes)
  (let* ((kept (kept-by generic))
         (order (standard-generic-function-order kept))
         (lists (mapcar (lambda (class) (class-precedence-list (fresh class))) classes))
         (sure t)
         (fitting (copy-list
                   (remove-if-not (lambda (method)
                                    (do ((specializers (standard-method-specializers method) (cdr specializers))
                                         (rest lists (cdr rest)))
                                        ((null specializers) t)
                                      (cond ((consp (car specializers)) (setq sure nil) (return nil))
                                            ((not (member (car specializers) (car rest))) (return nil)))))
                                  (standard-generic-function-methods kept))))
         (arranged-lists (arranged lists order)))
    (values (sort fitting
                  (lambda (one other)
                    (more-specific-p (arranged (standard-method-specializers one) order)
                                     (arranged (standard-method-specializers other) order)
                                     arranged-lists)))
            sure)))

;; The function that the methods of a call come to, under the method
;; combination of the generic function. It is a function of the arguments
;; in a list, as the one that DISPATCH calls, and not a form: the standard
;; combination is closures here, and another combination a form that EVAL
;; compiles once (COMBINED).
(defgeneric clara.mop:compute-effective-method (generic combination methods))

(defmethod clara.mop:compute-effective-method (generic combination methods)
  (declare (ignore combination))
  (let ((kept (kept-by generic)))
    (if (eq (standard-generic-function-combination kept) 'standard)
        (standard-effective kept methods)
        (combined kept methods))))

;; The function that a generic function is, the one that hands the
;; arguments on to the methods that fit. For a STANDARD-GENERIC-FUNCTION it
;; is DISPATCH, what the generic function already is. A program specializes
;; this for its own class of generic function.
(defgeneric clara.mop:compute-discriminating-function (generic))

(defmethod clara.mop:compute-discriminating-function (generic)
  (let ((kept (kept-by generic)))
    (lambda (&rest arguments) (dispatch kept arguments))))

;; The form of a method's function, from a lambda expression, the way
;; DEFMETHOD makes it (METHOD-LAMBDA). It gives the form and the initargs
;; of the method, none here. A program specializes this for its own class
;; of generic function to wrap the body of each of its methods.
(defgeneric clara.mop:make-method-lambda (generic method lambda-expression environment))

(defmethod clara.mop:make-method-lambda (generic method lambda-expression environment)
  (declare (ignore method environment))
  (unless (and (consp lambda-expression) (eq (car lambda-expression) 'lambda))
    (error "MAKE-METHOD-LAMBDA takes a lambda expression, and ~S is none" lambda-expression))
  (values (method-lambda (clara.mop:generic-function-name generic) (cadr lambda-expression) (cddr lambda-expression))
          nil))

;;; Forms that make an object again
;;;
;;; A compiler that writes its code to a file asks MAKE-LOAD-FORM about
;;; every object that it meets in the code: for a form that makes the
;;; object when the file is loaded, and for a second one that fills it.
;;; Nothing here compiles to a file, so nothing of the system's asks.
;;; Programs written for other Lisps define methods on it all the same, and
;;; call MAKE-LOAD-FORM-SAVING-SLOTS from them, so both are here and answer
;;; as the language says.
;;;
;;; A class is made again by its name. An instance, a structure and a
;;; condition have no form until a method gives them one: the three
;;; methods here say so with an error.
(defgeneric make-load-form (object &optional environment))

(defun no-load-form (object)
  (error "MAKE-LOAD-FORM has no form that makes ~S again: a method for its class gives one, and MAKE-LOAD-FORM-SAVING-SLOTS writes it"
         object))

(defmethod make-load-form ((object standard-object) &optional environment)
  (declare (ignore environment))
  (no-load-form object))

(defmethod make-load-form ((object structure-object) &optional environment)
  (declare (ignore environment))
  (no-load-form object))

(defmethod make-load-form ((object condition) &optional environment)
  (declare (ignore environment))
  (no-load-form object))

;; The name that FIND-CLASS finds a class under, which is what a form can
;; say of it.
(defun proper-name (class)
  (let ((name (class-proper-name class)))
    (unless (and name (symbolp name) (eq (find-class name nil) class))
      (error "~S is not the class that FIND-CLASS finds under the name ~S, so no form finds it again" class name))
    name))

(defmethod make-load-form ((class class) &optional environment)
  (declare (ignore environment))
  (list 'find-class (list 'quote (proper-name class))))

;; Two forms for an instance of a class that DEFCLASS or DEFSTRUCT defined.
;; The first makes an instance with nothing in its slots. The second names
;; the object itself and puts into each of its slots that has a value that
;; value, quoted: whoever loads the two puts the new instance where the
;; object is named. :SLOT-NAMES keeps it to the slots in a list.
;;
;; The second form of a structure sets each slot by its place, read-only
;; or not: that is older than SLOT-VALUE of a structure (issue #592), and
;; does what that does.
(defun make-load-form-saving-slots (object &key (slot-names nil named) environment)
  (declare (ignore environment))
  (let* ((class (class-of object))
         (structure (eq (class-kind class) 'structure-class))
         (name (cond ((or structure (standard-object-p object)) (proper-name class))
                     (t (error "MAKE-LOAD-FORM-SAVING-SLOTS takes an instance of a class that DEFCLASS or DEFSTRUCT defined, and ~S is neither"
                               object))))
         (slots (if structure
                    (cdr (structure-slots name))
                    (mapcar #'clara.mop:slot-definition-name (clara.mop:class-slots class))))
         (index -1)
         (forms nil))
    (dolist (slot slots)
      (setq index (1+ index))
      (when (or (not named) (member slot slot-names))
        (cond (structure
               (push (list 'set-structure-slot object (list 'quote name) index
                           (list 'quote (structure-slot object name index)))
                     forms))
              ((slot-boundp object slot)
               (push (list 'setf (list 'slot-value object (list 'quote slot))
                           (list 'quote (slot-value object slot)))
                     forms)))))
    (values (list 'allocate-instance (list 'find-class (list 'quote name)))
            (cons 'progn (reverse forms)))))


;;; Describing
;;;
;;; (describe object) writes what an object is, in a few lines: to
;;; *STANDARD-OUTPUT*, or to the stream that it is given, where T is the
;;; terminal. It gives nothing back. What is written is up to
;;; DESCRIBE-OBJECT, a generic function of the object and the stream, which
;;; a program writes methods for. The methods here begin with a line that
;;; says what the object is, put the text that its definition wrote about
;;; it under that line, set in by two columns, and go on with what the
;;; object is made of.
(defun describe (object &optional stream)
  (describe-object object
                   (cond ((null stream) *standard-output*)
                         ((eq stream 't) *terminal-io*)
                         ((streamp stream) stream)
                         (t (error "DESCRIBE writes to a stream, to *STANDARD-OUTPUT* when it is given NIL and to the terminal when it is given T: ~S is none of them"
                                   stream))))
  (values))

(defun say-text (text stream)
  (when text
    (format stream "  ~A~%" text)))

;; A line for each (name . words), the names as wide as the longest of
;; them; a name without words stands by itself.
(defun say-rows (rows stream)
  (let ((width 0))
    (dolist (row rows)
      (setq width (max width (length (prin1-to-string (car row))))))
    (dolist (row rows)
      (if (cdr row)
          (format stream "  ~VA  ~A~%" width (prin1-to-string (car row)) (cdr row))
          (format stream "  ~S~%" (car row))))))

;; The slots of an instance and what each holds.
(defun say-slots (object heading stream)
  (let ((rows nil))
    (dolist (slot (clara.mop:class-slots (class-of object)))
      (let* ((name (slot-name slot)) (bound (slot-boundp object name)))
        (setq rows (cons (cons name (format nil "~:[has no value~*~;~S~]~:[~;, which the class keeps~]"
                                            bound (if bound (slot-value object name))
                                            (eq (slot-allocation slot) :class)))
                         rows))))
    (when rows
      (format stream "~A~%" heading)
      (say-rows (reverse rows) stream))))

(defun describe-symbol (symbol stream)
  (let ((home (symbol-package symbol)))
    (cond ((null home) (format stream "~S is a symbol of no package.~%" symbol))
          ((keywordp symbol) (format stream "~S is a keyword.~%" symbol))
          (t (format stream "~S is a symbol of the package ~A~:[~;, which exports it~].~%"
                     symbol (package-name home)
                     (eq (nth-value 1 (find-symbol (symbol-name symbol) home)) :external)))))
  (when (and (boundp symbol) (not (keywordp symbol)))
    (format stream "Its value is ~S.~%" (symbol-value symbol)))
  (say-text (documentation symbol 'variable) stream)
  (let ((function (function-called symbol)))
    (cond ((null function)
           (when (fboundp symbol)
             (format stream "It names a special form.~%")))
          ((macro-function symbol) (format stream "It names a macro.~%"))
          (t (format stream "It names the function ~S.~%" function)))
    (when function
      (say-text (function-text function) stream)))
  (let ((class (find-class symbol nil)))
    (cond (class
           (format stream "It names the class ~S.~%" class)
           (say-text (class-documentation class) stream))
          ((get symbol 'deftype)
           (format stream "It names a type.~%")
           (say-text (documentation symbol 'type) stream))))
  (let ((combination (get symbol '%method-combination)))
    (when combination
      (format stream "It names a method combination.~%")
      (say-text (method-combination-documentation combination) stream))))

(defun describe-function (function stream)
  (format stream "~S is a ~:[~;compiled ~]function.~%" function (compiled-function-p function))
  (say-text (function-text function) stream)
  (let ((form (function-lambda-expression function)))
    (when (and (consp form) (eq (car form) 'lambda))
      (format stream "Its parameters: ~S~%" (cadr form)))))

(defun describe-package (package stream)
  (format stream "~S is a package.~%" package)
  (say-text (documentation package 't) stream)
  (when (package-nicknames package)
    (format stream "Its other names: ~{~A~^ ~}~%" (package-nicknames package)))
  (when (package-use-list package)
    (format stream "It uses: ~{~A~^ ~}~%" (mapcar #'package-name (package-use-list package))))
  (let ((count 0))
    (do-external-symbols (symbol package)
      (when symbol
        (setq count (1+ count))))
    (format stream "It exports ~D symbol~:P.~%" count)))

;; How many elements a list has that ends in NIL, and NIL for another.
(defun proper-length (list)
  (do ((rest list (cdr rest)) (count 0 (1+ count)))
      ((atom rest) (if (null rest) count))))

(defgeneric describe-object (object stream))

(defmethod describe-object (object stream)
  (cond ((symbolp object) (describe-symbol object stream))
        ((packagep object) (describe-package object stream))
        ((functionp object) (describe-function object stream))
        (t
         (format stream "~S is an instance of the class ~S.~%" object (class-proper-name (class-of object)))
         (cond ((stringp object)
                (format stream "It has ~D character~:P.~%" (length object)))
               ((vectorp object)
                (format stream "It has ~D element~:P~:[, each of the type ~S~;~].~%" (length object)
                        (eq (array-element-type object) 't) (array-element-type object)))
               ((arrayp object)
                (format stream "Its dimensions: ~S~%" (array-dimensions object)))
               ((hash-table-p object)
                (format stream "It has ~D entr~:@P, and compares its keys by ~S.~%"
                        (hash-table-count object) (hash-table-test object)))
               ((characterp object)
                (format stream "Its code is ~D.~%" (char-code object)))
               ((and (consp object) (proper-length object))
                (format stream "It is a list of ~D element~:P.~%" (proper-length object)))
               ((typep object 'structure-object)
                (say-text (class-documentation (class-of object)) stream))))))

(defmethod describe-object ((object standard-object) stream)
  (format stream "~S is an instance of the class ~S.~%" object (class-proper-name (class-of object)))
  (say-slots object "Its slots:" stream))

(defmethod describe-object ((class class) stream)
  (format stream "~S is a class, an instance of the class ~S.~%" class (class-proper-name (class-of class)))
  (say-text (class-documentation class) stream)
  (when (class-direct-superclasses class)
    (format stream "It is a kind of: ~{~S~^ ~}~%" (mapcar #'class-proper-name (class-direct-superclasses class))))
  (format stream "Its precedence list: ~{~S~^ ~}~%" (mapcar #'class-proper-name (clara.mop:class-precedence-list class)))
  (let ((slots (clara.mop:class-slots class)))
    (when slots
      (format stream "Its instances have these slots:~%")
      (say-rows (mapcar (lambda (slot) (cons (slot-name slot) (slot-documentation slot))) slots) stream)))
  (when (class-metaclass class)
    (say-slots class "Its own slots, as an instance:" stream)))

(defmethod describe-object ((generic standard-generic-function) stream)
  (let ((kept (kept-by generic)))
    (format stream "~S is a generic function.~%" generic)
    (say-text (standard-generic-function-documentation kept) stream)
    (format stream "Its parameters: ~S~%" (standard-generic-function-lambda-list kept))
    (unless (eq (standard-generic-function-combination kept) 'standard)
      (format stream "Its methods are put together by ~S.~%" (standard-generic-function-combination kept)))
    (when (standard-generic-function-methods kept)
      (format stream "Its methods:~%")
      (dolist (method (standard-generic-function-methods kept))
        (format stream "  ~{~S ~}~S~%" (standard-method-qualifiers method)
                (mapcar #'specializer-name (standard-method-specializers method)))
        (when (standard-method-documentation method)
          (format stream "    ~A~%" (standard-method-documentation method)))))))

(defmethod describe-object ((method standard-method) stream)
  (format stream "~S is a method of the generic function ~S.~%" method
          (standard-generic-function-name (standard-method-generic-function method)))
  (say-text (standard-method-documentation method) stream)
  (format stream "Its parameters: ~S~%" (standard-method-lambda-list method)))

(defmethod describe-object ((slot slot) stream)
  (format stream "~S is a slot of a class.~%" slot)
  (say-text (slot-documentation slot) stream)
  (when (slot-initargs slot)
    (format stream "It is filled by: ~{~S~^ ~}~%" (slot-initargs slot)))
  (when (slot-initfunction slot)
    (format stream "It begins as: ~S~%" (slot-initform slot)))
  (when (eq (slot-allocation slot) :class)
    (format stream "The class keeps it, and not each instance.~%"))
  (unless (eq (slot-type slot) 't)
    (format stream "Its type: ~S~%" (slot-type slot)))
  (when (slot-readers slot)
    (format stream "It is read by: ~{~S~^ ~}~%" (slot-readers slot)))
  (when (slot-writers slot)
    (format stream "It is written by: ~{~S~^ ~}~%" (slot-writers slot))))

(defmethod describe-object ((combination method-combination) stream)
  (format stream "~S is a method combination.~%" combination)
  (say-text (method-combination-documentation combination) stream)
  (when (method-combination-operator combination)
    (format stream "The values of the methods go to ~S.~%" (method-combination-operator combination)))
  (when (method-combination-descriptions combination)
    (format stream "Its groups of methods:~%")
    (say-rows (method-combination-descriptions combination) stream)))

;;; INSPECT: a DESCRIBE that asks
;;;
;;; (inspect object) describes the object and numbers its parts, on
;;; *QUERY-IO*, and reads lines there until it is told to end. A number
;;; looks at that part. U goes back to the object that the part was found
;;; in. S with a number and a form puts the value of the form where that
;;; part is. Q ends it, and so does the end of what there is to read.

;; The parts of an object. For each: what it is called, or NIL for one
;; that has only its number; what is there; and the function that puts
;; another value there, or NIL where nothing can.
(defun parts (object)
  (cond ((and (consp object) (proper-length object))
         (let ((parts nil))
           (do ((rest object (cdr rest))) ((null rest) (reverse parts))
             (let ((cell rest))
               (setq parts (cons (list nil (car cell) (lambda (value) (rplaca cell value))) parts))))))
        ((consp object)
         (list (list "its CAR" (car object) (lambda (value) (rplaca object value)))
               (list "its CDR" (cdr object) (lambda (value) (rplacd object value)))))
        ((stringp object) nil)
        ((vectorp object)
         (let ((parts nil))
           (dotimes (index (length object) (reverse parts))
             (let ((index index))
               (setq parts (cons (list nil (aref object index) (lambda (value) (setf (aref object index) value)))
                                 parts))))))
        ((arrayp object)
         ;; An array of several dimensions: its elements in row-major
         ;; order, each named by its subscripts (issue #619).
         (let ((parts nil) (dimensions (array-dimensions object)))
           (dotimes (index (array-total-size object) (reverse parts))
             (let ((index index))
               (setq parts (cons (list (let ((subscripts nil) (rest index))
                                         (dolist (dimension (reverse dimensions) (prin1-to-string subscripts))
                                           (multiple-value-bind (quotient remainder) (floor rest dimension)
                                             (setq subscripts (cons remainder subscripts) rest quotient))))
                                       (row-major-aref object index)
                                       (lambda (value) (setf (row-major-aref object index) value)))
                                 parts))))))
        ((hash-table-p object)
         (let ((parts nil))
           (maphash (lambda (key value)
                      (setq parts (cons (list (prin1-to-string key) value
                                              (lambda (new) (setf (gethash key object) new)))
                                        parts)))
                    object)
           (reverse parts)))
        ((typep object 'structure-object)
         ;; The slots by their places, as DEFSTRUCT wrote them down (lisp/boot.lisp).
         (let ((name (type-of object)) (parts nil) (place 0))
           (dolist (slot (cdr (structure-slots name)) (reverse parts))
             (let ((place* place))
               (setq parts (cons (list (prin1-to-string slot) (structure-slot object name place*)
                                       (lambda (value) (set-structure-slot object name place* value)))
                                 parts)
                     place (1+ place))))))
        ((typep object 'standard-object)
         (let ((parts nil))
           (dolist (slot (clara.mop:class-slots (class-of object)) (reverse parts))
             (let ((name (slot-name slot)))
               (when (slot-boundp object name)
                 (setq parts (cons (list (prin1-to-string name) (slot-value object name)
                                         (lambda (value) (setf (slot-value object name) value)))
                                   parts)))))))
        ((and object (symbolp object))
         (append (if (boundp object)
                     (list (list "its value" (symbol-value object) (lambda (value) (set object value)))))
                 (if (and (fboundp object) (not (macro-function object)) (not (special-operator-p object)))
                     (list (list "its function" (symbol-function object) nil)))
                 (if (symbol-plist object)
                     (list (list "its property list" (symbol-plist object)
                                 (lambda (value) (setf (symbol-plist object) value)))))
                 (if (symbol-package object)
                     (list (list "its package" (symbol-package object) nil)))))))

(defun say-parts (parts stream)
  (let ((index 0) (*print-length* 8) (*print-level* 3))
    (if parts
        (dolist (part parts)
          (format stream "~2D: ~@[~A  ~]~S~%" index (car part) (cadr part))
          (setq index (1+ index)))
        (format stream "It has no parts to look at.~%"))))

(defun inspect (object)
  (let ((stream *query-io*) (above nil) (parts nil) (shown nil))
    (loop
      (unless shown
        (setq parts (parts object) shown t)
        (describe object stream)
        (say-parts parts stream))
      (write-string "inspect> " stream)
      (let* ((line (read-line stream nil))
             (text (string-trim " " (or line "q")))
             (word (string-upcase (subseq text 0 (or (position #\Space text) (length text))))))
        (cond ((string= word "Q")
               (return (values)))
              ((string= word ""))
              ((string= word "U")
               (if above
                   (setq object (car above) above (cdr above) shown nil)
                   (format stream "This is the object that INSPECT began with.~%")))
              ((every #'digit-char-p word)
               (let ((part (nth (parse-integer word) parts)))
                 (if part
                     (setq above (cons object above) object (cadr part) shown nil)
                     (format stream "It has no part ~A.~%" word))))
              ((string= word "S")
               (handler-case
                   (multiple-value-bind (index at) (parse-integer text :start 1 :junk-allowed t)
                     (let ((part (and index (nth index parts))))
                       (cond ((null part)
                              (format stream "S takes the number of a part and a form: S 1 'new~%"))
                             ((null (caddr part))
                              (format stream "Nothing else can be put where part ~D is.~%" index))
                             (t
                              (funcall (caddr part) (eval (read-from-string text t nil :start at)))
                              (setq shown nil)))))
                 (error (condition)
                   (format stream "error: ~A~%" condition))))
              (t
               (format stream "A number looks at that part, U goes back up, S sets a part (S 1 'new), Q ends.~%")))))))

;;; ED: the editor
;;;
;;; (ed) opens Emma, the editor, with no text, and (ed "file") with the
;;; text of that file, each in a window and a thread of its own, as the
;;; launcher starts it (CLARA.WINDOWS:LAUNCH): the prompt is back at once,
;;; with the thread, which closes the window when it is stopped. The
;;; windows are another file's, loaded after this one, so LAUNCH is found
;;; by its name when ED is called.
;;;
;;; (ed 'name), the name of a function, opens /home/defined.lisp at the
;;; form that defined the name, when a prompt defined it; or an Emma with
;;; no file that holds the text the printer writes of its
;;; FUNCTION-LAMBDA-EXPRESSION, for a function that kept no form there; or
;;; a refusal that says so, for a function that kept neither, as one the
;;; kernel holds (issue #618). The system tells ED which of the three it
;;; is (CLARA.SYSTEM:ED-TARGET), found by its name, as LAUNCH is.
(defun ed (&optional thing)
  (let* ((windows (find-package "CLARA.WINDOWS"))
         (launch (and windows (find-symbol "LAUNCH" windows)))
         (system (find-package "CLARA.SYSTEM"))
         (target (and system (find-symbol "ED-TARGET" system))))
    (cond ((not (or (null thing) (stringp thing) (pathnamep thing) (symbolp thing)
                    (and (consp thing) (eq (car thing) 'setf) (consp (cdr thing)) (symbolp (cadr thing))
                         (null (cddr thing)))))
           (error 'simple-type-error :datum thing :expected-type '(or null string pathname symbol cons)
                  :format-control "ED takes the name of a file or of a function, or nothing, and ~S is none"
                  :format-arguments (list thing)))
          ((not (and launch (fboundp launch)))
           (error "ED opens Emma, the editor, in a window, and this system has no windows"))
          ((null thing) (funcall launch "Emma"))
          ((or (stringp thing) (pathnamep thing)) (funcall launch "Emma" (namestring thing)))
          ;; The name of a function: Emma opens the form that defined it, or
          ;; the text of its lambda expression, or ED says neither was kept.
          (t (let ((target (and target (fboundp target) (funcall target thing))))
               (cond ((eq (car target) :file)
                      (funcall launch "Emma" (cadr target) :place (caddr target)))
                     ((eq (car target) :text)
                      (funcall launch "Emma" nil :text (cadr target)))
                     (t (error "ED opens the text that defines a function, and nothing kept the text that defined ~S"
                               thing))))))))

#+clara
(defun cl::%object-text (object)
  (with-output-to-string (stream)
    (print-object object stream)))

;; The two forms that DEFINE-CONDITION puts into its expansion for the
;; readers and the writers of its slots (lisp/boot.lisp, issue #628).
#+clara
(defun cl::%condition-accessors (type slots)
  (let ((forms (mapcan #'accessor-forms slots)))
    (list `(refuse-accessors ',(mapcar (lambda (form) (cadr (cadr form))) forms))
          `(define-condition-accessors ',type (list ,@forms)))))

;; Whether a symbol is the name of a type: one of DEFTYPE's, of a class,
;; or one that the language gives. PROCLAIM asks, which does not make
;; such a name a declaration, and so does whoever reads a declaration
;; that begins with one: (FIXNUM X) stands for (TYPE FIXNUM X)
;; (lisp/boot.lisp, issue #623).
#+clara
(defun cl::%type-name-p (name)
  (and (symbolp name)
       (if (or (get name 'deftype) (find-class name nil) (ignore-errors (canonical name) t)) t)))

;; What MAKE-SEQUENCE and its like ask about a type that they do not know
;; by name (%KIND, lisp/boot.lisp).
#+clara
(defun cl::%kind-asked (name type size)
  (sequence-kind name type size))

;; From here on a method of PRINT-OBJECT is a program's (ASKED-FOR-P).
(setq *loaded* t)
