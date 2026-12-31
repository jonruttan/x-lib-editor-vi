; # x-lib-editor-vi -- the vi editor, as a library
;
; ## lib/editor/vi/field.x -- a text handed to vi by another program
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; Where busybox's vi has a file, a field has the text its host gave: a write
; with no name keeps the text here, and the host is answered what was kept last.
; The rectangle is asked for when the run starts and when the host says it
; moved, and holds in between, so vi's size and its corner change together.

(module editor/vi/field)

(import x/core/doors int< str-byte-ref str-byte-len int-)

(def %fd-max (fn (_ a b) (if (int< a b) b a)))

(def-class Field ()
  (doc "A text another program hands to vi: what it was, what was kept of it, and the rectangle it is edited in."
    (example "(let ((f (Field make \"a\" (fn (_) (list 0 0 5 20))))) (f keep! \"b\\n\") (f answer))" "\"b\\n\"")
    (see answer) (see keep!) (see drop!))

  text      ; as the host gave it, its last line ended
  kept      ; as a write kept it last, or nil
  dropped   ; whether the editing ended by dropping what was not kept
  where     ; (where) answers the rectangle
  rect      ; as it was asked for last

  (static
    (method make (self (param text STRING "The text")
                       (param where CALLABLE "Answers the rectangle, (ROW COL ROWS COLS)"))
      (doc "TEXT in the rectangle WHERE answers, nothing kept. A last line with no newline gets one, as in a file vi reads. A rectangle under 2 rows or 2 columns raises 'value."
        (returns Field "New field")
        (example "((Field make \"a\" (fn (_) (list 0 0 5 20))) answer)" "\"a\\n\"")
        (example "(guard (e (Err label e)) (Field make \"a\" (fn (_) (list 0 0 1 20))))" "'value"))
      (def r (where))
      (if (if (int< (List ref 2 r) 2) #t (int< (List ref 3 r) 2))
        (Err raise (lit value) "vi: the rectangle is under 2 rows or 2 columns" (list (pair (lit rect) r)))
        ())
      (def n (str-byte-len text))
      (def ended? (if (int< 0 n) (= (str-byte-ref text (int- n 1)) 10) #f))
      (new-from self
        (list 'text (if ended? text (Str8 append text "\n")) 'kept () 'dropped #f
              'where where 'rect r))))

  (method rect (self)
    (doc "The rectangle as it was asked for last." (returns LIST "(ROW COL ROWS COLS)"))
    (field 'rect))

  (method moved! (self)
    (doc "The rectangle asked for again. One too small to draw in counts as 2 rows or 2 columns: the text is not given up for it."
      (returns LIST "(ROW COL ROWS COLS)")
      (example "(let ((f (Field make \"a\" (let ((rs (list (list 0 0 5 20) (list 3 4 1 9)))) (fn (_) (def r (first rs)) (set! rs (rest rs)) r))))) (f moved!))" "(3 4 2 9)"))
    (def r ((field 'where)))
    (set-field! 'rect
      (list (first r) (List ref 1 r) (%fd-max 2 (List ref 2 r)) (%fd-max 2 (List ref 3 r))))
    (field 'rect))

  (method keep! (self (param s STRING "The text"))
    (doc "S kept, in place of what was kept before." (returns Field "self"))
    (set-field! 'kept s)
    self)

  (method drop! (self)
    (doc "The editing ended with :q! or ZQ." (returns Field "self"))
    (set-field! 'dropped #t)
    self)

  (method begin! (self)
    (doc "Nothing kept and nothing dropped: the startup commands are done, and the editing begins."
      (returns Field "self"))
    (set-field! 'kept ())
    (set-field! 'dropped #f)
    self)

  (method current (self)
    (doc "The text as kept last, or as the host gave it." (returns STRING "The text"))
    (if (null? (field 'kept)) (field 'text) (field 'kept)))

  (method answer (self)
    (doc "What the host is answered: the text as kept last; with none kept, nil when the editing was dropped and the text as given when it was not."
      (returns ANY "The text, or nil")
      (example "(null? (((Field make \"a\" (fn (_) (list 0 0 5 20))) drop!) answer))" "#t"))
    (if (if (field 'dropped) (null? (field 'kept)) #f) () (self current))))

(provide editor/vi/field Field)
