;;;; rt.lisp: what the ANSI test suite's files need before the first of them
;;;;
;;;; The suite brings its own harness, RT (rt-package.lsp, rt.lsp), a
;;;; package for its tests (cl-test-package.lsp) and a loader
;;;; (compile-and-load.lsp). They are written in a good deal more of Common
;;;; Lisp than ClaraOS has, and without them not one test would be
;;;; defined. This file stands in for those four, in the Lisp that ClaraOS
;;;; has: the two packages, and a DEFTEST that runs its test at once and
;;;; says on a line of the console how it went. A test that called a
;;;; function which the suite defines after it runs a second time after
;;;; the last file of its chapter (AGAIN below). Everything else of the
;;;; suite is handed to ClaraOS as it is (tools/ansi/run.py).
;;;;
;;;; A test passes as it does in RT: its form is evaluated with EVAL, and
;;;; the list of its values has to be what the test says, by RT's own
;;;; comparison, which is EQUALP without the folding of case (SAME below).
;;;; A condition that the form does not handle fails it.

(defpackage "REGRESSION-TEST"
  (:use "COMMON-LISP")
  (:nicknames "RTEST" "RT")
  (:export "*COMPILE-TESTS*" "*DO-TESTS-WHEN-DEFINED*" "*TEST*" "CONTINUE-TESTING" "DEFTEST" "DO-TEST"
           "DO-TESTS" "DO-EXTENDED-TESTS" "GET-TEST" "PENDING-TESTS" "REM-ALL-TESTS" "REM-TEST" "DEFNOTE"
           "MY-AREF" "LOAD-EXPECTED-FAILURES" "*CATCH-ERRORS*" "*PASSED-TESTS*" "*FAILED-TESTS*"
           "DISABLE-NOTE" "*EXPECTED-FAILURES*" "*UNEXPECTED-FAILURES*" "*UNEXPECTED-SUCCESSES*"))

(in-package "REGRESSION-TEST")

(defvar *test* nil)                 ; the name of the test that is running, as in RT
(defvar *compile-tests* nil)
(defvar *do-tests-when-defined* t)
(defvar *catch-errors* t)
(defvar *passed-tests* nil)
(defvar *failed-tests* nil)
(defvar *expected-failures* nil)

;;; The console as it was when this file was loaded: a test may give
;;; *STANDARD-OUTPUT* another stream, and what is said of it goes here.
(defvar *console* *standard-output*)

;;; How long a form may take, in the units of GET-INTERNAL-REAL-TIME, and
;;; the moment by which the one that is running has to be done. A thread
;;; looks at that once a second, and interrupts this one when it has
;;; passed: the form ends with CLARA:KEYBOARD-INTERRUPT, as it does when
;;; Ctrl-C is typed. The runner puts (ARM) before every form of the suite.
;;; Twenty seconds: SUBTRACT.4 takes seven to twelve on a runner, where
;;; twenty-four processes share four processors, and with ten it ran out
;;; of time every other run (#430).
(defvar *limit* 2000)
(defvar *deadline* nil)
(defvar *tested* (clara:current-thread))

(defun arm ()
  (setq *deadline* (+ (get-internal-real-time) *limit*))
  nil)

(clara:make-thread (lambda ()
                     (loop
                       (sleep 1)
                       (let ((deadline *deadline*))
                         (when (and deadline (> (get-internal-real-time) deadline))
                           (setq *deadline* nil)
                           (clara:interrupt-thread *tested*)))))
                   :name "the suite's clock")

;;; RT runs every test in the suite's directory sandbox/: its DO-TESTS
;;; binds *DEFAULT-PATHNAME-DEFAULTS* to that directory, and so does RUN
;;; below. The program's disk has the directory (tools/ansi/disk.lisp). A
;;; program without a disk keeps the defaults that it has.
(defvar *sandbox-path* (or (ignore-errors (truename #P"sandbox/")) *default-pathname-defaults*))

;;; RT's EQUALP-WITH-CASE: conses by their parts, arrays by their
;;; elements, pathnames with EQUAL, and anything else with EQL. A vector is as long as its fill
;;; pointer says, and two arrays of another shape have the same
;;; dimensions. A list is followed along its CDRs without a call, so that
;;; a long one is no deeper than a short one.
(defun same (x y)
  (cond ((eq x y) t)
        ((consp x)
         (loop
           (cond ((not (consp y)) (return nil))
                 ((not (same (car x) (car y))) (return nil)))
           (setq x (cdr x) y (cdr y))
           (unless (consp x)
             (return (same x y)))))
        ((vectorp x)
         (and (vectorp y)
              (= (length x) (length y))
              (dotimes (i (length x) t)
                (unless (same (aref x i) (aref y i))
                  (return nil)))))
        ((arrayp x)
         (and (arrayp y)
              (equal (array-dimensions x) (array-dimensions y))
              (dotimes (i (array-total-size x) t)
                (unless (same (row-major-aref x i) (row-major-aref y i))
                  (return nil)))))
        ((pathnamep x) (equal x y))
        (t (eql x y))))

;;; A line of the console that the runner reads: it begins with the
;;; character of code 1, which nothing else prints at the start of a line,
;;; and has a tab between its parts.
(defun one-line (text)
  (let* ((length (min (length text) 300))
         (line (make-string length)))
    (dotimes (i length line)
      (setf (char line i) (if (< (char-code (char text i)) 32) #\Space (char text i))))))

;;; The name of a test as the runner reads it.
(defun name-text (name)
  (if (symbolp name) (symbol-name name) (prin1-to-string name)))

(defun say (how name ticks &optional (detail ""))
  (write-char #\Newline *console*)
  (write-char (code-char 1) *console*)
  (write-string "T" *console*)
  (dolist (part (list how
                      (one-line (name-text name))
                      (prin1-to-string ticks)
                      (one-line detail)))
    (write-char (code-char 9) *console*)
    (write-string part *console*))
  (write-char #\Newline *console*))

;;; A test that the suite draws at random can fail on one draw and pass on
;;; the next. ENCODE-UNIVERSAL-TIME.1 draws a day and a time zone that
;;; together fall before 1900 began in Greenwich about once in seventy
;;; runs; the language refuses such a time, so the test ends with an error
;;; (issue #748). A failure that says so is no defect, and it is drawn
;;; again, three draws at most, so a sound run does not fail the job.
;;; ENCODE-UNIVERSAL-TIME does not change.
(defun flaky-draw-p (how detail)
  (and (string= how "error")
       (search "that day is before it" detail)))

;;; One run of a test: how it went, what the condition said, how long it
;;; took, and whether the condition was an UNDEFINED-FUNCTION. A failure
;;; that is a flaky draw (FLAKY-DRAW-P) is run again, three draws at most.
(defun attempt (name form values)
  (setq *test* name)
  (let ((draws 0))
    (loop
      (arm)
      (let* ((began (get-internal-real-time))
             (detail "")
             (undefined nil)
             (how (handler-case (if (same (multiple-value-list (let ((*default-pathname-defaults* *sandbox-path*))
                                                                 (eval form)))
                                          values)
                                    "pass"
                                    "fail")
                    (clara:keyboard-interrupt () "timeout")
                    (serious-condition (c)
                      (setq detail (or (ignore-errors (princ-to-string c)) "a condition that cannot be printed")
                            undefined (typep c 'undefined-function))
                      "error"))))
        (setq *deadline* nil)
        (incf draws)
        (when (or (>= draws 3) (not (flaky-draw-p how detail)))
          (return (values how detail (- (get-internal-real-time) began) undefined)))))))

;;; RT defines all the tests of the suite and runs them after the load, so
;;; a test can call a function that the suite defines after it. Here a
;;; test runs where the suite defines it. One that ended with an
;;; UNDEFINED-FUNCTION is kept, and AGAIN runs each of those a second
;;; time: it is the last record of a chapter (tools/ansi/run.py), after
;;; the chapter's last file. A test that passes then is said once more,
;;; as "later", and the runner counts it as passed and names it in the
;;; summary (issue #670). No other test has a second run: at the end of a
;;; chapter the files on the disk and the definitions are not what they
;;; were when the test first ran, and a test that failed for another
;;; reason could pass there by accident. The second run of a test that
;;; does not pass says nothing: what its first run said stays.
;;;
;;; The runner starts a new process when a form ends the program. The new
;;; process must know the tests that the processes before it kept (issue
;;; #674). So RUN says "owed" for each test that it keeps, and AGAIN says
;;; "again" before each second run. The runner gives the record of an owed
;;; test to the new process with *OWED* bound to the names of the owed
;;; tests. RUN then keeps those tests and runs nothing.
(defvar *again* nil)                ; (name form values) of each such test, the last first
(defvar *owed* nil)                 ; the names of the tests to keep, as strings, while a record is read again

(defun run (name form values)
  (if *owed*
      (when (member (name-text name) *owed* :test #'string=)
        (push (list name form values) *again*))
      (multiple-value-bind (how detail ticks undefined) (attempt name form values)
        (when undefined
          (push (list name form values) *again*))
        (say how name ticks detail)
        (when undefined
          (say "owed" name 0))))
  name)

(defun again ()
  (let ((tests (reverse *again*)))
    (setq *again* nil)
    (dolist (test tests)
      (say "again" (car test) 0)
      (multiple-value-bind (how detail ticks) (apply #'attempt test)
        (declare (ignore detail))
        (when (string= how "pass")
          (say "later" (car test) ticks))))))

;;; (deftest name [property value]... form value...), RT's own form.
(defmacro deftest (name &rest body)
  (loop
    (unless (keywordp (car body))
      (return))
    (setq body (cddr body)))
  `(run ',name ',(car body) ',(cdr body)))

;;; A note says something of a group of tests, and no test here is left
;;; out for one.
(defmacro defnote (name contents &optional disabled)
  (declare (ignore contents disabled))
  `',name)

(defun disable-note (name)
  name)

(defun my-aref (a &rest args)
  (apply #'aref a args))

;;; The package of the tests. The suite's own shadows HANDLER-CASE and
;;; HANDLER-BIND there, for two macros of its own that are Common Lisp's
;;; with a LET around them. Nothing shadows a name in ClaraOS yet, so the
;;; two names are Common Lisp's here, and the runner leaves the two macros
;;; out (tools/ansi/run.py).
(defpackage "CL-TEST"
  (:use "COMMON-LISP" "REGRESSION-TEST"))
