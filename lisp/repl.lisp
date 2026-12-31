;;;; repl.lisp: read, evaluate, print
;;;;
;;;; The REPL reads what is typed on the console, a line at a time,
;;;; evaluates every form as soon as it is whole, and prints what the form
;;;; gives: its values, one to a line, or the condition that nothing
;;;; handled, as it reads for a person. A mistake at the prompt costs a
;;;; line of text and nothing more.
;;;;
;;;; It reads from *STANDARD-INPUT* and writes to *STANDARD-OUTPUT*, which
;;;; on ClaraOS are the console (lisp/console.lisp): what is typed on the
;;;; serial port, or on a keyboard. A REPL in a window binds the two to
;;;; the window's stream, and is this one all the same (lisp/terminal.lisp).
;;;; A question that a form asks (Y-OR-N-P) is asked on *QUERY-IO*, which
;;;; stands for *TERMINAL-IO*: the console's stream here and the window's
;;;; there, wherever the form has made the other two lead. A warning is
;;;; written there too (*ERROR-OUTPUT*), and the debugger speaks there
;;;; (*DEBUG-IO*).
;;;; Under SBCL the tests in lisp/host/ run it on strings.
;;;;
;;;; What was typed is gone once it has been evaluated, and what it defined
;;;; is in the heap and nowhere else. So whoever wants to keep the text of
;;;; what is typed is told of every form that went well (*RECORD*): that is
;;;; how what is defined at a prompt gets written down (lisp/system.lisp).
;;;;
;;;; A REPL that is told to (*DEBUGGER*) does not give a form up when it
;;;; fails. It stops where the form failed, in the debugger, which is the
;;;; second half of this file: the restarts that are in force can be chosen
;;;; there, the calls that led to the failure looked at, and forms be
;;;; evaluated with everything as the failure left it.

(defpackage "CLARA.REPL"
  (:nicknames "CLARA.LISTENER") ; the old name, so a user file that names clara.listener:*record* is still read (issue #100)
  (:use "COMMON-LISP")
  (:export "RUN" "ANSWER" "READ-AND-ANSWER" "ANSWER-LINES" "*RECORD*" "*BEGUN*" "*ENDED*" "*DEBUGGER*" "DEBUGGER"))
(in-package "CLARA.REPL")

;; What READ-FROM-STRING gives when no form is left: a cons, which is EQ to
;; nothing that a text can be read as.
(defvar *nothing* (list 'nothing))

;; A function that is called with every form that was typed and evaluated
;; without an error, the text that the form was read from, and the name of
;; the package that it was read in; or NIL, when nobody wants to know.
(defvar *record* nil)

;; While the REPL reads a line, the text that the line goes on from:
;; what the lines before it began and did not finish, or a string with
;; nothing in it when the line is the first of something. Whoever gives the
;; REPL its lines can look here, which is how a window knows which
;; parentheses of a form of several lines belong together
;; (lisp/terminal.lisp). At any other time it is NIL: a line that is read
;; then is some program's, and goes on from nothing.
(defvar *begun* nil)

;; The line that a REPL reads has its Enter: a window says so when it
;; takes the Enter (NEXT-CODE of lisp/terminal.lisp). A Ctrl-C that comes
;; after that and before the line is handed over is for the form of the
;; line, which was whole. The REPL says "error: interrupted from the
;; keyboard" for it, as it does for a form that is stopped (issue #444,
;; 0.0.345). Before that, the REPL gave such a line up and said
;; nothing. A Ctrl-C while the line is typed gives the line up, as before.
(defvar *ended* nil)

;; Whether a form that fails in a REPL ends up in the debugger: with
;; NIL the error is said and the form is given up, which is how the console
;; begins, and a REPL in a window binds it to T (lisp/terminal.lisp).
;; It is asked where the form fails, so a form can set it for itself.
(defvar *debugger* nil)

;; While a REPL evaluates a form: the restart that gives the form up
;; and goes back to the REPL's prompt, and how many debuggers the form
;; is in, one inside the other.
(defvar *top* nil)
(defvar *level* 0)

;; And where the REPL's own calls end, the place of the innermost of
;; them (issue #458): the debugger leaves only a call inside the form.
;; NIL where no form of a REPL's or of a thread's runs.
(defvar *outside* nil)

;; True in a thread while it makes the thread of a program: an application
;; or a command of the launcher (issue #454, below).
(defvar *program* nil)

;; NIL, or the function of a condition that gives the thread that has it a
;; debugger of its own (lisp/terminal.lisp).
(defvar *window-debugger* nil)

;; In a thread that runs inside RUN-DEBUGGED: the restart that ends it, and
;; the error that it is in the debugger for.
(defvar *thread-end* nil)
(defvar *failure* nil)

;; That restart, when this thread is in a form of a REPL's.
(defun top ()
  (and *top* (find-restart *top*)))

;; What a REPL does with an error that nothing in a form handled, where
;; it was signalled and before anything is left: it goes to
;; INVOKE-DEBUGGER when the function in *DEBUGGER-HOOK* or the debugger
;; is to have it, and otherwise on, to be said.
(defun unhandled (condition)
  (when (or *debugger-hook* (and *debugger* (top)))
    (invoke-debugger condition)))

;; What a REPL does with Ctrl-C in a form, where the form stands at a
;; safe point: the debugger has it when the REPL is to have one, and
;; otherwise it goes on, to be said, as before (issue #453). The debugger
;; offers CONTINUE too, which goes on with the form from that safe point
;; (CLARA::%INTERRUPTED, issue #725), except in a long sum, which can call
;; no Lisp: there the form cannot go on, and the debugger offers ABORT.
(defun interrupted (condition)
  (when (and *debugger* (top))
    (invoke-debugger condition)))

;; The values of a form that was typed, in a list. Common Lisp keeps ten
;; variables for a prompt, and this is where they are set: - is the form
;; while it is evaluated, + ++ and +++ are the last three forms, * ** and
;; *** the first value of each, and / // and /// the lists of all their
;; values. A form that fails moves the forms along and leaves the values,
;; as SBCL's prompt does. A form becomes + when it ends, so one that
;; stopped in the debugger comes after the forms that were typed there.
;; This is a macro so that the REPL has no call of its own between a
;; form and ANSWER: the debugger lists the calls that led to an error.
;; AS, when it is there, is what is evaluated in the place of the form:
;; the debugger's way of giving a form the variables of a call.
(defmacro evaluated (form &optional (as nil given))
  (let ((typed (gensym)) (values (gensym)))
    `(let ((,typed ,form))
       (setq - ,typed)
       (unwind-protect
            (let ((,values (multiple-value-list (eval ,(if given as typed)))))
              (setq /// // // / / ,values
                    *** ** ** * * (car ,values))
              ,values)
         (setq +++ ++ ++ + + ,typed)))))

;; A form: evaluated, and its values printed, each on a line of its own.
;; An error is said and goes no further; so does a heap that is full, and
;; Ctrl-C, which are no errors and stop a computation all the same. T when
;; the form went well. With the debugger, an error and Ctrl-C stop there
;; first.
;;
;; The restart ABORT is in force meanwhile, and gives the form up: for
;; (abort) in what was typed, for whoever chooses it in the debugger, and
;; for BREAK and INVOKE-DEBUGGER where there is no debugger to end in. And
;; an error that nothing in the form handled goes to the function in
;; *DEBUGGER-HOOK* when somebody has put one there, and then to the
;; debugger when the REPL has one, before it is said (UNHANDLED).
(defun answer (form)
  (let ((well nil))
    (restart-case
        (handler-case
            (handler-bind ((error #'unhandled) (clara:keyboard-interrupt #'interrupted))
              (let ((*top* (find-restart 'abort)) (*level* 0)
                    (*outside* #+clara (car (cl::%call-places)) #-clara nil))
                (dolist (value (evaluated form))
                  (fresh-line)
                  (prin1 value)))
              (setq well t))
          (serious-condition (condition)
            (fresh-line)
            (format t "error: ~A" condition)
            ;; Compiled code keeps a variable until its function returns. The condition of a
            ;; full heap lies at the end of the heap, and the collection below is to free it.
            (setq condition nil)))
      (abort ()
        :report "Give up what was typed and go back to the prompt."
        nil))
    (fresh-line)
    ;; Between two forms nothing of the form before is held here: what it left is freed before
    ;; the next form makes something behind it (issue #538).
    #+clara (cl::%collect-between)
    well))

;; The forms of a text, each answered as soon as it has been read. What is
;; returned is the text that is still to be read: the beginning of a form
;; that the next line may finish, or nothing. A text that cannot be read
;; is dropped, with the reason: and so is one with a form after #. in it
;; that fails as the text is read, whatever the error is.
;;
;; Such a form is evaluated when the reader comes to it, and the reader
;; comes to it again when the text is back here with the line that was
;; typed next. It is not evaluated again then: GIVEN goes with the text
;; that is still to be read, and has what its forms gave so far
;; (CLARA:READ-TYPED).
(defun read-and-answer (text given)
  (let ((start 0))
    (loop
      (let ((package (package-name *package*)))
        (multiple-value-bind (form position)
            (handler-case (clara:read-typed text given nil *nothing* :start start)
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
;; line and the form that it was to go on, with what the reader has of it.
;; What a form left unread of a line that it asked for is forgotten at the
;; prompt (READ-CHAR): the next line that is typed is the next to be read.
;; Every REPL begins with the ten variables of a prompt at NIL and
;; keeps its own from there, so * in one window is that window's last value.
;;
;; Ctrl-C can arrive after Enter and before ANSWER evaluates the form: while
;; the reader reads the line, or while a form after #. runs. A full heap can
;; stop the reader there too. The REPL reports such a condition, drops
;; the line and continues with its ten variables. Before 0.0.244 the
;; condition left the REPL, and the kernel started a new one.
(defun answer-lines ()
  (let ((text "") (given (list nil))
        (* nil) (** nil) (*** nil) (+ nil) (++ nil) (+++ nil) (/ nil) (// nil) (/// nil) (- nil))
    (loop
      (handler-case
          (loop
            (write-string (if (zerop (length text)) "> " "  "))
            (clear-input *standard-input*)
            (let* ((*ended* nil)
                   (line (handler-case (let ((*begun* text))
                                         (read-line *standard-input* nil))
                           (clara:keyboard-interrupt (condition)
                             (if *ended* (list condition) :given-up)))))
              (cond ((null line)
                     (terpri)
                     (when (plusp (length text))
                       (write-line "the input ended in the middle of a form"))
                     (return-from answer-lines))
                    ((eq line :given-up)
                     (setq text "" given (list nil)))
                    ((consp line)               ; Ctrl-C after the Enter: the line was whole (*ENDED*)
                     (fresh-line)
                     (format t "error: ~A~%" (car line))
                     (setq text "" given (list nil)))
                    (t
                     (setq text (read-and-answer (concatenate 'string text line (string #\Newline)) given))))))
        (serious-condition (condition)
          (fresh-line)
          (format t "error: ~A~%" condition)
          (setq text "" given (list nil)))))))

;; The REPL of the console. CONDITION is for the substrate, which
;; starts it again when a condition has come all the way out of it, and
;; says which.
(defun run (&optional condition)
  (if condition
      (progn
        (fresh-line)
        (format t "error: ~A~%" condition))
      (write-line "clara: reading the serial port and the keyboard: a form is evaluated, Ctrl-C stops it, Ctrl-D ends"))
  (answer-lines))

;;; The debugger
;;;
;;; Where a form of a REPL's ends up, when the REPL is to have a
;;; debugger, with an error that nothing handled, with BREAK and with
;;; INVOKE-DEBUGGER: the function that INVOKE-DEBUGGER calls, with the
;;; condition (CLARA:PROVIDE-DEBUGGER, lisp/boot.lisp). The form has not
;;; been left then. So the debugger says what happened and which restarts
;;; are in force, and reads lines as a REPL does, on *DEBUG-IO*, the
;;; terminal that the thread is at: the number of a restart or its name
;;; invokes the restart, which is the way out; the name of a command does
;;; what the command is for; and anything else is a form, which is
;;; evaluated where the first one stopped, with what that one had bound
;;; still bound, and written down like a form of the REPL's when it
;;; defines something. A form that fails there is in a debugger of its
;;; own, one level deeper, whose first restart goes back to this one.
;;; The way it speaks is SBCL's, whose debugger this one is made after.
;;;
;;; It knows the calls that led to where it was entered (CLARA:BACKTRACE):
;;; which function was called with which arguments, the innermost call
;;; first, each with a number. One of them is the one that is looked at,
;;; whose number the prompt begins with. A form is evaluated with what is
;;; bound, and with the variables of the call that is looked at by their
;;; names: the compiler writes down the names of a function's variables by
;;; their places, and the substrate reads and writes the variables of a
;;; call by its place on the stack and theirs (issue #456).

;; The commands, by the names that they are typed with.
(defvar *commands* '("HELP" "?" "ERROR" "RESTART" "TOPLEVEL" "TOP"
                     "BACKTRACE" "DOWN" "D" "UP" "U" "FRAME" "F" "BOTTOM" "B" "PRINT" "P" "LIST-LOCALS" "L"
                     "RETURN" "RESTART-FRAME" "STEP" "NEXT" "OUT"))

(defvar *help*
  '("A form that is typed here is evaluated where the first one stopped, with"
    "what that one had bound and with the variables of the call that is looked"
    "at, and its values are written. A number or a name that is typed by itself"
    "is one of these when it can be, and a name can be shortened to any"
    "beginning of it that no other name begins with:"
    " a number       invokes the restart that has the number in the list"
    " a name         invokes the restart that has the name in the list"
    " RESTART n      invokes the restart of that number, or of that name"
    " RESTART        lists the restarts, and asks for one of them"
    " ERROR          says once more what happened, and lists the restarts"
    " BACKTRACE n    lists n of the calls that led here, the innermost first"
    " BACKTRACE      lists them all"
    " DOWN, D        looks at the call that made the one that is looked at"
    " UP, U          looks at the call that it made"
    " FRAME n, F n   looks at the call that has the number n in that list"
    " BOTTOM, B      looks at the outermost call"
    " PRINT, P       writes the call that is looked at once more"
    " LIST-LOCALS, L lists the variables of the call that is looked at"
    " RETURN form    the call that is looked at returns the values of the form"
    " RESTART-FRAME  that call ends, and its function is called again"
    " STEP           goes on to the next call, and into a function it calls"
    " NEXT           goes on to the next safe point of the frame, over its calls"
    " OUT            goes on until the frame returns, and shows the values"
    " TOPLEVEL, TOP  gives up what was typed first: back to the REPL"
    " HELP, ?        says this"
    "The first number in the prompt is the call that is looked at, 0 for the"
    "innermost. A second number, in brackets, says how many debuggers deep this"
    "one is, each entered by a form that failed in the one before."))

;; While a thread is in a debugger: the calls that led there, the innermost
;; first, each a list of a function and its arguments (CLARA:BACKTRACE),
;; and the place in that list of the one that is looked at. A call's
;; number is its place. *PLACES* has where each of those calls is on the
;; stack, in the same order, for its variables.
(defvar *frames* nil)
(defvar *frame* 0)
(defvar *places* nil)

;; For each of those calls, whether its function was the one that its
;; name had when the debugger was entered: RESTART-FRAME calls what the
;; name has then, which a DEFUN at the debugger may have changed.
(defvar *named* nil)

;; A call is shown in no more characters than this, and three dots when it
;; was more: what an argument holds can be most of the world.
(defvar *width* 160)

;; The debugger's own lines are written as the standard has the printer's
;; variables, whatever they hold where it was entered: it is there to say
;; what went wrong, and that may be a printer that was told to refuse what
;; has no text to read back (*PRINT-READABLY*), or to stop at the first
;; level, or to count in sixteens. A thread has no such text, and the first
;; line names one. What is typed at the debugger is evaluated with the
;; variables as they are, and its values are printed by them, as at any
;; prompt.
(defmacro plainly (&body body)
  `(let ((*print-escape* t) (*print-readably* nil) (*print-base* 10) (*print-radix* nil) (*print-case* :upcase)
         (*print-gensym* t) (*print-array* t) (*print-level* nil) (*print-length* nil))
     ,@body))

;; What an object says for itself, as it is written for a person. It is
;; the debugger that asks, where a second failure helps nobody: so a
;; report that fails is no report.
(defun said (object)
  (handler-case (plainly (princ-to-string object))
    (error () "(what this says for itself could not be written)")))

;; What an object is written as for somebody to read back, with the same
;; care.
(defun written (object)
  (handler-case (plainly (prin1-to-string object))
    (error () "(this could not be written)")))

;; A text, each of its lines behind a space. (One, where SBCL has two: a
;; line that begins with two is one that was typed, a form that goes on,
;; wherever what a REPL said is written down, in a session of the boot
;; test and in the manual. So nothing that the debugger says begins so.)
(defun write-indented (text stream)
  (let ((start 0))
    (loop
      (let ((end (position #\Newline text :start start)))
        (write-string " " stream)
        (write-line (subseq text start end) stream)
        (unless end
          (return))
        (setq start (1+ end))))))

;; The restarts, each with its number, which is its place in the list. A
;; name stands for the first restart that has it, and is shown with that
;; one only.
(defun say-restarts (restarts stream)
  (fresh-line stream)
  (write-line "restarts (invokable by number or by possibly-abbreviated name):" stream)
  (let ((width 0) (shown nil) (number 0))
    (dolist (restart restarts)
      (when (restart-name restart)
        (setq width (max width (length (symbol-name (restart-name restart)))))))
    (dolist (restart restarts)
      (let ((name (and (restart-name restart) (symbol-name (restart-name restart)))))
        (format stream "~A~D: " (if (< number 10) " " "") number)
        (cond ((and name (not (member name shown :test #'string=)))
               (push name shown)
               (write-string "[" stream)
               (write-string name stream)
               (write-string (make-string (- width (length name)) :initial-element #\Space) stream)
               (write-string "] " stream))
              ((plusp width)
               (write-string (make-string (+ width 3) :initial-element #\Space) stream)))
        (write-line (said restart) stream)
        (setq number (1+ number))))))

;; What the debugger says when it is entered.
(defun announce (condition restarts stream)
  (let ((type (written (type-of condition))))
    (fresh-line stream)
    (terpri stream)
    (plainly
      (format stream "debugger invoked on ~A ~A in thread ~S:~%"
              (if (find (char type 0) "AEIOU") "an" "a") type (clara:current-thread)))
    (write-indented (said condition) stream)
    (terpri stream)
    (write-line "Type HELP for debugger help." stream)
    (terpri stream)
    (say-restarts restarts stream)
    (terpri stream)))

;; The calls that led to the debugger: what the thread is in the middle of,
;; from the call in which the condition came up, or which called BREAK or
;; INVOKE-DEBUGGER. What lies between that call and this one is the
;; debugger's own way in and is left out, and so is the function by which
;; a REPL sends an error or Ctrl-C here (UNHANDLED, INTERRUPTED, and
;; CLARA::%INTERRUPTED, which the substrate calls for Ctrl-C), and
;; those by which an error of a thread comes to a window of its own
;; (THREAD-FAILED, *WINDOW-DEBUGGER*).
;; The second value is where each of those calls is (*PLACES*).
(defun calls ()
  (let* ((calls (clara:backtrace)) (all (length calls)) (entered nil)
         (places #+clara (cl::%call-places) #-clara (clara::host-call-places)))
    (do ((rest calls (cdr rest)))
        ((null rest))
      (let ((function (car (car rest))))
        (cond ((or (eq function #'invoke-debugger) (eq function #'break))
               (setq entered (cdr rest))
               (return))
              ((eq function #'debugger)
               ;; this debugger's own call; a second one is a debugger further out, and this one
               ;; was called by something else than those two
               (when entered
                 (return))
               (setq entered (cdr rest))))))
    (setq calls (or entered calls))
    (loop
      (unless (and calls (member (car (car calls)) (list #'unhandled #'interrupted #'thread-failed *window-debugger*
                                                         (and (fboundp 'clara::%interrupted)
                                                              (fdefinition 'clara::%interrupted))
                                                         (and (fboundp 'clara::%stepped)
                                                              (fdefinition 'clara::%stepped))
                                                         #+clara (and (fboundp 'cl::%give-up)
                                                                      (fdefinition 'cl::%give-up)))))
        (return))
      (setq calls (cdr calls)))
    (values calls (nthcdr (- all (length calls)) places))))

;;; The variables of a call, through the substrate (vm.c). Under SBCL a
;;; test makes the calls up, and their variables (lisp/host/clara.lisp).
;;; CALLS asks for the places itself, since a function of its own between
;;; it and the substrate would be one call more there.

;; The variables of the call at PLACE, each as (name . number), in the
;; order of their numbers.
(defun call-variables (place)
  (and place
       #+clara (cl::%call-variables place)
       #-clara (clara::host-call-variables place)))

;; What a variable of a call holds. A variable that has no value yet is
;; unbound to a form, as it is to the function.
(defun call-variable (place number name)
  (multiple-value-bind (value bound)
      #+clara (cl::%call-variable place number)
      #-clara (clara::host-call-variable place number)
    (unless bound
      (error 'unbound-variable :name name))
    value))

(defun (setf call-variable) (value place number name)
  (declare (ignore name))
  #+clara (cl::%set-call-variable place number value)
  #-clara (clara::host-set-call-variable place number value))

;; A form as the debugger evaluates it: inside a SYMBOL-MACROLET where the
;; name of each variable of the call that is looked at stands for that
;; variable, to read it and to set it. Of two variables with one name the
;; later one is meant, which is the binding made last. A name that is a
;; special variable or a constant now is left as it is.
(defun in-call (form)
  (let ((place (nth *frame* *places*)) (macros nil))
    (dolist (entry (reverse (call-variables place)))
      (let ((name (car entry)))
        (unless (or (clara:variable-kind name) (assoc name macros))
          (push (list name (list 'call-variable (list 'quote place) (cdr entry) (list 'quote name))) macros))))
    (if macros
        (list 'symbol-macrolet macros form)
        form)))

;; The variables of the call that is looked at, each on a line of its own
;; with what it holds, in the order of their places.
(defun say-variables (stream)
  (let ((place (nth *frame* *places*)))
    (cond ((null (nth *frame* *frames*))
           (write-line "There is no call to look at." stream))
          ((null (call-variables place))
           (write-line "The call has no variables with names." stream))
          (t
           (dolist (entry (call-variables place))
             (let ((text (multiple-value-bind (value bound)
                             #+clara (cl::%call-variable place (cdr entry))
                             #-clara (clara::host-call-variable place (cdr entry))
                           (if bound
                               (concatenate 'string (written (car entry)) " = " (written value))
                               (concatenate 'string (written (car entry)) " has no value yet")))))
               (when (> (length text) *width*)
                 (setq text (concatenate 'string (subseq text 0 *width*) "...")))
               (dotimes (i (length text))
                 (when (char= (char text i) #\Newline)
                   (setf (char text i) #\Space)))
               (write-line text stream)))))))

;; The name that the function of a call is shown by: its own, and for a
;; function that has none what stands between "#<FUNCTION " and ">" where
;; it is written, (LAMBDA (X)), without the address that issue #260 writes
;; after it (" {HEX}"): the call is shown the same at every boot, and a
;; nameless function is told from another by the arguments beside it.
(defun call-name (function)
  (let ((name (and (functionp function)
                   (handler-case (nth-value 2 (function-lambda-expression function))
                     (error () nil))))
        (text (written function)))
    (cond (name
           (written name))
          ((and (> (length text) 12)
                (string-equal (subseq text 0 11) "#<FUNCTION ") ; in small letters under a readtable that inverts
                (char= (char text (1- (length text))) #\>))
           (let* ((between (subseq text 11 (1- (length text))))
                  (brace (and (plusp (length between))
                              (char= (char between (1- (length between))) #\})
                              (position #\{ between :from-end t))))
             (if (and brace (plusp brace)) (subseq between 0 (1- brace)) between)))
          (t
           text))))

;; A call as it is shown: the name of the function and the arguments,
;; between parentheses, the way it could have been typed. It is one line,
;; so the end of a line in it, in a string among the arguments, is shown
;; as a space; and it is cut where it gets too long, and ends in three
;; dots then.
(defun call-text (call)
  (let ((text (concatenate 'string "(" (call-name (car call)))))
    (dolist (argument (cdr call))
      (when (> (length text) *width*)
        (return))
      (setq text (concatenate 'string text " " (written argument))))
    (setq text (concatenate 'string text ")"))
    (when (> (length text) *width*)
      (setq text (concatenate 'string (subseq text 0 *width*) "...")))
    (dotimes (i (length text))
      (when (char= (char text i) #\Newline)
        (setf (char text i) #\Space)))
    text))

;; The call that is looked at, on a line of its own; nothing, when the
;; thread is in no call that is known.
(defun say-call (stream)
  (let ((call (nth *frame* *frames*)))
    (when call
      (fresh-line stream)
      (write-line (call-text call) stream))))

;; The calls, each behind its number, the innermost first: COUNT of them,
;; or all of them.
(defun say-calls (count stream)
  (plainly (format stream "Backtrace for: ~S~%" (clara:current-thread)))
  (let ((number 0))
    (dolist (call *frames*)
      (when (and count (>= number count))
        (return))
      (format stream "~D: ~A~%" number (call-text call))
      (setq number (1+ number)))))

;; Another call is looked at, the one with the number TO, and is shown; or
;; there is none of that number, and that is said, in WORDS.
(defun look-at (to words stream)
  (cond ((and (integerp to) (>= to 0) (< to (length *frames*)))
         (setq *frame* to)
         (say-call stream))
        (t
         (write-line words stream))))

;; What a number or a name stands for that was typed at the debugger by
;; itself: a restart, by its number or by its name; the name of a command;
;; a list of names, when it is the beginning of several and is none of
;; them; or NIL, when it is none of that and is a form like any other. A
;; command comes before a restart of the same name, and of two restarts
;; with one name the first is meant.
(defun meant (form restarts)
  (cond ((integerp form)
         (and (>= form 0) (nth form restarts)))
        ((and form (symbolp form))
         (let ((typed (symbol-name form)) (named nil) (begun nil))
           (dolist (command *commands*)
             (push (cons command command) named))
           (dolist (restart restarts)
             (let ((name (restart-name restart)))
               (when (and name (not (assoc (symbol-name name) named :test #'string=)))
                 (push (cons (symbol-name name) restart) named))))
           (or (cdr (assoc typed named :test #'string=))
               (dolist (pair named (cond ((null begun) nil)
                                         ((null (cdr begun)) (cdr (car begun)))
                                         (t (mapcar #'car begun))))
                 (when (and (< 0 (length typed) (length (car pair)))
                            (string= typed (subseq (car pair) 0 (length typed))))
                   (push pair begun))))))))

;; What follows a command on its line: the next form of TEXT from START on,
;; and where that ends; or *NOTHING* and START, when the line has no more,
;; or nothing that can be read.
(defun argument (text start)
  (multiple-value-bind (form position)
      (handler-case (read-from-string text nil *nothing* :start start)
        (error () *nothing*))
    (if (eq form *nothing*)
        (values *nothing* start)
        (values form position))))

;; The form of a line that is asked for on STREAM, or *NOTHING* when none
;; came that can be read.
(defun asked (stream)
  (clear-input stream)
  (let ((line (read-line stream nil)))
    (if line
        (handler-case (read-from-string line nil *nothing*)
          (error () *nothing*))
        *nothing*)))

;; A command, by its name. What it takes behind its name is read from TEXT
;; at START, and what comes back is where the text has been read to.
(defun command (name text start condition restarts stream)
  (fresh-line stream)
  (cond ((member name '("HELP" "?") :test #'string=)
         (dolist (line *help*)
           (write-line line stream)))
        ((string= name "ERROR")
         (write-line (said condition) stream)
         (say-restarts restarts stream))
        ((string= name "RESTART")
         (multiple-value-bind (which position) (argument text start)
           (setq start position)
           (when (eq which *nothing*)
             (say-restarts restarts stream)
             (write-string "restart: " stream)
             (setq which (asked stream)))
           (let ((restart (cond ((integerp which)
                                 (and (>= which 0) (nth which restarts)))
                                ((and which (symbolp which))
                                 (dolist (restart restarts)
                                   (when (and (restart-name restart)
                                              (string= (symbol-name (restart-name restart)) (symbol-name which)))
                                     (return restart)))))))
             (if restart
                 (invoke-restart-interactively restart)
                 (write-line "There is no such restart." stream)))))
        ((string= name "BACKTRACE")
         (multiple-value-bind (count position) (argument text start)
           (setq start position)
           (cond ((eq count *nothing*)
                  (say-calls nil stream))
                 ((and (integerp count) (>= count 0))
                  (say-calls count stream))
                 (t
                  (write-line "BACKTRACE takes how many calls to list, a number." stream)))))
        ((member name '("DOWN" "D") :test #'string=)
         (look-at (1+ *frame*) "Bottom of stack." stream))
        ((member name '("UP" "U") :test #'string=)
         (look-at (1- *frame*) "Top of stack." stream))
        ((member name '("BOTTOM" "B") :test #'string=)
         (look-at (1- (length *frames*)) "There is no call to look at." stream))
        ((member name '("FRAME" "F") :test #'string=)
         (multiple-value-bind (which position) (argument text start)
           (setq start position)
           (when (eq which *nothing*)
             (write-string "frame number: " stream)
             (setq which (asked stream)))
           (look-at which "There is no such frame." stream)))
        ((member name '("PRINT" "P") :test #'string=)
         (look-at *frame* "There is no call to look at." stream))
        ((member name '("LIST-LOCALS" "L") :test #'string=)
         (say-variables stream))
        ((string= name "RETURN")
         (multiple-value-bind (form position) (argument text start)
           (setq start position)
           (cond ((eq form *nothing*)
                  (write-line "RETURN takes a form, whose values the call returns." stream))
                 ((leavable stream)
                  (leave (multiple-value-list (eval (in-call form))) nil)))))
        ((string= name "RESTART-FRAME")
         (when (leavable stream)
           (leave nil (again))))
        ((string= name "STEP")
         (step-on 1 stream))
        ((string= name "NEXT")
         (step-on 2 stream))
        ((string= name "OUT")
         (step-on 3 stream))
        (t
         (invoke-restart *top*)))
  start)

;;; Leaving a call (issue #458). The substrate makes an exit for the call
;;; at a place, which undoes what the calls inside it made and bound, as
;;; any exit does, and the call returns the values, or calls its function
;;; again (vm.c). The program goes on from there.

;; Whether the call that is looked at can be left: one that the form of a
;; REPL's made, or the function of a thread. What is outside is the
;; REPL's own, and is refused, with the reason on STREAM.
(defun leavable (stream)
  (let ((place (nth *frame* *places*)))
    (cond ((null (nth *frame* *frames*))
           (write-line "There is no call to look at." stream)
           nil)
          ((not #+clara (and place *outside* (> place *outside*)) #-clara place)
           (write-line "The call is the REPL's own, and the debugger cannot leave it." stream)
           nil)
          (t t))))

;; The exit for the call that is looked at, with VALUES, or with the
;; function and the arguments in AGAIN.
(defun leave (values again)
  #+clara (cl::%leave-call (nth *frame* *places*) values again)
  #-clara (clara::host-leave-call (nth *frame* *places*) values again))

;; Whether the function of a call is the one that its name has now.
(defun named-p (call)
  (let* ((function (car call))
         (name (and (functionp function)
                    (handler-case (nth-value 2 (function-lambda-expression function))
                      (error () nil)))))
    (and name
         (or (symbolp name) (and (consp name) (eq (car name) 'setf)))
         (fboundp name)
         (eq (fdefinition name) function))))

;; The function of the call that is looked at, as RESTART-FRAME calls it,
;; and the arguments that the caller passed, as they hold now: the
;; function that its name has now, when it had that name.
(defun again ()
  (let ((call (multiple-value-bind (frames places) (calls)
                (nth #+clara (position (nth *frame* *places*) places) #-clara *frame* frames))))
    (cons (if (nth *frame* *named*)
              (fdefinition (nth-value 2 (function-lambda-expression (car call))))
              (car call))
          (cdr call))))

;;; Stepping (issue #458, issue #740). The debugger steps from one safe
;;; point to the next, which is a call of a function in Lisp or a jump
;;; backwards. STEP stops at the next safe point, and so goes into a call;
;;; NEXT stops at the next safe point of the frame, over its calls; OUT goes
;;; on until the frame returns, and shows the values. Each asks the
;;; substrate to look at the next safe points (CLARA::%STEP) and then goes
;;; on from where the computation stopped, by the restart CONTINUE: so a
;;; step needs that restart, which Ctrl-C and BREAK offer and a plain error
;;; does not. The substrate brings the thread back to the debugger at the
;;; safe point that stops the step (CLARA::%STEPPED, lisp/boot.lisp).

;; Step in MODE (1 to step into a call, 2 to step over the calls of the
;; frame, 3 to step out of it). NEXT and OUT need the frame that is looked
;; at, and every step needs a CONTINUE restart to go on from. Without one, it
;; is said, and nothing steps. Otherwise the substrate is told to step from
;; the frame that is looked at, and CONTINUE is invoked, which goes back to
;; where the computation stopped. CLARA::%STEP is called here and not in a
;; function of its own, so that the frame it keeps is this one, which the
;; CONTINUE below leaves before the computation goes on.
(defun step-on (mode stream)
  (let ((continue (find-restart 'continue)))
    (cond ((not continue)
           (write-line "The computation cannot go on from here, so there is nothing to step." stream))
          ((and (> mode 1) (null (nth *frame* *frames*)))
           (write-line "There is no call to step over or out of." stream))
          (t
           #+clara (cl::%step mode (nth *frame* *places*))
           #-clara (clara::host-step mode (nth *frame* *places*))
           (invoke-restart continue)))))

;; The forms of a text that was typed at the debugger, each obeyed as soon
;; as it has been read, and what is returned is the text that is still to
;; be read, as for a REPL, and GIVEN goes with it (READ-AND-ANSWER). A
;; form is evaluated as a REPL evaluates one, but for where it writes:
;; its values and what becomes of it are the debugger's to say, on STREAM,
;; and *STANDARD-OUTPUT* is the form's, whatever it was when the first one
;; stopped. The restart ABORT that is in force meanwhile comes back here.
(defun obey (text given condition restarts stream)
  (let ((start 0) (level *level*))
    (loop
      (let ((package (package-name *package*)) (from start))
        (multiple-value-bind (form position)
            (handler-case (clara:read-typed text given nil *nothing* :start start)
              (end-of-file ()
                (return (subseq text start)))
              (error (unread)
                (fresh-line stream)
                (format stream "error: ~A~%" unread)
                (return "")))
          (when (eq form *nothing*)
            (return ""))
          (setq start position)
          (let ((what (meant form restarts)) (well nil))
            (restart-case
                (handler-case
                    (handler-bind ((error #'unhandled))
                      (cond ((null what)
                             (dolist (value (evaluated form (in-call form)))
                               (fresh-line stream)
                               (prin1 value stream))
                             (setq well t))
                            ((consp what)
                             (fresh-line stream)
                             (plainly (format stream "Your command, ~S, is ambiguous:~%" form))
                             (dolist (name what)
                               (format stream " ~A~%" name)))
                            ((stringp what)
                             (setq start (command what text start condition restarts stream)))
                            (t
                             (invoke-restart-interactively what))))
                  (serious-condition (stopped)
                    (fresh-line stream)
                    (format stream "error: ~A" stopped)
                    (setq stopped nil))) ; as in ANSWER, for the collection below
              (abort ()
                :report (lambda (to) (format to "Reduce debugger level (to debug level ~D)." level))
                nil))
            (fresh-line stream)
            #+clara (cl::%collect-between)
            (when (and well *record*)
              (funcall *record* form (subseq text from position) package))))))))

;; The debugger: for a REPL that is to have one, and for the thread
;; that is in a form of it. Anywhere else it returns at once, and the
;; condition is given up as it is where there is no debugger. What ends it
;; is a restart; the end of the input, Ctrl-D at its prompt, is the one
;; that goes back to the REPL's prompt, and Ctrl-C there gives up the
;; line, as at that prompt. It begins by looking at the innermost call,
;; which it shows under the restarts.
(defun debugger (condition)
  (when (and *debugger* (top))
    (let* ((*level* (1+ *level*))
           (*frames* nil)
           (*places* nil)
           (*named* nil)
           (*frame* 0)
           (stream *debug-io*)
           (restarts (handler-case (compute-restarts condition)
                       (error () nil)))
           (text "") (given (list nil)))
      (multiple-value-setq (*frames* *places*) (calls))
      (setq *named* (mapcar #'named-p *frames*))
      (announce condition restarts stream)
      (say-call stream)
      (loop
        (cond ((plusp (length text))
               (write-string "  " stream))
              (t
               (fresh-line stream)
               (if (= *level* 1)
                   (format stream "~D] " *frame*)
                   (format stream "~D[~D] " *frame* *level*))))
        (clear-input stream)
        (let* ((*ended* nil)
               (line (handler-case (let ((*begun* text))
                                     (read-line stream nil))
                       (clara:keyboard-interrupt (interrupt)
                         (if *ended* (list interrupt) :given-up)))))
          (cond ((null line)
                 (terpri stream)
                 (invoke-restart *top*))
                ((eq line :given-up)
                 (setq text "" given (list nil)))
                ((consp line)                   ; Ctrl-C after the Enter: the line was whole (*ENDED*)
                 (fresh-line stream)
                 (format stream "error: ~A~%" (car line))
                 (setq text "" given (list nil)))
                (t
                 (setq text (obey (concatenate 'string text line (string #\Newline))
                                  given condition restarts stream)))))))))

;;; The debugger of a thread that is not at a prompt (issue #454)
;;;
;;; A thread that a form of a REPL's makes while the debugger is on,
;;; and the thread of an application or of a command of the launcher
;;; (lisp/windows.lisp binds *PROGRAM* for those), runs its function inside
;;; RUN-DEBUGGED. An error that nothing in the thread handles goes to the
;;; function in *WINDOW-DEBUGGER* there, before anything is left: with a
;;; window manager, that opens a window of the debugger's own for the
;;; thread (lisp/terminal.lisp), and the thread waits in it with its
;;; restarts and with one more, which ends it. Without a window manager it
;;; returns, and the error ends the thread as before. A thread that the
;;; system makes for itself, a driver's, the clock's, the network's, is
;;; made with CLARA::OWN-THREAD (lisp/boot.lisp) and runs as it did.

;; What a new thread runs, asked in the thread that makes it
;; (CLARA::%THREAD-START, lisp/boot.lisp).
(defun thread-start (function)
  (if (and (not clara::%own) (or *program* (and *debugger* (top))))
      (lambda () (run-debugged function))
      function))

;; An error that nothing in the thread handled, where it was signalled.
(defun thread-failed (condition)
  (when *window-debugger*
    (setq *failure* condition)
    (funcall *window-debugger* condition)))

;; The function of a thread, with the restart that ends the thread: the
;; error that the thread was in the debugger for comes up again outside,
;; and ends the thread as it would have, said on the console, for whoever
;; joins the thread. A thread that ends this way without an error simply
;; ends.
(defun run-debugged (function)
  (let ((*failure* nil))
    (restart-case
        (let ((*thread-end* (find-restart 'abort)) (*outside* #+clara (car (cl::%call-places)) #-clara nil))
          (handler-bind ((error #'thread-failed))
            (return-from run-debugged (funcall function))))
      (abort ()
        :report "End the thread."
        ;; Shown only for the error that the thread is in the debugger for: a REPL in the thread,
        ;; the REPL's, lists its own restarts as before.
        :test (lambda (condition) (or (null condition) (eq condition *failure*)))
        (when *failure*
          (error *failure*))))))

(setq clara::%thread-start #'thread-start)

(clara:provide-debugger #'debugger)
