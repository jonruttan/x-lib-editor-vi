; # x-lib-editor-vi -- busybox's vi, on x-lib-editor
;
; ## lib/editor/vi/search.x -- the last search, by pattern and by character
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; busybox's last_search_pattern, its direction's byte first ("/" or "?"),
; and last_search_char and last_search_cmd, the key f F t T last went to and
; which of them it was, for ; and ,.

(module editor/vi/search)

(import x/core/doors int< str-byte-len str-byte-ref)

(def-class Search ()
  (doc "busybox vi's last search: the pattern / and ? last looked for, and the key f F t T last went to."
    (example "(let ((s (Search make))) (s pattern! \"/abc\") (list (s text) (s forward?) (s set?)))" "(\"abc\" #t #t)")
    (see pattern!) (see text) (see found!))

  pattern  ; the last pattern, its direction's byte first, or ""
  char     ; the key f F t T last went to, or 0
  cmd      ; which of f F t T it was, or 0

  (static
    (method make (self)
      (doc "No search yet."
        (returns Search "A new search")
        (example "((Search make) set?)" "#f"))
      (new-from self (list 'pattern "" 'char 0 'cmd 0))))

  (method pattern (self)
    (doc "The last pattern, its direction's byte first, or \"\"." (returns STRING "A pattern"))
    (field 'pattern))

  (method pattern! (self (param p STRING "A pattern, its direction's byte first"))
    (doc "The last pattern made P." (returns Search "self"))
    (set-field! 'pattern p)
    self)

  (method set? (self)
    (doc "Whether there is a last pattern to search for again." (returns BOOL "True when there is"))
    (not (int< (str-byte-len (field 'pattern)) 2)))

  (method forward? (self)
    (doc "Whether the last pattern was looked for forward, with /." (returns BOOL "True for /"))
    (def p (field 'pattern))
    (if (int< 0 (str-byte-len p)) (= (str-byte-ref p 0) 47) #f))

  (method text (self)
    (doc "The last pattern without its direction's byte." (returns STRING "Its text, or \"\""))
    (def p (field 'pattern))
    (def n (str-byte-len p))
    (if (int< n 2) "" (Str8 sub 1 (- n 1) p)))

  (method turn! (self (param d STRING "\"/\" or \"?\""))
    (doc "The last pattern looked for the way D says, as / or ? alone does; none stays none."
      (returns Search "self")
      (example "(let ((s (Search make))) (s pattern! \"/ab\") (s turn! \"?\") (s pattern))" "\"?ab\""))
    (def p (field 'pattern))
    (def n (str-byte-len p))
    (if (= n 0) ()
      (set-field! 'pattern (Str8 append d (Str8 sub 1 (- n 1) p))))
    self)

  (method char (self)
    (doc "The key f F t T last went to, or 0." (returns INTEGER "A key"))
    (field 'char))

  (method cmd (self)
    (doc "Which of f F t T last went, or 0." (returns INTEGER "A byte"))
    (field 'cmd))

  (method found! (self (param cmd INTEGER "f, F, t or T") (param c INTEGER "The key it went to"))
    (doc "The key C kept for ; and , with the command CMD that went to it."
      (returns Search "self")
      (example "(let ((s (Search make))) (s found! 116 120) (list (s cmd) (s char)))" "(116 120)"))
    (set-field! 'char c)
    (set-field! 'cmd cmd)
    self))

(provide editor/vi/search Search)
