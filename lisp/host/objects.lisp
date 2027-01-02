;;;; host/objects.lisp: what lisp/clos.lisp asks of the substrate, under SBCL
;;;;
;;;; lisp/clos.lisp is the object system of ClaraOS, and SBCL has one of its
;;;; own under the same names. The tests read that file into the package
;;;; CLARA.CLOS with those names hidden behind symbols of that package
;;;; (lisp/host/tests.lisp), so the two live side by side and can be held
;;;; against each other. What the file asks of the kernel, seventeen functions,
;;;; is answered here from what SBCL knows: this file is loaded after the
;;;; package is made and before the rest of lisp/clos.lisp is read.
;;;;
;;;; A name with CL: before it is SBCL's own; one without is the file's.

(in-package "CLARA.CLOS")

;; A function that carries a structure. On the machine that is a word of
;; the function itself (kernel/lisp/lisp.h). SBCL has objects of its own
;; that can be called, and such a function is one of those here: it holds
;; the structure, and calls the function that it was made of, which it
;; keeps as well, for a text of it that asks nobody. So the function that
;; carries is another object than the one that was handed over, and the
;; file goes by what CARRY gives back, on the machine too.
(cl:defclass carrier (sb-mop:funcallable-standard-object)
  ((carried :initarg :carried :reader carrier-carried)
   (plain :initarg :plain :reader carrier-plain))
  (:metaclass sb-mop:funcallable-standard-class))

(defun carry (function structure)
  (let ((carrier (cl:make-instance 'carrier :carried structure :plain function)))
    (sb-mop:set-funcallable-instance-function carrier function)
    carrier))

(defun carried (object)
  (and (cl:typep object 'carrier) (carrier-carried object)))

;; SBCL's printer asks SBCL's PRINT-OBJECT for such a function, which asks
;; the one of lisp/clos.lisp, by its name: it is not there yet.
(cl:defmethod cl:print-object ((object carrier) stream)
  (funcall 'print-object object stream))

;; What an object is, as the name of a class. The structures of
;; lisp/clos.lisp itself come out under their own names, as they do from
;; the kernel, and a function that carries one under that structure's.
(defun kind-of (object)
  (cl:typecase object
    (cl:fixnum 'integer) ; SBCL's fixnums are the kernel's: 62 bits and a sign
    (cl:integer 'bignum)
    (cl:ratio 'ratio)
    (cl:complex 'complex)
    (cl:single-float 'single-float)
    (cl:double-float 'double-float)
    (cl:character 'character)
    (cl:null 'null)
    (cl:symbol 'symbol)
    (cl:cons 'cons)
    (cl:string 'string)
    (cl:bit-vector 'bit-vector)
    (cl:vector 'vector)
    (cl:array 'array)
    (carrier (cl:type-of (carrier-carried object)))
    (cl:function 'function)
    (cl:package 'package)
    (cl:stream 'stream)
    ((or cl:structure-object cl:condition) (cl:type-of object))
    (t 't)))

;; What the elements of an array can be, as the kernel has it: one of
;; three kinds, or NIL for an array that holds nothing. SBCL has more
;; kinds of array than that, and an array of another kind counts as one
;; that holds anything.
(defun element-kind-of (array)
  (let ((type (cl:array-element-type array)))
    (cond ((null type) nil)
          ((eq type 'cl:bit) 'bit)
          ((and type (cl:subtypep type 'cl:character)) 'character)
          (t t))))

(defun structure-slots (name)
  (let ((class (and (symbolp name) (cl:find-class name nil))))
    (and class (cl:typep class 'cl:structure-class)
         (cons name (mapcar #'sb-mop:slot-definition-name (sb-mop:class-slots class))))))

;; A structure with nothing in its slots, and a slot of one by its place:
;; SBCL makes the one and reaches the other by the slot's name.
(defun empty-structure (name)
  (cl:allocate-instance (cl:find-class name)))

(defun structure-slot (object name index)
  (cl:slot-value object (nth index (cdr (structure-slots name)))))

(defun set-structure-slot (object name index value)
  (setf (cl:slot-value object (nth index (cdr (structure-slots name)))) value))

;; The type that a structure's type includes, or NIL.
(defun structure-parent (name)
  (let* ((class (cl:find-class name nil))
         (parent (and class (car (sb-mop:class-direct-superclasses class)))))
    (and parent
         (cl:typep parent 'cl:structure-class)
         (not (eq (cl:class-name parent) 'cl:structure-object))
         (cl:class-name parent))))

(defun condition-parents (name)
  (let ((class (and (symbolp name) (cl:find-class name nil))))
    (if (and class (cl:subtypep class 'cl:condition))
        (remove-if-not (lambda (parent) (cl:subtypep parent 'cl:condition))
                       (mapcar #'cl:class-name (sb-mop:class-direct-superclasses class)))
        :none)))

(defun function-named (name)
  (and (fboundp name) (fdefinition name)))

;; The slots of a condition, which SBCL keeps as slots of its own.
(defun condition-slot-names (object)
  (mapcar #'sb-mop:slot-definition-name (sb-mop:class-slots (cl:class-of object))))

;; The slots of a type of condition by its name, for CLASS-SLOTS (issue #300).
(defun condition-type-slots (name)
  (let ((class (cl:find-class name)))
    (sb-mop:finalize-inheritance class)
    (mapcar #'sb-mop:slot-definition-name (sb-mop:class-slots class))))

(defun condition-slot (object name)
  (if (cl:slot-boundp object name)
      (values (cl:slot-value object name) t)
      (values nil nil)))

(defun set-condition-slot (object name value)
  (setf (cl:slot-value object name) value))

(defun unbind-condition-slot (object name)
  (cl:slot-makunbound object name))

;; What ETYPECASE and CTYPECASE ask of lisp/boot.lisp on the machine: the
;; TYPE-ERROR of a key that no clause is for, the same with the restart
;; STORE-VALUE around it, and a place as bindings for the forms inside it
;; and a form that reads it. Here the place is read as it stands, so its
;; inner forms are evaluated each time; a kernel is asked whether they are
;; evaluated once (tools/session.txt).
(defun no-clause (value form kind items)
  (cl:make-condition 'cl:simple-type-error :datum value :expected-type (cons kind items)
                     :format-control (if items
                                         "~S fell through ~A form, whose types are ~S"
                                         "~S fell through ~A form, which has no types")
                     :format-arguments (list value form items)))

(defun no-clause-for (place value form kind items)
  (cl:restart-case (cl:error (no-clause value form kind items))
    (cl:store-value (new)
      :report (lambda (stream) (cl:format stream "Store another value in ~S." place))
      new)))

(defun place-parts (place environment)
  (declare (ignore environment))
  (values nil place))

;; A definition or a call that the language says cannot be. On the machine
;; the kernel makes a PROGRAM-ERROR with the words of lisp/clos.lisp in it;
;; here that is a condition of that type which says them.
(cl:define-condition wrong-program-error (cl:program-error)
  ((words :initarg :words :reader wrong-program-words))
  (:report (lambda (condition stream) (write-string (wrong-program-words condition) stream))))

(defun wrong-program (control &rest arguments)
  (cl:error 'wrong-program-error :words (apply #'format nil control arguments)))

;; Something with a name that is not there: a class, a type, a method
;; combination. On the machine the kernel makes a CELL-ERROR that keeps
;; the name, with the words of lisp/clos.lisp in it; here that is a
;; condition of that type which says them.
(cl:define-condition missing-error (cl:cell-error)
  ((words :initarg :words :reader missing-words))
  (:report (lambda (condition stream) (write-string (missing-words condition) stream))))

(defun missing (name control &rest arguments)
  (cl:error 'missing-error :name name :words (apply #'format nil control arguments)))

;; Under SBCL no name is a declaration's by this system's PROCLAIM.
(defun no-declaration (name what)
  (declare (ignore what))
  name)

(defun install-function (name function)
  (setf (fdefinition name) function))

;; SBCL's printer asks SBCL's PRINT-OBJECT, which for the structures of a
;; type that is named here, and for the conditions of one, asks the one of
;; lisp/clos.lisp. The kernel's printer does the same thing by a mark on
;; the name (kernel/lisp/print.c). The three names that stand for every
;; structure, every function and all of them are left alone here: a method
;; of SBCL's own PRINT-OBJECT for one of those would be asked for
;; everything that SBCL itself writes, these tests among it. What a method
;; for one of the three does is asked of a kernel.
(defun printed-by-method (name)
  (unless (member name '(structure-object function t))
    (eval `(cl:defmethod cl:print-object ((object ,name) stream)
             (print-object object stream)))))

;; What a condition's report says, run the way SBCL's own printer runs it,
;; but without a trip through PRINT-OBJECT. A CLOS method of ours puts a
;; bridge on SBCL's PRINT-OBJECT (see PRINTED-BY-METHOD), so a plain
;; PRINC-TO-STRING of a condition that has such a method would reach that
;; method again and never stop. We find the report on the condition's
;; classoid chain, most specific first, and run it ourselves.
(defun condition-report-text (object)
  (let* ((classoid (sb-kernel::classoid-of object))
         (layout (sb-kernel::classoid-layout classoid))
         (chain (cons classoid
                      (map 'list #'sb-kernel::layout-classoid
                           (reverse (sb-kernel::layout-inherits layout)))))
         (report (loop for link in chain
                       for found = (and (cl:typep link 'sb-kernel::condition-classoid)
                                        (sb-kernel::condition-classoid-report link))
                       when found return found)))
    (cond ((functionp report)
           (with-output-to-string (stream) (funcall report object stream)))
          ((stringp report) report)
          (t (format nil "#<~S>" (cl:type-of object))))))

(defun plain-text (object)
  (cond ((cl:typep object 'cl:structure-object)
         (with-output-to-string (stream)
           (sb-kernel:default-structure-print object stream 0)))
        ;; A condition written for a person is what its report says, which
        ;; the kernel runs by %CONDITION-TEXT (issue #302). Escaped, it is its
        ;; type and its slots, the way the kernel's printer writes one with
        ;; nobody to ask.
        ((cl:typep object 'cl:condition)
         (if cl:*print-escape*
             (format nil "#<~S~{ :~A ~S~}>" (cl:type-of object)
                     (loop for slot in (sb-mop:class-slots (cl:class-of object))
                           for name = (sb-mop:slot-definition-name slot)
                           when (cl:slot-boundp object name)
                             append (list name (cl:slot-value object name))))
             (condition-report-text object)))
        ((cl:typep object 'carrier)
         (prin1-to-string (carrier-plain object)))
        (t (prin1-to-string object))))

;; Where an object lies. On the machine that is a number which the object
;; keeps, since nothing in its heap moves. SBCL's collector moves what it
;; keeps, so SBCL's own address of an object is not that: here an object
;; is given a number the first time that it is asked for, one that looks
;; like an address of the machine's heap, a multiple of eight above where
;; that heap begins, and it has the same one whenever it is asked for
;; again. NIL lies where the heap begins, and an integer, a character or
;; a single float lies nowhere, as on the machine.
(defvar *addresses* (make-hash-table :test 'eq :weakness :key))
(defvar *last-address* #x400000000000)

(defun address-of (object)
  (cond ((cl:typep object '(or cl:integer cl:character cl:single-float)) nil)
        ((null object) #x400000000000)
        ((gethash object *addresses*))
        (t (setf (gethash object *addresses*) (incf *last-address* 24)))))
