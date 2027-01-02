;;;; windows.lisp: the window manager
;;;;
;;;; Windows on the screen: each is a surface that its program draws on
;;;; (lisp/draw.lisp), inside a frame with a title that this file draws.
;;;; They lie over one another, the one on top has the focus, which is
;;;; where the keys go, and the pointer picks one, moves one by its title
;;;; and closes one by the box in it. Along the top of the screen is the
;;;; launcher: a bar whose button lists the applications there are, and
;;;; starts the one that is picked, in a thread of its own. An application
;;;; is defined in the world, or it is a file that is loaded when it is
;;;; first picked, and can be unloaded again. Under the applications the
;;;; list has the commands: things that are done and open no window, such
;;;; as shutting the machine down (lisp/system.lisp). A name stands in the
;;;; list where it was defined, and MOVE-UP and MOVE-DOWN take it elsewhere.
;;;; What is cut or copied in one window is there for every other: one text,
;;;; CLIPBOARD, which the programs of the windows write and read. And what
;;;; the pointer takes hold of in one window can be let go in another: a
;;;; text again, which the program of the first says (CARRY) and the program
;;;; of the second is told.
;;;; The bar has the title of every window, in the order in which the
;;;; windows were opened, each on the ground that the band of its window has:
;;;; lit for the one that has the focus, dim for the others on the screen. A
;;;; click on a title brings its window to the top, where it has the focus,
;;;; however many windows lie over it.
;;;; A window can be put away and brought back, and be given another size.
;;;; Its band has a box for each beside the one that closes it: one that
;;;; minimizes the window, which leaves the screen while its program goes
;;;; on, and whose title stands on the bar's own ground from then on, where
;;;; a click brings it back; and one that maximizes it, as large as the screen
;;;; under the bar, and gives it the size that it had when it is clicked
;;;; again. The right and the lower edge of a frame, and the corner
;;;; between them, are taken hold of like the band, and what moves with the
;;;; pointer then is the outline of the size that the window is to have.
;;;; The size of a window is its program's to give, since the program draws
;;;; on it: the window manager says which size is wished for, and the
;;;; program answers (NEW-SURFACE). A window whose program takes no other
;;;; size keeps the one that it was opened with.
;;;; What the bar, the list and the titles say is written in a font of
;;;; outlines (lisp/type.lisp), and in the console's letters on a machine
;;;; that has no such font. The applications whose windows are cells of text
;;;; ask here which font that text is in (TEXT-FONT).
;;;; The right-hand end of the bar says what this system is and, after that,
;;;; the day and the time: a clock, which a thread of its own asks every
;;;; second (*CLOCK*).
;;;;
;;;; Nothing here draws on the screen. What the screen is to show is put
;;;; together on a surface of the same size, out of sight: the desk, the
;;;; windows from the lowest to the topmost, the launcher's list, and the
;;;; pointer over them all. Only the rectangles that have changed are put
;;;; together again, and those are then copied to the screen, so nothing is
;;;; ever seen half drawn, and the pointer needs no memory of what is under
;;;; it.
;;;;
;;;; A window's surface is its program's: the thread that opened the window
;;;; draws on it, says when it has (SHOW), and closes it. This file only
;;;; reads it. Everything else that is here, the windows there are, their
;;;; order, the surface that the screen is put together on and the screen
;;;; itself, is touched with the lock held, by whichever thread it is: a
;;;; program's, or the thread of a keyboard or a mouse, which is where
;;;; KEY-TYPED and POINTER-MOVED are called (lisp/input.lisp).
;;;;
;;;; START takes the screen from the console, which goes on with the serial
;;;; port, and STOP gives it back. A world that is saved while the window
;;;; manager runs starts in it: RESUME, which the substrate calls at every
;;;; boot.
;;;;
;;;; This file loads under SBCL as well, where lisp/host/ stands in for the
;;;; machine, and the tests there hold every pixel of the screen against
;;;; what the windows should come to.

(defpackage "CLARA.WINDOWS"
  (:use "COMMON-LISP")
  (:export "START" "STOP" "RESUME" "RUNNING-P"
           "OPEN-WINDOW" "CLOSE-WINDOW" "SHOW" "WINDOW-P" "WINDOW-TITLE" "WINDOW-SURFACE" "WINDOW-POSITION"
           "MOVE-WINDOW" "RAISE-WINDOW" "RENAME-WINDOW" "NEXT-EVENT" "WINDOWS" "FOCUSED-WINDOW"
           "WINDOW-SIZE" "RESIZE-WINDOW" "NEW-SURFACE" "MINIMIZE-WINDOW" "MAXIMIZE-WINDOW" "RESTORE-WINDOW" "MINIMIZED-WINDOWS"
           "DEFINE-APPLICATION" "INSTALL-APPLICATION" "UNLOAD-APPLICATION" "REMOVE-APPLICATION"
           "APPLICATIONS" "LAUNCH" "LOAD-APPLICATION" "PACKAGE-APPLICATION" "*APPLICATION-DIRECTORY*"
           "DEFINE-COMMAND" "REMOVE-COMMAND" "COMMANDS"
           "MOVE-UP" "MOVE-DOWN" "*OPENS*" "DEFINE-SETTING" "REMOVE-SETTING" "UNFINISHED" "*FONT*" "*TEXT-FONT*" "TEXT-FONT" "CLIPBOARD" "HIGHLIGHT" "*HIGHLIGHT*" "*SOUGHT*"
           "CARRY" "*CLOCK*" "DAY-AND-TIME" "REDRAW" "KEY-TYPED" "POINTER-MOVED" "WHEEL-TURNED" "*DOUBLE-CLICK*" "*CATEGORIES*"))
(in-package "CLARA.WINDOWS")

(defstruct window
  title    ; a string, for its frame
  surface  ; what its program draws on: the inside of the window; NIL once it has been closed
  x y      ; where the inside's upper left corner is on the screen
  width    ; of the inside, in pixels
  height
  key      ; a function of a character's code, called for what is typed while the window has the focus, or NIL
  pointer  ; a function of a place on the inside and the buttons, called when a button goes down or up there, or NIL
  drag     ; a function of a place and the buttons, called when the pointer moves while the left button is still down
           ;   that went down on the inside: the place is counted from the inside's corner, and can lie outside it; or NIL
  drop     ; a function of a place and a text, called when the left button comes up on the inside while the pointer
           ;   carries that text, from this window or from another (CARRY); or NIL
  click    ; a function of a place on the inside and a count, called when the left button goes down there for the second
           ;   or the third time in a row, at one place and within *DOUBLE-CLICK*, after POINTER was told of it; or NIL
  wheel    ; a function of a number of steps, called when the wheel of a mouse turns while the pointer is on the window:
           ;   above zero for a wheel that turns away from the hand; or NIL
  close    ; a function of no arguments, called when the close box is clicked; without one there is no box
  resize   ; a function of a width and a height, called when the inside is wished to be that large, by an edge of the
           ;   frame or by the box that maximizes: the program answers with NEW-SURFACE. Without one the window keeps
           ;   the size that it was opened with, and has no such box
  unfinished ; a function of no arguments that says what its program has not finished, in words, or NIL: see UNFINISHED
  thread   ; the thread that opened it, whose it is to draw on and to close
  open     ; it is on the screen
  closing  ; its close box was clicked, and CLOSE called
  boxes    ; the boxes that its band has, from the right: of :CLOSE, :MAXIMIZE and :MINIMIZE (BOXES)
  wish     ; what was wished for and the program has not answered yet: (x y width height kept), where the window goes
           ;   when its program gives it a size, and what KEPT is from then on
  kept     ; of a window that was maximized: (x y width height), where it was before that, and how large
  events   ; of a window that keeps what happens to it for NEXT-EVENT: what did and was not taken yet, the oldest first,
  events-lock
  happened) ;   and the event that says there is some

;;; The layout, in pixels. A frame is a line around the inside and a band
;;; above it: 21 rows from the top of the frame to the inside with the
;;; letters that the system comes with, the title in them, and at their
;;; right-hand end the boxes: the one that closes the window, and to the
;;; left of it the one that maximizes it and the one that minimizes it. The
;;; bar, a line of the launcher's list and the band are as high as a line
;;; of the window manager's letters needs, and no lower than they are with
;;; letters of 16 rows: BAR-HEIGHT, ITEM-HEIGHT and BAND-HEIGHT (issue #177).
;;; The bar's button is as wide as its word needs: BUTTON-WIDTH.
(defconstant +gap+ 16)      ; between two things that the bar's right-hand end says
(defconstant +fair+ 72)     ; the narrowest place that the bar gives a window while it still says its name and clock (issue #368)
(defconstant +slot+ 144)    ; the title of a window has a place in the bar that is this wide at the most
(defconstant +carried+ 160) ; what the pointer carries is said beside it in so many pixels at the most
(defconstant +narrow+ 48)   ; and this wide at the least: when the room is short, the last place stands for the rest
(defconstant +box+ 16)      ; a box of the band is this wide, and as high as the band
(defconstant +hold+ 24)     ; so much of a band is left beside the boxes, to take the window by
(defconstant +edge+ 4)      ; so far outside the line of a frame the pointer still has hold of that edge,
(defconstant +corner+ 12)   ; and so far from the corner along either edge it has hold of both
(defconstant +least+ 24)    ; an inside that the pointer gives another size stays this high at the least
(defconstant +size-step+ 32) ; Alt with + or - changes the size of the focused window by so many pixels (issue #744)
(defconstant +events-limit+ 1024) ; what happens to a window and waits to be taken; what happens past that is dropped
(defconstant +slack+ 3)     ; a pointer that is nearer than this to where its button went down has not been dragged yet

(defvar *lock* (clara:make-lock "windows"))
(defvar *running* nil)      ; the window manager has the screen; in a world that was saved: it had
(defvar *back* nil)         ; the surface that the screen is put together on
(defvar *windows* nil)      ; the windows on the screen, the topmost first: that one has the focus
(defvar *minimized* nil)    ; the windows that were minimized, the one that has been away longest first
(defvar *made* nil)         ; every window that was opened and not closed, on the screen or not, the newest first:
                            ;   the bar has their titles the other way round
(defvar *dirty* nil)        ; rectangles of the screen that are to be put together again, none over another
(defvar *applications* nil) ; the applications there are, in the order of the launcher's list
(defvar *commands* nil)     ; and under them the commands, each (name . function), in that order
(defvar *defined* 0)        ; how many applications were defined in this world, for the number of the next
(defvar *arranged* nil)     ; a line of the list was moved: its order is the user's, and goes on to the system that comes next
(defvar *opens* (list "REPL")) ; the names of the applications that START launches, in this order: the REPL when none is one
(defvar *holding* nil)      ; START launches nothing: a world that is made after an upgrade launches them later (OPEN-FIRST)
(defvar *setting-lines* nil) ; the lines of Settings, in the order that they were defined: DEFINE-SETTING
(defvar *keeper* nil)       ; what writes down what is set, in /home/settings.lisp (lisp/system.lisp), or NIL: KEEP
(defvar *application-directory* nil) ; where the file of an application is that was installed by a bare name, or NIL
(defvar *loading* (clara:make-lock "applications")) ; the file of one application is loaded at a time
(defvar *launched* nil)     ; the threads that LAUNCH made
(defvar *launching* nil)    ; in the thread of an application: the event that LAUNCH waits for, until its window is open
(defvar *opened* 0)         ; how many windows were opened, for where the next one goes
(defvar *menu* nil)         ; the launcher's list is open: T, or the name of the category whose sub-menu is open too
(defvar *picked* nil)       ; the line of the open list that the keys picked, by its number from 0, or NIL (issue #355)
(defvar *picked-sub* nil)   ; and the line of its open sub-menu that they picked, or NIL
(defvar *categories*        ; the categories of the launcher's list, each (name application ...): an application that one
  '(("Development" "REPL" "Emma")   ; of them names is in the sub-menu of that category, the first that names it, and
    ("Internet" "Ares" "Violet")    ; not in the list itself. A category that has no application of the list has no
    ("Science" "Sara")              ; line. With NIL the list has every application, as it had before 0.0.319
    ("System" "Jaid" "Settings" "Console" "Emoji" "Parker"))) ;   (Julio's issue #104)
(defvar *drag* nil)         ; (window dx . dy): the window that the pointer has by its frame, and where it took hold
(defvar *held* nil)         ; (window x y dragged carried): the window on whose inside the left button went down and is down
                            ;   still, where on the screen that was, whether the pointer has been further from there since,
                            ;   and the text that the pointer carries from that window, or NIL: CARRY
(defvar *sizing* nil)       ; (window part width height dx dy x y told): the window that the pointer has by an edge of its
                            ;   frame, which edge, how large its inside would be if the button came up now, how far from the
                            ;   edge the pointer took hold, where the inside's corner would be, and the last (width height x y)
                            ;   that its program was told, or NIL
(defvar *double-click* 500) ; so many milliseconds at the most lie between two presses of the left button that are a
                            ;   double click, or between the second and a third. NIL: no press is the second of two
(defvar *clicked* nil)      ; (time x y count): when the left button last went down, in milliseconds, where on the screen,
                            ;   and the how-manieth press in a row that was
(defvar *now* nil)          ; a function that says the time in milliseconds, for the tests; NIL is the machine's clock
(defvar *pointer-x* 0)      ; where the pointer was last said to be,
(defvar *pointer-y* 0)
(defvar *buttons* 0)        ; and its buttons
(defvar *shape* nil)        ; which picture the pointer is drawn as: NIL is the arrow, and the parts that SIZING-P names are
                            ;   the ones for an edge of a frame that the pointer has hold of, or would have if its button went down
(defvar *carried* nil)      ; what the pointer shows beside it of the text that it carries: (words takes text), CARRIED-LOOK,
                            ;   or NIL. Only SETTLE sets it, as it sets *SHAPE*
(defvar *name* "")          ; the system and its version, for the right-hand end of the bar
(defvar *clock* 'day-and-time) ; what makes the words of the bar's clock: a function of a time, the seconds since 1900 began
                            ;   in Greenwich, that gives a string, or the name of one; NIL for a bar without a clock
(defvar *time* nil)         ; what the clock said last, which is what the bar says after the system's name; NIL: nothing
(defvar *timekeeper* nil)   ; the thread that asks the clock
(defvar *beat* 1)           ; how many seconds what the clock said holds: its thread asks it whenever the time can be
                            ;   divided by that. With NIL there START makes no such thread, and the time is told by
                            ;   whoever calls TELL-TIME: the tests, whose screens nothing may draw on unasked
(defvar *mute* nil)         ; the clock that failed and was said to have, so that it is said once and not every second
(defvar *follow* (clara:make-event "follow")) ; woken when a window has the button and the pointer is held past its edge (issue #161)
(defvar *follower* nil)     ; the thread that tells that window again every so often while that lasts, so it goes on by itself;
                            ;   it waits on *FOLLOW* at rest, so it costs nothing then. With NIL for *BEAT* START makes none
(defvar *font* (list "Sans" 13)) ; what the bar, the list and the titles are written in: a font of outlines, said as
                            ;   CLARA.TYPE:FONT is told, its name, its size and what else it takes, in a list; or such a
                            ;   font itself; or NIL for the console's letters. START reads it, and REDRAW again.
(defvar *letters* nil)      ; that font, as START found it, or NIL: the console's letters
(defvar *text-font* nil)    ; what the windows that are cells of text are written in, a terminal's, an editor's, a list's:
                            ;   said like *FONT*. A window reads it as it opens: TEXT-FONT
(defvar *clipboard* "")     ; the text that was cut or copied last, in whichever window: CLIPBOARD
(defvar *highlight* (list 48 64 112)) ; what highlighted text stands on, its red, green and blue: HIGHLIGHT
(defvar *sought* nil)       ; the text that was looked for last in a window of Emma, in whichever: a string, or NIL

;; Pixels, which are the screen's to say: made of colours by START.
(defvar *desk* 0)   ; behind everything
(defvar *paper* 0)  ; the bar, the list, the inside of a new window, and the title of the window that has the focus
(defvar *ink* 0)    ; the text on those, and the pointer
(defvar *lit* 0)    ; the frame of the window that has the focus
(defvar *dim* 0)    ; and of the others
(defvar *dark* 0)   ; the pointer's edge

;; The pointer: an arrow of 12 by 19 pixels whose tip is the place that it
;; points at. Its edge is one picture and what is within the edge another,
;; so that it shows on anything.
(defvar *arrow-edge*
  (vector #b100000000000 #b110000000000 #b101000000000 #b100100000000 #b100010000000 #b100001000000
          #b100000100000 #b100000010000 #b100000001000 #b100000000100 #b100000000010 #b100000011111
          #b100010010000 #b100110010000 #b101001001000 #b110001001000 #b000000100100 #b000000100100
          #b000000011000))
(defvar *arrow-fill*
  (vector #b000000000000 #b000000000000 #b010000000000 #b011000000000 #b011100000000 #b011110000000
          #b011111000000 #b011111100000 #b011111110000 #b011111111000 #b011111111100 #b011111100000
          #b011101100000 #b011001100000 #b010000110000 #b000000110000 #b000000011000 #b000000011000
          #b000000000000))

;; And its other pictures, for the edges of a frame that give a window
;; another size: arrows that point the two ways in which the edge goes,
;; across for the left-hand and the right-hand one, down for the upper and
;; the lower one, and both for a corner. The place that such a picture points at is
;; its middle. The edge of each is the pixels around what is within it.
(defvar *across-edge*
  (vector #b000111000111000 #b001101000101100 #b011001000100110 #b110001111100011 #b100000000000001
          #b110001111100011 #b011001000100110 #b001101000101100 #b000111000111000))
(defvar *across-fill*
  (vector #b000000000000000 #b000010000010000 #b000110000011000 #b001110000011100 #b011111111111110
          #b001110000011100 #b000110000011000 #b000010000010000 #b000000000000000))
(defvar *down-edge*
  (vector #b000111000 #b001101100 #b011000110 #b110000011 #b100000001 #b111101111 #b000101000 #b000101000
          #b000101000 #b111101111 #b100000001 #b110000011 #b011000110 #b001101100 #b000111000))
(defvar *down-fill*
  (vector #b000000000 #b000010000 #b000111000 #b001111100 #b011111110 #b000010000 #b000010000 #b000010000
          #b000010000 #b000010000 #b011111110 #b001111100 #b000111000 #b000010000 #b000000000))
(defvar *corner-edge*
  (vector #b1111111000000 #b1000001000000 #b1000011000000 #b1000110000000 #b1001011000000 #b1011101100000
          #b1110110110111 #b0000011011101 #b0000001101001 #b0000000110001 #b0000001100001 #b0000001000001
          #b0000001111111))
(defvar *corner-fill*
  (vector #b0000000000000 #b0111110000000 #b0111100000000 #b0111000000000 #b0110100000000 #b0100010000000
          #b0000001000000 #b0000000100010 #b0000000010110 #b0000000001110 #b0000000011110 #b0000000111110
          #b0000000000000))
;; The same picture the other way round, for the upper right corner and the
;; lower left one (issue #366).
(defvar *slant-edge*
  (vector #b0000001111111 #b0000001000001 #b0000001100001 #b0000000110001 #b0000001101001 #b0000011011101
          #b1110110110111 #b1011101100000 #b1001011000000 #b1000110000000 #b1000011000000 #b1000001000000
          #b1111111000000))
(defvar *slant-fill*
  (vector #b0000000000000 #b0000000111110 #b0000000011110 #b0000000001110 #b0000000010110 #b0000000100010
          #b0000001000000 #b0100010000000 #b0110100000000 #b0111000000000 #b0111100000000 #b0111110000000
          #b0000000000000))

;; The picture that the pointer is drawn as, by what *SHAPE* says: its edge,
;; what is within the edge, how wide the two are, and how far to the right
;; of the picture's corner and how far below it the place is that it points
;; at. Five values.
(defun picture ()
  (case *shape*
    ((:right :left) (values *across-edge* *across-fill* 15 7 4))
    ((:bottom :top) (values *down-edge* *down-fill* 9 4 7))
    ((:corner :top-left) (values *corner-edge* *corner-fill* 13 6 6))
    ((:top-right :bottom-left) (values *slant-edge* *slant-fill* 13 6 6))
    (t (values *arrow-edge* *arrow-fill* 12 0 0))))

;;; What is dirty
;;;
;;; Whatever changes what the screen should show says which rectangle of
;;; it, and SETTLE puts those together again. Two that lie over each other
;;; become the one around both, so that little is painted twice.

(defun damaged (left top right bottom)
  (let ((left (max left 0)) (top (max top 0))
        (right (min right (clara.draw:surface-width *back*)))
        (bottom (min bottom (clara.draw:surface-height *back*))))
    (when (and (< left right) (< top bottom))
      (let ((others *dirty*) (apart nil) (grown t))
        ;; Whatever it lies over becomes part of it, and then it may lie over more.
        (loop
          (unless grown
            (return))
          (setq grown nil
                apart nil)
          (dolist (other others)
            (if (and (< (first other) right) (< left (third other)) (< (second other) bottom) (< top (fourth other)))
                (setq left (min left (first other))
                      top (min top (second other))
                      right (max right (third other))
                      bottom (max bottom (fourth other))
                      grown t)
                (setq apart (cons other apart))))
          (setq others apart))
        (setq *dirty* (cons (list left top right bottom) others))))))

;; The frame of a window and all that is in it.
(defun window-damaged (window)
  (damaged (1- (window-x window)) (- (window-y window) (band-height))
           (+ (window-x window) (window-width window) 1) (+ (window-y window) (window-height window) 1)))

(defun pointer-damaged ()
  (multiple-value-bind (edge fill width dx dy) (picture)
    (declare (ignore fill))
    (damaged (- *pointer-x* dx) (- *pointer-y* dy) (+ (- *pointer-x* dx) width) (+ (- *pointer-y* dy) (length edge))))
  ;; And the text beside it, when it carries one.
  (when *carried*
    (multiple-value-bind (left top width height) (carried-box)
      (damaged left top (+ left width) (+ top height)))))

;; The bar, from its button on: what the windows are called, and what its
;; right-hand end says.
(defun bar-damaged ()
  (damaged (button-width) 0 (clara.draw:surface-width *back*) (bar-height)))

;; The outline of the size that a window is being given, when there is one:
;; where the frame of the window would lie.
(defun outline-damaged ()
  (when *sizing*
    (let ((x (car (nthcdr 6 *sizing*))) (y (car (nthcdr 7 *sizing*))))
      (damaged (1- x) (- y (band-height)) (+ x (caddr *sizing*) 1) (+ y (cadddr *sizing*) 1)))))

;;; Putting the screen together

;; The font that SAID says: NIL is none, a font is itself, and a list is
;; what CLARA.TYPE:FONT is told, a name, a size, and the rest of what it
;; takes.
(defun font-said (said)
  (cond ((null said) nil)
        ((clara.type:font-p said) said)
        ((and (consp said) (consp (cdr said)))
         (apply #'clara.type:font said))
        (t
         (error "a font is said as CLARA.TYPE:FONT is told, its name and its size in a list, and ~S is not that" said))))

;; The font that *FONT* asks for, or NIL, which is the console's letters:
;; when none is asked for, and when the one that is cannot be had, which is
;; said once.
(defun letters ()
  (handler-case (font-said *font*)
    (error (condition)
      (format t "windows: ~A, so the letters are the console's~%" condition)
      nil)))

;; The font that a window which is cells of text is written in: the one
;; that *TEXT-FONT* asks for, or NIL, which is the console's letters, when
;; none is asked for, and when the one that is cannot be had, which is said.
;; A terminal asks as it opens, and so do the applications that show a text
;; or a list.
(defun text-font ()
  (handler-case (font-said *text-font*)
    (error (condition)
      (format t "windows: ~A, so the text of the window is in the console's letters~%" condition)
      nil)))

;; How wide STRING is in the letters of the bar, the list and the titles,
;; and how high a line of them.
(defun label-width (string)
  (clara.draw:text-width string *letters*))

(defun label-height ()
  (if *letters*
      (+ (clara.type:font-ascent *letters*) (clara.type:font-descent *letters*))
      clara.font:+height+))

;; How high the launcher's bar is, a line of its list, and the band of a
;; window, from the top of its frame to its inside: 4 rows more than a line
;; of the letters, 5 for the band, and 20, 20 and 21 at the least, which is
;; what letters of 16 rows give.
(defun bar-height ()
  (max 20 (+ 4 (label-height))))

(defun item-height ()
  (max 20 (+ 4 (label-height))))

(defun band-height ()
  (max 21 (+ 5 (label-height))))

;; And how wide the bar's button is, at its left-hand end: 112 pixels, or
;; as many as its word needs and 16 more.
(defvar *button-of* (cons :none 0))   ; the letters that the width was measured in, and the width

(defun button-width ()
  (unless (eq *letters* (car *button-of*))
    (setq *button-of* (cons *letters* (max 112 (+ 16 (label-width "Applications"))))))
  (cdr *button-of*))

;; STRING in those letters, from X on, halfway up the strip of HEIGHT rows
;; that begins at TOP.
(defun label (x top height string color)
  (clara.draw:draw-text *back* x (+ top (floor (- height (label-height)) 2)) string color nil *letters*))

;; What the right-hand end of the bar says, and where each of it begins:
;; from the right, what time it is, when a clock has said so, and before
;; that what this system is, each where there is room left to say it. A
;; list of (x . words), the leftmost first. When the places of the windows
;; would be narrower than +FAIR+ pixels, the name of the system goes first,
;; and then the clock (issue #368).
(defun bar-words ()
  (let ((count (length (bar-windows))))
    (dolist (said (list (list *time* *name*) (list *time*)) nil)
      (let ((words (words-from said)))
        (when (or (zerop count) (>= (- (words-end words) (button-width)) (* count +fair+)))
          (return words))))))

;; SAID from the right, each where there is room left to say it, as
;; BAR-WORDS gives them; and where the places of the windows end, before
;; such WORDS.
(defun words-from (said)
  (let ((end (- (clara.draw:surface-width *back*) 8)) (found nil))
    (dolist (words said found)
      (when words
        (let ((x (- end (label-width words))))
          (when (>= x (button-width))
            (setq found (cons (cons x words) found)
                  end (- x +gap+))))))))

(defun words-end (words)
  (if words (- (car (car words)) +gap+) (- (clara.draw:surface-width *back*) 8)))

;; The windows whose titles the bar has: every one that is on the screen
;; or was minimized, in the order in which they were opened. A title keeps
;; its place while other windows come to the top and leave it, and moves to
;; the left when a window that was opened before its own is closed.
(defun bar-windows ()
  (let ((found nil))
    (dolist (window *made* found)
      (when (or (window-open window) (member window *minimized*))
        (setq found (cons window found))))))

;; The windows have their titles in the bar, between its button and what
;; its right-hand end says: each in a place of its own, which a click
;; brings the window to the top from. The places are as wide as one
;; another, +SLOT+ pixels, or less when there are more windows than the bar
;; has room for at that, and no less than +NARROW+. When even that leaves
;; too little room, the last place stands for the windows that have none of
;; their own, and says how many they are: a click on it brings each of them
;; to the top in turn. Three values: how wide a place is, 0 when there is
;; no window or no room; the windows that have a place of their own; and
;; the ones that the last place stands for, or NIL (issue #368).
(defun bar-places ()
  (let* ((windows (bar-windows)) (count (length windows))
         (room (- (words-end (bar-words)) (button-width))))
    (cond ((or (zerop count) (< room +narrow+))
           (values 0 nil nil))
          ((>= (floor room count) +narrow+)
           (values (min +slot+ (floor room count)) windows nil))
          (t
           (let ((places (floor room +narrow+)))
             (values (floor room places) (subseq windows 0 (1- places)) (nthcdr (1- places) windows)))))))

;; What the place of the bar at X is for: a window, :MORE for the last
;; place when it stands for the windows that have none, or NIL.
(defun slot-at (x)
  (multiple-value-bind (wide windows more) (bar-places)
    (and (plusp wide) (>= x (button-width))
         (let ((index (floor (- x (button-width)) wide)))
           (cond ((< index (length windows)) (nth index windows))
                 ((and more (= index (length windows))) :more))))))

;; The window that a click on the last place brings to the top: of the
;; windows that it stands for, the one after the window that has the focus
;; when that is one of them, and the first of them otherwise.
(defun next-of-more ()
  (multiple-value-bind (wide windows more) (bar-places)
    (declare (ignore wide windows))
    (let ((after (cdr (member (car *windows*) more))))
      (if (and *windows* (member (car *windows*) more) after)
          (car after)
          (car more)))))

(defun paint-desk ()
  (let ((width (clara.draw:surface-width *back*)))
    (clara.draw:fill-rectangle *back* 0 (bar-height) width (- (clara.draw:surface-height *back*) (bar-height)) *desk*)
    (clara.draw:fill-rectangle *back* 0 0 width (bar-height) *paper*)
    (label 8 0 (bar-height) "Applications" *ink*)
    (dolist (words (bar-words))
      (label (car words) 0 (bar-height) (cdr words) *ink*))
    ;; A line before the title of each window, and the title, cut short
    ;; where the next place begins. The title of a window that is on the
    ;; screen stands on the ground that the band of the window has, lit or
    ;; dim, and in the band's letters; one that was minimized has no band,
    ;; and its title stands on the bar's own ground. The last place, when it
    ;; stands for the windows that have none, says how many they are, on the
    ;; lit ground when the window that has the focus is one of them.
    (multiple-value-bind (wide windows more) (bar-places)
      (let ((x (button-width)))
        (when (plusp wide)
          (dolist (window windows)
            (let ((lit (eq window (car *windows*))) (open (window-open window)))
              (clara.draw:fill-rectangle *back* x 4 1 (- (bar-height) 8) *dim*)
              (when (> wide 12)
                (when open
                  (clara.draw:fill-rectangle *back* (+ x 4) 2 (- wide 6) (- (bar-height) 4) (if lit *lit* *dim*)))
                (clara.draw:with-clip (*back* (+ x 8) 0 (- wide 12) (bar-height))
                  (label (+ x 8) 0 (bar-height) (window-title window) (if lit *paper* *ink*)))))
            (setq x (+ x wide)))
          (when more
            (let ((lit (and *windows* (member (car *windows*) more))))
              (clara.draw:fill-rectangle *back* x 4 1 (- (bar-height) 8) *dim*)
              (when lit
                (clara.draw:fill-rectangle *back* (+ x 4) 2 (- wide 6) (- (bar-height) 4) *lit*))
              (clara.draw:with-clip (*back* (+ x 8) 0 (- wide 12) (bar-height))
                (label (+ x 8) 0 (bar-height) (format nil "+~D" (length more)) (if lit *paper* *ink*))))))))))

;; The boxes that the band of WINDOW has, from the right: the one that
;; closes it, when it has a function for that; the one that maximizes it,
;; when its program gives it other sizes; and the one that minimizes it.
;; The close box is there however narrow the window is, as it always was,
;; and each of the others when the band keeps +HOLD+ pixels beside the
;; boxes, to take the window by.
(defun boxes (window)
  (let ((boxes (and (window-close window) (list :close))))
    (dolist (box (if (window-resize window) '(:maximize :minimize) '(:minimize)) boxes)
      (when (<= (+ +hold+ (* +box+ (1+ (length boxes)))) (window-width window))
        (setq boxes (append boxes (list box)))))))

;; What a box of the band shows.
(defun sign (box)
  (case box
    (:close "x")
    (:maximize "+")
    (t "-")))

;; A window: its frame, lit when it has the focus, its title, cut short
;; where the boxes begin, the boxes, and its inside, as its program last
;; drew it.
(defun paint-window (window lit)
  (let ((x (window-x window)) (y (window-y window)) (width (window-width window)) (height (window-height window))
        (frame (if lit *lit* *dim*)) (text (if lit *paper* *ink*)) (boxes (window-boxes window)))
    (clara.draw:fill-rectangle *back* (1- x) (- y (band-height)) (+ width 2) (band-height) frame)
    (clara.draw:fill-rectangle *back* (1- x) y 1 height frame)
    (clara.draw:fill-rectangle *back* (+ x width) y 1 height frame)
    (clara.draw:fill-rectangle *back* (1- x) (+ y height) (+ width 2) 1 frame)
    (clara.draw:with-clip (*back* (+ x 3) (- y (band-height)) (- width 6 (* +box+ (length boxes))) (band-height))
      (label (+ x 3) (- y (band-height)) (band-height) (window-title window) text))
    (let ((right (+ x width)))
      (dolist (box boxes)
        (let ((sign (sign box)))
          (label (- right (floor (+ +box+ (label-width sign)) 2)) (- y (band-height)) (band-height) sign text))
        (setq right (- right +box+))))
    (clara.draw:copy-rectangle (window-surface window) 0 0 width height *back* x y)))

;; The outline of the size that a window is being given by an edge of its
;; frame: a line where the frame would lie.
(defun paint-outline ()
  (clara.draw:draw-rectangle *back* (1- (car (nthcdr 6 *sizing*))) (- (car (nthcdr 7 *sizing*)) (band-height))
                             (+ (caddr *sizing*) 2) (+ (cadddr *sizing*) (band-height) 1) *ink*))

;; The launcher's list: the categories that have applications, one to a
;; line, under the bar; under them the applications that are in no
;; category; and under those the commands, with a line between the
;; applications and the commands. A category has a mark at the right-hand
;; end of its line, and a sub-menu with its applications, which lies beside
;; the list, from the category's line down, while the category is the one
;; that is open (Julio's issue #104).

;; Is NAME among NAMES, in letters of either case? NAMES is what somebody
;; wrote into *CATEGORIES*: what is no list of strings names nothing.
(defun named-p (name names)
  (loop
    (unless (consp names)
      (return nil))
    (when (and (stringp (car names)) (string-equal name (car names)))
      (return t))
    (setq names (cdr names))))

;; The categories that have something to list, in their order: each (name
;; application ...), with the applications of the list that it names, in the
;; order of the list. An application is in the first category that names it.
(defun categories ()
  (let ((found nil) (taken nil) (rest *categories*))
    (loop
      (unless (consp rest)
        (return))
      (let ((category (car rest)) (members nil))
        (when (and (consp category) (stringp (car category)))
          (dolist (application *applications*)
            (when (and (not (member application taken)) (named-p (application-name application) (cdr category)))
              (setq members (cons application members)
                    taken (cons application taken))))
          (when members
            (setq found (cons (cons (car category) (reverse members)) found)))))
      (setq rest (cdr rest)))
    (reverse found)))

;; The lines of the list, from the top: (:CATEGORY name application ...),
;; (:APPLICATION . application) for one that is in no category, and
;; (:COMMAND . command).
(defun menu-lines ()
  (let* ((categories (categories)) (taken nil) (lines nil))
    (dolist (category categories)
      (setq taken (append (cdr category) taken)
            lines (cons (cons :category category) lines)))
    (dolist (application *applications*)
      (unless (member application taken)
        (setq lines (cons (cons :application application) lines))))
    (dolist (command *commands*)
      (setq lines (cons (cons :command command) lines)))
    (reverse lines)))

(defun line-name (line)
  (case (car line)
    (:category (cadr line))
    (:application (application-name (cdr line)))
    (t (car (cdr line)))))

(defun menu-names ()
  (mapcar #'line-name (menu-lines)))

;; A category's line has room for its mark behind its name.
(defun menu-width ()
  (let ((width (button-width)))
    (dolist (line (menu-lines) width)
      (setq width (max width (+ 16 (label-width (line-name line)) (if (eq (car line) :category) 16 0)))))))

;; The sub-menu that is open: the applications of its category, where its
;; upper left corner is, and how wide and how high it is: five values, or
;; NIL when none is open. It lies beside the list, from the line of its
;; category down, and no lower than the screen has room for.
(defun sub-menu ()
  (and (stringp *menu*)
       (let ((index 0) (found nil))
         (dolist (line (menu-lines))
           (when (and (eq (car line) :category) (string= (cadr line) *menu*))
             (setq found line)
             (return))
           (setq index (1+ index)))
         (and found
              (let* ((members (cddr found)) (width 64) (height (* (item-height) (length members))))
                (dolist (application members)
                  (setq width (max width (+ 16 (label-width (application-name application))))))
                (values members (menu-width)
                        (max (bar-height) (min (+ (bar-height) (* (item-height) index)) (- (clara.draw:surface-height *back*) height)))
                        width height))))))

;; The application of the open sub-menu that a place is on, or NIL.
(defun sub-menu-at (x y)
  (multiple-value-bind (members left top width height) (sub-menu)
    (and members (<= left x) (< x (+ left width)) (<= top y) (< y (+ top height))
         (nth (floor (- y top) (item-height)) members))))

(defun menu-damaged ()
  (damaged 0 (bar-height) (menu-width) (+ (bar-height) (* (item-height) (length (menu-lines)))))
  (multiple-value-bind (members left top width height) (sub-menu)
    (when members
      (damaged left top (+ left width) (+ top height)))))

;; The line that the keys picked stands on the lit ground, inside the
;; list's edge, in the colour of paper (issue #355).
(defun paint-menu ()
  (let* ((lines (menu-lines)) (width (menu-width)) (height (* (item-height) (length lines))) (y (bar-height)) (above 0)
         (index 0))
    (clara.draw:fill-rectangle *back* 0 (bar-height) width height *paper*)
    (dolist (line lines)
      (let ((picked (eql index *picked*)))
        (when picked
          (clara.draw:fill-rectangle *back* 1 y (- width 2) (item-height) *lit*))
        (label 8 y (item-height) (line-name line) (if picked *paper* *ink*))
        (when (eq (car line) :category)
          (label (- width 16) y (item-height) ">" (if picked *paper* *ink*))))
      (unless (eq (car line) :command)
        (setq above (1+ above)))
      (setq y (+ y (item-height))
            index (1+ index)))
    (when (and (plusp above) (< above (length lines)))
      (clara.draw:fill-rectangle *back* 0 (+ (bar-height) (* (item-height) above)) width 1 *ink*))
    (clara.draw:draw-rectangle *back* 0 (bar-height) width height *ink*)
    (multiple-value-bind (members left top wide high) (sub-menu)
      (when members
        (clara.draw:fill-rectangle *back* left top wide high *paper*)
        (let ((index 0))
          (dolist (application members)
            (let ((picked (eql index *picked-sub*)))
              (when picked
                (clara.draw:fill-rectangle *back* (1+ left) top (- wide 2) (item-height) *lit*))
              (label (+ left 8) top (item-height) (application-name application) (if picked *paper* *ink*)))
            (setq top (+ top (item-height))
                  index (1+ index))))
        (clara.draw:draw-rectangle *back* left (- top high) wide high *ink*)))))

;; The pointer moved while the list is open, with no button down. Over the
;; line of a category, the sub-menu of that category is the one that is
;; open. Over any other line of the list, none is. Anywhere else, on the
;; sub-menu for one, nothing changes. The lock is held.
(defun menu-hover (x y)
  (let ((line (and (< -1 x (menu-width)) (>= y (bar-height)) (nth (floor (- y (bar-height)) (item-height)) (menu-lines)))))
    (when line
      (let ((open (if (eq (car line) :category) (cadr line) t)))
        (unless (equal open *menu*)
          (menu-damaged)
          (setq *menu* open
                *picked-sub* nil)
          (menu-damaged))))))

;;; What the pointer carries, beside it (issue #190)
;;;
;;; While the pointer carries a text (CARRY), the text stands to the right
;;; of the arrow, on a ground of paper, in the letters of the bar: in ink
;;; where the place under the pointer would take it, which is the inside of
;;; a window that was opened to be told (DROP), and in the dim colour of the
;;; frames where it would not. A text that is wider than +CARRIED+ pixels
;;; keeps its end, after three dots: the name of a file at the end of a long
;;; path. The text is part of the pointer, the last layer.

;; The text that the pointer carries, or NIL.
(defun carried ()
  (and *held* (car (nthcdr 4 *held*))))

;; What the pointer is to show of what it carries: (words takes text), or
;; NIL when it carries nothing. The words of a text that it showed already
;; are not worked out again. The lock is held.
(defun carried-look ()
  (let ((text (carried)))
    (and text
         (list (if (eq text (caddr *carried*)) (car *carried*) (carried-words text))
               (multiple-value-bind (window part) (window-at *pointer-x* *pointer-y*)
                 (and window (eq part :inside) (window-drop window) t))
               text))))

;; TEXT, or as much of its end as fits in +CARRIED+ pixels after three dots.
(defun carried-words (text)
  (if (<= (label-width text) +carried+)
      text
      (let ((from 1))
        (loop
          (let ((words (concatenate 'string "..." (subseq text from))))
            (when (or (<= (label-width words) +carried+) (>= from (length text)))
              (return words)))
          (setq from (1+ from))))))

;; Where the ground of the words is, its upper left corner, and how wide
;; and how high it is: four values, from *CARRIED*.
;; Right of the arrow and a little lower, or left of it where the screen
;; ends before the text does, and higher at the lower edge: the text stays
;; on the screen.
(defun carried-box ()
  (let ((width (+ 8 (label-width (car *carried*)))) (height (item-height))
        (right (+ *pointer-x* 14)) (low (+ *pointer-y* 2)))
    (values (if (<= (+ right width) (clara.draw:surface-width *back*))
                right
                (max 0 (- *pointer-x* 2 width)))
            (min low (max 0 (- (clara.draw:surface-height *back*) height)))
            width height)))

(defun paint-pointer ()
  (when *carried*
    (multiple-value-bind (left top width height) (carried-box)
      (clara.draw:fill-rectangle *back* left top width height *paper*)
      (label (+ left 4) top height (car *carried*) (if (cadr *carried*) *ink* *dim*))))
  (multiple-value-bind (edge fill width dx dy) (picture)
    (clara.draw:draw-bitmap *back* (- *pointer-x* dx) (- *pointer-y* dy) edge width *dark*)
    (clara.draw:draw-bitmap *back* (- *pointer-x* dx) (- *pointer-y* dy) fill width *ink*)))

;; Is all of the rectangle on the inside of WINDOW?
(defun covers-p (window left top right bottom)
  (and (<= (window-x window) left) (<= (window-y window) top)
       (>= (+ (window-x window) (window-width window)) right)
       (>= (+ (window-y window) (window-height window)) bottom)))

;; Is any of it on WINDOW, its frame included?
(defun touches-p (window left top right bottom)
  (and (< (- (window-x window) 1) right) (< left (+ (window-x window) (window-width window) 1))
       (< (- (window-y window) (band-height)) bottom) (< top (+ (window-y window) (window-height window) 1))))

;; What the screen should show in a rectangle of it, put together and then
;; shown. The topmost window whose inside takes in all of the rectangle
;; hides what is below it, the desk too: what a program draws in the window
;; that has the focus costs a copy, however many windows there are.
(defun compose (left top right bottom)
  (clara.draw:with-clip (*back* left top (- right left) (- bottom top))
    (let ((layers nil) (hidden nil))
      (dolist (window *windows*)
        (setq layers (cons window layers))
        (when (covers-p window left top right bottom)
          (setq hidden t)
          (return)))
      (unless hidden
        (paint-desk))
      (dolist (window layers) ; the lowest first
        (when (touches-p window left top right bottom)
          (paint-window window (eq window (car *windows*))))))
    (when *sizing*
      (paint-outline))
    (when *menu*
      (paint-menu))
    (paint-pointer))
  (clara.draw:show *back*))

;; Everything that is dirty is put together again. A rectangle is forgotten
;; when it has been, and not before: a thread that is stopped in the middle
;; of one leaves it for whoever settles next. The pointer's picture is
;; looked at first: it goes by what is under the pointer, which may be
;; something else by now though the pointer has not moved.
(defun settle ()
  (let ((shape (shape)))
    (unless (eq shape *shape*)
      (pointer-damaged)
      (setq *shape* shape)
      (pointer-damaged)))
  (let ((look (carried-look)))
    (unless (equal look *carried*)
      (pointer-damaged)
      (setq *carried* look)
      (pointer-damaged)))
  (loop
    (let ((rectangle (car *dirty*)))
      (unless rectangle
        (return))
      (compose (first rectangle) (second rectangle) (third rectangle) (fourth rectangle))
      (setq *dirty* (cdr *dirty*)))))

;;; Windows

;; A window stays where its band can be got hold of: below the launcher's
;; bar, and with some of it on the screen.
(defun place (window x y)
  (setf (window-x window) (max (- 24 (window-width window)) (min x (- (clara.draw:surface-width *back*) 24)))
        (window-y window) (max (+ (bar-height) (band-height)) (min y (- (clara.draw:surface-height *back*) 4)))))

;; Where a window that nobody tells where to go begins, along one way of
;; the screen: at AT, the place of its turn, when its SIZE pixels and its
;; frame lie on the screen there; as far back as it must be to lie on the
;; screen, when it fits at all between LEAST and ROOM, where the screen
;; ends; and at FIRST, the place of the first turn, when it does not fit
;; (issue #183).
(defun lie-on (at size least room first)
  (cond ((<= (+ at size 1) room) at)
        ((<= (+ least size 1) room) (- room size 1))
        (t first)))

;; WINDOW, when it is one that is on the screen. The lock is held.
(defun on-screen (window)
  (unless (window-p window)
    (error "~S is not a window" window))
  (unless (and *running* (window-open window))
    (error "the window ~S is not on the screen" (window-title window)))
  window)

;; It comes to the top, and has the focus: its title in the bar is the one
;; that is lit from now on.
(defun raise (window)
  (unless (eq window (car *windows*))
    (window-damaged (car *windows*))
    (setq *windows* (cons window (remove window *windows*)))
    (window-damaged window)
    (bar-damaged)))

;; It leaves the screen, and the one below it has the focus.
(defun unlink (window)
  (let ((top (eq window (car *windows*))))
    (setf (window-open window) nil)
    (setq *windows* (remove window *windows*))
    (when (eq (car *drag*) window)
      (setq *drag* nil))
    (when (eq (car *held*) window)
      (setq *held* nil))
    (when (eq (car *sizing*) window)
      (when *running*
        (outline-damaged))
      (setq *sizing* nil))
    (when *running*
      (window-damaged window)
      (bar-damaged)
      (when (and top *windows*)
        (window-damaged (car *windows*)))
      (settle))))

;; A new window, on top of the others and with the focus: its inside is
;; WIDTH by HEIGHT pixels, the colour of paper, and is the surface that
;; WINDOW-SURFACE gives. It is the window of the thread that opens it: that
;; thread draws on the surface, shows what it has drawn, and closes the
;; window. KEY, POINTER and CLOSE are functions that are called for what
;; is typed while the window has the focus, for a button of the pointer
;; that goes down or up on its inside, and for a click on its close box,
;; which it has when CLOSE is given. They are called in the thread of the
;; keyboard or of the mouse, so they hand on what they are told and do not
;; draw. DRAG is a function like POINTER, which is called when the pointer
;; moves while the left button is still down that went down on the inside,
;; once it has left the place where that was: with where it is now, counted
;; from the inside's corner, which can be a place outside the window. DROP
;; is a function of a place on the inside and a text, which is called when
;; the left button comes up there while the pointer carries that text
;; (CARRY). CLICK is a function of a place on the inside and a count,
;; which is called when the left button goes down there for the second or
;; the third time in a row: at one place, and no later than *DOUBLE-CLICK*
;; milliseconds after the press before it. POINTER has been told of that
;; press by then. WHEEL is a function of a number of steps, which is called
;; when the wheel of a mouse turns while the pointer is on the window: above
;; zero for a wheel that turns away from the hand, below zero for one that
;; turns towards it. With
;; EVENTS the window has the three for itself, and keeps what
;; they are told until its program asks: NEXT-EVENT; with a DRAG that is
;; not NIL it keeps the moves as well, with a DROP what is let go on
;; it, with a CLICK the second and the third press, and with a WHEEL the
;; steps of the wheel. UNFINISHED is a
;; function that says, when it is asked, what the window's program still
;; holds that would be lost if the window went now, in a few words, or NIL
;; for nothing: a text that is not saved. It is asked before the machine is
;; shut down, in whatever thread does that. RESIZE is a function of a width
;; and a height, which is called when the inside of the window is wished to
;; be that large: by whoever takes an edge of its frame, or clicks the box
;; that maximizes it. The window is as it was until its program answers,
;; with NEW-SURFACE, in the thread that draws on it; with EVENTS and a
;; RESIZE that is not NIL the window keeps the wish for its program. A
;; window without RESIZE keeps the size that it is opened with.
(defun open-window (title width height &key x y key pointer drag drop click wheel close resize events unfinished)
  (unless (stringp title)
    (error "the title of a window is a string, and ~S is not one" title))
  (unless (and (integerp width) (>= width 24))
    (error "a window is 24 pixels wide or more, for its band to be got hold of, and ~S is not" width))
  (let* ((surface (clara.draw:allocate-surface width height))
         (window (make-window :title title :surface surface :width width :height height
                              :key key :pointer pointer :drag drag :drop drop :click click :wheel wheel
                              :close close :resize resize
                              :unfinished unfinished :thread (clara:current-thread)))
         (opened nil))
    (when events
      (setf (window-events-lock window) (clara:make-lock "events")
            (window-happened window) (clara:make-event "events")
            (window-key window) (lambda (code) (post window (list :key code)))
            (window-pointer window) (lambda (x y buttons) (post window (list :pointer x y buttons)))
            (window-drag window) (and drag (lambda (x y buttons) (post-last window :drag (list x y buttons))))
            (window-drop window) (and drop (lambda (x y text) (post window (list :drop x y text))))
            (window-click window) (and click (lambda (x y count) (post window (list :click x y count))))
            (window-wheel window) (and wheel (lambda (steps) (post-steps window steps)))
            (window-resize window) (and resize (lambda (width height) (post-last window :resize (list width height))))
            (window-close window) (lambda () (post window (list :close)))))
    (setf (window-boxes window) (boxes window))
    (unwind-protect
         (clara:with-lock-held (*lock*)
           (unless *running*
             (error "there is no window manager to open a window with: (clara.windows:start) starts it"))
           (clara.draw:fill-rectangle surface 0 0 width height *paper*)
           (clara.draw:take-damage surface)
           (let ((step (* 24 (mod *opened* 8))) (first (+ 64 (- (+ (bar-height) (band-height)) 41))))
             (place window (or x (lie-on (+ 40 step) width 1 (clara.draw:surface-width *back*) 40))
                    (or y (lie-on (+ first step) height (+ (bar-height) (band-height)) (clara.draw:surface-height *back*)
                                  first))))
           (setq *opened* (1+ *opened*))
           (when *windows*
             (window-damaged (car *windows*)))
           (setf (window-open window) t)
           (setq *windows* (cons window *windows*)
                 *made* (cons window *made*)
                 opened t)
           (window-damaged window)
           (bar-damaged)
           (settle))
      (unless opened
        (clara.draw:free-surface surface)))
    ;; For LAUNCH, which waits for the application's window.
    (when *launching*
      (clara:signal-event *launching*)
      (setq *launching* nil))
    window))

;; The window leaves the screen, and its surface is freed: by the thread
;; that opened it, which is the one that may be drawing on it, or by
;; anybody once that thread is no more.
(defun close-window (window)
  (unless (window-p window)
    (error "~S is not a window" window))
  (unless (or (eq (window-thread window) (clara:current-thread))
              (not (clara:thread-alive-p (window-thread window))))
    (error "the window ~S is for ~S to close, the thread that draws on it" (window-title window)
           (window-thread window)))
  (let ((surface nil))
    (clara:with-lock-held (*lock*)
      (when (window-open window)
        (unlink window))
      (when (member window *minimized*)
        (setq *minimized* (remove window *minimized*))
        (when *running*
          (bar-damaged)
          (settle)))
      (setq surface (window-surface window)
            *made* (remove window *made*))
      (setf (window-surface window) nil))
    (when surface
      (clara.draw:free-surface surface)))
  nil)

;; What its program has drawn on the window's surface since it was last
;; shown reaches the screen, as far as the window can be seen. NIL when
;; nothing was drawn, or the window is not on the screen.
(defun show (window)
  (unless (window-p window)
    (error "~S is not a window" window))
  (unless (window-surface window)
    (error "the window ~S was closed" (window-title window)))
  (let ((damage (clara.draw:take-damage (window-surface window))) (shown nil))
    (clara:with-lock-held (*lock*)
      (when (and *running* (window-open window))
        (dolist (rectangle damage)
          (let ((left (+ (window-x window) (first rectangle))) (top (+ (window-y window) (second rectangle))))
            (damaged left top (+ left (third rectangle)) (+ top (fourth rectangle))))
          (setq shown t))
        (settle)))
    shown))

;;; What happens to a window, for a program that waits for it
;;;
;;; A window that was opened with EVENTS keeps what it is told, in the order
;;; in which it was: (:KEY code) for what was typed while it had the focus,
;;; a character's code or the code of a key that types none
;;; (lisp/input.lisp); (:POINTER x y buttons) for a button that went down or
;;; up on its inside, with the place there; and (:CLOSE) for a click on its
;;; close box. A window that was opened with a DRAG as well keeps
;;; (:DRAG x y buttons) for the pointer that has moved with the left button
;;; held down, and one that was opened with a DROP keeps (:DROP x y text)
;;; for a text that the pointer carried and let go on its inside. One that
;;; was opened with a CLICK keeps (:CLICK x y count) for a press of the left
;;; button that is the second or the third in a row, after the (:POINTER x y
;;; buttons) of that press, and one that was opened with a WHEEL keeps
;;; (:WHEEL steps) for the wheel of a mouse. Its
;;; program takes them one at a time, in a thread of its own, where it can
;;; draw. And one that was opened with a RESIZE keeps (:RESIZE width height)
;;; for the size that its inside is wished to have, which its program
;;; answers with NEW-SURFACE.

(defun post (window event)
  (clara:with-lock-held ((window-events-lock window))
    (when (< (length (window-events window)) +events-limit+)
      (setf (window-events window) (append (window-events window) (list event)))))
  (clara:signal-event (window-happened window)))

;; The pointer was dragged, or another size is wished for: an event of that
;; KIND, with what it SAYS. Where the pointer is now is all that a drag
;; says, and the size that is wished for last is the one that counts, so an
;; event of the kind that nobody has taken yet, and that nothing has
;; happened since, is told the new place or size: a program that is busy
;; finds one move, the last, and one wish.
(defun post-last (window kind says)
  (let ((kept nil))
    (clara:with-lock-held ((window-events-lock window))
      (let ((last (car (last (window-events window)))))
        (when (and last (eq (car last) kind))
          (rplacd last says)
          (setq kept t))))
    (if kept
        (clara:signal-event (window-happened window))
        (post window (cons kind says)))))

;; The wheel turned by so many steps. The steps of a wheel that nobody has
;; taken yet, and that nothing has happened since, are added to: a program
;; that is busy finds one event, with all the steps.
(defun post-steps (window steps)
  (let ((kept nil))
    (clara:with-lock-held ((window-events-lock window))
      (let ((last (car (last (window-events window)))))
        (when (and last (eq (car last) :wheel))
          (rplaca (cdr last) (+ (cadr last) steps))
          (setq kept t))))
    (if kept
        (clara:signal-event (window-happened window))
        (post window (list :wheel steps)))))

;; The next thing that happened to WINDOW, waited for when nothing has: for
;; so many milliseconds, after which it is NIL, or for as long as it takes.
(defun next-event (window &optional milliseconds)
  (unless (and (window-p window) (window-happened window))
    (error "~S is not a window that keeps what happens to it: OPEN-WINDOW with :EVENTS makes one" window))
  (loop
    (let ((event (clara:with-lock-held ((window-events-lock window))
                   (let ((event (car (window-events window))))
                     (setf (window-events window) (cdr (window-events window)))
                     event))))
      (when event
        ;; The box has been heard, and the next click on it is told again.
        (when (eq (car event) :close)
          (clara:with-lock-held (*lock*)
            (setf (window-closing window) nil)))
        (return event)))
    (unless (clara:wait-event (window-happened window) milliseconds)
      (return nil))))

;; The window has another title from now on.
(defun rename-window (window title)
  (unless (window-p window)
    (error "~S is not a window" window))
  (unless (stringp title)
    (error "the title of a window is a string, and ~S is not one" title))
  (clara:with-lock-held (*lock*)
    (setf (window-title window) title)
    (when (and *running* (window-open window))
      (damaged (1- (window-x window)) (- (window-y window) (band-height))
               (+ (window-x window) (window-width window) 1) (window-y window)))
    ;; The bar has the title too, and has it of a window that was minimized.
    (when (and *running* (or (window-open window) (member window *minimized*)))
      (bar-damaged)
      (settle)))
  title)

;; Where the inside's upper left corner is on the screen: two values. They
;; are read with the lock, as they are written with it: NEW-SURFACE gives a
;; window its size and then its place, and whoever asked between the two
;; without the lock saw a window of the new size where the old one lay
;; (issue #386). So a thread that has seen the new size here finds the new
;; place too. The lock is not held by whoever calls this.
(defun window-position (window)
  (clara:with-lock-held (*lock*)
    (values (window-x window) (window-y window))))

;; How wide the inside is and how high, in pixels: two values, read with the
;; lock like the place.
(defun window-size (window)
  (clara:with-lock-held (*lock*)
    (values (window-width window) (window-height window))))

;; The window goes there, as far as a window can go, and where it is then
;; is what comes back.
(defun move-window (window x y)
  (clara:with-lock-held (*lock*)
    (on-screen window)
    (window-damaged window)
    (place window x y)
    (window-damaged window)
    (settle))
  (window-position window))

;; The window comes to the top and has the focus. One that was minimized is
;; on the screen again for that.
(defun raise-window (window)
  (clara:with-lock-held (*lock*)
    (if (and *running* (window-p window) (member window *minimized*))
        (come-back window)
        (raise (on-screen window)))
    (settle))
  window)

;; The windows on the screen, the topmost first, which has the focus.
(defun windows ()
  (clara:with-lock-held (*lock*)
    (copy-list *windows*)))

;; The windows that were minimized, the one that has been away longest
;; first.
(defun minimized-windows ()
  (clara:with-lock-held (*lock*)
    (copy-list *minimized*)))

;; What the programs of the windows have not finished: for every window
;; that says so, the window and what it says, the topmost first, and after
;; the ones on the screen the ones that were minimized. A function that
;; fails has nothing to say.
(defun unfinished ()
  (let ((found nil))
    (dolist (window (append (windows) (minimized-windows)) (reverse found))
      (let ((says (and (window-unfinished window) (ignore-errors (funcall (window-unfinished window))))))
        (when (stringp says)
          (setq found (cons (cons window says) found)))))))

;;; Away, and back
;;;
;;; A window that is minimized leaves the screen and nothing else: its
;;; program goes on, draws on its surface as before, and is told nothing.
;;; What is typed is for the window that is on top then. Its title stays
;;; where it is in the bar, on the bar's own ground from then on, and a
;;; click there brings the window back, on top of the others and as its
;;; program has drawn it by then; so does RAISE-WINDOW.

;; The window leaves the screen, and its title in the bar loses its ground.
;; The lock is held.
(defun minimize (window)
  (setq *minimized* (append *minimized* (list window)))
  (bar-damaged)
  (unlink window))

;; And it is on the screen again, on top, with the focus. The lock is held.
(defun come-back (window)
  (setq *minimized* (remove window *minimized*))
  (bar-damaged)
  (when *windows*
    (window-damaged (car *windows*)))
  (setf (window-open window) t)
  (setq *windows* (cons window *windows*))
  (window-damaged window))

;; WINDOW, when it is one that the window manager has, on the screen or
;; minimized. The lock is held.
(defun present (window)
  (unless (window-p window)
    (error "~S is not a window" window))
  (unless (and *running* (or (window-open window) (member window *minimized*)))
    (error "the window ~S is not on the screen" (window-title window)))
  window)

;; The window leaves the screen. A click on its title in the bar brings
;; the window back, as RAISE-WINDOW and RESTORE-WINDOW do. Its program goes
;; on.
(defun minimize-window (window)
  (clara:with-lock-held (*lock*)
    (when (window-open (present window))
      (minimize window)))
  window)

;;; Another size
;;;
;;; The inside of a window is a surface, which its program draws on, so the
;;; program is the one that can give the window another: nobody else knows
;;; when it is not drawing. NEW-SURFACE is how it does. What the window
;;; manager has is a wish, the size that somebody would have the window be:
;;; whoever takes hold of an edge of its frame and lets go elsewhere, or
;;; clicks the box that maximizes it. The wish is told to the program, by
;;; the function that the window was opened with (RESIZE), and the window is
;;; as it was until the program answers. Where the window is to lie at that
;;; size is kept with the wish, so that the place and the size change at the
;;; same moment. A program answers a wish with the size that it takes, which
;;; is the one that was wished for or the nearest that it can make something
;;; of.

;; The inside of WINDOW is WIDTH by HEIGHT pixels from now on: a new
;; surface, which WINDOW-SURFACE gives from now on and which comes back. It
;; is the colour of paper but for what the old one showed, in as much of
;; its upper left corner as the two have in common, and the old one is
;; freed: so this is for the thread that draws on the window, or for one
;; that has seen to it that nobody is drawing, by a lock that every drawing
;; there has. When a size was wished for, the window goes where it was to
;; lie at that size; otherwise it stays where it is, as far as a window of
;; the new width can.
(defun new-surface (window width height)
  (unless (window-p window)
    (error "~S is not a window" window))
  (unless (and (integerp width) (>= width 24))
    (error "a window is 24 pixels wide or more, for its band to be got hold of, and ~S is not" width))
  (let ((surface (clara.draw:allocate-surface width height)) (old nil))
    (unwind-protect
         (clara:with-lock-held (*lock*)
           (unless (window-surface window)
             (error "the window ~S was closed" (window-title window)))
           (let ((former (window-surface window)) (wish (window-wish window))
                 (shown (and *running* (window-open window))))
             (clara.draw:fill-rectangle surface 0 0 width height *paper*)
             (clara.draw:copy-rectangle former 0 0 (min width (window-width window)) (min height (window-height window))
                                        surface 0 0)
             (clara.draw:take-damage surface)
             (when shown
               (window-damaged window)
               (outline-damaged))
             (setf (window-surface window) surface
                   (window-width window) width
                   (window-height window) height)
             (setq old former)
             (setf (window-wish window) nil
                   (window-kept window) (and wish (car (nthcdr 4 wish)))
                   (window-boxes window) (boxes window))
             (when *running*
               (if wish
                   (let ((fixed (car (nthcdr 5 wish))))
                     (place window
                            (if (car fixed) (- (+ (car wish) (caddr wish)) width) (car wish))
                            (if (cadr fixed) (- (+ (cadr wish) (cadddr wish)) height) (cadr wish))))
                   (place window (window-x window) (window-y window))))
             (when shown
               (window-damaged window)
               (settle))))
      (clara.draw:free-surface (or old surface)))
    surface))

;; A size is wished for WINDOW, and a place to lie at when it has that
;; size; KEPT is what it then keeps of where it was. FIXED says whether its
;; right-hand edge and its lower edge stay where they are, (right lower),
;; when its program gives it another size than the one that was wished
;; for: those of an edge that the pointer moved to the left or up. The lock
;; is held, and what comes back is a function that tells the window's
;; program, to be called when the lock is free.
(defun wish (window x y width height kept &optional fixed)
  (setf (window-wish window) (list x y width height kept fixed))
  (let ((resize (window-resize window)))
    (lambda () (funcall resize width height))))

;; WINDOW, when its program gives it other sizes.
(defun sizable (window)
  (unless (window-resize window)
    (error "the window ~S keeps the size that it was opened with: its program takes no other" (window-title window)))
  window)

;; The box that maximizes: the window is wished as large as the screen
;; under the bar, frame and all; or, when that is how large it was made
;; already, as large as it was before, and where it was. What WISH gives
;; comes back.
(defun zoom (window)
  (let ((kept (window-kept window)))
    (if kept
        (wish window (car kept) (cadr kept) (caddr kept) (cadddr kept) nil)
        (wish window 1 (+ (bar-height) (band-height))
              (- (clara.draw:surface-width *back*) 2) (- (clara.draw:surface-height *back*) (bar-height) (band-height) 1)
              (list (window-x window) (window-y window) (window-width window) (window-height window))))))

;; The window is wished as large as the screen: its frame fills the screen
;; under the bar. Its program is told, and gives it that size, or the one
;; nearest to it that it can make something of; from then on RESTORE-WINDOW,
;; and the box in its band, give it the size and the place again that it
;; had. A window that was maximized already stays so.
(defun maximize-window (window)
  (let ((tell (clara:with-lock-held (*lock*)
                (sizable (present window))
                (and (not (window-kept window)) (zoom window)))))
    (when tell
      (funcall tell)))
  window)

;; A window that was minimized is on the screen again, on top. One that is
;; on the screen and was maximized is wished the size that it had before,
;; where it was then: its program is told. Any other window is left as it
;; is.
(defun restore-window (window)
  (let ((tell (clara:with-lock-held (*lock*)
                (cond ((not (window-open (present window)))
                       (come-back window)
                       (settle)
                       nil)
                      ((window-kept window)
                       (zoom window))))))
    (when tell
      (funcall tell)))
  window)

;; The inside of the window is wished WIDTH by HEIGHT pixels, where the
;; window lies: what the pointer wishes when it lets go of an edge of the
;; frame. The window's program is told, and gives it that size, or the one
;; nearest to it that it can make something of.
(defun resize-window (window width height)
  (unless (and (integerp width) (integerp height) (>= width 24) (>= height 1))
    (error "a window is 24 pixels wide or more and one high or more, and ~S by ~S is not that" width height))
  (let ((tell (clara:with-lock-held (*lock*)
                (sizable (present window))
                (wish window (window-x window) (window-y window) width height nil))))
    (funcall tell))
  window)

;; WINDOW, larger or smaller by a step: SIGN is above zero for larger and
;; below for smaller (issue #744). It grows by +SIZE-STEP+ pixels in each
;; direction, no further than leaves the window on the screen where it
;; lies; it shrinks by as much, no smaller than the pointer may make it,
;; which is 72 wide and +LEAST+ high. Its program is told, so a window of
;; text takes the nearest whole columns and rows. NIL when the window keeps
;; its size, or its program gives it no other; otherwise a function that
;; tells the program, for when the lock is free. The lock is held.
(defun size-step (window sign)
  (when (and window (window-resize window))
    (let* ((least-wide (+ +hold+ (* 3 +box+)))
           (max-wide (- (clara.draw:surface-width *back*) (window-x window) 1))
           (max-high (- (clara.draw:surface-height *back*) (window-y window) 1))
           (width (if (plusp sign)
                      (min (+ (window-width window) +size-step+) (max max-wide (window-width window)))
                      (max (- (window-width window) +size-step+) least-wide)))
           (height (if (plusp sign)
                       (min (+ (window-height window) +size-step+) (max max-high (window-height window)))
                       (max (- (window-height window) +size-step+) +least+))))
      (when (or (/= width (window-width window)) (/= height (window-height window)))
        (wish window (window-x window) (window-y window) width height nil)))))

;; WINDOW moves by +SIZE-STEP+ pixels towards the arrow of CODE: to the
;; left, the right, up or down (issue #762). PLACE keeps it on the screen,
;; as far as it keeps a window that the pointer drags by its title: a part
;; of the window stays in reach. A move changes no size, so the program is
;; not told, as it is not told when the pointer moves the window. The lock
;; is held, and a window that is not on the screen does not move.
(defun move-step (window code)
  (when (and window (window-open window))
    (let ((x (window-x window)) (y (window-y window)))
      (cond ((= code clara.input:+left+) (setq x (- x +size-step+)))
            ((= code clara.input:+right+) (setq x (+ x +size-step+)))
            ((= code clara.input:+up+) (setq y (- y +size-step+)))
            ((= code clara.input:+down+) (setq y (+ y +size-step+))))
      (window-damaged window)
      (place window x y)
      (window-damaged window)
      (settle))))

(defun focused-window ()
  (car (windows)))

;;; The keyboard and the pointer

;; From the driver of a keyboard: the character with this code was typed,
;; or the key with it. It is for the window that has the focus, but for the
;; window manager's own keys. Tab with Alt held brings the lowest window to
;; the top, and so each of them in turn; when no window is on the screen,
;; it brings back the one that was minimized last. Space with Alt held opens
;; the launcher's list, and puts it away again; while the list is open, every
;; key is the list's (MENU-KEY, issue #355). The arrow up with Alt held
;; maximizes the window that has the focus, and the arrow down gives it back
;; its size when it is maximized, and minimizes it otherwise (issue #365).
;; A plus with Alt held makes the focused window larger by a step, and a
;; minus makes it smaller (SIZE-STEP, issue #744). Alt and Shift with an
;; arrow move the focused window by a step in that direction (MOVE-STEP,
;; issue #762): the four Alt arrows are taken, by the window manager up and
;; down and by the terminal and Ares left and right, so the move keys add
;; Shift.
(defun key-typed (code)
  (let ((call nil) (theirs nil))
    (clara:with-lock-held (*lock*)
      (cond ((not *running*)
             (setq theirs t))
            (*menu*
             (setq call (menu-key code))
             (settle))
            ((= code (+ clara.input:+alt+ 32))
             (when (or *applications* *commands*)
               (setq *menu* t
                     *picked* 0
                     *picked-sub* nil)
               (menu-damaged)
               (settle)))
            ((= code (+ clara.input:+alt+ 9))
             (cond ((cdr *windows*)
                    (raise (car (last *windows*))))
                   ((and (null *windows*) *minimized*)
                    (come-back (car (last *minimized*)))))
             (settle))
            ((= code (+ clara.input:+alt+ clara.input:+up+))
             (let ((window (car *windows*)))
               (when (and window (window-resize window) (not (window-kept window)))
                 (setq call (zoom window)))))
            ((= code (+ clara.input:+alt+ clara.input:+down+))
             (let ((window (car *windows*)))
               (cond ((null window))
                     ((and (window-kept window) (window-resize window))
                      (setq call (zoom window)))
                     (t
                      (minimize window)))))
            ((= code (+ clara.input:+alt+ 43))
             (setq call (size-step (car *windows*) 1)))
            ((= code (+ clara.input:+alt+ 45))
             (setq call (size-step (car *windows*) -1)))
            ((or (= code (+ clara.input:+alt+ clara.input:+shift+ clara.input:+left+))
                 (= code (+ clara.input:+alt+ clara.input:+shift+ clara.input:+right+))
                 (= code (+ clara.input:+alt+ clara.input:+shift+ clara.input:+up+))
                 (= code (+ clara.input:+alt+ clara.input:+shift+ clara.input:+down+)))
             (move-step (car *windows*) (logandc2 code (logior clara.input:+alt+ clara.input:+shift+))))
            (t
             (setq theirs t))))
    (when call
      (funcall call))
    (when theirs
      (let ((window (focused-window)))
        (when (and window (window-key window))
          (funcall (window-key window) code)))))
  code)

;; A key that is typed while the launcher's list is open (issue #355). The
;; arrows up and down pick the line above or below, round from one end to
;; the other, in the sub-menu when one of its lines is picked; Enter starts
;; what the picked line names, or opens the sub-menu of a category and picks
;; its first line; Escape goes back from the sub-menu to its category, and
;; puts the list away from there; and Space with Alt held puts the list
;; away. Any other key does nothing. What is to be done when the lock is
;; free comes back, as a function, or NIL. The lock is held.
(defun menu-key (code)
  ;; The launcher's list gives Shift no meaning: a key that moves the picked line
  ;; works whether Shift is held or not (issue #157).
  (let* ((code (logandc2 code clara.input:+shift+))
         (lines (menu-lines)) (members (and (stringp *menu*) *picked-sub* (sub-menu)))
         (count (if members (length members) (length lines))) (call nil))
    (menu-damaged)
    (cond ((or (= code clara.input:+up+) (= code clara.input:+down+))
           (when (plusp count)
             (let ((step (if (= code clara.input:+up+) -1 1)))
               (if members
                   (setq *picked-sub* (mod (+ *picked-sub* step) count))
                   (setq *picked* (if *picked* (mod (+ *picked* step) count) (if (= step 1) 0 (1- count))))))))
          ((= code 10)
           (cond (members
                  (let ((name (application-name (nth *picked-sub* members))))
                    (setq *menu* nil)
                    (setq call (lambda () (launch name)))))
                 ((null *picked*))
                 (t
                  (let ((line (nth *picked* lines)))
                    (case (car line)
                      (:category
                       (setq *menu* (cadr line)
                             *picked-sub* 0))
                      (:application
                       (let ((name (application-name (cdr line))))
                         (setq *menu* nil
                               call (lambda () (launch name)))))
                      (:command
                       (let ((command (cdr line)))
                         (setq *menu* nil
                               call (lambda () (run-command command))))))))))
          ((= code 27)
           (if members
               (setq *menu* t
                     *picked-sub* nil)
               (setq *menu* nil)))
          ((= code (+ clara.input:+alt+ 32))
           (setq *menu* nil)))
    (menu-damaged)
    call))

;; Which part of WINDOW the place is on, or NIL when it is on none: :INSIDE;
;; in the band, :CLOSE, :MAXIMIZE and :MINIMIZE for the boxes that it has
;; there; and :FRAME for the rest of its frame, which takes hold of the
;; window. Of a window whose program gives it other sizes, the edges of the
;; frame take hold of the size, each with the +EDGE+ pixels outside it
;; (EDGE-PART); the boxes win over them.
(defun part-at (window x y)
  (let* ((left (window-x window)) (top (window-y window))
         (right (+ left (window-width window))) (bottom (+ top (window-height window)))
         (high (- top (band-height)))
         (edge (if (window-resize window) +edge+ 0)))
    (cond ((not (and (<= (- left 1 edge) x (+ right edge)) (<= (- high edge) y (+ bottom edge))))
           nil)
          ((and (<= left x) (< x right) (<= top y) (< y bottom)) :inside)
          ((and (<= high y) (< y top) (<= (- right (* +box+ (length (window-boxes window)))) x right))
           ;; The line down the side of the frame is the last column of the first box.
           (nth (floor (max 0 (- right 1 x)) +box+) (window-boxes window)))
          ((zerop edge) :frame)
          (t (or (edge-part x y (1- left) right high bottom) :frame)))))

;; The edge of a frame that a place takes hold of, of a frame whose lines
;; are at LEFT, RIGHT, TOP and BOTTOM (issue #366): :LEFT and :RIGHT for
;; the lines down its sides and what is outside them; :TOP for the first 3
;; rows of the band and what is above it, and :BOTTOM for the line along
;; the bottom and what is below it; and where two meet, for +CORNER+ pixels
;; along each from there, :TOP-LEFT, :TOP-RIGHT, :BOTTOM-LEFT and :CORNER,
;; the lower right one. NIL for the rest of the frame, the band below its
;; first 3 rows included, which takes hold of the window.
(defun edge-part (x y left right top bottom)
  (let ((across (cond ((<= x left) :left) ((>= x right) :right)))
        (down (cond ((< y (+ top 3)) :top) ((>= y bottom) :bottom))))
    (cond ((and across (not down))
           (setq down (cond ((< y (+ top +corner+)) :top) ((>= y (- bottom +corner+)) :bottom))))
          ((and down (not across))
           (setq across (cond ((<= x (+ left +corner+)) :left) ((>= x (- right +corner+)) :right)))))
    (cond ((and (eq across :left) (eq down :top)) :top-left)
          ((and (eq across :right) (eq down :top)) :top-right)
          ((and (eq across :left) (eq down :bottom)) :bottom-left)
          ((and (eq across :right) (eq down :bottom)) :corner)
          (t (or across down)))))

;; Is PART one of the edges that take hold of the size?
(defun sizing-p (part)
  (and (member part '(:left :right :top :bottom :top-left :top-right :bottom-left :corner)) t))

;; The topmost window that the place is on, and which part of it (PART-AT).
(defun window-at (x y)
  (dolist (window *windows*)
    (let ((part (part-at window x y)))
      (when part
        (return (values window part))))))

;; Which picture the pointer is to be drawn as: that of the edge that it
;; has hold of, or of the one that it would take if its left button went
;; down now; NIL is the arrow. The lock is held.
(defun shape ()
  (cond (*sizing* (cadr *sizing*))
        ((or *drag* *held* *menu* (< *pointer-y* (bar-height))) nil)
        (t (multiple-value-bind (window part) (window-at *pointer-x* *pointer-y*)
             (and window (sizing-p part) part)))))

;; The time, in milliseconds, for telling two presses that are a double
;; click from two that are not.
(defun milliseconds ()
  (if *now*
      (funcall *now*)
      (floor (* 1000 (get-internal-real-time)) internal-time-units-per-second)))

;; The left button went down at that place: the how-manieth press in a row
;; is it? The second when the press before it was at the same place, as
;; near as a hand keeps still (+SLACK+), and no longer ago than
;; *DOUBLE-CLICK* milliseconds; the third when that one was the second. A
;; fourth press is a first one again. The lock is held.
(defun count-press (x y)
  (let* ((now (milliseconds)) (last *clicked*)
         (count (if (and last *double-click* (< (cadddr last) 3)
                         (<= 0 (- now (car last)) *double-click*)
                         (< (abs (- x (cadr last))) +slack+) (< (abs (- y (caddr last))) +slack+))
                    (1+ (cadddr last))
                    1)))
    (setq *clicked* (list now x y count))
    count))

;; What a window's program is to be told of the pointer, by FUNCTION, the
;; one that it has for that: a function that tells it, to be called once
;; the lock is free again, or NIL.
(defun tell (window function x y buttons)
  (let ((x (- x (window-x window))) (y (- y (window-y window))))
    (and function
         (lambda () (funcall function x y buttons)))))

;; The left button went down at that place. With the launcher's list open
;; it picks an application, or none; on the bar's button it opens the list,
;; and on the title of a window it brings that window to the top, back onto
;; the screen first when it was minimized; on a window it brings the window
;; to the top, and then closes it,
;; minimizes it, wishes it as large as the screen or as it was, takes hold
;; of it or of the size that it has, or is its program's to know about.
;; A second press in a row on the band of a window is the box that
;; maximizes: the window is wished as large as the screen, or as it was
;; (Julio's issue #149). A second or a third on the inside is told to a
;; program that asked for it, after the press itself (issue #158).
;; What is to be done about it when the lock is free is returned, as a
;; function.
(defun press (x y buttons)
  (press-counted x y buttons (count-press x y)))

(defun press-counted (x y buttons count)
  (cond (*menu*
         ;; A line of the open sub-menu launches its application. The line of a category opens the sub-menu of that
         ;; category, and the list stays. Any other line launches its application or runs its command, and a press
         ;; anywhere else shuts the list.
         (let ((line (and (< -1 x (menu-width)) (>= y (bar-height)) (nth (floor (- y (bar-height)) (item-height)) (menu-lines))))
               (picked (sub-menu-at x y)))
           (menu-damaged)
           (cond (picked
                  (setq *menu* nil)
                  (let ((name (application-name picked)))
                    (lambda () (launch name))))
                 ((and line (eq (car line) :category))
                  (setq *menu* (cadr line))
                  (menu-damaged)
                  nil)
                 (t
                  (setq *menu* nil)
                  (case (car line)
                    (:application
                     (let ((name (application-name (cdr line))))
                       (lambda () (launch name))))
                    (:command
                     (let ((command (cdr line)))
                       (lambda () (run-command command)))))))))
        ((< y (bar-height))
         (if (< x (button-width))
             (when (or *applications* *commands*)
               (setq *menu* t
                     *picked* nil
                     *picked-sub* nil)
               (menu-damaged))
             (let ((window (slot-at x)))
               (when (eq window :more)
                 (setq window (next-of-more)))
               (cond ((null window))
                     ((window-open window) (raise window))
                     (t (come-back window)))))
         nil)
        (t
         (multiple-value-bind (window part) (window-at x y)
           (when window
             (raise window)
             (case part
               (:inside
                (setq *held* (list window x y nil nil))
                (let ((pressed (tell window (window-pointer window) x y buttons))
                      (clicked (and (> count 1) (tell window (window-click window) x y count))))
                  (if (and pressed clicked)
                      (lambda () (funcall pressed) (funcall clicked))
                      (or pressed clicked))))
               (:frame
                (if (and (= count 2) (< y (window-y window)) (window-resize window))
                    (zoom window)
                    (progn (setq *drag* (list* window (- x (window-x window)) (- y (window-y window))))
                           nil)))
               (:minimize
                (minimize window)
                nil)
               (:maximize
                (zoom window))
               ((:left :right :top :bottom :top-left :top-right :bottom-left :corner)
                ;; The outline begins as the frame, and goes with the pointer from there: how far the pointer is
                ;; from the edge that moves, the right or the left one, and the lower or the upper one.
                (setq *sizing* (list window part (window-width window) (window-height window)
                                     (if (member part '(:left :top-left :bottom-left))
                                         (- x (window-x window))
                                         (- (+ (window-x window) (window-width window)) x))
                                     (if (member part '(:top :top-left :top-right))
                                         (- y (window-y window))
                                         (- (+ (window-y window) (window-height window)) y))
                                     (window-x window) (window-y window) nil))
                (outline-damaged)
                nil)
               (:close
                (cond ((not (clara:thread-alive-p (window-thread window)))
                       ;; Nobody is left to close it.
                       (lambda () (close-window window)))
                      ((not (window-closing window))
                       (setf (window-closing window) t)
                       (window-close window))))))))))

;; The pointer that has a window by an edge of its frame is at X, Y: the
;; outline of the size that the window would have goes with it, no smaller
;; than leaves the band its boxes and something to be taken by, and no
;; higher than the bar. The edge that the pointer has moves, and the one
;; across from it stays where it is, so the place of the window goes with
;; its size when the edge is the left or the upper one (issue #366). The
;; lock is held.
(defun follow-edge (x y)
  (destructuring-bind (window part width height dx dy left top told) *sizing*
    (declare (ignore window told))
    (let ((right (+ left width)) (bottom (+ top height)) (least (+ +hold+ (* 3 +box+))))
      (cond ((member part '(:right :top-right :corner))
             (setq width (max least (- (+ x dx) left))))
            ((member part '(:left :top-left :bottom-left))
             (setq width (max least (- right (- x dx)))
                   left (- right width))))
      (cond ((member part '(:bottom :bottom-left :corner))
             (setq height (max +least+ (- (+ y dy) top))))
            ((member part '(:top :top-left :top-right))
             (setq height (max +least+ (- bottom (max (+ (bar-height) (band-height)) (- y dy))))
                   top (- bottom height))))
      (setf (car (nthcdr 2 *sizing*)) width
            (car (nthcdr 3 *sizing*)) height
            (car (nthcdr 6 *sizing*)) left
            (car (nthcdr 7 *sizing*)) top))))

;; The size and the place that the outline has, as a wish (WISH) for the
;; window that the pointer has by an edge: a function that tells its
;; program, or NIL when its program was told those last, or has them when
;; it was told nothing yet. When the edge is let go of, FINAL, NIL only
;; when the window has them: a program that was busy, or that gave another
;; size than the one wished for, is told the last one again. The lock is
;; held.
(defun size-told (&optional final)
  (destructuring-bind (window part width height dx dy left top told) *sizing*
    (declare (ignore part dx dy))
    (let ((now (list width height left top)))
      (unless (if (and told (not final))
                  (equal told now)
                  (equal now (list (window-width window) (window-height window) (window-x window) (window-y window))))
        (setf (car (nthcdr 8 *sizing*)) now)
        (wish window left top width height nil
              (list (and (member (cadr *sizing*) '(:left :top-left :bottom-left)) t)
                    (and (member (cadr *sizing*) '(:top :top-left :top-right)) t)))))))

;; From the drivers of mice and tablets: the pointer is at that place, with
;; those buttons down, and one of the three has changed. Its picture moves;
;; a window that it has hold of moves with it, until the left button comes
;; up; a window on whose inside that button went down, and which wants to
;; know, is told where the pointer is dragged to, once it has left the
;; place where the button went down (+SLACK+: a hand is not that still);
;; and a button that changes is for PRESS, or for the program of the
;; window that the pointer is on the inside of. When the left button comes
;; up while the pointer carries something (CARRY), the window that it is on
;; the inside of is told what that is, if it takes such things, and the
;; window that it was carried from is told where it was let go, as the last
;; of the moves, with the button up: both before the button itself is told.
;; And while the pointer has a window by an edge of its frame, the outline
;; of the size that the window would have goes with it, no smaller than
;; leaves the band its boxes and something to be taken by; when the button
;; comes up, that size is wished for (WISH), unless it is the one that the
;; window has.
(defun pointer-moved (x y buttons)
  (let ((call nil) (let-go nil) (sized nil))
    (clara:with-lock-held (*lock*)
      (when *running*
        (let ((down (/= 0 (logand buttons 1)))
              (was-down (/= 0 (logand *buttons* 1)))
              (changed (/= buttons *buttons*))
              (moved (not (and (= x *pointer-x*) (= y *pointer-y*)))))
          (when moved
            (pointer-damaged)
            (setq *pointer-x* x
                  *pointer-y* y)
            (pointer-damaged))
          (setq *buttons* buttons)
          (when (and *menu* moved (not down) (not was-down))
            (menu-hover x y))
          (cond ((and down (not was-down))
                 (setq call (press x y buttons)))
                (t
                 (cond ((not down)
                        (let ((text (and *held* (car (nthcdr 4 *held*)))))
                          (when text
                            (multiple-value-bind (window part) (window-at x y)
                              (setq let-go (list (and window (eq part :inside)
                                                      (tell window (window-drop window) x y text))
                                                 (tell (car *held*) (window-drag (car *held*)) x y buttons))))))
                        ;; An edge that was let go of somewhere else is a wish for that size and that place, unless
                        ;; the window has them.
                        (when *sizing*
                          (setq sized t)
                          (outline-damaged)
                          (let ((tell (size-told t)))
                            (when tell
                              (setq let-go (list tell)))))
                        (setq *drag* nil
                              *held* nil
                              *sizing* nil))
                       (*sizing*
                        (when moved
                          (outline-damaged)
                          (follow-edge x y)
                          (outline-damaged)
                          ;; The window follows its edge (issue #367): its program is told the size on the way,
                          ;; unless the pointer has moved on already, which it then hears of next.
                          (unless (clara.input::pointer-waiting-p)
                            (let ((tell (size-told)))
                              (when tell
                                (setq let-go (list tell)))))))
                       (*drag*
                        (let ((window (car *drag*)))
                          (window-damaged window)
                          (place window (- x (car (cdr *drag*))) (- y (cdr (cdr *drag*))))
                          (window-damaged window)))
                       (*held*
                        (when (or (>= (abs (- x (cadr *held*))) +slack+) (>= (abs (- y (caddr *held*))) +slack+))
                          (rplaca (cdddr *held*) t))
                        (when (and moved (cadddr *held*))
                          (setq call (tell (car *held*) (window-drag (car *held*)) x y buttons)))))
                 ;; The button that let go of an edge is nobody's to hear of: no window saw it go down.
                 (when (and changed (not sized))
                   (multiple-value-bind (window part) (window-at x y)
                     (when (and window (eq part :inside))
                       (setq call (tell window (window-pointer window) x y buttons)))))))
          ;; A window whose button is held while the pointer is outside it is told
          ;; again by a thread of the window manager, so it goes on by itself (issue #161).
          (when (held-outside)
            (clara:signal-event *follow*))
          (settle))))
    (dolist (function let-go)
      (when function
        (funcall function)))
    (when call
      (funcall call)))
  nil)

;;; A window that is told again while the pointer is held outside it (issue #161)
;;;
;;; While the left button is held, the window that it went down on hears
;;; where the pointer is as it moves, and of nothing while it stands still.
;;; So text beyond the window's edge stops being highlighted once the hand
;;; stops. A thread of the window manager takes that over: while the button
;;; is held and the pointer lies past an edge, it tells the window again and
;;; again, the faster the further out, so a terminal goes a row further and
;;; Emma a line further at each telling. The thread waits on *FOLLOW* at
;;; rest, so it costs nothing until a drag reaches past an edge.

;; How far the pointer lies beyond the edges of the window that has the
;; button, in pixels, while that window is being dragged and can be, or NIL
;; when the pointer is within it or no window has the button. Call it with
;; *LOCK* held.
(defun held-outside ()
  (and *held* (cadddr *held*) (window-drag (car *held*))
       (let* ((window (car *held*))
              (dist (max 0
                         (- (window-y window) *pointer-y*)
                         (- *pointer-y* (1- (+ (window-y window) (window-height window))))
                         (- (window-x window) *pointer-x*)
                         (- *pointer-x* (1- (+ (window-x window) (window-width window)))))))
         (and (plusp dist) dist))))

;; How long the thread sleeps between two tellings, in seconds: less the
;; further the pointer is outside the window, so the text goes faster there.
(defun follow-wait (dist)
  (/ (max 25 (- 150 dist)) 1000.0))

;; The thread: while the button is held and the pointer is outside the
;; window, it tells the window its DRAG again every FOLLOW-WAIT seconds, with
;; the pointer where it is. The window goes one row or line further at each
;; telling (DRAGGED in the terminal, DRAG in Emma). The telling runs after
;; the lock is free, as every call to a window does.
(defun follow-held ()
  (loop
    (let ((tell nil) (wait nil))
      (clara:with-lock-held (*lock*)
        (unless (eq *follower* (clara:current-thread))
          (return))
        (when *running*
          (let ((dist (and (/= 0 (logand *buttons* 1)) (held-outside))))
            (when dist
              (setq tell (tell (car *held*) (window-drag (car *held*)) *pointer-x* *pointer-y* *buttons*)
                    wait (follow-wait dist))))))
      (cond (tell
             (funcall tell)
             (sleep wait))
            (t
             (clara:wait-event *follow*)
             (loop while (clara:wait-event *follow* 0)))))))

;; From the drivers of mice: the wheel turned by so many steps, away from
;; the hand when the number is above zero. The window that the pointer is
;; on is told, when its program asked for the wheel, whether it has the
;; focus or not: a hand turns the wheel over what it wants to move. With
;; the launcher's list open, or over the bar or the desk, a wheel moves
;; nothing (Julio's issues #134 and #149).
(defun wheel-turned (steps)
  (let ((call nil))
    (clara:with-lock-held (*lock*)
      (when (and *running* (not *menu*) (integerp steps) (/= steps 0))
        (let ((window (window-at *pointer-x* *pointer-y*)))
          (when (and window (window-wheel window))
            (let ((function (window-wheel window)))
              (setq call (lambda () (funcall function steps))))))))
    (when call
      (funcall call)))
  nil)

;;; What the pointer carries
;;;
;;; A program lets something of its own be taken from its window to
;;; another: a file's name from a list of files to another such list. The
;;; window manager knows a window as pixels, so it cannot know what was
;;; taken hold of; the program says it, as a text, while the left button is
;;; down that went down on its window, and the window that the button comes
;;; up on is told that text, when it was opened to be told (DROP). What is
;;; carried ends with the button: nothing is carried from one press to the
;;; next.

;; Is the program of WINDOW still to take something about a button? Then
;; what it says of the pointer is about a press before this one.
(defun behind-p (window)
  (and (window-events-lock window)
       (clara:with-lock-held ((window-events-lock window))
         (let ((found nil))
           (dolist (event (window-events window) found)
             (when (eq (car event) :pointer)
               (setq found t)))))))

;; The pointer carries TEXT from WINDOW, a string, or with NIL nothing any
;; more: until the left button comes up, when the window that it comes up
;; on the inside of is told the text. That holds only while the left button
;; is down that went down on the inside of WINDOW, and when a window that
;; keeps what happens to it has nothing about a button left to take, so
;; that a program which is behind cannot give this press what belonged to
;; one before it. T when the text is carried, and NIL when it is not.
(defun carry (window text)
  (unless (window-p window)
    (error "~S is not a window" window))
  (unless (or (null text) (stringp text))
    (error "what the pointer carries is text, a string, and ~S is not one" text))
  (clara:with-lock-held (*lock*)
    (when (and *held* (eq (car *held*) window) (not (behind-p window)))
      (rplaca (nthcdr 4 *held*) text)
      (when *running*
        (settle))
      t)))

;;; What was cut or copied
;;;
;;; One text for all the windows. A program that lets its text be
;;; highlighted, cut and copied puts what was taken here, and one that takes
;;; text gets it from here, so that what is copied in one window is put in
;;; in another: the terminal (lisp/terminal.lisp) and the applications do,
;;; by the keys that they have for it. It is a variable of the world's, like
;;; any other: a world that is saved has it.

;; The text that was cut or copied last, a string, with nothing in it when
;; nothing was yet. (SETF (CLIPBOARD) text) makes TEXT that text.
(defun clipboard ()
  *clipboard*)

(defun set-clipboard (text)
  (unless (stringp text)
    (error "what is cut or copied is text, a string, and ~S is not one" text))
  (setq *clipboard* text))

(defsetf clipboard set-clipboard)

;; The pixel that text stands on while it is highlighted, for whoever
;; draws such text: the colour that *HIGHLIGHT* says, its red, green and
;; blue, or the one that the system came with when that says no colour.
(defun highlight ()
  (let ((parts *highlight*))
    (if (and (consp parts) (consp (cdr parts)) (consp (cddr parts)) (null (cdddr parts))
             (integerp (car parts)) (integerp (cadr parts)) (integerp (caddr parts))
             (<= 0 (car parts) 255) (<= 0 (cadr parts) 255) (<= 0 (caddr parts) 255))
        (clara.draw:color (car parts) (cadr parts) (caddr parts))
        (clara.draw:color 48 64 112))))

;;; Applications
;;;
;;; An application is a name and a function. Launching it calls the function
;;; in a new thread, where it opens its window and does whatever it does
;;; until it returns or is stopped; whatever windows the thread has open
;;; then are closed, by that thread, on its way out.
;;;
;;; The function is defined in the world, by whatever was loaded into it or
;;; typed at a prompt, or it is in a file that nobody has loaded yet: an
;;; application that is installed is a name and the name of a file, and the
;;; file is loaded when the application is first launched, in the thread
;;; that is to run it. The file defines the application, under the same
;;; name. Unloading it stops it and deletes the packages that the file made,
;;; so that the next launch loads the file as it is by then.

(defstruct application
  name      ; a string, for the launcher's list
  function  ; what running it calls; NIL while its file is still to be loaded
  file      ; the name of the file that defines it, or NIL for one that the world defined
  packages  ; the packages that loading the file made
  threads   ; the threads that it was launched in
  (number (setq *defined* (1+ *defined*)))) ; the first that was defined in this world has 1, the next 2: see FIRST-DEFINED

(defun find-application (name)
  (find-if (lambda (application) (string-equal name (application-name application))) *applications*))

(defun the-application (name)
  (or (find-application name)
      (error "there is no application ~S: the ones that there are are ~S" name (applications))))

;; The launcher's list is about to change, and is shut first. The lock is held.
(defun shut-menu ()
  (when (and *running* *menu*)
    (menu-damaged)
    (setq *menu* nil)
    (settle)))

(defun define-application (name function)
  (unless (stringp name)
    (error "the name of an application is a string, and ~S is not one" name))
  (clara:with-lock-held (*lock*)
    (shut-menu)
    (let ((defined (find-application name)))
      (if defined
          (setf (application-function defined) function)
          (setq *applications* (append *applications* (list (make-application :name name :function function)))))))
  name)

;; There is an application of that name in that file: the launcher lists it
;; from now on, and the file is loaded when it is launched and has no
;; function yet. The file is to say (DEFINE-APPLICATION name function).
(defun install-application (name file)
  (unless (and (stringp name) (stringp file))
    (error "an application is installed by its name and the name of its file, two strings, and not ~S and ~S" name file))
  (clara:with-lock-held (*lock*)
    (shut-menu)
    (let ((defined (find-application name)))
      (if defined
          (setf (application-file defined) file)
          (setq *applications* (append *applications* (list (make-application :name name :file file)))))))
  name)

;; The names of the applications, in the order of the launcher's list.
(defun applications ()
  (mapcar #'application-name *applications*))

;; The name of the file of an application. One that was installed by a
;; name without a directory is a file of the system's own, wherever the
;; system keeps its files, which it says in *APPLICATION-DIRECTORY*
;; (lisp/system.lisp); on a machine without a disk nothing says so, and
;; LOAD finds the file by its bare name among what was read at boot.
(defun application-path (application)
  (let ((file (application-file application)) (bare t))
    (dotimes (i (length file))
      (when (char= (char file i) #\/)
        (setq bare nil)))
    (if (and bare *application-directory*)
        (concatenate 'string *application-directory* file)
        file)))

;; The function of an application, its file loaded first when that is still
;; to be done. The packages that are there after the file and were not
;; before are the application's, also when the file failed halfway.
;;
;; The file is the system's to read, and not the prompt's: it is read as
;; COMMON-LISP-USER finds it and as the standard has the reader, whatever
;; somebody set at a prompt (CLARA:WITH-STANDARD-READER, Julio's issue
;; #510). A *READ-BASE* of 8 made a name of the 48 in lisp/jaid.lisp.
(defun loaded-function (application)
  (clara:with-lock-held (*loading*)
    (unless (application-function application)
      (let ((before (list-all-packages)))
        (unwind-protect (let ((*package* (find-package "COMMON-LISP-USER")))
                          (clara:with-standard-reader (load (application-path application))))
          (setf (application-packages application)
                (append (remove-if (lambda (package) (member package before)) (list-all-packages))
                        (application-packages application)))))
      (unless (application-function application)
        (error "the file ~A was loaded, and it defined no application ~S" (application-path application)
               (application-name application))))
    (application-function application)))

(defun run-application (application arguments ready)
  (let ((*launching* ready))
    (unwind-protect (apply (loaded-function application) arguments)
      (when *launching*
        (clara:signal-event *launching*))
      (dolist (window (clara:with-lock-held (*lock*) (copy-list *made*)))
        (when (eq (window-thread window) (clara:current-thread))
          (close-window window))))))

;; Start the application of that name, with ARGUMENTS for its function, and
;; wait until its window is open, or until it is done without having opened
;; one. What comes back is its thread: stopping that closes its windows.
(defun launch (name &rest arguments)
  (let ((application (the-application name)))
    (unless *running*
      (error "there is no window manager to launch ~A with: (clara.windows:start) starts it"
             (application-name application)))
    (let* ((ready (clara:make-event (application-name application)))
           (thread (let ((clara.repl::*program* t)) ; an error there has a debugger in a window (issue #454)
                     (clara:make-thread (lambda () (run-application application arguments ready))
                                        :name (application-name application)))))
      (clara:with-lock-held (*lock*)
        (setq *launched* (cons thread (remove-if-not #'clara:thread-alive-p *launched*)))
        (setf (application-threads application)
              (cons thread (remove-if-not #'clara:thread-alive-p (application-threads application)))))
      (clara:wait-event ready)
      thread)))

;; The file of the application of that name is loaded when it is still to
;; be, and the application is not launched: for whoever needs what the
;; file defines before somebody picks the application. A definition of
;; /home/defined.lisp that names a symbol of one of the file's packages is
;; such a one, and the line before it asks for the file with this
;; (lisp/system.lisp, Julio's issue #472). The name of the application
;; comes back, as the launcher's list has it.
(defun load-application (name)
  (let ((application (the-application name)))
    (loaded-function application)
    (application-name application)))

;; The name of the application whose file made PACKAGE, or NIL for a
;; package that no application's file made.
(defun package-application (package)
  (let ((found (find-if (lambda (application) (member package (application-packages application))) *applications*)))
    (and found (application-name found))))

;; The application is stopped wherever it runs, and this waits until it has:
;; its windows are closed by then. What its file defined is forgotten with
;; the packages that the file made, which are deleted.
(defun forget (application)
  (let ((threads nil) (packages nil))
    (clara:with-lock-held (*loading*)
      (clara:with-lock-held (*lock*)
        (setq threads (application-threads application)
              packages (application-packages application))
        (setf (application-threads application) nil
              (application-packages application) nil)
        (when (application-file application)
          (setf (application-function application) nil)))
      (dolist (thread threads)
        (unless (eq thread (clara:current-thread))
          (clara:destroy-thread thread)))
      (dolist (thread threads)
        (unless (eq thread (clara:current-thread))
          (ignore-errors (clara:join-thread thread))))
      (dolist (package packages)
        (delete-package package)))))

;; An application that was installed is stopped and forgotten, and stays in
;; the launcher's list: the next launch loads its file again, as the file
;; is then.
(defun unload-application (name)
  (let ((application (the-application name)))
    (unless (application-file application)
      (error "the application ~A was defined in the world and has no file to load again: REMOVE-APPLICATION takes it out"
             (application-name application)))
    (forget application)
    (application-name application)))

;; The application is stopped and leaves the launcher's list.
(defun remove-application (name)
  (let ((application (the-application name)))
    (forget application)
    (clara:with-lock-held (*lock*)
      (shut-menu)
      (setq *applications* (remove application *applications*)))
    ;; and the lines of Settings that set what its file makes go with it
    (forget-settings (lambda (line)
                       (and (setting-application line)
                            (string-equal (setting-application line) (application-name application)))))
    (application-name application)))

;;; Commands
;;;
;;; A command is a name in the launcher's list, under the applications, and
;;; a function of no arguments, which is called in a thread of its own when
;;; the name is picked. It is for what is done and over: nothing waits for
;;; it, and it opens no window that the launcher would know of.

(defun run-command (command)
  (let ((clara.repl::*program* t)) ; an error there has a debugger in a window (issue #454)
    (clara:make-thread (cdr command) :name (car command))))

;; The command of that name, in letters of either case, or NIL.
(defun find-command (name)
  (find-if (lambda (command) (string-equal name (car command))) *commands*))

(defun define-command (name function)
  (unless (stringp name)
    (error "the name of a command is a string, and ~S is not one" name))
  (clara:with-lock-held (*lock*)
    (shut-menu)
    (let ((defined (find-command name)))
      (if defined
          (rplacd defined function)
          (setq *commands* (append *commands* (list (cons name function)))))))
  name)

(defun remove-command (name)
  (clara:with-lock-held (*lock*)
    (shut-menu)
    (setq *commands* (remove (find-command name) *commands*)))
  name)

;; The names of the commands, in the order of the launcher's list.
(defun commands ()
  (mapcar #'car *commands*))

;;; The order of the list
;;;
;;; A name stands in the launcher's list where it was first defined, under
;;; the ones that were there. MOVE-UP and MOVE-DOWN take a line one place up
;;; or down among the lines of its kind: an application stays above the line
;;; across the list, and a command under it. A list that is open shows the
;;; move. Nothing else comes of one: what START launches is what *OPENS*
;;; names, wherever it stands.
;;;
;;; An order that was made so is the user's. A world that is saved has it,
;;; like everything else; it is written down in /home/settings.lisp, which
;;; a world that is made of the files loads last (lisp/system.lisp); and a
;;; world that leaves for a newer system says it in its account, where the
;;; newer system finds it. ARRANGEMENT and ARRANGE are for those.

;; ITEMS with ITEM and the one above it in each other's place, or with the
;; one below it when UP is NIL. ITEMS itself, when there is no such other,
;; or no ITEM.
(defun exchanged (item items up)
  (let ((above nil) (rest items))            ; what stands above ITEM, the nearest first
    (loop
      (when (or (null rest) (eq (car rest) item))
        (return))
      (setq above (cons (car rest) above)
            rest (cdr rest)))
    (cond ((null rest) items)
          (up (if above
                  (append (reverse (cdr above)) (list item (car above)) (cdr rest))
                  items))
          ((cdr rest) (append (reverse above) (list (cadr rest) item) (cddr rest)))
          (t items))))

;; The list has another order from now on, which a list that is open shows
;; at once: it is as long and as wide as it was. The lock is held.
(defun rearranged ()
  (setq *arranged* t)
  (when (and *running* *menu*)
    (menu-damaged)
    (settle)))

(defun move (name up kind)
  (unless (stringp name)
    (error "a line of the launcher's list is moved by its name, a string, and ~S is not one" name))
  (unless (member kind '(nil :application :command))
    (error "a line of the launcher's list is an :APPLICATION or a :COMMAND, and ~S is neither" kind))
  (prog1
      (clara:with-lock-held (*lock*)
        (move-held name up kind))
    (keep)))

;; The same, with the lock held.
(defun move-held (name up kind)
  (let ((application (and (not (eq kind :command)) (find-application name)))
        (command (and (not (eq kind :application)) (find-command name))))
    (cond (application
           (let ((order (exchanged application *applications* up)))
             (unless (eq order *applications*)
               (setq *applications* order)
               (rearranged)))
           (applications))
          (command
           (let ((order (exchanged command *commands* up)))
             (unless (eq order *commands*)
               (setq *commands* order)
               (rearranged)))
           (commands))
          ((eq kind :application)
           (error "there is no application ~S: the applications are ~S" name (applications)))
          ((eq kind :command)
           (error "there is no command ~S: the commands are ~S" name (commands)))
          (t
           (error "there is no application and no command ~S: the applications are ~S, and the commands ~S"
                  name (applications) (commands))))))

;; The line of that name, in letters of either case, stands one place
;; higher in the launcher's list from now on, and the line that stood there
;; is under it: an application's among the applications, a command's among
;; the commands, and the application's when both have the name. KIND,
;; :APPLICATION or :COMMAND, says which of the two is meant (Julio's issue
;; #109). The first of its kind stays where it is. What comes back is the
;; names of that kind, in the order that they have now.
(defun move-up (name &optional kind)
  (move name t kind))

;; And one place lower, where the last of its kind stays.
(defun move-down (name &optional kind)
  (move name nil kind))

;; ITEMS with ITEM behind OTHER, or in front of them all when OTHER is NIL.
(defun put-behind (item other items)
  (cond ((null other) (cons item items))
        ((null items) (list item))
        ((eq (car items) other) (cons other (cons item (cdr items))))
        (t (cons (car items) (put-behind item other (cdr items))))))

;; ITEMS in the order that NAMES says, as far as it says: the ones that it
;; names come first, in its order, and each of the others stands behind the
;; one that it stood behind in ITEMS, the first of them in front of all. A
;; name that no item has is passed over, and so is one that came before.
;; NAME-OF gives the name of an item.
(defun in-order (items names name-of)
  (let ((named nil) (order nil) (before nil))
    (dolist (name names)
      (let ((item (find-if (lambda (item) (string-equal name (funcall name-of item))) items)))
        (when (and item (not (member item named)))
          (setq named (cons item named)))))
    (setq order (reverse named))
    (dolist (item items order)
      (unless (member item named)
        (setq order (put-behind item before order)))
      (setq before item))))

;; The order of the list when it is the user's, for whoever writes it down:
;; the names of the applications and the names of the commands, a list of
;; the two. NIL while no line was moved, here or in the world before.
(defun arrangement ()
  (clara:with-lock-held (*lock*)
    (and *arranged* (list (applications) (commands)))))

;; The names that applications of the system's had in the systems before
;; this one, each with the name that the application has now: a world that
;; left for this system wrote its order down in the names that it knew.
;; (The file browser was Files until 0.0.54.)
(defvar *former-names* '(("Files" . "Jaid")))

;; What a name of such an order names here: the application that had the
;; name then, under the name that it has now. A name that something here
;; has is that thing's, whatever it was the name of before.
(defun present-name (name)
  (let ((former (assoc name *former-names* :test #'string-equal)))
    (if (and former (not (find-application name)))
        (cdr former)
        name)))

;; And an order that was written down is the list's again, in a world that
;; was made in the place of the one that had it: the names are in the order
;; that they had there, an application that was renamed since in the place
;; that it had under its old name. What that world did not have keeps its
;; place behind the name that it was defined after, and what this one does
;; not have is passed over.
(defun arrange (applications commands)
  (clara:with-lock-held (*lock*)
    (setq *applications* (in-order *applications* (mapcar #'present-name applications) #'application-name)
          *commands* (in-order *commands* commands #'car))
    (rearranged))
  (arrangement))

;;; The lines of Settings
;;;
;;; The window of Settings (lisp/settings.lisp) lists the lines that
;;; DEFINE-SETTING defined (Julio's issue #217): the system's own, which
;;; lisp/system.lisp defines, and the lines of a package or of a user. The
;;; list is the world's, and a form that adds a line at a prompt goes into
;;; /home/defined.lisp like any other definition. A line sets a variable,
;;; and stands under a heading: the headings come in the order in which
;;; their first lines were defined, and under each the lines come in the
;;; order of their definitions. A line that is defined again, by the same
;;; name for the same variable, keeps its place.
;;;
;;; A line goes through a few values with the arrows, CHOICES; or, with
;;; READ, it takes a text, which READ makes a value of. What the system
;;; keeps of a setting is the variable's value (lisp/system.lisp): it goes
;;; into /home/settings.lisp when it is not the value that the variable had
;;; when its line was defined, and across an upgrade.

(defstruct setting
  name         ; what its line says first
  heading      ; the heading that it stands under
  variable     ; the symbol of the variable that it sets; with APPLICATION, its name as a string: "clara.ares:*home*"
  application  ; the application whose file makes the package of the variable, or NIL
  default      ; the value that the variable had as the line was defined, or DEFAULT: what the system comes with
  value        ; a function of no arguments: what it is set to now, or NIL for the variable's value
  choices      ; the values that the arrows go through, in their order: a list, or a function of no arguments
  change       ; a function of one value, which sets it, or NIL to set the variable
  says         ; a function of a value: the words for it, or NIL for the value as it is written
  note         ; what it is for, in a few words, for the last row of the window
  read         ; for a line that takes a text: a function of the text that gives the value, or an error that says why not
  text)        ; and a function of a value: the text that the line begins with, or NIL for the value's

;; The symbol of the variable of a line, or NIL while the package that it
;; is of is not there: the file of its application has not been loaded.
(defun setting-symbol (line)
  (let ((variable (setting-variable line)))
    (if (symbolp variable)
        variable
        (let* ((colon (position #\: variable))
               (package (find-package (string-upcase (subseq variable 0 colon)))))
          (and package
               (find-symbol (string-upcase (string-left-trim ":" (subseq variable colon))) package))))))

;; What a line is set to now.
(defun setting-now (line)
  (if (setting-value line)
      (funcall (setting-value line))
      (let ((symbol (setting-symbol line)))
        (if (and symbol (boundp symbol))
            (symbol-value symbol)
            (setting-default line)))))

;; The values that the arrows go through on a line.
(defun setting-values (line)
  (let ((choices (setting-choices line)))
    (if (functionp choices) (funcall choices) choices)))

;; The line gets that value.
(defun setting-set (line value)
  (if (setting-change line)
      (funcall (setting-change line) value)
      (let ((symbol (setting-symbol line)))
        (unless symbol
          (error "~A is not there: the file of ~A is not loaded" (setting-variable line) (setting-application line)))
        (set symbol value))))

;; The words for a value of a line.
(defun setting-words (line value)
  (if (setting-says line)
      (funcall (setting-says line) value)
      (format nil "~S" value)))

;; A line of the window of Settings from now on, under HEADING. NAME is
;; what the line says first, and VARIABLE the symbol of the variable that
;; it sets, or with APPLICATION the name of that symbol in a string, of a
;; package that the file of that application makes. VALUE, CHOICES,
;; CHANGE, SAYS, NOTE, READ and TEXT are what DEFSTRUCT SETTING says. The
;; name of the line comes back.
(defun define-setting (name heading variable &key value choices change says (note "") read text application
                                                 (default nil given))
  (unless (and (stringp name) (stringp heading) (stringp note))
    (error "a setting has a name, a heading and a note, three strings, and not ~S, ~S and ~S" name heading note))
  (unless (if application
              (and (stringp application) (stringp variable) (position #\: variable))
              (and variable (symbolp variable)))
    (error "a setting sets a variable, named by its symbol, or by a string with the package in it for an application's, and ~S is neither"
           variable))
  (dolist (function (list value change says read text))
    (unless (or (null function) (functionp function))
      (error "what a setting is told to call is a function, and ~S is not one" function)))
  (unless (or (listp choices) (functionp choices))
    (error "the choices of a setting are a list or a function, and ~S is neither" choices))
  (let ((line (make-setting :name name :heading heading :variable variable :application application
                            :value value :choices choices :change change :says says :note note
                            :read read :text text)))
    (setf (setting-default line)
          (if given
              default
              (let ((symbol (setting-symbol line)))
                (and symbol (boundp symbol) (symbol-value symbol)))))
    (clara:with-lock-held (*lock*)
      (let ((old (find-if (lambda (other)
                            (and (string= (setting-name other) name) (equal (setting-variable other) variable)))
                          *setting-lines*)))
        (setq *setting-lines*
              (if (and old (string= (setting-heading old) heading))
                  (substitute line old *setting-lines*)
                  (append (remove old *setting-lines*) (list line)))))))
  name)

;; A line of Settings goes, as an application or a command goes (Julio's
;; second round of #217): each line of that name, or of that name and that
;; variable. Its variable is no longer written down in /home/settings.lisp,
;; and the form that defined the line no longer in /home/defined.lisp
;; (lisp/system.lisp). The name, or an error when there is no such line.
(defun remove-setting (name &optional (variable nil given))
  (unless (stringp name)
    (error "a line of Settings is taken away by its name, a string, and ~S is not one" name))
  (flet ((this-p (line)
           (and (string-equal (setting-name line) name)
                (or (not given) (equal (setting-variable line) variable)))))
    (unless (some #'this-p (setting-lines))
      (error "there is no line ~S in Settings: the lines are ~S" name
             (mapcar #'setting-name (setting-lines))))
    (forget-settings #'this-p))
  name)

;; The lines for which TEST is true go, and what the system keeps is
;; written down again when that took any.
(defun forget-settings (test)
  (when (clara:with-lock-held (*lock*)
          (let ((before *setting-lines*))
            (setq *setting-lines* (remove-if test *setting-lines*))
            (not (equal before *setting-lines*))))
    (keep)))

;; The lines that there are, in the order that they were defined.
(defun setting-lines ()
  (clara:with-lock-held (*lock*)
    (copy-list *setting-lines*)))

;; Something that the system keeps of the world was set, a line of Settings
;; or the order of the launcher's list: it is written down
;; (lisp/system.lisp), when the system has a place for it.
(defun keep ()
  (when *keeper*
    (funcall *keeper*)))

;;; The clock
;;;
;;; The bar's right-hand end says the day and the time, after what the
;;; system is. The words are what a function makes of a time, the seconds
;;; since 1900 began in Greenwich (GET-UNIVERSAL-TIME): the function that
;;; *CLOCK* holds or names, which is DAY-AND-TIME as the system comes and
;;; anybody's after that. A thread of the window manager's asks it every
;;; second, and the bar is put together again when it says something else
;;; than it said, which the system's own does once a minute: so the bar is
;;; right within a second of the minute, and within a second of somebody
;;; saying another time zone or another clock. The function is called in
;;; that thread, with no lock held: one that fails leaves a bar without a
;;; clock, which is said once, and one that never comes back costs the clock
;;; and nothing else. A machine that does not know what time it is has no
;;; clock.

;; The day and the time as the bar says them, "Thu Nov 26 00:52": the day
;; of the week, the month and the day of it, and the hour, of twenty-four,
;; and the minute, at the place that CLARA:*TIME-ZONE* says.
(defun day-and-time (time)
  (multiple-value-bind (second minute hour day month year weekday) (decode-universal-time time clara:*time-zone*)
    (declare (ignore second year))
    (format nil "~A ~A ~D ~2,'0D:~2,'0D"
            (nth weekday '("Mon" "Tue" "Wed" "Thu" "Fri" "Sat" "Sun"))
            (nth (1- month) '("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec"))
            day hour minute)))

;; What the clock says of TIME: the string that the function of *CLOCK*
;; makes of it, or NIL, which is a bar without a clock: when there is no
;; function, when it gives no string or one with nothing in it, and when it
;; fails, which is said for the first time that it does.
(defun clock-words (time)
  (let ((clock *clock*))
    (and clock
         (handler-case (let ((words (funcall clock time)))
                         (setq *mute* nil)
                         (and (stringp words) (> (length words) 0) words))
           (error (condition)
             (unless (eq clock *mute*)
               (setq *mute* clock)
               (format t "windows: the bar has no clock, since ~S failed: ~A~%" clock condition))
             nil)))))

;; It is TIME: the clock is asked, and what it says is what the bar says
;; from now on, put together again when that is something else than the bar
;; said. T when there is a window manager to say it.
(defun tell-time (time)
  (let ((words (clock-words time)))
    (clara:with-lock-held (*lock*)
      (when *running*
        (unless (equal words *time*)
          (setq *time* words)
          (damaged (button-width) 0 (clara.draw:surface-width *back*) (bar-height))
          (settle))
        t))))

;; How many seconds it is from TIME until a time that can be divided by
;; BEAT: the whole of it when TIME can.
(defun until-beat (time beat)
  (- beat (mod time beat)))

;; The clock's thread: it tells the time, and then sleeps until the time
;; can be divided by *BEAT* again, which is a second later. It ends when the
;; machine does not know what time it is, when the window manager has
;; stopped, and when another thread is the clock's by now.
(defun keep-time ()
  (loop
    (let ((now (ignore-errors (get-universal-time))) (beat *beat*))
      (unless (and now beat
                   (clara:with-lock-held (*lock*)
                     (eq *timekeeper* (clara:current-thread)))
                   (tell-time now))
        (return))
      (sleep (until-beat now beat)))))

;;; What was read at the start
;;;
;;; START makes the letters of the bar, the list and the titles of what
;;; *FONT* says at that moment, and a variable that is set afterwards
;;; changes nothing that is on the screen. REDRAW is for whoever has set it,
;;; at a prompt or in the window of the settings (lisp/settings.lisp).

;; The letters of the bar, the list and the titles are the ones that *FONT*
;; says now, or the console's when those cannot be had, and the whole screen
;; is put together again in them. The bar and the bands are as high as those
;; letters need, and every window lies lower or higher by as much as the two
;; grew or shrank; a window that was maximized is wished as large as the
;; screen under the bar again. T when there is a window manager to do it.
(defun redraw ()
  (let ((letters (letters)) (tells nil))
    (clara:with-lock-held (*lock*)
      (when *running*
        (let ((before (+ (bar-height) (band-height))))
          (setq *letters* letters)
          (let ((lower (- (+ (bar-height) (band-height)) before)))
            (unless (zerop lower)
              (dolist (window (append *windows* *minimized*))
                (place window (window-x window) (+ (window-y window) lower))
                (when (window-wish window)
                  (rplaca (cdr (window-wish window)) (+ (cadr (window-wish window)) lower)))
                (when (window-kept window)
                  (rplaca (cdr (window-kept window)) (+ (cadr (window-kept window)) lower)))
                (when (and (window-kept window) (window-resize window))
                  (setq tells (cons (wish window 1 (+ (bar-height) (band-height))
                                          (- (clara.draw:surface-width *back*) 2)
                                          (- (clara.draw:surface-height *back*) (bar-height) (band-height) 1)
                                          (window-kept window))
                                    tells)))))))
        (damaged 0 0 (clara.draw:surface-width *back*) (clara.draw:surface-height *back*))
        (settle)))
    (dolist (tell tells)
      (funcall tell))
    (running-p)))

;;; Starting and stopping

(defun running-p ()
  (and *running* t))

;; The application that was defined before the others that there are,
;; wherever it stands in the list, or NIL when there is none.
(defun first-defined ()
  (let ((first nil))
    (dolist (application *applications* first)
      (when (or (null first) (< (application-number application) (application-number first)))
        (setq first application)))))

;; The applications that *OPENS* names are launched, each that is one, in
;; its order (Julio's issue #107). When none of them is one, the REPL is
;; launched (lisp/terminal.lisp), or the application that was defined
;; first when there is no REPL: so a machine always starts with somewhere
;; to type.
(defun open-first ()
  (let ((opened nil) (names (if (listp *opens*) *opens* (list *opens*))))
    (dolist (name names)
      (when (and (stringp name) (find-application name))
        (launch name)
        (setq opened t)))
    (unless opened
      (let ((first (or (find-application "REPL") (first-defined))))
        (when first
          (launch (application-name first)))))))

;; The window manager takes the screen, the keyboard and the pointer, and
;; launches what *OPENS* names (OPEN-FIRST), unless *HOLDING* says that
;; whoever started it does that later. The console goes on with the serial
;; port alone, and the clock's thread begins to tell the time. T when the
;; window manager is running after this, and NIL on a machine without a
;; screen.
(defun start ()
  (let ((started nil))
    (clara:with-lock-held (*lock*)
      (let ((screen (clara.draw:screen)))
        (when (and screen (not *running*))
          (setq *back* (clara.draw:allocate-surface (clara.draw:surface-width screen) (clara.draw:surface-height screen))
                *desk* (clara.draw:color 45 41 66)
                *paper* (clara.draw:color 30 27 46)
                *ink* (clara.draw:color 232 227 244)
                *lit* (clara.draw:color 255 184 108)
                *dim* (clara.draw:color 74 68 102)
                *dark* (clara.draw:color 0 0 0)
                *name* (concatenate 'string (lisp-implementation-type) " " (lisp-implementation-version))
                *time* nil
                *letters* (letters)
                *windows* nil
                *dirty* nil
                *launched* nil
                *minimized* nil
                *opened* 0
                *clicked* nil
                *menu* nil
                *drag* nil
                *held* nil
                *sizing* nil
                *shape* nil)
          (multiple-value-bind (x y buttons) (clara.input:pointer)
            (setq *pointer-x* x
                  *pointer-y* y
                  *buttons* buttons))
          (clara.console:lend-screen)
          (setq *running* t
                started t)
          (damaged 0 0 (clara.draw:surface-width screen) (clara.draw:surface-height screen))
          (settle)
          (clara.input:send-keys-to #'key-typed)
          (clara.input:send-pointer-to #'pointer-moved)
          (clara.input:send-wheel-to #'wheel-turned)
          ;; The thread looks whether it is the clock's before it does anything,
          ;; with the lock, so it finds itself here. The thread that tells a window
          ;; held outside its edge looks the same way (issue #161).
          (when *beat*
            (setq *timekeeper* (clara::%own-thread #'keep-time :name "clock")
                  *follower* (clara::%own-thread #'follow-held :name "drag"))))))
    (when (and started *applications* (not *holding*))
      (open-first))
    (running-p)))

;; The window manager lets go of the screen, the keyboard and the pointer,
;; and the console has them again. The applications are stopped, and each
;; closes its windows as it goes; a window that some other thread opened is
;; no longer on the screen, and is still that thread's to close. The clock's
;; thread is stopped with them. T when the window manager was running.
(defun stop ()
  (let ((threads nil) (stopped nil))
    (clara:with-lock-held (*lock*)
      (when *running*
        (setq stopped t
              threads (append (and *timekeeper* (list *timekeeper*)) (and *follower* (list *follower*)) *launched*)
              *running* nil
              *timekeeper* nil
              *follower* nil
              *time* nil
              *launched* nil
              *dirty* nil
              *menu* nil
              *drag* nil
              *held* nil
              *sizing* nil
              *shape* nil
              *carried* nil)
        (dolist (window *windows*)
          (setf (window-open window) nil))
        (setq *windows* nil
              *minimized* nil)
        (clara.input:send-keys-to nil)
        (clara.input:send-pointer-to nil)
        (clara.input:send-wheel-to nil)
        (clara.draw:free-surface *back*)
        (setq *back* nil)))
    (when stopped
      (clara.console:return-screen)
      ;; The thread that stops it may be an application's own: that one last.
      (dolist (thread threads)
        (unless (eq thread (clara:current-thread))
          (clara:destroy-thread thread)))
      (when (member (clara:current-thread) threads)
        (clara:destroy-thread (clara:current-thread))))
    stopped))

;; For the substrate, at every boot. What this file knew of a screen and of
;; windows is forgotten first: in a world that was saved and has started
;; again, that was another machine, whose pixels and threads stayed behind.
;; And when the world was saved with the window manager running, it is
;; started again, as far as this machine has a screen.
(defun resume ()
  (let ((wanted *running*))
    (dolist (window *made*)
      (setf (window-open window) nil
            (window-surface window) nil))
    (setq *running* nil
          *back* nil
          *windows* nil
          *minimized* nil
          *made* nil
          *dirty* nil
          *launched* nil
          *timekeeper* nil
          *follower* nil
          *time* nil
          *menu* nil
          *drag* nil
          *held* nil
          *sizing* nil
          *shape* nil
          *carried* nil)
    (when wanted
      (if (start)
          (format t "windows: the window manager has the screen again, as it had when the world was saved~%")
          (format t "windows: this world was saved with the window manager running, and this machine has no screen~%")))
    (running-p)))

;; The console (lisp/console.lisp) is loaded before this file and knows no
;; CLARA.WINDOWS. It types what was copied last at Ctrl-V, at the first
;; prompt and once the window manager has gone (issue #163), and Ctrl-K and
;; Ctrl-W there copy as they do in a window (issue #318), so this hands it
;; the clipboard to read and to set.
(clara.console::provide-clipboard #'clipboard (lambda (text) (setf (clipboard) text)))
