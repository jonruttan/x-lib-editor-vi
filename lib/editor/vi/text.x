; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/text.x -- the text vi edits and its undo
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's text and its undo stack: an editor/buffer Buffer and the
; editor/undo Undo over it, and the Buffer's view as last taken.  Each change
; answers the view taken after it, (TEXT ADDRESS END VERSION NEWLINES), which
; vi keeps so the motions and the redraw read it without a send.  A Buffer
; holds its block's address, which a state image can not carry, so a Text is
; made as each run starts.

(module editor/vi/text)

(import editor/buffer Buffer)
(import editor/undo Undo)
(import x/core/doors str-byte-len)

; The Buffer's view taken again after a change, the change count with it;
; GET and PUT are a Text's field and set-field!, called as functions because
; a send to self costs what any send does
(def %t-took
  (fn (_ get put)
    (put 'view (List append ((get 'buf) view) (list (get 'mod))))
    (get 'view)))

; N, an Undo's answer, kept as the change count
(def %t-counted (fn (_ put n) (put 'mod n) n))

(def-class Text ()
  (doc "busybox vi's text and its undo: a Buffer, the Undo over it, and the Buffer's view as last taken."
    (example "(let ((t (Text make))) (t insert! 0 \"a\\nb\\n\") (list (t lines-before 3) (first (rest (rest (t view))))))" "(1 4)")
    (see view) (see lines-before))

  buf       ; the Buffer
  undo      ; the Undo over it
  view      ; after the last change: (TEXT ADDRESS END VERSION NEWLINES MODIFIED)
  mod       ; the Undo's change count, as its last push answered

  (static
    (method make (self)
      (doc "An empty text with nothing to undo."
        (returns Text "New text")
        (example "(first (rest (rest ((Text make) view))))" "0"))
      (let ((b (Buffer make)))
        (new-from self (list 'buf b 'undo (Undo make b) 'view (List append (b view) (list 0))
                             'mod 0)))))

  ; --- the view ----------------------------------------------------------------

  (method view (self)
    (doc "The Buffer's view as last taken, and the change count."
      (returns LIST "(TEXT ADDRESS END VERSION NEWLINES MODIFIED)"))
    (field 'view))

  ; --- changing ------------------------------------------------------------------

  (method clear! (self)
    (doc "No text." (returns LIST "The view"))
    ((field 'buf) clear!)
    (%t-took field set-field!))

  (method open! (self (param p INTEGER "An offset") (param size INTEGER "A byte count"))
    (doc "busybox's text_hole_make: SIZE bytes of spaces opened at P." (returns LIST "The view"))
    ((field 'buf) open! p size)
    (%t-took field set-field!))

  (method byte-set! (self (param p INTEGER "An offset") (param b INTEGER "A byte"))
    (doc "The byte at P made B." (returns LIST "The view"))
    ((field 'buf) byte-set! p b)
    (%t-took field set-field!))

  (method insert-byte! (self (param p INTEGER "An offset") (param b INTEGER "A byte"))
    (doc "B put in at P." (returns LIST "The view"))
    ((field 'buf) insert-byte! p b)
    (%t-took field set-field!))

  (method insert! (self (param p INTEGER "An offset") (param s STRING "The bytes"))
    (doc "S put in at P." (returns LIST "The view")
      (example "(let ((t (Text make))) (first (rest (rest (t insert! 0 \"ab\")))))" "2"))
    ((field 'buf) insert! p s)
    (%t-took field set-field!))

  (method typed! (self (param p INTEGER "An offset") (param b INTEGER "A byte")
                       (param how INTEGER "none, alone, chain or queued"))
    (doc "B put in at P and recorded as HOW says, in one call: a byte typed."
      (returns LIST "The view")
      (example "(let ((t (Text make))) (let ((v (t typed! 0 97 1))) (list (List ref 2 v) (List ref 5 v))))" "(1 1)"))
    (%t-counted set-field! ((field 'undo) push-insert! p 1 how))
    ((field 'buf) insert-byte! p b)
    (%t-took field set-field!))

  (method inserted! (self (param p INTEGER "An offset") (param s STRING "The bytes")
                          (param how INTEGER "none, alone, chain or queued"))
    (doc "S put in at P and recorded as HOW says, in one call, as busybox's string_insert."
      (returns LIST "The view"))
    (%t-counted set-field! ((field 'undo) push-insert! p (str-byte-len s) how))
    ((field 'buf) insert! p s)
    (%t-took field set-field!))

  (method closes? (self (param p INTEGER "An offset") (param q INTEGER "Another, kept"))
    (doc "Whether taking out P through Q leaves the text ending in a newline, as busybox's text_hole_delete asks."
      (returns BOOL "True when it does"))
    ((field 'buf) closes? p q))

  (method delete! (self (param p INTEGER "An offset") (param q INTEGER "Another, kept"))
    (doc "busybox's text_hole_delete: P through Q taken out; the view is taken again."
      (returns INTEGER "Where the text after them now starts"))
    (let ((at ((field 'buf) delete! p q)))
      (%t-took field set-field!)
      at))

  (method read! (self (param fd INTEGER "A descriptor") (param p INTEGER "An offset")
                      (param size INTEGER "The bytes to read"))
    (doc "SIZE bytes read from FD in at P; the view is taken again." (returns INTEGER "The bytes read"))
    (let ((cnt ((field 'buf) read! fd p size)))
      (%t-took field set-field!)
      cnt))

  ; --- reading -----------------------------------------------------------------

  (method write-to (self (param fd INTEGER "A descriptor") (param from INTEGER "From")
                         (param to INTEGER "To, not kept"))
    (doc "The bytes [FROM, TO) written to FD." (returns INTEGER "The bytes written"))
    ((field 'buf) write-to fd from to))

  (method find (self (param from INTEGER "From") (param room INTEGER "The bytes searched")
                     (param pat STRING "The bytes sought") (param len INTEGER "Their count"))
    (doc "The first LEN bytes of PAT wholly in the ROOM bytes from FROM, or -1." (returns INTEGER "Its offset"))
    ((field 'buf) find from room pat len))

  (method find-any-case (self (param from INTEGER "From") (param pat STRING "The bytes sought"))
    (doc "PAT from FROM in any case, up to a NUL, or -1." (returns INTEGER "Its offset"))
    ((field 'buf) find-any-case from pat))

  (method find-nul (self (param from INTEGER "From") (param room INTEGER "The bytes searched"))
    (doc "The first NUL in the ROOM bytes from FROM, or -1." (returns INTEGER "Its offset"))
    ((field 'buf) find-nul from room))

  (method find-line (self (param li INTEGER "A line number, from 1"))
    (doc "Where line LI starts." (returns INTEGER "An offset"))
    ((field 'buf) find-line li))

  (method newlines (self)
    (doc "The text's newlines." (returns INTEGER "Their count"))
    ((field 'buf) newlines))

  (method lines-before (self (param p INTEGER "An offset"))
    (doc "The newlines before P, counted from the place the Buffer was asked for last."
      (returns INTEGER "Their count")
      (example "(let ((t (Text make))) (t insert! 0 \"a\\nb\\nc\\n\") (t lines-before 4))" "2"))
    ((field 'buf) lines-before p))

  ; --- undo --------------------------------------------------------------------

  (method modified (self)
    (doc "The change count." (returns INTEGER "The count"))
    (field 'mod))

  (method modified! (self (param n INTEGER "The count"))
    (doc "The change count made N: 0 once the text is written." (returns Text "self"))
    ((field 'undo) modified! n)
    (%t-counted set-field! n)
    self)

  (method flush! (self)
    (doc "busybox's flush_undo_data: nothing to undo." (returns Text "self"))
    ((field 'undo) flush!)
    self)

  (method push! (self (param src INTEGER "Where") (param len INTEGER "The bytes")
                      (param type INTEGER "A record's type"))
    (doc "busybox's undo_push." (returns INTEGER "The change count"))
    (%t-counted set-field! ((field 'undo) push! src len type)))

  (method push-insert! (self (param p INTEGER "Where") (param len INTEGER "The bytes")
                             (param how INTEGER "none, alone, chain or queued"))
    (doc "busybox's undo_push_insert." (returns INTEGER "The change count"))
    (%t-counted set-field! ((field 'undo) push-insert! p len how)))

  (method push-delete! (self (param p INTEGER "Where") (param len INTEGER "The bytes")
                             (param how INTEGER "none, alone, chain or queued"))
    (doc "busybox's undo_push_delete." (returns INTEGER "The change count"))
    (%t-counted set-field! ((field 'undo) push-delete! p len how)))

  (method commit! (self)
    (doc "busybox's undo_queue_commit." (returns INTEGER "The change count"))
    (%t-counted set-field! ((field 'undo) commit!)))

  (method pop! (self)
    (doc "busybox's undo_pop: what was undone, as Undo's pop! answers; the view is taken again."
      (returns LIST "The records undone")
      (example "(let ((t (Text make))) (t insert! 0 \"abc\") (t push-delete! 1 1 1) (t delete! 1 1) (t pop!) (first (rest (rest (t view)))))" "3"))
    (let ((done ((field 'undo) pop!)))
      (%t-counted set-field! ((field 'undo) modified))
      (%t-took field set-field!)
      done))

  (method redo! (self)
    (doc "What the newest pop! undid, made again, as Undo's redo! answers it; the view is taken again."
      (returns LIST "The records made again")
      (example "(let ((t (Text make))) (t inserted! 0 \"abc\" 1) (t pop!) (list (t redo!) (first (rest (rest (t view))))))" "(((0 0 3 1)) 3)"))
    (let ((again ((field 'undo) redo!)))
      (%t-counted set-field! ((field 'undo) modified))
      (%t-took field set-field!)
      again))

  (method forget-undone! (self)
    (doc "Nothing to redo." (returns Text "self"))
    ((field 'undo) forget-undone!)
    self))

(provide editor/vi/text Text)
