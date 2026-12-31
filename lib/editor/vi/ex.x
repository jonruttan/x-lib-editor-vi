; # x-lib-editor-vi -- the vi editor, as a library
;
; ## lib/editor/vi/ex.x -- vi's searches and colon commands
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; / ? n N, and the colon commands with their addresses, each busybox's
; (editors/vi.c).  A search is for text, not a regular expression, as
; busybox's is with FEATURE_VI_REGEX_SEARCH off: libc's memmem finds it.  The
; last search is the run's Search, editor/vi/search, and the file names and
; the files left to edit are its Files, editor/vi/files.

; --- searching --------------------------------------------------------------

(module editor/vi/editor)

; busybox's char_search: where PAT next starts from P going DIR (1 or -1),
; through the whole text or, when LIMITED?, the next line only; -1 when it
; does not.  Going back, a match must end before P.
(def %vi-char-search
  (fn (_ p pat dir limited?)
    (if (vi< 0 dir)
      (%vi-search-on p (if limited? (%vi-next-line p) (vi- %vi-end 1)) pat)
      (%vi-search-back (if limited? (%vi-prev-line p) 0) p pat))))

; the first PAT starting in [P, STOP)
(def %vi-search-on
  (fn (_ p stop pat)
    (def len (byte-len pat))
    (def room (vi-min (vi- (vi+ stop len) (vi+ p 1)) (vi- %vi-end p)))
    (if (if (vi< p stop) (vi< (vi- len 1) room) #f)
      (%vi-find-text p room pat len)
      -1)))

; the first PAT wholly in the ROOM bytes from FROM, or -1; with ignorecase,
; as busybox's strncasecmp, else byte for byte.  An empty PAT is found at
; FROM, as busybox's compare of no bytes finds it -- not left to memmem, whose
; answer for an empty needle differs between C libraries.
(def %vi-find-text
  (fn (_ from room pat len)
    (match
      ((= len 0) from)
      ((%vi-opt? %vi-ic) (%vi-find-text-ic from room pat len))
      (#t (%vi-txt find from room pat len)))))

; the last PAT starting at or after STOP and ending before P
(def %vi-search-back
  (fn (_ stop p pat)
    (%vi-last-match stop (vi- p stop) pat (byte-len pat) -1)))

(def %vi-last-match
  (fn (self from room pat len best)
    (def at (if (vi< (vi- len 1) room) (%vi-find-text from room pat len) -1))
    (if (= at -1) best
      (self (vi+ at 1) (vi- room (vi+ (vi- at from) 1)) pat len at))))

; / and ?: a pattern typed on the bottom line, or the last one again the new
; way; then as n
(def %vi-cmd-search
  (fn (_ c)
    (def q (%vi-get-input-line (bytes->str (list c))))
    (match
      ((= (byte-len q) 0) ())
      ((= (byte-len q) 1) (do (%vi-search turn! q) (%vi-search-again 1)))
      (#t (do (%vi-search pattern! q) (%vi-search-again 1))))))

; n and N: the last search again, the same way or the other; COUNT times, and
; round from the far end of the text when it runs off one end
(def %vi-search-again
  (fn (_ same)
    (def fwd (%vi-search forward?))
    (def dir (if (= same 1) (if fwd 1 -1) (if fwd -1 1)))
    (if (%vi-search set?)
      (%vi-search-count dir (%vi-search text))
      (%vi-status-line-bold! "No previous search"))))

; the Nth of a colon command's parts
(def %vi-part
  (fn (self l n) (if (= n 0) (first l) (self (rest l) (vi- n 1)))))

(def %vi-byte-of
  (fn (_ s i) (if (vi< i (byte-len s)) (vi& (byte-at s i) 255) 0)))

(def %vi-search-count
  (fn (self dir pat)
    (def q (%vi-char-search (vi+ (obj-ref %vi-ed ed-dot) dir) pat dir #f))
    (if (vi< q 0) (%vi-search-round dir pat) (obj-set! %vi-ed ed-dot q))
    (obj-set! %vi-ed ed-count (vi- (obj-ref %vi-ed ed-count) 1))
    (if (vi< 0 (obj-ref %vi-ed ed-count)) (self dir pat) ())))

(def %vi-search-round
  (fn (_ dir pat)
    (def q (%vi-char-search (if (vi< 0 dir) 0 (vi- %vi-end 1)) pat dir #f))
    (if (vi< q 0)
      (do (obj-set! %vi-ed ed-count 0) (%vi-status-line-bold! "Pattern not found"))
      (do (obj-set! %vi-ed ed-dot q)
          (%vi-status-line-bold!
            (if (vi< 0 dir) "search hit BOTTOM, continuing at TOP"
              "search hit TOP, continuing at BOTTOM"))))))

; --- addresses --------------------------------------------------------------

; The addresses before a colon command, read as tokens by x/reader/lexer:
; blanks, digits, a mark ('x, the quote and whichever byte follows it), the
; one-byte operators, a /pattern/ or ?pattern? whose closing byte may be
; missing, and a word or any other byte where the addresses end.  A token's
; first byte tells its kind, as busybox's get_one_address tells it.  Made at
; the first colon command, so an applet that never reads one never pays for
; its states.
(import x/reader/lexer)
; the module a first make imports, here so the state image carries it: read
; from source at the make it costs ~0.9 s
(import x/tool/asm-cache)
; where the bundle is, for the version file make install writes (:version)
(import x/sys/bundle)

(def %vi-ex-lexer-cell (pair () ()))
(def %vi-ex-lexer
  (fn (_)
    (if (null? (first %vi-ex-lexer-cell))
      ((fn (_ digits letters)
         (set-first! %vi-ex-lexer-cell
           (Lexer make
             (list (Lexer run (lit sp) (list #\space #\tab) (list #\space #\tab))
                   (Lexer run (lit num) digits digits)
                   (Lexer escape (lit mark) #\')
                   (Lexer table (lit op) (list "." "$" "%" "," ";" "+" "-"))
                   (Lexer until (lit fwd) "/" "/" (lit take) (lit to-end))
                   (Lexer until (lit back) "?" "?" (lit take) (lit to-end))
                   (Lexer run (lit word) letters letters)
                   (Lexer any (lit other))))))
       (list (pair #\0 #\9))
       (list (pair #\a #\z) (pair #\A #\Z)))
      ())
    (first %vi-ex-lexer-cell)))

(def %vi-ex-tokens (fn (_ s) ((%vi-ex-lexer) read-str s)))

; the text of the first of tokens TS, "" when there are none
(def %vi-tok-text (fn (_ ts) (if (null? ts) "" (first (rest (first ts))))))

; busybox's get_one_address: a line number from tokens TS, the first at I of
; the line -- . $ 'x /pat/ ?pat? or digits, with + and - offsets -- the
; current line by default.  Answers (TS I ADDR . GOT?), TS the tokens from
; where it stopped, or nil when a mark or a pattern failed.
(def %vi-get-one-address
  (fn (_ ts i)
    (%vi-address-from ts i #f (%vi-count-lines 0 (obj-ref %vi-ed ed-dot)) 0)))

(def %vi-address-from
  (fn (self ts i got addr sign)
    (def text (%vi-tok-text ts))
    (def next (vi+ i (byte-len text)))
    (def c (%vi-byte-of text 0))
    (match
      ((%vi-blank? c)
        (self (rest ts) next got (if got (vi+ addr sign) addr) (if got 0 sign)))
      ((if got #f (= c #\.)) (self (rest ts) next #t addr sign))
      ((if got #f (= c #\$)) (self (rest ts) next #t (%vi-count-lines 0 (vi- %vi-end 1)) sign))
      ((if got #f (= c #\')) (%vi-address-mark self ts next text sign))
      ((if got #f (if (= c #\/) #t (= c #\?))) (%vi-address-search self ts next text c sign))
      ((%vi-digit? c) (%vi-address-number self ts next text got addr sign))
      ((if (= c #\-) #t (= c #\+))
        (self (rest ts) next #t (if got (vi+ addr sign) addr) (if (= c #\-) -1 1)))
      (#t (pair ts (pair i (pair (vi+ addr sign) got)))))))

(def %vi-address-number
  (fn (_ walk ts next text got addr sign)
    (def num (vi-num-from text 0 (byte-len text) 0))
    (walk (rest ts) next #t (if got (vi+ addr (if (vi< sign 0) (vi- 0 num) num)) num) 0)))

(def %vi-address-mark
  (fn (_ walk ts next text sign)
    (def c (%vi| (%vi-byte-of text 1) 32))
    (def q (if (vi-in? c #\a #\z) (%vi-marks at (vi- c #\a)) -1))
    (if (vi< q 0)
      (do (%vi-status-line-bold! "Mark not set") ())
      (walk (rest ts) next #t (%vi-count-lines 0 q) sign))))

; /pat/ and ?pat?: the next line holding the pattern, round from the far end
; of the text; an empty pattern is the last one.  TEXT is the token, its
; closing byte there or not.
(def %vi-address-search
  (fn (_ walk ts next text c sign)
    (def n (byte-len text))
    (def body (if (if (vi< 1 n) (= (byte-at text (vi- n 1)) c) #f) (vi- n 1) n))
    (if (= body 1) () (%vi-search pattern! (vi-bsub text 0 body)))
    (def dir (if (= c #\/) 1 -1))
    (def pat (%vi-search text))
    (def from (if (= c #\/) (%vi-next-line (obj-ref %vi-ed ed-dot)) (%vi-begin-line (obj-ref %vi-ed ed-dot))))
    (def found (%vi-address-find from pat dir))
    (if (vi< found 0)
      (do (%vi-status-line-bold! "Pattern not found") ())
      (walk (rest ts) next #t (%vi-count-lines 0 found) sign))))

(def %vi-address-find
  (fn (_ from pat dir)
    (def q (%vi-char-search from pat dir #f))
    (if (vi< q 0) (%vi-char-search (if (vi< 0 dir) 0 (vi- %vi-end 1)) pat dir #f) q)))

; where C next is in BUF from I, or the end of BUF
(def %vi-char-at
  (fn (self buf i c)
    (if (if (vi< i (byte-len buf)) (if (= (%vi-byte-of buf i) c) #f #t) #f)
      (self buf (vi+ i 1) c)
      i)))

; busybox's get_address: the addresses at I of BUF before a colon command, as
; many as typed, the last two kept -- % for them all, , between two and ; to
; move to the first before reading the second.  Answers (I B E . GOT), GOT's
; bit 0 an address given and bit 1 two, or nil on an error.
(def %vi-get-address
  (fn (_ buf i)
    (def save (obj-ref %vi-ed ed-dot))
    (def r (%vi-addresses (%vi-ex-tokens (vi-bsub buf i (vi- (byte-len buf) i)))
             i #t -1 -1 0))
    (obj-set! %vi-ed ed-dot save)
    r))

(def %vi-addresses
  (fn (self ts i want-addr? b e got)
    (def text (%vi-tok-text ts))
    (def next (vi+ i (byte-len text)))
    (def c (%vi-byte-of text 0))
    (match
      ((%vi-blank? c) (self (rest ts) next want-addr? b e got))
      ((if want-addr? (= c #\%) #f)
        (self (rest ts) next #f 1 (%vi-count-lines 0 (vi- %vi-end 1)) 3))
      (want-addr? (%vi-address-next self ts i b e got))
      ((if (= c #\,) #t (= c #\;))
        (do (if (= c #\;) (obj-set! %vi-ed ed-dot (%vi-find-line e)) ())
            (self (rest ts) next #t b e got)))
      (#t (list i b e got)))))

(def %vi-address-next
  (fn (_ walk ts i b e got)
    (def a (%vi-get-one-address ts i))
    (if (null? a) ()
      (%vi-address-took walk (first a) (first (rest a)) (first (rest (rest a)))
        (rest (rest (rest a))) b e got))))

(def %vi-address-took
  (fn (_ walk ts j addr valid? b e got)
    (def c (%vi-byte-of (%vi-tok-text ts) 0))
    (if (match (valid? #t) ((= c #\,) #t) ((= c #\;) #t) (#t (= (vi& got 1) 1)))
      (walk ts j #f e addr (%vi| (%vi* got 2) 1))
      (list j b e got))))

; --- the colon commands -----------------------------------------------------

; busybox's colon: addresses, a command of up to nine bytes with a ! to force
; it, and its argument
(def %vi-colon
  (fn (_ buf)
    (def s (%vi-skip-blanks (%vi-skip-colons 0 buf) buf))
    (if (if (vi< s (byte-len buf)) (if (= (byte-at buf s) #\") #f #t) #f)
      (%vi-colon-addressed buf (%vi-get-address buf s))
      ())
    (obj-set! %vi-ed ed-dot (%vi-bound-dot (obj-ref %vi-ed ed-dot)))))

(def %vi-colon-addressed
  (fn (_ buf a)
    (if (null? a) ()
      (%vi-colon-parts buf (first a) (first (rest a)) (first (rest (rest a)))
        (first (rest (rest (rest a))))))))

(def %vi-colon-parts
  (fn (_ buf i b e got)
    (def w (%vi-skip-word i buf))
    (def word (vi-bsub buf i (vi-min 9 (vi- w i))))
    (def n (byte-len word))
    (def force? (if (vi< 0 n) (= (byte-at word (vi- n 1)) #\!) #f))
    (def cmd (if (if force? (vi< 1 n) #f) (vi-bsub word 0 (vi- n 1)) word))
    (def a (%vi-skip-blanks w buf))
    (def args (vi-bsub buf a (vi- (byte-len buf) a)))
    (%vi-colon-range (list buf cmd args force? (vi< 0 (vi& got 1)) (= (vi& got 3) 3) i) b e)))

; the range the addresses name, checked: the whole text when none was given
(def %vi-colon-range
  (fn (_ parts b e)
    (def got? (first (rest (rest (rest (rest parts))))))
    (def range? (first (rest (rest (rest (rest (rest parts)))))))
    (def lines (%vi-count-lines 0 (vi- %vi-end 1)))
    (match
      ((if got? #f #t) (%vi-colon-cmd parts b e 0 (vi- %vi-end 1)))
      ((if (vi< e 0) #t (vi< lines e)) (%vi-status-line-bold! "Invalid range"))
      ((if range? #f #t)
        (%vi-colon-cmd parts b e (%vi-find-line e) (%vi-end-line (%vi-find-line e))))
      ((match ((vi< b 0) #t) ((vi< lines b) #t) (#t (vi< e b)))
        (%vi-status-line-bold! "Invalid range"))
      (#t (%vi-colon-cmd parts b e (%vi-find-line b) (%vi-end-line (%vi-find-line e)))))))

(def %vi-colon-cmd
  (fn (_ parts b e q r)
    (def buf (first parts))
    (def cmd (first (rest parts)))
    (def args (first (rest (rest parts))))
    (def force? (first (rest (rest (rest parts)))))
    (def got? (first (rest (rest (rest (rest parts))))))
    (def c0 (%vi-byte-of cmd 0))
    (match
      ((= (byte-len cmd) 0)
        (if (vi< e 0) () (do (obj-set! %vi-ed ed-dot (%vi-find-line e)) (%vi-dot-skip-over-ws!))))
      ((= c0 #\!) (%vi-colon-shell buf (%vi-part parts 6) got?))
      ((if (= c0 #\=) (= (byte-len cmd) 1) #f)
        (%vi-status-line! (%vi-num->str (if got? e (%vi-count-lines 0 (obj-ref %vi-ed ed-dot))))))
      ((%vi-prefix? cmd "delete") (%vi-colon-delete got? q r))
      ((%vi-prefix? cmd "edit") (%vi-colon-edit cmd args force?))
      ((%vi-prefix? cmd "file") (%vi-colon-file args e))
      ((%vi-prefix? cmd "features") (%vi-colon-features))
      ((%vi-prefix? cmd "list") (%vi-colon-list got? q r))
      ((%vi-one-of-prefix? cmd (list "quit" "next" "prev")) (%vi-colon-quit cmd force?))
      ((%vi-prefix? cmd "read") (%vi-colon-read args e got?))
      ((%vi-prefix? cmd "rewind") (%vi-colon-rewind cmd force?))
      ((if (%vi-prefix? cmd "set") (vi< 1 (byte-len cmd)) #f) (%vi-colon-set args))
      ((= c0 #\s) (%vi-colon-substitute buf (%vi-part parts 6) got? (%vi-part parts 5) b e q))
      ((%vi-prefix? cmd "version") (%vi-status-line! (vi-bundle-version)))
      ((%vi-write-cmd? cmd) (%vi-colon-write cmd args force? q r))
      ((%vi-prefix? cmd "yank") (%vi-colon-yank got? q r))
      (#t (%vi-not-implemented cmd)))))

(def %vi-one-of-prefix?
  (fn (self cmd names)
    (match
      ((null? names) #f)
      ((%vi-prefix? cmd (first names)) #t)
      (#t (self cmd (rest names))))))

; CMD a prefix of NAME, as busybox's strncmp over CMD's length
(def %vi-prefix?
  (fn (_ cmd name)
    (if (vi< (byte-len name) (byte-len cmd)) #f
      (string=? cmd (vi-bsub name 0 (byte-len cmd))))))

; :w and what abbreviates it, :wq, :wn and :x
(def %vi-write-cmd?
  (fn (_ cmd)
    (match
      ((%vi-prefix? cmd "write") #t)
      ((string=? cmd "wq") #t)
      ((string=? cmd "wn") #t)
      (#t (string=? cmd "x")))))

; the line Q through R as the current line when no address was given
(def %vi-or-this-line
  (fn (_ got? q r)
    (if got? (pair q r) (pair (%vi-begin-line (obj-ref %vi-ed ed-dot)) (%vi-end-line (obj-ref %vi-ed ed-dot))))))

; :d -- the lines into the register and out
(def %vi-colon-delete
  (fn (_ got? q r)
    (def qr (%vi-or-this-line got? q r))
    (obj-set! %vi-ed ed-dot (%vi-yank-delete (first qr) (rest qr) 1 #t %vi-allow-undo))
    (%vi-dot-skip-over-ws!)))

; :ya -- the lines into the register, counted on the status line
(def %vi-colon-yank
  (fn (_ got? q r)
    (def qr (%vi-or-this-line got? q r))
    (%vi-text-yank! (first qr) (rest qr) (%vi-regs current) 1)
    (%vi-status-line!
      (%str-concat
        (list "Yank " (%vi-num->str (%vi-count-lines (first qr) (rest qr)))
              " lines (" (%vi-num->str (byte-len (first (%vi-regs get (%vi-regs current)))))
              " chars) into [" (bytes->str (list (%vi-regs letter))) "]")))))

; :l -- the first line of the range spelled out, a newline as $
(def %vi-colon-list
  (fn (_ got? q r)
    (def qr (%vi-or-this-line got? q r))
    (%vi-status-line! (%str-concat (reverse (%vi-listed (first qr) (rest qr) ()))))))

(def %vi-listed
  (fn (self q r acc)
    (def c (%vi-byte q))
    (match
      ((if (vi< r q) #t (vi< 188 (%vi-list-len acc 0))) acc)
      ((= c #\newline) (pair "$" acc))
      ((vi< #\delete c) (self (vi+ q 1) r (pair (Pane reverse ".") acc)))
      (#t (self (vi+ q 1) r (pair (%vi-literal-byte c) acc))))))

(def %vi-list-len
  (fn (self l n) (if (null? l) n (self (rest l) (vi+ n (byte-len (first l)))))))

; :q :n :prev -- the end of this file's editing, the next or the one before;
; refused while it is changed, unless forced
(def %vi-colon-quit
  (fn (_ cmd force?)
    (def c (%vi-byte-of cmd 0))
    (def more (%vi-files left))
    (match
      (force? (do (if (= c #\q) (%vi-files last!) ()) (%vi-abandon!)))
      ((vi< 0 (%vi-modified))
        (%vi-status-line-bold! (string-append "No write since last change (:" cmd "! overrides)")))
      ((if (= c #\q) (vi< 0 more) #f)
        (%vi-status-line-bold! (string-append (%vi-num->str more) " more file(s) to edit")))
      ((if (= c #\n) (vi< more 1) #f) (%vi-status-line-bold! "No more files to edit"))
      ((if (= c #\p) (vi< (%vi-files at) 1) #f) (%vi-status-line-bold! "No previous files to edit"))
      (#t (do (if (= c #\p) (%vi-files back!) ()) (obj-set! %vi-ed ed-open 0))))))

; :rew -- back to the first file
(def %vi-colon-rewind
  (fn (_ cmd force?)
    (if (if (vi< 0 (%vi-modified)) (if force? #f #t) #f)
      (%vi-status-line-bold! (string-append "No write since last change (:" cmd "! overrides)"))
      (do (%vi-files rewind!) (if force? (%vi-abandon!) (obj-set! %vi-ed ed-open 0))))))

; :f -- the file's status again, or a new name for it
(def %vi-colon-file
  (fn (_ args e)
    (match
      ((vi< -1 e) (%vi-status-line-bold! "No address allowed on this command"))
      ((vi< 0 (byte-len args)) (%vi-expanded args (fn (_ name) (%vi-files rename! name))))
      (#t (%vi-stat stale!)))))

; busybox's expand_args: % the file's name, # the one before, \ the next byte
; as itself -- and the byte after that as itself too, since busybox's loop
; steps past it; then THEN with the name, or nothing when % or # has none
(def %vi-expanded
  (fn (_ args then)
    (def x (%vi-expand-from args 0 ()))
    (if (null? x) (%vi-status-line-bold! "No previous filename") (then x))))

(def %vi-expand-from
  (fn (self s i acc)
    (def c (%vi-byte-of s i))
    (match
      ((if (vi< i (byte-len s)) #f #t) (%str-concat (reverse acc)))
      ((= c #\%) (%vi-expand-name self s i acc (%vi-files name)))
      ((= c #\#) (%vi-expand-name self s i acc (%vi-files alt)))
      ((if (= c #\\) (vi< (vi+ i 1) (byte-len s)) #f)
        (self s (vi+ i 3)
          (pair (vi-bsub s (vi+ i 1) (vi-min 2 (vi- (byte-len s) (vi+ i 1)))) acc)))
      (#t (self s (vi+ i 1) (pair (vi-bsub s i 1) acc))))))

(def %vi-expand-name
  (fn (_ walk s i acc name)
    (if (null? name) () (walk s (vi+ i 1) (pair name acc)))))

; :e -- another file, or this one read again.  A field takes the file's text and
; stays the field, changed; with no name it is as it was kept last.
(def %vi-colon-edit
  (fn (_ cmd args force?)
    (match
      ((if (vi< 0 (%vi-modified)) (if force? #f #t) #f)
        (%vi-status-line-bold! (string-append "No write since last change (:" cmd "! overrides)")))
      ((vi< 0 (byte-len args))
        (%vi-expanded args (if (not (%vi-field?)) %vi-edit-name %vi-field-take!)))
      ((%vi-field?) (%vi-edited (%vi-files name) (%vi-text-load! (%vi-field current))))
      ((null? (%vi-files name)) (%vi-status-line-bold! "No current filename"))
      (#t (%vi-edit-name (%vi-files name))))))

(def %vi-edit-name (fn (_ name) (%vi-edited name (vi-init-text-buffer! name))))

; the field's text made the file NAME's; one that cannot be read leaves it
(def %vi-field-take!
  (fn (_ name)
    (def st (file-stat-full name))
    (def s
      (if (if (null? st) #t (eq? (Assoc get (lit file-type) st) (lit file)))
        (guard (e e) (file-read-all name))
        ()))
    (match
      ((null? s) (%vi-status-line-bold! (string-append "'" name "' is not a regular file")))
      ((Err err? s) (%vi-status-line-bold! (string-append "'" name "' " (file-err-text s))))
      (#t (do (%vi-edited name (%vi-text-load! s)) (%vi-modified! 1))))))

; a new text is in, SIZE bytes read from NAME, or -1: the status, and nothing
; left of the text before it for U and the registers
(def %vi-edited
  (fn (_ name size)
    (%vi-regs clear! (Registers line))
    (%vi-regs clear! (%vi-regs current))
    (obj-set! %vi-ed ed-line -1)
    (%vi-status-line!
      (%str-concat
        (list "'" name "'" (if (vi< size 0) " [New file]" "")
              (if (%vi-files read-only?) " [Readonly]" "")
              " " (%vi-num->str (%vi-count-lines 0 (vi- %vi-end 1))) "L, "
              (%vi-num->str %vi-end) "C")))))

; :r -- a file's bytes after the addressed line, or the current one
(def %vi-colon-read
  (fn (_ args e got?)
    (match
      ((vi< 0 (byte-len args))
        (%vi-expanded args (fn (_ name) (%vi-files name! name) (%vi-read-name name e got?))))
      ((if (not (%vi-field?)) (null? (%vi-files name)) #t) (%vi-status-line-bold! "No current filename"))
      (#t (%vi-read-name (%vi-files name) e got?)))))

(def %vi-read-name
  (fn (_ name e got?)
    (def q0 (if (= e 0) 0 (%vi-next-line (if got? (%vi-find-line e) (obj-ref %vi-ed ed-dot)))))
    (def q (if (if (= e 0) #f (= q0 (vi- %vi-end 1))) (vi+ q0 1) q0))
    (def num (vi+ (%vi-count-lines 0 q) (if (= q %vi-end) 1 0)))
    (def size (%vi-file-insert name q #f))
    (if (vi< size 0) ()
      (do (%vi-status-line!
            (%str-concat
              (list "'" name "'" (if (%vi-files read-only?) " [Readonly]" "")
                    " " (%vi-num->str (%vi-count-lines q (vi+ q (vi- size 1)))) "L, "
                    (%vi-num->str size) "C")))
          (obj-set! %vi-ed ed-dot (%vi-find-line num))))))

; :w :wq :wn :x -- the range into a file.  A name given must not be another
; file already there unless forced; a read-only file is written only when
; forced; :x writes only a changed text.  In a field, no name keeps the text in
; the field, and a name given writes a copy.
(def %vi-colon-write
  (fn (_ cmd args force? q r)
    (match
      ((vi< 0 (byte-len args))
        (%vi-expanded args (fn (_ name) (%vi-write-named cmd name force? q r))))
      ((match ((not (%vi-files read-only?)) #f) (force? #f) (#t (if (null? (%vi-files name)) #f #t)))
        (%vi-status-line-bold! (string-append "'" (%vi-files name) "' is read only")))
      (#t (%vi-write-to cmd (%vi-files name) #f force? q r)))))

(def %vi-write-named
  (fn (_ cmd name force? q r)
    (if (if force? #f (%vi-other-file? name))
      (%vi-status-line-bold! "File exists (:w! overrides)")
      (do (%vi-files name! name) (%vi-write-to cmd name (%vi-field?) force? q r)))))

; a field's name is no file's, so any file there is another
(def %vi-other-file?
  (fn (_ name)
    (def n (if (not (%vi-field?)) (%vi-files name) ()))
    (if (if (null? n) #f (string=? n name)) #f
      (file-exists? name))))

; COPY? is whether the file is a copy of a field, which stays changed
(def %vi-write-to
  (fn (_ cmd name copy? force? q r)
    (def write? (if (= (%vi-modified) 0) (if (= (%vi-byte-of cmd 0) #\x) #f #t) #t))
    (def size (if write? (vi+ (vi- r q) 1) 0))
    (def l (if write? ((if copy? %vi-file-write %vi-save) name q (vi+ r 1)) 0))
    (match
      ((Err err? l) (%vi-status-line-bold! (string-append "'" name "' " (file-err-text l))))
      ((= l -2) (%vi-status-line-bold! "No current filename"))
      (#t (%vi-written cmd name copy? force? q l size)))))

(def %vi-written
  (fn (_ cmd name copy? force? q l size)
    (%vi-status-line!
      (%str-concat
        (list "'" name "' "
              (%vi-num->str (%vi-count-lines q (vi-max q (vi- (vi+ q l) 1)))) "L, "
              (%vi-num->str l) "C")))
    (if (= l size)
      (do (if (match (copy? #f) ((= q 0) (= (vi+ q l) %vi-end)) (#t #f)) (%vi-modified! 0) ())
          (if (if copy? (if (vi< 0 (%vi-modified)) (%vi-ends? cmd) #f) #f)
            (%vi-status-line-bold! "No write since last change (:q! overrides)")
            (%vi-written-ends cmd force?)))
      ())))

(def %vi-ends?
  (fn (_ cmd)
    (def c1 (%vi-byte-of cmd 1))
    (match ((= (%vi-byte-of cmd 0) #\x) #t) ((= c1 #\q) #t) (#t (= c1 #\n)))))

; :wn goes on to the next file; :wq and :x end, unless files are left to edit
(def %vi-written-ends
  (fn (_ cmd force?)
    (def c1 (%vi-byte-of cmd 1))
    (def more (%vi-files left))
    (match
      ((= c1 #\n) (obj-set! %vi-ed ed-open 0))
      ((if (= (%vi-byte-of cmd 0) #\x) #t (= c1 #\q))
        (match
          ((if (vi< 0 more) (if force? #f #t) #f)
            (%vi-status-line-bold! (string-append (%vi-num->str more) " more file(s) to edit")))
          (#t (do (if (vi< 0 more) (%vi-files last!) ())
                  (obj-set! %vi-ed ed-open 0)))))
      (#t ()))))

; :s/find/replace/g -- the pattern replaced on each line of the range, the
; first on a line or, with g, each; an empty pattern is the last search
(def %vi-colon-substitute
  (fn (_ buf start got? range? b e q)
    (def s (%vi-skip-blanks (vi+ start 1) buf))
    (def delim (%vi-byte-of buf s))
    (def mid (%vi-char-at buf (vi+ s 1) delim))
    (if (vi< mid (byte-len buf))
      (%vi-substitute-parts buf got? range? b e q (vi+ s 1) mid delim)
      (%vi-status-line! ":s expression missing delimiters"))))

(def %vi-substitute-parts
  (fn (_ buf got? range? b e q f mid delim)
    (def fl (%vi-char-at buf (vi+ mid 1) delim))
    (def find (vi-bsub buf f (vi- mid f)))
    (def repl (vi-bsub buf (vi+ mid 1) (vi- fl (vi+ mid 1))))
    (def g? (if (vi< fl (byte-len buf)) (= (%vi-byte-of buf (vi+ fl 1)) #\g) #f))
    (match
      ((vi< 0 (byte-len find))
        (do (%vi-search pattern! (string-append "/" find))
            (%vi-substitute-lines got? range? b e q find repl g?)))
      ((not (%vi-search set?)) (%vi-status-line-bold! "No previous search"))
      (#t (%vi-substitute-lines got? range? b e q
            (%vi-search text)
            repl g?)))))

(def %vi-substitute-lines
  (fn (_ got? range? b e q find repl g?)
    (def here (%vi-begin-line (obj-ref %vi-ed ed-dot)))
    (def from (if got? q here))
    (def first-line (if got? (if range? b e) (%vi-count-lines 0 here)))
    (def last-line (if got? e first-line))
    (def res (%vi-sub-line from first-line last-line find repl g? 0 0 -1))
    (match
      ((= (first res) 0) (%vi-status-line-bold! "No match"))
      (#t (do (%vi-dot-skip-over-ws!)
              (if (vi< 1 (first res))
                (%vi-status-line!
                  (%str-concat
                    (list (%vi-num->str (first res)) " substitutions on "
                          (%vi-num->str (rest res)) " lines")))
                ()))))))

; line I of the range starting at Q; answers (SUBS . LINES)
(def %vi-sub-line
  (fn (self q i e find repl g? subs lines last)
    (if (vi< e i) (pair subs lines)
      (%vi-sub-in-line self q q i e find repl g? subs lines last))))

(def %vi-sub-in-line
  (fn (_ walk ls q i e find repl g? subs lines last)
    (def found (%vi-char-search q find 1 #t))
    (if (vi< found 0)
      (walk (%vi-next-line ls) (vi+ i 1) e find repl g? subs lines last)
      (%vi-sub-at walk ls found i e find repl g? subs lines last))))

(def %vi-sub-at
  (fn (_ walk ls found i e find repl g? subs lines last)
    (%vi-hole-delete! found (vi- (vi+ found (byte-len find)) 1)
      (if (= subs 0) %vi-allow-undo %vi-allow-undo-chain))
    (if (vi< 0 (byte-len repl)) (%vi-string-insert! found repl %vi-allow-undo-chain) ())
    (obj-set! %vi-ed ed-dot ls)
    (def lines2 (if (= last i) lines (vi+ lines 1)))
    (def after (vi+ found (byte-len repl)))
    (if (if g? (vi< after (%vi-end-line ls)) #f)
      (%vi-sub-in-line walk ls after i e find repl g? (vi+ subs 1) lines2 i)
      (walk (%vi-next-line ls) (vi+ i 1) e find repl g? (vi+ subs 1) lines2 i))))

; :features -- the list -H gives, with the terminal cooked, and a Return
; waited for after; not in a field, whose screen is another program's
(def %vi-colon-features
  (fn (_)
    (if (not (%vi-field?)) (%vi-features-shown) (%vi-refused ":features"))))

(def %vi-refused
  (fn (_ what) (%vi-status-line-bold! (string-append what " is not available here"))))

(def %vi-features-shown
  (fn (_)
    (%vi-bottom-clear)
    (%vi-flush!)
    (%vi-term cooked!)
    (%vi-show-help)
    (%vi-term raw!)
    (%vi-hit-return "")))

; :version's answer, where busybox gives its own: the version x-lib-editor-vi was
; installed as, from the file make install writes into the bundle's directory;
; a checkout has none, and is dev, as make's own fallback says.
(def vi-version-at
  (fn (_ root)
    (def path (if (null? root) () (%vi-path-join root "version")))
    (if (if (null? path) #f (file-exists? path))
      (%vi-first-line (file-read-all path))
      "dev")))

(def vi-bundle-version (fn (_) (vi-version-at (Bundle root "editor/vi"))))

(def %vi-first-line
  (fn (_ s)
    (def nl (%vi-byte-index s #\newline 0))
    (if (vi< nl 0) s (vi-bsub s 0 nl))))

; --- the commands run at the start -------------------------------------------

(def %vi-initial-cmds ())   ; -c's commands, until the first file is in

; busybox's vi_main: $EXINIT's commands, or when it is not set ~/.exrc's --
; a .exrc of the user's own that no one else may write -- run on an empty
; text before the first file is read
(def %vi-startup-cmds!
  (fn (_)
    (def exinit (%vi-term getenv "EXINIT"))
    (def cmds (if (null? exinit) (%vi-exrc-cmds) exinit))
    (if (null? cmds) () (do (vi-init-text-buffer! ()) (%vi-run-cmds cmds)))))

(def %vi-exrc-cmds
  (fn (_)
    (def home (%vi-term getenv "HOME"))
    (if (if (null? home) #t (= (byte-len home) 0)) ()
      (%vi-exrc-read (%vi-path-join home ".exrc")))))

(def %vi-exrc-read
  (fn (_ path)
    (def st (file-stat-full path))
    (match
      ((null? st) ())
      ((if (= (vi& (Assoc get (lit mode) st) 18) 0) (= (cu-stat-get st (lit uid)) (sys-getuid)) #f)
        (file-read-all path))
      (#t (do (%vi-status-line-bold! ".exrc: permission denied") ())))))

; busybox's concat_path_file: one / between, none added after a trailing one
(def %vi-path-join
  (fn (_ dir name)
    (if (= (byte-at dir (vi- (byte-len dir) 1)) #\/) (string-append dir name)
      (%str-concat (list dir "/" name)))))

; busybox's run_cmds: each line of S a colon command, a run of newlines one
; break
(def %vi-run-cmds
  (fn (self s)
    (def nl (%vi-byte-index s #\newline 0))
    (if (vi< nl 0) (%vi-colon s)
      (do (%vi-colon (vi-bsub s 0 nl))
          (self (vi-bsub s (%vi-past-newlines s nl) (vi- (byte-len s) (%vi-past-newlines s nl))))))))

(def %vi-past-newlines
  (fn (self s i)
    (if (if (vi< i (byte-len s)) (= (byte-at s i) #\newline) #f) (self s (vi+ i 1)) i)))

(def %vi-byte-index
  (fn (self s b i)
    (match
      ((if (vi< i (byte-len s)) #f #t) -1)
      ((= (byte-at s i) b) i)
      (#t (self s b (vi+ i 1))))))

; busybox's edit_file: -c's commands, as the first file is in
(def %vi-initial-cmds-run!
  (fn (self)
    (if (null? %vi-initial-cmds) () (%vi-initial-cmd-pop! self (first %vi-initial-cmds)))))
(def %vi-initial-cmd-pop!
  (fn (_ again c)
    (set! %vi-initial-cmds (rest %vi-initial-cmds))
    (%vi-run-cmds c)
    (again)))

; --- :! ---------------------------------------------------------------------

; :!CMD -- the rest of the line after the ! run by the shell, % and # in it
; named and its backslashes taken off, as busybox's expand_args does; the
; terminal cooked while it runs, a status other than 0 told, and a Return
; waited for after; not in a field, whose screen is another program's
(def %vi-colon-shell
  (fn (_ buf i got?)
    (match
      ((%vi-field?) (%vi-refused ":!"))
      (got? (%vi-status-line-bold! "Range not allowed"))
      (#t (%vi-expanded (vi-bsub buf (vi+ i 1) (vi- (byte-len buf) (vi+ i 1)))
            %vi-shell-run)))))

(def %vi-shell-run
  (fn (_ cmd)
    (%vi-bottom-clear)
    (%vi-flush!)
    (%vi-term cooked!)
    (%vi-shell-ran (%vi-term shell cmd))))

(def %vi-shell-ran
  (fn (_ st)
    (if (= st 0) ()
      (%vi-put (%str-concat (list "\nshell returned " (%vi-num->str st) "\n\n"))))
    (%vi-term raw!)
    (%vi-hit-return "")))

; the command run as busybox runs it, by libc's system: /bin/sh -c CMD, with
; this process waiting and SIGINT and SIGQUIT ignored the while; the status
; as system answers it, an exit status times 256
(def %vi-tty-shell
  (fn (_ cmd) (Sys %sign-fold (cu-ptr-call %vi-c-system cmd))))

; in a spec, the command's output is drawn where vi draws, so the case sees
; it: fds 1 and 2 go to a file while it runs, stdin comes from /dev/null, and
; the file's bytes go to the sink after
(def %vi-typed-shell
  (fn (_ cmd)
    (def out (string-append "/tmp/x-cu-vi-shell." (%vi-num->str (Sys getpid))))
    (%vi-fds-aside! out)
    (def st (%vi-tty-shell cmd))
    (%vi-fds-back!)
    (%vi-term write (file-read-all out))
    (file-unlink out)
    st))

; fds 0, 1 and 2 kept on 60 to 62, and the command's put in their place
(def %vi-fds-aside!
  (fn (_ out)
    (Sys dup2 0 60)
    (Sys dup2 1 61)
    (Sys dup2 2 62)
    (def fd (File open out (list (lit wronly) (lit creat) (lit trunc)) 384))
    (Sys dup2 fd 1)
    (Sys dup2 fd 2)
    (Sys close fd)
    (def nul (File open "/dev/null" (lit rdonly)))
    (Sys dup2 nul 0)
    (Sys close nul)))

(def %vi-fds-back!
  (fn (_)
    (Sys dup2 60 0)
    (Sys dup2 61 1)
    (Sys dup2 62 2)
    (Sys close 60)
    (Sys close 61)
    (Sys close 62)))

; --- small readers ----------------------------------------------------------

(def %vi-skip-colons
  (fn (self i buf)
    (if (if (vi< i (byte-len buf)) (= (byte-at buf i) #\:) #f) (self (vi+ i 1) buf) i)))
(def %vi-skip-blanks
  (fn (self i buf)
    (if (if (vi< i (byte-len buf)) (%vi-space? (byte-at buf i)) #f) (self (vi+ i 1) buf) i)))
(def %vi-skip-word
  (fn (self i buf)
    (if (if (vi< i (byte-len buf)) (if (%vi-space? (byte-at buf i)) #f #t) #f)
      (self (vi+ i 1) buf)
      i)))
(def %vi-digits-end
  (fn (self i buf)
    (if (if (vi< i (byte-len buf)) (%vi-digit? (byte-at buf i)) #f) (self (vi+ i 1) buf) i)))
(def vi-num-from
  (fn (self s i j n)
    (if (vi< i j)
      (self s (vi+ i 1) j (vi+ (%vi* n 10) (vi- (byte-at s i) #\0)))
      n)))
