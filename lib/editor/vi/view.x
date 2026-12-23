; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/view.x -- the part of the text the screen is over
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's screenbegin, offset, rows, columns, crow and ccol: the size of the
; screen, the first byte and the columns scrolled off to the left, and where
; the cursor shows.  Motions and the refresh read these many times a key, and
; a function to read one costs several times the read, so a View keeps them in
; one vector of slots, its cells, and a host reads and sets a slot itself:
; (obj-ref cells view-rows), (obj-set! cells view-top p).  The view- names are
; the slots' places in the object, whose first is the vector's length.

(module editor/vi/view)

(import x/core/doors obj-make obj-ref obj-set!)

(def %vw-vector ((prim-ref (lit type) (lit of)) (Vector make 0 ())))
(def %vw-slots 7)
(def view-top 1)         ; the first byte on the screen
(def view-rows 2)        ; the screen's size, the bottom line in it
(def view-columns 3)
(def view-row 4)         ; the cursor's row and column on the screen
(def view-column 5)
(def view-left 6)        ; the columns scrolled off to the left
(def view-drawn-left 7)  ; as many as the last refresh drew with

(def %vw-cells
  (fn (_)
    (def c (obj-make %vw-vector 8))
    (obj-set! c 0 %vw-slots)
    (obj-set! c view-top 0) (obj-set! c view-rows 24) (obj-set! c view-columns 80)
    (obj-set! c view-row 0) (obj-set! c view-column 0)
    (obj-set! c view-left 0) (obj-set! c view-drawn-left 0)
    c))

(def-class View ()
  (doc "The part of the text busybox vi's screen is over: the screen's size, its first byte and left column, and where the cursor shows."
    (example "(let ((v (View make))) (list (v row) (v column)))" "(0 0)")
    (see cells))

  cells     ; the state, a vector of the slots the view- names place

  (static
    (method make (self)
      (doc "The top of the text on a screen of 24 rows by 80 columns, the cursor in the corner."
        (returns View "New view")
        (example "((View make) row)" "0"))
      (new-from self (list 'cells (%vw-cells)))))

  (method cells (self)
    (doc "The state, whose slots a host reads and sets at the view- names, with no send and no call. They are the same cells for the View's life, so a host takes them once."
      (returns ANY "The cells")
      (example "(let ((v (View make))) (eq? (v cells) (v cells)))" "#t"))
    (field 'cells))

  (method row (self)
    (doc "The row of the screen the cursor shows on, 0 the top."
      (returns INTEGER "The row"))
    (obj-ref (field 'cells) view-row))

  (method column (self)
    (doc "The column of the screen the cursor shows in, 0 the left."
      (returns INTEGER "The column"))
    (obj-ref (field 'cells) view-column)))

(provide editor/vi/view View view-top view-rows view-columns view-row view-column
  view-left view-drawn-left)
