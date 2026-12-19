;;;; disk.lisp: the disk of the program that answers the ANSI test suite
;;;;
;;;; The suite tests OPEN, the streams of bytes, PROBE-FILE, DIRECTORY and
;;;; their kin with real files, and the program of `make ansi`
;;;; (tools/host/ansi.c) runs on a made-up machine without a PCI bus, where
;;;; lisp/disk.lisp finds no disk. This file stands in for that one driver,
;;;; so that the system's own file system, lisp/fat.lisp, has a disk to
;;;; read and write (issue #400).
;;;;
;;;; The disk is an image that `make ansi` makes with tools/mkdisk.py: one
;;;; FAT volume that holds the suite's directory sandbox/. The made-up
;;;; machine reads the image into page frames as it starts, like every
;;;; file that it is handed (tools/host/machine.c), and the sectors stay
;;;; there. A write changes memory and never the image, so every process
;;;; of a run starts with the same volume and none sees what another
;;;; wrote.
;;;;
;;;; This is the package CLARA.DISK as lisp/fat.lisp asks for it, and
;;;; nothing more: the disks, what a disk says of itself, and sectors read
;;;; and written through page frames. Keep its exports in step with
;;;; lisp/disk.lisp.

(defpackage "CLARA.DISK"
  (:use "COMMON-LISP")
  (:export "START" "DISKS" "DISK-P" "DISK-NAME" "DISK-SECTORS" "DISK-READ-ONLY"
           "READ-SECTORS" "WRITE-SECTORS" "FLUSH" "*PATIENCE*" "*ARRIVAL*" "*DEPARTURE*"))
(in-package "CLARA.DISK")

(defstruct disk
  name        ; the name of the image
  sectors     ; how many sectors of 512 bytes it has
  read-only   ; NIL: the disk takes writes
  memory)     ; where its first sector lies in memory

(defvar *disks* nil)       ; the one disk, once START has found the image
(defvar *patience* 10000)  ; lisp/disk.lisp's three variables: nothing here waits, arrives or leaves
(defvar *arrival* nil)
(defvar *departure* nil)

(defun disks ()
  *disks*)

;; Where COUNT sectors from SECTOR on lie in memory. A request for sectors
;; that the disk lacks is an error, in the words of lisp/disk.lisp.
(defun place (disk sector count)
  (unless (and (integerp sector) (integerp count) (<= 0 sector) (< 0 count)
               (<= (+ sector count) (disk-sectors disk)))
    (error "the disk ~A has the sectors 0 to ~D, and not ~S of them from ~S on"
           (disk-name disk) (1- (disk-sectors disk)) count sector))
  (+ (disk-memory disk) (* 512 sector)))

;; COUNT sectors from SECTOR on, copied into the memory at ADDRESS.
(defun read-sectors (disk sector count address)
  (clara.unsafe:copy-memory address (place disk sector count) (* 512 count))
  count)

;; The same sectors, copied from that memory.
(defun write-sectors (disk sector count address)
  (clara.unsafe:copy-memory (place disk sector count) address (* 512 count))
  count)

;; Memory holds nothing back.
(defun flush (disk)
  (declare (ignore disk))
  nil)

;; The image is the file ansi.img among the files that the machine read as
;; it started. A program that was handed none has no disk, as before.
(defun start ()
  (setq *disks* nil)
  (multiple-value-bind (memory bytes) (clara.unsafe:system-file "ansi.img")
    (if memory
        (let ((disk (make-disk :name "ansi.img" :sectors (floor bytes 512) :memory memory)))
          (setq *disks* (list disk))
          (format t "disk: ~A has ~D sectors of 512 bytes, ~D MiB, in memory~%"
                  (disk-name disk) (disk-sectors disk) (floor (disk-sectors disk) 2048)))
        (format t "disk: the program was handed no ansi.img, so it has no disk~%")))
  *disks*)
