;;;; disk.lisp: disks
;;;;
;;;; The driver for virtio's block devices (Virtual I/O Device
;;;; specification 1.2, 5.2, on top of lisp/virtio.lisp), and for the disks
;;;; that hang from a USB controller (on top of lisp/usb.lisp; further
;;;; down). To its driver a disk is a row of sectors of 512 bytes each,
;;;; numbered from 0, and nothing more: what the sectors mean is for
;;;; whoever reads them (lisp/fat.lisp).
;;;;
;;;; A request goes to the device through its one queue, as a chain of
;;;; three buffers: 16 bytes that say what to do, read or write, and from
;;;; which sector on; the memory that the sectors are read into or written
;;;; from; and one byte in which the device says how it went. The device
;;;; raises its interrupt when it is done. One request is under way at a
;;;; time, and the thread that made it waits for it with the disk's lock in
;;;; its hands.
;;;;
;;;; The memory of a request is page frames (CLARA.UNSAFE:ALLOCATE-MEMORY):
;;;; the device reads and writes memory by its physical address, which is
;;;; the address of a page frame and not of an object in the heap.
;;;;
;;;; A write that the device has answered may still be in the memory of
;;;; whatever the device is made of, a host's for one. FLUSH asks the device
;;;; to put what it holds where it lasts, which is what a machine does
;;;; before it is turned off (lisp/system.lisp).

(defpackage "CLARA.DISK"
  (:use "COMMON-LISP")
  (:export "START" "DISKS" "DISK-P" "DISK-NAME" "DISK-SECTORS" "DISK-READ-ONLY"
           "READ-SECTORS" "WRITE-SECTORS" "FLUSH" "*PATIENCE*" "*ARRIVAL*" "*DEPARTURE*"))
(in-package "CLARA.DISK")

(defstruct disk
  device queue
  usb         ; of a disk of USB: the interface that it is,
  in out      ;   the two endpoints that carry its bytes, the one that gives them and the one that takes them,
  (tag 0)     ;   and the number of the last thing that it was told to do
  name        ; where it is on the PCI bus, or at which port of a USB controller, which is all the name it has
  sectors     ; how many sectors it has
  read-only   ; it cannot be written
  flushes     ; it holds writes back until it is told to put them where they last
  lock        ; for the one request that is under way
  request     ; a page frame for what a request says, and for the device's answer to it
  failed      ; a request went unanswered: nothing more is asked of this disk
  gone)       ; it was taken away

(defvar *disks* nil)       ; the disks that START found and opened, and the ones of USB that have arrived since
(defvar *patience* 10000)  ; how many milliseconds a disk may take over a request
(defvar *arrival* nil)     ; a function that is called with a disk that arrived while the machine ran,
(defvar *departure* nil)   ; and one that is called with a disk that was taken away
(defvar *bus* nil)         ; the devices of the PCI bus that START found the disks among

(defun disks ()
  *disks*)

;; One request (5.2.6): TYPE is 0 to read and 1 to write the sectors from
;; SECTOR on that DATA has the memory of, a buffer as the queue takes them,
;; and 4 to put what the device holds back where it lasts, which has no
;; sectors and no memory to it. What a request says is its type, in 32
;; bits, 32 bits of nothing, and the sector, in 64. The device's answer is
;; what this gives: 0 when all went well, 1 when it could not do it, and 2
;; when it does not know the request. A wait ends every tenth of a second
;; to look at the queue, so an interrupt that got lost costs that much and
;; no more. A disk that a variable has kept from an earlier start, in a
;; world that was saved, is not asked: its queue and its page frame are
;; somebody else's memory by now.
;;
;; A request that the device has is not given up (issue #174). A thread
;; that is stopped, by DESTROY-THREAD or by Ctrl-C, stops when the answer
;; is there, or when the disk has run out of the time it may take: the
;; device writes its answer, and the sectors of a read, into memory that
;; the thread gives back as it leaves, and an answer that nobody took was
;; taken by the next request for its own. So the request is made and
;; waited for in the cleanup of an UNWIND-PROTECT, where a thread is
;; neither stopped nor interrupted, as a request of a disk of USB is
;; waited for (CLARA.USB:IN-TURN).
(defun ask (disk type sector data)
  (clara:with-lock-held ((disk-lock disk))
    (when (disk-gone disk)
      (error "the disk ~A has been taken away" (disk-name disk)))
    (unless (member disk *disks*)
      (error "the disk ~A is from an earlier start; (clara.disk:disks) has this start's" (disk-name disk)))
    (when (disk-failed disk)
      (error "the disk ~A left a request unanswered, and is asked nothing more" (disk-name disk)))
    (when (disk-usb disk)
      (return-from ask (usb-ask disk type sector data)))
    (let ((answer nil))
      (unwind-protect nil
        (setq answer (virtio-ask disk type sector data)))
      answer)))

(defun virtio-ask (disk type sector data)
  (let ((frame (disk-request disk))
        (queue (disk-queue disk))
        (event (clara.virtio:device-event (disk-device disk)))
        (waited 0))
    (setf (clara.unsafe:memory-32 frame) type
          (clara.unsafe:memory-32 (+ frame 4)) 0
          (clara.unsafe:memory-64 (+ frame 8)) sector
          (clara.unsafe:memory-8 (+ frame 16)) 255) ; which no device answers
    (clara.virtio:queue-add queue
                            (append (list (list frame 16 nil)) data (list (list (+ frame 16) 1 t)))
                            disk)
    (clara.virtio:queue-notify queue)
    (loop
      (when (clara.virtio:queue-take queue)
        (return))
      (unless (clara:wait-event event 100)
        (setq waited (+ waited 100))
        (when (>= waited *patience*)
          (setf (disk-failed disk) t)
          (error "the disk ~A has not answered a request in ~D milliseconds" (disk-name disk) waited))))
    (clara.unsafe:memory-8 (+ frame 16))))

;; COUNT sectors from SECTOR on, read into the memory at ADDRESS or written
;; from it.
(defun request (disk type sector count address)
  (unless (and (integerp sector) (integerp count) (<= 0 sector) (< 0 count)
               (<= (+ sector count) (disk-sectors disk)))
    (error "the disk ~A has the sectors 0 to ~D, and not ~S of them from ~S on"
           (disk-name disk) (1- (disk-sectors disk)) count sector))
  (when (and (= type 1) (disk-read-only disk))
    (error "the disk ~A cannot be written" (disk-name disk)))
  (let ((answer (ask disk type sector (list (list address (* 512 count) (= type 0))))))
    (case answer
      (0 count)
      (1 (error "the disk ~A could not ~A its sectors ~D to ~D"
                (disk-name disk) (if (= type 0) "read" "write") sector (+ sector count -1)))
      (t (error "the disk ~A does not know how to ~A: its answer is ~D"
                (disk-name disk) (if (= type 0) "read" "write") answer)))))

;; COUNT sectors from SECTOR on, read into the memory at ADDRESS, which is
;; page frames with room for them. COUNT is returned.
(defun read-sectors (disk sector count address)
  (request disk 0 sector count address))

;; The same sectors, written from that memory. A write that is answered is
;; the device's to keep, and FLUSH is what makes it last.
(defun write-sectors (disk sector count address)
  (request disk 1 sector count address))

;; What was written to the disk is where it lasts: T when the device was
;; asked and has answered, and NIL for a disk that holds nothing back, or
;; cannot be written at all.
(defun flush (disk)
  (when (and (disk-flushes disk) (not (disk-read-only disk)))
    (let ((answer (ask disk 4 0 nil)))
      (unless (= answer 0)
        (error "the disk ~A could not put what it holds where it lasts: its answer is ~D" (disk-name disk) answer))
      ;; A disk of USB may have turned out not to know how, and holds nothing back then.
      (and (disk-flushes disk) t))))

;; Open a virtio block device. Of what such a device can do, the driver
;; asks for bit 5, by which the device says that it cannot be written, and
;; for bit 9, by which it says that it knows the request to flush. Its
;; own registers begin with how many sectors it has, in 64 bits (5.2.4);
;; a sector is 512 bytes there whatever the device is made of. Three
;; buffers make a request, so the queue need not be long.
(defun open-disk (pci)
  (let* ((device (clara.virtio:open-device pci (+ 32 512)))
         (queue (clara.virtio:open-queue device 0 8))
         (disk (make-disk :device device :queue queue
                          :name (clara.pci:location pci)
                          :sectors (+ (clara.virtio:register-32 device 0)
                                      (ash (clara.virtio:register-32 device 4) 32))
                          :read-only (/= 0 (logand (clara.virtio:device-features device) 32))
                          :flushes (/= 0 (logand (clara.virtio:device-features device) 512))
                          :lock (clara:make-lock "disk")
                          :request (clara.unsafe:allocate-memory 1))))
    (when (< (clara.virtio:queue-size queue) 3)
      (error "the virtio device at ~A has a queue of ~D buffers, and a request takes three"
             (disk-name disk) (clara.virtio:queue-size queue)))
    (clara.virtio:start-device device)
    disk))

;;; Disks of USB
;;;
;;; A disk that hangs from a USB controller is an interface of the class 8
;;; of a USB device (Universal Serial Bus Mass Storage Class, Bulk-Only
;;; Transport, revision 1.0; the numbers of chapters below are that
;;; document's), with two endpoints that carry bytes in bulk. It is told
;;; what to do in 31 bytes that go to it (5.1): the letters USBC, a number
;;; of the driver's own, how many bytes are to follow and which way, and a
;;; command of the kind that SCSI disks take, six to sixteen bytes. Then
;;; the bytes go, or come. Then it answers in 13 bytes (5.2): the letters
;;; USBS, the same number, how many of the bytes it did not take or give,
;;; and how it went: 0 for well, 1 for a command that failed, and anything
;;; else for a disk that has lost its place and is asked nothing more.
;;;
;;; The commands are those of SCSI (the block commands, SBC-3, and the
;;; primary commands, SPC-4), which count sectors from 0 and write a number
;;; with its highest byte first: #x28 reads sectors and #x2a writes them,
;;; ten bytes each, with the first sector in four bytes from 2 and how many
;;; in two bytes from 7; #x25 says how many sectors there are and how long
;;; one is; #x12 what the device is; #x1a what its ways are, of which the
;;; third byte says in bit 7 that it cannot be written; #x35 has it put
;;; what it holds where it lasts; #x00 asks whether it is ready; and #x03
;;; why the command before it failed, which a disk has to be asked before
;;; it does anything else. A disk that has just been plugged in fails its
;;; first command to say so, and is asked again.
;;;
;;; Everything that speaks to the device runs in the thread of its
;;; controller (CLARA.USB:IN-TURN), and the thread that made the request
;;; waits there with the disk's lock in its hands, as for a virtio disk.

;; The 31 bytes, the bytes that go with them, and the 13 of the answer:
;; how it went, 0 or 1. LENGTH bytes at MEMORY go to the device, or come
;; from it when IN is true. A device that refuses the bytes still has an
;; answer to give, and one that refuses to give its answer is asked for
;; it once more (5.3.3).
(defun usb-tell (disk command length in memory)
  (let ((frame (disk-request disk))
        (tag (logand (1+ (disk-tag disk)) #xffffffff))
        (at 15))
    (setf (disk-tag disk) tag)
    (dotimes (i 8)
      (setf (clara.unsafe:memory-32 (+ frame (* 4 i))) 0))
    (setf (clara.unsafe:memory-32 frame) #x43425355
          (clara.unsafe:memory-32 (+ frame 4)) tag
          (clara.unsafe:memory-32 (+ frame 8)) length
          (clara.unsafe:memory-8 (+ frame 12)) (if in 128 0)
          (clara.unsafe:memory-8 (+ frame 14)) (length command))
    (dolist (byte command)
      (setf (clara.unsafe:memory-8 (+ frame at)) byte)
      (setq at (1+ at)))
    (unless (eql (clara.usb:carry (disk-out disk) frame 31) 31)
      (error "the disk ~A did not take what it was told to do" (disk-name disk)))
    (when (plusp length)
      (clara.usb:carry (if in (disk-in disk) (disk-out disk)) memory length))
    (let ((came (clara.usb:carry (disk-in disk) (+ frame 64) 13)))
      (when (eq came :refused)
        (setq came (clara.usb:carry (disk-in disk) (+ frame 64) 13)))
      (unless (and (eql came 13) (= (clara.unsafe:memory-32 (+ frame 64)) #x53425355)
                   (= (clara.unsafe:memory-32 (+ frame 68)) tag) (< (clara.unsafe:memory-8 (+ frame 76)) 2))
        (error "the disk ~A gave no answer that is one to what it was told to do" (disk-name disk)))
      (clara.unsafe:memory-8 (+ frame 76)))))

;; A command, and when it fails, why: the disk is asked (#x03, 18 bytes,
;; of which the third says in its lower half what kind of thing went
;; wrong). 6 there is a disk that has something to say first, that it was
;; plugged in or reset, and 2 one that is not ready yet: the command is
;; given again, up to five times, a tenth of a second apart for the
;; second. 0 when it went well in the end, 1 when it did not.
(defun usb-command (disk command length in memory)
  (let ((tries 0))
    (loop
      (when (= (usb-tell disk command length in memory) 0)
        (return 0))
      (let* ((sense (+ (disk-request disk) 512))
             (kind (if (= (usb-tell disk (list 3 0 0 0 18 0) 18 t sense) 0)
                       (logand (clara.unsafe:memory-8 (+ sense 2)) 15)
                       0)))
        (setq tries (1+ tries))
        (unless (and (< tries 5) (or (= kind 6) (= kind 2)))
          (return 1))
        (when (= kind 2)
          (clara:wait-event (clara:make-event) 100))))))

;; A number of two or four bytes with its highest first, as a list of
;; bytes for a command, and read from memory.
(defun high-first (value bytes)
  (let ((list nil))
    (dotimes (i bytes list)
      (setq list (cons (logand (ash value (* -8 i)) 255) list)))))

(defun read-high-first (address)
  (+ (ash (clara.unsafe:memory-8 address) 24) (ash (clara.unsafe:memory-8 (+ address 1)) 16)
     (ash (clara.unsafe:memory-8 (+ address 2)) 8) (clara.unsafe:memory-8 (+ address 3))))

;; A request of a disk of USB, as ASK makes one: what it gives is what a
;; virtio disk's answer would be. Sectors are read and written 128 at a
;; time at the most, which is 64 KiB. A disk that does not know how to put
;; what it holds where it lasts holds nothing back.
(defun usb-ask (disk type sector data)
  (handler-case
      (clara.usb:in-turn
       (clara.usb:interface-device (disk-usb disk))
       (lambda ()
         (let ((clara.usb:*patience* *patience*))
           (cond ((= type 4)
                  (unless (= (usb-command disk (list #x35 0 0 0 0 0 0 0 0 0) 0 nil 0) 0)
                    (setf (disk-flushes disk) nil))
                  0)
                 (t
                  (let ((address (first (car data))) (left (floor (second (car data)) 512)) (answer 0))
                    (loop
                      (when (or (zerop left) (/= answer 0))
                        (return answer))
                      (let ((count (min left 128)))
                        (setq answer (usb-command disk
                                                  (append (list (if (= type 0) #x28 #x2a) 0) (high-first sector 4)
                                                          (list 0) (high-first count 2) (list 0))
                                                  (* 512 count) (= type 0) address)
                              sector (+ sector count)
                              address (+ address (* 512 count))
                              left (- left count))))))))))
    (error (condition)
      (setf (disk-failed disk) t)
      (error "~A" condition))))

;; Open a disk of USB: an interface of the class 8 that takes the commands
;; of SCSI as they are (its subclass is 6) and speaks the way described
;; above (its protocol is #x50). It says what it is, is asked whether it is
;; ready until it is, and says how many sectors it has, of which only 512
;; bytes each are taken here, and whether it can be written.
(defun open-usb (interface)
  (let* ((device (clara.usb:interface-device interface))
         (name (clara.usb:device-place device)))
    (unless (and (= (clara.usb:interface-subclass interface) 6) (= (clara.usb:interface-protocol interface) #x50))
      (error "it is a disk of a kind that has no driver here: its subclass is ~D and its protocol ~D"
             (clara.usb:interface-subclass interface) (clara.usb:interface-protocol interface)))
    (let* ((ends (clara.usb:carry-at interface))
           (disk (make-disk :usb interface :in (first ends) :out (second ends) :name name
                            :lock (clara:make-lock "disk") :request (clara.unsafe:allocate-memory 1) :flushes t))
           (answer (+ (disk-request disk) 512)))
      (let ((clara.usb:*patience* *patience*))
        (unless (= (usb-command disk (list #x12 0 0 0 36 0) 36 t answer) 0)
          (error "it does not say what it is"))
        (unless (zerop (logand (clara.unsafe:memory-8 answer) 31))
          (error "it is no disk: the kind that it says it is is ~D" (logand (clara.unsafe:memory-8 answer) 31)))
        (unless (= (usb-command disk (list 0 0 0 0 0 0) 0 nil 0) 0)
          (error "it is not ready: there may be nothing in it"))
        (unless (= (usb-command disk (list #x25 0 0 0 0 0 0 0 0 0) 8 t answer) 0)
          (error "it does not say how many sectors it has"))
        (let ((last (read-high-first answer)) (bytes (read-high-first (+ answer 4))))
          (unless (= bytes 512)
            (error "its sectors have ~D bytes, and a sector here has 512" bytes))
          (when (= last #xffffffff)
            (error "it has more sectors than four bytes count, which is as far as the commands here reach"))
          (setf (disk-sectors disk) (1+ last)))
        ;; A disk that does not say what its ways are can be written, for all that is known.
        (when (= (usb-command disk (list #x1a 0 #x3f 0 192 0) 192 t answer) 0)
          (setf (disk-read-only disk) (/= 0 (logand (clara.unsafe:memory-8 (+ answer 2)) 128)))))
      disk)))

;; A USB device has arrived: each of its interfaces of the class 8 becomes
;; a disk. This is called in the thread of the device's controller, or by
;; START, which by then is another thread than that one: so the disk is
;; opened in its controller's turn. When SAID is true whoever takes disks
;; is told: START finds the volumes itself.
(defun usb-found (device said)
  (dolist (interface (clara.usb:device-interfaces device))
    (when (= (clara.usb:interface-class interface) 8)
      (handler-case
          (let ((disk (clara.usb:in-turn device (lambda () (open-usb interface)))))
            (setq *disks* (append *disks* (list disk)))
            (describe-disk disk)
            (when (and said *arrival*)
              (funcall *arrival* disk)))
        (error (condition)
          (format t "disk: ~A did not start: ~A~%" (clara.usb:device-place device) condition))))))

(defun usb-arrived (device)
  (usb-found device t))

;; A disk of USB is no more, and whoever takes disks is told. What is
;; asked of it from then on is an error.
(defun lose (disk)
  (setf (disk-gone disk) t)
  (setq *disks* (remove-if (lambda (other) (eq other disk)) *disks*))
  (format t "disk: ~A has been taken away~%" (disk-name disk))
  (when *departure*
    (funcall *departure* disk)))

;; A USB device was taken away, and its disks with it.
(defun usb-departed (device)
  (dolist (disk *disks*)
    (when (and (disk-usb disk) (eq (clara.usb:interface-device (disk-usb disk)) device))
      (lose disk))))

;; A disk of USB is opened again, at the device that hangs where it hung:
;; it is the disk that it was from then on, with the ways of that device,
;; when it has as many sectors as it had. T then, and NIL when it is not
;; the disk any more, or did not start.
(defun reopen (disk device)
  (let ((interface (find-if (lambda (interface) (= (clara.usb:interface-class interface) 8))
                            (clara.usb:device-interfaces device))))
    (when interface
      (handler-case
          (let ((new (clara.usb:in-turn device (lambda () (open-usb interface)))))
            (cond ((= (disk-sectors new) (disk-sectors disk))
                   (clara:with-lock-held ((disk-lock disk))
                     (clara.unsafe:free-memory (disk-request disk) 1)
                     (setf (disk-usb disk) (disk-usb new)
                           (disk-in disk) (disk-in new)
                           (disk-out disk) (disk-out new)
                           (disk-tag disk) (disk-tag new)
                           (disk-request disk) (disk-request new)
                           (disk-read-only disk) (disk-read-only new)
                           (disk-flushes disk) (disk-flushes new)
                           (disk-failed disk) nil))
                   (describe-disk disk)
                   t)
                  (t
                   (clara.unsafe:free-memory (disk-request new) 1)
                   nil)))
        (error (condition)
          (format t "disk: ~A did not start: ~A~%" (clara.usb:device-place device) condition)
          nil)))))

;; The USB controllers have had another start, one that was typed at the
;; prompt (CLARA.INPUT:START, issue #349): the disks of USB hang from
;; controllers that are no longer at work. Each is opened again at the
;; device that hangs where it hung, and stays the disk that it was, with
;; its volumes. One that is not there any more is taken away, and a disk
;; that was not there before arrives. CLARA.USB:START calls this when it
;; is done (CLARA.USB:*AFTER-START*). At a start of the machine the
;; controllers start before the disks, and START finds the disks of USB
;; itself, so nothing is done here until START has been in this start of
;; the machine. It says so by the list of the devices of the PCI bus that
;; it found the disks among, which every start of the machine makes anew:
;; a world that was saved holds the list of the start that saved it.
(defun usb-again ()
  (when (and *bus* (eq *bus* (clara.pci:devices)))
    (let ((kept nil))
      (dolist (disk *disks*)
        (when (disk-usb disk)
          (let ((device (find-if (lambda (device) (string= (clara.usb:device-place device) (disk-name disk)))
                                 (clara.usb:devices))))
            (if (and device (reopen disk device))
                (setq kept (cons device kept))
                (lose disk)))))
      (dolist (device (clara.usb:devices))
        (unless (member device kept)
          (usb-found device t))))))

(defun describe-disk (disk)
  (format t "disk: ~A has ~D sectors of 512 bytes, ~D MiB~A~%"
          (disk-name disk) (disk-sectors disk) (floor (disk-sectors disk) 2048)
          (if (disk-read-only disk) ", and cannot be written" "")))

;; Find the disks among the PCI devices, and then the ones that hang from
;; the USB controllers, which have been started by now, and say what each
;; is. One that does not start is said, and left alone. From here on a
;; disk of USB that is plugged in is found as it arrives, and the disks of
;; USB are found again after a start of the USB controllers that is typed
;; at the prompt (USB-AGAIN).
(defun start ()
  (setq *disks* nil
        *bus* (clara.pci:devices))
  (dolist (pci (clara.pci:devices))
    (when (eql (clara.virtio:device-type pci) 2)
      (handler-case
          (let ((disk (open-disk pci)))
            (setq *disks* (append *disks* (list disk)))
            (describe-disk disk))
        (error (condition)
          (format t "disk: ~A did not start: ~A~%" (clara.pci:location pci) condition)))))
  (clara.usb:take-devices :disk #'usb-arrived #'usb-departed t)
  (unless (member 'usb-again clara.usb:*after-start*)
    (setq clara.usb:*after-start* (append clara.usb:*after-start* (list 'usb-again))))
  (dolist (device (clara.usb:devices))
    (usb-found device nil))
  (when (null *disks*)
    (format t "disk: no disk that has a driver here: the files are the ones that were read as the machine started~%"))
  *disks*)
