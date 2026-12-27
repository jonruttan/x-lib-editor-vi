; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/terminal.x -- what vi asks of the terminal it runs on
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; Where vi's output goes, how large the window is, and the ways between the
; terminal's modes, the shell and a stopped process.  The host gives each as a
; function: the applet over the real terminal, the specs over a script.  The
; keys come by editor/vi/input.

(module editor/vi/terminal)

(def-class Terminal ()
  (doc "What busybox vi asks of the terminal it runs on, each answered by a function of the host's."
    (example "((Terminal make (list 'getenv (fn (_ name) name))) getenv \"HOME\")" "\"HOME\"")
    (see write) (see window) (see shell))

  write    ; (write BYTES) puts finished output on the screen
  shell    ; (shell CMD) runs a command and answers its status, as libc's system
  getenv   ; (getenv NAME) answers the variable's value, or nil
  measure  ; (measure) answers the window's size, (COLUMNS . ROWS), or nil
  raw      ; (raw) sets the terminal's raw mode
  cooked   ; (cooked) sets it back as it was
  stop     ; (stop) stops the process until it is continued

  (static
    (method make (self (param host LIST "A name and a function for each of write, shell, getenv, measure, raw, cooked and stop"))
      (doc "The terminal HOST's functions reach."
        (returns Terminal "New terminal"))
      (new-from self host)))

  (method write (self (param s STRING "The bytes"))
    (doc "S on the screen." (returns ANY "What the host answers"))
    ((field 'write) s))

  (method window (self)
    (doc "The window's size as the terminal reports it, and the variables that override it."
      (returns LIST "(SIZE LINES COLUMNS): (COLUMNS . ROWS), then two strings, each nil when there is none")
      (example "(first ((Terminal make (list 'measure (fn (_) (pair 80 24)) 'getenv (fn (_ name) ()))) window))" "(80 . 24)"))
    (list ((field 'measure)) ((field 'getenv) "LINES") ((field 'getenv) "COLUMNS")))

  (method getenv (self (param name STRING "The variable"))
    (doc "The value of the environment variable NAME." (returns ANY "A string, or nil"))
    ((field 'getenv) name))

  (method shell (self (param cmd STRING "The command"))
    (doc "CMD run by the shell, the terminal cooked by then."
      (returns INTEGER "The status as libc's system answers it, an exit status times 256"))
    ((field 'shell) cmd))

  (method raw! (self)
    (doc "The terminal raw: each key as it is typed." (returns Terminal "self"))
    ((field 'raw))
    self)

  (method cooked! (self)
    (doc "The terminal as it was before raw!." (returns Terminal "self"))
    ((field 'cooked))
    self)

  (method stop! (self)
    (doc "The process stopped, until it is continued." (returns Terminal "self"))
    ((field 'stop))
    self))

(provide editor/vi/terminal Terminal)
