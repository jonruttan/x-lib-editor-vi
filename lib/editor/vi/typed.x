; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/typed.x -- a terminal typed from a script
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The terminal the specs run vi on: bursts of keys, each typed at once with a
; pause between them, and the signals that arrive in the pauses.  A burst is a
; string of keys; 'winch, 'tstp or 'int; or (resize ROWS COLS), the window's
; new size and the SIGWINCH that tells of it.

(module editor/vi/typed)

(import x/core/doors int+ int< int& str-byte-ref str-byte-len)

(def-class Typed ()
  (doc "A terminal typed from a script, for a run of vi with no terminal."
    (example "(let ((t (Typed make \"a\" (list \"b\") () (fn (_ arrived?) ())))) (list (t ready?) (t read) (t ready?) (t read) (t read)))" "(#t 97 #f 98 ())")
    (see read) (see ready?) (see arrived?))

  burst     ; the keys being typed
  at        ; how many of them are read
  bursts    ; what comes after them
  dims      ; the window's size, (COLS . ROWS), or nil when it does not say
  pending   ; the signals sent and not yet asked for
  stops     ; how many times the process stopped itself
  signals   ; handles the signals sent, as a wait for a key does, given arrived?

  (static
    (method make (self (param waiting STRING "Keys already typed at the start")
                       (param bursts LIST "Bursts of keys, and signals")
                       (param dims ANY "The window's size, (COLS . ROWS), or nil")
                       (param signals CALLABLE "Handles the signals that came, given a test for one"))
      (doc "The keys WAITING, then BURSTS, on a window of DIMS."
        (returns Typed "New script")
        (example "((Typed make \"\" () () (fn (_ arrived?) ())) stops)" "0"))
      (new-from self
        (list 'burst waiting 'at 0 'bursts bursts 'dims dims 'pending () 'stops 0
              'signals signals))))

  (method read (self)
    (doc "The next byte, or nil at the end of the script. The pause before a burst ends here, so its signal is handled here."
      (returns ANY "A byte, or nil"))
    (def i (field 'at))
    (match
      ((int< i (str-byte-len (field 'burst)))
        (do (set-field! 'at (int+ i 1))
            (int& (str-byte-ref (field 'burst) i) 255)))
      ((null? (field 'bursts)) ())
      (#t (do (self next!) (self read)))))

  ; The burst is taken off first: ^C, sent through the engine's SIGINT flag as
  ; the terminal's is, raises at the next step and must not find it there again.
  (method next! (self)
    (doc "The next burst typed, or its signal sent and handled." (returns Typed "self"))
    (def b (first (field 'bursts)))
    (set-field! 'bursts (rest (field 'bursts)))
    (match
      ((str? b) (do (set-field! 'burst b) (set-field! 'at 0)))
      ((eq? b (lit int)) (%set-cell-int! %sigint-flag 1))
      ((symbol? b) (self send! b))
      (#t (do (set-field! 'dims (pair (first (rest (rest b))) (first (rest b))))
              (self send! (lit winch)))))
    self)

  (method send! (self (param sig SYMBOL "'winch or 'tstp"))
    (doc "SIG sent, and handled as a wait for a key handles it." (returns Typed "self"))
    (set-field! 'pending (pair sig (field 'pending)))
    ((field 'signals) (fn (_ s) (self arrived? s)))
    self)

  (method ready? (self)
    (doc "Whether a key of this burst is left: the pause after it outlasts any wait."
      (returns BOOL "True when one is"))
    (int< (field 'at) (str-byte-len (field 'burst))))

  (method arrived? (self (param sig SYMBOL "'winch or 'tstp"))
    (doc "Whether SIG was sent since it was last asked for." (returns BOOL "True when it was"))
    (def sent (field 'pending))
    (def there? (List any? (fn (_ s) (eq? s sig)) sent))
    (if there? (set-field! 'pending (List filter (fn (_ s) (not (eq? s sig))) sent)) ())
    there?)

  (method dims (self)
    (doc "The window's size." (returns ANY "(COLS . ROWS), or nil"))
    (field 'dims))

  (method stop! (self)
    (doc "The process stopping itself, and continued." (returns Typed "self"))
    (set-field! 'stops (int+ (field 'stops) 1))
    self)

  (method stops (self)
    (doc "How many times it stopped." (returns INTEGER "A count"))
    (field 'stops)))

(provide editor/vi/typed Typed)
