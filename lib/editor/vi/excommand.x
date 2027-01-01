; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/excommand.x -- a colon command as it was typed
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; What busybox's colon takes a line apart into before it looks at the
; command's name -- buf, cmd, args, useforce, the addresses b and e, and the
; range q to r they name.  A command gets it whole and asks for what it needs.

(module editor/vi/excommand)

(def-class Excommand ()
  (doc "A colon command as it was typed: its word, its argument, its addresses and the text they name."
    (example "(let ((x (Excommand make (list 'word \"w\" 'args \"notes.txt\" 'force? #t)))) (list (x word) (x args) (x force?)))" "(\"w\" \"notes.txt\" #t)")
    (see word) (see args) (see force?) (see from) (see to))

  line        ; the whole line
  at          ; where the word starts in it
  word        ; the command's word, its ! taken off
  args        ; what follows the word and the blanks after it
  force?      ; whether the word ended in !
  addressed?  ; whether an address was given
  range?      ; whether two were
  first-line  ; the first address, a line's number, or -1
  last-line   ; the last address, or the only one, or -1
  from        ; where the text they name starts
  to          ; its last byte

  (static
    (method make (self (param parts LIST "A name and a value for each part that is known"))
      (doc "The command PARTS describe."
        (returns Excommand "New command"))
      (new-from self parts)))

  (method over! (self (param from INTEGER "Where the text starts") (param to INTEGER "Its last byte"))
    (doc "The text the addresses name made FROM through TO." (returns Excommand "self")
      (example "(let ((x (Excommand make (list 'word \"d\")))) (x over! 4 9) (list (x from) (x to)))" "(4 9)"))
    (set-field! 'from from)
    (set-field! 'to to)
    self)

  (method line (self)
    (doc "The whole line, its : taken off." (returns STRING "The line"))
    (field 'line))

  (method at (self)
    (doc "Where the word starts in the line, for a command that reads the line itself."
      (returns INTEGER "The byte's offset"))
    (field 'at))

  (method word (self)
    (doc "The command's word as it was typed, at most nine bytes, without the ! that forces it."
      (returns STRING "The word"))
    (field 'word))

  (method args (self)
    (doc "What follows the word, without the blanks before it." (returns STRING "The argument, \"\" for none"))
    (field 'args))

  (method force? (self)
    (doc "Whether the word ended in !." (returns BOOL "True when it did"))
    (field 'force?))

  (method addressed? (self)
    (doc "Whether an address was given; with none, from and to are the whole text."
      (returns BOOL "True when one was"))
    (field 'addressed?))

  (method range? (self)
    (doc "Whether two addresses were given." (returns BOOL "True when they were"))
    (field 'range?))

  (method first-line (self)
    (doc "The first of two addresses." (returns INTEGER "A line's number, or -1"))
    (field 'first-line))

  (method last-line (self)
    (doc "The last address, or the only one." (returns INTEGER "A line's number, or -1"))
    (field 'last-line))

  (method from (self)
    (doc "Where the text the addresses name starts." (returns INTEGER "The byte's offset"))
    (field 'from))

  (method to (self)
    (doc "The last byte of the text the addresses name." (returns INTEGER "The byte's offset"))
    (field 'to)))

(provide editor/vi/excommand Excommand)
