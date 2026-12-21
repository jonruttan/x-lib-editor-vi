; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/shown.x -- what the screen shows
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's screen, beside what the refresh keeps so it need not format the
; rows again: the rows as last drawn and their cells, the text, top and tab
; stop they were drawn from and the colours they were drawn in, where the
; last row's line ends, the spaces rows are padded from, and the output not
; yet written.  The refresh asks these on every key, so a Shown keeps them in
; one vector of slots, its cells, and the shown- functions answer from them
; with no send.  A new or erased screen is a method, as it comes once a run
; or a redraw.

(module editor/vi/shown)

(import x/core/doors int+ int< str-byte-sub str-make obj-make obj-ref obj-set!)

; the cells: a vector of thirteen slots, slot 0 of the object holding its length
(def %sh-vector ((prim-ref (lit type) (lit of)) (Vector make 0 ())))
(def %sh-rows 0)       ; the text rows as last formatted, top first
(def %sh-cell-rows 1) ; their cell rows, nil when drawn without colour
(def %sh-out 2)        ; output not yet written, last first
(def %sh-blanks 3)     ; spaces enough for a row, sliced for padding
(def %sh-drawn 4)      ; the rows the four below were drawn for
(def %sh-version 5)    ; the text's change count they were drawn from
(def %sh-top 6)        ; the first byte on the screen
(def %sh-tabstop 7)
(def %sh-colours 8)    ; #f drawn plain, else the Theme drawn in
(def %sh-es-at 9)      ; where the last row's line ends
(def %sh-es-version 10) ; the change count, top and rows it was walked for
(def %sh-es-top 11)
(def %sh-es-rows 12)
(def %sh-slots 13)

(def %sh-get (fn (_ c k) (obj-ref c (int+ k 1))))
(def %sh-put! (fn (_ c k x) (obj-set! c (int+ k 1) x)))

(def %sh-make
  (fn (_)
    (def c (obj-make %sh-vector (int+ %sh-slots 1)))
    (obj-set! c 0 %sh-slots)
    (%sh-put! c %sh-rows ()) (%sh-put! c %sh-cell-rows ()) (%sh-put! c %sh-out ())
    (%sh-put! c %sh-blanks "") (%sh-put! c %sh-drawn ())
    (%sh-put! c %sh-version -1) (%sh-put! c %sh-top -1) (%sh-put! c %sh-tabstop -1)
    (%sh-put! c %sh-colours #f)
    (%sh-put! c %sh-es-at 0) (%sh-put! c %sh-es-version -1)
    (%sh-put! c %sh-es-top -1) (%sh-put! c %sh-es-rows -1)
    c))

; S written after what is kept for output, on a Shown's CELLS
(def shown-put
  (fn (_ c s) (%sh-put! c %sh-out (pair s (%sh-get c %sh-out)))))

; the output kept, as one string, and none kept after; () when there is none
(def shown-take
  (fn (_ c)
    (def out (%sh-get c %sh-out))
    (if (null? out) ()
      (do (%sh-put! c %sh-out ())
          (%str-concat (List reverse out))))))

; N spaces, sliced from the blanks
(def shown-spaces
  (fn (_ c n)
    (if (int< 0 n) (str-byte-sub (%sh-get c %sh-blanks) 0 n) "")))

; whether the rows on the screen are the ones drawn from the text's VERSION,
; the top TOP and the tab stop TABSTOP: no new screen or erase since
(def shown-current?
  (fn (_ c version top tabstop)
    (match
      ((not (eq? (%sh-get c %sh-rows) (%sh-get c %sh-drawn))) #f)
      ((not (= version (%sh-get c %sh-version))) #f)
      ((not (= top (%sh-get c %sh-top))) #f)
      (#t (= tabstop (%sh-get c %sh-tabstop))))))

; ROWS and their CELLS drawn, from the text's VERSION, the top TOP and the
; tab stop TABSTOP, in COLOURS: #f for none, else the Theme
(def shown-drawn!
  (fn (_ c rows cells version top tabstop colours)
    (%sh-put! c %sh-rows rows) (%sh-put! c %sh-cell-rows cells)
    (%sh-put! c %sh-drawn rows) (%sh-put! c %sh-version version)
    (%sh-put! c %sh-top top) (%sh-put! c %sh-tabstop tabstop)
    (%sh-put! c %sh-colours colours)))

; the colours the rows were drawn in: #f for none, else the Theme
(def shown-colours (fn (_ c) (%sh-get c %sh-colours)))

; where the last row's line ends, when it was walked for the text's VERSION,
; the top TOP and ROWS rows; -1 when it must be walked again
(def shown-end-at
  (fn (_ c version top rows)
    (if (if (= version (%sh-get c %sh-es-version))
          (if (= top (%sh-get c %sh-es-top)) (= rows (%sh-get c %sh-es-rows)) #f)
          #f)
      (%sh-get c %sh-es-at)
      -1)))

; AT kept as where the last row's line ends for VERSION, TOP and ROWS; AT
(def shown-end!
  (fn (_ c at version top rows)
    (%sh-put! c %sh-es-at at) (%sh-put! c %sh-es-version version)
    (%sh-put! c %sh-es-top top) (%sh-put! c %sh-es-rows rows)
    at))

(def %sh-rows-of
  (fn (self s n acc) (if (int< 0 n) (self s (int+ n -1) (pair s acc)) acc)))

(def-class Shown ()
  (doc "What busybox vi's screen shows: the rows last drawn and what they were drawn from, the spaces rows are padded from, and the output not yet written."
    (example "((Shown make) new! 3 4)" "(\"    \" \"~   \")")
    (see new!) (see cells))

  cells     ; the state, a vector of slots the shown- functions read

  (static
    (method make (self)
      (doc "No rows drawn, no output kept."
        (returns Shown "New shown")
        (example "(null? ((Shown make) rows))" "#t"))
      (new-from self (list 'cells (%sh-make)))))

  (method cells (self)
    (doc "The state, for the shown- functions: what the refresh asks on every key, with no send. They are the same cells for the Shown's life, so a host takes them once."
      (returns ANY "The cells")
      (example "(let ((s (Shown make))) (eq? (s cells) (s cells)))" "#t"))
    (field 'cells))

  (method rows (self)
    (doc "The text rows as last formatted, top first."
      (returns LIST "The rows"))
    (%sh-get (field 'cells) %sh-rows))

  (method cell-rows (self)
    (doc "The cell rows the rows were last drawn with, beside them; () when drawn without colour."
      (returns LIST "The cell rows")
      (example "(null? ((Shown make) cell-rows))" "#t"))
    (%sh-get (field 'cells) %sh-cell-rows))

  (method new! (self (param rows INTEGER "The screen's rows") (param columns INTEGER "Its columns"))
    (doc "busybox's new_screen: blanks enough for a row of COLUMNS, and ROWS - 1 rows, each after the first marked as past the text. Answers the rows."
      (returns LIST "The rows")
      (example "(List length ((Shown make) new! 24 80))" "23"))
    (let ((c (field 'cells)))
      (%sh-put! c %sh-blanks (str-make (int+ columns 16)))
      (%sh-put! c %sh-rows
        (pair (shown-spaces c columns)
          (%sh-rows-of (%str-concat (list "~" (shown-spaces c (int+ columns -1)))) (int+ rows -2) ())))
      (%sh-get c %sh-rows)))

  (method erase! (self (param rows INTEGER "The screen's rows") (param columns INTEGER "Its columns"))
    (doc "ROWS - 1 blank rows of COLUMNS, the screen erased. Answers the rows."
      (returns LIST "The rows")
      (example "(let ((s (Shown make))) (s new! 3 2) (s erase! 3 2))" "(\"  \" \"  \")"))
    (let ((c (field 'cells)))
      (%sh-put! c %sh-rows (%sh-rows-of (shown-spaces c columns) (int+ rows -1) ()))
      (%sh-get c %sh-rows))))

(provide editor/vi/shown Shown shown-put shown-take shown-spaces shown-current?
  shown-drawn! shown-colours shown-end-at shown-end!)
