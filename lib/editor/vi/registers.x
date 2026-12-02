; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/registers.x -- the registers y, d and p use
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's reg[]: a to z, 26 the one d and y use when none is named, 27 the
; line U puts back.  Each holds the text it was given and its type, busybox's
; -- 0 part of a line, 1 whole lines, 2 text across lines.  The register "x
; names is the current one until the command is done.  The count of yanks
; tells a command whether it yanked.

(module editor/vi/registers)

(import x/core/doors int+ int<)

(def-class Registers ()
  (doc "busybox vi's registers, the one named for the command, and the count of yanks."
    (example "(let ((r (Registers make))) (r put! (Registers unnamed) \"ab\" 0) (list (r get (Registers unnamed)) (r yanks) (r letter)))" "((\"ab\" . 0) 1 68)")
    (see put!) (see get) (see name!))

  regs     ; the 28 registers, each (TEXT . TYPE) or ()
  current  ; the register the command yanks into or puts from
  yanks    ; how many yanks there have been

  (static
    (unnamed 26)  ; d and y's when none is named
    (line 27)     ; the line U puts back

    (method make (self)
      (doc "Every register empty, none named, as busybox's INIT_G."
        (returns Registers "New registers")
        (example "(let ((r (Registers make))) (list (r current) (r yanks)))" "(26 0)"))
      (new-from self (list 'regs (Vector make 28 ()) 'current 26 'yanks 0))))

  (method get (self (param i INTEGER "A register, 0 through 27"))
    (doc "Register I: its text and type, or ()." (returns LIST "(TEXT . TYPE), or ()")
      (example "(null? ((Registers make) get 3))" "#t"))
    (Vector ref i (field 'regs)))

  (method put! (self (param i INTEGER "A register, 0 through 27")
                     (param text STRING "The text it holds")
                     (param type INTEGER "0 part of a line, 1 whole lines, 2 across lines"))
    (doc "Register I made TEXT of TYPE, counted as a yank." (returns Registers "self"))
    (Vector set! i (pair text type) (field 'regs))
    (set-field! 'yanks (int+ (field 'yanks) 1))
    self)

  (method clear! (self (param i INTEGER "A register, 0 through 27"))
    (doc "Register I emptied." (returns Registers "self")
      (example "(let ((r (Registers make))) (r put! 0 \"x\" 0) (r clear! 0) (null? (r get 0)))" "#t"))
    (Vector set! i () (field 'regs))
    self)

  (method current (self)
    (doc "The register the command yanks into or puts from." (returns INTEGER "A register"))
    (field 'current))

  (method name! (self (param i INTEGER "A register, 0 through 25"))
    (doc "Register I named for the command, as \"x does." (returns Registers "self")
      (example "(((Registers make) name! 2) letter)" "99"))
    (set-field! 'current i)
    self)

  (method unname! (self)
    (doc "The unnamed register current again, as a command ends." (returns Registers "self"))
    (set-field! 'current 26)
    self)

  (method yanks (self)
    (doc "How many yanks there have been." (returns INTEGER "A count"))
    (field 'yanks))

  (method letter (self)
    (doc "The current register's letter: a through z, U for the line, D for the unnamed."
      (returns INTEGER "A byte"))
    (def c (field 'current))
    (match
      ((int< c 26) (int+ 97 c))
      ((= c 27) 85)
      (#t 68))))

(provide editor/vi/registers Registers)
