;;;; system.lisp: the machine as a whole
;;;;
;;;; What is done to the system, and not in it: shutting the machine down,
;;;; starting it again, and putting a newer ClaraOS in the place of the one
;;;; that runs.
;;;;
;;;; Shutting down is something that the system does itself when it is
;;;; asked to: at a prompt, by the launcher's list, or by the machine's
;;;; power button, which is what a host presses when it wants a machine to
;;;; stop. It asks the windows whether their programs hold something that
;;;; would be lost, a text that is not saved, and goes no further while one
;;;; says so. It saves the world, so that the machine starts in it the next
;;;; time. It stops the window manager, and with it the applications. It
;;;; has every disk put what it was given where it lasts. And then the
;;;; substrate turns the machine off, or starts it again
;;;; (CLARA.UNSAFE:POWER-OFF, RESET). All of it in a thread of its own,
;;;; since the thread that asked may be an application's, and stopped on
;;;; the way.
;;;;
;;;; A system is one build of ClaraOS, and on a disk it is a directory:
;;;; /clara/<its name>, with its Lisp files, its two kernels and a manifest
;;;; that lists them, each with its length and its sum. The kernel has its
;;;; system's name in it and starts with the files of that directory and no
;;;; others (kernel/boot.c), so a second system can lie beside the first.
;;;; An upgrade is that: the running system takes the directory of another
;;;; system from another disk, file by file, each held against the
;;;; manifest; says in /clara/next that the system is to be tried; and
;;;; starts the machine again. The firmware still starts the old kernel,
;;;; which starts the new one in place of itself, once. When the new system
;;;; has come to its prompt it puts its kernels where the firmware looks
;;;; and takes the old system's directory away; when it has not, the next
;;;; start is the old system's again, as if nothing had been done. At no
;;;; moment does the disk hold a kernel that the firmware would start
;;;; without the files that go with it. Nothing else on the disk is
;;;; touched.
;;;;
;;;; What is defined at a prompt is in the heap and nowhere else, and a
;;;; world belongs to the system that saved it, so a newer system starts
;;;; without it. The work is therefore kept as text as well, which every
;;;; system reads, in a directory that is the user's and that no upgrade
;;;; writes to, /home: a file init.lisp, which is the user's to write, and
;;;; a file defined.lisp, which the REPLs write, each form that defines
;;;; something as it was typed, in the place of an earlier one of the same
;;;; name, and a file settings.lisp, which the system writes whole, a form
;;;; for each setting that is not as the system came and one for the order
;;;; of the launcher's list. A world that is made from the files loads the
;;;; three, in that order, and a world that came back as an image loads
;;;; what is new of them since it was saved.
;;;;
;;;; A world is made again when a newer system takes this one's place. The
;;;; system that is leaving writes down what its world had that was the
;;;; user's, the names of the functions and the variables, and of the
;;;; variables the values that can be written as text (/clara/carried),
;;;; and with them what was set of the system's own: where the machine is,
;;;; which letters the bar is written in, how loud the machine is.
;;;; The system that comes makes a world of its own files, loads the text
;;;; of /home into it, gives the variables the values they had come to,
;;;; saves the world without being asked, and says what did not come
;;;; across (REPORT).
;;;;
;;;; A system can also be fetched, from where ClaraOS is published: a
;;;; directory on a web server that holds a system as a disk does, its files
;;;; and its manifest, and beside the manifest a signature of it, made with
;;;; a key whose public half every system has in it. The road is plain
;;;; HTTP, which anybody on the way can change, so nothing that arrives is
;;;; believed for having arrived: the manifest is held against the
;;;; signature, and every file against the manifest. What is taken that way
;;;; goes into a directory beside the system that runs and is tried like a
;;;; system from a disk.
;;;;
;;;; This file loads under SBCL as well, where lisp/host/ stands in for the
;;;; machine, which there stays on whatever it is told.

(defpackage "CLARA.SYSTEM"
  (:use "COMMON-LISP")
  (:export "START" "SHUT-DOWN" "START-AGAIN" "SYSTEM" "SYSTEM-FILE" "BOOT-VOLUME" "UPGRADE"
           "HOME" "HOME-FILE" "LOAD-HOME" "*PATIENCE*" "REPORT"
           "NEWEST" "*RELEASES*" "*RELEASE-KEY*"))
(in-package "CLARA.SYSTEM")

(defvar *lock* (clara:make-lock "system"))
(defvar *leaving* nil)      ; the machine is being shut down, :OFF, or started again, :AGAIN
(defvar *watcher* nil)      ; the thread that looks at the power button
(defvar *state* nil)        ; what the kernel knows of this start: CLARA.UNSAFE:START-STATE
(defvar *boot-volume* nil)  ; the volume that the machine was started from, or NIL when no disk has it
(defvar *home-lock* (clara:make-lock "home")) ; one REPL at a time writes down what was defined
(defvar *patience* 60000)   ; how many milliseconds the user's text may take to load into a new world
(defvar *nothing* (list 'nothing)) ; what READ-FROM-STRING gives when no form is left
(defvar *report* nil)       ; what was said of how this world was made, and of what came into it since: lines, the newest first
(defvar *known* nil)        ; the text that this world has of the files of /home, as ((file . text) ...)
(defvar *settings-said* nil) ; what SETTINGS-TEXT gave when this world last wrote or loaded /home/settings.lisp
(defvar *follows* nil)      ; this world was given the text of /home, and takes what is new of it at every start
(defvar *system-packages* nil) ; the names of the packages that were there when this world was made
(defvar *releases* "https://claraos.org/releases/") ; where ClaraOS is published: the address of a directory there, or NIL for a system that is to know of no such place
(defvar *release-key* "2c67792528bac0b3570bb966e176e9b60ee04bfa0084ce50676db6cd8fca8dc6") ; the public half of the key that what is published there is signed with: 64 digits, or NIL
(defvar *parker* nil)       ; what lisp/parker.lisp hands over as it is loaded, two functions: :START, and :PACKAGES

;; A line for whoever is watching, on the console: the serial port, and the
;; screen once the window manager has given it back.
(defun say (control &rest arguments)
  (fresh-line)
  (write-line (apply #'format nil control arguments)))

;;; What is said of a world

;; The first so many of a list.
(defun first-of (list count)
  (let ((kept nil))
    (dotimes (i count)
      (when list
        (setq kept (cons (car list) kept)
              list (cdr list))))
    (reverse kept)))

;; A line that is kept, so that it can be said again: the lines that say
;; how this world was made and what came into it afterwards. The oldest go
;; when there are too many.
(defun keep (line)
  (setq *report* (cons line *report*))
  (when (> (length *report*) 400)
    (setq *report* (first-of *report* 300))))

;; A line of the report, said where the report goes and kept.
(defun tell (control &rest arguments)
  (let ((line (apply #'format nil control arguments)))
    (keep line)
    (format t "~A~%" line)))

;; Names as lines, as many to a line as fit with what stands before them.
(defun name-lines (names)
  (let ((lines nil) (line ""))
    (dolist (name names)
      (cond ((string= line "")
             (setq line name))
            ((> (+ (length line) 2 (length name)) 88)
             (setq lines (cons line lines)
                   line name))
            (t
             (setq line (concatenate 'string line ", " name)))))
    (unless (string= line "")
      (setq lines (cons line lines)))
    (reverse lines)))

;; A line that counts names, ONE for one of them and MANY for more, and
;; then the names. All of them are kept; a report says the first few lines
;; and where the rest is to be had.
(defun tell-names (one many names)
  (tell "~A" (if (cdr names) (format nil many (length names)) one))
  (let ((said 0))
    (dolist (line (name-lines names))
      (keep (concatenate 'string "world:   " line))
      (when (< said 3)
        (format t "world:   ~A~%" line))
      (setq said (1+ said)))
    (when (> said 3)
      (format t "world:   and more: (clara.system:report) names them all~%"))))

;; Everything that was said of how this world was made, and at every start
;; since that loaded something into it, said again.
(defun report ()
  (dolist (line (reverse *report*))
    (format t "~A~%" line))
  (values))

;;; Shutting down, and starting again

(defun done-to (how)
  (if (eq how :off) "shut down" "started again"))

;; The second half: nothing asks any more. When a system is waiting to be
;; tried at the next start, this world is on its way out, and what it has
;; that is the user's is written down for that system first (CARRY). A
;; world that cannot be saved is
;; a reason to stop here, with everything as it was, so that whoever asked
;; can do something about it, and is told how to go on without saving,
;; which is the one thing that can always be done; a machine without a
;; disk has nowhere to save
;; one, and goes all the same. After the window manager has stopped there
;; is no going back. Should the machine still be there after the substrate
;; was told, it has no way of doing it, and that is said.
(defun finish (how save)
  (unwind-protect
       (handler-case
           (let ((going t))
             ;; what was set at a prompt since the last form, by a program, is written down first
             (keep-settings)
             (let ((next (waiting)))
               (when next
                 (handler-case (carry next)
                   (error (condition)
                     (say "system: what this world has could not be written down for ~A: ~A" next condition)))))
             (when save
               (cond ((clara.fat:volumes)
                      (handler-case (progn
                                      (clara:save-image)
                                      (say "clara: the world is saved"))
                        (error (condition)
                          (setq going nil)
                          (say "clara: the machine is not ~A: ~A" (done-to how) condition)
                          (say "clara:   ~A does it without saving the world"
                               (if (eq how :off) "(clara.system:shut-down :save nil)" "(clara.system:start-again :save nil)")))))
                     (t
                      (say "clara: there is no disk to save the world on"))))
             (when going
               (clara.windows:stop)
               (dolist (disk (clara.disk:disks))
                 (clara.disk:flush disk))
               (cond ((eq how :off)
                      (say "clara: turning the machine off")
                      (clara.unsafe:power-off)
                      (say "clara: this machine cannot be turned off from inside: it can be switched off now"))
                     (t
                      (say "clara: starting the machine again")
                      (clara.unsafe:reset)
                      (say "clara: this machine cannot be started again from inside: that is for whoever runs it")))))
         (serious-condition (condition)
           (say "clara: the machine is not ~A: ~A" (done-to how) condition)))
    (setq *leaving* nil)))

;; What every way of asking comes to. One at a time; and with FORCE nothing
;; is asked of the windows. The window that holds something back comes to
;; the top, where it can be seen, and the rest is an error for whoever
;; asked. Whoever asked waits for the thread that does the rest, and hears
;; from this again only when the machine is still there.
(defun leave (how save force)
  (clara:with-lock-held (*lock*)
    (when *leaving*
      (error "the machine is being ~A already" (done-to *leaving*)))
    (unless force
      (let ((held (clara.windows:unfinished)))
        (when held
          (ignore-errors (clara.windows:raise-window (car (car held))))
          (error "the machine is not ~A: the window ~S has ~A~A. Finish that, or ask with :FORCE T, which goes on without"
                 (done-to how) (clara.windows:window-title (car (car held))) (cdr (car held))
                 (if (cdr held) (format nil ", and ~D more have something too" (length (cdr held))) "")))))
    (setq *leaving* how))
  (ignore-errors (clara:join-thread (clara::%own-thread (lambda () (finish how save)) :name "shutting down")))
  nil)

;; The machine is shut down: asked whether anything would be lost, saved,
;; stopped and turned off. SAVE NIL leaves the world that was saved last as
;; it is, and FORCE T does not ask the windows.
(defun shut-down (&key (save t) force)
  (leave :off save force))

;; The same, and the machine starts again at once, in the world that was
;; saved.
(defun start-again (&key (save t) force)
  (leave :again save force))

;; For the ways of asking that have nobody to hand an error to: the
;; launcher's list and the power button.
(defun asked (how)
  (handler-case (leave how t nil)
    (error (condition)
      (say "clara: ~A" condition))))

;; A host asks a machine to stop by pressing its power button, and the
;; substrate says when that has happened to whoever asks it. So this asks,
;; four times a second, for as long as the machine runs.
(defun watch-button ()
  (let ((tick (clara:make-event "power button")))
    (loop
      (clara:wait-event tick 250)
      (when (clara.unsafe:power-button)
        (say "clara: the power button was pressed")
        (asked :off)))))

;;; The system, and where it is

(defun state (name)
  (getf *state* name))

;; What this system is called: its version, and the digits of its build.
(defun system ()
  (state :system))

(defun directory-of (system)
  (concatenate 'string "/clara/" system "/"))

;; The name of a file of this system's, on the volume that the machine was
;; started from: (system-file "boot.lisp").
(defun system-file (name)
  (concatenate 'string (directory-of (system)) name))

(defun boot-volume ()
  *boot-volume*)

;; BODY with the names of files looked up on VOLUME.
(defmacro on-volume ((volume) &body body)
  `(let ((clara.fat:*volume* ,volume))
     ,@body))

;; Is there something of that name in a directory, a file or a directory?
(defun there-p (directory name)
  (let ((found nil) (as-directory (concatenate 'string name "/")))
    (dolist (entry (clara.fat:names directory) found)
      (when (or (string-equal entry name) (string-equal entry as-directory))
        (setq found t)))))

;; The file of a name, made of a text.
(defun write-text (name text)
  (let* ((bytes (clara.unsafe:string-bytes text))
         (pages (max 1 (floor (+ bytes 4095) 4096)))
         (memory (clara.unsafe:allocate-memory pages)))
    (unwind-protect
         (progn
           (clara.unsafe:string-memory text memory)
           (clara.fat:write-file name memory bytes))
      (clara.unsafe:free-memory memory pages))))

;; The handoff wrote a number into /clara/starts on the volume that the
;; kernel came from, which no other start was given, and the kernel knows
;; the number: the volume that has it is the one that the machine was
;; started from, wherever its disk is on the bus. On a volume that the
;; firmware could not write to there is no such file, and the first volume
;; is taken, as it always was.
(defun find-boot-volume ()
  (let ((token (state :token)) (found nil))
    (when token
      (dolist (volume (clara.fat:volumes))
        (unless found
          (let ((text (ignore-errors (on-volume (volume) (clara.fat:file-text "/clara/starts")))))
            (when (and text (>= (length text) 18) (string= (subseq text 2 18) token))
              (setq found volume))))))
    (or found (car (clara.fat:volumes)))))

;; This start has come to its prompt, and says so by taking away the file
;; in which the handoff counted it: a start that leaves the file where it
;; is makes the next one more careful (kernel/boot.c).
(defun came-to-prompt ()
  (ignore-errors
    (on-volume (*boot-volume*)
      (when (there-p "/clara/" "starts")
        (clara.fat:remove-file "/clara/starts")))))

;;; A system on a disk
;;;
;;; The manifest of a system is a text. Its first line is "ClaraOS system: "
;;; and the system's name; every line that begins with "file " then has
;;; the length of a file in bytes, its SHA-512 in 128 digits, and its name.
;;; Any other line is passed over, so that a later system can say more.

(defun starts-with (prefix text)
  (and (>= (length text) (length prefix)) (string= prefix (subseq text 0 (length prefix)))))

(defun lines (text)
  (let ((lines nil) (start 0))
    (dotimes (i (length text))
      (when (char= (char text i) #\Newline)
        (setq lines (cons (subseq text start i) lines)
              start (1+ i))))
    (when (< start (length text))
      (setq lines (cons (subseq text start) lines)))
    (reverse lines)))

;; The first COUNT words of a line, which single spaces keep apart, and
;; after them the rest of the line as one more.
(defun words (line count)
  (let ((found nil) (start 0) (cut 0))
    (dotimes (i (length line))
      (when (and (< cut count) (char= (char line i) #\Space))
        (setq found (cons (subseq line start i) found)
              start (1+ i)
              cut (1+ cut))))
    (reverse (cons (subseq line start) found))))

;; The number that a text of digits is, or NIL for any other text.
(defun number-of (text)
  (let ((number 0))
    (dotimes (i (length text) (and (> (length text) 0) (< (length text) 16) number))
      (let ((digit (- (char-code (char text i)) 48)))
        (unless (<= 0 digit 9)
          (return nil))
        (setq number (+ (* 10 number) digit))))))

;; A name that a file of a system can have: one that stays in the system's
;; own directory.
(defun plain-name-p (name)
  (let ((plain (and (> (length name) 0) (not (char= (char name 0) #\.)))))
    (dotimes (i (length name) plain)
      (when (or (char= (char name i) #\/) (char= (char name i) #\\))
        (setq plain nil)))))

;; What a manifest says: the name of its system and then its files, each
;; as (name bytes sum); or NIL for a text that is no manifest.
(defun read-manifest (text)
  (let* ((lines (lines text)) (prefix "ClaraOS system: ") (files nil))
    (when (and lines (starts-with prefix (car lines)))
      (dolist (line (cdr lines))
        (when (starts-with "file " line)
          (let* ((fields (words (subseq line 5) 2))
                 (bytes (and (= (length fields) 3) (number-of (first fields)))))
            (when (and bytes (= (length (second fields)) 128) (plain-name-p (third fields)))
              (setq files (cons (list (third fields) bytes (second fields)) files))))))
      (cons (subseq (car lines) (length prefix)) (reverse files)))))

;; The names of the systems that the volume which names are looked up on
;; holds: the directories of /clara.
(defun systems-here ()
  (let ((found nil))
    (dolist (entry (clara.fat:names "/clara/") (reverse found))
      (let ((length (length entry)))
        (when (and (> length 1) (char= (char entry (1- length)) #\/))
          (setq found (cons (subseq entry 0 (1- length)) found)))))))

;; The system that a volume holds and that is not this one: what its
;; manifest says, or NIL. A directory without a manifest is a system that
;; is not whole, and one whose manifest names another is none.
(defun system-on (volume)
  (on-volume (volume)
    (let ((found nil))
      (dolist (name (ignore-errors (systems-here)) found)
        (unless (or found (string= name (system)))
          (let ((manifest (ignore-errors
                            (read-manifest (clara.fat:file-text (concatenate 'string (directory-of name) "manifest"))))))
            (when (and manifest (string= (car manifest) name))
              (setq found manifest))))))))

;; A system's directory, and all that is in it, is no more: a system that
;; was upgraded from, or what an upgrade left that did not get to its end.
(defun remove-system (name)
  (let ((directory (directory-of name)))
    (when (there-p "/clara/" name)
      (dolist (file (clara.fat:names directory))
        (clara.fat:remove-file (concatenate 'string directory file)))
      (clara.fat:remove-directory directory))))

;;; What the user keeps as text
;;;
;;; /home, on the volume that the machine was started from, is the user's:
;;; no system writes there but for the one file that is spoken of here, and
;;; an upgrade leaves it alone. Two files in it are what a world is made of
;;; beside the system's own: init.lisp, which the user writes, and
;;; defined.lisp, which is written here, by RECORD, which the REPLs
;;; call with every form that was typed and went well.
;;;
;;; defined.lisp is a file of Lisp like any other: forms, and between them
;;; (cl:in-package "NAME") wherever the forms that follow were read in
;;; another package than the ones before. A form that defines a name which
;;; an earlier form of the file defined, in the same package, takes that
;;; form's place, so that the file has each definition once, where it was
;;; first made; everything else goes to its end. The file is the user's to
;;; read and to change, and what this cannot read of it any more is left
;;; as it is.
;;;
;;; defined.lisp is the system's own to read, and it is read as the
;;; standard has the reader, whatever somebody set at a prompt
;;; (AS-WRITTEN, Julio's issues #509 and #510): what a form of it means
;;; does not hang on the *READ-BASE* or the readtable of the day. So a
;;; form goes into it as it was typed only when the standard's reader
;;; takes that text as the prompt took it, and otherwise as the printer
;;; writes the form by the standard's values (KEPT). init.lisp is its
;;; writer's: it is read as a LOAD reads a file, and a form of it that
;;; sets the reader sets it for the prompts.
;;;
;;; A form that names a symbol of a package which the file of an
;;; application made needs that file, and a new world loads no such file
;;; before somebody picks the application. So the file says what it
;;; needs: (clara.windows:load-application "NAME"), a form like any other,
;;; which stands before whatever needs it (NEEDS, NEEDING, Julio's issue
;;; #472).
;;;
;;; A form of the file that cannot be read is a form all the same: one
;;; whose text names a package that is not there, an application's whose
;;; file is loaded when the application is first launched (Julio's issue
;;; #452). The reader passes over such a form to see where it ends
;;; (*READ-SUPPRESS*, END-OF-UNREAD), and the forms after it are the forms
;;; that they were: only a text that cannot even be passed over, one that
;;; stops in the middle of a list, ends what can be told of the file.

(defun home ()
  "/home/")

(defun home-file (name)
  (concatenate 'string (home) name))

(defun blank-p (character)
  (or (char= character #\Space) (char= character #\Newline) (char= character #\Tab) (= (char-code character) 13)))

;; A text without the blank characters at its ends.
(defun trimmed (text)
  (let ((start 0) (end (length text)))
    (loop
      (unless (and (< start end) (blank-p (char text start)))
        (return))
      (setq start (1+ start)))
    (loop
      (unless (and (< start end) (blank-p (char text (1- end))))
        (return))
      (setq end (1- end)))
    (subseq text start end)))

;; Is that the name of one of the files that a new world loads, as a LOAD
;; would be given it?
(defun home-name-p (name)
  (and (stringp name)
       (or (string-equal name (home-file "init.lisp")) (string-equal name (home-file "defined.lisp"))
           (string-equal name (home-file "settings.lisp")))))

;; A form that is written down: one that defines something, which is told
;; by its first word, since nothing short of evaluating a form says what
;; it does. A word that begins with DEFINE- is such a one, whatever it
;; names, as CLARA.WINDOWS:DEFINE-APPLICATION, which is a function; and a
;; word that begins with DEF when it is one of the language's own or a
;; macro, of the user's as well, and not a function that happens to be
;; called so. And a LOAD, since what a file defined is not in any form
;; that was typed; but not a LOAD of one of the files of /home themselves,
;; which would load itself from then on. And the one function of the
;; system's that puts something into a world for good under another name,
;; CLARA.WINDOWS:INSTALL-APPLICATION.
(defun defining-p (form)
  (and (consp form) (symbolp (car form))
       (if (eq (car form) 'load)
           (not (home-name-p (car (cdr form))))
           (or (starts-with "DEFINE-" (symbol-name (car form)))
               (eq (car form) 'clara.windows:install-application)
               (and (starts-with "DEF" (symbol-name (car form)))
                    (or (member (car form) '(defun defmacro defvar defparameter defconstant))
                        (handler-case (nth-value 1 (macroexpand-1 form))
                          (error () nil))))))))

;; What follows the name in a DEFMETHOD, as far as it says which method of
;; the generic function this is: the words before the parameters, and what
;; each parameter that must get an argument is for, a class, (EQL form), or
;; T when nothing is said.
(defun method-key (rest)
  (let ((words nil) (specializers nil))
    (loop
      (when (or (atom rest) (listp (car rest)))
        (return))
      (setq words (cons (car rest) words)
            rest (cdr rest)))
    (dolist (parameter (if (consp rest) (car rest)))
      (when (member parameter '(&optional &rest &body &key &aux &allow-other-keys))
        (return))
      (setq specializers (cons (if (consp parameter) (car (cdr parameter)) t) specializers)))
    (list (reverse words) (reverse specializers))))

;; A text that is held against other texts, by FORMAT: the printer writes
;; it as the standard has its variables, whatever they hold in this world
;; (WITH-STANDARD-IO-SYNTAX, lisp/boot.lisp), in the package that *PACKAGE*
;; holds here, and refuses nothing for having no text that reads back. A
;; *PRINT-LEVEL* of 1 would make one text of two methods, (# #), and
;; *PRINT-CASE* another name of a package.
(defun standard-text (control &rest arguments)
  (let ((package *package*))
    (with-standard-io-syntax
      (let ((*package* package) (*print-readably* nil))
        (apply #'format nil control arguments)))))

;; What a form defines, as a text that two forms have in common when the
;; one is to take the other's place: its first word and what follows it,
;; as they print in the package that the form was read in. The methods of
;; a generic function all begin alike, and each is a definition of its own:
;; of a DEFMETHOD the text goes on to say which method it is. Two lines of
;; Settings can have one name, "  their size", and the text of a
;; DEFINE-SETTING goes on to say the variable as well.
(defun key-of (form package)
  (and (consp form) (symbolp (car form))
       (let ((*package* package))
         (cond ((and (eq (car form) 'defmethod) (consp (cdr form)))
                (standard-text "DEFMETHOD ~S ~S" (car (cdr form)) (method-key (cdr (cdr form)))))
               ((and (eq (car form) 'clara.windows:define-setting) (consp (cdr form)) (consp (cddr form))
                     (consp (cdddr form)))
                (standard-text "DEFINE-SETTING ~S ~S" (car (cdr form)) (car (cdddr form))))
               (t
                (standard-text "~A ~S" (symbol-name (car form)) (car (cdr form))))))))

;; What a form defines, as (head . name): its first word and the name
;; after it, which FMAKUNBOUND and MAKUNBOUND hold as a symbol and take
;; back by, so a name in another package, or the same name in two, is told
;; apart (issues #308 and #618). NIL for a form that names nothing so: one
;; that could not be read, which is NIL here, or a call that is no
;; definition. The name is not looked up, only read as it is written, as
;; the keys of KEY-OF are.
(defun defined-by (form)
  (and (consp form) (symbolp (car form)) (consp (cdr form))
       (cons (car form) (car (cdr form)))))

;; Where the form ends that begins at START in a text and cannot be read,
;; or NIL when that cannot be told either, in a text that stops in the
;; middle of a list or of a string. READ-FROM-STRING passes over the form
;; for it and makes nothing of what it reads (*READ-SUPPRESS*,
;; lisp/boot.lisp): it looks nothing up, so a name in a package that is
;; not there does not stop it, and nothing is evaluated.
(defun end-of-unread (text start)
  (handler-case
      (multiple-value-bind (form position)
          (let ((*read-suppress* t)) (read-from-string text nil *nothing* :start start))
        (and (not (eq form *nothing*)) position))
    (error () nil)))

;; Whether a file of that name is one that the system writes.
(defun own-p (name)
  (or (string-equal name (home-file "defined.lisp")) (string-equal name (home-file "settings.lisp"))))

;; The form of a text that begins at START, as it is written: the form,
;; where it ends, and whether a form after #. is in it
;; (CLARA:READ-AS-WRITTEN); *NOTHING* when no form is left. With OWN the
;; text is defined.lisp's, and the reader is the standard's, in the
;; package that *PACKAGE* holds (CLARA:WITH-STANDARD-READER).
(defun as-written (text start own)
  (if own
      (clara:with-standard-reader (clara:read-as-written text nil *nothing* :start start))
      (clara:read-as-written text nil *nothing* :start start)))

;; The forms of a text that is defined.lisp, in order, each as (start end
;; package key defined): where it begins in the text, with what lies
;; before it, and ends; the name of the package it is read in; what it
;; defines, as a text (KEY-OF); and what it defines as (head . name),
;; DEFINED-BY, which holds the name as a symbol.
;; The second value is the name of the package that a form after the last
;; would be read in, or NIL when the text could not be gone through to its
;; end, which a package that is not there is enough for when forms are to
;; be read in it, and a package whose name is worked out as the text is
;; read. A form that cannot be read is among the forms, as one that
;; defines nothing which is known here.
;;
;; The text is looked at here, and nothing of it is to run for that: a
;; form after #. is evaluated when its definition is, and at no other
;; time. So the forms are read as they are written (AS-WRITTEN), and with
;; OWN as the standard's reader takes them.
(defun records (text &optional own)
  (let ((package "COMMON-LISP-USER") (start 0) (found nil) (whole t))
    (loop
      (let ((in (find-package package)) (form nil) (position nil))
        (unless in
          (setq whole nil)
          (return))
        (handler-case (multiple-value-setq (form position)
                        (let ((*package* in)) (as-written text start own)))
          (error ()
            (setq form nil
                  position (end-of-unread text start))))
        (when (null position)
          (setq whole nil)
          (return))
        (when (eq form *nothing*)
          (return))
        (cond ((not (and (consp form) (eq (car form) 'in-package) (consp (cdr form))))
               (setq found (cons (list start position package (key-of form in) (defined-by form)) found)))
              ((or (stringp (car (cdr form))) (symbolp (car (cdr form))))
               (setq package (string (car (cdr form)))))
              (t
               (setq whole nil)
               (return)))
        (setq start position)))
    (values (reverse found) (and whole package))))

;; What a new defined.lisp begins with. (The lines are put together here
;; and not in one control string: FORMAT has no way of going on in the next
;; line on ClaraOS.)
(defvar *first-lines*
  (concatenate 'string
               (format nil ";;;; What was defined at the prompt, as it was typed. ClaraOS writes a form~%")
               (format nil ";;;; here when it has been evaluated, in the place of an earlier one that~%")
               (format nil ";;;; defined the same name, and loads this file into a world that is made~%")
               (format nil ";;;; anew, after init.lisp. It is yours to read and to change.~%")))

;; Where a form begins that is read from START on and ends at END: after
;; the blank characters and the comments that stand before it, which are
;; no part of it.
(defun form-start (text start end)
  (loop
    (cond ((>= start end)
           (return end))
          ((blank-p (char text start))
           (setq start (1+ start)))
          ((char= (char text start) #\;)
           (loop
             (when (or (>= start end) (char= (char text start) #\Newline))
               (return))
             (setq start (1+ start))))
          (t
           (return start)))))

;; And where it ends, when reading it ended at END: a reader may take a
;; blank character after a form with it, which is no part of the form
;; either.
(defun form-end (text start end)
  (loop
    (unless (and (> end start) (blank-p (char text (1- end))))
      (return end))
    (setq end (1- end))))

;; What this world has of a file of /home: the text of the file as it was
;; when the world last loaded it or wrote it, or NIL.
(defun known (file)
  (cdr (assoc file *known* :test #'string=)))

(defun know (file text)
  (let ((entry (assoc file *known* :test #'string=)))
    (if entry
        (rplacd entry text)
        (setq *known* (cons (cons file text) *known*)))
    text))

;; Whether two forms that were read of one text are the same form. What
;; the reader makes anew each time is held by what it is: a list by its
;; items, a string by its characters, a vector by its elements, and a
;; symbol that is in no package by its name. LEFT is a list of one number,
;; which counts the conses down: a form that goes round in itself, after a
;; #1=, is not gone through for ever, and is not the same.
(defun alike (one other left)
  (loop
    (cond ((consp one)
           (rplaca left (1- (car left)))
           (unless (and (consp other) (> (car left) 0) (alike (car one) (car other) left))
             (return nil))
           (setq one (cdr one)
                 other (cdr other)))
          ((symbolp one)
           (return (and (symbolp other)
                        (or (eq one other)
                            (and (null (symbol-package one)) (null (symbol-package other))
                                 (string= (symbol-name one) (symbol-name other)))))))
          ((stringp one)
           (return (and (stringp other) (string= one other))))
          ((and (vectorp one) (not (bit-vector-p one)))
           (return (and (vectorp other) (not (stringp other)) (not (bit-vector-p other))
                        (= (length one) (length other))
                        (dotimes (i (length one) t)
                          (unless (alike (aref one i) (aref other i) left)
                            (return nil))))))
          (t
           (return (equal one other))))))

;; Whether a new world reads TEXT as this prompt does, in the package IN:
;; the form as the standard's reader takes it, held against the form as
;; the reader takes it by what is set here. Both are read as they are
;; written, so nothing is evaluated for it. A text that either cannot
;; read is not the same to the two.
(defun same-reading-p (text in)
  (let ((*package* in))
    (handler-case
        (alike (as-written text 0 t) (as-written text 0 nil) (list (+ 100 (* 16 (length text)))))
      (error () nil))))

;; What goes into defined.lisp of a form that was typed: the text as it
;; was typed, when a new world reads it as the prompt did. A prompt reads
;; by what somebody set there, a *READ-BASE*, the case of the readtable, a
;; macro character, and a new world reads the file as the standard says.
;; A text that means something else there is not written down: the form
;; is, as the printer writes it by the standard's values in the form's
;; package (Julio's issue #509), with a label where the form has one
;; object twice. So (defun ten () 10) that was typed while *READ-BASE* was
;; 8 is (DEFUN TEN NIL 8) in the file. A form that has no such text, with
;; a function in it, is an error here, which RECORD says.
(defun kept (form text package)
  (let ((in (find-package package)))
    (if (or (null in) (same-reading-p text in))
        text
        (with-standard-io-syntax
          (let ((*package* in) (*print-circle* t))
            (prin1-to-string form))))))

;; The packages that the symbols of a form are in, added to FOUND. LEFT
;; counts the conses down, as in ALIKE.
(defun homes (form found left)
  (loop
    (cond ((and (consp form) (> (car left) 0))
           (rplaca left (1- (car left)))
           (setq found (homes (car form) found left)
                 form (cdr form)))
          (t
           (return (if (and form (symbolp form) (symbol-package form))
                       (adjoin (symbol-package form) found)
                       found))))))

;; The applications whose files a new world must have loaded before it can
;; read FORM and evaluate it, by their names: the ones whose files made a
;; package that the form has a symbol of, or the package that the form was
;; read in, or one that a DEFPACKAGE names to use or to import from. The
;; launcher knows which packages a file made (CLARA.WINDOWS:PACKAGE-APPLICATION).
(defun needs (form package)
  (let ((packages (homes form (list (find-package package)) (list 50000))) (names nil))
    (when (and (consp form) (eq (car form) 'defpackage))
      (dolist (option (ignore-errors (cdr (cdr form))))
        (when (and (consp option) (member (car option) '(:use :import-from :shadowing-import-from)))
          (dolist (named (if (eq (car option) :use) (cdr option) (list (car (cdr option)))))
            (setq packages (adjoin (ignore-errors (find-package named)) packages))))))
    (dolist (package packages (reverse names))
      (let ((name (and package (clara.windows:package-application package))))
        (when (and name (not (member name names :test #'string=)))
          (setq names (cons name names)))))))

;; A text that is defined.lisp, with a line in it that has the file of the
;; application NAME loaded, when it has no such line yet. The line stands
;; behind the form that installs the application, when the text has one,
;; and otherwise before the first form: an application of the system's or
;; of a package's is in the launcher's list before the text is loaded.
(defun needing (text name)
  (let ((records (records text t)) (line (standard-text "(clara.windows:load-application ~S)" name)))
    (if (find (standard-text "LOAD-APPLICATION ~S" name) records :key #'fourth :test #'equal)
        text
        (let* ((installs (find (standard-text "INSTALL-APPLICATION ~S" name) records :key #'fourth :test #'equal))
               (top (form-start text 0 (length text))))
          (cond (installs
                 (let ((end (form-end text (first installs) (second installs))))
                   (concatenate 'string (subseq text 0 end) (format nil "~%~%~A" line) (subseq text end))))
                ((< top (length text))
                 (concatenate 'string (subseq text 0 top) (format nil "~A~%~%" line) (subseq text top)))
                (t
                 (concatenate 'string text (format nil "~%~A~%" line))))))))

;; TEXT, a form that was read in the package of that name, goes into
;; defined.lisp: where an earlier form of the same name is, or at the end,
;; after a line that says which package it is read in when that is not
;; the package of what stands before it. What it defines is seen in the
;; form as it is written, like the forms of the file (RECORDS): whoever
;; typed it has had its forms after #. evaluated. NEEDS are the
;; applications whose files the form needs, and the file gets a line for
;; each that it has none for (NEEDING).
(defun note (text package &optional needs)
  (let* ((name (home-file "defined.lisp"))
         (there (there-p (home) "defined.lisp"))
         (was (if there (clara.fat:file-text name) *first-lines*))
         (old (let ((file was))
                (dolist (need needs file)
                  (setq file (needing file need)))))
         (in (find-package package))
         (key (and in (key-of (let ((*package* in)) (as-written text 0 t)) in))))
    (multiple-value-bind (records last) (records old t)
      (let* ((same (and key (find-if (lambda (record)
                                       (and (string= (third record) package) (equal (fourth record) key)))
                                     records)))
             (new (if same
                      (concatenate 'string (subseq old 0 (form-start old (first same) (second same))) text
                                   (subseq old (form-end old (first same) (second same))))
                      (concatenate 'string old
                                   (if (and last (string= last package))
                                       ""
                                       (format nil "~%(cl:in-package ~S)~%" package))
                                   (format nil "~%~A~%" text)))))
        (write-text name new)
        ;; The world has this form, having evaluated it, and the files that
        ;; it needs. It has the rest of the file when the file was what the
        ;; world last saw of it; what somebody wrote into it since is still
        ;; to be loaded.
        (when (or (not there) (equal was (known "defined.lisp")))
          (know "defined.lisp" new))))))

;; Whether NAME is the name of a function: a symbol, or (SETF symbol).
(defun function-name-p (name)
  (or (symbolp name)
      (and (consp name) (eq (car name) 'setf) (consp (cdr name)) (symbolp (car (cdr name)))
           (null (cddr name)))))

;; A form that takes back what another form put into the world for good:
;; the window manager's two, which take an application or a command out of
;; the launcher's list, FMAKUNBOUND, which takes the function of a
;; name away, or its macro, or its generic function with all its methods,
;; and MAKUNBOUND, which takes the value of a variable away.
;; What such a form takes back, as keys, or NIL. A key that is a text is
;; what the forms that put it there define (KEY-OF); one that is (text)
;; stands for every key that begins with the text, the methods of one name.
;; A key (:function . name) or (:variable . name) holds the name as a
;; symbol, which is held against what a form defines (DEFINED-BY, TAKEN-P):
;; FMAKUNBOUND and MAKUNBOUND know the name as a symbol, so a name in
;; another package than the form that defined it, or the same name in two
;; packages, is told apart (issue #308). A name that is worked out,
;; (fmakunbound (car names)), is no symbol here and finds nothing.
(defun taken-back (form)
  (and (consp form)
       (cond ((eq (car form) 'clara.windows:remove-application)
              (list (standard-text "DEFINE-APPLICATION ~S" (car (cdr form)))
                    (standard-text "INSTALL-APPLICATION ~S" (car (cdr form)))
                    ;; and the line that asks for its file, for a form that needs it (NEEDING)
                    (standard-text "LOAD-APPLICATION ~S" (car (cdr form)))))
             ((eq (car form) 'clara.windows:remove-command)
              (list (standard-text "DEFINE-COMMAND ~S" (car (cdr form)))))
             ;; a line of Settings: each that has the name, for any variable
             ((and (eq (car form) 'clara.windows:remove-setting) (stringp (car (cdr form))))
              (list (list (standard-text "DEFINE-SETTING ~S " (car (cdr form))))))
             ((and (eq (car form) 'fmakunbound) (consp (cdr form))
                   (consp (car (cdr form))) (eq (car (car (cdr form))) 'quote))
              (let ((name (car (cdr (car (cdr form))))))
                (and (function-name-p name) (list (cons :function name)))))
             ;; MAKUNBOUND takes the value of a variable away: the DEFVAR or the
             ;; DEFPARAMETER that gave it one goes, so that a world made of the
             ;; text has no value for it either.
             ((and (eq (car form) 'makunbound) (consp (cdr form))
                   (consp (car (cdr form))) (eq (car (car (cdr form))) 'quote))
              (let ((name (car (cdr (car (cdr form))))))
                (and (symbolp name) (list (cons :variable name))))))))

;; Whether a form that KEY and DEFINED tell of is one that KEYS take back.
;; KEY is its text (KEY-OF) and DEFINED what it defines as (head . name)
;; (DEFINED-BY). A key that is a text is held against KEY, whole, and one
;; that is (text) as a prefix, the methods of a name. A key
;; (:function . name) is held against DEFINED: the name as a symbol, and
;; the form's first word one that gives a function a name; (:variable . name)
;; the same, for the words that give a variable a value (issue #308).
(defun taken-p (key keys &optional defined)
  (some (lambda (one)
          (cond ((and (consp one) (keywordp (car one)))
                 (and defined
                      (member (car defined)
                              (if (eq (car one) :function)
                                  '(defun defmacro defgeneric defmethod)
                                  '(defvar defparameter)))
                      (equal (cdr defined) (cdr one))))
                ((consp one) (and key (starts-with (car one) key)))
                (t (and key (equal one key)))))
        keys))

;; The forms of defined.lisp that define one of KEYS go out of it, in
;; whichever package they were read, each with the line that it ends: a
;; world that is made of the text is to be without them, like this one.
;; What stood before such a form, a comment, stays. T when a form went, so
;; that RECORD knows whether anything was taken out (issue #308).
(defun forget (keys)
  (when (there-p (home) "defined.lisp")
    (let* ((name (home-file "defined.lisp")) (old (clara.fat:file-text name)) (new old))
      ;; From the last one back, so that the places of the ones before stay what they were.
      (dolist (record (reverse (records old t)))
        (when (taken-p (fourth record) keys (fifth record))
          (let* ((start (form-start new (first record) (second record)))
                 (end (form-end new (first record) (second record)))
                 (after (if (and (< end (length new)) (char= (char new end) #\Newline)) (1+ end) end)))
            ;; and of two empty lines that the form stood between, one
            (when (and (>= start 2) (char= (char new (- start 1)) #\Newline) (char= (char new (- start 2)) #\Newline)
                       (< after (length new)) (char= (char new after) #\Newline))
              (setq after (1+ after)))
            (setq new (concatenate 'string (subseq new 0 start) (subseq new after))))))
      (unless (string= new old)
        (write-text name new)
        (when (equal old (known "defined.lisp"))
          (know "defined.lisp" new))
        t))))

;; Whether a slot of a DEFCLASS makes NAME: a symbol or (SETF symbol).
;; :ACCESSOR x makes x a reader and (SETF x) a writer; :READER x a reader;
;; :WRITER x the writer that is named x, which is a symbol or (SETF symbol).
(defun slot-makes-p (slot name)
  (and (consp slot)
       (do ((rest (cdr slot) (cddr rest)) (made nil))
           ((or made (not (consp (cdr rest)))) made)
         (let ((key (car rest)) (value (car (cdr rest))))
           (setq made (case key
                        (:accessor (or (equal value name) (equal (list 'setf value) name)))
                        (:reader (equal value name))
                        (:writer (equal value name))))))))

;; Whether a DEFCLASS in defined.lisp makes NAME for a slot: an accessor,
;; a reader or a writer (issue #308). Such a function is in no form that
;; FMAKUNBOUND forgets, since the DEFCLASS stays; the FMAKUNBOUND is
;; written down instead, so a new world runs it and has no function either.
(defun provides-accessor-p (text name)
  (some (lambda (record)
          (and (consp (fifth record)) (eq (car (fifth record)) 'defclass)
               (let ((form (ignore-errors
                             (let ((*package* (find-package (third record))))
                               (as-written text (form-start text (first record) (second record)) t)))))
                 (and (consp form) (consp (cddr form)) (consp (cdddr form))
                      (some (lambda (slot) (slot-makes-p slot name)) (car (cdddr form)))))))
        (records text t)))

;; Whether FORM is (fmakunbound 'name) for a function that a DEFCLASS made
;; for a slot: its function is in no form to forget, and the FMAKUNBOUND is
;; written down after the DEFCLASS instead (issue #308). Read on the volume
;; that the machine was started from, where RECORD calls this.
(defun accessor-fmakunbound-p (form)
  (and (consp form) (eq (car form) 'fmakunbound) (consp (cdr form))
       (consp (car (cdr form))) (eq (car (car (cdr form))) 'quote)
       (function-name-p (car (cdr (car (cdr form)))))
       (there-p (home) "defined.lisp")
       (provides-accessor-p (clara.fat:file-text (home-file "defined.lisp"))
                            (car (cdr (car (cdr form)))))))

;; Where in /home/defined.lisp the form begins that gave NAME its function,
;; counting a new line as one character, or NIL when no such form is there.
;; NAME is a symbol or (SETF symbol). ED opens the file there (issue #618).
;; The form is one of those that FMAKUNBOUND takes back: a DEFUN, a
;; DEFMACRO, a DEFGENERIC or the first DEFMETHOD of the name. The name is
;; held as a symbol, so one of another package finds its own form.
(defun place-of-name (name)
  (and *boot-volume* (function-name-p name)
       (clara:with-lock-held (*home-lock*)
         (on-volume (*boot-volume*)
           (and (there-p (home) "defined.lisp")
                (let* ((text (clara.fat:file-text (home-file "defined.lisp")))
                       (match (find-if (lambda (record)
                                         (taken-p (fourth record) (list (cons :function name)) (fifth record)))
                                       (records text t))))
                  (and match (form-start text (first match) (second match)))))))))

;; What ED opens for NAME, the name of a function: a symbol or (SETF
;; symbol) (issue #618). (:file name place) to open /home/defined.lisp at
;; the character PLACE where the form that defined NAME begins. (:text
;; string) to open an Emma with no file that holds the text that the
;; printer writes of the function's lambda expression
;; (FUNCTION-LAMBDA-EXPRESSION), for a function that kept no form there.
;; NIL when neither is to be had: a compiled function that kept no form and
;; no lambda expression, or a name that no function has.
(defun ed-target (name)
  (let ((place (place-of-name name)))
    (if place
        (list :file (home-file "defined.lisp") place)
        (let ((lambda (and (function-name-p name) (fboundp name)
                           (ignore-errors (function-lambda-expression (fdefinition name))))))
          (and (consp lambda)
               (list :text (let ((*print-pretty* t) (*print-readably* nil) (*print-circle* t))
                             (prin1-to-string lambda))))))))

;; From a REPL: a form was typed and went well. One that defines
;; something is written down, on the volume that the machine was started
;; from, and one that takes such a thing back takes it out of what was
;; written down; one at a time. That it could not be done is said, and is
;; no error of the form's. What is written is the text that a new world
;; reads as this form (KEPT), with what the form needs (NEEDS).
(defun record (form text package)
  (when *boot-volume*
    (let ((keys (taken-back form)))
      (when (or keys (defining-p form))
        (handler-case
            (clara:with-lock-held (*home-lock*)
              (on-volume (*boot-volume*)
                (if keys
                    ;; A function that a DEFCLASS made for a slot is in no
                    ;; form to forget: the FMAKUNBOUND is written down, so a
                    ;; new world runs it after the DEFCLASS and has it gone
                    ;; too (issue #308).
                    (unless (forget keys)
                      (when (accessor-fmakunbound-p form)
                        (note (kept form (trimmed text) package) package (needs form package))))
                    (note (kept form (trimmed text) package) package (needs form package)))))
          (error (condition)
            (say (if keys
                     "home: what was taken back could not be taken out of ~A: ~A"
                     "home: what was defined could not be written down in ~A: ~A")
                 (home-file "defined.lisp") condition)))))
    ;; and a form that set something of the system's has it written down
    (keep-settings)))

;;; The lines that were typed
;;;
;;; The lines that the arrows bring back at the prompt of a REPL are
;;; written down in /home/history.txt as they are read (lisp/terminal.lisp
;;; says what the file holds, issue #168), and every start gives the world
;;; the lines that the file has. So a world that a newer system made of the
;;; files has them, and a world after a machine that stopped without a
;;; shutdown has the ones that were read after it was saved. A line is
;;; added at the end of the file, which takes only its own bytes to the
;;; disk (CLARA.FAT::ADD-TO-FILE); the whole file is written when the lines
;;; are set, when a start finds more than are kept, and when the file is not
;;; as this start left it. That it cannot be written is said once in a
;;; start, and the prompt goes on.

(defvar *lines-written* nil) ; how many bytes the file has as this start wrote it last, and what the volume counted then
(defvar *lines-said* nil)    ; that the file could not be written was said in this start

(defun lines-file ()
  (home-file "history.txt"))

;; The memory that TEXT is in, as UTF-8, INSIDE bytes from its start, and
;; how many bytes the text is: FUNCTION is called with the memory and the
;; number of bytes.
(defun with-text-memory (text inside function)
  (let* ((bytes (clara.unsafe:string-bytes text))
         (pages (max 1 (floor (+ inside bytes 4095) 4096)))
         (memory (clara.unsafe:allocate-memory pages)))
    (unwind-protect
         (progn
           (clara.unsafe:string-memory text (+ memory inside))
           (funcall function memory bytes))
      (clara.unsafe:free-memory memory pages))))

;; From a terminal: TEXT is the end of history.txt, or with WHOLE all of it.
(defun write-lines (text whole)
  (when *boot-volume*
    (handler-case
        (on-volume (*boot-volume*)
          (let* ((name (lines-file)) (written *lines-written*)
                 (added (and written (not whole)
                             (with-text-memory text (mod (car written) 512)
                               (lambda (memory bytes)
                                 (let ((count (clara.fat::add-to-file name memory (+ (car written) bytes) (car written)
                                                                      (cdr written))))
                                   (and count (cons (+ (car written) bytes) count))))))))
            (setq *lines-written* nil)
            (setq *lines-written*
                  (or added
                      (let ((all (if (or whole (not (there-p (home) "history.txt")))
                                     text
                                     (concatenate 'string (clara.fat:file-text name) text))))
                        (with-text-memory all 0
                          (lambda (memory bytes)
                            (cons bytes (nth-value 1 (clara.fat::write-counted name memory bytes))))))))))
      (error (condition)
        (setq *lines-written* nil)
        (unless *lines-said*
          (setq *lines-said* t)
          (say "home: the lines that were typed could not be written down in ~A: ~A" (lines-file) condition))))))

;; A start gives the world the lines of the file (CLARA.TERMINAL::LINES-TAKEN).
(defun take-lines ()
  (setq *lines-written* nil
        *lines-said* nil)
  (if (home-has "history.txt")
      ;; A file that cannot be read now is left as it is.
      (let ((text (ignore-errors (on-volume (*boot-volume*) (clara.fat:file-text (lines-file))))))
        (when text
          (clara.terminal::lines-taken text)))
      (clara.terminal::lines-taken nil)))

(setq clara.terminal::*keeper* #'write-lines)

;; The beginning of a text, on one line, for a report, whose lines stay
;; under a hundred characters with what stands before it.
(defun brief (text)
  (let ((line (trimmed text)) (cut 84))
    (dotimes (i (length line))
      (when (and (< i cut) (char= (char line i) #\Newline))
        (setq cut i)))
    (if (> (length line) cut)
        (concatenate 'string (subseq line 0 cut) " ...")
        line)))

;; A form of one of the files of /home is evaluated. A LOAD is called here,
;; and not evaluated as it stands: one that names one of those files
;; would have a file load itself, without end, and is refused.
(defun evaluate (form)
  (if (and (consp form) (eq (car form) 'load))
      (let ((arguments (mapcar #'eval (cdr form))))
        (when (home-name-p (car arguments))
          (error "~A is loaded into a new world by itself, and not by a form of ~A" (car arguments) (home)))
        (apply #'load arguments))
      (eval form)))

;; The forms of a text that is one of the files of /home, each as the name of
;; the package that it is read in and its text: what a world that has
;; loaded the text has of it.
(defun pieces (text &optional own)
  (mapcar (lambda (record)
            (cons (third record)
                  (subseq text (form-start text (first record) (second record))
                          (form-end text (first record) (second record)))))
          (records text own)))

;; The form of a text between START and END as READ gives it, for whoever
;; is about to evaluate it. FORM is how it is written there. When that
;; has a form after #. in it, which PASSED says, the text is read again,
;; and the form is evaluated then, the one time. *NOTHING* comes of a text
;; that has no form after all, a #+ that such a form did not hold for.
;; With OWN the text is defined.lisp's, and is read as the standard has
;; the reader (AS-WRITTEN).
(defun as-read (form passed text start end own)
  (cond ((not passed)
         form)
        (own
         (clara:with-standard-reader (read-from-string text nil *nothing* :start start :end end)))
        (t
         (let ((*read-suppress* nil))
           (read-from-string text nil *nothing* :start start :end end)))))

;; Whether a name is there by now that lisp/clos.lisp said was not: a
;; class, a type or a method combination (CLARA.CLOS::THERE-P). That
;; function is looked up when it is asked, and FIND-CLASS is asked as
;; well: the tests under SBCL load this file before that one, and have
;; SBCL's classes beside its own.
(defun name-there-p (name)
  (or (find-class name nil)
      (let ((asks (and (find-package "CLARA.CLOS") (find-symbol "THERE-P" "CLARA.CLOS"))))
        (and asks (fboundp asks) (funcall asks name)))))

;; Whether what a condition says was not there is there now: the function
;; of an UNDEFINED-FUNCTION, the value of an UNBOUND-VARIABLE, what
;; another CELL-ERROR names, a class, a type or a method combination,
;; which is what lisp/clos.lisp signals for one that is not there
;; (CLARA.CLOS::THERE-P), with the structure that a DEFSTRUCT includes and
;; a type of condition (lisp/boot.lisp), and the package of a
;; PACKAGE-ERROR. A slot without a value is nothing to wait for.
(defun arrived-p (condition)
  (ignore-errors
    (cond ((typep condition 'undefined-function) (fboundp (cell-error-name condition)))
          ((typep condition 'unbound-variable) (boundp (cell-error-name condition)))
          ((typep condition 'unbound-slot) nil)
          ((typep condition 'cell-error) (name-there-p (cell-error-name condition)))
          ((typep condition 'package-error) (find-package (package-error-package condition))))))

;; What a form that failed waits for, from the condition that it failed
;; with: the condition, when it says that something with a name was not
;; there, and that is not there. NIL for every other condition: nothing
;; that comes later makes such a form go well, and to evaluate it again
;; would only do again what it did before it failed (Julio's issue #475).
(defun wanting (condition)
  (and (or (typep condition 'cell-error) (typep condition 'package-error))
       (not (arrived-p condition))
       condition))

;; Whether a form that was passed over is to be tried now, from what
;; LOAD-FORMS keeps of what it waits for: T for a form that was never
;; evaluated, which is read again; a condition for one that failed for
;; want of something, when that is there by now; and NIL for one that is
;; not tried again.
(defun ready-p (wants)
  (if (eq wants t)
      t
      (and wants (arrived-p wants))))

;; A form that was passed over, read again in its package and evaluated,
;; when the rest of the file has been gone through. ONE is what LOAD-FORMS
;; keeps of such a form. NIL when it went well this time, and otherwise why
;; it did not: the condition, or that its package is still not there. The
;; second value is what the form waits for from here on (READY-P): a form
;; that still cannot be read was not evaluated, and neither was one whose
;; package is not there, and a form that names a package did nothing.
(defun try-again (text one own)
  (let ((in (find-package (first one))) (wants t))
    (if in
        (handler-case
            (let* ((*package* in)
                   (read (multiple-value-list (as-written text (second one) own))))
              ;; from here on the form is evaluated, with what stands after a #. in it
              (setq wants (and (consp (first read)) (eq (car (first read)) 'in-package)))
              (let ((form (as-read (first read) (third read) text (second one) (third one) own)))
                (unless (eq form *nothing*)
                  (evaluate form)))
              (values nil nil))
          (serious-condition (condition)
            (values condition (or wants (wanting condition)))))
        (values (format nil "its package, ~A, is not there" (first one)) t))))

;; The forms of a file, evaluated one after the other, as COMMON-LISP-USER
;; finds them. A form that fails is passed over, and the forms after it
;; are evaluated all the same. So is a form that cannot be read, when the
;; reader can tell where it ends (END-OF-UNREAD). When a form that says
;; which package the next ones are read in fails, those are passed over
;; too, up to the next such form: they would be read in a package that
;; they were not written for.
;;
;; What was passed over is tried again when the rest of the file has been
;; gone through (Julio's issue #269): a form may stand before what it
;; needs, one that was typed again and took the place of the form that it
;; was first, or one that names a package which a form further down makes.
;; The forms are tried in the order of the file, each read in its own
;; package (TRY-AGAIN), round after round for as long as a round takes one
;; of them. A form that was evaluated and failed is evaluated again only
;; when it failed for want of something that had a name, a function, a
;; variable, a class, a type, a method combination or a package, and that
;; is there by now (WANTING, READY-P; Julio's issue #475): what it did
;; before it failed, it then does a second time, and a form that fails
;; for any other reason would do that for nothing. A form that was not
;; evaluated, one that cannot be read or whose package is not there, is
;; read again in every round. Of each such form is kept (package start
;; end reason wants counted): the name of the package that it is read
;; in, where it stands in the text, why it was passed over, what it
;; waits for, and whether it is counted when it goes well.
;;
;; The values: how many forms went well; what did not in the end, each as
;; the beginning of its text and the reason, in the order of the file; and
;; the text that was read. Where the text cannot be gone through any
;; further, a list that does not close, what is left of it is the last of
;; those that did not go well, as one. The file is the one on the volume
;; that the machine was started from, wherever its forms have names looked
;; up afterwards. With HAD, a text that the world has loaded before, only
;; the forms that are not in it are evaluated and counted, and the ones
;; that name a package.
;;
;; A form is read as it is written, to see where it ends and whether the
;; world has it (AS-WRITTEN). Nothing of a form that is passed over is
;; evaluated that way, and of one that is not, a form after #. is
;; evaluated when the form itself is, where what it fails with is the
;; form's failure (AS-READ). The forms of defined.lisp are read as the
;; standard has the reader, and evaluated as the world is: a form that
;; sets *READ-BASE* sets it for the prompts, and not for the forms after
;; it in the file.
(defun load-forms (name &optional had)
  (let* ((text (on-volume (*boot-volume*) (clara.fat:file-text name))) (start 0) (count 0)
         (waiting nil) (rest nil) (own (own-p name))
         (skip (and had (pieces had own))) (missing nil)
         (*package* (find-package "COMMON-LISP-USER")))
    (loop
      (let ((package (package-name *package*)) (form nil) (position nil) (passed nil) (refused nil))
        (handler-case (multiple-value-setq (form position passed)
                        (as-written text start own))
          (error (condition)
            (setq refused condition
                  position (end-of-unread text start))))
        (when (null position)
          (setq rest (list (list (brief (subseq text start)) refused)))
          (return))
        (when (and (not refused) (eq form *nothing*))
          (return))
        (let* ((piece (subseq text (form-start text start position) (form-end text start position)))
               (names-package (and (consp form) (eq (car form) 'in-package)))
               (old (and skip
                         (find-if (lambda (one) (and (string= (car one) package) (string= (cdr one) piece))) skip)))
               (in package) (reason nil) (wants t))
          (cond (names-package
                 (handler-case
                     (progn
                       (evaluate (as-read form passed text start position own))
                       (setq missing nil)
                       (unless had
                         (setq count (1+ count))))
                   (serious-condition (condition)
                     ;; the name as FIND-PACKAGE takes it, and not in the letters of *PRINT-CASE*
                     (setq missing (standard-text "~A" (car (cdr form)))
                           reason condition))))
                (old nil)
                (missing
                 (setq in missing
                       reason (format nil "its package, ~A, is not there" missing)))
                (refused
                 (setq reason refused))
                (t
                 (handler-case
                     (let ((form (as-read form passed text start position own)))
                       (unless (eq form *nothing*)
                         (evaluate form)
                         (setq count (1+ count))))
                   (serious-condition (condition)
                     (setq reason condition
                           wants (wanting condition))))))
          (when reason
            (setq waiting (cons (list in start position reason wants (not (and names-package had))) waiting))))
        (setq start position)))
    (setq waiting (reverse waiting))
    (loop
      (let ((took nil) (still nil))
        (dolist (one waiting)
          (multiple-value-bind (reason wants)
              (if (ready-p (nth 4 one))
                  (try-again text one own)
                  (values (fourth one) (nth 4 one)))
            (cond (reason
                   (setq still (cons (list (first one) (second one) (third one) reason wants (nth 5 one)) still)))
                  (t
                   (setq took t)
                   (when (nth 5 one)
                     (setq count (1+ count)))))))
        (setq waiting (reverse still))
        (unless took
          (return))))
    (values count
            (append (mapcar (lambda (one)
                              (list (brief (subseq text (form-start text (second one) (third one))
                                                   (form-end text (second one) (third one))))
                                    (fourth one)))
                            waiting)
                    rest)
            text)))

(defun forms (count)
  (if (= count 1) "1 form" (format nil "~D forms" count)))

;; A file of the user's is loaded into the world, in a thread of its own
;; that is given so long and no longer: a text that does not come to an
;; end must not keep the machine from its prompt. What was done is said,
;; and the world has that text from then on. With NEW, only the forms that
;; the world does not have yet are loaded, and nothing is said when there
;; are none.
(defun load-home-file (file &optional new)
  (let* ((name (home-file file)) (had (and new (or (known file) "")))
         (done (clara:make-event "loaded")) (count 0) (failed nil) (text nil) (ended nil)
         (thread (clara::%own-thread
                  (lambda ()
                    (unwind-protect
                         (multiple-value-bind (went not read) (load-forms name had)
                           (setq count went
                                 failed not
                                 text read
                                 ended t))
                      (clara:signal-event done)))
                  :name "home")))
    (unless (clara:wait-event done *patience*)
      (clara:destroy-thread thread))
    (ignore-errors (clara:join-thread thread))
    (know file (or text (ignore-errors (on-volume (*boot-volume*) (clara.fat:file-text name))) ""))
    (cond ((not ended)
           (tell "home: ~A was not loaded to its end: it took more than ~D seconds, or could not be read"
                 name (floor *patience* 1000)))
          ((and new (= count 0) (null failed)))
          (t
           (let ((what (if new
                           (format nil "has ~A that this world did not have, which ~A loaded now" (forms count)
                                   (if (= count 1) "is" "are"))
                           (format nil "is loaded, ~A" (forms count)))))
             (cond (failed
                    (tell "home: ~A ~A~A, and ~A passed over:" name what (if new "" " of it")
                          (if (cdr failed) (format nil "~D were" (length failed)) "1 was"))
                    (dolist (one failed)
                      (tell "home:   ~A" (first one))
                      (tell "home:     ~A" (brief (format nil "~A" (second one))))))
                   (t
                    (tell "home: ~A ~A" name what))))))
    ended))

;; The directory that is the user's, made when it is not there, and what a
;; world that was made from the files gets of it: init.lisp, and then what
;; the REPLs wrote down.
(defun make-home ()
  (ignore-errors
    (on-volume (*boot-volume*)
      (unless (there-p "/" "home")
        (clara.fat:make-directory "/home")))))

(defun home-has (file)
  (and *boot-volume* (ignore-errors (on-volume (*boot-volume*) (there-p (home) file)))))

;; The files that a world is made of beside the system's, in the order in
;; which it loads them: what the system keeps of what was set goes last,
;; after every definition (Julio's issues #218 and #108).
(defvar *home-files* '("init.lisp" "defined.lisp" "settings.lisp"))

;; The three files, loaded whole into this world, which follows the text
;; from then on. That is what a start does for a world that it made, and
;; what a user asks for in a world that was made without the text, after
;; two starts that went wrong, when the text has been put right. The
;; window manager, when it runs, shows the letters that the text says.
(defun load-home ()
  (dolist (file *home-files*)
    (when (home-has file)
      (load-home-file file)))
  (settings-loaded)
  (setq *follows* t)
  (when (clara.windows:running-p)
    (clara.windows:redraw))
  nil)

;; For a world that came back as an image: what the three files have that
;; the world has not, which is what was defined after the world was saved
;; on a machine that then stopped without saving it, and what somebody
;; wrote into a file since. A world that was made without the text takes
;; none of it by itself.
(defun catch-up ()
  (when *follows*
    (dolist (file *home-files*)
      (when (home-has file)
        (let ((text (ignore-errors (on-volume (*boot-volume*) (clara.fat:file-text (home-file file))))))
          (when (and text (not (equal text (known file))))
            (load-home-file file t)))))
    (settings-loaded)))

;;; A world made again
;;;
;;; A world is its system's, and a newer system makes one of its own. What
;;; was defined comes across as text. What the text does not have is known
;;; to the world that is leaving and to nobody else, so that world leaves
;;; an account of itself for the system that is to be tried, in
;;; /clara/carried: forms, a line each, of keywords and strings, which a
;;; reader that does not know one passes over.
;;;
;;;   (:carried "from" "to")           the system that wrote it, and the one it is for
;;;   (:windows)                       the window manager was running
;;;   (:applications "NAME" ...)       the launcher's list, when its lines were moved: the applications in their order,
;;;   (:commands "NAME" ...)           and the commands
;;;   (:time-zone hours)               where the machine is, for the time of day
;;;   (:name "PACKAGE" "NAME" :function)   a function or a macro of the user's
;;;   (:name "PACKAGE" "NAME" :variable)   a variable of the user's, or one of the system's that was set
;;;   (:value "PACKAGE" "NAME" "text")     and its value, as COMMON-LISP-USER reads it
;;;
;;; What is the user's is what is in COMMON-LISP-USER and in the packages
;;; that were not there when the world was made, and of the system's own
;;; variables the ones that are a user's to set, when they are no longer as
;;; the system came (*SETTINGS*). The system that comes makes its world,
;;; loads the text into it, puts the launcher's list in its order, gives the
;;; variables their values, and says which names it does not have.

;; The variables of the system's that are a user's to set, the ones that
;; the window of the settings lists (lisp/settings.lisp), what opens at the
;; start, and the colours that a form sets (Julio's issue #214), each with
;; the value that it had when this file was loaded, which is the one that
;; the system came with: nothing of the user's has run by then. A world
;; that leaves says the ones that hold something else, whoever set them and
;; wherever, and the system that comes gives its own variables those
;; values. The time zone is not among them: it has a line of its own in the
;; account, which every system since 0.0.63 reads (STAND). The variable of
;; every other line of Settings goes with these (KEPT-SETTINGS).
(defvar *settings*
  (mapcar (lambda (symbol) (cons symbol (symbol-value symbol)))
          '(clara.windows:*font* clara.windows:*text-font* clara.windows:*clock*
            clara.sound:*volume* clara.terminal:*rows-kept* clara.terminal:*lines-kept*
            clara.windows:*opens* clara.syntax:*colors* clara.syntax:*stray* clara.syntax:*hint*
            clara.windows:*highlight*)))

;; The packages whose symbols are the user's: COMMON-LISP-USER, and every
;; package that was made since this world was, apart from the ones that
;; are called CLARA, which the launcher makes when it loads an application
;; of the system's, and the ones that came of a package which is installed
;; (lisp/parker.lisp): those are on the disk, and the world that is made
;; again has them from there.
(defun user-packages ()
  (let ((found nil) (installed (and *parker* (funcall (getf *parker* :packages)))))
    (dolist (package (list-all-packages))
      (let ((name (package-name package)))
        (when (or (string= name "COMMON-LISP-USER")
                  (not (or (starts-with "CLARA" name) (member name *system-packages* :test #'string=)
                           (member name installed :test #'string=))))
          (setq found (cons package found)))))
    (sort found #'string-lessp :key #'package-name)))

;; Is that made of nothing but what a text can say: numbers, characters,
;; strings, symbols that are in a package, and lists of those? As far as
;; 20000 parts go: a list that leads back into itself has no end.
(defun plain-p (value)
  (let ((left 20000) (pending (list value)))
    (loop
      (when (null pending)
        (return t))
      (let ((one (car pending)))
        (setq pending (cdr pending)
              left (1- left))
        (cond ((< left 0)
               (return nil))
              ((consp one)
               (setq pending (cons (car one) (cons (cdr one) pending))))
              ((or (integerp one) (characterp one) (stringp one)))
              ((and (symbolp one) (or (null one) (symbol-package one))))
              (t
               (return nil)))))))

;; A value as a text that COMMON-LISP-USER reads back as the same value,
;; or NIL when there is no such text of a reasonable length. The world
;; that reads it is another one, which has the reader's variables as the
;; standard has them: so the text is written that way and read back that
;; way (WITH-STANDARD-IO-SYNTAX), whatever *PRINT-BASE* and *READ-BASE*
;; and the others hold in this world. A 17 that this world writes in
;; sixteens, and reads back in sixteens, would be an 11 over there.
(defun as-text (value)
  (and (plain-p value)
       (handler-case
           (with-standard-io-syntax
             ;; (Not as *PRINT-READABLY* asks, though: what does not read back is found here, by
             ;; reading it, and under SBCL that variable has a character written by its name.)
             (let* ((*print-readably* nil)
                    (text (prin1-to-string value)))
               (and (<= (length text) 64000)
                    (equal value (read-from-string text))
                    text)))
         (error () nil))))

;;; What was set
;;;
;;; /home/settings.lisp has what the system keeps of a world that is no
;;; definition (Julio's issues #218 and #108): a form for each variable of
;;; KEPT-SETTINGS that does not hold what the system came with, and one
;;; that puts the launcher's list in its order when a line of it was moved.
;;; The system writes the whole file, when a line of Settings sets
;;; something, when a line of the list is moved, after every form that was
;;; typed at a prompt, and as the world is saved or the machine shut down;
;;; and only when the text is not the one that the world wrote or loaded
;;; last, so what somebody changed in the file stays there until the world
;;; sets something itself. A world that is made of the files loads it
;;; last, and a form of it that fails is said and passed over, as in the
;;; other two. A value that no text says, a function, is not written: a
;;; line of comment says so. A font is written as the list that makes it.

;; The variables that the system keeps of what was set, each as (symbol
;; value application): the value that the system came with, and the name
;; of the application whose file makes its package, or NIL. Those of
;; *SETTINGS*, the time zone, and the variable of every line of Settings
;; (CLARA.WINDOWS:DEFINE-SETTING) whose package is there.
(defun kept-settings ()
  (let ((kept (mapcar (lambda (setting) (list (car setting) (cdr setting) nil)) *settings*)))
    (dolist (line (clara.windows::setting-lines))
      (let ((symbol (clara.windows::setting-symbol line)))
        (when (and symbol (symbol-package symbol) (not (assoc symbol kept)))
          (setq kept (append kept (list (list symbol (clara.windows::setting-default line)
                                              (clara.windows::setting-application line))))))))
    kept))

;; A value as the text that sets it, in COMMON-LISP-USER and as the
;; standard reads, in small letters: 40, "Mono", 'clara.windows:day-and-time
;; and '("Mono" 15 :bold t). A font is the list that makes it. NIL when no
;; text says the value.
(defun setting-text (value)
  (let ((value (if (clara.type:font-p value) (font-said value) value)))
    (and (or (rationalp value) (plain-p value))
         (handler-case
             (with-standard-io-syntax
               (let* ((*print-readably* nil) (*print-case* :downcase) (*print-pretty* nil)
                      (text (prin1-to-string value)))
                 (and (<= (length text) 64000)
                      (equal value (read-from-string text))
                      (if (or (consp value) (and (symbolp value) (not (keywordp value)) (not (eq value t)) value))
                          (concatenate 'string "'" text)
                          text))))
           (error () nil)))))

;; The name of a variable as a form writes it, in small letters.
(defun variable-text (symbol)
  (with-standard-io-syntax
    (let ((*print-case* :downcase))
      (prin1-to-string symbol))))

;; What /home/settings.lisp is to say of this world, and whether it says
;; anything but its first lines.
(defun settings-text ()
  (let ((any nil) (loaded nil))
    (values
     (with-output-to-string (out)
       (write-line ";;;; What was set in Settings or at a prompt, and the order of the list" out)
       (write-line ";;;; under Applications. ClaraOS writes this file whole when you set" out)
       (write-line ";;;; something, and loads it into a world that is made anew, after" out)
       (write-line ";;;; init.lisp and defined.lisp. It is yours to read and to change." out)
       (dolist (kept (kept-settings))
         (let ((symbol (first kept)))
           (when (and (boundp symbol) (not (equal (symbol-value symbol) (second kept))))
             (let ((text (setting-text (symbol-value symbol))))
               (setq any t)
               (when (and text (third kept) (not (member (third kept) loaded :test #'string=)))
                 (setq loaded (cons (third kept) loaded))
                 (format out "~A~%" (standard-text "(clara.windows:load-application ~S)" (third kept))))
               (if text
                   (write-line (form-lines (format nil "(setq ~A" (variable-text symbol))
                                           (list (setting-part (symbol-value symbol) text)))
                               out)
                   (format out ";; ~A holds what no text can say, and is set at a prompt.~%"
                           (variable-text symbol)))))))
       (let ((order (clara.windows::arrangement)))
         (when order
           (setq any t)
           (write-line (form-lines "(clara.windows::arrange"
                                   (list (names-part (first order)) (names-part (second order))))
                       out))))
     any)))

;; A form of the file in lines of 80 characters at the most, where its
;; parts allow (Julio's second round of #218): HEAD and the parts on one
;; line when they fit. Otherwise HEAD has a line of its own, and each part
;; one after a space. A part is (text . items): a quoted list has its items
;; there, and goes over as many lines as they need, each after three
;; spaces. A text that is longer than a line by itself stays whole.
(defun form-lines (head parts)
  (let ((whole (format nil "~A~{ ~A~})" head (mapcar #'car parts))))
    (if (<= (length whole) 80)
        whole
        (with-output-to-string (out)
          (write-string head out)
          (loop for (part . more) on parts
                do (let ((end (if more "" ")")))
                     (terpri out)
                     (if (or (<= (+ 1 (length (car part)) (length end)) 80) (null (cdr part)))
                         (format out " ~A~A" (car part) end)
                         (let ((line " '(") (first t))
                           (loop for (item . others) on (cdr part)
                                 do (let ((tail (if others "" (concatenate 'string ")" end))))
                                      (if (and (not first) (> (+ (length line) 1 (length item) (length tail)) 80))
                                          (progn (write-line line out)
                                                 (setq line (concatenate 'string "   " item)))
                                          (setq line (concatenate 'string line (if first "" " ") item)))
                                      (setq first nil)))
                           (format out "~A)~A" line end)))))))))

;; A value and its TEXT as a part of a form: a list, quoted, has its items.
(defun setting-part (value text)
  (let ((value (if (clara.type:font-p value) (font-said value) value)))
    (cons text
          (and (consp value) (null (cdr (last value)))
               (let ((items (mapcar #'item-text value)))
                 (and (every #'identity items) items))))))

;; An item of a list that SETTING-TEXT says, as it says it inside the list.
(defun item-text (item)
  (handler-case
      (with-standard-io-syntax
        (let ((*print-readably* nil) (*print-case* :downcase) (*print-pretty* nil))
          (prin1-to-string item)))
    (error () nil)))

;; The names of the launcher's list as a part: '("REPL" "Emma").
(defun names-part (names)
  (cons (concatenate 'string "'" (setting-text-list names)) (mapcar #'item-text names)))

;; Names, as a list in a text: ("REPL" "Emma").
(defun setting-text-list (names)
  (with-standard-io-syntax
    (let ((*print-pretty* nil) (*print-readably* nil))
      (prin1-to-string names))))

;; The file says what this world has set, when that is not what the world
;; had set as it last wrote or loaded the file: what somebody wrote into
;; it stays until the world sets something. A world that has set nothing
;; writes no file that is not there. That it could not be written is said,
;; and is nobody's error.
(defun keep-settings ()
  (when *boot-volume*
    (handler-case
        (clara:with-lock-held (*home-lock*)
          (multiple-value-bind (text any) (settings-text)
            (unless (or (equal text *settings-said*)
                        (and (not any) (not (home-has "settings.lisp"))))
              (on-volume (*boot-volume*)
                (write-text (home-file "settings.lisp") text))
              (know "settings.lisp" text))
            (setq *settings-said* text)))
      (error (condition)
        (say "home: what was set could not be written down in ~A: ~A" (home-file "settings.lisp") condition)))))

;; The world has loaded what the file says: what it has set from now on is
;; held against that.
(defun settings-loaded ()
  (setq *settings-said* (ignore-errors (settings-text))))

;; The system that /clara/next says is to be tried at the next start, or
;; NIL.
(defun waiting ()
  (let ((text (and *boot-volume*
                   (ignore-errors
                     (on-volume (*boot-volume*)
                       (and (there-p "/clara/" "next") (clara.fat:file-text "/clara/next")))))))
    (and text (starts-with "try " text) (trimmed (subseq text 4)))))

;; A line of the account that is a word and names: (:word "one" "two").
(defun write-names (out word names)
  (format out "(:~A" word)
  (dolist (name names)
    (format out " ~S" name))
  (format out ")~%"))

;; Is it a time zone, as DECODE-UNIVERSAL-TIME takes one and the account
;; writes one: so many hours behind Greenwich, where a part of an hour is
;; a ratio, so many seconds of it?
(defun time-zone-p (zone)
  (and (rationalp zone) (<= -24 zone 24) (integerp (* 3600 zone))))

;; The account of this world, for the system TO, which is to take this
;; one's place.
(defun carry (to)
  (let* ((said nil)                     ; the variables of Settings that were said already
         (text (with-output-to-string (out)
                 (format out "(:carried ~S ~S)~%" (system) to)
                 (when (clara.windows:running-p)
                   (format out "(:windows)~%"))
                 (let ((order (clara.windows::arrangement)))
                   (when order
                     (write-names out "applications" (first order))
                     (write-names out "commands" (second order))))
                 (when (time-zone-p clara:*time-zone*)
                   (format out "(:time-zone ~D)~%" clara:*time-zone*))
                 ;; What was set of the system's own, as far as a text can say it: a font that is
                 ;; said as a list goes across, and a clock that is somebody's function does not. The
                 ;; variable of a line of an application's is in /home/settings.lisp, which loads its
                 ;; file, and the time zone has its line above.
                 (dolist (kept (kept-settings))
                   (let ((symbol (first kept)))
                     (unless (or (third kept) (eq symbol 'clara:*time-zone*) (not (boundp symbol))
                                 (equal (symbol-value symbol) (second kept)))
                       (let ((in (package-name (symbol-package symbol))) (value (as-text (symbol-value symbol))))
                         (setq said (cons symbol said))
                         (format out "(:name ~S ~S :variable)~%" in (symbol-name symbol))
                         (when value
                           (format out "(:value ~S ~S ~S)~%" in (symbol-name symbol) value))))))
                 (dolist (package (user-packages))
                   (let ((in (package-name package)) (own nil))
                     (do-symbols (symbol package)
                       (when (and (eq (symbol-package symbol) package) (or (fboundp symbol) (boundp symbol)))
                         (setq own (cons symbol own))))
                     (dolist (symbol (sort own #'string-lessp :key #'symbol-name))
                       (when (fboundp symbol)
                         (format out "(:name ~S ~S :function)~%" in (symbol-name symbol)))
                       (when (and (boundp symbol) (not (member symbol said)))
                         (format out "(:name ~S ~S :variable)~%" in (symbol-name symbol))
                         (let ((value (as-text (symbol-value symbol))))
                           (when value
                             (format out "(:value ~S ~S ~S)~%" in (symbol-name symbol) value))))))))))
    (on-volume (*boot-volume*)
      (write-text "/clara/carried" text))))

;; The account that the system before this one left for this one, as a
;; list of its forms, or NIL: when there is none, when it was written for
;; another system, or when it does not begin as one.
(defun read-carried ()
  (let ((text (ignore-errors
                (on-volume (*boot-volume*)
                  (and (there-p "/clara/" "carried") (clara.fat:file-text "/clara/carried")))))
        (forms nil) (start 0))
    (when text
      (loop
        (multiple-value-bind (form position)
            ;; as the account was written (AS-TEXT): in COMMON-LISP-USER, and in tens
            (handler-case (with-standard-io-syntax (read-from-string text nil *nothing* :start start))
              (error ()
                (return)))
          (when (eq form *nothing*)
            (return))
          (when (and (consp form) (keywordp (car form)))
            (setq forms (cons form forms)))
          (setq start position))))
    (setq forms (reverse forms))
    (and (eq (car (car forms)) :carried) (equal (third (car forms)) (system)) forms)))

;; An account is for one start, the one of the system that it was written
;; for, and of no use after it.
(defun forget-carried ()
  (ignore-errors
    (on-volume (*boot-volume*)
      (when (there-p "/clara/" "carried")
        (clara.fat:remove-file "/clara/carried")))))

;; A name of the account, as it is written at a prompt.
(defun written (package name)
  (if (string= package "COMMON-LISP-USER")
      name
      (concatenate 'string package "::" name)))

;; The names of a line of the account that is a word and names, or NIL
;; when there is no such line, or what it has is not names.
(defun names-of (word carried)
  (let ((names (cdr (assoc word carried))))
    (and (every #'stringp names) names)))

;; The launcher's list is in the order that the old world's had, when the
;; account says that its lines were moved there: the text has defined what
;; the list has by now, each name where it was first defined.
(defun arrange (carried)
  (when (or (assoc :applications carried) (assoc :commands carried))
    (handler-case
        (progn
          (clara.windows::arrange (names-of :applications carried) (names-of :commands carried))
          (tell "world: the launcher's list is in the order that its lines were moved into in the world before"))
      (error (condition)
        (tell "world: the launcher's list is not in the order that it had before: ~A" condition)))))

;; The machine is where the old world was told that it is, for the time of
;; day: the time zone is a number that somebody said at a prompt, which no
;; text has unless /home/init.lisp or /home/settings.lisp says it, and the
;; account goes by what was said last.
(defun stand (carried)
  (let* ((line (assoc :time-zone carried))
         (zone (and (consp (cdr line)) (cadr line))))
    (when (and (time-zone-p zone) (not (eql zone clara:*time-zone*)))
      (setq clara:*time-zone* zone)
      (tell "world: the time zone is ~D, as it was in the world before" zone))))

;; This world was made in the place of the one that left the account, and
;; has the text of /home in it. The launcher's list gets the order that it
;; had, and the machine the time zone. The variables get the values that
;; they had come to, where those were written down and are not the ones
;; that the text gave them; and what the old world had and this one has not
;; is said: a function that nothing defines here, a variable without a
;; value.
(defun arrive (carried)
  (arrange carried)
  (stand carried)
  (let ((put nil) (made nil) (lost nil) (with-value nil))
    (dolist (form carried)
      (when (and (eq (car form) :value) (stringp (second form)) (stringp (third form)) (stringp (fourth form)))
        (setq with-value (cons (written (second form) (third form)) with-value))
        (let ((package (find-package (second form))))
          (when package
            (handler-case
                (let ((symbol (intern (third form) package))
                      (value (with-standard-io-syntax (read-from-string (fourth form)))))
                  (unless (and (boundp symbol) (equal (symbol-value symbol) value))
                    (set symbol value)
                    (setq put (cons (written (second form) (third form)) put))))
              (error () nil))))))
    ;; One of them may be what the window manager read as it started, before
    ;; any of this: the letters of the bar.
    (when (and put (clara.windows:running-p))
      (clara.windows:redraw))
    (dolist (form carried)
      (when (and (eq (car form) :name) (stringp (second form)) (stringp (third form)))
        (let* ((package (find-package (second form)))
               (symbol (and package (find-symbol (third form) package)))
               ;; the package's own symbol, as the one of the account was, and not one that it has of another
               (here (and symbol
                          (eq (symbol-package symbol) package)
                          (if (eq (fourth form) :function) (fboundp symbol) (boundp symbol))))
               (name (written (second form) (third form))))
          (cond ((not here)
                 (setq lost (cons (if (eq (fourth form) :function)
                                      name
                                      (concatenate 'string name " (a variable)"))
                                  lost)))
                ((and (eq (fourth form) :variable) (not (member name with-value :test #'string=)))
                 (setq made (cons name made)))))))
    (when put
      (tell-names "world: 1 variable has the value that it had come to in the world before:"
                  "world: ~D variables have the values that they had come to in the world before:"
                  (reverse put)))
    (when made
      (tell-names "world: 1 variable held what is no text, and is as its form makes it here:"
                  "world: ~D variables held what is no text, and are as their forms make them here:"
                  (reverse made)))
    (if lost
        (tell-names "world: 1 name that the world before had is not defined in this one:"
                    "world: ~D names that the world before had are not defined in this one:"
                    (reverse lost))
        (tell "world: every function and every variable that the world before had is defined in this one"))))

;; The packages that are installed are told what kind of start this is
;; (lisp/parker.lisp): :MADE for a world that this start made from the
;; files, which loads them all; :RESUMED for one that came back as an image,
;; which takes what was installed since it was saved and lets go of what
;; was taken out; and :BARE for a world that is to be the system's alone.
;; They come before the text of /home, which may be written with them.
(defun packages (how)
  (when *parker*
    (handler-case (funcall (getf *parker* :start) how)
      (error (condition)
        (tell "packages: ~A" condition)))))

;; The world as it is now becomes the world that the machine starts in.
(defun save-world ()
  (tell "world: it is saved as it is now, and the next start is in it; (clara.system:report) says this again")
  (keep-settings)
  (handler-case (clara:save-image)
    (error (condition)
      (tell "world: no, it could not be saved: ~A" condition))))

;; What tells one saved world from another without reading it: how long
;; its file is, and where on the disk it begins.
(defun image-identity ()
  (ignore-errors
    (on-volume (*boot-volume*)
      (let ((entry (find-if (lambda (entry) (string-equal (clara.fat:entry-name entry) "clara.image"))
                            (clara.fat:entries "/clara/"))))
        (and entry (format nil "~D ~D" (clara.fat:entry-size entry) (clara.fat::entry-cluster entry)))))))

;; The world that was saved did not come to its prompt at the start before
;; this one, so the handoff passed it over, and this world was made in its
;; place. Once, that may have been anything, a machine that was switched
;; off as it started: the saved world is kept, with a note of which one it
;; was (/clara/passed), and the next start tries it again. When the same
;; world is passed over a second time, it is the world, and this one is
;; saved in its place.
(defun passed-over ()
  (let ((identity (image-identity))
        (noted (ignore-errors
                 (on-volume (*boot-volume*)
                   (and (there-p "/clara/" "passed") (trimmed (clara.fat:file-text "/clara/passed")))))))
    (cond ((null identity))
          ((equal noted identity)
           (tell "world: the world that was saved did not come to its prompt a second time: this one takes its place")
           (save-world)
           (forget-passed))
          (t
           (ignore-errors
             (on-volume (*boot-volume*)
               (write-text "/clara/passed" (format nil "~A~%" identity))))
           (tell "world: the world that was saved did not come to its prompt at the start before this one.")
           (tell "world:   It is kept, and the next start tries it once more; this world is of the files and of /home/")))))

(defun forget-passed ()
  (ignore-errors
    (on-volume (*boot-volume*)
      (when (there-p "/clara/" "passed")
        (clara.fat:remove-file "/clara/passed")))))

;; A world that this start made from the files gets what the user keeps as
;; text. After an upgrade it is the world that takes the place of the old
;; system's: the window manager is started when it was running there, so
;; that the forms of the text which open windows have somewhere to open
;; them; the account that the old world left is gone through; the
;; applications that *OPENS* names are launched, now that the text and the
;; account have said what they are (Julio's issue #107); and the world is
;; saved, without anybody asking, since the one on the disk is of no use
;; to this system. Saving it writes /home/settings.lisp as well, which an
;; older system did not write, with what the account set.
(defun make-world ()
  (let ((carried (and (state :trial) (read-carried))))
    (when (state :trial)
      (tell "world: made anew by ClaraOS ~A, of its files and of what ~A holds as text" (system) (home)))
    (when (assoc :windows carried)
      (unless (handler-case (let ((clara.windows::*holding* t)) (clara.windows:start)) (error () nil))
        (tell "world: the window manager was running in the world before, and could not be started in this one")))
    (packages :made)
    (load-home)
    (when (state :trial)
      (if carried
          (arrive carried)
          (tell "world: the system before this one left no account of its world: what that had beyond the text is not known"))
      (forget-carried)
      (when (and (assoc :windows carried) (clara.windows:running-p))
        (handler-case (clara.windows::open-first)
          (error (condition)
            (tell "world: what opens at the start could not be opened: ~A" condition))))
      (save-world))
    (when (state :passed-over)
      (passed-over))))

;; After two starts in a row that did not come to a prompt, the text may
;; be the reason: the world is made of the system's files alone, and says
;; what to do about it.
(defun make-bare-world ()
  (tell "home: the two starts before this one did not come to a prompt: what is in ~A is not loaded" (home))
  (tell "home:   this world is the system's alone. Put the files right, and (clara.system:load-home) loads them")
  (packages :bare))

;;; An upgrade

;; What the firmware calls the kernel of this machine's processor, and of
;; the other.
(defun kernel-name ()
  (if (member :arm64 *features*) "BOOTAA64.EFI" "BOOTX64.EFI"))

(defun other-kernel ()
  (if (member :arm64 *features*) "BOOTX64.EFI" "BOOTAA64.EFI"))

;; One file of a system, from where the system is taken from to the volume
;; that the machine was started from, when it is what the manifest says:
;; as long, and with that sum. READ gives a file of the system by its name:
;; the memory that it is in, how long it is, and how many page frames that
;; memory is.
(defun take-file (read directory file)
  (multiple-value-bind (memory size pages) (funcall read (first file))
    (unwind-protect
         (progn
           (unless (and (= size (second file)) (string= (clara.unsafe:sha-512 memory size) (third file)))
             (error "the file ~A~A is not what the manifest of its system says it is" directory (first file)))
           (on-volume (*boot-volume*)
             (clara.fat:write-file (concatenate 'string directory (first file)) memory size)))
      (clara.unsafe:free-memory memory pages))))

;; The system that MANIFEST describes, taken by READ, which gives a file of
;; it by its name, from another volume or from another machine: its
;; directory is made on the volume that the machine was started from, its
;; files are copied there, each held against the manifest, the manifest
;; goes last, which is what says that the system is whole, and then
;; /clara/next says that it is to be tried. Until that last file is
;; written the machine starts as it did before, whatever became of the
;; rest. Its name.
(defun take (read manifest)
  (let* ((name (car manifest)) (files (cdr manifest)) (directory (directory-of name)) (needed 65536))
    (unless (find-if (lambda (file) (string-equal (first file) (kernel-name))) files)
      (error "the system ~A has no kernel for this machine, which would be ~A" name (kernel-name)))
    (dolist (file files)
      (setq needed (+ needed (second file) 4096)))
    (on-volume (*boot-volume*)
      (remove-system name)
      (let ((free (clara.fat:free-bytes)))
        (when (< free needed)
          (error "the disk has ~D KiB free, and the system ~A takes ~D" (floor free 1024) name (floor needed 1024))))
      (clara.fat:make-directory directory))
    (dolist (file files)
      (take-file read directory file))
    (multiple-value-bind (memory size pages) (funcall read "manifest")
      (unwind-protect
           (on-volume (*boot-volume*)
             (clara.fat:write-file (concatenate 'string directory "manifest") memory size))
        (clara.unsafe:free-memory memory pages)))
    (on-volume (*boot-volume*)
      (write-text "/clara/next" (format nil "try ~A~%" name)))
    name))

;; How the files of a system are read that another volume holds.
(defun from-volume (volume name)
  (lambda (file)
    (on-volume (volume) (clara.fat:read-file (concatenate 'string (directory-of name) file)))))

;;; A system from another machine

;; The numbers of a system's version, as (0 0 28) of "0.0.28-41d0c97b", or
;; NIL for a name that does not begin with such numbers.
(defun version-of (name)
  (let ((numbers nil) (number nil))
    (dotimes (i (length name))
      (let* ((character (char name i)) (code (char-code character)))
        (cond ((<= 48 code 57)
               (setq number (+ (* 10 (or number 0)) (- code 48))))
              ((and number (or (char= character #\.) (char= character #\-)))
               (setq numbers (cons number numbers)
                     number nil)
               (when (char= character #\-)
                 (return)))
              (t
               (setq numbers nil
                     number nil)
               (return)))))
    (reverse (if number (cons number numbers) numbers))))

;; Is the system of one name a later version than that of another? Number
;; by number; two builds of one version are neither newer than the other.
(defun newer-p (name than)
  (let ((new (version-of name)) (old (version-of than)))
    (and new old
         (loop
           (cond ((and (null new) (null old)) (return nil))
                 ((null new) (return nil))
                 ((null old) (return t))
                 ((> (car new) (car old)) (return t))
                 ((< (car new) (car old)) (return nil)))
           (setq new (cdr new)
                 old (cdr old))))))

;; The address of something that is published at BASE.
(defun at-address (base &rest parts)
  (apply #'concatenate 'string base
         (if (and (> (length base) 0) (char= (char base (1- (length base))) #\/)) "" "/")
         parts))

;; Where ClaraOS is published, when nobody says: what the system knows of.
;; It is an address that begins with https://, and no other: a release is
;; held against its signature whatever road it came by, but which release
;; is the newest is said by a file that nobody signed, and what a machine
;; fetches is nobody's to read on the way.
(defun releases (from)
  (let ((base (or from *releases*
                  (error "this system knows of no place where ClaraOS is published: CLARA.SYSTEM:*RELEASES* names none"))))
    (unless (clara.net::secure-address-p base)
      (error "~A does not begin with https://: a release is fetched over a connection that is kept closed, and over no other" base))
    base))

;; The name of the newest system that is published at an address, which is
;; what the file "latest" there says. That file is not signed: whoever
;; changes it can name another release, and no more than that, since a
;; release is held against its signature, and is taken unasked only when
;; it is newer than the system that runs.
(defun newest (&optional from)
  (let* ((base (releases from))
         (name (trimmed (clara.net:fetch-text (at-address base "latest") :limit 4096))))
    (unless (and (plain-name-p name) (version-of name) (<= (length name) 39))
      (error "~A names no system: what it says is ~S" (at-address base "latest") (brief name)))
    name))

;; The newest system that is published at an address, taken: its manifest
;; is fetched, and held against its signature with the key that this system
;; has; then its files, each held against the manifest. A system without
;; a key asks for nothing: whatever came could be held against nothing.
;; UNASKED says that nobody named the place, and then the machine says
;; where it looks before it does. An error when the newest system is the
;; one that runs, and when it is no newer, unless ANY says that it is
;; wanted whatever its version. Its name.
(defun take-release (base any unasked)
  (unless *release-key*
    (error "this system has no key to hold a release against: CLARA.SYSTEM:*RELEASE-KEY* is NIL"))
  (releases base)
  (when unasked
    (say "system: no other disk of this machine holds another ClaraOS, so the newest one is looked for at ~A" base))
  (let ((name (newest base)))
    (when (string= name (system))
      (error "the newest ClaraOS at ~A is ~A, which is the system that runs" base name))
    (unless (or any (newer-p name (system)))
      (error "the newest ClaraOS at ~A is ~A, which is no newer than this one, ~A: :ANY T takes it all the same"
             base name (system)))
    (let ((signature (trimmed (clara.net:fetch-text (at-address base name "/manifest.sig") :limit 4096)))
          (kept nil))
      (multiple-value-bind (memory size pages) (clara.net:fetch (at-address base name "/manifest") :limit 1048576)
        (unwind-protect
             (let ((manifest (progn
                               (unless (clara.unsafe:ed25519 memory size signature *release-key*)
                                 (error "the manifest of ~A at ~A is not signed with the key that this system has: nothing of it is taken"
                                        name base))
                               (read-manifest (clara.unsafe:memory-string memory size)))))
               (unless (and manifest (string= (car manifest) name))
                 (error "the manifest of ~A at ~A is that of another system, or of none" name base))
               (say "system: ~A is published at ~A, and signed with the key that this system has: its files are fetched"
                    name base)
               (take (lambda (file)
                       (if (string= file "manifest")
                           ;; the very bytes that the signature is of, and once
                           (progn
                             (setq kept t)
                             (values memory size pages))
                           (clara.net:fetch (at-address base name "/" file))))
                     manifest))
          (unless kept
            (clara.unsafe:free-memory memory pages)))))))

;; The first volume, other than the one that the machine was started from,
;; that holds another system: the volume and what the system's manifest
;; says, as a pair, or NIL.
(defun find-source ()
  (let ((found nil))
    (dolist (volume (clara.fat:volumes) found)
      (unless (or found (eq volume *boot-volume*))
        (let ((manifest (system-on volume)))
          (when manifest
            (setq found (cons volume manifest))))))))

;; A newer ClaraOS, or any other, takes the place of this one. FROM says
;; where it is taken from: a volume, for the system that another disk of
;; the machine holds; the address of a place where ClaraOS is published,
;; as "https://claraos.org/releases/"; or nothing, and then it is the first
;; other disk that holds a system, and without one the place that this
;; system knows of, which it names before it asks there. From a disk any
;; system is taken that is not the one that runs. From another machine it
;; is the newest one that is published there, when it is signed with the
;; key that this system has, and when it is newer than this system or ANY
;; is true. The machine is started again to try it, unless START-AGAIN is
;; NIL. The system that was there stays until the new one has come to its
;; prompt. The name of the system that was taken.
(defun upgrade (&key from (start-again t) any)
  (unless *boot-volume*
    (error "the machine was not started from a disk that is known here, so there is nowhere to put a system"))
  (let* ((source (cond ((stringp from) nil)
                       (from (let ((manifest (system-on from)))
                               (and manifest (cons from manifest))))
                       (t (find-source))))
         (name (cond (source
                      (take (from-volume (car source) (car (cdr source))) (cdr source)))
                     ((stringp from)
                      (take-release from any nil))
                     ((and (null from) *releases*)
                      (take-release *releases* any t))
                     (t
                      (error (if from
                                 "that volume holds no ClaraOS other than this one, ~A"
                                 "no other disk of this machine holds a ClaraOS other than this one, ~A")
                             (system))))))
    (say "system: ~A is on the disk, and is tried at the next start" name)
    (when start-again
      (leave :again t nil))
    name))

;; A copy of a file on the same volume.
(defun copy-file (from to)
  (multiple-value-bind (memory size pages) (clara.fat:read-file from)
    (unwind-protect (clara.fat:write-file to memory size)
      (clara.unsafe:free-memory memory pages))))

;; This system was on trial, and has come to its prompt: it takes the place
;; of the one before it. Its kernels go where the firmware looks for them,
;; the other processor's first and this machine's own last, each in the
;; one step that writing a file over another is; then the file that asked
;; for the trial goes, and then every other system's directory.
(defun commit ()
  (on-volume (*boot-volume*)
    (dolist (kernel (list (other-kernel) (kernel-name)))
      (when (there-p (directory-of (system)) kernel)
        (copy-file (system-file kernel) (concatenate 'string "/EFI/BOOT/" kernel))))
    (when (there-p "/clara/" "next")
      (clara.fat:remove-file "/clara/next"))
    (dolist (other (systems-here))
      (unless (string= other (system))
        (remove-system other)))
    (format t "system: ~A has come to its prompt, and is the system of this machine from here on~%" (system))))

;; A system was tried and did not come to its prompt, and this is the one
;; from before it, started again. That is said, and noted in the directory
;; of the system that failed, so that it is not taken a second time
;; without anybody asking.
(defun note-failure (name)
  (format t "system: ~A was tried and did not come to its prompt: this is still ~A~%" name (system))
  (ignore-errors
    (on-volume (*boot-volume*)
      (when (there-p "/clara/" name)
        (write-text (concatenate 'string (directory-of name) "failed")
                    (format nil "this system was tried, and did not come to its prompt~%")))
      (when (there-p "/clara/" "next")
        (clara.fat:remove-file "/clara/next")))))

;; A disk that says "at once", by a file /clara/at-once, is one that the
;; machine was given so that it takes the system on it without being asked:
;; `make run-*` gives a machine each newer build that way (tools/run.sh).
;; The volume and the system's manifest, as a pair, or NIL; and NIL for a
;; system that was tried before and did not come to its prompt.
(defun at-once-source ()
  (let ((found nil))
    (dolist (volume (clara.fat:volumes) found)
      (unless (or found (eq volume *boot-volume*))
        (let ((manifest (and (ignore-errors (on-volume (volume) (there-p "/clara/" "at-once")))
                             (system-on volume))))
          (when manifest
            (if (on-volume (*boot-volume*) (there-p (directory-of (car manifest)) "failed"))
                (format t "system: ~A, on another disk, is not taken again: it did not come to its prompt~%"
                        (car manifest))
                (setq found (cons volume manifest)))))))))

;; What a start does about the system, once the drivers and the file system
;; are there: it says which system this is; when it is one on trial, it
;; takes the place of the one before; when another was tried and failed,
;; that is said; when a disk holds a system to take at once, it is taken,
;; and the machine started again. A world that was made on this start then
;; gets what the user keeps as text, unless the two starts before this one
;; did not come to a prompt, which the text may be the reason for. And
;; then the start has come to its prompt.
(defun settle ()
  (format t "system: this is ClaraOS ~A~A~%" (system)
          (if (state :trial) ", on trial: the system before it is still in place" ""))
  (when *boot-volume*
    (when (state :failed)
      (note-failure (state :failed)))
    (unless (state :trial)
      (forget-carried))
    (make-home)
    (when (state :trial)
      (commit))
    (when (state :resumed)
      (packages :resumed)
      (catch-up))
    (let ((source (and (not (state :trial)) (at-once-source))))
      (when source
        (take (from-volume (car source) (car (cdr source))) (cdr source))
        (format t "system: ~A is taken from another disk, and the machine starts again to try it~%"
                (car (cdr source)))
        (leave :again nil t)
        (return-from settle nil)))
    (unless (state :resumed)
      (if (>= (state :starts) 2)
          (make-bare-world)
          (make-world)))
    (take-lines)
    (came-to-prompt)
    ;; A saved world that has come this far was not why a start before it did not.
    (when (state :resumed)
      (forget-passed))))

;; For the substrate, at every boot, when the file system has started. A
;; world that was saved by a shutdown was in the middle of one, and is not
;; any more; the thread that watched the button was another machine's; and
;; what the kernel says of this start is another start's than the world
;; may remember.
(defun start ()
  (setq *leaving* nil
        *state* (clara.unsafe:start-state)
        *boot-volume* (find-boot-volume))
  (unless (state :resumed)
    (setq *report* nil
          *known* nil
          *settings-said* nil
          *follows* nil
          *system-packages* (mapcar #'package-name (list-all-packages))))
  (when *boot-volume*
    (setq clara.fat:*volume* *boot-volume*
          clara.fat:*image-volume* *boot-volume*))
  (setq clara.windows:*application-directory* (and *boot-volume* (directory-of (system))))
  (handler-case (settle)
    (error (condition)
      (format t "system: ~A~%" condition)))
  (when (and *watcher* (clara:thread-alive-p *watcher*))
    (clara:destroy-thread *watcher*))
  (setq *watcher* (clara::%own-thread #'watch-button :name "power button"))
  nil)

(setq clara.repl:*record* #'record)
(setq clara.windows::*keeper* #'keep-settings)

;;; The lines of Settings
;;;
;;; The system's own lines of the window of Settings (lisp/settings.lisp),
;;; which CLARA.WINDOWS:DEFINE-SETTING puts into the world, and what they
;;; say of a value. Where the machine is, for the clock, and how loud it
;;; is; where newer systems are published, and who is asked for names;
;;; which letters the bar, the list and the titles are written in, and the
;;; windows of text, how large, and whether bold or italic; whether the bar
;;; has a clock; what opens at the start; how much a REPL keeps; and the
;;; page that Ares opens.

;; The whole numbers from FROM to TO, STEP apart, which counts down when it
;; is less than nought.
(defun counted (from to step)
  (let ((numbers nil) (number from))
    (loop
      (when (if (> step 0) (> number to) (< number to))
        (return (reverse numbers)))
      (setq numbers (cons number numbers)
            number (+ number step)))))

;; What is no value of the kind that a line expects, said as it is written.
(defun value-words (value)
  (format nil "~S" value))

;; A time zone is so many hours behind Greenwich, and ahead of it when the
;; number is less than nought (CLARA:*TIME-ZONE*). One with a part of an
;; hour in it, a ratio, is said as hours and minutes with a colon: "5:30
;; ahead of Greenwich". The line of the window has 28 cells for the words,
;; and "5 hours and 30 minutes ahead of Greenwich" did not go into them
;; (issue #675, 0.0.338).
(defun zone-words (zone)
  (cond ((not (and (rationalp zone) (integerp (* 60 zone)))) (value-words zone))
        ((= zone 0) "Greenwich")
        (t (let* ((minutes (abs (* 60 zone)))
                  (hours (floor minutes 60))
                  (rest (- minutes (* 60 hours))))
             (format nil "~A ~A Greenwich"
                     (cond ((> rest 0) (format nil "~D:~2,'0D" hours rest))
                           ((= hours 1) "1 hour")
                           (t (format nil "~D hours" hours)))
                     (if (> zone 0) "behind" "ahead of"))))))

;; The time zones that the arrows go through, from 12 hours behind Greenwich
;; to 14 hours ahead of it: each whole hour, and each zone of the world that
;; has a part of an hour (issue #675). Behind Greenwich those are 9:30, 3:30
;; and 2:30, which is the summer of 3:30. Ahead of it they are 3:30, 4:30,
;; 5:30, 5:45, 6:30, 8:45, 9:30, 10:30, 12:45 and 13:45, which is the summer
;; of 12:45.
(defvar *zones*
  '(12 11 10 19/2 9 8 7 6 5 4 7/2 3 5/2 2 1 0 -1 -2 -3 -7/2 -4 -9/2 -5 -11/2 -23/4 -6 -13/2 -7 -8 -35/4 -9 -19/2
    -10 -21/2 -11 -12 -51/4 -13 -55/4 -14))

;;; Fonts
;;;
;;; A variable that says a font holds what CLARA.TYPE:FONT is told, in a
;;; list: the name of a family, a size, and whatever else, bold for one; or
;;; such a font itself; or NIL for the console's letters, which have no
;;; family and one size (lisp/windows.lisp, *FONT*). A line sets the
;;; family, another the size, and two more whether the letters are bold
;;; and whether italic, and the rest stays as it is. A font itself becomes
;;; the list that makes it, with all that it was asked for (Julio's issue
;;; #220).

;; A font as the list that makes it: ("Mono" 15 :bold t).
(defun font-said (font)
  (append (list (clara.type:font-name font) (clara.type:font-size font))
          (and (clara.type:font-bold-p font) (list :bold t))
          (and (clara.type:font-italic-p font) (list :italic t))
          (and (clara.type:font-underline-p font) (list :underline t))
          (and (clara.type:font-strike-p font) (list :strike t))))

;; What SAID says, as a list when it is a font itself.
(defun said-list (said)
  (if (clara.type:font-p said) (font-said said) said))

;; The family that SAID names, NIL for the console's letters, and SAID
;; itself when it is nothing that says a font.
(defun family (said)
  (cond ((null said) nil)
        ((clara.type:font-p said) (clara.type:font-name said))
        ((and (consp said) (stringp (car said))) (car said))
        (t said)))

;; And the size, or NIL where there is none to say.
(defun size (said)
  (cond ((clara.type:font-p said) (clara.type:font-size said))
        ((and (consp said) (consp (cdr said))) (car (cdr said)))
        (t nil)))

;; Whether SAID asks for letters that are bold, OPTION :BOLD, or italic.
(defun font-option (said option)
  (let ((said (said-list said)))
    (and (consp said) (consp (cdr said))
         (ignore-errors (getf (cddr said) option))
         t)))

;; What SAID is to be with another family, or with the console's letters
;; for NIL. The letters keep their size, and a family that comes after the
;; console's letters has 13 pixels, which is how large the bar's are as the
;; system comes.
(defun with-family (said family)
  (let ((said (said-list said)))
    (cond ((null family) nil)
          ((and (consp said) (consp (cdr said))) (list* family (car (cdr said)) (cdr (cdr said))))
          (t (list family 13)))))

;; And with another size, which the console's letters do not have.
(defun with-size (said size)
  (let ((said (said-list said)))
    (if (and (consp said) (consp (cdr said)))
        (list* (car said) size (cdr (cdr said)))
        said)))

;; And bold, OPTION :BOLD, or italic, or not, with ON NIL. What else the
;; list says stays where it is, and an option that is not is not said.
(defun with-option (said option on)
  (let ((said (said-list said)))
    (if (and (consp said) (consp (cdr said)))
        (let ((rest nil) (options (cddr said)))
          (loop
            (when (or (atom options) (atom (cdr options)))
              (return))
            (unless (eq (car options) option)
              (setq rest (list* (cadr options) (car options) rest)))
            (setq options (cddr options)))
          (append (list (car said) (cadr said)) (reverse rest) (and on (list option t))))
        said)))

;; The font that SAID says can be had, or this ends in the error that says
;; why not: a variable is not set to letters that the machine has no file
;; of.
(defun to-be-had (said)
  (when (consp said)
    (apply #'clara.type:font said))
  said)

(defun families ()
  (cons nil (clara.type:families)))

(defun family-words (family)
  (cond ((null family) "the console's")
        ((stringp family) family)
        (t (value-words family))))

(defun size-words (size)
  (cond ((null size) "one size only")
        ((integerp size) (format nil "~D pixels" size))
        (t (value-words size))))

(defun yes-words (on)
  (cond ((null on) "no")
        ((eq on t) "yes")
        (t (value-words on))))

;; How many of something is kept, where NIL is all of them.
(defun count-words (count)
  (cond ((null count) "all of them")
        (t (value-words count))))

;; The applications that open at the start, by their names.
(defun opens-words (names)
  (cond ((null names) "none, so the REPL")
        ((and (listp names) (every #'stringp names))
         (let ((words (car names)))
           (dolist (name (cdr names) words)
             (setq words (concatenate 'string words ", " name)))))
        (t (value-words names))))

;; What a line of a text says of NIL.
(defun text-words (none)
  (lambda (text)
    (cond ((null text) none)
          ((stringp text) text)
          (t (value-words text)))))

;; The value that a text of a line is, in three kinds: an address of a
;; directory where ClaraOS is published, which begins with https://; the
;; address of a machine; and the address of a page for Ares. A text with
;; nothing in it is NIL. What is not of its kind is an error that says so,
;; and the variable keeps what it had.
(defun releases-from (text)
  (let ((text (trimmed text)))
    (cond ((= (length text) 0) nil)
          ((not (clara.net::secure-address-p text))
           (error "~A does not begin with https://, and a release is fetched over no other" text))
          (t (clara.net::parse-address text)
             text))))

(defun machine-from (text)
  (let ((text (trimmed text)))
    (cond ((= (length text) 0) nil)
          ((clara.net::text-address text) text)
          (t (error "~A is no address of a machine: four numbers with dots, or one of IPv6" text)))))

(defun page-from (text)
  (let ((text (trimmed text)))
    (cond ((= (length text) 0) nil)
          ((starts-with "about:" text) text)
          (t (clara.net::parse-address (funcall (find-symbol "TYPED-ADDRESS" "CLARA.ARES") text))
             text))))

;; The colour that highlighted text stands on, as the Settings line shows it
;; and reads it: three numbers from 0 to 255, red green and blue (issue #160).
(defun colour-words (colour)
  (if (and (consp colour) (= 3 (length colour)) (every #'integerp colour))
      (format nil "~D ~D ~D" (first colour) (second colour) (third colour))
      (value-words colour)))

(defun colour-from (text)
  (let ((text (trimmed text)) (numbers nil) (start 0))
    (loop
      (let* ((space (position #\Space text :start start))
             (part (trimmed (subseq text start (or space (length text))))))
        (when (plusp (length part))
          (setq numbers (cons part numbers)))
        (if space (setq start (1+ space)) (return))))
    (setq numbers (nreverse numbers))
    (unless (= 3 (length numbers))
      (error "a colour is three numbers from 0 to 255, red green and blue, and ~A is not" text))
    (mapcar (lambda (part)
              (multiple-value-bind (number end) (parse-integer part :junk-allowed t)
                (unless (and number (= end (length part)) (<= 0 number 255))
                  (error "~A is no number from 0 to 255" part))
                number))
            numbers)))

;; Three of the seven functions that tell a program where it runs read
;; these variables of CLARA: MACHINE-INSTANCE the machine's name, and the
;; two site names where it stands (issue #617). The substrate reads them
;; (kernel/lisp/builtin.c), so they live in CLARA, which it reaches; the
;; machine knows none of them, so the owner types them into Settings, which
;; keeps them on the disk, and until then each is NIL, which the standard
;; lets it be.
(defvar clara::*machine-instance* nil) ; the machine's own name, as the owner gives it
(defvar clara::*short-site-name* nil)  ; where the machine stands, in a word or two
(defvar clara::*long-site-name* nil)   ; where it stands, at more length

;; A line of a text whose value is the text itself: any words name a site
;; or a machine, and nothing is NIL (issue #617).
(defun site-from (text)
  (let ((text (trimmed text)))
    (if (plusp (length text)) text)))

(clara.windows:define-setting "Time zone" "System" 'clara:*time-zone*
  :choices *zones* :says #'zone-words :note "where the machine is, for the clock")
;; Nothing is heard when it changes: a machine of the tests is to stay silent (Julio's issue #219).
(clara.windows:define-setting "Volume" "System" 'clara.sound:*volume*
  :choices (counted 0 100 5) :note "how loud the machine is"
  :says (lambda (volume) (if (integerp volume) (format nil "~D of 100" volume) (value-words volume))))
(clara.windows:define-setting "Newer systems from" "System" 'clara.system:*releases*
  :read #'releases-from :says (text-words "nowhere") :note "where newer systems are published")
(clara.windows:define-setting "Name server" "System" 'clara.net:*name-server*
  :read #'machine-from :says (text-words "the network's") :note "who is asked for names")
;; The window manager made its letters when it started, and is told that they are others. Its bar is as
;; high as its letters need (Julio's issue #177), so they go to 24 pixels, as a window's do (issue #219).
(clara.windows:define-setting "Letters of the bar" "Desktop" 'clara.windows:*font*
  :value (lambda () (family clara.windows:*font*)) :choices #'families :says #'family-words
  :change (lambda (family)
            (setq clara.windows:*font* (to-be-had (with-family clara.windows:*font* family)))
            (clara.windows:redraw))
  :note "for the bar, the list and the titles")
(clara.windows:define-setting "  their size" "Desktop" 'clara.windows:*font*
  :value (lambda () (size clara.windows:*font*))
  :choices (lambda () (and (family clara.windows:*font*) (counted 9 24 1)))
  :change (lambda (size)
            (setq clara.windows:*font* (to-be-had (with-size clara.windows:*font* size)))
            (clara.windows:redraw))
  :says #'size-words :note "their size, in pixels")
(clara.windows:define-setting "  bold" "Desktop" 'clara.windows:*font*
  :value (lambda () (font-option clara.windows:*font* :bold))
  :choices (lambda () (and (family clara.windows:*font*) (list nil t)))
  :change (lambda (on)
            (setq clara.windows:*font* (to-be-had (with-option clara.windows:*font* :bold on)))
            (clara.windows:redraw))
  :says #'yes-words :note "whether they are bold")
(clara.windows:define-setting "  italic" "Desktop" 'clara.windows:*font*
  :value (lambda () (font-option clara.windows:*font* :italic))
  :choices (lambda () (and (family clara.windows:*font*) (list nil t)))
  :change (lambda (on)
            (setq clara.windows:*font* (to-be-had (with-option clara.windows:*font* :italic on)))
            (clara.windows:redraw))
  :says #'yes-words :note "whether they are italic")
;; A window reads this as it opens, and keeps what it read.
(clara.windows:define-setting "Letters of a window" "Desktop" 'clara.windows:*text-font*
  :value (lambda () (family clara.windows:*text-font*)) :choices #'families :says #'family-words
  :change (lambda (family)
            (setq clara.windows:*text-font* (to-be-had (with-family clara.windows:*text-font* family))))
  :note "for windows that open from now on")
(clara.windows:define-setting "  their size" "Desktop" 'clara.windows:*text-font*
  :value (lambda () (size clara.windows:*text-font*))
  :choices (lambda () (and (family clara.windows:*text-font*) (counted 9 24 1)))
  :change (lambda (size)
            (setq clara.windows:*text-font* (to-be-had (with-size clara.windows:*text-font* size))))
  :says #'size-words :note "their size, in pixels")
(clara.windows:define-setting "  bold" "Desktop" 'clara.windows:*text-font*
  :value (lambda () (font-option clara.windows:*text-font* :bold))
  :choices (lambda () (and (family clara.windows:*text-font*) (list nil t)))
  :change (lambda (on)
            (setq clara.windows:*text-font* (to-be-had (with-option clara.windows:*text-font* :bold on))))
  :says #'yes-words :note "whether they are bold")
(clara.windows:define-setting "  italic" "Desktop" 'clara.windows:*text-font*
  :value (lambda () (font-option clara.windows:*text-font* :italic))
  :choices (lambda () (and (family clara.windows:*text-font*) (list nil t)))
  :change (lambda (on)
            (setq clara.windows:*text-font* (to-be-had (with-option clara.windows:*text-font* :italic on))))
  :says #'yes-words :note "whether they are italic")
(clara.windows:define-setting "Clock" "Desktop" 'clara.windows:*clock*
  :choices (list 'clara.windows:day-and-time nil)
  :says (lambda (clock)
          (cond ((null clock) "none")
                ((eq clock 'clara.windows:day-and-time) "the day and the time")
                (t (value-words clock))))
  :note "what the bar says of the time")
;; Each application of the list, in its order (Julio's issue #107).
(clara.windows:define-setting "Opens at the start" "Desktop" 'clara.windows:*opens*
  :choices (lambda () (mapcar #'list (clara.windows:applications))) :says #'opens-words
  :note "what the window manager opens first")
(clara.windows:define-setting "Rows that it keeps" "REPL" 'clara.terminal:*rows-kept*
  :choices (list 100 1000 10000 100000 nil) :says #'count-words :note "how far back Page Up goes")
(clara.windows:define-setting "Lines that it remembers" "REPL" 'clara.terminal:*lines-kept*
  :choices (list 100 1000 10000 nil) :says #'count-words :note "what the arrow up brings back")
;; Ares is an application, and its package is there once its file is loaded: Enter on the line loads it.
(clara.windows:define-setting "Page that it opens" "Ares" "clara.ares:*home*" :application "Ares" :default nil
  :read #'page-from :says (text-words "its own page") :note "where a window of Ares opens")
;; The colour that highlighted text stands on (issue #160). A world keeps it
;; (it is in CLARA.SYSTEM:*SETTINGS* already), and Enter edits it as a text.
(clara.windows:define-setting "Colour" "Highlight" 'clara.windows:*highlight*
  :read #'colour-from :says #'colour-words :text #'colour-words
  :note "the colour that highlighted text stands on")

;; The Emoji application, which shows the pictures in a grid and copies the
;; one that is picked (Julio's issue #251). It is a file on the volume, as
;; Emma and the others that lisp/terminal.lisp installs are; this one is
;; installed here, after that file has run, so it comes in the list after
;; Console and before Parker.
(clara.windows:install-application "Emoji" "emoji.lisp")

(clara.windows:define-command "Restart" (lambda () (asked :again)))
(clara.windows:define-command "Shut Down" (lambda () (asked :off)))
