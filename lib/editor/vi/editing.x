; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/editing.x -- where the cursor is and what the keys mean
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's dot, cmdcnt, cmd_mode, cindex, keep_index, cmd_error, rstart and
; editing, with the dot do_cmd began at and the line U puts back.  Every motion
; reads and sets these, so an Editing keeps them as a View does its state, in
; one vector of slots, its cells, and a host reads and sets a slot itself:
; (obj-ref cells ed-dot), (obj-set! cells ed-dot p).  The ed- names are the
; slots' places in the object, whose first is the vector's length.

(module editor/vi/editing)

(import x/core/doors obj-make obj-ref obj-set!)

(def %ed-vector ((prim-ref (lit type) (lit of)) (Vector make 0 ())))
(def %ed-slots 10)
(def ed-dot 1)         ; the cursor, a place in the text
(def ed-count 2)       ; the number typed before a command, 0 for none
(def ed-mode 3)        ; 0 command, 1 insert, 2 replace
(def ed-aim 4)         ; the column j and k aim for; -1 is the line's end
(def ed-keep-aim 5)    ; whether the refresh leaves the aim as it is
(def ed-error 6)       ; whether the command failed
(def ed-began 7)       ; the dot the command began at
(def ed-replace-at 8)  ; where R began, which backspace stops at
(def ed-open 9)        ; over 0 while the file is edited, 0 to leave it
(def ed-line 10)       ; where the line U puts back begins, -1 for none

(def %ed-cells
  (fn (_)
    (def c (obj-make %ed-vector 11))
    (obj-set! c 0 %ed-slots)
    (obj-set! c ed-dot 0) (obj-set! c ed-count 0) (obj-set! c ed-mode 0)
    (obj-set! c ed-aim 0) (obj-set! c ed-keep-aim #f) (obj-set! c ed-error #f)
    (obj-set! c ed-began 0) (obj-set! c ed-replace-at 0)
    (obj-set! c ed-open 0) (obj-set! c ed-line -1)
    c))

(def-class Editing ()
  (doc "The state of busybox vi's editing: the cursor, the count typed, the mode, and what a command leaves for the next."
    (example "(let ((e (Editing make))) (list (e dot) (e mode)))" "(0 0)")
    (see cells))

  cells     ; the state, a vector of the slots the ed- names place

  (static
    (method make (self)
      (doc "The cursor at the start of the text, in command mode, no count typed."
        (returns Editing "New editing")
        (example "((Editing make) dot)" "0"))
      (new-from self (list 'cells (%ed-cells)))))

  (method cells (self)
    (doc "The state, whose slots a host reads and sets at the ed- names, with no send and no call. They are the same cells for the Editing's life, so a host takes them once."
      (returns ANY "The cells")
      (example "(let ((e (Editing make))) (eq? (e cells) (e cells)))" "#t"))
    (field 'cells))

  (method dot (self)
    (doc "The cursor, a place in the text."
      (returns INTEGER "The byte's offset"))
    (obj-ref (field 'cells) ed-dot))

  (method mode (self)
    (doc "What a key is: 0 a command, 1 text to insert, 2 text to put over what is there."
      (returns INTEGER "The mode"))
    (obj-ref (field 'cells) ed-mode)))

(provide editor/vi/editing Editing ed-dot ed-count ed-mode ed-aim ed-keep-aim ed-error
  ed-began ed-replace-at ed-open ed-line)
