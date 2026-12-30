;;;; tools/host/emma-walk.lisp: the counts of the Emma key walk, per seed
;;;;
;;;; usage: sbcl --script tools/host/emma-walk.lisp [first last]   (from the tree's top)
;;;;
;;;; It reads lisp/host/tests.lisp and evaluates its forms up to the one
;;;; that defines EMMA-KEY-WALK -- the sources and the test helpers that the
;;;; walk needs -- and then runs the walk for each seed from FIRST to LAST
;;;; (1 to 30 by default) at 1,400 steps, and prints every counter. The
;;;; walk's thresholds in lisp/host/tests.lisp are half of the least count
;;;; or less, of those seeds (issue #733, #721): run this after a change to
;;;; the keys of the walk, write down each count, and set each threshold
;;;; again. The watchdog and the final (sb-ext:exit) of tests.lisp are left
;;;; out, and the rest of the file after the walk does not run.

(defvar *tests* (merge-pathnames "../../lisp/host/tests.lisp"
                                 (make-pathname :name nil :type nil :defaults *load-truename*)))

(defun walk-counter-defined-p (form)
  (and (consp form) (eq (car form) 'defun)
       (symbolp (cadr form)) (string= (symbol-name (cadr form)) "EMMA-KEY-WALK")))

(defun skip-p (form)
  "The watchdog thread (a 180 s timer) and the final exit of the suite."
  (and (consp form)
       (member (prin1-to-string (car form))
               '("SB-THREAD:MAKE-THREAD" "SB-EXT:EXIT") :test #'string=)))

(defun prelude ()
  "Evaluate tests.lisp up to and including the EMMA-KEY-WALK definition."
  (with-open-file (in *tests*)
    (let ((*package* (find-package "COMMON-LISP-USER"))
          (*load-truename* (truename *tests*))
          (*load-pathname* *tests*)
          (eof '#:eof))
      (loop
        (let ((form (read in nil eof)))
          (when (eq form eof)
            (error "emma-walk: tests.lisp has no EMMA-KEY-WALK to run"))
          (unless (skip-p form)
            (handler-case (eval form)
              (serious-condition (c)
                (format *error-output* "emma-walk: a form before the walk failed: ~A~%" c))))
          (when (walk-counter-defined-p form)
            (return)))))))

(defun main ()
  (prelude)
  (let* ((args (cdr sb-ext:*posix-argv*))
         (first (if (first args) (parse-integer (first args)) 1))
         (last (if (second args) (parse-integer (second args)) 30))
         (walk (find-symbol "EMMA-KEY-WALK" "CLARA.TESTS"))
         (names (mapcar (lambda (s) (intern (symbol-name s) "CLARA.TESTS"))
                        '(apart wrong pixels most colored hinted deepest guided begun lit taken laid-out
                          found around alone missed unsaid backward exact typed given-up offered placed
                          replacing replaced)))
         (least (make-hash-table)))
    (format t "~&seed~{ ~8A~}~%" names)
    (loop for seed from first to last
          for counts = (funcall walk seed 1400)
          do (format t "~4D~{ ~8D~}~%" seed
                     (mapcar (lambda (name)
                               (let ((v (cdr (assoc name counts))))
                                 (setf (gethash name least)
                                       (min v (gethash name least most-positive-fixnum)))
                                 v))
                             names)))
    (format t "~&least~{ ~8D~}~%" (mapcar (lambda (name) (gethash name least)) names))
    (format t "half ~{ ~8D~}~%" (mapcar (lambda (name) (floor (gethash name least) 2)) names))
    (finish-output)))

(main)
(sb-ext:exit :code 0)
