;;; Emoji, a window that types a picture (Julio's issue #251)
;;;
;;; No key of the keyboard types an emoji. This application shows the
;;; pictures in a grid. The arrows move the pick, and Enter or a click
;;; copies the picked emoji, which Ctrl-V then types in any window of text.
;;; The status row at the lower edge says so, and shows the code of the
;;; picked emoji. There is no table of names: a picture and its code are all
;;; it shows.
;;;
;;; The window is the thread's that opens it, as every application's is. The
;;; grid of pictures is drawn in the family Emoji, and the status row in the
;;; letters that the windows of text use. OPEN-GRID makes the window and the
;;; state, KEY and POINT change the state, RENDER draws, and RUN is the loop
;;; that the launcher starts a thread for.

(defpackage "CLARA.EMOJI"
  (:use "COMMON-LISP"))
(in-package "CLARA.EMOJI")

;; The emoji that the grid shows, a vector of their codes, made once: every
;; one of CLARA.DRAW's list that is a picture by default and stands by
;; itself. The ones that are a letter until they are told (issue #254), the
;; five skin tones, and the letters that a flag's region is spelt in are
;; left out, because they are no picture of their own.
(defvar *codes* nil)

(defun codes ()
  (or *codes*
      (setq *codes*
            (let ((table clara.draw::*emoji*) (list nil))
              (loop for i from 0 below (length table) by 2
                    do (loop for code from (svref table i) to (svref table (1+ i))
                             do (unless (or (clara.draw::text-default-p (code-char code))
                                            (<= #x1F1E6 code #x1F1FF)
                                            (<= #x1F3FB code #x1F3FF))
                                  (setq list (cons code list)))))
              (coerce (nreverse list) 'vector)))))

;; A picker: its window and the surface it draws on; the font of the
;; pictures (FACES) and of the status row (TEXT); how wide a picture is
;; (BOX) and how high a line of it (LINE); a cell of the grid, CELLW by
;; CELLH pixels, and the status row STATUSH high under COLS by ROWS cells;
;; which emoji is picked, counted from 0, and the first row that is shown;
;; the three colours; a message for the status row until the next key; and
;; whether the window is to close.
(defstruct grid
  window surface faces text
  box line cellw cellh statush
  cols rows picked top
  ink paper accent
  message done)

;;; The status row

;; What the status row says: the message of the last key, or the code of the
;; picked emoji and how to use the window.
(defun status (grid)
  (or (grid-message grid)
      (format nil "U+~X   Enter or a click copies it, Ctrl-V types it"
              (svref (codes) (grid-picked grid)))))

;;; Drawing

;; The window shows the pictures from the first row on, the picked one on a
;; ground of its own, and the status under them. Then the surface reaches
;; the screen.
(defun render (grid)
  (let* ((surface (grid-surface grid)) (cellw (grid-cellw grid)) (cellh (grid-cellh grid))
         (cols (grid-cols grid)) (rows (grid-rows grid)) (top (grid-top grid))
         (codes (codes)) (faces (grid-faces grid)) (box (grid-box grid)) (line (grid-line grid)))
    (clara.draw:fill-rectangle surface 0 0 (* cols cellw) (* rows cellh) (grid-paper grid))
    (dotimes (r rows)
      (dotimes (c cols)
        (let ((index (+ (* (+ top r) cols) c)))
          (when (< index (length codes))
            (let ((x (* c cellw)) (y (* r cellh)))
              (when (= index (grid-picked grid))
                (clara.draw:fill-rectangle surface x y cellw cellh (grid-accent grid)))
              (clara.draw:draw-text surface (+ x (floor (- cellw box) 2)) (+ y (floor (- cellh line) 2))
                                    (string (code-char (svref codes index))) (grid-ink grid) nil faces))))))
    (let ((y (* rows cellh)))
      (clara.draw:fill-rectangle surface 0 y (* cols cellw) (grid-statush grid) (grid-accent grid))
      (clara.draw:draw-text surface 4 y (status grid) (grid-paper grid) nil (grid-text grid)))
    (clara.windows:show (grid-window grid))))

;;; Moving the pick

;; The first row shown follows the pick, so that the picked emoji is always
;; in the window.
(defun scroll (grid)
  (let ((row (floor (grid-picked grid) (grid-cols grid))))
    (cond ((< row (grid-top grid))
           (setf (grid-top grid) row))
          ((>= row (+ (grid-top grid) (grid-rows grid)))
           (setf (grid-top grid) (+ (- row (grid-rows grid)) 1))))))

;; The pick moves by DELTA, and stays within the list.
(defun move (grid delta)
  (let ((new (+ (grid-picked grid) delta)))
    (when (and (>= new 0) (< new (length (codes))))
      (setf (grid-picked grid) new)
      (scroll grid))))

;; The picked emoji is the one that was copied, and Ctrl-V types it now.
(defun copy (grid)
  (let ((code (svref (codes) (grid-picked grid))))
    (setf (clara.windows:clipboard) (string (code-char code))
          (grid-message grid) (format nil "U+~X copied, Ctrl-V types it" code))))

;;; The keys and the pointer

;; An arrow moves the pick, Enter copies it, and Ctrl-Q closes the window.
;; Shift has no meaning here, as in Settings.
(defun key (grid code)
  (setf (grid-message grid) nil)
  (let* ((code (logandc2 code clara.input:+shift+))
         (plain (clara.input:plain-arrow code)))
    (cond ((= plain clara.input:+up+) (move grid (- (grid-cols grid))))
          ((= plain clara.input:+down+) (move grid (grid-cols grid)))
          ((= plain clara.input:+left+) (move grid -1))
          ((= plain clara.input:+right+) (move grid 1))
          ((or (= code 10) (= code 13)) (copy grid))
          ((= code 17) (setf (grid-done grid) t)))))

;; The left button on a picture picks it and copies it.
(defun point (grid x y buttons)
  (when (= 1 (logand buttons 1))
    (let ((c (floor x (grid-cellw grid))) (r (floor y (grid-cellh grid))))
      (when (and (>= x 0) (>= y 0) (< c (grid-cols grid)) (< r (grid-rows grid)))
        (let ((index (+ (* (+ (grid-top grid) r) (grid-cols grid)) c)))
          (when (< index (length (codes)))
            (setf (grid-picked grid) index)
            (copy grid)))))))

(defun happened (grid event)
  (case (car event)
    (:key (key grid (cadr event)))
    (:pointer (point grid (cadr event) (caddr event) (cadddr event)))
    (:close (setf (grid-done grid) t))))

;;; The application

;; How many rows of COLS pictures the window shows: all of them, or as many
;; as the screen has room for under Y, in cells CELLH high with STATUSH more
;; for the status.
(defun rows-for (count cols cellh statush y)
  (let ((screen (clara.draw:screen)) (needed (floor (+ count (- cols 1)) cols)))
    (if screen
        (max 1 (min needed (floor (- (clara.draw:surface-height screen) (max 41 (or y 64)) 4 statush) cellh)))
        (max 1 needed))))

;; The window and the state. COLS is how many pictures a row has, ROWS how
;; many rows the window shows at once, all that fit unless it is told, and X
;; and Y are where the window goes. The window is the thread's that calls.
(defun open-grid (&key (cols 10) rows x y)
  (let* ((faces (clara.type:font "Emoji" 28))
         (text (clara.windows:text-font))
         (box (clara.draw:text-width (string (code-char #x1F600)) faces))
         (line (+ (clara.type:font-ascent faces) (clara.type:font-descent faces)))
         (cellw (+ box 8)) (cellh (+ line 6))
         (statush (clara.draw:cell-height text))
         (rows (or rows (rows-for (length (codes)) cols cellh statush y)))
         (window (clara.windows:open-window "Emoji" (* cols cellw) (+ (* rows cellh) statush)
                                            :x x :y y :events t)))
    (make-grid :window window :surface (clara.windows:window-surface window)
               :faces faces :text text :box box :line line :cellw cellw :cellh cellh :statush statush
               :cols cols :rows rows :picked 0 :top 0
               :ink (clara.draw:color 232 227 244) :paper (clara.draw:color 30 27 46)
               :accent (clara.draw:color 255 184 108))))

;; The window shows the pictures until it is to close. Whoever calls is the
;; window's program for as long: the launcher starts a thread for that.
(defun pick (&rest options)
  (let ((grid (apply #'open-grid options)))
    (unwind-protect
         (loop
           (render grid)
           (when (grid-done grid)
             (return))
           (let ((event (clara.windows:next-event (grid-window grid))))
             (when event
               (happened grid event))))
      (clara.windows:close-window (grid-window grid)))
    nil))

(clara.windows:define-application "Emoji" #'pick)
