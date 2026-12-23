#!/usr/bin/env python3
"""asdf-port.py: ASDF for ClaraOS, made from the file that the ASDF project publishes.

    python3 -I tools/asdf-port.py <asdf.lisp> packages/asdf/asdf.lisp

ASDF is one file, asdf.lisp, and it knows each Lisp by a feature. This tool
puts ClaraOS into that file. It reads the file of the ASDF project, makes the
changes of EDITS, and writes the file of the package `asdf` (packages/asdf).
The file of the ASDF project is not in this repository: get it from
https://asdf.common-lisp.dev/archives/asdf.lisp.

Each change replaces one text, and the text must be in the file exactly as
many times as the change says. When the ASDF project changes a line that a
change needs, the tool stops and names the change. The tool also stops for a
file that is not the version in VERSION, unless you give --any.

ASDF supports Mezzano, a second operating system in Lisp, and most changes
put ClaraOS beside Mezzano.
"""
import hashlib
import sys

VERSION = "3.3.7"
SHA256 = "874e8f235ea633a090c7ab2665b1f624d1910eb7f6fc10349a596085c1cbb189"

NOTE = """\
;;; This copy is ASDF {version} for ClaraOS. It is the file asdf.lisp of the ASDF
;;; project with the changes of tools/asdf-port.py in the repository of
;;; ClaraOS, https://github.com/the-clara-os/clara-os. Do not edit this copy:
;;; change that tool, and make the file again. The license of ASDF follows,
;;; and it is the license of this copy too.
;;;
"""

# (the text to replace, the new text, how many times the file has the text, why)
EDITS = [
    # ASDF refuses a Lisp that it does not know.
    ("#-(or abcl allegro clasp clisp clozure cmucl cormanlisp ecl gcl genera lispworks mcl mezzano mkcl sbcl scl xcl)\n"
     "(error \"ASDF is not supported on your implementation. Please help us port it.\")",
     "#-(or abcl allegro clara clasp clisp clozure cmucl cormanlisp ecl gcl genera lispworks mcl mezzano mkcl sbcl scl xcl)\n"
     "(error \"ASDF is not supported on your implementation. Please help us port it.\")",
     1, "ClaraOS is a Lisp that ASDF knows"),
    # Each string of ClaraOS can hold each character.
    ("#+(or allegro clasp clisp clozure cmucl ecl lispworks mezzano mkcl sbcl abcl)\n"
     "(eval-when (:load-toplevel :compile-toplevel :execute)\n"
     "  (when (and #+allegro (member :ics *features*)\n",
     "#+(or allegro clara clasp clisp clozure cmucl ecl lispworks mezzano mkcl sbcl abcl)\n"
     "(eval-when (:load-toplevel :compile-toplevel :execute)\n"
     "  (when (and #+allegro (member :ics *features*)\n"
     "             #+clara t\n",
     1, "the strings of ClaraOS are Unicode"),
    # ClaraOS is an operating system of its own, as Mezzano is. It is not a Unix: it has no shell,
    # no /dev/null and no environment.
    ("  (defun os-mezzano-p ()\n"
     "    \"Is the underlying operating system Mezzano?\"\n"
     "    (featurep :mezzano))\n",
     "  (defun os-mezzano-p ()\n"
     "    \"Is the underlying operating system Mezzano?\"\n"
     "    (featurep :mezzano))\n"
     "\n"
     "  (defun os-clara-p ()\n"
     "    \"Is the underlying operating system ClaraOS?\"\n"
     "    (featurep :clara))\n",
     1, "the operating system ClaraOS"),
    ("                                        (:os-mezzano . os-mezzano-p))\n",
     "                                        (:os-mezzano . os-mezzano-p)\n"
     "                                        (:os-clara . os-clara-p))\n",
     1, "the operating system ClaraOS"),
    ("   #:featurep #:os-unix-p #:os-macosx-p #:os-windows-p #:os-genera-p #:detect-os ;; features\n",
     "   #:featurep #:os-unix-p #:os-macosx-p #:os-windows-p #:os-genera-p #:os-clara-p #:detect-os ;; features\n",
     1, "the operating system ClaraOS"),
    # No environment.
    ("    #+(or genera mezzano) nil\n"
     "    #+lispworks (lispworks:environment-variable x)\n",
     "    #+(or clara genera mezzano) nil\n"
     "    #+lispworks (lispworks:environment-variable x)\n",
     1, "ClaraOS has no environment variables"),
    ("    #-(or abcl allegro clasp clisp clozure cmucl cormanlisp ecl gcl genera lispworks mcl mezzano mkcl sbcl scl xcl)\n"
     "    (not-implemented-error 'getenv))\n",
     "    #-(or abcl allegro clara clasp clisp clozure cmucl cormanlisp ecl gcl genera lispworks mcl mezzano mkcl sbcl scl xcl)\n"
     "    (not-implemented-error 'getenv))\n",
     1, "ClaraOS has no environment variables"),
    # The names that UIOP gives the Lisp and the operating system.
    ("       :mcl :mezzano :mkcl :sbcl :scl (:smbx :symbolics) :xcl)))\n",
     "       :mcl :mezzano :mkcl :sbcl :scl (:smbx :symbolics) :xcl :clara)))\n",
     1, "the implementation type :CLARA"),
    ("       :genera\n"
     "       :mezzano)))\n",
     "       :genera\n"
     "       :mezzano\n"
     "       :clara)))\n",
     1, "the operating system :CLARA"),
    ("    #+(or abcl clasp clozure cmucl ecl genera lispworks mcl mezzano mkcl sbcl scl xcl) (machine-instance)\n",
     "    #+(or abcl clara clasp clozure cmucl ecl genera lispworks mcl mezzano mkcl sbcl scl xcl) (machine-instance)\n",
     1, "the host name"),
    # The current directory is *DEFAULT-PATHNAME-DEFAULTS*.
    ("    (or #+(or abcl genera mezzano xcl) (truename *default-pathname-defaults*) ;; d-p-d is canonical!\n",
     "    (or #+(or abcl clara genera mezzano xcl) (truename *default-pathname-defaults*) ;; d-p-d is canonical!\n",
     1, "the current directory"),
    ("      #+(or abcl genera mezzano xcl) (setf *default-pathname-defaults* (truename x)) ;; d-p-d is canonical!\n",
     "      #+(or abcl clara genera mezzano xcl) (setf *default-pathname-defaults* (truename x)) ;; d-p-d is canonical!\n",
     1, "the current directory"),
    ("    #+(or genera clasp clisp ecl mkcl gcl xcl #|These haven't been tested:|# cormanlisp mcl mezzano) nil\n",
     "    #+(or clara genera clasp clisp ecl mkcl gcl xcl #|These haven't been tested:|# cormanlisp mcl mezzano) nil\n",
     1, "a pathname with no type"),
    # No command line.
    ("    #+(or genera mcl mezzano) nil\n"
     "    #+lispworks sys:*line-arguments-list*\n",
     "    #+(or clara genera mcl mezzano) nil\n"
     "    #+lispworks sys:*line-arguments-list*\n",
     1, "ClaraOS has no command line"),
    ("    #-(or abcl allegro clasp clisp clozure cmucl ecl gcl genera lispworks mcl mezzano mkcl sbcl scl xcl)\n"
     "    (not-implemented-error 'raw-command-line-arguments))\n",
     "    #-(or abcl allegro clara clasp clisp clozure cmucl ecl gcl genera lispworks mcl mezzano mkcl sbcl scl xcl)\n"
     "    (not-implemented-error 'raw-command-line-arguments))\n",
     1, "ClaraOS has no command line"),
    # The file system of ClaraOS deletes a directory that is empty.
    ("    #+xcl (symbol-call :uiop :run-program `(\"rmdir\" ,(native-namestring directory-pathname)))\n"
     "    #-(or abcl allegro clasp clisp clozure cmucl cormanlisp digitool ecl gcl genera lispworks mkcl sbcl scl xcl)\n"
     "    (not-implemented-error 'delete-empty-directory \"(on your platform)\")) ; genera\n",
     "    #+xcl (symbol-call :uiop :run-program `(\"rmdir\" ,(native-namestring directory-pathname)))\n"
     "    #+clara (clara.fat:remove-directory (namestring directory-pathname))\n"
     "    #-(or abcl allegro clara clasp clisp clozure cmucl cormanlisp digitool ecl gcl genera lispworks mkcl sbcl scl xcl)\n"
     "    (not-implemented-error 'delete-empty-directory \"(on your platform)\")) ; genera\n",
     1, "an empty directory is deleted"),
    # The calls of compiled functions, the newest first.
    ("    #+mezzano\n"
     "    (let ((*standard-output* stream))\n"
     "      (sys.int::backtrace count))\n",
     "    #+mezzano\n"
     "    (let ((*standard-output* stream))\n"
     "      (sys.int::backtrace count))\n"
     "    #+clara\n"
     "    (loop :for i :from 0 :below (or count most-positive-fixnum)\n"
     "          :for call :in (clara:backtrace) :do\n"
     "            (safe-format! stream \"~&~D: ~S~%\" i call))\n",
     1, "a backtrace"),
    # A compiled file of ClaraOS is a text, and LOAD reads two of them in one file.
    ("    #-(or abcl allegro clisp clozure cmucl lispworks sbcl scl xcl)\n"
     "    (not-implemented-error 'combine-fasls \"~%inputs: ~S~%output: ~S\" inputs output)\n",
     "    #-(or abcl allegro clara clisp clozure cmucl lispworks sbcl scl xcl)\n"
     "    (not-implemented-error 'combine-fasls \"~%inputs: ~S~%output: ~S\" inputs output)\n",
     1, "compiled files in one file"),
    ("    #+(or allegro clisp cmucl sbcl scl xcl) (concatenate-files inputs output)\n",
     "    #+(or allegro clara clisp cmucl sbcl scl xcl) (concatenate-files inputs output)\n",
     1, "compiled files in one file"),
    # REQUIRE asks ASDF for a module that nothing provided (CLARA:*MODULE-PROVIDER-FUNCTIONS*).
    ("  #+(or abcl clasp cmucl clozure ecl mezzano mkcl sbcl)\n"
     "  (:import-from #+abcl :sys #+(or clasp cmucl ecl) :ext #+clozure :ccl #+mkcl :mk-ext #+sbcl sb-ext #+mezzano :sys.int\n",
     "  #+(or abcl clara clasp cmucl clozure ecl mezzano mkcl sbcl)\n"
     "  (:import-from #+abcl :sys #+clara :clara #+(or clasp cmucl ecl) :ext #+clozure :ccl #+mkcl :mk-ext #+sbcl sb-ext #+mezzano :sys.int\n",
     1, "REQUIRE asks ASDF"),
    (";;;; Hook ASDF into the implementation's REQUIRE and other entry points.\n"
     "#+(or abcl clasp clisp clozure cmucl ecl mezzano mkcl sbcl)\n",
     ";;;; Hook ASDF into the implementation's REQUIRE and other entry points.\n"
     "#+(or abcl clara clasp clisp clozure cmucl ecl mezzano mkcl sbcl)\n",
     1, "REQUIRE asks ASDF"),
]


def main():
    arguments = [a for a in sys.argv[1:] if a != "--any"]
    if len(arguments) != 2:
        sys.exit(__doc__)
    source, target = arguments
    data = open(source, "rb").read()
    if hashlib.sha256(data).hexdigest() != SHA256 and "--any" not in sys.argv:
        sys.exit(f"asdf-port: {source} is not the asdf.lisp of ASDF {VERSION}: give --any to try this file")
    text = data.decode("utf-8")
    for old, new, count, why in EDITS:
        if text.count(old) != count:
            sys.exit(f"asdf-port: the change for \"{why}\" finds its text {text.count(old)} times, and not {count}:\n{old}")
        text = text.replace(old, new)
    first, rest = text.split("\n", 1)
    if not rest.startswith(";;; This is ASDF "):
        sys.exit("asdf-port: the second line of the file does not say which ASDF this is")
    version = rest.split(":", 1)[0].split()[-1]
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write(first + "\n" + NOTE.format(version=version) + rest)
    print(f"asdf-port: {target} is ASDF {version} for ClaraOS, with {len(EDITS)} changes")


if __name__ == "__main__":
    main()
