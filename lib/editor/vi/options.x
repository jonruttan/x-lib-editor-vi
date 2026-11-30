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

; each name :set takes, short and long, and its bit
(def %op-names
  (list (pair "ai" 1) (pair "autoindent" 1)
        (pair "et" 2) (pair "expandtab" 2)
        (pair "fl" 4) (pair "flash" 4)
        (pair "ic" 8) (pair "ignorecase" 8)
        (pair "sm" 16) (pair "showmatch" 16)
        (pair "ts" 32) (pair "tabstop" 32)
        (pair "sy" 64) (pair "syntax" 64)
        (pair "theme" 128)))

(def %op-bit
  (fn (self name opts)
    (match
      ((null? opts) 0)
      ((str=? name (first (first opts))) (rest (first opts)))
      (#t (self name (rest opts))))))

(def-class Options ()
  (doc "busybox vi's options, a bit each, with the tab stop and the autoindent's columns."
    (example "(let ((o (Options make))) (o on! (Options ai)) (list (o on? (Options ai)) (o on? (Options et)) (o tabstop)))" "(#t #f 8)")
    (see on?) (see on!) (see bit))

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
    (ts 32)    ; tabstop
    (sy 64)    ; syntax, x's own
    (th 128)   ; theme, x's own

    (method make (self)
      (doc "Every option off, the tab stop 8, as busybox's INIT_G."
        (returns Options "New options")
        (example "((Options make) tabstop)" "8"))
      (new-from self (list 'bits 0 'tabstop 8 'indentcol 0 'newindent -1)))

    (method bit (self (param name STRING "An option's name, short or long"))
      (doc "The bit of the option NAME, or 0 for none."
        (returns INTEGER "Its bit")
        (example "(list (Options bit \"expandtab\") (Options bit \"et\") (Options bit \"x\"))" "(2 2 0)"))
      (%op-bit name %op-names)))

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
