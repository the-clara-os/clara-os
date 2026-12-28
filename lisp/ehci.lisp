;;;; ehci.lisp: USB controllers of the kind EHCI
;;;;
;;;; The kind of USB controller that came with USB 2 (Enhanced Host
;;;; Controller Interface Specification for Universal Serial Bus, revision
;;;; 1.0, Intel 2002; the numbers of chapters below are that document's),
;;;; for devices of the fast kind, and what a machine has that UTM emulates
;;;; as x86_64. A device of the two slower kinds is none of its business:
;;;; a machine with such a controller has others beside it for those
;;;; (lisp/uhci.lisp), which share its ports, and a port at which a slow
;;;; device turns out to hang is handed on to them.
;;;;
;;;; It keeps two lists in memory. One is 1024 addresses, a frame each, a
;;;; thousand frames to the second, for what is to be done at a time: the
;;;; reports of a keyboard are asked for there. The other is a ring of
;;;; queues that it goes round whenever it has nothing else to do, for
;;;; requests and for bytes in bulk. A queue (3.6) is an endpoint: whom it
;;;; is for, and in it a copy of the packet that the controller is at. The
;;;; packets themselves (3.5) hang from it in a row, each with which way it
;;;; goes, where its bytes are, how many, and, once the controller is done
;;;; with it, how it went. A packet here is as many bytes as go one way in
;;;; a row, up to five pages: the controller cuts them into what goes over
;;;; the wire by itself.
;;;;
;;;; So this file knows nothing of devices and requests. It opens a way to
;;;; an endpoint (a pipe: a queue, and room for packets), is handed what is
;;;; to go there (SUBMIT), and says how it went when it is asked (OUTCOME).
;;;; lisp/usb.lisp is what knows what the bytes mean, and its thread is the
;;;; only one that calls anything here once the controller is open. The
;;;; functions are the ones that lisp/uhci.lisp has, by the same names.
;;;;
;;;; The controller would raise an interrupt line when a packet is done.
;;;; This system takes interrupts that are messages and no others, so the
;;;; controller's interrupts stay switched off and it is looked at.
;;;;
;;;; Every address that it is given has 32 bits: memory that lies higher is
;;;; refused.

(defpackage "CLARA.EHCI"
  (:use "COMMON-LISP")
  (:export "OPEN-CONTROLLER" "PORTS" "FRAME" "PORT-LOOK" "PORT-RESET" "PORT-OFF" "PORT-BACK" "SHARED-PORT"
           "OPEN-PIPE" "CLOSE-PIPE" "SUBMIT" "OUTCOME" "CANCEL" "RESET-TOGGLE"))
(in-package "CLARA.EHCI")

(defvar *patience* 1000)    ; how many milliseconds the controller may take over what it is asked
(defvar *hold* 50)          ; how many a port is held in its reset (7.1.7.5 of the USB specification),
(defvar *rest* 10)          ; how many a device is given to come round after it,
(defvar *power* 100)        ; and how many what hangs from a port has to be there once the port has power (7.1.7.3)

(defstruct host
  pci name
  base            ; the address of the registers that it is run by
  ports           ; how many ports it has,
  beside          ; and whether there are controllers beside it for the slower devices:
  per             ;   how many of its ports each of them has,
  routes          ;   and which of them has which port, when it says so itself, 4 bits a port, or NIL
  frames          ; a page frame: the list of frames, 1024 addresses
  head            ; a page frame that begins with the queue at which the ring of queues begins and ends
  pipes           ; the ways that are open for requests and bytes in bulk, in the order of the ring after that queue,
  timed           ; and the ones for reports, in the order in which every frame leads through them
  quiet)          ; an event that nothing signals: to wait a while

(defstruct pipe
  address endpoint
  kind            ; 0 for requests, 2 for bytes in bulk, 3 for reports
  memory          ; a page frame: its queue, and from 128 on 62 packets of 64 bytes
  busy            ; packets are under way,
  packets         ; the ones that have not been looked at yet: (address bytes counted way) each, in order
  (count 0)       ; how many bytes went or came with the ones that have,
  short)          ; and whether fewer came than there was room for

(defun ports (host)
  (host-ports host))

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

;; The frame that the controller is at: it counts eighths of them (the
;; register at #xc), and 1024 frames are counted here.
(defun frame (host)
  (logand (ash (m32 (+ (host-base host) #xc)) -3) 1023))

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
;;; Its registers begin with what it is (2.2): how long that part is, in
;;; the first byte; at 4 how many ports it has, in the lowest four bits,
;;; whether the power of a port is switched, in bit 4, whether it has a
;;; list of which port is whose, in bit 7, how many ports each controller
;;; beside it has, in bits 8 to 11, and how many controllers are beside
;;; it, in bits 12 to 15; at 8 whether it takes addresses of 64 bits, in
;;; bit 0, and in bits 8 to 15 where in the device's configuration space
;;; the firmware and the system say which of them has the controller; and
;;; at #xc that list, four bits for each port, the number of the
;;; controller beside it that has the port. After that part come the
;;; registers that it is run by (2.3): a command at 0, whose bit 0 runs
;;; it, bit 1 resets it, bits 4 and 5 switch the two lists on and bit 6 asks it to say when it
;;; is out of a queue that was taken off the ring; its status at 4, where
;;; bit 5 is the answer to that and bit 12 says that it stands still; at 8
;;; which interrupts it raises; at #xc the frame it is at; at #x10 the
;;; upper half of every address; at #x14 and #x18 where the two lists are;
;;; at #x40 a bit that gives it the ports which it shares; and from #x44
;;; on a register for every port.

;; Open a controller: taken from the firmware, stopped, reset, given its
;; two lists, and started, with its interrupts off. The ring of queues
;; begins as one queue that leads to itself, says that it is the first
;; (bit 15), and stands still (bit 6 of what it holds), so that nothing is
;; ever taken from it; the frames lead nowhere. Then the ports that it
;; shares are its own, and have power.
(defun open-controller (pci)
  (clara.pci:enable pci)
  (let* ((what (clara.pci:map-registers pci 0 0 #x20))
         (structure (m32 (+ what 4)))
         (more (m32 (+ what 8)))
         (ports (logand structure 15))
         (base (clara.pci:map-registers pci 0 (logand (m32 what) 255) (+ #x44 (* 4 ports))))
         (host (make-host :pci pci :name (clara.pci:location pci) :base base :ports ports
                          :beside (/= 0 (logand structure #xf000)) :per (logand (ash structure -8) 15)
                          :routes (if (/= 0 (logand structure 128))
                                      (+ (m32 (+ what 12)) (ash (m32 (+ what 16)) 32)))
                          :quiet (clara:make-event "ehci")))
         (shared (logand (ash more -8) 255)))
    ;; The system says that the controller is its own (bit 24), and the firmware lets go (bit 16), or does not.
    (when (and (>= shared #x40) (= (clara.pci:config-8 pci shared) 1))
      (setf (clara.pci:config-8 pci (+ shared 3)) 1)
      (handler-case (settle host "was not let go of by the firmware"
                            (lambda () (zerop (logand (clara.pci:config-8 pci (+ shared 2)) 1))))
        (error () nil))
      (setf (clara.pci:config-32 pci (+ shared 4)) 0))
    (setf (m32 base) (logand (m32 base) #xfffffffe))
    (settle host "did not stop" (lambda () (/= 0 (logand (m32 (+ base 4)) #x1000))))
    (setf (m32 base) 2)
    (settle host "did not come out of its reset" (lambda () (zerop (logand (m32 base) 2))))
    (when (/= 0 (logand more 1))
      (setf (m32 (+ base #x10)) 0))
    (setf (m32 (+ base 8)) 0)
    (setf (host-frames host) (low-memory host)
          (host-head host) (low-memory host))
    (let ((head (host-head host)) (frames (host-frames host)))
      (setf (m32 head) (logior head 2)
            (m32 (+ head 4)) (ash 1 15)
            (m32 (+ head 8)) (ash 1 30)
            (m32 (+ head 16)) 1
            (m32 (+ head 20)) 1
            (m32 (+ head 24)) 64)
      (dotimes (i 1024)
        (setf (m32 (+ frames (* 4 i))) 1))
      (setf (m32 (+ base #x14)) frames
            (m32 (+ base #x18)) head))
    (setf (m32 base) #x00080031)
    (settle host "did not start" (lambda () (zerop (logand (m32 (+ base 4)) #x1000))))
    (setf (m32 (+ base #x40)) 1)
    (when (/= 0 (logand structure 16))
      (dotimes (i ports)
        (let ((register (+ base #x44 (* 4 i))))
          (setf (m32 register) (logior (logand (m32 register) #xffffffd5) #x1000)))))
    (pause host *power*)
    host))

;;; Ports
;;;
;;; A port's register (2.3.9) says in bit 0 whether something hangs from
;;; it and in bit 1 that this has changed, in bit 2 whether the port is
;;; switched through, which the controller does by itself when a reset
;;; ends at a device of the fast kind, and in bit 13 that the port is not
;;; this controller's but one's beside it. Bit 8 resets the port for as
;;; long as it is set, and bit 12 is its power. Bits 1, 3 and 5 each say
;;; that something changed, and are taken back by writing them: a register
;;; is written back as it was read to take them back, and without them to
;;; leave them.

(defun port-register (host port)
  (+ (host-base host) #x44 (* 4 (1- port))))

;; Whether something hangs from a port, and whether the port says that it
;; was plugged anew. What has changed there is taken back. A port that
;; was handed on has nothing for this controller. The write takes back
;; only the bits that were on at the read, but a change bit holds one
;; change of its kind. When a second change of the same kind comes before
;; the read, the read shows only the state after both, and the system
;; does not see the state between them. When it comes after the read, the
;; write takes it back with the first: the next look shows the state
;; after it, but not as fresh. The port gives no way to tell (issue #717).
(defun port-look (host port)
  (let* ((register (port-register host port)) (status (m32 register)))
    (when (/= 0 (logand status #x2a))
      (setf (m32 register) status))
    (if (/= 0 (logand status #x2000))
        (values nil nil)
        (values (/= 0 (logand status 1)) (/= 0 (logand status 2))))))

;; Reset a port, for a twentieth of a second: 3, for a device of the fast kind, when the port is
;; switched through afterwards. When it is not, the device is of a slower
;; kind, and the port is handed on to the controller beside this one
;; (4.2): NIL, as when nothing hangs there any more.
(defun port-reset (host port)
  (let ((register (port-register host port)))
    (setf (m32 register) (logior (logand (m32 register) #xffffffd1) #x100))
    (pause host *hold*)
    (setf (m32 register) (logand (m32 register) #xfffffed5))
    (settle host "did not end the reset of a port" (lambda () (zerop (logand (m32 register) #x100))))
    (pause host *rest*)
    (let ((status (m32 register)))
      (cond ((zerop (logand status 1))
             nil)
            ((/= 0 (logand status 4))
             3)
            ((host-beside host)
             (setf (m32 register) (logior (logand status #xffffffd5) #x2000))
             nil)
            (t
             (error "a device of the slower kinds at a controller of the kind EHCI that has none beside it for those"))))))

;; Switch a port off, so that what hangs from it answers nothing: for a
;; device that did not start. What has changed there is left to be seen.
(defun port-off (host port)
  (let ((register (port-register host port)))
    (setf (m32 register) (logand (m32 register) #xffffffd1))))

;; Take a port back that was handed on, once the controller beside this
;; one says that the device there is gone: the port is this controller's
;; again, and a device of the fast kind that is plugged in there next is
;; found here (4.2.2). A real controller leaves that to its driver, and
;; QEMU's takes the port back by itself, so mostly there is nothing to
;; do. T when the port was taken back here.
(defun port-back (host port)
  (let* ((register (port-register host port)) (status (m32 register)))
    (when (/= 0 (logand status #x2000))
      (setf (m32 register) (logand status #xffffdfd5))
      t)))

;; The port of this controller that is the port PORT of the controller
;; beside it with the number INDEX, counted from 0 in the order of their
;; functions on the PCI bus (2.2.3): by the list that says whose each port
;; is, when the controller has one, and otherwise so many ports to each
;; in turn, the first ones to the first. NIL when no port is that one.
(defun shared-port (host index port)
  (let ((routes (host-routes host)) (seen 0))
    (cond (routes
           (dotimes (i (host-ports host) nil)
             (when (= (logand (ash routes (* -4 i)) 15) index)
               (setq seen (1+ seen))
               (when (= seen port)
                 (return (1+ i))))))
          ((and (host-beside host) (<= 1 port (host-per host)) (<= (+ (* index (host-per host)) port) (host-ports host)))
           (+ (* index (host-per host)) port)))))

;;; Ways to endpoints
;;;
;;; A queue (3.6) begins with the queue after it, an address with bit 0
;;; when it leads nowhere and 2 added when it leads to a queue. Its second
;;; word is whom it is for: the device's address, the endpoint from bit 8,
;;; how fast the device is from bit 12 (2 for the fast kind), in bit 14
;;; whether the mark of a packet is taken from the packet, as a request's
;;; are, and from bit 16 how many bytes go over the wire at once. Its
;;; third says in the lowest byte in which eighths of a frame it is to be
;;; asked, for a queue of the frames, and from bit 30 how often in one of
;;; them. From 16 on it holds the packet that the controller is at: the
;;; packet after it, a second one to go on with when fewer bytes came, and
;;; how far it has got. A packet (3.5) is the same three words and five
;;; addresses of its bytes, a page each: how far it has got says in bit 7
;;; that it is still to go, in bit 6 that the queue stands still at it, in
;;; bits 3 to 5 what went wrong other than a device that refused, from
;;; bit 8 which way it goes (0 bytes that go, 1 bytes that come, 2 the
;;; eight bytes of a request), from bit 10 how often it is tried, from
;;; bit 16 how many bytes are still to go, and in bit 31 the mark of its
;;; first bytes.

;; Hang a queue into the list that it belongs to: a queue for requests or
;; bytes in bulk behind the first of the ring, and one for reports before
;; the others of its kind, where every frame is then led to.
(defun hang (host pipe)
  (let ((memory (pipe-memory pipe)))
    (cond ((= (pipe-kind pipe) 3)
           (setf (m32 memory) (if (host-timed host) (logior (pipe-memory (car (host-timed host))) 2) 1))
           (dotimes (i 1024)
             (setf (m32 (+ (host-frames host) (* 4 i))) (logior memory 2)))
           (setf (host-timed host) (cons pipe (host-timed host))))
          (t
           (setf (m32 memory) (m32 (host-head host)))
           (setf (m32 (host-head host)) (logior memory 2))
           (setf (host-pipes host) (cons pipe (host-pipes host)))))))

;; Take it out again: what led to it leads to what it led to. The
;; controller says when it is out of a queue of the ring (bit 6 of the
;; command asks, bit 5 of the status answers and is taken back by writing
;; it), and is given two frames to be out of one of the frames.
(defun unhang (host pipe)
  (let ((memory (pipe-memory pipe)) (base (host-base host)))
    (cond ((= (pipe-kind pipe) 3)
           (cond ((eq pipe (car (host-timed host)))
                  (dotimes (i 1024)
                    (setf (m32 (+ (host-frames host) (* 4 i))) (m32 memory))))
                 (t
                  (let ((before nil))
                    (dolist (other (host-timed host))
                      (when (eq other pipe)
                        (return))
                      (setq before other))
                    (setf (m32 (pipe-memory before)) (m32 memory)))))
           (setf (host-timed host) (remove-if (lambda (other) (eq other pipe)) (host-timed host)))
           (leave host))
          (t
           (let ((before (host-head host)))
             (dolist (other (host-pipes host))
               (when (eq other pipe)
                 (return))
               (setq before (pipe-memory other)))
             (setf (m32 before) (m32 memory)))
           (setf (host-pipes host) (remove-if (lambda (other) (eq other pipe)) (host-pipes host)))
           (setf (m32 base) (logior (m32 base) 64))
           (settle host "did not say that it is out of a queue" (lambda () (/= 0 (logand (m32 (+ base 4)) 32))))
           (setf (m32 (+ base 4)) 32)))))

;; Open a way to an endpoint: KIND is 0 for requests, 2 for bytes in bulk
;; and 3 for reports, SPEED how fast the device is, and MOST how many
;; bytes go over the wire at once. A queue for reports is asked in the
;; first eighth of every frame.
(defun open-pipe (host address endpoint kind speed most)
  (let* ((memory (low-memory host))
         (pipe (make-pipe :address address :endpoint endpoint :kind kind :memory memory)))
    (setf (m32 (+ memory 4)) (logior address (ash endpoint 8) (ash (case speed (3 2) (2 1) (t 0)) 12)
                                     (if (= kind 0) (ash 1 14) 0) (ash (max 1 most) 16))
          (m32 (+ memory 8)) (logior (ash 1 30) (if (= kind 3) 1 0))
          (m32 (+ memory 16)) 1
          (m32 (+ memory 20)) 1
          (m32 (+ memory 24)) 0)
    (hang host pipe)
    pipe))

(defun close-pipe (host pipe)
  (when (or (member pipe (host-pipes host)) (member pipe (host-timed host)))
    (unhang host pipe)
    (clara.unsafe:free-memory (pipe-memory pipe) 1))
  nil)

;; The packet that a queue holds is emptied: nothing after it, not to go,
;; and not standing still. Its mark stays.
(defun empty (pipe)
  (let ((memory (pipe-memory pipe)))
    (setf (m32 (+ memory 16)) 1
          (m32 (+ memory 20)) 1
          (m32 (+ memory 24)) (logand (m32 (+ memory 24)) #x80000000))))

;; After a device has been told that an endpoint may go on, both begin
;; again with the first mark, which the queue holds in bit 31.
(defun reset-toggle (host pipe)
  (declare (ignore host))
  (let ((memory (pipe-memory pipe)))
    (setf (m32 (+ memory 24)) (logand (m32 (+ memory 24)) #x7fffffff))))

;; Hand the controller what is to go by a way. STAGES is a list of (way
;; address bytes): :SETUP for the eight bytes of a request, :IN for bytes
;; that are to come and :OUT for bytes that go, at an address of the
;; machine's memory, 16384 bytes at the most. Each is one packet. The
;; packets of a request are marked as a request's are: the eight bytes
;; with the first mark, and whatever follows them with the second; the
;; marks of any others are the queue's to keep. A packet that brought
;; fewer bytes than it had room for is done, and the controller goes on
;; to the one after it, which for a request is the last.
(defun submit (host pipe stages)
  (let ((memory (pipe-memory pipe)) (packets nil) (count 0))
    (when (pipe-busy pipe)
      (error "the USB controller ~A is handed packets for an endpoint that has some under way" (host-name host)))
    (dolist (stage stages)
      (let ((way (first stage)) (address (second stage)) (bytes (third stage))
            (packet (+ memory 128 (* 64 count))))
        (when (or (>= count 62) (> bytes 16384))
          (error "the USB controller ~A was handed more at once than a way holds here" (host-name host)))
        (when (> (+ address bytes) #x100000000)
          (error "the USB controller ~A takes addresses of 32 bits, and was given memory above them" (host-name host)))
        (setf (m32 packet) 1
              (m32 (+ packet 4)) 1
              (m32 (+ packet 8)) (logior 128 (ash (case way (:setup 2) (:in 1) (t 0)) 8) (ash 3 10) (ash bytes 16)
                                         (if (eq way :setup) 0 #x80000000))
              (m32 (+ packet 12)) address)
        (dotimes (i 4)
          (setf (m32 (+ packet 16 (* 4 i))) (logand (+ (logand address #xfffff000) (* 4096 (1+ i))) #xffffffff)))
        (setq packets (cons (list packet bytes (not (eq way :setup)) way) packets)
              count (1+ count))))
    (setq packets (reverse packets))
    (let ((rest packets))
      (loop
        (when (null (cdr rest))
          (return))
        (setf (m32 (first (car rest))) (first (car (cdr rest))))
        (setq rest (cdr rest))))
    (setf (pipe-packets pipe) packets
          (pipe-busy pipe) t
          (pipe-count pipe) 0
          (pipe-short pipe) nil)
    ;; The queue leads to the first of them: from here on they are the controller's.
    (when packets
      (setf (m32 (+ memory 16)) (first (car packets))))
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
;; in their order. A queue stands still at a packet that went wrong, and
;; is emptied.
(defun outcome (host pipe)
  (declare (ignore host))
  (loop
    (let ((packet (car (pipe-packets pipe))))
      (when (null packet)
        (return (and (pipe-busy pipe) (finish pipe (if (pipe-short pipe) 13 1)))))
      (let ((status (m32 (+ (first packet) 8))))
        (when (/= 0 (logand status 128))
          (return nil))
        (when (/= 0 (logand status 64))
          (empty pipe)
          (return (finish pipe (if (/= 0 (logand status #x38)) 4 6))))
        (let ((left (logand (ash status -16) #x7fff)))
          (when (third packet)
            (setf (pipe-count pipe) (+ (pipe-count pipe) (- (second packet) left))))
          (when (and (plusp left) (eq (fourth packet) :in))
            (setf (pipe-short pipe) t))
          (setf (pipe-packets pipe) (cdr (pipe-packets pipe))))))))

;; Take back what was handed over and has not gone: the queue is taken
;; out of its list, emptied once the controller is out of it, and hung in
;; again.
(defun cancel (host pipe)
  (when (pipe-busy pipe)
    (unhang host pipe)
    (empty pipe)
    (hang host pipe)
    (finish pipe 0))
  nil)
