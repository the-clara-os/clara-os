;;;; jaid.lisp: Jaid, a file browser
;;;;
;;;; An application (lisp/windows.lisp): a window that lists what a
;;;; directory holds, the directories first, with one of the names picked.
;;;; The arrows, Home, End, Page Up and Page Down pick another, and so does
;;;; a click. Enter goes into the directory that is picked, or opens the
;;;; file that is in the editor, Emma, which is another application and is
;;;; launched for it; a click on the name that is picked does the same.
;;;; Backspace goes to the directory that this one is in, Delete deletes the
;;;; file that is picked, when asked twice, Ctrl-R reads the directory again
;;;; and Ctrl-Q closes the window, as its close box does. Ctrl-L loads the
;;;; file that is picked, when its name ends in .lisp, as LOAD at a prompt
;;;; would; and Ctrl-N asks for another name for the file that is picked,
;;;; which it has from then on (RENAME-FILE).
;;;;
;;;; A machine can have several volumes, and above the first directory of
;;;; each is the list of them, which is how another volume is gone to: the
;;;; way up from such a directory when there is more than one volume, and
;;;; Enter on the one that is wanted. A volume can go while the machine
;;;; runs, with a stick that is pulled out: a window that lists one of its
;;;; directories goes to that list, or to the one volume that is left, and
;;;; says so.
;;;;
;;;; A file is copied, and moved, from one directory to another, on the
;;;; same volume or not. Ctrl-C copies the name that is picked, with its
;;;; directory, for Ctrl-V in another window (CLARA.WINDOWS:CLIPBOARD);
;;;; Ctrl-V in a window of this kind puts a copy of the file of that name
;;;; into the directory that is listed; and Ctrl-X is Ctrl-C for a file that
;;;; Ctrl-V is to move. The pointer does the same: a name that it takes
;;;; hold of and lets go on a directory, here or in another window of this
;;;; kind, is put there, a copy of it on another volume and the file itself
;;;; on its own (CLARA.WINDOWS:CARRY).
;;;;
;;;; What a directory holds is asked of the language, DIRECTORY, and that of
;;;; whatever file system said that it is there (lisp/boot.lisp): this file
;;;; knows nothing of disks. Which volumes there are, and a file like
;;;; another, are the language's too: CLARA:VOLUMES and CLARA:COPY-FILE.
;;;;
;;;; This file is not part of the world that the kernel loads. The launcher
;;;; loads it when Jaid is first picked, and CLARA.WINDOWS:UNLOAD-APPLICATION
;;;; takes it out again. It loads under SBCL as well, where lisp/host/
;;;; stands in for the machine.

(defpackage "CLARA.JAID"
  (:use "COMMON-LISP")
  (:export "BROWSE" "SET-FONT"))
(in-package "CLARA.JAID")

(defstruct browser
  window
  surface         ; what its window is drawn on
  font            ; what the names are written in: one of CLARA.TYPE:FONT's, or NIL for the console's letters
  wide            ; the size of a cell of that, in pixels
  high
  columns         ; the size of the list's part of the window, in cells:
  rows            ;   the window has one row more, below it, for the status
  ink             ; the pixel of a glyph,
  paper           ; and the pixel around it; the name that is picked has the two the other way round, and so has the status
  (directory "/") ; the name of the directory that is listed, with a slash at its end; or "", and the volumes are
  names           ; what it holds, as each is named: a directory's name with a slash at its end, and "../" first for the way
                  ;   up; of the volumes, the names of their first directories
  volumes         ; while the volumes are listed: what the language says of them (CLARA:VOLUMES)
  firsts          ; the first directories of the volumes, as the window last looked at them
  (picked 0)      ; the number of the name that is picked
  (top 0)         ; the number of the name in the window's first row
  shown           ; what each row of the window shows, as it was drawn: (text . picked), or NIL for a row to draw again
  message         ; words for the status row, until the next key
  asked           ; a question that is open: (words . function), what the status row asks and what is done when y answers
  asking          ; a question that wants words: (words . function), what the status row asks and what is done with the
  (answer "")     ;   answer, which is what was typed to it so far, when Enter ends it
  pressed         ; while the left button is down that went down on a name: (number . open), the name, and whether
                  ;   letting go of it there opens it, which it does when the name was the picked one already
  carrying        ; the name of the file that the pointer carries from this window, with its directory, or NIL
  done)           ; the window is to close

;; The name of the file that Ctrl-X was typed on last, in whichever window
;; of this kind, with its directory: Ctrl-V moves that file, while its name
;; is still what was copied last.
(defvar *cut* nil)

;; The browsers whose windows are open, each in a thread of its own: a
;; browser that changes a directory tells the others (CHANGED).
(defvar *browsers* nil)
(defvar *browsers-lock* (clara:make-lock "Jaid"))

;;; Strings of the width of a row

(defvar *blank* "        ")

;; STRING in cells, cut or made longer with spaces: WIDTH cells exactly. An
;; emoji is its two cells, and a cut falls between two characters, so a cut
;; that would split an emoji drops it whole and a space stands there (#250).
(defun fit (string width)
  (loop
    (when (>= (length *blank*) width)
      (return))
    (setq *blank* (concatenate 'string *blank* *blank*)))
  (let ((cells (clara.draw:in-cells string)))
    (cond ((< (length cells) width)
           (concatenate 'string cells (subseq *blank* 0 (- width (length cells)))))
          ((and (> width 0) (< width (length cells)) (char= (char cells width) clara.draw:+taken+))
           (concatenate 'string (subseq cells 0 (1- width)) (subseq *blank* 0 1)))
          (t
           (subseq cells 0 width)))))

;; Does NAME begin with START, in letters of either case?
(defun begins-p (name start)
  (and (<= (length start) (length name)) (string-equal start (subseq name 0 (length start)))))

;;; Directories

;; What the directory of a name holds, each with the directory's name
;; before its own, and a directory's with a slash at its end. This is the
;; one place that asks, and it asks the language. DIRECTORY answers with
;; the one name that each has, which says its volume only on another one
;; than names are looked up on, so what goes before a name here is the
;; directory's name as it was asked for.
(defun names-in (place)
  (mapcar (lambda (pathname)
            (let* ((name (namestring pathname))
                   (slash (position #\/ name :from-end t :end (max 0 (1- (length name))))))
              (concatenate 'string place (if slash (subseq name (1+ slash)) name))))
          (directory (concatenate 'string place "*"))))

;; Under SBCL, DIRECTORY gives pathnames of the host's and not names: the
;; tests there put another function here.
(defvar *names* #'names-in)

;; The name of a file or of a directory as the language has it, a
;; directory's with a slash at its end, or NIL when there is none of that
;; name. PROBE-FILE gives a pathname, and SBCL's is one of the host's, so
;; the tests there put another function here as well.
(defun found (name)
  (let ((pathname (probe-file name)))
    (and pathname (namestring pathname))))

(defvar *found* #'found)

(defun directory-name-p (name)
  (and (plusp (length name)) (char= (char name (1- (length name))) #\/)))

;; The directory that the one of a name is in: "/" for "/clara/", and for
;; "/" itself; "2:/" for "2:/clara/", and for "2:/" itself, the first
;; directory of a volume that says which it is.
(defun parent (place)
  (let ((end (1- (length place))))
    (loop
      (when (or (<= end 0) (char= (char place (1- end)) #\/))
        (return))
      (setq end (1- end)))
    (cond ((> end 0) (subseq place 0 end))
          ((char= (char place 0) #\/) "/")
          (t place))))

;; A name without the slash that a directory's ends with: "/box" for "/box/".
(defun plain (name)
  (if (and (directory-name-p name) (> (length name) 1)) (subseq name 0 (1- (length name))) name))

;; The name that a file or a directory has in the directory that it is in:
;; "a.txt" for "/box/a.txt", and "in/" for "/box/in/".
(defun last-name (name)
  (if (directory-name-p name)
      (concatenate 'string (own-name (plain name)) "/")
      (own-name name)))

;; The directory that a file or a directory is in: "/box/" for "/box/in/".
(defun container (name)
  (directory-of (plain name)))

;; What a name has after its last slash, and what it has up to there.
(defun own-name (name)
  (let ((slash (position #\/ name :from-end t)))
    (if slash (subseq name (1+ slash)) name)))

(defun directory-of (name)
  (let ((slash (position #\/ name :from-end t)))
    (if slash (subseq name 0 (1+ slash)) "")))

;;; Volumes
;;;
;;; The language says which there are: for each the name of its first
;;; directory, which a name begins with that is on it, "2:/", and what is
;;; known of it. A name that begins with none of them is on the volume that
;;; is said to be the current one.

;; Is PLACE the first directory of a volume? "/" is, of the volume that
;; names are looked up on.
(defun first-directory-p (place)
  (or (string= place "/")
      (and (member place (mapcar #'car (clara:volumes)) :test #'string-equal) t)))

;; The first directory of the volume that a name is on, or NIL when the
;; language says nothing of volumes.
(defun volume-of (name)
  (let ((found nil) (current nil))
    (dolist (volume (clara:volumes))
      (let ((first (car volume)))
        (when (and (null found) (begins-p name first))
          (setq found first))
        (when (getf (cdr volume) :current)
          (setq current first))))
    (or found current)))

;; A name with its volume said first, whether it said so itself or not, so
;; that two names of one file read alike.
(defun whole-name (name)
  (let ((first (volume-of name)) (start 0))
    (cond ((or (null first) (begins-p name first)) name)
          (t (loop
               (unless (and (< start (length name)) (char= (char name start) #\/))
                 (return))
               (setq start (1+ start)))
             (concatenate 'string first (subseq name start))))))

(defun same-volume-p (name other)
  (let ((first (volume-of name)) (second (volume-of other)))
    (or (null first) (null second) (string-equal first second))))

;; Where the way up from a directory leads: to the directory that it is in;
;; from the first directory of a volume to the list of the volumes, "",
;; also on a machine with one volume (issue #194); and where the language
;; says of no volume, nowhere, which is the place itself.
(defun above (place)
  (cond ((string= place "") "")
        ((first-directory-p place) (if (clara:volumes) "" place))
        (t (parent place))))

;; So many bytes, said shortly.
(defun size (bytes)
  (cond ((>= bytes 1048576) (format nil "~D MiB" (floor bytes 1048576)))
        ((>= bytes 1024) (format nil "~D KiB" (floor bytes 1024)))
        (t (format nil "~D bytes" bytes))))

;; What the list of the volumes says of one, after its name: how large it
;; is, the label that it answers to when it has one (issue #187), whether
;; the machine was started from it, which makes it the system's, whether
;; it is where "/" is, and whether it cannot be written.
(defun volume-words (facts)
  (let ((words (if (getf facts :bytes) (size (getf facts :bytes)) "")))
    (when (getf facts :label)
      (setq words (concatenate 'string words ", called " (getf facts :label))))
    (when (getf facts :started-from)
      (setq words (concatenate 'string words ", the system's")))
    (when (getf facts :current)
      (setq words (concatenate 'string words ", / is here")))
    (when (getf facts :read-only)
      (setq words (concatenate 'string words ", cannot be written")))
    words))

;; What the row of a name shows: the name, and of a volume what is known
;; of it as well.
(defun row-text (browser name)
  (if (string= (browser-directory browser) "")
      (concatenate 'string (if (< (length name) 5) (fit name 5) name) " "
                   (volume-words (cdr (assoc name (browser-volumes browser) :test #'string=))))
      name))

;; What the window of a directory is called: Jaid, and after that the name
;; of the directory that it lists. Above the directories, with the volumes
;; listed, it is Jaid and nothing more.
(defun title (place)
  (if (string= place "")
      "Jaid"
      (concatenate 'string "Jaid - " place)))

;; The directory of a name is the one that is listed from now on: its
;; directories in the order of their names, then its files, and before
;; them the way up, where there is one. With "" for a name it is the
;; volumes that are listed, in the order that the language has them in.
;; PICK is the name to have picked, if it is there.
(defun list-directory (browser place &optional pick)
  (let* ((volumes (if (string= place "") (clara:volumes) nil))
         (names (if (string= place "")
                    nil
                    (mapcar (lambda (name) (subseq name (length place))) (funcall *names* place))))
         (directories (sort (copy-list (remove-if-not #'directory-name-p names)) #'string-lessp))
         (files (sort (copy-list (remove-if #'directory-name-p names)) #'string-lessp))
         (all (if (string= place "")
                  (mapcar #'car volumes)
                  (append (if (string= (above place) place) nil (list "../")) directories files))))
    (setf (browser-directory browser) place
          (browser-names browser) all
          (browser-volumes browser) volumes
          (browser-picked browser) (or (and pick (position pick all :test #'string-equal)) 0)
          (browser-top browser) 0)
    (clara.windows:rename-window (browser-window browser) (title place))
    nil))

;; To the directory that this one is in, with this one picked there; and
;; from the first directory of a volume to the volumes, with that one
;; picked.
(defun go-up (browser)
  (let* ((place (browser-directory browser)) (above (above place)))
    (unless (string= place above)
      (list-directory browser above (if (string= above "")
                                        (volume-of place)
                                        (subseq place (length above)))))))

;; Is a volume gone that a directory of it is listed here? The window
;; looks whenever it wakes, and at least once a second: when a first
;; directory that the place began with is no longer among the volumes,
;; the list of the volumes is listed, or the one volume that is left, and
;; the status row says what went: T then. A volume keeps its number while others
;; go and come, so a first directory that is gone is not another
;; volume's. The place "/" is the volume that names are looked up on,
;; which a program can make another one, and is left as it is.
(defun look-at-volumes (browser)
  (let ((firsts (mapcar #'car (clara:volumes))) (place (browser-directory browser)))
    (unless (equal firsts (browser-firsts browser))
      (let ((went (find-if (lambda (first) (and (begins-p place first) (not (member first firsts :test #'string-equal))))
                           (browser-firsts browser))))
        (setf (browser-firsts browser) firsts)
        (when went
          (setf (browser-asked browser) nil
                (browser-asking browser) nil
                (browser-pressed browser) nil)
          (list-directory browser (cond ((cdr firsts) "")
                                        ((find-if (lambda (volume) (getf (cdr volume) :current)) (clara:volumes)) "/")
                                        (firsts (car firsts))
                                        (t "/")))
          (setf (browser-message browser) (concatenate 'string "the volume " went " is gone, with its disk"))
          t)))))

;; The name that is picked: a directory is gone into, and so is a volume;
;; a file is opened in the editor, which is launched for it.
(defun open-picked (browser)
  (let ((name (nth (browser-picked browser) (browser-names browser))))
    (cond ((null name) nil)
          ((string= name "../") (go-up browser))
          ((directory-name-p name)
           (list-directory browser (concatenate 'string (browser-directory browser) name)))
          (t
           (clara.windows:launch "Emma" (concatenate 'string (browser-directory browser) name))
           nil))))

;;; The window

;; What the status row says: a question, and behind one that wants words
;; its answer so far, with a line where the next character goes; or what
;; the pointer carries from here; or words about what was done last; or how
;; many names there are, and which keys to use on them when the row has
;; room for that.
(defun status (browser)
  (cond ((browser-asking browser)
         ;; The end of the answer is what the row shows when it has no room for the whole.
         (let ((text (concatenate 'string (car (browser-asking browser)) (browser-answer browser) "_"))
               (room (max 1 (- (browser-columns browser) 2))))
           (if (> (length text) room)
               (subseq text (- (length text) room))
               text)))
        ((browser-asked browser) (car (browser-asked browser)))
        ((browser-carrying browser) (concatenate 'string "carrying " (browser-carrying browser)))
        ((browser-message browser))
        ((null (browser-names browser)) "nothing here")
        ((string= (browser-directory browser) "")
         (format nil "~D volume~A: Enter opens" (length (browser-names browser))
                 (if (cdr (browser-names browser)) "s" "")))
        (t (let ((count (format nil "~D names" (length (browser-names browser))))
                 (keys ": Enter opens, Backspace goes up"))
             (if (< (+ (length count) (length keys)) (browser-columns browser))
                 (concatenate 'string count keys)
                 count)))))

;; STRING as one row of the list, its upper left corner at 0 and Y: in cells
;; for a font of one width (DRAW-CELLS), and as a line of text for a font of
;; many widths, so the words of a font like Sans do not come out spaced
;; (issue #179). COLOR is the ink and GROUND the paper of the whole row,
;; which is filled first.
(defun draw-row (browser y string color ground)
  (let ((font (browser-font browser)) (surface (browser-surface browser)))
    (if (clara.type:one-width-p font)
        (clara.draw:draw-cells surface 0 y string color ground font)
        (progn
          (clara.draw:fill-rectangle surface 0 y (* (browser-columns browser) (browser-wide browser))
                                     (browser-high browser) ground)
          (clara.draw:draw-text surface 0 y (clara.draw:from-cells string) color nil font)))))

;; The window shows the list again, around the name that is picked, and the
;; status: each row that is not what was drawn there is drawn, and then
;; shown.
(defun render (browser)
  (let ((rows (browser-rows browser)) (columns (browser-columns browser))
        (shown (browser-shown browser)) (ink (browser-ink browser)) (paper (browser-paper browser))
        (picked (browser-picked browser)))
    (cond ((< picked (browser-top browser)) (setf (browser-top browser) picked))
          ((>= picked (+ (browser-top browser) rows)) (setf (browser-top browser) (- picked rows -1))))
    (let ((names (nthcdr (browser-top browser) (browser-names browser))))
      (dotimes (r rows)
        (let ((row (cons (fit (if names (concatenate 'string " " (row-text browser (car names))) "") columns)
                         (and names (= (+ (browser-top browser) r) picked)))))
          (unless (equal (svref shown r) row)
            (if (cdr row)
                (draw-row browser (* r (browser-high browser)) (car row) paper ink)
                (draw-row browser (* r (browser-high browser)) (car row) ink paper))
            (setf (svref shown r) row))
          (setq names (cdr names)))))
    (let ((text (fit (concatenate 'string " " (status browser)) columns)))
      (unless (equal (svref shown rows) text)
        (draw-row browser (* rows (browser-high browser)) text paper ink)
        (setf (svref shown rows) text)))
    (clara.windows:show (browser-window browser))))

;;; Keys

;; What FUNCTION gives is said in the status row when it is words, and so
;; is what goes wrong in it: a disk that does not answer, a file that
;; cannot be deleted.
(defun attempt (browser function)
  (setf (browser-message browser)
        (handler-case (funcall function)
          (error (condition)
            (format nil "~A" condition)))))

;; The name that is picked is the one of that number, or the nearest there is.
(defun pick (browser number)
  (setf (browser-picked browser) (max 0 (min number (1- (length (browser-names browser)))))))

;;; A file that goes somewhere else

(defun first-line (text)
  (let ((end (position #\Newline text)))
    (if end (subseq text 0 end) text)))

;; The other browsers are told that directories have changed: each that
;; lists one of PLACES, or a directory in one of GONE, reads its directory
;; again, in its own thread (REFRESH). A browser whose window is closed is
;; taken off the list.
(defun changed (browser places &optional gone)
  (let ((places (mapcar #'whole-name places)) (gone (mapcar #'whole-name gone)) (others nil))
    (clara:with-lock-held (*browsers-lock*)
      (setq *browsers* (remove-if-not (lambda (other) (clara.windows:window-surface (browser-window other))) *browsers*)
            others (remove browser *browsers*)))
    (dolist (other others)
      (let ((here (whole-name (browser-directory other))))
        (when (or (member here places :test #'string-equal)
                  (find-if (lambda (place) (begins-p here place)) gone))
          (clara.windows::post (browser-window other) '(:changed)))))))

;; Another browser has changed a directory: this one reads its own again,
;; with the name picked that was, or the row of the one that was. A
;; directory that is no longer there is left for the nearest one above it
;; that is.
(defun refresh (browser)
  (let ((place (browser-directory browser)) (picked (browser-picked browser)))
    (unless (string= place "")
      (loop
        (when (or (first-directory-p place) (string= (parent place) place) (funcall *found* place))
          (return))
        (setq place (parent place)))
      (let ((name (and (string= place (browser-directory browser)) (nth picked (browser-names browser)))))
        (list-directory browser place name)
        (unless (and name (string-equal name (nth (browser-picked browser) (browser-names browser))))
          (pick browser picked))))))

;; A file or a directory has another name on its volume, with what is in
;; it: by its entry, and not by a copy (RENAME-FILE). RENAME-FILE fills in
;; what the new name leaves out from the old one: a name without a type is
;; to have none, and a name whose directory is not said from the first one
;; on, as the tests have them under SBCL, is not put below the old one.
(defun rename-to (from to)
  (let ((to (pathname (plain to))))
    (when (eq (car (pathname-directory to)) :relative)
      (setq to (merge-pathnames to)))
    (rename-file (plain from) (if (pathname-type to) to (make-pathname :type :unspecific :defaults to)))))

;; How a directory with nothing in it is taken away. The language has no
;; function for that, so it is the file system's here, and the tests under
;; SBCL put another function in its place.
(defun remove-directory (place)
  (clara.fat:remove-directory (plain place)))

(defvar *remove-directory* #'remove-directory)

;; A directory and all that is in it are no more: from its innermost
;; directories outwards, a file at a time, and each directory once it has
;; nothing in it.
(defun take-away (place)
  (dolist (name (funcall *names* place))
    (if (directory-name-p name)
        (take-away name)
        (delete-file name)))
  (funcall *remove-directory* place))

;; There is a file TO that holds what the file FROM holds, and when MOVING
;; the file FROM is no more. On its own volume a file that moves gets its
;; new name by its entry (issue #526), after the file that has that name
;; is deleted, when the status row asked whether to replace it: a machine
;; that stops between the two has the file that moves and not the one that
;; it replaces. To another volume it is copied, and then deleted: in that
;; order, so that a machine which stops between the two has the file twice
;; and never not at all. A directory is copied with all that is in it, a
;; file at a time (CLARA:COPY-DIRECTORY), and one that moves to another
;; volume is taken away afterwards (TAKE-AWAY, issue #188). The window
;; lists its directory again, with the file picked when it is there, the
;; other windows of this kind are told (CHANGED), and what was done comes
;; back as words. A file that the machine has no memory for is not copied,
;; nor a directory with such a file, which takes away what it made first:
;; that is no error to the language, which would end the window's thread,
;; so it is made one here, for the status row.
(defun transfer (browser from to moving)
  (let ((renamed (and moving (same-volume-p from to))) (kept nil)
        (place (browser-directory browser))
        (picked (browser-picked browser)))
    (cond (renamed
           (when (and (not (directory-name-p from)) (funcall *found* to))
             (delete-file to))
           (rename-to from to))
          ((directory-name-p from)
           (handler-case (clara:copy-directory from to)
             (storage-condition (condition)
               (error "~A is not copied: ~A" from condition))))
          (t
           (handler-case (clara:copy-file from to)
             (storage-condition (condition)
               (error "~A is not copied: ~A" from condition)))))
    (when (and moving (not renamed))
      (setq kept (handler-case (progn (if (directory-name-p from) (take-away from) (delete-file from)) nil)
                   (error (condition)
                     (format nil "~A" condition)))))
    (when (and *cut* (string= *cut* from))
      (setq *cut* nil))
    (list-directory browser place (last-name to))
    (unless (string-equal (container to) place)
      (pick browser picked))
    (changed browser (if moving (list (container from) (container to)) (list (container to)))
             (if (and moving (directory-name-p from)) (list from)))
    (cond ((not moving) (concatenate 'string "copied " from " to " to))
          (kept (concatenate 'string "copied " from " to " to ", and it is still where it was: " kept))
          (t (concatenate 'string "moved " from " to " to)))))

;; The file of a name is to be in the directory INTO: a copy of it, or with
;; MOVING the file itself; and the same of a directory, with all that is in
;; it. Words come back for what cannot be, and for what was done; when
;; there is a file of its name there already, nothing is done yet, and the
;; status row asks. A directory replaces nothing.
(defun put (browser name into moving)
  (let ((found (and (plusp (length name)) (funcall *found* name))))
    (cond ((string= name "") "nothing was copied that could be put here")
          ((null found) (concatenate 'string "there is no file " name))
          ((string= into "") "a file goes into a directory, and this is the list of the volumes")
          ((first-directory-p found) "the first directory of a volume is not copied from here")
          (t (let* ((to (concatenate 'string into (last-name found)))
                    (there (funcall *found* (plain to))))
               (cond ((string-equal (whole-name found) (whole-name to))
                      (concatenate 'string found " is there already"))
                     ((and (directory-name-p found) (begins-p (whole-name into) (whole-name found)))
                      (concatenate 'string found " does not go into itself"))
                     ((and there (directory-name-p there))
                      (concatenate 'string "there is a directory " there))
                     ((and there (directory-name-p found))
                      (concatenate 'string "there is " there " already"))
                     (there
                      (setf (browser-asked browser)
                            (cons (concatenate 'string "replace " to "? y replaces it")
                                  (lambda () (transfer browser found to moving))))
                      nil)
                     (t (transfer browser found to moving))))))))

;;; A file that is loaded
;;;
;;; What the file defines is defined in the world, for every window, as
;;; when LOAD is typed at a prompt. LOAD has a thread of its own meanwhile,
;;; so that the window still hears Ctrl-C, which stops a file that does not
;;; end, and its close box.

(defun lisp-name-p (name)
  (let ((start (- (length name) 5)))
    (and (> start 0) (string-equal ".lisp" (subseq name start)))))

;; LOAD in a thread of its own, while the window waits for it and for
;; Ctrl-C: the words for the status row afterwards.
(defun load-file (browser whole)
  (let ((words nil) (thread nil))
    ;; Should the browser itself be stopped meanwhile, the file goes with
    ;; it: so its thread is made where leaving stops it.
    (unwind-protect
         (progn
           (setq thread (clara::%own-thread
                         (lambda ()
                           (setq words (handler-case (progn
                                                       (load whole)
                                                       (concatenate 'string "loaded " whole))
                                         (clara:keyboard-interrupt ()
                                           nil)
                                         (serious-condition (condition)
                                           (format nil "~A: ~A" (own-name whole) condition)))))
                         :name "loading"))
           (setf (browser-message browser) (concatenate 'string "loading " whole ": Ctrl-C stops it"))
           (render browser)
           (loop
             (unless (clara:thread-alive-p thread)
               (return))
             (let ((event (clara.windows:next-event (browser-window browser) 20)))
               (cond ((equal event '(:key 3))
                      (clara:interrupt-thread thread))
                     ((eq (car event) :close)
                      (setf (browser-done browser) t)
                      (clara:interrupt-thread thread))
                     ((eq (car event) :resize)
                      (happened browser event)
                      (render browser))))))
      (when thread
        (clara:destroy-thread thread)))
    (or words (concatenate 'string "loading " whole " was stopped"))))

;; The file that is picked is loaded, when it is one of Lisp by its name.
(defun load-picked (browser)
  (let ((name (nth (browser-picked browser) (browser-names browser))))
    (cond ((null name))
          ((directory-name-p name)
           (setf (browser-message browser) "a directory is not loaded"))
          ((not (lisp-name-p name))
           (setf (browser-message browser) "Ctrl-L loads a file whose name ends in .lisp"))
          (t
           (setf (browser-message browser)
                 (load-file browser (concatenate 'string (browser-directory browser) name)))))))

;;; A file that gets another name
;;;
;;; The status row asks for the name, and what is typed from then on is
;;; the answer, which begins as the name that the file has: until Enter,
;;; which renames the file, or Escape.

;; The file WHOLE is to be named ANSWER, in the directory that it is in,
;; and the same of a directory, whose name WHOLE ends with a slash (issue
;; #527). Words come back for what cannot be, and for what was done. A
;; name that spells the old one in other letters is the file's own, and
;; is taken. The other windows of this kind are told.
(defun rename (browser whole answer)
  (let* ((place (browser-directory browser))
         (directory (directory-name-p whole))
         (to (concatenate 'string place answer))
         (there (funcall *found* to)))
    (cond ((find #\/ answer)
           "a name has no / in it: Ctrl-X and Ctrl-V move a file to another directory")
          ((string= to (plain whole)) nil)
          ((and there (not (string-equal (whole-name (plain there)) (whole-name (plain whole)))))
           (concatenate 'string "there is " there " already"))
          (t
           (rename-to whole to)
           (list-directory browser place (if directory (concatenate 'string answer "/") answer))
           (changed browser (list place) (if directory (list whole)))
           (if directory
               (concatenate 'string "renamed " (last-name whole) " to " answer "/")
               (concatenate 'string "renamed " (own-name whole) " to " answer))))))

(defun rename-picked (browser)
  (let ((name (nth (browser-picked browser) (browser-names browser))))
    (cond ((or (null name) (string= name "../")))
          ((string= (browser-directory browser) "")
           (setf (browser-message browser) "a volume is not renamed from here"))
          (t
           (let ((whole (concatenate 'string (browser-directory browser) name)))
             (setf (browser-asking browser)
                   (cons (concatenate 'string "rename " name " to: ")
                         (lambda (answer) (rename browser whole answer)))
                   (browser-answer browser) (plain name)))))))

;; A key while the status row asks for words: a character is one of them,
;; Backspace takes the last away, and Ctrl-V adds the first line of what
;; was copied last. Enter hands them to the question's function, and
;; Escape and Ctrl-C leave the question.
(defun answer-key (browser code)
  (let ((answer (browser-answer browser)))
    (cond ((or (= code 10) (= code 13))
           (let ((function (cdr (browser-asking browser))))
             (setf (browser-asking browser) nil)
             (when (plusp (length answer))
               (attempt browser (lambda () (funcall function answer))))))
          ((or (= code 27) (= code 3))
           (setf (browser-asking browser) nil))
          ((or (= code 8) (= code 127))
           (when (plusp (length answer))
             (setf (browser-answer browser) (subseq answer 0 (1- (length answer))))))
          ((= code 22)
           (setf (browser-answer browser)
                 (concatenate 'string answer (first-line (clara.windows:clipboard)))))
          ((and (>= code 32) (< code char-code-limit))
           (setf (browser-answer browser) (concatenate 'string answer (string (code-char code))))))))

;; The character with this code was typed in the window, or the key with it.
(defun key (browser code)
  (let ((asked (browser-asked browser)) (picked (browser-picked browser)))
    (setf (browser-message browser) nil
          (browser-asked browser) nil)
    (cond ((browser-asking browser) (answer-key browser code))
          (asked
           (when (or (= code 121) (= code 89)) ; y, or Y
             (attempt browser (cdr asked))))
          ((= code clara.input:+up+) (pick browser (1- picked)))
          ((= code clara.input:+down+) (pick browser (1+ picked)))
          ((= code clara.input:+page-up+) (pick browser (- picked (1- (browser-rows browser)))))
          ((= code clara.input:+page-down+) (pick browser (+ picked (1- (browser-rows browser)))))
          ((= code clara.input:+home+) (pick browser 0))
          ((= code clara.input:+end+) (pick browser (length (browser-names browser))))
          ((or (= code 10) (= code 13)) (attempt browser (lambda () (open-picked browser))))
          ((or (= code 8) (= code clara.input:+left+)) (attempt browser (lambda () (go-up browser))))
          ((= code 127)                 ; Delete
           (let ((name (nth picked (browser-names browser))))
             (cond ((null name))
                   ((directory-name-p name)
                    (setf (browser-message browser) "a directory is not deleted from here"))
                   (t
                    (let ((whole (concatenate 'string (browser-directory browser) name)))
                      (setf (browser-asked browser)
                            (cons (concatenate 'string "delete " whole "? y deletes it")
                                  (lambda ()
                                    (delete-file whole)
                                    (list-directory browser (browser-directory browser))
                                    (pick browser picked)
                                    (changed browser (list (browser-directory browser)))
                                    (concatenate 'string "deleted " whole)))))))))
          ((= code 18)                  ; Ctrl-R
           (attempt browser (lambda ()
                              (list-directory browser (browser-directory browser)
                                              (nth picked (browser-names browser))))))
          ((= code 3)                   ; Ctrl-C: the name that is picked is what was copied last, for every window
           (let ((name (nth picked (browser-names browser))))
             (when (and name (not (string= name "../")))
               (let ((whole (concatenate 'string (browser-directory browser) name)))
                 (setf (clara.windows:clipboard) whole
                       (browser-message browser) (concatenate 'string "copied " whole))
                 (setq *cut* nil)))))
          ((= code 24)                  ; Ctrl-X: the same, and Ctrl-V moves that file or directory
           (let ((name (nth picked (browser-names browser))))
             (when (and name (not (string= name "../")))
               (let ((whole (concatenate 'string (browser-directory browser) name)))
                 (setf (clara.windows:clipboard) whole
                       (browser-message browser) (concatenate 'string "cut " whole ": Ctrl-V moves it"))
                 (setq *cut* whole)))))
          ((= code 22)                  ; Ctrl-V: the file whose name was copied last comes here, or was cut and moves here
           (let ((name (first-line (clara.windows:clipboard))))
             (unless (and *cut* (string= *cut* name))
               (setq *cut* nil))
             (attempt browser (lambda () (put browser name (browser-directory browser) (and *cut* t))))))
          ((= code 12) (load-picked browser))   ; Ctrl-L
          ((= code 14) (rename-picked browser)) ; Ctrl-N
          ;; Ctrl with + (or Ctrl with =) gives the window the next larger
          ;; letters, and Ctrl with - the next smaller (issue #176).
          ((or (= code (+ clara.input:+control+ 43)) (= code (+ clara.input:+control+ 61)))
           (step-font browser t))
          ((= code (+ clara.input:+control+ 45))
           (step-font browser nil))
          ((= code 17)                  ; Ctrl-Q
           (setf (browser-done browser) t)))))

;;; The pointer

;; The number of the name whose row a place of the window is in, or NIL
;; when no name's is.
(defun name-at (browser y)
  (let ((row (floor y (browser-high browser))))
    (and (>= y 0) (< row (browser-rows browser))
         (< (+ (browser-top browser) row) (length (browser-names browser)))
         (+ (browser-top browser) row))))

;; A button of the pointer went down or up in the window. The left one,
;; down on a name, picks it; and when it comes up on the name that it went
;; down on, without having been dragged, and that name was the picked one
;; already, the name is opened.
(defun point (browser y buttons)
  (let ((number (name-at browser y)) (pressed (browser-pressed browser)))
    (setf (browser-pressed browser) nil)
    (cond ((= 1 (logand buttons 1))
           (when number
             (setf (browser-message browser) nil
                   (browser-asked browser) nil
                   (browser-asking browser) nil
                   (browser-pressed browser) (cons number (= number (browser-picked browser))))
             (pick browser number)))
          ((and pressed (cdr pressed) number (= number (car pressed)))
           (attempt browser (lambda () (open-picked browser)))))))

;; The pointer has moved with the left button down, or with BUTTONS that
;; say no button the button has come up, somewhere. The name that it went
;; down on is carried from the first move on, when it is a file's: the
;; window manager is told, and tells the window that the button comes up
;; on. Such a name is not opened when the button comes up.
(defun drag (browser buttons)
  (let ((pressed (browser-pressed browser)))
    (cond ((= 0 (logand buttons 1))
           (setf (browser-carrying browser) nil))
          (pressed
           (let ((name (nth (car pressed) (browser-names browser))))
             (setf (browser-pressed browser) nil)
             (unless (or (null name) (string= name "../"))
               (let ((whole (concatenate 'string (browser-directory browser) name)))
                 (when (clara.windows:carry (browser-window browser) whole)
                   (setf (browser-carrying browser) whole)))))))))

;; The pointer let go of a text in the window, which it carried from this
;; window or from another: the name of a file, which is put into the
;; directory that it was let go on, or into the one that is listed when it
;; was let go anywhere else. On the volume that it was on already the file
;; moves, and on another there is a copy of it afterwards. The window
;; comes to the top, where its question can be answered.
(defun drop (browser y text)
  (let* ((number (name-at browser y))
         (name (and number (nth number (browser-names browser))))
         (place (browser-directory browser))
         (into (cond ((null name) place)
                     ((string= name "../") (above place))
                     ((directory-name-p name) (concatenate 'string place name))
                     (t place)))
         (from (first-line text)))
    (setf (browser-message browser) nil
          (browser-asked browser) nil
          (browser-asking browser) nil)
    (clara.windows:raise-window (browser-window browser))
    (attempt browser (lambda () (put browser from into (same-volume-p from into))))))

;; The window is wished WIDTH by HEIGHT pixels, and is that large from now
;; on, or as large as one row of the list and the status row where that is
;; smaller: the list's part has the columns and the rows that there is room
;; for, the status row is under them, across the whole window and down to
;; its lower edge, and everything is to be drawn again. The list begins no
;; further down than leaves the window full when there are names enough.
(defun resize (browser width height)
  (let* ((wide (browser-wide browser)) (high (browser-high browser))
         (width (max width wide 24)) (height (max height (* 2 high)))
         (surface (clara.windows:new-surface (browser-window browser) width height))
         (rows (1- (floor height high))))
    (setf (browser-surface browser) surface
          (browser-columns browser) (floor width wide)
          (browser-rows browser) rows
          (browser-shown browser) (make-array (1+ rows) :initial-element nil)
          (browser-top browser) (max 0 (min (browser-top browser) (- (length (browser-names browser)) rows))))
    (clara.draw:fill-rectangle surface 0 0 width (* rows high) (browser-paper browser))
    (clara.draw:fill-rectangle surface 0 (* rows high) width (- height (* rows high)) (browser-ink browser))))

;; The browser takes the font FONT, keeping the columns and the rows that it
;; has (issue #176): its cells are as large as the font asks, the window is
;; wished the size that the font needs, and the names are drawn again in the
;; font. When that size has no room on the screen the browser keeps the font
;; that it had, and says so in the status row. CLARA.WINDOWS:*TEXT-FONT*
;; stays the font that the next window opens in. A program calls this; the
;; keys Ctrl with + and Ctrl with - do it in the window. It returns the font
;; when it took, or NIL when it did not.
(defun set-font (browser font)
  (let* ((wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (columns (browser-columns browser)) (rows (browser-rows browser))
         (width (max 24 (* columns wide))) (height (* (1+ rows) high))
         (screen (clara.draw:screen)))
    (cond ((and screen (or (> width (clara.draw:surface-width screen))
                           (> height (clara.draw:surface-height screen))))
           (setf (browser-message browser)
                 (format nil "the font stays: ~D by ~D cells in it would not fit the screen" columns rows))
           nil)
          (t
           (let ((surface (clara.windows:new-surface (browser-window browser) width height)))
             (setf (browser-font browser) font
                   (browser-wide browser) wide
                   (browser-high browser) high
                   (browser-surface browser) surface
                   (browser-shown browser) (make-array (1+ rows) :initial-element nil))
             (clara.draw:fill-rectangle surface 0 0 width (* rows high) (browser-paper browser))
             (clara.draw:fill-rectangle surface 0 (* rows high) width (- height (* rows high)) (browser-ink browser))
             font)))))

;; The browser takes the next larger or the next smaller of the sizes that
;; Settings offers for a window's letters (issue #176), keeping its family,
;; its bold and italic, and its lines: LARGER tells which. A window of the
;; console's letters has no such sizes and keeps them. The one step is
;; CLARA.TERMINAL:NEXT-SIZE, which the four windows share.
(defun step-font (browser larger)
  (let ((font (browser-font browser)))
    (when font
      (let ((next (clara.terminal::next-size (clara.type:font-size font) larger)))
        (when next
          (set-font browser (clara.type:font (clara.type:font-name font) next
                                             :bold (clara.type:font-bold-p font)
                                             :italic (clara.type:font-italic-p font)
                                             :underline (clara.type:font-underline-p font)
                                             :strike (clara.type:font-strike-p font))))))))

(defun happened (browser event)
  (case (car event)
    (:key (key browser (clara.input:plain-arrow (logandc2 (cadr event) clara.input:+shift+)))) ; Ctrl and Shift with an arrow are the arrow here (issues #705, #157)
    (:pointer (point browser (caddr event) (cadddr event)))
    (:drag (drag browser (cadddr event)))
    (:drop (drop browser (caddr event) (cadddr event)))
    ;; The wheel of a mouse (Julio's issue #134): the line that is picked goes a line up for each step away from the
    ;; hand, as with the arrow. A question that waits for its answer keeps the list as it is.
    (:wheel (unless (or (browser-asking browser) (browser-asked browser))
              (setf (browser-message browser) nil)
              (pick browser (- (browser-picked browser) (cadr event)))))
    (:resize (resize browser (cadr event) (caddr event)))
    (:changed (handler-case (refresh browser) (error () nil)))
    (:close (setf (browser-done browser) t))))

;;; The application

;; A browser in a window of its own, which lists the directory of a name.
;; COLUMNS and ROWS are the size of the list, in cells; X and Y are where
;; the window goes; and FONT is what the names are written in, one of
;; CLARA.TYPE:FONT's or NIL for the console's letters, which is the one that
;; CLARA.WINDOWS:*TEXT-FONT* says when the browser is told nothing. The
;; window is the thread's that calls.
(defun open-browser (place &key (columns 48) (rows 16) x y (font (clara.windows:text-font)))
  (let* ((place (if (directory-name-p place) place (concatenate 'string place "/")))
         (wide (clara.draw:cell-width font))
         (high (clara.draw:cell-height font))
         (window (clara.windows:open-window (title place) (* columns wide) (* (1+ rows) high) :x x :y y
                                            :events t :drag t :drop t :wheel t :resize t))
         (browser (make-browser :window window :surface (clara.windows:window-surface window)
                                :font font :wide wide :high high :columns columns :rows rows :directory place
                                :ink (clara.draw:color 232 227 244) :paper (clara.draw:color 30 27 46)
                                :shown (make-array (1+ rows) :initial-element nil))))
    (attempt browser (lambda () (list-directory browser place)))
    (setf (browser-firsts browser) (mapcar #'car (clara:volumes)))
    (clara:with-lock-held (*browsers-lock*)
      (push browser *browsers*))
    browser))

;; What happens to the window is done to the list, and the window shows
;; what came of it, until the window is to close. It wakes once a second
;; when nothing happens, to look whether its volume is still there.
(defun run (browser)
  (render browser)
  (loop
    (when (browser-done browser)
      (return))
    (let ((event (clara.windows:next-event (browser-window browser) 1000)))
      (when event
        (happened browser event)
        ;; And whatever else has happened by now, before anything is drawn.
        (loop
          (let ((more (clara.windows:next-event (browser-window browser) 0)))
            (unless more
              (return))
            (happened browser more))))
      ;; A wait that ended with nothing changed draws nothing.
      (when (or (look-at-volumes browser) event)
        (render browser)))))

;; The application: the directory of a name is listed, the first of all
;; unless another is asked for, until the window closes. Whoever calls is
;; the browser for as long: the launcher starts a thread for that.
(defun browse (&optional (place "/") &rest options)
  (let ((browser (apply #'open-browser place options)))
    (unwind-protect (run browser)
      (clara:with-lock-held (*browsers-lock*)
        (setq *browsers* (remove browser *browsers*)))
      (clara.windows:close-window (browser-window browser)))
    nil))

(clara.windows:define-application "Jaid" #'browse)
