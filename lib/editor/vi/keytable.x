; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/keytable.x -- what each key does
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A key in command mode, with the four things vi asks of it: the command it
; runs, the range it makes as the motion after an operator, whether . repeats
; it, and whether '' comes back from it.  busybox spells these as a switch and
; lists of characters; a Keytable keeps them by the key, so a key costs the
; same wherever it stands, and an editor built on vi's adds its own.
;
; A key is a byte, or one of the negative codes of editor/keys.  The slots are
; one vector, four runs of a slot a key, and keytable-at reads one with no send.

(module editor/vi/keytable)

(import x/core/doors int+ int- int* int< obj-make obj-ref obj-set!)
(import editor/keys Keys)

(def %kt-vector ((prim-ref (lit type) (lit of)) (Vector make 0 ())))
(def %kt-low (Keys ctrl-left))              ; the lowest code a key has
(def %kt-high 255)                          ; the highest, a byte
(def %kt-span (int+ (int- %kt-high %kt-low) 1))
(def %kt-slots (int* %kt-span 4))

; where each run starts, as what is added to a key to give its slot: slot 0 of
; the object holds the vector's length
(def kt-command (int- 1 %kt-low))                    ; a function of the key, or nil
(def kt-motion (int+ kt-command %kt-span))           ; one of the operator, the key and the cursor, or nil
(def kt-repeats (int+ kt-motion %kt-span))           ; #t when . repeats it, or nil
(def kt-jumps (int+ kt-repeats %kt-span))            ; #t when '' comes back from it, or nil

; what CELLS hold for the key C in the run RUN, or nil when C is no key
(def keytable-at
  (fn (_ cells c run)
    (match
      ((int< c %kt-low) ())
      ((int< %kt-high c) ())
      (#t (obj-ref cells (int+ c run))))))

; the slots from I on, each as FROM has it, or nil when FROM is nil
(def %kt-fill!
  (fn (self cells from i)
    (if (int< %kt-slots i) cells
      (do (obj-set! cells i (if (null? from) () (obj-ref from i)))
          (self cells from (int+ i 1))))))

(def %kt-cells
  (fn (_ from)
    (def c (obj-make %kt-vector (int+ %kt-slots 1)))
    (obj-set! c 0 %kt-slots)
    (%kt-fill! c from 1)))

(def %kt-put!
  (fn (self cells keys run x)
    (match
      ((null? keys) ())
      ((if (int< (first keys) %kt-low) #t (int< %kt-high (first keys)))
        (Err raise (lit vi-key) "vi: not a key" (first keys)))
      (#t (do (obj-set! cells (int+ (first keys) run) x)
              (self cells (rest keys) run x))))))

(def-class Keytable ()
  (doc "What each key does in vi's command mode: its command, its range as a motion, whether . repeats it and whether '' comes back from it."
    (example "(let ((t (Keytable make))) (t command! (list 81) (fn (_ c) (+ c 1))) ((t command 81) 81))" "82")
    (see command!) (see motion!) (see repeats!) (see jumps!) (see copy))

  cells     ; the slots, keytable-at reads them

  (static
    (method make (self)
      (doc "No key does anything."
        (returns Keytable "New table")
        (example "(null? ((Keytable make) command 104))" "#t"))
      (new-from self (list 'cells (%kt-cells ())))))

  (method copy (self)
    (doc "A table of its own holding what this one does: a key changed in it stays as it was here."
      (returns Keytable "New table")
      (example "(let ((t (Keytable make))) (def u (t copy)) (u repeats! (list 120)) (list (t repeats? 120) (u repeats? 120)))" "(#f #t)"))
    (new-from Keytable (list 'cells (%kt-cells (field 'cells)))))

  (method cells (self)
    (doc "The slots, for keytable-at: what a host asks on every key, with no send. They are the same cells for the table's life, so a host takes them once."
      (returns ANY "The cells")
      (example "(let ((t (Keytable make))) (eq? (t cells) (t cells)))" "#t"))
    (field 'cells))

  (method command! (self (param keys LIST "Keys, each a byte or a code of editor/keys")
                         (param run ANY "A function of the key, or () for none"))
    (doc "Each of KEYS runs RUN, called with the key."
      (returns Keytable "self"))
    (%kt-put! (field 'cells) keys kt-command run)
    self)

  (method motion! (self (param keys LIST "Keys, each a byte or a code of editor/keys")
                        (param range ANY "A function of the operator, the key and the cursor, or () for none"))
    (doc "After an operator, each of KEYS makes the range RANGE answers: (TYPE FROM . TO), both ends in it, TYPE the register's, or () when the motion made none."
      (returns Keytable "self")
      (example "(let ((t (Keytable make))) (t motion! (list 108) (fn (_ op c p) (pair 0 (pair p p)))) ((t motion 108) 100 108 7))" "(0 7 . 7)"))
    (%kt-put! (field 'cells) keys kt-motion range)
    self)

  (method repeats! (self (param keys LIST "Keys, each a byte or a code of editor/keys"))
    (doc "Each of KEYS changes the text, so . repeats it."
      (returns Keytable "self"))
    (%kt-put! (field 'cells) keys kt-repeats #t)
    self)

  (method jumps! (self (param keys LIST "Keys, each a byte or a code of editor/keys"))
    (doc "Each of KEYS leaves the place it was typed at for '' to come back to."
      (returns Keytable "self")
      (example "(let ((t (Keytable make))) (t jumps! (list 71)) (list (t jumps? 71) (t jumps? 72)))" "(#t #f)"))
    (%kt-put! (field 'cells) keys kt-jumps #t)
    self)

  (method command (self (param key INTEGER "A key"))
    (doc "What KEY runs, or () for nothing."
      (returns ANY "A function of the key, or ()"))
    (keytable-at (field 'cells) key kt-command))

  (method motion (self (param key INTEGER "A key"))
    (doc "What makes KEY's range after an operator, or () when it is no motion."
      (returns ANY "A function, or ()"))
    (keytable-at (field 'cells) key kt-motion))

  (method repeats? (self (param key INTEGER "A key"))
    (doc "Whether . repeats KEY."
      (returns BOOL "True when it does")
      (example "((Keytable make) repeats? 120)" "#f"))
    (not (null? (keytable-at (field 'cells) key kt-repeats))))

  (method jumps? (self (param key INTEGER "A key"))
    (doc "Whether '' comes back from KEY."
      (returns BOOL "True when it does"))
    (not (null? (keytable-at (field 'cells) key kt-jumps)))))

(provide editor/vi/keytable Keytable keytable-at kt-command kt-motion kt-repeats kt-jumps)
