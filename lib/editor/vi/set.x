; # x-lib-editor-vi -- the vi editor, as a library
;
; ## lib/editor/vi/set.x -- vi's options
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; :set and the options it sets, each busybox's (editors/vi.c, with
; FEATURE_VI_SETOPTS): autoindent, expandtab, flash, ignorecase, showmatch
; and tabstop, and x's own syntax and theme (lib/editor/vi/syntax.x).  The
; options themselves are an editor/vi/options Options, one each run.
; What each one does lives here, called from the places busybox checks it:
; char_insert for autoindent, expandtab and showmatch, indicate_error for
; flash, char_search for ignorecase.

; --- the options ------------------------------------------------------------

(module editor/vi/editor)

(def %vi-ai (Options ai))   ; autoindent
(def %vi-et (Options et))   ; expandtab
(def %vi-fl (Options fl))   ; flash for the bell
(def %vi-ic (Options ic))   ; ignorecase
(def %vi-sm (Options sm))   ; showmatch
(def %vi-sy (Options sy))   ; syntax, x's own: colour by the file's grammar

; the run's options, made at its start: until then the class
(def %vi-opts Options)

; busybox's INIT_G: every option off, as each run starts
(def %vi-options-init!
  (fn (_)
    (set! %vi-opts (Options make))
    (%vi-syntax-init!)))

(def %vi-opt? (fn (_ bit) (%vi-opts on? bit)))

; --- :set -------------------------------------------------------------------

; :set -- with nothing or `all`, every option as it stands; else each word
; sets an option, `no` before it clears one, =VALUE gives it one
(def %vi-colon-set
  (fn (_ args)
    (if (if (= (byte-len args) 0) #t (string=? args "all"))
      (%vi-status-line-bold! (%vi-option-table shown %vi-opts))
      (%vi-set-words args 0))))

(def %vi-set-words
  (fn (self args i)
    (def w (%vi-skip-word i args))
    (if (vi< i (byte-len args))
      (do (%vi-setops! (vi-bsub args i (vi- w i)))
          (self args (%vi-skip-blanks w args)))
      ())))

; busybox's setops: WORD names an option the run's table has, with `no` before
; it to clear it and =VALUE after it to give it one
(def %vi-setops!
  (fn (_ word)
    (def n (byte-len word))
    (def no? (if (vi< 1 n) (string=? (vi-bsub word 0 2) "no") #f))
    (def from (if no? 2 0))
    (def eq (%vi-eq-at word 0))
    (if (%vi-option-table assign! %vi-opts
          (vi-bsub word from (vi- (if (vi< eq 0) n eq) from))
          no?
          (if (vi< eq 0) () (vi-bsub word (vi+ eq 1) (vi- n (vi+ eq 1)))))
      ()
      (%vi-status-line-bold! (string-append "bad option: " word)))))

(def %vi-eq-at
  (fn (self s i)
    (match
      ((vi< i (byte-len s)) (if (= (byte-at s i) #\=) i (self s (vi+ i 1))))
      (#t -1))))

; --- the options that take a value ------------------------------------------
; each answers whether it takes what it was given, as an Optiontable asks

; ts=N, N from 1 to 32
(def %vi-set-tabstop
  (fn (_ options no? value)
    (def t (if (if no? #t (null? value)) -1 (%vi-strtou value 0)))
    (if (if (vi< 0 t) (vi< t 33) #f)
      (do (options tabstop! t) #t)
      #f)))

(def %vi-show-tabstop
  (fn (_ options) (string-append "tabstop=" (%vi-num->str (options tabstop)))))

; sy colours by the file's grammar, sy=NAME by the grammar of that name
; x/tool/syntax knows, its own or a lang bundle's; nosy turns colour off
(def %vi-set-syntax
  (fn (_ options no? value)
    (def g (if (null? value) () (Syntax named (cvt value %vi-symbol-type))))
    (match
      ((if (null? value) #f (if no? #t (null? g))) #f)
      (#t (do (%vi-co choose! g (%vi-files name))
              (if no? (options off! %vi-sy) (options on! %vi-sy))
              #t)))))

; shown while it is on, =NAME only for a grammar syntax=NAME named
(def %vi-show-syntax
  (fn (_ options)
    (if (options on? %vi-sy)
      (let ((g (%vi-grammar-chosen)))
        (def name (if (null? g) () (g name)))
        (if (null? name) "syntax"
          (string-append "syntax=" (cvt name cu-string-type))))
      "")))

; theme=NAME: draw in the theme of that name x/tool/syntax knows, the
; default, a registered one or the user's theme file's
(def %vi-set-theme
  (fn (_ options no? value)
    (def t (if (if no? #t (null? value)) () (Theme named (cvt value %vi-symbol-type))))
    (if (null? t) #f (do (Theme use! t) #t))))

; shown while syntax is on, only for a theme other than the default
(def %vi-show-theme
  (fn (_ options)
    (def name ((Theme current) name))
    (if (if (options on? %vi-sy) (eq? name (lit default)) #t) ""
      (string-append "theme=" (cvt name cu-string-type)))))
(def %vi-symbol-type (Type named SYMBOL))

; the number at I of S as busybox's bb_strtou reads it: a digit or a letter
; first, and no digit or letter after the digits; -1 when it is not one.
; Past two digits after the leading zeros it is too big for a tab stop.
(def %vi-strtou
  (fn (_ s i)
    (def j (%vi-digits-end i s))
    (def k (%vi-zeros-end i j s))
    (match
      ((if (vi< i (byte-len s)) (%vi-alnum? (byte-at s i)) #f)
        (match
          ((= j i) -1)
          ((if (vi< j (byte-len s)) (%vi-alnum? (byte-at s j)) #f) -1)
          ((vi< 2 (vi- j k)) -1)
          (#t (vi-num-from s k j 0))))
      (#t -1))))

(def %vi-zeros-end
  (fn (self i j s)
    (if (if (vi< i j) (= (byte-at s i) #\0) #f) (self (vi+ i 1) j s) i)))

(def %vi-alnum?
  (fn (_ c)
    (match
      ((%vi-digit? c) #t)
      ((vi-in? c #\A #\Z) #t)
      (#t (vi-in? c #\a #\z)))))

; --- flash ------------------------------------------------------------------

; busybox's flash: the screen reversed, for H hundredths of a second or until
; a key comes
(def %vi-flash
  (fn (_ h)
    (%vi-put (string-append %vi-esc "[?5h"))
    (%vi-in within? (%vi* h 10))
    (%vi-put (string-append %vi-esc "[?5l"))))

; --- ignorecase -------------------------------------------------------------

; the first PAT wholly in the ROOM bytes from FROM, any case, or -1.
; strcasestr stops at a NUL, so a miss goes on past the next NUL in the room;
; the text is given one after it for the call.
(def %vi-find-text-ic
  (fn (self from room pat len)
    (def at (%vi-txt find-any-case from pat))
    (def nul (if (vi< at 0) (%vi-txt find-nul from room) -1))
    (match
      ((vi< -1 at) (if (vi< (vi+ from room) (vi+ at len)) -1 at))
      ((vi< nul 0) -1)
      (#t (self (vi+ nul 1) (vi- room (vi+ (vi- nul from) 1)) pat len)))))

; --- showmatch --------------------------------------------------------------

; busybox's showmatching: the cursor on the bracket that P's closes, for 0.4 s
; or until a key comes; the bell when none does
(def %vi-showmatching
  (fn (_ p)
    (def q (%vi-find-pair p (%vi-byte p)))
    (def save (obj-ref %vi-ed ed-dot))
    (if (null? q) (%vi-indicate-error)
      (do (obj-set! %vi-ed ed-dot q)
          (%vi-refresh! #f)
          (%vi-in within? 400)
          (obj-set! %vi-ed ed-dot save)
          (%vi-refresh! #f)))))

; --- autoindent and expandtab -----------------------------------------------

(def %vi-indent-reset (fn (_ p) (%vi-opts indentcol! 0) p))

; after the byte C went in before P: showmatch for a closing bracket, and
; autoindent for a newline
(def %vi-after-insert
  (fn (_ p c undo)
    (if (if (%vi-opt? %vi-sm) (%vi-one-of? c (list #\) #\] #\})) #f)
      (%vi-showmatching (vi- p 1))
      ())
    (if (if (%vi-opt? %vi-ai) (= c #\newline) #f)
      (%vi-autoindent p undo)
      (%vi-indent-reset p))))

; a new line's indent: the line before's, or for O and cc the indent they
; took, put before the newline unless that ends the text
(def %vi-autoindent
  (fn (_ p undo)
    (def newindent (%vi-opts newindent))
    (if (vi< newindent 0)
      (%vi-indent-as-before p undo)
      (%vi-indent-by (if (= p (vi- %vi-end 1)) p (vi- p 1)) newindent undo))))

; a line empty but for the autoindent just made gives its indent to the new
; line after it -- a move busybox makes without a record
(def %vi-indent-as-before
  (fn (_ p undo)
    (def bol (%vi-prev-line p))
    (def len (%vi-indent-len bol))
    (def col (%vi-get-column (vi+ bol len)))
    (if (if (vi< 0 len) (= col (%vi-opts indentcol)) #f)
      (do (%vi-hole-delete! (vi+ bol len) (vi+ bol len) %vi-no-undo)
          (%vi-byte-insert! bol 10)
          p)
      (%vi-indent-by p col undo))))

; COL columns of indent in at P, in tabs and spaces or, with expandtab, all
; spaces; recorded as the autoindent while inserting
(def %vi-indent-by
  (fn (_ p col undo)
    (def ts (%vi-opts tabstop))
    (def ntab (if (%vi-opt? %vi-et) 0 (vi/ col ts)))
    (def nspc (if (%vi-opt? %vi-et) col (vi% col ts)))
    (if (= col 0) (%vi-indent-reset p)
      (do (%vi-opts indentcol! (if (= (obj-ref %vi-ed ed-mode) 0) 0 col))
          (%vi-string-insert! p (string-append (%vi-run #\tab ntab) (%vi-run #\space nspc))
            undo)
          (vi+ p (vi+ ntab nspc))))))

; N of the byte B
(def %vi-run
  (fn (self b n)
    (match
      ((vi< n 1) "")
      ((vi< 32 n) (string-append (self b 32) (self b (vi- n 32))))
      (#t (vi-bsub (if (= b #\tab) %vi-tab-run %vi-space-run) 0 n)))))
(def %vi-tab-run (%str-concat (List map (fn (_ i) (bytes->str (list 9))) (List range 0 32))))
(def %vi-space-run (%str-concat (List map (fn (_ i) " ") (List range 0 32))))

; Tab with expandtab: spaces to the next tab stop, each recorded on its own
; as busybox puts them in one at a time
(def %vi-insert-expanded-tab
  (fn (_ p undo)
    (def col (%vi-get-column p))
    (def n (vi+ (vi- (%vi-next-tabstop col) col) 1))
    (%vi-push-each-insert! p n undo)
    (%vi-string-insert! p (%vi-run #\space n) %vi-no-undo)
    (vi+ p n)))

(def %vi-push-each-insert!
  (fn (self p n undo)
    (if (vi< 0 n)
      (do (%vi-undo-push-insert! p 1 undo) (self (vi+ p 1) (vi- n 1) undo))
      ())))

; Esc on a line that holds only the autoindent just made takes it out
(def %vi-strip-autoindent
  (fn (_ bol p undo)
    (def len (%vi-indent-len bol))
    (match
      ((if (%vi-opt? %vi-ai) (vi< 0 len) #f)
        (if (if (= (%vi-get-column (vi+ bol len)) (%vi-opts indentcol))
              (= (byte-at %vi-text (vi+ bol len)) #\newline)
              #f)
          (do (%vi-hole-delete! bol (vi- (vi+ bol len) 1) undo) bol)
          p))
      (#t p))))

; after ^D: a line that holds only its autoindent keeps it as the autoindent,
; at its new width
(def %vi-dedent-kept
  (fn (_ p bol)
    (if (match
          ((if (%vi-opt? %vi-ai) #f #t) #f)
          ((= (%vi-opts indentcol) 0) #f)
          (#t (= (vi+ bol (%vi-indent-len bol)) (%vi-end-line p))))
      (do (%vi-opts indentcol! (%vi-get-column p)) p)
      (%vi-indent-reset p))))
