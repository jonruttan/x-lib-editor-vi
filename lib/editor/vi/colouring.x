; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/colouring.x -- the grammar and the cells a file is coloured by
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; Two things kept between one draw of the screen and the next: the grammar
; x/tool/syntax finds for the file being edited, looked for again when its name
; changes, and the cells of the text on the screen.  A grammar can be chosen
; for a file instead; the choice holds for that file alone.

(module editor/vi/colouring)

(import x/tool/syntax)
(import x/core/doors int+ int- int< str-byte-len str-byte-sub)

(def-class Colouring ()
  (doc "The grammar a file is coloured by, and the coloured cells of the text on the screen."
    (example "(let ((c (Colouring make))) ((c grammar \"a.x\" (fn (_) \"\")) name))" "'x")
    (see grammar) (see choose!) (see colour!) (see cells-at))

  found       ; the grammar found for a file, nil for none
  found-for   ; the name of that file
  chosen      ; the grammar chosen, nil for none
  chosen-for  ; the name of the file it was chosen for
  cells       ; the coloured text's cells, one a byte (Syntax cells)
  at          ; where in the text they start

  (static
    (method make (self)
      (doc "No grammar found or chosen, and nothing coloured."
        (returns Colouring "New colouring")
        (example "(null? ((Colouring make) chosen \"a.x\"))" "#t"))
      (new-from self
        (list 'found () 'found-for () 'chosen () 'chosen-for () 'cells "" 'at 0))))

  (method choose! (self (param grammar ANY "The Syntax, or nil for the file's own")
                        (param name ANY "The file's name, or nil"))
    (doc "The file NAME coloured by GRAMMAR, until another is chosen."
      (returns Colouring "self"))
    (set-field! 'chosen grammar)
    (set-field! 'chosen-for name)
    self)

  (method chosen (self (param name ANY "The file's name, or nil"))
    (doc "The grammar chosen for the file NAME, nil for none."
      (returns ANY "A Syntax, or nil")
      (example "(let ((n \"notes\")) ((((Colouring make) choose! (Syntax x) n) chosen n) name))" "'x"))
    (if (eq? (field 'chosen-for) name) (field 'chosen) ()))

  (method grammar (self (param name ANY "The file's name, or nil")
                        (param ends CALLABLE "The text's first and last lines, asked for only to look for a grammar"))
    (doc "The grammar for the file NAME: the one chosen for it, else the one its name and ENDS, where a modeline or a #! line is, tell of."
      (returns ANY "A Syntax, or nil"))
    (def chosen (if (eq? (field 'chosen-for) name) (field 'chosen) ()))
    (match
      ((not (null? chosen)) chosen)
      ((null? name) ())
      ((eq? name (field 'found-for)) (field 'found))
      (#t (do (set-field! 'found-for name)
              (set-field! 'found (Syntax for-file name (ends)))
              (field 'found)))))

  (method colour! (self (param grammar ANY "The Syntax") (param text STRING "The text")
                        (param at INTEGER "The first byte") (param len INTEGER "How many bytes")
                        (param end INTEGER "Where the text ends"))
    (doc "LEN bytes of TEXT from AT coloured by GRAMMAR, in place of what was."
      (returns Colouring "self")
      (example "(((Colouring make) colour! (Syntax x) \"(f 1)\" 0 5 5) cells-at 0 5)" "\"JI DJ\""))
    (set-field! 'at at)
    (set-field! 'cells
      (if (= len 0) "" (Syntax cells (grammar spans text at len end) at len)))
    self)

  (method cells-at (self (param p INTEGER "A place in the text") (param n INTEGER "How many bytes"))
    (doc "The cells of the N bytes at P, nil when any was not coloured."
      (returns ANY "N cells, or nil")
      (example "(null? ((Colouring make) cells-at 0 1))" "#t"))
    (def i (int- p (field 'at)))
    (def cells (field 'cells))
    (if (if (int< i 0) #f (int< (int+ i (int- n 1)) (str-byte-len cells)))
      (str-byte-sub cells i n)
      ())))

(provide editor/vi/colouring Colouring)
