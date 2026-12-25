;;;; client.lisp: the part of the Quicklisp client for ClaraOS
;;;;
;;;; The client of Quicklisp knows each Lisp that it runs on by a class
;;;; (QL-IMPL, impl.lisp of the client). It asks that class the few things
;;;; that the language does not say, and it fetches an address with the
;;;; function that QL-HTTP:*FETCH-SCHEME-FUNCTIONS* has for the scheme of
;;;; the address. This file gives the client a class for ClaraOS and a
;;;; function for each scheme.
;;;;
;;;; The names of this file are the client's, so the file is read only
;;;; when the client is in the world: CLARA.QUICKLISP:ADOPT loads it
;;;; (quicklisp.lisp of this package).

(defclass ql-impl::clara (ql-impl::lisp) ())

;; The entries of a directory are its files and the directories in it.
(defmethod ql-impl-util::%directory-entries ((lisp ql-impl::clara) directory)
  (directory (merge-pathnames ql-impl-util::*wild-entry* directory)))

;; The file of /home that a new world loads. QL:ADD-TO-INIT-FILE writes
;; there. The package quicklisp loads the client into each new world, so
;; nobody needs that function on ClaraOS.
(defmethod ql-impl-util::%init-file-name ((lisp ql-impl::clara))
  "init.lisp")

(setf ql-impl:*implementation* (make-instance 'ql-impl::clara))

;; The client has its own HTTP for the sockets of each Lisp that it
;; knows. On ClaraOS the network of the system fetches, by HTTPS.
(setf ql-http:*fetch-scheme-functions*
      (list (cons "http" 'clara.quicklisp:fetch)
            (cons "https" 'clara.quicklisp:fetch)))

;; An empty directory goes. DELETE-FILE of ClaraOS is for files only.
(defmethod ql-impl-util::%delete-directory ((lisp ql-impl::clara) entry)
  (clara.fat:remove-directory (namestring entry)))
