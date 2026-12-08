; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/marks.x -- the marks m sets and ' goes to
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's mark[]: a to z, then 26 the place the last jump left and 27 the
; one before it.  Each is a place in the text, or -1 where none is set.  vi
; makes new marks as each file is read.

(module editor/vi/marks)

(def-class Marks ()
  (doc "busybox vi's marks: a place in the text under each letter, and the last two jumps."
    (example "(let ((m (Marks make))) (m put! 2 40) (list (m at 2) (m at 3)))" "(40 -1)")
    (see put!) (see jumped!))

  places  ; the 28 marks, each a place or -1

  (static
    (jump 26)    ; where the last jump left
    (before 27)  ; where the jump before it left

    (method make (self)
      (doc "Every mark unset."
        (returns Marks "New marks")
        (example "((Marks make) at (Marks jump))" "-1"))
      (new-from self (list 'places (Vector make 28 -1)))))

  (method at (self (param i INTEGER "A mark, 0 through 27"))
    (doc "Mark I's place, or -1 when unset." (returns INTEGER "A place, or -1"))
    (Vector ref i (field 'places)))

  (method put! (self (param i INTEGER "A mark, 0 through 27") (param p INTEGER "A place"))
    (doc "Mark I set at P." (returns Marks "self"))
    (Vector set! i p (field 'places))
    self)

  (method jumped! (self (param p INTEGER "The place the jump left"))
    (doc "A jump from P: the last jump's place moves to the one before, and P becomes the last, as busybox's check_context."
      (returns Marks "self")
      (example "(let ((m (Marks make))) (m jumped! 5) (m jumped! 9) (list (m at (Marks jump)) (m at (Marks before))))" "(9 5)"))
    (def v (field 'places))
    (Vector set! 27 (Vector ref 26 v) v)
    (Vector set! 26 p v)
    self))

(provide editor/vi/marks Marks)
