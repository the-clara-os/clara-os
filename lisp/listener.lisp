;;;; listener.lisp: read, evaluate, print
;;;;
;;;; The listener reads what is typed on the console, a line at a time,
;;;; evaluates every form as soon as it is whole, and prints what the form
;;;; gives: its values, one to a line, or the condition that nothing
;;;; handled, as it reads for a person. A mistake at the prompt costs a
;;;; line of text and nothing more.
;;;;
;;;; It reads from *STANDARD-INPUT* and writes to *STANDARD-OUTPUT*, which
;;;; on ClaraOS are the console (lisp/console.lisp): what is typed on the
;;;; serial port, or on a keyboard. A listener in a window binds the two to
;;;; the window's stream, and is this one all the same (lisp/terminal.lisp).
;;;; A question that a form asks (Y-OR-N-P) is asked on *QUERY-IO*, which is
;;;; the console's stream here and the window's there, wherever the form
;;;; has made the other two lead.
;;;; Under SBCL the tests in lisp/host/ run it on strings.
;;;;
;;;; What was typed is gone once it has been evaluated, and what it defined
;;;; is in the heap and nowhere else. So whoever wants to keep the text of
;;;; what is typed is told of every form that went well (*RECORD*): that is
;;;; how what is defined at a prompt gets written down (lisp/system.lisp).

(defpackage "CLARA.LISTENER"
  (:use "COMMON-LISP")
  (:export "RUN" "ANSWER" "READ-AND-ANSWER" "ANSWER-LINES" "*RECORD*" "*BEGUN*"))
(in-package "CLARA.LISTENER")

;; What READ-FROM-STRING gives when no form is left: a cons, which is EQ to
;; nothing that a text can be read as.
(defvar *nothing* (list 'nothing))

;; A function that is called with every form that was typed and evaluated
;; without an error, the text that the form was read from, and the name of
;; the package that it was read in; or NIL, when nobody wants to know.
(defvar *record* nil)

;; While the listener reads a line, the text that the line goes on from:
;; what the lines before it began and did not finish, or a string with
;; nothing in it when the line is the first of something. Whoever gives the
;; listener its lines can look here, which is how a window knows which
;; parentheses of a form of several lines belong together
;; (lisp/terminal.lisp). At any other time it is NIL: a line that is read
;; then is some program's, and goes on from nothing.
(defvar *begun* nil)

;; A form: evaluated, and its values printed, each on a line of its own.
;; An error is said and goes no further; so does a heap that is full, and
;; Ctrl-C, which are no errors and stop a computation all the same. T when
;; the form went well.
;;
;; The restart ABORT is in force meanwhile, and gives the form up: for
;; (abort) in what was typed, and for BREAK and INVOKE-DEBUGGER, which end
;; there for as long as there is no debugger to end in. And an error that
;; nothing in the form handled goes to the function in *DEBUGGER-HOOK*
;; when somebody has put one there, before it is said.
(defun answer (form)
  (let ((well nil))
    (restart-case
        (handler-case
            (handler-bind ((error (lambda (condition)
                                    (when *debugger-hook*
                                      (invoke-debugger condition)))))
              (dolist (value (multiple-value-list (eval form)))
                (fresh-line)
                (prin1 value))
              (setq well t))
          (serious-condition (condition)
            (fresh-line)
            (format t "error: ~A" condition)))
      (abort ()
        :report "Give up what was typed and go back to the prompt."
        nil))
    (fresh-line)
    well))

;; The forms of a text, each answered as soon as it has been read. What is
;; returned is the text that is still to be read: the beginning of a form
;; that the next line may finish, or nothing. A text that cannot be read
;; is dropped, with the reason: and so is one with a form after #. in it
;; that fails as the text is read, whatever the error is.
(defun read-and-answer (text)
  (let ((start 0))
    (loop
      (let ((package (package-name *package*)))
        (multiple-value-bind (form position)
            (handler-case (read-from-string text nil *nothing* :start start)
              (end-of-file ()
                (return (subseq text start)))
              (error (condition)
                (fresh-line)
                (format t "error: ~A~%" condition)
                (return "")))
          (when (eq form *nothing*)
            (return ""))
          (when (and (answer form) *record*)
            (funcall *record* form (subseq text start position) package))
          (setq start position))))))

;; Read and answer until the input ends. Ctrl-C at the prompt gives up the
;; line and the form that it was to go on.
(defun answer-lines ()
  (let ((text ""))
    (loop
      (write-string (if (zerop (length text)) "> " "  "))
      (let ((line (handler-case (let ((*begun* text))
                                  (read-line *standard-input* nil))
                    (clara:keyboard-interrupt () :given-up))))
        (cond ((null line)
               (terpri)
               (when (plusp (length text))
                 (write-line "the input ended in the middle of a form"))
               (return))
              ((eq line :given-up)
               (setq text ""))
              (t
               (setq text (read-and-answer (concatenate 'string text line (string #\Newline))))))))))

;; The listener of the console. CONDITION is for the substrate, which
;; starts it again when a condition has come all the way out of it, and
;; says which.
(defun run (&optional condition)
  (if condition
      (progn
        (fresh-line)
        (format t "error: ~A~%" condition))
      (write-line "clara: reading the serial port and the keyboard: a form is evaluated, Ctrl-C stops it, Ctrl-D ends"))
  (answer-lines))
