;;;; usb.lisp: the Universal Serial Bus
;;;;
;;;; A USB device does not sit on the PCI bus. It hangs from a port of a
;;;; controller that does, or from a port of a hub, which is a device with
;;;; ports of its own, and only the controller speaks to it: the driver
;;;; tells the controller what to say, and the controller says when it is
;;;; said and what came back. What a device is asked, and what it says of
;;;; itself, is in the Universal Serial Bus Specification, revision 2.0,
;;;; chapter 9, and what a hub is asked is in its chapter 11.
;;;;
;;;; Controllers are of three kinds here. The newest, xHCI (eXtensible Host
;;;; Controller Interface, revision 1.2, Intel 2019; the numbers of chapters
;;;; below are that document's where they say nothing else), is what UTM
;;;; gives an AArch64 machine, and its side of the work is in this file. The
;;;; two older kinds, EHCI for devices of the fast kind and UHCI for the
;;;; slower ones, are what a machine has that UTM emulates as x86_64. They
;;;; are a file each (lisp/ehci.lisp, lisp/uhci.lisp), and this file asks
;;;; them for little: a way to an endpoint, packets handed to it, and how
;;;; they went.
;;;;
;;;; With a controller of the newest kind, driver and controller hand each
;;;; other work through rings, as virtio's do through queues. A ring is a
;;;; page frame of entries of 16 bytes, each a piece of work (a TRB, 4.11):
;;;; eight bytes of it are an address or a few numbers, four more are
;;;; lengths, and the last four say what kind of work it is, and, in their
;;;; lowest bit, which lap of the ring it belongs to. Whoever writes a ring
;;;; writes that bit as it stands in this lap, and whoever reads one stops
;;;; at the first entry that has it the other way round, which is one of
;;;; the lap before. The driver writes one ring of commands for the
;;;; controller itself and one for every endpoint of a device that it
;;;; speaks to; the controller writes one ring, of events: a command is
;;;; done, a transfer is done, something happened at a port.
;;;;
;;;; A device has endpoints, numbered places that bytes go to or come from.
;;;; Endpoint 0 is there on every device and takes requests (CONTROL): eight
;;;; bytes that say what is asked, then bytes one way or the other, then a
;;;; word that it went well. The others are of the device's own kind. A
;;;; keyboard or a mouse has one from which a report is fetched every few
;;;; thousandths of a second, when it has one to give: LISTEN-AT has the
;;;; controller ask there for good, and calls a function with every report
;;;; that comes. A disk has two that carry bytes in bulk, one each way:
;;;; CARRY-AT opens them, and CARRY has bytes of the machine's memory sent
;;;; or fetched.
;;;;
;;;; What the bytes of a keyboard, a mouse or a disk mean is not this file's
;;;; business. It finds the devices, says what each says it is (its
;;;; interfaces, by class), and carries bytes. lisp/input.lisp takes the
;;;; interfaces of the class 3, the things that people type and point with,
;;;; and lisp/disk.lisp those of the class 8. The class 9 is this file's
;;;; own: a hub, whose ports are looked at as a controller's are, and what
;;;; hangs from them is found the same way, with the ports that lead to it
;;;; written after one another: port 4.2 is the second port of the hub at
;;;; port 4.
;;;;
;;;; One thread for each controller takes in what the controller says.
;;;; Everything that speaks to a controller runs in that thread, or before
;;;; it is started: START itself, and whatever START and the thread call
;;;; when a device has arrived (TAKE-DEVICES). A thread that wants something
;;;; of a device later, the sectors of a disk for one, leaves it for that
;;;; thread and waits (IN-TURN). So nothing here needs a lock but that list
;;;; of work. The thread of a controller of the newest kind waits for the
;;;; controller's interrupt, and with nothing plugged or typed it never
;;;; wakes. The older kinds have an interrupt line and no message to send,
;;;; and messages are the interrupts that this system takes: their thread
;;;; looks by itself, every hundredth of a second while a device is
;;;; listened to and four times a second otherwise.

(defpackage "CLARA.USB"
  (:use "COMMON-LISP")
  (:export "START" "DEVICES" "DEVICE-P" "DEVICE-PLACE" "DEVICE-NAME" "DEVICE-VENDOR" "DEVICE-PRODUCT"
           "DEVICE-INTERFACES" "DEVICE-HUB" "INTERFACE-P" "INTERFACE-DEVICE" "INTERFACE-NUMBER" "INTERFACE-CLASS"
           "INTERFACE-SUBCLASS" "INTERFACE-PROTOCOL" "INTERFACE-EXTRAS"
           "CONTROL" "LISTEN-AT" "CARRY-AT" "CARRY" "IN-TURN" "TAKE-DEVICES" "*PATIENCE*" "*AFTER-START*"))
(in-package "CLARA.USB")

(defvar *controllers* nil)   ; the ones that START found and opened
(defvar *patience* 2000)     ; how many milliseconds a controller or a device may take over what it is asked
(defvar *takers* nil)        ; who takes devices: (name arrival departure) each, the two of them functions of a device
(defvar *after-start* nil)   ; functions that START calls once the controllers' threads run, or the names of such
(defvar *power* 20)          ; how many milliseconds the ports of a hub are given to have power, at the least
(defvar *watch* 250)         ; how many apart the ports of a controller of an older kind are looked at,
(defvar *rest* 10)           ; and how many a device is given to come round after a reset, or to take its address

(defstruct ring
  memory          ; a page frame: 255 entries, and a last one that leads back to the first
  (next 0)        ; the entry that is written next,
  (cycle 1))      ; and the bit that this lap is written with

(defstruct controller
  pci name
  kind            ; :XHCI, or :EHCI or :UHCI for one of the two older kinds,
  host            ; which is then the controller as its own file knows it
  operational     ; the address of its operational registers (5.4),
  runtime         ; of the registers of its first interrupter (5.5.2),
  doorbells       ; and of its doorbells (5.6): one for the commands, and one for every device
  ports           ; how many ports it has,
  wide            ; whether a context is 64 bytes, and not 32 (the bit CSZ),
  table           ; a page frame of addresses, the device contexts by the numbers of their slots (6.1)
  input           ; a page frame for what a command is told about a device (6.2.5)
  commands        ; the ring of commands
  events          ; the page frame of the ring of events, which the controller writes,
  (event-next 0)  ; the entry of it that is read next,
  (event-cycle 1) ; and the bit that an entry of this lap has
  event           ; what its interrupt signals, and whoever has left work for its thread
  quiet           ; an event of the driver's own that nothing signals: to wait a while
  done            ; what was said of commands and transfers and nobody has asked for yet: (address code left slot)
  changed         ; the places at which something happened, and that have not been looked at yet: (hub . port)
  failed          ; the places whose device did not start, and that have not said since that they were plugged anew
  devices         ; what is at its ports, and behind the hubs there
  lock            ; for the work that other threads have left for its thread,
  work            ; jobs, the oldest first
  (looked 0)      ; and, for one of an older kind, how many milliseconds ago its ports were looked at
  thread)

(defstruct device
  controller
  hub             ; the hub that it hangs from, a device, or NIL when it hangs from the controller itself,
  port            ; and the port of that, counted from 1
  slot            ; the number that a controller of the newest kind knows it by,
  address         ; or the address that it was given at one of an older kind, 1 to 127
  speed           ; 1 full, 2 low, 3 high, 4 super (the numbers of 7.2.2.1.1)
  context         ; a page frame that the controller keeps what it knows of the device in
  ring            ; the ring of endpoint 0,
  pipe            ; or the way to it at a controller of an older kind
  page            ; a page frame for the bytes of a request
  vendor product  ; who made it and what it is, by number
  name            ; what it calls itself, or NIL
  interfaces
  endpoints       ; the ones that are open
  ports           ; of a hub: how many ports it has,
  think           ; how long it says it takes to turn a packet round for a slower device (two bits),
  news            ; and the endpoint at which it says that something happened at one of its ports
  gone)           ; it was taken away

(defstruct interface
  device number
  class subclass protocol   ; what kind of thing it is: 3 is something to type or point with, 8 a disk, 9 a hub
  endpoints                 ; each (address attributes most interval), as the device says it
  extras)                   ; the descriptors that came with it and are of its class's own kind: (type . bytes)

(defstruct endpoint
  device
  address         ; its number, and 128 more when bytes come from it, as the device says it
  index           ; twice its number, and one more when bytes come from it (4.5.1)
  ring            ; its ring,
  pipe            ; or the way to it at a controller of an older kind
  buffer          ; where a report is put,
  most            ; and how many bytes one has at the most; for bytes in bulk, how many a packet has
  function        ; what is called with each report, or NIL at an endpoint that carries bytes when it is told to
  held            ; the next report is not asked for at once: a hub's, whose ports are looked at first
  asked)          ; a report is asked for and has not come

(defstruct job
  function        ; what another thread wants called in the thread of a controller,
  event           ; what that thread waits for,
  done value      ; and what came of it: what the function returned,
  condition)      ; or what went wrong there

(defun devices ()
  (let ((all nil))
    (dolist (controller *controllers* all)
      (setq all (append all (controller-devices controller))))))

;; The ports that lead to a device, from the controller's own on, with a
;; dot between them: "4", and "4.2" for the second port of the hub there.
(defun way-text (device)
  (if (device-hub device)
      (format nil "~A.~D" (way-text (device-hub device)) (device-port device))
      (format nil "~D" (device-port device))))

;; Where a device is, in words: the controller's place on the PCI bus, and
;; the ports.
(defun device-place (device)
  (format nil "~A port ~A" (controller-name (device-controller device)) (way-text device)))

;; The same for a port, whatever hangs from it.
(defun place-text (controller hub port)
  (if hub
      (format nil "~A.~D" (device-place hub) port)
      (format nil "~A port ~D" (controller-name controller) port)))

;; How many hubs are between a controller and what hangs from HUB.
(defun depth (hub)
  (if hub (1+ (depth (device-hub hub))) 0))

;; The two older kinds are asked through functions that have the same name
;; in the package of each: (OLDER FRAME CONTROLLER) is the frame that
;; either is at.
(defmacro older (name controller &rest arguments)
  (list 'if (list 'eq (list 'controller-kind controller) :ehci)
        (cons (intern (symbol-name name) "CLARA.EHCI") (cons (list 'controller-host controller) arguments))
        (cons (intern (symbol-name name) "CLARA.UHCI") (cons (list 'controller-host controller) arguments))))

(defun pause (controller milliseconds)
  (clara:wait-event (controller-quiet controller) milliseconds))

;;; Registers and memory

(defun r32 (address)
  (clara.unsafe:memory-32 address))

(defun w32 (address value)
  (setf (clara.unsafe:memory-32 address) value))

;; An address of 64 bits, in two halves, the lower one first: a register
;; that takes one is written in that order (5.1).
(defun w64 (address value)
  (w32 address (logand value #xffffffff))
  (w32 (+ address 4) (ash value -32)))

(defun bit-p (value n)
  (/= 0 (logand value (ash 1 n))))

;; Wait until TEST is true, looking every hundredth of a second: T, or an
;; error that says in the words of WHAT what the controller did not do.
(defun settle (controller what test)
  (let ((waited 0))
    (loop
      (when (funcall test)
        (return t))
      (when (>= waited *patience*)
        (error "the USB controller ~A ~A in ~D milliseconds" (controller-name controller) what waited))
      (clara:wait-event (controller-quiet controller) 10)
      (setq waited (+ waited 10)))))

;;; Rings

;; A new ring. Its last entry is a link (the kind 6) back to the first,
;; whose bit 1 has the controller turn its own lap bit over as it follows.
(defun new-ring ()
  (let ((memory (clara.unsafe:allocate-memory 1)))
    (w64 (+ memory (* 16 255)) memory)
    (make-ring :memory memory)))

;; Write an entry: its address or numbers in two halves, its lengths, and
;; what it is, to which this lap's bit is added. The address of the entry,
;; which is how the controller names it when it is done.
(defun ring-put (ring low high status control)
  (let* ((index (ring-next ring)) (at (+ (ring-memory ring) (* 16 index))))
    (w32 at low)
    (w32 (+ at 4) high)
    (w32 (+ at 8) status)
    (w32 (+ at 12) (logior control (ring-cycle ring)))
    (cond ((< index 254)
           (setf (ring-next ring) (1+ index)))
          (t
           ;; The link is given to the controller with this lap's bit, and the next lap has the other.
           (w32 (+ (ring-memory ring) (* 16 255) 12) (logior (ash 6 10) 2 (ring-cycle ring)))
           (setf (ring-next ring) 0
                 (ring-cycle ring) (- 1 (ring-cycle ring)))))
    at))

;; Where the controller is to go on in a ring, as it wants to be told: the
;; address of the next entry, with the lap's bit in its lowest.
(defun ring-place (ring)
  (logior (+ (ring-memory ring) (* 16 (ring-next ring))) (ring-cycle ring)))

;;; Events
;;;
;;; An event (6.4.2) has the address of the entry that it is about in its
;;; first eight bytes; in the next four a code for how it went, in the
;;; highest byte, 1 for well and 13 for fewer bytes than there was room
;;; for, and under it how many bytes were not transferred; and in the last
;;; four its kind, in bits 10 to 15, the slot of the device in the highest
;;; byte and the endpoint in bits 16 to 20. The older kinds' answers are
;;; brought to the same codes.

(defun said (code)
  (case code
    (1 "that it went well")
    (4 "that the device did not answer as a device should")
    (6 "that the device refused")
    (9 "that it has no room for another device")
    (13 "that fewer bytes came than there was room for")
    (t (format nil "~D, which is one of its numbers for what went wrong" code))))

(defun device-of-slot (controller slot)
  (find-if (lambda (device) (eql (device-slot device) slot)) (controller-devices controller)))

(defun endpoint-of (device index)
  (find-if (lambda (endpoint) (eql (endpoint-index endpoint) index)) (device-endpoints device)))

;; Ask for the next report of an endpoint. At a controller of the newest
;; kind that is one entry of the plain kind (1), with room for a whole
;; report, which is to be said when it is done (bit 5) also when fewer
;; bytes came (bit 2); and the device's doorbell is rung with the
;; endpoint's number. An older one is handed a packet to fetch.
(defun ask (endpoint)
  (let* ((device (endpoint-device endpoint)) (controller (device-controller device)))
    (setf (endpoint-asked endpoint) t)
    (cond ((eq (controller-kind controller) :xhci)
           (ring-put (endpoint-ring endpoint) (logand (endpoint-buffer endpoint) #xffffffff)
                     (ash (endpoint-buffer endpoint) -32) (endpoint-most endpoint) (logior (ash 1 10) 32 4))
           (w32 (+ (controller-doorbells controller) (* 4 (device-slot device))) (endpoint-index endpoint)))
          (t
           (older submit controller (endpoint-pipe endpoint)
                  (list (list :in (endpoint-buffer endpoint) (endpoint-most endpoint))))))))

;; A report has come: the function is given its bytes, and the next one is
;; asked for. What the function does wrong is said, and the endpoint goes
;; on. An endpoint that the controller says something else of than that it
;; went well is not asked again: the device is silent from then on.
(defun report (endpoint code left)
  (setf (endpoint-asked endpoint) nil)
  (cond ((or (= code 1) (= code 13))
         (let* ((count (max 0 (- (endpoint-most endpoint) left)))
                (bytes (make-array count :initial-element 0)))
           (dotimes (i count)
             (setf (svref bytes i) (clara.unsafe:memory-8 (+ (endpoint-buffer endpoint) i))))
           (handler-case (funcall (endpoint-function endpoint) bytes)
             (error (condition)
               (fresh-line)
               (format t "usb: what the device at ~A sent came to nothing: ~A~%"
                       (device-place (endpoint-device endpoint)) condition)))
           (unless (or (endpoint-held endpoint) (device-gone (endpoint-device endpoint)))
             (ask endpoint))))
        (t
         (fresh-line)
         (format t "usb: the device at ~A is no longer heard: the controller says ~A~%"
                 (device-place (endpoint-device endpoint)) (said code)))))

;; Something happened at a place, a port of the controller's own (HUB is
;; NIL) or of a hub: it is looked at when the thread gets to it.
(defun place-in (hub port places)
  (find-if (lambda (place) (and (eq (car place) hub) (= (cdr place) port))) places))

(defun without-place (hub port places)
  (remove-if (lambda (place) (and (eq (car place) hub) (= (cdr place) port))) places))

(defun note-place (controller hub port)
  (unless (place-in hub port (controller-changed controller))
    (setf (controller-changed controller) (append (controller-changed controller) (list (cons hub port))))))

;; An endpoint that is listened at has its reports handed on as they come.
;; What is said of any other, of a request or of bytes in bulk, is kept
;; for whoever waits for it.
(defun handle (controller low high status control)
  (let ((kind (logand (ash control -10) 63))
        (code (ash status -24))
        (slot (ash control -24)))
    (case kind
      (32 (let* ((device (device-of-slot controller slot))
                 (endpoint (and device (endpoint-of device (logand (ash control -16) 31)))))
            (if (and endpoint (endpoint-function endpoint))
                (report endpoint code (logand status #xffffff))
                (setf (controller-done controller)
                      (cons (list (+ low (ash high 32)) code (logand status #xffffff) slot)
                            (controller-done controller))))))
      (33 (setf (controller-done controller)
                (cons (list (+ low (ash high 32)) code 0 slot) (controller-done controller))))
      (34 (note-place controller nil (ash low -24))))))

;; Take in every event that the controller has written, and tell it how
;; far the reading has come (the register ERDP, whose bit 3 says that the
;; events were taken, and lets the controller interrupt again). T when
;; there was one.
(defun take-events (controller)
  (let ((taken nil))
    (loop
      (let* ((at (+ (controller-events controller) (* 16 (controller-event-next controller))))
             (control (r32 (+ at 12))))
        (unless (= (logand control 1) (controller-event-cycle controller))
          (return))
        (setq taken t)
        (if (= (controller-event-next controller) 255)
            (setf (controller-event-next controller) 0
                  (controller-event-cycle controller) (- 1 (controller-event-cycle controller)))
            (setf (controller-event-next controller) (1+ (controller-event-next controller))))
        (handle controller (r32 at) (r32 (+ at 4)) (r32 (+ at 8)) control)))
    (when taken
      (w64 (+ (controller-runtime controller) #x18)
           (logior (+ (controller-events controller) (* 16 (controller-event-next controller))) 8)))
    taken))

;; What the controller said of the entry at ADDRESS, taken off the list:
;; (address code left slot), or NIL when it has said nothing of it yet.
(defun answer-for (controller address)
  (let ((answer (find-if (lambda (answer) (= (car answer) address)) (controller-done controller))))
    (when answer
      (setf (controller-done controller) (remove-if (lambda (other) (eq other answer)) (controller-done controller))))
    answer))

;; Wait for what FOUND looks for, taking in events meanwhile. A wait ends
;; every tenth of a second to look, so an interrupt that got lost costs
;; that; under QEMU the answer is there before the first look.
(defun await (controller found what)
  (let ((waited 0))
    (loop
      (take-events controller)
      (let ((answer (funcall found)))
        (when answer
          (return answer)))
      (unless (clara:wait-event (controller-event controller) 100)
        (setq waited (+ waited 100))
        (when (>= waited *patience*)
          (error "the USB controller ~A was asked ~A and has not answered in ~D milliseconds"
                 (controller-name controller) what waited))))))

;; A command for the controller itself (4.6): the entry, the doorbell
;; that has the number 0, and the answer, which is an error unless it says
;; that it went well. The slot that the answer names.
(defun command (controller low high control what)
  (let ((entry (ring-put (controller-commands controller) low high 0 control)))
    (w32 (controller-doorbells controller) 0)
    (let ((answer (await controller (lambda () (answer-for controller entry)) what)))
      (unless (= (second answer) 1)
        (error "the USB controller ~A was asked ~A and says ~A" (controller-name controller) what (said (second answer))))
      (fourth answer))))

;;; What a command is told about a device
;;;
;;; The page that a command points at (6.2.5) begins with a context of
;;; flags, which says in its second word which of the contexts after it the
;;; command is to take: bit 0 the device's own, the slot's, and bit N the
;;; endpoint with the index N. The slot's context (6.2.2) says how fast the
;;; device is, what the highest index of its endpoints is, and the way to
;;; it: the port of the controller that leads to it, and after that four
;;; bits for the port of every hub on the way, the nearest to the
;;; controller lowest. Of a hub it says that it is one, and how many ports
;;; it has. An endpoint's context says what kind it is, how many bytes go
;;; in one packet, and where its ring is.

(defun context-bytes (controller)
  (if (controller-wide controller) 64 32))

;; The ports of the hubs on the way to a device, four bits each (a port
;; above 15 is written as 15), and the port of the controller's own that
;; the way begins at.
(defun route (device)
  (if (device-hub device)
      (logior (route (device-hub device)) (ash (min 15 (device-port device)) (* 4 (1- (depth (device-hub device))))))
      0))

(defun root-port (device)
  (if (device-hub device) (root-port (device-hub device)) (device-port device)))

;; A device of the slower kinds behind a hub of the fast kind is spoken to
;; through that hub, which turns its packets round: the hub, and the port
;; of it that leads to the device, as (hub . port). NIL for any other.
(defun translator (device)
  (when (< (device-speed device) 3)
    (let ((below device) (hub (device-hub device)))
      (loop
        (when (or (null hub) (> (device-speed hub) 3))
          (return nil))
        (when (= (device-speed hub) 3)
          (return (cons hub (device-port below))))
        (setq below hub
              hub (device-hub hub))))))

(defun fill-input (device flags entries)
  (let* ((controller (device-controller device)) (input (controller-input controller))
         (slot (+ input (context-bytes controller)))
         (through (translator device)))
    (w32 (+ input 4) flags)
    (w32 slot (logior (route device) (ash (device-speed device) 20) (if (device-ports device) (ash 1 26) 0) (ash entries 27)))
    (w32 (+ slot 4) (logior (ash (root-port device) 16) (ash (or (device-ports device) 0) 24)))
    (w32 (+ slot 8) (logior (if through (logior (device-slot (car through)) (ash (cdr through) 8)) 0)
                            (if (and (device-ports device) (= (device-speed device) 3)) (ash (or (device-think device) 0) 16) 0)))
    input))

;; The context of the endpoint with the index INDEX: its kind (4 for
;; requests; 2 for bytes in bulk that go to the device and 6 for those that
;; come from it; 7 for one that is asked every so often and gives bytes),
;; up to three tries, the bytes of a packet, how often it is asked, and
;; its ring.
(defun fill-endpoint (device index kind most interval ring)
  (let* ((controller (device-controller device))
         (at (+ (controller-input controller) (* (1+ index) (context-bytes controller)))))
    (w32 at (ash interval 16))
    (w32 (+ at 4) (logior (ash 3 1) (ash kind 3) (ash most 16)))
    (w64 (+ at 8) (ring-place ring))
    (w32 (+ at 16) (logior most (ash most 16)))))

;;; Requests
;;;
;;; A request to endpoint 0 (4.11.2.2, and chapter 9 of the USB
;;; specification) is three entries: the eight bytes of the request
;;; themselves, in the entry (the kind 2, bit 6); the bytes that go with it
;;; or come back, when there are any (the kind 3; bit 16 says that they
;;; come back, and bit 2 that the controller is to say so when fewer came);
;;; and the word that it went well, which goes the other way than the
;;; bytes (the kind 4), and is the one that the controller is to speak of
;;; when it is done (bit 5). A controller of an older kind is handed the
;;; same three as packets: the eight bytes, the bytes, and a packet of
;;; nothing the other way.

;; An endpoint stands still after something went wrong at it, until the
;; controller is told to start it again (the command 14; 15 stops one that
;; is still at work) and where (16).
(defun recover (device index ring command)
  (let ((controller (device-controller device)) (slot (ash (device-slot device) 24)))
    (handler-case
        (progn
          (command controller 0 0 (logior (ash command 10) (ash index 16) slot) "to let a device's bytes through again")
          (let ((place (ring-place ring)))
            (command controller (logand place #xffffffff) (ash place -32) (logior (ash 16 10) (ash index 16) slot)
                     "where a device's bytes go on")))
      (error () nil))))

(defun xhci-control (device kind request value index length data in)
  (let* ((controller (device-controller device)) (ring (device-ring device)) (page (device-page device))
         (setup nil) (body nil) (end nil) (came length))
    (when (> length 4096)
      (error "a request of ~D bytes is more than a page, which is all that a request carries here" length))
    (unless in
      (let ((i 0))
        (dolist (byte data)
          (setf (clara.unsafe:memory-8 (+ page i)) byte)
          (setq i (1+ i)))))
    (setq setup (ring-put ring (logior kind (ash request 8) (ash value 16)) (logior index (ash length 16)) 8
                          (logior (ash 2 10) 64 (ash (cond ((zerop length) 0) (in 3) (t 2)) 16))))
    (when (plusp length)
      (setq body (ring-put ring (logand page #xffffffff) (ash page -32) length
                           (logior (ash 3 10) 4 (if in 65536 0)))))
    (setq end (ring-put ring 0 0 0 (logior (ash 4 10) 32 (if (and in (plusp length)) 0 65536))))
    (w32 (+ (controller-doorbells controller) (* 4 (device-slot device))) 1)
    ;; What is said of the three: of the bytes that fewer came, of the last that it is done, of any
    ;; that something went wrong.
    (let ((wrong (await controller
                        (lambda ()
                          (let ((found nil))
                            (dolist (entry (list setup body end) found)
                              (let ((answer (and entry (not found) (answer-for controller entry))))
                                (when answer
                                  (cond ((and (eq entry body) (= (second answer) 13))
                                         (setq came (- length (third answer))))
                                        ((and (eq entry end) (= (second answer) 1))
                                         (setq found :done))
                                        ((/= (second answer) 1)
                                         (setq found (second answer)))))))))
                        "to pass a request on to a device")))
      (unless (eq wrong :done)
        (recover device 1 ring 14)
        (error "the USB device at ~A was asked for ~D of the kind ~D, and the controller says ~A"
               (device-place device) request kind (said wrong))))
    (if in
        (let ((bytes (make-array came :initial-element 0)))
          (dotimes (i came bytes)
            (setf (svref bytes i) (clara.unsafe:memory-8 (+ page i)))))
        t)))

;; Hand a controller of an older kind packets for one endpoint, and wait
;; until it says how they went: (code . count), the code one of the
;; newest kind's, and the count the bytes that went or came. Such a
;; controller is not heard from by itself here, so it is looked at: for
;; the first thousandths of a second by its own count of frames, since
;; most of what a device is asked is answered in the next frame, and after
;; that a hundredth of a second at a time.
(defun older-run (controller pipe stages what)
  (older submit controller pipe stages)
  (let ((began (older frame controller)) (looks 0) (waited 0))
    (loop
      (let ((outcome (older outcome controller pipe)))
        (when outcome
          (return outcome)))
      (setq looks (1+ looks))
      ;; A controller that does not count frames is not looked at for ever either.
      (when (or (> looks 2000) (> (logand (- (older frame controller) began) 1023) 3))
        (pause controller 10)
        (setq waited (+ waited 10))
        (when (>= waited *patience*)
          ;; What is taken back may not come back, from a controller that says nothing at all.
          (handler-case (older cancel controller pipe)
            (error () nil))
          (error "the USB controller ~A was asked ~A and has not answered in ~D milliseconds"
                 (controller-name controller) what waited))))))

;; The eight bytes of a request are at the beginning of the device's page,
;; and the bytes that go with it or come back after them.
(defun older-control (device kind request value index length data in)
  (let ((controller (device-controller device)) (page (device-page device)) (stages nil))
    (when (> length 4088)
      (error "a request of ~D bytes is more than a page holds beside the request, which is all that one carries here"
             length))
    (setf (clara.unsafe:memory-8 page) kind
          (clara.unsafe:memory-8 (+ page 1)) request
          (clara.unsafe:memory-16 (+ page 2)) value
          (clara.unsafe:memory-16 (+ page 4)) index
          (clara.unsafe:memory-16 (+ page 6)) length)
    (unless in
      (let ((i 8))
        (dolist (byte data)
          (setf (clara.unsafe:memory-8 (+ page i)) byte)
          (setq i (1+ i)))))
    (setq stages (list (list (if (and in (plusp length)) :out :in) 0 0)))
    (when (plusp length)
      (setq stages (cons (list (if in :in :out) (+ page 8) length) stages)))
    (let ((outcome (older-run controller (device-pipe device) (cons (list :setup page 8) stages)
                              "to pass a request on to a device")))
      (unless (or (= (car outcome) 1) (= (car outcome) 13))
        (error "the USB device at ~A was asked for ~D of the kind ~D, and the controller says ~A"
               (device-place device) request kind (said (car outcome))))
      (if in
          (let* ((came (min length (cdr outcome))) (bytes (make-array came :initial-element 0)))
            (dotimes (i came bytes)
              (setf (svref bytes i) (clara.unsafe:memory-8 (+ page 8 i)))))
          t))))

;; Ask a device something: KIND says who is asked and which way the bytes
;; go (bit 7: from the device), REQUEST what is asked, VALUE and INDEX what
;; about. With bytes to come, LENGTH is how many at the most, and what is
;; returned is a vector of the ones that came; otherwise DATA is the bytes
;; that go with the request, a list, and what is returned is T. A device
;; that refuses is an error.
(defun control (device kind request value index &optional (length 0) data)
  (let* ((in (>= kind 128))
         (length (if in length (length data))))
    (when (device-gone device)
      (error "the USB device that was at ~A is gone" (device-place device)))
    (if (eq (controller-kind (device-controller device)) :xhci)
        (xhci-control device kind request value index length data in)
        (older-control device kind request value index length data in))))

;;; What a device says of itself
;;;
;;; A descriptor (9.6) is some bytes that begin with their own count and
;;; their kind: 1 for the device, 2 for a way of setting it up, 4 for an
;;; interface, 5 for an endpoint, 3 for a text. The device is asked for one
;;; by the request 6, with the kind in the upper byte of VALUE. Asked for
;;; its setting up, it gives that descriptor and after it those of all its
;;; interfaces and their endpoints, and whatever a class has of its own
;;; between them.

(defun two (bytes at)
  (+ (svref bytes at) (* 256 (svref bytes (1+ at)))))

;; A text of a device, by its number: letters of 16 bits each, in English
;; of the United States (#x0409), of which those of ASCII are kept. NIL
;; when the device has no such text, or does not say.
(defun text (device number)
  (when (plusp number)
    (handler-case
        (let ((bytes (control device #x80 6 (+ #x300 number) #x0409 255)) (text ""))
          (do ((at 2 (+ at 2))) ((>= (1+ at) (min (length bytes) (svref bytes 0))) text)
            (let ((code (two bytes at)))
              (when (< 31 code 127)
                (setq text (concatenate 'string text (string (code-char code))))))))
      (error () nil))))

;; The interfaces of a device, from the bytes of its setting up: each
;; descriptor in turn, by its count, and one that says it has fewer than
;; two bytes ends the reading. Only the first way of each interface is
;; taken (its byte at 3 is 0), and what follows another is passed over.
(defun read-interfaces (device bytes)
  (let ((found nil) (current nil) (at 0))
    (loop
      (when (or (>= (1+ at) (length bytes)) (< (svref bytes at) 2) (> (+ at (svref bytes at)) (length bytes)))
        (return))
      (let ((count (svref bytes at)) (kind (svref bytes (1+ at))))
        (cond ((and (= kind 4) (>= count 9))
               (setq current (and (zerop (svref bytes (+ at 3)))
                                  (make-interface :device device :number (svref bytes (+ at 2))
                                                  :class (svref bytes (+ at 5)) :subclass (svref bytes (+ at 6))
                                                  :protocol (svref bytes (+ at 7)))))
               (when current
                 (setq found (cons current found))))
              ((null current))
              ((and (= kind 5) (>= count 7))
               (setf (interface-endpoints current)
                     (append (interface-endpoints current)
                             (list (list (svref bytes (+ at 2)) (svref bytes (+ at 3))
                                         (logand (two bytes (+ at 4)) #x7ff) (svref bytes (+ at 6)))))))
              (t
               (let ((extra (make-array count :initial-element 0)))
                 (dotimes (i count)
                   (setf (svref extra i) (svref bytes (+ at i))))
                 (setf (interface-extras current) (append (interface-extras current) (list (cons kind extra)))))))
        (setq at (+ at count))))
    (reverse found)))


;;; A device at a port
;;;
;;; A port's register (5.4.8) says in bit 0 whether something hangs from
;;; it, in bit 1 whether the port is switched through, and in bits 10 to 13
;;; how fast the device is. Bits 17 to 23 each say that something has
;;; changed, and are taken back by writing them; bit 4 resets the port,
;;; which is what brings a device of USB 2 to the point where it can be
;;; spoken to, and bit 21 says when that is done, which is one more change
;;; for LOOK to take back when the controller speaks of it. Writing bit 1
;;; switches the
;;; port off, so what is written back of a register that was read is the
;;; bits that mean the same both ways: the power, the lights and what wakes
;;; a machine.
;;;
;;; A hub has no registers that the machine can reach. It is asked about a
;;; port by a request (11.24.2 of the USB specification): the request 0
;;; gives two words, what the port is like (bit 0: something hangs from
;;; it; bit 1: switched through; bit 9: a device of the slow kind; bit 10:
;;; of the fast kind) and what has changed there (bit 0: plugged or pulled;
;;; bit 4: a reset is done). The request 3 sets something at a port, 4 for
;;; a reset and 8 for its power, and the request 1 takes a change back, by
;;; its bit and 16.

(defconstant +kept+ #x0e00c200)
(defconstant +changes+ #x00fe0000)

(defun port-register (controller port)
  (+ (controller-operational controller) #x400 (* 16 (1- port))))

(defun device-at (controller hub port)
  (find-if (lambda (device) (and (eq (device-hub device) hub) (= (device-port device) port)))
           (controller-devices controller)))

(defun hub-status (hub port)
  (let ((bytes (control hub #xa3 0 0 port 4)))
    (unless (>= (length bytes) 4)
      (error "the hub at ~A says ~D bytes of its port ~D where there are 4" (device-place hub) (length bytes) port))
    (values (two bytes 0) (two bytes 2))))

;; Look at a place: whether something hangs from it, and whether it says
;; that it was plugged anew. What has changed there is taken back.
(defun place-look (controller hub port)
  (cond (hub
         ;; A change bit holds one change of its kind, so a look can miss a second change of the
         ;; same kind. When it comes before the read, the read shows only the state after both, and
         ;; the system does not see the state between them. When it comes after the read, the
         ;; request that takes back the first change takes back the second too: the next look shows
         ;; the state after it, but not as fresh. The hub gives no way to tell (issue #717).
         (multiple-value-bind (status changes) (hub-status hub port)
           (dotimes (bit 5)
             (when (bit-p changes bit)
               (control hub #x23 1 (+ 16 bit) port)))
           (values (bit-p status 0) (bit-p changes 0))))
        ((eq (controller-kind controller) :xhci)
         ;; Only the changes that the read showed are taken back: a change that comes after the
         ;; read stays, and the look for its event finds it. But a change bit holds one change of
         ;; its kind. When a second change of the same kind comes before the read, the read shows
         ;; only the state after both, and the system does not see the state between them. When
         ;; it comes after the read, the write that takes back the first change takes back the
         ;; second too, because its bit was on at the read: the next look shows the state after
         ;; it, but not as fresh. The port gives no way to tell (issue #717).
         (let* ((register (port-register controller port)) (status (r32 register)))
           (w32 register (logior (logand status +kept+) (logand status +changes+)))
           (values (bit-p status 0) (bit-p status 17))))
        (t
         (older port-look controller port))))

;; Bring what hangs from a place to where it can be spoken to, by a reset
;; of its port: how fast it is, or NIL when there is nothing for this
;; controller to speak to, which is what a controller of the kind EHCI says
;; of a slower device that it has handed on to the controller beside it.
(defun place-raise (controller hub port)
  (cond (hub
         (control hub #x23 3 4 port)
         (let ((status 0))
           (settle controller "did not see a hub reset its port"
                   (lambda ()
                     (multiple-value-bind (now changes) (hub-status hub port)
                       (setq status now)
                       (bit-p changes 4))))
           (control hub #x23 1 20 port)
           (unless (bit-p status 1)
             (error "the port did not come up when it was reset"))
           ;; A device has a hundredth of a second to come round after a reset (7.1.7.5 of the USB specification).
           (pause controller *rest*)
           (cond ((bit-p status 9) 2)
                 ((bit-p status 10) 3)
                 (t 1))))
        ((eq (controller-kind controller) :xhci)
         (let ((register (port-register controller port)))
           (unless (bit-p (r32 register) 1)
             (w32 register (logior (logand (r32 register) +kept+) 16))
             (settle controller "did not reset a port" (lambda () (bit-p (r32 register) 21))))
           (unless (bit-p (r32 register) 1)
             (error "the port did not come up when it was reset"))
           (logand (ash (r32 register) -10) 15)))
        (t
         (older port-reset controller port))))

;; Let go of a device: a controller of the newest kind is told that its
;; slot is free (the command 10), an older one has the ways to its
;; endpoints closed, and what was kept for it is given back, unless the
;; controller does not say that it has let go, since it may write there
;; yet.
(defun forget (device)
  (let ((controller (device-controller device)) (released t))
    (cond ((eq (controller-kind controller) :xhci)
           (when (device-slot device)
             (handler-case (command controller 0 0 (logior (ash 10 10) (ash (device-slot device) 24)) "to let go of a device")
               (error () (setq released nil)))
             (w64 (+ (controller-table controller) (* 8 (device-slot device))) 0)))
          (t
           (handler-case
               (progn
                 (dolist (endpoint (device-endpoints device))
                   (when (endpoint-pipe endpoint)
                     (older close-pipe controller (endpoint-pipe endpoint))))
                 (when (device-pipe device)
                   (older close-pipe controller (device-pipe device))))
             (error () (setq released nil)))))
    (when released
      (dolist (endpoint (device-endpoints device))
        (when (endpoint-ring endpoint)
          (clara.unsafe:free-memory (ring-memory (endpoint-ring endpoint)) 1))
        (when (endpoint-buffer endpoint)
          (clara.unsafe:free-memory (endpoint-buffer endpoint) 1)))
      (when (device-context device)
        (clara.unsafe:free-memory (device-context device) 1))
      (when (device-ring device)
        (clara.unsafe:free-memory (ring-memory (device-ring device)) 1))
      (when (device-page device)
        (clara.unsafe:free-memory (device-page device) 1)))
    (setf (device-endpoints device) nil
          (device-news device) nil
          (device-slot device) nil
          (device-pipe device) nil
          (device-gone device) t
          (controller-changed controller)
          (remove-if (lambda (place) (eq (car place) device)) (controller-changed controller))
          (controller-failed controller)
          (remove-if (lambda (place) (eq (car place) device)) (controller-failed controller))
          (controller-devices controller)
          (remove-if (lambda (other) (eq other device)) (controller-devices controller)))
    nil))

;; At a controller of the newest kind a device is given a slot (the command
;; 9), a page for the controller to keep what it knows of it, a ring for
;; its requests, and an address (the command 11, which is told of the slot,
;; with the way to the device, and of endpoint 0). How many bytes a packet
;; of endpoint 0 has is in the eighth byte of what the device says of
;; itself, and the controller is told when it is not what a device of that
;; speed mostly has (the command 13).
(defun xhci-address (device)
  (let* ((controller (device-controller device))
         (most (case (device-speed device) (4 512) (3 64) (t 8)))
         (slot nil))
    (setf (device-slot device) (command controller 0 0 (ash 9 10) "for room for a device"))
    (setq slot (ash (device-slot device) 24))
    (setf (device-context device) (clara.unsafe:allocate-memory 1)
          (device-ring device) (new-ring)
          (device-page device) (clara.unsafe:allocate-memory 1))
    (w64 (+ (controller-table controller) (* 8 (device-slot device))) (device-context device))
    (let ((input (fill-input device 3 1)))
      (fill-endpoint device 1 4 most 0 (device-ring device))
      (command controller (logand input #xffffffff) (ash input -32) (logior (ash 11 10) slot)
               "to give a device its address"))
    (setf (controller-devices controller) (append (controller-devices controller) (list device)))
    (let ((packet (svref (control device #x80 6 #x100 0 8) 7)))
      (when (and (/= packet most) (member packet '(8 16 32 64)))
        (let ((input (fill-input device 2 1)))
          (fill-endpoint device 1 4 packet 0 (device-ring device))
          (command controller (logand input #xffffffff) (ash input -32) (logior (ash 13 10) slot)
                   "to take the size of a device's packets"))))))

;; At a controller of an older kind the driver gives the address itself: a
;; device that has just been reset answers at the address 0, is asked how
;; many bytes a packet of its endpoint 0 has, and is told its address (the
;; request 5), the lowest that no other device of the controller has. It
;; has two thousandths of a second to take it (9.2.6.3 of the USB
;; specification).
(defun older-address (device)
  (let* ((controller (device-controller device)) (speed (device-speed device)) (address 1))
    (when (and (eq (controller-kind controller) :ehci) (< speed 3))
      (error "a device of the slower kinds behind a hub of the fast kind is spoken to through that hub, and for that ~
              a controller of this kind (EHCI) has no driver here"))
    (loop
      (unless (find-if (lambda (other) (eql (device-address other) address)) (controller-devices controller))
        (return))
      (setq address (1+ address))
      (when (> address 127)
        (error "the USB controller ~A has no address left for another device" (controller-name controller))))
    (setf (device-page device) (clara.unsafe:allocate-memory 1)
          (device-pipe device) (older open-pipe controller 0 0 0 speed (if (= speed 3) 64 8)))
    (setf (controller-devices controller) (append (controller-devices controller) (list device)))
    (let ((packet (svref (control device #x80 6 #x100 0 8) 7)))
      (unless (member packet '(8 16 32 64))
        (setq packet 8))
      (control device 0 5 address 0)
      (pause controller *rest*)
      (older close-pipe controller (device-pipe device))
      (setf (device-pipe device) nil)
      (setf (device-address device) address
            (device-pipe device) (older open-pipe controller address 0 0 speed packet)))))

;; A device says who made it and what it is, what its interfaces are, and
;; is set up the first way that it offers (the request 9).
(defun describe-itself (device)
  (let ((whole (control device #x80 6 #x100 0 18)))
    (unless (>= (length whole) 18)
      (error "the device says ~D bytes of itself where there are 18" (length whole)))
    (setf (device-vendor device) (two whole 8)
          (device-product device) (two whole 10)
          (device-name device) (text device (svref whole 15))))
  (let ((head (control device #x80 6 #x200 0 9)))
    (unless (>= (length head) 9)
      (error "the device says ~D bytes of how it is set up where there are 9" (length head)))
    (let ((bytes (control device #x80 6 #x200 0 (two head 2))))
      (setf (device-interfaces device) (read-interfaces device bytes))
      (control device 0 9 (svref head 5) 0))))

;; What did not start is not left where it would answer in the place of
;; another device, at the address 0 or at one that is given out again: its
;; port is switched off, at a hub by the request 1 with 1 and at a
;; controller of an older kind in the port's register. A port of a
;; controller of the newest kind has no second device behind it to be
;; mistaken for.
(defun place-off (controller hub port)
  (handler-case
      (cond (hub
             (control hub #x23 1 1 port))
            ((not (eq (controller-kind controller) :xhci))
             (older port-off controller port)))
    (error () nil)))

;; Something hangs from a place: its port is reset, it is given an address
;; the way its controller does that, and it says what it is. The device,
;; which is among the controller's from then on; NIL when there is nothing
;; there for this controller.
(defun arrive (controller hub port)
  (let ((speed (place-raise controller hub port)) (device nil) (done nil))
    (when speed
      (unwind-protect
           (progn
             (when (> (depth hub) 5)
               (error "five hubs in a row are as many as there may be between a controller and a device"))
             (setq device (make-device :controller controller :hub hub :port port :speed speed))
             (if (eq (controller-kind controller) :xhci)
                 (xhci-address device)
                 (older-address device))
             (describe-itself device)
             (setq done t)
             device)
        (unless done
          (when device
            (forget device))
          (place-off controller hub port))))))

;; How often an endpoint is asked, as the controller counts it: 125
;; millionths of a second, doubled so many times (6.2.3.6). A device of the
;; faster kinds says it that way, less one; a slower one says thousandths
;; of a second.
(defun pace (speed often)
  (if (>= speed 3)
      (max 0 (min 15 (1- often)))
      (let ((doublings 3))
        (loop
          (when (or (= doublings 10) (> (ash 2 doublings) (* 8 (max 1 often))))
            (return doublings))
          (setq doublings (1+ doublings))))))

;; An endpoint of a device is opened: FOUND is what the device says of it,
;; (address attributes most interval). A controller of the newest kind is
;; told of it (the command 12), an older one opens a way to it. With a
;; FUNCTION it is one from which reports come, and has a page to put them.
(defun xhci-open (endpoint found)
  (let* ((device (endpoint-device endpoint)) (controller (device-controller device))
         (address (first found))
         (index (+ (* 2 (logand address 15)) (if (>= address 128) 1 0)))
         (kind (+ (logand (second found) 3) (if (>= address 128) 4 0)))
         (highest index))
    (dolist (other (device-endpoints device))
      (setq highest (max highest (endpoint-index other))))
    (setf (endpoint-index endpoint) index
          (endpoint-ring endpoint) (new-ring))
    (let ((input (fill-input device (logior 1 (ash 1 index)) highest)))
      (fill-endpoint device index kind (endpoint-most endpoint)
                     (if (= (logand (second found) 3) 3) (pace (device-speed device) (fourth found)) 0)
                     (endpoint-ring endpoint))
      (command controller (logand input #xffffffff) (ash input -32)
               (logior (ash 12 10) (ash (device-slot device) 24)) "to listen to a device"))))

(defun open-endpoint (interface found function held)
  (let* ((device (interface-device interface)) (controller (device-controller device))
         (address (first found))
         (endpoint (make-endpoint :device device :address address :most (max 1 (min (third found) 1024))
                                  :function function :held held))
         (done nil))
    (when (find-if (lambda (other) (= (endpoint-address other) address)) (device-endpoints device))
      (error "the USB device at ~A is listened to already at its endpoint ~D" (device-place device) address))
    (unwind-protect
         (progn
           (when function
             (setf (endpoint-buffer endpoint) (clara.unsafe:allocate-memory 1)))
           (if (eq (controller-kind controller) :xhci)
               (xhci-open endpoint found)
               (setf (endpoint-pipe endpoint)
                     (older open-pipe controller (device-address device) (logand address 15) (logand (second found) 3)
                            (device-speed device) (endpoint-most endpoint))))
           (setf (device-endpoints device) (cons endpoint (device-endpoints device)))
           (setq done t)
           endpoint)
      (unless done
        (when (endpoint-ring endpoint)
          (clara.unsafe:free-memory (ring-memory (endpoint-ring endpoint)) 1))
        (when (endpoint-buffer endpoint)
          (clara.unsafe:free-memory (endpoint-buffer endpoint) 1))))))

;; The endpoint of an interface from which reports come: the first that is
;; asked every so often (its attributes say 3) and gives bytes (bit 7 of
;; its address).
(defun reporting (interface)
  (find-if (lambda (endpoint) (and (>= (first endpoint) 128) (= (logand (second endpoint) 3) 3)))
           (interface-endpoints interface)))

;; Listen at the endpoint of an interface from which reports come. From
;; then on FUNCTION is called with a vector of the bytes of every report,
;; in the controller's thread. T, or an error when the interface has no
;; such endpoint.
(defun listen-at (interface function)
  (let ((found (reporting interface)))
    (unless found
      (error "the interface ~D of the USB device at ~A has nothing to listen at" (interface-number interface)
             (device-place (interface-device interface))))
    (ask (open-endpoint interface found function nil))
    t))

;; Open the two endpoints of an interface that carry bytes in bulk (their
;; attributes say 2), the one that gives bytes and the one that takes
;; them: a list of the two, in that order, for CARRY.
(defun carry-at (interface)
  (let ((in (find-if (lambda (endpoint) (and (>= (first endpoint) 128) (= (logand (second endpoint) 3) 2)))
                     (interface-endpoints interface)))
        (out (find-if (lambda (endpoint) (and (< (first endpoint) 128) (= (logand (second endpoint) 3) 2)))
                      (interface-endpoints interface))))
    (unless (and in out)
      (error "the interface ~D of the USB device at ~A has no two endpoints that carry bytes in bulk, one each way"
             (interface-number interface) (device-place (interface-device interface))))
    (list (open-endpoint interface in nil nil) (open-endpoint interface out nil nil))))

;; An endpoint that refused stands still, which is how a device says no to
;; bytes in bulk, until the controller is told to let it go on, as above,
;; and the device itself, by the request 1 at the endpoint (9.4.1 of the
;; USB specification). Both begin again with the first of the two marks
;; that packets are told apart by.
(defun clear-halt (endpoint)
  (let* ((device (endpoint-device endpoint)) (controller (device-controller device)))
    (when (eq (controller-kind controller) :xhci)
      (recover device (endpoint-index endpoint) (endpoint-ring endpoint) 14))
    (handler-case (control device 2 1 0 (endpoint-address endpoint))
      (error () nil))
    (unless (eq (controller-kind controller) :xhci)
      (older reset-toggle controller (endpoint-pipe endpoint)))))

;; One entry of the plain kind for bytes in bulk, which is at the most
;; 64 KiB that do not go across an address that is a multiple of that
;; (4.11.2.1): how many bytes went, or :REFUSED. An endpoint that does not
;; answer in time is stopped, so that nothing is written to the memory
;; later.
(defun xhci-carry (endpoint memory bytes)
  (let* ((device (endpoint-device endpoint)) (controller (device-controller device))
         (entry (ring-put (endpoint-ring endpoint) (logand memory #xffffffff) (ash memory -32) bytes
                          (logior (ash 1 10) 32 (if (>= (endpoint-address endpoint) 128) 4 0))))
         (answer nil))
    (w32 (+ (controller-doorbells controller) (* 4 (device-slot device))) (endpoint-index endpoint))
    (setq answer (handler-case (await controller (lambda () (answer-for controller entry))
                                      "to carry bytes to or from a device")
                   (error (condition)
                     (recover device (endpoint-index endpoint) (endpoint-ring endpoint) 15)
                     (error "~A" condition))))
    (cond ((or (= (second answer) 1) (= (second answer) 13))
           (- bytes (third answer)))
          ((= (second answer) 6)
           (clear-halt endpoint)
           :refused)
          (t
           (recover device (endpoint-index endpoint) (endpoint-ring endpoint) 14)
           (error "the USB device at ~A was to carry ~D bytes, and the controller says ~A"
                  (device-place device) bytes (said (second answer)))))))

(defun older-carry (endpoint memory bytes)
  (let* ((device (endpoint-device endpoint)) (controller (device-controller device))
         (outcome (older-run controller (endpoint-pipe endpoint)
                             (list (list (if (>= (endpoint-address endpoint) 128) :in :out) memory bytes))
                             "to carry bytes to or from a device")))
    (cond ((or (= (car outcome) 1) (= (car outcome) 13))
           (cdr outcome))
          ((= (car outcome) 6)
           (clear-halt endpoint)
           :refused)
          (t
           (error "the USB device at ~A was to carry ~D bytes, and the controller says ~A"
                  (device-place device) bytes (said (car outcome)))))))

;; BYTES bytes of the memory at MEMORY, which is page frames, go to a
;; device by an endpoint of CARRY-AT, or are fetched from it: how many went
;; or came, which is fewer when the device had no more to give. :REFUSED
;; when the device refused them, after which the endpoint is ready again.
;; They go in pieces of what a controller of the kind takes at once. This
;; is called in the controller's thread: IN-TURN.
(defun carry (endpoint memory bytes)
  (let* ((device (endpoint-device endpoint)) (controller (device-controller device)) (went 0))
    (when (device-gone device)
      (error "the USB device that was at ~A is gone" (device-place device)))
    (loop
      (when (>= went bytes)
        (return went))
      (let* ((at (+ memory went))
             (piece (min (- bytes went)
                         (case (controller-kind controller)
                           (:xhci (- 65536 (logand at 65535)))
                           (:ehci 16384)
                           (t 4096))))
             (moved (if (eq (controller-kind controller) :xhci)
                        (xhci-carry endpoint at piece)
                        (older-carry endpoint at piece))))
        (when (eq moved :refused)
          (return :refused))
        (setq went (+ went moved))
        (when (< moved piece)
          (return went))))))

;;; Who takes devices
;;;
;;; Whoever has a use for devices says so under a name, with two functions
;;; of a device: one that is called with every device that has arrived and
;;; said what it is, and one that is called with a device that has been
;;; taken away. Saying it again under the same name takes the place of
;;; what was said before, which is what a start does. START calls the
;;; first function with every device that it found, unless the taker says,
;;; with LATER, that it looks through DEVICES for those when its own turn
;;; to start comes: the disks do, which are started after the keyboards.

(defun take-devices (name arrival departure &optional later)
  (setq *takers* (append (remove-if (lambda (taker) (eq (car taker) name)) *takers*)
                         (list (list name arrival departure later))))
  name)

;; Every taker is told of a device, by the function of its that WHICH
;; picks, and what goes wrong there is said. With STARTING the takers that
;; look for themselves are passed over.
(defun announce (which device &optional starting)
  (dolist (taker *takers*)
    (let ((function (funcall which taker)))
      (when (and function (not (and starting (fourth taker))))
        (handler-case (funcall function device)
          (error (condition)
            (fresh-line)
            (format t "usb: the device at ~A is not in use: ~A~%" (device-place device) condition)))))))

(defun describe-device (device)
  (format nil "~A:~A ~A" (clara.pci:hex (device-vendor device) 4) (clara.pci:hex (device-product device) 4)
          (or (device-name device) "a device that gives itself no name")))

;;; Hubs
;;;
;;; A hub is a device with an interface of the class 9. It says how many
;;; ports it has in a descriptor of its class (the kind #x29, 11.23.2.1 of
;;; the USB specification: the ports in the byte at 2, and in the byte at 5
;;; how long a port takes to have power, counted in two thousandths of a
;;; second). Its ports have no power until they are given it. At its one
;;; endpoint it says that something happened: a report with a bit for every
;;; port, counted from 1, and bit 0 for the hub itself. It goes on saying
;;; so until the change is taken back, so the endpoint is not asked again
;;; before the ports that it named have been looked at.

(defun hub-p (device)
  (find-if (lambda (interface) (= (interface-class interface) 9)) (device-interfaces device)))

(defun hub-heard (hub news)
  (dotimes (port (1+ (or (device-ports hub) 0)))
    (when (and (< (ash port -3) (length news)) (bit-p (svref news (ash port -3)) (logand port 7)))
      (note-place (device-controller hub) hub port))))

;; What a hub says of itself, and not of a port: that its power or its
;; current is not what it was (the request 0 at the hub, and its changes
;; in the second word). Nothing is done about either, and both are taken
;; back, or the hub would speak of nothing else.
(defun hub-own (hub)
  (handler-case
      (let ((bytes (control hub #xa0 0 0 0 4)))
        (when (>= (length bytes) 4)
          (dotimes (bit 2)
            (when (bit-p (two bytes 2) bit)
              (control hub #x20 1 bit 0)))))
    (error () nil)))

;; Open a hub: how many ports it has, its endpoint, power for its ports,
;; and a look at each of them. The endpoint comes before anything behind
;; the hub is spoken to, since that is when a controller of the newest
;; kind is told that the device is a hub.
(defun open-hub (hub said)
  (let ((controller (device-controller hub)) (interface (hub-p hub)))
    (when (>= (device-speed hub) 4)
      (error "a hub of the fastest kind has no driver here; its ports for slower devices are a hub of their own"))
    (let ((bytes (control hub #xa0 6 #x2900 0 9)) (found (reporting interface)))
      (unless (and (>= (length bytes) 7) (plusp (svref bytes 2)))
        (error "it says ~D bytes of its ports, and of how many there are, where there are 7" (length bytes)))
      (unless found
        (error "it has no endpoint to say at what happens at its ports"))
      (setf (device-ports hub) (svref bytes 2)
            (device-think hub) (logand (ash (two bytes 3) -5) 3))
      (setf (device-news hub) (open-endpoint interface found (lambda (news) (hub-heard hub news)) t))
      (dotimes (i (device-ports hub))
        (control hub #x23 3 8 (1+ i)))
      (pause controller (max *power* (* 2 (svref bytes 5))))
      (dotimes (i (device-ports hub))
        (look controller hub (1+ i) said)))))

;; A device is taken away: what hangs from it goes first, when it is a hub.
;; Then whoever takes devices is told, and it is let go of.
(defun depart (device said)
  (dolist (other (controller-devices (device-controller device)))
    (when (eq (device-hub other) device)
      (depart other said)))
  (when said
    (fresh-line)
    (format t "usb: the device at ~A is gone: ~A~%" (device-place device) (describe-device device)))
  (announce #'third device)
  (forget device))

;; Look at a place, a port of the controller's own or of a hub: what
;; changed there is taken back, a device that is new arrives, and one that
;; is gone is let go of. A place that says it was plugged anew while a
;; device is known there has another device now. A device that did not
;; start is not tried again until its place says that: the place has more
;; to say while the device is being started, a reset that is done for one,
;; and each time would be another try. When SAID is true, the coming and
;; going is written out, and whoever takes devices is told: START does
;; both itself, later. A hub that has arrived is opened, and with that
;; what hangs from it arrives.
(defun look (controller hub port said)
  (handler-case
      (multiple-value-bind (present fresh) (place-look controller hub port)
        (when (and (null hub) (not present) fresh (eq (controller-kind controller) :uhci))
          (give-back controller port))
        (let ((device (device-at controller hub port)))
          (when (or (not present) fresh)
            (setf (controller-failed controller) (without-place hub port (controller-failed controller))))
          (when (and device (or (not present) fresh))
            (depart device said)
            (setq device nil))
          (when (and present (null device) (not (place-in hub port (controller-failed controller))))
            (setf (controller-failed controller) (cons (cons hub port) (controller-failed controller)))
            (setq device (arrive controller hub port))
            (setf (controller-failed controller) (without-place hub port (controller-failed controller)))
            (when device
              (when said
                (fresh-line)
                (format t "usb: a device at ~A: ~A~%" (device-place device) (describe-device device))
                (announce #'second device))
              (when (hub-p device)
                (handler-case (open-hub device said)
                  (error (condition)
                    (fresh-line)
                    (format t "usb: the hub at ~A is not in use: ~A~%" (device-place device) condition))))))))
    (error (condition)
      (fresh-line)
      (format t "usb: what is at ~A did not start: ~A~%" (place-text controller hub port) condition))))

;;; A controller of the newest kind
;;;
;;; Its registers (5.3) begin with what it is: how long that part is, in
;;; the first byte; at 4 how many devices it has slots for, in the lowest
;;; byte, and how many ports, in the highest; at 8 how many pages it wants
;;; for itself, in two pieces of five bits; at 16 a bit for contexts of 64
;;; bytes; at 20 and 24 where its doorbells and its interrupters are. After
;;; that part come the registers that it is run by (5.4): a command at 0,
;;; whose bit 0 runs it, bit 1 resets it and bit 2 lets it interrupt; its
;;; status at 4, where bit 0 says that it stands still and bit 11 that it
;;; is not ready; at #x18 where the ring of commands is; at #x30 where the
;;; table of the devices' contexts is; at #x38 how many slots are in use;
;;; and from #x400 on the ports.

;; Open a controller: stopped, reset, given its memory, an interrupt, and
;; started. The ring of events is one page, which a table of one row
;; names (6.5): the table is in the upper half of the page of contexts,
;; which the controller's 255 slots at the most leave free.
(defun open-xhci (pci)
  (clara.pci:enable pci)
  (let* ((base (clara.pci:map-registers pci 0 0 #x20))
         (structure (r32 (+ base 4)))
         (slots (logand structure 255))
         (ports (ash structure -24))
         (scratch (let ((more (r32 (+ base 8))))
                    (+ (* 32 (logand (ash more -21) 31)) (logand (ash more -27) 31))))
         (operational (clara.pci:map-registers pci 0 (logand (r32 base) 255) (+ #x400 (* 16 ports))))
         (runtime (+ (clara.pci:map-registers pci 0 (logand (r32 (+ base 24)) #xffffffe0) #x40) #x20))
         (doorbells (clara.pci:map-registers pci 0 (logand (r32 (+ base 20)) #xfffffffc) (* 4 (1+ slots))))
         (controller (make-controller :pci pci :name (clara.pci:location pci)
                                      :operational operational :runtime runtime :doorbells doorbells
                                      :ports ports :wide (bit-p (r32 (+ base 16)) 2)
                                      :kind :xhci :lock (clara:make-lock "usb")
                                      :quiet (clara:make-event "usb"))))
    (settle controller "was not ready" (lambda () (not (bit-p (r32 (+ operational 4)) 11))))
    (w32 operational (logand (r32 operational) #xfffffffe))
    (settle controller "did not stop" (lambda () (bit-p (r32 (+ operational 4)) 0)))
    (w32 operational 2)
    (settle controller "did not come out of its reset"
            (lambda () (and (not (bit-p (r32 operational) 1)) (not (bit-p (r32 (+ operational 4)) 11)))))
    ;; The interrupt comes before the memory: a controller that has none to give is left with nothing.
    (setf (controller-event controller) (clara.pci:message-interrupt pci 0))
    (setf (controller-table controller) (clara.unsafe:allocate-memory 1)
          (controller-input controller) (clara.unsafe:allocate-memory 1)
          (controller-commands controller) (new-ring)
          (controller-events controller) (clara.unsafe:allocate-memory 1))
    (let ((table (controller-table controller)) (events (controller-events controller)))
      ;; The pages that the controller wants for itself are named in a list that the first row of the table points at.
      (when (plusp scratch)
        (let ((list (clara.unsafe:allocate-memory (floor (+ (* 8 scratch) 4095) 4096)))
              (pages (clara.unsafe:allocate-memory scratch)))
          (dotimes (i scratch)
            (w64 (+ list (* 8 i)) (+ pages (* 4096 i))))
          (w64 table list)))
      (w32 (+ operational #x38) slots)
      (w64 (+ operational #x30) table)
      (w64 (+ operational #x18) (logior (ring-memory (controller-commands controller)) 1))
      (w64 (+ table 2048) events)
      (w32 (+ table 2056) 256)
      (w32 (+ runtime 8) 1)
      (w64 (+ runtime #x18) events)
      (w64 (+ runtime #x10) (+ table 2048))
      (w32 runtime 3)
      (w32 operational 5))
    (settle controller "did not start" (lambda () (not (bit-p (r32 (+ operational 4)) 0))))
    controller))

;; A controller of one of the two older kinds is opened by its own file. It
;; has no interrupt here, so the event that its thread waits for is
;; signalled by whoever has left work for it, and by nothing else.
(defun open-older (pci kind)
  (let ((host (if (eq kind :ehci) (clara.ehci:open-controller pci) (clara.uhci:open-controller pci))))
    (make-controller :pci pci :name (clara.pci:location pci) :kind kind :host host
                     :ports (if (eq kind :ehci) (clara.ehci:ports host) (clara.uhci:ports host))
                     :lock (clara:make-lock "usb") :event (clara:make-event "usb")
                     :quiet (clara:make-event "usb"))))

;; The controller of the kind EHCI that a controller of the kind UHCI is
;; beside, and the number of the UHCI one among the ones beside it: the
;; controllers beside one of the kind EHCI are the other USB controllers
;; of its PCI device that come before it, numbered from 0 in the order of
;; their functions (2.2.3 of the EHCI specification). NIL when there is
;; none.
(defun companion-of (controller)
  (let* ((pci (controller-pci controller)) (bus (clara.pci:device-bus pci))
         (slot (clara.pci:device-slot pci)) (part (clara.pci:device-part pci)))
    (flet ((beside-p (other)
             (and (= (clara.pci:device-bus other) bus) (= (clara.pci:device-slot other) slot))))
      (dolist (fast *controllers* nil)
        (when (and (eq (controller-kind fast) :ehci) (beside-p (controller-pci fast))
                   (> (clara.pci:device-part (controller-pci fast)) part))
          (return (values fast
                          (count-if (lambda (other)
                                      (and (beside-p other) (< (clara.pci:device-part other) part)
                                           (= (ash (clara.pci:device-kind other) -8) #x0c03)
                                           (< (logand (clara.pci:device-kind other) 255) #x20)))
                                    (clara.pci:devices)))))))))

;; A device is gone from a port of a controller of the kind UHCI, which
;; the controller of the kind EHCI beside it had handed on: that one takes
;; the port back. It is that controller's thread that does it, as
;; everything that speaks to the controller is, and nothing waits for it:
;; until that thread runs, it is done here.
(defun give-back (controller port)
  (multiple-value-bind (fast index) (companion-of controller)
    (let ((shared (and fast (older shared-port fast index port))))
      (when shared
        (let ((function (lambda () (older port-back fast shared))))
          (if (controller-thread fast)
              (let ((job (make-job :function function :event (clara:make-event "usb work"))))
                (clara:with-lock-held ((controller-lock fast))
                  (setf (controller-work fast) (append (controller-work fast) (list job))))
                (clara:signal-event (controller-event fast)))
              (funcall function)))))))

;;; The thread of a controller
;;;
;;; It takes in what the controller says, looks at the places where
;;; something happened, and does the work that other threads have left for
;;; it. With a controller of the newest kind it waits for the interrupt,
;;; and with nothing plugged, typed or asked it never wakes. One of an
;;; older kind is looked at: every hundredth of a second for the reports
;;; that came while a keyboard or a mouse is listened to, four times a
;;; second otherwise, and four times a second at its ports.

;; Call FUNCTION in the thread of the device's controller, when its turn
;; comes, and return what it returns: whatever speaks to a device after
;; the start goes this way. An error there is an error here. A thread that
;; is stopped while it waits goes on waiting until the function has
;; returned, or has been taken off the list unstarted: the memory that the
;; function works on is the waiting thread's to give back.
(defun in-turn (device function)
  (let ((controller (device-controller device)))
    (cond ((or (null (controller-thread controller)) (eq (clara:current-thread) (controller-thread controller)))
           (funcall function))
          (t
           (let ((job (make-job :function function :event (clara:make-event "usb work"))))
             (flet ((over ()
                      (or (job-done job)
                          (not (member controller *controllers*))
                          (not (clara:thread-alive-p (controller-thread controller))))))
               (clara:with-lock-held ((controller-lock controller))
                 (setf (controller-work controller) (append (controller-work controller) (list job))))
               (clara:signal-event (controller-event controller))
               (unwind-protect
                    (loop
                      (when (over)
                        (return))
                      (clara:wait-event (job-event job) 100))
                 (clara:with-lock-held ((controller-lock controller))
                   (when (member job (controller-work controller))
                     (setf (controller-work controller)
                           (remove-if (lambda (other) (eq other job)) (controller-work controller))
                           (job-done job) :unstarted)))
                 (loop
                   (when (over)
                     (return))
                   (clara:wait-event (job-event job) 100))))
             (unless (eq (job-done job) t)
               (error "the USB controller ~A is no longer at work, and what was left for it is not done"
                      (controller-name controller)))
             (when (job-condition job)
               (error "~A" (job-condition job)))
             (job-value job))))))

(defun do-work (controller)
  (loop
    (let ((job nil))
      (clara:with-lock-held ((controller-lock controller))
        (setq job (car (controller-work controller)))
        (setf (controller-work controller) (cdr (controller-work controller))))
      (when (null job)
        (return))
      (handler-case (setf (job-value job) (funcall (job-function job)))
        (error (condition)
          (setf (job-condition job) condition)))
      (setf (job-done job) t)
      (clara:signal-event (job-event job)))))

;; The places on the way to a device are looked at, from the controller's
;; own port on, for as long as the device is still there: when a hub was
;; pulled out, what hangs from it goes with it and is not asked about.
(defun look-down (controller device)
  (when (device-hub device)
    (look-down controller (device-hub device)))
  (unless (device-gone device)
    (look controller (device-hub device) (device-port device) t)))

;; The reports that have come at a controller of an older kind. One read
;; of its count of frames comes first, which costs nothing and is what the
;; controller of the tests moves by. An endpoint that no longer answers
;; has mostly lost its device: the way to the device is looked at before
;; anything is said of it.
(defun poll (controller)
  (older frame controller)
  (let ((silent nil))
    (dolist (device (controller-devices controller))
      (dolist (endpoint (device-endpoints device))
        (when (and (endpoint-function endpoint) (endpoint-asked endpoint))
          (let ((outcome (older outcome controller (endpoint-pipe endpoint))))
            (when outcome
              (cond ((or (= (car outcome) 1) (= (car outcome) 13))
                     (report endpoint (car outcome) (- (endpoint-most endpoint) (cdr outcome))))
                    (t
                     (setf (endpoint-asked endpoint) nil)
                     (setq silent (cons (cons endpoint (car outcome)) silent)))))))))
    (dolist (entry silent)
      (let ((device (endpoint-device (car entry))))
        (look-down controller device)
        (unless (device-gone device)
          (report (car entry) (cdr entry) 0))))))

;; The places where something happened are looked at, a hub's own news
;; taken back, and then every hub is asked for the next of its news.
(defun look-around (controller)
  (loop
    (when (null (controller-changed controller))
      (return))
    (let* ((place (car (controller-changed controller))) (hub (car place)) (port (cdr place)))
      (setf (controller-changed controller) (cdr (controller-changed controller)))
      (cond ((null hub)
             (when (<= 1 port (controller-ports controller))
               (look controller nil port t)))
            ((zerop port)
             (hub-own hub))
            (t
             (look controller hub port t)))))
  (dolist (device (controller-devices controller))
    (let ((news (device-news device)))
      (when (and news (not (endpoint-asked news)))
        (ask news)))))

;; Is a device listened to whose reports are wanted soon, a keyboard's or
;; a mouse's? A hub's can wait.
(defun listening-p (controller)
  (find-if (lambda (device)
             (find-if (lambda (endpoint)
                        (and (endpoint-function endpoint) (endpoint-asked endpoint) (not (endpoint-held endpoint))))
                      (device-endpoints device)))
           (controller-devices controller)))

(defun serve (controller)
  (let ((newest (eq (controller-kind controller) :xhci)))
    (loop
      (do-work controller)
      (cond (newest
             (take-events controller))
            (t
             (poll controller)
             (when (>= (controller-looked controller) *watch*)
               (setf (controller-looked controller) 0)
               (dotimes (i (controller-ports controller))
                 (look controller nil (1+ i) t)))))
      (look-around controller)
      (cond (newest
             (clara:wait-event (controller-event controller)))
            (t
             (let ((wait (if (listening-p controller) 10 *watch*)))
               (clara:wait-event (controller-event controller) wait)
               (setf (controller-looked controller) (+ (controller-looked controller) wait))))))))

;; Find the USB controllers among the PCI devices (the class 12, the
;; subclass 3), open the ones of the kinds that are driven here (the last
;; byte says which: #x30 the newest, #x20 EHCI, #x00 UHCI), and find what
;; hangs from their ports. Those of the kind EHCI come first: such a
;; controller has the ports that it shares with the slower ones beside it
;; until it hands a slow device on, and what it has handed on is there for
;; the others to find. Then whoever takes devices is told of every one
;; that was found, and only then is a thread started for each controller:
;; until it runs, this thread is the one that speaks to the controller. A
;; controller that an earlier start left is another machine's, and its
;; thread is stopped when it is of this one. Last, every function of
;; *AFTER-START* is called, without arguments, in this thread: that is how
;; a taker of devices that looks through them itself in a start of its
;; own hears of a start that was typed at the prompt.
(defun start ()
  (dolist (controller *controllers*)
    (when (and (controller-thread controller) (clara:thread-alive-p (controller-thread controller)))
      (clara:destroy-thread (controller-thread controller))))
  (setq *controllers* nil)
  (dolist (fast '(t nil))
    (dolist (pci (clara.pci:devices))
      (when (and (= (ash (clara.pci:device-kind pci) -8) #x0c03)
                 (if (= (logand (clara.pci:device-kind pci) 255) #x20) fast (not fast)))
        (let* ((byte (logand (clara.pci:device-kind pci) 255))
               (kind (case byte (#x30 :xhci) (#x20 :ehci) (#x00 :uhci) (t nil))))
          (if (null kind)
              (format t "usb: ~A is a USB controller of an older kind~A, which has no driver here~%"
                      (clara.pci:location pci) (if (= byte #x10) " (OHCI)" ""))
              (handler-case
                  (let ((controller (if (eq kind :xhci) (open-xhci pci) (open-older pci kind))))
                    (setq *controllers* (append *controllers* (list controller)))
                    (dotimes (i (controller-ports controller))
                      (look controller nil (1+ i) nil))
                    (format t "usb: ~A is a USB controller~A: ~D ports, and at them ~D devices~%"
                            (controller-name controller)
                            (case kind (:ehci " of the kind EHCI") (:uhci " of the kind UHCI") (t ""))
                            (controller-ports controller) (length (controller-devices controller)))
                    (dolist (device (controller-devices controller))
                      (format t "usb:   port ~A ~A~%" (way-text device) (describe-device device))))
                (error (condition)
                  (format t "usb: ~A did not start: ~A~%" (clara.pci:location pci) condition))))))))
  (dolist (device (devices))
    (announce #'second device t))
  (dolist (controller *controllers*)
    (let ((controller controller))
      (setf (controller-thread controller)
            (clara::%own-thread (lambda () (serve controller))
                               :name (concatenate 'string "usb " (controller-name controller))))))
  ;; Whoever has to know of a start that the controllers have had is told last: a taker that looks
  ;; through the devices itself, when its own start has been and gone (issue #349).
  (dolist (function *after-start*)
    (handler-case (funcall function)
      (error (condition)
        (fresh-line)
        (format t "usb: what was to follow the start did not: ~A~%" condition))))
  *controllers*)
