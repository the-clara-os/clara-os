;;;; quicklisp.lisp: Quicklisp on ClaraOS
;;;;
;;;; Parker loads this file when the package "quicklisp" is installed, and
;;;; into each new world after that. The package has no copy of Quicklisp.
;;;; (clara.quicklisp:install) fetches the quickstart file of Quicklisp,
;;;; holds it against the sum below, and lets it install the client in
;;;; /home/quicklisp/. From then on, each new world loads the client from
;;;; there, and (ql:quickload "name") fetches and loads a library.
;;;;
;;;; Quicklisp writes its addresses with http://. ClaraOS fetches each of
;;;; them by HTTPS. Plain HTTP is only for the hosts that *PLAIN-HTTP*
;;;; names, and that list is empty until you fill it.

(defpackage "CLARA.QUICKLISP"
  (:use "COMMON-LISP")
  (:export "INSTALL" "ADOPT" "FETCH" "ADDRESS" "*PLAIN-HTTP*" "*LIMIT*" "*QUICKSTART*" "*HOME*"))
(in-package "CLARA.QUICKLISP")

;; The hosts that plain HTTP is for: a list of names, such as
;; ("beta.quicklisp.org"). T is all hosts. NIL is no host.
(defvar *plain-http* nil)

;; The largest file that a fetch takes, in bytes.
(defvar *limit* 134217728)

;; Where the quickstart file is, and the SHA-512 of the only quickstart
;; file that this package loads: the one of 2015-01-28, 57,144 bytes.
(defvar *quickstart* "https://beta.quicklisp.org/quicklisp.lisp")
(defvar *quickstart-sum*
  "f22d94faa24623384ac763eadc173f0a7585f884a2e6eaa58644da0bf411ddc390a651001f87283a9bbf1695001777063f93d327e403e51580bcde598607be86")

;; The directory that a new world loads the client from.
(defvar *home* "/home/quicklisp/")

;; The function that loads a file of the disk. The tests of the repository
;; put their own function here.
(defvar *load* #'load)

;; The file that the client loads before its first fetch. It makes the
;; client know ClaraOS when this package is in the world.
(defvar *local-init*
  (format nil ";;;; clara.lisp: the package \"quicklisp\" of ClaraOS wrote this file.~%~
               ;;;; The Quicklisp client loads it, and then the client knows ClaraOS.~%~
               (when (find-package \"CLARA.QUICKLISP\")~%  ~
                 (funcall (intern \"ADOPT\" \"CLARA.QUICKLISP\")))~%"))

;;; Addresses

(defun begins-p (text start)
  (and (>= (length text) (length start))
       (string-equal text start :end1 (length start))))

(defun plain-p (host)
  (or (eq *plain-http* t)
      (and (consp *plain-http*) (member host *plain-http* :test #'string-equal) t)))

;; The address that a fetch asks for an address of Quicklisp. An address
;; that begins with http:// becomes one that begins with https://, and a
;; port 80 goes. The address stays as it is when *PLAIN-HTTP* names its
;; host, and when it does not begin with http://.
(defun address (url)
  (if (not (begins-p url "http://"))
      url
      (let* ((end (length url))
             (bracket (and (> end 7) (char= (char url 7) #\[) (position #\] url :start 7)))
             (host-end (or (position-if (lambda (character) (find character ":/?#")) url :start (or bracket 7)) end))
             (rest (or (position-if (lambda (character) (find character "/?#")) url :start host-end) end))
             (host (subseq url 7 host-end))
             (port (if (and (< host-end end) (char= (char url host-end) #\:)) (subseq url (1+ host-end) rest) "")))
        (if (plain-p host)
            url
            (concatenate 'string "https://" host
                         (if (or (string= port "") (string= port "80")) "" (concatenate 'string ":" port))
                         (subseq url rest))))))

;;; A fetch

;; The words of a line of the head of an answer, such as Location.
(defun head-value (lines name)
  (let ((length (length name)) (value nil))
    (dolist (line lines value)
      (when (and (null value) (> (length line) length) (string-equal line name :end1 length)
                 (char= (char line length) #\:))
        (setq value (string-trim " " (subseq line (1+ length))))))))

;; The address that an answer sends a fetch on to.
(defun onward (from place)
  (cond ((or (begins-p place "http://") (begins-p place "https://"))
         place)
        ((and (> (length place) 0) (char= (char place 0) #\/) (not (begins-p place "//")))
         (let ((root (or (position #\/ from :start (+ 3 (search "://" from))) (length from))))
           (concatenate 'string (subseq from 0 root) place)))
        (t
         (error "~A leads on to ~A, and that is no address that a fetch follows" from place))))

;; One request. When an address of plain HTTP was asked by HTTPS and that
;; fails, the error names the variable that permits plain HTTP.
(defun ask (asked written)
  (handler-case (clara.net:fetch asked :limit *limit* :any t)
    (error (condition)
      (if (string= asked written)
          (error condition)
          (error "~A was asked by HTTPS in place of ~A, and that failed: ~A~%~
                  Plain HTTP is only for the hosts that CLARA.QUICKLISP:*PLAIN-HTTP* names."
                 asked written condition)))))

;; The other side did not answer 200. The client has a condition for that,
;; and some of its functions wait for it.
(defun refused (asked status)
  (let* ((package (find-package "QL-HTTP"))
         (name (and package (find-symbol "UNEXPECTED-HTTP-STATUS" package))))
    (if (and name (find-class name nil))
        (error name :url asked :status-code status)
        (error "~A answers ~D" asked status))))

;; The file of an address: its memory, its bytes, the pages of the memory,
;; the lines of the head and the address that had the file. The memory is
;; the caller's to give back. An answer that sends the fetch on is followed,
;; MOST times at most, and each new address obeys the same rule. An address
;; of HTTPS never leads on to plain HTTP. Without FOLLOW, such an answer
;; gives NIL for the memory.
(defun take (url follow most)
  (let ((written url) (moves 0))
    (loop
      (let ((asked (address written)))
        (multiple-value-bind (memory bytes pages at status lines) (ask asked written)
          (declare (ignore at))
          (when (eql status 200)
            (return (values memory bytes pages lines asked)))
          (clara.unsafe:free-memory memory pages)
          (let ((place (and (member status '(301 302 303 307 308)) (head-value lines "Location"))))
            (unless (and place (> (length place) 0))
              (refused asked status))
            (unless follow
              (return (values nil 0 0 lines asked)))
            (when (>= moves most)
              (error "~A is somewhere else more often than ~D times" url most))
            (let ((next (onward asked place)))
              (when (and (begins-p asked "https://") (not (begins-p (address next) "https://")))
                (error "~A leads on to ~A, where nothing is kept closed: it is not fetched from there" asked next))
              (setq written next
                    moves (1+ moves)))))))))

;; The directories of a file's name are there after this.
(defun ensure-directories (name)
  (let ((start (position #\/ name)))
    (loop
      (let ((next (and start (position #\/ name :start (1+ start)))))
        (unless next
          (return name))
        (let ((part (subseq name (1+ start) next)))
          (unless (or (string= part "")
                      (member (concatenate 'string part "/") (clara.fat:names (subseq name 0 (1+ start)))
                              :test #'string-equal))
            (clara.fat:make-directory (subseq name 0 next))))
        (setq start next)))))

;; A file of that name, made of a text.
(defun write-text (name text)
  (let* ((bytes (clara.unsafe:string-bytes text))
         (pages (max 1 (ceiling bytes 4096)))
         (memory (clara.unsafe:allocate-memory pages)))
    (unwind-protect
         (progn
           (clara.unsafe:string-memory text memory)
           (ensure-directories name)
           (clara.fat:write-file name memory bytes))
      (clara.unsafe:free-memory memory pages))))

;; The function that the Quicklisp client fetches with: the file of an
;; address is written to FILE, in place of a file that was there. The
;; values are the lines of the head of the answer, and the file. Two lines
;; say what is fetched and how large it was, unless QUIETLY.
(defun fetch (url file &key (follow-redirects t) quietly if-exists (maximum-redirects 10))
  (declare (ignore if-exists))
  (let ((name (namestring (merge-pathnames file)))
        (stream (if quietly (make-broadcast-stream) *trace-output*)))
    (format stream "~&; Fetching ~A~%" (address url))
    (multiple-value-bind (memory bytes pages lines) (take url follow-redirects maximum-redirects)
      (when memory
        (unwind-protect
             (progn
               (ensure-directories name)
               (clara.fat:write-file name memory bytes)
               (format stream "; ~D bytes~%" bytes))
          (clara.unsafe:free-memory memory pages)))
      (values lines (probe-file name)))))

;;; The client

;; The Quicklisp client learns ClaraOS: the file client.lisp of this
;; package gives it a class for this system and this package's FETCH.
(defun adopt ()
  (unless (and (find-package "QL-IMPL") (find-package "QL-IMPL-UTIL") (find-package "QL-HTTP"))
    (error "The Quicklisp client is not in this world: (clara.quicklisp:install) installs it"))
  (let ((clara.fat:*volume* (or (clara.system:boot-volume) clara.fat:*volume*))
        (*package* (find-package "COMMON-LISP-USER")))
    (funcall *load* "/packages/quicklisp/client.lisp"))
  t)

;;; The installation

(defun quickstart-p ()
  (let* ((package (find-package "QUICKLISP-QUICKSTART"))
         (name (and package (find-symbol "INSTALL" package))))
    (and name (fboundp name) t)))

;; The quickstart file is fetched, and loaded when it is the file that
;; this package knows. What it says about its own INSTALL is not shown:
;; that function cannot fetch on ClaraOS before the lines after this.
(defun load-quickstart ()
  (multiple-value-bind (memory bytes pages) (take *quickstart* t 10)
    (let ((text (unwind-protect
                     (let ((sum (clara.unsafe:sha-512 memory bytes)))
                       (unless (string-equal sum *quickstart-sum*)
                         (error "The file at ~A is not the quickstart file that this package knows.~%~
                                 Its SHA-512 is ~A." *quickstart* sum))
                       (clara.unsafe:memory-string memory bytes))
                   (clara.unsafe:free-memory memory pages))))
      (with-input-from-string (in text)
        (let ((*standard-output* (make-broadcast-stream))
              (*package* (find-package "COMMON-LISP-USER")))
          (load in))))))

;; The quickstart file fetches with this function.
(defun quickstart-fetch (url file &key (follow-redirects t) quietly (maximum-redirects 10))
  (fetch (if (stringp url) url (funcall (intern "URLSTRING" "QLQS-HTTP") url)) file
         :follow-redirects follow-redirects :quietly quietly :maximum-redirects maximum-redirects))

(defun directory-name (path)
  (let ((name (namestring path)))
    (unless (and (> (length name) 0) (char= (char name (1- (length name))) #\/))
      (error "~A is not the name of a directory: such a name ends with /" name))
    name))

;; Quicklisp is installed, in /home/quicklisp/ unless :PATH names another
;; directory. The other options are the ones of QUICKLISP-QUICKSTART:INSTALL:
;; :CLIENT-URL, :CLIENT-VERSION, :DIST-URL and :DIST-VERSION. A proxy of
;; plain HTTP is not used here. A new world loads the client only from
;; *HOME*.
(defun install (&rest options &key path proxy client-url client-version dist-url dist-version)
  (declare (ignore client-url client-version dist-url dist-version))
  (when proxy
    (error "A fetch of ClaraOS does not go through a proxy: ~A is not used" proxy))
  (let ((home (if path (directory-name path) *home*)))
    (when (member "setup.lisp" (clara.fat:names home) :test #'string-equal)
      (error "Quicklisp is in ~A already: (load \"~Asetup.lisp\") brings it into this world" home home))
    (unless (quickstart-p)
      (load-quickstart))
    (setf (fdefinition (intern "FETCH" "QLQS-HTTP")) #'quickstart-fetch)
    (write-text (concatenate 'string home "local-init/clara.lisp") *local-init*)
    (apply (intern "INSTALL" "QUICKLISP-QUICKSTART") options)
    (format t "~&  On ClaraOS, each new world loads Quicklisp from ~A:~%  (ql:add-to-init-file) is not necessary.~%" *home*)
    t))

;;; A new world

;; The client is in this world already when the package is installed again:
;; it gets the functions of this file. Otherwise, a disk that has Quicklisp
;; gives this world the client.
(cond ((find-package "QL-HTTP")
       (adopt))
      ((member "setup.lisp" (clara.fat:names *home*) :test #'string-equal)
       (let ((*package* (find-package "COMMON-LISP-USER")))
         (funcall *load* (concatenate 'string *home* "setup.lisp")))))
