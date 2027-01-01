; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/extable.x -- what each colon command does
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's colon tries the names it knows in order, each against as much of
; it as was typed, so :d is :delete and :r is :read, not :rewind.  An Extable
; keeps the names in that order, each with the fewest bytes that stand for it
; and what it runs.  A name added later is asked first, so an editor built on
; vi's can put :split ahead of the :s that takes any word starting with s.

(module editor/vi/extable)

(import x/core/doors int< str-byte-len str-byte-sub)

; a row is (NAME LEAST RUN); LEAST is 0 when any word that starts with NAME is
; the command
(def %xt-named?
  (fn (_ row word)
    (def name (first row))
    (def least (first (rest row)))
    (def n (str-byte-len word))
    (match
      ((= least 0) (%xt-starts? word name))
      ((int< n least) #f)
      (#t (%xt-starts? name word)))))

; whether S starts with HEAD
(def %xt-starts?
  (fn (_ s head)
    (def n (str-byte-len head))
    (if (int< (str-byte-len s) n) #f
      (str=? (str-byte-sub s 0 n) head))))

(def %xt-find
  (fn (self rows word)
    (match
      ((null? rows) ())
      ((%xt-named? (first rows) word) (first (rest (rest (first rows)))))
      (#t (self (rest rows) word)))))

(def-class Extable ()
  (doc "What each colon command does, by its name or what abbreviates it, asked in order."
    (example "(let ((t (Extable make (list (list \"read\" 1 'read) (list \"rewind\" 1 'rewind))))) (list (t find \"r\") (t find \"rew\")))" "('read 'rewind)")
    (see command!) (see leading!) (see copy))

  rows      ; each (NAME LEAST RUN), in the order they are asked

  (static
    (method make (self (param rows LIST "Each (NAME LEAST RUN): a command's name, the fewest bytes that stand for it, and a function of the Excommand; a LEAST of 0 takes any word that starts with NAME"))
      (doc "The commands ROWS name, asked in that order."
        (returns Extable "New table")
        (example "(null? ((Extable make ()) find \"q\"))" "#t"))
      (new-from self (list 'rows rows))))

  (method copy (self)
    (doc "A table of its own with this one's commands: one added to it is not added here."
      (returns Extable "New table")
      (example "(let ((t (Extable make ()))) (def u (t copy)) (u command! \"quit\" 1 'quit) (list (null? (t find \"q\")) (u find \"q\")))" "(#t 'quit)"))
    (new-from Extable (list 'rows (field 'rows))))

  (method command! (self (param name STRING "The command's name")
                         (param least INTEGER "The fewest bytes of it that stand for it, 1 or more")
                         (param run CALLABLE "A function of the Excommand"))
    (doc "NAME, or its first LEAST bytes or more, runs RUN, and is asked before every command already here."
      (returns Extable "self")
      (example "(let ((t (Extable make (list (list \"s\" 0 'substitute))))) (t command! \"split\" 2 'split) (list (t find \"s\") (t find \"sp\") (t find \"s/a/b/\")))" "('substitute 'split 'substitute)"))
    (set-field! 'rows (pair (list name least run) (field 'rows)))
    self)

  (method leading! (self (param name STRING "What the word starts with")
                         (param run CALLABLE "A function of the Excommand"))
    (doc "Any word that starts with NAME runs RUN, and is asked before every command already here."
      (returns Extable "self")
      (example "(((Extable make ()) leading! \"!\" 'shell) find \"!ls\")" "'shell"))
    (set-field! 'rows (pair (list name 0 run) (field 'rows)))
    self)

  (method find (self (param word STRING "A command's word, its ! taken off"))
    (doc "What WORD runs, or () when it is no command."
      (returns ANY "A function of the Excommand, or ()"))
    (%xt-find (field 'rows) word)))

(provide editor/vi/extable Extable)
