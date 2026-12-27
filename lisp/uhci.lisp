;;;; uhci.lisp: USB controllers of the kind UHCI
;;;;
;;;; The oldest kind of USB controller that a PC has (Universal Host
;;;; Controller Interface design guide, revision 1.1, Intel 1996; the
;;;; numbers of chapters below are that document's), for devices of the two
;;;; slower kinds. A machine that UTM emulates as x86_64 has three of them
;;;; beside a controller of the kind EHCI (lisp/ehci.lisp), which hands them
;;;; the devices that are too slow for it. Its registers are I/O ports, so
;;;; it is a controller of the machines that have those.
;;;;
;;;; Such a controller does little by itself. A thousand times a second it
;;;; begins a frame: it takes the next of the 1024 addresses in a list in
;;;; memory, and goes through what it finds there. That is queues, one
;;;; leading to the next, and hanging from a queue a row of packets, each
;;;; 32 bytes that say whom the packet is for, which way it goes, where its
;;;; bytes are, and, once the controller is done with it, how it went
;;;; (3.2). Every frame here begins at the same queue, which is empty and
;;;; stays; behind it follow the queues of the endpoints that are spoken
;;;; to, one for each, in the order in which they were opened.
;;;;
;;;; So this file knows nothing of devices and requests. It opens a way to
;;;; an endpoint (a pipe: a queue, and room for packets), is handed the
;;;; packets that are to go there (SUBMIT), and says how they went when it
;;;; is asked (OUTCOME). lisp/usb.lisp is what knows what the packets mean,
;;;; and its thread is the only one that calls anything here once the
;;;; controller is open.
;;;;
;;;; The controller would raise an interrupt line when a packet is done.
;;;; This system takes interrupts that are messages and no others, so the
;;;; controller's interrupts stay switched off and it is looked at.
;;;;
;;;; Every address that it is given has 32 bits: memory that lies higher is
;;;; refused.

(defpackage "CLARA.UHCI"
  (:use "COMMON-LISP")
  (:export "OPEN-CONTROLLER" "PORTS" "FRAME" "PORT-LOOK" "PORT-RESET" "PORT-OFF" "PORT-BACK" "SHARED-PORT"
           "OPEN-PIPE" "CLOSE-PIPE" "SUBMIT" "OUTCOME" "CANCEL" "RESET-TOGGLE"))
(in-package "CLARA.UHCI")

(defvar *patience* 1000)    ; how many milliseconds the controller may take over what it is asked
(defvar *hold* 50)          ; how many a reset is held for (7.1.7.5 of the USB specification),
(defvar *rest* 10)          ; and how many a device is given to come round after it

(defstruct host
  pci name
  base            ; the first of its I/O ports
  ports           ; how many ports it has
  frames          ; a page frame: the list of frames, 1024 addresses
  head            ; a page frame that begins with the queue at which every frame begins, and which stays empty
  pipes           ; the ways that are open, in the order in which their queues follow that one
  quiet)          ; an event that nothing signals: to wait a while

(defstruct pipe
  address endpoint
  kind            ; 0 for requests, 2 for bytes in bulk, 3 for reports
  slow            ; the device is of the slow kind
  most            ; how many bytes a packet has at the most
  memory          ; a page frame: its queue, and from 32 on 127 packets of 32 bytes
  (toggle 0)      ; which of the two marks the next packet of bytes has
  busy            ; packets are under way,
  packets         ; the ones that have not been looked at yet: (address bytes counted way) each, in order
  (count 0)       ; how many bytes went or came with the ones that have,
  short)          ; and whether fewer came than there was room for

(defun ports (host)
  (host-ports host))

(defun r16 (host offset)
  (clara.unsafe:port-16 (+ (host-base host) offset)))

(defun w16 (host offset value)
  (setf (clara.unsafe:port-16 (+ (host-base host) offset)) value))

(defun m32 (address)
  (clara.unsafe:memory-32 address))

(defun set-m32 (address value)
  (setf (clara.unsafe:memory-32 address) value))

(defsetf m32 set-m32)

(defun pause (host milliseconds)
  (clara:wait-event (host-quiet host) milliseconds))

;; Wait until TEST is true, looking every hundredth of a second: T, or an
;; error that says in the words of WHAT what the controller did not do.
(defun settle (host what test)
  (let ((waited 0))
    (loop
      (when (funcall test)
        (return t))
      (when (>= waited *patience*)
        (error "the USB controller ~A ~A in ~D milliseconds" (host-name host) what waited))
      (pause host 10)
      (setq waited (+ waited 10)))))

;; A page frame whose address the controller can be given.
(defun low-memory (host)
  (let ((memory (clara.unsafe:allocate-memory 1)))
    (when (>= memory #xfffff000)
      (clara.unsafe:free-memory memory 1)
      (error "the USB controller ~A takes addresses of 32 bits, and the memory that is to be had lies above them"
             (host-name host)))
    memory))

;; The frame that the controller is at: it counts them, a thousand to the
;; second (the register at 6), and 1024 of them are counted here.
(defun frame (host)
  (logand (r16 host 6) 1023))

;; Give the controller time to be out of a queue that no longer hangs
;; where it did: two frames, by its own count, or a hundredth of a second
;; when it does not count.
(defun leave (host)
  (let ((began (frame host)) (looks 0))
    (loop
      (when (>= (logand (- (frame host) began) 1023) 2)
        (return))
      (setq looks (1+ looks))
      (when (> looks 2000)
        (pause host 10)
        (return)))))

;;; The controller
;;;
;;; Its registers (2.1): a command at 0, whose bit 0 runs it, bit 1 resets
;;; it, bit 2 resets every device at its ports, bit 6 says that somebody
;;; has set it up and bit 7 lets a packet have 64 bytes; its status at 2,
;;; where bit 5 says that it stands still; at 4 which interrupts it raises;
;;; at 6 the frame it is at; at 8 where the list of frames is; and from
;;; #x10 on a register of 16 bits for every port, whose bit 7 is always 1,
;;; which is how the ports are counted. In its configuration space the
;;; word at #xc0 is for a firmware that passes a USB keyboard off as an
;;; older kind: #x8f00 takes that away.

;; Open a controller: taken from the firmware, reset, given its list of
;; frames, every one of which leads to the one queue, and started, with
;; its interrupts off.
(defun open-controller (pci)
  (multiple-value-bind (base kind) (clara.pci:base-address pci 4)
    (unless (eq kind :ports)
      (error "the PCI device ~A has no registers at I/O ports behind its base address register 4"
             (clara.pci:location pci)))
    (let ((host (make-host :pci pci :name (clara.pci:location pci) :base base :quiet (clara:make-event "uhci"))))
      ;; The device answers at its I/O ports and may read and write memory by itself: bits 0 and 2.
      (setf (clara.pci:config-16 pci 4) (logior (clara.pci:config-16 pci 4) 5))
      (setf (clara.pci:config-16 pci #xc0) #x8f00)
      (w16 host 0 4)
      (pause host *hold*)
      (w16 host 0 0)
      (pause host *rest*)
      (w16 host 0 2)
      (settle host "did not come out of its reset" (lambda () (zerop (logand (r16 host 0) 2))))
      (w16 host 4 0)
      (setf (host-frames host) (low-memory host)
            (host-head host) (low-memory host))
      (let ((head (host-head host)))
        (setf (m32 head) 1
              (m32 (+ head 4)) 1)
        (dotimes (i 1024)
          (setf (m32 (+ (host-frames host) (* 4 i))) (logior head 2))))
      (w16 host 6 0)
      (setf (clara.unsafe:port-32 (+ base 8)) (host-frames host))
      (let ((ports 0))
        (loop
          (let ((status (r16 host (+ #x10 (* 2 ports)))))
            (when (or (= ports 8) (zerop (logand status 128)) (= status #xffff))
              (return)))
          (setq ports (1+ ports)))
        (setf (host-ports host) ports))
      (w16 host 0 #xc1)
      (settle host "did not start" (lambda () (zerop (logand (r16 host 2) 32))))
      host)))

;;; Ports
;;;
;;; A port's register (2.1.7) says in bit 0 whether something hangs from
;;; it and in bit 1 that this has changed, in bit 2 whether the port is
;;; switched through and in bit 3 that this has changed, and in bit 8
;;; whether the device is of the slow kind. Bit 9 resets the port for as
;;; long as it is set. The two bits that say that something changed are
;;; taken back by writing them, so a register is written back as it was
;;; read to take both back, and without them to leave them.

(defun port-register (port)
  (+ #x10 (* 2 (1- port))))

;; Whether something hangs from a port, and whether the port says that it
;; was plugged anew. What has changed there is taken back. The write
;; takes back only the bits that were on at the read, but a change bit
;; holds one change of its kind. When a second change of the same kind
;; comes before the read, the read shows only the state after both, and
;; the system does not see the state between them. When it comes after
;; the read, the write takes it back with the first: the next look shows
;; the state after it, but not as fresh. The port gives no way to tell
;; (issue #717).
(defun port-look (host port)
  (let ((status (r16 host (port-register port))))
    (when (/= 0 (logand status 10))
      (w16 host (port-register port) status))
    (values (/= 0 (logand status 1)) (/= 0 (logand status 2)))))

;; Reset a port, for a twentieth of a second, and switch it through, which the controller does not do
;; by itself: how fast the device is, 1 for full and 2 for slow, or NIL
;; when nothing hangs there any more.
(defun port-reset (host port)
  (let ((register (port-register port)) (tries 0))
    (w16 host register #x200)
    (pause host *hold*)
    (w16 host register 0)
    (pause host *rest*)
    (loop
      (let ((status (r16 host register)))
        (when (zerop (logand status 1))
          (return nil))
        (when (/= 0 (logand status 4))
          (return (if (zerop (logand status #x100)) 1 2)))
        (when (= tries 10)
          (error "the port did not come up when it was reset"))
        ;; What has changed at the port is left for PORT-LOOK to take back.
        (w16 host register (logior (logand status #xfff5) 4))
        (pause host *rest*)
        (setq tries (1+ tries))))))

;; Switch a port off, so that what hangs from it answers nothing: for a
;; device that did not start. What has changed there is left to be seen.
(defun port-off (host port)
  (w16 host (port-register port) (logand (r16 host (port-register port)) #xfff1)))

;; A controller of this kind hands no port on to another, and has no
;; controllers beside it: the two functions of lisp/ehci.lisp that take a
;; port back and say which port it is do nothing here.
(defun port-back (host port)
  (declare (ignore host port))
  nil)

(defun shared-port (host index port)
  (declare (ignore host index port))
  nil)

;;; Ways to endpoints
;;;
;;; A queue (3.3) is two addresses: the queue after it, and the first
;;; packet that hangs from it. An address there has bit 0 when it leads
;;; nowhere and bit 1 when it leads to a queue. A packet (3.2) is four
;;; words: the packet after it, with bit 2 for a controller that is to go
;;; on to that one at once; how it went, which the controller writes:
;;; bit 23 while the packet is still to go, bit 22 when the device
;;; refused, bits 17 to 21 for what else can go wrong, and in the lowest
;;; eleven bits how many bytes went, less one; whom it is for: which way
;;; it goes in the lowest byte (#x2d the eight bytes of a request, #x69
;;; bytes that come, #xe1 bytes that go), the device's address from bit 8,
;;; the endpoint from bit 15, the mark of the packet in bit 19 and its
;;; length, less one, from bit 21; and where its bytes are.

;; Open a way to an endpoint: KIND is 0 for requests, 2 for bytes in bulk
;; and 3 for reports, SPEED 2 for a device of the slow kind, and MOST how
;; many bytes a packet has. Its queue hangs behind the last one.
(defun open-pipe (host address endpoint kind speed most)
  (let* ((memory (low-memory host))
         (pipe (make-pipe :address address :endpoint endpoint :kind kind :slow (= speed 2) :most (max 1 most)
                          :memory memory))
         (before (host-head host)))
    (dolist (other (host-pipes host))
      (setq before (pipe-memory other)))
    (setf (m32 memory) 1
          (m32 (+ memory 4)) 1)
    (setf (m32 before) (logior memory 2))
    (setf (host-pipes host) (append (host-pipes host) (list pipe)))
    pipe))

;; Close a way: the queue before it leads to the one after it, the
;; controller is given time to be out of it, and its memory is given back.
(defun close-pipe (host pipe)
  (let ((before (host-head host)) (found nil))
    (dolist (other (host-pipes host))
      (cond ((eq other pipe)
             (setq found t)
             (return))
            (t
             (setq before (pipe-memory other)))))
    (when found
      (setf (m32 before) (m32 (pipe-memory pipe)))
      (setf (host-pipes host) (remove-if (lambda (other) (eq other pipe)) (host-pipes host)))
      (leave host)
      (clara.unsafe:free-memory (pipe-memory pipe) 1))
    nil))

;; After a device has been told that an endpoint may go on, both begin
;; again with the first mark.
(defun reset-toggle (host pipe)
  (declare (ignore host))
  (setf (pipe-toggle pipe) 0))

;; Hand the controller what is to go by a way. STAGES is a list of (way
;; address bytes): :SETUP for the eight bytes of a request, :IN for bytes
;; that are to come and :OUT for bytes that go, at an address of the
;; machine's memory. Each is cut into packets of the endpoint's size, and
;; one of no bytes is a packet too. The packets of a request are marked as
;; a request's are: the eight bytes with the first mark, the bytes after
;; them from the second on, and the last packet with the second. Any
;; others go on from the mark where the last ones stopped. A packet of
;; bytes that are to come says that the queue is to stop when fewer came
;; (bit 29).
(defun submit (host pipe stages)
  (let ((memory (pipe-memory pipe)) (packets nil) (count 0) (toggle (pipe-toggle pipe)))
    (when (pipe-busy pipe)
      (error "the USB controller ~A is handed packets for an endpoint that has some under way" (host-name host)))
    (dolist (stage stages)
      (let ((way (first stage)) (address (second stage)) (bytes (third stage)) (done 0))
        (when (= (pipe-kind pipe) 0)
          (setq toggle (if (eq way :setup) 0 1)))
        (when (> (+ address bytes) #x100000000)
          (error "the USB controller ~A takes addresses of 32 bits, and was given memory above them" (host-name host)))
        (loop
          (let ((piece (min (pipe-most pipe) (- bytes done)))
                (packet (+ memory 32 (* 32 count))))
            (when (>= count 127)
              (error "the USB controller ~A was handed more than 127 packets at once, which is what a way holds here"
                     (host-name host)))
            (setf (m32 (+ packet 4)) (logior (ash 1 23) (ash 3 27) (if (pipe-slow pipe) (ash 1 26) 0)
                                             (if (eq way :in) (ash 1 29) 0))
                  (m32 (+ packet 8)) (logior (case way (:setup #x2d) (:in #x69) (t #xe1))
                                             (ash (pipe-address pipe) 8) (ash (pipe-endpoint pipe) 15)
                                             (ash toggle 19) (ash (logand (1- piece) #x7ff) 21))
                  (m32 (+ packet 12)) (+ address done))
            (setq packets (cons (list packet piece (not (eq way :setup)) way) packets)
                  count (1+ count)
                  done (+ done piece)
                  toggle (- 1 toggle))
            (when (>= done bytes)
              (return))))))
    (setq packets (reverse packets))
    (let ((rest packets))
      (loop
        (when (null rest)
          (return))
        (setf (m32 (first (car rest))) (if (cdr rest) (logior (first (car (cdr rest))) 4) 1))
        (setq rest (cdr rest))))
    (setf (pipe-packets pipe) packets
          (pipe-busy pipe) t
          (pipe-count pipe) 0
          (pipe-short pipe) nil)
    ;; The queue leads to the first of them: from here on they are the controller's.
    (when packets
      (setf (m32 (+ memory 4)) (first (car packets))))
    nil))

(defun finish (pipe code)
  (let ((count (pipe-count pipe)))
    (setf (pipe-packets pipe) nil
          (pipe-busy pipe) nil
          (pipe-count pipe) 0
          (pipe-short pipe) nil)
    (cons code count)))

;; How what was handed over went: NIL while packets are still to go, and
;; then (code . count), once: 1 when all went well, 13 when fewer bytes
;; came than there was room for, 6 when the device refused and 4 when it
;; did not answer as a device should; and how many bytes went or came,
;; those of a request's first eight not counted. The packets are looked at
;; in their order. Where fewer bytes came, the bytes are over: the queue
;; stands still at that packet, and is led on to the last one of a
;; request, which is still to go, and past any other. A queue also stands
;; still at a packet that went wrong, and is emptied.
(defun outcome (host pipe)
  (declare (ignore host))
  (loop
    (let ((packet (car (pipe-packets pipe))))
      (when (null packet)
        (return (and (pipe-busy pipe) (finish pipe (if (pipe-short pipe) 13 1)))))
      (let ((status (m32 (+ (first packet) 4))))
        (when (/= 0 (logand status #x800000))
          (return nil))
        (when (/= 0 (logand status #x7e0000))
          (setf (m32 (+ (pipe-memory pipe) 4)) 1)
          (return (finish pipe (if (/= 0 (logand status #x400000)) 6 4))))
        (let ((came (logand (1+ status) #x7ff)))
          (when (third packet)
            (setf (pipe-count pipe) (+ (pipe-count pipe) came))
            (setf (pipe-toggle pipe) (- 1 (pipe-toggle pipe))))
          (cond ((and (< came (second packet)) (eq (fourth packet) :in))
                 (let ((rest (cdr (pipe-packets pipe))))
                   (loop
                     (when (or (null rest) (not (eq (fourth (car rest)) :in)))
                       (return))
                     (setq rest (cdr rest)))
                   (setf (pipe-short pipe) t
                         (pipe-packets pipe) rest)
                   (setf (m32 (+ (pipe-memory pipe) 4)) (if rest (first (car rest)) 1))))
                (t
                 (setf (pipe-packets pipe) (cdr (pipe-packets pipe))))))))))

;; Take back what was handed over and has not gone: the queue is emptied,
;; the controller is given time to be out of it, and the packets that did
;; go meanwhile still count for the marks.
(defun cancel (host pipe)
  (when (pipe-busy pipe)
    (setf (m32 (+ (pipe-memory pipe) 4)) 1)
    (leave host)
    (dolist (packet (pipe-packets pipe))
      (when (and (third packet) (zerop (logand (m32 (+ (first packet) 4)) #xfe0000)))
        (setf (pipe-toggle pipe) (- 1 (pipe-toggle pipe)))))
    (finish pipe 0))
  nil)
