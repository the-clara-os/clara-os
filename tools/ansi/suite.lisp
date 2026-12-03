;;;; suite.lisp: what the ANSI test suite is, as SBCL reads it and loads it
;;;;
;;;; tools/ansi/run.py runs this under SBCL, in the suite's directory, with
;;;; the file to write as its one argument. It writes a line for each thing
;;;; that the runner has to know and that only a Common Lisp can say:
;;;;
;;;;   file <path>          a file of the suite, and after it
;;;;   form <begin> <end>   each form at its top level: where what came
;;;;                        before it ends, and where it ends, in bytes
;;;;   chapter <directory>  a chapter that the suite loads, and after it
;;;;   test <name>          each test that loading the chapter defined
;;;;
;;;; The forms are found with *READ-SUPPRESS*, so nothing of a file is made
;;;; sense of here: a form that #+ or #- leaves out for SBCL lies in the
;;;; stretch of the form after it, and ClaraOS's own reader decides about
;;;; it. The tests are the suite's own list, once its own loader has run, a
;;;; chapter at a time, so that every test has its chapter. That is the
;;;; count that ClaraOS is held to: a test that it never comes to define
;;;; is a test that it does not pass.

(defvar *told* (open (second sb-ext:*posix-argv*) :direction :output :if-exists :supersede
                                                  :external-format :utf-8))

;;; Every file, and every form in it. A file is read in Latin-1, where a
;;; character is a byte, so that a place in it is a count of bytes.
(dolist (path (sort (mapcar #'enough-namestring (directory "**/*.lsp")) #'string<))
  (format *told* "file ~A~%" path)
  (with-open-file (in path :external-format :latin-1)
    (let ((*read-suppress* t))
      (loop for begin = (file-position in)
            until (eq (read in nil in) in)
            do (format *told* "form ~D ~D~%" begin (file-position in))))))

;;; The suite compiles some of its files and loads what comes of that. What
;;; another SBCL compiled there is of no use to this one, so the compiled
;;; files go first, as the suite's own doit.lsp has them go.
(mapc #'delete-file (directory (make-pathname :directory '(:relative :wild-inferiors) :name :wild
                                              :type (pathname-type (compile-file-pathname "rt.lsp")))))

;;; The suite's loader, as far as the tests: gclload1.lsp loads what all
;;; of them need, and gclload2.lsp is a list of chapters, each a LOAD.
(setq *compile-verbose* nil *compile-print* nil *load-verbose* nil)
(load "gclload1.lsp")
(let ((seen 0) (*package* *package*))
  (with-open-file (in "gclload2.lsp")
    (loop for form = (read in nil in)
          until (eq form in)
          do (eval form)
             (when (and (consp form) (eq (first form) 'load))
               (format *told* "chapter ~A~%" (subseq (second form) 0 (position #\/ (second form))))
               (let ((entries (cdr regression-test::*entries*)))
                 (dolist (entry (nthcdr seen entries))
                   (let ((name (regression-test::name entry)))
                     (format *told* "test ~A~%" (if (symbolp name) (symbol-name name) (prin1-to-string name)))))
                 (setq seen (length entries)))))))
(close *told*)
