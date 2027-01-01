; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/options.x -- the options :set sets
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's vi_setops: each option a bit, every one off as a run starts, and
; the tab stop 8.  Two more numbers ride with them, as busybox keeps them
; beside the options: the column of the autoindent just made, and the indent
; O and cc open a line with.

(module editor/vi/options)

(import x/core/doors int& int| int-)

(def-class Options ()
  (doc "busybox vi's options, a bit each, with the tab stop and the autoindent's columns."
    (example "(let ((o (Options make))) (o on! (Options ai)) (list (o on? (Options ai)) (o on? (Options et)) (o tabstop)))" "(#t #f 8)")
    (see on?) (see on!) (see off!))

  bits       ; the options on, a bit each
  tabstop    ; the tab stop, 1 through 32
  indentcol  ; the column of the autoindent just made, or 0
  newindent  ; the indent O and cc open a line with, or -1

  (static
    ; busybox's bits
    (ai 1)     ; autoindent
    (et 2)     ; expandtab
    (fl 4)     ; flash for the bell
    (ic 8)     ; ignorecase
    (sm 16)    ; showmatch
    (sy 64)    ; syntax, x's own

    (method make (self)
      (doc "Every option off, the tab stop 8, as busybox's INIT_G."
        (returns Options "New options")
        (example "((Options make) tabstop)" "8"))
      (new-from self (list 'bits 0 'tabstop 8 'indentcol 0 'newindent -1))))

  (method on? (self (param bit INTEGER "An option's bit"))
    (doc "Whether the option BIT is on." (returns BOOL "True when on")
      (example "((Options make) on? (Options ic))" "#f"))
    (not (= (int& (field 'bits) bit) 0)))

  (method on! (self (param bit INTEGER "An option's bit"))
    (doc "The option BIT on." (returns Options "self"))
    (set-field! 'bits (int| (field 'bits) bit))
    self)

  (method off! (self (param bit INTEGER "An option's bit"))
    (doc "The option BIT off." (returns Options "self")
      (example "(let ((o (Options make))) (o on! (Options sm)) (o off! (Options sm)) (o on? (Options sm)))" "#f"))
    (set-field! 'bits (int- (field 'bits) (int& (field 'bits) bit)))
    self)

  (method tabstop (self)
    (doc "The tab stop." (returns INTEGER "Columns"))
    (field 'tabstop))

  (method tabstop! (self (param n INTEGER "Columns, 1 through 32"))
    (doc "The tab stop made N." (returns Options "self")
      (example "(((Options make) tabstop! 4) tabstop)" "4"))
    (set-field! 'tabstop n)
    self)

  (method indentcol (self)
    (doc "The column of the autoindent just made, or 0." (returns INTEGER "A column"))
    (field 'indentcol))

  (method indentcol! (self (param col INTEGER "A column, or 0"))
    (doc "The column of the autoindent just made made COL." (returns Options "self"))
    (set-field! 'indentcol col)
    self)

  (method newindent (self)
    (doc "The indent O and cc open a line with, or -1." (returns INTEGER "A column, or -1"))
    (field 'newindent))

  (method newindent! (self (param col INTEGER "A column, or -1"))
    (doc "The indent O and cc open a line with made COL." (returns Options "self"))
    (set-field! 'newindent col)
    self))

(provide editor/vi/options Options)
