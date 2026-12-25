; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/input.x -- the keys vi is typed
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's readit and mysleep over a host's bytes: the next key, and whether one
; waits.  The host is a terminal or a script of typed keys; what it gives is two
; functions, and Input knows no more of it.

(module editor/vi/input)

(import editor/keys Keys)

(def-class Input ()
  (doc "What busybox vi is typed: the next key, and whether one waits."
    (note "READ answers the next byte, blocking, or nil at the end; READY? answers whether one comes within MS milliseconds.")
    (example "(let ((i (Input make (fn (_) 120) (fn (_ ms) #f)))) (list (i key) (i idle?)))" "(120 #t)")
    (see key) (see idle?) (see within?))

  keys      ; the Keys over the host's bytes
  ready?    ; the host's test for a byte coming
  escaped   ; whether the last key was an Escape: only then may Keys hold a byte

  (static
    (method make (self (param read CALLABLE "The next byte, blocking, or nil at the end")
                       (param ready? CALLABLE "Whether a byte comes within MS milliseconds"))
      (doc "The input over a host's READ and READY?, nothing read."
        (returns Input "New input")
        (example "(null? ((Input make (fn (_) ()) (fn (_ ms) #f)) key))" "#t"))
      (new-from self
        (list 'keys (Keys make read ready?) 'ready? ready? 'escaped #f))))

  (method key (self)
    (doc "busybox's read_key: a byte, the code of a known escape sequence, or nil at the end of the input."
      (returns ANY "A byte, a code, or nil"))
    (def c ((field 'keys) key))
    (set-field! 'escaped (if (null? c) #f (= c 27)))
    c)

  (method idle? (self)
    (doc "Whether no key waits to be read. Keys is asked only after an Escape, the one time it may hold a byte back."
      (returns BOOL "True when none waits"))
    (if (field 'escaped) ((field 'keys) idle?) (if ((field 'ready?) 0) #f #t)))

  (method within? (self (param ms INTEGER "Milliseconds"))
    (doc "busybox's mysleep: MS milliseconds, or until a byte comes; whether one did."
      (returns BOOL "True when a byte waits")
      (example "((Input make (fn (_) 120) (fn (_ ms) (= ms 9))) within? 9)" "#t"))
    ((field 'ready?) ms))

  (method cursor-reply (self)
    (doc "Where the terminal last said its cursor is, after key answered (Keys cursor-report)."
      (returns ANY "(ROW . COL), or nil"))
    ((field 'keys) cursor-reply)))

(provide editor/vi/input Input)
